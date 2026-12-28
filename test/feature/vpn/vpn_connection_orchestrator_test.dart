import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_connection_orchestrator.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_log_buffer.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

class _FakeVpnRepository implements VpnRepository {
  final statesController = StreamController<VpnState>.broadcast();
  final logsController = StreamController<VpnLog>.broadcast();
  final failuresController = StreamController<ConnectFailure>.broadcast();
  final diagnosticsController = StreamController<NetDiagnostic>.broadcast();
  final pingsController = StreamController<int>.broadcast();

  int startCalls = 0;
  int stopCalls = 0;
  Completer<VpnState>? pendingRequestState;

  @override
  Stream<ConnectFailure> get connectFailures => failuresController.stream;

  @override
  Stream<NetDiagnostic> get netDiagnostics => diagnosticsController.stream;

  @override
  Stream<int> get tunnelPings => pingsController.stream;

  @override
  Stream<String> get p2pAddresses => const Stream<String>.empty();

  @override
  Stream<ChainHopState> get hopStates => const Stream<ChainHopState>.empty();

  @override
  Stream<ChainHopFailure> get hopFailures => const Stream<ChainHopFailure>.empty();

  @override
  Future<void> startChain({
    required Server firstServer,
    List<String> firstHopAddresses = const [],
    required Server server,
    bool secondHopPadOff = false,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {}

  @override
  Future<void> start({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    startCalls++;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> updateConfiguration({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {}

  @override
  Future<void> deleteConfiguration() async {}

  @override
  Future<Stream<VpnState>> listenToStates() async => statesController.stream;

  @override
  Future<Stream<VpnLog>> listenToLogs() async => logsController.stream;

  @override
  Future<VpnState> requestState() => pendingRequestState?.future ?? Future.value(VpnState.disconnected);

  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;

  void close() {
    statesController.close();
    logsController.close();
    failuresController.close();
    diagnosticsController.close();
    pingsController.close();
  }
}

Server _server() => Server(
  id: 'srv-1',
  serverData: const ServerData(
    name: 'Test',
    ipAddress: '198.51.100.1:443',
    domain: 'vpn.example.test',
    username: 'u',
    password: 'p',
    vpnProtocol: VpnProtocol.http2,
    dnsServers: ['1.1.1.1'],
    routingProfileId: '1',
    selected: true,
    ipv6: false,
    antiDpi: true,
    antiDpiMode: 1,
  ),
);

RoutingProfile _profile() => RoutingProfile(
  id: '1',
  data: const RoutingProfileData(
    name: 'Default',
    defaultMode: RoutingMode.vpn,
    bypassRules: [],
    vpnRules: [],
  ),
);

void main() {
  test('deduplicates rapid double start for the same server without WidgetTester', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeVpnRepository();
    addTearDown(repo.close);

    final orchestrator = VpnConnectionOrchestrator(
      vpnRepository: repo,
      preferences: prefs,
      startDidNotBegin: ValueNotifier(false),
      antiDpiAutoFailed: ValueNotifier(false),
      antiDpiStatus: ValueNotifier(null),
      isAppInFront: () => true,
      logBuffer: VpnLogBuffer(flushInterval: Duration.zero),
    );
    addTearDown(orchestrator.dispose);

    final server = _server();
    final profile = _profile();
    await Future.wait([
      orchestrator.start(
        server: server,
        routingProfile: profile,
        excludedRoutes: const [],
        logLevel: VpnConfigurationLogLevel.info,
      ),
      orchestrator.start(
        server: server,
        routingProfile: profile,
        excludedRoutes: const [],
        logLevel: VpnConfigurationLogLevel.info,
      ),
    ]);

    expect(repo.startCalls, 1);
  });

  test('ignores stale refreshState result when a newer state event arrived', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeVpnRepository();
    addTearDown(repo.close);

    final orchestrator = VpnConnectionOrchestrator(
      vpnRepository: repo,
      preferences: prefs,
      startDidNotBegin: ValueNotifier(false),
      antiDpiAutoFailed: ValueNotifier(false),
      antiDpiStatus: ValueNotifier(null),
      isAppInFront: () => true,
      logBuffer: VpnLogBuffer(flushInterval: Duration.zero),
    );
    addTearDown(orchestrator.dispose);

    // Let listenToStates attach.
    await Future<void>.delayed(Duration.zero);

    repo.pendingRequestState = Completer<VpnState>();
    final refreshFuture = orchestrator.refreshState();

    repo.statesController.add(VpnState.connected);
    await Future<void>.delayed(Duration.zero);
    expect(orchestrator.state, VpnState.connected);

    repo.pendingRequestState!.complete(VpnState.disconnected);
    await refreshFuture;

    expect(orchestrator.state, VpnState.connected);
  });
}
