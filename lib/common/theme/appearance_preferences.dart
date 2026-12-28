import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «Минимализм» is the original look; «Уютный» adds the big connect button
/// with Marsik on the Servers screen and rounder shapes; «Y2K» is the same
/// home as «Уютный» in an early-2000s look (navy, electric blue, chrome,
/// shards), always dark; «Аэро» is that home again in the Frutiger Aero
/// look (sky, grass, glass, bubbles) that follows the time of day; «City pop»
/// is a Tokyo street of the 80s (a live scene, a cassette panel).
/// «Аэро 2» is a lake with Marsik in a glass bubble, «Приёмник» a valve radio,
/// «Купе» a carriage window whose train runs while the VPN is connected.
enum AppStyle { minimal, cozy, y2k, aero, cityPop, aero2, radio, train }

/// Optional photo backdrop for the «Уютный» style. Always defaults to [none].
enum CozyBackgroundKind { none, scene, custom }

/// Settings -> Appearance: the style and light/dark/system theme, stored in
/// SharedPreferences. [App] listens to both and rebuilds its `MaterialApp`,
/// so a change applies immediately (like AppLocalePreferences).
abstract final class AppearancePreferences {
  static const _styleKey = 'appearance_style';
  static const _themeModeKey = 'appearance_theme_mode';
  static const _cozyBgKindKey = 'appearance_cozy_bg_kind';
  static const _cozyBgSceneKey = 'appearance_cozy_bg_scene';
  static const _cozyBgCustomVersionKey = 'appearance_cozy_bg_custom_version';
  static const _trainCabinLightKey = 'appearance_train_cabin_light';

  static SharedPreferences? _preferences;

  /// «Уютный» unless the person picked «Минимализм» themselves.
  static final style = ValueNotifier<AppStyle>(AppStyle.cozy);
  static final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);
  static final cozyBackgroundKind = ValueNotifier<CozyBackgroundKind>(CozyBackgroundKind.none);
  static final cozyBackgroundScene = ValueNotifier<String>('');
  static final cozyBackgroundCustomVersion = ValueNotifier<int>(0);
  static final trainCabinLight = ValueNotifier<String>('allOn');

  /// Merged listenable for widgets that care whether a Cozy backdrop is active.
  static final Listenable cozyBackgroundListenable = Listenable.merge([
    style,
    cozyBackgroundKind,
    cozyBackgroundScene,
    cozyBackgroundCustomVersion,
  ]);

  /// True only in «Уютный» when either a bundled scene or a saved custom photo
  /// is active. When false, every style renders identically to the baseline.
  static bool get hasCozyBackground {
    if (style.value != AppStyle.cozy) return false;
    return switch (cozyBackgroundKind.value) {
      CozyBackgroundKind.none => false,
      CozyBackgroundKind.scene => cozyBackgroundScene.value.isNotEmpty,
      CozyBackgroundKind.custom => cozyBackgroundCustomVersion.value > 0,
    };
  }

  static void load(SharedPreferences preferences) {
    _preferences = preferences;
    final storedStyle = preferences.getString(_styleKey);
    style.value = AppStyle.values.firstWhere((value) => value.name == storedStyle, orElse: () => AppStyle.cozy);

    final storedMode = preferences.getString(_themeModeKey);
    themeMode.value = ThemeMode.values.firstWhere(
      (value) => value.name == storedMode,
      orElse: () => ThemeMode.system,
    );

    final storedBgKind = preferences.getString(_cozyBgKindKey);
    cozyBackgroundKind.value = CozyBackgroundKind.values.firstWhere(
      (value) => value.name == storedBgKind,
      orElse: () => CozyBackgroundKind.none,
    );
    cozyBackgroundScene.value = preferences.getString(_cozyBgSceneKey) ?? '';
    cozyBackgroundCustomVersion.value = preferences.getInt(_cozyBgCustomVersionKey) ?? 0;
    trainCabinLight.value = preferences.getString(_trainCabinLightKey) ?? 'allOn';
  }

  static Future<void> setTrainCabinLight(String value, {SharedPreferences? preferences}) async {
    trainCabinLight.value = value;
    final target = preferences ?? _preferences;
    if (target != null) {
      await target.setString(_trainCabinLightKey, value);
    }
  }

  static Future<void> setStyle(SharedPreferences preferences, AppStyle value) async {
    style.value = value;
    await preferences.setString(_styleKey, value.name);
  }

  static Future<void> setThemeMode(SharedPreferences preferences, ThemeMode value) async {
    themeMode.value = value;
    await preferences.setString(_themeModeKey, value.name);
  }

  static Future<void> setCozyBackgroundNone(SharedPreferences preferences) async {
    cozyBackgroundKind.value = CozyBackgroundKind.none;
    cozyBackgroundScene.value = '';
    await preferences.setString(_cozyBgKindKey, CozyBackgroundKind.none.name);
    await preferences.setString(_cozyBgSceneKey, '');
  }

  static Future<void> setCozyBackgroundScene(SharedPreferences preferences, String sceneId) async {
    cozyBackgroundKind.value = CozyBackgroundKind.scene;
    cozyBackgroundScene.value = sceneId;
    await preferences.setString(_cozyBgKindKey, CozyBackgroundKind.scene.name);
    await preferences.setString(_cozyBgSceneKey, sceneId);
  }

  static Future<void> setCozyBackgroundCustom(SharedPreferences preferences, int version) async {
    cozyBackgroundKind.value = CozyBackgroundKind.custom;
    cozyBackgroundScene.value = '';
    cozyBackgroundCustomVersion.value = version;
    await preferences.setString(_cozyBgKindKey, CozyBackgroundKind.custom.name);
    await preferences.setString(_cozyBgSceneKey, '');
    await preferences.setInt(_cozyBgCustomVersionKey, version);
  }
}
