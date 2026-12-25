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

  Future<void> _openCustomColorSheet(
    BuildContext context,
    AppearanceController controller,
    Color initialColor,
  ) async {
    final picked = await showModalBottomSheet<Color>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CustomColorPickerSheet(initialColor: initialColor),
    );
    if (picked != null) {
      await controller.selectCustomColor(picked);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);
    final controller = ref.read(appearanceProvider.notifier);
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final colors = theme.colorScheme;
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
                label: color.labelForBrightness(brightness),
                subtitle:
                    color == AppThemeColor.custom &&
                        appearance.color == AppThemeColor.custom
                    ? formatHexColor(appearance.customColor)
                    : null,
                selected: color == appearance.color,
                leading: _ThemeColorSwatch(
                  color: color,
                  brightness: brightness,
                  customColor: appearance.customColor,
                  borderColor: colors.outlineVariant,
                ),
                onTap: () {
                  if (color == AppThemeColor.custom) {
                    _openCustomColorSheet(
                      context,
                      controller,
                      appearance.customColor,
                    );
                  } else {
                    controller.selectColor(color);
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _ThemeColorSwatch extends StatelessWidget {
  const _ThemeColorSwatch({
    required this.color,
    required this.brightness,
    required this.customColor,
    required this.borderColor,
  });

  final AppThemeColor color;
  final Brightness brightness;
  final Color customColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    if (color == AppThemeColor.monochrome) {
      final fill = brightness == Brightness.dark ? Colors.black : Colors.white;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: 1.5),
        ),
        child: const SizedBox.square(dimension: 22),
      );
    }
    if (color == AppThemeColor.custom) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: customColor,
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: 1),
        ),
        child: SizedBox.square(
          dimension: 22,
          child: Icon(
            Icons.palette_outlined,
            size: 13,
            color: customColor.computeLuminance() > 0.5
                ? Colors.black87
                : Colors.white,
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: color.seed, shape: BoxShape.circle),
      child: const SizedBox.square(dimension: 22),
    );
  }
}

class _CustomColorPickerSheet extends StatefulWidget {
  const _CustomColorPickerSheet({required this.initialColor});

  final Color initialColor;

  @override
  State<_CustomColorPickerSheet> createState() =>
      _CustomColorPickerSheetState();
}

class _CustomColorPickerSheetState extends State<_CustomColorPickerSheet> {
  static const _presets = <Color>[
    Color(0xFFE53935),
    Color(0xFFD81B60),
    Color(0xFF8E24AA),
    Color(0xFF5E35B1),
    Color(0xFF3949AB),
    Color(0xFF1E88E5),
    Color(0xFF00ACC1),
    Color(0xFF00897B),
    Color(0xFF43A047),
    Color(0xFFF4511E),
    Color(0xFF6D4C41),
    Color(0xFF546E7A),
  ];

  late HSLColor _hsl;
  late final TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _hsl = HSLColor.fromColor(widget.initialColor);
    _hexController = TextEditingController(
      text: formatHexColor(widget.initialColor),
    );
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  Color get _currentColor => _hsl.toColor();

  void _updateHsl(HSLColor next) {
    setState(() {
      _hsl = next;
      _hexController.text = formatHexColor(next.toColor());
    });
  }

  void _onHexChanged(String raw) {
    final parsed = tryParseHexColor(raw);
    if (parsed != null) {
      setState(() => _hsl = HSLColor.fromColor(parsed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final preview = _currentColor;
    final onPreview = preview.computeLuminance() > 0.5
        ? Colors.black87
        : Colors.white;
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
                '自定义主题色',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: preview,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.color_lens_outlined, color: onPreview),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: TextField(
                      controller: _hexController,
                      onChanged: _onHexChanged,
                      decoration: const InputDecoration(
                        labelText: '颜色代码',
                        hintText: '#2463A9',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final preset in _presets)
                    GestureDetector(
                      onTap: () => _updateHsl(HSLColor.fromColor(preset)),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: preset,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                formatHexColor(preset) ==
                                    formatHexColor(preview)
                                ? colors.onSurface
                                : colors.outlineVariant,
                            width:
                                formatHexColor(preset) ==
                                    formatHexColor(preview)
                                ? 2.5
                                : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _ColorSliderRow(
                label: '色相',
                value: _hsl.hue,
                min: 0,
                max: 360,
                activeColor: preview,
                onChanged: (v) => _updateHsl(_hsl.withHue(v)),
              ),
              _ColorSliderRow(
                label: '饱和度',
                value: _hsl.saturation,
                min: 0,
                max: 1,
                activeColor: preview,
                onChanged: (v) => _updateHsl(_hsl.withSaturation(v)),
              ),
              _ColorSliderRow(
                label: '明度',
                value: _hsl.lightness,
                min: 0.15,
                max: 0.85,
                activeColor: preview,
                onChanged: (v) => _updateHsl(_hsl.withLightness(v)),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 46,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(preview),
                  child: const Text('应用主题色'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorSliderRow extends StatelessWidget {
  const _ColorSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            activeColor: activeColor,
            onChanged: onChanged,
          ),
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
    this.subtitle,
    this.leading,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      leading: leading,
      trailing: selected ? const Icon(Icons.check) : null,
      selected: selected,
      onTap: onTap,
    );
  }
}
