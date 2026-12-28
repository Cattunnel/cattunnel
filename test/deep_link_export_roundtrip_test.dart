import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/data/datasources/local_sources/server_config_import.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:vpn_plugin/deep_link_manager.dart';

void main() {
  test('endpointFromServerData deep-link export preserves NineLives and expert settings', () async {
    final manager = DeepLinkManagerImpl();
    final serverKey = base64Encode(List<int>.generate(32, (i) => i + 10));

    final original = ServerData.empty(
      name: 'NL-Export',
      ipAddress: '203.0.113.7:443',
      domain: 'nl.example.org',
      username: 'alice',
      password: 'secret',
      xhttpEnabled: true,
      xhttpPath: '/api/v2/',
      xhttpServerKey: serverKey,
      h2PaddingFrames: 6,
      h2PaddingFramesMin: 3,
      h2PaddingPerStream: false,
      h2PaddingMinBytes: 8,
      h2PaddingMaxBytes: 96,
      h2PaddingStreamBytes: 1024,
      h2PaddingSessionBytes: 8192,
      keepaliveIntervalSecs: 45,
      keepaliveSignal: 'ping',
      sessionLifetimeSecs: 1800,
    );

    final link = manager.buildLink(endpoint: endpointFromServerData(original));
    final decoded = await manager.getConfigurationByBase64(base64: link);
    final roundTripped = serverDataFromEndpoint(decoded.endpoint, routingProfileId: 'default');

    expect(roundTripped.xhttpEnabled, isTrue);
    expect(roundTripped.xhttpPath, '/api/v2/');
    expect(roundTripped.xhttpServerKey, serverKey);
    expect(roundTripped.h2PaddingFrames, 6);
    expect(roundTripped.h2PaddingFramesMin, 3);
    expect(roundTripped.h2PaddingPerStream, isFalse);
    expect(roundTripped.h2PaddingMinBytes, 8);
    expect(roundTripped.h2PaddingMaxBytes, 96);
    expect(roundTripped.h2PaddingStreamBytes, 1024);
    expect(roundTripped.h2PaddingSessionBytes, 8192);
    expect(roundTripped.keepaliveIntervalSecs, 45);
    expect(roundTripped.keepaliveSignal, 'ping');
    expect(roundTripped.sessionLifetimeSecs, 1800);
  });
}
