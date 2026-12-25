import 'dart:typed_data';

import 'cas_http_stub.dart' if (dart.library.io) 'cas_http_io.dart' as impl;

/// Platform-independent HTTP request descriptor for CAS and campus services.
class CasHttpRequest {
  const CasHttpRequest({
    required this.method,
    required this.uri,
    this.headers = const {},
    this.body,
    this.bodyBytes,
    this.timeout = const Duration(seconds: 15),
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
  final Uint8List? bodyBytes;
  final Duration timeout;
}

/// Platform-independent HTTP response returned by [CasHttpTransport].
class CasHttpResponse {
  const CasHttpResponse({
    required this.statusCode,
    required this.uri,
    required this.headers,
    required this.body,
    this.setCookies = const [],
  });

  final int statusCode;
  final Uri uri;

  /// Response headers with lowercase keys.
  final Map<String, String> headers;
  final String body;
  final List<String> setCookies;

  String? header(String name) => headers[name.toLowerCase()];

  bool get isRedirect =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;
}

/// Minimal HTTP transport interface that does NOT auto-follow redirects, so
/// [CasClient] can inspect cookies and `?ticket=ST-...` locations at every hop.
abstract interface class CasHttpTransport {
  bool get isSupported;

  Future<CasHttpResponse> send(CasHttpRequest request);

  void close();
}

CasHttpTransport createDefaultCasHttpTransport() =>
    impl.createPlatformCasHttpTransport();

class _StoredCookie {
  const _StoredCookie({
    required this.name,
    required this.value,
    required this.domain,
    required this.path,
    required this.hostOnly,
    required this.secure,
  });

  final String name;
  final String value;
  final String domain;
  final String path;
  final bool hostOnly;
  final bool secure;
}

/// Lightweight, pure-Dart cookie jar supporting domain/path scoping and
/// `Set-Cookie` parsing without relying on `dart:io`.
class CasCookieJar {
  final List<_StoredCookie> _cookies = [];

  void setCookie({
    required String name,
    required String value,
    required String domain,
    String path = '/',
    bool hostOnly = true,
    bool secure = false,
  }) {
    final normalizedDomain = _normalizeDomain(domain);
    final normalizedPath = path.isEmpty ? '/' : path;
    _cookies.removeWhere(
      (c) =>
          c.name == name &&
          c.domain == normalizedDomain &&
          c.path == normalizedPath,
    );
    _cookies.add(
      _StoredCookie(
        name: name,
        value: value,
        domain: normalizedDomain,
        path: normalizedPath,
        hostOnly: hostOnly,
        secure: secure,
      ),
    );
  }

  void saveFromSetCookieHeaders(Uri requestUri, Iterable<String> headers) {
    for (final raw in headers) {
      _saveSingleSetCookie(requestUri, raw);
    }
  }

  void _saveSingleSetCookie(Uri requestUri, String raw) {
    final parts = raw.split(';');
    if (parts.isEmpty) {
      return;
    }
    final pair = parts.first.trim();
    final eqIndex = pair.indexOf('=');
    if (eqIndex <= 0) {
      return;
    }
    final name = pair.substring(0, eqIndex).trim();
    final value = pair.substring(eqIndex + 1).trim();

    var domain = _normalizeDomain(requestUri.host);
    var hostOnly = true;
    var path = _defaultPath(requestUri.path);
    var secure = false;
    var expired = false;

    for (final attr in parts.skip(1)) {
      final trimmed = attr.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      final idx = trimmed.indexOf('=');
      final attrName = (idx == -1 ? trimmed : trimmed.substring(0, idx))
          .trim()
          .toLowerCase();
      final attrValue = idx == -1 ? '' : trimmed.substring(idx + 1).trim();

      switch (attrName) {
        case 'domain':
          if (attrValue.isNotEmpty) {
            domain = _normalizeDomain(attrValue);
            hostOnly = false;
          }
        case 'path':
          if (attrValue.startsWith('/')) {
            path = attrValue;
          }
        case 'secure':
          secure = true;
        case 'max-age':
          final seconds = int.tryParse(attrValue);
          if (seconds != null && seconds <= 0) {
            expired = true;
          }
      }
    }

    _cookies.removeWhere(
      (c) => c.name == name && c.domain == domain && c.path == path,
    );
    if (expired) {
      return;
    }
    _cookies.add(
      _StoredCookie(
        name: name,
        value: value,
        domain: domain,
        path: path,
        hostOnly: hostOnly,
        secure: secure,
      ),
    );
  }

  String? cookieHeaderFor(Uri uri) {
    final host = _normalizeDomain(uri.host);
    final reqPath = uri.path.isEmpty ? '/' : uri.path;
    final isHttps = uri.scheme.toLowerCase() == 'https';

    final matched = _cookies.where((c) {
      if (c.secure && !isHttps) {
        return false;
      }
      if (!_domainMatches(host, c.domain, c.hostOnly)) {
        return false;
      }
      return _pathMatches(reqPath, c.path);
    }).toList();

    if (matched.isEmpty) {
      return null;
    }
    // More specific paths first.
    matched.sort((a, b) => b.path.length.compareTo(a.path.length));
    return matched.map((c) => '${c.name}=${c.value}').join('; ');
  }

  Map<String, String> toMap() {
    final map = <String, String>{};
    for (final cookie in _cookies) {
      map[cookie.name] = cookie.value;
    }
    return Map.unmodifiable(map);
  }

  void clear() => _cookies.clear();

  static String _normalizeDomain(String domain) {
    var normalized = domain.trim().toLowerCase();
    while (normalized.startsWith('.')) {
      normalized = normalized.substring(1);
    }
    return normalized;
  }

  static String _defaultPath(String uriPath) {
    if (uriPath.isEmpty || !uriPath.startsWith('/')) {
      return '/';
    }
    final lastSlash = uriPath.lastIndexOf('/');
    if (lastSlash <= 0) {
      return '/';
    }
    return uriPath.substring(0, lastSlash);
  }

  static bool _domainMatches(String host, String cookieDomain, bool hostOnly) {
    if (host == cookieDomain) {
      return true;
    }
    if (hostOnly) {
      return false;
    }
    return host.endsWith('.$cookieDomain');
  }

  static bool _pathMatches(String requestPath, String cookiePath) {
    if (requestPath == cookiePath) {
      return true;
    }
    if (requestPath.startsWith(cookiePath)) {
      if (cookiePath.endsWith('/')) {
        return true;
      }
      return requestPath.length > cookiePath.length &&
          requestPath[cookiePath.length] == '/';
    }
    return false;
  }
}
