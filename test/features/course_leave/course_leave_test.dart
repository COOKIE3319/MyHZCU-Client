import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_hzcu/src/app/theme.dart';
import 'package:my_hzcu/src/core/auth/cas_client.dart';
import 'package:my_hzcu/src/core/auth/cas_controller.dart';
import 'package:my_hzcu/src/core/auth/cas_credential_store.dart';
import 'package:my_hzcu/src/core/auth/cas_http.dart';
import 'package:my_hzcu/src/core/auth/cas_models.dart';
import 'package:my_hzcu/src/core/cjgl/cjgl_client.dart';
import 'package:my_hzcu/src/features/course_leave/course_leave_form_page.dart';
import 'package:my_hzcu/src/features/course_leave/course_leave_image_picker.dart';
import 'package:my_hzcu/src/features/course_leave/course_leave_models.dart';
import 'package:my_hzcu/src/features/course_leave/course_leave_page.dart';
import 'package:my_hzcu/src/features/schedule/schedule_models.dart';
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

class _FakeLeaveImagePicker implements LeaveImagePicker {
  _FakeLeaveImagePicker(this.file);

  final LeaveVoucherFile? file;
  int calls = 0;

  @override
  Future<LeaveVoucherFile?> pickImage(LeaveImageSource source) async {
    calls++;
    return file;
  }
}

String _makeJwt({required String sid, required String loginName}) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
  final exp =
      DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/
      1000;
  final payload = base64Url.encode(
    utf8.encode(jsonEncode({'sid': sid, 'loginName': loginName, 'exp': exp})),
  );
  return '$header.$payload.sig';
}

CasHttpResponse _okJson(Uri uri, Object? data) {
  return CasHttpResponse(
    statusCode: 200,
    uri: uri,
    headers: const {'content-type': 'application/json'},
    body: jsonEncode({'code': 200, 'msg': '成功', 'data': data}),
  );
}

void main() {
  group('CourseLeave models & CjglClient asset URL resolution', () {
    test('resolveAssetUrl handles bare OSS tokens and full paths', () {
      final client = CjglClient(
        CasClient(
          transport: _FakeHttpTransport((req) => _okJson(req.uri, null)),
        ),
      );
      expect(
        client.resolveAssetUrl('e7d457aaec3a4d74b60b8c7abfb9cef0.jpeg'),
        'https://cjimg.hzcu.edu.cn/gungnir-static/e7d457aaec3a4d74b60b8c7abfb9cef0.jpeg',
      );
      expect(
        client.resolveAssetUrl('/gungnir-static/abc.png'),
        'https://cjimg.hzcu.edu.cn/gungnir-static/abc.png',
      );
      expect(
        client.resolveAssetUrl('https://example.com/a.jpg'),
        'https://example.com/a.jpg',
      );
    });

    test('LeaveSubmitRequest serializes ZUCC submit_audit payload', () {
      const applicant = LeaveApplicantInfo(
        userSid: '134378',
        userDefinedNo: '32300001',
        userName: '测试同学',
        classId: '3072',
        className: '软件工程2504',
        tel: '13800138000',
      );
      const enrolled = LeaveCourseOption(
        cid: '49870',
        className: '马克思主义基本原理',
        teaName: '胡小波',
        teachers: [
          LeaveTeacherInfo(teaName: '胡小波', teaUserDefinedNo: 'C19006'),
        ],
      );
      const manual = LeaveCourseOption(
        cid: 'manual_1',
        className: '选修实践课',
        teaName: '王老师',
        teachers: [LeaveTeacherInfo(teaName: '王老师')],
        isManual: true,
      );
      final req = LeaveSubmitRequest(
        applicant: applicant,
        beginTime: DateTime(2026, 12, 28, 9, 30, 45),
        endTime: DateTime(2026, 12, 28, 12, 35, 20),
        leaveType: '病假',
        reason: '发烧就诊',
        courses: const [enrolled, manual],
        natureCode: 'S200006',
        pictureVoucher: 'voucher123.jpeg',
        createTime: DateTime(2026, 12, 28, 8, 0),
      );

      final body = req.toApiBody();
      final items = body['items'] as Map<String, Object?>;
      expect(items['userSid'], '134378');
      expect(items['classId'], '3072');
      expect(items['pictureVoucher'], 'voucher123.jpeg');
      expect(items['natureCode'], 'S200006');
      expect(items['leaveType'], '病假');
      // Seconds are floored to the start of the minute.
      expect(
        items['beginTime'],
        DateTime(2026, 12, 28, 9, 30).millisecondsSinceEpoch,
      );
      expect(
        items['endTime'],
        DateTime(2026, 12, 28, 12, 35).millisecondsSinceEpoch,
      );

      final courseList = items['courseList'] as List<Object?>;
      expect(courseList, hasLength(2));
      expect((courseList[0] as Map)['courseSid'], 49870);
      expect((courseList[1] as Map)['courseSid'], '');
    });
  });

  group('CourseLeave UI end-to-end flow', () {
    CasHttpTransport buildMockTransport({
      required List<Map<String, Object?>> submittedPayloads,
      required List<String> deletedIds,
      required List<String> uploadedFiles,
    }) {
      final jwt = _makeJwt(sid: '134378', loginName: '32300001');
      return _FakeHttpTransport((req) {
        if (req.uri.host == 'ca.hzcu.edu.cn') {
          final target = req.uri.queryParameters['service'] ?? '';
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: {'location': '$target&ticket=ST-leave-1'},
            body: '',
          );
        }
        if (req.uri.host == 'cjgl.hzcu.edu.cn' && req.uri.path == '/ua/login') {
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: {
              'location':
                  'https://cjgl.hzcu.edu.cn/leave/student?appCode=6&token=$jwt',
            },
            body: '',
          );
        }
        if (req.uri.host == 'cjgl.hzcu.edu.cn' &&
            req.uri.path == '/leave/student') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: '<html></html>',
          );
        }

        final path = req.uri.path;
        if (path ==
            '/dapi/v2/relationship/relationship_service/get_user_by_token') {
          return _okJson(req.uri, {
            'user': {
              'sid': '134378',
              'userDefinedNo': '32300001',
              'name': '测试同学',
              'phone': '13800138000',
            },
            'clazz': {'sid': '3072', 'clazz': '软件工程2504'},
          });
        }
        if (path ==
            '/dapi/v2/school_manager/ask_for_leave_base_service/get_my_apply_ask_for_leave_base_list') {
          return _okJson(req.uri, {
            'total': 1,
            'pageSize': 20,
            'pageNum': 0,
            'data': [
              {
                'id': 'leave-rec-1',
                'wfdId': 'wfd-1',
                'title': '工程经济学',
                'courseName': '工程经济学',
                'leaveType': '病假',
                'state': 'approving',
                'stateName': '审核中',
                'status': 'normal',
                'statusName': '',
                'flowCode': 'askForLeaveForZucc',
                'flowName': '学生自主请假',
                'flowStateCode': 'running',
                'flowStateName': '审核中',
                'createTime': '2026-12-20 10:00:00',
              },
            ],
          });
        }
        if (path ==
            '/dapi/v2/school_manager/ask_for_leave_for_zucc_service/get_ask_for_leave_detail') {
          return _okJson(req.uri, {
            'id': 'leave-rec-1',
            'wfdId': 'wfd-1',
            'cancel': true,
            'reason': '校医院复查',
            'natureCode': 'S200006',
            'approveStateName': '审核中',
            'pictureVoucher': '',
            'userName': '测试同学',
            'courseName': '工程经济学',
            'leaveType': '病假',
            'askForLeaveFlowType': 'running',
            'askForLeaveFlowTypeName': '审核中',
            'beginTime': '2026-12-29 08:00:00',
            'endTime': '2026-12-29 10:00:00',
          });
        }
        if (path ==
            '/dapi/v2/workflow/query_service/find_flow_all_approve_data') {
          return _okJson(req.uri, [
            {
              'id': 'n1',
              'code': 'initiating',
              'name': '发起',
              'executors': [
                {'userId': '134378', 'username': '测试同学'},
              ],
              'finishTime': '2026-12-20T10:00:00+08:00',
              'result': '提交',
              'remark': '',
            },
            {
              'id': 'n2',
              'code': 'headTeacherApproving',
              'name': '班主任审核',
              'executors': [
                {'userId': '99', 'username': '薛老师'},
              ],
              'result': '',
              'remark': '',
            },
          ]);
        }
        if (path == '/dapi/v2/assist/constant_service/get_value_by_code') {
          final body = jsonDecode(req.body ?? '{}') as Map;
          if (body['code'] == 'leaveType') {
            return _okJson(req.uri, ['疫情请假', '病假', '事假', '公假']);
          }
          if (body['code'] == 'allowCompensatoryLeave') {
            return _okJson(req.uri, false);
          }
        }
        if (path ==
            '/dapi/v2/school_manager/class_service/get_course_nature_list') {
          return _okJson(req.uri, [
            {'code': 'S200006', 'rank': 1, 'content': '文化课'},
            {'code': 'S200007', 'rank': 2, 'content': '实践教育'},
          ]);
        }
        if (path ==
            '/dapi/v2/school_manager/class_service/get_class_info_by_uid') {
          return _okJson(req.uri, [
            {
              'cid': 49870,
              'className': '马克思主义基本原理',
              'teaName': '胡小波',
              'natureCode': 'S200006',
              'teacherInfoList': [
                {'teaName': '胡小波', 'teaUserDefinedNO': 'C19006'},
              ],
            },
            {
              'cid': 50120,
              'className': '数据结构与算法',
              'teaName': '唐老师',
              'natureCode': 'S200006',
              'teacherInfoList': [
                {'teaName': '唐老师', 'teaUserDefinedNO': 'C20011'},
              ],
            },
          ]);
        }
        if (path == '/oss/multi_upload') {
          expect(req.bodyBytes, isNotNull);
          expect(req.headers['Content-Type'], contains('multipart/form-data'));
          uploadedFiles.add(utf8.decode(req.bodyBytes!, allowMalformed: true));
          return _okJson(req.uri, [
            {
              'token': 'uploaded_voucher_token.jpg',
              'filename': 'voucher.jpg',
              'size': req.bodyBytes!.length,
            },
          ]);
        }
        if (path ==
            '/dapi/v2/school_manager/ask_for_leave_for_zucc_service/submit_audit') {
          submittedPayloads.add(
            Map<String, Object?>.from(jsonDecode(req.body ?? '{}') as Map),
          );
          return _okJson(req.uri, {'id': 'new-leave-99'});
        }
        if (path ==
            '/dapi/v2/school_manager/ask_for_leave_for_zucc_service/cancel_ask_for_leave') {
          final body = jsonDecode(req.body ?? '{}') as Map;
          deletedIds.add('${body['id']}');
          return _okJson(req.uri, true);
        }
        return _okJson(req.uri, null);
      });
    }

    Future<MemoryCasCredentialStore> boundCasStore() async {
      final store = MemoryCasCredentialStore();
      await store.saveCredentials(
        const CasCredentials(username: '32300001', password: 'pw'),
      );
      await store.saveSession(
        CasSession(
          username: '32300001',
          tgcCookieName: 'CASTGC',
          tgcValue: 'TGT-leave-1',
          issuedAt: DateTime.now(),
          expiresAt: DateTime.now().add(const Duration(hours: 8)),
        ),
      );
      return store;
    }

    testWidgets('列表页底部 FAB 发起请假，详情页查看审批流程与删除请假单', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final submitted = <Map<String, Object?>>[];
      final deleted = <String>[];
      final uploaded = <String>[];
      final casStore = await boundCasStore();
      final transport = buildMockTransport(
        submittedPayloads: submitted,
        deletedIds: deleted,
        uploadedFiles: uploaded,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(_MemPrefs()),
            casCredentialStoreProvider.overrideWithValue(casStore),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
            leaveImagePickerProvider.overrideWithValue(
              _FakeLeaveImagePicker(
                LeaveVoucherFile(
                  filename: 'voucher.jpg',
                  bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: CourseLeavePage()),
        ),
      );
      await tester.pumpAndSettle();

      // Leave list renders with bottom FAB 「发起请假」 (not awkward top-right button).
      expect(find.text('工程经济学'), findsOneWidget);
      expect(find.text('审核中'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.text('发起请假'), findsOneWidget);

      // Tap record to inspect approval flow and delete pending leave.
      await tester.tap(find.text('工程经济学'));
      await tester.pumpAndSettle();

      expect(find.text('请假流程'), findsOneWidget);
      expect(find.text('班主任审核'), findsOneWidget);
      expect(find.text('校医院复查'), findsOneWidget);
      expect(find.text('删除请假单'), findsOneWidget);

      await tester.tap(find.text('删除请假单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(deleted, ['leave-rec-1']);
    });

    testWidgets('日程表快速请假自动预填 -20/+20 时段、匹配在修课程并完成上传与提交', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final submitted = <Map<String, Object?>>[];
      final deleted = <String>[];
      final uploaded = <String>[];
      final casStore = await boundCasStore();
      final transport = buildMockTransport(
        submittedPayloads: submitted,
        deletedIds: deleted,
        uploadedFiles: uploaded,
      );
      final fakePicker = _FakeLeaveImagePicker(
        LeaveVoucherFile(
          filename: 'note.jpg',
          bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
        ),
      );

      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final draft = QuickLeaveDraft.fromCourse(
        ScheduleItem(
          id: 'c-quick',
          title: '数据结构与算法',
          type: ScheduleType.course,
          date: tomorrow,
          startMinute: 13 * 60 + 30,
          endMinute: 15 * 60 + 5,
          teacher: '唐老师',
          location: '文3-501',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(_MemPrefs()),
            casCredentialStoreProvider.overrideWithValue(casStore),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
            leaveImagePickerProvider.overrideWithValue(fakePicker),
          ],
          child: MaterialApp(home: CourseLeaveFormPage(draft: draft)),
        ),
      );
      await tester.pumpAndSettle();

      // Quick leave pre-filled 13:10-15:25 and auto-matched the real enrolled course!
      expect(find.text('13:10-15:25'), findsOneWidget);
      expect(find.text('数据结构与算法 - 唐老师'), findsOneWidget);
      expect(find.text('点击选择请假课程'), findsNothing);
      expect(find.text('也可在日程表点击课程详情快速请假。'), findsOneWidget);

      // Course picker shows only 文化课 in reversed order, without 实践教育 or 其他课程.
      await tester.tap(find.text('修改'));
      await tester.pumpAndSettle();
      expect(find.text('实践教育'), findsNothing);
      expect(find.text('其他课程'), findsNothing);
      final dsY = tester.getTopLeft(find.text('数据结构与算法')).dy;
      final marxY = tester.getTopLeft(find.text('马克思主义基本原理')).dy;
      expect(dsY, lessThan(marxY));
      await tester.tap(find.textContaining('确定'));
      await tester.pumpAndSettle();

      // Leave type is a compact picker row; opening it filters out 疫情请假.
      expect(find.text('病假'), findsOneWidget);
      await tester.tap(find.text('请假类型'));
      await tester.pumpAndSettle();
      expect(find.text('疫情请假'), findsNothing);
      await tester.tap(find.text('事假'));
      await tester.pumpAndSettle();
      expect(find.text('事假'), findsOneWidget);

      // Enter reason, verify keyboard dismisses on Done / tapping outside, then pick voucher.
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '身体不适需要就医');
      await tester.pumpAndSettle();
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.textInputAction, TextInputAction.done);
      expect(textField.focusNode?.hasFocus, isTrue);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(textField.focusNode?.hasFocus, isFalse);

      // Re-focus and tap outside to verify tap-outside dismissal too.
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(textField.focusNode?.hasFocus, isTrue);
      await tester.tap(find.text('请假原因'));
      await tester.pumpAndSettle();
      expect(textField.focusNode?.hasFocus, isFalse);

      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await tester.pumpAndSettle();
      await tester.tap(find.text('上传请假凭证'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从相册选择'));
      await tester.pumpAndSettle();
      expect(fakePicker.calls, 1);
      expect(find.text('note.jpg'), findsOneWidget);

      // Submit leave and confirm dialog.
      await tester.tap(find.text('提交请假'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(uploaded, hasLength(1));
      expect(submitted, hasLength(1));
      final items = submitted.first['items'] as Map<String, Object?>;
      expect(items['pictureVoucher'], 'uploaded_voucher_token.jpg');
      expect(items['reason'], '身体不适需要就医');
      expect(items['leaveType'], '事假');
      final courseList = items['courseList'] as List<Object?>;
      // Matched official enrolled course cid=50120 instead of empty manual sid!
      expect((courseList.first as Map)['courseSid'], 50120);
      expect((courseList.first as Map)['name'], '数据结构与算法');
    });
  });
}
