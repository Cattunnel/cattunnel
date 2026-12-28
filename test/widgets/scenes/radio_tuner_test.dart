import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/widgets/radio/radio_scene.dart';

void _run(RadioTuner tuner, double seconds, void Function() each) {
  for (var t = 0.0; t < seconds; t += 1 / 60) {
    tuner.tick(1 / 60);
    each();
  }
}

void main() {
  test('connecting: the needle walks the whole dial, without a leap', () {
    final tuner = RadioTuner(RadioMode.silent, 214)..go(RadioMode.seeking, 214);
    var last = tuner.drawnNeedle, low = last, high = last, step = 0.0;
    _run(tuner, 12, () {
      step = math.max(step, (tuner.drawnNeedle - last).abs());
      last = tuner.drawnNeedle;
      low = math.min(low, last);
      high = math.max(high, last);
    });
    expect(low, lessThan(RadioTuner.left + 12));
    expect(high, greaterThan(RadioTuner.right - 12));
    expect(step, lessThan(6));
  });

  test('connected: the needle stands at the server, trembles, the eye closes', () {
    final tuner = RadioTuner(RadioMode.seeking, 214)..go(RadioMode.playing, 214);
    _run(tuner, 5, () {});
    final seen = <double>[];
    _run(tuner, 5, () => seen.add(tuner.drawnNeedle));
    expect(seen.reduce(math.min), greaterThan(214 - 5 - 2));
    expect(seen.reduce(math.max), lessThan(214 - 5 + 2));
    expect(seen.toSet().length, greaterThan(10));
    expect(tuner.wedge, closeTo(0.085, 0.01));
    expect(tuner.lamps, closeTo(1, 0.01));
  });

  test('another server moves the needle to its name', () {
    final tuner = RadioTuner(RadioMode.playing, 50)..go(RadioMode.playing, radioPlace(3).$1);
    _run(tuner, 5, () {});
    expect(tuner.needle, closeTo(radioPlace(3).$1 - 5, 0.5));
  });

  test('off: lamps out, needle at the end, no tremble', () {
    final tuner = RadioTuner(RadioMode.playing, 214)..go(RadioMode.silent, 214);
    _run(tuner, 6, () {});
    expect(tuner.lamps, lessThan(0.01));
    expect(tuner.drawnNeedle, closeTo(RadioTuner.left, 0.5));
  });
}
