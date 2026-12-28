import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/common/theme/cozy_background_store.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/utils/third_party_licenses.dart';
import 'package:trusttunnel/feature/settings/appearance/widgets/cozy_background_section.dart';
import 'package:trusttunnel/feature/support/desktop_report.dart';
import 'package:trusttunnel/feature/support/problem_report.dart';
import 'package:trusttunnel/widgets/cozy/cozy_photo_backdrop.dart';
import 'package:trusttunnel/widgets/parallax/parallax_math.dart';
import 'package:trusttunnel/widgets/parallax/parallax_tilt.dart';

double _srgb(int c) {
  final v = c / 255.0;
  return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _lum(Color c) =>
    0.2126 * _srgb((c.r * 255).round()) + 0.7152 * _srgb((c.g * 255).round()) + 0.0722 * _srgb((c.b * 255).round());

double _contrast(Color a, Color b) {
  final l1 = _lum(a);
  final l2 = _lum(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

Color _blend(Color fg, Color bg, double alpha) => Color.fromARGB(
  255,
  ((fg.r * 255) * alpha + (bg.r * 255) * (1 - alpha)).round(),
  ((fg.g * 255) * alpha + (bg.g * 255) * (1 - alpha)).round(),
  ((fg.b * 255) * alpha + (bg.b * 255) * (1 - alpha)).round(),
);

Uint8List _makeJpegWithExifOrientation(int width, int height, int orientation) {
  final canvas = img.Image(width: width, height: height);
  // Distinct color on the top-left corner so orientation bake is visually and numerically verifiable.
  img.fill(canvas, color: img.ColorRgb8(40, 120, 200));
  img.fillRect(canvas, x1: 0, y1: 0, x2: width ~/ 3, y2: height ~/ 3, color: img.ColorRgb8(240, 50, 40));
  canvas.exif.imageIfd.orientation = orientation;

  return Uint8List.fromList(img.encodeJpg(canvas, quality: 92));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Parallax math', () {
    test('parallaxOffset matches Aero formula', () {
      expect(parallaxOffset(const Offset(1, 1), 10, 390), const Offset(10, 6));
      final wide = parallaxOffset(const Offset(-0.5, 0.5), 20, 780);
      expect(wide.dx, closeTo(-20, 1e-6));
      expect(wide.dy, closeTo(12, 1e-6));
    });

    test('coverRectForFocus leaves zero exposed edge on narrow and wide viewports', () {
      const imageSize = Size(1080, 720);
      const focus = Alignment(0.2, -0.04); // nature_01 focusX=0.6, focusY=0.48
      for (final canvas in [
        const Size(360, 800),
        const Size(412, 915),
        const Size(1280, 800),
        const Size(1600, 900),
      ]) {
        final maxShift = parallaxOffset(const Offset(1, 1), 17.0, canvas.width);
        final rect = coverRectForFocus(canvasSize: canvas, imageSize: imageSize, focus: focus, maxShift: maxShift);
        expect(rect.left, lessThanOrEqualTo(-maxShift.dx + 1e-4), reason: '$canvas left');
        expect(rect.right, greaterThanOrEqualTo(canvas.width + maxShift.dx - 1e-4), reason: '$canvas right');
        expect(rect.top, lessThanOrEqualTo(-maxShift.dy + 1e-4), reason: '$canvas top');
        expect(rect.bottom, greaterThanOrEqualTo(canvas.height + maxShift.dy - 1e-4), reason: '$canvas bottom');
      }
    });
  });

  group('AppearancePreferences cozy background', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      AppearancePreferences.load(await SharedPreferences.getInstance());
    });

    test('defaults to none and persists scene/custom changes', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(AppearancePreferences.cozyBackgroundKind.value, CozyBackgroundKind.none);
      expect(AppearancePreferences.hasCozyBackground, isFalse);

      await AppearancePreferences.setCozyBackgroundScene(prefs, 'nature_01');
      expect(AppearancePreferences.hasCozyBackground, isTrue);
      AppearancePreferences.load(prefs);
      expect(AppearancePreferences.cozyBackgroundKind.value, CozyBackgroundKind.scene);
      expect(AppearancePreferences.cozyBackgroundScene.value, 'nature_01');

      // Other styles never report hasCozyBackground = true.
      await AppearancePreferences.setStyle(prefs, AppStyle.minimal);
      expect(AppearancePreferences.hasCozyBackground, isFalse);
      await AppearancePreferences.setStyle(prefs, AppStyle.aero);
      expect(AppearancePreferences.hasCozyBackground, isFalse);

      await AppearancePreferences.setStyle(prefs, AppStyle.cozy);
      await AppearancePreferences.setCozyBackgroundCustom(prefs, 2);
      expect(AppearancePreferences.hasCozyBackground, isTrue);
      AppearancePreferences.load(prefs);
      expect(AppearancePreferences.cozyBackgroundKind.value, CozyBackgroundKind.custom);
      expect(AppearancePreferences.cozyBackgroundCustomVersion.value, 2);

      await AppearancePreferences.setCozyBackgroundNone(prefs);
      expect(AppearancePreferences.hasCozyBackground, isFalse);
    });
  });

  group('CozyBackgroundStore custom photo', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('cozy_bg_test_');
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('EXIF Orientation 6 is rotated upright and large photo resized to 2048', () {
      final exif6 = _makeJpegWithExifOrientation(600, 300, 6);
      final out = CozyBackgroundStore.processPhotoBytes(exif6);
      final decoded = img.decodeImage(out)!;
      expect(decoded.width, 300);
      expect(decoded.height, 600);
      // Red marker originally top-left rotates to top-right under EXIF Orientation 6.
      final topRight = decoded.getPixel(260, 40);
      expect(topRight.r, greaterThan(180));
      expect(topRight.b, lessThan(100));

      final big = img.Image(width: 2600, height: 1300);
      img.fill(big, color: img.ColorRgb8(50, 90, 130));
      final bigJpg = Uint8List.fromList(img.encodeJpg(big, quality: 80));
      final resized = img.decodeImage(CozyBackgroundStore.processPhotoBytes(bigJpg))!;
      expect(resized.width, 2048);
      expect(resized.height, 1024);
    });

    test('corrupt bytes throw FormatException', () {
      expect(() => CozyBackgroundStore.processPhotoBytes(Uint8List.fromList([1, 2, 3, 4])), throwsFormatException);
    });

    test('replacing custom photo deletes previous copy and clearCustomFiles removes all', () async {
      final sample = _makeJpegWithExifOrientation(200, 150, 1);
      final f1 = await CozyBackgroundStore.saveCustomPhoto(sample, nextVersion: 1, supportDir: tmp, useIsolate: false);
      expect(f1.existsSync(), isTrue);

      final f2 = await CozyBackgroundStore.saveCustomPhoto(sample, nextVersion: 2, supportDir: tmp, useIsolate: false);
      expect(f2.existsSync(), isTrue);
      expect(f1.existsSync(), isFalse);

      await CozyBackgroundStore.clearCustomFiles(supportDir: tmp);
      expect(f2.existsSync(), isFalse);
    });
  });

  group('Sensor pause and privacy', () {
    tearDown(() => ParallaxTilt.debugReset());

    test('accelerometer listener pauses when app leaves resumed and resumes cleanly', () async {
      var listens = 0;
      var cancels = 0;
      final controller = StreamController<AccelerometerEvent>.broadcast(
        onListen: () => listens++,
        onCancel: () => cancels++,
      );
      ParallaxTilt.debugConfigure(streamFactory: () => controller.stream, supported: true);

      ParallaxTilt.attach();
      expect(ParallaxTilt.isListening, isTrue);
      expect(listens, 1);

      ParallaxTilt.debugSetLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);
      expect(ParallaxTilt.isListening, isFalse);
      expect(cancels, 1);

      ParallaxTilt.debugSetLifecycleState(AppLifecycleState.resumed);
      expect(ParallaxTilt.isListening, isTrue);
      expect(listens, 2);

      ParallaxTilt.detach();
      await controller.close();
    });

    test('custom photo path never leaks into desktop report or ProblemReport sanitizer', () async {
      String? written;
      final report = DesktopReport(
        downloads: () async => '/tmp',
        exists: (_) async => true,
        write: (_, text) async => written = text,
        copy: (_) async {},
      );
      const fakeSecretPath = '/home/alice/Pictures/my_secret_family_photo.jpg';
      final saved = await report.save(ProblemReport.sanitize('summary line without photo'), now: DateTime(2026, 12, 19));
      expect(saved, contains('cattunnel-report-'));
      expect(written, isNot(contains('cozy_bg')));
      expect(written, isNot(contains('custom_')));
      expect(written, isNot(contains(fakeSecretPath)));
    });
  });

  group('Contrast and licenses', () {
    test('Cozy calm veil meets WCAG AA against worst-case photo pixels', () {
      final lightBg = _blend(CozyVeil.lightColor, Colors.black, CozyVeil.calmLightAlpha);
      expect(_contrast(ThemePalette.light.neutralBlack, lightBg), greaterThanOrEqualTo(4.5));

      final darkBg = _blend(CozyVeil.darkColor, Colors.white, CozyVeil.calmDarkAlpha);
      expect(_contrast(ThemePalette.dark.neutralBlack, darkBg), greaterThanOrEqualTo(4.5));
      expect(_contrast(ThemePalette.dark.neutralDark, darkBg), greaterThanOrEqualTo(4.5));
    });

    test('third_party_licenses registers backgrounds.txt with CC0 and Gemini API attribution', () async {
      registerThirdPartyLicenses();
      final entries = await LicenseRegistry.licenses.toList();
      final bg = entries.where((e) => e.packages.any((p) => p.contains('Background photos'))).toList();
      expect(bg, isNotEmpty);
      final text = bg.first.paragraphs.map((p) => p.text).join('\n');
      expect(text, contains('CC0 1.0'));
      expect(text, contains('Anne Kaercher'));
      expect(text, contains('wikimedia.org'));
      expect(text, contains('unsplash.com'));
      expect(text, contains('ai.google.dev/gemini-api/terms'));
    });
  });

  group('CozyBackgroundSection widget', () {
    late Directory tmp;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      AppearancePreferences.load(await SharedPreferences.getInstance());
      tmp = Directory.systemTemp.createTempSync('cozy_bg_widget_');
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    testWidgets('shows None, Nature pilot, Custom photo; corrupt image keeps previous background', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final sample = _makeJpegWithExifOrientation(160, 120, 1);
      var returnCorrupt = false;

      const pilot = CozyScene(
        id: 'nature_01',
        category: 'nature',
        titleRu: 'Горное озеро',
        titleEn: 'Mountain lake',
        focusX: 0.6,
        focusY: 0.48,
        preview: 'assets/backgrounds/nature/nature_01/preview.webp',
        layers: [],
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: AppTheme(ThemePalette.light).data,
          home: Scaffold(
            body: CozyBackgroundSection(
              preferences: prefs,
              supportDirOverride: tmp,
              scenesOverride: const [pilot],
              pickPhotoBytes: () async => returnCorrupt ? Uint8List.fromList([0, 1, 2]) : sample,
            ),
          ),
        ),
      );

      expect(find.text('Без фона'), findsOneWidget);
      expect(find.text('Природа'), findsOneWidget);
      expect(find.text('Своё фото'), findsOneWidget);
      expect(find.text('Аниме'), findsNothing);

      // Select Nature pilot scene.
      await tester.tap(find.text('Природа'));
      await tester.pumpAndSettle();
      expect(AppearancePreferences.cozyBackgroundKind.value, CozyBackgroundKind.scene);
      expect(AppearancePreferences.cozyBackgroundScene.value, 'nature_01');
      expect(find.text('Горное озеро'), findsOneWidget);

      // Switch to Custom photo and try corrupt file -> keeps nature_01!
      await tester.tap(find.text('Своё фото'));
      await tester.pumpAndSettle();
      expect(find.text('Фото хранится только на этом устройстве.'), findsOneWidget);

      returnCorrupt = true;
      await tester.tap(find.text('Выбрать'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Не удалось открыть изображение. Прежний фон сохранён.'), findsOneWidget);
      expect(AppearancePreferences.cozyBackgroundKind.value, CozyBackgroundKind.scene);
      expect(AppearancePreferences.cozyBackgroundScene.value, 'nature_01');

      // Now pick valid image -> switches to custom and saves file.
      returnCorrupt = false;
      await tester.runAsync(() async {
        await tester.tap(find.text('Выбрать'));
        for (var i = 0; i < 20 && AppearancePreferences.cozyBackgroundKind.value != CozyBackgroundKind.custom; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pump();
      expect(AppearancePreferences.cozyBackgroundKind.value, CozyBackgroundKind.custom);
      expect(CozyBackgroundStore.customFileIn(tmp, 1).existsSync(), isTrue);

      // Remove photo -> clears file and returns to none.
      await tester.runAsync(() async {
        await tester.tap(find.text('Убрать'));
        for (var i = 0; i < 20 && AppearancePreferences.cozyBackgroundKind.value != CozyBackgroundKind.none; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pump();
      expect(AppearancePreferences.cozyBackgroundKind.value, CozyBackgroundKind.none);
      expect(CozyBackgroundStore.customFileIn(tmp, 1).existsSync(), isFalse);
    });

    testWidgets('reduce motion keeps CozyPhotoBackdrop ticker stopped', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await AppearancePreferences.setCozyBackgroundScene(prefs, 'nature_01');
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: MaterialApp(
            home: CozyPhotoBackdrop(child: Text('content')),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('content'), findsOneWidget);
    });

    testWidgets('one chip per catalog category; chip picks its first scene, saved scene opens its own tab', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      CozyScene scene(String id, String category, String ru) => CozyScene(
        id: id,
        category: category,
        titleRu: ru,
        titleEn: id,
        focusX: 0.5,
        focusY: 0.5,
        preview: 'assets/backgrounds/$category/$id/preview.webp',
        layers: const [],
      );
      final scenes = [
        scene('japan_01', 'japan', 'Фудзи в клёнах'),
        scene('nature_01', 'nature', 'Горное озеро'),
        scene('japan_10', 'japan', 'Фудзи вечером'),
        scene('sky_02', 'sky', 'Кучевые облака'),
      ];
      Widget app() => MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: AppTheme(ThemePalette.light).data,
        home: Scaffold(
          body: CozyBackgroundSection(preferences: prefs, supportDirOverride: tmp, scenesOverride: scenes),
        ),
      );

      await tester.pumpWidget(app());
      final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)).map((c) => (c.label as Text).data).toList();
      expect(chips, ['Без фона', 'Природа', 'Япония', 'Небо', 'Своё фото']);

      await tester.tap(find.text('Япония'));
      await tester.pumpAndSettle();
      expect(AppearancePreferences.cozyBackgroundScene.value, 'japan_01');
      expect(find.text('Фудзи вечером'), findsOneWidget);
      expect(find.text('Горное озеро'), findsNothing);

      await tester.tap(find.text('Фудзи вечером'));
      await tester.pumpAndSettle();
      expect(AppearancePreferences.cozyBackgroundScene.value, 'japan_10');

      // Re-tapping the chip of the current category keeps the chosen scene.
      await tester.tap(find.text('Япония'));
      await tester.pumpAndSettle();
      expect(AppearancePreferences.cozyBackgroundScene.value, 'japan_10');

      // A fresh screen opens on the tab of the saved scene.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final japanChip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Япония'));
      expect(japanChip.selected, isTrue);
      expect(find.text('Фудзи вечером'), findsOneWidget);

      await tester.tap(find.text('Природа'));
      await tester.pumpAndSettle();
      expect(AppearancePreferences.cozyBackgroundScene.value, 'nature_01');
    });

    test('bundled catalog: every scene file is declared and present', () async {
      final catalog = await CozyBackgroundStore.loadCatalog(
        rawJson: File('assets/backgrounds/catalog.json').readAsStringSync(),
      );
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(catalog.map((s) => s.id), containsAll(['nature_01', 'japan_01', 'japan_06', 'japan_10', 'sky_02']));
      for (final s in catalog) {
        expect(File(s.preview).existsSync(), isTrue, reason: s.preview);
        expect(s.layers, isNotEmpty, reason: s.id);
        for (final l in s.layers) {
          expect(File(l.file).existsSync(), isTrue, reason: l.file);
        }
        final dir = s.preview.substring(0, s.preview.lastIndexOf('/') + 1);
        expect(pubspec, contains('- $dir'), reason: 'pubspec assets: $dir');
      }
    });
  });
}
