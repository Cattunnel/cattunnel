import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/p2p_address.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';
import 'package:vpn_plugin/platform_api.g.dart';
import 'package:vpn_plugin/vpn_plugin.dart';

class _RecordingApi extends IVpnManager {
  String? startedConfig;
  String? chainFirstConfig;
  String? chainSecondConfig;
  List<String>? chainFirstHopAddresses;

  @override
  Future<void> start({required String config}) async {
    startedConfig = config;
  }

  @override
  Future<void> startChain({
    required String firstConfig,
    required String config,
    required List<String> firstHopAddresses,
  }) async {
    chainFirstConfig = firstConfig;
    chainSecondConfig = config;
    chainFirstHopAddresses = firstHopAddresses;
  }
}

Configuration _sampleConfig({
  required String name,
  required String address,
  bool killSwitchEnabled = false,
  VpnMode vpnMode = VpnMode.selective,
  List<String> exclusions = const ['example.local'],
}) => Configuration(
  vpnMode: vpnMode,
  killSwitchEnabled: killSwitchEnabled,
  endpoint: Endpoint(
    name: name,
    hostName: '$name.example.org',
    addresses: [address],
    username: 'u',
    password: 'p',
    hasIpv6: false,
    dnsUpStreams: const ['1.1.1.1'],
    upStreamProtocol: UpStreamProtocol.http2,
    exclusions: exclusions,
  ),
  tun: const Tun(
    includedRoutes: ['0.0.0.0/0'],
    excludedRoutes: ['192.168.0.0/16'],
    mtuSize: 1280,
  ),
  socks: const Socks(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ConnectFailure', () {
    test('parses all 14 engine failure codes', () {
      const expected = <String, ConnectFailure>{
        'connect': ConnectFailure.connect,
        'hello_reset': ConnectFailure.helloReset,
        'hello_no_answer': ConnectFailure.helloNoAnswer,
        'proxy_config': ConnectFailure.proxyConfig,
        'proxy_unreachable': ConnectFailure.proxyUnreachable,
        'proxy_auth': ConnectFailure.proxyAuth,
        'proxy_error': ConnectFailure.proxyError,
        'proxy_server_unreachable': ConnectFailure.proxyServerUnreachable,
        'proxy_server_refused': ConnectFailure.proxyServerRefused,
        'proxy_server_timeout': ConnectFailure.proxyServerTimeout,
        'p2p_offline': ConnectFailure.p2pOffline,
        'p2p_no_service': ConnectFailure.p2pNoService,
        'p2p_no_path': ConnectFailure.p2pNoPath,
        'p2p_no_answer': ConnectFailure.p2pNoAnswer,
      };
      expect(ConnectFailure.values.length, expected.length);
      for (final entry in expected.entries) {
        expect(ConnectFailure.fromValue(entry.key), entry.value);
      }
      expect(ConnectFailure.fromValue('unknown'), isNull);
      expect(ConnectFailure.fromValue(null), isNull);
    });

    test('classifies p2p and proxy failures', () {
      expect(ConnectFailure.p2pOffline.isP2p, isTrue);
      expect(ConnectFailure.p2pNoService.isP2p, isTrue);
      expect(ConnectFailure.p2pNoPath.isP2p, isTrue);
      expect(ConnectFailure.p2pNoAnswer.isP2p, isTrue);
      expect(ConnectFailure.connect.isP2p, isFalse);

      expect(ConnectFailure.proxyServerRefused.isProxy, isTrue);
      expect(ConnectFailure.proxyServerTimeout.isProxy, isTrue);
      expect(ConnectFailure.proxyServerUnreachable.isProxy, isTrue);
      expect(ConnectFailure.p2pOffline.isProxy, isFalse);
    });
  });

  group('P2pAddress', () {
    test('accepts IPv4 and IPv6 host:port and rejects names or bad ports', () {
      expect(P2pAddress.parse('192.0.2.7:41000'), '192.0.2.7:41000');
      expect(P2pAddress.parse('[2001:db8::7]:41000'), '[2001:db8::7]:41000');
      expect(P2pAddress.parse('home.example:41000'), isNull);
      expect(P2pAddress.parse('192.0.2.7'), isNull);
      expect(P2pAddress.parse('192.0.2.7:0'), isNull);
      expect(P2pAddress.parse('192.0.2.7:70000'), isNull);
      expect(P2pAddress.parse(123), isNull);
    });
  });

  group('ChainHopEvent models', () {
    test('parses hop states for hop 1 and hop 2', () {
      expect(
        ChainHopState.fromRaw({'hop': 1, 'state': VpnManagerState.connected.index}),
        const ChainHopState(hop: 1, state: VpnManagerState.connected),
      );
      expect(
        ChainHopState.fromRaw({'hop': 2, 'state': VpnManagerState.connecting.index}),
        const ChainHopState(hop: 2, state: VpnManagerState.connecting),
      );
      expect(ChainHopState.fromRaw({'hop': 0, 'state': 1}), isNull);
      expect(ChainHopState.fromRaw({'hop': 3, 'state': 1}), isNull);
      expect(ChainHopState.fromRaw({'hop': 1, 'state': 99}), isNull);
      expect(ChainHopState.fromRaw({'hop': 1, 'failure': 'connect'}), isNull);
    });

    test('parses hop failures for hop 1 and hop 2', () {
      expect(
        ChainHopFailure.fromRaw({'hop': 1, 'failure': 'p2p_offline'}),
        const ChainHopFailure(hop: 1, failure: ConnectFailure.p2pOffline),
      );
      expect(
        ChainHopFailure.fromRaw({'hop': 2, 'failure': 'proxy_server_timeout'}),
        const ChainHopFailure(hop: 2, failure: ConnectFailure.proxyServerTimeout),
      );
      expect(ChainHopFailure.fromRaw({'hop': 2, 'failure': 'unknown'}), isNull);
      expect(ChainHopFailure.fromRaw({'hop': 2, 'state': 2}), isNull);
    });
  });

  group('ConfigurationEncoder chain helpers', () {
    const encoder = ConfigurationEncoder();

    test('encodeFirstHop strips TUN and forces safe first-hop settings', () {
      final first = encoder.encodeFirstHop(
        _sampleConfig(
          name: 'oslo',
          address: '192.0.2.1:443',
          exclusions: const ['secret.local'],
        ),
      );

      expect(first, contains('killswitch_enabled = true'));
      expect(first, contains('vpn_mode = "general"'));
      expect(first, contains('exclusions = []'));
      expect(first, isNot(contains('[listener]')));
      expect(first, isNot(contains('[listener.tun]')));
      expect(first, isNot(contains('[listener.socks]')));
      expect(first, isNot(contains('[outbound_socks5]')));
      expect(first, isNot(contains('app_proxy_enabled')));
    });

    test('encodeSecondHop keeps TUN and forces kill switch enabled', () {
      final second = encoder.encodeSecondHop(
        _sampleConfig(
          name: 'reykjavik',
          address: '192.0.2.2:443',
        ),
      );

      expect(second, contains('killswitch_enabled = true'));
      expect(second, contains('vpn_mode = "selective"'));
      expect(second, contains('exclusions = ["example.local"]'));
      expect(second, contains('app_proxy_enabled = true'));
      expect(second, contains('[listener.tun]'));
      expect(second, isNot(contains('[outbound_socks5]')));
    });
  });

  group('VpnPluginImpl chain and p2p wiring', () {
    test('startChain encodes both hops and forwards firstHopAddresses', () async {
      final api = _RecordingApi();
      final plugin = VpnPluginImpl(api: api);

      await plugin.startChain(
        firstConfiguration: _sampleConfig(name: 'oslo', address: '192.0.2.1:443'),
        configuration: _sampleConfig(name: 'reykjavik', address: '192.0.2.2:443'),
        firstHopAddresses: const ['192.0.2.1', '192.0.2.9'],
      );

      expect(api.startedConfig, isNull);
      expect(api.chainFirstConfig, isNotNull);
      expect(api.chainFirstConfig, isNot(contains('[listener.tun]')));
      expect(api.chainFirstConfig, contains('killswitch_enabled = true'));
      expect(api.chainSecondConfig, contains('[listener.tun]'));
      expect(api.chainSecondConfig, contains('killswitch_enabled = true'));
      expect(api.chainFirstHopAddresses, const ['192.0.2.1', '192.0.2.9']);
    });

    test('streams decode p2pAddresses, hopStates, and hopFailures', () async {
      const p2pChannelName = 'test_p2p_addresses';
      const hopChannelName = 'test_hops';
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();

      messenger.setMockMethodCallHandler(
        const MethodChannel(p2pChannelName),
        (call) async => null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel(hopChannelName),
        (call) async => null,
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(const MethodChannel(p2pChannelName), null);
        messenger.setMockMethodCallHandler(const MethodChannel(hopChannelName), null);
      });

      final plugin = VpnPluginImpl(
        api: _RecordingApi(),
        p2pAddressChannel: const EventChannel(p2pChannelName),
        hopChannel: const EventChannel(hopChannelName),
      );

      final p2pGot = <String>[];
      final hopStatesGot = <ChainHopState>[];
      final hopFailuresGot = <ChainHopFailure>[];
      final sub1 = plugin.p2pAddresses.listen(p2pGot.add);
      final sub2 = plugin.hopStates.listen(hopStatesGot.add);
      final sub3 = plugin.hopFailures.listen(hopFailuresGot.add);
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
        await sub3.cancel();
      });

      Future<void> emit(String channel, Object? event) async {
        await messenger.handlePlatformMessage(
          channel,
          codec.encodeSuccessEnvelope(event),
          (_) {},
        );
      }

      await emit(p2pChannelName, '192.0.2.7:41000');
      await emit(p2pChannelName, 'not-an-ip:41000');
      await emit(p2pChannelName, '[2001:db8::7]:41000');

      await emit(hopChannelName, {'hop': 1, 'state': VpnManagerState.connected.index});
      await emit(hopChannelName, {'hop': 2, 'failure': 'proxy_server_timeout'});
      await emit(hopChannelName, {'hop': 2, 'state': VpnManagerState.disconnected.index});

      await Future<void>.delayed(Duration.zero);

      expect(p2pGot, const ['192.0.2.7:41000', '[2001:db8::7]:41000']);
      expect(hopStatesGot, const [
        ChainHopState(hop: 1, state: VpnManagerState.connected),
        ChainHopState(hop: 2, state: VpnManagerState.disconnected),
      ]);
      expect(hopFailuresGot, const [
        ChainHopFailure(hop: 2, failure: ConnectFailure.proxyServerTimeout),
      ]);
    });
  });
}
