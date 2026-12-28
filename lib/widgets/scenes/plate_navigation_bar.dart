import 'package:flutter/material.dart';
import 'package:trusttunnel/common/assets/assets_images.dart';
import 'package:trusttunnel/widgets/custom_icon.dart';
import 'package:trusttunnel/widgets/scenes/plate_box.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/y2k/marsik_image.dart';

/// The phone's bottom bar of «Купе», «Приёмник» and «Аэро 2»: three keys on
/// the wall, the open one is pressed in; in «Аэро 2» a glass bar over grass.
class PlateNavigationBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<(IconData, String)> destinations;

  const PlateNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  @override
  Widget build(BuildContext context) {
    final aero = context.plateLook == PlateLook.aero2;
    final row = Row(
      children: [
        for (var i = 0; i < destinations.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: aero ? 4 : 3),
              child: _Tab(
                icon: destinations[i].$1,
                label: destinations[i].$2,
                selected: i == selectedIndex,
                onTap: () => onDestinationSelected(i),
              ),
            ),
          ),
      ],
    );
    if (aero) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
          child: DecoratedBox(
            decoration: glassDecoration(night: context.isPlateNight, radius: 34),
            child: Padding(padding: const EdgeInsets.all(6), child: row),
          ),
        ),
      );
    }

    return Stack(
      children: [
        const Positioned.fill(child: PlateWall()),
        SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: row),
            ),
          ),
        ),
      ],
    );
  }
}

/// The same three keys at the left edge of a wide window.
class PlateNavigationRail extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<(IconData, String)> destinations;

  const PlateNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  @override
  Widget build(BuildContext context) {
    final aero = context.plateLook == PlateLook.aero2;

    return SizedBox(
      width: 104,
      child: Stack(
        children: [
          Positioned.fill(
            child: aero
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: context.isPlateNight
                            ? const [Color(0xFF0B1F45), Color(0xFF0E3A55), Color(0xFF0E2E28)]
                            : const [Color(0xFF9FD4FF), Color(0xFFDDF2FF), Color(0xFFD6F0BE)],
                      ),
                    ),
                  )
                : const PlateWall(),
          ),
          SafeArea(
            right: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
              child: Column(
                children: [
                  const MarsikImage(AssetImages.catFace, width: 48, height: 48),
                  const SizedBox(height: 14),
                  for (var i = 0; i < destinations.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _Tab(
                        icon: destinations[i].$1,
                        label: destinations[i].$2,
                        selected: i == selectedIndex,
                        onTap: () => onDestinationSelected(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The glass of «Аэро 2»: one light plate, bright at the upper edge.
BoxDecoration glassDecoration({required bool night, required double radius}) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: night ? const Color(0x80A8D8FF) : const Color(0xE6FFFFFF), width: 1.4),
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: night
        ? const [Color(0xD91B3A66), Color(0xE00B1F3F), Color(0xE60A1A34)]
        : const [Color(0xE0F2F9FF), Color(0xC7E9F5FF), Color(0xD1EEF9F2)],
    stops: const [0, 0.35, 1],
  ),
  boxShadow: [
    BoxShadow(
      color: night ? const Color(0x73000A1E) : const Color(0x3D0A3C50),
      blurRadius: 20,
      offset: const Offset(0, 8),
    ),
  ],
);

class _Tab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _Tab({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final aero = context.plateLook == PlateLook.aero2;
    final colors = PlateColors.of(context);
    final ink = aero && selected ? Colors.white : colors.ink;

    return PlateKey(
      part: selected ? PlatePart.keyDown : PlatePart.keyUp,
      label: label,
      selected: selected,
      onTap: onTap,
      minHeight: 64,
      decoration: aero
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF2C82DE), Color(0xFF1259B0), Color(0xFF0D4A9A)],
                    )
                  : null,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomIcon.small(icon: icon, color: ink),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: colors.text,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                  height: 1.2,
                  color: ink,
                ),
              ),
            ),
            if (!aero)
              // A red line under the open page, so it does not rest on the shade alone.
              Container(
                width: 30,
                height: 3,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: selected ? const Color(0xFFB3231A) : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
