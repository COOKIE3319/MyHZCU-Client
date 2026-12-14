import 'dart:convert';

/// BLE smart lock key fetched from `csmy.hzcu.edu.cn` and cached encrypted
/// locally for offline dormitory door unlocking.
class DormLockKey {
  const DormLockKey({
    required this.keyId,
    required this.bluetoothId,
    required this.name,
    required this.loginName,
    required this.createTime,
    required this.expireTime,
    this.hardVersion = defaultHardVersion,
    this.serverAddress = defaultServerAddress,
    this.enterpriseName = '',
    this.adminFlag = 0,
    this.isReverse = 0,
    this.delayRestore = 0,
    this.motorOpen = 0,
    this.motorClose = 0,
    this.openReverseType = 0,
  });

  static const defaultHardVersion = '2.1.xy.N18.220428';
  static const defaultServerAddress = 'csmy.hzcu.edu.cn';

  final String keyId;
  final String bluetoothId;
  final String name;
  final String loginName;
  final String createTime;
  final String expireTime;
  final String hardVersion;
  final String serverAddress;
  final String enterpriseName;
  final int adminFlag;
  final int isReverse;
  final int delayRestore;
  final int motorOpen;
  final int motorClose;
  final int openReverseType;

  String get displayName => name.isNotEmpty ? name : bluetoothId;

  bool get isValid =>
      keyId.isNotEmpty &&
      keyId.length.isEven &&
      RegExp(r'^[0-9a-fA-F]+$').hasMatch(keyId) &&
      bluetoothId.isNotEmpty &&
      loginName.isNotEmpty &&
      createTime.isNotEmpty &&
      expireTime.isNotEmpty;

  Map<String, Object?> toJson() => {
    'keyId': keyId,
    'bluetoothId': bluetoothId,
    'name': name,
    'loginName': loginName,
    'createTime': createTime,
    'expireTime': expireTime,
    'hardVersion': hardVersion,
    'serverAddress': serverAddress,
    'enterpriseName': enterpriseName,
    'adminFlag': adminFlag,
    'isReverse': isReverse,
    'delayRestore': delayRestore,
    'motorOpen': motorOpen,
    'motorClose': motorClose,
    'openReverseType': openReverseType,
  };

  static DormLockKey? fromApi(
    Map<String, Object?> raw, {
    required String fallbackLoginName,
    String fallbackRoomName = '',
  }) {
    final keyId = _str(raw['keyid']).toLowerCase();
    final bluetoothId = _str(raw['bluetoothid']).toUpperCase();
    if (keyId.isEmpty || bluetoothId.isEmpty) {
      return null;
    }
    final name = _firstNonEmpty([
      _str(raw['name']),
      _str(raw['houseaddress']),
      fallbackRoomName,
      bluetoothId,
    ]);
    final hardVersion = _str(raw['hardversion']);
    return DormLockKey(
      keyId: keyId,
      bluetoothId: bluetoothId,
      name: name,
      loginName: _firstNonEmpty([_str(raw['loginname']), fallbackLoginName]),
      createTime: _str(raw['createtime']),
      expireTime: _str(raw['expiretime']),
      hardVersion: hardVersion.isNotEmpty ? hardVersion : defaultHardVersion,
      serverAddress: defaultServerAddress,
      enterpriseName: _str(raw['enterprisename']),
      adminFlag: _int(raw['adminflag']),
      isReverse: _int(raw['isreverse']),
      delayRestore: _int(raw['delayrestoreminute']),
      motorOpen: _int(raw['motorunpercentopen']),
      motorClose: _int(raw['motorunpercentclose']),
      openReverseType: _int(raw['openreversetype']),
    );
  }

  static DormLockKey? fromJson(Map<String, Object?> map) {
    final keyId = _str(map['keyId']).toLowerCase();
    final bluetoothId = _str(map['bluetoothId']).toUpperCase();
    if (keyId.isEmpty || bluetoothId.isEmpty) {
      return null;
    }
    final hv = _str(map['hardVersion']);
    final sa = _str(map['serverAddress']);
    return DormLockKey(
      keyId: keyId,
      bluetoothId: bluetoothId,
      name: _str(map['name']),
      loginName: _str(map['loginName']),
      createTime: _str(map['createTime']),
      expireTime: _str(map['expireTime']),
      hardVersion: hv.isNotEmpty ? hv : defaultHardVersion,
      serverAddress: sa.isNotEmpty ? sa : defaultServerAddress,
      enterpriseName: _str(map['enterpriseName']),
      adminFlag: _int(map['adminFlag']),
      isReverse: _int(map['isReverse']),
      delayRestore: _int(map['delayRestore']),
      motorOpen: _int(map['motorOpen']),
      motorClose: _int(map['motorClose']),
      openReverseType: _int(map['openReverseType']),
    );
  }

  static String encodeList(List<DormLockKey> keys) =>
      jsonEncode([for (final k in keys) k.toJson()]);

  static List<DormLockKey> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      final result = <DormLockKey>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = DormLockKey.fromJson(Map<String, Object?>.from(item));
          if (parsed != null) {
            result.add(parsed);
          }
        }
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  static String _str(Object? v) {
    if (v is String) {
      return v.trim();
    }
    if (v != null) {
      return '$v'.trim();
    }
    return '';
  }

  static int _int(Object? v) {
    if (v is int) {
      return v;
    }
    if (v is num) {
      return v.toInt();
    }
    if (v is String) {
      return int.tryParse(v.trim()) ?? 0;
    }
    return 0;
  }

  static String _firstNonEmpty(List<String> values) {
    for (final v in values) {
      if (v.isNotEmpty) {
        return v;
      }
    }
    return '';
  }
}
