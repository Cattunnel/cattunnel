import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/widgets/train/train_sound.dart';

class _FakeTrainSoundPlayer implements TrainSoundPlayer {
  int plays = 0;
  int pauses = 0;
  int disposes = 0;

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> pause() async => pauses++;

  @override
  Future<void> dispose() async => disposes++;
}

void main() {
  tearDown(() => TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed));

  testWidgets('TrainSoundScope defaults off, toggles with persistence, pauses in background, and disposes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fake = _FakeTrainSoundPlayer();

    await tester.pumpWidget(
      MaterialApp(
        home: TrainSoundScope(
          preferences: prefs,
          playerFactory: () => fake,
          builder: (context, on, toggle) => TextButton(
            onPressed: toggle,
            child: Text(on ? 'ON' : 'OFF'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('OFF'), findsOneWidget);
    expect(fake.plays, 0);

    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.text('ON'), findsOneWidget);
    expect(prefs.getBool(TrainSoundScope.prefKey), isTrue);
    expect(fake.plays, 1);

    // Pausing app suspends playback; resuming restores it.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(fake.pauses, greaterThanOrEqualTo(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(fake.plays, 2);

    // Leaving the Compartment home disposes the player cleanly.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(fake.disposes, 1);
  });

  testWidgets('TrainSoundScope stays silent when train is stopped (VPN off) and plays once connected', (tester) async {
    SharedPreferences.setMockInitialValues({TrainSoundScope.prefKey: true});
    final prefs = await SharedPreferences.getInstance();
    final fake = _FakeTrainSoundPlayer();

    Widget buildScope({required bool active}) => MaterialApp(
      home: TrainSoundScope(
        active: active,
        preferences: prefs,
        playerFactory: () => fake,
        builder: (context, on, toggle) => TextButton(
          onPressed: toggle,
          child: Text(on ? 'ON' : 'OFF'),
        ),
      ),
    );

    // Sound toggle is ON, but VPN is disconnected (train stands still): no playback.
    await tester.pumpWidget(buildScope(active: false));
    await tester.pump();
    expect(find.text('ON'), findsOneWidget);
    expect(fake.plays, 0);

    // VPN connects (train moves): sound starts automatically.
    await tester.pumpWidget(buildScope(active: true));
    await tester.pump();
    expect(fake.plays, 1);

    // VPN disconnects (train stops): sound pauses while toggle stays ON.
    final pausesBefore = fake.pauses;
    await tester.pumpWidget(buildScope(active: false));
    await tester.pump();
    expect(find.text('ON'), findsOneWidget);
    expect(fake.pauses, greaterThan(pausesBefore));
  });

  testWidgets('Train sound asset and CC0 license text are bundled', (tester) async {
    final license = await rootBundle.loadString('assets/licenses/sounds.txt');
    expect(license, contains('528344'));
    expect(license, contains('CC0 1.0'));
    final audio = await rootBundle.load('assets/sounds/train_ride.ogg');
    expect(audio.lengthInBytes, greaterThan(100000));
  });
}
