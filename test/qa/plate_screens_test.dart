import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/assets/font_families.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart' show AeroPhase;
import 'package:trusttunnel/widgets/aero/aero_widgets.dart' show AeroClock;
import 'package:trusttunnel/widgets/scenes/plate_navigation_bar.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/scenes/scene_home.dart';

/// Screenshots of «Купе», «Приёмник» and «Аэро 2» for people to look at (not
/// goldens), written to qa/plates/shots/. PLATE_LOOK picks one style.
const _out = 'qa/plates/shots';
const _only = String.fromEnvironment('PLATE_LOOK');

ThemeData plateTheme(PlateLook look, {required bool night}) => PlateTheme.apply(
  AppTheme(
    switch (look) {
      PlateLook.aero2 => night ? ThemePalette.aero2Dark : ThemePalette.aero2Light,
      PlateLook.radio => night ? ThemePalette.radioDark : ThemePalette.radioLight,
      PlateLook.train => night ? ThemePalette.trainDark : ThemePalette.trainLight,
    },
    font: look == PlateLook.aero2 ? FontFamilies.nunito : FontFamilies.golos,
  ).data,
  look: look,
  night: night,
);

Future<void> loadPlateFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family']! as String);
    for (final font in (entry['fonts']! as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset']! as String));
    }
    await loader.load();
  }
}

const states = {
  'off': VpnState.disconnected,
  'wait': VpnState.connecting,
  'on': VpnState.connected,
  'error': VpnState.waitingForRecovery,
};

Widget _home(VpnState state, {bool wide = false, String name = 'Рейкьявик'}) => Builder(
  builder: (context) => Scaffold(
    primary: false,
    extendBody: context.plateLook == PlateLook.aero2,
    body: SceneHomeBody(
      fixedSeconds: 4,
      data: SceneHomeData(
        state: state,
        serverName: name,
        serverSub: 'Семейная подписка',
        pingMs: 41,
        session: state == VpnState.connected ? const Duration(hours: 1, minutes: 24, seconds: 7) : null,
        dial: const ['Рейкьявик', 'Осло', 'Лиссабон', 'Каир', 'Киото', 'Лунная база'],
        onConnect: () {},
        onDisconnect: () {},
        onRetry: () {},
        onPickServer: () {},
      ),
      topActions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final icon in const [Icons.pets, Icons.add_rounded])
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Material(
                color: Theme.of(context).cardTheme.color,
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(width: 48, height: 48, child: Icon(icon)),
              ),
            ),
        ],
      ),
      wideServers: wide
          ? Material(
              color: Theme.of(context).canvasColor,
              borderRadius: BorderRadius.circular(14),
              child: ListView(children: [for (final n in const ['Рейкьявик', 'Осло', 'Каир']) ListTile(title: Text(n))]),
            )
          : null,
    ),
    bottomNavigationBar: wide
        ? null
        : PlateNavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: const [
              (Icons.dns_rounded, 'Серверы'),
              (Icons.alt_route_rounded, 'Роутинг'),
              (Icons.tune_rounded, 'Настройки'),
            ],
          ),
  ),
);

Future<void> _shot(
  WidgetTester tester,
  String name,
  Widget home, {
  required PlateLook look,
  required bool night,
  Size size = const Size(412, 915),
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('shot'),
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: plateTheme(look, night: night),
        themeAnimationDuration: Duration.zero,
        debugShowCheckedModeBanner: false,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            devicePixelRatio: 2,
            textScaler: TextScaler.linear(scale),
            padding: const EdgeInsets.only(top: 28),
          ),
          child: KeyedSubtree(key: ValueKey(name), child: home),
        ),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(tester.takeException(), isNull, reason: name);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: size.width > 900 ? 1.25 : 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_out/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(loadPlateFonts);
  tearDown(() => AeroClock.phase.value = AeroPhase.day);

  for (final look in PlateLook.values) {
    if (_only.isNotEmpty && look.name != _only) continue;
    testWidgets('${look.name}: home in every state and hour', (tester) async {
      for (final MapEntry(key: name, value: state) in states.entries) {
        for (final night in [false, true]) {
          AeroClock.phase.value = AeroPhase.day;
          await _shot(
            tester,
            '${look.name}_${name}_${night ? 'night' : 'day'}',
            _home(state),
            look: look,
            night: night,
          );
        }
      }
      for (final phase in [AeroPhase.morning, AeroPhase.evening]) {
        AeroClock.phase.value = phase;
        await _shot(tester, '${look.name}_on_${phase.name}', _home(VpnState.connected), look: look, night: false);
      }
      AeroClock.phase.value = AeroPhase.day;
      await _shot(
        tester,
        '${look.name}_big_text',
        _home(VpnState.waitingForRecovery, name: 'Очень длинное имя сервера из подписки, резерв 2'),
        look: look,
        night: false,
        size: const Size(360, 740),
        scale: 1.6,
      );
      await _shot(tester, '${look.name}_small', _home(VpnState.connected), look: look, night: false, size: const Size(360, 640));
      await _shot(tester, '${look.name}_tablet', _home(VpnState.disconnected), look: look, night: false, size: const Size(711, 1138));
      // Aero 2 has a moon that must not hide behind the buttons.
      if (look == PlateLook.aero2) {
        for (final (name, size) in const [('360', Size(360, 740)), ('small', Size(360, 640)), ('tablet', Size(711, 1138))]) {
          await _shot(tester, 'aero2_${name}_night', _home(VpnState.connected), look: look, night: true, size: size);
        }
      }
      for (final night in [false, true]) {
        await _shot(
          tester,
          '${look.name}_wide_${night ? 'night' : 'day'}',
          _home(VpnState.connected, wide: true),
          look: look,
          night: night,
          size: const Size(1280, 800),
        );
      }
      await tester.binding.setSurfaceSize(null);
    });
  }
}
