import 'dart:async';

import 'package:flutter/material.dart';
import 'package:trusttunnel/common/assets/asset_icons.dart';
import 'package:trusttunnel/common/assets/assets_images.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/router/app_routes.dart';
import 'package:trusttunnel/common/theme/appearance_preferences.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/feature/companion/widgets/cat_petting_dialog.dart';
import 'package:trusttunnel/feature/server/chains/domain/chain_status_text.dart';
import 'package:trusttunnel/feature/server/chains/widgets/chain_editor_screen.dart';
import 'package:trusttunnel/feature/server/home/domain/home_status_text.dart';
import 'package:trusttunnel/feature/server/server_details/widgets/server_details_popup.dart';
import 'package:trusttunnel/feature/server/servers/domain/server_connection_actions.dart';
import 'package:trusttunnel/feature/server/servers/widget/add_server_flow.dart';
import 'package:trusttunnel/feature/server/servers/widget/cozy/cozy_server_picker.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/server_latency_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope_aspect.dart';
import 'package:trusttunnel/feature/server/servers/widget/servers_empty_placeholder.dart';
import 'package:trusttunnel/feature/vpn/widgets/anti_dpi_status_line.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_badge_hint.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:trusttunnel/widgets/aero/aero_widgets.dart';
import 'package:trusttunnel/widgets/buttons/custom_floating_action_button.dart';
import 'package:trusttunnel/widgets/citypop/city_home.dart';
import 'package:trusttunnel/widgets/citypop/city_music.dart';
import 'package:trusttunnel/widgets/common/scaffold_messenger_provider.dart';
import 'package:trusttunnel/widgets/cozy/cozy_photo_backdrop.dart';
import 'package:trusttunnel/widgets/custom_app_bar.dart';
import 'package:trusttunnel/widgets/scaffold_wrapper.dart';
import 'package:trusttunnel/widgets/scenes/plate_style.dart';
import 'package:trusttunnel/widgets/scenes/scene_home.dart';
import 'package:trusttunnel/widgets/train/train_sound.dart';
import 'package:trusttunnel/widgets/y2k/y2k_widgets.dart';

/// The Servers tab in the «Уютный» style (AppearancePreferences): a big
/// round connect button with Marsik, the status with a session timer and
/// ping, and a card of the current server that opens [CozyServerPicker].
/// Connecting goes through [ServerConnectionActions], same as the list.
/// With [y2k] the same home is drawn in the «Y2K» style (Y2kBackdrop, chrome
/// title, ring button, glass card), with [aero] in the «Аэро» style
/// (AeroBackdrop, glossy title, glass bubble, frosted card) - the behaviour
/// stays one piece of code.
class CozyServersView extends StatefulWidget {
  /// A tt:// link that opened the app: shown as a pre-filled server form
  /// (nothing is saved until the person confirms), like the list style.
  final ServerData? deepLinkData;

  /// The «Y2K» look (AppStyle.y2k) instead of «Уютный».
  final bool y2k;

  /// The «Аэро» look (AppStyle.aero).
  final bool aero;

  /// The «City pop» look (AppStyle.cityPop): the live street scene and a cassette panel.
  final bool cityPop;

  /// One of the picture looks (AppStyle.aero2, radio, train); the theme says which.
  final bool plate;

  const CozyServersView({
    super.key,
    this.deepLinkData,
    this.y2k = false,
    this.aero = false,
    this.cityPop = false,
    this.plate = false,
  });

  /// The connect button on a phone grows with the screen: a fixed size
  /// looked small on a wide phone (about 480 dp) and right on a 360 dp one.
  static double mobileButtonSize(double screenWidth) => (screenWidth * 0.62).clamp(232.0, 300.0);

  /// Wide (desktop-style) home layout: Marsik on the left, server panel on
  /// the right. Kept at 840 dp so a vertical tablet (e.g. 711 dp wide) still
  /// gets the phone layout instead of a cramped two-pane view.
  static const double wideLayoutBreakpoint = 840;

  static bool useWideLayout(BuildContext context) => MediaQuery.sizeOf(context).width >= wideLayoutBreakpoint;

  @override
  State<CozyServersView> createState() => _CozyServersViewState();
}

class _CozyServersViewState extends State<CozyServersView> with WidgetsBindingObserver {
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

  /// When the VPN was seen reaching "connected" - the session timer counts
  /// from here (from app start if it was already connected then).
  DateTime? _connectedSince;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final deepLinkData = widget.deepLinkData;
    if (deepLinkData != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pushServerDetailsScreen(preloadedData: deepLinkData);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  /// The one-second timer rebuilds only the session label. While the app
  /// is not visible (in the background, screen off, update sheet) no one
  /// sees it, so it pauses and the label keeps counting from the same
  /// starting moment on resume.
  void _syncSessionTicker() {
    // Null lifecycle (desktop before the first change) counts as visible.
    final state = WidgetsBinding.instance.lifecycleState;
    final run = _connectedSince != null && (state == null || state == AppLifecycleState.resumed);
    if (run && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!run && _ticker != null) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncSessionTicker();

  void _trackSession(VpnState state) {
    if (state == VpnState.connected) {
      if (_connectedSince == null) {
        _connectedSince = DateTime.now();
        _syncSessionTicker();
      }
    } else if (state == VpnState.disconnected && _connectedSince != null) {
      _connectedSince = null;
      _syncSessionTicker();
    }
  }

  @override
  Widget build(BuildContext context) {
    final serversScope = ServersScope.controllerOf(context, aspect: ServersScopeAspect.servers);
    final selectedScope = ServersScope.controllerOf(context, aspect: ServersScopeAspect.selectedServer);
    final servers = serversScope.servers;
    final picked = selectedScope.selectedServer;
    final selectedChain = selectedScope.selectedChain;
    final chainTarget = selectedChain == null ? null : serversScope.resolveChain(selectedChain);
    final vpnController = VpnScope.vpnControllerOf(context);
    final vpnState = vpnController.state;
    final current = picked ?? (servers.isEmpty ? null : servers.first);
    final state = chainTarget != null
        ? vpnState
        : (picked != null && current?.id == picked.id ? vpnState : VpnState.disconnected);

    _trackSession(state);

    return ValueListenableBuilder(
      valueListenable: vpnController.chainStatusListenable,
      builder: (context, hopStatus, _) => ValueListenableBuilder(
        valueListenable: vpnController.lastConnectFailureListenable,
        builder: (context, lastFailure, _) {
          final chainHome = chainTarget == null
              ? null
              : describeChainHome(context.ln, target: chainTarget, state: state, hopStatus: hopStatus);
          final homeP2p = chainTarget == null && current != null && current.serverData.isP2p
              ? describeHomeStatus(context.ln, state: state, lastFailure: lastFailure)
              : null;

          if (widget.cityPop && (current != null || chainTarget != null)) {
            return _buildCityPop(context, servers, current, chainTarget, chainHome, homeP2p, state);
          }
          if (widget.plate && (current != null || chainTarget != null)) {
            return _buildPlate(context, servers, current, chainTarget, chainHome, homeP2p, state);
          }

          return _buildStandardHome(context, servers, current, chainTarget, chainHome, homeP2p, state);
        },
      ),
    );
  }

  Widget _buildStandardHome(
    BuildContext context,
    List<Server> servers,
    Server? current,
    ChainTarget? chainTarget,
    ChainHomePresentation? chainHome,
    HomeServerPresentation? homeP2p,
    VpnState state,
  ) {
    final y2k = widget.y2k;
    final aero = widget.aero;
    final cozyBg = !y2k && !aero && AppearancePreferences.hasCozyBackground;
    final hasTarget = current != null || chainTarget != null;
    final connectLabel = state == VpnState.connected ? context.ln.disconnect : context.ln.connect;
    void onTapConnect() => _onTargetConnectTap(context, current, chainTarget, state);
    Widget connectButton({double? size}) => aero
        ? AeroConnectButton(
            state: state,
            label: connectLabel,
            size: size == null ? 208 : size * 0.9,
            onTap: onTapConnect,
          )
        : y2k
        ? Y2kConnectButton(
            state: state,
            label: connectLabel,
            size: size == null ? 196 : size * 0.88,
            onTap: onTapConnect,
          )
        : _backed(
            cozyBg,
            circle: true,
            _ConnectButton(state: state, size: size ?? 224, onTap: onTapConnect),
          );

    final cardTitle = chainHome?.serverTitle ?? current?.serverData.name ?? '';
    final cardSubtitle = chainHome?.serverSubtitle ?? homeP2p?.serverSubtitle ?? current?.serverData.ipAddress ?? '';
    final aeroDisplayServer = (chainHome != null || homeP2p != null) && current != null
        ? current.copyWith(
            serverData: current.serverData.copyWith(name: cardTitle, ipAddress: cardSubtitle),
          )
        : current;

    final scaffold = Scaffold(
      backgroundColor: y2k || aero || cozyBg ? Colors.transparent : null,
      appBar: aero
          ? AppBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              centerTitle: true,
              title: const AeroTitle('CatTunnel'),
            )
          : y2k
          ? AppBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              centerTitle: true,
              title: const Y2kChromeTitle('CATTUNNEL'),
            )
          : const CustomAppBar(title: 'CatTunnel'),
      body: !hasTarget
          ? const ServersEmptyPlaceholder()
          : !CozyServersView.useWideLayout(context)
          ? ListView(
              // Room for the bottom buttons, which grow with the font.
              padding: EdgeInsets.fromLTRB(24, 16, 24, 72 + 48 * MediaQuery.textScalerOf(context).scale(1)),
              children: [
                Center(child: connectButton(size: CozyServersView.mobileButtonSize(MediaQuery.sizeOf(context).width))),
                const AntiDpiStatusLine(),
                SizedBox(height: aero ? 8 : 24),
                if (aero)
                  Center(
                    child: AeroGlass(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                      child: _StatusBlock(
                        state: state,
                        connectedSince: _connectedSince,
                        server: current,
                        chainHome: chainHome,
                        homeP2p: homeP2p,
                      ),
                    ),
                  )
                else if (cozyBg)
                  Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.colors.background.withValues(alpha: 0.86),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        child: _StatusBlock(
                          state: state,
                          connectedSince: _connectedSince,
                          server: current,
                          chainHome: chainHome,
                          homeP2p: homeP2p,
                        ),
                      ),
                    ),
                  )
                else
                  _StatusBlock(
                    state: state,
                    connectedSince: _connectedSince,
                    server: current,
                    chainHome: chainHome,
                    homeP2p: homeP2p,
                  ),
                const VpnBadgeHint(padding: EdgeInsets.only(top: 16)),
                const SizedBox(height: 24),
                if (aero && aeroDisplayServer != null)
                  _AeroServerCard(
                    server: aeroDisplayServer,
                    onTap: () => _openPicker(context, servers, current, chainTarget, state),
                  )
                else if (y2k)
                  _Y2kServerCard(
                    server: current,
                    titleOverride: chainHome?.serverTitle,
                    subtitleOverride: chainHome?.serverSubtitle ?? homeP2p?.serverSubtitle,
                    onTap: () => _openPicker(context, servers, current, chainTarget, state),
                  )
                else
                  _backed(
                    cozyBg,
                    _CurrentServerCard(
                      title: cardTitle,
                      subtitle: cardSubtitle,
                      onTap: () => _openPicker(context, servers, current, chainTarget, state),
                    ),
                  ),
                if (y2k) ...[
                  const SizedBox(height: 14),
                  const _Y2kTechRow(),
                ],
              ],
            )
          // Wide (desktop) window: Marsik and the status on the left, the
          // server list always open on the right. Narrower than 840 px
          // it's the phone layout above.
          : CozyWideLayoutView(
              corner: const CatPettingButton(),
              leftChildren: [
                connectButton(size: 260),
                const AntiDpiStatusLine(),
                const SizedBox(height: 28),
                if (cozyBg)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.colors.background.withValues(alpha: 0.86),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      child: _StatusBlock(
                        state: state,
                        connectedSince: _connectedSince,
                        server: current,
                        chainHome: chainHome,
                        homeP2p: homeP2p,
                      ),
                    ),
                  )
                else
                  _StatusBlock(
                    state: state,
                    connectedSince: _connectedSince,
                    server: current,
                    chainHome: chainHome,
                    homeP2p: homeP2p,
                  ),
                const VpnBadgeHint(padding: EdgeInsets.only(top: 16)),
              ],
              serverPanel: Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 16, 16),
                child: SizedBox(
                  width: (MediaQuery.sizeOf(context).width * 0.38).clamp(320.0, 480.0),
                  child: Material(
                    color: context.colors.backgroundSystem,
                    borderRadius: BorderRadius.circular(28),
                    clipBehavior: Clip.antiAlias,
                    child: CozyServerPicker.panel(
                      currentId: current?.id ?? '',
                      currentChainId: chainTarget?.chain.id,
                      onOpenDetails: (server) => _openServerDetails(context, server),
                      onOpenChainDetails: (chain) => _openChainEditor(context, chain),
                      onPick: (server) => _switchToServer(context, server, current, chainTarget, state),
                      onPickChain: (chain) => _switchToChain(context, chain, chainTarget, state),
                      onAdd: () => presentAddServerFlow(context, pushServerDetails: _pushServerDetailsScreen),
                    ),
                  ),
                ),
              ),
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: hasTarget && CozyServersView.useWideLayout(context)
          ? null
          : SizedBox(
              width: double.infinity,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(left: 16),
                    child: CatPettingButton(),
                  ),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 16),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: CustomFloatingActionButton.extended(
                          icon: AssetIcons.add,
                          onPressed: () => presentAddServerFlow(context, pushServerDetails: _pushServerDetailsScreen),
                          label: context.ln.addServers,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );

    return ScaffoldWrapper(
      readable: false,
      y2kLoud: !widget.plate,
      child: ScaffoldMessenger(
        key: _scaffoldMessengerKey,
        child: scaffold,
      ),
    );
  }

  /// «City pop» on a phone: the scene is the page, the cassette panel holds the
  /// server and the keys. The same connect/switch code as the other looks.
  Widget _buildCityPop(
    BuildContext context,
    List<Server> servers,
    Server? current,
    ChainTarget? chainTarget,
    ChainHomePresentation? chainHome,
    HomeServerPresentation? homeP2p,
    VpnState state,
  ) {
    final latency = current == null || chainTarget != null
        ? null
        : ServerLatencyScope.of(context).resultFor(current.id);
    final since = _connectedSince;
    final serverName = chainHome?.serverTitle ?? current!.serverData.name;
    final serverSub = chainHome != null
        ? (chainHome.statusDetail ?? chainHome.serverSubtitle)
        : homeP2p != null
        ? (homeP2p.statusDetail ?? homeP2p.serverSubtitle)
        : current!.serverData.missingFromSubscription
        ? context.ln.subscriptionServerGone
        : current.serverData.subscriptionOverride
        ? context.ln.subscriptionDifferent
        : current.serverData.ipAddress;

    return ScaffoldWrapper(
      readable: false,
      y2kLoud: true,
      child: ScaffoldMessenger(
        key: _scaffoldMessengerKey,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: CityHomeBody(
            state: state,
            serverName: serverName,
            serverSub: serverSub,
            pingMs: latency?.latency?.inMilliseconds,
            session: since == null ? null : DateTime.now().difference(since),
            onPlay: () {
              if (state == VpnState.disconnected) {
                unawaited(_connectTarget(context, current, chainTarget));
              } else if (cityIsTrouble(state)) {
                unawaited(_reconnectTarget(context, current, chainTarget));
              }
            },
            onStop: () {
              if (state != VpnState.disconnected) unawaited(ServerConnectionActions.disconnect(context));
            },
            onPickServer: () => _openPicker(context, servers, current, chainTarget, state),
            wideServers: CozyServersView.useWideLayout(context)
                ? Material(
                    color: context.colors.backgroundSystem,
                    borderRadius: BorderRadius.circular(28),
                    clipBehavior: Clip.antiAlias,
                    child: CozyServerPicker.panel(
                      currentId: current?.id ?? '',
                      currentChainId: chainTarget?.chain.id,
                      onOpenDetails: (server) => _openServerDetails(context, server),
                      onOpenChainDetails: (chain) => _openChainEditor(context, chain),
                      onPick: (server) => _switchToServer(context, server, current, chainTarget, state),
                      onPickChain: (chain) => _switchToChain(context, chain, chainTarget, state),
                      onAdd: () => presentAddServerFlow(context, pushServerDetails: _pushServerDetailsScreen),
                    ),
                  )
                : null,
            topActions: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CityMusicScope(
                  builder: (context, on, toggle) => _CityRoundButton(
                    icon: on ? Icons.music_note_rounded : Icons.music_off_rounded,
                    tooltip: on ? context.ln.cityMusicOff : context.ln.cityMusicOn,
                    onTap: toggle,
                  ),
                ),
                const SizedBox(width: 8),
                const CatPettingButton(),
                const SizedBox(width: 8),
                _CityRoundButton(
                  icon: Icons.add_rounded,
                  tooltip: context.ln.addServers,
                  onTap: () => presentAddServerFlow(context, pushServerDetails: _pushServerDetailsScreen),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// «Аэро 2», «Приёмник», «Купе»: the moving picture with the panel under it.
  Widget _buildPlate(
    BuildContext context,
    List<Server> servers,
    Server? current,
    ChainTarget? chainTarget,
    ChainHomePresentation? chainHome,
    HomeServerPresentation? homeP2p,
    VpnState state,
  ) {
    final result = current == null || chainTarget != null
        ? null
        : ServerLatencyScope.of(context).resultFor(current.id);
    final since = _connectedSince;
    final listed = current == null ? servers : sortServersForDial(servers, current);
    final serverName = chainHome?.serverTitle ?? current!.serverData.name;
    final serverSub = chainHome != null
        ? (chainHome.statusDetail ?? chainHome.serverSubtitle)
        : homeP2p != null
        ? (homeP2p.statusDetail ?? homeP2p.serverSubtitle)
        : current!.serverData.missingFromSubscription
        ? context.ln.subscriptionServerGone
        : current.serverData.subscriptionOverride
        ? context.ln.subscriptionDifferent
        : current.serverData.ipAddress;

    return ScaffoldWrapper(
      readable: false,
      y2kLoud: true,
      child: ScaffoldMessenger(
        key: _scaffoldMessengerKey,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SceneHomeBody(
            data: SceneHomeData(
              state: state,
              serverName: serverName,
              serverSub: serverSub,
              pingMs: result?.latency?.inMilliseconds,
              unreachable: result != null && result.latency == null,
              session: since == null ? null : DateTime.now().difference(since),
              dial: [for (final server in listed) server.serverData.name],
              dialIndex: current == null ? 0 : listed.indexWhere((server) => server.id == current.id),
              onConnect: () => unawaited(_connectTarget(context, current, chainTarget)),
              onDisconnect: () => unawaited(ServerConnectionActions.disconnect(context)),
              onRetry: () => unawaited(_reconnectTarget(context, current, chainTarget)),
              onPickServer: () => _openPicker(context, servers, current, chainTarget, state),
            ),
            notes: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AntiDpiStatusLine(color: context.sceneNoteColor),
                const VpnBadgeHint(padding: EdgeInsets.only(top: 8)),
              ],
            ),
            wideServers: CozyServersView.useWideLayout(context)
                ? Material(
                    color: context.colors.backgroundSystem,
                    borderRadius: BorderRadius.circular(28),
                    clipBehavior: Clip.antiAlias,
                    child: CozyServerPicker.panel(
                      currentId: current?.id ?? '',
                      currentChainId: chainTarget?.chain.id,
                      onOpenDetails: (server) => _openServerDetails(context, server),
                      onOpenChainDetails: (chain) => _openChainEditor(context, chain),
                      onPick: (server) => _switchToServer(context, server, current, chainTarget, state),
                      onPickChain: (chain) => _switchToChain(context, chain, chainTarget, state),
                      onAdd: () => presentAddServerFlow(context, pushServerDetails: _pushServerDetailsScreen),
                    ),
                  )
                : null,
            topActions: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (context.plateLook == PlateLook.train) ...[
                  TrainSoundScope(
                    active: state == VpnState.connected,
                    builder: (context, on, toggle) => _CityRoundButton(
                      icon: on ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                      tooltip: on ? context.ln.trainSoundOff : context.ln.trainSoundOn,
                      onTap: toggle,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                const CatPettingButton(),
                const SizedBox(width: 8),
                _CityRoundButton(
                  icon: Icons.add_rounded,
                  tooltip: context.ln.addServers,
                  onTap: () => presentAddServerFlow(context, pushServerDetails: _pushServerDetailsScreen),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _connectTarget(BuildContext context, Server? server, ChainTarget? chainTarget) async {
    if (chainTarget != null) {
      if (!chainTarget.isReady) {
        await _openChainEditor(context, chainTarget.chain);
        return;
      }
      await ServerConnectionActions.connectChain(context, chainTarget);
      return;
    }
    if (server != null) {
      await ServerConnectionActions.connect(context, server);
    }
  }

  Future<void> _reconnectTarget(BuildContext context, Server? server, ChainTarget? chainTarget) async {
    await ServerConnectionActions.disconnect(context);
    if (context.mounted) await _connectTarget(context, server, chainTarget);
  }

  Future<void> _onTargetConnectTap(
    BuildContext context,
    Server? server,
    ChainTarget? chainTarget,
    VpnState state,
  ) => state == VpnState.disconnected
      ? _connectTarget(context, server, chainTarget)
      : ServerConnectionActions.disconnect(context);

  Future<void> _openPicker(
    BuildContext context,
    List<Server> servers,
    Server? current,
    ChainTarget? chainTarget,
    VpnState state,
  ) async {
    final chosen = await CozyServerPicker.showTarget(
      context,
      currentId: current?.id ?? '',
      currentChainId: chainTarget?.chain.id,
      onOpenDetails: (server) => _openServerDetails(context, server),
      onOpenChainDetails: (chain) => _openChainEditor(context, chain),
    );
    if (chosen == null || !context.mounted) return;
    if (chosen is Chain) {
      await _switchToChain(context, chosen, chainTarget, state);
    } else if (chosen is Server) {
      await _switchToServer(context, chosen, current, chainTarget, state);
    }
  }

  /// Makes [chosen] the current server; while connected, reconnects to it.
  Future<void> _switchToServer(
    BuildContext context,
    Server chosen,
    Server? current,
    ChainTarget? chainTarget,
    VpnState state,
  ) async {
    if (chainTarget == null && chosen.id == current?.id) return;

    if (state == VpnState.disconnected) {
      ServersScope.controllerOf(context, listen: false).pickServer(chosen.id);
    } else {
      await ServerConnectionActions.disconnect(context);
      if (context.mounted) await ServerConnectionActions.connect(context, chosen);
    }
  }

  /// Makes [chosen] the current chain; while connected, reconnects to it.
  Future<void> _switchToChain(
    BuildContext context,
    Chain chosen,
    ChainTarget? currentChain,
    VpnState state,
  ) async {
    if (currentChain?.chain.id == chosen.id) return;
    final scope = ServersScope.controllerOf(context, listen: false);
    final target = scope.resolveChain(chosen);
    if (!target.isReady) {
      await _openChainEditor(context, chosen);
      return;
    }

    if (state == VpnState.disconnected) {
      scope.pickChain(chosen.id);
    } else {
      await ServerConnectionActions.disconnect(context);
      if (context.mounted) await ServerConnectionActions.connectChain(context, target);
    }
  }

  Future<void> _openChainEditor(BuildContext context, Chain chain) async {
    final controller = ServersScope.controllerOf(context, listen: false);
    await context.push(ChainEditorScreen(existing: chain));
    controller.fetchServers();
  }

  Future<void> _openServerDetails(BuildContext context, Server server) async {
    final controller = ServersScope.controllerOf(context, listen: false);
    await context.push(ServerDetailsPopUp(serverId: server.id));
    controller.fetchServers();
  }

  Future<void> _pushServerDetailsScreen({ServerData? preloadedData}) async {
    final controller = ServersScope.controllerOf(context, listen: false);
    await context.push(
      ScaffoldMessengerProvider(
        value: _scaffoldMessengerKey.currentState ?? ScaffoldMessenger.of(context),
        child: preloadedData != null
            ? ServerDetailsPopUp.preloaded(preloadedData: preloadedData)
            : const ServerDetailsPopUp(),
      ),
      route: AppRoutes.serverDetails,
    );
    controller.fetchServers();
  }
}

/// Veil backing behind the connect button / server card over a cozy photo.
Widget _backed(bool on, Widget child, {bool circle = false}) =>
    on ? CozyVeilBacking(circle: circle, child: child) : child;

bool _isTrouble(VpnState state) => switch (state) {
  VpnState.waitingForRecovery || VpnState.recovering || VpnState.waitingForNetwork => true,
  _ => false,
};

/// The big round button: Marsik sleeps when off, fiddles with a gear while
/// connecting, holds the shield when on and worries when the link dropped.
class _ConnectButton extends StatelessWidget {
  final VpnState state;
  final VoidCallback onTap;

  /// Diameter: 224 on the phone, larger in the wide window.
  final double size;

  const _ConnectButton({required this.state, required this.onTap, this.size = 224});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final connected = state == VpnState.connected;
    final busy = state == VpnState.connecting || _isTrouble(state);
    final ringColor = _isTrouble(state) ? colors.attention : colors.accent;
    final image = switch (state) {
      VpnState.connected => AssetImages.catShield,
      VpnState.connecting => AssetImages.catGear,
      VpnState.disconnected => AssetImages.catSleeping,
      _ => AssetImages.catAlert,
    };

    return Semantics(
      button: true,
      label: connected ? context.ln.disconnect : context.ln.connect,
      child: SizedBox(
        width: size + 24,
        height: size + 24,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (busy)
              SizedBox(
                width: size + 16,
                height: size + 16,
                child: CircularProgressIndicator(strokeWidth: 5, color: ringColor),
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: connected ? colors.blend : colors.backgroundAdditional,
                border: Border.all(
                  color: connected ? colors.accent : (busy ? ringColor : colors.backgroundSystem),
                  width: 4,
                ),
                boxShadow: [
                  if (connected)
                    BoxShadow(color: colors.accent.withValues(alpha: 0.35), blurRadius: 32, spreadRadius: 2),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.all(36),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Image.asset(image, key: ValueKey(image)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBlock extends StatelessWidget {
  final VpnState state;
  final DateTime? connectedSince;
  final Server? server;
  final ChainHomePresentation? chainHome;
  final HomeServerPresentation? homeP2p;

  const _StatusBlock({
    required this.state,
    required this.connectedSince,
    required this.server,
    this.chainHome,
    this.homeP2p,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title =
        chainHome?.statusTitle ??
        homeP2p?.statusTitle ??
        switch (state) {
          VpnState.connected => context.ln.trayStatusConnected,
          VpnState.disconnected => context.ln.trayStatusDisconnected,
          _ => context.ln.trayStatusConnecting,
        };
    final latency = server != null && chainHome == null ? ServerLatencyScope.of(context).resultFor(server!.id) : null;
    final overrideDetail = chainHome?.statusDetail ?? homeP2p?.statusDetail;
    final details = <String>[
      if (overrideDetail != null)
        overrideDetail
      else ...[
        if (state == VpnState.connected && connectedSince != null)
          context.ln.cozySessionTime(_formatDuration(DateTime.now().difference(connectedSince!))),
        if (latency?.latency != null) context.ln.cozyPing(latency!.latency!.inMilliseconds),
      ],
    ];

    final titleColor = state == VpnState.connected ? colors.accent : colors.neutralBlack;

    return Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: context.textTheme.headlineSmall?.copyWith(color: titleColor),
        ),
        const SizedBox(height: 6),
        Text(
          details.isEmpty ? (state == VpnState.disconnected ? context.ln.cozyTapToConnect : '') : details.join(' · '),
          textAlign: TextAlign.center,
          style: context.textTheme.bodyMedium?.copyWith(color: colors.neutralDark),
        ),
      ],
    );
  }

  static String _formatDuration(Duration duration) {
    String two(int value) => value.toString().padLeft(2, '0');

    return '${two(duration.inHours)}:${two(duration.inMinutes % 60)}:${two(duration.inSeconds % 60)}';
  }
}

class _CurrentServerCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _CurrentServerCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Material(
      color: colors.backgroundAdditional,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.ln.cozyServer,
                      style: context.textTheme.labelMedium?.copyWith(color: colors.neutralDark),
                    ),
                    const SizedBox(height: 4),
                    Text(title, style: context.textTheme.titleMedium),
                    Text(
                      subtitle,
                      style: context.textTheme.bodySmall?.copyWith(color: colors.neutralDark),
                    ),
                  ],
                ),
              ),
              Icon(Icons.expand_more_rounded, color: colors.neutralDark),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Y2K»: the current server on a clipped glass card.
class _Y2kServerCard extends StatelessWidget {
  final Server? server;
  final String? titleOverride;
  final String? subtitleOverride;
  final VoidCallback onTap;

  const _Y2kServerCard({
    required this.server,
    this.titleOverride,
    this.subtitleOverride,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final latency = titleOverride == null && server != null
        ? ServerLatencyScope.of(context).resultFor(server!.id)?.latency
        : null;

    return Y2kGlassCard(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Y2kMicro(context.ln.cozyServer),
                  const SizedBox(height: 4),
                  Text(
                    titleOverride ?? server?.serverData.name ?? '',
                    style: context.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Y2kMicro(subtitleOverride ?? server?.serverData.ipAddress ?? '', color: Y2kColors.dim),
                ],
              ),
            ),
            if (latency != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  context.ln.cozyPing(latency.inMilliseconds),
                  style: context.textTheme.titleSmall?.copyWith(color: Y2kColors.glow),
                ),
              ),
            const Icon(Icons.expand_more_rounded, color: Y2kColors.steel),
          ],
        ),
      ),
    );
  }
}

/// «Y2K»: three thin technical captions under the card.
class _Y2kTechRow extends StatelessWidget {
  const _Y2kTechRow();

  @override
  Widget build(BuildContext context) => const Row(
    children: [
      Expanded(
        child: _Y2kTechCell(top: 'trusttunnel', bottom: 'http/2'),
      ),
      SizedBox(width: 8),
      Expanded(
        child: _Y2kTechCell(top: 'encryption', bottom: 'age x25519'),
      ),
      SizedBox(width: 8),
      Expanded(
        child: _Y2kTechCell(top: 'anti-dpi', bottom: 'on', accent: true),
      ),
    ],
  );
}

class _Y2kTechCell extends StatelessWidget {
  final String top, bottom;
  final bool accent;

  const _Y2kTechCell({required this.top, required this.bottom, this.accent = false});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: (accent ? Y2kColors.warn : Y2kColors.steel).withValues(alpha: 0.5)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Y2kMicro(top, color: Y2kColors.dim),
          Y2kMicro(bottom, color: accent ? Y2kColors.warn : Colors.white),
        ],
      ),
    ),
  );
}

/// «Аэро»: the current server on frosted glass, with a glossy globe.
/// The small round "+" on the City pop home (add servers).
class _CityRoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CityRoundButton({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: context.colors.backgroundElevated,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(width: 48, height: 48, child: Icon(icon, color: context.colors.neutralBlack)),
      ),
    ),
  );
}

class _AeroServerCard extends StatelessWidget {
  final Server server;
  final VoidCallback onTap;

  const _AeroServerCard({required this.server, required this.onTap});

  @override
  Widget build(BuildContext context) => AeroServerCardView(
    server: server,
    latency: ServerLatencyScope.of(context).resultFor(server.id)?.latency,
    onTap: onTap,
  );
}

/// The Aero server card itself, with the ping already measured: the home
/// screen shots render it without the app's scopes.
@visibleForTesting
class AeroServerCardView extends StatelessWidget {
  final Server server;
  final Duration? latency;
  final VoidCallback onTap;

  const AeroServerCardView({super.key, required this.server, required this.latency, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final latency = this.latency;

    return AeroGlass(
      onTap: onTap,
      drops: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.3, -0.4),
                colors: [Color(0xFF8FD0FF), Color(0xFF2386F0), Color(0xFF0B4FB0)],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.85)),
              boxShadow: const [BoxShadow(color: Color(0x4D003C8C), blurRadius: 8, offset: Offset(0, 3))],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Icon(Icons.public_rounded, color: Colors.white, size: 26),
                Positioned(
                  top: 3,
                  left: 8,
                  right: 8,
                  height: 18,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.all(Radius.elliptical(30, 18)),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.white.withValues(alpha: 0.7), Colors.white.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  server.serverData.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: colors.neutralBlack,
                  ),
                ),
                // One line: an address broken at its ":" reads as two things.
                Text(
                  server.serverData.ipAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: colors.neutralDark),
                ),
                // Under the address, not beside the name: beside it the chip
                // took the name's width on a narrow phone or a large font.
                if (latency != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: (context.isAeroNight ? AeroColors.limeNight : AeroColors.lime).withValues(alpha: 0.28),
                    ),
                    child: Text(
                      context.ln.cozyPing(latency.inMilliseconds),
                      style: context.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: context.isAeroNight ? const Color(0xFFC9FF6A) : const Color(0xFF2F6D0A),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Icon(Icons.expand_more_rounded, color: colors.neutralDark),
        ],
      ),
    );
  }
}

/// Wide (desktop/tablet) home layout extracted so it can be rendered in
/// tests without the app's scopes: the left column children and the server
/// panel are passed in by the caller.
@visibleForTesting
class CozyWideLayoutView extends StatelessWidget {
  final List<Widget> leftChildren;
  final Widget serverPanel;

  /// Bottom left under Marsik: the petting button in the app; a test leaves
  /// it out (it needs the app's scopes).
  final Widget? corner;

  const CozyWideLayoutView({
    super.key,
    required this.leftChildren,
    required this.serverPanel,
    this.corner,
  });

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: leftChildren,
                ),
              ),
            ),
            if (corner != null) Positioned(left: 16, bottom: 16, child: corner!),
          ],
        ),
      ),
      serverPanel,
    ],
  );
}
