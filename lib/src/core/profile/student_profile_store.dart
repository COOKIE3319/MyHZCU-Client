import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../auth/cas_controller.dart';
import 'student_profile.dart';

/// Encrypted persistent storage for [StudentProfile] and cached portrait JSON.
abstract class StudentProfileStore {
  Future<StudentProfile?> readProfile();
  Future<void> saveProfile(StudentProfile profile);
  Future<String?> readRawPortraitCache();
  Future<void> saveRawPortraitCache(String rawJson);
  Future<void> clearAll();
}

/// OS-encrypted implementation backed by `flutter_secure_storage` (same security
/// boundary as CAS credentials and TGT).
class SecureStudentProfileStore implements StudentProfileStore {
  SecureStudentProfileStore({FlutterSecureStorage? storage})
    : _storage = storage ?? _defaultStorage;

  static const _profileKey = 'myhzcu.student.profile.v1';
  static const _portraitCacheKey = 'myhzcu.student.portrait_cache.v1';

  static const _defaultStorage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    mOptions: MacOsOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  final FlutterSecureStorage _storage;

  @override
  Future<StudentProfile?> readProfile() async {
    final raw = await _safeRead(_profileKey);
    return StudentProfile.tryDecode(raw);
  }

  @override
  Future<void> saveProfile(StudentProfile profile) async {
    await _safeWrite(_profileKey, profile.encode());
  }

  @override
  Future<String?> readRawPortraitCache() => _safeRead(_portraitCacheKey);

  @override
  Future<void> saveRawPortraitCache(String rawJson) =>
      _safeWrite(_portraitCacheKey, rawJson);

  @override
  Future<void> clearAll() async {
    await _safeDelete(_profileKey);
    await _safeDelete(_portraitCacheKey);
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
      // Ignore in test environments without native secure storage bindings.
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
      // Ignore in test environments without native secure storage bindings.
    }
  }
}

/// In-memory store for deterministic unit & widget tests.
class MemoryStudentProfileStore implements StudentProfileStore {
  StudentProfile? _profile;
  String? _portraitCache;

  @override
  Future<StudentProfile?> readProfile() async => _profile;

  @override
  Future<void> saveProfile(StudentProfile profile) async {
    _profile = profile;
  }

  @override
  Future<String?> readRawPortraitCache() async => _portraitCache;

  @override
  Future<void> saveRawPortraitCache(String rawJson) async {
    _portraitCache = rawJson;
  }

  @override
  Future<void> clearAll() async {
    _profile = null;
    _portraitCache = null;
  }
}

final studentProfileStoreProvider = Provider<StudentProfileStore>(
  (ref) => SecureStudentProfileStore(),
);

/// Global Riverpod state exposing the cached [StudentProfile] to any feature.
final studentProfileProvider =
    NotifierProvider<StudentProfileController, StudentProfile?>(
      StudentProfileController.new,
    );

class StudentProfileController extends Notifier<StudentProfile?> {
  @override
  StudentProfile? build() {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if ((previous?.isBound ?? false) && !next.isBound) {
        clear();
      }
    });
    _restore();
    return null;
  }

  Future<void> _restore() async {
    final saved = await ref.read(studentProfileStoreProvider).readProfile();
    if (ref.mounted && state == null && saved != null) {
      state = saved;
    }
  }

  Future<void> update(StudentProfile profile) async {
    state = profile;
    await ref.read(studentProfileStoreProvider).saveProfile(profile);
  }

  Future<void> clear() async {
    state = null;
    await ref.read(studentProfileStoreProvider).clearAll();
  }
}
