import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/cas_models.dart';
import 'user_info_controller.dart';
import 'user_info_models.dart';

/// Edits student portrait fields (`studentPortraitEdit`: text, select, and
/// sub-table entries such as family relationships; omits signature upload).
class UserInfoEditPage extends ConsumerStatefulWidget {
  const UserInfoEditPage({super.key});

  @override
  ConsumerState<UserInfoEditPage> createState() => _UserInfoEditPageState();
}

class _UserInfoEditPageState extends ConsumerState<UserInfoEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _textControllers = <String, TextEditingController>{};

  EditablePortraitForm? _form;
  List<EditablePortraitField> _fields = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadForm();
  }

  @override
  void dispose() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadForm() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final form = await ref.read(userInfoProvider.notifier).loadEditableForm();
      if (!mounted) {
        return;
      }
      for (final c in _textControllers.values) {
        c.dispose();
      }
      _textControllers.clear();
      for (final f in form.fields) {
        if (f.kind == EditableFieldKind.text) {
          _textControllers[f.code] = TextEditingController(text: f.stringValue);
        }
      }
      setState(() {
        _form = form;
        _fields = List<EditablePortraitField>.from(form.fields);
        _loading = false;
      });
    } on CasException catch (exc) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = exc.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '加载可编辑信息失败';
        });
      }
    }
  }

  Future<void> _pickOption(int index) async {
    final field = _fields[index];
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    field.name,
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final opt in field.options)
                      ListTile(
                        title: Text(opt),
                        trailing: opt == field.stringValue
                            ? Icon(
                                Icons.check,
                                color: Theme.of(sheetContext)
                                    .colorScheme
                                    .primary,
                              )
                            : null,
                        onTap: () => Navigator.of(sheetContext).pop(opt),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
    if (selected != null && mounted) {
      setState(() {
        _fields[index] = field.copyWith(stringValue: selected);
      });
    }
  }

  Future<void> _editTableRow(int fieldIndex, {int? rowIndex}) async {
    final field = _fields[fieldIndex];
    final existing = rowIndex != null ? field.tableRows[rowIndex] : null;
    final controllers = <String, TextEditingController>{
      for (final key in field.tableHeaders.keys)
        key: TextEditingController(text: existing?[key] ?? ''),
    };

    final savedRow = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    rowIndex == null ? '添加${field.name}' : '编辑${field.name}',
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  for (final entry in field.tableHeaders.entries) ...[
                    TextField(
                      controller: controllers[entry.key],
                      decoration: InputDecoration(
                        labelText: entry.value,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  FilledButton(
                    onPressed: () {
                      final out = <String, String>{
                        for (final entry in controllers.entries)
                          entry.key: entry.value.text.trim(),
                      };
                      Navigator.of(sheetContext).pop(out);
                    },
                    child: const Text('确定'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    for (final c in controllers.values) {
      c.dispose();
    }

    if (savedRow != null && mounted) {
      final hasAny = savedRow.values.any((v) => v.isNotEmpty);
      if (!hasAny) {
        return;
      }
      final nextRows = List<Map<String, String>>.from(field.tableRows);
      if (rowIndex != null) {
        nextRows[rowIndex] = savedRow;
      } else {
        nextRows.add(savedRow);
      }
      setState(() {
        _fields[fieldIndex] = field.copyWith(tableRows: nextRows);
      });
    }
  }

  void _deleteTableRow(int fieldIndex, int rowIndex) {
    final field = _fields[fieldIndex];
    final nextRows = List<Map<String, String>>.from(field.tableRows)
      ..removeAt(rowIndex);
    setState(() {
      _fields[fieldIndex] = field.copyWith(tableRows: nextRows);
    });
  }

  Future<void> _submit() async {
    final baseForm = _form;
    if (baseForm == null) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final updated = <EditablePortraitField>[];
    for (final f in _fields) {
      if (f.kind == EditableFieldKind.text) {
        final val = _textControllers[f.code]?.text.trim() ?? '';
        updated.add(f.copyWith(stringValue: val));
      } else if (f.kind == EditableFieldKind.select) {
        if (f.required && f.stringValue.trim().isEmpty) {
          _showSnack('请选择${f.name}');
          return;
        }
        updated.add(f);
      } else {
        if (f.required && f.tableRows.isEmpty) {
          _showSnack('${f.name}不能为空');
          return;
        }
        updated.add(f);
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('提交修改'),
        content: const Text('确定要提交修改吗？'),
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

    final payload = EditablePortraitForm(
      uid: baseForm.uid,
      name: baseForm.name,
      studentDefinedNo: baseForm.studentDefinedNo,
      portraitCode: baseForm.portraitCode,
      portraitName: baseForm.portraitName,
      portraitRemark: baseForm.portraitRemark,
      fields: updated,
    );

    try {
      await ref.read(userInfoProvider.notifier).saveEditableForm(payload);
      if (!mounted) {
        return;
      }
      _showSnack('提交成功');
      Navigator.of(context).pop();
    } on CasException catch (exc) {
      if (mounted) {
        _showSnack(exc.message);
      }
    } catch (_) {
      if (mounted) {
        _showSnack('提交失败，请稍后重试');
      }
    }
  }

  void _showSnack(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSaving = ref.watch(userInfoProvider.select((s) => s.isSaving));
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑信息'),
        actions: [
          if (!_loading && _form != null)
            TextButton(
              onPressed: isSaving ? null : _submit,
              child: isSaving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('提交'),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _form == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error ?? '无法加载可编辑字段'),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: _loadForm,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      for (var i = 0; i < _fields.length; i++) ...[
                        _buildFieldEditor(context, i, colorScheme),
                        const SizedBox(height: 14),
                      ],
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: isSaving ? null : _submit,
                        child: Text(isSaving ? '提交中...' : '提交修改'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildFieldEditor(
    BuildContext context,
    int index,
    ColorScheme colorScheme,
  ) {
    final field = _fields[index];
    final label = field.required ? '${field.name} *' : field.name;

    if (field.kind == EditableFieldKind.text) {
      return TextFormField(
        controller: _textControllers[field.code],
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        validator: field.required
            ? (v) => (v == null || v.trim().isEmpty) ? '请填写${field.name}' : null
            : null,
      );
    }

    if (field.kind == EditableFieldKind.select) {
      return InkWell(
        onTap: () => _pickOption(index),
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            suffixIcon: const Icon(Icons.keyboard_arrow_down),
          ),
          child: Text(
            field.stringValue.isEmpty ? '请选择' : field.stringValue,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: field.stringValue.isEmpty
                  ? colorScheme.onSurfaceVariant
                  : colorScheme.onSurface,
            ),
          ),
        ),
      );
    }

    // Table field (e.g. familyRelationship)
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _editTableRow(index),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加'),
                ),
              ],
            ),
            if (field.tableRows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  '暂无记录',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              )
            else
              for (var r = 0; r < field.tableRows.length; r++) ...[
                if (r > 0) const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _editTableRow(index, rowIndex: r),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final h in field.tableHeaders.entries)
                                if ((field.tableRows[r][h.key] ?? '')
                                    .isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '${h.value}：${field.tableRows[r][h.key]}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '编辑',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _editTableRow(index, rowIndex: r),
                      ),
                      IconButton(
                        tooltip: '删除',
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: colorScheme.error,
                        ),
                        onPressed: () => _deleteTableRow(index, r),
                      ),
                    ],
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}
