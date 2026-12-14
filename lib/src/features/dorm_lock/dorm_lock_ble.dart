import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dorm_lock_protocol.dart';

class BleScannedDevice {
  const BleScannedDevice({required this.address, required this.name});

  final String address;
  final String name;
}

class DormLockBleException implements Exception {
  const DormLockBleException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Platform BLE transport abstraction for dormitory smart lock communication.
abstract class DormLockBleTransport {
  bool get isSupported;

  /// Requests runtime Bluetooth permissions on demand (returns `true` if granted).
  Future<bool> ensurePermissions();

  /// Scans until a lock matching [targetNormalizedName] is found or [timeout] elapses.
  Future<BleScannedDevice> scanForLock(
    String targetNormalizedName, {
    Duration timeout = const Duration(seconds: 12),
  });

  Future<void> connect(String address);

  Future<void> discoverAndSubscribe({
    required String serviceUuid,
    required String writeUuid,
    required String readUuid,
  });

  Future<void> writeChunk(Uint8List data);

  Stream<Uint8List> get notifications;

  Future<void> disconnect();
}

/// Native platform-channel BLE implementation (Android native BluetoothGatt).
class MethodChannelDormLockBleTransport implements DormLockBleTransport {
  MethodChannelDormLockBleTransport();

  static const _methodChannel = MethodChannel(
    'app.myhzcu.my_hzcu/dorm_lock_ble',
  );
  static const _notifyChannel = EventChannel(
    'app.myhzcu.my_hzcu/dorm_lock_ble_notify',
  );

  Stream<Uint8List>? _notifyStream;

  @override
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<bool> ensurePermissions() async {
    if (!isSupported) {
      throw const DormLockBleException('当前平台暂不支持蓝牙开锁');
    }
    try {
      final granted = await _methodChannel.invokeMethod<bool>(
        'ensurePermissions',
      );
      return granted == true;
    } on PlatformException catch (exc) {
      throw DormLockBleException(exc.message ?? '无法获取蓝牙权限');
    } on MissingPluginException {
      throw const DormLockBleException('当前平台暂不支持蓝牙开锁');
    }
  }

  @override
  Future<BleScannedDevice> scanForLock(
    String targetNormalizedName, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    try {
      final raw = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
        'scan',
        {'targetId': targetNormalizedName, 'timeoutMs': timeout.inMilliseconds},
      );
      final address = raw?['address'] as String? ?? '';
      final name = raw?['name'] as String? ?? targetNormalizedName;
      if (address.isEmpty) {
        throw const DormLockBleException('未找到门锁设备');
      }
      return BleScannedDevice(address: address, name: name);
    } on PlatformException catch (exc) {
      throw DormLockBleException(exc.message ?? '未找到门锁设备');
    }
  }

  @override
  Future<void> connect(String address) async {
    try {
      await _methodChannel.invokeMethod<void>('connect', {'address': address});
    } on PlatformException catch (exc) {
      throw DormLockBleException(exc.message ?? '门锁连接失败');
    }
  }

  @override
  Future<void> discoverAndSubscribe({
    required String serviceUuid,
    required String writeUuid,
    required String readUuid,
  }) async {
    try {
      await _methodChannel.invokeMethod<void>('discoverSubscribe', {
        'serviceUuid': serviceUuid,
        'writeUuid': writeUuid,
        'readUuid': readUuid,
      });
    } on PlatformException catch (exc) {
      throw DormLockBleException(exc.message ?? '门锁蓝牙服务发现失败');
    }
  }

  @override
  Future<void> writeChunk(Uint8List data) async {
    try {
      await _methodChannel.invokeMethod<void>('write', {
        'hex': DormLockProtocol.bytesToHex(data),
      });
    } on PlatformException catch (exc) {
      throw DormLockBleException(exc.message ?? '蓝牙指令发送失败');
    }
  }

  @override
  Stream<Uint8List> get notifications {
    _notifyStream ??= _notifyChannel
        .receiveBroadcastStream()
        .map((event) {
          if (event is String && event.isNotEmpty) {
            return DormLockProtocol.hexToBytes(event);
          }
          return Uint8List(0);
        })
        .where((bytes) => bytes.isNotEmpty);
    return _notifyStream!;
  }

  @override
  Future<void> disconnect() async {
    if (!isSupported) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<void>('disconnect');
    } catch (_) {
      // Best-effort cleanup.
    }
  }
}

final dormLockBleProvider = Provider<DormLockBleTransport>(
  (ref) => MethodChannelDormLockBleTransport(),
);
