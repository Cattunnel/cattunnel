import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/cattail_settings.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

void main() {
  final validKey = base64Encode(List<int>.generate(32, (i) => (i * 11 + 3) & 0xff));

  test('CattailSettings max_burst_bytes defaults to 16384 and validates 512..16384', () {
    expect(CattailSettings.minMaxBurstBytes, 512);
    expect(CattailSettings.maxMaxBurstBytes, 16384);
    expect(CattailSettings.defaultMaxBurstBytes, 16384);

    expect(CattailSettings.isValidMaxBurstBytes(512), isTrue);
    expect(CattailSettings.isValidMaxBurstBytes(4096), isTrue);
    expect(CattailSettings.isValidMaxBurstBytes(16384), isTrue);
    expect(CattailSettings.isValidMaxBurstBytes(0), isFalse);
    expect(CattailSettings.isValidMaxBurstBytes(511), isFalse);
    expect(CattailSettings.isValidMaxBurstBytes(16385), isFalse);
    expect(CattailSettings.isValidMaxBurstBytes(-1), isFalse);

    expect(CattailSettings.normalizeMaxBurstBytes(null), 16384);
    expect(CattailSettings.normalizeMaxBurstBytes(0), 16384);
    expect(CattailSettings.normalizeMaxBurstBytes(512), 512);
    expect(CattailSettings.normalizeMaxBurstBytes(4096), 4096);
    expect(CattailSettings.normalizeMaxBurstBytes(16384), 16384);
    expect(CattailSettings.normalizeMaxBurstBytes(511), isNull);
    expect(CattailSettings.normalizeMaxBurstBytes(16385), isNull);
  });

  test('Endpoint and ConfigurationCodec default cattailMaxBurstBytes to 16384 and keep manual 512..16384', () {
    const codec = ConfigurationCodec();
    final defEndpoint = Endpoint(
      name: 'CT',
      hostName: 'vpn.example.com',
      addresses: const ['192.0.2.10:8443'],
      username: 'u',
      password: 'p',
      upStreamProtocol: UpStreamProtocol.http2,
      hasIpv6: false,
      cattailEnabled: true,
      cattailPorts: '20000-40000',
      cattailKey: validKey,
    );
    expect(defEndpoint.cattailMaxBurstBytes, 16384);

    final defToml = codec.encode(
      Configuration(
        vpnMode: VpnMode.general,
        endpoint: defEndpoint,
        tun: const Tun(),
        socks: const Socks(),
      ),
    );
    expect(defToml, contains('max_burst_bytes = 16384'));
    expect(codec.decode(defToml).endpoint.cattailMaxBurstBytes, 16384);

    // Absent max_burst_bytes in TOML decodes to default 16384.
    final withoutBurst = defToml.replaceAll('max_burst_bytes = 16384\n', '');
    expect(codec.decode(withoutBurst).endpoint.cattailMaxBurstBytes, 16384);

    // Manual 4096 roundtrips intact.
    final manualEndpoint = Endpoint(
      name: 'CT',
      hostName: 'vpn.example.com',
      addresses: const ['192.0.2.10:8443'],
      username: 'u',
      password: 'p',
      upStreamProtocol: UpStreamProtocol.http2,
      hasIpv6: false,
      cattailEnabled: true,
      cattailPorts: '20000-40000',
      cattailKey: validKey,
      cattailMaxBurstBytes: 4096,
    );
    final manualToml = codec.encode(
      Configuration(
        vpnMode: VpnMode.general,
        endpoint: manualEndpoint,
        tun: const Tun(),
        socks: const Socks(),
      ),
    );
    expect(manualToml, contains('max_burst_bytes = 4096'));
    expect(codec.decode(manualToml).endpoint.cattailMaxBurstBytes, 4096);
  });
}
