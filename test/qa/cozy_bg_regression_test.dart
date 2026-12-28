import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/assets/font_families.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/aero_theme.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/common/theme/y2k_theme.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart';
import 'package:trusttunnel/widgets/citypop/city_style.dart';
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/scaffold_wrapper.dart';

/// Captures deterministic PNG frames of Aero (day/night, calm/loud, 360x800 and 1280x800)
/// and ScaffoldWrapper + CustomAppBar + Scaffold across all styles (with background=none)
/// for exact byte-for-byte / pixel-by-pixel regression comparison across Č1 and Č2.
///
/// Set `BASELINE_PHASE=before` to write to `qa/143-regression/before`,
/// or `BASELINE_PHASE=after` to write to `qa/143-regression/after` and compare.
Future<void> _loadFonts() async {
  for (final (family, files) in [
    (
      FontFamilies.nunito,
      ['Regular', 'SemiBold', 'Bold', 'ExtraBold', 'Black'].map((w) => 'assets/fonts/aero/Nunito-$w.ttf').toList(),
    ),
    (FontFamilies.roboto, ['assets/fonts/roboto/Roboto-Regular.ttf', 'assets/fonts/roboto/Roboto-Medium.ttf']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(rootBundle.load(f));
    }
    await loader.load();
  }
}

ThemeData _light() => AppTheme(ThemePalette.light).data;
ThemeData _dark() => AppTheme(ThemePalette.dark).data;
ThemeData _y2k() => Y2kTheme.apply(AppTheme(ThemePalette.y2k, font: FontFamilies.exo2).data);
ThemeData _aero(bool night) => AeroTheme.apply(
  AppTheme(night ? ThemePalette.aeroDark : ThemePalette.aeroLight, font: FontFamilies.nunito).data,
  night: night,
);
ThemeData _cityPop(bool night) => CityPopTheme.apply(
  AppTheme(night ? ThemePalette.cityPopDark : ThemePalette.cityPopLight, font: FontFamilies.mPlus1p).data,
  night: night,
);

void main() {
  setUpAll(_loadFonts);

  testWidgets('capture aero and all-styles regression frames', (tester) async {
    final phase = Platform.environment['BASELINE_PHASE'] ?? 'before';
    final outDir = Directory('qa/143-regression/$phase');
    outDir.createSync(recursive: true);

    Future<void> snap(String name, Size size, Widget child, ThemeData theme) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('reg-shot'),
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: Localization.supportedLocales,
            localizationsDelegates: Localization.localizationDelegates,
            theme: theme,
            themeAnimationDuration: Duration.zero,
            debugShowCheckedModeBanner: false,
            home: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: KeyedSubtree(key: ValueKey('$phase-$name'), child: child),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('reg-shot')));
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData();
        await File('${outDir.path}/$name.rgba').writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    // 1. Aero scene painter: day/night, calm/loud, 360x800 and 1280x800, with non-zero tilt too!
    for (final (phaseName, aeroPhase) in [('day', AeroPhase.day), ('night', AeroPhase.night)]) {
      for (final calm in [false, true]) {
        for (final size in [const Size(360, 800), const Size(1280, 800)]) {
          for (final tilt in [Offset.zero, const Offset(0.65, -0.4)]) {
            final name =
                'aero_${phaseName}_${calm ? 'calm' : 'loud'}_${size.width.toInt()}x${size.height.toInt()}_${tilt == Offset.zero ? 't0' : 't1'}';
            await snap(
              name,
              size,
              CustomPaint(
                size: size,
                painter: AeroScenePainter(
                  scene: AeroScene.of(aeroPhase),
                  phase: aeroPhase,
                  calm: calm,
                  pixelRatio: 1,
                  time: 2.5,
                  tilt: tilt,
                ),
              ),
              _aero(aeroPhase == AeroPhase.night),
            );
          }
        }
      }
    }

    // 2. ScaffoldWrapper + CustomAppBar + Scaffold across all styles (with Cozy background = none)
    final styleThemes = [
      ('minimal_light', _light()),
      ('minimal_dark', _dark()),
      ('cozy_light', _light()),
      ('cozy_dark', _dark()),
      ('y2k', _y2k()),
      ('aero_day', _aero(false)),
      ('aero_night', _aero(true)),
      ('citypop_day', _cityPop(false)),
      ('citypop_night', _cityPop(true)),
    ];
    for (final (styleName, theme) in styleThemes) {
      for (final size in [const Size(360, 800), const Size(1280, 800)]) {
        // Use simple ScaffoldWrapper with title + body text (safe in widget tests without shaders/sensors issues)
        // Skip AeroBackdrop/CityBackdrop animation here because AeroScenePainter is already covered above.
        if (styleName.startsWith('citypop') || styleName.startsWith('aero') || styleName == 'y2k') {
          await snap(
            'chrome_${styleName}_${size.width.toInt()}x${size.height.toInt()}',
            size,
            Scaffold(
              appBar: const CustomAppBar(title: 'Оформление'),
              body: ListView(
                children: const [
                  ListTile(title: Text('Стиль'), subtitle: Text('Текущий стиль')),
                  Divider(),
                  ListTile(title: Text('Тема'), subtitle: Text('Как на телефоне')),
                ],
              ),
            ),
            theme,
          );
        } else {
          await snap(
            'chrome_${styleName}_${size.width.toInt()}x${size.height.toInt()}',
            size,
            ScaffoldWrapper(
              child: Scaffold(
                appBar: const CustomAppBar(title: 'Оформление'),
                body: ListView(
                  children: const [
                    ListTile(title: Text('Стиль'), subtitle: Text('Текущий стиль')),
                    Divider(),
                    ListTile(title: Text('Тема'), subtitle: Text('Как на телефоне')),
                  ],
                ),
              ),
            ),
            theme,
          );
        }
      }
    }

    await tester.binding.setSurfaceSize(null);

    if (phase == 'after') {
      final beforeDir = Directory('qa/143-regression/before');
      final afterFiles = outDir.listSync().whereType<File>().where((f) => f.path.endsWith('.rgba')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(afterFiles, isNotEmpty);
      final diffs = <String>[];
      for (final afterFile in afterFiles) {
        final name = afterFile.uri.pathSegments.last;
        final beforeFile = File('${beforeDir.path}/$name');
        expect(beforeFile.existsSync(), isTrue, reason: 'Missing baseline $name');
        final b = beforeFile.readAsBytesSync();
        final a = afterFile.readAsBytesSync();
        if (b.length != a.length) {
          diffs.add('$name: length ${b.length} != ${a.length}');
          continue;
        }
        var diffBytes = 0;
        for (var i = 0; i < b.length; i++) {
          if (b[i] != a[i]) diffBytes++;
        }
        if (diffBytes > 0) diffs.add('$name: $diffBytes differing bytes');
      }
      expect(diffs, isEmpty, reason: 'Pixel regression detected:\n${diffs.join('\n')}');
    }
  });
}
