import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/extensions/model_extensions.dart';
import 'package:trusttunnel/common/localization/localization.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/common/utils/physical_net.dart';
import 'package:trusttunnel/common/utils/tunnel_http_client.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/feature/server/servers/domain/server_latency_tester.dart';
import 'package:trusttunnel/feature/traffic/desktop_traffic_recorder.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_auto.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_status.dart';
import 'package:trusttunnel/feature/vpn/domain/chain_hop_status.dart';
import 'package:trusttunnel/feature/vpn/domain/connect_failures.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_doctor.dart';
import 'package:trusttunnel/feature/vpn/domain/daily_bypass_preferences.dart';
import 'package:trusttunnel/feature/vpn/domain/net_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/network_fingerprint.dart';
import 'package:trusttunnel/feature/vpn/domain/network_name.dart';
import 'package:trusttunnel/feature/vpn/domain/switch_guard.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_log_buffer.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';

typedef VpnStateTransitionCallback =
    Future<void> Function({
      required VpnState previousState,
      required VpnState state,
      required bool autoSwitching,
      required String? lastServerName,
    });

enum _TechniqueOutcome {
  connected,
  cut,
  unreachable,
}

/// Pure-Dart orchestrator for VPN connection lifecycle, anti-DPI technique
/// rounds, tunnel HTTP proxy synchronization, and bounded query-log buffering.
class VpnConnectionOrchestrator {
  static const _startGrace = Duration(seconds: 6);
  static const _sameStartWindow = Duration(seconds: 3);

  final VpnRepository _vpnRepository;
  final SharedPreferences _preferences;
  final ValueNotifier<VpnState> _stateNotifier;
  final VpnLogBuffer _logBuffer;
  final ValueNotifier<bool> _startDidNotBegin;
  final ValueNotifier<bool> _antiDpiAutoFailed;
  final ValueNotifier<AntiDpiStatus?> _antiDpiStatus;
  final bool Function() _isAppInFront;
  final VpnStateTransitionCallback? _onStateTransition;

  final _failures = StreamController<ConnectFailure>.broadcast();
  final _chainStatus = ValueNotifier<ChainHopStatus?>(null);
  final _lastConnectFailure = ValueNotifier<ConnectFailure?>(null);

  StreamSubscription<VpnLog>? _logStreamSub;
  int _logsListeners = 0;
  bool _logsRequested = false;
  bool _appBackgrounded = false;
  int _logsListenGen = 0;
  StreamSubscription<VpnState>? _vpnStreamSub;
  StreamSubscription<ConnectFailure>? _failureSub;
  StreamSubscription<NetDiagnostic>? _diagnosticSub;
  StreamSubscription<ChainHopState>? _hopStateSub;
  StreamSubscription<ChainHopFailure>? _hopFailureSub;

  String? _currentServerId;
  String? _currentChainId;
  String _currentAddress = '';
  int _vpnStateRevision = 0;
  String? _lastServerName;

  int _startAttempt = 0;
  bool _leftDisconnectedSinceStart = true;

  int? _autoAntiDpiMode;
  String? _autoServerId;
  bool _autoSwitching = false;
  String? _p2pRetriedServerId;

  int? _lastStartKey;
  DateTime _lastStartAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _preparingServerId;

  Timer? _antiDpiStatusTimer;
  Stopwatch? _sinceTap;
  late final Future<void> _legacyMemoryReady;
  bool _disposed = false;

  VpnConnectionOrchestrator({
    required VpnRepository vpnRepository,
    required SharedPreferences preferences,
    required ValueNotifier<bool> startDidNotBegin,
    required ValueNotifier<bool> antiDpiAutoFailed,
    required ValueNotifier<AntiDpiStatus?> antiDpiStatus,
    required bool Function() isAppInFront,
    VpnState initialState = VpnState.disconnected,
    VpnLogBuffer? logBuffer,
    VpnStateTransitionCallback? onStateTransition,
  }) : _vpnRepository = vpnRepository,
       _preferences = preferences,
       _stateNotifier = ValueNotifier<VpnState>(initialState),
       _logBuffer = logBuffer ?? VpnLogBuffer(),
       _startDidNotBegin = startDidNotBegin,
       _antiDpiAutoFailed = antiDpiAutoFailed,
       _antiDpiStatus = antiDpiStatus,
       _isAppInFront = isAppInFront,
       _onStateTransition = onStateTransition {
    _legacyMemoryReady = AntiDpiAuto(_preferences).migrateLegacyDirectMemory();
    DesktopTrafficRecorder.instance.onState(initialState, null);
    _syncTunnelHttpRouter(initialState, _vpnStateRevision);
    unawaited(_listenToVpnStates());
    _failureSub = _vpnRepository.connectFailures.listen(_onConnectFailure);
    _diagnosticSub = _vpnRepository.netDiagnostics.listen(_onNetDiagnostic);
    _hopStateSub = _vpnRepository.hopStates.listen(_onHopState);
    _hopFailureSub = _vpnRepository.hopFailures.listen(_onHopFailure);
  }

  ValueListenable<VpnState> get stateListenable => _stateNotifier;

  VpnState get state => _stateNotifier.value;

  ValueListenable<List<VpnLog>> get logsListenable => _logBuffer.listenable;

  List<VpnLog> get logs => _logBuffer.value;

  void attachLogsListener() {
    if (_disposed) return;
    _logsListeners++;
    _syncLogsSubscription();
  }

  void detachLogsListener() {
    if (_logsListeners > 0) _logsListeners--;
    _syncLogsSubscription();
  }

  void setAppBackgrounded(bool backgrounded) {
    if (_appBackgrounded == backgrounded) return;
    _appBackgrounded = backgrounded;
    _syncLogsSubscription();
  }

  void _syncLogsSubscription() {
    final want = !_disposed && _logsListeners > 0 && !_appBackgrounded;
    if (want && !_logsRequested) {
      _logsRequested = true;
      final gen = ++_logsListenGen;
      unawaited(_listenToLogs(gen));
    } else if (!want && _logsRequested) {
      _logsRequested = false;
      _logsListenGen++;
      _logStreamSub?.cancel().ignore();
      _logStreamSub = null;
    }
  }

  ValueListenable<ChainHopStatus?> get chainStatusListenable => _chainStatus;

  ValueListenable<ConnectFailure?> get lastConnectFailureListenable => _lastConnectFailure;

  void _onHopState(ChainHopState event) {
    final chainId = _currentChainId;
    if (chainId == null) return;
    final parsed = VpnStateFromApi.parse(event.state);
    final current = _chainStatus.value ?? ChainHopStatus(chainId: chainId);
    if (event.hop == ChainHopState.firstHop) {
      _chainStatus.value = current.copyWith(
        hop1State: parsed,
        clearFailure: parsed == VpnState.connected,
      );
    } else {
      _chainStatus.value = current.copyWith(
        hop2State: parsed,
        clearFailure: parsed == VpnState.connected,
      );
    }
  }

  void _onHopFailure(ChainHopFailure event) {
    final chainId = _currentChainId;
    if (chainId == null) return;
    final current = _chainStatus.value ?? ChainHopStatus(chainId: chainId);
    _chainStatus.value = current.copyWith(lastFailure: event);
    _lastConnectFailure.value = event.failure;
  }

  void _onConnectFailure(ConnectFailure failure) {
    _lastConnectFailure.value = failure;
    final serverId = _currentServerId;
    if (serverId == null) {
      return;
    }
    ConnectFailures.record(serverId, failure, address: _currentAddress);
    if (!_failures.isClosed) {
      _failures.add(failure);
    }
  }

  void _onNetDiagnostic(NetDiagnostic diagnostic) {
    final serverId = _currentServerId;
    if (serverId == null) {
      return;
    }
    NetDiagnostics.record(serverId, diagnostic);
  }

  Future<void> deleteConfiguration() async {
    await stop();

    return _vpnRepository.deleteConfiguration();
  }

  Future<void> start({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    _clearAntiDpiStatus();
    final tapClock = DoctorTrace.takeConnectionClock(server.id);
    final key = Object.hash(server, routingProfile, Object.hashAll(excludedRoutes), logLevel);
    final now = DateTime.now();
    final recent = now.difference(_lastStartAt) < _sameStartWindow;
    if (recent && (key == _lastStartKey || server.id == _preparingServerId)) {
      DoctorTrace.add('start of "${server.serverData.name}" again within ${_sameStartWindow.inSeconds} s: skipped');

      return;
    }

    _sinceTap = tapClock ?? (Stopwatch()..start());
    AntiDpiAuto.lastRound.value = null;
    final stopClock = Stopwatch()..start();
    _lastStartKey = key;
    _lastStartAt = now;
    _preparingServerId = server.id;
    try {
      await _legacyMemoryReady;
      if (_stateNotifier.value != VpnState.disconnected) {
        await SwitchGuard.hold(server.serverData, _preferences);
      }
      await stop(fromStart: true);
      DoctorTrace.add('start step stop: ${stopClock.elapsedMilliseconds} ms');
    } catch (_) {
      _preparingServerId = null;
      rethrow;
    }

    if (_disposed) {
      return;
    }

    final attempt = ++_startAttempt;
    DoctorTrace.add('start "${server.serverData.name}" (${server.serverData.vpnProtocol.name}), attempt $attempt');
    _leftDisconnectedSinceStart = false;
    _lastServerName = server.serverData.name;
    _currentServerId = server.id;
    _currentChainId = null;
    _chainStatus.value = null;
    _lastConnectFailure.value = null;
    _currentAddress = server.serverData.ipAddress;
    _autoAntiDpiMode = null;
    _autoServerId = null;

    final primeClock = Stopwatch()..start();
    if (server.serverData.ipAddress.isNotEmpty) {
      await PhysicalNet.prime([ServerLatencyTester.parseAddress(server.serverData.ipAddress).$1]);
    }
    DoctorTrace.add('start step PhysicalNet.prime: ${primeClock.elapsedMilliseconds} ms');

    if (_disposed || attempt != _startAttempt) {
      return;
    }

    final data = server.serverData;
    if (data.isP2p) {
      await _startP2p(
        attempt: attempt,
        server: server,
        routingProfile: routingProfile,
        excludedRoutes: excludedRoutes,
        logLevel: logLevel,
      );

      return;
    }
    _p2pRetriedServerId = null;

    if (data.antiDpi && data.antiDpiMode == ServerData.antiDpiAuto) {
      await _startWithTechniques(
        attempt: attempt,
        server: server,
        routingProfile: routingProfile,
        excludedRoutes: excludedRoutes,
        logLevel: logLevel,
        directFirst: false,
      );

      return;
    }

    if (!data.antiDpi && DailyBypassPreferences.automaticFor(data, _preferences)) {
      await _startWithTechniques(
        attempt: attempt,
        server: server,
        routingProfile: routingProfile,
        excludedRoutes: excludedRoutes,
        logLevel: logLevel,
        directFirst: true,
      );

      return;
    }

    await _vpnRepository.start(
      server: server,
      routingProfile: routingProfile,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );

    _watchStartBegins(attempt);
  }

  /// Starts a two-hop chain (`target.firstServer` -> `target.secondServer`).
  Future<void> startChain({
    required ChainTarget target,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    final first = target.firstServer;
    final second = target.secondServer;
    if (first == null || second == null) {
      throw StateError('Chain "${target.chain.name}" is missing a hop server');
    }

    _clearAntiDpiStatus();
    _sinceTap = Stopwatch()..start();
    AntiDpiAuto.lastRound.value = null;
    try {
      await _legacyMemoryReady;
      await stop(fromStart: true);
    } catch (_) {
      rethrow;
    }
    if (_disposed) return;

    final attempt = ++_startAttempt;
    DoctorTrace.add('startChain "${target.chain.name}", attempt $attempt');
    _leftDisconnectedSinceStart = false;
    _lastServerName = target.displayName;
    _currentServerId = second.id;
    _currentChainId = target.chain.id;
    _currentAddress = first.serverData.ipAddress;
    _autoAntiDpiMode = null;
    _autoServerId = null;
    _p2pRetriedServerId = null;
    _lastConnectFailure.value = null;
    _chainStatus.value = ChainHopStatus(chainId: target.chain.id, hop1State: VpnState.connecting);

    if (first.serverData.ipAddress.isNotEmpty) {
      await PhysicalNet.prime([ServerLatencyTester.parseAddress(first.serverData.ipAddress).$1]);
    }
    if (_disposed || attempt != _startAttempt) return;

    await _vpnRepository.startChain(
      firstServer: first,
      server: second,
      secondHopPadOff: target.secondHopPadOff,
      routingProfile: routingProfile,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );
    _watchStartBegins(attempt);
  }

  /// Starts a Home (P2P) server.
  ///
  /// When `knockFirst` is off and introducing services exist, the first attempt
  /// omits `known_addresses`. If services fail (`p2pNoService`) or the user
  /// retries before connecting, the retry enables `known_addresses` without
  /// mutating the stored server row.
  Future<void> _startP2p({
    required int attempt,
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    final p2p = server.serverData.p2p!;
    final shouldDelayKnock = !p2p.knockFirst && p2p.services.isNotEmpty && p2p.hasKnownAddresses;

    if (!shouldDelayKnock) {
      await _vpnRepository.start(
        server: server,
        routingProfile: routingProfile,
        excludedRoutes: excludedRoutes,
        logLevel: logLevel,
      );
      _watchStartBegins(attempt);

      return;
    }

    if (_p2pRetriedServerId == server.id) {
      final retryServer = server.copyWith(
        serverData: server.serverData.copyWith(
          p2p: ValueData(p2p.copyWith(knockFirst: true)),
        ),
      );
      await _vpnRepository.start(
        server: retryServer,
        routingProfile: routingProfile,
        excludedRoutes: excludedRoutes,
        logLevel: logLevel,
      );
      _watchStartBegins(attempt);

      return;
    }

    final failure = _failures.stream.first.then<ConnectFailure?>((f) => f, onError: (_) => null);
    await _vpnRepository.start(
      server: server,
      routingProfile: routingProfile,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );
    _watchStartBegins(attempt);

    // Wait for either connection or a service failure so a silent rendezvous
    // automatically triggers the second attempt with known_addresses.
    final outcome = await Future.any<Object?>([
      _waitForState(VpnState.connected, attempt, AntiDpiAuto.attemptTimeout),
      failure,
    ]);
    if (_disposed || attempt != _startAttempt || outcome == true) {
      return;
    }
    if (outcome == ConnectFailure.p2pNoService) {
      _p2pRetriedServerId = server.id;
      _autoSwitching = true;
      try {
        await _vpnRepository.stop();
        await _waitForState(VpnState.disconnected, attempt, const Duration(seconds: 3));
      } finally {
        _autoSwitching = false;
      }
      if (_disposed || attempt != _startAttempt) {
        return;
      }
      final retryServer = server.copyWith(
        serverData: server.serverData.copyWith(
          p2p: ValueData(p2p.copyWith(knockFirst: true)),
        ),
      );
      await _vpnRepository.start(
        server: retryServer,
        routingProfile: routingProfile,
        excludedRoutes: excludedRoutes,
        logLevel: logLevel,
      );
    } else if (outcome is ConnectFailure) {
      _p2pRetriedServerId = server.id;
    }
  }

  Future<void> _startWithTechniques({
    required int attempt,
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
    required bool directFirst,
  }) async {
    final ln = Localization.ln;
    final auto = AntiDpiAuto(_preferences);
    _autoServerId = server.id;
    final fingerprintClock = Stopwatch()..start();
    final fingerprint = await NetworkFingerprints.current(kind: await AntiDpiAuto.networkKind());
    DoctorTrace.add('round step fingerprint: ${fingerprintClock.elapsedMilliseconds} ms');
    final kind = fingerprint.kind;
    final network = fingerprint.key;
    await NetworkFingerprint.rememberKind(_preferences, fingerprint);
    final directFails = auto.directFails(serverId: server.id, network: network, kind: kind);
    final networkName = networkNameByKey(ln, _preferences, network, kind);
    final bySubscription = !directFirst;
    if (bySubscription) {
      await auto.moveToSubscription(server.id);
    }
    final techniques = <int>[
      if (directFirst && !directFails) 0,
      if (!directFirst || !auto.failedToday(serverId: server.id, network: network))
        ...auto.order(
          serverId: server.id,
          network: network,
          bySubscription: bySubscription,
          limit: directFirst ? AntiDpiAuto.modes.length : AntiDpiAuto.modesPerAttempt,
        ),
    ];
    final planned = ConnectFailures.isFrozen(server.serverData.ipAddress) ? techniques.take(1).toList() : techniques;

    AntiDpiAuto.running.value = true;
    AntiDpiAuto.lastRound.value = null;
    final triedModes = <int>[];
    var pathCut = false;
    try {
      final bypassTotal = planned.where((technique) => technique != 0).length;
      var bypassTried = 0;
      for (final (index, technique) in planned.indexed) {
        if (_disposed ||
            attempt != _startAttempt ||
            (directFirst && !DailyBypassPreferences.automaticFor(server.serverData, _preferences))) {
          return;
        }
        if (index > 0) {
          final switchClock = Stopwatch()..start();
          _autoSwitching = true;
          try {
            await SwitchGuard.hold(server.serverData, _preferences);
            await _vpnRepository.stop();
            await _waitForState(VpnState.disconnected, attempt, const Duration(seconds: 3));
            await Future<void>.delayed(AntiDpiAuto.switchPause);
            DoctorTrace.add('round step stop and pause: ${switchClock.elapsedMilliseconds} ms');
          } finally {
            _autoSwitching = false;
          }
          if (_disposed || attempt != _startAttempt) {
            return;
          }
        }

        if (technique == 0) {
          _showAntiDpiStatus(AntiDpiStatus(step: AntiDpiStep.tryingDirect, networkName: networkName));
        } else {
          bypassTried++;
          if (directFirst) {
            _showAntiDpiStatus(
              AntiDpiStatus(
                step: AntiDpiStep.tryingTechnique,
                index: bypassTried,
                total: bypassTotal,
                mode: technique,
                networkName: networkName,
              ),
            );
          }
        }

        final outcome = await _tryTechnique(
          attempt: attempt,
          server: server,
          routingProfile: routingProfile,
          excludedRoutes: excludedRoutes,
          logLevel: logLevel,
          technique: technique,
          first: index == 0,
        );
        if (outcome == _TechniqueOutcome.connected) {
          if (technique == 0) {
            await auto.forgetDirectFailure(serverId: server.id, network: network);
          } else {
            triedModes.add(technique);
            if (directFirst && pathCut) {
              await auto.rememberDirectFailure(serverId: server.id, network: network);
            }
            await auto.remember(
              serverId: server.id,
              network: network,
              mode: technique,
              bySubscription: bySubscription,
            );
          }
          AntiDpiAuto.lastRound.value = AntiDpiRound(
            serverId: server.id,
            network: network,
            kind: kind,
            triedPlain: planned.contains(0),
            triedModes: triedModes,
            workedMode: technique,
            pathCut: pathCut,
            at: DateTime.now(),
          );
          if (directFirst) {
            _showAntiDpiStatus(
              AntiDpiStatus(
                step: AntiDpiStep.worked,
                mode: technique,
                networkName: networkName,
                plainWorked: technique == 0,
              ),
              hideAfter: const Duration(seconds: 8),
            );
          }

          return;
        }
        if (outcome == _TechniqueOutcome.unreachable) {
          if (directFirst && technique != 0) await auto.rememberFailed(serverId: server.id, network: network);
          _clearAntiDpiStatus();

          return;
        }
        pathCut = true;
        if (technique == 0) {
          _showAntiDpiStatus(
            AntiDpiStatus(step: AntiDpiStep.cut, networkName: networkName),
          );
        } else {
          triedModes.add(technique);
        }
      }
    } finally {
      AntiDpiAuto.running.value = false;
    }

    if (_disposed || attempt != _startAttempt) {
      return;
    }
    if (directFirst) await auto.rememberFailed(serverId: server.id, network: network);
    await auto.advance(
      serverId: server.id,
      network: network,
      count: planned.where((technique) => technique != 0).length,
    );
    AntiDpiAuto.lastRound.value = AntiDpiRound(
      serverId: server.id,
      network: network,
      kind: kind,
      triedPlain: planned.contains(0),
      triedModes: triedModes,
      workedMode: null,
      pathCut: pathCut,
      at: DateTime.now(),
    );
    _showAntiDpiStatus(
      AntiDpiStatus(
        step: AntiDpiStep.failed,
        bypassTried: planned.where((technique) => technique != 0).length,
        triedPlain: planned.contains(0),
        networkName: networkName,
      ),
      hideAfter: const Duration(seconds: 12),
    );
    DoctorTrace.add('round failed: ${planned.join(', ')} tried, the VPN stops');
    await stop();
    _antiDpiAutoFailed.value = true;
  }

  void _showAntiDpiStatus(AntiDpiStatus status, {Duration? hideAfter}) {
    _antiDpiStatusTimer?.cancel();
    _antiDpiStatusTimer = null;
    _antiDpiStatus.value = status;
    if (hideAfter == null) return;
    _antiDpiStatusTimer = Timer(hideAfter, _clearAntiDpiStatus);
  }

  void _clearAntiDpiStatus() {
    _antiDpiStatusTimer?.cancel();
    _antiDpiStatusTimer = null;
    _antiDpiStatus.value = null;
  }

  Future<_TechniqueOutcome> _tryTechnique({
    required int attempt,
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
    required int technique,
    required bool first,
  }) async {
    final techniqueClock = Stopwatch()..start();
    _autoAntiDpiMode = technique == 0 ? null : technique;
    final failure = _failures.stream.first.then<ConnectFailure?>((f) => f, onError: (_) => null);
    await _vpnRepository.start(
      server: technique == 0
          ? server
          : server.copyWith(
              serverData: server.serverData.copyWith(antiDpi: true, antiDpiMode: technique),
            ),
      routingProfile: routingProfile,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );
    if (first) {
      _watchStartBegins(attempt);
    }

    final outcome = await Future.any<Object?>([
      _waitForState(VpnState.connected, attempt, AntiDpiAuto.attemptTimeout),
      failure,
    ]);
    final label = technique == 0 ? 'plain' : 'mode $technique';
    DoctorTrace.add('round step $label: ${techniqueClock.elapsedMilliseconds} ms');
    if (outcome == true) {
      DoctorTrace.add('$label: connected');

      return _TechniqueOutcome.connected;
    }
    if (outcome == ConnectFailure.helloReset || outcome == ConnectFailure.helloNoAnswer) {
      DoctorTrace.add('$label: ${(outcome! as ConnectFailure).name}, path cut');

      return _TechniqueOutcome.cut;
    }
    DoctorTrace.add(
      '$label: ${outcome is ConnectFailure ? outcome.name : 'no answer in ${AntiDpiAuto.attemptTimeout.inSeconds} s'}, '
      'round ends, the engine goes on (state ${_stateNotifier.value.name})',
    );

    return _TechniqueOutcome.unreachable;
  }

  Future<bool> _waitForState(VpnState target, int attempt, Duration timeout) async {
    if (_stateNotifier.value == target) {
      return true;
    }

    final reached = Completer<bool>();
    void listener() {
      if (_stateNotifier.value == target && !reached.isCompleted) {
        reached.complete(true);
      }
    }

    _stateNotifier.addListener(listener);
    final timer = Timer(timeout, () {
      if (!reached.isCompleted) {
        reached.complete(false);
      }
    });
    try {
      return await reached.future && attempt == _startAttempt;
    } finally {
      timer.cancel();
      _stateNotifier.removeListener(listener);
    }
  }

  void _watchStartBegins(int attempt) {
    _preparingServerId = null;
    unawaited(
      Future<void>.delayed(_startGrace, () {
        final stillThisAttempt = attempt == _startAttempt;
        if (!_disposed && stillThisAttempt && _isAppInFront() && !_leftDisconnectedSinceStart) {
          _startDidNotBegin.value = true;
        }
      }),
    );
  }

  Future<void> updateConfiguration({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) => _vpnRepository.updateConfiguration(
    server: switch (_autoAntiDpiMode) {
      final mode? when server.id == _autoServerId => server.copyWith(
        serverData: server.serverData.copyWith(antiDpi: true, antiDpiMode: mode),
      ),
      _ => server,
    },
    routingProfile: routingProfile,
    excludedRoutes: excludedRoutes,
    logLevel: logLevel,
  );

  Future<void> stop({bool fromStart = false}) async {
    _startAttempt++;
    if (!fromStart) {
      _lastStartKey = null;
      _preparingServerId = null;
      _currentChainId = null;
      _chainStatus.value = null;
      // Also when already disconnected: a switch may be between two engines.
      await SwitchGuard.release();
    }
    if (_stateNotifier.value == VpnState.disconnected && defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    await _vpnRepository.stop();
    if (!_disposed) {
      _setVpnState(VpnState.disconnected);
    }
  }

  Future<void> stopAndWaitUntilDisconnected() async {
    if (_stateNotifier.value == VpnState.disconnected) {
      return;
    }

    final disconnectedCompleter = Completer<void>();
    void disconnectedStateListener() {
      if (_stateNotifier.value == VpnState.disconnected && !disconnectedCompleter.isCompleted) {
        disconnectedCompleter.complete();
      }
    }

    _stateNotifier.addListener(disconnectedStateListener);
    try {
      await _vpnRepository.stop();
      await disconnectedCompleter.future;
    } finally {
      _stateNotifier.removeListener(disconnectedStateListener);
    }
  }

  void _setVpnState(VpnState state) {
    if (_disposed) {
      return;
    }
    if (state != VpnState.disconnected) {
      _leftDisconnectedSinceStart = true;
    }
    if (state == VpnState.connected && _sinceTap != null) {
      DoctorTrace.add('connected in ${_sinceTap!.elapsedMilliseconds} ms since tap');
      _sinceTap!.stop();
      _sinceTap = null;
    }
    if (state == VpnState.connected && _currentServerId != null) {
      _p2pRetriedServerId = null;
      _lastConnectFailure.value = null;
      ConnectFailures.clear(_currentServerId!, address: _currentAddress);
      NetDiagnostics.clear(_currentServerId!);
    }
    if (state == VpnState.disconnected) {
      _logBuffer.clear();
    }
    final previousState = _stateNotifier.value;
    _vpnStateRevision++;
    _stateNotifier.value = state;
    DesktopTrafficRecorder.instance.onState(state, _currentServerId);
    _syncTunnelHttpRouter(state, _vpnStateRevision);

    if (previousState != state && _onStateTransition != null) {
      unawaited(
        _onStateTransition(
          previousState: previousState,
          state: state,
          autoSwitching: _autoSwitching,
          lastServerName: _lastServerName,
        ),
      );
    }
  }

  void _syncTunnelHttpRouter(VpnState state, int revision) {
    if (state == VpnState.connected) {
      TunnelHttpRouter.setVpnState(connected: true);
      unawaited(_refreshTunnelProxy(revision));
    } else if (state == VpnState.waitingForRecovery || state == VpnState.recovering) {
      TunnelHttpRouter.setVpnState(connected: true);
    } else {
      TunnelHttpRouter.setVpnState(connected: false);
    }
  }

  Future<void> _refreshTunnelProxy(int revision) async {
    final info = await _vpnRepository.getAppProxyInfo();
    if (_disposed || _vpnStateRevision != revision || _stateNotifier.value != VpnState.connected) {
      return;
    }
    TunnelHttpRouter.setVpnState(
      connected: true,
      proxy: info == null
          ? null
          : TunnelProxyEndpoint(
              host: info.host,
              port: info.port,
              username: info.username,
              password: info.password,
            ),
    );
  }

  Future<void> _listenToVpnStates() async {
    final stream = await _vpnRepository.listenToStates();
    if (_disposed) {
      return;
    }
    _vpnStreamSub = stream.listen(_setVpnState);
  }

  Future<void> _listenToLogs(int gen) async {
    final stream = await _vpnRepository.listenToLogs();
    if (_disposed || !_logsRequested || gen != _logsListenGen) {
      return;
    }
    _logStreamSub = stream.listen(_logBuffer.add);
  }

  Future<void> refreshState() async {
    final revisionBeforeRequest = _vpnStateRevision;
    final state = await _vpnRepository.requestState();
    if (_disposed || revisionBeforeRequest != _vpnStateRevision) {
      return;
    }
    _setVpnState(state);
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _logsRequested = false;
    _logsListenGen++;
    DesktopTrafficRecorder.instance.dispose();
    _clearAntiDpiStatus();
    _logStreamSub?.cancel().ignore();
    _vpnStreamSub?.cancel().ignore();
    _failureSub?.cancel().ignore();
    _diagnosticSub?.cancel().ignore();
    _hopStateSub?.cancel().ignore();
    _hopFailureSub?.cancel().ignore();
    _failures.close().ignore();
    _chainStatus.dispose();
    _lastConnectFailure.dispose();
    _stateNotifier.dispose();
    _logBuffer.dispose();
  }
}
