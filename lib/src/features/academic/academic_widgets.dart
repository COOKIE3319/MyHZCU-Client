import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_login_page.dart';
import '../../core/jw/jw_models.dart';

/// Single-row academic term selector with `<` / `>` stepping buttons and a
/// slide-up bottom-sheet picker for academic year & semester.
///
/// Any change immediately notifies [onChanged] so pages auto-query without a
/// separate submit button.
class AcademicTermToolbar extends StatelessWidget {
  const AcademicTermToolbar({
    super.key,
    required this.term,
    required this.yearOptions,
    required this.loading,
    required this.onChanged,
  });

  final JwAcademicTerm term;
  final List<int> yearOptions;
  final bool loading;
  final ValueChanged<JwAcademicTerm> onChanged;

  Future<void> _openTermPicker(BuildContext context) async {
    final picked = await showModalBottomSheet<JwAcademicTerm>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) =>
          _AcademicTermPickerSheet(initialTerm: term, yearOptions: yearOptions),
    );
    if (picked != null &&
        (picked.year != term.year || picked.term != term.term)) {
      onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            IconButton.filledTonal(
              tooltip: '上一学期',
              onPressed: loading ? null : () => onChanged(term.shift(-1)),
              icon: const Icon(Icons.chevron_left),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: loading ? null : () => _openTermPicker(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            term.displayLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: loading
                                  ? colors.onSurfaceVariant
                                  : colors.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (loading)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Icon(
                            Icons.keyboard_arrow_down,
                            size: 20,
                            color: colors.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: '下一学期',
              onPressed: loading ? null : () => onChanged(term.shift(1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }
}

class _AcademicTermPickerSheet extends StatefulWidget {
  const _AcademicTermPickerSheet({
    required this.initialTerm,
    required this.yearOptions,
  });

  final JwAcademicTerm initialTerm;
  final List<int> yearOptions;

  @override
  State<_AcademicTermPickerSheet> createState() =>
      _AcademicTermPickerSheetState();
}

class _AcademicTermPickerSheetState extends State<_AcademicTermPickerSheet> {
  late int _selectedYear;
  late int _selectedTerm;

  @override
  void initState() {
    super.initState();
    _selectedYear = widget.yearOptions.contains(widget.initialTerm.year)
        ? widget.initialTerm.year
        : 0;
    _selectedTerm = _selectedYear == 0 ? 0 : widget.initialTerm.term;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const termChoices = <(int, String)>[(0, '全学年'), (1, '第1学期'), (2, '第2学期')];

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
            Text(
              '选择学年与学期',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: spaceMedium),
            Text(
              '学年',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final year in widget.yearOptions)
                  ChoiceChip(
                    label: Text(year == 0 ? '全部学年' : '$year-${year + 1}'),
                    selected: _selectedYear == year,
                    selectedColor: colors.primaryContainer,
                    onSelected: (_) {
                      setState(() {
                        _selectedYear = year;
                        if (year == 0) {
                          _selectedTerm = 0;
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: spaceMedium),
            Text(
              '学期',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (code, label) in termChoices)
                  ChoiceChip(
                    label: Text(label),
                    selected: _selectedTerm == code,
                    selectedColor: colors.primaryContainer,
                    onSelected: _selectedYear == 0
                        ? null
                        : (_) => setState(() => _selectedTerm = code),
                  ),
              ],
            ),
            const SizedBox(height: spaceLarge),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(
                JwAcademicTerm(
                  year: _selectedYear,
                  term: _selectedYear == 0 ? 0 : _selectedTerm,
                ),
              ),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }
}

class AcademicLoginPrompt extends StatelessWidget {
  const AcademicLoginPrompt({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Card(
          margin: const EdgeInsets.all(spaceLarge),
          child: Padding(
            padding: const EdgeInsets.all(spaceLarge),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.school_outlined, size: 44, color: colors.primary),
                const SizedBox(height: spaceMedium),
                Text('请先绑定校园身份', style: theme.textTheme.titleMedium),
                const SizedBox(height: spaceMedium),
                FilledButton(
                  onPressed: () => context.pushNamed(campusIdentityRoute),
                  child: const Text('去登录'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AcademicErrorBanner extends StatelessWidget {
  const AcademicErrorBanner({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: colors.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: Text(
                '重试',
                style: TextStyle(color: colors.onErrorContainer),
              ),
            ),
        ],
      ),
    );
  }
}
