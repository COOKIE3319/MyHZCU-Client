import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../../core/jw/jw_models.dart';
import '../../core/jw/jw_session_controller.dart';
import '../schedule/schedule_controller.dart';
import 'academic_widgets.dart';

class ExamsPage extends ConsumerStatefulWidget {
  const ExamsPage({super.key});

  @override
  ConsumerState<ExamsPage> createState() => _ExamsPageState();
}

class _ExamsPageState extends ConsumerState<ExamsPage> {
  late JwAcademicTerm _term;
  late List<int> _yearOptions;
  List<JwExamItem> _items = const [];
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
        _loadExams();
      }
    });
  }

  Future<void> _loadExams() async {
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
            (session, client) => client.fetchExams(session, term: _term),
          );
      final sorted = List<JwExamItem>.from(fetched)..sort(_compareExams);
      if (!mounted) {
        return;
      }
      setState(() {
        _items = sorted;
        _loading = false;
        _queried = true;
      });

      // Keep the timetable synced when viewing the active semester or all years.
      final defaultTerm = JwAcademicTerm.defaultForDate(DateTime.now());
      final scheduleTerm = JwAcademicTerm.tryParseSemesterLabel(
        ref.read(scheduleProvider).semester,
      );
      final matchesActive =
          _term.year == 0 ||
          (_term.year == defaultTerm.year && _term.term == defaultTerm.term) ||
          (scheduleTerm != null &&
              _term.year == scheduleTerm.year &&
              _term.term == scheduleTerm.term);
      if (matchesActive) {
        unawaited(ref.read(scheduleProvider.notifier).mergeSyncedExams(sorted));
      }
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

  static int _compareExams(JwExamItem a, JwExamItem b) {
    if (a.date == null && b.date == null) {
      return a.title.compareTo(b.title);
    }
    if (a.date == null) {
      return 1;
    }
    if (b.date == null) {
      return -1;
    }
    final d = a.date!.compareTo(b.date!);
    if (d != 0) {
      return d;
    }
    return (a.startMinute ?? 0).compareTo(b.startMinute ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if (!(previous?.isBound ?? false) && next.isBound && !_queried) {
        _loadExams();
      }
    });

    final auth = ref.watch(casAuthProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('考试安排'),
        actions: [
          if (auth.isBound)
            IconButton(
              tooltip: '刷新',
              onPressed: _loading ? null : _loadExams,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: !auth.isBound
          ? const AcademicLoginPrompt()
          : RefreshIndicator(
              onRefresh: _loadExams,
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
                      _loadExams();
                    },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: spaceSmall + 4),
                    AcademicErrorBanner(message: _error!, onRetry: _loadExams),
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
                          '暂无考试信息',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final item in _items) ...[
                      _ExamCard(item: item),
                      const SizedBox(height: spaceSmall + 2),
                    ],
                ],
              ),
            ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({required this.item});

  final JwExamItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final countdown = _buildCountdown(item);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(spaceMedium),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    item.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (countdown != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: countdown.isUpcoming
                          ? colors.primaryContainer
                          : colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      countdown.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: countdown.isUpcoming
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            _InfoLine(
              icon: Icons.schedule_outlined,
              text: item.timeRaw.isNotEmpty ? item.timeRaw : '时间待定',
            ),
            if (item.displayPlace.isNotEmpty) ...[
              const SizedBox(height: 6),
              _InfoLine(
                icon: Icons.location_on_outlined,
                text: item.displayPlace,
              ),
            ],
            if (item.teacherDisplay.isNotEmpty) ...[
              const SizedBox(height: 6),
              _InfoLine(icon: Icons.person_outline, text: item.teacherDisplay),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (item.credit.isNotEmpty && item.credit != '0.0')
                  _TagChip(label: '${item.credit} 学分'),
                if (item.examMode.isNotEmpty) _TagChip(label: item.examMode),
                if (item.examName.isNotEmpty) _TagChip(label: item.examName),
                if (item.remark.isNotEmpty) _TagChip(label: item.remark),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static ({String label, bool isUpcoming})? _buildCountdown(JwExamItem item) {
    final date = item.date;
    if (date == null) {
      return null;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = date.difference(today).inDays;
    if (diff < 0) {
      return (label: '已结束', isUpcoming: false);
    }
    if (diff == 0) {
      return (label: '今天', isUpcoming: true);
    }
    if (diff == 1) {
      return (label: '明天', isUpcoming: true);
    }
    return (label: '还有 $diff 天', isUpcoming: true);
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 16, color: colors.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurface),
          ),
        ),
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: colors.onSurfaceVariant),
      ),
    );
  }
}
