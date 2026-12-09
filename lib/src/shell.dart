import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'destinations.dart';
import 'theme.dart';

const double navigationRailMinWidth = 600;
const double navigationDrawerMinWidth = 840;
const double navigationDrawerWidth = 224;

class AppShell extends ConsumerWidget {
  const AppShell({required this.destination, required this.child, super.key});

  final AppDestination destination;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const destinations = AppDestination.values;
    final selectedIndex = destination.index;
    final themeMode = ref.watch(themeModeProvider);
    void selectDestination(int index) {
      if (index != selectedIndex) context.go(destinations[index].path);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < navigationRailMinWidth;
        final useDrawer = constraints.maxWidth >= navigationDrawerMinWidth;

        return Scaffold(
          appBar: AppBar(
            title: const Text('我的城院'),
            actions: [
              PopupMenuButton<ThemeMode>(
                icon: const Icon(Icons.contrast),
                tooltip: '外观',
                onSelected: ref.read(themeModeProvider.notifier).select,
                itemBuilder: (context) => [
                  CheckedPopupMenuItem(
                    value: ThemeMode.system,
                    checked: themeMode == ThemeMode.system,
                    child: const Text('跟随系统'),
                  ),
                  CheckedPopupMenuItem(
                    value: ThemeMode.light,
                    checked: themeMode == ThemeMode.light,
                    child: const Text('浅色'),
                  ),
                  CheckedPopupMenuItem(
                    value: ThemeMode.dark,
                    checked: themeMode == ThemeMode.dark,
                    child: const Text('深色'),
                  ),
                ],
              ),
            ],
          ),
          bottomNavigationBar: compact
              ? NavigationBar(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: selectDestination,
                  destinations: [
                    for (final item in destinations)
                      NavigationDestination(
                        icon: Icon(item.icon),
                        selectedIcon: Icon(item.selectedIcon),
                        label: item.label,
                      ),
                  ],
                )
              : null,
          body: SafeArea(
            top: false,
            bottom: !compact,
            child: compact
                ? child
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (useDrawer)
                        SizedBox(
                          width: navigationDrawerWidth,
                          child: NavigationDrawer(
                            selectedIndex: selectedIndex,
                            onDestinationSelected: selectDestination,
                            children: [
                              for (final item in destinations)
                                NavigationDrawerDestination(
                                  icon: Icon(item.icon),
                                  selectedIcon: Icon(item.selectedIcon),
                                  label: Text(item.label),
                                ),
                            ],
                          ),
                        )
                      else
                        NavigationRail(
                          selectedIndex: selectedIndex,
                          onDestinationSelected: selectDestination,
                          labelType: NavigationRailLabelType.all,
                          scrollable: true,
                          destinations: [
                            for (final item in destinations)
                              NavigationRailDestination(
                                icon: Icon(item.icon),
                                selectedIcon: Icon(item.selectedIcon),
                                label: Text(item.label),
                              ),
                          ],
                        ),
                      const VerticalDivider(width: 1),
                      Expanded(child: child),
                    ],
                  ),
          ),
        );
      },
    );
  }
}
