import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';

/// The names are what the phone stores: a renamed value would silently send
/// people back to «Уютный».
void main() {
  for (final name in ['train', 'aero2', 'radio']) {
    test('style $name is picked, saved and read back', () async {
      SharedPreferences.setMockInitialValues({'appearance_style': name});
      final preferences = await SharedPreferences.getInstance();
      AppearancePreferences.load(preferences);
      final style = AppearancePreferences.style.value;
      expect(style.name, name);

      await AppearancePreferences.setStyle(preferences, AppStyle.minimal);
      await AppearancePreferences.setStyle(preferences, style);
      expect(preferences.getString('appearance_style'), name);
    });
  }

  test('the old Aero stays and an unknown name falls back to the default', () async {
    SharedPreferences.setMockInitialValues({'appearance_style': 'aero'});
    AppearancePreferences.load(await SharedPreferences.getInstance());
    expect(AppearancePreferences.style.value, AppStyle.aero);

    SharedPreferences.setMockInitialValues({'appearance_style': 'gone'});
    AppearancePreferences.load(await SharedPreferences.getInstance());
    expect(AppearancePreferences.style.value, AppStyle.cozy);
  });
}
