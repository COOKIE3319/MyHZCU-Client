import 'dart:convert';

/// Campus card holder identity returned by
/// `POST https://iapp.hzcu.edu.cn/api/app/easy/geteasyuserinfo`.
class YimatongUserInfo {
  const YimatongUserInfo({
    required this.accName,
    required this.perCode,
    required this.accDepName,
    this.disableDate,
    this.balance,
  });

  final String accName;
  final String perCode;
  final String accDepName;
  final String? disableDate;
  final String? balance;

  static final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Days remaining until [disableDate] (midnight-aligned, matching `app.js`).
  /// Returns null when [disableDate] is absent or not `YYYY-MM-DD`.
  int? daysUntilExpiryAt(DateTime now) {
    final raw = disableDate?.trim();
    if (raw == null || !_datePattern.hasMatch(raw)) {
      return null;
    }
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) {
      return null;
    }
    final today = DateTime(now.year, now.month, now.day);
    final expiry = DateTime(parsed.year, parsed.month, parsed.day);
    return expiry.difference(today).inDays;
  }

  bool isOverdueAt(DateTime now) {
    final days = daysUntilExpiryAt(now);
    return days != null && days <= 0;
  }

  bool isExpiringSoonAt(DateTime now) {
    final days = daysUntilExpiryAt(now);
    return days != null && days > 0 && days <= 5;
  }

  Map<String, Object?> toJson() => {
    'accName': accName,
    'perCode': perCode,
    'accDepName': accDepName,
    'disableDate': disableDate,
    'balance': balance,
  };

  String encode() => jsonEncode(toJson());

  static YimatongUserInfo? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final name = decoded['accName'];
      final code = decoded['perCode'];
      final dep = decoded['accDepName'];
      if (name is! String || code is! String || dep is! String) {
        return null;
      }
      return YimatongUserInfo(
        accName: name,
        perCode: code,
        accDepName: dep,
        disableDate: decoded['disableDate'] is String
            ? decoded['disableDate'] as String
            : null,
        balance: decoded['balance'] is String
            ? decoded['balance'] as String
            : null,
      );
    } catch (_) {
      return null;
    }
  }
}

/// QR payload shown on 一码通 (live from server or offline-generated fallback).
class YimatongQrData {
  const YimatongQrData({
    required this.qrCode,
    required this.fetchedAt,
    this.cardAccNum,
    this.authNum,
    this.isOffline = false,
  });

  final String qrCode;
  final DateTime fetchedAt;
  final String? cardAccNum;
  final String? authNum;
  final bool isOffline;
}
