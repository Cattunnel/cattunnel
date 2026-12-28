import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/scenes/strip_math.dart';
import 'package:trusttunnel/widgets/train/train_track.dart';

void _run(TrainTrack track, double seconds, {double step = 1 / 60}) {
  for (var t = 0.0; t < seconds; t += step) {
    track.tick(step);
  }
}

void main() {
  test('the landscape runs only while connected', () {
    final track = TrainTrack(TrainPlace.of(VpnState.disconnected));
    _run(track, 5);
    expect(track.speed, 0);
    expect(track.landTravel, 0);

    track.go(TrainPlace.of(VpnState.connecting));
    _run(track, 6);
    expect(track.center, TrainPlace.tunnel);

    track.go(TrainPlace.of(VpnState.connected));
    _run(track, 8);
    expect(track.center, TrainPlace.land);
    expect(track.speed, closeTo(TrainTrack.cruise, 2));
    final before = track.landTravel;
    _run(track, 1);
    expect(track.landTravel - before, closeTo(TrainTrack.cruise, 4));

    track.go(TrainPlace.of(VpnState.disconnected));
    _run(track, 15);
    expect(track.center, TrainPlace.station);
    expect(track.speed, 0);
    final stopped = track.landTravel;
    _run(track, 5);
    expect(track.landTravel, stopped);
  });

  test('it keeps going for days without losing smoothness', () {
    final track = TrainTrack(TrainPlace.land, travelled: TrainTrack.cruise * 86400 * 30);
    var last = stripOffset(track.landTravel, 0.28, 1400);
    for (var i = 0; i < 1200; i++) {
      track.tick(1 / 60);
      final now = stripOffset(track.landTravel, 0.28, 1400);
      final moved = (now - last + 1400) % 1400;
      expect(moved, closeTo(TrainTrack.cruise * 0.28 / 60, 0.01));
      last = now;
    }
  });

  test('speed never jumps: start through the tunnel, stop at the platform and at the signal', () {
    final track = TrainTrack(TrainPlace.station);
    var last = track.speed;
    void drive(TrainPlace to, double seconds) {
      track.go(to);
      for (var t = 0.0; t < seconds; t += 1 / 60) {
        track.tick(1 / 60);
        expect((track.speed - last).abs(), lessThan(16), reason: 'jerk on the way to $to');
        last = track.speed;
      }
    }

    drive(TrainPlace.tunnel, 4);
    drive(TrainPlace.land, 5);
    drive(TrainPlace.signal, 10);
    expect(track.center, TrainPlace.signal);
    expect(track.speed, 0);
    drive(TrainPlace.land, 5);
    drive(TrainPlace.station, 10);
    expect(track.center, TrainPlace.station);
  });

  test('a change of mind in the middle of braking still ends where asked', () {
    final track = TrainTrack(TrainPlace.land);
    track.go(TrainPlace.station);
    _run(track, 1.2);
    track.go(TrainPlace.tunnel);
    _run(track, 0.4);
    track.go(TrainPlace.land);
    _run(track, 6);
    expect(track.center, TrainPlace.land);
    track.go(TrainPlace.station);
    track.go(TrainPlace.tunnel);
    track.go(TrainPlace.station);
    _run(track, 14);
    expect(track.center, TrainPlace.station);
    expect(track.speed, 0);
  });

  test('segments always cover the whole window', () {
    final track = TrainTrack(TrainPlace.station);
    for (final place in [
      TrainPlace.tunnel,
      TrainPlace.land,
      TrainPlace.signal,
      TrainPlace.tunnel,
      TrainPlace.station,
      TrainPlace.land,
    ]) {
      track.go(place);
      for (var i = 0; i < 150; i++) {
        track.tick(1 / 60);
        expect(track.segments.first.left, lessThanOrEqualTo(0));
        expect(track.segments.last.right, greaterThanOrEqualTo(TrainTrack.window));
        for (var s = 1; s < track.segments.length; s++) {
          expect(track.segments[s].left, closeTo(track.segments[s - 1].right, 1e-6));
        }
      }
    }
  });

  test('with reduced motion the place changes at once and stands', () {
    final track = TrainTrack(TrainPlace.station)..jump(TrainPlace.land);
    expect(track.center, TrainPlace.land);
    expect(track.speed, 0);
    expect(track.segments, hasLength(1));
  });

  test('a strip offset wraps without a gap', () {
    // Both copies meet edge to edge at any travel, so there is no seam to see.
    for (final travel in [0.0, 1399.99, 1400.0, 123456.7]) {
      final places = stripPlaces(offset: stripOffset(travel, 1, 1400), strip: 1400, view: 320).toList();
      expect(places.first, lessThanOrEqualTo(0));
      expect(places.last + 1400, greaterThanOrEqualTo(320));
      for (var i = 1; i < places.length; i++) {
        expect(places[i] - places[i - 1], 1400);
      }
    }
  });
}
