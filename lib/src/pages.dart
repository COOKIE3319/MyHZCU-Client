import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'destinations.dart';
import 'settings.dart';
import 'theme.dart';

const double contentMaxWidth = 960;

class DestinationPage extends StatelessWidget {
  const DestinationPage(this.destination, {super.key});

  final AppDestination destination;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = switch (destination) {
      AppDestination.home => const _HomeContent(),
      AppDestination.services => const _ServicesContent(),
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
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card.filled(
          color: colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(spaceLarge),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '城院校园服务',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: spaceSmall),
                Text(
                  '查询教学、生活和活动服务，关注社区与校园消息。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: spaceMedium),
                FilledButton.tonalIcon(
                  onPressed: () => context.go(AppDestination.services.path),
                  icon: const Icon(Icons.widgets_outlined),
                  label: const Text('浏览服务'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: spaceMedium),
        Card.outlined(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.forum_outlined),
                title: const Text('校园树洞'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go(AppDestination.community.path),
              ),
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('查看消息'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go(AppDestination.messages.path),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ServicesContent extends StatelessWidget {
  const _ServicesContent();

  @override
  Widget build(BuildContext context) {
    return const Card.outlined(
      child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.school_outlined),
            title: Text('学习与教务'),
            subtitle: Text('课程表、考试安排与教务通知 · 待接入'),
          ),
          ListTile(
            leading: Icon(Icons.apartment_outlined),
            title: Text('宿舍与生活'),
            subtitle: Text('宿舍、一卡通与报修服务 · 待接入'),
          ),
          ListTile(
            leading: Icon(Icons.event_outlined),
            title: Text('校园活动'),
            subtitle: Text('活动日历、报名与社团信息 · 待接入'),
          ),
        ],
      ),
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
        const Card.outlined(
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.person_outline),
                title: Text('MyHZCU 账号'),
                subtitle: Text('待开放注册与登录'),
              ),
              ListTile(
                leading: Icon(Icons.badge_outlined),
                title: Text('校园身份'),
                subtitle: Text('待开放身份绑定'),
              ),
              ListTile(
                leading: Icon(Icons.link_outlined),
                title: Text('外部系统授权'),
                subtitle: Text('待开放授权管理'),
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
