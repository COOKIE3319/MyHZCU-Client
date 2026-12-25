import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_models.dart';
import 'course_leave_controller.dart';
import 'course_leave_models.dart';

/// Leave application detail page (`请假详情`) showing approval workflow nodes,
/// leave info, zoomable voucher preview, and delete / manual resumption actions.
class CourseLeaveDetailPage extends ConsumerStatefulWidget {
  const CourseLeaveDetailPage({required this.summary, super.key});

  final LeaveRecordSummary summary;

  @override
  ConsumerState<CourseLeaveDetailPage> createState() =>
      _CourseLeaveDetailPageState();
}

class _CourseLeaveDetailPageState extends ConsumerState<CourseLeaveDetailPage> {
  LeaveRecordDetail? _detail;
  bool _loading = true;
  bool _acting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await ref
          .read(courseLeaveProvider.notifier)
          .loadDetail(widget.summary);
      if (mounted) {
        setState(() {
          _detail = detail;
          _loading = false;
        });
      }
    } on CasException catch (exc) {
      if (mounted) {
        setState(() {
          _error = exc.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = '获取请假详情失败';
          _loading = false;
        });
      }
    }
  }

  Future<void> _deleteLeave() async {
    final detail = _detail;
    if (detail == null || _acting) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除请假单'),
        content: const Text('确定删除这份请假单吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('暂不'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    setState(() => _acting = true);
    try {
      await ref.read(courseLeaveProvider.notifier).deleteLeave(detail.id);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已删除请假单')));
      Navigator.of(context).pop(true);
    } on CasException catch (exc) {
      if (mounted) {
        setState(() => _acting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(exc.message)));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _acting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('删除失败，请重试')));
      }
    }
  }

  Future<void> _resumeLeave() async {
    final detail = _detail;
    if (detail == null || _acting) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('手动销假'),
        content: const Text('手动销假后会将请假结束时间更新为当前时间，确认销假吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    setState(() => _acting = true);
    try {
      await ref.read(courseLeaveProvider.notifier).resumeLeave(detail.id);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('手动销假成功')));
      Navigator.of(context).pop(true);
    } on CasException catch (exc) {
      if (mounted) {
        setState(() => _acting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(exc.message)));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _acting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('手动销假失败，请重试')));
      }
    }
  }

  void _openImagePreview(String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                child: Image.network(url, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: SafeArea(
                child: IconButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final detail = _detail;
    final canResume = detail?.canManualResumeAt(DateTime.now()) ?? false;

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: const Text('请假详情'),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
      ),
      bottomNavigationBar: detail != null && (detail.canCancel || canResume)
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  spaceMedium,
                  spaceSmall,
                  spaceMedium,
                  spaceMedium,
                ),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Row(
                      children: [
                        if (detail.canCancel)
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: FilledButton.tonal(
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.errorContainer,
                                  foregroundColor: colors.onErrorContainer,
                                ),
                                onPressed: _acting ? null : _deleteLeave,
                                child: const Text('删除请假单'),
                              ),
                            ),
                          ),
                        if (detail.canCancel && canResume)
                          const SizedBox(width: 12),
                        if (canResume)
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: FilledButton(
                                onPressed: _acting ? null : _resumeLeave,
                                child: const Text('手动销假'),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: 42,
                          color: colors.error,
                        ),
                        const SizedBox(height: 10),
                        Text(_error!, style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 14),
                        FilledButton.tonal(
                          onPressed: _load,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
                : _buildDetailBody(context, detail!),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailBody(BuildContext context, LeaveRecordDetail detail) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final voucherUrl = ref
        .read(courseLeaveProvider.notifier)
        .resolveVoucherUrl(detail.pictureVoucher);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          spaceMedium,
          spaceSmall,
          spaceMedium,
          spaceLarge,
        ),
        children: [
          if (detail.flowNodes.isNotEmpty) ...[
            Card.outlined(
              margin: EdgeInsets.zero,
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '请假流程',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (var i = 0; i < detail.flowNodes.length; i++)
                      _FlowNodeRow(
                        node: detail.flowNodes[i],
                        isLast: i == detail.flowNodes.length - 1,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Card.outlined(
            margin: EdgeInsets.zero,
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _InfoItem(
                    label: '请假类别',
                    value: detail.isBatch ? '教师协助请假' : '课程请假',
                  ),
                  const Divider(height: 20),
                  if (detail.isBatch)
                    _InfoItem(
                      label: '申请人',
                      value: detail.userName.isNotEmpty
                          ? detail.userName
                          : '暂无',
                    )
                  else
                    _InfoItem(
                      label: '请假课程',
                      value: detail.courseName.isNotEmpty
                          ? detail.courseName
                          : '暂无',
                    ),
                  const Divider(height: 20),
                  _InfoItem(
                    label: '开始时间',
                    value: formatLeaveDateTime(detail.beginTime),
                  ),
                  const Divider(height: 20),
                  _InfoItem(
                    label: '结束时间',
                    value: formatLeaveDateTime(detail.endTime),
                  ),
                  if (!detail.isBatch) ...[
                    const Divider(height: 20),
                    _InfoItem(
                      label: '请假类型',
                      value: detail.leaveType.isNotEmpty
                          ? detail.leaveType
                          : '暂无',
                    ),
                  ],
                  const Divider(height: 20),
                  _InfoItem(
                    label: '请假原因',
                    value: detail.reason.isNotEmpty ? detail.reason : '暂无',
                  ),
                ],
              ),
            ),
          ),
          if (!detail.isBatch) ...[
            const SizedBox(height: 12),
            Card.outlined(
              margin: EdgeInsets.zero,
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '请假凭证',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (voucherUrl != null)
                      GestureDetector(
                        onTap: () => _openImagePreview(voucherUrl),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            voucherUrl,
                            height: 180,
                            width: 180,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              height: 100,
                              width: 140,
                              color: colors.surfaceContainerHigh,
                              alignment: Alignment.center,
                              child: Text(
                                '凭证加载失败',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Text(
                        '暂无凭证',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FlowNodeRow extends StatelessWidget {
  const _FlowNodeRow({required this.node, required this.isLast});

  final LeaveFlowNode node;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dotColor = node.isFinished ? const Color(0xFF16A34A) : colors.primary;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 22,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dotColor,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: colors.outlineVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        node.name,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (node.result.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: dotColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            node.result,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: dotColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (node.executors.isNotEmpty)
                        Expanded(
                          child: Text(
                            node.executors.join('、'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      if (node.finishTime != null)
                        Text(
                          formatLeaveDateTime(node.finishTime),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  if (node.remark.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      node.remark,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 76,
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}
