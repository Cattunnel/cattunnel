import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

Configuration _config({required bool xhttp, required String key}) => Configuration(
  vpnMode: VpnMode.general,
  endpoint: Endpoint(
    name: 'S',
    hostName: 'vpn.example.com',
    addresses: const ['203.0.113.5:443'],
    username: 'u',
    password: 'p',
    upStreamProtocol: UpStreamProtocol.http2,
    hasIpv6: true,
    xhttpEnabled: xhttp,
    xhttpServerKey: key,
  ),
  tun: const Tun(),
  socks: const Socks(),
);

void main() {
  const codec = ConfigurationCodec();

  test('an XHTTP server with a key writes xhttp_server_key', () {
    final text = codec.encode(_config(xhttp: true, key: 'public-key'));

    expect(text, contains('xhttp_server_key'));
    expect(codec.decode(text).endpoint.xhttpServerKey, 'public-key');
  });

  test('an XHTTP server without a key writes no xhttp_server_key', () {
    final text = codec.encode(_config(xhttp: true, key: ''));

    expect(text, isNot(contains('xhttp_server_key')));
    expect(codec.decode(text).endpoint.xhttpServerKey, isEmpty);
  });

  test('a non-XHTTP server does not write the key either', () {
    final text = codec.encode(_config(xhttp: false, key: 'public-key'));

    expect(text, isNot(contains('xhttp_server_key')));
  });

  test('XHTTP PAD settings survive TOML decode and re-encode', () {
    const raw = '''
vpn_mode = "general"

[endpoint]
hostname = "vpn.example.com"
addresses = ["203.0.113.5:443"]
username = "u"
password = "p"
upstream_protocol = "http2"
xhttp_enable = true
xhttp_pad_frames = 3
xhttp_pad_min_bytes = 24
xhttp_pad_max_bytes = 96
xhttp_pad_budget = 1024

[listener.socks]
address = "127.0.0.1:1080"
''';
    final decoded = codec.decode(raw);
    final reencoded = codec.encode(decoded);
    expect(reencoded, contains('xhttp_pad_frames = 3'));
    expect(reencoded, contains('xhttp_pad_min_bytes = 24'));
    expect(reencoded, contains('xhttp_pad_max_bytes = 96'));
    expect(reencoded, contains('xhttp_pad_budget = 1024'));
  });

  test('XHTTP PAD defaults omit pad keys and deep-link tags 0x5A..0x5D round-trip', () {
    final defaultText = codec.encode(_config(xhttp: true, key: ''));
    expect(defaultText, isNot(contains('xhttp_pad_frames')));

    const endpoint = Endpoint(
      name: 'NL',
      hostName: 'vpn.example.com',
      addresses: ['203.0.113.5:443'],
      username: 'u',
      password: 'p',
      upStreamProtocol: UpStreamProtocol.http2,
      hasIpv6: true,
      xhttpEnabled: true,
      xhttpPadFrames: 4,
      xhttpPadMinBytes: 32,
      xhttpPadMaxBytes: 160,
      xhttpPadBudget: 2048,
    );
    final payload = const DeepLinkPayloadEncoder().convert(endpoint);
    final decoded = codec.decode(const DeepLinkPayloadDecoder().convert('tt://?$payload'));
    expect(decoded.endpoint.xhttpPadFrames, 4);
    expect(decoded.endpoint.xhttpPadMinBytes, 32);
    expect(decoded.endpoint.xhttpPadMaxBytes, 160);
    expect(decoded.endpoint.xhttpPadBudget, 2048);
  });
}
