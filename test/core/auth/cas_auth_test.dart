import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_hzcu/src/app/app.dart';
import 'package:my_hzcu/src/core/auth/aes_ecb.dart';
import 'package:my_hzcu/src/core/auth/cas_client.dart';
import 'package:my_hzcu/src/core/auth/cas_controller.dart';
import 'package:my_hzcu/src/core/auth/cas_credential_store.dart';
import 'package:my_hzcu/src/core/auth/cas_http.dart';
import 'package:my_hzcu/src/core/auth/cas_models.dart';

typedef _RequestHandler = CasHttpResponse Function(CasHttpRequest request);

class _FakeCasTransport implements CasHttpTransport {
  _FakeCasTransport(this._handler, {this.isSupported = true});

  final _RequestHandler _handler;
  final List<CasHttpRequest> recorded = [];

  @override
  final bool isSupported;

  @override
  Future<CasHttpResponse> send(CasHttpRequest request) async {
    recorded.add(request);
    return _handler(request);
  }

  @override
  void close() {}
}

const _sampleLoginHtml = '''
<html>
  <head>
    <script>
      var aseKey = CryptoJS.enc.Utf8.parse("c6dda3852e2d4be2");
    </script>
  </head>
  <body>
    <form id="fm1" action="/cas/login;jsessionid=ABC123" method="post">
      <input type="hidden" name="lt" value="LT-12345" />
      <input type="hidden" value="e2s1" name="execution" />
      <input type="hidden" name="_eventId" value="submit" />
      <input type="hidden" name="validTime" value="5" />
    </form>
  </body>
</html>
''';

void main() {
  group('CasPasswordCipher (AES-ECB + PKCS7)', () {
    const defaultKey = 'c6dda3852e2d4be2';

    test('matches OpenSSL AES-128-ECB + PKCS7 reference vectors', () {
      expect(
        CasPasswordCipher.encrypt('123456', defaultKey),
        'Ntnr5H+iAsKYCXAVKP+zMw==',
      );
      expect(
        CasPasswordCipher.encrypt('your_password', defaultKey),
        'RZtKf/U80UNyfh3BjrGjgw==',
      );
      expect(
        CasPasswordCipher.encrypt('0123456789abcdef', defaultKey),
        'LaoMxUPJpz+s1eX9DwmxnO95dJ6XTY5RQ5j0NF6OQuY=',
      );
      expect(
        CasPasswordCipher.encrypt('Hzcu@2026!中文', defaultKey),
        'qLmmBdDo3kCmMTlPcP2zqe95dJ6XTY5RQ5j0NF6OQuY=',
      );
    });

    test('supports AES-192 and AES-256 keys', () {
      expect(
        CasPasswordCipher.encrypt('hello', '0123456789abcdef01234567'),
        '96Mzp/yW0lz/FjdWJkjljA==',
      );
      expect(
        CasPasswordCipher.encrypt('hello', '0123456789abcdef0123456789abcdef'),
        'pZwJZBLuy3mDACEQT4YTBw==',
      );
    });

    test('rejects invalid key lengths', () {
      expect(
        () => CasPasswordCipher.encrypt('123456', 'short-key'),
        throwsArgumentError,
      );
    });
  });

  group('CasClient protocol', () {
    test('parses login page context including reversed attributes', () {
      final ctx = CasClient.parseLoginPageContext(_sampleLoginHtml);
      expect(ctx.formAction, '/cas/login;jsessionid=ABC123');
      expect(ctx.aesKey, 'c6dda3852e2d4be2');
      expect(ctx.lt, 'LT-12345');
      expect(ctx.execution, 'e2s1');
      expect(ctx.eventId, 'submit');
      expect(ctx.validTime, '5');
    });

    test('throws CasPageParseException when fm1 form is absent', () {
      expect(
        () => CasClient.parseLoginPageContext(
          '<html><body>no form</body></html>',
        ),
        throwsA(isA<CasPageParseException>()),
      );
    });

    test('logs in, issues 8-hour TGT, exchanges ST, and opens my.hzcu.edu.cn session', () async {
      final now = DateTime(2026, 12, 12, 8, 0);
      final transport = _FakeCasTransport((req) {
        if (req.method == 'GET' &&
            req.uri.host == 'ca.hzcu.edu.cn' &&
            req.uri.path == '/cas/login' &&
            !req.uri.queryParameters.containsKey('service')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: _sampleLoginHtml,
            setCookies: const ['JSESSIONID=ABC123; Path=/cas; HttpOnly'],
          );
        }

        if (req.method == 'POST' &&
            req.uri.host == 'ca.hzcu.edu.cn' &&
            req.uri.path == '/cas/login;jsessionid=ABC123') {
          final form = Uri.splitQueryString(req.body ?? '');
          expect(form['username'], 'L24002');
          expect(
            form['password'],
            CasPasswordCipher.encrypt('your_password', 'c6dda3852e2d4be2'),
          );
          expect(form['lt'], 'LT-12345');
          expect(form['execution'], 'e2s1');
          expect(form['authType'], '0');
          expect(req.headers['Cookie'], contains('JSESSIONID=ABC123'));

          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '<html>登录成功</html>',
            setCookies: const ['CASTGC=TGT-99999-test; Path=/cas; HttpOnly'],
          );
        }

        if (req.method == 'GET' &&
            req.uri.host == 'ca.hzcu.edu.cn' &&
            req.uri.queryParameters['service'] == CasServices.myHzcuPortal) {
          expect(req.headers['Cookie'], contains('CASTGC=TGT-99999-test'));
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: const {
              'location': 'http://my.hzcu.edu.cn/pc/index.html?ticket=ST-666666-11111111111111111111-ca3',
            },
            body: '',
          );
        }

        if (req.method == 'GET' &&
            req.uri.host == 'my.hzcu.edu.cn' &&
            req.uri.queryParameters['ticket'] ==
                'ST-666666-11111111111111111111-ca3') {
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: const {'location': '/pc/index.html'},
            body: '',
            setCookies: const ['PORTAL_SID=portal-cookie-1; Path=/'],
          );
        }

        if (req.method == 'GET' &&
            req.uri.host == 'my.hzcu.edu.cn' &&
            req.uri.path == '/pc/index.html' &&
            !req.uri.queryParameters.containsKey('ticket')) {
          expect(req.headers['Cookie'], contains('PORTAL_SID=portal-cookie-1'));
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '<html>my.hzcu portal home</html>',
          );
        }

        if (req.method == 'GET' &&
            req.uri.host == 'my.hzcu.edu.cn' &&
            req.uri.path == '/api/timetable') {
          expect(req.headers['Cookie'], contains('PORTAL_SID=portal-cookie-1'));
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {'content-type': 'application/json'},
            body: '{"courses":[]}',
          );
        }

        fail('Unexpected request: ${req.method} ${req.uri}');
      });

      final client = CasClient(transport: transport, clock: () => now);
      final outcome = await client.login(
        username: 'L24002',
        password: 'your_password',
      );

      expect(outcome.session.username, 'L24002');
      expect(outcome.session.tgcCookieName, 'CASTGC');
      expect(outcome.session.tgcValue, 'TGT-99999-test');
      expect(outcome.session.expiresAt, now.add(const Duration(hours: 8)));

      final portal = await client.openServiceSession(
        session: outcome.session,
        serviceUrl: CasServices.myHzcuPortal,
      );
      expect(portal.ticket.ticket, 'ST-666666-11111111111111111111-ca3');
      expect(portal.initialAuth.statusCode, 200);
      expect(portal.cookies['PORTAL_SID'], 'portal-cookie-1');

      final apiResp = await portal.get(
        Uri.parse('http://my.hzcu.edu.cn/api/timetable'),
      );
      expect(apiResp.statusCode, 200);
      expect(apiResp.body, '{"courses":[]}');
    });

    test('throws CasAuthException on invalid credentials', () async {
      final transport = _FakeCasTransport((req) {
        if (req.method == 'GET') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: _sampleLoginHtml,
          );
        }
        return CasHttpResponse(
          statusCode: 200,
          uri: req.uri,
          headers: const {},
          body: '<html><div id="msg">用户名或者密码错误</div></html>',
        );
      });

      final client = CasClient(transport: transport);
      await expectLater(
        () => client.login(username: 'L24002', password: 'wrong'),
        throwsA(
          isA<CasAuthException>().having(
            (e) => e.message,
            'message',
            contains('用户名或者密码错误'),
          ),
        ),
      );
    });

    test('throws CasSessionExpiredException when TGT is expired locally or remotely', () async {
      final issuedAt = DateTime(2026, 12, 12, 8, 0);
      final expiredSession = CasSession(
        username: 'L24002',
        tgcCookieName: 'CASTGC',
        tgcValue: 'TGT-old',
        issuedAt: issuedAt,
        expiresAt: issuedAt.add(const Duration(hours: 8)),
      );

      final clientAfterExpiry = CasClient(
        transport: _FakeCasTransport((_) => fail('should not hit network')),
        clock: () => issuedAt.add(const Duration(hours: 8, minutes: 1)),
      );
      await expectLater(
        () => clientAfterExpiry.requestServiceTicket(
          session: expiredSession,
          serviceUrl: CasServices.myHzcuPortal,
        ),
        throwsA(isA<CasSessionExpiredException>()),
      );

      final clientServerRejected = CasClient(
        transport: _FakeCasTransport(
          (req) => CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: _sampleLoginHtml,
          ),
        ),
        clock: () => issuedAt.add(const Duration(hours: 1)),
      );
      await expectLater(
        () => clientServerRejected.requestServiceTicket(
          session: expiredSession,
          serviceUrl: CasServices.myHzcuPortal,
        ),
        throwsA(isA<CasSessionExpiredException>()),
      );
    });
  });

  group('CasAuthController silent TGT auto-renewal', () {
    test('automatically re-authenticates when saved TGT is expired locally or rejected by CAS', () async {
      final store = MemoryCasCredentialStore();
      await store.saveCredentials(
        const CasCredentials(username: '32401001', password: 'secret123'),
      );
      // Pre-seed a stale TGT that CAS will reject (simulating server-side revocation).
      await store.saveSession(
        CasSession(
          username: '32401001',
          tgcCookieName: 'CASTGC',
          tgcValue: 'TGT-revoked',
          issuedAt: DateTime.now().subtract(const Duration(hours: 1)),
          expiresAt: DateTime.now().add(const Duration(hours: 7)),
        ),
      );

      var loginCount = 0;
      final transport = _FakeCasTransport((req) {
        if (req.method == 'GET' &&
            req.uri.queryParameters['service'] == CasServices.myHzcuPortal) {
          final cookie = req.headers['Cookie'] ?? '';
          if (cookie.contains('TGT-revoked')) {
            // Simulate CAS rejecting stale TGT with login page.
            return CasHttpResponse(
              statusCode: 200,
              uri: req.uri,
              headers: const {},
              body: _sampleLoginHtml,
            );
          }
          expect(cookie, contains('CASTGC=TGT-fresh-2'));
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: const {
              'location':
                  'http://my.hzcu.edu.cn/pc/index.html?ticket=ST-renewed-999',
            },
            body: '',
          );
        }
        if (req.method == 'GET' &&
            !req.uri.queryParameters.containsKey('service')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: _sampleLoginHtml,
            setCookies: const ['JSESSIONID=SID-RENEW; Path=/cas'],
          );
        }
        if (req.method == 'POST') {
          loginCount++;
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '<html>ok</html>',
            setCookies: const ['CASTGC=TGT-fresh-2; Path=/cas'],
          );
        }
        fail('Unexpected request: ${req.uri}');
      });

      final container = ProviderContainer(
        overrides: [
          casCredentialStoreProvider.overrideWithValue(store),
          casClientProvider.overrideWithValue(CasClient(transport: transport)),
        ],
      );
      addTearDown(container.dispose);

      final ticket = await container
          .read(casAuthProvider.notifier)
          .requestServiceTicket(CasServices.myHzcuPortal);

      expect(loginCount, 1);
      expect(ticket.ticket, 'ST-renewed-999');
      expect((await store.readSession())?.tgcValue, 'TGT-fresh-2');
      expect(container.read(casAuthProvider).session?.tgcValue, 'TGT-fresh-2');
    });

    test(
      'automatically re-authenticates when stored TGT exceeded 8 hours',
      () async {
        final store = MemoryCasCredentialStore();
        await store.saveCredentials(
          const CasCredentials(username: '32401001', password: 'secret123'),
        );
        await store.saveSession(
          CasSession(
            username: '32401001',
            tgcCookieName: 'CASTGC',
            tgcValue: 'TGT-expired-local',
            issuedAt: DateTime.now().subtract(const Duration(hours: 9)),
            expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
          ),
        );

        var loginCount = 0;
        final transport = _FakeCasTransport((req) {
          if (req.method == 'GET' &&
              !req.uri.queryParameters.containsKey('service')) {
            return CasHttpResponse(
              statusCode: 200,
              uri: req.uri,
              headers: const {},
              body: _sampleLoginHtml,
            );
          }
          if (req.method == 'POST') {
            loginCount++;
            return CasHttpResponse(
              statusCode: 200,
              uri: req.uri,
              headers: const {},
              body: '<html>ok</html>',
              setCookies: const ['CASTGC=TGT-fresh-local; Path=/cas'],
            );
          }
          if (req.uri.queryParameters['service'] == CasServices.myHzcuPortal) {
            expect(req.headers['Cookie'], contains('CASTGC=TGT-fresh-local'));
            return CasHttpResponse(
              statusCode: 302,
              uri: req.uri,
              headers: const {
                'location':
                    'http://my.hzcu.edu.cn/pc/index.html?ticket=ST-after-8h',
              },
              body: '',
            );
          }
          fail('Unexpected request: ${req.uri}');
        });

        final container = ProviderContainer(
          overrides: [
            casCredentialStoreProvider.overrideWithValue(store),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
          ],
        );
        addTearDown(container.dispose);

        final ticket = await container
            .read(casAuthProvider.notifier)
            .requestServiceTicket(CasServices.myHzcuPortal);

        expect(loginCount, 1);
        expect(ticket.ticket, 'ST-after-8h');
        expect((await store.readSession())?.tgcValue, 'TGT-fresh-local');
      },
    );
  });

  group('CampusIdentityPage UI flow', () {
    testWidgets('从我的进入校园身份登录、持久化并验证门户票据及退出', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final store = MemoryCasCredentialStore();
      final transport = _FakeCasTransport((req) {
        if (req.method == 'GET' &&
            req.uri.host == 'ca.hzcu.edu.cn' &&
            !req.uri.queryParameters.containsKey('service')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: _sampleLoginHtml,
            setCookies: const ['JSESSIONID=SID1; Path=/cas'],
          );
        }
        if (req.method == 'POST' && req.uri.host == 'ca.hzcu.edu.cn') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '<html>ok</html>',
            setCookies: const ['CASTGC=TGT-ui-888; Path=/cas'],
          );
        }
        if (req.uri.host == 'ca.hzcu.edu.cn' &&
            req.uri.queryParameters['service'] == CasServices.myHzcuPortal) {
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: const {
              'location': 'http://my.hzcu.edu.cn/pc/index.html?ticket=ST-666666-11111111111111111111-ca3',
            },
            body: '',
          );
        }
        if (req.method == 'POST' &&
            req.uri.toString() == 'http://my.hzcu.edu.cn/ydmh/api/casUser') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {'content-type': 'application/json'},
            body: '{"code":"200","data":{"code":"200","sessionKey":"sk-1","user":{"token":"portal-tok-1","zh":"32401001","bjmc":"软件工程2401"}}}',
          );
        }
        if (req.method == 'GET' &&
            req.uri.toString() == 'http://my.hzcu.edu.cn/ydmh/api/txxx') {
          expect(req.headers['token'], 'portal-tok-1');
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {'content-type': 'application/json'},
            body: '{"code":"200","data":{"xm":"张三","tx":""}}',
          );
        }
        fail('Unexpected request: ${req.method} ${req.uri}');
      });

      Future<void> pumpApp() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              casCredentialStoreProvider.overrideWithValue(store),
              casClientProvider.overrideWithValue(
                CasClient(transport: transport),
              ),
            ],
            child: const MyHzcuApp(),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpApp();

      // Switch to 「我的」 and open 「校园身份」.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('我的'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('校园身份'));
      await tester.pumpAndSettle();

      // Enter credentials and sign in: should immediately check portal & load profile.
      await tester.enterText(find.byType(TextField).at(0), '32401001');
      await tester.enterText(find.byType(TextField).at(1), 'secret123');
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();

      expect(find.text('张三'), findsOneWidget);
      expect(find.text('32401001'), findsOneWidget);
      expect(find.text('连接正常'), findsOneWidget);
      expect((await store.readCredentials())?.password, 'secret123');

      // Navigate back to 「我的」 and confirm clean profile row (no subtitle).
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('校园身份'), findsOneWidget);
      expect(find.text('张三 · 32401001'), findsNothing);

      // Reopen app and verify profile + credentials restored, then logout.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpApp();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('我的'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('校园身份'));
      await tester.pumpAndSettle();
      expect(find.text('张三'), findsOneWidget);
      expect(find.text('32401001'), findsOneWidget);
      await tester.tap(find.text('退出登录'));
      await tester.pumpAndSettle();
      expect(find.text('登录'), findsOneWidget);
      expect(await store.readCredentials(), isNull);
      expect(await store.readSession(), isNull);
      expect(await store.readProfile(), isNull);
    });

    testWidgets('在设置中连续点击版本号 10 次开启开发者模式、悬浮球 1:1 拖拽并可调配置', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            casCredentialStoreProvider.overrideWithValue(
              MemoryCasCredentialStore(),
            ),
          ],
          child: const MyHzcuApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('我的'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.bug_report_outlined), findsNothing);

      // Taps 1..4 should stay completely silent.
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('版本号'));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('再点击'), findsNothing);
      expect(find.byIcon(Icons.bug_report_outlined), findsNothing);

      // Tap 5 starts showing the last-5 countdown.
      await tester.tap(find.text('版本号'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('再点击 5 次开启开发者模式'), findsOneWidget);

      // Taps 6..10 unlock developer mode.
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text('版本号'));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();

      final bubbleFinder = find.byIcon(Icons.bug_report_outlined);
      expect(bubbleFinder, findsOneWidget);
      expect(find.text('开发者模式'), findsOneWidget);

      // Verify 1:1 drag movement across multiple pointer frames (no half-speed drift).
      final beforeCenter = tester.getCenter(bubbleFinder);
      final gesture = await tester.startGesture(beforeCenter);
      for (var step = 0; step < 5; step++) {
        await gesture.moveBy(const Offset(-20, -16));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final afterCenter = tester.getCenter(bubbleFinder);
      expect((afterCenter.dx - (beforeCenter.dx - 100)).abs(), lessThan(2.0));
      expect((afterCenter.dy - (beforeCenter.dy - 80)).abs(), lessThan(2.0));

      // Open floating debug overlay panel and inspect 「配置」 tab.
      await tester.tap(bubbleFinder);
      await tester.pumpAndSettle();
      expect(find.textContaining('调试器'), findsOneWidget);
      await tester.tap(find.text('配置'));
      await tester.pumpAndSettle();
      expect(find.text('触发开发者模式点击次数'), findsOneWidget);
      expect(find.text('10 次'), findsOneWidget);

      // Close developer mode from overlay header.
      await tester.tap(find.byIcon(Icons.power_settings_new));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.bug_report_outlined), findsNothing);
    });

    testWidgets('Web 等不支持直连的环境展示提示并禁用登录按钮', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final unsupportedTransport = _FakeCasTransport(
        (_) => fail('should not send requests'),
        isSupported: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            casCredentialStoreProvider.overrideWithValue(
              MemoryCasCredentialStore(),
            ),
            casClientProvider.overrideWithValue(
              CasClient(transport: unsupportedTransport),
            ),
          ],
          child: const MyHzcuApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('我的'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('校园身份'));
      await tester.pumpAndSettle();

      expect(find.text('当前浏览器暂不支持登录，请使用客户端'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
    });
  });
}
