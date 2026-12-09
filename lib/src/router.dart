import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'destinations.dart';
import 'settings.dart';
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
            if (destination == AppDestination.profile)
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
                ],
              ),
          ],
        ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
