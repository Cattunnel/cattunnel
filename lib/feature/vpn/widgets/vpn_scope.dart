import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/connection_notifications_settings_repository.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/feature/app/controller/app_window_controller.dart';
import 'package:trusttunnel/feature/menu_bar/tray_manager/macos/macos_exit_dialog.dart';
import 'package:trusttunnel/feature/security/domain/security_settings.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_status.dart';
import 'package:trusttunnel/feature/vpn/domain/chain_hop_status.dart';
import 'package:trusttunnel/feature/vpn/domain/services/vpn_connection_notifier.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_connection_orchestrator.dart';
import 'package:trusttunnel/feature/vpn/models/log_controller.dart';
import 'package:trusttunnel/feature/vpn/models/vpn_aspect.dart';
import 'package:trusttunnel/feature/vpn/models/vpn_controller.dart';
import 'package:vpn_plugin/models/connect_failure.dart';

export 'package:trusttunnel/feature/vpn/domain/anti_dpi_status.dart';

/// {@template vpn_scope_on_start_callback}
/// Signature of the "start VPN" operation used by [VpnScope].
/// {@endtemplate}
typedef UpdateVpnCallback =
    Future<void> Function({
      required Server server,
      required RoutingProfile routingProfile,
      required List<String> excludedRoutes,
      required VpnConfigurationLogLevel logLevel,
    });

typedef StartChainVpnCallback =
    Future<void> Function({
      required ChainTarget target,
      required RoutingProfile routingProfile,
      required List<String> excludedRoutes,
      required VpnConfigurationLogLevel logLevel,
    });

/// {@template vpn_scope}
/// Provides access to VPN state, logs, and control operations to a widget subtree.
///
/// Connection lifecycle, anti-DPI technique rounds, proxy syncing, and log
/// buffering live in [VpnConnectionOrchestrator]; this widget binds that
/// orchestrator to Flutter's [InheritedModel], app lifecycle, and notifications.
/// {@endtemplate}
class VpnScope extends StatefulWidget {
  /// Raised when a start never left "disconnected" - the VPN didn't even
  /// begin connecting (e.g. the system refused the VPN interface);
  /// ConnectionWatchdog shows Marsik's alert and resets it.
  static final startDidNotBegin = ValueNotifier<bool>(false);

  /// Raised when anti-DPI "auto" went through every technique and none
  /// connected; ConnectionWatchdog shows Marsik's alert and resets it.
  static final antiDpiAutoFailed = ValueNotifier<bool>(false);

  /// What the anti-DPI "auto" is doing right now, for the line under the
  /// connect button; null when there is nothing to say.
  static final antiDpiStatus = ValueNotifier<AntiDpiStatus?>(null);

  final AppWindowController? appWindowController;

  /// Repository used to start/stop the VPN and to listen for state/log updates.
  final VpnRepository vpnRepository;

  /// Initial state exposed before the repository provides real state updates.
  final VpnState initialState;

  /// Widget subtree that receives access to the scope.
  final Widget child;

  /// {@macro vpn_scope}
  const VpnScope({
    required this.appWindowController,
    required this.child,
    required this.vpnRepository,
    this.initialState = VpnState.disconnected,
    super.key,
  });

  @override
  State<VpnScope> createState() => _VpnScopeState();

  static VpnController? vpnControllerMaybeOf(BuildContext context, {bool listen = true}) =>
      _accessScope(context, listen: listen, aspect: VpnAspect.vpn);

  static VpnController vpnControllerOf(BuildContext context, {bool listen = true}) =>
      _accessScope(context, listen: listen, aspect: VpnAspect.vpn) ?? _notFoundInheritedWidgetOfExactType();

  static LogController? logsControllerMaybeOf(BuildContext context, {bool listen = true}) =>
      _accessScope(context, listen: listen, aspect: VpnAspect.logs);

  static LogController logsControllerOf(BuildContext context, {bool listen = true}) =>
      _accessScope(context, listen: listen, aspect: VpnAspect.logs) ?? _notFoundInheritedWidgetOfExactType();

  /// Subscribes to the native query log stream while a query-log view is mounted.
  /// Returns an unsubscribe callback to invoke from `dispose`.
  static VoidCallback subscribeLogs(BuildContext context) {
    final scope = _accessScope(context, listen: false);
    if (scope == null) return () {};
    scope._onAttachLogs();
    var detached = false;

    return () {
      if (detached) return;
      detached = true;
      scope._onDetachLogs();
    };
  }

  static _InheritedVpnScope? _accessScope(BuildContext context, {bool listen = true, VpnAspect? aspect}) => (listen
      ? InheritedModel.inheritFrom<_InheritedVpnScope>(
          context,
          aspect: aspect,
        )
      : context.getElementForInheritedWidgetOfExactType<_InheritedVpnScope>()?.widget as _InheritedVpnScope?);

  static Never _notFoundInheritedWidgetOfExactType() => throw ArgumentError(
    'Out of scope, not found inherited widget '
        'a _InheritedVpnScope of the exact type',
    'out_of_scope',
  );
}

class _VpnScopeState extends State<VpnScope> {
  late final VpnConnectionOrchestrator _orchestrator;
  late final AppLifecycleListener _appLifecycleListener;
  late final ConnectionNotificationsSettingsRepository _connectionNotificationsSettingsRepository;
  final VpnConnectionNotifier _connectionNotifier = VpnConnectionNotifier();

  @override
  void initState() {
    super.initState();
    _connectionNotificationsSettingsRepository = context.repositoryFactory.connectionNotificationsSettingsRepository;
    _orchestrator = VpnConnectionOrchestrator(
      vpnRepository: widget.vpnRepository,
      preferences: context.dependencyFactory.sharedPreferences,
      initialState: widget.initialState,
      startDidNotBegin: VpnScope.startDidNotBegin,
      antiDpiAutoFailed: VpnScope.antiDpiAutoFailed,
      antiDpiStatus: VpnScope.antiDpiStatus,
      isAppInFront: () => mounted && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      onStateTransition: _maybeNotifyStateChange,
    );
    _appLifecycleListener = AppLifecycleListener(
      onResume: _onAppResumed,
      onInactive: _onAppBackgrounded,
      onHide: _onAppBackgrounded,
      onPause: _onAppBackgrounded,
      onExitRequested: _onExitRequested,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(
      [
        _orchestrator.stateListenable,
        _orchestrator.logsListenable,
      ],
    ),
    builder: (_, child) => _InheritedVpnScope(
      logs: _orchestrator.logs,
      state: _orchestrator.state,
      readLiveState: () => _orchestrator.state,
      stateListenable: _orchestrator.stateListenable,
      chainStatusListenable: _orchestrator.chainStatusListenable,
      lastConnectFailureListenable: _orchestrator.lastConnectFailureListenable,
      onAttachLogs: _orchestrator.attachLogsListener,
      onDetachLogs: _orchestrator.detachLogsListener,
      onStart: _orchestrator.start,
      onStartChain: _orchestrator.startChain,
      onStop: _orchestrator.stop,
      onUpdate: _orchestrator.updateConfiguration,
      onDeleteConfiguration: _orchestrator.deleteConfiguration,
      child: child!,
    ),
    child: widget.child,
  );

  Future<void> _maybeNotifyStateChange({
    required VpnState previousState,
    required VpnState state,
    required bool autoSwitching,
    required String? lastServerName,
  }) async {
    if (!mounted) {
      return;
    }
    final isConnectedTransition = state == VpnState.connected && previousState != VpnState.connected;
    final isDisconnectedTransition = state == VpnState.disconnected && previousState != VpnState.disconnected;

    if (!isConnectedTransition && !isDisconnectedTransition) {
      return;
    }

    if (isConnectedTransition) {
      await _connectionNotifier.notifyConnected(
        serverName: lastServerName ?? await _selectedServerName() ?? 'CatTunnel',
        disguised: _disguised,
      );

      return;
    }

    if (!autoSwitching && await _connectionNotificationsSettingsRepository.isEnabled()) {
      await _connectionNotifier.notifyDisconnected(disguised: _disguised);
    }
  }

  bool get _disguised => SecuritySettings(context.dependencyFactory.sharedPreferences).disguise;

  Future<String?> _selectedServerName() async {
    final servers = await context.repositoryFactory.serverRepository.getAllServers();

    return servers.firstWhereOrNull((server) => server.serverData.selected)?.serverData.name;
  }

  void _onAppResumed() {
    _orchestrator.setAppBackgrounded(false);
    unawaited(_orchestrator.refreshState());
  }

  void _onAppBackgrounded() => _orchestrator.setAppBackgrounded(true);

  Future<AppExitResponse> _onExitRequested() async {
    if (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux) {
      await _orchestrator.stopAndWaitUntilDisconnected();
      await widget.appWindowController?.setPreventClose(false);

      return AppExitResponse.exit;
    }
    if (defaultTargetPlatform != TargetPlatform.macOS) {
      return AppExitResponse.exit;
    }
    final appWindowController = widget.appWindowController;
    if (appWindowController == null) {
      throw StateError('AppWindowController must be provided on macOS');
    }

    final shouldShowExitDialog = switch (_orchestrator.state) {
      VpnState.connected || VpnState.connecting => true,
      VpnState.disconnected ||
      VpnState.waitingForRecovery ||
      VpnState.recovering ||
      VpnState.waitingForNetwork => false,
    };

    if (shouldShowExitDialog) {
      final localization = Localization.ln;
      final result = await MacosExitDialog.show(
        title: localization.exitDialogTitle,
        message: localization.exitDialogDescription,
        quitButtonText: localization.quit,
        dontQuitButtonText: localization.dontQuit,
      );
      if (!mounted || result != MacosExitDialogResult.quit) {
        return AppExitResponse.cancel;
      }
    }

    await _orchestrator.stopAndWaitUntilDisconnected();
    await appWindowController.setPreventClose(false);

    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    _appLifecycleListener.dispose();
    _orchestrator.dispose();
    super.dispose();
  }
}

class _InheritedVpnScope extends InheritedModel<VpnAspect> implements VpnController, LogController {
  final ValueGetter<VpnState> _readLiveState;
  final VoidCallback _onAttachLogs;
  final VoidCallback _onDetachLogs;
  final AsyncCallback _onStop;
  final AsyncCallback _onDeleteConfiguration;
  final UpdateVpnCallback _onStart;
  final StartChainVpnCallback _onStartChain;
  final UpdateVpnCallback _updateConfiguration;

  @override
  final VpnState state;

  @override
  final ValueListenable<VpnState> stateListenable;

  @override
  final ValueListenable<ChainHopStatus?> chainStatusListenable;

  @override
  final ValueListenable<ConnectFailure?> lastConnectFailureListenable;

  @override
  final List<VpnLog> logs;

  const _InheritedVpnScope({
    required ValueGetter<VpnState> readLiveState,
    required VoidCallback onAttachLogs,
    required VoidCallback onDetachLogs,
    required this.state,
    required this.stateListenable,
    required this.chainStatusListenable,
    required this.lastConnectFailureListenable,
    required this.logs,
    required UpdateVpnCallback onStart,
    required StartChainVpnCallback onStartChain,
    required AsyncCallback onStop,
    required UpdateVpnCallback onUpdate,
    required AsyncCallback onDeleteConfiguration,
    required super.child,
  }) : _readLiveState = readLiveState,
       _onAttachLogs = onAttachLogs,
       _onDetachLogs = onDetachLogs,
       _onStart = onStart,
       _onStartChain = onStartChain,
       _onStop = onStop,
       _updateConfiguration = onUpdate,
       _onDeleteConfiguration = onDeleteConfiguration;

  @override
  VpnState get liveState => _readLiveState();

  @override
  Future<void> start({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) => _onStart(
    server: server,
    routingProfile: routingProfile,
    excludedRoutes: excludedRoutes,
    logLevel: logLevel,
  );

  @override
  Future<void> startChain({
    required ChainTarget target,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) => _onStartChain(
    target: target,
    routingProfile: routingProfile,
    excludedRoutes: excludedRoutes,
    logLevel: logLevel,
  );

  @override
  Future<void> updateConfiguration({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) => _updateConfiguration(
    server: server,
    routingProfile: routingProfile,
    excludedRoutes: excludedRoutes,
    logLevel: logLevel,
  );

  @override
  Future<void> stop() => _onStop();

  @override
  bool updateShouldNotify(covariant _InheritedVpnScope oldWidget) =>
      _shouldNotifyVpnController(oldWidget) || _shouldNotifyLogController(oldWidget);

  @override
  bool updateShouldNotifyDependent(covariant _InheritedVpnScope oldWidget, Set<VpnAspect> dependencies) {
    final bool shouldNotifyVpn = dependencies.contains(VpnAspect.vpn) && _shouldNotifyVpnController(oldWidget);
    final bool shouldNotifyLogs = dependencies.contains(VpnAspect.logs) && _shouldNotifyLogController(oldWidget);

    return shouldNotifyVpn || shouldNotifyLogs;
  }

  @override
  Future<void> deleteConfiguration() => _onDeleteConfiguration();

  bool _shouldNotifyVpnController(_InheritedVpnScope oldWidget) => oldWidget.state != state;

  bool _shouldNotifyLogController(_InheritedVpnScope oldWidget) => !listEquals(oldWidget.logs, logs);
}
