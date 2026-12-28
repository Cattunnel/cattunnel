import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/outbound_socks.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

Endpoint _endpoint({P2pSettings? p2p}) => Endpoint(
  name: 'Server',
  hostName: 'vpn.example.org',
  addresses: p2p == null ? const ['192.0.2.1:443'] : const [],
  username: 'user',
  password: 'pass',
  upStreamProtocol: UpStreamProtocol.http2,
  hasIpv6: true,
  p2p: p2p,
);

Configuration _configuration({P2pSettings? p2p, bool listensOnSocks = false, OutboundSocks? proxy}) => Configuration(
  vpnMode: VpnMode.general,
  endpoint: _endpoint(p2p: p2p),
  tun: const Tun(),
  socks: const Socks(address: '127.0.0.1:23456', username: 'u1', password: 'p1'),
  listensOnSocks: listensOnSocks,
  outboundSocks: proxy,
);

const _codec = ConfigurationCodec();
const _key = 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=';

void main() {
  test('an ordinary config has no word about homes and proxies', () {
    final text = _codec.encode(_configuration());

    expect(text, isNot(anyOf(contains('p2p'), contains('rendezvous'), contains('outbound_socks5'))));
    expect(text, isNot(contains('listener.socks')));
    expect(text, contains('[listener.tun]'));
  });

  test('[endpoint.p2p]: the services are a list even when there is one or none', () {
    const known = P2pSettings(key: _key, knownAddresses: ['203.0.113.7:51820']);
    const one = P2pSettings(key: _key, mask: false, rendezvous: ['192.0.2.10:3478']);

    final knownText = _codec.encode(_configuration(p2p: known));
    expect(knownText, contains('[endpoint.p2p]\nenabled = true\nkey = "$_key"\nmask = true\nrendezvous = []'));
    expect(knownText, contains('known_addresses = ["203.0.113.7:51820"]'));

    final oneText = _codec.encode(_configuration(p2p: one));
    expect(oneText, contains('mask = false\nrendezvous = ["192.0.2.10:3478"]'));
    expect(oneText, isNot(contains('known_addresses')));
  });

  test('a single string of services survives: it means another key', () {
    const p2p = P2pSettings(key: _key, rendezvous: ['192.0.2.10:3478'], serviceKeys: false);
    final text = _codec.encode(_configuration(p2p: p2p));

    expect(text, contains('rendezvous = "192.0.2.10:3478"'));
    expect(_codec.decode(text).endpoint.p2p, p2p);
  });

  test('the first server of a chain listens on SOCKS and opens no TUN', () {
    final configuration = _configuration(listensOnSocks: true);
    final text = _codec.encode(configuration);

    expect(text, contains('[listener.socks]\naddress = "127.0.0.1:23456"\nusername = "u1"\npassword = "p1"'));
    expect(text, isNot(contains('listener.tun')));
    expect(text, contains('app_proxy_enabled = false'));
    expect(_codec.decode(text).listensOnSocks, isTrue);
  });

  test('the second one goes through it and keeps the TUN', () {
    const proxy = OutboundSocks(
      address: '127.0.0.1:23456',
      username: 'u1',
      password: 'p1',
      firstHopAddresses: ['192.0.2.1', '2001:db8::1'],
    );
    final text = _codec.encode(_configuration(proxy: proxy));

    expect(text, contains('[outbound_socks5]\naddress = "127.0.0.1:23456"\nusername = "u1"\npassword = "p1"'));
    expect(text, contains('first_hop_addresses = ["192.0.2.1", "2001:db8::1"]'));
    expect(text, contains('[listener.tun]'));
    expect(_codec.decode(text).outboundSocks, proxy);
  });

  test('passwords of the local proxy stay out of the text form', () {
    const proxy = OutboundSocks(address: '127.0.0.1:1', username: 'u1', password: 'secret1', firstHopAddresses: []);

    expect('${_configuration(proxy: proxy).socks}$proxy', isNot(anyOf(contains('p1'), contains('secret1'))));
  });
}
