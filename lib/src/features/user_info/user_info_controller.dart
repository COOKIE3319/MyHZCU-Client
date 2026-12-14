import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/cjgl/cjgl_client.dart';
import '../../core/debug/debug_store.dart';
import '../../core/profile/student_profile_store.dart';
import 'user_info_models.dart';
import 'user_info_service.dart';

final userInfoProvider = NotifierProvider<UserInfoController, UserInfoState>(
  UserInfoController.new,
);

class UserInfoState {
  const UserInfoState({
    this.document,
    this.editPeriod,
    this.session,
    this.isLoading = false,
    this.isRefreshing = false,
    this.isSaving = false,
    this.errorMessage,
  });

  final PortraitDocument? document;
  final EditTimePeriod? editPeriod;
  final CjglSession? session;
  final bool isLoading;
  final bool isRefreshing;
  final bool isSaving;
  final String? errorMessage;

  bool get canEdit {
    final uid = document?.profile.uid ?? '';
    if (uid.isEmpty) {
      return false;
    }
    return editPeriod?.isOpenAt(DateTime.now()) ?? false;
  }

  UserInfoState copyWith({
    PortraitDocument? document,
    bool clearDocument = false,
    EditTimePeriod? editPeriod,
    bool clearEditPeriod = false,
    CjglSession? session,
    bool clearSession = false,
    bool? isLoading,
    bool? isRefreshing,
    bool? isSaving,
    String? errorMessage,
    bool clearError = false,
  }) {
    return UserInfoState(
      document: clearDocument ? null : (document ?? this.document),
      editPeriod: clearEditPeriod ? null : (editPeriod ?? this.editPeriod),
      session: clearSession ? null : (session ?? this.session),
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages `cjgl` authentication, student portrait loading/caching, and editing.
class UserInfoController extends Notifier<UserInfoState> {
  @override
  UserInfoState build() {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if ((previous?.isBound ?? false) && !next.isBound) {
        state = const UserInfoState();
      }
    });
    _restoreCache();
    return const UserInfoState();
  }

  Future<void> _restoreCache() async {
    final raw = await ref
        .read(studentProfileStoreProvider)
        .readRawPortraitCache();
    final cached = PortraitDocument.tryDecode(raw);
    if (ref.mounted && state.document == null && cached != null) {
      state = state.copyWith(document: cached);
    }
  }

  /// Fetches the latest student portrait and edit time window, persisting core
  /// [StudentProfile] fields into the encrypted shared store for other services.
  Future<void> load({bool silentRefresh = false}) async {
    if (state.isLoading || state.isRefreshing) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        errorMessage: '请先在「我的 → 校园身份」登录',
      );
      return;
    }

    final showRefresh = silentRefresh || state.document != null;
    state = state.copyWith(
      isLoading: !showRefresh,
      isRefreshing: showRefresh,
      clearError: true,
    );

    try {
      final cjgl = CjglClient(ref.read(casClientProvider));
      final service = UserInfoService(cjgl);
      var session = await _ensureSession(cjgl);

      PortraitDocument doc;
      try {
        doc = await service.fetchPortrait(session);
      } on CasSessionExpiredException {
        session = await _acquireFreshSession(cjgl);
        doc = await service.fetchPortrait(session);
      }

      EditTimePeriod? period;
      try {
        period = await service.fetchEditTimePeriod(session);
      } catch (_) {
        period = state.editPeriod;
      }

      await ref.read(studentProfileProvider.notifier).update(doc.profile);
      await ref
          .read(studentProfileStoreProvider)
          .saveRawPortraitCache(doc.encode());

      if (!ref.mounted) {
        return;
      }

      ref
          .read(debugProvider.notifier)
          .log(
            'UserInfo',
            'Synced profile for ${doc.profile.name} (${doc.profile.clazz}, '
                '${doc.sections.length} sections)',
          );

      state = state.copyWith(
        document: doc,
        editPeriod: period,
        session: session,
        isLoading: false,
        isRefreshing: false,
        clearError: true,
      );
    } on CasException catch (exc) {
      ref
          .read(debugProvider.notifier)
          .log('UserInfo', 'Load failed: ${exc.message}');
      if (ref.mounted) {
        state = state.copyWith(
          isLoading: false,
          isRefreshing: false,
          errorMessage: exc.message,
        );
      }
    } catch (exc) {
      ref
          .read(debugProvider.notifier)
          .log('UserInfo', 'Unexpected error: $exc');
      if (ref.mounted) {
        state = state.copyWith(
          isLoading: false,
          isRefreshing: false,
          errorMessage: '获取个人信息失败',
        );
      }
    }
  }

  Future<EditablePortraitForm> loadEditableForm() async {
    final uid = state.document?.profile.uid ?? '';
    if (uid.isEmpty) {
      throw const CasException('请先加载个人信息');
    }
    final cjgl = CjglClient(ref.read(casClientProvider));
    final service = UserInfoService(cjgl);
    var session = await _ensureSession(cjgl);
    try {
      return await service.fetchEditableForm(session, uid: uid);
    } on CasSessionExpiredException {
      session = await _acquireFreshSession(cjgl);
      if (ref.mounted) {
        state = state.copyWith(session: session);
      }
      return service.fetchEditableForm(session, uid: uid);
    }
  }

  Future<void> saveEditableForm(EditablePortraitForm form) async {
    if (state.isSaving) {
      return;
    }
    state = state.copyWith(isSaving: true, clearError: true);
    try {
      final cjgl = CjglClient(ref.read(casClientProvider));
      final service = UserInfoService(cjgl);
      var session = await _ensureSession(cjgl);
      try {
        await service.saveEditableForm(session, form);
      } on CasSessionExpiredException {
        session = await _acquireFreshSession(cjgl);
        await service.saveEditableForm(session, form);
      }
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(session: session, isSaving: false);
      await load(silentRefresh: true);
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(isSaving: false);
      }
      rethrow;
    }
  }

  Future<CjglSession> _ensureSession(CjglClient cjgl) async {
    final existing = state.session;
    if (existing != null && !existing.isExpiredAt(DateTime.now())) {
      return existing;
    }
    return _acquireFreshSession(cjgl);
  }

  Future<CjglSession> _acquireFreshSession(CjglClient cjgl) async {
    final sso = await ref
        .read(casAuthProvider.notifier)
        .openServiceSession(cjgl.ssoServiceUrl());
    final session = CjglSession.fromRedirectUri(sso.initialAuth.finalUrl);
    if (session == null) {
      throw const CasException('未能换取场景管理登录令牌');
    }
    return session;
  }
}
