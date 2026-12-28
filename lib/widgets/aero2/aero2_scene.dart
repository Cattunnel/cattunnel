import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart' show AeroPhase;
import 'package:trusttunnel/widgets/scenes/scene_light.dart';
import 'package:trusttunnel/widgets/scenes/scene_loop.dart';
import 'package:trusttunnel/widgets/scenes/scene_plates.dart';
import 'package:trusttunnel/widgets/scenes/strip_math.dart';
import 'package:trusttunnel/widgets/train/train_scene.dart' show SceneFade;

const _dir = 'assets/scenes/aero2';

/// The weather the link brings: clear when connected, clouds without the VPN,
/// mist while connecting, rain when the link dropped.
enum AeroWeather { clear, clouds, mist, rain }

AeroWeather aeroWeatherOf(VpnState state) => switch (state) {
  VpnState.connected => AeroWeather.clear,
  VpnState.disconnected => AeroWeather.clouds,
  VpnState.connecting => AeroWeather.mist,
  _ => AeroWeather.rain,
};

/// Marsik's place in the 268-unit picture of the bubble, by pose.
const aeroCats = <String, Rect>{
  'on': Rect.fromLTWH(80, 85.33, 110, 106.67),
  'off': Rect.fromLTWH(54.67, 96.67, 158.67, 102),
  'wait': Rect.fromLTWH(66, 86.67, 136, 114),
  'error': Rect.fromLTWH(57.33, 59.33, 166.67, 140.67),
};

String _poseOf(AeroWeather weather) => switch (weather) {
  AeroWeather.clear => 'on',
  AeroWeather.clouds => 'off',
  AeroWeather.mist => 'wait',
  AeroWeather.rain => 'error',
};

/// How much of each weather is in the picture; it moves to the target by itself.
class AeroSky {
  double clouds, mist, rain;

  AeroSky._(this.clouds, this.mist, this.rain);

  factory AeroSky(AeroWeather weather) => AeroSky._(0, 0, 0)..jump(weather);

  void jump(AeroWeather weather) => _step(weather, 1);

  void tick(AeroWeather weather, double dt) => _step(weather, 1 - math.exp(-dt * 2.2));

  void _step(AeroWeather weather, double part) {
    double go(double from, bool on) => from + ((on ? 1 : 0) - from) * part;
    clouds = go(clouds, weather == AeroWeather.clouds || weather == AeroWeather.rain);
    mist = go(mist, weather == AeroWeather.mist || weather == AeroWeather.clouds);
    rain = go(rain, weather == AeroWeather.rain);
  }
}

/// The lake of «Аэро 2»: Marsik in the glass bubble over water, hills and
/// wind turbines. Pictures are baked; everything moves here.
class Aero2Scene extends StatefulWidget {
  final VpnState state;
  final AeroPhase phase;

  /// Height at the bottom covered by the panel and the bar.
  final double bottomInset;

  /// Height at the top covered by the status bar, the brand and the buttons.
  final double topInset;

  /// Tests and screenshots: the scene after this many seconds, no ticker.
  final double? fixedSeconds;

  /// Optional tap handler on Marsik's glass bubble (toggles VPN like Aero 1).
  final VoidCallback? onBubbleTap;

  /// Accessibility label for the bubble button when [onBubbleTap] is set.
  final String? bubbleLabel;

  const Aero2Scene({
    super.key,
    required this.state,
    required this.phase,
    this.bottomInset = 0,
    this.topInset = 0,
    this.fixedSeconds,
    this.onBubbleTap,
    this.bubbleLabel,
  });

  /// The free part of the picture, from the brand to the panel.
  static const _free = 556.0;
  static const _width = 1200.0;

  /// Scale and the point of the box where the scene's (0, 0) lies.
  static (double, Offset) place(Size size, double bottomInset) {
    final room = math.max(size.height - bottomInset, 160.0);
    final scale = math.max(math.min(size.width / 412, room / _free), size.width / (_width - 40));

    return (scale, Offset(size.width / 2 - _width / 2 * scale, room - _free * scale));
  }

  /// Screen-space bounding oval of Marsik's glass bubble for hit testing.
  static Rect bubbleRect(Size size, double bottomInset) {
    final (scale, origin) = place(size, bottomInset);
    final center = origin + const Offset(600, 201.5) * scale;

    return Rect.fromCenter(center: center, width: 263 * scale, height: 283 * scale);
  }

  static const moonRadius = 27.0;

  /// The moon's centre in the scene: left of the bubble, under the brand. The
  /// buttons are at the top right, where the baked picture has it.
  static Offset moon(Size size, double bottomInset, double topInset) {
    final (scale, origin) = place(size, bottomInset);

    return Offset(_width - 750, math.max(118, (topInset - origin.dy) / scale + moonRadius + 6));
  }

  @override
  State<Aero2Scene> createState() => Aero2SceneState();
}

@visibleForTesting
class Aero2SceneState extends State<Aero2Scene> {
  late final AeroSky sky = AeroSky(aeroWeatherOf(widget.state));
  late final SceneFade _pose = SceneFade(_poseOf(aeroWeatherOf(widget.state)));
  final ScenePlates _plates = ScenePlates();
  bool _still = false;
  double _tapPulse = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _load();
    if (_still) _settle();
  }

  @override
  void didUpdateWidget(Aero2Scene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) _load();
    if (oldWidget.state != widget.state) {
      _pose.go(_poseOf(aeroWeatherOf(widget.state)));
      if (_still || widget.fixedSeconds != null) _settle();
    }
  }

  void _settle() {
    final weather = aeroWeatherOf(widget.state);
    sky.jump(weather);
    _pose
      ..go(_poseOf(weather))
      ..finish();
  }

  void _load() {
    final phase = widget.phase.name;
    final dark = widget.phase == AeroPhase.night ? 'night' : 'day';
    final density = MediaQuery.devicePixelRatioOf(context) * math.max(MediaQuery.sizeOf(context).width / 412, 1);
    _plates.want(
      {
        '$_dir/sky_$phase.webp': 900,
        '$_dir/cloud_$phase.webp': 1600,
        '$_dir/overcast_$dark.webp': 1600,
        '$_dir/land_$phase.webp': 1500,
        '$_dir/water_a_$phase.webp': 1800,
        '$_dir/water_b_$phase.webp': 1800,
        '$_dir/bubble_$phase.webp': 600,
        '$_dir/ball0_$phase.webp': 200,
        '$_dir/ball1_$phase.webp': 136,
        '$_dir/ball2_$phase.webp': 96,
        '$_dir/ball3_$phase.webp': 96,
        for (final pose in aeroCats.entries) _cat(pose.key, widget.phase): (pose.value.width * 3).round(),
        if (widget.phase == AeroPhase.night) '$_dir/aurora.webp': 720,
      },
      createLocalImageConfiguration(context),
      cacheScale: (density / 1.5 * 4).ceil() / 4,
    );
  }

  void _tick(double dt) {
    sky.tick(aeroWeatherOf(widget.state), dt);
    _pose.tick(dt);
    if (_tapPulse > 0) {
      _tapPulse = math.max(0.0, _tapPulse - dt * 3.4);
    }
  }

  void _handleBubbleTap() {
    final onTap = widget.onBubbleTap;
    if (onTap == null) return;
    if (!_still) _tapPulse = 1.0;
    HapticFeedback.lightImpact();
    onTap();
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
          painter: _Aero2Painter(
            clock: clock,
            plates: _plates,
            sky: sky,
            pose: _pose,
            phase: widget.phase,
            bottomInset: widget.bottomInset,
            topInset: widget.topInset,
            tapPulse: () => _tapPulse,
          ),
          isComplex: true,
          willChange: true,
          size: Size.infinite,
        ),
      ),
    );
    if (widget.onBubbleTap == null) return scene;

    return LayoutBuilder(
      builder: (context, constraints) {
        final rect = Aero2Scene.bubbleRect(constraints.biggest, widget.bottomInset);

        return Stack(
          children: [
            Positioned.fill(child: scene),
            Positioned.fromRect(
              rect: rect,
              child: Semantics(
                button: true,
                label: widget.bubbleLabel,
                child: ClipOval(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      key: const ValueKey('aero2-bubble-button'),
                      onTap: _handleBubbleTap,
                      splashColor: Colors.white.withValues(alpha: 0.24),
                      highlightColor: Colors.white.withValues(alpha: 0.08),
                      customBorder: const CircleBorder(),
                    ),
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

String _cat(String pose, AeroPhase phase) {
  final time = pose == 'on' ? phase.name : (phase == AeroPhase.night ? 'night' : 'day');

  return '$_dir/cat_${pose}_$time.webp';
}

/// Centre, size, bobbing height and time of the small glass balls.
const _balls = [
  (Offset(748, 374), 79.0, 2.6, 5.2),
  (Offset(448, 346), 52.0, 3.0, 6.7),
  (Offset(482, 466), 35.4, 2.2, 4.6),
  (Offset(768, 146), 30.2, 3.6, 7.9),
];

/// Hubs, blade length and turn time of the turbines.
const _turbines = [
  (Offset(754, 309.5), 41.0, 9.0),
  (Offset(818, 330), 36.5, 11.0),
  (Offset(646, 367.7), 26.5, 13.0),
  (Offset(300, 344), 32.0, 10.0),
  (Offset(1010, 352), 30.0, 12.0),
];

class _Aero2Painter extends CustomPainter {
  static const _sun = {
    AeroPhase.morning: Offset(487, 312),
    AeroPhase.day: Offset(737, 73),
    AeroPhase.evening: Offset(694, 374),
  };

  /// Where the moon is in the baked night sky (1200 x 408).
  static const _bakedMoonY = 71.0;

  final SceneClock clock;
  final ScenePlates plates;
  final AeroSky sky;
  final SceneFade pose;
  final AeroPhase phase;
  final double bottomInset;
  final double topInset;
  final double Function() tapPulse;

  _Aero2Painter({
    required this.clock,
    required this.plates,
    required this.sky,
    required this.pose,
    required this.phase,
    required this.bottomInset,
    required this.topInset,
    required this.tapPulse,
  }) : super(repaint: Listenable.merge([clock, plates]));

  /// The hills keep most of their green under any weather.
  static const _ground = 0.35;

  bool get _night => phase == AeroPhase.night;

  double get _s => clock.seconds;

  @override
  void paint(Canvas canvas, Size size) {
    final (scale, origin) = Aero2Scene.place(size, bottomInset);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..color = switch (phase) {
            AeroPhase.morning => const Color(0xFF8CBFE8),
            AeroPhase.day => const Color(0xFF7DB8E8),
            AeroPhase.evening => const Color(0xFFD98C64),
            AeroPhase.night => const Color(0xFF14306A),
          },
      )
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    final box = Rect.fromLTWH(-origin.dx / scale, -origin.dy / scale, size.width / scale, size.height / scale);

    final moon = Aero2Scene.moon(size, bottomInset, topInset);
    final light = _lightPos(box, moon);
    _heaven(canvas, box, moon, light);
    _layer(canvas, 2, () => _clouds(canvas, box));
    _layer(canvas, 3, () => _windmills(canvas));
    _water(canvas);
    _layer(canvas, 4, () => _waterReflection(canvas, light));
    _layer(canvas, 4, () => _whole(canvas, 'land_${phase.name}', const Rect.fromLTWH(0, 329.6, 1200, 610.4), box));
    _aerialHaze(canvas, box);
    _mist(canvas, box);
    _layer(canvas, 6, () => _bubbleShadows(canvas, light));
    _layer(canvas, 9, () => _smallBalls(canvas));
    _layer(canvas, 12, () => _bubble(canvas, light));
    _layer(canvas, 7, () => _volumetricLight(canvas, light));
    _layer(canvas, 14, () => _floating(canvas));
    if (sky.rain > 0.02) _rain(canvas, box);
    _grass(canvas, box);
    canvas.restore();
  }

  Offset _lightPos(Rect box, Offset moon) {
    final top = math.min(box.top, 0.0) - 12;
    final at = _sun[phase];

    return at == null ? moon : Offset(at.dx, top + at.dy * (412 - top) / 408);
  }

  Color get _lightTint => switch (phase) {
    AeroPhase.morning => const Color(0xFFFFE5B4),
    AeroPhase.day => const Color(0xFFFFFBE6),
    AeroPhase.evening => const Color(0xFFFFBC70),
    AeroPhase.night => const Color(0xFF9EC4FF),
  };

  Color get _shadowTint => switch (phase) {
    AeroPhase.morning => const Color(0xFF20324A),
    AeroPhase.day => const Color(0xFF103248),
    AeroPhase.evening => const Color(0xFF2B1B38),
    AeroPhase.night => const Color(0xFF050F24),
  };

  /// Subtle atmospheric depth band separating distant hills/turbines from
  /// the foreground water and bubbles.
  void _aerialHaze(Canvas canvas, Rect box) {
    final hazeColor = switch (phase) {
      AeroPhase.morning => const Color(0xFFFFE8CE),
      AeroPhase.day => const Color(0xFFD9F0FF),
      AeroPhase.evening => const Color(0xFFFFC48C),
      AeroPhase.night => const Color(0xFF2B4C86),
    };
    final a = (_night ? 0.16 : 0.22) * (1 - 0.35 * sky.rain);
    canvas.drawRect(
      Rect.fromLTRB(box.left, 332, box.right, 452),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 332),
          const Offset(0, 452),
          [
            hazeColor.withValues(alpha: 0),
            hazeColor.withValues(alpha: a),
            hazeColor.withValues(alpha: a * 0.45),
            hazeColor.withValues(alpha: 0),
          ],
          const [0.0, 0.46, 0.74, 1.0],
        ),
    );
  }

  /// Live planar reflection on the lake surface (rippling sky/aurora, mirror
  /// bubble + Marsik, sun/moon glitter path) plus animated Frutiger Aero water
  /// caustics and rolling wave crests — all zero-blur GPU draws, automatically
  /// masked to the exact shoreline by `land_${phase.name}` painted right after.
  void _waterReflection(Canvas canvas, Offset light) {
    final clear = (1 - 0.72 * sky.clouds - 0.45 * sky.rain).clamp(0.0, 1.0);
    const waterTop = 402.0;
    const waterBottom = 640.0;

    // 1. Planar sky (and night aurora) reflection distorted by live wave rows.
    _planarSkyReflection(canvas, waterTop, waterBottom);

    // 2. Real upside-down rippling reflection of the main bubble + Marsik.
    _planarBubbleReflection(canvas, clear);

    // 3. Animated planar glitter path directly beneath the sun/moon.
    if (clear > 0.05) {
      _sunMoonWaterPath(canvas, light, clear);
    }

    // 4. Counter-drifting aquatic water caustics + glass-orb caustic focus.
    _waterCaustics(canvas, light, clear);

    // 5. Perspective forward-rolling wave crests so the surface never looks static.
    _waterRipples(canvas, clear);
  }

  void _planarSkyReflection(Canvas canvas, double top, double bottom) {
    final skyImage = plates['$_dir/sky_${phase.name}.webp'];
    if (skyImage == null) return;
    const rows = 20;
    final h = bottom - top;
    final positions = Float32List((rows + 1) * 4);
    final places = Float32List((rows + 1) * 4);
    final w = skyImage.width.toDouble();
    final sh = skyImage.height.toDouble();

    for (var i = 0; i <= rows; i++) {
      final t = i / rows;
      final y = top + h * t * t;
      // Flip Y so the horizon sky reflects near waterTop and upper sky further down.
      final srcY = (1.0 - t * 0.72).clamp(0.08, 0.98) * sh;
      final wave = (1.2 + 12.0 * t * t) * math.sin(i * 1.15 - _s * 2.2) +
          (0.6 + 6.5 * t) * math.sin(i * 0.52 + _s * 1.35);
      final srcShift = wave * w / 1200;
      positions
        ..[i * 4] = 0
        ..[i * 4 + 1] = y
        ..[i * 4 + 2] = 1200
        ..[i * 4 + 3] = y;
      places
        ..[i * 4] = srcShift
        ..[i * 4 + 1] = srcY
        ..[i * 4 + 2] = w + srcShift
        ..[i * 4 + 3] = srcY;
    }

    final alpha = switch (phase) {
      AeroPhase.morning => 0.28,
      AeroPhase.day => 0.25,
      AeroPhase.evening => 0.34,
      AeroPhase.night => 0.30,
    } * (1 - 0.35 * sky.rain);
    final mesh = ui.Vertices.raw(ui.VertexMode.triangleStrip, positions, textureCoordinates: places);
    canvas.drawVertices(
      mesh,
      BlendMode.srcOver,
      _paint(alpha, 0.45)
        ..shader = ImageShader(
          skyImage,
          TileMode.mirror,
          TileMode.clamp,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.low,
        ),
    );
    mesh.dispose();

    // Soft Fresnel horizon sheen blending reflected sky into deeper foreground water.
    final fresnelColor = switch (phase) {
      AeroPhase.morning => const Color(0xFFFFEED6),
      AeroPhase.day => const Color(0xFFC8EEFF),
      AeroPhase.evening => const Color(0xFFFFBE84),
      AeroPhase.night => const Color(0xFF4C80C8),
    };
    canvas.drawRect(
      Rect.fromLTRB(0, top, 1200, bottom),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          Offset(0, top),
          Offset(0, top + 130),
          [
            fresnelColor.withValues(alpha: (_night ? 0.14 : 0.22) * (1 - 0.5 * sky.clouds)),
            fresnelColor.withValues(alpha: 0),
          ],
        ),
    );
  }

  /// Vertically inverted, horizontally ripple-sliced reflection of the main
  /// glass bubble and Marsik hovering above the lake.
  void _planarBubbleReflection(Canvas canvas, double clear) {
    final bubbleImage = plates['$_dir/bubble_${phase.name}.webp'];
    if (bubbleImage == null) return;
    final catImage = plates[_cat(pose.to, phase)];

    final bob = 4 * math.sin(_s * 2 * math.pi / 7);
    final bx = 600 + 2.5 * math.sin(_s * 0.43);
    // Mirror reflection foreshortened onto the lake plane; moves opposite bob.
    const reflWidth = 256.0;
    const reflHeight = 148.0;
    final reflTop = 430.0 - bob * 0.65;
    final baseAlpha = (_night ? 0.24 : 0.30) * (0.55 + 0.45 * clear);

    const strips = 11;
    final bw = bubbleImage.width.toDouble();
    final bh = bubbleImage.height.toDouble();

    for (var i = 0; i < strips; i++) {
      final t0 = i / strips;
      final t1 = (i + 1) / strips;
      final mid = (t0 + t1) * 0.5;
      // Smoothly emerge from the lake surface and fade gently toward the bottom.
      final edgeIn = (mid / 0.18).clamp(0.0, 1.0);
      final stripAlpha = baseAlpha * edgeIn * (1.0 - 0.58 * mid);
      if (stripAlpha <= 0.01) continue;

      final ripple = (2.4 + 9.5 * mid) * math.sin(i * 1.05 - _s * 2.5) +
          (1.2 + 4.5 * mid) * math.sin(i * 0.55 + _s * 1.4);
      final dst = Rect.fromLTRB(
        bx - reflWidth * 0.5 + ripple,
        reflTop + reflHeight * t0,
        bx + reflWidth * 0.5 + ripple,
        reflTop + reflHeight * t1 + 0.8,
      );
      // Inverted Y slice of the bubble image.
      final srcY0 = bh * (1.0 - t1);
      final srcY1 = bh * (1.0 - t0);
      canvas.drawImageRect(
        bubbleImage,
        Rect.fromLTRB(0, srcY0, bw, srcY1),
        dst,
        _paint(stripAlpha, 0.3),
      );
    }

    // Subtle upside-down Marsik reflection inside the reflected bubble.
    if (catImage != null) {
      final catRect = aeroCats[pose.to]!;
      final cw = catImage.width.toDouble();
      final ch = catImage.height.toDouble();
      const catStrips = 6;
      final catScaleX = reflWidth / 300.0;
      final catScaleY = reflHeight / 300.0;
      final catLeft = bx + (catRect.left - 134) * catScaleX;
      final catW = catRect.width * catScaleX;
      final catTop = reflTop + (268 - catRect.bottom) * catScaleY + 6;
      final catH = catRect.height * catScaleY;
      for (var i = 0; i < catStrips; i++) {
        final t0 = i / catStrips;
        final t1 = (i + 1) / catStrips;
        final mid = (t0 + t1) * 0.5;
        final ripple = (3.5 + 7.5 * mid) * math.sin(i * 1.25 - _s * 2.5);
        canvas.drawImageRect(
          catImage,
          Rect.fromLTRB(0, ch * (1.0 - t1), cw, ch * (1.0 - t0)),
          Rect.fromLTRB(
            catLeft + ripple,
            catTop + catH * t0,
            catLeft + catW + ripple,
            catTop + catH * t1 + 0.6,
          ),
          _paint(baseAlpha * 0.72 * (1.0 - 0.45 * mid), 0),
        );
      }
    }
  }

  /// Shimmering perspective glitter column on the water directly beneath the
  /// sun or moon.
  void _sunMoonWaterPath(Canvas canvas, Offset light, double clear) {
    final cx = light.dx.clamp(430.0, 770.0);
    final tint = _lightTint;
    final pathAlpha = switch (phase) {
      AeroPhase.morning => 0.34,
      AeroPhase.day => 0.32,
      AeroPhase.evening => 0.40,
      AeroPhase.night => 0.24,
    } * clear;

    const bands = 16;
    for (var i = 0; i < bands; i++) {
      final t = i / (bands - 1);
      final y = 408.0 + 185.0 * t * t;
      final wave = math.sin(_s * (1.9 + 0.35 * (i % 4)) - i * 0.95);
      final shimmer = 0.55 + 0.45 * wave;
      final halfW = (26.0 + 108.0 * t) * (0.82 + 0.22 * math.sin(_s * 1.3 + i * 1.7));
      final halfH = 1.6 + 5.2 * t;
      final drift = (4.0 + 18.0 * t) * math.sin(_s * 1.5 - i * 0.8);
      final a = pathAlpha * shimmer * (1.0 - 0.55 * t);
      if (a <= 0.01) continue;

      canvas
        ..save()
        ..translate(cx + drift, y)
        ..scale(halfW, halfH)
        ..drawCircle(
          Offset.zero,
          1.0,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1.0,
              [
                tint.withValues(alpha: a),
                tint.withValues(alpha: a * 0.35),
                tint.withValues(alpha: 0),
              ],
              const [0.0, 0.55, 1.0],
            ),
        )
        ..restore();
    }
  }

  /// Two counter-drifting aquatic caustic layers plus a sunlit glass-orb
  /// caustic focus shimmering across the shallow lake.
  void _waterCaustics(Canvas canvas, Offset light, double clear) {
    final causticStrength = (_night ? 0.14 : 0.24) * (0.35 + 0.65 * clear) * (1 - 0.5 * sky.rain);
    if (causticStrength <= 0.01) return;

    final causticColor = switch (phase) {
      AeroPhase.morning => const Color(0xFFB8FFF4),
      AeroPhase.day => const Color(0xFF9EFAFF),
      AeroPhase.evening => const Color(0xFFFFD8A4),
      AeroPhase.night => const Color(0xFF6CD6FF),
    };

    // Counter-drifting caustic light web cells foreshortened in perspective.
    const rows = 5;
    const cols = 6;
    for (var r = 0; r < rows; r++) {
      final v = (r + 0.5) / rows;
      final y = 426.0 + 165.0 * v * v;
      final spreadX = 200.0 + 230.0 * v;
      final dir = r.isEven ? 1.0 : -1.0;
      for (var c = 0; c < cols; c++) {
        final u = (c + 0.5) / cols - 0.5;
        final drift = dir * ((_s * (16 + r * 5) + c * 37) % 120 - 60) * 0.45;
        final x = 600.0 + u * spreadX * 2 + drift;
        final pulse = 0.5 + 0.5 * math.sin(_s * (1.4 + 0.25 * r) + c * 1.9 + r * 2.3);
        final a = causticStrength * (0.45 + 0.55 * pulse) * math.sin(v * math.pi * 0.85 + 0.15);
        if (a <= 0.015) continue;

        final rx = (22.0 + 34.0 * v) * (0.85 + 0.25 * pulse);
        final ry = (3.8 + 8.5 * v) * (0.85 + 0.2 * (1 - pulse));
        // Soft luminous caustic core + crisp aqua ring stroke.
        canvas
          ..save()
          ..translate(x, y)
          ..scale(rx, ry)
          ..drawCircle(
            Offset.zero,
            1.0,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(
                Offset.zero,
                1.0,
                [
                  causticColor.withValues(alpha: a * 0.22),
                  causticColor.withValues(alpha: a * 0.72),
                  causticColor.withValues(alpha: 0),
                ],
                const [0.0, 0.72, 1.0],
              ),
          )
          ..restore();
      }
    }

    // Focused glass-orb caustic lens shimmering directly beneath the main bubble.
    if (clear <= 0.05) return;
    final dx = ((600 - light.dx) * 0.14).clamp(-40.0, 40.0);
    final causticCenter = Offset(600 + dx + 4 * math.sin(_s * 2.1), 488);
    final orbCaustic = (_night ? 0.12 : 0.22) * clear * (0.84 + 0.16 * math.sin(_s * 1.7));
    canvas
      ..save()
      ..translate(causticCenter.dx, causticCenter.dy)
      ..scale(78, 17)
      ..drawCircle(
        Offset.zero,
        1.0,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            [
              causticColor.withValues(alpha: orbCaustic),
              causticColor.withValues(alpha: orbCaustic * 0.42),
              causticColor.withValues(alpha: 0),
            ],
            const [0.0, 0.50, 1.0],
          ),
      )
      ..restore();
  }

  /// Shared traveling wind gust field synchronizing water ripple streaks and
  /// swaying meadow grass blades from left to right across the scene.
  double _windAt(double x) {
    final storm = 1.0 + 0.85 * sky.rain;
    final gust = 0.55 + 0.45 * math.sin(x * 0.0095 - _s * 1.45);
    final flutter = 0.22 * math.sin(x * 0.023 - _s * 2.45);

    return storm * (0.42 + 0.78 * gust + flutter);
  }

  /// Perspective forward-rolling horizontal wave crest highlights synchronized
  /// with the traveling wind field [_windAt] that also bends the meadow grass.
  void _waterRipples(Canvas canvas, double clear) {
    final tint = _night ? const Color(0xFFA8D4FF) : Colors.white;
    final baseAlpha = (_night ? 0.14 : 0.25) * (0.45 + 0.55 * clear);
    const count = 16;
    for (var i = 0; i < count; i++) {
      // Continuous perspective travel synchronized with the left-to-right wind drift.
      final v = (_s * (0.095 + 0.024 * (i % 3)) + _hash(i * 5.1)) % 1.0;
      final y = 408.0 + 190.0 * v * v;
      final baseX = 600.0 + (_hash(i * 8.7) - 0.5) * (240.0 + 380.0 * v);
      final windDrift = (_s * (18.0 + 26.0 * v) + i * 47.0) % 240.0 - 120.0;
      final x = baseX + windDrift * 0.32;
      final gustBoost = (0.68 + 0.36 * _windAt(x)).clamp(0.65, 1.45);
      final w = (26.0 + 94.0 * v) * (0.7 + 0.3 * _hash(i * 3.3)) * (0.9 + 0.14 * gustBoost);
      final h = 1.0 + 2.5 * v;
      final fade = math.sin(v * math.pi);
      final a = (baseAlpha * fade * gustBoost).clamp(0.0, 0.48);
      if (a <= 0.01) continue;

      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, y), width: w, height: h),
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            Offset(x - w * 0.5, y),
            Offset(x + w * 0.5, y),
            [
              tint.withValues(alpha: 0),
              tint.withValues(alpha: a),
              tint.withValues(alpha: 0),
            ],
            const [0.0, 0.5, 1.0],
          ),
      );
    }
  }

  /// Soft directional cast shadows from the glass bubble and small floating
  /// spheres onto the lake/meadow below, offset opposite the sun/moon.
  void _bubbleShadows(Canvas canvas, Offset light) {
    final direct = (1 - 0.68 * sky.clouds - 0.35 * sky.mist).clamp(0.18, 1.0);
    final bob = math.sin(_s * 2 * math.pi / 7);
    final dx = ((600 - light.dx) * 0.22).clamp(-64.0, 64.0);
    // Higher bob -> slightly wider and softer shadow.
    final liftScale = 1.0 - bob * 0.04;
    SceneLight.drawSoftDirectionalShadow(
      canvas,
      center: Offset(600 + dx, 488),
      width: 210 * liftScale,
      height: 36 * liftScale,
      offset: Offset(dx * 0.18, 4),
      color: _shadowTint,
      opacity: (_night ? 0.20 : 0.24) * direct * (0.94 - bob * 0.06),
      castScale: 1.18,
    );

    for (var i = 0; i < 3; i++) {
      final (at, side, _, time) = _balls[i];
      final b = math.sin(_s * 2 * math.pi / time + i * 1.3);
      final bdx = ((at.dx - light.dx) * 0.16).clamp(-36.0, 36.0);
      SceneLight.drawSoftDirectionalShadow(
        canvas,
        center: Offset(at.dx + bdx, math.max(at.dy + side * 1.35, 452)),
        width: side * 0.95,
        height: side * 0.22,
        offset: Offset(bdx * 0.15, 2),
        color: _shadowTint,
        opacity: (_night ? 0.12 : 0.16) * direct * (0.92 - b * 0.08),
        castScale: 1.15,
      );
    }
  }

  /// Directional volumetric god-rays streaming from the sun/moon across the
  /// sky and foreground layers (feathered radial ellipses, zero blur passes).
  void _volumetricLight(Canvas canvas, Offset light) {
    final clear = (1 - 0.78 * sky.clouds - 0.45 * sky.mist - 0.5 * sky.rain).clamp(0.0, 1.0);
    if (clear <= 0.04) return;
    final tint = _lightTint;
    final baseAlpha = switch (phase) {
      AeroPhase.morning => 0.13,
      AeroPhase.day => 0.12,
      AeroPhase.evening => 0.11,
      AeroPhase.night => 0.10,
    } * clear;
    // Aim the primary shafts diagonally from the light source toward the bubble/lake.
    final target = phase == AeroPhase.evening ? const Offset(560, 210) : const Offset(600, 290);
    final toBubble = target - light;
    final baseAngle = math.atan2(toBubble.dy, toBubble.dx);
    final sway = 0.025 * math.sin(_s * 0.35);
    const spreads = [-0.28, -0.04, 0.22];
    const lengths = [640.0, 760.0, 600.0];
    const widths = [135.0, 175.0, 120.0];
    const weights = [0.75, 1.0, 0.70];

    for (var i = 0; i < spreads.length; i++) {
      final pulse = 0.88 + 0.12 * math.sin(_s * (0.45 + i * 0.17) + i * 1.9);
      SceneLight.drawVolumetricShaft(
        canvas,
        origin: light,
        angle: baseAngle + spreads[i] + sway,
        length: lengths[i],
        width: widths[i],
        color: tint,
        opacity: baseAlpha * weights[i] * pulse,
      );
    }
  }

  /// Phone tilt: near things shift more than far ones.
  void _layer(Canvas canvas, double depth, VoidCallback draw) {
    canvas
      ..save()
      ..translate(clock.tilt.dx * depth, clock.tilt.dy * depth * 0.5);
    draw();
    canvas.restore();
  }

  /// Grey and darker with clouds, darker still in rain, pale in mist.
  /// [part] is its share: the sky takes it all, the ground less.
  ColorFilter? _grade(double part) {
    final dull = (sky.clouds * 0.45 + sky.rain * 0.2 + sky.mist * 0.12) * part;
    if (dull < 0.01) return null;
    final gain = 1 - (0.08 * sky.clouds + (_night ? 0.12 : 0.24) * sky.rain) * (0.4 + 0.6 * part);
    final lift = 14 * sky.mist * part;
    final k = 1 - dull;
    const r = 0.213, g = 0.715, b = 0.072;

    return ColorFilter.matrix([
      (r + (1 - r) * k) * gain, g * dull * gain, b * dull * gain, 0, lift, //
      r * dull * gain, (g + (1 - g) * k) * gain, b * dull * gain, 0, lift, //
      r * dull * gain, g * dull * gain, (b + (1 - b) * k) * gain, 0, lift + 4 * dull, //
      0, 0, 0, 1, 0,
    ]);
  }

  Paint _paint([double opacity = 1, double grade = 1]) => Paint()
    ..filterQuality = FilterQuality.medium
    ..colorFilter = grade > 0 ? _grade(grade) : null
    ..color = Color.fromRGBO(255, 255, 255, opacity.clamp(0.0, 1.0));

  void _picture(Canvas canvas, String name, Rect rect, [Paint? paint]) {
    final image = plates['$_dir/$name.webp'];
    if (image == null) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      paint ?? _paint(),
    );
  }

  /// A picture and, for boxes lower than the bake, its last hundred units
  /// repeated below, each time turned over so that no seam shows.
  void _whole(Canvas canvas, String name, Rect rect, Rect box) {
    _picture(canvas, name, rect, _paint(1, _ground));
    final image = plates['$_dir/$name.webp'];
    if (image == null || box.bottom <= rect.bottom) return;
    const band = 100.0;
    final w = image.width.toDouble(), h = image.height.toDouble();
    final rows = band * h / rect.height;
    var turned = true;
    for (var y = rect.bottom; y < box.bottom; y += band) {
      canvas
        ..save()
        ..translate(0, turned ? y + band : y)
        ..scale(1, turned ? -1 : 1)
        ..drawImageRect(
          image,
          Rect.fromLTWH(0, h - rows, w, rows),
          Rect.fromLTWH(rect.left, -0.6, rect.width, band + 1.2),
          _paint(1, _ground),
        )
        ..restore();
      turned = !turned;
    }
  }

  /// The night sky, left and right swapped and lowered so that its moon comes
  /// to [moon]. Above it goes the strip over the baked moon, each time turned
  /// over so that no seam shows.
  void _nightSky(Canvas canvas, double top, Offset moon) {
    final edge = moon.dy - _bakedMoonY;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, top, 1200, 412))
      ..translate(1200, edge)
      ..scale(-1, 1);
    _picture(canvas, 'sky_night', const Rect.fromLTWH(0, 0, 1200, 408));
    final image = plates['$_dir/sky_night.webp'];
    if (image != null) {
      const strip = 36.0;
      final rows = Rect.fromLTWH(0, 0, image.width.toDouble(), strip * image.height / 408);
      var turned = true;
      for (var y = 0.0; edge + y > top; y -= strip) {
        canvas
          ..save()
          ..translate(0, turned ? y : y - strip)
          ..scale(1, turned ? -1 : 1)
          ..drawImageRect(image, rows, const Rect.fromLTWH(0, -0.6, 1200, strip + 1.2), _paint())
          ..restore();
        turned = !turned;
      }
    }
    canvas.restore();
  }

  void _heaven(Canvas canvas, Rect box, Offset moon, Offset light) {
    final top = math.min(box.top, 0.0) - 12;
    if (_night) {
      _nightSky(canvas, top, moon);
    } else {
      _picture(canvas, 'sky_${phase.name}', Rect.fromLTRB(0, top, 1200, 412));
    }
    final clear = 1 - 0.8 * sky.clouds - 0.5 * sky.mist;
    if (_night) {
      _stars(canvas, clear);
      // The aurora sways and breathes.
      final sway = 26 * math.sin(_s * 0.11);
      final a = (0.55 + 0.3 * math.sin(_s * 0.37)) * clear;
      canvas
        ..save()
        ..translate(600, 0)
        ..skew(0.05 * math.sin(_s * 0.17), 0)
        ..scale(1 + 0.04 * math.sin(_s * 0.23), 1);
      _picture(canvas, 'aurora', Rect.fromLTWH(-600 + sway, top, 1200, 408 - top), _paint(a, 0));
      canvas.restore();
    }
    _rays(canvas, light, clear);
  }

  void _rays(Canvas canvas, Offset sun, double clear) {
    if (clear <= 0.05) return;
    final breath = 1 + 0.06 * math.sin(_s * 0.8);
    final warm = _night ? const Color(0xFFBBD4FF) : const Color(0xFFFFF6D8);
    canvas.drawCircle(
      sun,
      150 * breath,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(sun, 150 * breath, [
          warm.withValues(alpha: (_night ? 0.16 : 0.34) * clear),
          warm.withValues(alpha: 0),
        ]),
    );
    if (_night) return;
    // One turn of the rays in two minutes, as in Aero.
    final path = Path();
    final turn = _s * 2 * math.pi / 120;
    for (var i = 0; i < 12; i++) {
      final a = turn + i * math.pi / 6;
      final half = 0.045 + 0.02 * (i % 3);
      const reach = 300.0;
      path
        ..moveTo(sun.dx, sun.dy)
        ..lineTo(sun.dx + reach * math.cos(a - half), sun.dy + reach * math.sin(a - half))
        ..lineTo(sun.dx + reach * math.cos(a + half), sun.dy + reach * math.sin(a + half))
        ..close();
    }
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.radial(sun, 300, [
          Colors.white.withValues(alpha: 0.20 * clear),
          Colors.white.withValues(alpha: 0),
        ]),
    );
  }

  void _stars(Canvas canvas, double clear) {
    for (var i = 0; i < 46; i++) {
      final x = 1200 * _hash(i * 1.7), y = 300 * _hash(i * 3.1 + 5);
      final a = (0.35 + 0.65 * math.sin(_s * (0.7 + _hash(i * 7.7)) + i)).clamp(0.0, 1.0) * clear;
      canvas.drawCircle(
        Offset(x, y),
        0.8 + 0.9 * _hash(i * 5.3),
        Paint()..color = Colors.white.withValues(alpha: 0.9 * a),
      );
    }
  }

  void _clouds(Canvas canvas, Rect box) {
    void strip(String name, double speed, double top, double height, double width, double opacity) {
      if (opacity <= 0.01) return;
      final offset = stripOffset(_s, speed, width);
      final paint = _paint(opacity);
      for (final x in stripPlaces(offset: offset + 40, strip: width, view: 1240)) {
        _picture(canvas, name, Rect.fromLTWH(x, top, width, height), paint);
      }
    }

    // The far row is smaller and slower than the near one.
    strip('cloud_${phase.name}', 3.2, 196, 212, 848, 0.8);
    strip('cloud_${phase.name}', 6.5, 0, 400, 1600, 1);
    strip(
      'overcast_${_night ? 'night' : 'day'}',
      8,
      math.min(box.top, 0) - 20,
      420 - math.min(box.top, 0),
      1600,
      sky.clouds * 0.92,
    );
  }

  void _windmills(Canvas canvas) {
    final pale = _night ? const Color(0xFF9FB6D6) : const Color(0xFFF7FAFC);
    final grey = Color.lerp(pale, const Color(0xFF9AA6B0), 0.55 * sky.clouds)!;
    for (final (hub, blade, time) in _turbines) {
      final tower = Path()
        ..moveTo(hub.dx - blade * 0.025, hub.dy)
        ..lineTo(hub.dx + blade * 0.025, hub.dy)
        ..lineTo(hub.dx + blade * 0.05, 408)
        ..lineTo(hub.dx - blade * 0.05, 408)
        ..close();
      final color = grey.withValues(alpha: 0.72 + blade / 160);
      canvas
        ..drawPath(tower, Paint()..color = color)
        ..save()
        ..translate(hub.dx, hub.dy)
        ..rotate(_s * 2 * math.pi / time + hub.dx);
      for (var i = 0; i < 3; i++) {
        canvas
          ..drawPath(
            Path()
              ..moveTo(-blade * 0.018, 0)
              ..quadraticBezierTo(-blade * 0.075, -blade * 0.24, -blade * 0.008, -blade)
              ..lineTo(blade * 0.012, -blade)
              ..quadraticBezierTo(blade * 0.03, -blade * 0.4, blade * 0.03, 0)
              ..close(),
            Paint()..color = color,
          )
          ..rotate(2 * math.pi / 3);
      }
      canvas
        ..drawCircle(Offset.zero, blade * 0.055, Paint()..color = color)
        ..restore();
    }
  }

  /// Two frames of the lake melt into each other while the rows sway; near
  /// rows sway wider.
  void _water(Canvas canvas) {
    final mix = 0.5 + 0.5 * math.sin(_s * 0.9);
    _waterFrame(canvas, 'water_a_${phase.name}', 1);
    _waterFrame(canvas, 'water_b_${phase.name}', mix);
    if (sky.clouds > 0.5 && sky.rain < 0.5) return;
    // Sun glints on the open water.
    final glint = Paint()..color = Colors.white.withValues(alpha: _night ? 0.35 : 0.75);
    for (var i = 0; i < 22; i++) {
      final a = math.sin(_s * (0.8 + _hash(i * 2.3)) + i * 1.9);
      if (a < 0.35 || sky.rain > 0.5) continue;
      final y = 424 + 110 * _hash(i * 4.1);
      final x = 600 + (y - 380) * 1.5 * (_hash(i * 6.7) - 0.35);
      final w = (2 + (y - 420) * 0.05) * a;
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: w * 2.4, height: w * 0.5), glint);
    }
  }

  void _waterFrame(Canvas canvas, String name, double opacity) {
    final image = plates['$_dir/$name.webp'];
    if (image == null || opacity <= 0.01) return;
    const rows = 48;
    // Past the picture's end the water is its own reflection.
    const top = 400.0, height = 240.0, reach = 1.35;
    final positions = Float32List((rows + 1) * 4);
    final places = Float32List((rows + 1) * 4);
    final kx = image.width / 1200, ky = image.height / height;
    for (var i = 0; i <= rows; i++) {
      final v = reach * i / rows;
      // Rows are denser near the horizon, where the waves are thin.
      final y = height * v * v;
      final near = v * v;
      final shift = (0.4 + 7 * near) * math.sin(i * 0.9 - _s * 1.5) + (0.2 + 4 * near) * math.sin(i * 0.37 + _s * 0.8);
      positions
        ..[i * 4] = 0
        ..[i * 4 + 1] = top + y
        ..[i * 4 + 2] = 1200
        ..[i * 4 + 3] = top + y;
      places
        ..[i * 4] = shift * kx
        ..[i * 4 + 1] = y * ky
        ..[i * 4 + 2] = (1200 + shift) * kx
        ..[i * 4 + 3] = y * ky;
    }
    final mesh = ui.Vertices.raw(ui.VertexMode.triangleStrip, positions, textureCoordinates: places);
    canvas.drawVertices(
      mesh,
      BlendMode.srcOver,
      _paint(opacity, 0.7)
        ..shader = ImageShader(
          image,
          TileMode.mirror,
          TileMode.mirror,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.medium,
        ),
    );
    mesh.dispose();
  }

  void _mist(Canvas canvas, Rect box) {
    if (sky.mist < 0.02) return;
    final pale = _night ? const Color(0xFF6E8FC0) : const Color(0xFFF2F8FC);
    for (var i = 0; i < 3; i++) {
      final x = 600 + 260 * math.sin(_s * (0.10 + 0.03 * i) + i * 2.1);
      final rect = Rect.fromCenter(center: Offset(x, 372 + i * 42), width: 1500, height: 170);
      canvas
        ..save()
        ..translate(rect.center.dx, rect.center.dy)
        ..scale(rect.width / 2, rect.height / 2)
        ..drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, 1, [
              pale.withValues(alpha: 0.52 * sky.mist),
              pale.withValues(alpha: 0),
            ]),
        )
        ..restore();
    }
  }

  void _smallBalls(Canvas canvas) {
    for (var i = 0; i < _balls.length; i++) {
      final (at, side, lift, time) = _balls[i];
      final centre = at + Offset(2 * math.sin(_s * 0.5 + i * 2), lift * math.sin(_s * 2 * math.pi / time + i * 1.3));
      _picture(
        canvas,
        'ball${i}_${phase.name}',
        Rect.fromCenter(center: centre, width: side, height: side),
        _paint(1, 0.4),
      );
      if (i != 0) continue;
      _fishInOrb(canvas, centre, side * 0.5);
    }
  }

  /// Glossy 3D Frutiger Aero clownfish swimming *inside* the glass water orb,
  /// with curved glass dome refraction drawn over it (zero blur / saveLayer).
  void _fishInOrb(Canvas canvas, Offset centre, double orbR) {
    final t = _s * 0.62 + 0.9;
    final heading = (math.cos(t) * 3.4).clamp(-1.0, 1.0);
    final turnX = heading.abs() < 0.16 ? 0.16 * (heading < 0 ? -1 : 1) : heading;
    final wag = math.sin(_s * 6.4);
    final fishAt = Offset(centre.dx + 7.5 * math.sin(t), centre.dy + 2.0 * math.sin(_s * 1.7));

    // Phase-aware 3D shading palette so the fish responds to time of day.
    final (Color topLit, Color midBody, Color bellyDark, Color stripeTop, Color stripeBot) = switch (phase) {
      AeroPhase.night => (
        const Color(0xFFFFCA6A),
        const Color(0xFFD67222),
        const Color(0xFF6B2B08),
        const Color(0xFFD2E4F8),
        const Color(0xFF6E89AA),
      ),
      AeroPhase.evening => (
        const Color(0xFFFFEA8A),
        const Color(0xFFFF8624),
        const Color(0xFFB0340A),
        const Color(0xFFFFF5E2),
        const Color(0xFFD9B290),
      ),
      AeroPhase.morning => (
        const Color(0xFFFFF2A4),
        const Color(0xFFFF9A2E),
        const Color(0xFFC44B0E),
        const Color(0xFFFFFFFF),
        const Color(0xFFD6DCE8),
      ),
      AeroPhase.day => (
        const Color(0xFFFFF39C),
        const Color(0xFFFF961E),
        const Color(0xFFC4460A),
        const Color(0xFFFFFFFF),
        const Color(0xFFCFE2F2),
      ),
    };

    // Clip to the inner glass cavity so the fish always stays inside the sphere.
    final innerClip = Path()..addOval(Rect.fromCircle(center: centre, radius: orbR * 0.89));
    canvas
      ..save()
      ..clipPath(innerClip);

    // Subtle soft shadow of the fish cast onto the lower curved water wall.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(fishAt.dx, centre.dy + orbR * 0.52), width: 32, height: 8),
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(fishAt.dx, centre.dy + orbR * 0.52),
          16,
          [
            _shadowTint.withValues(alpha: _night ? 0.22 : 0.16),
            _shadowTint.withValues(alpha: 0),
          ],
        ),
    );

    canvas
      ..save()
      ..translate(fishAt.dx, fishAt.dy)
      ..rotate(0.055 * math.sin(_s * 1.3))
      ..scale(turnX, 1);

    // 1. Translucent fanned caudal (tail) fin with live swimming wag.
    final tailWag = wag * 2.8;
    final tailPath = Path()
      ..moveTo(-13.5, 0)
      ..cubicTo(-19, -5.5, -24.5, -10.5 + tailWag * 0.6, -25.5, -9.2 + tailWag)
      ..quadraticBezierTo(-22.2, tailWag * 0.35, -25.2, 9.4 + tailWag)
      ..cubicTo(-24.2, 10.6 + tailWag * 0.6, -18.8, 5.4, -13.5, 0)
      ..close();
    canvas.drawPath(
      tailPath,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-13, -8),
          const Offset(-26, 8),
          [
            midBody.withValues(alpha: 0.92),
            topLit.withValues(alpha: 0.72),
            midBody.withValues(alpha: 0.42),
          ],
          const [0.0, 0.55, 1.0],
        ),
    );

    // 2. Translucent dorsal (top) and ventral (bottom) fins.
    final dorsalPath = Path()
      ..moveTo(-9.5, -7.2)
      ..cubicTo(-6.5, -14.8, 3.8, -15.2, 7.6, -8.2)
      ..close();
    canvas.drawPath(
      dorsalPath,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, -15),
          const Offset(0, -7),
          [
            topLit.withValues(alpha: 0.58),
            midBody.withValues(alpha: 0.92),
          ],
        ),
    );

    final ventralPath = Path()
      ..moveTo(-6.5, 7.6)
      ..cubicTo(-4.0, 13.0, 2.2, 12.8, 4.6, 8.2)
      ..close();
    canvas.drawPath(
      ventralPath,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 8),
          const Offset(0, 13),
          [
            bellyDark.withValues(alpha: 0.85),
            midBody.withValues(alpha: 0.45),
          ],
        ),
    );

    // 3. Volumetric 3D body silhouette.
    final bodyPath = Path()
      ..moveTo(18.5, 0.3)
      ..cubicTo(18.0, -7.2, 8.8, -11.4, -1.2, -10.2)
      ..cubicTo(-8.8, -9.2, -13.5, -4.6, -15.2, 0)
      ..cubicTo(-13.5, 4.8, -8.8, 9.6, -1.2, 10.4)
      ..cubicTo(8.8, 11.4, 18.0, 7.4, 18.5, 0.3)
      ..close();

    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(3.5, -5.2),
          22.0,
          [topLit, midBody, bellyDark],
          const [0.0, 0.54, 1.0],
        ),
    );

    // 4. Curved 3D pearl stripes clipped to the body so they wrap cleanly.
    canvas
      ..save()
      ..clipPath(bodyPath);
    final stripePaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, -11),
        const Offset(0, 11),
        [stripeTop.withValues(alpha: 0.95), stripeTop.withValues(alpha: 0.88), stripeBot.withValues(alpha: 0.78)],
        const [0.0, 0.55, 1.0],
      );
    for (final (double x, double w, double curve) in const [(4.8, 4.4, 2.6), (-5.2, 4.0, 2.2)]) {
      final band = Path()
        ..moveTo(x - w * 0.5, -12)
        ..quadraticBezierTo(x - w * 0.5 - curve, 0, x - w * 0.5, 12)
        ..lineTo(x + w * 0.5, 12)
        ..quadraticBezierTo(x + w * 0.5 - curve, 0, x + w * 0.5, -12)
        ..close();
      canvas.drawPath(band, stripePaint);
    }

    // Glossy wet Frutiger Aero specular highlight along the fish's upper back.
    canvas.drawOval(
      const Rect.fromLTRB(-7.5, -9.4, 13.5, -2.0),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          const Offset(2, -9.4),
          const Offset(2, -2.0),
          [
            Colors.white.withValues(alpha: _night ? 0.34 : 0.62),
            Colors.white.withValues(alpha: 0),
          ],
        ),
    );

    // Subtle cool aquatic bounce light along the fish's lower belly curve.
    canvas.drawOval(
      const Rect.fromLTRB(-8.0, 4.8, 12.0, 10.8),
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(
          const Offset(2, 10.8),
          const Offset(2, 4.8),
          [
            const Color(0xFF7BE8FF).withValues(alpha: _night ? 0.16 : 0.28),
            const Color(0x007BE8FF),
          ],
        ),
    );
    canvas.restore();

    // 5. Animated translucent side pectoral fin.
    final finTilt = 0.22 * math.sin(_s * 5.2 + 0.8);
    canvas
      ..save()
      ..translate(1.2, 2.6)
      ..rotate(finTilt);
    final pecPath = Path()
      ..moveTo(0, 0)
      ..cubicTo(-5.8, -1.2, -9.2, 3.0, -7.2, 6.2)
      ..cubicTo(-4.4, 7.2, -0.6, 4.2, 0, 0)
      ..close();
    canvas
      ..drawPath(
        pecPath,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(-8, 6),
            [
              topLit.withValues(alpha: 0.78),
              midBody.withValues(alpha: 0.36),
            ],
          ),
      )
      ..restore();

    // 6. Glossy 3D eye (socket rim, amber iris, obsidian pupil, dual catchlights).
    const eyeAt = Offset(11.8, -1.6);
    canvas
      ..drawCircle(eyeAt, 3.1, Paint()..color = const Color(0xFF421A06).withValues(alpha: 0.55))
      ..drawCircle(
        eyeAt,
        2.7,
        Paint()
          ..shader = ui.Gradient.radial(
            eyeAt + const Offset(-0.5, -0.5),
            2.7,
            const [Color(0xFFFFE599), Color(0xFFD08020), Color(0xFF3E1C06)],
            const [0.0, 0.55, 1.0],
          ),
      )
      ..drawCircle(eyeAt + const Offset(0.3, 0.1), 1.65, Paint()..color = const Color(0xFF0A1018))
      ..drawCircle(eyeAt + const Offset(-0.7, -0.9), 0.9, Paint()..color = Colors.white)
      ..drawCircle(eyeAt + const Offset(0.8, 0.9), 0.42, Paint()..color = Colors.white.withValues(alpha: 0.6));

    canvas.restore();

    // Tiny glistening air bubbles rising near the fish inside the orb.
    for (var b = 0; b < 2; b++) {
      final v = (_s * (0.28 + b * 0.11) + b * 0.47) % 1.0;
      final bx = fishAt.dx + (heading >= 0 ? 11 : -11) + 2.5 * math.sin(_s * 3 + b * 2.1);
      final by = fishAt.dy - 4 - v * 20;
      final br = 1.4 + b * 0.7;
      final ba = math.sin(v * math.pi) * 0.75;
      canvas
        ..drawCircle(Offset(bx, by), br, Paint()..color = Colors.white.withValues(alpha: 0.22 * ba))
        ..drawCircle(
          Offset(bx, by),
          br,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.6
            ..color = Colors.white.withValues(alpha: 0.75 * ba),
        );
    }

    // 7. Curved front glass dome reflection & aqua rim bounce OVER the fish
    // so it visibly lives inside the 3D water sphere.
    final domeHighlight = Offset(centre.dx - orbR * 0.26, centre.dy - orbR * 0.42);
    canvas
      ..save()
      ..translate(domeHighlight.dx, domeHighlight.dy)
      ..rotate(-0.42)
      ..scale(orbR * 0.52, orbR * 0.22)
      ..drawCircle(
        Offset.zero,
        1.0,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset.zero,
            1.0,
            [
              Colors.white.withValues(alpha: _night ? 0.26 : 0.48),
              Colors.white.withValues(alpha: _night ? 0.08 : 0.16),
              Colors.white.withValues(alpha: 0),
            ],
            const [0.0, 0.55, 1.0],
          ),
      )
      ..restore();

    // Soft glass Fresnel rim glow around the orb interior.
    canvas.drawCircle(
      centre,
      orbR * 0.88,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          centre,
          orbR * 0.88,
          [
            Colors.transparent,
            Colors.transparent,
            (_night ? const Color(0xFF7CC4FF) : const Color(0xFFD8F6FF)).withValues(alpha: _night ? 0.14 : 0.24),
          ],
          const [0.0, 0.72, 1.0],
        ),
    );
    canvas.restore();
  }

  void _bubble(Canvas canvas, Offset light) {
    final centre = Offset(600 + 2.5 * math.sin(_s * 0.43), 214 + 4 * math.sin(_s * 2 * math.pi / 7));
    final pulse = tapPulse();
    if (pulse > 0.005) {
      // Gentle elastic glass-bubble squish & pop on tap.
      final bounce = 1.0 - 0.045 * math.sin(pulse * math.pi * 1.6) * pulse;
      canvas
        ..save()
        ..translate(centre.dx, centre.dy - 12.5)
        ..scale(bounce, 2.0 - bounce)
        ..translate(-centre.dx, -(centre.dy - 12.5));
    }
    final frame = Rect.fromCenter(center: centre, width: 268, height: 268);
    _picture(canvas, 'bubble_${phase.name}', frame.inflate(16), _paint(1, 0.3));

    final shadowDx = ((centre.dx - light.dx) * 0.045).clamp(-10.0, 10.0);
    final clear = (1 - 0.6 * sky.clouds).clamp(0.25, 1.0);

    void cat(String name, double opacity) {
      if (opacity <= 0.01) return;
      final rect = aeroCats[name]!.shift(frame.topLeft);
      // Ground Marsik on the grass island with a soft directional + contact shadow.
      SceneLight.drawSoftDirectionalShadow(
        canvas,
        center: Offset(rect.center.dx, rect.bottom - 5),
        width: rect.width * 0.78,
        height: 14,
        offset: Offset(shadowDx, 2.2),
        color: _shadowTint,
        opacity: (_night ? 0.26 : 0.32) * clear * opacity,
        contactOpacity: 0.34 * opacity,
      );
      final asleep = name == 'off';
      final breath = math.sin(_s * 2 * math.pi / (asleep ? 4.6 : 3.4));
      final up = 1 + (asleep ? 0.018 : 0.011) * breath;
      canvas
        ..save()
        ..translate(rect.center.dx, rect.bottom)
        ..scale(1 - (up - 1) * 0.4, up)
        ..translate(-rect.center.dx, -rect.bottom);
      final image = plates[_cat(name, phase)];
      if (image != null) {
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          rect,
          _paint(opacity, 0),
        );
      }
      canvas.restore();
    }

    if (pose.mix < 1) cat(pose.from, 1 - pose.mix);
    cat(pose.to, pose.mix);

    // Exact outer rim of `bubble_*.webp` inside the 300x300 frame (max error 0.5 u).
    final rimCentre = centre + const Offset(0, -12.5);
    const rimRx = 131.5;
    const rimRy = 141.5;

    // Subtle directional rim backlight on the sun/moon-facing edge of the bubble.
    if (clear > 0.08) {
      final toLight = light - rimCentre;
      final rimAngle = math.atan2(toLight.dy, toLight.dx);
      final rimOrigin = rimCentre + Offset(math.cos(rimAngle) * rimRx * 0.86, math.sin(rimAngle) * rimRy * 0.86);
      canvas.drawCircle(
        rimOrigin,
        44,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            rimOrigin,
            44,
            [
              _lightTint.withValues(alpha: (_night ? 0.14 : 0.22) * clear),
              _lightTint.withValues(alpha: 0),
            ],
          ),
      );
    }

    // The rim turns red when the link drops, green when it holds.
    final link = pose.to == 'on' ? 1.0 : 0.0;
    final tint = Color.lerp(const Color(0xFF4FE6C0), const Color(0xFFFF4A3A), sky.rain)!;
    final glow = math.max(sky.rain * (0.55 + 0.12 * math.sin(_s * 1.5)), link * (_night ? 0.45 : 0.12) * pose.mix);
    if (glow > 0.02) {
      canvas
        ..save()
        ..translate(rimCentre.dx, rimCentre.dy)
        ..scale(rimRx + 1.5, rimRy + 1.5)
        ..drawCircle(
          Offset.zero,
          1.0,
          Paint()
            ..shader = ui.Gradient.radial(
              Offset.zero,
              1.0,
              [
                tint.withValues(alpha: 0),
                tint.withValues(alpha: 0.10 * glow),
                tint.withValues(alpha: glow),
                tint.withValues(alpha: 0.2 * glow),
              ],
              const [0, 0.80, 0.96, 1],
            ),
        )
        ..restore();
    }

    // A soft glare runs round the rim.
    final turn = _s * 2 * math.pi / 18;
    canvas.drawOval(
      Rect.fromCenter(center: rimCentre, width: (rimRx - 1.5) * 2, height: (rimRy - 1.5) * 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = ui.Gradient.sweep(
          rimCentre,
          const [
            Color(0x00FFFFFF),
            Color(0xB3FFFFFF),
            Color(0x00FFFFFF),
            Color(0x00FFFFFF),
            Color(0x66BFFFF0),
            Color(0x00FFFFFF),
          ],
          const [0, 0.09, 0.2, 0.5, 0.6, 0.7],
          TileMode.clamp,
          0,
          2 * math.pi,
          _turned(rimCentre, turn),
        ),
    );
    if (pulse > 0.005) {
      canvas.restore();
    }
  }

  static Float64List _turned(Offset centre, double angle) =>
      (Matrix4.translationValues(centre.dx, centre.dy, 0)
            ..rotateZ(angle)
            ..multiply(Matrix4.translationValues(-centre.dx, -centre.dy, 0)))
          .storage;

  /// Bubbles that rise from the lake, butterflies by day, fireflies at night.
  void _floating(Canvas canvas) {
    for (var i = 0; i < 12; i++) {
      final time = 9 + 6 * _hash(i * 3.7);
      final v = (_s / time + _hash(i * 1.3)) % 1;
      final x = 380 + 440 * _hash(i * 9.1) + 10 * math.sin(_s * 0.8 + i);
      final y = 560 - 520 * v;
      final r = (2 + 4 * _hash(i * 5.9)) * (0.6 + 0.4 * v);
      final a = math.sin(v * math.pi) * (1 - 0.6 * sky.rain);
      canvas
        ..drawCircle(Offset(x, y), r, Paint()..color = Colors.white.withValues(alpha: 0.12 * a))
        ..drawCircle(
          Offset(x, y),
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8
            ..color = Colors.white.withValues(alpha: 0.7 * a),
        )
        ..drawCircle(
          Offset(x - r * 0.35, y - r * 0.4),
          r * 0.2,
          Paint()..color = Colors.white.withValues(alpha: 0.9 * a),
        );
    }
    final show = 1 - sky.rain;
    if (show < 0.05) return;
    if (_night) {
      for (var i = 0; i < 9; i++) {
        final at = Offset(
          600 + (120 + 40.0 * (i % 3)) * math.sin(_s * (0.21 + 0.04 * i) + i * 2.4),
          480 + 40 * math.sin(_s * (0.37 + 0.03 * i) + i * 1.1) + 5 * math.sin(_s * 2.3 + i),
        );
        final a = (0.4 + 0.6 * math.sin(_s * 1.4 + i * 1.7)).clamp(0.0, 1.0) * show;
        canvas.drawCircle(
          at,
          9,
          Paint()
            ..shader = ui.Gradient.radial(at, 9, [
              const Color(0xFFF4FF9A).withValues(alpha: 0.85 * a),
              const Color(0x00D8FF60),
            ]),
        );
      }

      return;
    }

    _butterflies(canvas, show);
  }

  /// Two iridescent butterflies ported from Aero 1 and adapted for Aero 2:
  /// blue morphos by day/morning, warm monarchs in the evening light.
  void _butterflies(Canvas canvas, double show) {
    final evening = phase == AeroPhase.evening;
    final morning = phase == AeroPhase.morning;
    final palettes = evening
        ? const [
            [Color(0xFFFFD884), Color(0xFFFF8A2E), Color(0xFF5A2A0A)],
            [Color(0xFFFFE59E), Color(0xFFF56C2A), Color(0xFF4A1D08)],
          ]
        : morning
        ? const [
            [Color(0xFFD6F9FF), Color(0xFF3DA2F8), Color(0xFF10489A)],
            [Color(0xFFFFF0B0), Color(0xFFFF9B38), Color(0xFF6B320C)],
          ]
        : const [
            [Color(0xFFB8F4FF), Color(0xFF2A8BF0), Color(0xFF0B3D91)],
            [Color(0xFFC4FFF4), Color(0xFF1FB5E6), Color(0xFF0A4E74)],
          ];

    const specs = [
      // (centerX, centerY, swayX, swayY, period, size, shift)
      (492.0, 444.0, 86.0, 26.0, 17.0, 13.5, 0.0),
      (704.0, 466.0, 78.0, 22.0, 23.0, 11.2, 0.62),
    ];

    for (var i = 0; i < specs.length; i++) {
      final (bx, by, sx, sy, period, r, shift) = specs[i];
      final wing = palettes[i].map((c) => c.withValues(alpha: show)).toList();
      final t = _s / period + shift;
      final at = Offset(
        bx + math.sin(t * 2 * math.pi) * sx,
        by + math.sin(t * 2 * math.pi * 1.7) * sy - math.sin(_s * 3.0 + shift * 9).abs() * 5.5,
      );
      final heading = math.cos(t * 2 * math.pi);
      final flap = 0.24 + 0.76 * math.sin(_s * 11.0 + shift * 5).abs();
      final pitch = 0.08 * math.sin(_s * 11.0 + shift * 5);

      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(heading * 0.28 + pitch);

      // Soft sunlit halo behind the fluttering wings (zero blur).
      canvas.drawCircle(
        Offset.zero,
        r * 1.45,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            Offset.zero,
            r * 1.45,
            [
              wing[0].withValues(alpha: 0.22 * show),
              wing[0].withValues(alpha: 0),
            ],
          ),
      );

      for (final side in const [-1.0, 1.0]) {
        canvas
          ..save()
          ..scale(side * flap, 1.0);

        // Sculpted forewing (upper) & hindwing (lower) with Aero 1 iridescent gradient.
        final forewing = Path()
          ..moveTo(0, -r * 0.12)
          ..cubicTo(r * 0.35, -r * 0.96, r * 1.22, -r * 1.05, r * 1.18, -r * 0.32)
          ..cubicTo(r * 1.12, r * 0.06, r * 0.52, r * 0.14, 0, r * 0.05)
          ..close();
        final hindwing = Path()
          ..moveTo(0, r * 0.02)
          ..cubicTo(r * 0.48, -r * 0.02, r * 0.90, r * 0.22, r * 0.72, r * 0.64)
          ..cubicTo(r * 0.52, r * 0.86, r * 0.12, r * 0.68, 0, r * 0.32)
          ..close();

        final foreRect = Rect.fromLTWH(0, -r * 1.0, r * 1.2, r * 1.15);
        final hindRect = Rect.fromLTWH(0, -r * 0.04, r * 0.85, r * 0.82);

        canvas
          ..drawPath(
            forewing,
            Paint()..shader = ui.Gradient.radial(foreRect.centerLeft, foreRect.width, wing, const [0.0, 0.56, 1.0]),
          )
          ..drawPath(
            hindwing,
            Paint()..shader = ui.Gradient.radial(hindRect.centerLeft, hindRect.width, wing, const [0.0, 0.54, 1.0]),
          )
          // Glossy Frutiger Aero iridescent highlight across the upper forewing.
          ..drawOval(
            Rect.fromLTWH(r * 0.18, -r * 0.76, r * 0.62, r * 0.28),
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.linear(
                Offset(r * 0.2, -r * 0.76),
                Offset(r * 0.75, -r * 0.44),
                [
                  Colors.white.withValues(alpha: 0.58 * show),
                  Colors.white.withValues(alpha: 0),
                ],
              ),
          )
          // Tiny pearl margin dots near the dark wingtip.
          ..drawCircle(
            Offset(r * 0.92, -r * 0.48),
            r * 0.065,
            Paint()..color = Colors.white.withValues(alpha: 0.72 * show),
          )
          ..drawCircle(
            Offset(r * 0.96, -r * 0.30),
            r * 0.05,
            Paint()..color = Colors.white.withValues(alpha: 0.55 * show),
          )
          ..restore();
      }

      // Tapered glossy body + delicate curved antennae.
      final bodyColor = const Color(0xFF1A1A2A).withValues(alpha: show);
      final antennaPaint = Paint()
        ..color = bodyColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = (r * 0.06).clamp(0.6, 1.1)
        ..strokeCap = StrokeCap.round;
      for (final side in const [-1.0, 1.0]) {
        canvas.drawPath(
          Path()
            ..moveTo(side * r * 0.04, -r * 0.44)
            ..quadraticBezierTo(side * r * 0.16, -r * 0.78, side * r * 0.28, -r * 0.84),
          antennaPaint,
        );
      }
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: r * 0.16, height: r * 0.95),
            Radius.circular(r),
          ),
          Paint()..color = bodyColor,
        )
        ..drawCircle(
          Offset(0, -r * 0.44),
          r * 0.11,
          Paint()..color = bodyColor,
        )
        ..restore();
    }
  }

  void _rain(Canvas canvas, Rect box) {
    final drops = Float32List(110 * 4);
    final height = box.height + 60;
    for (var i = 0; i < 110; i++) {
      final fall = 420 + 260 * _hash(i * 2.9);
      final y = box.top - 30 + (_hash(i * 8.3) * height + _s * fall) % height;
      final x = box.left - 40 + (box.width + 90) * _hash(i * 4.7) - (y - box.top) * 0.06;
      final length = 13 + 9 * _hash(i * 6.1);
      drops
        ..[i * 4] = x
        ..[i * 4 + 1] = y
        ..[i * 4 + 2] = x - length * 0.06
        ..[i * 4 + 3] = y + length;
    }
    canvas.drawRawPoints(
      ui.PointMode.lines,
      drops,
      Paint()
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round
        ..color = (_night ? const Color(0xFFBFD6F2) : Colors.white).withValues(alpha: 0.5 * sky.rain),
    );
  }

  /// Lush procedural curved meadow grass (zero bitmaps, 3 batched GPU paths)
  /// swaying in rolling gusts synchronized with [_waterRipples] via [_windAt].
  void _grass(Canvas canvas, Rect box) {
    // Phase-accurate lush Frutiger Aero meadow palettes.
    final (Color bankTop, Color bankBot, Color backTop, Color backBot, Color frontTop, Color frontBot) = switch (phase) {
      AeroPhase.morning => (
        const Color(0xFFB4F066),
        const Color(0xFF3E8C2E),
        const Color(0xFF7ED848),
        const Color(0xFF1F6622),
        const Color(0xFFCCFA6E),
        const Color(0xFF2D8526),
      ),
      AeroPhase.day => (
        const Color(0xFFA8F04A),
        const Color(0xFF2D8E22),
        const Color(0xFF62C834),
        const Color(0xFF165F1E),
        const Color(0xFFBAF74A),
        const Color(0xFF25851E),
      ),
      AeroPhase.evening => (
        const Color(0xFFE0BA52),
        const Color(0xFF4A6620),
        const Color(0xFFA69630),
        const Color(0xFF2C4216),
        const Color(0xFFF0C65A),
        const Color(0xFF3D5E1A),
      ),
      AeroPhase.night => (
        const Color(0xFF4A9E7E),
        const Color(0xFF0E3830),
        const Color(0xFF276E5A),
        const Color(0xFF082422),
        const Color(0xFF4EB88E),
        const Color(0xFF0E3A2F),
      ),
    };

    void addBlade(Path path, double bx, double by, double h, double halfW, double lean) {
      final tipX = bx + lean;
      final tipY = by - h;
      // Graceful curved blade (stiffer near root, bends smoothly toward tip).
      final midX = bx + lean * 0.28;
      final midY = by - h * 0.56;
      path
        ..moveTo(bx - halfW, by)
        ..quadraticBezierTo(midX - halfW * 0.38, midY, tipX, tipY)
        ..quadraticBezierTo(midX + halfW * 0.38, midY, bx + halfW, by)
        ..close();
    }

    final leftBound = box.left - 36;
    final rightBound = box.right + 36;
    final span = math.max(rightBound - leftBound, 420.0);
    final meadowBase = box.bottom + 10;

    // 1. Deep meadow background row (soft tall blades visible through and beside the frosted card).
    final deepPath = Path();
    final deepParallax = clock.tilt.dx * 11;
    const deepCount = 58;
    for (var i = 0; i < deepCount; i++) {
      final u = i / (deepCount - 1);
      final bx = leftBound + u * span + (_hash(i * 4.3 + 7) - 0.5) * 16 + deepParallax;
      final edgeLift = math.pow((u - 0.5).abs() * 2.0, 1.35).toDouble();
      final h = (145.0 + 95.0 * _hash(i * 6.7 + 1)) * (0.82 + 0.58 * edgeLift);
      final w = 6.0 + 4.2 * _hash(i * 2.9 + 5);
      final wind = _windAt(bx);
      final natural = (_hash(i * 9.1 + 2) - 0.34) * 28.0;
      final lean = natural + wind * h * 0.20 + 5.5 * math.sin(_s * 1.65 + i * 0.9);
      addBlade(deepPath, bx, meadowBase, h, w, lean);
    }
    canvas.drawPath(
      deepPath,
      _paint(0.90, _ground)
        ..shader = ui.Gradient.linear(
          Offset(0, meadowBase - 290),
          Offset(0, meadowBase),
          [bankTop, bankBot],
        ),
    );

    // 2. Mid lush emerald grass layer.
    final backPath = Path();
    final backParallax = clock.tilt.dx * 16;
    const backCount = 68;
    for (var i = 0; i < backCount; i++) {
      final u = i / (backCount - 1);
      final bx = leftBound + u * span + (_hash(i * 3.1) - 0.5) * 14 + backParallax;
      final edgeLift = math.pow((u - 0.5).abs() * 2.0, 1.3).toDouble();
      final h = (118.0 + 82.0 * _hash(i * 7.3)) * (0.78 + 0.54 * edgeLift);
      final w = 5.4 + 3.8 * _hash(i * 2.7);
      final wind = _windAt(bx);
      final natural = (_hash(i * 9.7) - 0.32) * 26.0;
      final lean = natural + wind * h * 0.23 + 5.0 * math.sin(_s * 1.90 + i * 1.1);
      addBlade(backPath, bx, meadowBase, h, w, lean);
    }
    canvas.drawPath(
      backPath,
      _paint(0.96, _ground)
        ..shader = ui.Gradient.linear(
          Offset(0, meadowBase - 240),
          Offset(0, meadowBase),
          [backTop, backBot],
        ),
    );

    // 3. Front sunlit lime-emerald blades (crisp tips, strongest parallax & wind wave).
    final frontPath = Path();
    final frontParallax = clock.tilt.dx * 22;
    const frontCount = 74;
    final daisyTips = <Offset>[];
    for (var i = 0; i < frontCount; i++) {
      final u = i / (frontCount - 1);
      final bx = leftBound + u * span + (_hash(i * 5.9 + 2) - 0.5) * 14 + frontParallax;
      final edgeLift = math.pow((u - 0.5).abs() * 2.0, 1.25).toDouble();
      final h = (90.0 + 74.0 * _hash(i * 6.1 + 4)) * (0.74 + 0.58 * edgeLift);
      final w = 4.8 + 3.6 * _hash(i * 3.9 + 1);
      final wind = _windAt(bx);
      final natural = (_hash(i * 8.3 + 3) - 0.28) * 24.0;
      final lean = natural + wind * h * 0.26 + 5.5 * math.sin(_s * 2.15 + i * 1.35);
      addBlade(frontPath, bx, meadowBase, h, w, lean);

      // Place a few delicate swaying daisy blossoms on outer edge stems.
      if ((i == 6 || i == 14 || i == 59 || i == 67) && !_night) {
        daisyTips.add(Offset(bx + lean * 0.96, meadowBase - h * 0.94));
      }
    }
    canvas.drawPath(
      frontPath,
      _paint(1.0, _ground)
        ..shader = ui.Gradient.linear(
          Offset(0, meadowBase - 205),
          Offset(0, meadowBase),
          [frontTop, frontBot],
        ),
    );

    // Subtle swaying white daisies on outer meadow stems (4 flowers total, daytime/evening).
    if (daisyTips.isNotEmpty) {
      final petalPaint = Paint()..color = Colors.white.withValues(alpha: phase == AeroPhase.evening ? 0.85 : 0.94);
      final centerPaint = Paint()
        ..color = (phase == AeroPhase.evening ? const Color(0xFFFFB838) : const Color(0xFFFFD840));
      for (final tip in daisyTips) {
        for (var p = 0; p < 5; p++) {
          final a = p * 2 * math.pi / 5 + 0.3;
          canvas.drawCircle(tip + Offset(math.cos(a) * 4.4, math.sin(a) * 4.4), 3.1, petalPaint);
        }
        canvas.drawCircle(tip, 2.7, centerPaint);
      }
    }
  }

  static double _hash(double v) {
    final s = math.sin(v * 12.9898) * 43758.5453;

    return s - s.floorToDouble();
  }

  @override
  bool shouldRepaint(_Aero2Painter old) =>
      old.phase != phase ||
      old.bottomInset != bottomInset ||
      old.topInset != topInset ||
      old.clock != clock ||
      old.plates != plates;
}
