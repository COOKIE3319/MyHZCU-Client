import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeColor {
  purple('紫色', Color(0xFF6654A8)),
  blue('蓝色', Color(0xFF2463A9)),
  teal('青色', Color(0xFF007C79)),
  green('绿色', Color(0xFF438050)),
  orange('橙色', Color(0xFFAE5500));

  const AppThemeColor(this.label, this.seed);

  final String label;
  final Color seed;
}

const double spaceSmall = 8;
const double spaceMedium = 16;
const double spaceLarge = 24;
const double spaceExtraLarge = 32;

ThemeData buildTheme(Brightness brightness, AppThemeColor color) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: color.seed,
      brightness: brightness,
    ),
    cardTheme: const CardThemeData(margin: EdgeInsets.zero),
  );
}

const _modeKey = 'appearance.mode';
const _colorKey = 'appearance.color';
const appearancePreferenceKeys = {_modeKey, _colorKey};

final appearancePreferencesProvider = Provider<SharedPreferencesWithCache?>(
  (ref) => null,
);

final appearanceProvider = NotifierProvider<AppearanceController, Appearance>(
  AppearanceController.new,
);

class Appearance {
  const Appearance({required this.mode, required this.color});

  final ThemeMode mode;
  final AppThemeColor color;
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
    );
  }

  Future<void> selectMode(ThemeMode mode) async {
    state = Appearance(mode: mode, color: state.color);
    await _save(_modeKey, mode.name);
  }

  Future<void> selectColor(AppThemeColor color) async {
    state = Appearance(mode: state.mode, color: color);
    await _save(_colorKey, color.name);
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
