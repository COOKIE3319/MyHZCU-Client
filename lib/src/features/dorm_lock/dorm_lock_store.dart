import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'dorm_lock_models.dart';

/// Encrypted local storage for dormitory BLE lock keys (enables offline unlock).
abstract class DormLockKeyStore {
  Future<List<DormLockKey>> readKeys();
  Future<void> saveKeys(List<DormLockKey> keys);
  Future<String?> readActiveKeyId();
  Future<void> saveActiveKeyId(String? keyId);
  Future<void> clearAll();
}

class SecureDormLockKeyStore implements DormLockKeyStore {
  SecureDormLockKeyStore({FlutterSecureStorage? storage})
    : _storage = storage ?? _defaultStorage;

  static const _keysKey = 'myhzcu.dorm_lock.keys.v1';
  static const _activeIdKey = 'myhzcu.dorm_lock.active_id.v1';

  static const _defaultStorage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    mOptions: MacOsOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  final FlutterSecureStorage _storage;

  @override
  Future<List<DormLockKey>> readKeys() async {
    final raw = await _safeRead(_keysKey);
    return DormLockKey.decodeList(raw);
  }

  @override
  Future<void> saveKeys(List<DormLockKey> keys) async {
    await _safeWrite(_keysKey, DormLockKey.encodeList(keys));
  }

  @override
  Future<String?> readActiveKeyId() => _safeRead(_activeIdKey);

  @override
  Future<void> saveActiveKeyId(String? keyId) async {
    if (keyId == null || keyId.isEmpty) {
      await _safeDelete(_activeIdKey);
    } else {
      await _safeWrite(_activeIdKey, keyId);
    }
  }

  @override
  Future<void> clearAll() async {
    await _safeDelete(_keysKey);
    await _safeDelete(_activeIdKey);
  }

  Future<String?> _safeRead(String key) async {
    try {
      return await _storage.read(key: key);
    } on PlatformException catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> _safeWrite(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } on PlatformException catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    } on MissingPluginException {
      // Ignored in test environments without platform secure storage.
    }
  }

  Future<void> _safeDelete(String key) async {
    try {
      await _storage.delete(key: key);
    } on PlatformException catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    } on MissingPluginException {
      // Ignored in test environments.
    }
  }
}

class MemoryDormLockKeyStore implements DormLockKeyStore {
  List<DormLockKey> _keys = const [];
  String? _activeKeyId;

  @override
  Future<List<DormLockKey>> readKeys() async => List<DormLockKey>.from(_keys);

  @override
  Future<void> saveKeys(List<DormLockKey> keys) async {
    _keys = List<DormLockKey>.from(keys);
  }

  @override
  Future<String?> readActiveKeyId() async => _activeKeyId;

  @override
  Future<void> saveActiveKeyId(String? keyId) async {
    _activeKeyId = keyId;
  }

  @override
  Future<void> clearAll() async {
    _keys = const [];
    _activeKeyId = null;
  }
}

final dormLockKeyStoreProvider = Provider<DormLockKeyStore>(
  (ref) => SecureDormLockKeyStore(),
);
