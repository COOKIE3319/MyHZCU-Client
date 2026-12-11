import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'cas_models.dart';
import 'portal_client.dart';

/// Encrypted-at-rest CAS credentials used to silently renew the 8-hour TGT.
class CasCredentials {
  const CasCredentials({required this.username, required this.password});

  final String username;
  final String password;

  String encode() => jsonEncode({'username': username, 'password': password});

  static CasCredentials? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return null;
      }
      final username = decoded['username'];
      final password = decoded['password'];
      if (username is! String || password is! String) {
        return null;
      }
      if (username.isEmpty || password.isEmpty) {
        return null;
      }
      return CasCredentials(username: username, password: password);
    } catch (_) {
      return null;
    }
  }
}

/// Abstract local secret store for CAS credentials and active TGT session.
abstract interface class CasCredentialStore {
  Future<CasCredentials?> readCredentials();

  Future<void> saveCredentials(CasCredentials credentials);

  Future<CasSession?> readSession();

  Future<void> saveSession(CasSession session);

  Future<CampusUserProfile?> readProfile();

  Future<void> saveProfile(CampusUserProfile profile);

  Future<void> clearSession();

  Future<void> clearAll();
}

/// OS-encrypted credential store backed by [FlutterSecureStorage]
/// (iOS/macOS Keychain, Android Keystore + AES-GCM, Windows DPAPI, Linux
/// libsecret, Web Crypto API).
class SecureCasCredentialStore implements CasCredentialStore {
  const SecureCasCredentialStore([
    FlutterSecureStorage storage = const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
  ]) : _storage = storage;

  final FlutterSecureStorage _storage;

  static const _credentialsKey = 'myhzcu.cas.credentials';
  static const _sessionKey = 'myhzcu.cas.session';
  static const _profileKey = 'myhzcu.cas.profile';

  @override
  Future<CasCredentials?> readCredentials() async {
    final raw = await _safeRead(_credentialsKey);
    return CasCredentials.tryDecode(raw);
  }

  @override
  Future<void> saveCredentials(CasCredentials credentials) async {
    await _safeWrite(_credentialsKey, credentials.encode());
  }

  @override
  Future<CasSession?> readSession() async {
    final raw = await _safeRead(_sessionKey);
    return CasSession.tryDecode(raw);
  }

  @override
  Future<void> saveSession(CasSession session) async {
    await _safeWrite(_sessionKey, session.encode());
  }

  @override
  Future<CampusUserProfile?> readProfile() async {
    final raw = await _safeRead(_profileKey);
    return CampusUserProfile.tryDecode(raw);
  }

  @override
  Future<void> saveProfile(CampusUserProfile profile) async {
    await _safeWrite(_profileKey, profile.encode());
  }

  @override
  Future<void> clearSession() async {
    await _safeDelete(_sessionKey);
  }

  @override
  Future<void> clearAll() async {
    await _safeDelete(_credentialsKey);
    await _safeDelete(_sessionKey);
    await _safeDelete(_profileKey);
  }

  Future<String?> _safeRead(String key) async {
    try {
      return await _storage.read(key: key);
    } on MissingPluginException {
      return null;
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
      return null;
    }
  }

  Future<void> _safeWrite(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } on MissingPluginException {
      return;
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }

  Future<void> _safeDelete(String key) async {
    try {
      await _storage.delete(key: key);
    } on MissingPluginException {
      return;
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }
}

/// In-memory credential store for deterministic unit and widget tests.
class MemoryCasCredentialStore implements CasCredentialStore {
  CasCredentials? _credentials;
  CasSession? _session;
  CampusUserProfile? _profile;

  @override
  Future<CasCredentials?> readCredentials() async => _credentials;

  @override
  Future<void> saveCredentials(CasCredentials credentials) async {
    _credentials = credentials;
  }

  @override
  Future<CasSession?> readSession() async => _session;

  @override
  Future<void> saveSession(CasSession session) async {
    _session = session;
  }

  @override
  Future<CampusUserProfile?> readProfile() async => _profile;

  @override
  Future<void> saveProfile(CampusUserProfile profile) async {
    _profile = profile;
  }

  @override
  Future<void> clearSession() async {
    _session = null;
  }

  @override
  Future<void> clearAll() async {
    _credentials = null;
    _session = null;
    _profile = null;
  }
}
