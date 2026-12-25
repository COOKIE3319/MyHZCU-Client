import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeColor {
  purple('紫色', Color(0xFF6654A8)),
  blue('蓝色', Color(0xFF2463A9)),
  teal('青色', Color(0xFF007C79)),
  green('绿色', Color(0xFF438050)),
  orange('橙色', Color(0xFFAE5500)),
  monochrome('白色', Color(0xFFFFFFFF)),
  custom('自定义', Color(0xFF2463A9));

  const AppThemeColor(this.label, this.seed);

  final String label;
  final Color seed;

  String labelForBrightness(Brightness brightness) {
    if (this == AppThemeColor.monochrome) {
      return brightness == Brightness.dark ? '黑色' : '白色';
    }
    return label;
  }
}

const Color defaultCustomThemeColor = Color(0xFF2463A9);

const double spaceSmall = 8;
const double spaceMedium = 16;
const double spaceLarge = 24;
const double spaceExtraLarge = 32;

ThemeData buildTheme(
  Brightness brightness,
  AppThemeColor color, {
  Color customColor = defaultCustomThemeColor,
}) {
  final ColorScheme scheme;
  if (color == AppThemeColor.monochrome) {
    scheme = ColorScheme.fromSeed(
      seedColor: brightness == Brightness.dark ? Colors.black : Colors.white,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    );
  } else {
    final seed = color == AppThemeColor.custom ? customColor : color.seed;
    scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  }
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    cardTheme: const CardThemeData(margin: EdgeInsets.zero),
  );
}

String formatHexColor(Color color) {
  final rgb = color.toARGB32() & 0x00FFFFFF;
  return '#${rgb.toRadixString(16).toUpperCase().padLeft(6, '0')}';
}

Color? tryParseHexColor(String? raw) {
  if (raw == null) {
    return null;
  }
  final cleaned = raw.trim().replaceFirst('#', '');
  if (cleaned.length != 6) {
    return null;
  }
  final rgb = int.tryParse(cleaned, radix: 16);
  if (rgb == null) {
    return null;
  }
  return Color(0xFF000000 | rgb);
}

const _modeKey = 'appearance.mode';
const _colorKey = 'appearance.color';
const _customColorKey = 'appearance.custom_color';
const appearancePreferenceKeys = {_modeKey, _colorKey, _customColorKey};

final appearancePreferencesProvider = Provider<SharedPreferencesWithCache?>(
  (ref) => null,
);

final appearanceProvider = NotifierProvider<AppearanceController, Appearance>(
  AppearanceController.new,
);

class Appearance {
  const Appearance({
    required this.mode,
    required this.color,
    this.customColor = defaultCustomThemeColor,
  });

  final ThemeMode mode;
  final AppThemeColor color;
  final Color customColor;
}

class AppearanceController extends Notifier<Appearance> {
  @override
  Appearance build() {
    final preferences = ref.watch(appearancePreferencesProvider);
    return Appearance(
      mode:
          ThemeMode.values.asNameMap()[preferences?.getString(_modeKey)] ??
          ThemeMode.system,
      color:
          AppThemeColor.values.asNameMap()[preferences?.getString(_colorKey)] ??
          AppThemeColor.purple,
      customColor:
          tryParseHexColor(preferences?.getString(_customColorKey)) ??
          defaultCustomThemeColor,
    );
  }

  Future<void> selectMode(ThemeMode mode) async {
    state = Appearance(
      mode: mode,
      color: state.color,
      customColor: state.customColor,
    );
    await _save(_modeKey, mode.name);
  }

  Future<void> selectColor(AppThemeColor color) async {
    state = Appearance(
      mode: state.mode,
      color: color,
      customColor: state.customColor,
    );
    await _save(_colorKey, color.name);
  }

  Future<void> selectCustomColor(Color customColor) async {
    final opaque = Color(0xFF000000 | (customColor.toARGB32() & 0x00FFFFFF));
    state = Appearance(
      mode: state.mode,
      color: AppThemeColor.custom,
      customColor: opaque,
    );
    await _save(_colorKey, AppThemeColor.custom.name);
    await _save(_customColorKey, formatHexColor(opaque));
  }

  Future<void> _save(String key, String value) async {
    try {
      await ref.read(appearancePreferencesProvider)?.setString(key, value);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    }
  }
}
