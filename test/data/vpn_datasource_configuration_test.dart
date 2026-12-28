import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/kill_switch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/mtu_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/native_sources/endpoint_ca_resolver.dart';
import 'package:trusttunnel/data/datasources/native_sources/vpn_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/ru_services_settings_datasource.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/domain/post_quantum_preferences.dart';
import 'package:trusttunnel/data/ru_lists/ru_lists_service.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/logs/log_record.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/models/query_log_row.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;
import 'package:vpn_plugin/vpn_plugin.dart';

class _FakeVpnPlugin implements VpnPlugin {
  Configuration? lastStarted;
  Configuration? lastUpdated;
  Configuration? lastChainFirst;
  Configuration? lastChainSecond;
  List<String>? lastChainFirstHopAddresses;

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
  Future<void> start({required Configuration configuration}) async {
    lastStarted = configuration;
  }

  @override
  Future<void> startChain({
    required Configuration firstConfiguration,
    required Configuration configuration,
    List<String> firstHopAddresses = const [],
  }) async {
    lastChainFirst = firstConfiguration;
    lastChainSecond = configuration;
    lastChainFirstHopAddresses = firstHopAddresses;
  }

  @override
  Future<void> updateConfiguration({required Configuration? configuration}) async {
    lastUpdated = configuration;
  }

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
  final bool enabled;
  _FakeKillSwitch([this.enabled = true]);

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> setEnabled(bool enabled) async {}
}

class _FakeMtu implements MtuSettingsDataSource {
  @override
  Future<int> getValue() async => 1380;

  @override
  Future<void> setValue(int value) async {}
}

class _FakeRuServices implements RuServicesSettingsDataSource {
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
  Future<AppSplitMode> getMode() async => AppSplitMode.exclude;

  @override
  Future<void> setMode(AppSplitMode mode) async {}

  @override
  Future<List<String>> getApps(AppSplitMode mode) async => const ['com.example.bypass'];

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('start and updateConfiguration build identical engine configurations', () async {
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
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await PostQuantumPreferences.setEnabled(prefs, false);
    final plugin = _FakeVpnPlugin();
    final ds = VpnDataSourceImpl(
      vpnPlugin: plugin,
      killSwitchSettingsDataSource: _FakeKillSwitch(),
      mtuSettingsDataSource: _FakeMtu(),
      ruServicesSettingsDataSource: _FakeRuServices(),
      appSplitSettingsDataSource: _FakeAppSplit(),
      ruListsService: RuListsService(),
      endpointCaResolver: EndpointCaResolver(),
      preferences: prefs,
    );

    const server = ServerData(
      name: 'Test',
      ipAddress: '198.51.100.10:443',
      domain: 'vpn.example.test',
      username: 'user',
      password: 'secret',
      vpnProtocol: VpnProtocol.http2,
      dnsServers: ['1.1.1.1'],
      routingProfileId: '1',
      selected: true,
      ipv6: true,
      certificate: Certificate(name: 'cert', data: '-----BEGIN CERTIFICATE-----\nTEST\n-----END CERTIFICATE-----'),
      antiDpi: true,
      antiDpiMode: 2,
      tlsProfile: 'chrome',
      h2PaddingFrames: 4,
      xhttpEnabled: true,
      xhttpPath: '/api/v2/',
      transportTuning: TransportTuning(connectUploadFrame: 8192),
      blockQuic: true,
      customSni: 'cdn.example.test',
    );
    const profile = RoutingProfileData(
      name: 'Default',
      defaultMode: RoutingMode.vpn,
      bypassRules: ['example.local'],
      vpnRules: [],
    );

    await ds.start(
      server: server,
      routingProfile: profile,
      excludedRoutes: const ['10.0.0.0/8'],
      logLevel: VpnConfigurationLogLevel.info,
    );
    await ds.updateConfiguration(
      server: server,
      routingProfile: profile,
      excludedRoutes: const ['10.0.0.0/8'],
      logLevel: VpnConfigurationLogLevel.info,
    );

    expect(plugin.lastStarted, isNotNull);
    expect(plugin.lastUpdated, isNotNull);
    const encoder = ConfigurationEncoder();
    expect(encoder.convert(plugin.lastUpdated!), encoder.convert(plugin.lastStarted!));
    expect(plugin.lastStarted!.postQuantumGroupEnabled, isFalse);
    expect(plugin.lastStarted!.killSwitchEnabled, isTrue);
    expect(plugin.lastStarted!.tun.mtuSize, 1380);
  });

  test('startChain forces kill switch on both hops and disables anti-DPI on hop 2', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final plugin = _FakeVpnPlugin();
    final ds = VpnDataSourceImpl(
      vpnPlugin: plugin,
      killSwitchSettingsDataSource: _FakeKillSwitch(false),
      mtuSettingsDataSource: _FakeMtu(),
      ruServicesSettingsDataSource: _FakeRuServices(),
      appSplitSettingsDataSource: _FakeAppSplit(),
      ruListsService: RuListsService(),
      endpointCaResolver: EndpointCaResolver(),
      preferences: prefs,
    );

    const first = ServerData(
      name: 'Oslo',
      ipAddress: '198.51.100.1:443',
      domain: 'oslo.example.test',
      username: 'u1',
      password: 'p1',
      vpnProtocol: VpnProtocol.http2,
      dnsServers: ['1.1.1.1'],
      routingProfileId: '1',
      ipv6: false,
      antiDpi: true,
      antiDpiMode: 2,
    );
    const second = ServerData(
      name: 'Reykjavik',
      ipAddress: '198.51.100.2:443',
      domain: 'reykjavik.example.test',
      username: 'u2',
      password: 'p2',
      vpnProtocol: VpnProtocol.http2,
      dnsServers: ['1.1.1.1'],
      routingProfileId: '1',
      ipv6: false,
      antiDpi: true,
      antiDpiMode: 3,
    );
    const profile = RoutingProfileData(
      name: 'Default',
      defaultMode: RoutingMode.vpn,
      bypassRules: ['example.local'],
      vpnRules: [],
    );

    await ds.startChain(
      firstServer: first,
      firstHopAddresses: const ['198.51.100.1'],
      server: second,
      routingProfile: profile,
      excludedRoutes: const ['10.0.0.0/8'],
      logLevel: VpnConfigurationLogLevel.info,
    );

    expect(plugin.lastChainFirst, isNotNull);
    expect(plugin.lastChainSecond, isNotNull);
    expect(plugin.lastChainFirst!.killSwitchEnabled, isTrue);
    expect(plugin.lastChainFirst!.endpoint.exclusions, isEmpty);
    expect(plugin.lastChainFirst!.endpoint.antiDpi, isTrue);
    expect(plugin.lastChainSecond!.killSwitchEnabled, isTrue);
    expect(plugin.lastChainSecond!.endpoint.antiDpi, isFalse);
    expect(plugin.lastChainSecond!.endpoint.exclusions, isNotEmpty);
    expect(plugin.lastChainFirstHopAddresses, const ['198.51.100.1']);
  });
}
