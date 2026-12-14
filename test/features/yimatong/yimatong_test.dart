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
import 'package:my_hzcu/src/features/yimatong/yimatong_client.dart';
import 'package:my_hzcu/src/features/yimatong/yimatong_codec.dart';
import 'package:my_hzcu/src/features/yimatong/yimatong_models.dart';
import 'package:qr_flutter/qr_flutter.dart';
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

class _FakeTransport implements CasHttpTransport {
  _FakeTransport(this._handler);

  final CasHttpResponse Function(CasHttpRequest req) _handler;

  @override
  bool get isSupported => true;

  @override
  Future<CasHttpResponse> send(CasHttpRequest request) async =>
      _handler(request);

  @override
  void close() {}
}

const _iappddLandingHtml = '''
<html>
<head><title>爱城院</title></head>
<script>
  var info = {
    "ACCESS_TOKEN": "tok-access-12345",
    "USER_TYPE": "2",
    "USER_CODE": "E21180"
  };
</script>
</html>
''';

/// Ground-truth 3DES-ECB + CRC16 vector verified against server output.
const _referenceQrPayload =
    'A6A65A6E5045F35B3855C5D4CF1301AB7E848184AC5A485C664F0B48558C7E15'
    '93A62BD5A1A4EA4429BE8D5D91EBBBA02D4144F03B8429AEDDBD7828BE0718A9'
    'E3A50FEB136AF87918F115081C097E9E,26217';

void main() {
  group('YimatongCardCodec (3DES-ECB + CRC-16/CCITT-FALSE)', () {
    test('decodes reference server QR and round-trips byte-for-byte', () {
      final decoded = YimatongCardCodec.decode(
        _referenceQrPayload,
        knownName: '周明远',
      );
      expect(decoded, isNotNull);
      expect(decoded!.version, 10);
      expect(decoded.type, 1);
      expect(decoded.agentId, 213);
      expect(decoded.clientId, 2560);
      expect(decoded.clientCode, 655573);
      expect(decoded.accNum, '418968');
      expect(decoded.cardSid, '923862640');
      expect(decoded.cardSidStd, '37110670000000000000');
      expect(decoded.accName, '周明远');
      expect(decoded.percode, 'E21180');
      expect(decoded.authNum, '34800062');
      expect(decoded.cardAccNum, '307460');
      expect(decoded.unixTime, 1791462518);
      expect(decoded.flag, 1);
      expect(decoded.crcGiven, 26217);
      expect(decoded.crcCalc, 26217);
      expect(decoded.crcMatch, isTrue);

      // Re-encrypting with the exact original timestamp & authNum must match
      // the server ciphertext and CRC byte-for-byte.
      final reEncoded = YimatongCardCodec.encodeOffline(
        decoded,
        now: DateTime.fromMillisecondsSinceEpoch(1791462518 * 1000),
        authNum: '34800062',
        markOffline: false,
      );
      expect(reEncoded.rawQrCode, _referenceQrPayload);

      // Generating a fresh offline code updates timestamp, authNum, and CRC,
      // and decodes cleanly with matching fields.
      final offlineTime = DateTime.fromMillisecondsSinceEpoch(
        1799000000 * 1000,
      );
      final offline = YimatongCardCodec.encodeOffline(
        decoded,
        now: offlineTime,
      );
      expect(offline.isOffline, isTrue);
      expect(offline.unixTime, 1799000000);
      expect(offline.authNum, '1799000000');
      expect(offline.rawQrCode, isNot(_referenceQrPayload));

      final reDecoded = YimatongCardCodec.decode(
        offline.rawQrCode,
        knownName: '周明远',
      );
      expect(reDecoded, isNotNull);
      expect(reDecoded!.crcMatch, isTrue);
      expect(reDecoded.accNum, '418968');
      expect(reDecoded.cardSid, '923862640');
      expect(reDecoded.cardAccNum, '307460');
      expect(reDecoded.unixTime, 1799000000);
      expect(reDecoded.authNum, '1799000000');
    });
  });

  group('YimatongClient & YimatongUserInfo', () {
    test('extracts ACCESS_TOKEN and checks card expiry thresholds', () {
      expect(
        YimatongClient.extractAccessToken(_iappddLandingHtml),
        'tok-access-12345',
      );
      expect(YimatongClient.extractAccessToken('<html></html>'), isNull);

      final now = DateTime(2026, 12, 14);
      const valid = YimatongUserInfo(
        accName: '测试同学',
        perCode: 'E21180',
        accDepName: '软件工程2504',
        disableDate: '2029-07-01',
      );
      expect(valid.isOverdueAt(now), isFalse);
      expect(valid.isExpiringSoonAt(now), isFalse);

      const soon = YimatongUserInfo(
        accName: '测试同学',
        perCode: 'E21180',
        accDepName: '软件工程2504',
        disableDate: '2026-12-17',
      );
      expect(soon.isOverdueAt(now), isFalse);
      expect(soon.isExpiringSoonAt(now), isTrue);

      const expired = YimatongUserInfo(
        accName: '测试同学',
        perCode: 'E21180',
        accDepName: '软件工程2504',
        disableDate: '2026-12-14',
      );
      expect(expired.isOverdueAt(now), isTrue);
    });
  });

  group('YimatongPage end-to-end UI flow', () {
    testWidgets('在线刷新、卡片信息页与离线兜底生成均可正常工作', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final prefs = _MemPrefs();
      final store = MemoryCasCredentialStore();
      await store.saveCredentials(
        const CasCredentials(username: 'E21180', password: 'pw'),
      );
      await store.saveSession(
        CasSession(
          username: 'E21180',
          tgcCookieName: 'CASTGC',
          tgcValue: 'TGT-live-1',
          issuedAt: DateTime.now(),
          expiresAt: DateTime.now().add(const Duration(hours: 8)),
        ),
      );

      var offline = false;
      var qrFetchCount = 0;
      final transport = _FakeTransport((req) {
        if (offline) {
          throw const CasNetworkException('当前无网络连接');
        }
        if (req.uri.host == 'ca.hzcu.edu.cn' &&
            req.uri.queryParameters['service'] ==
                'http://iappdd.hzcu.edu.cn/') {
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: const {
              'location': 'http://iappdd.hzcu.edu.cn/?ticket=ST-iapp-1',
            },
            body: '',
          );
        }
        if (req.uri.toString() ==
            'http://iappdd.hzcu.edu.cn/?ticket=ST-iapp-1') {
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: const {'location': 'http://iappdd.hzcu.edu.cn/'},
            body: '',
            setCookies: const ['JSESSIONID=iappdd-sid; Path=/'],
          );
        }
        if (req.uri.toString() == 'http://iappdd.hzcu.edu.cn/') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: _iappddLandingHtml,
          );
        }
        if (req.method == 'POST' &&
            req.uri.toString() ==
                'http://iappdd.hzcu.edu.cn/api/outh/gettemporarycode') {
          expect(req.headers['token'], 'tok-access-12345');
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '{"code":200,"success":true,"data":"temp-uuid-1"}',
          );
        }
        if (req.method == 'POST' &&
            req.uri.toString() ==
                'https://iapp.hzcu.edu.cn/api/outh/getusertokenbytemporarycode') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '{"code":200,"success":true,"data":"qr-token-999"}',
          );
        }
        if (req.method == 'POST' &&
            req.uri.toString() ==
                'https://iapp.hzcu.edu.cn/api/app/easy/geteasyuserinfo') {
          expect(req.headers['token'], 'qr-token-999');
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '{"code":200,"success":true,"data":{"accName":"周明远","perCode":"E21180","accDepName":"软件工程2504","disableDate":"2029-07-01","balance":"38.50"}}',
          );
        }
        if (req.method == 'POST' &&
            req.uri.toString() ==
                'https://iapp.hzcu.edu.cn/api/app/easy/getcommonqrcode') {
          expect(req.headers['token'], 'qr-token-999');
          qrFetchCount++;
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body:
                '{"code":200,"success":true,"data":{"qrCode":"$_referenceQrPayload"}}',
          );
        }
        fail('Unexpected request: ${req.method} ${req.uri}');
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            casCredentialStoreProvider.overrideWithValue(store),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
          ],
          child: const MyHzcuApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Home page shows live campus card balance synced silently & QR shortcut.
      expect(find.textContaining('一卡通余额 38.50 元'), findsOneWidget);
      expect(find.byTooltip('一码通'), findsOneWidget);

      // Switch to 「服务」 and open 「一码通」.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('服务'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('一码通'));
      await tester.pumpAndSettle();

      expect(find.text('姓名：周明远'), findsOneWidget);
      expect(find.text('学号/工号：E21180'), findsOneWidget);
      expect(find.text('学院/所在单位：软件工程2504'), findsOneWidget);
      final qrWidget = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(qrWidget.errorCorrectionLevel, QrErrorCorrectLevel.M);
      expect(qrFetchCount, 1);

      // Tap top-right 「⋯」 to open decoded card info page.
      await tester.tap(find.byTooltip('卡片信息'));
      await tester.pumpAndSettle();
      expect(find.text('卡片信息'), findsOneWidget);
      expect(find.text('在线实时码'), findsOneWidget);
      expect(find.text('418968'), findsOneWidget);
      expect(find.text('923862640'), findsOneWidget);
      expect(find.text('307460'), findsOneWidget);
      expect(find.text('34800062'), findsOneWidget);
      expect(find.text('26217 · 校验通过'), findsOneWidget);

      // Go back to 一码通, then back to 服务.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();

      // Re-open 一码通 while online -> must fetch a fresh QR again.
      await tester.tap(find.text('一码通'));
      await tester.pumpAndSettle();
      expect(qrFetchCount, 2);

      // Go offline, leave and re-open 一码通 -> generates offline QR seamlessly.
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      offline = true;
      await tester.tap(find.text('一码通'));
      await tester.pumpAndSettle();

      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('加载失败'), findsNothing);

      // Inspect card info page while offline -> shows 「离线生成」 and valid CRC.
      await tester.tap(find.byTooltip('卡片信息'));
      await tester.pumpAndSettle();
      expect(find.text('离线生成'), findsOneWidget);
      expect(find.text('418968'), findsOneWidget);
      expect(find.textContaining('校验通过'), findsOneWidget);
    });
  });
}
