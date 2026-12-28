import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

/// Extracts the allowed keys from a `const Schema kName = { ... };` block in `config_guard.cpp`.
Set<String> _parseGuardSchema(String cppSource, String schemaName) {
  final block = RegExp('const Schema $schemaName = \\{([\\s\\S]*?)\\};').firstMatch(cppSource);
  expect(block, isNotNull, reason: 'Schema $schemaName not found in config_guard.cpp');
  return RegExp(r'\{"([^"]+)",\s*Kind::').allMatches(block!.group(1)!).map((m) => m.group(1)!).toSet();
}

void main() {
  test('every TOML key written by ConfigurationEncoder is whitelisted in Linux config_guard.cpp', () {
    final guardFile = File('plugins/vpn_plugin/linux/helper/config_guard.cpp');
    expect(guardFile.existsSync(), isTrue, reason: 'config_guard.cpp must be present');
    final cpp = guardFile.readAsStringSync();

    final schemas = <String, Set<String>>{
      '': _parseGuardSchema(cpp, 'kTopKeys'),
      'endpoint': _parseGuardSchema(cpp, 'kEndpointKeys'),
      'endpoint.cattail': _parseGuardSchema(cpp, 'kCattailKeys'),
      'endpoint.rotation': _parseGuardSchema(cpp, 'kRotationKeys'),
      'listener': _parseGuardSchema(cpp, 'kListenerKeys'),
      'listener.tun': _parseGuardSchema(cpp, 'kTunKeys'),
      'listener.socks': _parseGuardSchema(cpp, 'kSocksKeys'),
    };

    const sampleKey = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=';
    const configs = <String, Configuration>{
      'full-ninelives-and-rotation': Configuration(
        endpoint: Endpoint(
          name: 'NineLivesFull',
          hostName: 'vpn.example.org',
          addresses: ['203.0.113.10:443'],
          username: 'alice',
          password: 'secret',
          dnsUpStreams: ['1.1.1.1'],
          upStreamProtocol: UpStreamProtocol.http2,
          antiDpi: true,
          antiDpiMode: 3,
          tlsProfile: 'chrome_canary',
          clientRandomAuthKey: '00112233445566778899aabbccddeeff',
          antiDpiDesync: '-r1+s -o1+s -d3+s',
          h2PaddingFrames: 4,
          h2PaddingFramesMin: 3,
          h2PaddingPerStream: false,
          h2PaddingMinBytes: 2,
          h2PaddingMaxBytes: 96,
          h2PaddingStreamBytes: 4096,
          h2PaddingSessionBytes: 8192,
          keepaliveIntervalSecs: 30,
          keepaliveSignal: 'ping',
          sessionLifetimeSecs: 3600,
          xhttpEnabled: true,
          xhttpPath: '/api/v2/',
          xhttpServerKey: sampleKey,
          xhttpPadFrames: 4,
          xhttpPadMinBytes: 24,
          xhttpPadMaxBytes: 160,
          xhttpPadBudget: 8192,
          tuning: TransportTuning(
            padMode: 'tls',
            padScheme: 'v=1;tls=200-800/2;hdr=16-64/8;buf=4096',
            xhttpTlsPad: true,
          ),
          sniPool: ['a.example.org', 'b.example.org'],
          rotationAddresses: ['203.0.113.11:443 a.example.org'],
          rotationEnabled: true,
          rotationMinSecs: 600,
          rotationMaxSecs: 900,
          blockQuic: true,
          customSni: 'cdn.example.org',
          exclusions: ['example.local'],
          hasIpv6: true,
        ),
        tun: Tun(
          includedRoutes: ['0.0.0.0/0'],
          excludedRoutes: ['192.168.0.0/16'],
          mtuSize: 1280,
        ),
        socks: Socks(username: 'u', password: 'p'),
        vpnMode: VpnMode.selective,
      ),
      'full-cattail': Configuration(
        endpoint: Endpoint(
          name: 'CatTailFull',
          hostName: 'ct.example.org',
          addresses: ['203.0.113.20:443'],
          username: 'bob',
          password: 'secret',
          dnsUpStreams: ['9.9.9.9'],
          upStreamProtocol: UpStreamProtocol.http2,
          hasIpv6: false,
          cattailEnabled: true,
          cattailPorts: '20000-40000',
          cattailKey: sampleKey,
          cattailPattern: 'stop=1\n0=400-1400',
          cattailMaxBurstBytes: 8192,
        ),
        tun: Tun(includedRoutes: ['0.0.0.0/0'], mtuSize: 1280),
        socks: Socks(),
        vpnMode: VpnMode.general,
      ),
    };

    const encoder = ConfigurationEncoder();
    final headerRe = RegExp(r'^\[{1,2}([a-zA-Z0-9_.]+)\]{1,2}$');
    final keyRe = RegExp(r'^([a-zA-Z0-9_]+)\s*=');

    for (final entry in configs.entries) {
      final tomlText = encoder.convert(entry.value);
      var currentSection = '';
      var inTripleQuote = false;
      var checkedKeys = 0;

      for (final rawLine in tomlText.split('\n')) {
        final line = rawLine.trim();
        if (inTripleQuote) {
          if (line.contains('"""')) inTripleQuote = false;
          continue;
        }
        if (line.isEmpty || line.startsWith('#')) continue;
        final hm = headerRe.firstMatch(line);
        if (hm != null) {
          currentSection = hm.group(1)!;
          expect(
            schemas.containsKey(currentSection),
            isTrue,
            reason: '${entry.key}: section [$currentSection] not declared in config_guard.cpp',
          );
          continue;
        }
        final km = keyRe.firstMatch(line);
        if (km != null) {
          final key = km.group(1)!;
          expect(
            schemas[currentSection]!.contains(key),
            isTrue,
            reason: '${entry.key}: key "$key" in [$currentSection] missing from config_guard.cpp',
          );
          checkedKeys++;
          // Handle multi-line """ strings that don't close on the same line.
          final quotes = '"""'.allMatches(line).length;
          if (quotes == 1) inTripleQuote = true;
        }
      }
      expect(checkedKeys, greaterThan(15), reason: '${entry.key}: expected full config keys to be verified');
    }
  });
}
