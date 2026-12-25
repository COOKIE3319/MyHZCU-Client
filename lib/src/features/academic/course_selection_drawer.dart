import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/jw/jw_models.dart';

const _weekdayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
const _periodStartTimes = [
  '08:00',
  '08:50',
  '09:50',
  '10:40',
  '11:30',
  '13:30',
  '14:20',
  '15:20',
  '16:10',
  '18:30',
  '19:20',
  '20:10',
];

/// Formats sorted week numbers like `[1, 2, 3, 5, 6]` into `"1-3周,5-6周"`.
String formatOccupancyWeekRanges(List<int> weeks) {
  final unique = weeks.toSet().toList()..sort();
  if (unique.isEmpty) {
    return '周次未知';
  }
  final ranges = <String>[];
  var start = unique.first;
  var end = unique.first;
  for (final week in unique.skip(1)) {
    if (week == end + 1) {
      end = week;
    } else {
      ranges.add(start == end ? '$start周' : '$start-$end周');
      start = week;
      end = week;
    }
  }
  ranges.add(start == end ? '$start周' : '$start-$end周');
  return ranges.join(',');
}

/// Bottom sheet displaying the student's selected courses and 7x12 semester
/// occupancy grid (matching `SelectionDrawer.vue`, without any auto-grab UI).
class CourseSelectionDrawerSheet extends StatelessWidget {
  const CourseSelectionDrawerSheet({
    super.key,
    required this.termLabel,
    required this.selectedCourses,
    required this.occupancyCourses,
    required this.loading,
    required this.onRefresh,
    required this.onCancelCourse,
    this.onShiftTerm,
  });

  final String termLabel;
  final List<JwSelectedCourse> selectedCourses;
  final List<JwOccupancyCourse> occupancyCourses;
  final bool loading;
  final VoidCallback onRefresh;
  final ValueChanged<JwSelectedCourse> onCancelCourse;
  final ValueChanged<int>? onShiftTerm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return DefaultTabController(
          length: 2,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    spaceMedium,
                    0,
                    spaceSmall,
                    4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '已选与占用',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (termLabel.isNotEmpty)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (onShiftTerm != null)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: loading
                                          ? null
                                          : () => onShiftTerm!(-1),
                                      child: Padding(
                                        padding: const EdgeInsets.all(2),
                                        child: Icon(
                                          Icons.chevron_left,
                                          size: 16,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    termLabel,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  if (onShiftTerm != null)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: loading
                                          ? null
                                          : () => onShiftTerm!(1),
                                      child: Padding(
                                        padding: const EdgeInsets.all(2),
                                        child: Icon(
                                          Icons.chevron_right,
                                          size: 16,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '刷新',
                        onPressed: loading ? null : onRefresh,
                        icon: loading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                TabBar(
                  tabs: [
                    Tab(text: '已选课程 (${selectedCourses.length})'),
                    const Tab(text: '学期占用'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _SelectedCoursesTab(
                        scrollController: scrollController,
                        courses: selectedCourses,
                        loading: loading,
                        onCancelCourse: onCancelCourse,
                      ),
                      _OccupancyGridTab(
                        courses: occupancyCourses,
                        loading: loading,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SelectedCoursesTab extends StatelessWidget {
  const _SelectedCoursesTab({
    required this.scrollController,
    required this.courses,
    required this.loading,
    required this.onCancelCourse,
  });

  final ScrollController scrollController;
  final List<JwSelectedCourse> courses;
  final bool loading;
  final ValueChanged<JwSelectedCourse> onCancelCourse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (loading && courses.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (courses.isEmpty) {
      return Center(
        child: Text(
          '暂无已选课程',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.separated(
      controller: scrollController,
      padding: const EdgeInsets.all(spaceMedium),
      itemCount: courses.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Text(
            '列表可能包含待筛选课程，最终结果以教务系统为准。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          );
        }
        final course = courses[index - 1];
        return Card(
          margin: EdgeInsets.zero,
          color: colors.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        course.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (course.courseId.isNotEmpty) course.courseId,
                          '${course.credit.toStringAsFixed(1)} 学分',
                          if (course.category.isNotEmpty) course.category,
                        ].join(' · '),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${course.teacher.isNotEmpty ? course.teacher : "-"} · '
                        '${course.time.isNotEmpty ? course.time : "-"}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (course.place.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          course.place,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.error,
                    side: BorderSide(
                      color: colors.error.withValues(alpha: 0.5),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => onCancelCourse(course),
                  child: const Text('退课'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OccupancyGridTab extends StatelessWidget {
  const _OccupancyGridTab({required this.courses, required this.loading});

  final List<JwOccupancyCourse> courses;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (loading && courses.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    var maxSemesterWeek = 18;
    for (final c in courses) {
      for (final w in c.weeks) {
        if (w > maxSemesterWeek) {
          maxSemesterWeek = w;
        }
      }
    }

    final freeColor = colors.surfaceContainerLow;
    final partialColor = colors.tertiaryContainer.withValues(alpha: 0.72);
    final busyColor = colors.primaryContainer.withValues(alpha: 0.82);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(spaceMedium, 12, spaceMedium, 8),
          child: Row(
            children: [
              _LegendDot(color: freeColor, label: '无课'),
              const SizedBox(width: 14),
              _LegendDot(color: partialColor, label: '半学期'),
              const SizedBox(width: 14),
              _LegendDot(color: busyColor, label: '长周期'),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              spaceSmall,
              0,
              spaceSmall,
              spaceLarge,
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _GridHeaderCell(width: 52, label: '节次'),
                        for (final day in _weekdayLabels)
                          _GridHeaderCell(width: 74, label: day),
                      ],
                    ),
                    for (var session = 1; session <= 12; session++)
                      Row(
                        children: [
                          Container(
                            width: 52,
                            height: 46,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: colors.outlineVariant.withValues(
                                  alpha: 0.4,
                                ),
                                width: 0.5,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '$session',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  _periodStartTimes[session - 1],
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 9,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (var weekday = 1; weekday <= 7; weekday++)
                            _buildSlotCell(
                              context,
                              weekday: weekday,
                              session: session,
                              maxSemesterWeek: maxSemesterWeek,
                              freeColor: freeColor,
                              partialColor: partialColor,
                              busyColor: busyColor,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSlotCell(
    BuildContext context, {
    required int weekday,
    required int session,
    required int maxSemesterWeek,
    required Color freeColor,
    required Color partialColor,
    required Color busyColor,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final matched = courses
        .where((c) => c.weekday == weekday && c.sessions.contains(session))
        .toList();

    Color bg = freeColor;
    Color fg = colors.onSurfaceVariant;
    if (matched.isNotEmpty) {
      var maxCount = 0;
      for (final c in matched) {
        final count = c.weeks.toSet().length;
        if (count > maxCount) {
          maxCount = count;
        }
      }
      final isPartial = maxCount <= maxSemesterWeek / 2 + 1;
      bg = isPartial ? partialColor : busyColor;
      fg = isPartial ? colors.onTertiaryContainer : colors.onPrimaryContainer;
    }

    final titleText = matched.isEmpty
        ? ''
        : matched.map((c) => c.title).join(' / ');
    final weeksText = matched.isEmpty
        ? ''
        : matched.map((c) => formatOccupancyWeekRanges(c.weeks)).join(' / ');

    return InkWell(
      onTap: matched.isEmpty
          ? null
          : () => _showSlotDetail(
              context,
              weekday: weekday,
              session: session,
              matched: matched,
            ),
      child: Container(
        width: 74,
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.4),
            width: 0.5,
          ),
        ),
        child: matched.isEmpty
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    titleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                  Text(
                    weeksText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 9,
                      color: fg.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  void _showSlotDetail(
    BuildContext context, {
    required int weekday,
    required int session,
    required List<JwOccupancyCourse> matched,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${_weekdayLabels[weekday - 1]} 第$session节'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final c in matched) ...[
              Text(
                c.title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  formatOccupancyWeekRanges(c.weeks),
                  if (c.place.isNotEmpty) c.place,
                  if (c.teacher.isNotEmpty) c.teacher,
                ].join(' · '),
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

class _GridHeaderCell extends StatelessWidget {
  const _GridHeaderCell({required this.width, required this.label});

  final double width;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.4),
          width: 0.5,
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: colors.outlineVariant),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
