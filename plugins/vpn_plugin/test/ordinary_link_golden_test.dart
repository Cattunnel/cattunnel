import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';

/// Links of ordinary servers from the version before the home tags.
const _golden = <String, String>{
  'minimal':
      'AAEBDANPd24BD3Zwbi5leGFtcGxlLm9yZwINMTkyLjAuMi4xOjQ0MwUEdXNlcgYEcGFzcwkBAUBGAQJARwEBQEgBAUBJAkBAQEoC'
      'SABASwJQAEBMAQBATQBATgEAQE8BAEBQAA',
  'http3': 
      'AAEBDAzQodC10YDQstC10YABD3Zwbi5leGFtcGxlLm9yZwIUdnBuLmV4YW1wbGUub3JnOjg0NDMCEVsyMDAxOmRiODo6MV06NDQz'
      'BQR1c2VyBgRwYXNzCQECAw9jZG4uZXhhbXBsZS5vcmcEAQBAQAEBQEYBAkBHAQFASAEBQEkCQEBASgJIAEBLAlAAQEwBAEBNAEBO'
      'AQBATwEAQFAAQEUBAQ0REHRsczovLzE5Mi4wLjIuNTM',
  'everything': 
      'AAEBDANBbGwBD3Zwbi5leGFtcGxlLm9yZwINMTkyLjAuMi4xOjQ0MwUEdXNlcgYEcGFzcwkBAQ8gMDAwMTAyMDMwNDA1MDYwNzA4'
      'MDkwYTBiMGMwZDBlMGYKAQFAQQEEQEIHZmlyZWZveEBEAQhARgECQEcBAUBIAQFASQJAQEBKAkgAQEsCUABATAEAQE0AQE4BAEBP'
      'AQFAUAgvYXBpL3YyL0BaAQRAWwEQQFwCQIBAXQJQAEBSHA1hLmV4YW1wbGUub3JnDWIuZXhhbXBsZS5vcmdAUxwbMTkyLjAuMi4y'
      'OjQ0MyBjLmV4YW1wbGUub3JnQFQCQlhAVQJEsEByAQFAdAEB',
};

final _endpoints = <String, Endpoint>{
  'minimal': const Endpoint(
    name: 'Own',
    hostName: 'vpn.example.org',
    addresses: ['192.0.2.1:443'],
    username: 'user',
    password: 'pass',
    upStreamProtocol: UpStreamProtocol.http2,
    hasIpv6: true,
  ),
  'http3': const Endpoint(
    name: 'Сервер',
    hostName: 'vpn.example.org',
    addresses: ['vpn.example.org:8443', '[2001:db8::1]:443'],
    username: 'user',
    password: 'pass',
    customSni: 'cdn.example.org',
    dnsUpStreams: ['tls://192.0.2.53'],
    upStreamProtocol: UpStreamProtocol.http3,
    hasIpv6: false,
    blockQuic: true,
    ruExit: true,
  ),
  'everything': const Endpoint(
    name: 'All',
    hostName: 'vpn.example.org',
    addresses: ['192.0.2.1:443'],
    username: 'user',
    password: 'pass',
    upStreamProtocol: UpStreamProtocol.http2,
    hasIpv6: true,
    antiDpi: true,
    antiDpiMode: 4,
    tlsProfile: 'firefox',
    clientRandomAuthKey: '000102030405060708090a0b0c0d0e0f',
    h2PaddingFrames: 8,
    xhttpEnabled: true,
    xhttpPath: '/api/v2/',
    xhttpPadFrames: 4,
    sniPool: ['a.example.org', 'b.example.org'],
    rotationAddresses: ['192.0.2.2:443 c.example.org'],
    rotationEnabled: true,
    rotationMinSecs: 600,
    rotationMaxSecs: 1200,
    tuning: TransportTuning(padMode: 'tls', xhttpTlsPad: true),
  ),
};

void main() {
  for (final MapEntry(key: name, value: endpoint) in _endpoints.entries) {
    test('$name: the link is the same, byte for byte', () {
      expect(const DeepLinkPayloadEncoder().convert(endpoint), _golden[name]);
    });
  }
}
