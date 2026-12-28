import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Computes the pixel shift for a parallax layer at [depth] for a viewport
/// of [width] logical pixels, matching the Aero landscape formula
/// (`s = width / 390`, vertical shift is 0.6x horizontal).
Offset parallaxOffset(Offset tilt, double depth, double width) {
  final s = width / 390;

  return Offset(tilt.dx * depth * s, tilt.dy * depth * 0.6 * s);
}

/// Computes a cover-scaled destination [Rect] for [imageSize] inside
/// [canvasSize] anchored around [focus] (`Alignment(-1..1, -1..1)`), enlarged
/// enough so shifting the image by up to `±maxShift` never exposes any edge
/// of the canvas.
Rect coverRectForFocus({
  required Size canvasSize,
  required Size imageSize,
  required Alignment focus,
  Offset maxShift = Offset.zero,
}) {
  if (canvasSize.isEmpty || imageSize.isEmpty) {
    return Offset.zero & canvasSize;
  }
  final needW = canvasSize.width + 2 * maxShift.dx.abs();
  final needH = canvasSize.height + 2 * maxShift.dy.abs();
  final scale = math.max(needW / imageSize.width, needH / imageSize.height);
  final drawW = imageSize.width * scale;
  final drawH = imageSize.height * scale;

  // Map focus (-1..1) to normalized (0..1) and center the target point in the canvas,
  // then clamp so the drawn rectangle always covers [-maxShift, canvas + maxShift].
  final fx = (focus.x + 1) / 2;
  final fy = (focus.y + 1) / 2;
  final rawMinLeft = canvasSize.width + maxShift.dx.abs() - drawW;
  final maxLeft = -maxShift.dx.abs();
  final minLeft = math.min(rawMinLeft, maxLeft);
  final rawMinTop = canvasSize.height + maxShift.dy.abs() - drawH;
  final maxTop = -maxShift.dy.abs();
  final minTop = math.min(rawMinTop, maxTop);

  final idealLeft = canvasSize.width / 2 - drawW * fx;
  final idealTop = canvasSize.height / 2 - drawH * fy;

  final left = idealLeft.clamp(minLeft, maxLeft);
  final top = idealTop.clamp(minTop, maxTop);

  return Rect.fromLTWH(left, top, drawW, drawH);
}
