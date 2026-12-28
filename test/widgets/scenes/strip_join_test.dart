import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart' show AeroPhase;
import 'package:trusttunnel/widgets/scenes/strip_math.dart';
import 'package:trusttunnel/widgets/train/train_scene.dart';

/// Mean colour difference of two pixel columns, alpha-weighted, 0..255.
double _columns(List<int> px, int width, int height, int a, int b) {
  var sum = 0.0;
  for (var y = 0; y < height; y++) {
    final i = (y * width + a) * 4, j = (y * width + b) * 4;
    for (var c = 0; c < 4; c++) {
      sum += (px[i + c] - px[j + c]).abs();
    }
  }

  return sum / (height * 4);
}

/// The jump over the join against the picture's own neighbouring columns.
/// [part] below 1 cuts the picture short, as if it did not loop.
Future<(double, double)> _join(String path, {double part = 1}) async {
  final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
  final image = (await codec.getNextFrame()).image;
  final px = (await image.toByteData())!.buffer.asUint8List();
  final w = image.width, h = image.height;
  final inside = [for (var x = 0; x < w - 1; x++) _columns(px, w, h, x, x + 1)]..sort();
  final join = _columns(px, w, h, (w * part).floor() - 1, 0);
  image.dispose();

  return (join, inside[(inside.length * 0.99).floor()]);
}

void main() {
  final strips = [
    for (final phase in AeroPhase.values) ...[
      for (final layer in trainLayers) layer.asset(phase),
      'assets/scenes/aero2/cloud_${phase.name}.webp',
    ],
    'assets/scenes/train/tunnel.webp',
    'assets/scenes/aero2/overcast_day.webp',
    'assets/scenes/aero2/overcast_night.webp',
  ];

  testWidgets('every looping picture joins itself: no column jump at the edge', (tester) async {
    await tester.runAsync(() async {
      for (final path in strips) {
        final (join, usual) = await _join(path);
        expect(join, lessThanOrEqualTo(math.max(usual * 1.5, 1.5)), reason: '$path: join $join, inside $usual');
      }
    });
  });

  testWidgets('the check itself sees a seam: the same strips cut to 60 %', (tester) async {
    await tester.runAsync(() async {
      for (final name in ['mnt', 'hill', 'fir1']) {
        final (join, usual) = await _join('assets/scenes/train/${name}_day.webp', part: 0.6);
        expect(join, greaterThan(math.max(usual * 1.5, 1.5)), reason: name);
      }
    });
  });

  test('the strip never leaps while it wraps, and always covers the view', () {
    for (final layer in trainLayers) {
      var before = stripOffset(0, layer.factor, layer.width);
      for (var travel = 5.0; travel < layer.width / layer.factor * 2.2; travel += 5) {
        final now = stripOffset(travel, layer.factor, layer.width);
        final step = (now - before) % layer.width;
        expect(step, closeTo(5 * layer.factor, 1e-6));
        before = now;
        final places = stripPlaces(offset: now, strip: layer.width, view: 320).toList();
        expect(places.first, lessThanOrEqualTo(0));
        expect(places.last + layer.width, greaterThanOrEqualTo(320));
      }
    }
  });
}
