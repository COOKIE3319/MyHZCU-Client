import 'dart:convert';

import '../../core/auth/cas_client.dart';
import '../../core/auth/cas_models.dart';
import 'dorm_lock_models.dart';

/// HTTP client for fetching dormitory BLE keys from `https://csmy.hzcu.edu.cn`.
class DormLockClient {
  const DormLockClient(this._casClient, {this.origin = defaultOrigin});

  final CasClient _casClient;
  final String origin;

  static const defaultOrigin = 'https://csmy.hzcu.edu.cn';

  String get _loginUrl => '$origin/csmy/bsframe/business//AppUser!appLogin.do';
  String get _keyListUrl =>
      '$origin/csmy/bsframe/business/AppLockGrant!appPullDownKeyInfoList.do';

  /// Logs in with [phoneNumber] and fetches all authorized dormitory lock keys.
  Future<List<DormLockKey>> fetchKeys(String phoneNumber) async {
    final phone = phoneNumber.trim();
    if (phone.isEmpty) {
      throw const CasException('未获取到手机号，请先打开「我的信息」同步');
    }

    final loginResp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse(_loginUrl),
      headers: const {'Content-Type': 'application/json; charset=utf-8'},
      body: jsonEncode({'loginname': phone}),
    );
    if (loginResp.statusCode < 200 || loginResp.statusCode >= 300) {
      throw CasNetworkException('门锁服务请求失败（HTTP ${loginResp.statusCode}）');
    }

    final loginJson = _decodeMap(loginResp.body, '门锁登录返回格式异常');
    if (loginJson['result'] != 'success') {
      final msg = _str(loginJson['message']).isNotEmpty
          ? _str(loginJson['message'])
          : '未能通过手机号登录门锁系统';
      throw CasException(msg);
    }

    final sessionCookie = _extractSessionCookie(
      loginResp.setCookies,
      loginJson,
    );
    final appInfo = loginJson['appinfo'] is Map
        ? Map<String, Object?>.from(loginJson['appinfo'] as Map)
        : const <String, Object?>{};
    final roomCode = _str(appInfo['roomcode']);

    final listResp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse(_keyListUrl),
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        if (sessionCookie.isNotEmpty) 'Cookie': sessionCookie,
      },
      body: jsonEncode(const {
        'statusstr': '0;1;2;3;4;5',
        'page': 1,
        'order': 'order by keyinfoid desc',
        'rows': 20,
      }),
    );
    if (listResp.statusCode < 200 || listResp.statusCode >= 300) {
      throw CasNetworkException('获取钥匙列表失败（HTTP ${listResp.statusCode}）');
    }

    final listJson = _decodeMap(listResp.body, '钥匙列表返回格式异常');
    if (listJson['result'] != 'success') {
      final msg = _str(listJson['message']).isNotEmpty
          ? _str(listJson['message'])
          : '获取门锁钥匙失败';
      throw CasException(msg);
    }

    final rawList = listJson['list'];
    if (rawList is! List || rawList.isEmpty) {
      throw const CasException('当前账号暂无可用门锁钥匙');
    }

    final keys = <DormLockKey>[];
    final seenIds = <String>{};
    for (final entry in rawList) {
      if (entry is! Map) {
        continue;
      }
      final parsed = DormLockKey.fromApi(
        Map<String, Object?>.from(entry),
        fallbackLoginName: phone,
        fallbackRoomName: roomCode,
      );
      if (parsed != null && seenIds.add(parsed.keyId)) {
        keys.add(parsed);
      }
    }
    if (keys.isEmpty) {
      throw const CasException('当前账号暂无可用门锁钥匙');
    }
    return keys;
  }

  static String _extractSessionCookie(
    List<String> setCookies,
    Map<String, Object?> json,
  ) {
    for (final raw in setCookies) {
      final pair = raw.split(';').first.trim();
      if (pair.toUpperCase().startsWith('JSESSIONID=')) {
        return pair;
      }
    }
    for (final k in const [
      'sessionId',
      'sessionid',
      'jsessionid',
      'JSESSIONID',
      'cookie',
    ]) {
      final v = _str(json[k]);
      if (v.isNotEmpty) {
        return v.toUpperCase().startsWith('JSESSIONID=') ? v : 'JSESSIONID=$v';
      }
    }
    return '';
  }

  static Map<String, Object?> _decodeMap(String body, String errorMsg) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
    } catch (_) {
      // Fall through to throw.
    }
    throw CasException(errorMsg);
  }

  static String _str(Object? v) => v is String ? v.trim() : '';
}
