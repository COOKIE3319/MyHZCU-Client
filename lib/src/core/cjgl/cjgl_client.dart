import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../auth/cas_client.dart';
import '../auth/cas_models.dart';
import 'cjgl_crypto.dart';

/// Authenticated JWT session for HZCU 场景管理 (`cjgl.hzcu.edu.cn` / `cjh52.hzcu.edu.cn`).
class CjglSession {
  const CjglSession({
    required this.token,
    required this.appCode,
    required this.issuedAt,
    required this.expiresAt,
    this.userSid,
    this.loginName,
  });

  final String token;
  final String appCode;
  final DateTime issuedAt;
  final DateTime expiresAt;
  final String? userSid;
  final String? loginName;

  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);

  /// Extracts JWT token and claims from the final redirected `cjgl` URL
  /// (`https://cjgl.hzcu.edu.cn/userInfo?appCode=6&token=<JWT>`).
  static CjglSession? fromRedirectUri(Uri uri, {DateTime? now}) {
    final token = uri.queryParameters['token']?.trim();
    if (token == null || token.isEmpty) {
      return null;
    }
    final appCode = uri.queryParameters['appCode']?.trim();
    final issuedAt = now ?? DateTime.now();
    var expiresAt = issuedAt.add(const Duration(hours: 4));
    String? sid;
    String? loginName;

    final claims = _decodeJwtPayload(token);
    if (claims != null) {
      final exp = claims['exp'];
      if (exp is num) {
        // Renew 2 minutes early to avoid boundary race conditions.
        expiresAt = DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000)
            .subtract(const Duration(minutes: 2));
      }
      if (claims['sid'] != null) {
        sid = '${claims['sid']}';
      }
      if (claims['loginName'] != null) {
        loginName = '${claims['loginName']}';
      }
    }

    return CjglSession(
      token: token,
      appCode: (appCode != null && appCode.isNotEmpty) ? appCode : '6',
      issuedAt: issuedAt,
      expiresAt: expiresAt,
      userSid: sid,
      loginName: loginName,
    );
  }

  static Map<String, Object?>? _decodeJwtPayload(String token) {
    final parts = token.split('.');
    if (parts.length != 3) {
      return null;
    }
    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
    } catch (_) {
      return null;
    }
    return null;
  }
}

/// Reusable API client for HZCU 场景管理 (`cjgl.hzcu.edu.cn` / `cjh52.hzcu.edu.cn`).
///
/// Powers student profile card (`/userInfo`) as well as future campus services
/// hosted on 场景管理 (course leave, attendance, activities).
class CjglClient {
  const CjglClient(
    this._casClient, {
    this.ssoOrigin = defaultSsoOrigin,
    this.apiOrigin = defaultApiOrigin,
    this.ossOrigin = defaultOssOrigin,
  });

  final CasClient _casClient;
  final String ssoOrigin;
  final String apiOrigin;
  final String ossOrigin;

  static const defaultSsoOrigin = 'https://cjgl.hzcu.edu.cn';
  static const defaultApiOrigin = 'https://cjh52.hzcu.edu.cn';
  static const defaultOssOrigin = 'https://cjimg.hzcu.edu.cn';

  /// CAS-backed SSO entry point that redirects to `?appCode=6&token=<JWT>`.
  String ssoServiceUrl({String target = '/userInfo'}) =>
      '$ssoOrigin/ua/login?platform=H5&target=${Uri.encodeQueryComponent(target)}';

  /// Resolves an OSS token or relative `/gungnir-static/...` path into a full
  /// image URL matching `cjh52`'s `rA` helper.
  String? resolveAssetUrl(String? path) {
    final trimmed = path?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('data:image')) {
      return trimmed;
    }
    if (trimmed.contains('gungnir-static') ||
        trimmed.contains('gungnir-thumb')) {
      final normalized = trimmed.startsWith('/') ? trimmed : '/$trimmed';
      return '$ossOrigin$normalized';
    }
    final clean = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
    return '$ossOrigin/gungnir-static/$clean';
  }

  /// Sends a signed JSON POST request to `https://cjh52.hzcu.edu.cn<path>`
  /// and returns the unwrapped `data` payload when `code == 200`.
  Future<Object?> postApi(
    String path, {
    required CjglSession session,
    Map<String, Object?> body = const {},
  }) async {
    final bodyJson = jsonEncode(body);
    final headers = CjglCrypto.buildSignedHeaders(
      path: path,
      bodyJson: bodyJson,
      token: session.token,
      appCode: session.appCode,
    );
    final resp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse('$apiOrigin$path'),
      headers: headers,
      body: bodyJson,
    );
    return _unwrapResponse(resp.statusCode, resp.body);
  }

  /// Uploads a single file to `/oss/multi_upload` using signed headers (signed
  /// with empty body `{}` per `cjh52` `Me()` upload helper) and returns its
  /// OSS object token.
  Future<String> uploadFile({
    required CjglSession session,
    required String filename,
    required Uint8List bytes,
    String mimeType = 'image/jpeg',
  }) async {
    const uploadPath = '/oss/multi_upload';
    final boundary = _randomBoundary();
    final headers = CjglCrypto.buildSignedHeaders(
      path: uploadPath,
      bodyJson: '{}',
      token: session.token,
      appCode: session.appCode,
    );
    headers['Content-Type'] = 'multipart/form-data; boundary=$boundary';

    final safeFilename = filename.replaceAll('"', '_');
    final builder = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="files"; '
          'filename="$safeFilename"\r\n'
          'Content-Type: $mimeType\r\n\r\n',
        ),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final resp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse('$apiOrigin$uploadPath'),
      headers: headers,
      bodyBytes: builder.toBytes(),
      timeoutOverride: const Duration(seconds: 45),
    );
    final data = _unwrapResponse(resp.statusCode, resp.body);
    if (data is List && data.isNotEmpty) {
      final first = data.first;
      if (first is Map) {
        final token = first['token'];
        final size = first['size'];
        if (token is String &&
            token.trim().isNotEmpty &&
            (size is! num || size > 0)) {
          return token.trim();
        }
      } else if (first is String && first.trim().isNotEmpty) {
        return first.trim();
      }
    }
    throw const CasException('请假凭证上传失败，请重新上传');
  }

  static String _randomBoundary() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random.secure();
    final suffix = List.generate(
      24,
      (_) => chars[rng.nextInt(chars.length)],
    ).join();
    return '----MyHzcuBoundary$suffix';
  }

  static Object? _unwrapResponse(int statusCode, String body) {
    if (statusCode == 401 || statusCode == 403) {
      throw const CasSessionExpiredException('场景管理会话已过期');
    }
    if (statusCode >= 400) {
      throw CasNetworkException('场景管理请求失败（HTTP $statusCode）');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw const CasException('场景管理返回格式异常');
    }
    if (decoded is! Map) {
      throw const CasException('场景管理返回格式异常');
    }
    final map = Map<String, Object?>.from(decoded);
    final code = map['code'];
    if (code == 401 || code == '401' || code == 403 || code == '403') {
      throw const CasSessionExpiredException('场景管理令牌已失效');
    }
    if (code != 200 && code != '200') {
      final msg =
          map['msg'] is String && (map['msg'] as String).trim().isNotEmpty
          ? (map['msg'] as String).trim()
          : '场景管理请求失败';
      throw CasException(msg);
    }
    return map['data'];
  }
}
