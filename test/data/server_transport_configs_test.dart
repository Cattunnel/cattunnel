import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_transport_configs.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';

void main() {
  test('ServerData exposes grouped transport config value objects matching flat fields', () {
    const server = ServerData(
      name: 'Node',
      ipAddress: '198.51.100.2:443',
      domain: 'node.example.test',
      username: 'u',
      password: 'p',
      vpnProtocol: VpnProtocol.http2,
      dnsServers: ['1.1.1.1'],
      routingProfileId: '1',
      ipv6: false,
      h2PaddingFrames: 4,
      h2PaddingFramesMin: 2,
      h2PaddingPerStream: true,
      h2PaddingMinBytes: 16,
      h2PaddingMaxBytes: 128,
      h2PaddingStreamBytes: 1024,
      h2PaddingSessionBytes: 4096,
      keepaliveIntervalSecs: 60,
      keepaliveSignal: 'ping',
      sessionLifetimeSecs: 3600,
      xhttpEnabled: true,
      xhttpPath: '/api/v2/',
      xhttpServerKey: 'server-pub-key',
      xhttpEncryptionEnabled: true,
      xhttpPadFrames: 3,
      xhttpPadMinBytes: 24,
      xhttpPadMaxBytes: 96,
      xhttpPadBudget: 2048,
      rotationAddresses: ['198.51.100.3:443 sni.example'],
      rotationEnabled: true,
      rotationMinSecs: 300,
      rotationMaxSecs: 900,
      cattailEnabled: true,
      cattailPorts: '443-445',
      cattailKey: 'key',
      cattailPattern: 'pattern',
    );

    expect(
      server.h2PaddingConfig,
      const H2PaddingConfig(
        frames: 4,
        framesMin: 2,
        perStream: true,
        minBytes: 16,
        maxBytes: 128,
        streamBytes: 1024,
        sessionBytes: 4096,
      ),
    );
    expect(server.h2PaddingConfig.enabled, isTrue);

    expect(
      server.keepaliveConfig,
      const KeepaliveConfig(intervalSecs: 60, signal: 'ping', sessionLifetimeSecs: 3600),
    );
    expect(server.keepaliveConfig.enabled, isTrue);

    expect(
      server.nineLivesConfig,
      const NineLivesConfig(
        enabled: true,
        path: '/api/v2/',
        serverKey: 'server-pub-key',
        encryptionEnabled: true,
        padFrames: 3,
        padMinBytes: 24,
        padMaxBytes: 96,
        padBudget: 2048,
      ),
    );
    expect(server.nineLivesConfig.effectiveServerKey, 'server-pub-key');
    expect(server.engineXhttpServerKey, 'server-pub-key');

    expect(
      server.rotationConfig,
      const RotationConfig(
        addresses: ['198.51.100.3:443 sni.example'],
        enabled: true,
        minSecs: 300,
        maxSecs: 900,
      ),
    );

    expect(
      server.catTailConfig,
      const CatTailConfig(enabled: true, ports: '443-445', key: 'key', pattern: 'pattern'),
    );
  });
}
