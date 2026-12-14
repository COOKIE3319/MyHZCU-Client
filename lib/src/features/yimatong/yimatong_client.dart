import 'dart:convert';

import '../../core/auth/cas_client.dart';
import '../../core/auth/cas_models.dart';
import 'yimatong_models.dart';

/// Protocol client for HZCU 一码通 (`iappdd.hzcu.edu.cn` → `iapp.hzcu.edu.cn`).
///
/// Verified end-to-end flow:
/// 1. Authenticate via CAS TGT into `http://iappdd.hzcu.edu.cn/` and extract
///    `ACCESS_TOKEN` from the landing HTML script.
/// 2. `POST http://iappdd.hzcu.edu.cn/api/outh/gettemporarycode` (header `token`)
///    to mint a single-use `tempcode`.
/// 3. `POST https://iapp.hzcu.edu.cn/api/outh/getusertokenbytemporarycode`
///    with `{"code": tempcode}` to obtain the `iapp.hzcu.edu.cn` API `token`.
/// 4. Call `POST https://iapp.hzcu.edu.cn/api/app/easy/geteasyuserinfo` and
///    `POST https://iapp.hzcu.edu.cn/api/app/easy/getcommonqrcode` with header
///    `token`.
class YimatongClient {
  const YimatongClient(
    this._casClient, {
    this.iappddOrigin = defaultIappddOrigin,
    this.iappOrigin = defaultIappOrigin,
  });

  final CasClient _casClient;
  final String iappddOrigin;
  final String iappOrigin;

  static const defaultIappddOrigin = 'http://iappdd.hzcu.edu.cn';
  static const defaultIappOrigin = 'https://iapp.hzcu.edu.cn';

  String get iappddServiceUrl => '$iappddOrigin/';
  String get _tempCodeUrl => '$iappddOrigin/api/outh/gettemporarycode';
  String get _exchangeTokenUrl =>
      '$iappOrigin/api/outh/getusertokenbytemporarycode';
  String get _userInfoUrl => '$iappOrigin/api/app/easy/geteasyuserinfo';
  String get _qrCodeUrl => '$iappOrigin/api/app/easy/getcommonqrcode';

  /// Extracts `ACCESS_TOKEN` from the authenticated `iappdd.hzcu.edu.cn` page.
  static String? extractAccessToken(String html) {
    final match = RegExp(r'"ACCESS_TOKEN"\s*:\s*"([^"]+)"').firstMatch(html);
    final token = match?.group(1)?.trim();
    return (token != null && token.isNotEmpty) ? token : null;
  }

  /// Exchanges an `iappdd` `ACCESS_TOKEN` for an `iapp.hzcu.edu.cn` QR API token.
  Future<String> exchangeForQrToken(String accessToken) async {
    final tempResp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse(_tempCodeUrl),
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
        'Accept': 'application/json, text/plain, */*',
        'token': accessToken,
      },
      body: '',
    );
    final tempMap = _parseApiResponse(tempResp.statusCode, tempResp.body);
    final tempCode = tempMap['data'];
    if (tempCode is! String || tempCode.trim().isEmpty) {
      throw const CasException('未能获取一码通临时授权码');
    }

    final tokResp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse(_exchangeTokenUrl),
      headers: const {
        'Content-Type': 'application/json;charset=UTF-8',
        'Accept': 'application/json, text/plain, */*',
      },
      body: jsonEncode({'code': tempCode.trim()}),
    );
    final tokMap = _parseApiResponse(tokResp.statusCode, tokResp.body);
    final qrToken = tokMap['data'];
    if (qrToken is! String || qrToken.trim().isEmpty) {
      throw const CasException('未能换取一码通访问令牌');
    }
    return qrToken.trim();
  }

  /// Fetches card holder details (`accName`, `perCode`, `accDepName`, `disableDate`).
  Future<YimatongUserInfo> fetchUserInfo(String token) async {
    final resp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse(_userInfoUrl),
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
        'Accept': 'application/json, text/plain, */*',
        'token': token,
      },
      body: '',
    );
    final map = _parseApiResponse(resp.statusCode, resp.body);
    final data = map['data'];
    if (data is! Map) {
      throw const CasException('获取用户信息失败');
    }
    final info = Map<String, Object?>.from(data);
    return YimatongUserInfo(
      accName: _string(info['accName']),
      perCode: _string(info['perCode']),
      accDepName: _string(info['accDepName']),
      disableDate: _optionalString(info['disableDate']),
      balance: _optionalString(info['balance']),
    );
  }

  /// Fetches a fresh live QR code payload string.
  Future<YimatongQrData> fetchQrCode(String token) async {
    final resp = await _casClient.sendRaw(
      method: 'POST',
      uri: Uri.parse(_qrCodeUrl),
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8',
        'Accept': 'application/json, text/plain, */*',
        'token': token,
      },
      body: '',
    );
    final map = _parseApiResponse(resp.statusCode, resp.body);
    final data = map['data'];
    if (data is! Map) {
      throw const CasException('获取二维码失败');
    }
    final qr = _string(data['qrCode']);
    if (qr.isEmpty) {
      throw const CasException('获取二维码失败');
    }
    return YimatongQrData(
      qrCode: qr,
      fetchedAt: DateTime.now(),
      cardAccNum: _optionalString(data['cardAccNum']),
      authNum: _optionalString(data['authNum']),
    );
  }

  static Map<String, Object?> _parseApiResponse(int statusCode, String body) {
    if (statusCode == 401 || statusCode == 403) {
      throw const CasSessionExpiredException('一码通会话已过期');
    }
    if (statusCode >= 400) {
      throw CasNetworkException('一码通请求失败（HTTP $statusCode）');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw const CasException('一码通返回格式异常');
    }
    if (decoded is! Map) {
      throw const CasException('一码通返回格式异常');
    }
    final map = Map<String, Object?>.from(decoded);
    final code = map['code'];
    if (code == 401 || code == 403 || code == '401' || code == '403') {
      throw const CasSessionExpiredException('一码通令牌已失效');
    }
    final success = map['success'];
    if (success == false) {
      final msg = _optionalString(map['message']) ?? '一码通请求失败';
      throw CasException(msg);
    }
    return map;
  }

  static String _string(Object? value) {
    if (value is String) {
      return value.trim();
    }
    if (value != null) {
      return '$value'.trim();
    }
    return '';
  }

  static String? _optionalString(Object? value) {
    final s = _string(value);
    return s.isEmpty ? null : s;
  }
}
