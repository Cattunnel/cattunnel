import 'package:flutter/material.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/widgets/scenes/plate_box.dart';
import 'package:trusttunnel/widgets/scenes/plate_navigation_bar.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';

/// One server of the list in «Купе», «Приёмник» and «Аэро 2»: an enamel or
/// ivory plate (glass in «Аэро 2») with a lamp that burns at the current one.
class PlateServerRow extends StatelessWidget {
  final String name, details;
  final bool current;
  final Widget trailing;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const PlateServerRow({
    super.key,
    required this.name,
    required this.details,
    required this.current,
    required this.trailing,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final look = context.plateLook!;
    final colors = PlateColors.of(context);
    final aero = look == PlateLook.aero2;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          _Lamp(look: look, on: current),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: colors.text,
                    fontWeight: aero ? FontWeight.w800 : FontWeight.w700,
                    fontSize: 16.5,
                    height: 1.2,
                    color: colors.ink,
                  ),
                ),
                if (details.isNotEmpty)
                  Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: colors.text,
                      fontWeight: aero ? FontWeight.w600 : FontWeight.w500,
                      fontSize: 13,
                      height: 1.3,
                      color: colors.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // The plates are pale in the dark theme too, so what stands on them
          // takes the day colours.
          aero ? trailing : Theme(data: context.dependencyFactory.plateThemeData(look, night: false), child: trailing),
        ],
      ),
    );
    final body = ConstrainedBox(constraints: const BoxConstraints(minHeight: 62), child: row);

    return Semantics(
      selected: current,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(aero ? 22 : 18),
          child: aero
              ? Ink(
                  decoration: glassDecoration(night: context.isPlateNight, radius: 22).copyWith(
                    boxShadow: const [],
                    border: current ? Border.all(color: const Color(0xFF6FB51F), width: 2.4) : null,
                  ),
                  child: body,
                )
              : PlateBox(part: PlatePart.row, child: body),
        ),
      ),
    );
  }
}

/// The lamp marks the current server and nothing else.
class _Lamp extends StatelessWidget {
  final PlateLook look;
  final bool on;

  const _Lamp({required this.look, required this.on});

  @override
  Widget build(BuildContext context) => Container(
    width: 17,
    height: 17,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(
        color: look == PlateLook.radio ? const Color(0xFFA97A2B) : const Color(0xFF7C858A),
        width: 2,
      ),
      gradient: RadialGradient(
        center: const Alignment(-0.3, -0.4),
        colors: switch ((look, on)) {
          (PlateLook.train, true) => const [Color(0xFFFFF1C8), Color(0xFFFFA726), Color(0xFFB65A00)],
          (_, true) => const [Color(0xFFE9FFE0), Color(0xFF56D05A), Color(0xFF16803A)],
          (PlateLook.aero2, false) => const [Color(0xFFFFFFFF), Color(0xFFB9D3EC), Color(0xFF7FA4C8)],
          (_, false) => const [Color(0xFF6E7B72), Color(0xFF2B332E), Color(0xFF171C19)],
        },
      ),
    ),
  );
}
