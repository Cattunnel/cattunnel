import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/deep_link_payload_codec.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

Endpoint _baseEndpoint({TransportTuning tuning = const TransportTuning()}) => Endpoint(
  name: 'PadTest',
  hostName: 'tls.example.org',
  addresses: const ['192.0.2.10:443'],
  username: 'alice',
  password: 'secret',
  upStreamProtocol: UpStreamProtocol.http2,
  hasIpv6: true,
  tuning: tuning,
);

Map<int, List<Uint8List>> _parseRawTlv(String payloadB64) {
  final bytes = base64Url.decode(base64Url.normalize(payloadB64));
  final out = <int, List<Uint8List>>{};
  var pos = 0;
  int readVarint() {
    final first = bytes[pos];
    final len = switch (first >> 6) {
      0 => 1,
      1 => 2,
      2 => 4,
      _ => 8,
    };
    var val = first & 0x3F;
    for (var i = 1; i < len; i++) {
      val = (val << 8) | bytes[pos + i];
    }
    pos += len;
    return val;
  }

  while (pos < bytes.length) {
    final tag = readVarint();
    final len = readVarint();
    out.putIfAbsent(tag, () => []).add(Uint8List.fromList(bytes.sublist(pos, pos + len)));
    pos += len;
  }
  return out;
}

void main() {
  const encoder = DeepLinkPayloadEncoder();
  const decoder = DeepLinkPayloadDecoder();
  const cfgDecoder = ConfigurationDecoder();
  const cfgEncoder = ConfigurationEncoder();

  test('defaults omit tags 0x72-0x74 and populate defaults on decode', () {
    final b64 = encoder.convert(_baseEndpoint());
    final tlv = _parseRawTlv(b64);
    expect(tlv.containsKey(0x72), isFalse);
    expect(tlv.containsKey(0x73), isFalse);
    expect(tlv.containsKey(0x74), isFalse);

    final ini = decoder.convert('tt://?$b64');
    final cfg = cfgDecoder.convert(ini);
    expect(cfg.endpoint.tuning.padMode, PadMode.off);
    expect(cfg.endpoint.tuning.padScheme, '');
    expect(cfg.endpoint.tuning.xhttpTlsPad, isFalse);
  });

  test('tags 0x72-0x74 roundtrip through deep link, ConfigurationCodec, and JSON', () {
    const scheme = 'v=1;tls=300-800/2;hdr=16-48/8;ctrl=0-64/4;data=0-128/4;cap=4096;sbuf=2048;buf=6144';
    const tuning = TransportTuning(
      padMode: PadMode.tls,
      padScheme: scheme,
      xhttpTlsPad: true,
    );
    final b64 = encoder.convert(_baseEndpoint(tuning: tuning));
    final tlv = _parseRawTlv(b64);
    expect(tlv[0x72]?.single, [0x01]);
    expect(utf8.decode(tlv[0x73]!.single), scheme);
    expect(tlv[0x74]?.single, [0x01]);

    final ini = decoder.convert('tt://?$b64');
    final decoded = cfgDecoder.convert(ini);
    expect(decoded.endpoint.tuning.padMode, PadMode.tls);
    expect(decoded.endpoint.tuning.padScheme, scheme);
    expect(decoded.endpoint.tuning.xhttpTlsPad, isTrue);

    final toml = cfgEncoder.convert(
      Configuration(
        vpnMode: VpnMode.general,
        endpoint: decoded.endpoint,
        tun: const Tun(),
        socks: const Socks(),
      ),
    );
    expect(toml, contains('pad_mode = "tls"'));
    expect(toml, contains('pad_scheme = "$scheme"'));
    expect(toml, contains('xhttp_tls_pad = true'));

    final json = tuning.encodeJson();
    expect(TransportTuning.decodeJson(json), tuning);
  });

  test('padMode h2 encodes 0x02 and invalid scheme is dropped', () {
    const tuning = TransportTuning(
      padMode: PadMode.h2,
      padScheme: 'invalid with spaces!',
    );
    final b64 = encoder.convert(_baseEndpoint(tuning: tuning));
    final tlv = _parseRawTlv(b64);
    expect(tlv[0x72]?.single, [0x02]);
    expect(tlv.containsKey(0x73), isFalse);
    expect(tlv.containsKey(0x74), isFalse);

    final decoded = cfgDecoder.convert(decoder.convert('tt://?$b64'));
    expect(decoded.endpoint.tuning.padMode, PadMode.h2);
    expect(decoded.endpoint.tuning.padScheme, '');
    expect(decoded.endpoint.tuning.xhttpTlsPad, isFalse);
  });
}
