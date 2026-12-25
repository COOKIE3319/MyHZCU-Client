import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_login_page.dart';
import '../schedule/schedule_models.dart';
import 'course_leave_controller.dart';
import 'course_leave_detail_page.dart';
import 'course_leave_form_page.dart';
import 'course_leave_models.dart';

/// Main 「课程请假」 entry page (`服务 → 课程请假`).
///
/// - When opened normally (`draft == null`), displays the student's leave
///   application list with a thumb-reachable bottom-right 「发起请假」 FAB.
/// - When opened from a timetable course's 「快速请假」 button (`draft != null`),
///   lands directly on the pre-filled leave form with a quick shortcut to view
///   existing records.
class CourseLeavePage extends ConsumerStatefulWidget {
  const CourseLeavePage({this.draft, super.key});

  final QuickLeaveDraft? draft;

  @override
  ConsumerState<CourseLeavePage> createState() => _CourseLeavePageState();
}

class _CourseLeavePageState extends ConsumerState<CourseLeavePage> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (widget.draft == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(courseLeaveProvider.notifier).loadList();
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 160) {
      ref.read(courseLeaveProvider.notifier).loadMore();
    }
  }

  Future<void> _openApplyForm() async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const CourseLeaveFormPage()),
    );
    if (submitted == true && mounted) {
      ref.read(courseLeaveProvider.notifier).loadList(silent: true);
    }
  }

  Future<void> _openDetail(LeaveRecordSummary record) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CourseLeaveDetailPage(summary: record),
      ),
    );
    if (changed == true && mounted) {
      ref.read(courseLeaveProvider.notifier).loadList(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.draft != null) {
      return CourseLeaveFormPage(
        draft: widget.draft,
        title: '课程请假',
        showRecordsAction: true,
      );
    }

    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if (!(previous?.isBound ?? false) && next.isBound) {
        ref.read(courseLeaveProvider.notifier).loadList();
      }
    });

    final state = ref.watch(courseLeaveProvider);
    final auth = ref.watch(casAuthProvider);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: const Text('课程请假'),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: state.isLoading && state.records.isNotEmpty
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: state.isLoading
                ? null
                : () => ref.read(courseLeaveProvider.notifier).loadList(),
          ),
        ],
      ),
      floatingActionButton: auth.isBound
          ? FloatingActionButton.extended(
              onPressed: _openApplyForm,
              icon: const Icon(Icons.add),
              label: const Text('发起请假'),
            )
          : null,
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _buildBody(context, state, auth),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CourseLeaveState state,
    CasAuthState auth,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (!auth.isBound) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(spaceLarge),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.badge_outlined,
                size: 48,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text('请先登录校园身份', style: theme.textTheme.titleMedium),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.pushNamed(campusIdentityRoute),
                child: const Text('去登录'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.isLoading && state.records.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.errorMessage != null && state.records.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(spaceLarge),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 44, color: colors.error),
              const SizedBox(height: 12),
              Text(
                state.errorMessage!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () =>
                    ref.read(courseLeaveProvider.notifier).loadList(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.records.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => ref.read(courseLeaveProvider.notifier).loadList(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(spaceMedium, 96, spaceMedium, 96),
          children: [
            Column(
              children: [
                Icon(
                  Icons.event_available_outlined,
                  size: 48,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  '暂无请假记录',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(courseLeaveProvider.notifier).loadList(),
      child: ListView.separated(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          spaceMedium,
          spaceSmall,
          spaceMedium,
          96,
        ),
        itemCount: state.records.length + (state.hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index >= state.records.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: state.isLoadingMore
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton(
                        onPressed: () =>
                            ref.read(courseLeaveProvider.notifier).loadMore(),
                        child: const Text('加载更多'),
                      ),
              ),
            );
          }
          final record = state.records[index];
          return _LeaveRecordCard(
            record: record,
            onTap: () => _openDetail(record),
          );
        },
      ),
    );
  }
}

class _LeaveRecordCard extends StatelessWidget {
  const _LeaveRecordCard({required this.record, required this.onTap});

  final LeaveRecordSummary record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final (Color badgeBg, Color badgeFg) = _stateBadgeColors(record, colors);

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      record.displayTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      record.stateName.isNotEmpty ? record.stateName : '处理中',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: badgeFg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (record.leaveType.isNotEmpty) ...[
                    _MetaChip(label: record.leaveType),
                    const SizedBox(width: 6),
                  ],
                  if (record.statusName.isNotEmpty) ...[
                    _MetaChip(label: record.statusName),
                    const SizedBox(width: 6),
                  ],
                  const Spacer(),
                  Text(
                    formatLeaveDateTime(record.createTime),
                    style: theme.textTheme.bodySmall?.copyWith(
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

  (Color, Color) _stateBadgeColors(
    LeaveRecordSummary record,
    ColorScheme colors,
  ) {
    if (record.isRejected) {
      return (colors.errorContainer, colors.onErrorContainer);
    }
    if (record.isPending) {
      return (colors.primaryContainer, colors.onPrimaryContainer);
    }
    if (record.isApproved) {
      return (
        const Color(0xFF16A34A).withValues(alpha: 0.14),
        const Color(0xFF15803D),
      );
    }
    return (colors.secondaryContainer, colors.onSecondaryContainer);
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
