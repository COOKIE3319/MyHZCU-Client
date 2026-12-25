import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/debug/debug_store.dart';
import '../../core/profile/student_profile_store.dart';
import '../user_info/user_info_controller.dart';
import 'dorm_lock_ble.dart';
import 'dorm_lock_client.dart';
import 'dorm_lock_models.dart';
import 'dorm_lock_protocol.dart';
import 'dorm_lock_store.dart';

enum DormLockPhase {
  idle,
  scanning,
  connecting,
  unlocking,
  unlocked,
  closing,
  closed,
  error,
}

class DormLockState {
  const DormLockState({
    this.keys = const [],
    this.activeKeyId,
    this.phase = DormLockPhase.idle,
    this.isSyncingKeys = false,
    this.countdownSeconds = 0,
    this.holdSeconds = 5,
    this.statusMessage,
    this.errorMessage,
    this.devLogs = const [],
  });

  final List<DormLockKey> keys;
  final String? activeKeyId;
  final DormLockPhase phase;
  final bool isSyncingKeys;
  final int countdownSeconds;
  final int holdSeconds;
  final String? statusMessage;
  final String? errorMessage;
  final List<String> devLogs;

  DormLockKey? get activeKey {
    if (keys.isEmpty) {
      return null;
    }
    if (activeKeyId != null) {
      for (final k in keys) {
        if (k.keyId == activeKeyId) {
          return k;
        }
      }
    }
    return keys.first;
  }

  bool get isBusy =>
      phase == DormLockPhase.scanning ||
      phase == DormLockPhase.connecting ||
      phase == DormLockPhase.unlocking ||
      phase == DormLockPhase.unlocked ||
      phase == DormLockPhase.closing;

  DormLockState copyWith({
    List<DormLockKey>? keys,
    String? activeKeyId,
    bool clearActiveKeyId = false,
    DormLockPhase? phase,
    bool? isSyncingKeys,
    int? countdownSeconds,
    int? holdSeconds,
    String? statusMessage,
    bool clearStatus = false,
    String? errorMessage,
    bool clearError = false,
    List<String>? devLogs,
  }) {
    return DormLockState(
      keys: keys ?? this.keys,
      activeKeyId: clearActiveKeyId ? null : (activeKeyId ?? this.activeKeyId),
      phase: phase ?? this.phase,
      isSyncingKeys: isSyncingKeys ?? this.isSyncingKeys,
      countdownSeconds: countdownSeconds ?? this.countdownSeconds,
      holdSeconds: holdSeconds ?? this.holdSeconds,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      devLogs: devLogs ?? this.devLogs,
    );
  }
}

final dormLockProvider = NotifierProvider<DormLockController, DormLockState>(
  DormLockController.new,
);

class _UnlockCancelledException implements Exception {
  const _UnlockCancelledException();
}

/// Coordinates encrypted key caching, automatic phone-based key pulling via
/// [studentProfileProvider], on-demand BLE permissions, and the unlock/auto-close
/// handshake.
class DormLockController extends Notifier<DormLockState> {
  int _seq = 0;
  int _operationId = 0;
  bool _restored = false;
  Timer? _resetTimer;
  Completer<void>? _activeCancel;
  Future<void>? _pendingCleanup;
  bool _lockCurrentlyOpen = false;
  Uint8List? _openToken;
  DormLockKey? _openKey;

  @override
  DormLockState build() {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if ((previous?.isBound ?? false) && !next.isBound) {
        clearAll();
      }
    });
    final ble = ref.read(dormLockBleProvider);
    ref.onDispose(() {
      _resetTimer?.cancel();
      _operationId++;
      final cancel = _activeCancel;
      _activeCancel = null;
      _lockCurrentlyOpen = false;
      _openToken = null;
      _openKey = null;
      if (cancel != null && !cancel.isCompleted) {
        cancel.complete();
        unawaited(ble.disconnect());
      }
    });
    _restoreCachedKeys();
    return const DormLockState();
  }

  int _nextSeq() {
    _seq = (_seq + 1) & 0xFFFF;
    if (_seq == 0) {
      _seq = 1;
    }
    return _seq;
  }

  Future<void> _restoreCachedKeys() async {
    final store = ref.read(dormLockKeyStoreProvider);
    final keys = await store.readKeys();
    final activeId = await store.readActiveKeyId();
    _restored = true;
    if (!ref.mounted) {
      return;
    }
    if (keys.isNotEmpty) {
      state = state.copyWith(
        keys: keys,
        activeKeyId: activeId ?? keys.first.keyId,
      );
    }
  }

  Future<void> clearAll() async {
    _resetTimer?.cancel();
    _abortActiveUnlock(reason: '退出登录');
    state = const DormLockState();
    await ref.read(dormLockKeyStoreProvider).clearAll();
  }

  void selectKey(String keyId) {
    final currentId = state.activeKey?.keyId;
    if (keyId == currentId) {
      return;
    }
    _resetTimer?.cancel();
    if (state.isBusy || _activeCancel != null) {
      _abortActiveUnlock(reason: '切换门锁');
    }
    state = state.copyWith(
      activeKeyId: keyId,
      phase: DormLockPhase.idle,
      countdownSeconds: 0,
      clearStatus: true,
      clearError: true,
    );
    ref.read(dormLockKeyStoreProvider).saveActiveKeyId(keyId);
  }

  void _abortActiveUnlock({required String reason}) {
    final cancel = _activeCancel;
    final wasOpen = _lockCurrentlyOpen;
    final openToken = _openToken;
    final openKey = _openKey;

    _operationId++;
    _activeCancel = null;
    _lockCurrentlyOpen = false;
    _openToken = null;
    _openKey = null;

    if (cancel != null && !cancel.isCompleted) {
      cancel.complete();
    }
    if (cancel == null && !wasOpen) {
      return;
    }

    _log('已中止旧门锁开锁（$reason）');
    final ble = ref.read(dormLockBleProvider);
    final previousCleanup = _pendingCleanup;
    _pendingCleanup = _runAbortCleanup(
      ble: ble,
      previousCleanup: previousCleanup,
      wasOpen: wasOpen,
      openToken: openToken,
      openKey: openKey,
    );
  }

  Future<void> _runAbortCleanup({
    required DormLockBleTransport ble,
    required Future<void>? previousCleanup,
    required bool wasOpen,
    required Uint8List? openToken,
    required DormLockKey? openKey,
  }) async {
    if (previousCleanup != null) {
      try {
        await previousCleanup;
      } catch (_) {}
    }
    if (wasOpen && openToken != null && openKey != null) {
      try {
        final closeReq = DormLockProtocol.buildLockActionReq(
          token: openToken,
          key: openKey,
          seq: _nextSeq(),
          action: DormLockProtocol.actionClose,
        );
        for (var i = 0; i < closeReq.length; i += 20) {
          final end = math.min(i + 20, closeReq.length);
          await ble.writeChunk(Uint8List.sublistView(closeReq, i, end));
        }
      } catch (_) {
        // Best-effort close before releasing GATT.
      }
    }
    try {
      await ble.disconnect();
    } catch (_) {
      // Best-effort BLE disconnect.
    }
  }

  Future<T> _raceCancel<T>(Future<T> future, Completer<void> cancel) {
    if (cancel.isCompleted) {
      // Suppress unhandled errors from the abandoned future.
      unawaited(future.then<void>((_) {}, onError: (Object _) {}));
      return Future<T>.error(const _UnlockCancelledException());
    }
    final completer = Completer<T>();
    cancel.future.then((_) {
      if (!completer.isCompleted) {
        completer.completeError(const _UnlockCancelledException());
      }
    });
    future.then(
      (value) {
        if (!completer.isCompleted) {
          completer.complete(value);
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!completer.isCompleted) {
          completer.completeError(error, stack);
        }
      },
    );
    return completer.future;
  }

  void _checkActive(int opId, Completer<void> cancel) {
    if (!ref.mounted || _operationId != opId || cancel.isCompleted) {
      throw const _UnlockCancelledException();
    }
  }

  void setHoldSeconds(int seconds) {
    state = state.copyWith(holdSeconds: seconds.clamp(1, 60));
  }

  /// Ensures dormitory keys are loaded: uses local encrypted cache when present
  /// unless [forceRefresh] is true, and automatically pulls phone from
  /// [studentProfileProvider] (syncing `userInfoProvider` if needed).
  Future<void> ensureKeys({bool forceRefresh = false}) async {
    if (!_restored) {
      await _restoreCachedKeys();
    }
    if (!ref.mounted) {
      return;
    }
    if (!forceRefresh && state.keys.isNotEmpty) {
      return;
    }
    await refreshKeys();
  }

  /// Quietly restores cached keys and (if a phone number is already known and
  /// no keys are cached yet) fetches keys in the background without surfacing
  /// error banners on the Home screen.
  Future<void> ensureKeysSilently() async {
    if (!_restored) {
      await _restoreCachedKeys();
    }
    if (!ref.mounted || state.keys.isNotEmpty || state.isSyncingKeys) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      return;
    }
    final profile =
        ref.read(studentProfileProvider) ??
        await ref.read(studentProfileStoreProvider).readProfile();
    if (!ref.mounted || profile == null) {
      return;
    }
    final dorm = '${profile.dormBuilding}${profile.dormRoom}';
    if (isCardOnlyDorm(dorm)) {
      return;
    }
    final phone = profile.phone.trim();
    if (phone.isEmpty) {
      return;
    }
    try {
      final client = DormLockClient(ref.read(casClientProvider));
      final keys = await client.fetchKeys(phone);
      if (!ref.mounted || keys.isEmpty) {
        return;
      }
      final activeId = keys.first.keyId;
      final store = ref.read(dormLockKeyStoreProvider);
      await store.saveKeys(keys);
      await store.saveActiveKeyId(activeId);
      if (ref.mounted) {
        state = state.copyWith(keys: keys, activeKeyId: activeId);
      }
    } catch (_) {
      // Quietly ignore background sync errors on the Home screen.
    }
  }

  /// Returns `true` for dormitories (成均 / 云栖) that do not have BLE locks
  /// and use campus card / 一码通 instead.
  static bool isCardOnlyDorm(String? roomOrBuilding) {
    final text = roomOrBuilding?.trim() ?? '';
    return text.contains('成均') || text.contains('云栖');
  }

  Future<void> refreshKeys() async {
    if (state.isSyncingKeys) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      state = state.copyWith(errorMessage: '请先在「我的 → 校园身份」登录');
      return;
    }

    state = state.copyWith(isSyncingKeys: true, clearError: true);
    try {
      var phone = ref.read(studentProfileProvider)?.phone.trim() ?? '';
      if (phone.isEmpty) {
        final stored = await ref
            .read(studentProfileStoreProvider)
            .readProfile();
        phone = stored?.phone.trim() ?? '';
      }
      if (phone.isEmpty) {
        _log('未缓存手机号，先同步个人信息');
        await ref.read(userInfoProvider.notifier).load(silentRefresh: true);
        if (!ref.mounted) {
          return;
        }
        phone = ref.read(studentProfileProvider)?.phone.trim() ?? '';
      }
      if (phone.isEmpty) {
        throw const CasException('未获取到手机号，请先打开「我的信息」');
      }

      _log('拉取钥匙 ($phone)...');
      final client = DormLockClient(ref.read(casClientProvider));
      final keys = await client.fetchKeys(phone);
      if (!ref.mounted) {
        return;
      }

      final activeId = keys.any((k) => k.keyId == state.activeKeyId)
          ? state.activeKeyId
          : keys.first.keyId;

      final store = ref.read(dormLockKeyStoreProvider);
      await store.saveKeys(keys);
      await store.saveActiveKeyId(activeId);

      _log('已同步 ${keys.length} 把钥匙 (${keys.first.displayName})');
      if (ref.mounted) {
        state = state.copyWith(
          keys: keys,
          activeKeyId: activeId,
          isSyncingKeys: false,
          clearError: true,
        );
      }
    } on CasException catch (exc) {
      _log('钥匙拉取失败: ${exc.message}');
      if (ref.mounted) {
        state = state.copyWith(isSyncingKeys: false, errorMessage: exc.message);
      }
    } catch (exc) {
      _log('钥匙拉取异常: $exc');
      if (ref.mounted) {
        state = state.copyWith(
          isSyncingKeys: false,
          errorMessage: '获取钥匙失败，请检查网络',
        );
      }
    }
  }

  /// Requests Bluetooth permissions on demand and runs the full BLE unlock ->
  /// countdown -> auto-close handshake.
  Future<void> unlock({Duration? stepDelayOverride}) async {
    if (state.isBusy) {
      return;
    }
    _resetTimer?.cancel();

    var key = state.activeKey;
    if (key == null) {
      await ensureKeys(forceRefresh: true);
      if (!ref.mounted) {
        return;
      }
      key = state.activeKey;
      if (key == null) {
        state = state.copyWith(
          phase: DormLockPhase.error,
          statusMessage: state.errorMessage ?? '暂无可用钥匙',
        );
        _scheduleResetToIdle();
        return;
      }
    }

    if (!key.isValid) {
      state = state.copyWith(
        phase: DormLockPhase.error,
        statusMessage: '钥匙数据不完整，请刷新',
      );
      _scheduleResetToIdle();
      return;
    }

    final ble = ref.read(dormLockBleProvider);
    if (!ble.isSupported) {
      state = state.copyWith(
        phase: DormLockPhase.error,
        statusMessage: '当前设备暂不支持蓝牙开锁',
      );
      _scheduleResetToIdle();
      return;
    }

    final opId = ++_operationId;
    final cancel = Completer<void>();
    _activeCancel = cancel;
    _lockCurrentlyOpen = false;
    _openToken = null;
    _openKey = null;

    state = state.copyWith(
      phase: DormLockPhase.scanning,
      statusMessage: '正在搜索门锁...',
      clearError: true,
    );

    StreamSubscription<Uint8List>? notifySub;
    try {
      // Ensure any previously cancelled BLE scan/GATT session has finished
      // releasing native resources before starting the new lock's scan.
      final cleanup = _pendingCleanup;
      if (cleanup != null) {
        await _raceCancel(cleanup, cancel);
        _checkActive(opId, cancel);
      }

      // Request runtime Bluetooth permissions only on unlock attempt.
      final granted = await _raceCancel(ble.ensurePermissions(), cancel);
      _checkActive(opId, cancel);
      if (!granted) {
        throw const DormLockBleException('需要蓝牙权限才能开锁');
      }

      final targetName = DormLockProtocol.normalizeDeviceName(key.bluetoothId);
      _log('扫描目标: $targetName');
      final device = await _raceCancel(ble.scanForLock(targetName), cancel);
      _checkActive(opId, cancel);
      _log('已发现: ${device.name} [${device.address}]');

      state = state.copyWith(
        phase: DormLockPhase.connecting,
        statusMessage: '正在连接...',
      );
      await _raceCancel(ble.connect(device.address), cancel);
      _checkActive(opId, cancel);
      _log('GATT 已连接');

      final uuidCandidates = DormLockProtocol.uuidCandidatesForName(
        device.name,
      );
      var subscribed = false;
      for (final candidate in uuidCandidates) {
        _checkActive(opId, cancel);
        try {
          await _raceCancel(
            ble.discoverAndSubscribe(
              serviceUuid: candidate.service,
              writeUuid: candidate.write,
              readUuid: candidate.read,
            ),
            cancel,
          );
          _checkActive(opId, cancel);
          _log(
            '已订阅服务 ${candidate.family} (${candidate.service.substring(0, 8)})',
          );
          subscribed = true;
          break;
        } on _UnlockCancelledException {
          rethrow;
        } catch (_) {
          // Try fallback PCB family UUID set.
        }
      }
      if (!subscribed) {
        throw const DormLockBleException('未找到兼容的门锁蓝牙服务');
      }

      await _raceCancel(
        Future<void>.delayed(
          stepDelayOverride ?? const Duration(milliseconds: 380),
        ),
        cancel,
      );
      _checkActive(opId, cancel);

      var rxBuf = Uint8List(0);
      final waiters = <int, List<Completer<Uint8List>>>{};
      notifySub = ble.notifications.listen((chunk) {
        final merged = Uint8List(rxBuf.length + chunk.length);
        merged.setRange(0, rxBuf.length, rxBuf);
        merged.setRange(rxBuf.length, merged.length, chunk);
        final extracted = DormLockProtocol.extractFrames(merged);
        rxBuf = extracted.rest;
        for (final frame in extracted.frames) {
          final cmdId = DormLockProtocol.frameCommandId(frame);
          final list = waiters[cmdId];
          if (list != null && list.isNotEmpty) {
            final completer = list.removeAt(0);
            if (list.isEmpty) {
              waiters.remove(cmdId);
            }
            if (!completer.isCompleted) {
              completer.complete(frame);
            }
          }
        }
      });

      Future<Uint8List> waitCmd(int cmdId, Duration timeout) {
        final completer = Completer<Uint8List>();
        waiters.putIfAbsent(cmdId, () => []).add(completer);
        return _raceCancel(
          completer.future.timeout(
            timeout,
            onTimeout: () {
              waiters[cmdId]?.remove(completer);
              throw TimeoutException(
                'cmd 0x${cmdId.toRadixString(16)} timeout',
              );
            },
          ),
          cancel,
        );
      }

      Future<void> writePacket(Uint8List packet) async {
        for (var i = 0; i < packet.length; i += 20) {
          _checkActive(opId, cancel);
          final end = math.min(i + 20, packet.length);
          await _raceCancel(
            ble.writeChunk(Uint8List.sublistView(packet, i, end)),
            cancel,
          );
          if (end < packet.length) {
            await _raceCancel(
              Future<void>.delayed(
                stepDelayOverride ?? const Duration(milliseconds: 30),
              ),
              cancel,
            );
          }
        }
      }

      state = state.copyWith(
        phase: DormLockPhase.unlocking,
        statusMessage: '正在开锁...',
      );

      // Step 1: Request challenge Token (up to 4 attempts).
      Uint8List? tokenFrame;
      for (var attempt = 1; attempt <= 4; attempt++) {
        _checkActive(opId, cancel);
        _log('请求 Token ($attempt/4)');
        final req = DormLockProtocol.buildGetTokenReq(_nextSeq());
        final waiter = waitCmd(
          DormLockProtocol.cmdGetTokenResp,
          Duration(milliseconds: attempt == 1 ? 6500 : 4200),
        );
        await writePacket(req);
        try {
          tokenFrame = await waiter;
          break;
        } on TimeoutException {
          if (attempt == 4) {
            throw const DormLockBleException('门锁无响应，请靠近后重试');
          }
          await _raceCancel(
            Future<void>.delayed(
              stepDelayOverride ?? const Duration(milliseconds: 260),
            ),
            cancel,
          );
        }
      }

      _checkActive(opId, cancel);
      final tokenStatus = DormLockProtocol.frameStatusCode(tokenFrame!);
      if (tokenStatus != 0) {
        throw DormLockBleException(
          '门锁握手失败 (0x${tokenStatus.toRadixString(16).toUpperCase()})',
        );
      }
      if (tokenFrame.length < 28) {
        throw const DormLockBleException('门锁令牌格式异常');
      }
      final token = Uint8List.fromList(tokenFrame.sublist(12, 28));
      _log('Token 已就绪');

      // Step 2: Send Open command.
      final openReq = DormLockProtocol.buildLockActionReq(
        token: token,
        key: key,
        seq: _nextSeq(),
        action: DormLockProtocol.actionOpen,
      );
      final openWaiter = waitCmd(
        DormLockProtocol.cmdLockActionResp,
        const Duration(seconds: 5),
      );
      await writePacket(openReq);
      final openFrame = await openWaiter.catchError(
        (Object _) => Uint8List(0),
        test: (error) => error is! _UnlockCancelledException,
      );
      _checkActive(opId, cancel);
      if (openFrame.length < 12) {
        throw const DormLockBleException('未收到开锁确认');
      }
      final openStatus = DormLockProtocol.frameStatusCode(openFrame);
      if (openStatus != 0) {
        final hint = openStatus == 0x0009
            ? '钥匙已失效，请刷新钥匙'
            : '开锁失败 (0x${openStatus.toRadixString(16).toUpperCase()})';
        throw DormLockBleException(hint);
      }

      _lockCurrentlyOpen = true;
      _openToken = token;
      _openKey = key;
      _log('开锁成功');
      HapticFeedback.mediumImpact();

      // Step 3: Countdown before auto-close.
      final holdSecs = state.holdSeconds;
      final tickDuration = stepDelayOverride ?? const Duration(seconds: 1);
      for (var remain = holdSecs; remain > 0; remain--) {
        _checkActive(opId, cancel);
        state = state.copyWith(
          phase: DormLockPhase.unlocked,
          countdownSeconds: remain,
          statusMessage: '已开锁',
        );
        await _raceCancel(Future<void>.delayed(tickDuration), cancel);
      }

      // Step 4: Auto-close command.
      _checkActive(opId, cancel);
      _lockCurrentlyOpen = false;
      state = state.copyWith(
        phase: DormLockPhase.closing,
        countdownSeconds: 0,
        statusMessage: '正在关锁...',
      );
      final closeReq = DormLockProtocol.buildLockActionReq(
        token: token,
        key: key,
        seq: _nextSeq(),
        action: DormLockProtocol.actionClose,
      );
      final closeWaiter = waitCmd(
        DormLockProtocol.cmdLockActionResp,
        const Duration(seconds: 5),
      );
      await writePacket(closeReq);
      final closeFrame = await closeWaiter.catchError(
        (Object _) => Uint8List(0),
        test: (error) => error is! _UnlockCancelledException,
      );
      _checkActive(opId, cancel);
      if (closeFrame.length >= 12 &&
          DormLockProtocol.frameStatusCode(closeFrame) == 0) {
        _log('自动关锁成功');
        if (ref.mounted) {
          state = state.copyWith(
            phase: DormLockPhase.closed,
            statusMessage: '已关锁',
          );
        }
      } else {
        _log('自动关锁未确认');
        if (ref.mounted) {
          state = state.copyWith(
            phase: DormLockPhase.closed,
            statusMessage: '已关锁',
          );
        }
      }
      _scheduleResetToIdle();
    } on _UnlockCancelledException {
      // State and BLE cleanup are already handled by `_abortActiveUnlock`.
    } on DormLockBleException catch (exc) {
      if (_operationId == opId && ref.mounted) {
        _log('BLE 错误: ${exc.message}');
        state = state.copyWith(
          phase: DormLockPhase.error,
          statusMessage: exc.message,
          errorMessage: exc.message,
        );
        _scheduleResetToIdle();
      }
    } catch (exc) {
      if (_operationId == opId && ref.mounted) {
        _log('开锁异常: $exc');
        state = state.copyWith(
          phase: DormLockPhase.error,
          statusMessage: '开锁失败，请重试',
          errorMessage: '$exc',
        );
        _scheduleResetToIdle();
      }
    } finally {
      await notifySub?.cancel();
      if (_operationId == opId) {
        _activeCancel = null;
        _lockCurrentlyOpen = false;
        _openToken = null;
        _openKey = null;
        await ble.disconnect();
      }
    }
  }

  void _scheduleResetToIdle() {
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(seconds: 3), () {
      if (ref.mounted && !state.isBusy) {
        state = state.copyWith(
          phase: DormLockPhase.idle,
          countdownSeconds: 0,
          clearStatus: true,
        );
      }
    });
  }

  void _log(String msg) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    ref.read(debugProvider.notifier).log('DormLock', msg);
    if (ref.mounted) {
      final next = ['[$ts] $msg', ...state.devLogs];
      state = state.copyWith(
        devLogs: next.length > 20 ? next.sublist(0, 20) : next,
      );
    }
  }
}
