import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/app/app.dart';
import 'src/app/theme.dart';
import 'src/core/debug/debug_store.dart';
import 'src/features/schedule/schedule_controller.dart';
import 'src/features/services/service_catalog.dart';
import 'src/features/yimatong/yimatong_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferencesWithCache? preferences;
  try {
    preferences = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: {
          ...appearancePreferenceKeys,
          ...debugPreferenceKeys,
          ...schedulePreferenceKeys,
          ...servicePreferenceKeys,
          ...yimatongPreferenceKeys,
        },
      ),
    );
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stack),
    );
  }
  runApp(
    ProviderScope(
      overrides: [appearancePreferencesProvider.overrideWithValue(preferences)],
      child: const MyHzcuApp(),
    ),
  );
}
