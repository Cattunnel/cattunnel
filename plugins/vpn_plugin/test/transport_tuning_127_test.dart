import 'dart:convert';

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

void main() {
  Endpoint baseEndpoint({
    bool xhttpEnabled = false,
    TransportTuning tuning = const TransportTuning(),
  }) => Endpoint(
    name: 'Server',
    hostName: 'vpn.example.org',
    addresses: const ['198.51.100.7:443'],
    username: 'alice',
    password: 'pw',
    upStreamProtocol: UpStreamProtocol.http2,
    hasIpv6: true,
    xhttpEnabled: xhttpEnabled,
    xhttpPath: xhttpEnabled ? '/api/v2/' : '',
    tuning: tuning,
  );

  test('default tuning emits byte-for-byte identical tt:// link with no 0x5E..0x71 tags', () {
    final link = 'tt://?${const DeepLinkPayloadEncoder().convert(baseEndpoint())}';
    expect(
      link,
      'tt://?AAEBDAZTZXJ2ZXIBD3Zwbi5leGFtcGxlLm9yZwIQMTk4LjUxLjEwMC43OjQ0MwUFYWxpY2UGAnB3CQEBQEYBAkBHAQFASAEBQEkCQEBASgJIAEBLAlAAQEwBAEBNAEBOAQBATwEAQFAA',
    );
    final ini = const DeepLinkPayloadDecoder().convert(link);
    expect(ini, isNot(contains('connect_upload_frame')));
    expect(ini, isNot(contains('xhttp_upload_frame')));
    expect(ini, isNot(contains('connect_xmux_')));
    expect(ini, isNot(contains('xhttp_xmux_')));
    final decoded = const ConfigurationCodec().decode(ini);
    expect(decoded.endpoint.tuning, const TransportTuning());
  });

  test('tags 0x5E..0x71 round-trip through tt:// link and engine TOML', () {
    const custom = TransportTuning(
      connectUploadFrame: 4096,
      xhttpUploadFrame: 8192,
      connectXmux: XmuxSettings(
        connsMin: 1,
        connsMax: 6,
        streamsMin: 16,
        streamsMax: 64,
        handshakePauseMinMs: 1000,
        handshakePauseMaxMs: 4000,
        handshakesPerMin: 5,
        tlsLifetimeMinSecs: 600,
        tlsLifetimeMaxSecs: 1200,
      ),
      xhttpXmux: XmuxSettings(
        connsMin: 3,
        connsMax: 5,
        streamsMin: 12,
        streamsMax: 36,
        handshakePauseMinMs: 1500,
        handshakePauseMaxMs: 3500,
        handshakesPerMin: 4,
        tlsLifetimeMinSecs: 900,
        tlsLifetimeMaxSecs: 1800,
      ),
    );
    final link = 'tt://?${const DeepLinkPayloadEncoder().convert(baseEndpoint(xhttpEnabled: true, tuning: custom))}';
    final ini = const DeepLinkPayloadDecoder().convert(link);
    final cfg = const ConfigurationCodec().decode(ini);
    expect(cfg.endpoint.tuning, custom);

    final toml = const ConfigurationEncoder().convert(
      Configuration(
        vpnMode: VpnMode.general,
        endpoint: cfg.endpoint,
        tun: const Tun(),
        socks: const Socks(),
      ),
    );
    expect(toml, contains('connect_upload_frame = 4096'));
    expect(toml, contains('xhttp_upload_frame = 8192'));
    expect(toml, contains('connect_xmux_conns_max = 6'));
    expect(toml, contains('xhttp_xmux_lifetime_max_secs = 1800'));

    // JSON persistence round-trip
    final encoded = custom.encodeJson();
    expect(encoded, isNotEmpty);
    expect(TransportTuning.decodeJson(encoded), custom);
    expect(const TransportTuning().encodeJson(), isEmpty);
  });

  test('ceiling clamping restricts manual upload frame and XMUX values to key bounds', () {
    const keyCeiling = TransportTuning(
      connectUploadFrame: 4096,
      xhttpUploadFrame: 8192,
      connectXmux: XmuxSettings(
        connsMin: 2,
        connsMax: 3,
        streamsMin: 12,
        streamsMax: 24,
        handshakePauseMinMs: 3000,
        handshakePauseMaxMs: 6000,
        handshakesPerMin: 2,
        tlsLifetimeMinSecs: 0,
        tlsLifetimeMaxSecs: 0,
      ),
      xhttpXmux: XmuxSettings(
        connsMin: 2,
        connsMax: 3,
        streamsMin: 10,
        streamsMax: 20,
        handshakePauseMinMs: 2500,
        handshakePauseMaxMs: 5000,
        handshakesPerMin: 2,
        tlsLifetimeMinSecs: 1800,
        tlsLifetimeMaxSecs: 2400,
      ),
    );
    const manualAggressive = TransportTuning(
      xhttpUploadFrame: 12000,
      connectXmux: XmuxSettings(
        connsMin: 5,
        connsMax: 10,
        streamsMin: 40,
        streamsMax: 100,
        handshakePauseMinMs: 200,
        handshakePauseMaxMs: 500,
        handshakesPerMin: 15,
        tlsLifetimeMinSecs: 0,
        tlsLifetimeMaxSecs: 0,
      ),
      xhttpXmux: XmuxSettings(
        connsMin: 1,
        connsMax: 8,
        streamsMin: 5,
        streamsMax: 60,
        handshakePauseMinMs: 500,
        handshakePauseMaxMs: 1000,
        handshakesPerMin: 20,
        tlsLifetimeMinSecs: 300,
        tlsLifetimeMaxSecs: 5000,
      ),
    );
    final eff = manualAggressive.clampToCeiling(keyCeiling);
    expect(eff.connectUploadFrame, 4096);
    expect(eff.xhttpUploadFrame, 8192);
    expect(eff.connectXmux.connsMax, 3);
    expect(eff.connectXmux.connsMin, lessThanOrEqualTo(eff.connectXmux.connsMax));
    expect(eff.connectXmux.streamsMax, 24);
    expect(eff.connectXmux.handshakePauseMinMs, 3000);
    expect(eff.connectXmux.handshakesPerMin, 2);
    expect(eff.xhttpXmux.connsMin, 1);
    expect(eff.xhttpXmux.connsMax, 3);
    expect(eff.xhttpXmux.streamsMin, 5);
    expect(eff.xhttpXmux.streamsMax, 20);
    expect(eff.xhttpXmux.handshakePauseMinMs, 2500);
    expect(eff.xhttpXmux.handshakesPerMin, 2);
    expect(eff.xhttpXmux.tlsLifetimeMinSecs, 1800);
    expect(eff.xhttpXmux.tlsLifetimeMaxSecs, 2400);
  });

  test('unknown tags beyond 0x71 are still skipped gracefully', () {
    final raw = base64Url.decode(base64Url.normalize(const DeepLinkPayloadEncoder().convert(baseEndpoint())));
    final extra = <int>[...raw, 0x40, 0x7F, 0x02, 0xAA, 0xBB];
    final link = 'tt://?${base64Url.encode(extra).replaceAll('=', '')}';
    final cfg = const ConfigurationCodec().decode(const DeepLinkPayloadDecoder().convert(link));
    expect(cfg.endpoint.hostName, 'vpn.example.org');
  });

  test('N7: one bad transport JSON field is dropped and logged, the rest survive', () {
    final raw = jsonEncode({
      'connect_upload_frame': 4096,
      'xhttp_upload_frame': 'not-a-number',
      'connect_xmux': {'conns_min': 3, 'hpm': 'not-a-number'},
      'xhttp_xmux': {'conns_max': 6},
    });
    final warnings = <String>[];
    final previous = TransportLog.writer;
    TransportLog.writer = warnings.add;
    addTearDown(() => TransportLog.writer = previous);

    final tuning = TransportTuning.decodeJson(raw);
    expect(tuning.connectUploadFrame, 4096);
    expect(tuning.xhttpUploadFrame, UploadFrameBounds.defaultBytes);
    expect(tuning.connectXmux.connsMin, 3);
    expect(tuning.connectXmux.handshakesPerMin, XmuxSettings.connectDefault.handshakesPerMin);
    expect(tuning.xhttpXmux.connsMax, 6);
    expect(warnings, hasLength(2));
    expect(warnings.first, contains('xhttp_upload_frame'));
    expect(warnings.last, contains('connect_xmux.hpm'));
  });
}
