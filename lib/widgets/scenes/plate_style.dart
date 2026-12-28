import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trusttunnel/common/assets/font_families.dart';

/// The three styles whose home is one baked, moving picture.
enum PlateLook { aero2, radio, train }

/// Marks a theme as one of them (`context.plateLook`).
class PlateStyle extends ThemeExtension<PlateStyle> {
  final PlateLook look;
  final bool night;

  const PlateStyle({required this.look, required this.night});

  @override
  PlateStyle copyWith({PlateLook? look, bool? night}) =>
      PlateStyle(look: look ?? this.look, night: night ?? this.night);

  @override
  PlateStyle lerp(ThemeExtension<PlateStyle>? other, double t) => other is PlateStyle && t >= 0.5 ? other : this;
}

extension PlateContext on BuildContext {
  /// Null in every other style.
  PlateLook? get plateLook => Theme.of(this).extension<PlateStyle>()?.look;

  bool get isPlate => plateLook != null;

  bool get isPlateNight => Theme.of(this).extension<PlateStyle>()?.night ?? false;
}

/// Colours and type of one style that its own widgets draw with. Everything
/// else takes them from the theme palette.
class PlateColors {
  /// Text on the plates and keys, which are light in both themes.
  final Color ink, inkMuted;

  /// Text on the dark board or dial, and the soft light round it.
  final Color lit, litMuted, glow;

  /// The brand name over the scene.
  final Color brand;
  final String display, text;
  final double titleSize;

  /// The word on the main button: on the coloured key and on the pale one.
  final Color onGo, onStop;

  const PlateColors({
    required this.ink,
    required this.inkMuted,
    required this.lit,
    required this.litMuted,
    required this.glow,
    required this.brand,
    required this.display,
    required this.text,
    required this.titleSize,
    required this.onGo,
    required this.onStop,
  });

  static PlateColors of(BuildContext context) => switch ((context.plateLook, context.isPlateNight)) {
    (PlateLook.train, final night) => PlateColors(
      ink: const Color(0xFF12222C),
      inkMuted: const Color(0xFF33424B),
      lit: const Color(0xFFFFC05A),
      litMuted: const Color(0xFFF3D09A),
      glow: const Color(0x8CFF9A28),
      brand: night ? const Color(0xFF17120A) : const Color(0xFF12222C),
      display: FontFamilies.sofiaCondensed,
      text: FontFamilies.golos,
      titleSize: 25,
      onGo: Colors.white,
      onStop: const Color(0xFF12222C),
    ),
    (PlateLook.radio, final night) => PlateColors(
      ink: const Color(0xFF24130B),
      inkMuted: const Color(0xFF463021),
      lit: const Color(0xFFFFCB7A),
      litMuted: const Color(0xFFF0D6A8),
      glow: const Color(0x80FF9030),
      brand: night ? const Color(0xFFF0E2C4) : const Color(0xFF14261F),
      display: FontFamilies.oranienbaum,
      text: FontFamilies.golos,
      titleSize: 31,
      onGo: Colors.white,
      onStop: const Color(0xFF24130B),
    ),
    (_, final night) => PlateColors(
      ink: night ? const Color(0xFFE9F4FF) : const Color(0xFF0B2A4A),
      inkMuted: night ? const Color(0xFFC3D6EA) : const Color(0xFF2B4763),
      lit: night ? const Color(0xFFE9F4FF) : const Color(0xFF0B2A4A),
      litMuted: night ? const Color(0xFFC3D6EA) : const Color(0xFF2B4763),
      glow: Colors.transparent,
      brand: night ? const Color(0xFFE9F4FF) : const Color(0xFF0B2A4A),
      display: FontFamilies.nunito,
      text: FontFamilies.nunito,
      titleSize: 29,
      onGo: const Color(0xFF0B2A1A),
      onStop: const Color(0xFF0B2A4A),
    ),
  };
}

/// The look on top of the plain theme built from the matching ThemePalette.
/// The pages keep every control of the app; the style changes the wall they
/// stand on, the type, the corners and the colours.
abstract final class PlateTheme {
  static ThemeData apply(ThemeData base, {required PlateLook look, required bool night}) {
    final corner = switch (look) {
      PlateLook.train => 14.0,
      PlateLook.radio => 10.0,
      PlateLook.aero2 => 24.0,
    };
    final displayFont = switch (look) {
      PlateLook.train => FontFamilies.sofiaCondensed,
      PlateLook.radio => FontFamilies.oranienbaum,
      PlateLook.aero2 => FontFamilies.nunito,
    };
    final display = TextStyle(
      fontFamily: displayFont,
      fontWeight: switch (look) {
        PlateLook.train => FontWeight.w700,
        PlateLook.radio => FontWeight.w400,
        PlateLook.aero2 => FontWeight.w900,
      },
    );
    final colors = base.colorScheme;
    final surface = switch ((look, night)) {
      (PlateLook.train, false) => const Color(0xFFF1EADA),
      (PlateLook.train, true) => const Color(0xFF1C2A33),
      (PlateLook.radio, false) => const Color(0xFFF6EFDC),
      (PlateLook.radio, true) => const Color(0xFF2A1B13),
      (PlateLook.aero2, false) => const Color(0xFFF4FAFF),
      (PlateLook.aero2, true) => const Color(0xFF0D2140),
    };
    final edge = BorderSide(
      color: switch ((look, night)) {
        (PlateLook.radio, _) => const Color(0xFFB98A33),
        (PlateLook.train, false) => const Color(0xFF8D9396),
        (PlateLook.train, true) => const Color(0xFF59666D),
        (PlateLook.aero2, false) => const Color(0xFFFFFFFF),
        (PlateLook.aero2, true) => const Color(0x668CC8FF),
      },
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(corner), side: edge);
    ButtonStyle? round(ButtonStyle? style) => style?.copyWith(
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(corner))),
    );

    return base.copyWith(
      extensions: [
        ...base.extensions.values,
        PlateStyle(look: look, night: night),
      ],
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: surface,
      textTheme: base.textTheme.copyWith(
        headlineLarge: base.textTheme.headlineLarge?.merge(display),
        headlineMedium: base.textTheme.headlineMedium?.merge(display),
        headlineSmall: base.textTheme.headlineSmall?.merge(display),
        titleLarge: base.textTheme.titleLarge?.merge(display),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: (base.appBarTheme.titleTextStyle ?? base.textTheme.titleLarge)?.merge(display),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: night ? Brightness.light : Brightness.dark,
          statusBarBrightness: night ? Brightness.dark : Brightness.light,
          systemStatusBarContrastEnforced: false,
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        titleTextStyle: base.textTheme.titleLarge?.merge(display),
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(corner)),
          side: edge,
        ),
      ),
      cardTheme: base.cardTheme.copyWith(
        color: Color.alphaBlend(colors.primary.withValues(alpha: 0.05), surface),
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(color: surface, shape: shape),
      snackBarTheme: base.snackBarTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(corner)),
        behavior: SnackBarBehavior.floating,
        contentTextStyle: base.snackBarTheme.contentTextStyle?.copyWith(color: Colors.white),
        closeIconColor: Colors.white,
      ),
      filledButtonTheme: FilledButtonThemeData(style: round(base.filledButtonTheme.style)),
      elevatedButtonTheme: ElevatedButtonThemeData(style: round(base.elevatedButtonTheme.style)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: round(base.outlinedButtonTheme.style)),
      textButtonTheme: TextButtonThemeData(style: round(base.textButtonTheme.style)),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(shape: shape),
      navigationRailTheme: base.navigationRailTheme.copyWith(
        backgroundColor: Colors.transparent,
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(corner)),
      ),
    );
  }
}
