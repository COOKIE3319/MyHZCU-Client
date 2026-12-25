import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/cas_login_page.dart';
import '../features/academic/course_selection_page.dart';
import '../features/academic/exams_page.dart';
import '../features/academic/grades_page.dart';
import '../features/course_leave/course_leave_page.dart';
import '../features/dorm_lock/dorm_lock_page.dart';
import '../features/schedule/schedule_models.dart';
import '../features/schedule/schedule_page.dart';
import '../features/services/service_catalog.dart';
import '../features/services/services_page.dart';
import '../features/settings/settings_page.dart';
import '../features/user_info/user_info_edit_page.dart';
import '../features/user_info/user_info_page.dart';
import '../features/yimatong/yimatong_card_info_page.dart';
import '../features/yimatong/yimatong_page.dart';
import 'destinations.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      for (final destination in AppDestination.values)
        GoRoute(
          path: destination.path,
          // Keep the tab content mounted when the selected route changes.
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: const ValueKey('primary-navigation'),
            child: AppShell(destination: destination),
          ),
          routes: [
            if (destination == AppDestination.services) ...[
              GoRoute(
                path: 'schedule',
                name: scheduleRoute,
                builder: (context, state) => const SchedulePage(),
              ),
              GoRoute(
                path: 'exams',
                name: examsRoute,
                builder: (context, state) => const ExamsPage(),
              ),
              GoRoute(
                path: 'grades',
                name: gradesRoute,
                builder: (context, state) => const GradesPage(),
              ),
              GoRoute(
                path: 'course-selection',
                name: courseSelectionRoute,
                builder: (context, state) => const CourseSelectionPage(),
              ),
              GoRoute(
                path: 'guide',
                name: guideRoute,
                builder: (context, state) => const GuidePage(),
              ),
              GoRoute(
                path: 'leave',
                name: leaveRoute,
                builder: (context, state) => CourseLeavePage(
                  draft: state.extra is QuickLeaveDraft
                      ? state.extra as QuickLeaveDraft
                      : null,
                ),
              ),
              GoRoute(
                path: 'yimatong',
                name: yimatongRoute,
                builder: (context, state) => const YimatongPage(),
                routes: [
                  GoRoute(
                    path: 'info',
                    name: yimatongInfoRoute,
                    builder: (context, state) => const YimatongCardInfoPage(),
                  ),
                ],
              ),
              GoRoute(
                path: 'user-info',
                name: userInfoRoute,
                builder: (context, state) => const UserInfoPage(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: userInfoEditRoute,
                    builder: (context, state) => const UserInfoEditPage(),
                  ),
                ],
              ),
              GoRoute(
                path: 'dorm-lock',
                name: dormLockRoute,
                builder: (context, state) => const DormLockPage(),
              ),
              GoRoute(
                path: 'item/:id',
                name: servicePlaceholderRoute,
                builder: (context, state) => ServicePlaceholderPage(
                  serviceId: state.pathParameters['id'] ?? '',
                ),
              ),
            ],
            if (destination == AppDestination.profile) ...[
              GoRoute(
                path: 'campus-identity',
                name: campusIdentityRoute,
                builder: (context, state) => const CampusIdentityPage(),
              ),
              GoRoute(
                path: 'settings',
                name: settingsRoute,
                builder: (context, state) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: 'display',
                    name: displaySettingsRoute,
                    builder: (context, state) => const DisplaySettingsPage(),
                  ),
                  GoRoute(
                    path: 'terms',
                    name: termsSettingsRoute,
                    builder: (context, state) => const TermsSettingsPage(),
                  ),
                ],
              ),
            ],
          ],
        ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
