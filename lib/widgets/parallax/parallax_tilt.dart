import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Phone tilt for parallax, from the accelerometer, -1..1 on both axes.
/// It drifts back to the middle when the phone is held still, so only
/// movement shows. Only on Android/iOS; one sensor stream for all backdrops.
abstract final class ParallaxTilt {
  static final value = ValueNotifier<Offset>(Offset.zero);
  static StreamSubscription<AccelerometerEvent>? _sub;
  static int _users = 0;
  static Offset? _base;
  static WidgetsBindingObserver? _lifecycle;
  static bool _paused = false;

  static Stream<AccelerometerEvent> Function()? _streamFactory;
  static bool? _supportedOverride;

  static bool get _supported => _supportedOverride ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  @visibleForTesting
  static bool get isListening => _sub != null;

  @visibleForTesting
  static void debugConfigure({Stream<AccelerometerEvent> Function()? streamFactory, bool? supported}) {
    _streamFactory = streamFactory;
    _supportedOverride = supported;
  }

  @visibleForTesting
  static void debugReset() {
    unawaited(_sub?.cancel());
    _sub = null;
    if (_lifecycle != null) {
      WidgetsBinding.instance.removeObserver(_lifecycle!);
      _lifecycle = null;
    }
    _users = 0;
    _base = null;
    _paused = false;
    _streamFactory = null;
    _supportedOverride = null;
    value.value = Offset.zero;
  }

  static void attach() {
    _users++;
    if (_lifecycle == null) {
      _lifecycle = _TiltObserver();
      WidgetsBinding.instance.addObserver(_lifecycle!);
      final state = WidgetsBinding.instance.lifecycleState;
      _paused = state != null && state != AppLifecycleState.resumed;
    }
    _subscribe();
  }

  /// Pauses the native sensor listener when the app goes into the
  /// background: an event stream that is no longer seen still wakes the
  /// CPU on Android (called from [_TiltObserver], for every backdrop).
  static void _background() {
    _paused = true;
    unawaited(_sub?.cancel());
    _sub = null;
    _base = null;
    value.value = Offset.zero;
  }

  static void _foreground() {
    _paused = false;
    if (_users > 0) _subscribe();
  }

  @visibleForTesting
  static void debugSetLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground();
    } else {
      _background();
    }
  }

  static void _subscribe() {
    if (_sub != null || !_supported || _paused) return;
    try {
      final stream = _streamFactory != null
          ? _streamFactory!()
          : accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval);
      _sub = stream.listen(
        (e) {
          final now = Offset(e.x, e.y);
          final base = _base = _base == null ? now : Offset.lerp(_base, now, 0.02);
          final d = now - base!;
          value.value = Offset((d.dx / 2.5).clamp(-1.0, 1.0), (-d.dy / 2.5).clamp(-1.0, 1.0));
        },
        onError: (_) {},
        cancelOnError: true,
      );
    } catch (_) {}
  }

  static void detach() {
    if (_users <= 0) return;
    _users--;
    if (_users > 0) return;
    if (_lifecycle != null) {
      WidgetsBinding.instance.removeObserver(_lifecycle!);
      _lifecycle = null;
    }
    _paused = false;
    unawaited(_sub?.cancel());
    _sub = null;
    _base = null;
    value.value = Offset.zero;
  }
}

class _TiltObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ParallaxTilt._foreground();
    } else {
      ParallaxTilt._background();
    }
  }
}
