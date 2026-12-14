import 'dart:convert';

import 'cas_client.dart';
import 'cas_http.dart';
import 'cas_models.dart';

/// User identity details fetched from `my.hzcu.edu.cn` after CAS authentication.
class CampusUserProfile {
  const CampusUserProfile({
    required this.studentId,
    this.name,
    this.rawData = const {},
  });

  final String studentId;
  final String? name;
  final Map<String, Object?> rawData;

  /// Primary display title: real name when available, falling back to studentId.
  String get displayTitle =>
      (name != null && name!.isNotEmpty) ? name! : studentId;

  /// Secondary identity line: student ID directly when name is shown.
  String get displaySubtitle {
    if (name == null || name!.isEmpty) {
      return '浙大城市学院';
    }
    return studentId;
  }

  /// Compact summary for list subtitles (e.g. `张三 · 32401001`).
  String get compactLabel {
    if (name != null && name!.isNotEmpty) {
      return '$name · $studentId';
    }
    return studentId;
  }

  Map<String, Object?> toJson() => {'studentId': studentId, 'name': name};

  String encode() => jsonEncode(toJson());

  static CampusUserProfile? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return null;
      }
      final studentId = decoded['studentId'];
      if (studentId is! String || studentId.isEmpty) {
        return null;
      }
      return CampusUserProfile(
        studentId: studentId,
        name: decoded['name'] is String ? decoded['name'] as String : null,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Authenticated portal session returned by `my.hzcu.edu.cn/ydmh/api/casUser`.
class PortalAuthResult {
  const PortalAuthResult({
    required this.token,
    required this.profile,
    this.sessionKey,
  });

  final String token;
  final CampusUserProfile profile;
  final String? sessionKey;
}

/// Client for HZCU campus portal (`http://my.hzcu.edu.cn/ydmh/*`).
class MyHzcuPortalClient {
  const MyHzcuPortalClient(
    this._casClient, {
    this.portalOrigin = defaultPortalOrigin,
  });

  final CasClient _casClient;
  final String portalOrigin;

  static const defaultPortalOrigin = 'http://my.hzcu.edu.cn';

  String get _normalizedOrigin => portalOrigin.endsWith('/')
      ? portalOrigin.substring(0, portalOrigin.length - 1)
      : portalOrigin;

  String get casUserEndpoint => '$_normalizedOrigin/ydmh/api/casUser';
  String get avatarInfoEndpoint => '$_normalizedOrigin/ydmh/api/txxx';
  String get portalEntryUrl => '$_normalizedOrigin/pc/index.html';

  /// Redeems a CAS Service Ticket against `/ydmh/api/casUser` to obtain a
  /// portal `token` and fetches user identity info from `/ydmh/api/txxx`.
  Future<PortalAuthResult> authenticateWithTicket({
    required CasServiceTicket ticket,
    required String fallbackStudentId,
  }) async {
    final formBody =
        'serviceUrl=${Uri.encodeQueryComponent(ticket.serviceUrl)}'
        '&ticket=${Uri.encodeQueryComponent(ticket.ticket)}';

    final casUserResp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse(casUserEndpoint),
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
        'Accept': 'application/json, text/plain, */*',
        'Referer': portalEntryUrl,
      },
      body: formBody,
    );

    if (casUserResp.statusCode >= 400) {
      throw CasNetworkException('连接校园门户失败（HTTP ${casUserResp.statusCode}）');
    }

    final parsed = _tryDecodeMap(casUserResp.body);
    if (parsed == null) {
      throw const CasException('校园门户返回格式异常');
    }

    final outerCode = '${parsed['code'] ?? ''}';
    final dataMap = parsed['data'] is Map
        ? Map<String, Object?>.from(parsed['data'] as Map)
        : null;
    final innerCode = '${dataMap?['code'] ?? ''}';

    if (outerCode != '200' || dataMap == null) {
      throw CasException('${parsed['msg'] ?? '校园门户认证失败'}');
    }
    if (innerCode == '400') {
      throw const CasSessionExpiredException('登录票据已失效，请重试');
    }
    if (innerCode.isNotEmpty && innerCode != '200') {
      throw CasException('${dataMap['msg'] ?? '校园门户校验未通过（$innerCode）'}');
    }

    final userMap = dataMap['user'] is Map
        ? Map<String, Object?>.from(dataMap['user'] as Map)
        : <String, Object?>{};
    final token = _firstString(userMap, const ['token']);
    if (token == null || token.isEmpty) {
      throw const CasException('未能获取校园门户访问令牌');
    }
    final sessionKey = _firstString(dataMap, const ['sessionKey']);

    final txxxMap = await _fetchTxxx(token);
    final mergedRaw = <String, Object?>{...userMap, ...?txxxMap};

    final studentId =
        _firstString(mergedRaw, const [
          'xh',
          'zh',
          'gh',
          'studentId',
          'userId',
        ]) ??
        fallbackStudentId;

    var name = _firstString(mergedRaw, const [
      'xm',
      'realName',
      'realname',
      'yhxm',
      'name',
      'nickName',
      'nickname',
      'userName',
      'username',
    ]);
    if (name == studentId || name == fallbackStudentId) {
      name = null;
    }

    return PortalAuthResult(
      token: token,
      sessionKey: sessionKey,
      profile: CampusUserProfile(
        studentId: studentId,
        name: name,
        rawData: Map.unmodifiable(mergedRaw),
      ),
    );
  }

  /// Sends an authenticated GET request to any portal endpoint.
  Future<CasHttpResponse> getWithToken({
    required String token,
    required String pathOrUrl,
  }) {
    final trimmed = pathOrUrl.trim();
    final Uri uri;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      uri = Uri.parse(trimmed);
    } else if (trimmed.startsWith('/ydmh/')) {
      uri = Uri.parse('$_normalizedOrigin$trimmed');
    } else if (trimmed.startsWith('/')) {
      uri = Uri.parse('$_normalizedOrigin/ydmh$trimmed');
    } else {
      uri = Uri.parse('$_normalizedOrigin/ydmh/$trimmed');
    }

    return _casClient.sendRaw(
      method: 'GET',
      uri: uri,
      headers: {
        'token': token,
        'Accept': 'application/json, text/plain, */*',
        'Referer': portalEntryUrl,
      },
    );
  }

  Future<Map<String, Object?>?> _fetchTxxx(String token) async {
    try {
      final resp = await getWithToken(
        token: token,
        pathOrUrl: avatarInfoEndpoint,
      );
      if (resp.statusCode >= 400) {
        return null;
      }
      final parsed = _tryDecodeMap(resp.body);
      if (parsed == null) {
        return null;
      }
      final data = parsed['data'];
      if (data is Map) {
        return Map<String, Object?>.from(data);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?>? _tryDecodeMap(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static String? _firstString(Map<String, Object?> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isNotEmpty) {
          return trimmed;
        }
      }
    }
    return null;
  }
}
