import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/debug/debug_store.dart';
import 'yimatong_client.dart';
import 'yimatong_codec.dart';
import 'yimatong_models.dart';

const _yimatongUserInfoKey = 'yimatong.user_info';
const _yimatongCardSnapshotKey = 'yimatong.card_snapshot';
const yimatongPreferenceKeys = {_yimatongUserInfoKey, _yimatongCardSnapshotKey};

final yimatongProvider = NotifierProvider<YimatongController, YimatongState>(
  YimatongController.new,
);

class YimatongState {
  const YimatongState({
    this.userInfo,
    this.qrData,
    this.cardSnapshot,
    this.cachedSeed,
    this.token,
    this.isLoading = false,
    this.isRefreshing = false,
    this.overdue = false,
    this.expiryWarning,
    this.errorMessage,
  });

  final YimatongUserInfo? userInfo;
  final YimatongQrData? qrData;

  /// Decoded virtual card payload for the currently displayed QR code.
  final YimatongCardSnapshot? cardSnapshot;

  /// Persisted online-decoded card seed used for offline QR generation.
  final YimatongCardSnapshot? cachedSeed;

  final String? token;
  final bool isLoading;
  final bool isRefreshing;
  final bool overdue;
  final String? expiryWarning;
  final String? errorMessage;

  String get qrText => qrData?.qrCode ?? '';
  bool get isOffline => qrData?.isOffline ?? false;
  bool get hasOfflineCache => cachedSeed?.canGenerateOffline ?? false;

  YimatongState copyWith({
    YimatongUserInfo? userInfo,
    bool clearUserInfo = false,
    YimatongQrData? qrData,
    bool clearQrData = false,
    YimatongCardSnapshot? cardSnapshot,
    bool clearCardSnapshot = false,
    YimatongCardSnapshot? cachedSeed,
    bool clearCachedSeed = false,
    String? token,
    bool clearToken = false,
    bool? isLoading,
    bool? isRefreshing,
    bool? overdue,
    String? expiryWarning,
    bool clearExpiryWarning = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return YimatongState(
      userInfo: clearUserInfo ? null : (userInfo ?? this.userInfo),
      qrData: clearQrData ? null : (qrData ?? this.qrData),
      cardSnapshot: clearCardSnapshot
          ? null
          : (cardSnapshot ?? this.cardSnapshot),
      cachedSeed: clearCachedSeed ? null : (cachedSeed ?? this.cachedSeed),
      token: clearToken ? null : (token ?? this.token),
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      overdue: overdue ?? this.overdue,
      expiryWarning: clearExpiryWarning
          ? null
          : (expiryWarning ?? this.expiryWarning),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages 一码通 authentication, cached card snapshot, online refresh, and
/// offline virtual-card QR code generation.
class YimatongController extends Notifier<YimatongState> {
  static const _expiryAlertMessage =
      '您的校园卡即将过有效期，请持有效证明至校园卡服务中心处理。咨询电话：88018495。';
  static const _overdueAlertMessage =
      '您的校园卡已过有效期，请持有效证明至校园卡服务中心处理。咨询电话：88018495。';

  @override
  YimatongState build() {
    final prefs = ref.watch(appearancePreferencesProvider);
    final cachedInfo = YimatongUserInfo.tryDecode(
      prefs?.getString(_yimatongUserInfoKey),
    );
    final cachedSeed = YimatongCardSnapshot.tryDecode(
      prefs?.getString(_yimatongCardSnapshotKey),
    );
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if ((previous?.isBound ?? false) && !next.isBound) {
        clear();
      }
    });
    return YimatongState(userInfo: cachedInfo, cachedSeed: cachedSeed);
  }

  Future<void> clear() async {
    state = const YimatongState();
    try {
      final prefs = ref.read(appearancePreferencesProvider);
      await prefs?.remove(_yimatongUserInfoKey);
      await prefs?.remove(_yimatongCardSnapshotKey);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }

  bool _syncingBalance = false;

  /// Silently fetches `geteasyuserinfo` to refresh the cached campus card
  /// balance shown on the Home page without triggering error UI or minting a QR.
  Future<void> refreshBalanceSilently() async {
    if (_syncingBalance || state.isLoading || state.isRefreshing) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      return;
    }
    _syncingBalance = true;
    try {
      final client = YimatongClient(ref.read(casClientProvider));
      var token = state.token;
      if (token == null || token.isEmpty) {
        token = await _acquireQrToken(client);
      }

      YimatongUserInfo userInfo;
      try {
        userInfo = await client.fetchUserInfo(token);
      } on CasSessionExpiredException {
        token = await _acquireQrToken(client);
        userInfo = await client.fetchUserInfo(token);
      }

      await _persistUserInfo(userInfo);
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(userInfo: userInfo, token: token);
    } catch (_) {
      // Keep showing cached balance quietly when offline or unavailable.
    } finally {
      _syncingBalance = false;
    }
  }

  /// Fetches the latest live user info and QR code on every page open.
  ///
  /// When the network is unavailable and an offline card seed is cached locally,
  /// automatically generates a fresh offline QR code with the current timestamp.
  Future<void> load() async {
    if (state.isLoading) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '请先在「我的 → 校园身份」登录',
      );
      return;
    }

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearExpiryWarning: true,
    );

    try {
      final client = YimatongClient(ref.read(casClientProvider));
      var token = state.token;
      if (token == null || token.isEmpty) {
        token = await _acquireQrToken(client);
      }

      YimatongUserInfo userInfo;
      try {
        userInfo = await client.fetchUserInfo(token);
      } on CasSessionExpiredException {
        token = await _acquireQrToken(client);
        userInfo = await client.fetchUserInfo(token);
      }

      await _persistUserInfo(userInfo);
      if (!ref.mounted) {
        return;
      }

      final now = DateTime.now();
      if (userInfo.isOverdueAt(now)) {
        state = state.copyWith(
          userInfo: userInfo,
          token: token,
          clearQrData: true,
          clearCardSnapshot: true,
          isLoading: false,
          overdue: true,
          expiryWarning: _overdueAlertMessage,
          clearError: true,
        );
        return;
      }

      final warning = userInfo.isExpiringSoonAt(now)
          ? _expiryAlertMessage
          : null;

      YimatongQrData qrData;
      try {
        qrData = await client.fetchQrCode(token);
      } on CasSessionExpiredException {
        token = await _acquireQrToken(client);
        qrData = await client.fetchQrCode(token);
      }
      if (!ref.mounted) {
        return;
      }

      final decoded = YimatongCardCodec.decode(
        qrData.qrCode,
        knownName: userInfo.accName,
      );
      if (decoded != null && decoded.canGenerateOffline) {
        await _persistCardSnapshot(decoded);
        if (!ref.mounted) {
          return;
        }
      }

      ref
          .read(debugProvider.notifier)
          .log(
            'Yimatong',
            'Loaded live QR for ${userInfo.accName} (${userInfo.accDepName})'
                '${decoded != null ? ' [accNum=${decoded.accNum}]' : ''}',
          );

      state = state.copyWith(
        userInfo: userInfo,
        qrData: qrData,
        cardSnapshot: decoded,
        clearCardSnapshot: decoded == null,
        cachedSeed: decoded ?? state.cachedSeed,
        token: token,
        isLoading: false,
        overdue: false,
        expiryWarning: warning,
        clearExpiryWarning: warning == null,
        clearError: true,
      );
    } on CasException catch (exc) {
      if (_tryOfflineFallback(exc.message, duringLoad: true)) {
        return;
      }
      ref
          .read(debugProvider.notifier)
          .log('Yimatong', 'Load failed: ${exc.message}');
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, errorMessage: exc.message);
      }
    } catch (exc) {
      if (_tryOfflineFallback('$exc', duringLoad: true)) {
        return;
      }
      ref
          .read(debugProvider.notifier)
          .log('Yimatong', 'Unexpected error: $exc');
      if (ref.mounted) {
        state = state.copyWith(isLoading: false, errorMessage: '获取二维码失败');
      }
    }
  }

  /// Refreshes the QR code: fetches online first, or regenerates offline with
  /// an updated Unix timestamp when the network is unavailable.
  Future<void> refreshQrCode() async {
    if (state.isRefreshing || state.isLoading) {
      return;
    }
    if (state.overdue) {
      state = state.copyWith(expiryWarning: _overdueAlertMessage);
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      state = state.copyWith(errorMessage: '请先在「我的 → 校园身份」登录');
      return;
    }

    state = state.copyWith(isRefreshing: true, clearError: true);
    final minSpin = Future<void>.delayed(const Duration(milliseconds: 500));

    try {
      final client = YimatongClient(ref.read(casClientProvider));
      var token = state.token;
      if (token == null || token.isEmpty) {
        token = await _acquireQrToken(client);
      }

      YimatongQrData qrData;
      try {
        qrData = await client.fetchQrCode(token);
      } on CasSessionExpiredException {
        token = await _acquireQrToken(client);
        qrData = await client.fetchQrCode(token);
      }

      final decoded = YimatongCardCodec.decode(
        qrData.qrCode,
        knownName: state.userInfo?.accName,
      );
      if (decoded != null && decoded.canGenerateOffline) {
        await _persistCardSnapshot(decoded);
      }

      await minSpin;
      if (!ref.mounted) {
        return;
      }

      state = state.copyWith(
        qrData: qrData,
        cardSnapshot: decoded,
        clearCardSnapshot: decoded == null,
        cachedSeed: decoded ?? state.cachedSeed,
        token: token,
        isRefreshing: false,
        clearError: true,
      );
    } on CasException catch (exc) {
      await minSpin;
      if (_tryOfflineFallback(exc.message, duringLoad: false)) {
        return;
      }
      if (ref.mounted) {
        state = state.copyWith(isRefreshing: false, errorMessage: exc.message);
      }
    } catch (exc) {
      await minSpin;
      if (_tryOfflineFallback('$exc', duringLoad: false)) {
        return;
      }
      if (ref.mounted) {
        state = state.copyWith(isRefreshing: false, errorMessage: '获取二维码失败');
      }
    }
  }

  /// Generates a fresh offline QR code when a cached seed exists and the card
  /// has not expired. Returns `true` when fallback succeeded.
  bool _tryOfflineFallback(String reason, {required bool duringLoad}) {
    final seed = state.cachedSeed;
    if (seed == null || !seed.canGenerateOffline) {
      return false;
    }
    final now = DateTime.now();
    final info = state.userInfo;
    if (info != null && info.isOverdueAt(now)) {
      if (ref.mounted) {
        state = state.copyWith(
          isLoading: duringLoad ? false : state.isLoading,
          isRefreshing: duringLoad ? state.isRefreshing : false,
          overdue: true,
          clearQrData: true,
          expiryWarning: _overdueAlertMessage,
          clearError: true,
        );
      }
      return true;
    }

    final generated = YimatongCardCodec.encodeOffline(seed, now: now);
    final warning = (info != null && info.isExpiringSoonAt(now))
        ? _expiryAlertMessage
        : null;
    final resolvedInfo =
        info ??
        YimatongUserInfo(
          accName: generated.accName,
          perCode: generated.percode,
          accDepName: '',
        );

    ref
        .read(debugProvider.notifier)
        .log(
          'Yimatong',
          'Offline QR generated (ts=${generated.unixTime}, reason=$reason)',
        );

    if (ref.mounted) {
      state = state.copyWith(
        userInfo: resolvedInfo,
        qrData: YimatongQrData(
          qrCode: generated.rawQrCode,
          fetchedAt: now,
          cardAccNum: generated.cardAccNum,
          authNum: generated.authNum,
          isOffline: true,
        ),
        cardSnapshot: generated,
        isLoading: duringLoad ? false : state.isLoading,
        isRefreshing: duringLoad ? state.isRefreshing : false,
        overdue: false,
        expiryWarning: warning,
        clearExpiryWarning: warning == null,
        clearError: true,
      );
    }
    return true;
  }

  Future<String> _acquireQrToken(YimatongClient client) async {
    final iappddSession = await ref
        .read(casAuthProvider.notifier)
        .openServiceSession(client.iappddServiceUrl);
    final accessToken = YimatongClient.extractAccessToken(
      iappddSession.initialAuth.body,
    );
    if (accessToken == null) {
      throw const CasException('未能从爱城院获取一码通凭证');
    }
    return client.exchangeForQrToken(accessToken);
  }

  Future<void> _persistUserInfo(YimatongUserInfo info) async {
    try {
      await ref
          .read(appearancePreferencesProvider)
          ?.setString(_yimatongUserInfoKey, info.encode());
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }

  Future<void> _persistCardSnapshot(YimatongCardSnapshot snapshot) async {
    try {
      await ref
          .read(appearancePreferencesProvider)
          ?.setString(_yimatongCardSnapshotKey, snapshot.encode());
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }
}
