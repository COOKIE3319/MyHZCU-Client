import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../debug/debug_store.dart';
import 'cas_client.dart';
import 'cas_credential_store.dart';
import 'cas_http.dart';
import 'cas_models.dart';
import 'portal_client.dart';

enum PortalConnectionStatus { unknown, checking, connected, failed }

final casCredentialStoreProvider = Provider<CasCredentialStore>(
  (ref) => const SecureCasCredentialStore(),
);

final casClientProvider = Provider<CasClient>((ref) {
  final config = ref.watch(debugProvider.select((state) => state.config));
  final inner = createDefaultCasHttpTransport();
  final observed = ObservingCasHttpTransport(
    inner: inner,
    onRecord:
        ({
          required String method,
          required String url,
          required int durationMs,
          int? statusCode,
          Map<String, String> requestHeaders = const {},
          String? requestBody,
          Map<String, String> responseHeaders = const {},
          String? responseBody,
          String? error,
        }) {
          if (!ref.mounted) {
            return;
          }
          ref
              .read(debugProvider.notifier)
              .recordNetwork(
                method: method,
                url: url,
                durationMs: durationMs,
                statusCode: statusCode,
                requestHeaders: requestHeaders,
                requestBody: requestBody,
                responseHeaders: responseHeaders,
                responseBody: responseBody,
                error: error,
              );
        },
  );
  final client = CasClient(
    transport: observed,
    loginUrl: config.casLoginUrl,
    timeout: config.httpTimeout,
    tgtLifetime: config.tgtLifetime,
  );
  ref.onDispose(() {
    client.close();
    observed.close();
  });
  return client;
});

final casAuthProvider = NotifierProvider<CasAuthController, CasAuthState>(
  CasAuthController.new,
);

class CasAuthState {
  const CasAuthState({
    this.session,
    this.profile,
    this.portalToken,
    this.savedUsername,
    this.hasSavedCredentials = false,
    this.isRestoring = false,
    this.isSubmitting = false,
    this.connectionStatus = PortalConnectionStatus.unknown,
    this.connectionMessage,
    this.errorMessage,
  });

  final CasSession? session;
  final CampusUserProfile? profile;
  final String? portalToken;
  final String? savedUsername;
  final bool hasSavedCredentials;
  final bool isRestoring;
  final bool isSubmitting;
  final PortalConnectionStatus connectionStatus;
  final String? connectionMessage;
  final String? errorMessage;

  String? get displayUsername =>
      profile?.studentId ?? session?.username ?? savedUsername;

  String get cardTitle => profile?.displayTitle ?? displayUsername ?? '';

  String get cardSubtitle {
    if (profile != null) {
      return profile!.displaySubtitle;
    }
    return '浙大城市学院';
  }

  String? get compactIdentityLabel {
    if (profile != null) {
      return profile!.compactLabel;
    }
    return displayUsername;
  }

  bool get isAuthenticated => session != null && !session!.isExpired;

  bool get isBound => hasSavedCredentials || isAuthenticated;

  bool get isExpired => session != null && session!.isExpired;

  CasAuthState copyWith({
    CasSession? session,
    bool clearSession = false,
    CampusUserProfile? profile,
    bool clearProfile = false,
    String? portalToken,
    bool clearPortalToken = false,
    String? savedUsername,
    bool clearSavedUsername = false,
    bool? hasSavedCredentials,
    bool? isRestoring,
    bool? isSubmitting,
    PortalConnectionStatus? connectionStatus,
    String? connectionMessage,
    bool clearConnectionMessage = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CasAuthState(
      session: clearSession ? null : (session ?? this.session),
      profile: clearProfile ? null : (profile ?? this.profile),
      portalToken: clearPortalToken ? null : (portalToken ?? this.portalToken),
      savedUsername: clearSavedUsername
          ? null
          : (savedUsername ?? this.savedUsername),
      hasSavedCredentials: hasSavedCredentials ?? this.hasSavedCredentials,
      isRestoring: isRestoring ?? this.isRestoring,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      connectionMessage: clearConnectionMessage
          ? null
          : (connectionMessage ?? this.connectionMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Application-level CAS authentication state, encrypted credential manager,
/// portal profile loader, and transparent TGT auto-renewal service.
class CasAuthController extends Notifier<CasAuthState> {
  Future<void>? _restoration;
  Future<CasSession>? _pendingRenewal;

  @override
  CasAuthState build() {
    _pendingRenewal = null;
    final store = ref.watch(casCredentialStoreProvider);
    _restoration = _restoreFromStore(store);
    return const CasAuthState(isRestoring: true);
  }

  Future<void> _restoreFromStore(CasCredentialStore store) async {
    final credentials = await store.readCredentials();
    final session = await store.readSession();
    final profile = await store.readProfile();
    if (!ref.mounted) {
      return;
    }
    state = CasAuthState(
      session: session,
      profile: profile,
      savedUsername:
          credentials?.username ?? session?.username ?? profile?.studentId,
      hasSavedCredentials: credentials != null,
      isRestoring: false,
    );
  }

  Future<void> _waitForRestore() async {
    final restoration = _restoration;
    if (restoration != null) {
      await restoration;
    }
  }

  void _debugLog(String message) {
    if (ref.mounted) {
      ref.read(debugProvider.notifier).log('CAS', message);
    }
  }

  /// Logs into CAS, saves encrypted credentials & TGT, and immediately runs
  /// a portal connection check to load the user's name/class from my.hzcu.edu.cn.
  Future<bool> login({
    required String username,
    required String password,
  }) async {
    await _waitForRestore();
    final trimmedUser = username.trim();
    state = state.copyWith(
      isSubmitting: true,
      clearError: true,
      clearConnectionMessage: true,
    );
    try {
      final client = ref.read(casClientProvider);
      final outcome = await client.login(
        username: trimmedUser,
        password: password,
      );
      final store = ref.read(casCredentialStoreProvider);
      await store.saveCredentials(
        CasCredentials(username: trimmedUser, password: password),
      );
      await store.saveSession(outcome.session);
      _debugLog('CAS login succeeded for $trimmedUser');
      if (!ref.mounted) {
        return true;
      }
      state = CasAuthState(
        session: outcome.session,
        savedUsername: trimmedUser,
        hasSavedCredentials: true,
        connectionStatus: PortalConnectionStatus.checking,
      );

      // Immediately verify connection to my.hzcu.edu.cn and load user profile.
      try {
        await checkPortalConnection();
      } on CasException catch (exc) {
        _debugLog('Post-login portal check failed: ${exc.message}');
      }
      return true;
    } on CasException catch (exc) {
      _debugLog('CAS login failed: ${exc.message}');
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false, errorMessage: exc.message);
      }
      return false;
    } catch (exc) {
      _debugLog('CAS login unexpected error: $exc');
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false, errorMessage: '登录失败：$exc');
      }
      return false;
    }
  }

  /// Verifies portal connectivity via TGT -> ST -> `/ydmh/api/casUser` +
  /// `/ydmh/api/txxx`, updating cached [CampusUserProfile] and portal token.
  Future<PortalAuthResult> checkPortalConnection() async {
    await _waitForRestore();
    if (ref.mounted) {
      state = state.copyWith(
        connectionStatus: PortalConnectionStatus.checking,
        clearConnectionMessage: true,
      );
    }
    try {
      final config = ref.read(debugProvider).config;
      final ticket = await requestServiceTicket(config.portalEntryUrl);
      final portalClient = MyHzcuPortalClient(
        ref.read(casClientProvider),
        portalOrigin: config.portalOrigin,
      );
      final fallbackId = state.displayUsername ?? '';
      final result = await portalClient.authenticateWithTicket(
        ticket: ticket,
        fallbackStudentId: fallbackId,
      );
      await ref.read(casCredentialStoreProvider).saveProfile(result.profile);
      _debugLog(
        'Portal connected: name=${result.profile.name}, '
        'id=${result.profile.studentId}',
      );
      if (ref.mounted) {
        state = state.copyWith(
          profile: result.profile,
          portalToken: result.token,
          connectionStatus: PortalConnectionStatus.connected,
          connectionMessage: '连接正常',
          clearError: true,
        );
      }
      return result;
    } on CasException catch (exc) {
      _debugLog('Portal connection check failed: ${exc.message}');
      if (ref.mounted) {
        state = state.copyWith(
          connectionStatus: PortalConnectionStatus.failed,
          connectionMessage: exc.message,
        );
      }
      rethrow;
    }
  }

  /// Developer/service helper: calls a `my.hzcu.edu.cn` API with a valid portal
  /// token (automatically establishing one if needed).
  Future<CasHttpResponse> probePortalApi(String pathOrUrl) async {
    await _waitForRestore();
    var token = state.portalToken;
    if (token == null || token.isEmpty) {
      final auth = await checkPortalConnection();
      token = auth.token;
    }
    final portalClient = MyHzcuPortalClient(
      ref.read(casClientProvider),
      portalOrigin: ref.read(debugProvider).config.portalOrigin,
    );
    return portalClient.getWithToken(token: token, pathOrUrl: pathOrUrl);
  }

  /// Manually refreshes the 8-hour TGT using locally encrypted credentials.
  Future<bool> refreshSession() async {
    await _waitForRestore();
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      await _ensureActiveSession(forceRefresh: true);
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false, clearError: true);
      }
      return true;
    } on CasException catch (exc) {
      if (ref.mounted) {
        state = state.copyWith(isSubmitting: false, errorMessage: exc.message);
      }
      return false;
    }
  }

  Future<void> logout() async {
    await _waitForRestore();
    _pendingRenewal = null;
    await ref.read(casCredentialStoreProvider).clearAll();
    _debugLog('Logged out and cleared local credentials');
    if (ref.mounted) {
      state = const CasAuthState();
    }
  }

  /// Requests a single-use Service Ticket (`ST-...`) for [serviceUrl],
  /// silently renewing the 8-hour TGT with saved encrypted credentials if needed.
  Future<CasServiceTicket> requestServiceTicket(String serviceUrl) async {
    await _waitForRestore();
    final session = await _ensureActiveSession();
    try {
      return await ref
          .read(casClientProvider)
          .requestServiceTicket(session: session, serviceUrl: serviceUrl);
    } on CasSessionExpiredException {
      final renewed = await _ensureActiveSession(forceRefresh: true);
      return ref
          .read(casClientProvider)
          .requestServiceTicket(session: renewed, serviceUrl: serviceUrl);
    }
  }

  /// Authenticates into [serviceUrl] via TGT -> ST exchange, silently renewing
  /// the TGT if expired.
  Future<CasServiceSession> openServiceSession(String serviceUrl) async {
    await _waitForRestore();
    final session = await _ensureActiveSession();
    try {
      return await ref
          .read(casClientProvider)
          .openServiceSession(session: session, serviceUrl: serviceUrl);
    } on CasSessionExpiredException {
      final renewed = await _ensureActiveSession(forceRefresh: true);
      return ref
          .read(casClientProvider)
          .openServiceSession(session: renewed, serviceUrl: serviceUrl);
    }
  }

  Future<CasSession> _ensureActiveSession({bool forceRefresh = false}) async {
    final current = state.session;
    if (!forceRefresh && current != null && !current.isExpired) {
      return current;
    }

    final inFlight = _pendingRenewal;
    if (inFlight != null) {
      return inFlight;
    }

    final future = _renewSessionSilently();
    _pendingRenewal = future;
    try {
      return await future;
    } finally {
      if (identical(_pendingRenewal, future)) {
        _pendingRenewal = null;
      }
    }
  }

  Future<CasSession> _renewSessionSilently() async {
    final store = ref.read(casCredentialStoreProvider);
    final credentials = await store.readCredentials();
    if (credentials == null) {
      await store.clearSession();
      if (ref.mounted) {
        state = state.copyWith(
          clearSession: true,
          hasSavedCredentials: false,
          errorMessage: '请先登录校园身份',
        );
      }
      throw const CasSessionExpiredException('请先登录校园身份');
    }

    try {
      _debugLog('Silently renewing TGT for ${credentials.username}');
      final outcome = await ref
          .read(casClientProvider)
          .login(
            username: credentials.username,
            password: credentials.password,
          );
      await store.saveSession(outcome.session);
      if (ref.mounted) {
        state = state.copyWith(
          session: outcome.session,
          savedUsername: credentials.username,
          hasSavedCredentials: true,
          clearError: true,
        );
      }
      return outcome.session;
    } on CasAuthException catch (exc) {
      await store.clearSession();
      const message = '密码可能已变更，请重新登录';
      _debugLog('Silent TGT renewal failed: ${exc.message}');
      if (ref.mounted) {
        state = state.copyWith(
          clearSession: true,
          hasSavedCredentials: false,
          savedUsername: credentials.username,
          errorMessage: message,
        );
      }
      throw CasAuthException(message, exc);
    }
  }
}
