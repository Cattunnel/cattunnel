import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/common/theme/cozy_background_store.dart';
import 'package:trusttunnel/widgets/parallax/parallax_math.dart';
import 'package:trusttunnel/widgets/parallax/parallax_motion.dart';

/// Veil opacities computed against `ThemePalette.light` / `ThemePalette.dark`
/// for worst-case photo pixels (#000000 under light, #FFFFFF under dark).
/// Sub-pages (`calm`) reach AA on primary text (and secondary in dark theme);
/// the home screen uses a softer veil paired with cards behind its text blocks.
abstract final class CozyVeil {
  static const lightColor = Color(0xFFFFFFFF);
  static const darkColor = Color(0xFF11161D);

  static const double calmLightAlpha = 0.88;
  static const double calmDarkAlpha = 0.85;
  static const double homeLightAlpha = 0.62;
  static const double homeDarkAlpha = 0.60;

  static Color forTheme({required bool dark, required bool calm}) => (dark ? darkColor : lightColor).withValues(
    alpha: dark ? (calm ? calmDarkAlpha : homeDarkAlpha) : (calm ? calmLightAlpha : homeLightAlpha),
  );
}

/// The home veil as a backing behind one element (connect button, server card)
/// instead of over the whole photo. Same color and alpha as the old home veil.
class CozyVeilBacking extends StatelessWidget {
  final Widget child;
  final double radius;
  final bool circle;

  const CozyVeilBacking({super.key, required this.child, this.radius = 24, this.circle = false});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: CozyVeil.forTheme(dark: dark, calm: false),
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}

/// Whole-screen photo backdrop for the «Уютный» style.
///
/// Supports multi-layer WebP scenes (`L1..LN`) shifting by depth with phone tilt
/// plus a gentle ambient drift, and a single-layer custom photo from app storage
/// with subtle tilt and slow zoom. Respects `disableAnimations` ("reduce motion")
/// and pauses both ticker and sensor listener when the app leaves the foreground.
class CozyPhotoBackdrop extends StatefulWidget {
  final Widget child;
  final bool calm;

  const CozyPhotoBackdrop({super.key, required this.child, this.calm = true});

  @override
  State<CozyPhotoBackdrop> createState() => _CozyPhotoBackdropState();
}

class _LoadedLayer {
  final ui.Image image;
  final double depth;

  const _LoadedLayer(this.image, this.depth);
}

class _CozyPhotoBackdropState extends State<CozyPhotoBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final ParallaxMotion _motion = ParallaxMotion(vsync: this);
  List<_LoadedLayer> _layers = const [];
  Alignment _focus = Alignment.center;
  bool _singleLayerCustom = false;
  String _loadedKey = '';
  int _loadGen = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _motion.attach();
    AppearancePreferences.cozyBackgroundListenable.addListener(_syncSource);
    unawaited(_syncSource());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.updateStill(MediaQuery.of(context).disableAnimations);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _motion.syncTicker();

  String _currentKey() {
    final kind = AppearancePreferences.cozyBackgroundKind.value;
    return switch (kind) {
      CozyBackgroundKind.none => 'none',
      CozyBackgroundKind.scene => 'scene:${AppearancePreferences.cozyBackgroundScene.value}',
      CozyBackgroundKind.custom => 'custom:${AppearancePreferences.cozyBackgroundCustomVersion.value}',
    };
  }

  Future<void> _syncSource() async {
    final key = _currentKey();
    if (key == _loadedKey) return;
    _loadedKey = key;
    final gen = ++_loadGen;

    final kind = AppearancePreferences.cozyBackgroundKind.value;
    if (kind == CozyBackgroundKind.scene) {
      final scene = await CozyBackgroundStore.findScene(AppearancePreferences.cozyBackgroundScene.value);
      if (scene == null) {
        _replaceImages(const [], Alignment.center, false);
        return;
      }
      final loaded = <_LoadedLayer>[];
      try {
        for (final layer in scene.layers) {
          final data = await rootBundle.load(layer.file);
          final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
          final frame = await codec.getNextFrame();
          codec.dispose();
          loaded.add(_LoadedLayer(frame.image, layer.depth));
        }
      } on Object {
        for (final l in loaded) {
          l.image.dispose();
        }
        if (gen == _loadGen && mounted) _replaceImages(const [], Alignment.center, false);
        return;
      }
      if (gen != _loadGen || !mounted) {
        for (final l in loaded) {
          l.image.dispose();
        }
        return;
      }
      _replaceImages(loaded, scene.focus, false);
    } else if (kind == CozyBackgroundKind.custom) {
      final file = await CozyBackgroundStore.resolveCustomFile(AppearancePreferences.cozyBackgroundCustomVersion.value);
      if (file == null) {
        if (gen == _loadGen && mounted) _replaceImages(const [], Alignment.center, true);
        return;
      }
      try {
        final bytes = await file.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (gen != _loadGen || !mounted) {
          frame.image.dispose();
          return;
        }
        _replaceImages([_LoadedLayer(frame.image, 10.0)], Alignment.center, true);
      } on FileSystemException {
        if (gen == _loadGen && mounted) _replaceImages(const [], Alignment.center, true);
      } on Object {
        if (gen == _loadGen && mounted) _replaceImages(const [], Alignment.center, true);
      }
    } else {
      _replaceImages(const [], Alignment.center, false);
    }
  }

  void _replaceImages(List<_LoadedLayer> next, Alignment focus, bool singleCustom) {
    final old = _layers;
    setState(() {
      _layers = next;
      _focus = focus;
      _singleLayerCustom = singleCustom;
    });
    // Dispose old GPU images after the frame completes so nothing draws a disposed texture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final l in old) {
        l.image.dispose();
      }
    });
  }

  @override
  void dispose() {
    _loadGen++;
    AppearancePreferences.cozyBackgroundListenable.removeListener(_syncSource);
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    for (final l in _layers) {
      l.image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final veil = CozyVeil.forTheme(dark: dark, calm: widget.calm);

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: dark ? CozyVeil.darkColor : CozyVeil.lightColor),
        if (_layers.isNotEmpty)
          RepaintBoundary(
            child: ValueListenableBuilder<double>(
              valueListenable: _motion.time,
              builder: (context, time, _) => CustomPaint(
                painter: CozyPhotoPainter(
                  layers: _layers,
                  focus: _focus,
                  time: _motion.isStill ? 0 : time,
                  tilt: _motion.tilt,
                  singleLayerCustom: _singleLayerCustom,
                  still: _motion.isStill,
                  calm: widget.calm,
                ),
              ),
            ),
          ),
        // Home (not calm): the photo stays open, the veil sits only under the connect button and the server card.
        if (widget.calm) IgnorePointer(child: ColoredBox(color: veil)),
        widget.child,
      ],
    );
  }
}

/// Renders either a multi-layer parallax scene or a single custom photo layer
/// using cover scaling anchored at [focus] with overscan so shifts and slow
/// zoom never reveal any edge.
class CozyPhotoPainter extends CustomPainter {
  final List<_LoadedLayer> layers;
  final Alignment focus;
  final double time;
  final Offset tilt;
  final bool singleLayerCustom;
  final bool still;
  final bool calm;

  CozyPhotoPainter({
    required this.layers,
    required this.focus,
    required this.time,
    required this.tilt,
    required this.singleLayerCustom,
    required this.still,
    required this.calm,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || layers.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Gentle autonomous drift (works on desktop where there is no accelerometer).
    final drift = still ? Offset.zero : Offset(math.sin(time * 0.22) * 0.35, math.cos(time * 0.17) * 0.22);
    final effectiveTilt = Offset(
      (tilt.dx + drift.dx).clamp(-1.0, 1.0),
      (tilt.dy + drift.dy).clamp(-1.0, 1.0),
    );
    final customZoom = still || !singleLayerCustom
        ? 1.0
        : 1.0 + (calm ? 0.025 : 0.05) * (0.5 + 0.5 * math.sin(time * 0.18));

    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (final layer in layers) {
      final imageSize = Size(layer.image.width.toDouble(), layer.image.height.toDouble());
      final maxShift = parallaxOffset(const Offset(1, 1), layer.depth, size.width);
      final dstBase = coverRectForFocus(
        canvasSize: size,
        imageSize: imageSize,
        focus: focus,
        maxShift: maxShift,
      );
      final shift = still ? Offset.zero : parallaxOffset(effectiveTilt, layer.depth, size.width);

      canvas.save();
      if (customZoom != 1.0) {
        final center = Offset(size.width / 2, size.height / 2);
        canvas.translate(center.dx, center.dy);
        canvas.scale(customZoom, customZoom);
        canvas.translate(-center.dx, -center.dy);
      }
      canvas.translate(shift.dx, shift.dy);
      canvas.drawImageRect(layer.image, Offset.zero & imageSize, dstBase, paint);
      canvas.restore();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(CozyPhotoPainter old) =>
      old.layers != layers ||
      old.focus != focus ||
      old.time != time ||
      old.tilt != tilt ||
      old.singleLayerCustom != singleLayerCustom ||
      old.still != still ||
      old.calm != calm;
}
