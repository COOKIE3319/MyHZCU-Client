import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_hzcu/src/app.dart';

void main() {
  void setTestWindow(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> launchApp(WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: MyHzcuApp()));
    await tester.pumpAndSettle();
  }

  Future<void> selectAppearance(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('外观'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (widget) => widget is InkWell && widget.onTap != null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('手机可以切换五个一级页面', (tester) async {
    setTestWindow(tester, const Size(390, 844));
    await launchApp(tester);
    expect(find.text('城院校园服务'), findsOneWidget);

    for (final (label, content) in [
      ('服务', '学习与教务'),
      ('社区', '校园树洞'),
      ('消息', '暂无消息'),
      ('我的', '外部系统授权'),
      ('首页', '城院校园服务'),
    ]) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(content), findsOneWidget);
    }
  });

  testWidgets('窗口经过导航断点时保留当前页面', (tester) async {
    setTestWindow(tester, const Size(599, 768));
    await launchApp(tester);
    await tester.tap(find.text('浏览服务'));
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

  testWidgets('外观菜单可切换深色并恢复跟随系统', (tester) async {
    setTestWindow(tester, const Size(1280, 800));
    await launchApp(tester);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );

    await selectAppearance(tester, '深色');
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );

    await selectAppearance(tester, '跟随系统');
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );
  });
}
