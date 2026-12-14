import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../services/service_catalog.dart';
import 'schedule_controller.dart';
import 'schedule_models.dart';

/// Top Home Screen Schedule Card matching the hand-drawn sketch:
/// - Header: calendar icon + `今日有 N 个日程安排` (or `明日...`)
/// - Horizontally scrollable mini-cards with 3 lines (title / time / location)
///   and a subtle large single-character type watermark (`课`/`活`/`考`/`讲`).
/// - Tapping anywhere on the card navigates directly to 「服务 → 日程表」.
class HomeScheduleCard extends ConsumerStatefulWidget {
  const HomeScheduleCard({super.key});

  @override
  ConsumerState<HomeScheduleCard> createState() => _HomeScheduleCardState();
}

class _HomeScheduleCardState extends ConsumerState<HomeScheduleCard> {
  bool _autoSynced = false;

  void _maybeAutoSync() {
    if (_autoSynced) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    final schedule = ref.read(scheduleProvider);
    final hasPortalCourses = schedule.items.any(
      (item) => item.source == ScheduleSource.portalCourse,
    );
    if (auth.isBound &&
        (!hasPortalCourses || schedule.weeks.isEmpty) &&
        !schedule.isSyncing) {
      _autoSynced = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(scheduleProvider.notifier).syncFromPortal();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    ref.watch(casAuthProvider);
    final schedule = ref.watch(scheduleProvider);
    _maybeAutoSync();

    final summary = schedule.homeSummary(DateTime.now());

    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      color: colors.surfaceContainerLow,
      child: InkWell(
        onTap: () => context.pushNamed(scheduleRoute),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            spaceMedium,
            spaceMedium,
            0,
            spaceMedium,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: spaceMedium),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 24,
                      color: colors.primary,
                    ),
                    const SizedBox(width: spaceSmall),
                    Expanded(
                      child: Text(
                        summary.headline,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (schedule.isSyncing)
                      const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
              if (summary.items.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 98,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: spaceMedium),
                    itemCount: summary.items.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      return _MiniScheduleCard(
                        item: summary.items[index],
                        onTap: () => context.pushNamed(scheduleRoute),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniScheduleCard extends StatelessWidget {
  const _MiniScheduleCard({required this.item, required this.onTap});

  final ScheduleItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = _accentColorFor(item, colors);
    final surface = Color.alphaBlend(
      accent.withValues(alpha: 0.14),
      colors.surfaceContainerHighest,
    );

    return SizedBox(
      width: 156,
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned(
                right: -4,
                bottom: -14,
                child: IgnorePointer(
                  child: Text(
                    item.watermarkChar,
                    style: TextStyle(
                      fontSize: 66,
                      fontWeight: FontWeight.w800,
                      height: 1,
                      color: accent.withValues(alpha: 0.15),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      item.timeRangeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      item.location.isEmpty ? '待定地点' : item.location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color _accentColorFor(ScheduleItem item, ColorScheme colors) {
    return switch (item.type) {
      ScheduleType.course => colors.primary,
      ScheduleType.exam => const Color(0xFFE05A47),
      ScheduleType.activity => const Color(0xFF2FA86E),
      ScheduleType.lecture => const Color(0xFF8B62E6),
      ScheduleType.other => colors.secondary,
      ScheduleType.custom => colors.tertiary,
    };
  }
}
