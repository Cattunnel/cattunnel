import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero/aero_widgets.dart' show AeroClock, AeroPhase;
import 'package:trusttunnel/widgets/aero2/aero2_scene.dart';
import 'package:trusttunnel/widgets/radio/radio_scene.dart';
import 'package:trusttunnel/widgets/scenes/day_phase.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/scenes/scene_home.dart';
import 'package:trusttunnel/widgets/scenes/scene_light.dart';
import 'package:trusttunnel/widgets/train/train_scene.dart';

void main() {
  test('SceneLight primitives handle normal and degenerate inputs without throwing', () {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Zero/degenerate inputs are safe no-ops.
    SceneLight.drawVolumetricShaft(
      canvas,
      origin: Offset.zero,
      angle: 0.5,
      length: 0,
      width: 100,
      color: Colors.amber,
      opacity: 0.5,
    );
    SceneLight.drawVolumetricShaft(
      canvas,
      origin: Offset.zero,
      angle: 0.5,
      length: 300,
      width: 120,
      color: Colors.amber,
      opacity: 0,
    );
    SceneLight.drawSoftDirectionalShadow(
      canvas,
      center: const Offset(100, 100),
      width: 80,
      height: 24,
      offset: const Offset(12, 8),
      color: Colors.black,
      opacity: 0,
    );
    SceneLight.drawGlassSpecular(
      canvas,
      rect: const Rect.fromLTWH(0, 0, 200, 100),
      tiltX: 0,
      opacity: 0,
    );

    // Active draws with extreme values clamp safely.
    SceneLight.drawVolumetricShaft(
      canvas,
      origin: const Offset(40, 20),
      angle: 0.8,
      length: 420,
      width: 110,
      color: const Color(0xFFFFE4A8),
      opacity: 1.5,
    );
    SceneLight.drawSoftDirectionalShadow(
      canvas,
      center: const Offset(200, 260),
      width: 110,
      height: 30,
      offset: const Offset(-14, 10),
      color: const Color(0xFF142A36),
      opacity: 0.35,
      contactOpacity: 0.45,
    );
    SceneLight.drawGlassSpecular(
      canvas,
      rect: const Rect.fromLTWH(10, 10, 180, 90),
      tiltX: -2.0,
      opacity: 0.25,
      radius: 12,
    );

    final picture = recorder.endRecording();
    picture.dispose();
  });

  for (final phase in AeroPhase.values) {
    for (final state in const [
      VpnState.connected,
      VpnState.disconnected,
      VpnState.connecting,
      VpnState.waitingForRecovery,
    ]) {
      testWidgets('Aero2, Radio, and Train paint cleanly for $phase / $state', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 412,
              height: 915,
              child: Column(
                children: [
                  Expanded(
                    child: Aero2Scene(state: state, phase: phase, fixedSeconds: 4),
                  ),
                  Expanded(
                    child: RadioScene(state: state, phase: phase, fixedSeconds: 4),
                  ),
                  Expanded(
                    child: TrainScene(state: state, phase: phase, fixedSeconds: 4),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 32));
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('AeroClock.phaseAt maps all 24 hours to the four phases', () {
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 4, 59)), AeroPhase.night);
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 5)), AeroPhase.morning);
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 9, 59)), AeroPhase.morning);
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 10)), AeroPhase.day);
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 16, 59)), AeroPhase.day);
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 17)), AeroPhase.evening);
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 20, 59)), AeroPhase.evening);
    expect(AeroClock.phaseAt(DateTime(2026, 6, 1, 21)), AeroPhase.night);
    expect(AeroClock.phaseAt(DateTime(2026, 6)), AeroPhase.night);
    expect(scenePhase(dark: false, clock: AeroPhase.morning), AeroPhase.morning);
    expect(scenePhase(dark: false, clock: AeroPhase.day), AeroPhase.day);
    expect(scenePhase(dark: false, clock: AeroPhase.evening), AeroPhase.evening);
    expect(scenePhase(dark: false, clock: AeroPhase.night), AeroPhase.evening);
    expect(scenePhase(dark: true, clock: AeroPhase.day), AeroPhase.night);
  });

  testWidgets('all three live scenes switch phase immediately when AeroClock ticks', (tester) async {
    final saved = AeroClock.phase.value;
    addTearDown(() => AeroClock.phase.value = saved);

    for (final (look, palette, finder, readPhase) in [
      (
        PlateLook.aero2,
        ThemePalette.aero2Light,
        find.byType(Aero2Scene),
        (WidgetTester t) => t.widget<Aero2Scene>(find.byType(Aero2Scene)).phase,
      ),
      (
        PlateLook.radio,
        ThemePalette.radioLight,
        find.byType(RadioScene),
        (WidgetTester t) => t.widget<RadioScene>(find.byType(RadioScene)).phase,
      ),
      (
        PlateLook.train,
        ThemePalette.trainLight,
        find.byType(TrainScene),
        (WidgetTester t) => t.widget<TrainScene>(find.byType(TrainScene)).phase,
      ),
    ]) {
      AeroClock.phase.value = AeroPhase.morning;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: PlateTheme.apply(AppTheme(palette).data, look: look, night: false),
          themeAnimationDuration: Duration.zero,
          home: Scaffold(
            body: SceneHomeBody(
              fixedSeconds: 3,
              data: SceneHomeData(
                state: VpnState.connected,
                serverName: 'Рейкьявик',
                serverSub: '',
                onConnect: () {},
                onDisconnect: () {},
                onRetry: () {},
                onPickServer: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(finder, findsOneWidget);
      expect(readPhase(tester), AeroPhase.morning, reason: look.name);

      // Clock ticks without rebuilding MaterialApp or changing ThemeData.
      AeroClock.phase.value = AeroPhase.day;
      await tester.pump();
      expect(readPhase(tester), AeroPhase.day, reason: look.name);

      AeroClock.phase.value = AeroPhase.evening;
      await tester.pump();
      expect(readPhase(tester), AeroPhase.evening, reason: look.name);

      // In forced light theme, night clock clamps to evening so light UI stays readable.
      AeroClock.phase.value = AeroPhase.night;
      await tester.pump();
      expect(readPhase(tester), AeroPhase.evening, reason: look.name);
    }
  });
}
