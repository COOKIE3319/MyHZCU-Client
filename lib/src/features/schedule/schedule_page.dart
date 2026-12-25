import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import 'schedule_controller.dart';
import 'schedule_drawers.dart';
import 'schedule_layout.dart';
import 'schedule_models.dart';

enum _ScheduleMenuAction { create, appearance, export }

class SchedulePage extends ConsumerStatefulWidget {
  const SchedulePage({super.key});

  @override
  ConsumerState<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends ConsumerState<SchedulePage> {
  static const _weekdayLabels = ['一', '二', '三', '四', '五', '六', '日'];
  static const double _axisWidth = 44;
  bool _initialSyncAttempted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeSyncInitialWeek();
    });
  }

  void _maybeSyncInitialWeek() {
    if (_initialSyncAttempted || !mounted) {
      return;
    }
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      return;
    }
    _initialSyncAttempted = true;
    final schedule = ref.read(scheduleProvider);
    final notifier = ref.read(scheduleProvider.notifier);
    final hasPortalCourses = schedule.items.any(
      (item) => item.source == ScheduleSource.portalCourse,
    );
    if ((!hasPortalCourses || schedule.weeks.isEmpty) && !schedule.isSyncing) {
      notifier.syncFromPortal();
    } else if (!notifier.hasSyncedExamsThisSession && !schedule.isSyncing) {
      notifier.syncExamsOnly();
    }
  }

  Future<void> _selectWeekAndSync(int weekNumber) async {
    final notifier = ref.read(scheduleProvider.notifier);
    notifier.selectWeekNumber(weekNumber);
    if (ref.read(casAuthProvider).isBound) {
      await notifier.syncFromPortal(weekNumber: weekNumber);
    }
  }

  Future<void> _showWeekPicker(ScheduleState state) async {
    final totalWeeks = state.weeks.isNotEmpty
        ? state.weeks.last.weekNumber.clamp(16, 25)
        : 20;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              spaceMedium,
              0,
              spaceMedium,
              spaceLarge,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      state.semester,
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _selectWeekAndSync(state.currentWeekNumber);
                      },
                      child: const Text('回到本周'),
                    ),
                  ],
                ),
                const SizedBox(height: spaceSmall),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var w = 1; w <= totalWeeks; w++)
                      ChoiceChip(
                        label: Text(
                          w == state.currentWeekNumber ? '第$w周(本周)' : '第$w周',
                        ),
                        selected: w == state.selectedWeekNumber,
                        selectedColor: colors.primaryContainer,
                        onSelected: (_) {
                          Navigator.of(sheetContext).pop();
                          _selectWeekAndSync(w);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleMenuAction(_ScheduleMenuAction action) async {
    final state = ref.read(scheduleProvider);
    switch (action) {
      case _ScheduleMenuAction.create:
        await showScheduleEditorSheet(
          context,
          ref,
          initialDate: state.selectedWeekMonday,
        );
      case _ScheduleMenuAction.appearance:
        await showScheduleAppearanceSheet(context, ref);
      case _ScheduleMenuAction.export:
        final ics = ScheduleDayLayout.exportToIcs(state.items);
        await Clipboard.setData(ClipboardData(text: ics));
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('已复制 ${state.items.length} 条日程（.ics）')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if (!(previous?.isBound ?? false) && next.isBound) {
        _maybeSyncInitialWeek();
      }
    });
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = ref.watch(scheduleProvider);
    final auth = ref.watch(casAuthProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dayCount = state.appearance.showWeekend ? 7 : 5;
    final weekDates = [
      for (var i = 0; i < dayCount; i++)
        state.selectedWeekMonday.add(Duration(days: i)),
    ];
    final todayWeekdayLabel = _weekdayLabels[today.weekday - 1];
    final titleText = '第${state.selectedWeekNumber}周  周$todayWeekdayLabel';
    final subtitleText =
        '${today.year}/${today.month.toString().padLeft(2, '0')}/${today.day.toString().padLeft(2, '0')}';

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _showWeekPicker(state),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      titleText,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Icon(Icons.arrow_drop_down, size: 20),
                  ],
                ),
                Text(
                  subtitleText,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (auth.isBound)
            IconButton(
              tooltip: '同步课表',
              onPressed: state.isSyncing
                  ? null
                  : () => ref
                        .read(scheduleProvider.notifier)
                        .syncFromPortal(
                          weekNumber: state.weeks.isEmpty
                              ? null
                              : state.selectedWeekNumber,
                        ),
              icon: state.isSyncing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_outlined),
            ),
          PopupMenuButton<_ScheduleMenuAction>(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onSelected: _handleMenuAction,
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _ScheduleMenuAction.create,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.add),
                  title: Text('新建日程'),
                ),
              ),
              PopupMenuItem(
                value: _ScheduleMenuAction.appearance,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.palette_outlined),
                  title: Text('外观设置'),
                ),
              ),
              PopupMenuItem(
                value: _ScheduleMenuAction.export,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.ios_share_outlined),
                  title: Text('导出'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (details) {
            final vx = details.primaryVelocity ?? 0;
            if (vx < -300) {
              _selectWeekAndSync((state.selectedWeekNumber + 1).clamp(1, 30));
            } else if (vx > 300) {
              _selectWeekAndSync((state.selectedWeekNumber - 1).clamp(1, 30));
            }
          },
          child: Column(
            children: [
              if (state.syncError != null)
                Container(
                  width: double.infinity,
                  color: colors.errorContainer,
                  padding: const EdgeInsets.symmetric(
                    horizontal: spaceMedium,
                    vertical: 6,
                  ),
                  child: Text(
                    state.syncError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                ),
              _WeekHeaderRow(
                axisWidth: _axisWidth,
                dates: weekDates,
                today: today,
                weekdayLabels: _weekdayLabels,
              ),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.45),
              ),
              Expanded(
                child: _TimetableGrid(
                  axisWidth: _axisWidth,
                  weekDates: weekDates,
                  state: state,
                  onTapItem: (item) =>
                      showScheduleDetailSheet(context, ref, item),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekHeaderRow extends StatelessWidget {
  const _WeekHeaderRow({
    required this.axisWidth,
    required this.dates,
    required this.today,
    required this.weekdayLabels,
  });

  final double axisWidth;
  final List<DateTime> dates;
  final DateTime today;
  final List<String> weekdayLabels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final month = dates.first.month;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: axisWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$month',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '月',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < dates.length; i++)
            Expanded(
              child: _DayHeaderCell(
                weekdayLabel: weekdayLabels[dates[i].weekday - 1],
                day: dates[i].day,
                isToday:
                    dates[i].year == today.year &&
                    dates[i].month == today.month &&
                    dates[i].day == today.day,
              ),
            ),
        ],
      ),
    );
  }
}

class _DayHeaderCell extends StatelessWidget {
  const _DayHeaderCell({
    required this.weekdayLabel,
    required this.day,
    required this.isToday,
  });

  final String weekdayLabel;
  final int day;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          weekdayLabel,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
            color: isToday ? colors.onSurface : colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 3),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: isToday
              ? BoxDecoration(
                  color: colors.inverseSurface,
                  borderRadius: BorderRadius.circular(6),
                )
              : null,
          child: Text(
            '$day',
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
              color: isToday
                  ? colors.onInverseSurface
                  : colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _TimetableGrid extends StatelessWidget {
  const _TimetableGrid({
    required this.axisWidth,
    required this.weekDates,
    required this.state,
    required this.onTapItem,
  });

  final double axisWidth;
  final List<DateTime> weekDates;
  final ScheduleState state;
  final ValueChanged<ScheduleItem> onTapItem;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final periods = state.periods;
    final rowHeight = state.appearance.rowHeight;
    final weekItems = [for (final d in weekDates) ...state.itemsForDate(d)];
    final timelineRange = ScheduleTimelineRange.compute(
      periods: periods,
      weekItems: weekItems,
    );
    final totalHeight = ScheduleDayLayout.totalHeight(timelineRange, rowHeight);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final nowMinute = now.hour * 60 + now.minute;
    final todayIndex = weekDates.indexWhere(
      (d) =>
          d.year == today.year && d.month == today.month && d.day == today.day,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: spaceLarge),
      child: SizedBox(
        height: totalHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: axisWidth,
              height: totalHeight,
              child: Stack(
                children: [
                  for (final period in periods)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: ScheduleDayLayout.minuteToY(
                        period.startMinute,
                        timelineRange,
                        rowHeight,
                      ),
                      height:
                          ScheduleDayLayout.minuteToY(
                            period.endMinute,
                            timelineRange,
                            rowHeight,
                          ) -
                          ScheduleDayLayout.minuteToY(
                            period.startMinute,
                            timelineRange,
                            rowHeight,
                          ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${period.index}',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  height: 1.15,
                                ),
                              ),
                              if (state.appearance.showPeriodTimes) ...[
                                Text(
                                  period.startLabel,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 9.5,
                                    height: 1.1,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  period.endLabel,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 9.5,
                                    height: 1.1,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final dayWidth = constraints.maxWidth / weekDates.length;
                  return Stack(
                    children: [
                      // Subtle horizontal guide lines at each period start.
                      for (var i = 1; i < periods.length; i++)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: ScheduleDayLayout.minuteToY(
                            periods[i].startMinute,
                            timelineRange,
                            rowHeight,
                          ),
                          child: Divider(
                            height: 1,
                            color: colors.outlineVariant.withValues(
                              alpha: 0.28,
                            ),
                          ),
                        ),
                      // Subtle break band markers (e.g. lunch/dinner breaks > 30m).
                      for (var i = 0; i < periods.length - 1; i++)
                        if (periods[i + 1].startMinute - periods[i].endMinute >=
                            30)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: ScheduleDayLayout.minuteToY(
                              periods[i].endMinute,
                              timelineRange,
                              rowHeight,
                            ),
                            height:
                                ScheduleDayLayout.minuteToY(
                                  periods[i + 1].startMinute,
                                  timelineRange,
                                  rowHeight,
                                ) -
                                ScheduleDayLayout.minuteToY(
                                  periods[i].endMinute,
                                  timelineRange,
                                  rowHeight,
                                ),
                            child: IgnorePointer(
                              child: ColoredBox(
                                color: colors.surfaceContainerLow.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                            ),
                          ),
                      // Day columns with real-time positioned & conflict-split blocks.
                      for (
                        var dayIndex = 0;
                        dayIndex < weekDates.length;
                        dayIndex++
                      )
                        ..._buildDayBlocks(
                          context: context,
                          dayIndex: dayIndex,
                          dayWidth: dayWidth,
                          date: weekDates[dayIndex],
                          range: timelineRange,
                          rowHeight: rowHeight,
                        ),
                      // Current-time indicator line on today's column.
                      if (todayIndex != -1 &&
                          nowMinute >= timelineRange.startMinute &&
                          nowMinute <= timelineRange.endMinute)
                        Positioned(
                          left: todayIndex * dayWidth,
                          width: dayWidth,
                          top:
                              ScheduleDayLayout.minuteToY(
                                nowMinute,
                                timelineRange,
                                rowHeight,
                              ) -
                              3,
                          child: IgnorePointer(
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: colors.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    height: 1.5,
                                    color: colors.primary.withValues(
                                      alpha: 0.85,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildDayBlocks({
    required BuildContext context,
    required int dayIndex,
    required double dayWidth,
    required DateTime date,
    required ScheduleTimelineRange range,
    required double rowHeight,
  }) {
    final dayItems = state.itemsForDate(date);
    if (dayItems.isEmpty) {
      return const [];
    }
    final placements = ScheduleDayLayout.computeDayPlacements(
      items: dayItems,
      range: range,
      rowHeight: rowHeight,
    );
    final colors = Theme.of(context).colorScheme;
    final paletteStyle = state.appearance.paletteStyle;

    return [
      for (final placement in placements)
        Positioned(
          left:
              dayIndex * dayWidth +
              (dayWidth / placement.columnCount) * placement.columnIndex +
              1.5,
          top: placement.top + 1,
          width: (dayWidth / placement.columnCount) - 3,
          height: (placement.height - 2).clamp(10.0, double.infinity),
          child: _ScheduleBlockCard(
            item: placement.item,
            background: scheduleBlockColor(
              placement.item,
              colors,
              paletteStyle,
            ),
            foreground: scheduleBlockForeground(
              scheduleBlockColor(placement.item, colors, paletteStyle),
              colors,
              paletteStyle,
            ),
            compact: placement.columnCount > 1 || placement.height < 42,
            onTap: () => onTapItem(placement.item),
          ),
        ),
    ];
  }
}

class _ScheduleBlockCard extends StatelessWidget {
  const _ScheduleBlockCard({
    required this.item,
    required this.background,
    required this.foreground,
    required this.compact,
    required this.onTap,
  });

  final ScheduleItem item;
  final Color background;
  final Color foreground;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final locationText = item.location.isEmpty ? '' : '@${item.location}';
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 2 : 4,
            vertical: 4,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    item.title,
                    textAlign: TextAlign.center,
                    maxLines: compact ? 3 : 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontSize: compact ? 10 : 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ),
                if (locationText.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    locationText,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.9),
                      fontSize: compact ? 9 : 10,
                      height: 1.15,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
