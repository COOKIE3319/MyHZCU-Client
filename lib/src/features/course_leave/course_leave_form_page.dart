import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/auth/cas_models.dart';
import '../schedule/schedule_models.dart';
import 'course_leave_controller.dart';
import 'course_leave_image_picker.dart';
import 'course_leave_models.dart';
import 'course_leave_page.dart';

/// Leave application creation form (`发起请假`), also used directly by
/// 「日程表 → 详情 → 快速请假」 with pre-filled course and `-20m / +20m` time range.
class CourseLeaveFormPage extends ConsumerStatefulWidget {
  const CourseLeaveFormPage({
    this.draft,
    this.title = '发起请假',
    this.showRecordsAction = false,
    super.key,
  });

  final QuickLeaveDraft? draft;
  final String title;
  final bool showRecordsAction;

  @override
  ConsumerState<CourseLeaveFormPage> createState() =>
      _CourseLeaveFormPageState();
}

class _CourseLeaveFormPageState extends ConsumerState<CourseLeaveFormPage> {
  static const _cultureNatureCode = 'S200006';

  final _reasonController = TextEditingController();
  final _reasonFocusNode = FocusNode();
  late DateTime _beginTime;
  late DateTime _endTime;
  String _selectedNatureCode = _cultureNatureCode;
  final List<LeaveCourseOption> _selectedCourses = [];
  String _selectedLeaveType = '';
  LeaveVoucherFile? _voucher;
  bool _draftMatchedEnrolled = false;
  bool _userEditedCourses = false;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    if (draft != null) {
      _beginTime = _dateWithMinute(draft.date, draft.startMinute);
      _endTime = _dateWithMinute(draft.date, draft.endMinute);
      _selectedCourses.add(
        LeaveCourseOption(
          cid: 'draft_${draft.courseTitle.hashCode.abs()}',
          className: draft.courseTitle,
          teaName: draft.teacher?.trim() ?? '',
          teachers: (draft.teacher?.trim().isNotEmpty ?? false)
              ? [LeaveTeacherInfo(teaName: draft.teacher!.trim())]
              : const [],
          isManual: true,
        ),
      );
    } else {
      final now = DateTime.now();
      final rounded = DateTime(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute,
      ).add(const Duration(minutes: 10));
      _beginTime = rounded;
      _endTime = rounded.add(const Duration(hours: 2));
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      await ref.read(courseLeaveProvider.notifier).loadFormMetadata();
      if (!mounted) {
        return;
      }
      _syncDefaultsFromMetadata();
    });
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _reasonFocusNode.dispose();
    super.dispose();
  }

  void _dismissKeyboard() {
    _reasonFocusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  DateTime _dateWithMinute(DateTime date, int minuteOfDay) {
    final clamped = minuteOfDay.clamp(0, 24 * 60);
    if (clamped == 24 * 60) {
      return DateTime(date.year, date.month, date.day, 23, 59);
    }
    return DateTime(
      date.year,
      date.month,
      date.day,
      clamped ~/ 60,
      clamped % 60,
    );
  }

  void _syncDefaultsFromMetadata() {
    final state = ref.read(courseLeaveProvider);
    var changed = false;

    if (_selectedNatureCode.isEmpty && state.courseNatures.isNotEmpty) {
      _selectedNatureCode = state.courseNatures.first.code;
      changed = true;
    }

    if (_selectedLeaveType.isEmpty && state.leaveTypes.isNotEmpty) {
      _selectedLeaveType = state.leaveTypes.contains('病假')
          ? '病假'
          : state.leaveTypes.first;
      changed = true;
    }

    final draft = widget.draft;
    if (draft != null && !_draftMatchedEnrolled && !_userEditedCourses) {
      final matched = _matchEnrolledCourseForDraft(draft, state);
      if (matched != null) {
        _selectedCourses
          ..clear()
          ..add(matched);
        _selectedNatureCode = matched.natureCode.isNotEmpty
            ? matched.natureCode
            : _cultureNatureCode;
        _draftMatchedEnrolled = true;
        changed = true;
      }
    }

    if (changed && mounted) {
      setState(() {});
    }
  }

  LeaveCourseOption? _matchEnrolledCourseForDraft(
    QuickLeaveDraft draft,
    CourseLeaveState state,
  ) {
    final targetTitle = _normalizeName(draft.courseTitle);
    final targetTeacher = _normalizeName(draft.teacher ?? '');
    final allEnrolled = <LeaveCourseOption>[
      for (final list in state.coursesByNature.values) ...list,
    ];
    if (allEnrolled.isEmpty) {
      return null;
    }
    // 1. Exact course title + teacher match.
    for (final c in allEnrolled) {
      if (_normalizeName(c.className) == targetTitle &&
          targetTeacher.isNotEmpty &&
          _normalizeName(c.teaName).contains(targetTeacher)) {
        return c;
      }
    }
    // 2. Exact course title match.
    for (final c in allEnrolled) {
      if (_normalizeName(c.className) == targetTitle) {
        return c;
      }
    }
    // 3. Substring containment match.
    for (final c in allEnrolled) {
      final norm = _normalizeName(c.className);
      if (norm.contains(targetTitle) || targetTitle.contains(norm)) {
        return c;
      }
    }
    return null;
  }

  String _normalizeName(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), '').toLowerCase();

  Future<void> _pickDateTime({required bool isStart}) async {
    _dismissKeyboard();
    final state = ref.read(courseLeaveProvider);
    final current = isStart ? _beginTime : _endTime;
    final now = DateTime.now();
    final minDate = state.allowCompensatoryLeave
        ? DateTime(2024)
        : DateTime(now.year, now.month, now.day);

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: current.isBefore(minDate) ? minDate : current,
      firstDate: minDate,
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (pickedDate == null || !mounted) {
      return;
    }

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (pickedTime == null || !mounted) {
      return;
    }

    final combined = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );

    setState(() {
      if (isStart) {
        _beginTime = combined;
        if (!_endTime.isAfter(_beginTime)) {
          _endTime = _beginTime.add(const Duration(hours: 2));
        }
      } else {
        _endTime = combined;
      }
    });
  }

  Future<void> _openCoursePicker() async {
    _dismissKeyboard();
    final result = await showModalBottomSheet<List<LeaveCourseOption>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CoursePickerSheet(
        natureCode: _cultureNatureCode,
        initialSelected: List<LeaveCourseOption>.from(_selectedCourses),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _userEditedCourses = true;
        _selectedNatureCode = _cultureNatureCode;
        _selectedCourses
          ..clear()
          ..addAll(result);
      });
    }
  }

  Future<void> _openLeaveTypePicker(List<String> leaveTypes) async {
    _dismissKeyboard();
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '选择请假类型',
                      style: Theme.of(sheetContext).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final type in leaveTypes)
                        ListTile(
                          title: Text(type),
                          trailing: type == _selectedLeaveType
                              ? Icon(Icons.check, color: colors.primary)
                              : null,
                          selected: type == _selectedLeaveType,
                          onTap: () => Navigator.of(sheetContext).pop(type),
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
    if (picked != null && mounted) {
      setState(() => _selectedLeaveType = picked);
    }
  }

  Future<void> _pickVoucher() async {
    _dismissKeyboard();
    final source = await showModalBottomSheet<LeaveImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('从相册选择'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(LeaveImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('拍照'),
                onTap: () =>
                    Navigator.of(sheetContext).pop(LeaveImageSource.camera),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (source == null || !mounted) {
      return;
    }
    try {
      final file = await ref.read(leaveImagePickerProvider).pickImage(source);
      if (file != null && mounted) {
        setState(() => _voucher = file);
      }
    } catch (exc) {
      if (mounted) {
        _showSnack('无法读取图片：$exc');
      }
    }
  }

  Future<void> _submit() async {
    _dismissKeyboard();
    final state = ref.read(courseLeaveProvider);
    if (_selectedCourses.isEmpty) {
      _showSnack('请先选择请假课程');
      return;
    }
    for (final c in _selectedCourses) {
      if (c.className.trim().isEmpty) {
        _showSnack('请填完整课程名');
        return;
      }
      if (c.teaName.trim().isEmpty) {
        _showSnack('请填完整教师名');
        return;
      }
    }

    final nowFloor = _floorToMinute(DateTime.now());
    final startFloor = _floorToMinute(_beginTime);
    final endFloor = _floorToMinute(_endTime);
    if (!state.allowCompensatoryLeave && startFloor.isBefore(nowFloor)) {
      _showSnack('开始时间不能早于当前时间');
      return;
    }
    if (!endFloor.isAfter(startFloor)) {
      _showSnack('结束时间须晚于开始时间');
      return;
    }
    if (_selectedLeaveType.isEmpty) {
      _showSnack('请选择请假类型');
      return;
    }
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      _showSnack('请输入请假原因');
      return;
    }
    final voucher = _voucher;
    if (voucher == null) {
      _showSnack('请上传请假凭证');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('确认提交'),
        content: const Text('确定提交本次课程请假申请吗？'),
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

    final natureCode = _selectedNatureCode.isNotEmpty
        ? _selectedNatureCode
        : (state.courseNatures.isNotEmpty
              ? state.courseNatures.first.code
              : 'S200006');

    try {
      await ref
          .read(courseLeaveProvider.notifier)
          .submitLeave(
            beginTime: _beginTime,
            endTime: _endTime,
            leaveType: _selectedLeaveType,
            reason: reason,
            courses: List<LeaveCourseOption>.from(_selectedCourses),
            natureCode: natureCode,
            voucher: voucher,
          );
      if (!mounted) {
        return;
      }
      _showSnack('请假申请已提交');
      Navigator.of(context).pop(true);
    } on CasException catch (exc) {
      if (mounted) {
        _showSnack(exc.message);
      }
    } catch (exc) {
      if (mounted) {
        _showSnack('提交失败：$exc');
      }
    }
  }

  DateTime _floorToMinute(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day, dt.hour, dt.minute);

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _sameDayRangeText() {
    final sh = _beginTime.hour.toString().padLeft(2, '0');
    final sm = _beginTime.minute.toString().padLeft(2, '0');
    final eh = _endTime.hour.toString().padLeft(2, '0');
    final em = _endTime.minute.toString().padLeft(2, '0');
    return '$sh:$sm-$eh:$em';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if (!(previous?.isBound ?? false) && next.isBound) {
        ref.read(courseLeaveProvider.notifier).loadFormMetadata().then((_) {
          if (mounted) {
            _syncDefaultsFromMetadata();
          }
        });
      }
    });

    final state = ref.watch(courseLeaveProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (_selectedLeaveType.isEmpty && state.leaveTypes.isNotEmpty) {
      _selectedLeaveType = state.leaveTypes.contains('病假')
          ? '病假'
          : state.leaveTypes.first;
    }
    if (_selectedNatureCode.isEmpty && state.courseNatures.isNotEmpty) {
      _selectedNatureCode = state.courseNatures.first.code;
    }

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: Text(widget.title),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
        actions: [
          if (widget.showRecordsAction)
            IconButton(
              tooltip: '请假记录',
              icon: const Icon(Icons.history_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CourseLeavePage(),
                  ),
                );
              },
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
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
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: state.isSubmitting ? null : _submit,
                  child: state.isSubmitting
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('提交请假'),
                ),
              ),
            ),
          ),
        ),
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _dismissKeyboard,
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  spaceMedium,
                  spaceSmall,
                  spaceMedium,
                  spaceLarge,
                ),
                children: [
                  if (state.isLoadingMetadata)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  _SectionCard(
                    title: '请假课程',
                    trailing: TextButton.icon(
                      onPressed: _openCoursePicker,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(_selectedCourses.isEmpty ? '选择课程' : '修改'),
                    ),
                    child: _selectedCourses.isEmpty
                        ? null
                        : Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final course in _selectedCourses)
                                InputChip(
                                  label: Text(course.displayLabel),
                                  onDeleted: () {
                                    setState(() {
                                      _userEditedCourses = true;
                                      _selectedCourses.remove(course);
                                    });
                                  },
                                ),
                            ],
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                    child: Text(
                      '也可在日程表点击课程详情快速请假。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SectionCard(
                    title: '请假时间',
                    trailing: _isSameDay(_beginTime, _endTime)
                        ? Text(
                            _sameDayRangeText(),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        : null,
                    child: Column(
                      children: [
                        _TimeRow(
                          label: '开始时间',
                          value: formatLeaveDateTime(_beginTime),
                          onTap: () => _pickDateTime(isStart: true),
                        ),
                        const Divider(height: 1),
                        _TimeRow(
                          label: '结束时间',
                          value: formatLeaveDateTime(_endTime),
                          onTap: () => _pickDateTime(isStart: false),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card.outlined(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: colors.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: InkWell(
                      onTap: () => _openLeaveTypePicker(state.leaveTypes),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            Text(
                              '请假类型',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _selectedLeaveType.isNotEmpty
                                  ? _selectedLeaveType
                                  : '请选择',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: _selectedLeaveType.isNotEmpty
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SectionCard(
                    title: '请假原因',
                    child: TextField(
                      controller: _reasonController,
                      focusNode: _reasonFocusNode,
                      maxLines: 3,
                      minLines: 2,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _dismissKeyboard(),
                      onTapOutside: (_) => _dismissKeyboard(),
                      decoration: const InputDecoration(
                        hintText: '请输入请假原因',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SectionCard(
                    title: '请假凭证',
                    child: _voucher == null
                        ? InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: _pickVoucher,
                            child: Container(
                              height: 108,
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHigh.withValues(
                                  alpha: 0.5,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: colors.outlineVariant,
                                ),
                              ),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.add_photo_alternate_outlined,
                                      size: 30,
                                      color: colors.primary,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '上传请假凭证',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.memory(
                                  _voucher!.bytes,
                                  width: 92,
                                  height: 92,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    width: 92,
                                    height: 92,
                                    color: colors.surfaceContainerHigh,
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.image_outlined,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _voucher!.filename,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w500,
                                          ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        OutlinedButton(
                                          onPressed: _pickVoucher,
                                          child: const Text('更换'),
                                        ),
                                        TextButton(
                                          onPressed: () =>
                                              setState(() => _voucher = null),
                                          child: const Text('移除'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, this.child, this.trailing});

  final String title;
  final Widget? child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, child == null ? 12 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                ?trailing,
              ],
            ),
            if (child != null) ...[const SizedBox(height: 8), child!],
          ],
        ),
      ),
    );
  }
}

class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 18, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _CoursePickerSheet extends ConsumerStatefulWidget {
  const _CoursePickerSheet({
    required this.natureCode,
    required this.initialSelected,
  });

  final String natureCode;
  final List<LeaveCourseOption> initialSelected;

  @override
  ConsumerState<_CoursePickerSheet> createState() => _CoursePickerSheetState();
}

class _CoursePickerSheetState extends ConsumerState<_CoursePickerSheet> {
  late List<LeaveCourseOption> _selected;
  bool _loadingCourses = false;

  @override
  void initState() {
    super.initState();
    _selected = List<LeaveCourseOption>.from(widget.initialSelected);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureLoaded());
  }

  Future<void> _ensureLoaded() async {
    final state = ref.read(courseLeaveProvider);
    if (!state.coursesByNature.containsKey(widget.natureCode)) {
      await _loadCourses();
    }
  }

  Future<void> _loadCourses() async {
    setState(() => _loadingCourses = true);
    try {
      await ref
          .read(courseLeaveProvider.notifier)
          .loadCoursesForNature(widget.natureCode);
    } finally {
      if (mounted) {
        setState(() => _loadingCourses = false);
      }
    }
  }

  void _toggleCourse(LeaveCourseOption course) {
    setState(() {
      final idx = _selected.indexWhere(
        (c) => !c.isManual && c.cid == course.cid,
      );
      if (idx >= 0) {
        _selected.removeAt(idx);
      } else {
        _selected.add(course);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(courseLeaveProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final courses =
        (state.coursesByNature[widget.natureCode] ??
                const <LeaveCourseOption>[])
            .reversed
            .toList();
    final manualCourses = _selected.where((c) => c.isManual).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollController) {
        return SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '选择课程',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _loadingCourses
                    ? const Center(child: CircularProgressIndicator())
                    : ListView(
                        controller: scrollController,
                        children: [
                          if (courses.isEmpty && manualCourses.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(32),
                              child: Center(
                                child: Text(
                                  '暂无可选课程',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          for (final course in courses)
                            CheckboxListTile(
                              value: _selected.any(
                                (c) => !c.isManual && c.cid == course.cid,
                              ),
                              onChanged: (_) => _toggleCourse(course),
                              title: Text(course.className),
                              subtitle: course.teaName.isNotEmpty
                                  ? Text(course.teaName)
                                  : null,
                            ),
                          if (manualCourses.isNotEmpty) ...[
                            const Divider(height: 1),
                            for (final manual in manualCourses)
                              ListTile(
                                leading: Icon(
                                  Icons.check_box,
                                  color: colors.primary,
                                ),
                                title: Text(manual.className),
                                subtitle: manual.teaName.isNotEmpty
                                    ? Text(manual.teaName)
                                    : null,
                                trailing: TextButton(
                                  onPressed: () {
                                    setState(() => _selected.remove(manual));
                                  },
                                  child: const Text('移除'),
                                ),
                              ),
                          ],
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_selected),
                    child: Text('确定（已选 ${_selected.length} 门）'),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
