import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/deep_link_manager.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';

const _home = Endpoint(
  name: 'Home',
  hostName: 'home.example.org',
  username: 'user',
  password: 'pass',
  upStreamProtocol: UpStreamProtocol.http3,
  hasIpv6: true,
  p2p: P2pSettings(
    key: 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=',
    mask: false,
    rendezvous: ['192.0.2.10:3478', '198.51.100.20:3478'],
    knownAddresses: ['203.0.113.7:51820'],
  ),
);

/// The same file as ~/agent_reviews/home-link-vectors.json: the engine checks
/// its codec with it.
final _vectors =
    jsonDecode(File('test/fixtures/home_link_vectors.json').readAsStringSync()) as Map<String, Object?>;

void main() {
  final links = DeepLinkManagerImpl();
  Iterable<Map<String, Object?>> vectors(String kind) => (_vectors[kind]! as List).cast<Map<String, Object?>>();

  test('a home goes into a link and back, without an address too', () async {
    final link = links.buildLink(endpoint: _home);
    final back = (await links.getConfigurationByBase64(base64: link)).endpoint;

    expect(back.p2p, _home.p2p);
    expect(back.addresses, isEmpty);
    expect(back.hostName, _home.hostName);
    expect(back.upStreamProtocol, UpStreamProtocol.http3);
  });

  test('the version of a home link is 0x3250 in two bytes, which older decoders refuse', () {
    final payload = base64Url.decode(base64Url.normalize(const DeepLinkPayloadEncoder().convert(_home)));

    expect(payload.sublist(0, 4), [0x00, 0x02, 0x72, 0x50]);
    expect(homePayloadVersion, greaterThan(2));
  });

  for (final vector in vectors('valid')) {
    final expected = vector['expected']! as Map<String, Object?>;
    final p2p = expected['p2p']! as Map<String, Object?>;
    if (p2p['separate_service_keys'] == false) {
      test('vector ${vector['name']} (0x7A = 0) is rejected by the app with a clear error', () {
        expect(
          () => const DeepLinkPayloadDecoder().convert(vector['link']! as String),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(contains('0x7A'), contains('list')),
            ),
          ),
        );
      });
      continue;
    }
    test('vector ${vector['name']}', () async {
      final endpoint = (await links.getConfigurationByBase64(base64: vector['link']! as String)).endpoint;

      expect(endpoint.name, expected['name']);
      expect(endpoint.hostName, expected['hostname']);
      expect(endpoint.addresses, expected['addresses']);
      expect(endpoint.upStreamProtocol.value, expected['upstream_protocol']);
      expect(endpoint.p2p!.key, p2p['key']);
      expect(endpoint.p2p!.mask, p2p['mask']);
      expect(endpoint.p2p!.serviceKeys, p2p['separate_service_keys']);
      expect(endpoint.p2p!.rendezvous, p2p['rendezvous']);
      expect(endpoint.p2p!.knownAddresses, p2p['known_addresses']);

      final again = (await links.getConfigurationByBase64(base64: links.buildLink(endpoint: endpoint))).endpoint;
      expect(again, endpoint);
    });
  }

  for (final vector in vectors('invalid')) {
    test('vector ${vector['name']} is refused: ${vector['reason']}', () {
      expect(() => const DeepLinkPayloadDecoder().convert(vector['link']! as String), throwsFormatException);
    });
  }

  test('nothing private in the text form', () {
    expect('$_home', isNot(anyOf(contains(_home.p2p!.key), contains('203.0.113.7'))));
  });
}
