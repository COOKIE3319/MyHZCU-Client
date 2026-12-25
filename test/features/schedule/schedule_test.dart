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
import 'package:my_hzcu/src/features/schedule/schedule_controller.dart';
import 'package:my_hzcu/src/features/schedule/schedule_layout.dart';
import 'package:my_hzcu/src/features/schedule/schedule_models.dart';
import 'package:my_hzcu/src/features/schedule/timetable_portal_client.dart';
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

class _FakeScheduleTransport implements CasHttpTransport {
  _FakeScheduleTransport(this._handler);

  final CasHttpResponse Function(CasHttpRequest req) _handler;

  @override
  bool get isSupported => true;

  @override
  Future<CasHttpResponse> send(CasHttpRequest request) async =>
      _handler(request);

  @override
  void close() {}
}

void main() {
  group('PortalTimetableClient real HZCU JSON parsing', () {
    test(
      'parses listJcKcb, listZcKcb, and filters listXskcKcb by dsz week range',
      () {
        const jcBody = '''
[
  {"jssj": "08:45", "jc": "1", "wb": "上午", "kssj": "08:00"},
  {"jssj": "09:35", "jc": "2", "wb": "上午", "kssj": "08:50"},
  {"jssj": "16:05", "jc": "8", "wb": "下午", "kssj": "15:20"},
  {"jssj": "16:55", "jc": "9", "wb": "下午", "kssj": "16:10"}
]
''';
        final periods = PortalTimetableClient.parsePeriods(jcBody);
        expect(periods, hasLength(4));
        expect(periods.first.index, 1);
        expect(periods.first.startLabel, '08:00');
        expect(periods.last.index, 9);
        expect(periods.last.endLabel, '16:55');

        const zcBody = '''
[
  {"jssj": "2026-12-06", "djz": "12", "xqmc": "2026-2027学年第1学期", "zc": "第十二周", "xq": "2026-2027-1", "kssj": "2026-11-30", "sfdqz": 0},
  {"jssj": "2026-12-13", "djz": "13", "xqmc": "2026-2027学年第1学期", "zc": "第十三周", "xq": "2026-2027-1", "kssj": "2026-12-07", "sfdqz": 1}
]
''';
        final weeks = PortalTimetableClient.parseWeeks(
          zcBody,
          fallbackNow: DateTime(2026, 12, 12),
        );
        expect(weeks, hasLength(2));
        expect(weeks[1].weekNumber, 13);
        expect(weeks[1].isCurrent, isTrue);
        expect(weeks[1].semester, '2026-2027学年第1学期');
        expect(weeks[1].mondayDate, DateTime(2026, 12, 7));

        const coursesBody = '''
[
  {"zj": "1", "jsz": "15", "ksjc": "8", "jsjc": "9", "ksz": "12", "skjs": "线上教学", "rkls": "刘老师", "dsz": "总体国家安全观<br>{第12-15周|2节/周}<br>刘老师<br>", "kcmc": "总体国家安全观"},
  {"zj": "1", "jsz": "17", "ksjc": "8", "jsjc": "9", "ksz": "10", "skjs": "教六206", "rkls": "刘老师", "dsz": "总体国家安全观<br>{第10-11周,16-17周|2节/周}<br>刘老师<br>", "kcmc": "总体国家安全观"},
  {"zj": "4", "jsz": "17", "ksjc": "1", "jsjc": "2", "ksz": "10", "skjs": "教六406", "rkls": "孙老师", "dsz": "工程经济学<br>{第10-17周|2节/周}<br>孙老师<br>", "kcmc": "工程经济学"}
]
''';
        final courses = PortalTimetableClient.parseCourses(
          coursesBody,
          weekMonday: DateTime(2026, 12, 7),
          weekNumber: 13,
          periods: periods,
        );

        // The 10-11,16-17 duplicate must be filtered out for week 13.
        expect(courses, hasLength(2));
        expect(courses[0].title, '总体国家安全观');
        expect(courses[0].location, '线上教学');
        expect(courses[0].effectiveTeacher, '刘老师');
        expect(courses[0].date, DateTime(2026, 12, 7));
        expect(courses[0].timeRangeLabel, '15:20-16:55');

        expect(courses[1].title, '工程经济学');
        expect(courses[1].location, '教六406');
        expect(courses[1].date, DateTime(2026, 12, 10));
        expect(courses[1].timeRangeLabel, '08:00-09:35');
      },
    );
  });

  group(
    'ScheduleDayLayout real-time positioning, conflicts & QuickLeaveDraft',
    () {
      test('defaults paletteStyle to tonal and never overlaps close non-overlapping items', () {
        expect(
          const ScheduleAppearance().paletteStyle,
          SchedulePaletteStyle.tonal,
        );

        final date = DateTime(2026, 12, 12);
        final lunchA = ScheduleItem(
          id: 'l1',
          title: '午间讨论',
          type: ScheduleType.activity,
          date: date,
          startMinute: 12 * 60 + 20,
          endMinute: 13 * 60,
        );
        final lunchB = ScheduleItem(
          id: 'l2',
          title: '社团签到',
          type: ScheduleType.activity,
          date: date,
          startMinute: 13 * 60 + 5,
          endMinute: 13 * 60 + 25,
        );
        final shortA = ScheduleItem(
          id: 's1',
          title: '短会A',
          type: ScheduleType.other,
          date: date,
          startMinute: 14 * 60,
          endMinute: 14 * 60 + 15,
        );
        final shortB = ScheduleItem(
          id: 's2',
          title: '短会B',
          type: ScheduleType.other,
          date: date,
          startMinute: 14 * 60 + 20,
          endMinute: 14 * 60 + 40,
        );

        final range = ScheduleTimelineRange.compute(
          periods: defaultHzcuBellPeriods,
          weekItems: [lunchA, lunchB, shortA, shortB],
        );
        final placements = ScheduleDayLayout.computeDayPlacements(
          items: [lunchA, lunchB, shortA, shortB],
          range: range,
          rowHeight: 56,
        );

        final pL1 = placements.firstWhere((p) => p.item.id == 'l1');
        final pL2 = placements.firstWhere((p) => p.item.id == 'l2');
        final pS1 = placements.firstWhere((p) => p.item.id == 's1');
        final pS2 = placements.firstWhere((p) => p.item.id == 's2');

        expect(pL1.columnCount, 1);
        expect(pL2.columnCount, 1);
        expect(pL1.top + pL1.height, lessThanOrEqualTo(pL2.top));

        expect(pS1.columnCount, 1);
        expect(pS2.columnCount, 1);
        expect(pS1.top + pS1.height, lessThanOrEqualTo(pS2.top));
      });

      test('splits overlapping schedules into side-by-side columns and defaults missing end time to 90m', () {
        final date = DateTime(2026, 12, 12);
        final course = ScheduleItem(
          id: 'c1',
          title: '线性代数',
          type: ScheduleType.course,
          date: date,
          startMinute: 8 * 60,
          endMinute: 9 * 60 + 35,
          location: '理四404',
          teacher: '王老师',
        );
        final overlapActivity = ScheduleItem(
          id: 'a1',
          title: '宣讲会',
          type: ScheduleType.activity,
          date: date,
          startMinute: 8 * 60 + 30,
          // No end time -> displays only `08:30`, renders 90 minutes (until 10:00).
          location: '教五514',
        );
        final evening = ScheduleItem(
          id: 'e1',
          title: '微积分考试',
          type: ScheduleType.exam,
          date: date,
          startMinute: 18 * 60 + 30,
          endMinute: 20 * 60,
          location: '教三114',
        );

        expect(overlapActivity.timeRangeLabel, '08:30');
        expect(overlapActivity.effectiveEndMinute, 10 * 60);

        final range = ScheduleTimelineRange.compute(
          periods: defaultHzcuBellPeriods,
          weekItems: [course, overlapActivity, evening],
        );
        final placements = ScheduleDayLayout.computeDayPlacements(
          items: [course, overlapActivity, evening],
          range: range,
          rowHeight: 56,
        );

        expect(placements, hasLength(3));
        final pCourse = placements.firstWhere((p) => p.item.id == 'c1');
        final pAct = placements.firstWhere((p) => p.item.id == 'a1');
        final pEve = placements.firstWhere((p) => p.item.id == 'e1');

        expect(pCourse.columnCount, 2);
        expect(pAct.columnCount, 2);
        expect(pCourse.columnIndex, isNot(pAct.columnIndex));
        expect(pEve.columnCount, 1);

        final leave = QuickLeaveDraft.fromCourse(course);
        expect(leave.startMinute, 7 * 60 + 40);
        expect(leave.endMinute, 9 * 60 + 55);
        expect(leave.courseTitle, '线性代数');
        expect(leave.teacher, '王老师');
      });
    },
  );

  group('Home Schedule Card, Services Index, & Timetable UI', () {
    testWidgets('首页横向日程卡片、详情抽屉快速请假与服务索引页交互正常', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final prefs = _MemPrefs();
      final container = ProviderContainer(
        overrides: [
          appearancePreferencesProvider.overrideWithValue(prefs),
          casCredentialStoreProvider.overrideWithValue(
            MemoryCasCredentialStore(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      await container
          .read(scheduleProvider.notifier)
          .addItem(
            ScheduleItem(
              id: 'test-course-1',
              title: '数据结构与算法',
              type: ScheduleType.course,
              date: tomorrow,
              startMinute: 13 * 60 + 30,
              endMinute: 15 * 60 + 5,
              location: '文3-501',
              teacher: '唐老师',
            ),
          );
      await container
          .read(scheduleProvider.notifier)
          .addItem(
            ScheduleItem(
              id: 'test-act-1',
              title: '义务维修活动',
              type: ScheduleType.activity,
              date: tomorrow,
              startMinute: 18 * 60 + 30,
              location: '教五514',
            ),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MyHzcuApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Home card shows tomorrow's 2 items with large type watermarks.
      expect(find.text('明日有 2 个日程安排'), findsOneWidget);
      expect(find.text('数据结构与算法'), findsOneWidget);
      expect(find.text('课'), findsOneWidget);
      expect(find.text('活'), findsOneWidget);

      // Tapping the schedule card navigates straight to SchedulePage.
      await tester.tap(find.text('明日有 2 个日程安排'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

      // Open course detail drawer and trigger 「快速请假」.
      final courseBlock = find.text('数据结构与算法');
      if (courseBlock.evaluate().isNotEmpty) {
        await tester.tap(courseBlock.first);
        await tester.pumpAndSettle();
        expect(find.text('快速请假'), findsOneWidget);
        expect(find.text('唐老师'), findsOneWidget);

        await tester.tap(find.text('快速请假'));
        await tester.pumpAndSettle();
        expect(find.text('课程请假'), findsOneWidget);
        expect(find.text('13:10-15:25'), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }

      // Return to Home, then open Services page and verify right-side index bar.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('服务'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('学习与教务'), findsOneWidget);
      expect(find.text('教务'), findsOneWidget);
      expect(find.text('生活'), findsOneWidget);
      expect(find.text('指南'), findsOneWidget);
    });

    test('syncFromPortal also syncs JW exams into schedule without losing user items', () async {
      final prefs = _MemPrefs();
      final store = MemoryCasCredentialStore();
      final now = DateTime.now();
      await store.saveCredentials(
        const CasCredentials(username: '32300001', password: 'secret'),
      );
      await store.saveSession(
        CasSession(
          username: '32300001',
          tgcCookieName: 'CASTGC',
          tgcValue: 'TGT-sync-test',
          issuedAt: now,
          expiresAt: now.add(const Duration(hours: 8)),
        ),
      );

      final transport = _FakeScheduleTransport((req) {
        if (req.uri.path.endsWith('/ydmh/api/casUser')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'code': '200',
              'data': {
                'code': '200',
                'user': {'token': 'portal-token-1', 'xh': '32300001'},
              },
            }),
          );
        }
        if (req.uri.path.endsWith('/ydmh/api/txxx')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'code': 200,
              'data': {'xm': '测试同学', 'xh': '32300001'},
            }),
          );
        }
        if (req.uri.path.endsWith('/ydmh/api/listJcKcb')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode([
              {'jc': '1', 'kssj': '08:00', 'jssj': '08:45'},
              {'jc': '2', 'kssj': '08:50', 'jssj': '09:35'},
            ]),
          );
        }
        if (req.uri.path.endsWith('/ydmh/api/listZcKcb')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode([
              {
                'djz': '13',
                'xqmc': '2026-2027学年第1学期',
                'kssj': '2026-12-07',
                'jssj': '2026-12-13',
                'sfdqz': 1,
              },
            ]),
          );
        }
        if (req.uri.path.endsWith('/ydmh/api/listXskcKcb')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode([
              {
                'zj': '1',
                'ksjc': '1',
                'jsjc': '2',
                'ksz': '1',
                'jsz': '16',
                'skjs': '理四202',
                'rkls': '王老师',
                'dsz': '线性代数<br>{第1-16周}<br>王老师<br>',
                'kcmc': '线性代数',
              },
            ]),
          );
        }
        if (req.uri.host == 'ca.hzcu.edu.cn' && req.uri.path == '/cas/login') {
          final service = req.uri.queryParameters['service'] ?? '';
          return CasHttpResponse(
            statusCode: 302,
            uri: req.uri,
            headers: {'location': '$service?ticket=ST-jw-sync'},
            body: '',
          );
        }
        if (req.uri.host == 'ijw.hzcu.edu.cn' &&
            req.uri.path == '/sso/ddlogin') {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {'set-cookie': 'JSESSIONID=jw-1; Path=/'},
            body: '<html>ok</html>',
          );
        }
        if (req.uri.path.contains('kscx_cxXsksxxIndex.html')) {
          return CasHttpResponse(
            statusCode: 200,
            uri: req.uri,
            headers: const {},
            body: jsonEncode({
              'items': [
                {
                  'kch': 'M101',
                  'kcmc': '线性代数期末考试',
                  'kssj': '2027-01-18(14:00-16:00)',
                  'cdmc': '教三405',
                  'zwh': '9',
                  'ksmc': '期末考试',
                  'ksfs': '闭卷',
                  'jsxx': 'T1/王老师',
                  'xf': '3.0',
                  'xnm': '2026',
                  'xqmmc': '1',
                },
              ],
            }),
          );
        }
        return CasHttpResponse(
          statusCode: 404,
          uri: req.uri,
          headers: const {},
          body: '{}',
        );
      });

      final container = ProviderContainer(
        overrides: [
          appearancePreferencesProvider.overrideWithValue(prefs),
          casCredentialStoreProvider.overrideWithValue(store),
          casClientProvider.overrideWithValue(CasClient(transport: transport)),
        ],
      );
      addTearDown(container.dispose);

      // Wait for CAS cold-start restore.
      container.read(casAuthProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Add a user event first.
      await container
          .read(scheduleProvider.notifier)
          .addItem(
            ScheduleItem(
              id: 'user-1',
              title: '社团例会',
              type: ScheduleType.activity,
              date: DateTime(2026, 12, 8),
              startMinute: 19 * 60,
            ),
          );

      final ok = await container
          .read(scheduleProvider.notifier)
          .syncFromPortal();
      expect(ok, isTrue);

      final items = container.read(scheduleProvider).items;
      expect(items.any((e) => e.id == 'user-1'), isTrue);
      expect(
        items.any(
          (e) => e.source == ScheduleSource.portalCourse && e.title == '线性代数',
        ),
        isTrue,
      );
      final exam = items.firstWhere((e) => e.source == ScheduleSource.jwExam);
      expect(exam.title, '线性代数期末考试');
      expect(exam.type, ScheduleType.exam);
      expect(exam.location, '教三405 · 9号座');
      expect(exam.date, DateTime(2027, 1, 18));
    });
  });
}
