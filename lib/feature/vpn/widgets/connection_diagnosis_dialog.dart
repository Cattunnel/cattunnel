import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:trusttunnel/common/assets/assets_images.dart';
import 'package:trusttunnel/common/extensions/context_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/logging/enum/logging_level.dart';
import 'package:trusttunnel/common/logging/enum/logging_security_type.dart';
import 'package:trusttunnel/common/theme/own_style.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/server_address_repository.dart';
import 'package:trusttunnel/feature/routing/routing/widgets/scope/routing_scope.dart';
import 'package:trusttunnel/feature/security/domain/security_platform.dart';
import 'package:trusttunnel/feature/security/domain/security_settings.dart';
import 'package:trusttunnel/feature/server/servers/widget/scope/servers_scope.dart';
import 'package:trusttunnel/feature/settings/app_logging/widgets/scope/app_logging_scope.dart';
import 'package:trusttunnel/feature/settings/excluded_routes/widgets/scope/excluded_routes_scope.dart';
import 'package:trusttunnel/feature/support/problem_report.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_auto.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_doctor.dart';
import 'package:trusttunnel/feature/vpn/domain/network_fingerprint.dart';
import 'package:trusttunnel/feature/vpn/domain/network_name.dart';
import 'package:trusttunnel/feature/vpn/widgets/vpn_scope.dart';
import 'package:trusttunnel/widgets/y2k/marsik_image.dart';

/// Marsik's "why won't it connect" report (see [ConnectionDiagnostics]):
/// a magnifier cat and a live checklist while probing, then a verdict in
/// his own words with a matching pose, plus whatever actions make sense
/// (switch to a server that works, disconnect, keep waiting).
class ConnectionDiagnosisDialog extends StatefulWidget {
  final Server server;
  final ActiveTarget? target;
  final List<Server> otherServers;

  /// Display a completed explicit network check without starting new probes.
  final ConnectionDiagnosis? completedDiagnosis;

  /// Test-only: show this state without running the probes. The QA
  /// screenshots need every verdict, and a real probe cannot produce all of
  /// them; the normal app passes nothing here.
  @visibleForTesting
  final ConnectionDiagnosis? debugDiagnosis;
  @visibleForTesting
  final Map<DiagnosisStep, DiagnosisStepStatus>? debugSteps;
  @visibleForTesting
  final String? debugNetworkName;
  @visibleForTesting
  final bool debugConnectedMeanwhile;
  @visibleForTesting
  final bool debugSkipDiagnostics;

  /// Test-only: whether the VPN is still trying (the stop button says
  /// "Cancel" and "Wait" is there) or has given up ("Close" only).
  @visibleForTesting
  final bool debugAttemptRunning;

  /// Optional callback invoked when the user taps the "Networks" action.
  final VoidCallback? onOpenNetworks;

  const ConnectionDiagnosisDialog({
    super.key,
    required this.server,
    required this.otherServers,
    this.target,
    this.completedDiagnosis,
    this.onOpenNetworks,
    this.debugDiagnosis,
    this.debugSteps,
    this.debugNetworkName,
    this.debugConnectedMeanwhile = false,
    this.debugSkipDiagnostics = false,
    this.debugAttemptRunning = true,
  });

  static Future<void> show(
    BuildContext context, {
    required Server server,
    required List<Server> otherServers,
    ActiveTarget? target,
    VoidCallback? onOpenNetworks,
  }) => showDialog<void>(
    context: context,
    barrierColor: Colors.black45,
    barrierDismissible: false,
    builder: (_) => ConnectionDiagnosisDialog(
      server: server,
      target: target,
      otherServers: otherServers,
      onOpenNetworks: onOpenNetworks,
    ),
  );

  @override
  State<ConnectionDiagnosisDialog> createState() => _ConnectionDiagnosisDialogState();
}

class _ConnectionDiagnosisDialogState extends State<ConnectionDiagnosisDialog> with SingleTickerProviderStateMixin {
  static const _okColor = Color(0xFF2E9E5B);

  late final AnimationController _bobController;

  final _statuses = {for (final step in DiagnosisStep.values) step: DiagnosisStepStatus.pending};
  ConnectionDiagnosis? _result;
  bool _connectedMeanwhile = false;
  Timer? _autoCloseTimer;

  /// The VPN is still trying to connect: there is something to cancel and
  /// something to wait for. Once it gave up, the window only closes.
  bool _attemptRunning = true;

  /// The network name for a debug screenshot, when there is no real one.
  String? _debugNetworkName;

  bool get _debug =>
      widget.debugSkipDiagnostics ||
      widget.completedDiagnosis != null ||
      widget.debugDiagnosis != null ||
      widget.debugSteps != null ||
      widget.debugNetworkName != null;

  /// The network the person is on, for the name of it.
  NetworkFingerprint? _fingerprint;

  @override
  void initState() {
    super.initState();
    _bobController = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    if (_debug) {
      _statuses.addAll(
        widget.debugSteps ?? {for (final step in DiagnosisStep.values) step: DiagnosisStepStatus.skipped},
      );
      _result = widget.completedDiagnosis ?? widget.debugDiagnosis;
      _connectedMeanwhile = widget.debugConnectedMeanwhile;
      _debugNetworkName = widget.debugNetworkName;
      _attemptRunning = widget.completedDiagnosis == null && widget.debugAttemptRunning;
    } else {
      ConnectionDoctor.marsikOpen.value = true;
      _bobController.repeat(reverse: true);
      unawaited(_run());
      unawaited(_loadNetwork());
    }
  }

  /// The list of the networks: there the name is changed and a network can
  /// be forgotten.
  void _openNetworks() => widget.onOpenNetworks?.call();

  Future<void> _loadNetwork() async {
    final fingerprint = await NetworkFingerprints.current(kind: await AntiDpiAuto.networkKind());
    if (!mounted) return;
    setState(() => _fingerprint = fingerprint);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_debug) return;

    // Slow but fine after all - say so and get out of the way.
    final state = VpnScope.vpnControllerOf(context).state;
    _attemptRunning = state != VpnState.disconnected;
    if (state == VpnState.connected && !_connectedMeanwhile && _result?.verdict != DiagnosisVerdict.keysUpdated) {
      _connectedMeanwhile = true;
      _autoCloseTimer = Timer(const Duration(milliseconds: 2500), _close);
    }
  }

  @override
  void dispose() {
    if (!_debug) ConnectionDoctor.marsikOpen.value = false;
    _bobController.dispose();
    _autoCloseTimer?.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    final addresses = ServerAddressRepository(addresses: context.dependencyFactory.serverAddressDataSource);
    final diagnostics = ConnectionDiagnostics(
      subscriptionRepository: context.repositoryFactory.subscriptionRepository,
      serverRepository: context.repositoryFactory.serverRepository,
      trustUserCas: SecuritySettings(context.dependencyFactory.sharedPreferences).trustUserCas,
      preferences: context.dependencyFactory.sharedPreferences,
      lastAddress: addresses.lastAddress,
      saveAddress: addresses.saveAddress,
    );

    final target = widget.target ??
        (widget.server.serverData.isP2p ? HomeServerTarget(widget.server) : OrdinaryServerTarget(widget.server));
    final result = await diagnostics.runTarget(
      target,
      otherServers: widget.otherServers,
      onStep: (step, status) {
        DoctorTrace.add('Marsik ${step.name}: ${status.name}');
        if (mounted) {
          setState(() => _statuses[step] = status);
        }
      },
    );

    if (!mounted) {
      return;
    }

    _bobController.stop();
    final engine = result.engine;
    DoctorTrace.add(
      'Marsik verdict ${result.verdict.name} on ${_fingerprint?.kind ?? '?'}'
      '${engine == null ? '' : ', engine ${engine.symptom}'}'
      '${result.alternative == null ? '' : ', alternative "${result.alternative!.serverData.name}"'}'
      ', VPN ${VpnScope.vpnControllerOf(context, listen: false).state.name}',
    );
    setState(() => _result = result);

    final updatedServer = result.updatedServer;
    if (result.verdict == DiagnosisVerdict.keysUpdated && updatedServer != null && !_connectedMeanwhile) {
      ServersScope.controllerOf(context, listen: false).fetchServers();
      await _startVpn(updatedServer);
    }
  }

  Future<void> _startVpn(Server server) async {
    final routingProfile = RoutingScope.controllerOf(context, listen: false).routingList.firstWhereOrNull(
      (profile) => profile.id == server.serverData.routingProfileId,
    );
    if (routingProfile == null) {
      return;
    }

    final loggingController = AppLoggingScope.controllerOf(context, listen: false);
    ServersScope.controllerOf(context, listen: false).pickServer(server.id);

    // Best-effort: a failed start just leaves the VPN disconnected (the
    // user can retry from the list) instead of surfacing as an uncaught
    // error from a dialog that is already closing.
    try {
      await VpnScope.vpnControllerOf(context, listen: false).start(
        server: server,
        routingProfile: routingProfile,
        excludedRoutes: ExcludedRoutesScope.controllerOf(context, listen: false).excludedRoutes,
        logLevel: switch (loggingController.securityType) {
          LoggingSecurityType.stripped => VpnConfigurationLogLevel.error,
          LoggingSecurityType.full => switch (loggingController.loggingLevel) {
            LoggingLevel.defaultLevel => VpnConfigurationLogLevel.info,
            LoggingLevel.debug => VpnConfigurationLogLevel.debug,
          },
        },
      );
    } catch (_) {
      // See above.
    }
  }

  void _close() {
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _switchTo(Server server) async {
    final starting = _startVpn(server);
    _close();
    await starting;
  }

  Future<void> _disconnect() async {
    final stopping = VpnScope.vpnControllerOf(context, listen: false).stop();
    _close();
    await stopping;
  }

  Future<void> _switchToStandardConnect() async {
    final updatedData = widget.server.serverData.copyWith(vpnProtocol: VpnProtocol.http2);
    final updatedServer = Server(id: widget.server.id, serverData: updatedData);
    await context.repositoryFactory.serverRepository.setNewServer(id: widget.server.id, request: updatedData);
    if (!mounted) return;
    ServersScope.controllerOf(context, listen: false).fetchServers();
    await _switchTo(updatedServer);
  }

  /// Whether Marsik found the cause and resolved/worked around it on his own.
  bool get _resolvedByMarsik {
    if (_connectedMeanwhile) return true;
    return switch (_result?.verdict) {
      DiagnosisVerdict.dnsSilent ||
      DiagnosisVerdict.dnsLying ||
      DiagnosisVerdict.sniBlocked ||
      DiagnosisVerdict.keysUpdated => true,
      _ => false,
    };
  }

  /// Another server, only where one can help (task 38, problem 12): no
  /// internet or a refused key follows to every server.
  Server? get _alternative {
    final result = _result;
    if (result == null || !ConnectionDoctor.alternativeHelps(result.verdict)) return null;

    return result.alternative;
  }

  String get _catAsset {
    if (_connectedMeanwhile) {
      return AssetImages.catShield;
    }

    final result = _result;
    if (result == null) {
      return AssetImages.catMagnifier;
    }

    if (_resolvedByMarsik) {
      return AssetImages.catShield;
    }

    if (_alternative != null || result.nineLivesAlternative != null) {
      return AssetImages.catWave;
    }

    return switch (result.verdict) {
      DiagnosisVerdict.noInternet => AssetImages.catSleeping,
      DiagnosisVerdict.captivePortal => AssetImages.catSleeping,
      DiagnosisVerdict.networkCuts => AssetImages.catWires,
      DiagnosisVerdict.bypassNeeded => AssetImages.catWires,
      DiagnosisVerdict.serverTimeout ||
      DiagnosisVerdict.portBlocked ||
      DiagnosisVerdict.udpBlocked ||
      DiagnosisVerdict.dnsNoSavedAddress ||
      DiagnosisVerdict.tlsBlocked ||
      DiagnosisVerdict.trafficBlocked => AssetImages.catWires,
      DiagnosisVerdict.serverRefused || DiagnosisVerdict.accessEnded => AssetImages.catAlert,
      DiagnosisVerdict.keysUpdated ||
      DiagnosisVerdict.dnsSilent ||
      DiagnosisVerdict.dnsLying ||
      DiagnosisVerdict.sniBlocked => AssetImages.catShield,
      DiagnosisVerdict.keysRejected => AssetImages.catGear,
      DiagnosisVerdict.inconclusive => AssetImages.catFace,
      DiagnosisVerdict.addressFrozen => AssetImages.catSleeping,
      DiagnosisVerdict.clockWrong || DiagnosisVerdict.foreignServer => AssetImages.catAlert,
      DiagnosisVerdict.p2pOffline || DiagnosisVerdict.p2pNoAnswer => AssetImages.catSleeping,
      DiagnosisVerdict.p2pNoService || DiagnosisVerdict.p2pNoPath => AssetImages.catWires,
    };
  }

  String _checkedStepsSummary() {
    final labels = [
      for (final step in DiagnosisStep.values)
        if (_statuses[step] == DiagnosisStepStatus.ok || _statuses[step] == DiagnosisStepStatus.failed)
          _stepBaseLabel(step).toLowerCase(),
    ];
    return labels.isEmpty ? context.ln.diagStepInternet.toLowerCase() : labels.join(', ');
  }

  String _verdictText(ConnectionDiagnosis diagnosis) => switch (diagnosis.verdict) {
    DiagnosisVerdict.noInternet => context.ln.diagVerdictNoInternet,
    DiagnosisVerdict.captivePortal => context.ln.diagVerdictCaptivePortal,
    DiagnosisVerdict.networkCuts when diagnosis.engine?.isCut == true =>
      context.ln.diagVerdictCutAfterBytesNineLives(diagnosis.engine!.repeat),
    DiagnosisVerdict.networkCuts => context.ln.diagVerdictNetworkCuts,
    DiagnosisVerdict.bypassNeeded => context.ln.diagVerdictBypassNeeded,
    DiagnosisVerdict.serverTimeout when diagnosis.alternative != null =>
      context.ln.diagVerdictAddressOtherOk(widget.server.serverData.name),
    DiagnosisVerdict.serverTimeout => context.ln.diagVerdictServerTimeout,
    DiagnosisVerdict.serverRefused => context.ln.diagVerdictServerRefused,
    DiagnosisVerdict.portBlocked when diagnosis.closedPort != null && diagnosis.openPort != null =>
      context.ln.diagVerdictPortBlocked(diagnosis.closedPort!, diagnosis.openPort!),
    DiagnosisVerdict.portBlocked => context.ln.diagVerdictServerTimeout,
    // The white lists are a mobile thing; at home the name of the server is cut.
    DiagnosisVerdict.tlsBlocked when _fingerprint != null && _fingerprint!.kind != 'mobile' =>
      context.ln.diagVerdictTlsBlockedWired,
    DiagnosisVerdict.tlsBlocked => context.ln.diagVerdictTlsBlocked,
    DiagnosisVerdict.sniBlocked => context.ln.diagVerdictSniBlocked,
    DiagnosisVerdict.udpBlocked => context.ln.diagVerdictUdpBlocked,
    DiagnosisVerdict.dnsSilent => context.ln.diagVerdictDnsSilent,
    DiagnosisVerdict.dnsLying => context.ln.diagVerdictDnsLying,
    DiagnosisVerdict.dnsNoSavedAddress => context.ln.diagVerdictDnsNoSavedAddress,
    DiagnosisVerdict.trafficBlocked => context.ln.diagVerdictTrafficBlocked,
    DiagnosisVerdict.accessEnded => context.ln.diagVerdictAccessEnded,
    DiagnosisVerdict.keysUpdated => context.ln.diagVerdictKeysUpdated,
    DiagnosisVerdict.keysRejected => context.ln.diagVerdictKeysRejected,
    DiagnosisVerdict.inconclusive => context.ln.diagVerdictInconclusiveSteps(_checkedStepsSummary()),
    DiagnosisVerdict.addressFrozen => context.ln.diagVerdictAddressFrozen,
    DiagnosisVerdict.clockWrong => context.ln.diagVerdictClockWrong,
    DiagnosisVerdict.foreignServer => context.ln.diagVerdictForeignServer,
    DiagnosisVerdict.p2pOffline => context.ln.diagVerdictP2pOffline,
    DiagnosisVerdict.p2pNoService => context.ln.diagVerdictP2pNoService,
    DiagnosisVerdict.p2pNoPath => context.ln.diagVerdictP2pNoPath,
    DiagnosisVerdict.p2pNoAnswer => context.ln.diagVerdictP2pNoAnswer,
  };

  /// What the engine saw, in the person's words.
  String? _engineText(ConnectionDiagnosis? result) {
    final engine = result?.engine;
    if (engine == null) return null;
    if (engine.isHandshakeFreeze) return context.ln.diagEngineHandshakeFreeze;
    if (engine.isCut) {
      // Already spelled out inside diagVerdictCutAfterBytesNineLives when verdict is networkCuts.
      if (result?.verdict == DiagnosisVerdict.networkCuts) return null;

      return context.ln.diagEngineCutAfterBytes(engine.repeat);
    }
    if (engine.isStall) return context.ln.diagEngineStall;

    return null;
  }

  /// What the anti-DPI "auto" ended with, in the person's words.
  String? _autoText(ConnectionDiagnosis? result) {
    final round = result?.auto;
    if (round == null || !round.failed) return null;
    final count = round.triedModes.length;

    return round.triedPlain ? context.ln.diagAutoFailedPlain(count) : context.ln.diagAutoFailedModes(count);
  }

  String _stepBaseLabel(DiagnosisStep step) => switch (step) {
    DiagnosisStep.internet => context.ln.diagStepInternet,
    DiagnosisStep.dns => context.ln.diagStepDns,
    DiagnosisStep.server => context.ln.diagStepServer,
    DiagnosisStep.tls => context.ln.diagStepTls,
    DiagnosisStep.access => context.ln.diagStepAccess,
  };

  String _stepLabel(DiagnosisStep step) {
    final base = _stepBaseLabel(step);
    if (step == DiagnosisStep.dns) {
      final note = _result?.dnsNote;
      if (note == DnsNote.silent) return '$base: ${context.ln.diagStepDnsSilent}';
      if (note == DnsNote.lying) return '$base: ${context.ln.diagStepDnsLying}';
    }

    return base;
  }

  /// The step being checked now, counted from 1; null between steps. Seen
  /// on the S22: after the server step failed, Marsik was asking other
  /// servers and the old count said "Step 4 of 4" over two unchecked steps.
  int? get _currentStep {
    final running = DiagnosisStep.values.indexWhere((step) => _statuses[step] == DiagnosisStepStatus.running);

    return running < 0 ? null : running + 1;
  }

  Future<void> _act(DoctorAction action) async {
    switch (action) {
      case DoctorAction.retry:
        await _switchTo(widget.server);
      case DoctorAction.switchToStandardConnect:
        await _switchToStandardConnect();
      case DoctorAction.wifiSettings:
        await _openSystemSettings(date: false);
      case DoctorAction.dateSettings:
        await _openSystemSettings(date: true);
      case DoctorAction.messageAdmin:
        await ProblemReport.share(context, diagnosis: _result?.verdict.name);
      case DoctorAction.none:
        break;
    }
  }

  String _actionLabel(DoctorAction action) => switch (action) {
    DoctorAction.retry => context.ln.diagRetry,
    DoctorAction.switchToStandardConnect => context.ln.diagSwitchToStandard,
    DoctorAction.wifiSettings => context.ln.diagOpenWifi,
    DoctorAction.dateSettings => context.ln.diagOpenDate,
    DoctorAction.messageAdmin => context.ln.diagMessageAdmin,
    DoctorAction.none => '',
  };

  Future<void> _openSystemSettings({required bool date}) async {
    final opened = await SecurityPlatform.openSettings(
      date ? SecuritySettingsTarget.date : SecuritySettingsTarget.wifi,
    );
    if (!opened && mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(date ? context.ln.diagOpenDate : context.ln.diagOpenWifi),
          content: Text(date ? context.ln.diagDesktopDateHint : context.ln.diagDesktopNetworkHint),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.ln.cancel))],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final done = result != null || _connectedMeanwhile;

    return Dialog(
      backgroundColor: context.hasOwnStyle ? null : context.colors.backgroundSystem,
      shape: context.hasOwnStyle ? null : RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      // The buttons stay under the scrolling part: inside it the last one
      // was cut by the rounded edge, and nothing said there was more below
      // (S22, 01.11).
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _bobController,
                    builder: (_, child) => Transform.translate(
                      offset: Offset(0, sin(_bobController.value * pi) * -6),
                      child: child,
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: Tween(begin: 0.85, end: 1.0).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: MarsikImage(_catAsset, key: ValueKey(_catAsset), height: 130),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    done
                        ? (_resolvedByMarsik ? context.ln.diagTitleResolved : context.ln.diagTitleDone)
                        : context.ln.diagTitleChecking,
                    textAlign: TextAlign.center,
                    style: context.textTheme.titleMedium,
                  ),
                  // How far along and how long (task 38, problem 6): a spinner
                  // alone gave no idea whether to wait.
                  if (!done) ...[
                    const SizedBox(height: 4),
                    Text(
                      switch (_currentStep) {
                        final step? => context.ln.diagProgress(step, DiagnosisStep.values.length),
                        // Between steps (waiting for the bypass round, asking other
                        // servers after a failed one): no step number to claim.
                        null => context.ln.diagProgressUsually,
                      },
                      textAlign: TextAlign.center,
                      style: context.textTheme.bodySmall?.copyWith(color: context.colors.neutralDark),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (final step in DiagnosisStep.values)
                    _StepRow(label: _stepLabel(step), status: _statuses[step]!, okColor: _okColor),
                  // Every check before it passed, yet nothing works: the traffic is
                  // cut after sign-in. Without this row the list showed four green
                  // steps under a negative verdict (task 38, problem 4).
                  if (result?.verdict == DiagnosisVerdict.trafficBlocked)
                    _StepRow(label: context.ln.diagStepTraffic, status: DiagnosisStepStatus.failed, okColor: _okColor),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    child: done
                        ? Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: _SpeechBubble(
                              text: _connectedMeanwhile
                                  ? context.ln.diagConnectedMeanwhile
                                  : _verdictText(result!),
                              extra: !_connectedMeanwhile && _alternative != null && result?.verdict != DiagnosisVerdict.portBlocked
                                  ? context.ln.diagAlternative(_alternative!.serverData.name)
                                  : null,
                              engine: _connectedMeanwhile ? null : _engineText(result),
                              auto: _connectedMeanwhile ? null : _autoText(result),
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  const SizedBox(height: 16),
                  if (_fingerprint != null || _debugNetworkName != null) ...[
                    _NetworkRow(
                      name:
                          _debugNetworkName ??
                          networkName(context.ln, context.dependencyFactory.sharedPreferences, _fingerprint!),
                      onOpen: _openNetworks,
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: _buildActions(context, result),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context, ConnectionDiagnosis? result) {
    if (_resolvedByMarsik) {
      return TextButton(onPressed: _close, child: Text(context.ln.gotIt));
    }

    final nineLives = result?.nineLivesAlternative;
    final alternative = _alternative;
    final action = result == null
        ? DoctorAction.none
        : ConnectionDoctor.actionFor(
            result.verdict,
            systemSettings: _debug || Platform.isAndroid || Platform.isWindows || Platform.isLinux,
          );
    // One filled button: the way out that most likely works.
    final primary = nineLives != null
        ? FilledButton(
            onPressed: () => _switchTo(nineLives),
            child: Text(context.ln.diagTryNineLives(nineLives.serverData.name)),
          )
        : alternative != null
        ? FilledButton(
            onPressed: () => _switchTo(alternative),
            child: Text(context.ln.diagSwitchTo(alternative.serverData.name)),
          )
        : action != DoctorAction.none
        ? FilledButton(onPressed: () => _act(action), child: Text(_actionLabel(action)))
        : null;
    final secondary = (nineLives != null && alternative != null && alternative.id != nineLives.id)
        ? OutlinedButton(
            onPressed: () => _switchTo(alternative),
            child: Text(context.ln.diagSwitchTo(alternative.serverData.name)),
          )
        : (nineLives == null && alternative != null && action != DoctorAction.none)
        ? OutlinedButton(onPressed: () => _act(action), child: Text(_actionLabel(action)))
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (primary != null) ...[primary, const SizedBox(height: 8)],
        if (secondary != null) ...[secondary, const SizedBox(height: 8)],
        // Nothing is connected yet, so nothing to "disconnect" (task 38,
        // problem 13): while the VPN still tries, the attempt can be
        // cancelled or waited for; once it gave up, the window just closes.
        if (_attemptRunning)
          // Side by side where they fit, one under the other where they
          // don't (a narrow phone, a large font): never cut off.
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              TextButton(onPressed: _disconnect, child: Text(context.ln.diagCancel)),
              if (result != null) TextButton(onPressed: _close, child: Text(context.ln.diagKeepWaiting)),
            ],
          )
        else
          TextButton(onPressed: _close, child: Text(context.ln.diagClose)),
        if (action != DoctorAction.messageAdmin)
          TextButton(
            onPressed: () => ProblemReport.share(context, diagnosis: _result?.verdict.name),
            child: Text(context.ln.reportProblem),
          ),
      ],
    );
  }
}

/// The name of the network, and a way to open the list of the networks:
/// there the name is changed and the network can be forgotten.
class _NetworkRow extends StatelessWidget {
  final String name;
  final VoidCallback onOpen;

  const _NetworkRow({required this.name, required this.onOpen});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onOpen,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      // "Edit" in words, not a chevron: the chevron read as the main action
      // of the window (task 38, problem 14). The list renames and forgets
      // networks, it does not switch them.
      // Wrap, not Row: on a narrow screen with a large font "Edit" goes to
      // the next line instead of squeezing the name until "Wi-Fi" breaks.
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(context.ln.diagNetwork(name)),
            Text(
              context.ln.diagNetworkEdit,
              style: context.textTheme.bodyMedium?.copyWith(color: context.colors.accent, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StepRow extends StatelessWidget {
  final String label;
  final DiagnosisStepStatus status;
  final Color okColor;

  const _StepRow({required this.label, required this.status, required this.okColor});

  @override
  Widget build(BuildContext context) {
    final icon = switch (status) {
      DiagnosisStepStatus.pending => Icon(Icons.circle_outlined, size: 20, color: context.colors.neutralLight),
      DiagnosisStepStatus.running => const SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      DiagnosisStepStatus.ok => Icon(Icons.check_circle_rounded, size: 20, color: okColor),
      DiagnosisStepStatus.failed => Icon(Icons.cancel_rounded, size: 20, color: context.colors.error),
      DiagnosisStepStatus.skipped => Icon(
        Icons.remove_circle_outline_rounded,
        size: 20,
        color: context.colors.neutralLightDisabled,
      ),
    };
    final dimmed = status == DiagnosisStepStatus.pending || status == DiagnosisStepStatus.skipped;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 22,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                child: KeyedSubtree(key: ValueKey(status), child: icon),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              // neutralDark, not neutralLight: dimmed still has to be read
              // (4.5:1; neutralLight was 2:1 on the dialog, task 38 #10).
              style: (context.textTheme.bodyMedium ?? const TextStyle()).copyWith(
                color: dimmed ? context.colors.neutralDark : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label),
                  // Said in words, not struck through: a step that was not
                  // checked is not a step that failed. Under the label, so
                  // a narrow screen does not break the label mid-word.
                  if (status == DiagnosisStepStatus.skipped)
                    Text(
                      context.ln.diagStepNotChecked,
                      style: context.textTheme.bodySmall?.copyWith(color: context.colors.neutralDark),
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

/// Marsik "saying" the verdict: a rounded bubble with a little tail
/// pointing up at the cat.
class _SpeechBubble extends StatelessWidget {
  final String text;
  final String? extra;

  /// What the engine saw, under the verdict.
  final String? engine;

  /// What the anti-DPI "auto" tried, under the verdict.
  final String? auto;

  const _SpeechBubble({required this.text, this.extra, this.engine, this.auto});

  @override
  Widget build(BuildContext context) {
    // Opaque (pre-blended onto the dialog background) so the tail can cover
    // the bubble's top border where they meet.
    final fill = Color.alphaBlend(context.colors.accent.withValues(alpha: 0.08), context.colors.backgroundSystem);
    final border = context.colors.accent.withValues(alpha: 0.35);

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: context.textTheme.bodyMedium),
              if (engine != null) ...[
                const SizedBox(height: 8),
                Text(
                  engine!,
                  style: context.textTheme.bodySmall,
                ),
              ],
              if (auto != null) ...[
                const SizedBox(height: 8),
                Text(
                  auto!,
                  style: context.textTheme.bodySmall,
                ),
              ],
              if (extra != null) ...[
                const SizedBox(height: 8),
                Text(
                  extra!,
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: context.colors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        Positioned(
          top: -9,
          child: CustomPaint(
            size: const Size(18, 10),
            painter: _BubbleTailPainter(fill: fill, border: border),
          ),
        ),
      ],
    );
  }
}

class _BubbleTailPainter extends CustomPainter {
  final Color fill;
  final Color border;

  const _BubbleTailPainter({required this.fill, required this.border});

  @override
  void paint(Canvas canvas, Size size) {
    // The last pixel row overlaps the bubble's top border: the filled
    // triangle hides that bit of border, and only the two slanted edges get
    // stroked, so the tail reads as part of the bubble outline.
    final triangle = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();
    final edges = Path()
      ..moveTo(0, size.height - 1)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height - 1);

    canvas
      ..drawPath(triangle, Paint()..color = fill)
      ..drawPath(
        edges,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_BubbleTailPainter oldDelegate) => oldDelegate.fill != fill || oldDelegate.border != border;
}
