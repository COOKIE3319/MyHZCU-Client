import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_hzcu/src/app/app.dart';
import 'package:my_hzcu/src/app/theme.dart';
import 'package:my_hzcu/src/core/auth/cas_client.dart';
import 'package:my_hzcu/src/core/auth/cas_controller.dart';
import 'package:my_hzcu/src/core/auth/cas_credential_store.dart';
import 'package:my_hzcu/src/core/auth/cas_http.dart';
import 'package:my_hzcu/src/core/auth/cas_models.dart';
import 'package:my_hzcu/src/core/profile/student_profile.dart';
import 'package:my_hzcu/src/core/profile/student_profile_store.dart';
import 'package:my_hzcu/src/features/dorm_lock/dorm_lock_ble.dart';
import 'package:my_hzcu/src/features/dorm_lock/dorm_lock_controller.dart';
import 'package:my_hzcu/src/features/dorm_lock/dorm_lock_models.dart';
import 'package:my_hzcu/src/features/dorm_lock/dorm_lock_protocol.dart';
import 'package:my_hzcu/src/features/dorm_lock/dorm_lock_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemPrefs extends Fake implements SharedPreferencesWithCache {
  final _map = <String, Object>{};

  @override
  String? getString(String key) => _map[key] as String?;

  @override
  Future<void> setString(String key, String value) async {
    _map[key] = value;
  }

  @override
  bool? getBool(String key) => _map[key] as bool?;

  @override
  Future<void> setBool(String key, bool value) async {
    _map[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _map.remove(key);
  }
}

class _FakeHttpTransport implements CasHttpTransport {
  _FakeHttpTransport(this._handler);

  final CasHttpResponse Function(CasHttpRequest req) _handler;

  @override
  bool get isSupported => true;

  @override
  Future<CasHttpResponse> send(CasHttpRequest request) async =>
      _handler(request);

  @override
  void close() {}
}

class _FakeBleTransport implements DormLockBleTransport {
  final _notifyController = StreamController<Uint8List>.broadcast();
  final writtenPackets = <Uint8List>[];
  var _txAssemble = Uint8List(0);

  int ensurePermissionsCalls = 0;
  int scanCalls = 0;
  int disconnectCalls = 0;
  String? lastScannedTarget;

  @override
  bool get isSupported => true;

  @override
  Future<bool> ensurePermissions() async {
    ensurePermissionsCalls++;
    return true;
  }

  @override
  Future<BleScannedDevice> scanForLock(
    String targetNormalizedName, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    scanCalls++;
    lastScannedTarget = targetNormalizedName;
    return BleScannedDevice(
      address: 'AA:BB:CC:DD:EE:FF',
      name: targetNormalizedName,
    );
  }

  @override
  Future<void> connect(String address) async {}

  @override
  Future<void> discoverAndSubscribe({
    required String serviceUuid,
    required String writeUuid,
    required String readUuid,
  }) async {}

  @override
  Future<void> writeChunk(Uint8List data) async {
    final merged = Uint8List(_txAssemble.length + data.length);
    merged.setRange(0, _txAssemble.length, _txAssemble);
    merged.setRange(_txAssemble.length, merged.length, data);
    final extracted = DormLockProtocol.extractFrames(merged);
    _txAssemble = extracted.rest;

    for (final frame in extracted.frames) {
      expect(DormLockProtocol.verifyFrame(frame), isTrue);
      writtenPackets.add(frame);
      final cmdId = DormLockProtocol.frameCommandId(frame);
      if (cmdId == DormLockProtocol.cmdGetToken) {
        // Reply with 0xF001: status=0x0000 + 16-byte challenge token
        final payload = Uint8List(18);
        for (var i = 0; i < 16; i++) {
          payload[2 + i] = i + 1;
        }
        final resp = DormLockProtocol.pack(
          DormLockProtocol.cmdGetTokenResp,
          1,
          payload,
        );
        // Fragment across two BLE chunks to verify reassembly.
        _notifyController.add(Uint8List.sublistView(resp, 0, 12));
        _notifyController.add(Uint8List.sublistView(resp, 12));
      } else if (cmdId == DormLockProtocol.cmdLockAction) {
        // Reply with 0xF00D: status=0x0000
        final resp = DormLockProtocol.pack(
          DormLockProtocol.cmdLockActionResp,
          2,
          Uint8List(2),
        );
        _notifyController.add(resp);
      }
    }
  }

  @override
  Stream<Uint8List> get notifications => _notifyController.stream;

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }

  void dispose() {
    _notifyController.close();
  }
}

void main() {
  group('DormLockProtocol', () {
    test('MD5, CRC-16, frame packing, and open-lock payload match spec', () {
      expect(
        DormLockProtocol.bytesToHex(
          DormLockProtocol.md5(Uint8List.fromList(utf8.encode('abc'))),
        ),
        '900150983cd24fb0d6963f7d28e17f72',
      );

      final tokenReq = DormLockProtocol.buildGetTokenReq(1);
      expect(tokenReq.length, 12);
      expect(tokenReq.sublist(0, 4), [0xAA, 0x11, 0x77, 0xDD]);
      expect(DormLockProtocol.verifyFrame(tokenReq), isTrue);
      expect(DormLockProtocol.frameCommandId(tokenReq), 0x0001);

      const newFwKey = DormLockKey(
        keyId: '00112233445566778899aabbccddeeff',
        bluetoothId: 'BLELOCK1234567890AB',
        name: '问源1-101',
        loginName: '13800138000',
        createTime: '2026031516',
        expireTime: '2027060116',
        hardVersion: '2.1.xy.N14.210315',
      );
      final token = Uint8List.fromList(List.generate(16, (i) => i + 1));
      final openReq = DormLockProtocol.buildLockActionReq(
        token: token,
        key: newFwKey,
        seq: 2,
        action: DormLockProtocol.actionOpen,
      );
      // 10 header + 140 payload + 2 CRC = 152 bytes for new firmware
      expect(openReq.length, 152);
      expect(DormLockProtocol.verifyFrame(openReq), isTrue);
      expect(DormLockProtocol.frameCommandId(openReq), 0x000D);

      const oldFwKey = DormLockKey(
        keyId: '00112233445566778899aabbccddeeff',
        bluetoothId: 'BLELOCK1234567890AB',
        name: '问源1-101',
        loginName: '13800138000',
        createTime: '2026031516',
        expireTime: '2027060116',
        hardVersion: '2.1.xy.N14.200101',
      );
      final legacyReq = DormLockProtocol.buildLockActionReq(
        token: token,
        key: oldFwKey,
        seq: 3,
      );
      // 10 header + 83 payload + 2 CRC = 95 bytes for legacy firmware
      expect(legacyReq.length, 95);
      expect(DormLockProtocol.verifyFrame(legacyReq), isTrue);

      expect(
        DormLockProtocol.normalizeDeviceName('bldlock1234'),
        'BLELOCK1234',
      );
      expect(
        DormLockProtocol.uuidCandidatesForName('TMC_1234').first.family,
        'ZG',
      );
      expect(
        DormLockProtocol.uuidCandidatesForName('BLELOCK1234').first.family,
        'TI',
      );
    });
  });

  group('DormLockPage & DormLockController end-to-end flow', () {
    testWidgets('使用已保存手机号拉取钥匙、首次点击开锁申请蓝牙权限并完成开锁关锁握手', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final casStore = MemoryCasCredentialStore();
      await casStore.saveCredentials(
        const CasCredentials(username: '32300001', password: 'pw'),
      );
      await casStore.saveSession(
        CasSession(
          username: '32300001',
          tgcCookieName: 'CASTGC',
          tgcValue: 'TGT-dorm-1',
          issuedAt: DateTime.now(),
          expiresAt: DateTime.now().add(const Duration(hours: 8)),
        ),
      );

      final profileStore = MemoryStudentProfileStore();
      await profileStore.saveProfile(
        const StudentProfile(
          studentId: '32300001',
          name: '测试同学',
          phone: '13800138000',
        ),
      );

      final lockStore = MemoryDormLockKeyStore();
      final ble = _FakeBleTransport();
      addTearDown(ble.dispose);

      String? loggedInPhone;
      final http = _FakeHttpTransport((req) {
        if (req.uri.path.endsWith('AppUser!appLogin.do')) {
          final map = jsonDecode(req.body ?? '{}') as Map;
          loggedInPhone = map['loginname'] as String?;
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            setCookies: const ['JSESSIONID=CSMY-SID-1; Path=/csmy'],
            body: jsonEncode({
              'result': 'success',
              'sessionId': 'CSMY-SID-1',
              'appinfo': {'roomcode': '问源1-101'},
            }),
          );
        }
        if (req.uri.path.endsWith('AppLockGrant!appPullDownKeyInfoList.do')) {
          expect(req.headers['Cookie'], 'JSESSIONID=CSMY-SID-1');
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'result': 'success',
              'list': [
                {
                  'keyid': '00112233445566778899aabbccddeeff',
                  'bluetoothid': 'BLELOCKB988CD88F7D8',
                  'name': '问源1-101',
                  'loginname': '13800138000',
                  'createtime': '2026031516',
                  'expiretime': '2027060116',
                  'hardversion': '2.1.xy.N14.210315',
                },
              ],
            }),
          );
        }
        // Ignore unrelated home background balance sync in this test.
        throw const CasNetworkException('ignored in dorm lock test');
      });

      final container = ProviderContainer(
        overrides: [
          appearancePreferencesProvider.overrideWithValue(_MemPrefs()),
          casCredentialStoreProvider.overrideWithValue(casStore),
          studentProfileStoreProvider.overrideWithValue(profileStore),
          dormLockKeyStoreProvider.overrideWithValue(lockStore),
          dormLockBleProvider.overrideWithValue(ble),
          casClientProvider.overrideWithValue(CasClient(transport: http)),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MyHzcuApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Home card shows room + 一键开锁 button after silent key sync.
      expect(find.text('寝室 问源1-101'), findsOneWidget);
      expect(find.text('一键开锁'), findsOneWidget);

      // Open 「寝室门锁」 by tapping the Home Dorm card.
      await tester.tap(find.text('寝室 问源1-101'));
      await tester.pumpAndSettle();

      // Keys were fetched automatically using saved phone, and BLE permissions
      // have NOT been requested yet before tapping 「开锁」.
      expect(loggedInPhone, '13800138000');
      expect(ble.ensurePermissionsCalls, 0);
      expect(find.text('我的钥匙'), findsOneWidget);
      expect(find.text('问源1-101'), findsOneWidget);
      expect(find.text('开锁'), findsOneWidget);
      expect(find.textContaining('成均、云栖楼寝室暂无蓝牙开锁'), findsOneWidget);
      expect(find.textContaining('城室密钥'), findsOneWidget);
      expect(find.textContaining('离线加密保存'), findsOneWidget);
      // Developer diagnostics are hidden by default.
      expect(find.text('开发者信息'), findsNothing);

      // Keys are cached locally in encrypted store for offline use.
      final cachedKeys = await lockStore.readKeys();
      expect(cachedKeys.length, 1);
      expect(cachedKeys.first.bluetoothId, 'BLELOCKB988CD88F7D8');

      // Start unlock, pop DormLockPage mid-countdown, and verify the 5s
      // auto-close command (action=2) STILL finishes cleanly in background!
      Future<void>? unlockFuture;
      await tester.runAsync(() async {
        unlockFuture = container
            .read(dormLockProvider.notifier)
            .unlock(stepDelayOverride: const Duration(milliseconds: 25));
        // Wait until OpenLock completes and countdown begins.
        for (var i = 0; i < 40; i++) {
          if (container.read(dormLockProvider).phase ==
              DormLockPhase.unlocked) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(container.read(dormLockProvider).phase, DormLockPhase.unlocked);

      // User closes the DormLockPage early while unlocked!
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('我的钥匙'), findsNothing);

      // Wait for the background auto-close to complete.
      await tester.runAsync(() async {
        await unlockFuture;
      });
      await tester.pump();

      expect(ble.ensurePermissionsCalls, 1);
      expect(ble.scanCalls, 1);
      expect(ble.lastScannedTarget, 'BLELOCKB988CD88F7D8');
      expect(ble.disconnectCalls, 1);
      // 3 packets: GetToken (0x0001), OpenLock (0x000D, action=1), CloseLock (0x000D, action=2)
      expect(ble.writtenPackets.length, 3);
      expect(DormLockProtocol.frameCommandId(ble.writtenPackets[0]), 0x0001);
      expect(DormLockProtocol.frameCommandId(ble.writtenPackets[1]), 0x000D);
      expect(DormLockProtocol.frameCommandId(ble.writtenPackets[2]), 0x000D);
      expect(
        ByteData.sublistView(ble.writtenPackets[1]).getUint16(10, Endian.big),
        1,
      );
      expect(
        ByteData.sublistView(ble.writtenPackets[2]).getUint16(10, Endian.big),
        2,
      );

      // Drain the 3-second reset timer before test teardown.
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('成均与云栖楼寝室在首页显示一码通快捷按钮而非一键开锁', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final profileStore = MemoryStudentProfileStore();
      await profileStore.saveProfile(
        const StudentProfile(
          studentId: '32300002',
          name: '成均同学',
          dormBuilding: '成均2',
          dormRoom: '305',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(_MemPrefs()),
            casCredentialStoreProvider.overrideWithValue(
              MemoryCasCredentialStore(),
            ),
            studentProfileStoreProvider.overrideWithValue(profileStore),
            dormLockKeyStoreProvider.overrideWithValue(
              MemoryDormLockKeyStore(),
            ),
          ],
          child: const MyHzcuApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('寝室 成均2-305'), findsOneWidget);
      expect(find.text('一键开锁'), findsNothing);
      expect(find.byTooltip('一码通开锁'), findsOneWidget);
      expect(DormLockController.isCardOnlyDorm('云栖1-201'), isTrue);
      expect(DormLockController.isCardOnlyDorm('求真1-109'), isFalse);
    });

    test('Issue #8: 开锁扫描中切换门锁会立即中止旧过程并允许新门锁立即开锁', () async {
      final lockStore = MemoryDormLockKeyStore();
      const keyA = DormLockKey(
        keyId: '00112233445566778899aabbccddeeff',
        bluetoothId: 'BLELOCKAAAAAAAAAAAA',
        name: '问源1-101',
        loginName: '13800138000',
        createTime: '2026031516',
        expireTime: '2027060116',
        hardVersion: '2.1.xy.N14.210315',
      );
      const keyB = DormLockKey(
        keyId: 'ffeeddccbbaa99887766554433221100',
        bluetoothId: 'BLELOCKBBBBBBBBBBBB',
        name: '问源1-102',
        loginName: '13800138000',
        createTime: '2026031516',
        expireTime: '2027060116',
        hardVersion: '2.1.xy.N14.210315',
      );
      await lockStore.saveKeys([keyA, keyB]);
      await lockStore.saveActiveKeyId(keyA.keyId);

      final hangingScanA = Completer<BleScannedDevice>();
      final ble = _HangingFirstScanBleTransport(hangingScanA);
      addTearDown(ble.dispose);

      final container = ProviderContainer(
        overrides: [
          appearancePreferencesProvider.overrideWithValue(_MemPrefs()),
          casCredentialStoreProvider.overrideWithValue(
            MemoryCasCredentialStore(),
          ),
          dormLockKeyStoreProvider.overrideWithValue(lockStore),
          dormLockBleProvider.overrideWithValue(ble),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(dormLockProvider.notifier);
      await controller.ensureKeys();
      expect(container.read(dormLockProvider).activeKey?.keyId, keyA.keyId);

      // Start unlocking Lock A; its scan hangs indefinitely until cancelled.
      final unlockA = controller.unlock(
        stepDelayOverride: const Duration(milliseconds: 10),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(dormLockProvider).phase, DormLockPhase.scanning);
      expect(ble.scannedTargets, ['BLELOCKAAAAAAAAAAAA']);

      // Selecting the SAME key must NOT abort the ongoing unlock.
      controller.selectKey(keyA.keyId);
      expect(container.read(dormLockProvider).phase, DormLockPhase.scanning);
      expect(ble.disconnectCalls, 0);

      // Switch to Lock B mid-scan: old unlock MUST abort immediately!
      controller.selectKey(keyB.keyId);
      expect(container.read(dormLockProvider).activeKey?.keyId, keyB.keyId);
      expect(container.read(dormLockProvider).phase, DormLockPhase.idle);
      expect(container.read(dormLockProvider).isBusy, isFalse);

      // Even though `hangingScanA` NEVER completed, unlockA terminates cleanly
      // and Lock B can immediately start and complete its full unlock cycle!
      await unlockA.timeout(const Duration(milliseconds: 500));
      expect(ble.disconnectCalls, greaterThanOrEqualTo(1));

      await controller.unlock(
        stepDelayOverride: const Duration(milliseconds: 10),
      );
      expect(ble.scannedTargets, [
        'BLELOCKAAAAAAAAAAAA',
        'BLELOCKBBBBBBBBBBBB',
      ]);
      expect(container.read(dormLockProvider).phase, DormLockPhase.closed);
      // Lock B completed GetToken + OpenLock + CloseLock cleanly.
      expect(ble.writtenPackets.length, 3);
    });

    test('Issue #8: 倒计时期间切换门锁会提前下发关锁指令并立即释放新门锁', () async {
      final lockStore = MemoryDormLockKeyStore();
      const keyA = DormLockKey(
        keyId: '00112233445566778899aabbccddeeff',
        bluetoothId: 'BLELOCKAAAAAAAAAAAA',
        name: '问源1-101',
        loginName: '13800138000',
        createTime: '2026031516',
        expireTime: '2027060116',
        hardVersion: '2.1.xy.N14.210315',
      );
      const keyB = DormLockKey(
        keyId: 'ffeeddccbbaa99887766554433221100',
        bluetoothId: 'BLELOCKBBBBBBBBBBBB',
        name: '问源1-102',
        loginName: '13800138000',
        createTime: '2026031516',
        expireTime: '2027060116',
        hardVersion: '2.1.xy.N14.210315',
      );
      await lockStore.saveKeys([keyA, keyB]);
      await lockStore.saveActiveKeyId(keyA.keyId);

      final ble = _FakeBleTransport();
      addTearDown(ble.dispose);

      final container = ProviderContainer(
        overrides: [
          appearancePreferencesProvider.overrideWithValue(_MemPrefs()),
          casCredentialStoreProvider.overrideWithValue(
            MemoryCasCredentialStore(),
          ),
          dormLockKeyStoreProvider.overrideWithValue(lockStore),
          dormLockBleProvider.overrideWithValue(ble),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(dormLockProvider.notifier);
      await controller.ensureKeys();
      controller.setHoldSeconds(30);

      final unlockA = controller.unlock(
        stepDelayOverride: const Duration(milliseconds: 25),
      );
      for (var i = 0; i < 60; i++) {
        if (container.read(dormLockProvider).phase == DormLockPhase.unlocked) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(container.read(dormLockProvider).phase, DormLockPhase.unlocked);

      // Switch to Lock B during Lock A's countdown.
      controller.selectKey(keyB.keyId);
      expect(container.read(dormLockProvider).phase, DormLockPhase.idle);
      await unlockA.timeout(const Duration(milliseconds: 500));

      // Immediately unlock Lock B — Lock A should have sent actionClose first.
      controller.setHoldSeconds(2);
      await controller.unlock(
        stepDelayOverride: const Duration(milliseconds: 10),
      );
      // 3 packets for A (GetToken, Open, early Close) + 3 packets for B.
      expect(ble.writtenPackets.length, 6);
      expect(
        ByteData.sublistView(ble.writtenPackets[2]).getUint16(10, Endian.big),
        2,
      );
      expect(ble.lastScannedTarget, 'BLELOCKBBBBBBBBBBBB');
    });
  });
}

class _HangingFirstScanBleTransport extends _FakeBleTransport {
  _HangingFirstScanBleTransport(this._firstScanCompleter);

  final Completer<BleScannedDevice> _firstScanCompleter;
  final scannedTargets = <String>[];

  @override
  Future<BleScannedDevice> scanForLock(
    String targetNormalizedName, {
    Duration timeout = const Duration(seconds: 12),
  }) {
    scanCalls++;
    lastScannedTarget = targetNormalizedName;
    scannedTargets.add(targetNormalizedName);
    if (scanCalls == 1) {
      return _firstScanCompleter.future;
    }
    return Future<BleScannedDevice>.value(
      BleScannedDevice(
        address: '11:22:33:44:55:66',
        name: targetNormalizedName,
      ),
    );
  }
}
