import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Lightweight GPU-gradient lighting primitives for live scenes.
///
/// Every helper avoids `MaskFilter.blur` and `saveLayer`: soft edges come from
/// multi-stop radial/linear gradients so 60 fps scenes stay light on mobile CPU
/// and battery.
abstract final class SceneLight {
  /// Draws one feathered volumetric light shaft starting near [origin] along
  /// [angle] (radians, 0 = right, pi/2 = down).
  ///
  /// Rendered as a single stretched radial-gradient ellipse so both length and
  /// width fall off smoothly without blur passes.
  static void drawVolumetricShaft(
    Canvas canvas, {
    required Offset origin,
    required double angle,
    required double length,
    required double width,
    required Color color,
    required double opacity,
  }) {
    if (opacity <= 0.004 || length <= 0 || width <= 0) return;
    final a = opacity.clamp(0.0, 1.0);
    final halfLen = length * 0.5;
    final halfW = width * 0.5;
    final mid = origin + Offset(math.cos(angle) * halfLen, math.sin(angle) * halfLen);

    canvas
      ..save()
      ..translate(mid.dx, mid.dy)
      ..rotate(angle)
      ..scale(halfLen, halfW)
      ..drawCircle(
        Offset.zero,
        1.0,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            [
              color.withValues(alpha: a),
              color.withValues(alpha: a * 0.54),
              color.withValues(alpha: a * 0.16),
              color.withValues(alpha: 0),
            ],
            const [0.0, 0.36, 0.72, 1.0],
          ),
      )
      ..restore();
  }

  /// Draws a zero-blur two-layer directional shadow: a tight contact ambient
  /// occlusion oval at [center] plus a wider, softer cast shadow shifted along
  /// [offset].
  static void drawSoftDirectionalShadow(
    Canvas canvas, {
    required Offset center,
    required double width,
    required double height,
    required Offset offset,
    required Color color,
    required double opacity,
    double contactOpacity = 0,
    double castScale = 1.28,
  }) {
    if (opacity <= 0.004 && contactOpacity <= 0.004) return;

    if (opacity > 0.004) {
      final a = opacity.clamp(0.0, 1.0);
      final castCenter = center + offset;
      canvas
        ..save()
        ..translate(castCenter.dx, castCenter.dy)
        ..scale(width * 0.5 * castScale, height * 0.5 * castScale)
        ..drawCircle(
          Offset.zero,
          1.0,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1.0,
              [
                color.withValues(alpha: a),
                color.withValues(alpha: a * 0.55),
                color.withValues(alpha: a * 0.16),
                color.withValues(alpha: 0),
              ],
              const [0.0, 0.36, 0.72, 1.0],
            ),
        )
        ..restore();
    }

    if (contactOpacity > 0.004) {
      final a = contactOpacity.clamp(0.0, 1.0);
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..scale(width * 0.42, height * 0.38)
        ..drawCircle(
          Offset.zero,
          1.0,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1.0,
              [
                color.withValues(alpha: a),
                color.withValues(alpha: a * 0.48),
                color.withValues(alpha: 0),
              ],
              const [0.0, 0.52, 1.0],
            ),
        )
        ..restore();
    }
  }

  /// Draws a subtle diagonal glass reflection band inside [rect] that slides
  /// horizontally with [tiltX] (-1..1).
  static void drawGlassSpecular(
    Canvas canvas, {
    required Rect rect,
    required double tiltX,
    required double opacity,
    Color color = Colors.white,
    double radius = 0,
  }) {
    if (opacity <= 0.004) return;
    final a = opacity.clamp(0.0, 1.0);
    final shift = tiltX.clamp(-1.0, 1.0) * rect.width * 0.22;
    final from = Offset(rect.left + shift - rect.height * 0.25, rect.top);
    final to = Offset(rect.right + shift + rect.height * 0.25, rect.bottom);

    canvas.save();
    if (radius > 0) {
      canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    } else {
      canvas.clipRect(rect);
    }
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          from,
          to,
          [
            color.withValues(alpha: 0),
            color.withValues(alpha: 0),
            color.withValues(alpha: a * 0.55),
            color.withValues(alpha: a),
            color.withValues(alpha: a * 0.35),
            color.withValues(alpha: 0),
            color.withValues(alpha: 0),
          ],
          const [0.0, 0.28, 0.40, 0.46, 0.53, 0.62, 1.0],
        ),
    );
    canvas.restore();
  }
}
