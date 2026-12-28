import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';

/// Ambient train ride sound for the «Купе» style: a seamless 5-minute loop
/// derived from CC0 Freesound #528344 (passenger sounds removed, wheel-on-rail
/// cadence reconstructed), played while the Compartment home is on screen and
/// the user turned it on.
///
/// Off by default and remembered. Pauses when the app goes to the background
/// and stops when the Compartment home leaves the screen.
abstract interface class TrainSoundPlayer {
  Future<void> play();

  Future<void> pause();

  Future<void> dispose();
}

/// Lazy audioplayers backend: created on first play, so nothing touches the
/// audio plugin while the sound is off.
class AudioplayersTrainSound implements TrainSoundPlayer {
  static const asset = 'sounds/train_ride.ogg';

  AudioPlayer? _player;
  bool _ready = false;

  Future<AudioPlayer> _get() async {
    final player = _player ??= AudioPlayer();
    if (!_ready) {
      await player.setAudioContext(AudioContextConfig().build());
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(0.75);
      await player.setSource(AssetSource(asset));
      _ready = true;
    }

    return player;
  }

  @override
  Future<void> play() async => (await _get()).resume();

  @override
  Future<void> pause() async {
    final player = _player;
    if (player == null) return;
    await player.stop();
    await player.release();
    _ready = false;
  }

  @override
  Future<void> dispose() async => _player?.dispose();
}

/// Holds the train ambience while the Compartment home is shown; [builder]
/// draws the toggle button.
class TrainSoundScope extends StatefulWidget {
  static const prefKey = 'train_sound_on';

  /// Whether the train is currently moving (VPN connected); when false, the
  /// carriage stands still and playback stays paused while keeping the toggle state.
  final bool active;

  final Widget Function(BuildContext context, bool on, VoidCallback toggle) builder;

  /// Tests inject a fake player and their own preferences here.
  final TrainSoundPlayer Function()? playerFactory;
  final SharedPreferences? preferences;

  const TrainSoundScope({
    super.key,
    required this.builder,
    this.active = true,
    this.playerFactory,
    this.preferences,
  });

  @override
  State<TrainSoundScope> createState() => _TrainSoundScopeState();
}

class _TrainSoundScopeState extends State<TrainSoundScope> with WidgetsBindingObserver {
  late final TrainSoundPlayer _player = (widget.playerFactory ?? AudioplayersTrainSound.new)();
  bool _on = false;
  bool _foreground = true;

  SharedPreferences get _prefs => widget.preferences ?? context.dependencyFactory.sharedPreferences;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _on = _prefs.getBool(TrainSoundScope.prefKey) ?? false;
      setState(() {});
      _sync();
    });
  }

  @override
  void didUpdateWidget(TrainSoundScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _sync();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _sync();
  }

  void _sync() {
    final play = _on && _foreground && widget.active;
    unawaited((play ? _player.play() : _player.pause()).catchError((_) {}));
  }

  void _toggle() {
    setState(() => _on = !_on);
    unawaited(_prefs.setBool(TrainSoundScope.prefKey, _on));
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_player.pause().catchError((_) {}).whenComplete(() => _player.dispose().catchError((_) {})));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _on, _toggle);
}
