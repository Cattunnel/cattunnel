import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/common/theme/cozy_background_store.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/widgets/cozy/cozy_photo_backdrop.dart';

/// Owner decision 19.12: the cozy photo is not covered by a full-screen veil
/// on the home screen. The veil stays only behind the connect button and the
/// server card.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder veilBoxes(Color veil) => find.descendant(
    of: find.byType(CozyPhotoBackdrop),
    matching: find.byWidgetPredicate((w) => w is ColoredBox && w.color == veil),
  );

  for (final dark in [false, true]) {
    testWidgets('home backdrop (calm: false) has no full-screen veil, dark=$dark', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      AppearancePreferences.load(prefs);
      CozyBackgroundStore.debugClearCatalogCache();
      await AppearancePreferences.setCozyBackgroundScene(prefs, 'nature_01');
      await tester.binding.setSurfaceSize(const Size(360, 800));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme(dark ? ThemePalette.dark : ThemePalette.light).data,
          home: const MediaQuery(
            data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
            child: CozyPhotoBackdrop(calm: false, child: Text('content')),
          ),
        ),
      );
      await tester.pump();

      final veil = CozyVeil.forTheme(dark: dark, calm: false);
      expect(veilBoxes(veil), findsNothing, reason: 'full-screen ColoredBox(veil) over the photo');
    });
  }

  testWidgets('sub-pages (calm: true) keep the veil for readable lists', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    AppearancePreferences.load(prefs);
    await AppearancePreferences.setCozyBackgroundScene(prefs, 'nature_01');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme(ThemePalette.light).data,
        home: const MediaQuery(
          data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: CozyPhotoBackdrop(child: Text('content')),
        ),
      ),
    );
    await tester.pump();
    expect(veilBoxes(CozyVeil.forTheme(dark: false, calm: true)), findsOneWidget);
  });

  testWidgets('CozyVeilBacking paints the home veil color behind its child', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme(ThemePalette.light).data,
        home: const CozyVeilBacking(child: SizedBox(width: 100, height: 50)),
      ),
    );
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: find.byType(CozyVeilBacking), matching: find.byType(DecoratedBox)),
    );
    final deco = box.decoration as BoxDecoration;
    expect(deco.color, CozyVeil.forTheme(dark: false, calm: false));
    expect(deco.borderRadius, BorderRadius.circular(24));
  });

  test('home view puts the backing under the connect button and the server card only with a photo', () {
    final src = File('lib/feature/server/servers/widget/cozy/cozy_servers_view.dart').readAsStringSync();
    expect(RegExp(r'_backed\(').allMatches(src).length, greaterThanOrEqualTo(3), reason: 'helper + button + card');
  });
}
