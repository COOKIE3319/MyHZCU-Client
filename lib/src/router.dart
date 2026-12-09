import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'destinations.dart';
import 'pages.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      ShellRoute(
        builder: (context, state, child) {
          final destination = AppDestination.values.firstWhere(
            (destination) => destination.path == state.uri.path,
            orElse: () => AppDestination.home,
          );
          return AppShell(destination: destination, child: child);
        },
        routes: [
          for (final destination in AppDestination.values)
            GoRoute(
              path: destination.path,
              builder: (context, state) => DestinationPage(destination),
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
