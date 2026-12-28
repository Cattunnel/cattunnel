import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';
import 'package:vpn_plugin/platform_api.g.dart';

void main() {
  test('ConfigurationEncoder writes top-level app_proxy_enabled = true', () {
    const codec = ConfigurationCodec();
    final toml = codec.encode(
      const Configuration(
        vpnMode: VpnMode.general,
        endpoint: Endpoint(
          name: 'S',
          hostName: 'vpn.example.com',
          addresses: ['192.0.2.10:443'],
          username: 'u',
          password: 'p',
          upStreamProtocol: UpStreamProtocol.http2,
          hasIpv6: false,
        ),
        tun: Tun(),
        socks: Socks(),
      ),
    );
    expect(toml, contains('app_proxy_enabled = true'));
    expect(toml.indexOf('app_proxy_enabled = true'), lessThan(toml.indexOf('[endpoint]')));
  });

  test('Pigeon AppProxyInfo carries host, port, username, password', () {
    final info = AppProxyInfo(
      host: '127.0.0.1',
      port: 43210,
      username: 'cattunnel-app',
      password: 'secret',
    );
    expect(info.host, '127.0.0.1');
    expect(info.port, 43210);
    expect(info.username, 'cattunnel-app');
    expect(info.password, 'secret');
  });
}
