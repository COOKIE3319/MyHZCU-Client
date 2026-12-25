import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_hzcu/src/app/app.dart';
import 'package:my_hzcu/src/app/destinations.dart';
import 'package:my_hzcu/src/app/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestPreferences extends Fake implements SharedPreferencesWithCache {
  final _values = <String, Object>{};

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  Future<void> setString(String key, String value) async {
    _values[key] = value;
  }

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  Future<void> setBool(String key, bool value) async {
    _values[key] = value;
  }
}

void main() {
  void setTestWindow(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> launchApp(
    WidgetTester tester, {
    SharedPreferencesWithCache? preferences,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appearancePreferencesProvider.overrideWithValue(preferences),
        ],
        child: const MyHzcuApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tab(String label) {
    return find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );
  }

  testWidgets('手机可以切换五个一级页面', (tester) async {
    setTestWindow(tester, const Size(390, 844));
    await launchApp(tester);
    expect(find.text('常用服务'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
      'MyHZCU',
    );

    for (final (label, content) in [
      ('服务', '学习与教务'),
      ('社区', '校园树洞'),
      ('消息', '暂无消息'),
      ('我的', '校园身份'),
      ('首页', '常用服务'),
    ]) {
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      expect(find.text(content), findsOneWidget);
    }

    await tester.tap(tab('我的'));
    await tester.pumpAndSettle();
    expect(find.text('外部系统授权'), findsNothing);
    await tester.tap(find.text('MyHZCU 账号'));
    await tester.pumpAndSettle();
    expect(find.text('当前未开放注册'), findsOneWidget);
  });

  testWidgets('窗口经过导航断点时保留当前页面', (tester) async {
    setTestWindow(tester, const Size(599, 768));
    await launchApp(tester);
    await tester.tap(tab('服务'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );

    tester.view.physicalSize = const Size(600, 400);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      1,
    );

    tester.view.physicalSize = const Size(840, 768);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<NavigationDrawer>(find.byType(NavigationDrawer))
          .selectedIndex,
      1,
    );
    expect(find.text('学习与教务'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从我的进入两级设置并保存深浅模式与主题色', (tester) async {
    setTestWindow(tester, const Size(390, 844));
    final preferences = _TestPreferences();
    await launchApp(tester, preferences: preferences);

    await tester.tap(tab('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('页面与显示'));
    await tester.pumpAndSettle();
    // Light mode shows 白色; dark mode switches its label to 黑色.
    expect(find.text('白色'), findsOneWidget);
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(find.text('黑色'), findsOneWidget);

    await tester.tap(find.text('黑色'));
    await tester.pumpAndSettle();
    var app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(
      app.darkTheme?.colorScheme.primary,
      buildTheme(Brightness.dark, AppThemeColor.monochrome).colorScheme.primary,
    );

    // Custom color picker saves and persists user-picked hex color.
    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '#E53935');
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用主题色'));
    await tester.pumpAndSettle();

    app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(
      app.darkTheme?.colorScheme.primary,
      buildTheme(
        Brightness.dark,
        AppThemeColor.custom,
        customColor: const Color(0xFFE53935),
      ).colorScheme.primary,
    );

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('MyHZCU 账号'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await launchApp(tester, preferences: preferences);
    final reopenedApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(reopenedApp.themeMode, ThemeMode.dark);
    expect(
      reopenedApp.darkTheme?.colorScheme.primary,
      app.darkTheme?.colorScheme.primary,
    );
  });

  testWidgets(
    '标签页根据顺序双向滑动且新旧页面同时淡入淡出',
    (tester) async {
      setTestWindow(tester, const Size(390, 844));
      await launchApp(tester);

      Finder layer(AppDestination destination) =>
          find.byKey(ValueKey(destination));

      void checkMovement(AppDestination destination, Matcher direction) {
        final slide = tester.widget<SlideTransition>(layer(destination));
        final fade = tester.widget<FadeTransition>(
          find
              .descendant(
                of: layer(destination),
                matching: find.byType(FadeTransition),
              )
              .first,
        );
        expect(slide.position.value.dx, direction);
        expect(fade.opacity.value, inExclusiveRange(0.0, 1.0));
      }

      await tester.tap(tab('消息'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      checkMovement(AppDestination.home, lessThan(0));
      checkMovement(AppDestination.messages, greaterThan(0));
      await tester.pumpAndSettle();
      expect(layer(AppDestination.home), findsNothing);

      await tester.tap(tab('首页'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 130));
      checkMovement(AppDestination.messages, greaterThan(0));
      checkMovement(AppDestination.home, lessThan(0));
      await tester.pumpAndSettle();
      expect(layer(AppDestination.messages), findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );
}
