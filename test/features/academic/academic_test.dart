import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_hzcu/src/app/theme.dart';
import 'package:my_hzcu/src/core/auth/cas_client.dart';
import 'package:my_hzcu/src/core/auth/cas_controller.dart';
import 'package:my_hzcu/src/core/auth/cas_credential_store.dart';
import 'package:my_hzcu/src/core/auth/cas_http.dart';
import 'package:my_hzcu/src/core/auth/cas_models.dart';
import 'package:my_hzcu/src/core/jw/jw_client.dart';
import 'package:my_hzcu/src/core/jw/jw_models.dart';
import 'package:my_hzcu/src/features/academic/course_selection_drawer.dart';
import 'package:my_hzcu/src/features/academic/course_selection_page.dart';
import 'package:my_hzcu/src/features/academic/exams_page.dart';
import 'package:my_hzcu/src/features/academic/grades_page.dart';
import 'package:my_hzcu/src/features/schedule/schedule_controller.dart';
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

CasHttpResponse _resp(
  Uri uri,
  String body, {
  int statusCode = 200,
  Map<String, String> headers = const {},
}) {
  return CasHttpResponse(
    statusCode: statusCode,
    uri: uri,
    headers: headers,
    body: body,
  );
}

Future<MemoryCasCredentialStore> _seededCasStore() async {
  final store = MemoryCasCredentialStore();
  final now = DateTime.now();
  await store.saveCredentials(
    const CasCredentials(username: '32300001', password: 'secret'),
  );
  await store.saveSession(
    CasSession(
      username: '32300001',
      tgcCookieName: 'CASTGC',
      tgcValue: 'TGT-test-123456',
      issuedAt: now,
      expiresAt: now.add(const Duration(hours: 8)),
    ),
  );
  return store;
}

CasHttpResponse? _handleCasAndJwSso(CasHttpRequest req) {
  if (req.uri.host == 'ca.hzcu.edu.cn' && req.uri.path == '/cas/login') {
    final service = req.uri.queryParameters['service'] ?? '';
    return _resp(
      req.uri,
      '',
      statusCode: 302,
      headers: {'location': '$service?ticket=ST-jw-1'},
    );
  }
  if (req.uri.host == 'ijw.hzcu.edu.cn' && req.uri.path == '/sso/ddlogin') {
    return _resp(
      req.uri,
      '<html>ok</html>',
      headers: {'set-cookie': 'JSESSIONID=jw-sess-1; Path=/'},
    );
  }
  return null;
}

void main() {
  group('JwModels & JwClient parsing', () {
    test('parses exam time and builds ScheduleItem with jwExam source', () {
      final exam = JwExamItem.tryFromApi({
        'kch': 'C0401001',
        'kcmc': '微积分(甲)Ⅰ',
        'kssj': '2027-01-18(14:00-16:00)',
        'cdmc': '教三405',
        'cdxqmc': '北校区',
        'zwh': '7',
        'ksmc': '2026-2027学年第1学期期末考试',
        'ksfs': '闭卷',
        'jsxx': 'C23034/张老师;C11691/李老师',
        'xf': '4.5',
        'xnm': '2026',
        'xqmmc': '1',
      });
      expect(exam, isNotNull);
      expect(exam!.teacherDisplay, '张老师、李老师');
      expect(exam.displayPlace, '教三405 · 7号座');

      final scheduleItem = exam.toScheduleItem();
      expect(scheduleItem, isNotNull);
      expect(scheduleItem!.type, ScheduleType.exam);
      expect(scheduleItem.source, ScheduleSource.jwExam);
      expect(scheduleItem.date, DateTime(2027, 1, 18));
      expect(scheduleItem.startMinute, 14 * 60);
      expect(scheduleItem.endMinute, 16 * 60);
      expect(scheduleItem.customAttributes['座号'], '7');
    });

    test(
      'computes grade summary safely with numeric and non-numeric grades',
      () {
        final grades = [
          JwGradeItem.tryFromApi({
            'kch_id': 'C1',
            'kcmc': '数据结构',
            'jsxm': '王老师',
            'xf': '4.0',
            'cj': '92',
            'jd': '4.50',
            'kcxzmc': '必修',
            'xnm': '2026',
            'xqmmc': '1',
            'jxb_id': 'J1',
          })!,
          JwGradeItem.tryFromApi({
            'kch_id': 'C2',
            'kcmc': '形势与政策',
            'jsxm': '李老师',
            'xf': '1.0',
            'cj': '无效',
            'jd': '',
            'kcxzmc': '必修',
            'xnm': '2026',
            'xqmmc': '1',
            'jxb_id': 'J2',
          })!,
        ];
        expect(grades[0].isExcellent, isTrue);
        expect(grades[1].isFailed, isTrue);

        final summary = JwGradeSummary.fromGrades(grades);
        expect(summary.courseCount, 2);
        expect(summary.totalCredits, 5.0);
        expect(summary.weightedGpa, closeTo(4.5, 0.001));
      },
    );

    test('parses selection index open and closed HTML & breakdown HTML', () {
      const openHtml = '''
      <html>
        <h5>2026-2027学年第2学期 第1轮选课</h5>
        <input type="hidden" name="xkxnm" value="2026" />
        <input type="hidden" name="xkxqm" value="12" />
        <input type="hidden" name="xklc" value="1" />
        <a role="tab" onclick="queryCourse(this,'01','XKKZ_01','2023','0401','1')">主修课程</a>
        <a role="tab" onclick="queryCourse(this,'10','XKKZ_10','2023','0401','2')">通识选修</a>
      </html>
      ''';
      final openIndex = JwClient.parseSelectionIndexHtml(openHtml);
      expect(openIndex.isOpen, isTrue);
      expect(openIndex.year, 2026);
      expect(openIndex.term, 2);
      expect(openIndex.round, '1');
      expect(openIndex.blocks, hasLength(2));
      expect(openIndex.blocks[0].code, '01');
      expect(openIndex.blocks[1].label, '通识选修');

      const closedHtml = '''
      <html>
        <div class="nodata"><span>对不起，当前不属于选课阶段！</span></div>
      </html>
      ''';
      final closedIndex = JwClient.parseSelectionIndexHtml(
        closedHtml,
        fallbackNow: DateTime(2026, 12, 26),
      );
      expect(closedIndex.isOpen, isFalse);
      expect(closedIndex.hasExplicitTerm, isFalse);
      expect(closedIndex.year, 2026);
      expect(closedIndex.term, 2);
      expect(closedIndex.closedNotice, '对不起，当前不属于选课阶段！');

      const breakdownHtml = '''
      <table><tbody>
        <tr><td>【 平时 】</td><td>40%</td><td>95</td></tr>
        <tr><td>【 期末 】</td><td>60%</td><td>90</td></tr>
      </tbody></table>
      ''';
      final rows = JwClient.parseGradeBreakdownHtml(breakdownHtml);
      expect(rows, hasLength(2));
      expect(rows[0].name, '【 平时 】');
      expect(rows[0].ratio, '40%');
      expect(rows[0].score, '95');
    });

    test('parses sessions, weeks, occupancy ranges & selection filters', () {
      expect(parseJwSessions('3-4节'), [3, 4]);
      expect(parseJwWeeks('1-4周(单),6-8周'), [1, 3, 6, 7, 8]);
      expect(formatOccupancyWeekRanges([1, 2, 3, 6, 7]), '1-3周,6-7周');

      const filters = JwSelectionFilters(
        keyword: '线性代数',
        weekdays: [3, 1],
        sessions: [2, 1],
        hasCapacity: '1',
        retake: '0',
        timeConflict: '0',
        courseNature: '01',
        courseGroup: 'a',
      );
      final fields = filters.toFormFields();
      expect(fields['filter_list[0]'], '线性代数');
      expect(fields['sksj_list[0]'], '1');
      expect(fields['sksj_list[1]'], '3');
      expect(fields['skjc_list[0]'], '1');
      expect(fields['skjc_list[1]'], '2');
      expect(fields['yl_list[0]'], '1');
      expect(fields['cxbj_list[0]'], '0');
      expect(fields['sksjct_list[0]'], '0');
      expect(fields['kcxzdm_list[0]'], '01');
      expect(fields['kcgs_list[0]'], 'a');
    });
  });

  group('Academic pages widget tests', () {
    testWidgets('ExamsPage loads exams and syncs them into timetable', (
      tester,
    ) async {
      final store = await _seededCasStore();
      final prefs = _MemPrefs();
      final transport = _FakeHttpTransport((req) {
        final sso = _handleCasAndJwSso(req);
        if (sso != null) {
          return sso;
        }
        if (req.uri.path.contains('kscx_cxXsksxxIndex.html')) {
          return _resp(
            req.uri,
            jsonEncode({
              'items': [
                {
                  'kch': 'E101',
                  'kcmc': '计算机网络',
                  'kssj': '2027-01-19(09:00-11:00)',
                  'cdmc': '理四201',
                  'zwh': '12',
                  'ksmc': '期末考试',
                  'ksfs': '闭卷',
                  'jsxx': 'T01/陈老师',
                  'xf': '3.0',
                  'xnm': '2026',
                  'xqmmc': '1',
                },
              ],
            }),
          );
        }
        return _resp(req.uri, '{}', statusCode: 404);
      });

      final container = ProviderContainer(
        overrides: [
          appearancePreferencesProvider.overrideWithValue(prefs),
          casCredentialStoreProvider.overrideWithValue(store),
          casClientProvider.overrideWithValue(CasClient(transport: transport)),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ExamsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('计算机网络'), findsOneWidget);
      expect(find.text('理四201 · 12号座'), findsOneWidget);

      final syncedExams = container
          .read(scheduleProvider)
          .items
          .where((item) => item.source == ScheduleSource.jwExam)
          .toList();
      expect(syncedExams, hasLength(1));
      expect(syncedExams.first.title, '计算机网络');
      expect(syncedExams.first.type, ScheduleType.exam);
    });

    testWidgets(
      'GradesPage shows GPA summary and opens score breakdown sheet',
      (tester) async {
        final store = await _seededCasStore();
        final prefs = _MemPrefs();
        final transport = _FakeHttpTransport((req) {
          final sso = _handleCasAndJwSso(req);
          if (sso != null) {
            return sso;
          }
          if (req.uri.path.contains('cjcx_cxXsgrcj.html')) {
            return _resp(
              req.uri,
              jsonEncode({
                'items': [
                  {
                    'kch_id': 'G101',
                    'kcmc': '操作系统',
                    'jsxm': '周老师',
                    'jxbmc': '操作系统-01',
                    'xf': '3.5',
                    'cj': '94',
                    'jd': '4.50',
                    'kcxzmc': '专业必修',
                    'kclbmc': '核心课',
                    'ksxz': '正常考试',
                    'kkbmmc': '计算学院',
                    'xnm': '2026',
                    'xqmmc': '1',
                    'jxb_id': 'JXB_OS',
                  },
                ],
              }),
            );
          }
          if (req.uri.path.contains('cjcx_cxCjxqGjh.html')) {
            return _resp(
              req.uri,
              '<table><tbody><tr><td>平时成绩</td><td>40%</td><td>96</td></tr></tbody></table>',
            );
          }
          return _resp(req.uri, '{}', statusCode: 404);
        });

        final container = ProviderContainer(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            casCredentialStoreProvider.overrideWithValue(store),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: GradesPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('操作系统'), findsOneWidget);
        expect(find.text('4.50'), findsOneWidget);
        expect(find.text('3.5'), findsOneWidget);
        expect(find.text('查询'), findsNothing);

        final defaultTermLabel = JwAcademicTerm.defaultForDate(DateTime.now())
            .displayLabel;
        await tester.tap(find.text(defaultTermLabel));
        await tester.pumpAndSettle();
        expect(find.text('选择学年与学期'), findsOneWidget);
        await tester.tap(find.text('全部学年'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
        expect(find.text('全部学年'), findsOneWidget);

        await tester.tap(find.text('操作系统'));
        await tester.pumpAndSettle();
        expect(find.text('成绩分项'), findsOneWidget);
        expect(find.text('平时成绩'), findsOneWidget);
        expect(find.text('96'), findsOneWidget);
      },
    );

    testWidgets(
      'CourseSelectionPage supports manual select/drop & occupancy drawer with zero auto-grab',
      (tester) async {
        final store = await _seededCasStore();
        final prefs = _MemPrefs();
        var isSelected = false;

        final transport = _FakeHttpTransport((req) {
          final sso = _handleCasAndJwSso(req);
          if (sso != null) {
            return sso;
          }
          if (req.uri.path.contains('zzxkyzb_cxZzxkYzbIndex.html')) {
            return _resp(req.uri, '''
              <h5>2026-2027学年第2学期 第1轮</h5>
              <input type="hidden" name="xkxnm" value="2026" />
              <input type="hidden" name="xkxqm" value="12" />
              <a role="tab" onclick="queryCourse(this,'01','XKKZ_01','2023','0401','1')">主修课程</a>
            ''');
          }
          if (req.uri.path.contains('zzxkyzb_cxZzxkYzbDisplay.html')) {
            return _resp(
              req.uri,
              '<input type="hidden" name="rwlx" value="1" />',
            );
          }
          if (req.uri.path.contains('zzxkyzb_cxZzxkYzbPartDisplay.html')) {
            return _resp(
              req.uri,
              jsonEncode({
                'tmpList': [
                  {
                    'kch_id': 'CS301',
                    'kcmc': '编译原理',
                    'xf': '3.0',
                    'kcgsmc': '计算机类',
                    'cxbj': '0',
                    'fxbj': '0',
                  },
                ],
              }),
            );
          }
          if (req.uri.path.contains('zzxkyzbjk_cxJxbWithKchZzxkYzb.html')) {
            return _resp(
              req.uri,
              jsonEncode([
                {
                  'jxb_id': 'CLASS_1',
                  'do_jxb_id': 'DO_1',
                  'jsxx': 'T10/吴老师',
                  'jxbrl': '60',
                  'yxzrs': isSelected ? '41' : '40',
                  'sksj': '星期二第3-4节{1-16周}',
                  'jxdd': '理四302',
                  'kcxzmc': '专业必修',
                  'kkxymc': '计算学院',
                },
              ]),
            );
          }
          if (req.uri.path.contains('zzxkyzb_cxZzxkYzbChoosedDisplay.html')) {
            return _resp(
              req.uri,
              jsonEncode(
                isSelected
                    ? [
                        {
                          'kch_id': 'CS301',
                          'jxb_id': 'CLASS_1',
                          'do_jxb_id': 'DO_1',
                          'kcmc': '编译原理',
                          'jsxx': 'T10/吴老师',
                          'xf': '3.0',
                          'kklxmc': '主修课程',
                          'jxbrs': '60',
                          'yxzrs': '41',
                          'sksj': '星期二第3-4节{1-16周}',
                          'jxdd': '理四302',
                        },
                      ]
                    : [],
              ),
            );
          }
          if (req.uri.path.contains('xskbcx_cxXsKb.html')) {
            return _resp(
              req.uri,
              jsonEncode({
                'kbList': [
                  {
                    'kch_id': 'CS301',
                    'kcmc': '编译原理',
                    'xm': '吴老师',
                    'cdmc': '理四302',
                    'xqj': '2',
                    'jc': '3-4节',
                    'zcd': '1-16周',
                  },
                ],
              }),
            );
          }
          if (req.uri.path.contains('zzxkyzbjk_xkBcZyZzxkYzb.html')) {
            isSelected = true;
            return _resp(req.uri, jsonEncode({'flag': '1'}));
          }
          if (req.uri.path.contains('zzxkyzb_tuikBcZzxkYzb.html')) {
            isSelected = false;
            return _resp(req.uri, '"1"');
          }
          return _resp(req.uri, '{}', statusCode: 404);
        });

        final container = ProviderContainer(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            casCredentialStoreProvider.overrideWithValue(store),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: CourseSelectionPage()),
          ),
        );
        await tester.pumpAndSettle();

        // Strictly verify no auto-grab controls exist.
        expect(find.textContaining('抢课'), findsNothing);
        expect(find.text('主修课程'), findsOneWidget);
        expect(find.text('筛选条件'), findsOneWidget);
        expect(find.text('编译原理'), findsOneWidget);

        // Expand course group and manually select.
        await tester.tap(find.text('编译原理'));
        await tester.pumpAndSettle();
        expect(find.text('吴老师'), findsOneWidget);
        expect(find.text('40/60'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, '选课'));
        await tester.pumpAndSettle();
        expect(isSelected, isTrue);
        expect(find.text('已选与占用 (1)'), findsOneWidget);

        // Open drawer and verify spinner stops once loaded + both tabs work.
        await tester.tap(find.text('已选与占用 (1)'));
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('已选课程 (1)'), findsOneWidget);
        expect(find.text('学期占用'), findsOneWidget);

        await tester.tap(find.text('学期占用'));
        await tester.pumpAndSettle();
        expect(find.text('长周期'), findsOneWidget);

        await tester.tap(find.text('已选课程 (1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, '退课'));
        await tester.pumpAndSettle();
        expect(find.text('确认退掉「编译原理」？'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, '确认退课'));
        await tester.pumpAndSettle();
        expect(isSelected, isFalse);
      },
    );

    testWidgets(
      'CourseSelectionPage displays closed notice while keeping occupancy drawer accessible',
      (tester) async {
        final store = await _seededCasStore();
        final prefs = _MemPrefs();
        final transport = _FakeHttpTransport((req) {
          final sso = _handleCasAndJwSso(req);
          if (sso != null) {
            return sso;
          }
          if (req.uri.path.contains('zzxkyzb_cxZzxkYzbIndex.html')) {
            return _resp(req.uri, '<div class="nodata">对不起，当前不属于选课阶段</div>');
          }
          if (req.uri.path.contains('zzxkyzb_cxZzxkYzbChoosedDisplay.html')) {
            return _resp(req.uri, '[]');
          }
          if (req.uri.path.contains('xskbcx_cxXsKb.html')) {
            return _resp(req.uri, jsonEncode({'kbList': []}));
          }
          return _resp(req.uri, '{}', statusCode: 404);
        });

        final container = ProviderContainer(
          overrides: [
            appearancePreferencesProvider.overrideWithValue(prefs),
            casCredentialStoreProvider.overrideWithValue(store),
            casClientProvider.overrideWithValue(
              CasClient(transport: transport),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: CourseSelectionPage()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('对不起，当前不属于选课阶段'), findsOneWidget);
        expect(find.text('查看已选与占用'), findsOneWidget);
        expect(find.textContaining('抢课'), findsNothing);

        // Open drawer in closed window: spinner must stop and show refresh icon.
        await tester.tap(find.text('查看已选与占用'));
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('学期占用'), findsOneWidget);
      },
    );
  });
}
