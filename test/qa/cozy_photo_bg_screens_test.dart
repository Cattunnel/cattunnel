import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/assets/font_families.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/common/theme/cozy_background_store.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/widgets/cozy/cozy_photo_backdrop.dart';
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/parallax/parallax_math.dart';

/// Writes visual QA screenshots of CozyPhotoBackdrop with the pilot 4-layer
/// nature scene and a synthetic custom photo across light/dark themes and
/// phone/desktop sizes (360x800, 412x915, 1280x800, 1600x900).
const _out = 'qa/143-shots';

Future<void> _loadFonts() async {
  final loader = FontLoader(FontFamilies.roboto);
  for (final f in ['assets/fonts/roboto/Roboto-Regular.ttf', 'assets/fonts/roboto/Roboto-Medium.ttf']) {
    loader.addFont(rootBundle.load(f));
  }
  await loader.load();
}

Future<List<ui.Image>> _loadPilotLayers() async {
  final result = <ui.Image>[];
  for (final n in [1, 2, 3, 4]) {
    final bytes = File('assets/backgrounds/nature/nature_01/L$n.webp').readAsBytesSync();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    result.add(frame.image);
  }
  return result;
}

Future<ui.Image> _makeCustomImage() async {
  final canvas = img.Image(width: 960, height: 640);
  for (var y = 0; y < canvas.height; y++) {
    final t = y / canvas.height;
    final r = (45 + 150 * t).round();
    final g = (95 + 75 * (1 - t)).round();
    final b = (165 - 65 * t).round();
    for (var x = 0; x < canvas.width; x++) {
      canvas.setPixelRgb(x, y, r, g, b);
    }
  }
  img.fillCircle(canvas, x: 700, y: 200, radius: 75, color: img.ColorRgb8(255, 224, 150));
  final jpg = img.encodeJpg(canvas, quality: 88);
  final codec = await ui.instantiateImageCodec(jpg);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

class _LayerPainter extends CustomPainter {
  final List<ui.Image> images;
  final List<double> depths;
  final Alignment focus;
  final Offset tilt;

  _LayerPainter({required this.images, required this.depths, required this.focus, required this.tilt});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (var i = 0; i < images.length; i++) {
      final image = images[i];
      final imageSize = Size(image.width.toDouble(), image.height.toDouble());
      final maxShift = parallaxOffset(const Offset(1, 1), depths[i], size.width);
      final dst = coverRectForFocus(canvasSize: size, imageSize: imageSize, focus: focus, maxShift: maxShift);
      final shift = parallaxOffset(tilt, depths[i], size.width);
      canvas.save();
      canvas.translate(shift.dx, shift.dy);
      canvas.drawImageRect(image, Offset.zero & imageSize, dst, paint);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LayerPainter old) => false;
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('render Cozy photo backdrop screenshots', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    AppearancePreferences.load(prefs);
    CozyBackgroundStore.debugClearCatalogCache();
    Directory(_out).createSync(recursive: true);

    late List<ui.Image> pilot;
    late ui.Image custom;
    await tester.runAsync(() async {
      pilot = await _loadPilotLayers();
      custom = await _makeCustomImage();
    });

    const sizes = [Size(360, 800), Size(412, 915), Size(1280, 800), Size(1600, 900)];
    for (final mode in ['pilot', 'custom']) {
      if (mode == 'pilot') {
        await AppearancePreferences.setCozyBackgroundScene(prefs, 'nature_01');
      } else {
        await AppearancePreferences.setCozyBackgroundCustom(prefs, 1);
      }
      for (final dark in [false, true]) {
        final theme = AppTheme(dark ? ThemePalette.dark : ThemePalette.light).data;
        final veil = CozyVeil.forTheme(dark: dark, calm: false);
        for (final size in sizes) {
          final name = '${mode}_${dark ? 'dark' : 'light'}_${size.width.toInt()}x${size.height.toInt()}';
          await tester.binding.setSurfaceSize(size);
          await tester.pumpWidget(
            RepaintBoundary(
              key: ValueKey('shot-$name'),
              child: MaterialApp(
                locale: const Locale('ru'),
                supportedLocales: Localization.supportedLocales,
                localizationsDelegates: Localization.localizationDelegates,
                theme: theme,
                debugShowCheckedModeBanner: false,
                home: KeyedSubtree(
                  key: ValueKey('home-$name'),
                  child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _LayerPainter(
                        images: mode == 'pilot' ? pilot : [custom],
                        depths: mode == 'pilot' ? const [2, 6, 11, 17] : const [10],
                        focus: mode == 'pilot' ? const Alignment(0.2, -0.04) : Alignment.center,
                        tilt: const Offset(0.4, -0.2),
                      ),
                    ),
                    IgnorePointer(child: ColoredBox(color: veil)),
                    Scaffold(
                      backgroundColor: Colors.transparent,
                      appBar: const CustomAppBar(title: 'CatTunnel'),
                      body: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: (dark ? ThemePalette.dark : ThemePalette.light).background.withValues(
                                  alpha: 0.86,
                                ),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                                child: Column(
                                  children: [
                                    Text('Отключено', style: theme.textTheme.headlineSmall),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Нажми на Марсика, чтобы подключиться',
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: (dark ? ThemePalette.dark : ThemePalette.light).neutralDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Container(
                              width: 280,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: (dark ? ThemePalette.dark : ThemePalette.light).backgroundAdditional,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Text('Сервер: Германия', style: theme.textTheme.titleMedium),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                ),
              ),
            ),
          );
          await tester.pump();
          final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(ValueKey('shot-$name')));
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            File('$_out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
    }

    for (final l in pilot) {
      l.dispose();
    }
    custom.dispose();
    await tester.binding.setSurfaceSize(null);
  });
}
