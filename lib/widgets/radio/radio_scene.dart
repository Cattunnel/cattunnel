import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:trusttunnel/common/assets/font_families.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart' show AeroPhase;
import 'package:trusttunnel/widgets/scenes/scene_light.dart';
import 'package:trusttunnel/widgets/scenes/scene_loop.dart';
import 'package:trusttunnel/widgets/scenes/scene_plates.dart';
import 'package:trusttunnel/widgets/train/train_scene.dart' show SceneFade;

const _dir = 'assets/scenes/radio';

/// What the set does: silent, looking for the wave, playing, or lost it.
enum RadioMode { silent, seeking, playing, lost }

RadioMode radioModeOf(VpnState state) => switch (state) {
  VpnState.disconnected => RadioMode.silent,
  VpnState.connecting => RadioMode.seeking,
  VpnState.connected => RadioMode.playing,
  _ => RadioMode.lost,
};

String _poseOf(RadioMode mode) => switch (mode) {
  RadioMode.silent => 'off',
  RadioMode.seeking => 'wait',
  RadioMode.playing => 'on',
  RadioMode.lost => 'error',
};

/// Left end of a server's name on the dial, and its row: three rows by two.
(double, int) radioPlace(int index) {
  const starts = [112.0, 250.0, 72.0, 216.0, 96.0, 238.0];
  final i = index.clamp(0, starts.length - 1);

  return (starts[i], i ~/ 2);
}

/// The needle, the green eye and the lamps: one step per frame, no widgets.
class RadioTuner {
  static const left = 40.0, right = 372.0;

  RadioMode mode;

  /// Where the current server's name begins on the dial.
  double station;
  double needle;

  /// Half-angle of the eye's dark wedges, radians: closed eye is all light.
  double wedge;

  /// Light of the dial lamps, 0..1.
  double lamps;
  double _time = 0;
  double _seek = 0;

  RadioTuner(this.mode, this.station) : needle = left, wedge = 0.95, lamps = 0 {
    settle();
  }

  (double, double, double) get _target => switch (mode) {
    RadioMode.silent => (left, 0.95, 0.0),
    RadioMode.seeking => (left + (right - left) * (0.5 - 0.5 * math.cos(_seek)), 0.42, 0.6),
    RadioMode.playing => (station - 5, 0.085, 1.0),
    RadioMode.lost => (station + 14, 0.95, 0.22),
  };

  void settle() {
    if (mode == RadioMode.seeking) _seek = 2;
    final (n, w, l) = _target;
    needle = n;
    wedge = w;
    lamps = l;
  }

  void go(RadioMode next, double place) {
    station = place;
    if (next == mode) return;
    mode = next;
    if (next == RadioMode.seeking) {
      // The search starts from where the needle stands.
      final part = ((needle - left) / (right - left)).clamp(0.0, 1.0);
      _seek = math.acos(1 - 2 * part);
    }
  }

  void tick(double dt) {
    _time += dt;
    if (mode == RadioMode.seeking) _seek += dt * 1.15;
    final (n, w, l) = _target;
    needle += (n - needle) * (1 - math.exp(-dt * (mode == RadioMode.seeking ? 14 : 3.2)));
    wedge += (w - wedge) * (1 - math.exp(-dt * 4));
    lamps += (l - lamps) * (1 - math.exp(-dt * 3));
  }

  /// The living tremble: a hair on the wave, a slow drift after losing it.
  double get drawnNeedle => switch (mode) {
    RadioMode.playing => needle + 0.8 * math.sin(_time * 2.7) + 0.5 * math.sin(_time * 7.3),
    RadioMode.lost => needle + 11 * math.sin(_time * 0.7) + 2 * math.sin(_time * 3.1),
    _ => needle,
  };

  double get drawnWedge => switch (mode) {
    RadioMode.playing => wedge + 0.035 * math.sin(_time * 1.9) + 0.02 * math.sin(_time * 5.3),
    RadioMode.seeking => wedge + 0.22 * math.sin(_time * 3.4),
    RadioMode.lost => wedge + 0.08 * math.sin(_time * 1.2),
    RadioMode.silent => wedge,
  };

  double get drawnLamps => lamps * (0.95 + 0.04 * math.sin(_time * 1.1) + 0.02 * math.sin(_time * 3.7));
}

/// The valve set on its shelf: Marsik on the lid, the servers on the dial.
class RadioScene extends StatefulWidget {
  final VpnState state;
  final AeroPhase phase;

  /// Names for the dial (up to six) and the current server's place.
  final List<String> dial;
  final int dialIndex;

  /// Tests and screenshots: the scene after this many seconds, no ticker.
  final double? fixedSeconds;

  const RadioScene({
    super.key,
    required this.state,
    required this.phase,
    this.dial = const [],
    this.dialIndex = 0,
    this.fixedSeconds,
  });

  /// The scene's zero lies on the baked plate at this point.
  static const _zero = Offset(174, 120);
  static const _bottom = 655.0;

  /// The least height that still shows the whole dial.
  static const _dialBottom = 528.0;

  /// The free part of the dial's glass, for the status text.
  static const statusArea = Rect.fromLTWH(36, 274, 246, 92);

  /// Scale and the point of the box where the scene's (0, 0) lies. A low box
  /// hides the cloth first, then everything gets smaller.
  static (double, Offset) place(Size size) {
    final scale = math.min(size.width / 412, size.height / _dialBottom);

    return (scale, Offset((size.width - 412 * scale) / 2, math.max(0, size.height - _bottom * scale)));
  }

  @override
  State<RadioScene> createState() => RadioSceneState();
}

@visibleForTesting
class RadioSceneState extends State<RadioScene> {
  late final RadioTuner tuner = RadioTuner(radioModeOf(widget.state), _station);
  late final SceneFade _pose = SceneFade(_poseOf(tuner.mode));
  final ScenePlates _plates = ScenePlates();
  final _DialText _text = _DialText();
  bool _still = false;

  double get _station => radioPlace(widget.dialIndex).$1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _text.set(widget.dial, widget.dialIndex);
    _load();
    if (_still) _settle();
  }

  @override
  void didUpdateWidget(RadioScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) _load();
    _text.set(widget.dial, widget.dialIndex);
    tuner.go(radioModeOf(widget.state), _station);
    _pose.go(_poseOf(tuner.mode));
    if (_still || widget.fixedSeconds != null) _settle();
  }

  void _settle() {
    tuner.settle();
    _pose.finish();
  }

  void _load() {
    final phase = widget.phase;
    final need = MediaQuery.devicePixelRatioOf(context) * math.max(MediaQuery.sizeOf(context).width / 412, 1) / 1.5;
    _plates.want(
      {
        '$_dir/body_on_${phase.name}.webp': 1140,
        '$_dir/body_off_${phase.name}.webp': 1140,
        for (final pose in radioCats.entries) _cat(pose.key, phase): (pose.value.width * 2.5).round(),
      },
      createLocalImageConfiguration(context),
      cacheScale: (need * 4).ceil() / 4,
    );
  }

  void _tick(double dt) {
    tuner.tick(dt);
    _pose.tick(dt);
  }

  @override
  void dispose() {
    _plates.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SceneLoop(
    onTick: _tick,
    fixedSeconds: widget.fixedSeconds,
    builder: (context, clock) => RepaintBoundary(
      child: CustomPaint(
        painter: _RadioPainter(
          clock: clock,
          plates: _plates,
          tuner: tuner,
          pose: _pose,
          text: _text,
          revision: _text.revision,
          phase: widget.phase,
        ),
        isComplex: true,
        willChange: true,
        size: Size.infinite,
      ),
    ),
  );
}

String _cat(String pose, AeroPhase phase) {
  final time = pose == 'on' ? phase.name : (phase == AeroPhase.night ? 'night' : 'day');

  return '$_dir/cat_${pose}_$time.webp';
}

/// Marsik's place on the baked plate, by pose.
const radioCats = <String, Rect>{
  'on': Rect.fromLTWH(300, 220.8, 128.8, 124.8),
  'off': Rect.fromLTWH(261.6, 222.4, 202.4, 130.4),
  'wait': Rect.fromLTWH(289.6, 230.4, 147.2, 124),
  'error': Rect.fromLTWH(266.4, 175.2, 213.6, 179.2),
};

/// Server names of the dial, laid out once and drawn every frame.
class _DialText {
  static const _room = 124.0;
  List<String> _names = const [];
  int _current = -1;
  final List<TextPainter> _painters = [];
  int revision = 0;

  void set(List<String> names, int current) {
    if (current == _current && names.length == _names.length) {
      var same = true;
      for (var i = 0; i < names.length; i++) {
        same = same && names[i] == _names[i];
      }
      if (same) return;
    }
    dispose();
    _names = List.of(names.take(6));
    _current = current;
    revision++;
    for (var i = 0; i < _names.length; i++) {
      _painters.add(
        TextPainter(
          text: TextSpan(
            text: _names[i],
            style: TextStyle(
              fontFamily: FontFamilies.oranienbaum,
              fontSize: 15.5,
              color: i == current ? const Color(0xFFFFE2AE) : const Color(0xFFD9B98A),
            ),
          ),
          maxLines: 1,
          ellipsis: '…',
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: _room),
      );
    }
  }

  void paint(Canvas canvas) {
    for (var i = 0; i < _painters.length; i++) {
      final (x, row) = radioPlace(i);
      _painters[i].paint(canvas, Offset(x, _RadioPainter.rows[row] - 10 - _painters[i].height));
    }
  }

  void dispose() {
    for (final painter in _painters) {
      painter.dispose();
    }
    _painters.clear();
  }
}

class _RadioPainter extends CustomPainter {
  static const rows = [415.0, 451.0, 487.0];
  static const _eye = Offset(340, 318);

  final SceneClock clock;
  final ScenePlates plates;
  final RadioTuner tuner;
  final SceneFade pose;
  final _DialText text;
  final int revision;
  final AeroPhase phase;

  _RadioPainter({
    required this.clock,
    required this.plates,
    required this.tuner,
    required this.pose,
    required this.text,
    required this.revision,
    required this.phase,
  }) : super(repaint: Listenable.merge([clock, plates]));

  bool get _night => phase == AeroPhase.night;

  double get _s => clock.seconds;

  @override
  void paint(Canvas canvas, Size size) {
    final (scale, origin) = RadioScene.place(size);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..color = switch (phase) {
            AeroPhase.morning => const Color(0xFF4C806D),
            AeroPhase.day => const Color(0xFF5E9C86),
            AeroPhase.evening => const Color(0xFF53653E),
            AeroPhase.night => const Color(0xFF10180F),
          },
      )
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    final box = Rect.fromLTWH(-origin.dx / scale, -origin.dy / scale, size.width / scale, size.height / scale);

    _body(canvas, box);
    _dial(canvas);
    _magicEye(canvas);
    _knobMark(canvas, const Offset(70, 588), 2.4);
    _knobMark(canvas, const Offset(342, 588), 0.4 + (tuner.drawnNeedle - RadioTuner.left) / 110);
    _marsik(canvas);
    _windowBeams(canvas, box);
    _dust(canvas, box);
    canvas.restore();
  }

  /// Diagonal volumetric window light shafts (or warm desk-lamp glow at night)
  /// matching the baked shadow direction for each time of day, plus dial glass
  /// specular & seamless warm bounce.
  void _windowBeams(Canvas canvas, Rect box) {
    final tiltX = clock.tilt.dx;
    final tiltY = clock.tilt.dy;
    final beamShift = Offset(tiltX * 12, tiltY * 5);
    // In evening and night the baked shadows fall to the left (light from top-right);
    // in morning and day they fall to the right (light from top-left).
    final fromRight = phase == AeroPhase.evening || phase == AeroPhase.night;

    if (_night) {
      // Soft warm table-lamp volumetric cone from the upper-right.
      SceneLight.drawVolumetricShaft(
        canvas,
        origin: Offset(404, box.top + 8) + beamShift,
        angle: 2.18 + 0.015 * tiltX,
        length: 420,
        width: 155,
        color: const Color(0xFFFFC27A),
        opacity: 0.09 + 0.015 * math.sin(_s * 0.7),
      );
    } else {
      final tint = switch (phase) {
        AeroPhase.morning => const Color(0xFFFFECC8),
        AeroPhase.evening => const Color(0xFFFFC982),
        _ => const Color(0xFFFFF8DF),
      };
      final base = switch (phase) {
        AeroPhase.morning => 0.12,
        AeroPhase.evening => 0.13,
        _ => 0.11,
      };
      // Three parallel shafts matching the window mullions on the wallpaper.
      final origins = fromRight
          ? const [Offset(428, -24), Offset(330, -38), Offset(230, -46)]
          : const [Offset(-16, -24), Offset(82, -38), Offset(182, -46)];
      final angle = fromRight ? 2.24 + 0.015 * tiltX : 0.90 + 0.015 * tiltX;
      const widths = [78.0, 96.0, 72.0];
      const lengths = [370.0, 410.0, 340.0];
      for (var i = 0; i < origins.length; i++) {
        final breathe = 0.90 + 0.10 * math.sin(_s * (0.35 + i * 0.11) + i * 1.4);
        SceneLight.drawVolumetricShaft(
          canvas,
          origin: origins[i] + beamShift,
          angle: angle,
          length: lengths[i],
          width: widths[i],
          color: tint,
          opacity: base * breathe,
        );
      }
    }

    // Subtle glass specular reflection sweeping across the dial with phone tilt.
    SceneLight.drawGlassSpecular(
      canvas,
      rect: const Rect.fromLTRB(26, 262, 386, 512),
      tiltX: tiltX,
      opacity: _night ? 0.06 : 0.09,
      color: _night ? const Color(0xFFFFE5B8) : Colors.white,
      radius: 16,
    );

    // Seamless warm radial light spill from the lit dial onto the cabinet lip.
    final light = tuner.drawnLamps.clamp(0.0, 1.0);
    if (light > 0.05) {
      final spillColor = tuner.mode == RadioMode.lost ? const Color(0xFFFF6038) : const Color(0xFFFFC474);
      final spillAlpha = (_night ? 0.14 : 0.08) * light;
      canvas
        ..save()
        ..translate(206, 514)
        ..scale(175, 28)
        ..drawCircle(
          Offset.zero,
          1.0,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1.0,
              [
                spillColor.withValues(alpha: spillAlpha),
                spillColor.withValues(alpha: spillAlpha * 0.45),
                spillColor.withValues(alpha: 0),
              ],
              const [0.0, 0.52, 1.0],
            ),
        )
        ..restore();
    }
  }

  void _body(Canvas canvas, Rect box) {
    void one(String light, double opacity) {
      final image = plates['$_dir/body_${light}_${phase.name}.webp'];
      if (image == null || opacity <= 0.005) return;
      final paint = _paint(opacity);
      final w = image.width.toDouble(), h = image.height.toDouble();
      final plate = -RadioScene._zero & const Size(760, 776);
      canvas.drawImageRect(image, Rect.fromLTWH(0, 0, w, h), plate, paint);
      // The wall goes on past the plate: its outer rows and columns stretch.
      if (box.top < plate.top) {
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 1, w, 2),
          Rect.fromLTRB(plate.left, box.top, plate.right, plate.top + 0.5),
          paint,
        );
      }
      final top = math.min(box.top, plate.top);
      for (final (edge, from, to) in [
        (1.0, box.left, plate.left + 0.5),
        (w - 3, plate.right - 0.5, box.right),
      ]) {
        if (to <= from) continue;
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(edge, 0, 2, h),
          Rect.fromLTRB(from, top, to, plate.bottom),
          paint,
        );
      }
    }

    one('off', 1);
    one('on', tuner.drawnLamps.clamp(0.0, 1.0));
  }

  /// Specks in the light from the window, or in the lamp light at night.
  void _dust(Canvas canvas, Rect box) {
    final color = _night ? const Color(0xFFFFC98A) : const Color(0xFFFFF7DC);
    for (var i = 0; i < 16; i++) {
      final time = 16 + 14 * _hash(i * 3.3);
      final v = (_s / time + _hash(i * 1.9)) % 1;
      final x = 90 + 240 * _hash(i * 7.1) + 16 * math.sin(_s * 0.31 + i * 2.0) - 22 * v;
      final y = math.max(box.top, -60) + 20 + 240 * v;
      if (y > 236) continue;
      final a = math.sin(v * math.pi) * (0.45 + 0.35 * math.sin(_s * 0.9 + i)) * (_night ? 0.45 : 0.8);
      canvas.drawCircle(
        Offset(x, y),
        0.8 + 0.9 * _hash(i * 5.7),
        Paint()..color = color.withValues(alpha: a.clamp(0.0, 1.0)),
      );
    }
  }

  void _dial(Canvas canvas) {
    final light = tuner.drawnLamps;
    final line = Paint()
      ..color = const Color(0xFFE9C890).withValues(alpha: (0.45 + 0.45 * light).clamp(0.0, 1.0))
      ..strokeWidth = 1.2;
    final marks = Path();
    for (final y in rows) {
      canvas.drawLine(Offset(RadioTuner.left, y), Offset(RadioTuner.right, y), line);
      for (var i = 0; i <= 56; i++) {
        final x = RadioTuner.left + (RadioTuner.right - RadioTuner.left) * i / 56;
        marks
          ..moveTo(x, y)
          ..lineTo(x, y - (i % 8 == 0 ? 7 : (i % 4 == 0 ? 5 : 3)));
      }
    }
    canvas.drawPath(marks, line..style = PaintingStyle.stroke);
    text.paint(canvas);

    final x = tuner.drawnNeedle;
    final red = tuner.mode == RadioMode.lost || tuner.mode == RadioMode.silent;
    final color = red ? const Color(0xFFE2401F) : const Color(0xFFFF7A2C);
    final glow = Rect.fromLTRB(x - 9, 376, x + 9, 500);
    canvas
      ..drawRect(
        glow,
        Paint()
          ..shader = ui.Gradient.linear(
            glow.centerLeft,
            glow.centerRight,
            [
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.12 + 0.34 * light),
              color.withValues(alpha: 0),
            ],
            const [0, 0.5, 1],
          ),
      )
      ..drawRect(Rect.fromLTRB(x - 1, 376, x + 1, 500), Paint()..color = color);
  }

  /// The baked eye is all light; the dark wedges above and below open when
  /// the wave is weak. A lost link turns the light red.
  void _magicEye(Canvas canvas) {
    final wedge = tuner.drawnWedge.clamp(0.03, 1.4);
    const outer = 36.0;
    if (tuner.mode == RadioMode.lost) {
      final pulse = 0.55 + 0.12 * math.sin(_s * 1.6);
      canvas.drawCircle(
        _eye,
        outer - 0.5,
        Paint()
          ..shader = ui.Gradient.radial(
            _eye,
            outer,
            [
              const Color(0xFFFF7A3C).withValues(alpha: pulse),
              const Color(0xFFE0301A).withValues(alpha: pulse),
              const Color(0xFF5A1008).withValues(alpha: 0.9),
            ],
            const [0.25, 0.8, 1],
          ),
      );
    }
    final dark = Paint()..color = const Color(0xF2101A14);
    for (final middle in const [-math.pi / 2, math.pi / 2]) {
      canvas.drawArc(Rect.fromCircle(center: _eye, radius: outer), middle - wedge, wedge * 2, true, dark);
    }
    canvas.drawCircle(_eye, 10.4, Paint()..color = const Color(0xFF0B0B0A));
    final shine = tuner.drawnLamps * (tuner.mode == RadioMode.lost ? 0 : 1);
    if (shine > 0.05) {
      canvas.drawCircle(
        _eye,
        74,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(_eye, 74, [
            const Color(0xFF2CE08A).withValues(alpha: 0.13 * shine),
            const Color(0x002CE08A),
          ]),
      );
    }
  }

  void _knobMark(Canvas canvas, Offset centre, double angle) {
    final at = centre + Offset.fromDirection(-angle, 38.5);
    canvas
      ..drawCircle(at + const Offset(0.6, 1), 3.2, Paint()..color = const Color(0x66000000))
      ..drawCircle(at, 2.9, Paint()..color = _night ? const Color(0xFFC9A878) : const Color(0xFFF1E4C4));
  }

  void _marsik(Canvas canvas) {
    void one(String name, double opacity) {
      final image = plates[_cat(name, phase)];
      if (image == null || opacity <= 0.01) return;
      final rect = radioCats[name]!.shift(-RadioScene._zero);
      if (name != 'wait') {
        // Zero-blur two-layer directional shadow matching the baked wall light:
        // right in morning/day (window top-left), left in evening/night (light top-right).
        final shadowDx = (phase == AeroPhase.evening || phase == AeroPhase.night) ? -10.0 : 11.0;
        SceneLight.drawSoftDirectionalShadow(
          canvas,
          center: Offset(rect.center.dx, rect.bottom - 3),
          width: rect.width * 0.78,
          height: 11,
          offset: Offset(shadowDx, 2.2),
          color: const Color(0xFF1A0A02),
          opacity: (_night ? 0.28 : 0.34) * opacity,
          contactOpacity: 0.44 * opacity,
        );
      }
      final asleep = name == 'off';
      final breath = math.sin(_s * 2 * math.pi / (asleep ? 4.6 : 3.4));
      final up = 1 + (asleep ? 0.018 : 0.011) * breath;
      // On the wave Marsik sways to the music.
      final sway = name == 'on' ? 0.012 * math.sin(_s * 2.1) : 0.0;
      canvas
        ..save()
        ..translate(rect.center.dx, rect.bottom)
        ..rotate(sway)
        ..scale(1 - (up - 1) * 0.4, up)
        ..translate(-rect.center.dx, -rect.bottom)
        ..drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          rect,
          _paint(opacity),
        )
        ..restore();
    }

    if (pose.mix < 1) one(pose.from, 1 - pose.mix);
    one(pose.to, pose.mix);
  }

  static Paint _paint(double opacity) => Paint()
    ..filterQuality = FilterQuality.medium
    ..color = Color.fromRGBO(255, 255, 255, opacity);

  static double _hash(double v) {
    final s = math.sin(v * 12.9898) * 43758.5453;

    return s - s.floorToDouble();
  }

  @override
  bool shouldRepaint(_RadioPainter old) =>
      old.phase != phase || old.revision != revision || old.clock != clock || old.plates != plates;
}
