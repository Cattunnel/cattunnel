import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart' show AeroPhase;
import 'package:trusttunnel/widgets/scenes/scene_light.dart';
import 'package:trusttunnel/widgets/scenes/scene_loop.dart';
import 'package:trusttunnel/widgets/scenes/scene_plates.dart';
import 'package:trusttunnel/widgets/scenes/strip_math.dart';
import 'package:trusttunnel/widgets/train/train_track.dart';

const _dir = 'assets/scenes/train';

/// One moving layer: a strip that joins itself edge to edge.
class TrainLayer {
  final String name;
  final double width, top, height;

  /// Share of the ground speed, from the layer's distance to the track.
  final double factor;
  final int pixels;

  const TrainLayer(this.name, this.width, this.top, this.height, this.factor, this.pixels);

  String asset(AeroPhase phase) => '$_dir/${name}_${phase.name}.webp';
}

const trainLayers = [
  TrainLayer('cloud', 960, 0, 196, 0.010, 864),
  TrainLayer('mnt', 900, 78, 156.67, 0.026, 1350),
  TrainLayer('hill', 1100, 172, 90, 0.048, 1650),
  TrainLayer('lake', 1200, 224, 88, 0.102, 1800),
  TrainLayer('fir1', 1200, 188, 124, 0.143, 1800),
  TrainLayer('fir2', 1400, 228, 117.33, 0.286, 2100),
  TrainLayer('road', 1200, 238, 107.33, 1, 1800),
];

/// Where Marsik's pictures lie on the cabin plate, by pose.
const _cats = {
  'on': (Rect.fromLTWH(232, 263, 150, 147), 300),
  'off': (Rect.fromLTWH(201, 283, 196, 135), 392),
  'wait': (Rect.fromLTWH(216, 263, 177, 158), 354),
  'error': (Rect.fromLTWH(212, 270, 150, 150), 300),
};

String _poseOf(VpnState state) => switch (TrainPlace.of(state)) {
  TrainPlace.land => 'on',
  TrainPlace.station => 'off',
  TrainPlace.tunnel => 'wait',
  TrainPlace.signal => 'error',
};

String _lightOf(TrainPlace place) => switch (place) {
  TrainPlace.land => 'on',
  TrainPlace.station => 'off',
  TrainPlace.tunnel => 'wait',
  TrainPlace.signal => 'error',
};

String _lit(String kind, String pose, AeroPhase phase) {
  final time = pose == 'on' ? phase.name : (phase == AeroPhase.night ? 'night' : 'day');

  return '$_dir/${kind}_${pose}_$time.webp';
}

/// A change from one picture to another that can be turned around midway.
class SceneFade {
  static const _seconds = 0.45;
  String from;
  String to;
  double _part = 1;

  SceneFade(this.to) : from = to;

  double get mix => Curves.easeOut.transform(_part);

  void go(String next) {
    if (next == to) return;
    from = to;
    to = next;
    _part = 0;
  }

  void tick(double dt) {
    _part = math.min(1, _part + dt / _seconds);
    if (_part == 1) from = to;
  }

  void finish() {
    from = to;
    _part = 1;
  }
}

/// Interactive lighting cycle toggled by tapping the compartment table lamp:
/// 1st tap turns off the table lamp, 2nd tap turns off the whole cabin light
/// (leaving only the bright window outside), 3rd tap switches everything back on.
enum TrainCabinLight {
  allOn,
  lampOff,
  allOff;

  TrainCabinLight get next => switch (this) {
    allOn => lampOff,
    lampOff => allOff,
    allOff => allOn,
  };
}

/// The compartment: the window with the world going by, the table, Marsik.
/// The plate is wider than a phone; the wall goes on to the edges of any box.
class TrainScene extends StatefulWidget {
  static const plate = Size(640, 515);

  /// Table lamp bounds on the 640x515 plate for tap hit testing.
  static const _lampBounds = Rect.fromLTRB(132, 286, 244, 448);

  final VpnState state;
  final AeroPhase phase;

  /// Space at the top taken by the board: the curtain rail stays below it.
  final double topInset;

  /// Tests and screenshots: the scene after this many seconds, no ticker.
  final double? fixedSeconds;

  /// Whether tapping the table lamp cycles the compartment lights.
  final bool interactive;

  /// Fixed initial lighting state (previews/tests). When null, restores and
  /// persists the user's last choice across screen switches and app restarts.
  final TrainCabinLight? initialCabinLight;

  const TrainScene({
    super.key,
    required this.state,
    required this.phase,
    this.topInset = 0,
    this.fixedSeconds,
    this.interactive = true,
    this.initialCabinLight,
  });

  /// Scale and top left corner of the plate in a box of [size].
  static (double, Offset) place(Size size, double topInset) {
    final room = math.max(size.height - topInset, 120.0);
    final scale = math.min(size.width / 400, room / 500);

    return (scale, Offset((size.width - plate.width * scale) / 2, size.height - plate.height * scale));
  }

  /// Screen-space hit rect of the compartment table lamp.
  static Rect lampRect(Size size, double topInset) {
    final (scale, origin) = place(size, topInset);

    return Rect.fromLTRB(
      origin.dx + _lampBounds.left * scale,
      origin.dy + _lampBounds.top * scale,
      origin.dx + _lampBounds.right * scale,
      origin.dy + _lampBounds.bottom * scale,
    );
  }

  @override
  State<TrainScene> createState() => TrainSceneState();
}

@visibleForTesting
class TrainSceneState extends State<TrainScene> {
  late final TrainTrack track = TrainTrack(TrainPlace.of(widget.state), travelled: 5200);
  late final SceneFade _light = SceneFade(_lightOf(track.center));
  late final SceneFade _pose = SceneFade(_poseOf(widget.state));
  final ScenePlates _plates = ScenePlates();
  bool _still = false;
  late TrainCabinLight _cabinLight = _resolveInitialCabinLight();
  late double _lampLevel = _targetLamp;
  late double _roomLevel = _targetRoom;

  TrainCabinLight _resolveInitialCabinLight() {
    final explicit = widget.initialCabinLight;
    if (explicit != null) return explicit;
    final stored = AppearancePreferences.trainCabinLight.value;

    return TrainCabinLight.values.firstWhere(
      (value) => value.name == stored,
      orElse: () => TrainCabinLight.allOn,
    );
  }

  @visibleForTesting
  TrainCabinLight get cabinLight => _cabinLight;

  double get _targetLamp => _cabinLight == TrainCabinLight.allOn ? 1.0 : 0.0;

  double get _targetRoom => _cabinLight == TrainCabinLight.allOff ? 0.0 : 1.0;

  void _cycleCabinLight() {
    HapticFeedback.lightImpact();
    setState(() {
      _cabinLight = _cabinLight.next;
      if (_still || widget.fixedSeconds != null) {
        _lampLevel = _targetLamp;
        _roomLevel = _targetRoom;
      }
    });
    if (widget.initialCabinLight == null) {
      unawaited(AppearancePreferences.setTrainCabinLight(_cabinLight.name));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _load();
    if (_still) _settle();
  }

  @override
  void didUpdateWidget(TrainScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) _load();
    if (oldWidget.state != widget.state) {
      track.go(TrainPlace.of(widget.state));
      _pose.go(_poseOf(widget.state));
      if (_still || widget.fixedSeconds != null) _settle();
    }
  }

  void _settle() {
    track.jump(TrainPlace.of(widget.state));
    _light
      ..go(_lightOf(track.center))
      ..finish();
    _pose
      ..go(_poseOf(widget.state))
      ..finish();
  }

  void _load() {
    final phase = widget.phase;
    final night = phase == AeroPhase.night ? 'night' : 'day';
    _plates.want({
      '$_dir/sky_${phase.name}.webp': 480,
      for (final layer in trainLayers) layer.asset(phase): layer.pixels,
      for (final pose in _cats.entries) ...{
        _lit('cabin', pose.key, phase): 1280,
        _lit('cat', pose.key, phase): pose.value.$2,
      },
      '$_dir/cabin_dark_${phase.name}.webp': 1280,
      '$_dir/cabin_lampoff_${phase.name}.webp': 640,
      '$_dir/station_$night.webp': 1140,
      '$_dir/tunnel.webp': 1050,
      '$_dir/signal.webp': 1140,
    }, createLocalImageConfiguration(context), cacheScale: _cacheScale(context));
  }

  /// The plates are drawn at 2 px per unit: a low-density or small screen
  /// decodes smaller ones.
  static double _cacheScale(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final need = math.max(size.width / 400, 1) * MediaQuery.devicePixelRatioOf(context) / 2;

    return (need * 4).ceil() / 4;
  }

  void _tick(double dt) {
    track.tick(dt);
    _light
      ..go(_lightOf(track.center))
      ..tick(dt);
    _pose.tick(dt);
    final step = 1 - math.exp(-dt * 12);
    _lampLevel += (_targetLamp - _lampLevel) * step;
    _roomLevel += (_targetRoom - _roomLevel) * step;
  }

  @override
  void dispose() {
    _plates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scene = SceneLoop(
      onTick: _tick,
      fixedSeconds: widget.fixedSeconds,
      builder: (context, clock) => RepaintBoundary(
        child: CustomPaint(
          painter: _TrainPainter(
            clock: clock,
            plates: _plates,
            track: track,
            light: _light,
            pose: _pose,
            phase: widget.phase,
            topInset: widget.topInset,
            cabinLight: _cabinLight,
            lampLevel: () => _lampLevel,
            roomLevel: () => _roomLevel,
          ),
          isComplex: true,
          willChange: true,
          size: Size.infinite,
        ),
      ),
    );
    if (!widget.interactive) return scene;

    return LayoutBuilder(
      builder: (context, constraints) {
        final lamp = TrainScene.lampRect(constraints.biggest, widget.topInset);

        return Stack(
          children: [
            Positioned.fill(child: scene),
            Positioned.fromRect(
              rect: lamp,
              child: Semantics(
                button: true,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const ValueKey('train-lamp-button'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _cycleCabinLight,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TrainPainter extends CustomPainter {
  /// The window's hole on the plate, a little larger than the glass.
  static const _view = Rect.fromLTWH(160, 32, TrainTrack.window, 345);

  /// Cropped plate-space bounds of the physically relit `cabin_lampoff_*` patch
  /// (2x pixels: x=0..640, y=420..1030 on the 1280x1030 cabin plate).
  static const _lampPatchRect = Rect.fromLTRB(0, 210, 320, 515);

  final SceneClock clock;
  final ScenePlates plates;
  final TrainTrack track;
  final SceneFade light, pose;
  final AeroPhase phase;
  final double topInset;
  final TrainCabinLight cabinLight;
  final double Function() lampLevel;
  final double Function() roomLevel;

  _TrainPainter({
    required this.clock,
    required this.plates,
    required this.track,
    required this.light,
    required this.pose,
    required this.phase,
    required this.topInset,
    required this.cabinLight,
    required this.lampLevel,
    required this.roomLevel,
  }) : super(repaint: Listenable.merge([clock, plates]));

  bool get _night => phase == AeroPhase.night;

  @override
  void paint(Canvas canvas, Size size) {
    final (scale, origin) = TrainScene.place(size, topInset);
    final lampOn = lampLevel().clamp(0.0, 1.0);
    final roomOn = roomLevel().clamp(0.0, 1.0);
    final darkWallBg = switch (phase) {
      AeroPhase.morning => const Color(0xFF7B6F5F),
      AeroPhase.day => const Color(0xFF7A6F5E),
      AeroPhase.evening => const Color(0xFF563E3A),
      AeroPhase.night => const Color(0xFF232C3B),
    };
    final litWallBg = _night ? const Color(0xFFA28A66) : const Color(0xFFDDD0AC);
    final wallBg = Color.lerp(darkWallBg, litWallBg, roomOn)!;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = wallBg)
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    final box = Rect.fromLTWH(-origin.dx / scale, -origin.dy / scale, size.width / scale, size.height / scale);

    _outside(canvas);
    _cabin(canvas, box, lampOn, roomOn);
    _cat(canvas, lampOn, roomOn);
    _windowLight(canvas, lampOn, roomOn);
    if (light.to != 'off') _steam(canvas, roomOn);
    canvas.restore();
  }

  /// Ambient shadow color balance for Marsik when the overhead compartment
  /// light is off and only natural window light illuminates the cabin.
  ColorFilter? _catRelightFilter(double roomOn) {
    final off = 1.0 - roomOn;
    if (off <= 0.01) return null;
    final inTunnel = light.to == 'wait';
    final (double tr, double tg, double tb) = inTunnel
        ? (0.28, 0.30, 0.36)
        : switch (phase) {
            AeroPhase.day => (0.74, 0.77, 0.84),
            AeroPhase.morning => (0.74, 0.73, 0.78),
            AeroPhase.evening => (0.66, 0.56, 0.60),
            AeroPhase.night => (0.36, 0.42, 0.56),
          };
    final r = 1.0 + (tr - 1.0) * off;
    final g = 1.0 + (tg - 1.0) * off;
    final b = 1.0 + (tb - 1.0) * off;
    final lift = (_night || inTunnel ? -5.0 : -2.0) * off;

    return ColorFilter.matrix([
      r, 0, 0, 0, lift, //
      0, g, 0, 0, lift, //
      0, 0, b, 0, lift * 0.4, //
      0, 0, 0, 1, 0,
    ]);
  }

  /// Dark-cabin filter when both interior lights are off AND the train enters a
  /// dark tunnel (removing the window's daylight/moonlight bounce).
  ColorFilter? _darkCabinTunnelFilter(double roomOff) {
    if (roomOff <= 0.01 || light.to != 'wait') return null;
    final k = _night ? 0.58 : 0.38;

    return ColorFilter.matrix([
      k, 0, 0, 0, -4, //
      0, k, 0, 0, -4, //
      0, 0, k * 1.08, 0, -2, //
      0, 0, 0, 1, 0,
    ]);
  }

  /// Volumetric light pouring from the compartment window + reading lamp cone
  /// + subtle tilt specular on the window glass (zero blur, GPU gradients).
  void _windowLight(Canvas canvas, double lampOn, double roomOn) {
    final tiltX = clock.tilt.dx;
    final tiltY = clock.tilt.dy;
    final going = (track.speed / TrainTrack.cruise).clamp(0.0, 1.0);
    final darkBoost = 1.0 + 0.45 * (1.0 - roomOn);

    // Subtle glass specular gliding across the carriage window.
    SceneLight.drawGlassSpecular(
      canvas,
      rect: _view,
      tiltX: tiltX,
      opacity: light.to == 'wait' ? 0.04 : (_night ? 0.06 : 0.09),
      color: _night ? const Color(0xFFC8DCFF) : Colors.white,
    );

    // Window volumetric cone onto Marsik & table, modulated by outside place and phase.
    final (Color windowTint, double windowAlpha) = switch (light.to) {
      'wait' => (Colors.transparent, 0.0),
      'error' => (const Color(0xFFFF4A32), 0.09 + 0.04 * math.sin(clock.seconds * math.pi / 2)),
      'off' => switch (phase) {
        AeroPhase.morning => (const Color(0xFFFFE5BE), 0.12),
        AeroPhase.evening => (const Color(0xFFFFC182), 0.13),
        AeroPhase.night => (const Color(0xFFD6E4FF), 0.07),
        AeroPhase.day => (const Color(0xFFF6F2E4), 0.10),
      },
      _ => switch (phase) {
        AeroPhase.morning => (const Color(0xFFFFE5B8), 0.13),
        AeroPhase.evening => (const Color(0xFFFFBC74), 0.14),
        AeroPhase.night => (const Color(0xFF9AC2FF), 0.08),
        AeroPhase.day => (const Color(0xFFFFF8E2), 0.11),
      },
    };
    if (windowAlpha > 0.005) {
      // Softly dappled by passing trees when cruising through open land.
      final dapple = light.to == 'on' && going > 0.05
          ? 0.78 + 0.22 * math.sin(track.landTravel / 320) * math.cos(track.landTravel / 510)
          : 1.0;
      SceneLight.drawVolumetricShaft(
        canvas,
        origin: Offset(285 + tiltX * 14, 92 + tiltY * 5),
        angle: 1.24 + 0.03 * tiltX,
        length: 410,
        width: 210,
        color: windowTint,
        opacity: windowAlpha * dapple * darkBoost,
      );
    }

    // Warm downward volumetric cone from the left cabin lamp onto the table.
    if (lampOn > 0.01) {
      final lampStrength = ((_night || light.to == 'wait') ? 0.17 : 0.08) * lampOn;
      final flicker = 0.94 + 0.06 * math.sin(clock.seconds * 1.1);
      SceneLight.drawVolumetricShaft(
        canvas,
        origin: const Offset(182, 354),
        angle: 0.72,
        length: 195,
        width: 118,
        color: const Color(0xFFFFB25E),
        opacity: lampStrength * flicker,
      );
    }
  }

  void _outside(Canvas canvas) {
    // The carriage rocks a little while it moves.
    final going = (track.speed / TrainTrack.cruise).clamp(0.0, 1.0);
    final s = clock.seconds;
    final rock = going * (0.7 * math.sin(s * 7.1) + 0.5 * math.sin(s * 4.3 + 1));
    canvas
      ..save()
      ..clipRect(_view)
      ..translate(_view.left, _view.top + rock);
    canvas.drawRect(const Rect.fromLTWH(0, -4, TrainTrack.window, 353), Paint()..color = const Color(0xFF15181A));
    for (final segment in track.segments) {
      final left = math.max(segment.left, 0.0);
      final right = math.min(segment.right, TrainTrack.window);
      if (right <= left) continue;
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(left, -4, right, 349));
      switch (segment.place) {
        case TrainPlace.land:
          _land(canvas);
        case TrainPlace.tunnel:
          _strip(canvas, '$_dir/tunnel.webp', 700, 0, 345.33, stripOffset(track.tunnelTravel, 1, 700));
        case TrainPlace.station:
          _panel(canvas, '$_dir/station_${_night ? 'night' : 'day'}.webp', segment.left);
          _snow(canvas);
        case TrainPlace.signal:
          _panel(canvas, '$_dir/signal.webp', segment.left);
          _signalGlow(canvas, segment.left);
      }
      canvas.restore();
    }
    for (var i = 1; i < track.segments.length; i++) {
      _portal(canvas, track.segments[i].left);
    }
    canvas.restore();
  }

  void _land(Canvas canvas) {
    final sky = plates['$_dir/sky_${phase.name}.webp'];
    if (sky != null) _draw(canvas, sky, const Rect.fromLTWH(0, -4, TrainTrack.window, 353));
    for (final layer in trainLayers) {
      // Clouds drift by themselves too.
      final drift = layer.name == 'cloud' ? clock.seconds * 2.4 : 0.0;
      final offset = (stripOffset(track.landTravel, layer.factor, layer.width) + drift) % layer.width;
      _strip(canvas, layer.asset(phase), layer.width, layer.top, layer.height, offset);
    }
    _pole(canvas);
  }

  /// A mast of the overhead line, smeared by speed, every third second.
  void _pole(Canvas canvas) {
    const step = 1290.0;
    final x = step - stripOffset(track.landTravel, 1, step) - 60;
    if (x > TrainTrack.window + 30) return;
    final blur = 5 + 18 * (track.speed / TrainTrack.cruise);
    final rect = Rect.fromLTWH(x - blur, -4, blur * 2, 353);
    final color = _night ? const Color(0xFF05070C) : const Color(0xFF2E2C2B);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.centerLeft, rect.centerRight, [
          color.withValues(alpha: 0),
          color.withValues(alpha: 0.42),
          color.withValues(alpha: 0),
        ], [0, 0.5, 1]),
    );
  }

  void _portal(Canvas canvas, double x) {
    final rect = Rect.fromLTWH(x - 46, -4, 92, 353);
    if (!rect.overlaps(const Rect.fromLTWH(0, 0, TrainTrack.window, 345))) return;
    const dark = Color(0xFF0C0D0E);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.centerLeft, rect.centerRight, [
          dark.withValues(alpha: 0),
          dark,
          dark,
          dark.withValues(alpha: 0),
        ], [0, 0.36, 0.64, 1]),
    );
  }

  void _snow(Canvas canvas) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    final wind = track.speed * 0.02;
    for (var layer = 0; layer < 3; layer++) {
      final points = <Offset>[];
      final fall = 14.0 + layer * 11;
      for (var i = 0; i < 26; i++) {
        final seed = i * 12.9898 + layer * 78.233;
        final h1 = _frac(math.sin(seed) * 43758.5453);
        final h2 = _frac(math.sin(seed + 3.7) * 24634.6345);
        final y = (h2 * 360 + clock.seconds * fall * (0.8 + 0.4 * h1)) % 360;
        final x = (h1 * 340 + 7 * math.sin(clock.seconds * 0.6 + seed) - y * wind) % 340;
        points.add(Offset(x - 10, y - 8));
      }
      paint
        ..strokeWidth = 1.5 + layer * 0.9
        ..color = Colors.white.withValues(alpha: (_night ? 0.45 : 0.7) - layer * 0.08);
      canvas.drawPoints(ui.PointMode.points, points, paint);
    }
  }

  static double _frac(double v) => v - v.floorToDouble();

  void _signalGlow(Canvas canvas, double left) {
    final centre = Offset(left + 466, 125);
    // One slow breath in four seconds, far below any flicker limit.
    final a = 0.16 + 0.10 * math.sin(clock.seconds * math.pi / 2);
    canvas.drawCircle(
      centre,
      120,
      Paint()
        ..shader = ui.Gradient.radial(centre, 120, [
          const Color(0xFFFF3A20).withValues(alpha: a),
          const Color(0x00FF3A20),
        ]),
    );
  }

  void _cabin(Canvas canvas, Rect box, double lampOn, double roomOn) {
    final lampOff = (1.0 - lampOn).clamp(0.0, 1.0);
    final roomOff = (1.0 - roomOn).clamp(0.0, 1.0);

    void drawPlate(ui.Image image, double opacity, {ColorFilter? filter}) {
      if (opacity <= 0) return;
      final paint = _paint(opacity)..colorFilter = filter;
      final w = image.width.toDouble(), h = image.height.toDouble();
      const plate = Rect.fromLTWH(0, 0, 640, 515);
      canvas.drawImageRect(image, Rect.fromLTWH(0, 0, w, h), plate, paint);
      // The wall is even at the plate's edges: its last column goes on.
      if (box.left < 0) {
        canvas.drawImageRect(image, Rect.fromLTWH(1, 0, 2, h), Rect.fromLTRB(box.left, 0, 0.5, 515), paint);
      }
      if (box.right > 640) {
        canvas.drawImageRect(image, Rect.fromLTWH(w - 3, 0, 2, h), Rect.fromLTRB(639.5, 0, box.right, 515), paint);
      }
      if (box.top < 0) {
        // Stretch the full top strip upward so any window-centered wall gradient
        // continues seamlessly above the curtain rod with zero horizontal seam.
        canvas.drawImageRect(image, Rect.fromLTWH(0, 0, w, 2), Rect.fromLTRB(0, box.top, 640, 0.5), paint);
        if (box.left < 0) {
          canvas.drawImageRect(
            image,
            const Rect.fromLTWH(1, 0, 2, 2),
            Rect.fromLTRB(box.left, box.top, 0.5, 0.5),
            paint,
          );
        }
        if (box.right > 640) {
          canvas.drawImageRect(
            image,
            Rect.fromLTWH(w - 3, 0, 2, 2),
            Rect.fromLTRB(639.5, box.top, box.right, 0.5),
            paint,
          );
        }
      }
    }

    void oneLit(String pose, double opacity) {
      final image = plates[_lit('cabin', pose, phase)];
      if (image != null) drawPlate(image, opacity);
    }

    final darkPlate = plates['$_dir/cabin_dark_${phase.name}.webp'];
    final drawLit = roomOff < 0.99 || darkPlate == null;
    if (drawLit) {
      if (light.mix < 1) oneLit(light.from, 1);
      oneLit(light.to, light.mix);

      // Physically relit unlit-lamp patch (overhead light still ON, table lamp OFF).
      if (lampOff > 0.01) {
        final lampPatch = plates['$_dir/cabin_lampoff_${phase.name}.webp'];
        if (lampPatch != null) {
          canvas.drawImageRect(
            lampPatch,
            Rect.fromLTWH(0, 0, lampPatch.width.toDouble(), lampPatch.height.toDouble()),
            _lampPatchRect,
            _paint(lampOff),
          );
        }
      }
    }

    // Physically relit dark-cabin plate (both table lamp & overhead ceiling light OFF,
    // illuminated purely by natural window light for the current time of day).
    if (roomOff > 0.01 && darkPlate != null) {
      drawPlate(darkPlate, roomOff, filter: _darkCabinTunnelFilter(roomOff));
    }

    final going = (track.speed / TrainTrack.cruise).clamp(0.0, 1.0);
    if (light.to == 'on' && going > 0) {
      // Shade of the trees going by, over the table only.
      final n = track.landTravel / 700;
      final shade = 0.5 + 0.5 * math.sin(n) * math.sin(n * 0.61 + 2) * math.cos(n * 0.23);
      canvas.drawRect(
        const Rect.fromLTWH(96, 386, 448, 104),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(560 - 460 * _frac(n / 2), 436),
            170,
            [
              const Color(0xFF1A0C04).withValues(alpha: 0.20 * shade * going),
              const Color(0x001A0C04),
            ],
          ),
      );
    }
    if (lampOn > 0.01) {
      final lamp = 0.05 * math.sin(clock.seconds * 0.9) + 0.03 * math.sin(clock.seconds * 2.3);
      const lampAt = Offset(182, 352);
      canvas.drawCircle(
        lampAt,
        78,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(lampAt, 78, [
            const Color(0xFFFFA850).withValues(alpha: (((_night ? 0.20 : 0.10) + lamp) * lampOn).clamp(0.0, 1.0)),
            const Color(0x00FFA850),
          ]),
      );
    }
  }

  void _cat(Canvas canvas, double lampOn, double roomOn) {
    final roomOff = (1.0 - roomOn).clamp(0.0, 1.0);
    final relight = _catRelightFilter(roomOn);
    final (Color rimColor, double rimAlpha, Offset rimShift) = switch (light.to) {
      'wait' => (Colors.transparent, 0.0, Offset.zero),
      'error' => (
        const Color(0xFFFF5238),
        (0.32 + 0.14 * math.sin(clock.seconds * math.pi / 2)),
        const Offset(0, -1.8),
      ),
      _ => switch (phase) {
        AeroPhase.day => (const Color(0xFFEAF6FF), 0.52, const Offset(1.5, -1.8)),
        AeroPhase.morning => (const Color(0xFFFFF0D4), 0.50, const Offset(-1.6, -1.8)),
        AeroPhase.evening => (const Color(0xFFFFBA78), 0.56, const Offset(0.5, -2.0)),
        AeroPhase.night => (const Color(0xFF9AC2FF), 0.36, const Offset(-1.5, -1.6)),
      },
    };

    void one(String pose, double opacity) {
      final image = plates[_lit('cat', pose, phase)];
      if (image == null || opacity <= 0) return;
      final rect = _cats[pose]!.$1;
      // Soft directional + contact shadow on the compartment table.
      // When overhead lights are off, the window backlights Marsik so the shadow
      // stretches forward toward the viewer.
      final lampDominant = (_night || light.to == 'wait') && lampOn > 0.4;
      final shadowDx = lampDominant
          ? 14.0
          : (5.0 + 4.0 * lampOn) * roomOn +
              (switch (phase) {
                    AeroPhase.day => -6.0,
                    AeroPhase.morning => 6.0,
                    AeroPhase.evening => -2.0,
                    AeroPhase.night => 5.0,
                  }) *
                  roomOff;
      final shadowDy = 3.2 + 4.4 * roomOff;
      SceneLight.drawSoftDirectionalShadow(
        canvas,
        center: Offset(rect.center.dx, rect.bottom - 7),
        width: rect.width * (0.76 + 0.08 * roomOff),
        height: 15 + 5 * roomOff,
        offset: Offset(shadowDx, shadowDy),
        color: _night && roomOff > 0.5 ? const Color(0xFF060B16) : const Color(0xFF140B04),
        opacity: (lampDominant ? 0.30 : 0.24 + 0.10 * roomOff) * opacity,
        contactOpacity: 0.40 * opacity,
      );
      // Breathing from the table up; asleep it is slower and deeper.
      final asleep = pose == 'off';
      final breath = math.sin(clock.seconds * 2 * math.pi / (asleep ? 4.6 : 3.4));
      final up = 1 + (asleep ? 0.016 : 0.010) * breath;
      final going = (track.speed / TrainTrack.cruise).clamp(0.0, 1.0);
      final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
      canvas
        ..save()
        ..translate(rect.center.dx, rect.bottom)
        ..rotate(going * 0.006 * math.sin(clock.seconds * 1.7))
        ..scale(1 - (up - 1) * 0.4, up)
        ..translate(-rect.center.dx, -rect.bottom);

      // Crisp silhouette backlit rim light from the window when cabin lights are off.
      final rim = rimAlpha * roomOff * opacity;
      if (rim > 0.01) {
        final rimRect = Rect.fromCenter(
          center: rect.center + rimShift,
          width: rect.width * 1.018,
          height: rect.height * 1.018,
        );
        canvas.drawImageRect(
          image,
          src,
          rimRect,
          _paint(rim)
            ..blendMode = BlendMode.plus
            ..colorFilter = ColorFilter.mode(rimColor, BlendMode.srcIn),
        );
      }

      canvas.drawImageRect(image, src, rect, _paint(opacity)..colorFilter = relight);
      canvas.restore();
    }

    if (pose.mix < 1) one(pose.from, 1 - pose.mix);
    one(pose.to, pose.mix);
  }

  /// Two threads of steam over the tea.
  void _steam(Canvas canvas, double roomOn) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    for (var i = 0; i < 2; i++) {
      final path = Path();
      final x0 = 418.0 + i * 16;
      for (var k = 0; k <= 8; k++) {
        final v = k / 8;
        final x = x0 + (3 + 9 * v) * math.sin(v * 4.2 - clock.seconds * 1.1 + i * 2);
        final y = 326 - v * 58;
        k == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      final a = (0.16 + 0.05 * math.sin(clock.seconds * 0.7 + i * 1.9)) * (0.45 + 0.55 * roomOn);
      paint
        ..strokeWidth = 6 - i * 1.5
        ..shader = ui.Gradient.linear(const Offset(0, 326), const Offset(0, 268), [
          Colors.white.withValues(alpha: a),
          Colors.white.withValues(alpha: 0),
        ]);
      canvas.drawPath(path, paint);
    }
  }

  void _panel(Canvas canvas, String asset, double left) {
    final image = plates[asset];
    if (image != null) _draw(canvas, image, Rect.fromLTWH(left, -4, TrainTrack.panel, 353));
  }

  void _strip(Canvas canvas, String asset, double width, double top, double height, double offset) {
    final image = plates[asset];
    if (image == null) return;
    for (final x in stripPlaces(offset: offset, strip: width, view: TrainTrack.window)) {
      _draw(canvas, image, Rect.fromLTWH(x, top, width, height));
    }
  }

  static Paint _paint(double opacity) => Paint()
    ..filterQuality = FilterQuality.medium
    ..color = Color.fromRGBO(255, 255, 255, opacity);

  static void _draw(Canvas canvas, ui.Image image, Rect rect, [double opacity = 1]) => canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    rect,
    _paint(opacity),
  );

  @override
  bool shouldRepaint(_TrainPainter old) =>
      old.phase != phase ||
      old.topInset != topInset ||
      old.cabinLight != cabinLight ||
      old.clock != clock ||
      old.plates != plates;
}
