import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/theme/app_theme.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/common/theme/theme_palette.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero/aero_scene.dart' show AeroPhase;
import 'package:trusttunnel/widgets/aero2/aero2_scene.dart';
import 'package:trusttunnel/widgets/radio/radio_scene.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/scenes/scene_home.dart';
import 'package:trusttunnel/widgets/scenes/scene_loop.dart';
import 'package:trusttunnel/widgets/train/train_scene.dart';

typedef _Scene = Widget Function(VpnState state);

Future<void> _pump(WidgetTester tester, Widget scene, {bool reduced = false}) => tester.pumpWidget(
  MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: const Size(412, 600), disableAnimations: reduced),
      child: scene,
    ),
  ),
);

SceneLoopState _loop(WidgetTester tester) => tester.state(find.byType(SceneLoop, skipOffstage: false));

Future<double> _seconds(WidgetTester tester) async {
  final before = _loop(tester).clock.seconds;
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }

  return _loop(tester).clock.seconds - before;
}

void main() {
  test('aero2: the moon is on the screen, clear of the buttons, the brand and the bubble', () {
    // The panel's height is about 300 on phones and tablets, the bar and safe area included below it.
    for (final (size, bottom) in const [
      (Size(360, 640), 300.0),
      (Size(360, 740), 380.0),
      (Size(412, 915), 400.0),
      (Size(711, 1138), 400.0),
      (Size(800, 800), 300.0),
      (Size(1280, 800), 300.0),
    ]) {
      const top = 28.0 + 54;
      final (scale, origin) = Aero2Scene.place(size, bottom);
      final at = Aero2Scene.moon(size, bottom, top) * scale + origin;
      final r = Aero2Scene.moonRadius * scale;
      expect(at.dx - r, greaterThan(0), reason: '$size');
      expect(at.dy - r, greaterThan(top), reason: '$size');
      expect(at.dy + r, lessThan(size.height - bottom), reason: '$size');
      // The bubble is 230 wide around 600, whatever its bobbing.
      expect(at.dx + r, lessThan(origin.dx + 483 * scale), reason: '$size');
    }
  });

  final scenes = <String, _Scene>{
    'train': (state) => TrainScene(state: state, phase: AeroPhase.day),
    'radio': (state) => RadioScene(state: state, phase: AeroPhase.day),
    'aero2': (state) => Aero2Scene(state: state, phase: AeroPhase.day),
  };

  tearDown(() => TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed));

  for (final MapEntry(key: name, value: scene) in scenes.entries) {
    group(name, () {
      testWidgets('moves on its own and never rebuilds for a frame', (tester) async {
        await _pump(tester, scene(VpnState.connected));
        final painter = tester.widget<CustomPaint>(
          find.descendant(of: find.byType(SceneLoop), matching: find.byType(CustomPaint)),
        );
        expect(await _seconds(tester), greaterThan(0.25));
        final after = tester.widget<CustomPaint>(
          find.descendant(of: find.byType(SceneLoop), matching: find.byType(CustomPaint)),
        );
        expect(identical(painter, after), isTrue);
      });

      testWidgets('stands with reduced motion, also when it is switched on later', (tester) async {
        await _pump(tester, scene(VpnState.connected), reduced: true);
        expect(_loop(tester).isRunning, isFalse);
        expect(await _seconds(tester), 0);

        await _pump(tester, scene(VpnState.connected));
        expect(await _seconds(tester), greaterThan(0));
        await _pump(tester, scene(VpnState.connected), reduced: true);
        expect(await _seconds(tester), 0);
      });

      testWidgets('stands in the background and goes on after it', (tester) async {
        await _pump(tester, scene(VpnState.connected));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(_loop(tester).isRunning, isFalse);
        final stood = _loop(tester).clock.seconds;
        await tester.pump(const Duration(minutes: 5));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        expect(await _seconds(tester), greaterThan(0));
        expect(_loop(tester).clock.seconds - stood, lessThan(1), reason: 'the pause must not be caught up');
      });

      testWidgets('stands under another page', (tester) async {
        await _pump(tester, scene(VpnState.connected));
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(await _seconds(tester), 0);
        navigator.pop();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(await _seconds(tester), greaterThan(0));
      });
    });
  }

  testWidgets('the train goes only while connected', (tester) async {
    await _pump(tester, scenes['train']!(VpnState.disconnected));
    final state = tester.state<TrainSceneState>(find.byType(TrainScene));
    await _seconds(tester);
    expect(state.track.speed, 0);

    await _pump(tester, scenes['train']!(VpnState.connected));
    for (var i = 0; i < 1200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.track.speed, greaterThan(300));
    final travel = state.track.landTravel;
    await _seconds(tester);
    expect(state.track.landTravel, greaterThan(travel));

    await _pump(tester, scenes['train']!(VpnState.disconnected));
    for (var i = 0; i < 1500; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.track.speed, 0);
  });

  testWidgets('aero2 home does not double-count MediaQuery.padding.bottom in bottomInset', (tester) async {
    await tester.binding.setSurfaceSize(const Size(384, 854));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const bottomPadding = 112.0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: PlateTheme.apply(AppTheme(ThemePalette.aero2Light).data, look: PlateLook.aero2, night: false),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(384, 854),
            padding: EdgeInsets.only(top: 32, bottom: bottomPadding),
          ),
          child: Scaffold(
            body: SceneHomeBody(
              fixedSeconds: 3,
              data: SceneHomeData(
                state: VpnState.connected,
                serverName: 'Германия 2',
                serverSub: 'vpn.example.com:443',
                pingMs: 105,
                session: const Duration(seconds: 5),
                onConnect: () {},
                onDisconnect: () {},
                onRetry: () {},
                onPickServer: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scene = tester.widget<Aero2Scene>(find.byType(Aero2Scene));
    // With bottom=112 already inside panel padding, total bottomInset is ~360-420 (not ~490+ from double-counting).
    expect(scene.bottomInset, lessThan(430));
    final (scale, _) = Aero2Scene.place(const Size(384, 854), scene.bottomInset);
    expect(scale, greaterThan(0.8));
  });

  testWidgets('tapping Marsik bubble in aero2 toggles VPN like aero1', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    var connects = 0;
    var disconnects = 0;
    var retries = 0;

    Future<void> pumpState(VpnState state) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: Localization.supportedLocales,
          localizationsDelegates: Localization.localizationDelegates,
          theme: PlateTheme.apply(AppTheme(ThemePalette.aero2Light).data, look: PlateLook.aero2, night: false),
          home: Scaffold(
            body: SceneHomeBody(
              fixedSeconds: 3,
              data: SceneHomeData(
                state: state,
                serverName: 'Германия 2',
                serverSub: '',
                onConnect: () => connects++,
                onDisconnect: () => disconnects++,
                onRetry: () => retries++,
                onPickServer: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpState(VpnState.disconnected);
    final bubble = find.byKey(const ValueKey('aero2-bubble-button'));
    expect(bubble, findsOneWidget);

    // Tapping outside the bubble (e.g. near lake corner) does nothing.
    await tester.tapAt(const Offset(16, 460));
    await tester.pump();
    expect(connects, 0);

    // Tapping the bubble connects when disconnected.
    await tester.tap(bubble);
    await tester.pump();
    expect(connects, 1);

    // Tapping the bubble disconnects when connected.
    await pumpState(VpnState.connected);
    await tester.tap(bubble);
    await tester.pump();
    expect(disconnects, 1);

    // Tapping the bubble retries on trouble.
    await pumpState(VpnState.waitingForRecovery);
    await tester.tap(bubble);
    await tester.pump();
    expect(retries, 1);
  });

  testWidgets('tapping the table lamp in train cycles lamp off -> cabin off -> all on', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: Localization.supportedLocales,
        localizationsDelegates: Localization.localizationDelegates,
        theme: PlateTheme.apply(AppTheme(ThemePalette.trainDark).data, look: PlateLook.train, night: true),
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
    await tester.pumpAndSettle();

    final lamp = find.byKey(const ValueKey('train-lamp-button'));
    expect(lamp, findsOneWidget);
    final state = tester.state<TrainSceneState>(find.byType(TrainScene));
    expect(state.cabinLight, TrainCabinLight.allOn);

    await tester.tap(lamp);
    await tester.pump();
    expect(state.cabinLight, TrainCabinLight.lampOff);

    await tester.tap(lamp);
    await tester.pump();
    expect(state.cabinLight, TrainCabinLight.allOff);

    await tester.tap(lamp);
    await tester.pump();
    expect(state.cabinLight, TrainCabinLight.allOn);
    expect(tester.takeException(), isNull);
  });

  testWidgets('train remembers cabin light across screen switches and app restarts', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      AppearancePreferences.trainCabinLight.value = TrainCabinLight.allOn.name;
    });

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    AppearancePreferences.load(prefs);

    Widget buildTrainHome() => MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: Localization.supportedLocales,
      localizationsDelegates: Localization.localizationDelegates,
      theme: PlateTheme.apply(AppTheme(ThemePalette.trainDark).data, look: PlateLook.train, night: true),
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
    );

    await tester.pumpWidget(buildTrainHome());
    await tester.pumpAndSettle();

    // Tap twice -> allOff.
    final lamp = find.byKey(const ValueKey('train-lamp-button'));
    await tester.tap(lamp);
    await tester.pump();
    await tester.tap(lamp);
    await tester.pump();
    expect(tester.state<TrainSceneState>(find.byType(TrainScene)).cabinLight, TrainCabinLight.allOff);

    // Switch away to another screen (unmount TrainScene) and return.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Settings'))));
    await tester.pump();
    await tester.pumpWidget(buildTrainHome());
    await tester.pumpAndSettle();
    expect(tester.state<TrainSceneState>(find.byType(TrainScene)).cabinLight, TrainCabinLight.allOff);

    // Simulate full app restart: reset in-memory state, reload SharedPreferences, remount.
    AppearancePreferences.trainCabinLight.value = TrainCabinLight.allOn.name;
    AppearancePreferences.load(prefs);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(buildTrainHome());
    await tester.pumpAndSettle();
    expect(tester.state<TrainSceneState>(find.byType(TrainScene)).cabinLight, TrainCabinLight.allOff);
  });
}
