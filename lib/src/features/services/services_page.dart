import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../schedule/schedule_models.dart';
import 'service_catalog.dart';

void openCampusService(BuildContext context, CampusServiceEntry service) {
  if (service.routeName != null) {
    context.pushNamed(service.routeName!);
    return;
  }
  context.pushNamed(
    servicePlaceholderRoute,
    pathParameters: {'id': service.id},
  );
}

/// Customizable quick-services grid shown on the Home page.
class HomeQuickServicesSection extends ConsumerWidget {
  const HomeQuickServicesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(homeServicesProvider);
    final entries = ids
        .map(findServiceById)
        .whereType<CampusServiceEntry>()
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '常用服务',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            IconButton(
              tooltip: '编辑常用服务',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => _showEditHomeServicesSheet(context, ref),
            ),
          ],
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.maxWidth >= 720
                ? 6
                : constraints.maxWidth >= 520
                ? 5
                : 4;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: entries.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.96,
              ),
              itemBuilder: (context, index) {
                final service = entries[index];
                return _ServiceTileCard(
                  service: service,
                  onTap: () => openCampusService(context, service),
                  onLongPress: () => _showEditHomeServicesSheet(context, ref),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

Future<void> _showEditHomeServicesSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.9,
        builder: (context, scrollController) {
          return Consumer(
            builder: (context, ref, _) {
              final selectedIds = ref.watch(homeServicesProvider);
              final notifier = ref.read(homeServicesProvider.notifier);
              final selectedEntries = selectedIds
                  .map(findServiceById)
                  .whereType<CampusServiceEntry>()
                  .toList();
              final availableEntries = campusServiceCatalog
                  .where((e) => !selectedIds.contains(e.id))
                  .toList();

              return SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: spaceMedium,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '编辑常用服务',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: notifier.resetDefault,
                            child: const Text('恢复默认'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        controller: scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: spaceMedium,
                          vertical: spaceSmall,
                        ),
                        children: [
                          ReorderableListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: selectedEntries.length,
                            onReorderItem: notifier.move,
                            itemBuilder: (context, index) {
                              final item = selectedEntries[index];
                              return ListTile(
                                key: ValueKey(item.id),
                                leading: Icon(item.icon),
                                title: Text(item.title),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                      onPressed: () =>
                                          notifier.toggleService(item.id),
                                    ),
                                    const Icon(Icons.drag_handle),
                                  ],
                                ),
                              );
                            },
                          ),
                          if (availableEntries.isNotEmpty) ...[
                            const Divider(height: spaceLarge),
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: spaceSmall,
                              ),
                              child: Text(
                                '可添加',
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final item in availableEntries)
                                  ActionChip(
                                    avatar: Icon(item.icon, size: 16),
                                    label: Text(item.title),
                                    onPressed: () =>
                                        notifier.toggleService(item.id),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    },
  );
}

/// Categorized Services view with a right-side quick category index bar
/// matching the user's hand-drawn sketch.
class ServicesCatalogPageBody extends StatefulWidget {
  const ServicesCatalogPageBody({super.key});

  @override
  State<ServicesCatalogPageBody> createState() =>
      _ServicesCatalogPageBodyState();
}

class _ServicesCatalogPageBodyState extends State<ServicesCatalogPageBody> {
  final _scrollController = ScrollController();
  final Map<String, GlobalKey> _categoryKeys = {
    for (final cat in serviceCategories) cat.id: GlobalKey(),
  };
  int _activeIndex = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _jumpToCategory(int index) {
    if (index < 0 || index >= serviceCategories.length) {
      return;
    }
    setState(() => _activeIndex = index);
    final cat = serviceCategories[index];
    final targetContext = _categoryKeys[cat.id]?.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: 0.02,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final horizontalPadding = isCompact ? 12.0 : spaceExtraLarge;
        return Stack(
          children: [
            ListView(
              key: const PageStorageKey('/services'),
              controller: _scrollController,
              primary: false,
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                spaceLarge,
                horizontalPadding + 36,
                spaceLarge,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '服务',
                          style: theme.textTheme.headlineMedium,
                          semanticsLabel: '服务页面',
                        ),
                        const SizedBox(height: spaceMedium),
                        for (final cat in serviceCategories) ...[
                          _ServiceCategoryBlock(
                            key: _categoryKeys[cat.id],
                            category: cat,
                            services: campusServiceCatalog
                                .where((s) => s.categoryId == cat.id)
                                .toList(),
                          ),
                          const SizedBox(height: spaceLarge),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              right: 8,
              top: 0,
              bottom: 0,
              child: Center(
                child: Material(
                  color: colors.surfaceContainerHigh.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(18),
                  elevation: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 3,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < serviceCategories.length; i++)
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _jumpToCategory(i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 8,
                              ),
                              decoration: i == _activeIndex
                                  ? BoxDecoration(
                                      color: colors.primaryContainer,
                                      borderRadius: BorderRadius.circular(12),
                                    )
                                  : null,
                              child: Text(
                                serviceCategories[i].shortLabel,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: i == _activeIndex
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i == _activeIndex
                                      ? colors.onPrimaryContainer
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ServiceCategoryBlock extends StatelessWidget {
  const _ServiceCategoryBlock({
    required this.category,
    required this.services,
    super.key,
  });

  final ServiceCategory category;
  final List<CampusServiceEntry> services;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          category.title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.maxWidth >= 720
                ? 6
                : constraints.maxWidth >= 540
                ? 5
                : 4;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: services.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 0.88,
              ),
              itemBuilder: (context, index) {
                final service = services[index];
                return _ServiceTileCard(
                  service: service,
                  onTap: () => openCampusService(context, service),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _ServiceTileCard extends StatelessWidget {
  const _ServiceTileCard({
    required this.service,
    required this.onTap,
    this.onLongPress,
  });

  final CampusServiceEntry service;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(service.icon, size: 24, color: colors.primary),
              const SizedBox(height: 6),
              Text(
                service.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11.5,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Built-in User Guide page (`服务 → 使用教程`).
class GuidePage extends StatelessWidget {
  const GuidePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const sections = [
      ('校园身份', '在「我的 → 校园身份」登录浙大城市学院统一身份认证，即可同步个人课表与校园服务。'),
      ('日程表', '在首页顶部或「服务 → 日程表」查看本周课程，支持左右滑动切周、右上角新建自定义日程、调整外观和导出 .ics。'),
      ('常用服务', '长按首页常用服务图标，或点击右上角编辑按钮，可以自由增删和拖拽排序。'),
    ];

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: const Text('使用教程'),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView.separated(
              padding: const EdgeInsets.all(spaceMedium),
              itemCount: sections.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final (title, body) = sections[index];
                return Card.outlined(
                  child: Padding(
                    padding: const EdgeInsets.all(spaceMedium),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          body,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Course Leave page (`服务 → 课程请假`), accepting optional [QuickLeaveDraft]
/// parameters passed from a course detail drawer's 「快速请假」 button.
class CourseLeavePage extends StatelessWidget {
  const CourseLeavePage({this.draft, super.key});

  final QuickLeaveDraft? draft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final d = draft;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: const Text('课程请假'),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(spaceMedium),
              children: [
                if (d != null)
                  Card.outlined(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.book_outlined),
                          title: const Text('课程'),
                          trailing: Text(d.courseTitle),
                        ),
                        if (d.teacher != null) ...[
                          const Divider(height: 1, indent: spaceMedium),
                          ListTile(
                            leading: const Icon(Icons.person_outline),
                            title: const Text('教师'),
                            trailing: Text(d.teacher!),
                          ),
                        ],
                        if (d.location != null) ...[
                          const Divider(height: 1, indent: spaceMedium),
                          ListTile(
                            leading: const Icon(Icons.place_outlined),
                            title: const Text('地点'),
                            trailing: Text(d.location!),
                          ),
                        ],
                        const Divider(height: 1, indent: spaceMedium),
                        ListTile(
                          leading: const Icon(Icons.schedule_outlined),
                          title: const Text('请假时段'),
                          subtitle: Text(formatIsoDate(d.date)),
                          trailing: Text(
                            '${formatMinuteOfDay(d.startMinute)}-${formatMinuteOfDay(d.endMinute)}',
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Card.outlined(
                    child: ListTile(
                      leading: Icon(
                        Icons.edit_calendar_outlined,
                        color: colors.primary,
                      ),
                      title: const Text('课程请假'),
                      subtitle: const Text('敬请期待'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal placeholder page for campus services awaiting backend/portal integration.
class ServicePlaceholderPage extends StatelessWidget {
  const ServicePlaceholderPage({required this.serviceId, super.key});

  final String serviceId;

  @override
  Widget build(BuildContext context) {
    final service = findServiceById(serviceId);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: Text(service?.title ?? '服务'),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                service?.icon ?? Icons.widgets_outlined,
                size: 44,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: spaceSmall),
              Text(
                '敬请期待',
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
