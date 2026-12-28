import 'package:flutter/material.dart';

/// Colors of the «Y2K» style beyond the theme palette (ThemePalette.y2k).
abstract final class Y2kColors {
  static const ink = Color(0xFF02050D);
  static const navy = Color(0xFF071A3A);
  static const navyLight = Color(0xFF0B2A5C);
  static const electric = Color(0xFF2F8CFF);
  static const glow = Color(0xFF6FD3FF);
  static const ice = Color(0xFFCFE8FF);
  static const steel = Color(0xFF7FB6EA);
  static const dim = Color(0xFF4F7FB0);
  static const warn = Color(0xFFFF8A47);
}

/// Marks the «Y2K» theme (only its ThemeData carries it), so widgets can ask
/// [Y2kContext.isY2k] and rebuild when the style changes.
class Y2kStyle extends ThemeExtension<Y2kStyle> {
  const Y2kStyle();

  @override
  Y2kStyle copyWith() => this;

  @override
  Y2kStyle lerp(Y2kStyle? other, double t) => this;
}

extension Y2kContext on BuildContext {
  bool get isY2k => Theme.of(this).extension<Y2kStyle>() != null;
}
