import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:trusttunnel/widgets/parallax/parallax_tilt.dart';

/// Time of one live scene. Painters listen to it, so a frame repaints them
/// without rebuilding any widget.
class SceneClock extends ChangeNotifier {
  double _seconds = 0;
  Offset _tilt = Offset.zero;
  bool _still = false;

  /// Seconds the scene has been moving; it stands while the scene is paused.
  double get seconds => _seconds;

  /// Phone tilt, eased, each axis within -1..1.
  Offset get tilt => _tilt;

  /// Reduced motion: scenes show their resting pose.
  bool get still => _still;

  void _advance(double dt) {
    _seconds += dt;
    _tilt = Offset.lerp(_tilt, ParallaxTilt.value.value, 0.08)!;
    notifyListeners();
  }

  void _setStill(bool value) {
    if (_still == value) return;
    _still = value;
    _tilt = Offset.zero;
    notifyListeners();
  }
}

/// One ticker for one live scene. It stops with reduced motion, while the app
/// is in the background or the screen is off, and when another page covers
/// the scene.
class SceneLoop extends StatefulWidget {
  final Widget Function(BuildContext context, SceneClock clock) builder;

  /// Called before painters repaint; [dt] is capped so a pause is no leap.
  final void Function(double dt)? onTick;

  /// Tests and screenshots: a fixed frame at this second, no ticker.
  final double? fixedSeconds;

  const SceneLoop({super.key, required this.builder, this.onTick, this.fixedSeconds});

  @override
  State<SceneLoop> createState() => SceneLoopState();
}

@visibleForTesting
class SceneLoopState extends State<SceneLoop> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final SceneClock _clock = SceneClock();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _reduced = false;
  bool _tiltAttached = false;

  SceneClock get clock => _clock;

  bool get isRunning => _ticker.isTicking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock._seconds = widget.fixedSeconds ?? 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _clock._setStill(_reduced);
    });
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync();

  void _sync() {
    // Null on desktop before the first change means the window is visible.
    final lifecycle = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    final wantTilt = widget.fixedSeconds == null && !_reduced;
    if (wantTilt && !_tiltAttached) {
      ParallaxTilt.attach();
      _tiltAttached = true;
    } else if (!wantTilt && _tiltAttached) {
      ParallaxTilt.detach();
      _tiltAttached = false;
    }
    final run = wantTilt && lifecycle == AppLifecycleState.resumed;
    if (!run) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _tick(Duration elapsed) {
    final dt = math.min((elapsed - _last).inMicroseconds / 1e6, 0.05);
    _last = elapsed;
    if (dt <= 0) return;
    widget.onTick?.call(dt);
    _clock._advance(dt);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    if (_tiltAttached) {
      ParallaxTilt.detach();
      _tiltAttached = false;
    }
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _clock);
}
