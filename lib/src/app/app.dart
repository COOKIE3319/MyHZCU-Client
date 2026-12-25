import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/debug/debug_overlay.dart';
import 'router.dart';
import 'theme.dart';

class MyHzcuApp extends ConsumerWidget {
  const MyHzcuApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    return MaterialApp.router(
      title: 'MyHZCU',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildTheme(
        Brightness.light,
        appearance.color,
        customColor: appearance.customColor,
      ),
      darkTheme: buildTheme(
        Brightness.dark,
        appearance.color,
        customColor: appearance.customColor,
      ),
      themeMode: appearance.mode,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        return DebugOverlayHost(child: child ?? const SizedBox.shrink());
      },
    );
  }
}
