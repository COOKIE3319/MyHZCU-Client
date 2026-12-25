import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/jw/jw_models.dart';
import '../../core/jw/jw_session_controller.dart';
import 'academic_widgets.dart';

class GradesPage extends ConsumerStatefulWidget {
  const GradesPage({super.key});

  @override
  ConsumerState<GradesPage> createState() => _GradesPageState();
}

class _GradesPageState extends ConsumerState<GradesPage> {
  late JwAcademicTerm _term;
  late List<int> _yearOptions;
  List<JwGradeItem> _items = const [];
  bool _loading = false;
  bool _queried = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _term = JwAcademicTerm.defaultForDate(now);
    _yearOptions = JwAcademicTerm.yearOptions(now);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(casAuthProvider).isBound) {
        _loadGrades();
      }
    });
  }

  Future<void> _loadGrades() async {
    if (_loading) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await ref
          .read(jwSessionProvider.notifier)
          .runWithSession(
            (session, client) => client.fetchGrades(session, term: _term),
          );
      if (!mounted) {
        return;
      }
      setState(() {
        _items = fetched;
        _loading = false;
        _queried = true;
      });
    } on CasException catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = exc.message;
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '查询失败：$exc';
      });
    }
  }

  void _openGradeDetail(JwGradeItem item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _GradeDetailSheet(item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if (!(previous?.isBound ?? false) && next.isBound && !_queried) {
        _loadGrades();
      }
    });

    final auth = ref.watch(casAuthProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final summary = JwGradeSummary.fromGrades(_items);
    final showTermBadge = _term.year == 0 || _term.term == 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('成绩查询'),
        actions: [
          if (auth.isBound)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : _loadGrades,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: !auth.isBound
          ? const AcademicLoginPrompt()
          : RefreshIndicator(
              onRefresh: _loadGrades,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  spaceMedium,
                  spaceSmall,
                  spaceMedium,
                  spaceLarge,
                ),
                children: [
                  AcademicTermToolbar(
                    term: _term,
                    yearOptions: _yearOptions,
                    loading: _loading,
                    onChanged: (next) {
                      setState(() => _term = next);
                      _loadGrades();
                    },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: spaceSmall + 4),
                    AcademicErrorBanner(message: _error!, onRetry: _loadGrades),
                  ],
                  if (_items.isNotEmpty) ...[
                    const SizedBox(height: spaceMedium),
                    _GradeSummaryCard(summary: summary),
                  ],
                  const SizedBox(height: spaceMedium),
                  if (_loading && _items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(
                          '暂无成绩',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final item in _items) ...[
                      _GradeCard(
                        item: item,
                        showTerm: showTermBadge,
                        onTap: () => _openGradeDetail(item),
                      ),
                      const SizedBox(height: spaceSmall + 2),
                    ],
                ],
              ),
            ),
    );
  }
}

class _GradeSummaryCard extends StatelessWidget {
  const _GradeSummaryCard({required this.summary});

  final JwGradeSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.primaryContainer.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: spaceMedium,
          vertical: 14,
        ),
        child: Row(
          children: [
            Expanded(
              child: _SummaryMetric(
                label: '加权绩点',
                value: summary.weightedGpa != null
                    ? summary.weightedGpa!.toStringAsFixed(2)
                    : '--',
              ),
            ),
            Expanded(
              child: _SummaryMetric(
                label: '总学分',
                value: summary.totalCredits.toStringAsFixed(1),
              ),
            ),
            Expanded(
              child: _SummaryMetric(
                label: '课程数',
                value: '${summary.courseCount}',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _GradeCard extends StatelessWidget {
  const _GradeCard({
    required this.item,
    required this.showTerm,
    required this.onTap,
  });

  final JwGradeItem item;
  final bool showTerm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scoreColor = item.isFailed
        ? colors.error
        : item.isExcellent
        ? colors.primary
        : colors.onSurface;
    final metaParts = <String>[
      if (item.credit.isNotEmpty) '${item.credit} 学分',
      if (item.nature.isNotEmpty) item.nature,
      if (item.teacher.isNotEmpty) item.teacher,
      if (showTerm && item.termLabel.isNotEmpty) item.termLabel,
    ];

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: spaceMedium,
            vertical: 14,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        metaParts.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    item.grade.isNotEmpty ? item.grade : '--',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scoreColor,
                    ),
                  ),
                  if (item.gradePoint.isNotEmpty)
                    Text(
                      '绩点 ${item.gradePoint}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GradeDetailSheet extends ConsumerStatefulWidget {
  const _GradeDetailSheet({required this.item});

  final JwGradeItem item;

  @override
  ConsumerState<_GradeDetailSheet> createState() => _GradeDetailSheetState();
}

class _GradeDetailSheetState extends ConsumerState<_GradeDetailSheet> {
  List<JwGradeBreakdownRow>? _breakdown;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBreakdown();
  }

  Future<void> _loadBreakdown() async {
    try {
      final rows = await ref
          .read(jwSessionProvider.notifier)
          .runWithSession(
            (session, client) =>
                client.fetchGradeBreakdown(session, item: widget.item),
          );
      if (!mounted) {
        return;
      }
      setState(() {
        _breakdown = rows;
        _loading = false;
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = '$exc';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final details = <(String, String)>[
      if (item.courseId.isNotEmpty) ('课程号', item.courseId),
      if (item.termLabel.isNotEmpty) ('学期', item.termLabel),
      (
        '成绩 / 绩点',
        '${item.grade} / ${item.gradePoint.isNotEmpty ? item.gradePoint : "--"}',
      ),
      if (item.credit.isNotEmpty) ('学分', item.credit),
      if (item.teacher.isNotEmpty) ('教师', item.teacher),
      if (item.nature.isNotEmpty) ('课程性质', item.nature),
      if (item.category.isNotEmpty) ('课程类别', item.category),
      if (item.gradeNature.isNotEmpty) ('成绩性质', item.gradeNature),
      if (item.college.isNotEmpty) ('开课学院', item.college),
      if (item.className.isNotEmpty) ('教学班', item.className),
    ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          spaceMedium,
          0,
          spaceMedium,
          spaceLarge,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              item.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: spaceMedium),
            for (final (label, value) in details)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(value, style: theme.textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
            const Divider(height: 24),
            Text('成绩分项', style: theme.textTheme.titleSmall),
            const SizedBox(height: 10),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Text(
                '分项加载失败',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else if (_breakdown == null || _breakdown!.isEmpty)
              Text(
                '暂无分项成绩',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < _breakdown!.length; i++) ...[
                      if (i > 0)
                        Divider(height: 1, color: colors.outlineVariant),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(flex: 3, child: Text(_breakdown![i].name)),
                            Expanded(
                              flex: 2,
                              child: Text(
                                _breakdown![i].ratio,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                _breakdown![i].score,
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
