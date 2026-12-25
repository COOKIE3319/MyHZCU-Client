import 'dart:typed_data';

import 'aes_ecb.dart';
import 'cas_http.dart';
import 'cas_models.dart';

typedef Clock = DateTime Function();

/// Reusable HZCU CAS (Unified Identity Authentication) protocol client.
///
/// Mirrors the verified login flow from `CasLogin.py`:
/// 1. `GET /cas/login` to collect session cookies, hidden form fields, and AES key.
/// 2. Encrypt password with AES-ECB + PKCS7 (Base64).
/// 3. `POST` credentials and extract the 8-hour TGT cookie (`CASTGC` / `TGC`).
/// 4. Exchange the TGT for single-use Service Tickets (`ST-...`) to access
///    downstream campus systems such as `http://my.hzcu.edu.cn/pc/index.html`.
class CasClient {
  CasClient({
    CasHttpTransport? transport,
    this.loginUrl = CasServices.casLoginUrl,
    this.timeout = const Duration(seconds: 15),
    this.tgtLifetime = const Duration(hours: 8),
    Clock? clock,
  }) : _transport = transport ?? createDefaultCasHttpTransport(),
       _ownsTransport = transport == null,
       _clock = clock ?? DateTime.now;

  final CasHttpTransport _transport;
  final bool _ownsTransport;
  final String loginUrl;
  final Duration timeout;
  final Duration tgtLifetime;
  final Clock _clock;

  static const _defaultAesKey = 'c6dda3852e2d4be2';
  static const _maxRedirects = 10;

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/124.0.0.0 Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
  };

  bool get isSupported => _transport.isSupported;

  /// Sends a raw HTTP request through the underlying transport (useful for
  /// portal token APIs such as `my.hzcu.edu.cn/ydmh/api/*` and multipart uploads).
  Future<CasHttpResponse> sendRaw({
    required String method,
    required Uri uri,
    Map<String, String> headers = const {},
    String? body,
    Uint8List? bodyBytes,
    Duration? timeoutOverride,
  }) {
    return _transport.send(
      CasHttpRequest(
        method: method,
        uri: uri,
        headers: {...defaultHeaders, ...headers},
        body: body,
        bodyBytes: bodyBytes,
        timeout: timeoutOverride ?? timeout,
      ),
    );
  }

  /// Parses hidden fields, form action, and AES key from the CAS login HTML.
  static CasLoginPageContext parseLoginPageContext(String html) {
    final formMatch = RegExp(
      r'<form\b[^>]*\bid=["\x27]fm1["\x27][^>]*>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (formMatch == null) {
      throw const CasPageParseException('未能在统一身份认证页面找到登录表单（fm1）。');
    }

    final formTag = formMatch.group(0)!;
    final formAction = _extractAttr(formTag, 'action') ?? '/cas/login';

    final aesKeyMatch = RegExp(
      r'var\s+aseKey\s*=\s*CryptoJS\.enc\.Utf8\.parse\(\s*["\x27]([^"\x27]+)["\x27]\s*\)',
      caseSensitive: false,
    ).firstMatch(html);
    final aesKey = aesKeyMatch?.group(1) ?? _defaultAesKey;

    final lt = _extractInputValue(html, 'lt') ?? '';
    final execution = _extractInputValue(html, 'execution') ?? 'e1s1';
    final eventId = _extractInputValue(html, '_eventId') ?? 'submit';
    final validTime = _extractInputValue(html, 'validTime') ?? '5';

    if (execution.isEmpty || eventId.isEmpty) {
      throw const CasPageParseException(
        '统一身份认证页面缺少必要隐藏字段（execution/_eventId）。',
      );
    }

    return CasLoginPageContext(
      formAction: formAction,
      aesKey: aesKey,
      lt: lt,
      execution: execution,
      eventId: eventId,
      validTime: validTime,
    );
  }

  /// Authenticates with CAS credentials and returns an 8-hour [CasSession].
  Future<CasLoginOutcome> login({
    required String username,
    required String password,
    String? service,
  }) async {
    final trimmedUser = username.trim();
    if (trimmedUser.isEmpty || password.isEmpty) {
      throw const CasAuthException('请输入学号/工号和密码。');
    }

    final jar = CasCookieJar();
    final loginUri = _buildServiceUri(Uri.parse(loginUrl), service);

    // 1) Fetch login page and collect initial session cookies.
    final pageResult = await _sendWithRedirects(
      method: 'GET',
      uri: loginUri,
      jar: jar,
    );
    if (pageResult.response.statusCode >= 400) {
      throw CasNetworkException(
        '获取统一身份认证登录页失败（HTTP ${pageResult.response.statusCode}）。',
      );
    }

    final context = parseLoginPageContext(pageResult.response.body);

    // 2) Encrypt password using AES-ECB + PKCS7 (Base64).
    final encryptedPassword = CasPasswordCipher.encrypt(
      password,
      context.aesKey,
    );

    // 3) Build POST target URL and form body.
    final resolvedAction = pageResult.response.uri.resolve(context.formAction);
    final postUri = _buildServiceUri(resolvedAction, service);
    final formBody = _encodeForm({
      'username': trimmedUser,
      'password': encryptedPassword,
      'authType': '0',
      'lt': context.lt,
      'execution': context.execution,
      '_eventId': context.eventId,
      'validTime': context.validTime,
    });

    // 4) Submit credentials and follow redirects while capturing TGT and optional ST.
    final postResult = await _sendWithRedirects(
      method: 'POST',
      uri: postUri,
      jar: jar,
      headers: const {
        'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
      },
      body: formBody,
      serviceForTicketCapture: service,
    );

    final cookies = jar.toMap();
    final tgcEntry = _findTgtCookie(cookies);
    if (tgcEntry == null) {
      final serverMessage = _extractErrorMessage(postResult.response.body);
      if (serverMessage != null) {
        throw CasAuthException(serverMessage);
      }
      if (_hasFailureHint(postResult.response.body)) {
        throw const CasAuthException('账号或密码错误，统一身份认证未通过。');
      }
      throw const CasException('统一身份认证失败，未能获取 TGT 票据。');
    }

    final issuedAt = _clock();
    final session = CasSession(
      username: trimmedUser,
      tgcCookieName: tgcEntry.key,
      tgcValue: tgcEntry.value,
      issuedAt: issuedAt,
      expiresAt: issuedAt.add(tgtLifetime),
    );

    return CasLoginOutcome(
      session: session,
      statusCode: postResult.response.statusCode,
      finalUrl: postResult.response.uri,
      cookies: cookies,
      serviceTicket: postResult.capturedTicket,
    );
  }

  /// Uses an active [CasSession] (TGT) to mint a single-use Service Ticket
  /// (`ST-...`) for [serviceUrl], e.g. `http://my.hzcu.edu.cn/pc/index.html`.
  Future<CasServiceTicket> requestServiceTicket({
    required CasSession session,
    required String serviceUrl,
  }) async {
    if (session.isExpiredAt(_clock())) {
      throw const CasSessionExpiredException('统一身份认证票据已超过 8 小时有效期，请重新登录。');
    }

    final baseLoginUri = Uri.parse(loginUrl);
    final jar = CasCookieJar()
      ..setCookie(
        name: session.tgcCookieName,
        value: session.tgcValue,
        domain: baseLoginUri.host,
        path: '/',
      );

    var currentUri = _buildServiceUri(baseLoginUri, serviceUrl);
    for (var hop = 0; hop < _maxRedirects; hop++) {
      final response = await _sendSingle(
        method: 'GET',
        uri: currentUri,
        jar: jar,
      );

      if (response.isRedirect) {
        final location = response.header('location');
        if (location == null || location.isEmpty) {
          throw const CasException('统一身份认证重定向缺少 Location 响应头。');
        }
        final nextUri = currentUri.resolve(location);
        final ticket = nextUri.queryParameters['ticket'];
        if (ticket != null && ticket.isNotEmpty) {
          return CasServiceTicket(
            serviceUrl: serviceUrl,
            ticket: ticket,
            ticketUrl: nextUri,
          );
        }
        currentUri = nextUri;
        continue;
      }

      if (_looksLikeLoginForm(response.body)) {
        throw const CasSessionExpiredException('统一身份认证会话已失效，请重新登录。');
      }
      throw CasException(
        '获取服务票据失败（HTTP ${response.statusCode}），未收到重定向 ticket。',
      );
    }

    throw const CasException('获取服务票据时重定向次数过多。');
  }

  /// Obtains a Service Ticket for [serviceUrl] and redeems it against the
  /// target platform, returning a reusable [CasServiceSession] holding the
  /// platform's authenticated cookies.
  Future<CasServiceSession> openServiceSession({
    required CasSession session,
    required String serviceUrl,
  }) async {
    final ticket = await requestServiceTicket(
      session: session,
      serviceUrl: serviceUrl,
    );
    final serviceJar = CasCookieJar();
    final result = await _sendWithRedirects(
      method: 'GET',
      uri: ticket.ticketUrl,
      jar: serviceJar,
    );

    final authResult = CasServiceAuthResult(
      ticket: ticket,
      finalUrl: result.response.uri,
      statusCode: result.response.statusCode,
      body: result.response.body,
      cookies: serviceJar.toMap(),
    );

    return CasServiceSession._(this, serviceJar, authResult);
  }

  void close() {
    if (_ownsTransport) {
      _transport.close();
    }
  }

  Future<CasHttpResponse> _sendSingle({
    required String method,
    required Uri uri,
    required CasCookieJar jar,
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final mergedHeaders = <String, String>{...defaultHeaders, ...headers};
    final cookieHeader = jar.cookieHeaderFor(uri);
    if (cookieHeader != null && cookieHeader.isNotEmpty) {
      mergedHeaders['Cookie'] = cookieHeader;
    }

    final response = await _transport.send(
      CasHttpRequest(
        method: method,
        uri: uri,
        headers: mergedHeaders,
        body: body,
        timeout: timeout,
      ),
    );
    jar.saveFromSetCookieHeaders(uri, response.setCookies);
    return response;
  }

  Future<_RedirectResult> _sendWithRedirects({
    required String method,
    required Uri uri,
    required CasCookieJar jar,
    Map<String, String> headers = const {},
    String? body,
    String? serviceForTicketCapture,
  }) async {
    var currentMethod = method;
    var currentUri = uri;
    var currentHeaders = headers;
    var currentBody = body;
    CasServiceTicket? capturedTicket;

    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final response = await _sendSingle(
        method: currentMethod,
        uri: currentUri,
        jar: jar,
        headers: currentHeaders,
        body: currentBody,
      );

      if (!response.isRedirect) {
        return _RedirectResult(
          response: response,
          capturedTicket: capturedTicket,
        );
      }

      final location = response.header('location');
      if (location == null || location.isEmpty) {
        return _RedirectResult(
          response: response,
          capturedTicket: capturedTicket,
        );
      }

      final nextUri = currentUri.resolve(location);
      final ticket = nextUri.queryParameters['ticket'];
      if (ticket != null && ticket.isNotEmpty) {
        capturedTicket = CasServiceTicket(
          serviceUrl:
              serviceForTicketCapture ?? nextUri.removeFragment().toString(),
          ticket: ticket,
          ticketUrl: nextUri,
        );
      }

      if (response.statusCode == 307 || response.statusCode == 308) {
        currentUri = nextUri;
      } else {
        currentMethod = 'GET';
        currentUri = nextUri;
        currentHeaders = const {};
        currentBody = null;
      }
    }

    throw const CasNetworkException('请求重定向次数过多。');
  }

  static Uri _buildServiceUri(Uri baseUri, String? service) {
    if (service == null || service.isEmpty) {
      return baseUri;
    }
    final query = Map<String, String>.from(baseUri.queryParameters);
    query['service'] = service;
    return baseUri.replace(queryParameters: query);
  }

  static String _encodeForm(Map<String, String> fields) {
    return fields.entries
        .map(
          (entry) =>
              '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
        )
        .join('&');
  }

  static MapEntry<String, String>? _findTgtCookie(Map<String, String> cookies) {
    for (final entry in cookies.entries) {
      final upper = entry.key.toUpperCase();
      if ((upper.startsWith('CASTGC') || upper.startsWith('TGC')) &&
          entry.value.isNotEmpty) {
        return entry;
      }
    }
    return null;
  }

  static bool _looksLikeLoginForm(String html) {
    return RegExp(
      r'<form\b[^>]*\bid=["\x27]fm1["\x27]',
      caseSensitive: false,
    ).hasMatch(html);
  }

  static bool _hasFailureHint(String html) {
    final lower = html.toLowerCase();
    const hints = [
      '登录失败',
      '用户名或者密码',
      '密码错误',
      '账号或密码',
      'invalid',
      'authentication failed',
    ];
    return hints.any(lower.contains);
  }

  static String? _extractErrorMessage(String html) {
    final match = RegExp(
      r'<[^>]+(?:id=["\x27]msg["\x27]|class=["\x27][^"\x27]*errors[^"\x27]*["\x27])[^>]*>(.*?)</[^>]+>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (match == null) {
      return null;
    }
    final stripped = match
        .group(1)!
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return stripped.isEmpty ? null : stripped;
  }

  static String? _extractAttr(String tag, String attrName) {
    final match = RegExp(
      '\\b$attrName\\s*=\\s*["\x27]([^"\x27]*)["\x27]',
      caseSensitive: false,
    ).firstMatch(tag);
    return match?.group(1);
  }

  static String? _extractInputValue(String html, String inputName) {
    final inputRegex = RegExp(r'<input\b[^>]*>', caseSensitive: false);
    for (final match in inputRegex.allMatches(html)) {
      final tag = match.group(0)!;
      final name = _extractAttr(tag, 'name');
      if (name != null && name.toLowerCase() == inputName.toLowerCase()) {
        return _extractAttr(tag, 'value') ?? '';
      }
    }
    return null;
  }
}

class _RedirectResult {
  const _RedirectResult({required this.response, this.capturedTicket});

  final CasHttpResponse response;
  final CasServiceTicket? capturedTicket;
}

/// An authenticated HTTP session for a specific downstream campus service
/// (for example `http://my.hzcu.edu.cn`), pre-seeded via CAS Service Ticket.
class CasServiceSession {
  CasServiceSession._(this._client, this._jar, this.initialAuth);

  final CasClient _client;
  final CasCookieJar _jar;
  final CasServiceAuthResult initialAuth;

  CasServiceTicket get ticket => initialAuth.ticket;

  Map<String, String> get cookies => _jar.toMap();

  Future<CasHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    bool followRedirects = true,
  }) async {
    if (!followRedirects) {
      return _client._sendSingle(
        method: 'GET',
        uri: uri,
        jar: _jar,
        headers: headers,
      );
    }
    final result = await _client._sendWithRedirects(
      method: 'GET',
      uri: uri,
      jar: _jar,
      headers: headers,
    );
    return result.response;
  }

  Future<CasHttpResponse> post(
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    bool followRedirects = true,
  }) async {
    if (!followRedirects) {
      return _client._sendSingle(
        method: 'POST',
        uri: uri,
        jar: _jar,
        headers: headers,
        body: body,
      );
    }
    final result = await _client._sendWithRedirects(
      method: 'POST',
      uri: uri,
      jar: _jar,
      headers: headers,
      body: body,
    );
    return result.response;
  }
}
