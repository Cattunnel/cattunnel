import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/scenes/scene_plates.dart';

/// The baked parts: enamel plates, keys and the board. Their corners keep
/// their size and the even middle stretches, so any text fits.
enum PlatePart {
  /// The dark board of «Купе» with its lamps.
  board(20),
  plate(22),
  buttonGo(47),
  buttonStop(47),
  keyUp(35),
  keyDown(35),
  row(23);

  /// Part of the picture, in units, that must not stretch.
  final double corner;

  const PlatePart(this.corner);

  String get _file => switch (this) {
    board => 'board',
    plate => 'plate',
    buttonGo => 'button_go',
    buttonStop => 'button_stop',
    keyUp => 'key_up',
    keyDown => 'key_down',
    row => 'row',
  };

  String asset(PlateLook look, {required bool night}) =>
      'assets/scenes/${look.name}/ui_${_file}_${night ? 'night' : 'day'}.webp';

  /// Size of the picture in units (it is stored at 2 px per unit).
  Size size(PlateLook look) => switch ((this, look)) {
    (board, _) => const Size(44, 73.5),
    (plate, PlateLook.radio) => const Size(50, 69),
    (plate, _) => const Size(48, 74.5),
    (buttonGo || buttonStop, PlateLook.radio) => const Size(64, 84),
    (buttonGo || buttonStop, _) => const Size(100, 96),
    (keyDown, PlateLook.radio) => const Size(64, 73),
    (keyUp, PlateLook.radio) => const Size(64, 75.5),
    (keyDown || keyUp, _) => const Size(76, 73.5),
    (row, PlateLook.radio) => const Size(52, 68),
    (row, _) => const Size(52, 69),
  };

  /// The stretched middle; the rest keeps its shape. The height squeezes
  /// evenly on a low plate, where the corners alone would not fit.
  Rect slice(PlateLook look) {
    final s = size(look);
    final side = (s.width - 4) / 2;
    final top = corner < s.height / 2 - 2 ? corner : s.height / 2 - 2;

    return Rect.fromLTRB(side, top, s.width - side, s.height - top);
  }
}

/// A box drawn as one of the baked parts.
class PlateBox extends StatefulWidget {
  final PlatePart part;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const PlateBox({super.key, required this.part, required this.child, this.padding = EdgeInsets.zero});

  @override
  State<PlateBox> createState() => _PlateBoxState();
}

class _PlateBoxState extends State<PlateBox> {
  final ScenePlates _plates = ScenePlates();

  PlateLook get _look => context.plateLook == PlateLook.radio ? PlateLook.radio : PlateLook.train;

  String get _asset => widget.part.asset(_look, night: context.isPlateNight);

  void _load() => _plates.want({
    _asset: (widget.part.size(_look).width * 2).round(),
  }, createLocalImageConfiguration(context));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(PlateBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.part != widget.part) _load();
  }

  @override
  void dispose() {
    _plates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _NinePainter(_plates, _asset, widget.part.size(_look), widget.part.slice(_look)),
    child: Padding(padding: widget.padding, child: widget.child),
  );
}

/// Nine-slice that shrinks the whole picture when the box is lower or
/// narrower than its corners; DecorationImage asserts there.
class _NinePainter extends CustomPainter {
  final ScenePlates plates;
  final String asset;
  final Size natural;
  final Rect slice;

  _NinePainter(this.plates, this.asset, this.natural, this.slice) : super(repaint: plates);

  @override
  void paint(Canvas canvas, Size size) {
    final image = plates[asset];
    if (image == null || size.isEmpty) return;
    final fit = [1.0, size.height / natural.height, size.width / natural.width].reduce(math.min);
    final pixel = image.width / natural.width;
    canvas
      ..save()
      ..scale(fit / pixel)
      ..drawImageNine(
        image,
        Rect.fromLTRB(slice.left * pixel, slice.top * pixel, slice.right * pixel, slice.bottom * pixel),
        Offset.zero & (size * pixel / fit),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_NinePainter old) => old.asset != asset || old.natural != natural;
}

/// A key of the panel: it goes down under the finger.
class PlateKey extends StatefulWidget {
  final PlatePart part;
  final String label;
  final VoidCallback? onTap;
  final Widget child;
  final double minHeight;
  final bool selected;

  /// Drawn instead of the baked part («Аэро 2» has glass keys).
  final Decoration? decoration;

  const PlateKey({
    super.key,
    required this.part,
    required this.label,
    required this.onTap,
    required this.child,
    this.minHeight = 62,
    this.selected = false,
    this.decoration,
  });

  @override
  State<PlateKey> createState() => _PlateKeyState();
}

class _PlateKeyState extends State<PlateKey> {
  bool _down = false;
  bool _focused = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final body = ConstrainedBox(
      constraints: BoxConstraints(minHeight: widget.minHeight),
      child: Center(heightFactor: 1, child: widget.child),
    );

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call()),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _set(true),
          onTapCancel: () => _set(false),
          onTapUp: (_) => _set(false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? 0.975 : 1,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: _focused ? Border.all(color: Theme.of(context).colorScheme.primary, width: 3) : null,
              ),
              child: widget.decoration != null
                  ? DecoratedBox(decoration: widget.decoration!, child: body)
                  : PlateBox(part: widget.part, child: body),
            ),
          ),
        ),
      ),
    );
  }
}

/// The wall behind the plates: navy lacquer or walnut, mirrored tile by tile
/// so no size shows a seam.
class PlateWall extends StatelessWidget {
  const PlateWall({super.key});

  @override
  Widget build(BuildContext context) {
    final look = context.plateLook == PlateLook.radio ? PlateLook.radio : PlateLook.train;
    final night = context.isPlateNight;

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: switch ((look, night)) {
            (PlateLook.radio, false) => const Color(0xFF8A4A20),
            (PlateLook.radio, true) => const Color(0xFF3A1E10),
            (_, false) => const Color(0xFF1B3443),
            (_, true) => const Color(0xFF14232D),
          },
          image: DecorationImage(
            image: AssetImage('assets/scenes/${look.name}/wall_${night ? 'night' : 'day'}.webp'),
            fit: BoxFit.cover,
          ),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}
