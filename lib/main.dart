import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/app.dart';
import 'src/debug/debug_store.dart';
import 'src/schedule/schedule_controller.dart';
import 'src/services/service_catalog.dart';
import 'src/theme.dart';
import 'src/yimatong/yimatong_controller.dart';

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
