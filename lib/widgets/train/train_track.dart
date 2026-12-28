import 'dart:math' as math;

import 'package:trusttunnel/data/model/vpn_state.dart';

/// What the train stands at or passes.
enum TrainPlace {
  station,
  tunnel,
  land,
  signal;

  /// The train stops at a platform and at a red signal, and runs elsewhere.
  bool get stops => this == station || this == signal;

  static TrainPlace of(VpnState state) => switch (state) {
    VpnState.disconnected => station,
    VpnState.connecting => tunnel,
    VpnState.connected => land,
    VpnState.waitingForRecovery || VpnState.recovering || VpnState.waitingForNetwork => signal,
  };
}

class TrainSegment {
  final TrainPlace place;
  double left;
  double right;

  TrainSegment(this.place, this.left, this.right);
}

/// The world outside the carriage window as one line that slides to the left.
/// Units are the scene's own: the window is [window] wide. A new place is
/// always joined on beyond the right edge, so nothing pops in, and a new
/// target can come at any moment.
class TrainTrack {
  static const window = 320.0;
  static const panel = 760.0;
  static const cruise = 400.0;
  static const _rest = (window - panel) / 2;
  static const _gap = 40.0;
  static const _brake = 5.9;

  TrainTrack(TrainPlace place, {double travelled = 0}) : landTravel = travelled {
    jump(place);
    if (!place.stops) speed = cruise;
  }

  final List<TrainSegment> segments = [];
  double speed = 0;
  double landTravel;
  double tunnelTravel = 0;

  TrainPlace get target => segments.last.place;

  TrainPlace get center => segments.lastWhere((s) => s.left <= window / 2, orElse: () => segments.first).place;

  bool get isMoving => speed > 0;

  /// Straight to [place], standing: the first frame and reduced motion.
  void jump(TrainPlace place) {
    segments
      ..clear()
      ..add(
        place.stops
            ? TrainSegment(place, _rest, _rest + panel)
            : TrainSegment(place, -window, double.infinity),
      );
    speed = 0;
  }

  void go(TrainPlace place) {
    if (place == target) return;
    while (segments.length > 1 && segments.last.left >= window) {
      segments.removeLast();
    }
    final last = segments.last;
    if (last.place == place && (!place.stops || last.right > window + _gap)) {
      if (!place.stops) last.right = double.infinity;

      return;
    }
    if (last.place.stops) {
      last.right = last.left + panel;
    } else {
      last.right = window + _gap;
    }
    segments.add(
      TrainSegment(place, last.right, place.stops ? last.right + panel : double.infinity),
    );
  }

  void tick(double dt) {
    speed = _nextSpeed(dt);
    if (speed == 0) return;
    final way = speed * dt;
    for (final s in segments) {
      s
        ..left -= way
        ..right -= way;
    }
    while (segments.length > 1 && segments[1].left <= -_gap) {
      segments.removeAt(0);
    }
    if (segments.any((s) => s.place == TrainPlace.land)) landTravel += way;
    if (segments.any((s) => s.place == TrainPlace.tunnel)) tunnelTravel += way;
  }

  double _nextSpeed(double dt) {
    final faster = speed + (cruise - speed) * (1 - math.exp(-dt / 0.9));
    if (!target.stops) return faster;
    final way = segments.last.left - _rest;
    if (way <= 0.5) {
      // Already past the middle of the platform: ease down where it is.
      final slower = speed * math.exp(-dt / 0.35);

      return slower < 2 ? 0 : slower;
    }

    return math.min(faster, _brake * math.pow(way, 2 / 3) + 1);
  }
}
