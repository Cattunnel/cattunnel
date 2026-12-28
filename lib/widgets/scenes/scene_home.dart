import 'package:flutter/material.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/widgets/aero2/aero2_scene.dart';
import 'package:trusttunnel/widgets/radio/radio_scene.dart';
import 'package:trusttunnel/widgets/scenes/day_phase.dart';
import 'package:trusttunnel/widgets/scenes/plate_box.dart';
import 'package:trusttunnel/widgets/scenes/plate_navigation_bar.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/train/train_scene.dart';

/// The dial of «Приёмник» holds up to six names; the current server is always
/// among them.
List<Server> sortServersForDial(List<Server> servers, Server current) {
  const places = 6;
  if (servers.length <= places) return servers;
  final at = servers.indexWhere((server) => server.id == current.id);
  final from = (at - places ~/ 2).clamp(0, servers.length - places);

  return servers.sublist(from, from + places);
}

extension SceneNoteColor on BuildContext {
  /// Notes stand on the dark wall in «Купе» and «Приёмник», on glass in «Аэро 2».
  Color get sceneNoteColor => plateLook == PlateLook.aero2 ? PlateColors.of(this).inkMuted : const Color(0xFFF1E9D8);
}

/// What the home of a picture style says and does. It only draws:
/// connecting, the server list and the session timer stay in CozyServersView.
class SceneHomeData {
  final VpnState state;
  final String serverName;
  final String serverSub;
  final int? pingMs;
  final bool unreachable;
  final Duration? session;

  /// Servers for the dial of «Приёмник», and the current one's place there.
  final List<String> dial;
  final int dialIndex;
  final VoidCallback onConnect, onDisconnect, onRetry, onPickServer;

  const SceneHomeData({
    required this.state,
    required this.serverName,
    required this.serverSub,
    required this.onConnect,
    required this.onDisconnect,
    required this.onRetry,
    required this.onPickServer,
    this.pingMs,
    this.unreachable = false,
    this.session,
    this.dial = const [],
    this.dialIndex = 0,
  });

  bool get trouble => switch (state) {
    VpnState.waitingForRecovery || VpnState.recovering || VpnState.waitingForNetwork => true,
    _ => false,
  };

  String title(BuildContext context) => switch (state) {
    VpnState.connected => context.ln.trayStatusConnected,
    VpnState.connecting => context.ln.trayStatusConnecting,
    VpnState.disconnected => context.ln.trayStatusDisconnected,
    _ => context.ln.sceneTroubleTitle,
  };

  String details(BuildContext context) {
    final ln = context.ln;
    final look = context.plateLook;
    if (state == VpnState.waitingForNetwork) return ln.sceneNoNetwork;
    if (state == VpnState.connected) {
      final time = session;

      return [
        if (time != null) ln.cozySessionTime(sessionText(time)),
        if (pingMs != null) _inner(ln.cozyPing(pingMs!)),
      ].join(', ');
    }
    if (state == VpnState.disconnected && unreachable) return ln.serverUnreachable;
    final (off, wait, broken) = switch (look) {
      PlateLook.train => (ln.sceneTrainOff, ln.sceneTrainWait, ln.sceneTrainTrouble),
      PlateLook.radio => (ln.sceneRadioOff, ln.sceneRadioWait, ln.sceneRadioTrouble),
      _ => (ln.sceneAeroOff, ln.sceneAeroWait, ln.sceneAeroTrouble),
    };

    return switch (state) {
      VpnState.disconnected => off,
      VpnState.connecting => wait,
      _ => broken,
    };
  }

  /// A label that goes on after a comma.
  static String _inner(String label) => label.substring(0, 1).toLowerCase() + label.substring(1);

  static String sessionText(Duration d) {
    String two(int v) => v.toString().padLeft(2, '0');

    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }
}

/// One style's scene alone, without the panel.
class ScenePicture extends StatelessWidget {
  final PlateLook look;
  final VpnState state;
  final double? fixedSeconds;

  const ScenePicture({super.key, required this.look, required this.state, this.fixedSeconds});

  @override
  Widget build(BuildContext context) => ScenePhaseBuilder(
    builder: (context, phase) => switch (look) {
      PlateLook.aero2 => Aero2Scene(state: state, phase: phase, fixedSeconds: fixedSeconds),
      PlateLook.radio => RadioScene(state: state, phase: phase, fixedSeconds: fixedSeconds),
      PlateLook.train => TrainScene(
        state: state,
        phase: phase,
        fixedSeconds: fixedSeconds,
        interactive: false,
        initialCabinLight: TrainCabinLight.allOn,
      ),
    },
  );
}

/// The home of «Купе», «Приёмник» and «Аэро 2»: the moving picture above, the
/// server and the big key below it.
class SceneHomeBody extends StatelessWidget {
  static const wideBreakpoint = 840.0;

  final SceneHomeData data;
  final Widget? topActions;

  /// Notes between the server plate and the key (anti-DPI, the badge hint).
  final Widget? notes;

  /// Wide window: the always-open server list in the right column.
  final Widget? wideServers;

  /// Tests and screenshots: a fixed scene frame.
  final double? fixedSeconds;

  const SceneHomeBody({
    super.key,
    required this.data,
    this.topActions,
    this.notes,
    this.wideServers,
    this.fixedSeconds,
  });

  @override
  Widget build(BuildContext context) {
    final servers = wideServers;

    return LayoutBuilder(
      builder: (context, box) {
        final home = _home(context);
        if (servers == null || box.maxWidth < wideBreakpoint) return home;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: ClipRect(child: home)),
            SizedBox(
              width: (box.maxWidth * 0.38).clamp(320.0, 480.0),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: context.plateLook == PlateLook.aero2
                        ? ColoredBox(color: Theme.of(context).canvasColor)
                        : const PlateWall(),
                  ),
                  Padding(padding: const EdgeInsets.all(12), child: servers),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _home(BuildContext context) => switch (context.plateLook) {
    PlateLook.aero2 => _Aero2Home(this),
    PlateLook.radio => _RadioHome(this),
    _ => _TrainHome(this),
  };
}

/// Fills the page when the text fits and scrolls when large type needs more.
class _Fill extends StatelessWidget {
  final Widget child;

  const _Fill({required this.child});

  @override
  Widget build(BuildContext context) => CustomScrollView(
    // When large type does not fit, the page opens at the key, not above it.
    reverse: true,
    physics: const ClampingScrollPhysics(),
    slivers: [SliverFillRemaining(hasScrollBody: false, child: child)],
  );
}

class _TrainHome extends StatelessWidget {
  final SceneHomeBody home;

  const _TrainHome(this.home);

  @override
  Widget build(BuildContext context) {
    final colors = PlateColors.of(context);
    final data = home.data;

    return Stack(
      children: [
        const Positioned.fill(child: PlateWall()),
        _Fill(
          child: Column(
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: 200 + _boardRoom(context)),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ScenePhaseBuilder(
                          builder: (context, phase) => TrainScene(
                            state: data.state,
                            phase: phase,
                            topInset: MediaQuery.paddingOf(context).top + _boardRoom(context),
                            fixedSeconds: home.fixedSeconds,
                          ),
                        ),
                      ),
                      Center(
                        heightFactor: 1,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _TopRow(actions: home.topActions),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(22, 2, 22, 0),
                                child: PlateBox(
                                  part: PlatePart.board,
                                  padding: const EdgeInsets.fromLTRB(20, 13, 20, 14),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: _Status(title: data.title(context), details: data.details(context)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(height: 1, color: const Color(0x66000000)),
              Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ServerPlate(data: data, colors: colors),
                        ?home.notes,
                        const SizedBox(height: 8),
                        _MainKeys(data: data),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RadioHome extends StatelessWidget {
  final SceneHomeBody home;

  const _RadioHome(this.home);

  @override
  Widget build(BuildContext context) {
    final colors = PlateColors.of(context);
    final data = home.data;
    final text = MediaQuery.textScalerOf(context).scale(20) / 20;
    final status = _Status(title: data.title(context), details: data.details(context));

    return Stack(
      children: [
        const Positioned.fill(child: PlateWall()),
        _Fill(
          child: Column(
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 300),
                  child: _RadioTop(home: home, status: text <= 1.15 ? status : null),
                ),
              ),
              Container(height: 3, color: const Color(0xFF8A5F1E)),
              Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Large type does not fit the glass of the dial.
                        if (text > 1.15)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1B120C),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFB98A33), width: 2),
                            ),
                            child: status,
                          ),
                        _ServerPlate(data: data, colors: colors),
                        ?home.notes,
                        const SizedBox(height: 8),
                        _MainKeys(data: data),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The set and, on the glass of its dial, the status. The text goes with the
/// set's size, so it always lies on the glass.
class _RadioTop extends StatelessWidget {
  final SceneHomeBody home;
  final Widget? status;

  const _RadioTop({required this.home, required this.status});

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: ScenePhaseBuilder(
          builder: (context, phase) => RadioScene(
            state: home.data.state,
            phase: phase,
            dial: home.data.dial,
            dialIndex: home.data.dialIndex,
            fixedSeconds: home.fixedSeconds,
          ),
        ),
      ),
      Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: _TopRow(actions: home.topActions),
        ),
      ),
      if (status != null)
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: const _DialGlass(),
            child: FittedBox(
              alignment: Alignment.topLeft,
              child: SizedBox(width: RadioScene.statusArea.width, child: status),
            ),
          ),
        ),
    ],
  );
}

class _DialGlass extends SingleChildLayoutDelegate {
  const _DialGlass();

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final (scale, _) = RadioScene.place(constraints.biggest);

    return BoxConstraints.tight(RadioScene.statusArea.size * scale);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final (scale, origin) = RadioScene.place(size);

    return origin + RadioScene.statusArea.topLeft * scale;
  }

  @override
  bool shouldRelayout(_DialGlass oldDelegate) => false;
}

/// Height of the brand and the board, so the curtain rail stays below them.
double _boardRoom(BuildContext context) {
  final text = MediaQuery.textScalerOf(context).scale(20) / 20;

  return text <= 1.25 ? 64 + 70 * text : 64 + 92 * text;
}

class _Aero2Home extends StatelessWidget {
  final SceneHomeBody home;

  const _Aero2Home(this.home);

  @override
  Widget build(BuildContext context) {
    final colors = PlateColors.of(context);
    final data = home.data;
    final ln = context.ln;
    final night = context.isPlateNight;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final (bubbleLabel, bubbleTap) = data.trouble
        ? (ln.sceneTryAgain, data.onRetry)
        : switch (data.state) {
            VpnState.disconnected => (ln.connect, data.onConnect),
            VpnState.connecting => (ln.cancel, data.onDisconnect),
            _ => (ln.disconnect, data.onDisconnect),
          };

    return _Fill(
      child: LayoutId2(
        scene: (panelHeight) => ScenePhaseBuilder(
          builder: (context, phase) => Aero2Scene(
            state: data.state,
            phase: phase,
            // panel already includes `10 + bottom` padding, so panelHeight is the full bottom inset.
            bottomInset: panelHeight,
            // The row of the brand and the 48-pixel buttons, see _TopRow.
            topInset: MediaQuery.paddingOf(context).top + 6 + 48,
            fixedSeconds: home.fixedSeconds,
            onBubbleTap: bubbleTap,
            bubbleLabel: bubbleLabel,
          ),
        ),
        minSceneHeight: 96,
        top: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: _TopRow(actions: home.topActions),
          ),
        ),
        panel: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 0, 14, 10 + bottom),
              child: DecoratedBox(
                decoration: glassDecoration(night: night, radius: 30),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: _Status(title: data.title(context), details: data.details(context)),
                      ),
                      const SizedBox(height: 12),
                      Container(height: 1, color: colors.ink.withValues(alpha: 0.22)),
                      _ServerPlate(data: data, colors: colors),
                      ?home.notes,
                      const SizedBox(height: 6),
                      _MainKeys(data: data),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The landscape behind a panel whose height depends on the text: the scene
/// learns it after layout, so the bubble stands in the free part.
class LayoutId2 extends StatefulWidget {
  final Widget Function(double panelHeight) scene;
  final Widget top, panel;
  final double minSceneHeight;

  const LayoutId2({
    super.key,
    required this.scene,
    required this.top,
    required this.panel,
    required this.minSceneHeight,
  });

  @override
  State<LayoutId2> createState() => _LayoutId2State();
}

class _LayoutId2State extends State<LayoutId2> {
  final _panel = GlobalKey();
  double _height = 262;

  void _measure() {
    final height = _panel.currentContext?.size?.height;
    if (mounted && height != null && (height - _height).abs() > 1) setState(() => _height = height);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());

    return Stack(
      children: [
        Positioned.fill(child: widget.scene(_height)),
        Column(
          children: [
            widget.top,
            Expanded(child: SizedBox(height: widget.minSceneHeight)),
            KeyedSubtree(key: _panel, child: widget.panel),
          ],
        ),
      ],
    );
  }
}

class _TopRow extends StatelessWidget {
  final Widget? actions;

  const _TopRow({this.actions});

  @override
  Widget build(BuildContext context) {
    final colors = PlateColors.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 6, 18, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'CatTunnel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: context.plateLook == PlateLook.train ? colors.text : colors.display,
                fontWeight: switch (context.plateLook) {
                  PlateLook.radio => FontWeight.w400,
                  PlateLook.aero2 => FontWeight.w900,
                  _ => FontWeight.w700,
                },
                fontSize: context.plateLook == PlateLook.train ? 17 : 25,
                height: 1.2,
                color: colors.brand,
                shadows: context.plateLook == PlateLook.aero2 && context.isPlateNight
                    ? const [Shadow(color: Color(0x99001028), blurRadius: 8)]
                    : null,
              ),
            ),
          ),
          ?actions,
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  final String title, details;

  const _Status({required this.title, required this.details});

  @override
  Widget build(BuildContext context) {
    final colors = PlateColors.of(context);
    final glow = colors.glow == Colors.transparent ? null : [Shadow(color: colors.glow, blurRadius: 9)];

    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: colors.display,
              fontWeight: switch (context.plateLook) {
                PlateLook.radio => FontWeight.w400,
                PlateLook.aero2 => FontWeight.w900,
                _ => FontWeight.w700,
              },
              fontSize: colors.titleSize,
              height: 1.12,
              color: colors.lit,
              shadows: glow,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            details,
            style: TextStyle(
              fontFamily: colors.text,
              fontWeight: context.plateLook == PlateLook.aero2 ? FontWeight.w700 : FontWeight.w500,
              fontSize: 15,
              height: 1.25,
              color: colors.litMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ServerPlate extends StatelessWidget {
  final SceneHomeData data;
  final PlateColors colors;

  const _ServerPlate({required this.data, required this.colors});

  @override
  Widget build(BuildContext context) {
    final aero = context.plateLook == PlateLook.aero2;
    final radio = context.plateLook == PlateLook.radio;
    final content = Padding(
      padding: aero ? const EdgeInsets.fromLTRB(14, 10, 14, 10) : const EdgeInsets.fromLTRB(26, 13, 24, 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  data.serverName,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: radio ? colors.text : colors.display,
                    fontWeight: aero ? FontWeight.w900 : FontWeight.w700,
                    fontSize: radio ? 18 : 21,
                    height: 1.15,
                    color: colors.ink,
                  ),
                ),
                if (data.serverSub.isNotEmpty)
                  Text(
                    data.serverSub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: colors.text,
                      fontWeight: aero ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 14,
                      height: 1.25,
                      color: colors.inkMuted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.ink, width: 1.6)),
            ),
            child: Text(
              context.ln.sceneChange,
              style: TextStyle(
                fontFamily: colors.text,
                fontWeight: aero ? FontWeight.w800 : FontWeight.w700,
                fontSize: 15,
                height: 1.3,
                color: colors.ink,
              ),
            ),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      label: '${context.ln.sceneChange}: ${data.serverName}',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: data.onPickServer,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 66),
            child: aero ? content : PlateBox(part: PlatePart.plate, child: content),
          ),
        ),
      ),
    );
  }
}

/// Connect, cancel or disconnect; when the link dropped, try again and a
/// smaller key that switches the VPN off.
class _MainKeys extends StatelessWidget {
  final SceneHomeData data;

  const _MainKeys({required this.data});

  @override
  Widget build(BuildContext context) {
    final ln = context.ln;
    // With large type the two keys stand one under the other.
    if (data.trouble && MediaQuery.textScalerOf(context).scale(20) > 26) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BigKey(label: ln.sceneTryAgain, go: true, onTap: data.onRetry),
          const SizedBox(height: 6),
          _BigKey(label: ln.disconnect, go: false, onTap: data.onDisconnect),
        ],
      );
    }
    if (data.trouble) {
      return Row(
        children: [
          Expanded(
            child: _BigKey(label: ln.sceneTryAgain, go: true, onTap: data.onRetry),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 84,
            child: _BigKey(label: ln.disconnect, go: false, icon: Icons.stop_rounded, onTap: data.onDisconnect),
          ),
        ],
      );
    }

    return switch (data.state) {
      VpnState.disconnected => _BigKey(label: ln.connect, go: true, onTap: data.onConnect),
      VpnState.connecting => _BigKey(label: ln.cancel, go: false, onTap: data.onDisconnect),
      _ => _BigKey(label: ln.disconnect, go: false, onTap: data.onDisconnect),
    };
  }
}

class _BigKey extends StatelessWidget {
  final String label;
  final bool go;
  final IconData? icon;
  final VoidCallback onTap;

  const _BigKey({required this.label, required this.go, required this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    final colors = PlateColors.of(context);
    final look = context.plateLook;
    final aero = look == PlateLook.aero2;
    final color = go ? colors.onGo : colors.onStop;

    return PlateKey(
      part: go ? PlatePart.buttonGo : PlatePart.buttonStop,
      label: label,
      onTap: onTap,
      minHeight: aero ? 62 : 84,
      decoration: aero
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(31),
              border: Border.all(color: go ? const Color(0xFF5E9A10) : const Color(0xFFB9CDE4), width: 1.4),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: go
                    ? const [Color(0xFFD3F77C), Color(0xFFA6E436), Color(0xFF7CCB12), Color(0xFFA9EA45)]
                    : const [Color(0xFFFFFFFF), Color(0xFFEFF6FF), Color(0xFFCFE2F8), Color(0xFFE6F1FE)],
                stops: const [0, 0.48, 0.52, 1],
              ),
              boxShadow: const [BoxShadow(color: Color(0x40002A60), blurRadius: 10, offset: Offset(0, 4))],
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: icon != null
            ? Icon(icon, color: color, size: 30)
            : Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: colors.display,
                  fontWeight: switch (look) {
                    PlateLook.radio => FontWeight.w400,
                    PlateLook.aero2 => FontWeight.w900,
                    _ => FontWeight.w700,
                  },
                  fontSize: switch (look) {
                    PlateLook.radio => 27,
                    PlateLook.aero2 => 19.5,
                    _ => 25,
                  },
                  height: 1.1,
                  color: color,
                ),
              ),
      ),
    );
  }
}
