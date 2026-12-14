import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/debug/app_info.dart';
import '../../core/debug/debug_store.dart';

const settingsRoute = 'settings';
const displaySettingsRoute = 'display-settings';
const termsSettingsRoute = 'terms-settings';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  int _versionTapCount = 0;
  DateTime? _lastTapTime;

  void _onVersionTap() {
    final debug = ref.read(debugProvider);
    if (debug.developerMode) {
      ref.read(debugProvider.notifier).openPanel();
      return;
    }

    final now = DateTime.now();
    if (_lastTapTime == null ||
        now.difference(_lastTapTime!) > const Duration(seconds: 2)) {
      _versionTapCount = 1;
    } else {
      _versionTapCount++;
    }
    _lastTapTime = now;

    final config = debug.config;
    final remaining = config.unlockTapCount - _versionTapCount;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (remaining <= 0) {
      _versionTapCount = 0;
      ref.read(debugProvider.notifier).setDeveloperMode(true);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        const SnackBar(
          content: Text('已开启开发者模式'),
          duration: Duration(seconds: 2),
        ),
      );
    } else if (config.unlockHintStartTap > 0 &&
        _versionTapCount >= config.unlockHintStartTap) {
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text('再点击 $remaining 次开启开发者模式'),
          duration: const Duration(milliseconds: 900),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final debug = ref.watch(debugProvider);
    final colors = Theme.of(context).colorScheme;

    return _SettingsScreen(
      title: '设置',
      sections: [
        _SettingsSection(
          title: '通用',
          rows: [
            ListTile(
              title: const Text('页面与显示'),
              trailing: Icon(
                Icons.chevron_right,
                color: colors.onSurfaceVariant,
              ),
              onTap: () => context.goNamed(displaySettingsRoute),
            ),
          ],
        ),
        _SettingsSection(
          title: '关于',
          rows: [
            ListTile(
              title: const Text('用户条款与隐私说明'),
              trailing: Icon(
                Icons.chevron_right,
                color: colors.onSurfaceVariant,
              ),
              onTap: () => context.goNamed(termsSettingsRoute),
            ),
            ListTile(
              title: const Text('版本号'),
              subtitle: const Text('构建日期 $appBuildDate'),
              trailing: Text(
                appVersionDisplay,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
              onTap: _onVersionTap,
            ),
            if (debug.developerMode)
              SwitchListTile(
                title: const Text('开发者模式'),
                value: debug.developerMode,
                onChanged: (value) {
                  ref.read(debugProvider.notifier).setDeveloperMode(value);
                },
              ),
          ],
        ),
      ],
    );
  }
}

class TermsSettingsPage extends StatelessWidget {
  const TermsSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.6,
    );

    return _SettingsScreen(
      title: '用户条款与隐私说明',
      sections: [
        _SettingsSection(
          title: '校园身份与本地凭据',
          rows: [
            Padding(
              padding: const EdgeInsets.all(spaceMedium),
              child: Text(
                '统一身份认证账号密码仅用于向浙大城市学院认证系统（ca.hzcu.edu.cn）提交登录与自动续签，不会上传至第三方服务器。\n\n'
                '凭据与认证票据通过操作系统安全存储（Keychain / Android Keystore）加密保存在本机；退出登录时将一并清除。',
                style: bodyStyle,
              ),
            ),
          ],
        ),
        _SettingsSection(
          title: '服务说明',
          rows: [
            Padding(
              padding: const EdgeInsets.all(spaceMedium),
              child: Text(
                'MyHZCU 为面向浙大城市学院在校生的校园工具客户端。各校园服务的数据来源与可用性取决于对应校内系统的运行状态。',
                style: bodyStyle,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class DisplaySettingsPage extends ConsumerWidget {
  const DisplaySettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final controller = ref.read(appearanceProvider.notifier);
    const modes = {
      ThemeMode.system: '跟随系统',
      ThemeMode.light: '浅色',
      ThemeMode.dark: '深色',
    };

    return _SettingsScreen(
      title: '页面与显示',
      sections: [
        _SettingsSection(
          title: '深浅模式',
          rows: [
            for (final mode in modes.entries)
              _ChoiceRow(
                label: mode.value,
                selected: mode.key == appearance.mode,
                onTap: () => controller.selectMode(mode.key),
              ),
          ],
        ),
        _SettingsSection(
          title: '主题色',
          rows: [
            for (final color in AppThemeColor.values)
              _ChoiceRow(
                label: color.label,
                selected: color == appearance.color,
                leading: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.seed,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 22),
                ),
                onTap: () => controller.selectColor(color),
              ),
          ],
        ),
      ],
    );
  }
}

class _SettingsScreen extends StatelessWidget {
  const _SettingsScreen({required this.title, required this.sections});

  final String title;
  final List<Widget> sections;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: Text(title),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.only(bottom: spaceLarge),
              children: sections,
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            spaceMedium,
            spaceLarge,
            spaceMedium,
            spaceSmall,
          ),
          child: Text(
            title,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Material(
          color: theme.colorScheme.surfaceContainerLow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: spaceMedium),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      leading: leading,
      trailing: selected ? const Icon(Icons.check) : null,
      selected: selected,
      onTap: onTap,
    );
  }
}
