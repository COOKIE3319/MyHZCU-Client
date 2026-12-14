import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/cjgl/cjgl_client.dart';
import '../../core/profile/student_profile.dart';
import '../services/service_catalog.dart';
import 'user_info_controller.dart';
import 'user_info_models.dart';

/// Displays student profile card (`https://cjh52.hzcu.edu.cn/userInfo`):
/// basic info expanded at top, all other portrait sections collapsed below.
class UserInfoPage extends ConsumerStatefulWidget {
  const UserInfoPage({super.key});

  @override
  ConsumerState<UserInfoPage> createState() => _UserInfoPageState();
}

class _UserInfoPageState extends ConsumerState<UserInfoPage> {
  static const _basicCoveredCodes = {
    'gender',
    'dormBuildingName',
    'dormName',
    'dormCounselor',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(userInfoProvider.notifier).load();
      }
    });
  }

  Future<void> _copyValue(String label, String value) async {
    if (value.isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('已复制$label'),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(userInfoProvider);
    final doc = state.document;
    final colorScheme = Theme.of(context).colorScheme;

    ref.listen<UserInfoState>(userInfoProvider, (previous, next) {
      final err = next.errorMessage;
      if (err != null &&
          err != previous?.errorMessage &&
          next.document != null) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(content: Text(err), duration: const Duration(seconds: 2)),
        );
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的信息'),
        actions: [
          if (state.canEdit)
            TextButton.icon(
              onPressed: state.isLoading || state.isSaving
                  ? null
                  : () => context.pushNamed(userInfoEditRoute),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('编辑'),
            ),
          IconButton(
            tooltip: '刷新',
            icon: state.isRefreshing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: state.isLoading || state.isRefreshing
                ? null
                : () => ref
                      .read(userInfoProvider.notifier)
                      .load(silentRefresh: true),
          ),
        ],
      ),
      body: _buildBody(context, state, doc, colorScheme),
    );
  }

  Widget _buildBody(
    BuildContext context,
    UserInfoState state,
    PortraitDocument? doc,
    ColorScheme colorScheme,
  ) {
    if (doc == null && state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (doc == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.badge_outlined, size: 48, color: colorScheme.outline),
              const SizedBox(height: 12),
              Text(
                state.errorMessage ?? '暂无个人信息',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () => ref.read(userInfoProvider.notifier).load(),
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }

    final extraBasicFields = <PortraitField>[];
    final collapsibleSections = <PortraitSection>[];
    for (final sec in doc.sections) {
      if (sec.name == '基础信息') {
        for (final f in sec.fields) {
          if (!_basicCoveredCodes.contains(f.code) && f.hasValue) {
            extraBasicFields.add(f);
          }
        }
      } else {
        collapsibleSections.add(sec);
      }
    }

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(userInfoProvider.notifier).load(silentRefresh: true),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              _BasicProfileCard(
                profile: doc.profile,
                extraFields: extraBasicFields,
                onCopy: _copyValue,
              ),
              const SizedBox(height: 16),
              for (final section in collapsibleSections) ...[
                _CollapsibleSectionCard(section: section, onCopy: _copyValue),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BasicProfileCard extends StatelessWidget {
  const _BasicProfileCard({
    required this.profile,
    required this.extraFields,
    required this.onCopy,
  });

  final StudentProfile profile;
  final List<PortraitField> extraFields;
  final Future<void> Function(String label, String value) onCopy;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final photoUrl = _resolvePhotoUrl(profile.photoPath);

    final rows = <(String, String, bool)>[
      if (profile.studentId.isNotEmpty) ('学号', profile.studentId, true),
      if (profile.gender.isNotEmpty) ('性别', profile.gender, false),
      if (profile.phone.isNotEmpty) ('手机号', profile.phone, true),
      if (profile.college.isNotEmpty) ('学院', profile.college, false),
      if (profile.specialty.isNotEmpty) ('专业', profile.specialty, false),
      if (profile.grade.isNotEmpty) ('年级', '${profile.grade}级', false),
      if (profile.clazz.isNotEmpty) ('行政班', profile.clazz, false),
      if (profile.educationalSystem.isNotEmpty)
        ('学制', '${profile.educationalSystem}年', false),
      if (profile.teacher.isNotEmpty) ('班主任', profile.teacher, false),
      if (profile.counselor.isNotEmpty) ('辅导员', profile.counselor, false),
      if (profile.dormSummary.isNotEmpty) ('宿舍', profile.dormSummary, false),
      if (profile.dormCounselor.isNotEmpty)
        ('驻楼辅导员', profile.dormCounselor, false),
      for (final f in extraFields)
        if (!f.isTable && f.stringValue.isNotEmpty)
          (f.name, f.stringValue, false),
    ];

    final initial = profile.name.isNotEmpty
        ? profile.name.substring(0, 1)
        : (profile.studentId.isNotEmpty
              ? profile.studentId.substring(0, 1)
              : '?');

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            color: colorScheme.surfaceContainerLow,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _StudentAvatar(photoUrl: photoUrl, fallbackText: initial),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.name.isEmpty ? profile.studentId : profile.name,
                        style: textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (profile.studentId.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          profile.studentId,
                          style: textTheme.titleMedium?.copyWith(
                            fontFamily: 'monospace',
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (profile.clazz.isNotEmpty ||
                          profile.college.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (profile.college.isNotEmpty) profile.college,
                            if (profile.clazz.isNotEmpty) profile.clazz,
                          ].join(' · '),
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '基础信息',
                  style: textTheme.titleSmall?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    const gap = 8.0;
                    final columns = constraints.maxWidth >= 520 ? 3 : 2;
                    final tileWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;

                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final item in rows)
                          SizedBox(
                            width: _shouldSpanFullRow(item.$1, item.$2, columns)
                                ? constraints.maxWidth
                                : tileWidth,
                            child: _BasicInfoTile(
                              label: item.$1,
                              value: item.$2,
                              mono: item.$3,
                              onTap: () => onCopy(item.$1, item.$2),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static bool _shouldSpanFullRow(String label, String value, int columns) {
    if (columns >= 3) {
      return value.length >= 14;
    }
    return label == '学院' && value.length >= 9 || value.length >= 13;
  }

  static String? _resolvePhotoUrl(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final normalized = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '${CjglClient.defaultOssOrigin}$normalized';
  }
}

class _BasicInfoTile extends StatelessWidget {
  const _BasicInfoTile({
    required this.label,
    required this.value,
    this.mono = false,
    this.onTap,
  });

  final String label;
  final String value;
  final bool mono;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: colorScheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.55),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: textTheme.bodyMedium?.copyWith(
                  fontFamily: mono ? 'monospace' : null,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudentAvatar extends StatelessWidget {
  const _StudentAvatar({required this.photoUrl, required this.fallbackText});

  final String? photoUrl;
  final String fallbackText;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: 76,
      height: 96,
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      alignment: Alignment.center,
      child: Text(
        fallbackText,
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
          color: colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    if (photoUrl == null) {
      return fallback;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 76,
        height: 96,
        child: Image.network(
          photoUrl!,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

class _CollapsibleSectionCard extends StatelessWidget {
  const _CollapsibleSectionCard({required this.section, required this.onCopy});

  final PortraitSection section;
  final Future<void> Function(String label, String value) onCopy;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final count = section.nonEmptyCount;
    final badgeText = count == 0
        ? '暂无'
        : (section.isSingleTableSection ? '$count 条' : '$count 项');

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  section.name,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                badgeText,
                style: textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          children: _buildSectionBody(context),
        ),
      ),
    );
  }

  List<Widget> _buildSectionBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final widgets = <Widget>[];

    for (final field in section.fields) {
      if (field.isTable) {
        if (!section.isSingleTableSection) {
          widgets.add(
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  field.name,
                  style: textTheme.labelLarge?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        }
        if (field.tableRows.isEmpty) {
          widgets.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '暂无记录',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          );
        } else {
          for (var i = 0; i < field.tableRows.length; i++) {
            final row = field.tableRows[i];
            widgets.add(
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 4 : 8),
                child: _TableRecordCard(
                  headers: field.tableHeaders,
                  row: row,
                  onCopy: onCopy,
                ),
              ),
            );
          }
        }
      } else {
        if (widgets.isNotEmpty) {
          widgets.add(
            Divider(
              height: 1,
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          );
        }
        final display = field.stringValue.isEmpty ? '—' : field.stringValue;
        widgets.add(
          _KeyValueRow(
            label: field.name,
            value: display,
            muted: field.stringValue.isEmpty,
            onTap: field.stringValue.isEmpty
                ? null
                : () => onCopy(field.name, field.stringValue),
          ),
        );
      }
    }

    if (widgets.isEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '暂无记录',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }
}

class _TableRecordCard extends StatelessWidget {
  const _TableRecordCard({
    required this.headers,
    required this.row,
    required this.onCopy,
  });

  final Map<String, String> headers;
  final Map<String, String> row;
  final Future<void> Function(String label, String value) onCopy;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final entries = <(String, String)>[];
    if (headers.isNotEmpty) {
      for (final h in headers.entries) {
        final v = row[h.key]?.trim() ?? '';
        if (v.isNotEmpty) {
          entries.add((h.value, v));
        }
      }
    } else {
      for (final e in row.entries) {
        if (e.value.trim().isNotEmpty) {
          entries.add((e.key, e.value.trim()));
        }
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            _KeyValueRow(
              label: entries[i].$1,
              value: entries[i].$2,
              dense: true,
              onTap: () => onCopy(entries[i].$1, entries[i].$2),
            ),
          ],
        ],
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({
    required this.label,
    required this.value,
    this.muted = false,
    this.dense = false,
    this.onTap,
  });

  final String label;
  final String value;
  final bool muted;
  final bool dense;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: dense ? 7 : 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: dense ? 96 : 112,
              child: Text(
                label,
                style: (dense ? textTheme.bodySmall : textTheme.bodyMedium)
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: (dense ? textTheme.bodySmall : textTheme.bodyMedium)
                    ?.copyWith(
                      color: muted
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurface,
                      fontWeight: muted ? FontWeight.w400 : FontWeight.w500,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
