import 'package:flutter/material.dart';
import 'package:trusttunnel/widgets/aero/aero_widgets.dart';

/// Time of day of the picture styles. The dark theme is their night; in the
/// light one the phone's clock picks morning, day or evening, and at night
/// it stays evening, so the light theme never turns dark by itself.
AeroPhase scenePhaseOf(BuildContext context) =>
    scenePhase(dark: Theme.of(context).brightness == Brightness.dark, clock: AeroClock.phase.value);

AeroPhase scenePhase({required bool dark, required AeroPhase clock}) {
  if (dark) return AeroPhase.night;

  return clock == AeroPhase.night ? AeroPhase.evening : clock;
}

/// Rebuilds its child whenever [AeroClock.phase] ticks across a time-of-day
/// boundary, even when the active [ThemeData] stays light.
class ScenePhaseBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, AeroPhase phase) builder;

  const ScenePhaseBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AeroPhase>(
    valueListenable: AeroClock.phase,
    builder: (context, clock, _) => builder(
      context,
      scenePhase(dark: Theme.of(context).brightness == Brightness.dark, clock: clock),
    ),
  );
}
