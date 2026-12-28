import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:trusttunnel/widgets/parallax/parallax_tilt.dart';

/// Shared ticker and lifecycle pause controller for parallax backdrops.
///
/// Stops the ticker whenever animations are disabled ("reduce motion") or
/// the app lifecycle leaves [AppLifecycleState.resumed]. A `null` lifecycle
/// state (common on desktop startup before the first transition) is treated
/// as visible.
class ParallaxMotion {
  ParallaxMotion({required TickerProvider vsync}) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  final ValueNotifier<double> time = ValueNotifier<double>(0);
  Offset _tilt = Offset.zero;
  bool _still = false;

  Offset get tilt => _still ? Offset.zero : _tilt;
  bool get isStill => _still;
  bool get isTicking => _ticker.isActive;

  void attach() {
    ParallaxTilt.attach();
  }

  void updateStill(bool disableAnimations) {
    _still = disableAnimations;
    if (_still) {
      _tilt = Offset.zero;
    }
    syncTicker();
  }

  void syncTicker() {
    final hidden = WidgetsBinding.instance.lifecycleState == null
        ? false
        : WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    if (_still || hidden) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      unawaited(_ticker.start());
    }
  }

  void _tick(Duration elapsed) {
    // Ease towards the tilt so layers glide instead of jumping.
    _tilt = Offset.lerp(_tilt, ParallaxTilt.value.value, 0.08)!;
    time.value = elapsed.inMicroseconds / 1e6;
  }

  void dispose() {
    _ticker.dispose();
    time.dispose();
    ParallaxTilt.detach();
  }
}
