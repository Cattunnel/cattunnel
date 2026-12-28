import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/configuration.dart';

void main() {
  test('decoding config without post_quantum_group_enabled defaults to true', () {
    const raw = '''
vpn_mode = "general"

[endpoint]
hostname = "vpn.example.com"
addresses = ["203.0.113.5:443"]
username = "alice"
password = "secret"
upstream_protocol = "http2"

[listener.socks]
address = "127.0.0.1:1080"
''';
    final Configuration decoded = const ConfigurationDecoder().convert(raw);
    expect(decoded.postQuantumGroupEnabled, isTrue);
  });

  test('decoding explicit post_quantum_group_enabled = false preserves false', () {
    const raw = '''
vpn_mode = "general"
post_quantum_group_enabled = false

[endpoint]
hostname = "vpn.example.com"
addresses = ["203.0.113.5:443"]
username = "alice"
password = "secret"
upstream_protocol = "http2"

[listener.socks]
address = "127.0.0.1:1080"
''';
    final Configuration decoded = const ConfigurationDecoder().convert(raw);
    expect(decoded.postQuantumGroupEnabled, isFalse);
  });
}
