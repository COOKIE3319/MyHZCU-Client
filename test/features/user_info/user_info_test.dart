import 'dart:convert';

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
import 'package:my_hzcu/src/core/cjgl/cjgl_client.dart';
import 'package:my_hzcu/src/core/cjgl/cjgl_crypto.dart';
import 'package:my_hzcu/src/core/profile/student_profile_store.dart';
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

String _buildTestJwt({required int expSeconds}) {
  final header = base64Url.encode(utf8.encode('{"typ":"JWT","alg":"HS256"}'));
  final payload = base64Url.encode(
    utf8.encode(
      '{"loginName":"32300001","name":"测试同学","appCode":"6","sid":"100001","exp":$expSeconds}',
    ),
  );
  return '${header.replaceAll('=', '')}.${payload.replaceAll('=', '')}.sig';
}

void main() {
  group('CjglCrypto & CjglSession', () {
    test('matches NIST SHA-256 / SHA-512 test vectors and signs headers', () {
      expect(
        CjglCrypto.sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        CjglCrypto.sha512Hex(utf8.encode('abc')),
        'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a'
        '2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f',
      );

      final headers = CjglCrypto.buildSignedHeaders(
        path: '/dapi/v2/model/student_portrait_service/get_my_portrait',
        bodyJson: '{}',
        token: 'jwt-123',
        appCode: '6',
        timestampMs: 1700000000000,
        nonce: '0123456789ABCDEF',
      );
      expect(headers['Authorization'], 'Bearer jwt-123');
      expect(headers['App-Code'], '6');
      expect(headers['X-BD'], '0123456789ABCDEF');
      expect(headers['X-XW'], '1700000000000');
      expect(headers['X-QW']?.length, 128);
    });

    test('parses JWT claims from cjgl redirect URI', () {
      final exp =
          DateTime.now().add(const Duration(hours: 5)).millisecondsSinceEpoch ~/
          1000;
      final jwt = _buildTestJwt(expSeconds: exp);
      final session = CjglSession.fromRedirectUri(
        Uri.parse('https://cjgl.hzcu.edu.cn/userInfo?appCode=6&token=$jwt'),
      );
      expect(session, isNotNull);
      expect(session!.appCode, '6');
      expect(session.userSid, '100001');
      expect(session.loginName, '32300001');
      expect(session.isExpiredAt(DateTime.now()), isFalse);
    });
  });

  group('UserInfoPage & UserInfoEditPage end-to-end flow', () {
    testWidgets('展示基础信息、折叠其余分组、持久化共享学生档案并支持编辑提交', (tester) async {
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
          tgcValue: 'TGT-live-user-info',
          issuedAt: DateTime.now(),
          expiresAt: DateTime.now().add(const Duration(hours: 8)),
        ),
      );

      final profileStore = MemoryStudentProfileStore();
      final jwt = _buildTestJwt(
        expSeconds:
            DateTime.now()
                .add(const Duration(hours: 5))
                .millisecondsSinceEpoch ~/
            1000,
      );

      Map<String, Object?>? savedPayload;
      var currentEmail = 'old@hzcu.edu.cn';

      final transport = _FakeTransport((req) {
        final url = req.uri.toString();
        if (req.uri.host == 'ca.hzcu.edu.cn' &&
            (req.uri.queryParameters['service'] ?? '').contains(
              'cjgl.hzcu.edu.cn/ua/login',
            )) {
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: const {
              'location': 'https://cjgl.hzcu.edu.cn/ua/login?platform=H5&target=%2FuserInfo&ticket=ST-cjgl-1',
            },
            body: '',
          );
        }
        if (url.contains('cjgl.hzcu.edu.cn/ua/login') &&
            url.contains('ticket=ST-cjgl-1')) {
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: {
              'location':
                  'https://cjgl.hzcu.edu.cn/userInfo?appCode=6&token=$jwt',
            },
            body: '',
          );
        }
        if (url.startsWith('https://cjgl.hzcu.edu.cn/userInfo?appCode=6')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '<html></html>',
          );
        }
        if (req.uri.path ==
            '/dapi/v2/model/student_portrait_service/get_my_portrait') {
          expect(req.headers['Authorization'], 'Bearer $jwt');
          expect(req.headers['X-QW']?.length, 128);
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'code': 200,
              'msg': '成功',
              'data': {
                'uid': '100001',
                'name': '测试同学',
                'studentDefinedNo': '32300001',
                'phone': '13800138000',
                'college': '计算机与计算科学学院',
                'specialty': '软件工程',
                'grade': '2025',
                'clazz': '软件工程2504',
                'educationalSystem': '4',
                'teacher': '张老师',
                'counselor': '李辅导员',
                'photo': '',
                'portraitCode': 'studentPortrait',
                'portraitName': '学生画像',
                'portraitRemark': '',
                'portrait': [
                  {
                    'name': '学生信息',
                    'children': [
                      {
                        'name': '基础信息',
                        'children': [
                          {
                            'code': 'gender',
                            'name': '性别',
                            'type': 'string',
                            'content': {'type': 'string', 'string': '女'},
                          },
                          {
                            'code': 'dormBuildingName',
                            'name': '宿舍楼栋名称',
                            'type': 'string',
                            'content': {'type': 'string', 'string': '问源1'},
                          },
                          {
                            'code': 'dormName',
                            'name': '宿舍名称',
                            'type': 'string',
                            'content': {'type': 'string', 'string': '101'},
                          },
                          {
                            'code': 'dormCounselor',
                            'name': '驻楼辅导员',
                            'type': 'string',
                            'content': {'type': 'string', 'string': '王老师'},
                          },
                        ],
                      },
                      {
                        'name': '详细信息',
                        'children': [
                          {
                            'code': 'nation',
                            'name': '民族',
                            'type': 'string',
                            'content': {'type': 'string', 'string': '汉族'},
                          },
                          {
                            'code': 'politicsStatus',
                            'name': '政治面貌',
                            'type': 'string',
                            'content': {'type': 'string', 'string': '共青团员'},
                          },
                        ],
                      },
                      {
                        'name': '联系信息',
                        'children': [
                          {
                            'code': 'email',
                            'name': '个人邮箱',
                            'type': 'string',
                            'content': {
                              'type': 'string',
                              'string': currentEmail,
                            },
                          },
                        ],
                      },
                      {
                        'name': '获奖信息',
                        'children': [
                          {
                            'code': 'reward',
                            'name': '获奖信息',
                            'type': 'table',
                            'content': {
                              'type': 'table',
                              'header': {'award': '奖项名称', 'schoolYear': '奖项时间'},
                              'dataList': [
                                {
                                  'award': '学业优秀一等奖学金',
                                  'schoolYear': '2025-2026学年',
                                },
                              ],
                            },
                          },
                        ],
                      },
                    ],
                  },
                ],
              },
            }),
          );
        }
        if (req.uri.path ==
            '/dapi/v2/relationship/relationship_service/get_user_by_token') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'code': 200,
              'msg': '成功',
              'data': {
                'user': {
                  'sid': '100001',
                  'userDefinedNo': '32300001',
                  'name': '测试同学',
                  'gender': 'girl',
                  'phone': '13800138000',
                  'atSchool': true,
                  'schoolRollStatus': 'studying',
                  'stuType': 'undergraduate',
                },
                'building': {'buildingName': '问源1'},
                'room': {'roomName': '101', 'bed': '2'},
              },
            }),
          );
        }
        if (req.uri.path ==
            '/dapi/v2/model/student_portrait_edit_service/get_edit_time_period') {
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'code': 200,
              'msg': '成功',
              'data': {
                'startTime': nowMs - 86400000,
                'endTime': nowMs + 86400000,
              },
            }),
          );
        }
        if (req.uri.path ==
            '/dapi/v2/model/student_portrait_edit_service/get_user_edit_info') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'code': 200,
              'msg': '成功',
              'data': {
                'uid': '100001',
                'name': '测试同学',
                'studentDefinedNo': '32300001',
                'portraitCode': 'studentPortrait',
                'portraitName': '学生画像',
                'portraitRemark': '',
                'children': [
                  {
                    'code': 'politicsStatus',
                    'name': '政治面貌',
                    'type': 'string',
                    'content': {'type': 'string', 'string': '共青团员'},
                    'editProperties': {
                      'editPermissionType': 'required',
                      'fillInType': 'choose',
                      'options': ['群众', '共青团员', '中共党员'],
                    },
                  },
                  {
                    'code': 'email',
                    'name': '个人邮箱',
                    'type': 'string',
                    'content': {'type': 'string', 'string': currentEmail},
                    'editProperties': {
                      'editPermissionType': 'required',
                      'fillInType': 'fill_in_the_blank',
                      'options': [],
                    },
                  },
                ],
              },
            }),
          );
        }
        if (req.uri.path ==
            '/dapi/v2/model/student_portrait_edit_service/save_user_edit_info_with_time_limit') {
          savedPayload = Map<String, Object?>.from(
            jsonDecode(req.body ?? '{}') as Map,
          );
          final info = savedPayload!['info'] as Map;
          currentEmail = ((info['email'] as Map)['string'] as String?) ?? '';
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '{"code":200,"msg":"成功","data":null}',
          );
        }
        fail('Unexpected request: ${req.method} $url');
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(_MemPrefs()),
            casCredentialStoreProvider.overrideWithValue(casStore),
            studentProfileStoreProvider.overrideWithValue(profileStore),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
          ],
          child: const MyHzcuApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to 「服务」 and open 「我的信息」.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('服务'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的信息'));
      await tester.pumpAndSettle();

      // Core basic info is expanded at top; detailed sections are collapsed.
      expect(find.text('测试同学'), findsOneWidget);
      expect(find.text('13800138000'), findsOneWidget);
      expect(find.text('计算机与计算科学学院'), findsOneWidget);
      expect(find.text('软件工程'), findsOneWidget);
      expect(find.text('2025级'), findsOneWidget);
      expect(find.text('软件工程2504'), findsOneWidget);
      expect(find.text('问源1 101（2号床）'), findsOneWidget);
      expect(find.text('汉族'), findsNothing);
      expect(find.text('学业优秀一等奖学金'), findsNothing);

      // Verify core StudentProfile was saved into encrypted shared store.
      final persisted = await profileStore.readProfile();
      expect(persisted, isNotNull);
      expect(persisted!.name, '测试同学');
      expect(persisted.gender, '女');
      expect(persisted.phone, '13800138000');
      expect(persisted.studentId, '32300001');
      expect(persisted.college, '计算机与计算科学学院');
      expect(persisted.specialty, '软件工程');
      expect(persisted.grade, '2025');
      expect(persisted.clazz, '软件工程2504');

      // Expand 「详细信息」 and 「获奖信息」.
      await tester.scrollUntilVisible(find.text('获奖信息'), 200);
      await tester.tap(find.text('详细信息'));
      await tester.pumpAndSettle();
      expect(find.text('汉族'), findsOneWidget);

      await tester.ensureVisible(find.text('获奖信息'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('获奖信息'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('学业优秀一等奖学金'));
      expect(find.text('学业优秀一等奖学金'), findsOneWidget);

      // Open 「编辑」 page, update email, confirm, and verify saved payload.
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      expect(find.text('编辑信息'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, '个人邮箱 *'),
        'new@hzcu.edu.cn',
      );
      await tester.tap(find.text('提交'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(savedPayload, isNotNull);
      expect(savedPayload!['scenesCode'], 'studentPortraitEdit');
      final infoMap = savedPayload!['info'] as Map;
      expect((infoMap['email'] as Map)['string'], 'new@hzcu.edu.cn');
      expect((infoMap['politicsStatus'] as Map)['string'], '共青团员');
    });
  });
}
