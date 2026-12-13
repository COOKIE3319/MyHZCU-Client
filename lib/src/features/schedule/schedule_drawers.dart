import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../services/service_catalog.dart';
import 'schedule_controller.dart';
import 'schedule_models.dart';

/// Shows the bottom drawer with full schedule details, quick leave action for
/// courses, and edit/delete triggers.
Future<void> showScheduleDetailSheet(
  BuildContext context,
  WidgetRef ref,
  ScheduleItem item,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return _ScheduleDetailSheet(
        item: item,
        onQuickLeave: () {
          Navigator.of(sheetContext).pop();
          context.pushNamed(
            leaveRoute,
            extra: QuickLeaveDraft.fromCourse(item),
          );
        },
        onEdit: () {
          Navigator.of(sheetContext).pop();
          showScheduleEditorSheet(context, ref, existing: item);
        },
        onDelete: () async {
          Navigator.of(sheetContext).pop();
          await ref.read(scheduleProvider.notifier).deleteItem(item.id);
        },
      );
    },
  );
}

class _ScheduleDetailSheet extends StatelessWidget {
  const _ScheduleDetailSheet({
    required this.item,
    required this.onQuickLeave,
    required this.onEdit,
    required this.onDelete,
  });

  final ScheduleItem item;
  final VoidCallback onQuickLeave;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final teacher = item.effectiveTeacher;
    final extraAttrs = item.customAttributes.entries
        .where(
          (entry) =>
              entry.value.trim().isNotEmpty &&
              !(item.type == ScheduleType.course && entry.key == '教师'),
        )
        .toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          spaceLarge,
          0,
          spaceLarge,
          spaceLarge,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      item.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.secondaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.typeLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: spaceMedium),
              _DetailRow(
                icon: Icons.schedule_outlined,
                label: '时间',
                value: '${formatIsoDate(item.date)}  ${item.timeRangeLabel}',
              ),
              if (item.location.isNotEmpty)
                _DetailRow(
                  icon: Icons.place_outlined,
                  label: '地点',
                  value: item.location,
                ),
              if (item.type == ScheduleType.course && teacher != null)
                _DetailRow(
                  icon: Icons.person_outline,
                  label: '教师',
                  value: teacher,
                ),
              for (final entry in extraAttrs)
                _DetailRow(
                  icon: Icons.label_outline,
                  label: entry.key,
                  value: entry.value,
                ),
              if (item.notes.isNotEmpty)
                _DetailRow(
                  icon: Icons.notes_outlined,
                  label: '备注',
                  value: item.notes,
                ),
              const SizedBox(height: spaceLarge),
              if (item.type == ScheduleType.course) ...[
                FilledButton.tonalIcon(
                  onPressed: onQuickLeave,
                  icon: const Icon(Icons.edit_calendar_outlined),
                  label: const Text('快速请假'),
                ),
                const SizedBox(height: spaceSmall),
              ],
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('编辑日程'),
                    ),
                  ),
                  const SizedBox(width: spaceSmall),
                  IconButton.outlined(
                    tooltip: '删除',
                    onPressed: onDelete,
                    icon: Icon(Icons.delete_outline, color: colors.error),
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

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: 10),
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// Shows the bottom drawer to create a new schedule or edit an existing one.
Future<void> showScheduleEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  ScheduleItem? existing,
  DateTime? initialDate,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return _ScheduleEditorSheet(
        existing: existing,
        initialDate: initialDate ?? DateTime.now(),
        customTypes: ref.read(scheduleProvider).customTypes,
        onSave: (item) async {
          final notifier = ref.read(scheduleProvider.notifier);
          if (existing == null) {
            await notifier.addItem(item);
          } else {
            await notifier.updateItem(item);
          }
          if (sheetContext.mounted) {
            Navigator.of(sheetContext).pop();
          }
        },
      );
    },
  );
}

class _CustomAttrField {
  _CustomAttrField({required String key, required String value})
    : keyController = TextEditingController(text: key),
      valueController = TextEditingController(text: value);

  final TextEditingController keyController;
  final TextEditingController valueController;

  void dispose() {
    keyController.dispose();
    valueController.dispose();
  }
}

class _ScheduleEditorSheet extends StatefulWidget {
  const _ScheduleEditorSheet({
    required this.initialDate,
    required this.customTypes,
    required this.onSave,
    this.existing,
  });

  final ScheduleItem? existing;
  final DateTime initialDate;
  final List<String> customTypes;
  final Future<void> Function(ScheduleItem item) onSave;

  @override
  State<_ScheduleEditorSheet> createState() => _ScheduleEditorSheetState();
}

class _ScheduleEditorSheetState extends State<_ScheduleEditorSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _customTypeController;
  late final TextEditingController _locationController;
  late final TextEditingController _notesController;
  late ScheduleType _type;
  late DateTime _date;
  late int _startMinute;
  int? _endMinute;
  final List<_CustomAttrField> _attrFields = [];
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleController = TextEditingController(text: e?.title ?? '');
    _customTypeController = TextEditingController(
      text: e?.customTypeLabel ?? '',
    );
    _locationController = TextEditingController(text: e?.location ?? '');
    _notesController = TextEditingController(text: e?.notes ?? '');
    _type = e?.type ?? ScheduleType.activity;
    _date =
        e?.date ??
        DateTime(
          widget.initialDate.year,
          widget.initialDate.month,
          widget.initialDate.day,
        );
    _startMinute = e?.startMinute ?? (14 * 60);
    _endMinute = e?.endMinute;

    final existingAttrs = <String, String>{
      if (e?.teacher != null && e!.teacher!.isNotEmpty) '教师': e.teacher!,
      ...?e?.customAttributes,
    };
    for (final entry in existingAttrs.entries) {
      _attrFields.add(_CustomAttrField(key: entry.key, value: entry.value));
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _customTypeController.dispose();
    _locationController.dispose();
    _notesController.dispose();
    for (final field in _attrFields) {
      field.dispose();
    }
    super.dispose();
  }

  void _addAttrField(String presetKey) {
    setState(() {
      _attrFields.add(_CustomAttrField(key: presetKey, value: ''));
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _pickStartTime() async {
    final result = await _showWheelTimePicker(
      context,
      title: '开始时间',
      initialMinute: _startMinute,
    );
    if (result == null || result.cleared || result.minute == null) {
      return;
    }
    final mins = result.minute!;
    setState(() {
      _validationError = null;
      _startMinute = mins;
      if (_endMinute != null && _endMinute! <= mins) {
        _endMinute = (mins + 90).clamp(mins + 15, 23 * 60 + 55);
      }
    });
  }

  Future<void> _pickEndTime() async {
    final initial = _endMinute ?? (_startMinute + 90).clamp(0, 23 * 60 + 55);
    final result = await _showWheelTimePicker(
      context,
      title: '结束时间',
      initialMinute: initial,
      allowClear: _endMinute != null,
    );
    if (result == null) {
      return;
    }
    if (result.cleared) {
      setState(() {
        _validationError = null;
        _endMinute = null;
      });
      return;
    }
    final mins = result.minute!;
    if (mins <= _startMinute) {
      setState(() => _validationError = '结束时间需晚于开始时间');
      return;
    }
    setState(() {
      _validationError = null;
      _endMinute = mins;
    });
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _validationError = '请输入日程名称');
      return;
    }
    if (_type == ScheduleType.custom &&
        _customTypeController.text.trim().isEmpty) {
      setState(() => _validationError = '请输入自定义日程类型');
      return;
    }

    final attrs = <String, String>{};
    for (final field in _attrFields) {
      final k = field.keyController.text.trim();
      final v = field.valueController.text.trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        attrs[k] = v;
      }
    }

    final existing = widget.existing;
    final id =
        existing?.id ??
        'user_${DateTime.now().microsecondsSinceEpoch}_${title.hashCode.abs()}';

    final item = ScheduleItem(
      id: id,
      title: title,
      type: _type,
      customTypeLabel: _type == ScheduleType.custom
          ? _customTypeController.text.trim()
          : null,
      date: _date,
      startMinute: _startMinute,
      endMinute: _endMinute,
      location: _locationController.text.trim(),
      notes: _notesController.text.trim(),
      teacher: attrs['教师'],
      customAttributes: attrs,
      source: existing?.source ?? ScheduleSource.userCreated,
      colorIndex: existing?.colorIndex,
    );

    await widget.onSave(item);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          spaceLarge,
          0,
          spaceLarge,
          spaceLarge + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null ? '新建日程' : '编辑日程',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: spaceMedium),
              TextField(
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '日程名称',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final t in ScheduleType.values)
                    ChoiceChip(
                      label: Text(t.defaultLabel),
                      selected: _type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                ],
              ),
              if (_type == ScheduleType.custom) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _customTypeController,
                  decoration: const InputDecoration(
                    labelText: '自定义类型名称',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (widget.customTypes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final label in widget.customTypes)
                        ActionChip(
                          label: Text(label),
                          onPressed: () {
                            _customTypeController.text = label;
                          },
                        ),
                    ],
                  ),
                ],
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: _pickDate,
                      child: Text(
                        '${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 3,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: _pickStartTime,
                      child: Text(formatMinuteOfDay(_startMinute), maxLines: 1),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '–',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: _pickEndTime,
                      child: Text(
                        _endMinute == null
                            ? '结束'
                            : formatMinuteOfDay(_endMinute!),
                        maxLines: 1,
                        style: _endMinute == null
                            ? TextStyle(color: colors.onSurfaceVariant)
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _locationController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '地点',
                  prefixIcon: Icon(Icons.place_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notesController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: '备注',
                  prefixIcon: Icon(Icons.notes_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: const Text('教师'),
                    onPressed: () => _addAttrField('教师'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: const Text('讲者'),
                    onPressed: () => _addAttrField('讲者'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: const Text('自定义属性'),
                    onPressed: () => _addAttrField(''),
                  ),
                ],
              ),
              for (var i = 0; i < _attrFields.length; i++) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    SizedBox(
                      width: 92,
                      child: TextField(
                        controller: _attrFields[i].keyController,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: '属性',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _attrFields[i].valueController,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: '内容',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        setState(() {
                          final removed = _attrFields.removeAt(i);
                          removed.dispose();
                        });
                      },
                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                    ),
                  ],
                ),
              ],
              if (_validationError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _validationError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ],
              const SizedBox(height: spaceMedium),
              FilledButton(onPressed: _save, child: const Text('保存')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows the appearance configuration bottom sheet for the timetable.
Future<void> showScheduleAppearanceSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      return Consumer(
        builder: (context, ref, _) {
          final appearance = ref.watch(scheduleProvider).appearance;
          final notifier = ref.read(scheduleProvider.notifier);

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
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: spaceSmall,
                      vertical: spaceSmall,
                    ),
                    child: Text(
                      '外观设置',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('显示周末'),
                    value: appearance.showWeekend,
                    onChanged: (v) => notifier.updateAppearance(
                      appearance.copyWith(showWeekend: v),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('显示节次时间'),
                    value: appearance.showPeriodTimes,
                    onChanged: (v) => notifier.updateAppearance(
                      appearance.copyWith(showPeriodTimes: v),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: spaceMedium,
                      vertical: spaceSmall,
                    ),
                    child: Row(
                      children: [
                        const Text('卡片配色'),
                        const Spacer(),
                        SegmentedButton<SchedulePaletteStyle>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: SchedulePaletteStyle.tonal,
                              label: Text('柔和'),
                            ),
                            ButtonSegment(
                              value: SchedulePaletteStyle.vivid,
                              label: Text('鲜明'),
                            ),
                          ],
                          selected: {appearance.paletteStyle},
                          onSelectionChanged: (set) =>
                              notifier.updateAppearance(
                                appearance.copyWith(paletteStyle: set.first),
                              ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: spaceMedium,
                      vertical: spaceSmall,
                    ),
                    child: Row(
                      children: [
                        const Text('格子高度'),
                        Expanded(
                          child: Slider(
                            value: appearance.rowHeight,
                            min: 44,
                            max: 72,
                            divisions: 7,
                            onChanged: (v) => notifier.updateAppearance(
                              appearance.copyWith(rowHeight: v),
                            ),
                          ),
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
    },
  );
}

class _WheelTimeResult {
  const _WheelTimeResult({this.minute, this.cleared = false});

  final int? minute;
  final bool cleared;
}

/// Ergonomic 2-column rolling wheel time picker (Hour 00–23 | Minute 00–59)
/// with an optional direct keyboard-input mode and optional clear action.
Future<_WheelTimeResult?> _showWheelTimePicker(
  BuildContext context, {
  required String title,
  required int initialMinute,
  bool allowClear = false,
}) {
  return showModalBottomSheet<_WheelTimeResult>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      return _WheelTimePickerSheet(
        title: title,
        initialMinute: initialMinute,
        allowClear: allowClear,
      );
    },
  );
}

class _WheelTimePickerSheet extends StatefulWidget {
  const _WheelTimePickerSheet({
    required this.title,
    required this.initialMinute,
    required this.allowClear,
  });

  final String title;
  final int initialMinute;
  final bool allowClear;

  @override
  State<_WheelTimePickerSheet> createState() => _WheelTimePickerSheetState();
}

class _WheelTimePickerSheetState extends State<_WheelTimePickerSheet> {
  late int _hour;
  late int _minute;
  late final FixedExtentScrollController _hourController;
  late final FixedExtentScrollController _minuteController;
  late final TextEditingController _hourTextController;
  late final TextEditingController _minuteTextController;
  bool _manualInput = false;

  @override
  void initState() {
    super.initState();
    final clamped = widget.initialMinute.clamp(0, 23 * 60 + 59);
    _hour = clamped ~/ 60;
    _minute = clamped % 60;
    _hourController = FixedExtentScrollController(initialItem: _hour);
    _minuteController = FixedExtentScrollController(initialItem: _minute);
    _hourTextController = TextEditingController(
      text: _hour.toString().padLeft(2, '0'),
    );
    _minuteTextController = TextEditingController(
      text: _minute.toString().padLeft(2, '0'),
    );
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    _hourTextController.dispose();
    _minuteTextController.dispose();
    super.dispose();
  }

  void _toggleMode() {
    setState(() {
      if (_manualInput) {
        final h = int.tryParse(_hourTextController.text.trim());
        final m = int.tryParse(_minuteTextController.text.trim());
        if (h != null && h >= 0 && h <= 23) {
          _hour = h;
        }
        if (m != null && m >= 0 && m <= 59) {
          _minute = m;
        }
        _manualInput = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_hourController.hasClients) {
            _hourController.jumpToItem(_hour);
          }
          if (_minuteController.hasClients) {
            _minuteController.jumpToItem(_minute);
          }
        });
      } else {
        _hourTextController.text = _hour.toString().padLeft(2, '0');
        _minuteTextController.text = _minute.toString().padLeft(2, '0');
        _manualInput = true;
      }
    });
  }

  void _confirm() {
    var h = _hour;
    var m = _minute;
    if (_manualInput) {
      final parsedH = int.tryParse(_hourTextController.text.trim());
      final parsedM = int.tryParse(_minuteTextController.text.trim());
      if (parsedH != null && parsedH >= 0 && parsedH <= 23) {
        h = parsedH;
      }
      if (parsedM != null && parsedM >= 0 && parsedM <= 59) {
        m = parsedM;
      }
    }
    Navigator.of(context).pop(_WheelTimeResult(minute: h * 60 + m));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          spaceLarge,
          0,
          spaceLarge,
          spaceLarge + bottomInset,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  widget.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: _manualInput ? '滚轮选择' : '键盘输入',
                  onPressed: _toggleMode,
                  icon: Icon(
                    _manualInput
                        ? Icons.view_day_outlined
                        : Icons.keyboard_outlined,
                    size: 20,
                  ),
                ),
                if (widget.allowClear)
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(const _WheelTimeResult(cleared: true)),
                    child: const Text('清除'),
                  ),
                FilledButton.tonal(
                  onPressed: _confirm,
                  child: const Text('确定'),
                ),
              ],
            ),
            const SizedBox(height: spaceSmall),
            if (_manualInput)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: spaceMedium),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 84,
                      child: TextField(
                        controller: _hourTextController,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                        decoration: const InputDecoration(
                          labelText: '时',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(':', style: theme.textTheme.headlineSmall),
                    ),
                    SizedBox(
                      width: 84,
                      child: TextField(
                        controller: _minuteTextController,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                        decoration: const InputDecoration(
                          labelText: '分',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              SizedBox(
                height: 184,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: ListWheelScrollView.useDelegate(
                            controller: _hourController,
                            itemExtent: 40,
                            diameterRatio: 1.4,
                            perspective: 0.003,
                            physics: const FixedExtentScrollPhysics(),
                            onSelectedItemChanged: (idx) {
                              setState(() => _hour = idx);
                            },
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: 24,
                              builder: (context, index) {
                                final selected = index == _hour;
                                return Center(
                                  child: Text(
                                    '${index.toString().padLeft(2, '0')} 时',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                          color: selected
                                              ? colors.onSurface
                                              : colors.onSurfaceVariant,
                                        ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        Text(
                          ':',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Expanded(
                          child: ListWheelScrollView.useDelegate(
                            controller: _minuteController,
                            itemExtent: 40,
                            diameterRatio: 1.4,
                            perspective: 0.003,
                            physics: const FixedExtentScrollPhysics(),
                            onSelectedItemChanged: (idx) {
                              setState(() => _minute = idx);
                            },
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: 60,
                              builder: (context, index) {
                                final selected = index == _minute;
                                return Center(
                                  child: Text(
                                    '${index.toString().padLeft(2, '0')} 分',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                          color: selected
                                              ? colors.onSurface
                                              : colors.onSurfaceVariant,
                                        ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
