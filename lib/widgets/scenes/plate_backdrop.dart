import 'package:flutter/material.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero2/aero2_scene.dart';
import 'package:trusttunnel/widgets/scenes/day_phase.dart';
import 'package:trusttunnel/widgets/scenes/plate_box.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';

/// What the other pages stand on: the style's wall (or the still lake) with
/// one readable sheet over it, so every list and form keeps its contrast.
class PlateBackdrop extends StatelessWidget {
  final Widget child;

  const PlateBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final look = context.plateLook;
    final night = context.isPlateNight;
    final padding = MediaQuery.paddingOf(context);
    final aero = look == PlateLook.aero2;
    final (sheet, edge, corner) = switch ((look, night)) {
      (PlateLook.train, false) => (const Color(0xFFF1EADA), const Color(0xFF9DA3A5), 14.0),
      (PlateLook.train, true) => (const Color(0xFF1C2A33), const Color(0xFF59666D), 14.0),
      (PlateLook.radio, false) => (const Color(0xFFF6EFDC), const Color(0xFFC79A45), 10.0),
      (PlateLook.radio, true) => (const Color(0xFF2A1B13), const Color(0xFF9A7432), 10.0),
      (_, false) => (const Color(0xF5F4FAFF), const Color(0xFFFFFFFF), 26.0),
      (_, true) => (const Color(0xF50D2140), const Color(0x808CC8FF), 26.0),
    };

    return Stack(
      children: [
        Positioned.fill(
          child: aero
              ? ScenePhaseBuilder(
                  builder: (context, phase) => Aero2Scene(state: VpnState.connected, phase: phase, fixedSeconds: 3),
                )
              : const PlateWall(),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(8, padding.top + 6, 8, padding.bottom + (aero ? 4 : 6)),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: sheet,
                borderRadius: BorderRadius.circular(corner),
                border: Border.all(color: edge, width: 1.4),
              ),
              child: ClipRRect(borderRadius: BorderRadius.circular(corner), child: child),
            ),
          ),
        ),
      ],
    );
  }
}
