import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/data/datasources/app_split_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/kill_switch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/mtu_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/native_sources/endpoint_ca_resolver.dart';
import 'package:trusttunnel/data/datasources/native_sources/vpn_datasource_impl.dart';
import 'package:trusttunnel/data/datasources/ru_services_settings_datasource.dart';
import 'package:trusttunnel/data/domain/chain_config_builder.dart';
import 'package:trusttunnel/data/domain/chain_hop_eligibility.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/ru_lists/ru_lists_service.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/logs/log_record.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/models/query_log_row.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;
import 'package:vpn_plugin/vpn_plugin.dart';

const _key = 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=';

class _NoopVpnPlugin implements VpnPlugin {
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
  Future<void> start({required Configuration configuration}) async {}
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

class _KillSwitchOff implements KillSwitchSettingsDataSource {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> setEnabled(bool enabled) async {}
}

class _Mtu implements MtuSettingsDataSource {
  @override
  Future<int> getValue() async => 1360;
  @override
  Future<void> setValue(int value) async {}
}

class _RuOff implements RuServicesSettingsDataSource {
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> setEnabled(bool enabled) async {}
  @override
  Future<List<String>> getRules() async => const [];
  @override
  Future<void> setRules(List<String> rules) async {}
}

class _AppSplit implements AppSplitSettingsDataSource {
  @override
  Future<AppSplitMode> getMode() async => AppSplitMode.exclude;
  @override
  Future<void> setMode(AppSplitMode mode) async {}
  @override
  Future<List<String>> getApps(AppSplitMode mode) async => const ['bank.app'];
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

Server _server(
  String id,
  String name, {
  String ip = '192.0.2.1:443',
  VpnProtocol protocol = VpnProtocol.http2,
  bool cattail = false,
  bool antiDpi = false,
  int antiDpiMode = 0,
  int h2PaddingFrames = 0,
  bool xhttp = false,
  int xhttpPadFrames = 0,
  TransportTuning tuning = const TransportTuning(),
  List<String> rotationAddresses = const [],
  bool rotationEnabled = false,
  ServerP2pData? p2p,
}) => Server(
  id: id,
  serverData: ServerData(
    name: name,
    ipAddress: ip,
    domain: '$id.example.org',
    username: 'u',
    password: 'p',
    vpnProtocol: protocol,
    dnsServers: const ['1.1.1.1'],
    routingProfileId: '1',
    ipv6: true,
    cattailEnabled: cattail,
    cattailPorts: cattail ? '20000-40000' : '',
    cattailKey: cattail ? _key : '',
    antiDpi: antiDpi,
    antiDpiMode: antiDpiMode,
    h2PaddingFrames: h2PaddingFrames,
    xhttpEnabled: xhttp,
    xhttpPadFrames: xhttpPadFrames,
    transportTuning: tuning,
    transportLimits: tuning,
    rotationAddresses: rotationAddresses,
    rotationEnabled: rotationEnabled,
    p2p: p2p,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ChainHopEligibility', () {
    final oslo = _server('1', 'Oslo');
    final reykjavik = _server('2', 'Reykjavik');
    final cairoHttp3 = _server('3', 'Cairo', protocol: VpnProtocol.quic);
    final kyotoCatTail = _server('4', 'Kyoto', cattail: true);
    final home = _server(
      '5',
      'Home',
      ip: '',
      protocol: VpnProtocol.quic,
      p2p: const ServerP2pData(key: _key, services: ['192.0.2.10:3478']),
    );

    test('reports all 5 ineligibility reasons for hop 2', () {
      expect(
        ChainHopEligibility.secondHopIssue(first: oslo, candidate: null),
        ChainSecondHopIneligibility.serverMissing,
      );
      expect(
        ChainHopEligibility.secondHopIssue(first: oslo, candidate: oslo),
        ChainSecondHopIneligibility.sameAsFirst,
      );
      expect(
        ChainHopEligibility.secondHopIssue(first: oslo, candidate: cairoHttp3),
        ChainSecondHopIneligibility.http3,
      );
      expect(
        ChainHopEligibility.secondHopIssue(first: oslo, candidate: kyotoCatTail),
        ChainSecondHopIneligibility.catTail,
      );
      expect(
        ChainHopEligibility.secondHopIssue(first: oslo, candidate: home),
        ChainSecondHopIneligibility.p2pOnlyFirst,
      );
    });

    test('allows ordinary second hop, including after Home (P2P) first hop', () {
      expect(ChainHopEligibility.canBeSecondHop(first: oslo, candidate: reykjavik), isTrue);
      expect(ChainHopEligibility.canBeFirstHop(home), isTrue);
      expect(ChainHopEligibility.canBeSecondHop(first: home, candidate: reykjavik), isTrue);
    });
  });

  group('ChainConfigBuilder & VpnDataSourceImpl.buildChainConfigurations', () {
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

    test('builds valid hop 1 and hop 2 configs with forced killswitch, stripped anti-DPI, and pad_off', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final ds = VpnDataSourceImpl(
        vpnPlugin: _NoopVpnPlugin(),
        killSwitchSettingsDataSource: _KillSwitchOff(), // Global toggle is OFF!
        mtuSettingsDataSource: _Mtu(),
        ruServicesSettingsDataSource: _RuOff(),
        appSplitSettingsDataSource: _AppSplit(),
        ruListsService: RuListsService(),
        endpointCaResolver: EndpointCaResolver(),
        preferences: prefs,
      );

      final hop1Server = _server(
        '1',
        'Oslo',
        ip: '192.0.2.1:443',
        antiDpi: true,
        rotationEnabled: true,
        rotationAddresses: const ['198.51.100.5:443', '[2001:db8::9]:8443'],
      );
      final hop2Server = _server(
        '2',
        'Reykjavik',
        ip: '203.0.113.2:443',
        antiDpi: true,
        antiDpiMode: 3,
        h2PaddingFrames: 4,
        xhttp: true,
        xhttpPadFrames: 5,
        tuning: const TransportTuning(
          padMode: PadMode.tls,
          padScheme: 'v=1;tls=64-128/*',
          xhttpTlsPad: true,
        ),
      );
      const profile = RoutingProfileData(
        name: 'Custom',
        defaultMode: RoutingMode.bypass,
        bypassRules: [],
        vpnRules: ['example.org'],
      );

      final built = await ds.buildChainConfigurations(
        firstServer: hop1Server,
        secondServer: hop2Server,
        secondHopPadOff: true,
        routingProfile: profile,
        excludedRoutes: const ['10.0.0.0/8'],
        logLevel: VpnConfigurationLogLevel.info,
      );

      const codec = ConfigurationCodec();
      final hop1Toml = codec.encode(built.firstHop);
      final hop2Toml = codec.encode(built.secondHop);

      // Hop 1: killswitch forced true, vpn_mode=general, no exclusions, [listener.socks], no TUN.
      expect(built.firstHop.killSwitchEnabled, isTrue);
      expect(built.firstHop.vpnMode, VpnMode.general);
      expect(built.firstHop.endpoint.exclusions, isEmpty);
      expect(built.firstHop.listensOnSocks, isTrue);
      expect(built.firstHop.outboundSocks, isNull);
      expect(built.firstHop.socks.address, startsWith('127.0.0.1:'));
      expect(built.firstHop.socks.username, isNotEmpty);
      expect(built.firstHop.socks.password, isNotEmpty);
      expect(hop1Toml, contains('[listener.socks]'));
      expect(hop1Toml, isNot(contains('[listener.tun]')));
      expect(hop1Toml, contains('killswitch_enabled = true'));
      expect(hop1Toml, contains('vpn_mode = "general"'));

      // Hop 2: outbound_socks5 matches hop 1, first_hop_addresses includes primary + rotation IPs.
      expect(built.secondHop.killSwitchEnabled, isTrue);
      expect(built.secondHop.listensOnSocks, isFalse);
      expect(built.secondHop.vpnMode, VpnMode.selective);
      expect(built.secondHop.endpoint.exclusions, containsAll(['example.org', '*.example.org']));
      expect(built.secondHop.tun.excludedRoutes, ['10.0.0.0/8']);
      expect(built.secondHop.outboundSocks, isNotNull);
      expect(built.secondHop.outboundSocks!.address, built.firstHop.socks.address);
      expect(built.secondHop.outboundSocks!.username, built.firstHop.socks.username);
      expect(built.secondHop.outboundSocks!.password, built.firstHop.socks.password);
      expect(
        built.secondHop.outboundSocks!.firstHopAddresses,
        ['192.0.2.1', '198.51.100.5', '2001:db8::9'],
      );
      expect(hop2Toml, contains('[outbound_socks5]'));
      expect(hop2Toml, contains('[listener.tun]'));

      // Anti-DPI stripped on hop 2 without mutating stored ServerData.
      expect(built.secondHop.endpoint.antiDpi, isFalse);
      expect(built.secondHop.endpoint.antiDpiMode, 0);
      expect(built.secondHop.endpoint.antiDpiDesync, isEmpty);
      expect(hop2Server.serverData.antiDpi, isTrue);
      expect(hop2Server.serverData.antiDpiMode, 3);

      // padOff=true strips all padding on hop 2 without mutating stored ServerData.
      expect(built.secondHop.endpoint.h2PaddingFrames, 0);
      expect(built.secondHop.endpoint.xhttpPadFrames, 0);
      expect(built.secondHop.endpoint.tuning.padMode, PadMode.off);
      expect(built.secondHop.endpoint.tuning.padScheme, isEmpty);
      expect(built.secondHop.endpoint.tuning.xhttpTlsPad, isFalse);
      expect(hop2Server.serverData.h2PaddingFrames, 4);

      // One-time SOCKS credentials are never leaked in toString().
      final dump = '${built.proxy} ${built.firstHop.socks} ${built.secondHop.outboundSocks}';
      expect(dump, isNot(contains(built.proxy.username)));
      expect(dump, isNot(contains(built.proxy.password)));

      // When secondHopPadOff is false, hop 2 keeps its padding settings.
      final withPad = await ds.buildChainConfigurations(
        firstServer: hop1Server,
        secondServer: hop2Server,
        secondHopPadOff: false,
        routingProfile: profile,
        excludedRoutes: const ['10.0.0.0/8'],
        logLevel: VpnConfigurationLogLevel.info,
      );
      expect(withPad.secondHop.endpoint.h2PaddingFrames, 4);
      expect(withPad.secondHop.endpoint.xhttpPadFrames, 5);
      expect(withPad.secondHop.endpoint.tuning.padMode, PadMode.tls);
      expect(withPad.secondHop.endpoint.tuning.xhttpTlsPad, isTrue);
      // One-time credentials differ between launches.
      expect(withPad.proxy.password, isNot(built.proxy.password));
    });

    test('generateProxyCredentials produces random ephemeral port and tokens', () {
      final a = ChainConfigBuilder.generateProxyCredentials(random: Random(1));
      final b = ChainConfigBuilder.generateProxyCredentials(random: Random(2));

      expect(a.port, inInclusiveRange(10000, 64999));
      expect(a.username.length, greaterThanOrEqualTo(16));
      expect(a.password.length, greaterThanOrEqualTo(16));
      expect(a.password, isNot(b.password));
    });
  });
}
