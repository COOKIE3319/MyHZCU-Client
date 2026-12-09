import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'destinations.dart';
import 'tab_content.dart';

const double navigationRailMinWidth = 600;
const double navigationDrawerMinWidth = 840;
const double navigationDrawerWidth = 224;

class AppShell extends StatelessWidget {
  const AppShell({required this.destination, super.key});

  final AppDestination destination;

  @override
  Widget build(BuildContext context) {
    const destinations = AppDestination.values;
    final selectedIndex = destination.index;
    void selectDestination(int index) {
      if (index != selectedIndex) context.go(destinations[index].path);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < navigationRailMinWidth;
        final useDrawer = constraints.maxWidth >= navigationDrawerMinWidth;

        return Scaffold(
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
            bottom: !compact,
            child: Row(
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
                else if (!compact)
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
                if (!compact) const VerticalDivider(width: 1),
                Expanded(
                  key: const ValueKey('tab-content'),
                  child: TabContent(destination: destination),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
