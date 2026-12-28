import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/kill_switch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/mtu_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/native_sources/endpoint_ca_resolver.dart';
import 'package:trusttunnel/data/datasources/native_sources/vpn_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/ru_services_settings_datasource.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/data/repository/subscription_repository.dart';
import 'package:trusttunnel/data/repository/vpn_repository.dart';
import 'package:trusttunnel/data/ru_lists/ru_lists_service.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/vpn_connection_orchestrator.dart';
import 'package:trusttunnel/feature/vpn/widgets/auto_failover_scope.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/logs/log_record.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/models/query_log_row.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;
import 'package:vpn_plugin/vpn_plugin.dart';

const _p2pKey = 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=';

class _RecordingVpnPlugin implements VpnPlugin {
  final started = <Configuration>[];
  @override
  Stream<p.VpnManagerState> get states => const Stream.empty();
  @override
  Stream<QueryLogRow> get queryLog => const Stream.empty();
  @override
  Stream<ConnectFailure> get connectFailures => const Stream.empty();
  @override
  Stream<NetDiagnostic> get netDiagnostics => const Stream.empty();
  @override
  Stream<int> get tunnelPings => const Stream.empty();
  @override
  Stream<String> get endpointAddresses => const Stream.empty();
  @override
  Stream<String> get p2pAddresses => const Stream.empty();
  @override
  Stream<ChainHopState> get hopStates => const Stream.empty();
  @override
  Stream<ChainHopFailure> get hopFailures => const Stream.empty();
  @override
  Future<void> start({required Configuration configuration}) async => started.add(configuration);
  @override
  Future<void> startChain({
    required Configuration firstConfiguration,
    required Configuration configuration,
    List<String> firstHopAddresses = const [],
  }) async {}
  @override
  Future<void> updateConfiguration({required Configuration? configuration}) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<p.VpnManagerState> getCurrentState() async => p.VpnManagerState.disconnected;
  @override
  Future<List<LogRecord>> exportLogsFor(List<String> paths) async => const [];
  @override
  Future<List<String>> fetchLogsPath() async => const [];
  @override
  Future<void> clearLogs() async {}
  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;
}

class _FakeKillSwitch implements KillSwitchSettingsDataSource {
  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<void> setEnabled(bool enabled) async {}
}

class _FakeMtu implements MtuSettingsDataSource {
  @override
  Future<int> getValue() async => 1380;
  @override
  Future<void> setValue(int value) async {}
}

class _FakeRu implements RuServicesSettingsDataSource {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> setEnabled(bool enabled) async {}
  @override
  Future<List<String>> getRules() async => const [];
  @override
  Future<void> setRules(List<String> rules) async {}
}

class _FakeAppSplit implements AppSplitSettingsDataSource {
  @override
  Future<AppSplitMode> getMode() async => AppSplitMode.off;
  @override
  Future<void> setMode(AppSplitMode mode) async {}
  @override
  Future<List<String>> getApps(AppSplitMode mode) async => const [];
  @override
  Future<void> setApps(AppSplitMode mode, List<String> packages) async {}
  @override
  Future<bool> getAutoRuCn() async => false;
  @override
  Future<void> setAutoRuCn(bool enabled) async {}
  @override
  Future<List<String>> getForcedVpn() async => const [];
  @override
  Future<void> setForcedVpn(List<String> packages) async {}
}

class _UnusedServers implements ServerRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _UnusedSubscriptions implements SubscriptionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeVpnRepo implements VpnRepository {
  final stateController = StreamController<VpnState>.broadcast();
  final failureController = StreamController<ConnectFailure>.broadcast();
  final startedServers = <Server>[];

  Future<void> dispose() async {
    await stateController.close();
    await failureController.close();
  }

  @override
  Future<void> start({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    startedServers.add(server);
    stateController.add(VpnState.connecting);
  }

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
  Future<void> stop() async {
    stateController.add(VpnState.disconnected);
  }

  @override
  Future<Stream<VpnState>> listenToStates() async => stateController.stream;
  @override
  Future<Stream<VpnLog>> listenToLogs() async => const Stream.empty();
  @override
  Stream<ConnectFailure> get connectFailures => failureController.stream;
  @override
  Stream<NetDiagnostic> get netDiagnostics => const Stream.empty();
  @override
  Stream<int> get tunnelPings => const Stream.empty();
  @override
  Stream<String> get p2pAddresses => const Stream.empty();
  @override
  Stream<ChainHopState> get hopStates => const Stream.empty();
  @override
  Stream<ChainHopFailure> get hopFailures => const Stream.empty();
  @override
  Future<VpnState> requestState() async => VpnState.disconnected;
  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() async => null;
  @override
  Future<void> updateConfiguration({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {}
  @override
  Future<void> deleteConfiguration() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const profileData = RoutingProfileData(
    name: 'Default',
    defaultMode: RoutingMode.vpn,
    bypassRules: [],
    vpnRules: [],
  );
  final profile = RoutingProfile(id: '1', data: profileData);

  setUp(() {
    const appsChannel = MethodChannel('cattunnel/apps');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      appsChannel,
      (_) async => <String>[],
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        appsChannel,
        null,
      ),
    );
  });

  test(
    'owner 24.12 invariant: ordinary server selected with Home in list -> no P2P config, no KNOCK, '
    'AutoFailover and Doctor never switch to or probe Home',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final plugin = _RecordingVpnPlugin();
      final ds = VpnDataSourceImpl(
        vpnPlugin: plugin,
        killSwitchSettingsDataSource: _FakeKillSwitch(),
        mtuSettingsDataSource: _FakeMtu(),
        ruServicesSettingsDataSource: _FakeRu(),
        appSplitSettingsDataSource: _FakeAppSplit(),
        ruListsService: RuListsService(),
        endpointCaResolver: EndpointCaResolver(),
        preferences: prefs,
      );

      final deadListener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = deadListener.port;
      await deadListener.close();

      var homeTcpConnects = 0;
      final homeListener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      homeListener.listen((s) {
        homeTcpConnects++;
        s.destroy();
      });
      addTearDown(homeListener.close);

      var homeUdpPackets = 0;
      final homeUdp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      homeUdp.listen((event) {
        if (event == RawSocketEvent.read && homeUdp.receive() != null) {
          homeUdpPackets++;
        }
      });
      addTearDown(homeUdp.close);

      final ordinarySelected = Server(
        id: '1',
        serverData: ServerData(
          name: 'Oslo',
          ipAddress: '127.0.0.1:$deadPort',
          domain: 'oslo.example.org',
          username: 'u',
          password: 'p',
          vpnProtocol: VpnProtocol.http2,
          dnsServers: const [],
          routingProfileId: '1',
          ipv6: true,
          selected: true,
          subscriptionName: 'Family',
        ),
      );
      final homeInList = Server(
        id: '2',
        serverData: ServerData(
          name: 'Home',
          ipAddress: '127.0.0.1:${homeListener.port}',
          domain: 'home.example.org',
          username: 'u',
          password: 'p',
          vpnProtocol: VpnProtocol.quic,
          dnsServers: const [],
          routingProfileId: '1',
          ipv6: true,
          subscriptionName: 'Family',
          p2p: ServerP2pData(
            key: _p2pKey,
            services: ['127.0.0.1:${homeUdp.port}'],
            known: ['127.0.0.1:${homeUdp.port}'],
            lastAddress: '127.0.0.1:${homeUdp.port}',
          ),
        ),
      );

      // 1. Connecting the selected ordinary server produces ZERO P2P config / KNOCK.
      await ds.start(
        server: ordinarySelected.serverData,
        routingProfile: profileData,
        excludedRoutes: const [],
        logLevel: VpnConfigurationLogLevel.error,
      );
      expect(plugin.started, hasLength(1));
      expect(plugin.started.single.endpoint.p2p, isNull);
      final encoded = const ConfigurationCodec().encode(plugin.started.single);
      expect(encoded, isNot(contains('[endpoint.p2p]')));
      expect(encoded, isNot(contains('rendezvous')));
      expect(encoded, isNot(contains('known_addresses')));

      // 2. AutoFailover never switches to Home (even if somehow sharing a subscription name).
      expect(AutoFailoverScope.canUseAsAlternative(ordinarySelected, homeInList), isFalse);
      expect(AutoFailoverScope.nextServer([ordinarySelected, homeInList], ordinarySelected), isNull);

      // 3. Doctor never probes or switches to Home.
      final diagnosis = await ConnectionDiagnostics(
        subscriptionRepository: _UnusedSubscriptions(),
        serverRepository: _UnusedServers(),
      ).run(ordinarySelected, otherServers: [homeInList], onStep: (_, _) {});
      expect(diagnosis.alternative, isNull);
      expect(homeTcpConnects, 0);
      expect(homeUdpPackets, 0);
    },
  );

  test('Home knock_first=false omits known_addresses on first attempt and includes them on retry', () async {
    const p2p = ServerP2pData(
      key: _p2pKey,
      services: ['192.0.2.10:3478'],
      known: ['203.0.113.7:51820', '203.0.113.8:51820'],
      lastAddress: '203.0.113.9:51820',
      knockFirst: false,
    );

    // First attempt: no known_addresses -> engine does not send KNOCK.
    final first = p2p.toPlugin();
    expect(first.knownAddresses, isEmpty);

    // Retry: lastAddress goes first, then manual known, capped at 4.
    final retry = p2p.toPlugin(isRetry: true);
    expect(retry.knownAddresses, ['203.0.113.9:51820', '203.0.113.7:51820', '203.0.113.8:51820']);

    // When remember=false, lastAddress is never passed even on retry.
    final noRemember = p2p.copyWith(remember: false).toPlugin(isRetry: true);
    expect(noRemember.knownAddresses, ['203.0.113.7:51820', '203.0.113.8:51820']);

    // Through VpnConnectionOrchestrator: first start omits known_addresses,
    // p2pNoService triggers retry with known_addresses.
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeVpnRepo();
    final orchestrator = VpnConnectionOrchestrator(
      vpnRepository: repo,
      preferences: prefs,
      startDidNotBegin: ValueNotifier(false),
      antiDpiAutoFailed: ValueNotifier(false),
      antiDpiStatus: ValueNotifier(null),
      isAppInFront: () => true,
    );
    addTearDown(() async {
      orchestrator.dispose();
      await repo.dispose();
    });

    final homeServer = Server(
      id: 'home-knock',
      serverData: const ServerData(
        name: 'Home',
        ipAddress: '',
        domain: 'home.example.org',
        username: 'u',
        password: 'p',
        vpnProtocol: VpnProtocol.quic,
        dnsServers: [],
        routingProfileId: '1',
        ipv6: true,
        p2p: p2p,
      ),
    );

    final startFuture = orchestrator.start(
      server: homeServer,
      routingProfile: profile,
      excludedRoutes: const [],
      logLevel: VpnConfigurationLogLevel.error,
    );
    await pumpEventQueue();
    expect(repo.startedServers, hasLength(1));
    expect(repo.startedServers[0].serverData.p2p!.toPlugin().knownAddresses, isEmpty);

    // Services silent -> orchestrator retries with known_addresses.
    repo.failureController.add(ConnectFailure.p2pNoService);
    await startFuture;

    expect(repo.startedServers, hasLength(2));
    expect(
      repo.startedServers[1].serverData.p2p!.toPlugin().knownAddresses,
      ['203.0.113.9:51820', '203.0.113.7:51820', '203.0.113.8:51820'],
    );
  });
}
