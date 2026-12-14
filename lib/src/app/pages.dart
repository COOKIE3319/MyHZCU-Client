import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/cas_login_page.dart';
import '../features/dorm_lock/home_dorm_card.dart';
import '../features/schedule/home_schedule_card.dart';
import '../features/services/service_catalog.dart';
import '../features/services/services_page.dart';
import '../features/settings/settings_page.dart';
import '../features/yimatong/home_balance_card.dart';
import 'destinations.dart';
import 'theme.dart';

const double contentMaxWidth = 960;

class DestinationPage extends StatelessWidget {
  const DestinationPage(this.destination, {super.key});

  final AppDestination destination;

  @override
  Widget build(BuildContext context) {
    if (destination == AppDestination.services) {
      return const ServicesCatalogPageBody();
    }

    final theme = Theme.of(context);
    final content = switch (destination) {
      AppDestination.home => const _HomeContent(),
      AppDestination.services => const SizedBox.shrink(),
      AppDestination.community => const _PagePanel(
        icon: Icons.forum_outlined,
        title: '校园树洞',
        description: '校园交流、话题讨论与匿名发帖将在社区开放。',
      ),
      AppDestination.messages => const _PagePanel(
        icon: Icons.notifications_none_outlined,
        title: '暂无消息',
        description: '校园通知、服务消息和社区互动将在这里汇总。',
      ),
      AppDestination.profile => const _ProfileContent(),
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = constraints.maxWidth < 600
            ? spaceMedium
            : spaceExtraLarge;

        return ListView(
          key: PageStorageKey(destination.path),
          primary: false,
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: spaceLarge,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: contentMaxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      destination.label,
                      style: theme.textTheme.headlineMedium,
                      semanticsLabel: '${destination.label}页面',
                    ),
                    const SizedBox(height: spaceMedium),
                    content,
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HomeContent extends StatelessWidget {
  const _HomeContent();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HomeScheduleCard(),
        const SizedBox(height: spaceMedium),
        const HomeYimatongBalanceCard(),
        const SizedBox(height: spaceMedium),
        const HomeDormCard(),
        const SizedBox(height: spaceMedium),
        Card.outlined(
          clipBehavior: Clip.antiAlias,
          color: colors.surfaceContainerLow,
          child: InkWell(
            onTap: () => context.pushNamed(guideRoute),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: spaceMedium,
                vertical: 14,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.menu_book_outlined,
                    size: 22,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '使用教程',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: spaceMedium),
        const HomeQuickServicesSection(),
      ],
    );
  }
}

class _ProfileContent extends StatelessWidget {
  const _ProfileContent();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card.outlined(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('MyHZCU 账号'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  final messenger = ScaffoldMessenger.maybeOf(context);
                  messenger?.hideCurrentSnackBar();
                  messenger?.showSnackBar(
                    const SnackBar(
                      content: Text('当前未开放注册'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
              ),
              const Divider(height: 1, indent: spaceMedium),
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('校园身份'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.goNamed(campusIdentityRoute),
              ),
            ],
          ),
        ),
        const SizedBox(height: spaceMedium),
        Card.outlined(
          child: ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('设置'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.goNamed(settingsRoute),
          ),
        ),
      ],
    );
  }
}

class _PagePanel extends StatelessWidget {
  const _PagePanel({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      child: ListTile(
        contentPadding: const EdgeInsets.all(spaceMedium),
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(description),
      ),
    );
  }
}
