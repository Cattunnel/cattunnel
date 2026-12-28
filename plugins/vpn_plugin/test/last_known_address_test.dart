import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint_address.dart';

void main() {
  const head = '''
loglevel = "info"
vpn_mode = "general"
killswitch_enabled = true

[endpoint]
hostname = "vpn.example.org"
addresses = ["vpn.example.org:443"]
has_ipv6 = true
username = "u"
password = "p"
upstream_protocol = "http2"
''';

  Configuration decode(String text) => const ConfigurationDecoder().convert(text);

  test('the last address goes to the engine and back', () {
    final configuration = decode('${head}last_known_address = "192.0.2.1:443"\n');
    expect(configuration.endpoint.lastKnownAddress, '192.0.2.1:443');
    expect(
      const ConfigurationEncoder().convert(configuration),
      matches(RegExp(r'^last_known_address\s*=\s*"192\.0\.2\.1:443"$', multiLine: true)),
    );
  });

  test('before the first connection the config has no such key', () {
    final configuration = decode(head);
    expect(configuration.endpoint.lastKnownAddress, isEmpty);
    expect(const ConfigurationEncoder().convert(configuration), isNot(contains('last_known_address')));
  });

  test('only an IP with a port is taken from the engine', () {
    expect(EndpointAddress.ipOf('192.0.2.1:443'), '192.0.2.1');
    expect(EndpointAddress.ipOf('[2001:db8::1]:443'), '2001:db8::1');
    for (final raw in <Object?>['vpn.example.org:443', '192.0.2.1', '999.0.2.1:443', '', null, 5]) {
      expect(EndpointAddress.ipOf(raw), isNull, reason: '$raw');
    }
  });
}
