import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/data/repository/subscription_repository.dart';
import 'package:trusttunnel/feature/vpn/domain/connect_failures.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/network_check.dart';
import 'package:vpn_plugin/models/connect_failure.dart';

class _Servers implements ServerRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Subscriptions implements SubscriptionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Server _key(String id, String address, {String? pem, String? sni, String subscriptionId = '12'}) => Server(
  id: id,
  serverData: ServerData.empty(
    name: id,
    ipAddress: address,
    domain: 'vpn.example.org',
    customSni: sni,
    username: 'u',
    password: 'p',
    certificate: pem == null ? null : Certificate(name: 'c', data: pem),
    subscriptionId: subscriptionId,
  ),
);

/// A server of ours (or not) on localhost that remembers what it was told.
class _TlsServer {
  final SecureServerSocket _socket;
  final received = <int>[];
  int handshakes = 0;

  _TlsServer._(this._socket);

  int get port => _socket.port;

  static Future<_TlsServer> start(SecurityContext context, {required List<String> alpn, List<int> answer = const []}) async {
    // Dart answers with a protocol only when the context itself has the list.
    context.setAlpnProtocols(alpn, true);
    final server = _TlsServer._(await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, context));
    server._socket.listen((socket) {
      server.handshakes++;
      socket.listen((data) {
        server.received.addAll(data);
        socket.add(answer);
      }, onError: (_) {});
    }, onError: (_) {});
    addTearDown(server._socket.close);

    return server;
  }
}

/// SETTINGS, then HEADERS with ":status: 407" the way the h2 crate packs it.
const _h2Rejected = [
  ...[0, 0, 0, 4, 0, 0, 0, 0, 0],
  ...[0, 0, 5, 1, 4, 0, 0, 0, 1, 0x48, 0x83, 0x68, 0x0e, 0xff],
];

const _h2Accepted = [
  ...[0, 0, 0, 4, 0, 0, 0, 0, 0],
  ...[0, 0, 1, 1, 4, 0, 0, 0, 1, 0x88],
];

void main() {
  late Directory dir;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('doctor_findings');
    for (final (file, name) in [('own', 'vpn.example.org'), ('foreign', 'vpn.example.org'), ('front', 'cdn.example.net')]) {
      final result = Process.runSync('openssl', [
        ...['req', '-x509', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:prime256v1', '-nodes', '-days', '30'],
        ...['-keyout', '${dir.path}/$file.key', '-out', '${dir.path}/$file.pem'],
        ...['-subj', '/CN=$name', '-addext', 'subjectAltName=DNS:$name'],
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  String pem(String file) => File('${dir.path}/$file.pem').readAsStringSync();
  SecurityContext identity(String file) => SecurityContext()
    ..useCertificateChain('${dir.path}/$file.pem')
    ..usePrivateKey('${dir.path}/$file.key');

  Future<ConnectionDiagnosis> diagnose(Server server, {Map<String, String> last = const {}, List<Server>? others}) =>
      ConnectionDiagnostics(
        subscriptionRepository: _Subscriptions(),
        serverRepository: _Servers(),
        lastAddress: (server) async => last[server.id],
      ).run(server, otherServers: others ?? const [], onStep: (_, _) {});

  NetworkCheck check({
    List<String>? tcp,
    List<String>? tls,
    List<String> dns = const [],
    String? last,
    Map<String, bool?> certificates = const {},
    Map<String, String>? saved,
  }) => NetworkCheck(
    lookup: (_) async => dns.map(InternetAddress.new).toList(),
    tcpProbe: (host, port) async {
      tcp?.add('$host:$port');

      return true;
    },
    diagnose: (server, {required ip}) async {
      tls?.add('${server.id}@$ip');

      return ConnectionDiagnosis(verdict: DiagnosisVerdict.inconclusive, ownCertificate: certificates[ip]);
    },
    pause: (_) async {},
    lastAddress: (_) async => last,
    saveAddress: (server, ip) async => saved?[server.id] = ip,
  );

  Future<List<NetworkCheckResult>> run(NetworkCheck check, List<Server> keys) async {
    final results = <NetworkCheckResult>[];
    await check.run(keys, onResult: results.add);

    return results;
  }

  group('one handshake for an IP', () {
    test('two keys of one server: one diagnosis, both ports, the second refers to the first', () async {
      final (tcp, tls) = (<String>[], <String>[]);
      final results = await run(check(tcp: tcp, tls: tls), [
        _key('connect', '203.0.113.5:8444'),
        _key('nine', '203.0.113.5:8445'),
      ]);

      expect(tls, ['connect@203.0.113.5']);
      expect(tcp, ['203.0.113.5:8444', '203.0.113.5:8445']);
      expect(results.last.sharedWith?.id, 'connect');
      expect(results.last.tcp, {8444: true, 8445: true});
      expect(results.first.sharedWith, isNull);
    });

    test('a key with the name and a key with its IP are one address', () async {
      final tls = <String>[];
      await run(check(tls: tls, dns: ['203.0.113.5']), [
        _key('name', 'vpn.example.org:8444'),
        _key('ip', '203.0.113.5:8445'),
      ]);

      expect(tls, ['name@203.0.113.5']);
    });

    test('a cut handshake is not repeated', () async {
      var hellos = 0;
      final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      listener.listen(
        (socket) => socket.listen((data) {
          if (data.first == 0x16) hellos++;
          socket.destroy();
        }, onError: (_) {}),
      );
      addTearDown(listener.close);

      final result = await diagnose(_key('cut', '127.0.0.1:${listener.port}'));

      expect(result.verdict, DiagnosisVerdict.tlsBlocked);
      expect(hellos, 1);
    });

    test('a server that chose h2 answers about the key on the same connection', () async {
      for (final (answer, verdict) in [
        (_h2Rejected, DiagnosisVerdict.keysRejected),
        (_h2Accepted, DiagnosisVerdict.trafficBlocked),
      ]) {
        final server = await _TlsServer.start(identity('own'), alpn: const ['h2'], answer: answer);
        final result = await diagnose(_key('h2-${verdict.name}', '127.0.0.1:${server.port}', pem: pem('own')));

        expect(result.verdict, verdict);
        expect(result.ownCertificate, isTrue);
        expect(server.handshakes, 1);
        expect(latin1.decode(server.received), contains('Basic dTpw'));
      }
    });
  });

  group('a freeze belongs to the IP', () {
    test('the other key of the frozen IP is not touched', () async {
      ConnectFailures.record('f1', ConnectFailure.helloNoAnswer, address: '203.0.113.6:8444');
      addTearDown(() => ConnectFailures.clear('f1', address: '203.0.113.6'));
      final (tcp, tls) = (<String>[], <String>[]);
      final results = await run(check(tcp: tcp, tls: tls), [_key('f2', '203.0.113.6:8445')]);

      expect(results.single.frozen, isTrue);
      expect([...tcp, ...tls], isEmpty);
    });

    test('Marsik offers no server on the frozen IP, by name either', () async {
      ConnectFailures.record('m1', ConnectFailure.helloNoAnswer, address: '127.0.0.1:1');
      addTearDown(() => ConnectFailures.clear('m1', address: '127.0.0.1:1'));
      final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var connects = 0;
      listener.listen((_) => connects++);
      addTearDown(listener.close);

      final result = await diagnose(
        _key('m1', '127.0.0.1:1'),
        others: [_key('m2', '127.0.0.1:${listener.port}'), _key('m3', 'localhost:${listener.port}')],
        last: {'m3': '127.0.0.1'},
      );

      expect(result.verdict, DiagnosisVerdict.addressFrozen);
      expect(result.alternative, isNull);
      expect(connects, 0);
    });

    test('a connection through any key ends the freeze', () {
      ConnectFailures.record('c1', ConnectFailure.helloNoAnswer, address: '203.0.113.8:8444');
      ConnectFailures.clear('c2', address: '203.0.113.8:8445');

      expect(ConnectFailures.isFrozen('203.0.113.8'), isFalse);
    });
  });

  test('only the ports of our own keys', () async {
    final tcp = <String>[];
    await run(check(tcp: tcp), [_key('p', '203.0.113.7:8444')]);

    expect(tcp, ['203.0.113.7:8444']);
  });

  group('DNS for a key with a name', () {
    final key = _key('dns', 'vpn.example.org:8444');

    test('the address that worked last time', () async {
      final results = await run(check(dns: ['203.0.113.1', '203.0.113.2'], last: '203.0.113.2'), [key]);

      expect(results.single.dns, DnsCheck.match);
    });

    test('nonsense instead of an address: the last one is asked', () async {
      for (final answer in ['0.0.0.0', '127.0.0.1', '192.168.1.1', '10.10.34.34', '::', '::1']) {
        final tls = <String>[];
        final results = await run(check(tls: tls, dns: [answer], last: '203.0.113.2'), [key]);

        expect(results.single.dns, DnsCheck.lies, reason: answer);
        expect(tls, ['dns@203.0.113.2']);
      }
    });

    test('no answer and no saved address: nothing is asked', () async {
      final (tcp, tls) = (<String>[], <String>[]);
      final results = await run(check(tcp: tcp, tls: tls), [key]);

      expect(results.single.dns, DnsCheck.silent);
      expect([...tcp, ...tls], isEmpty);
    });

    test('another address with our certificate: the server moved, the address is saved', () async {
      final saved = <String, String>{};
      final results = await run(
        check(dns: ['203.0.113.3'], last: '203.0.113.2', certificates: {'203.0.113.3': true}, saved: saved),
        [key],
      );

      expect(results.single.dns, DnsCheck.moved);
      expect(saved, {'dns': '203.0.113.3'});
    });

    test('a foreign certificate there and ours at the last address: DNS lies, one handshake each', () async {
      final (tls, saved) = (<String>[], <String, String>{});
      final results = await run(
        check(
          tls: tls,
          dns: ['203.0.113.3'],
          last: '203.0.113.2',
          certificates: {'203.0.113.3': false, '203.0.113.2': true},
          saved: saved,
        ),
        [key, _key('same', '203.0.113.2:8445')],
      );

      expect(results.first.dns, DnsCheck.lies);
      expect(tls, ['dns@203.0.113.3', 'dns@203.0.113.2']);
      expect(saved, isEmpty);
    });

    test('a made-up address of a proxy router is not saved', () async {
      final saved = <String, String>{};
      await run(check(dns: ['198.18.0.7'], certificates: {'198.18.0.7': true}, saved: saved), [key]);

      expect(saved, isEmpty);
    });
  });

  group('a foreign certificate', () {
    test('is its own verdict, and the login stays here', () async {
      final server = await _TlsServer.start(identity('foreign'), alpn: const ['h2', 'http/1.1']);
      final result = await diagnose(_key('foreign', '127.0.0.1:${server.port}', pem: pem('own')));

      expect(result.verdict, DiagnosisVerdict.foreignServer);
      expect(result.ownCertificate, isFalse);
      expect(server.received, isEmpty);
    });

    test('is not claimed when the key sends another name and the certificate has ours', () async {
      final server = await _TlsServer.start(identity('own'), alpn: const ['h2']);
      final key = _key('front', '127.0.0.1:${server.port}', pem: pem('own'), sni: 'cdn.example.net');

      final result = await diagnose(key);

      expect(result.verdict, DiagnosisVerdict.inconclusive);
      expect(result.ownCertificate, isNull);
      expect(server.received, isEmpty);
    });
  });

  group('finding 7: Home (P2P) never gets TCP/TLS probes', () {
    Server home(String id, String address, {String? subscriptionId}) => Server(
      id: id,
      serverData: ServerData.empty(
        name: 'Home',
        ipAddress: address,
        domain: 'home.example.org',
        username: 'u',
        password: 'p',
        subscriptionId: subscriptionId,
        p2p: const ServerP2pData(
          key: 'CzBVep/E6Q4zWH2ix+wRNluApcrvFDleg6jN8hc8YYY=',
          services: ['192.0.2.10:3478'],
        ),
      ),
    );

    test('Home diagnosis sends zero TCP/TLS probes and uses only engine failure codes', () async {
      var connects = 0;
      final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      listener.listen((socket) {
        connects++;
        socket.destroy();
      });
      addTearDown(listener.close);

      final homeServer = home('home-1', '127.0.0.1:${listener.port}');
      for (final (failure, expectedVerdict) in [
        (ConnectFailure.p2pOffline, DiagnosisVerdict.p2pOffline),
        (ConnectFailure.p2pNoService, DiagnosisVerdict.p2pNoService),
        (ConnectFailure.p2pNoPath, DiagnosisVerdict.p2pNoPath),
        (ConnectFailure.p2pNoAnswer, DiagnosisVerdict.p2pNoAnswer),
      ]) {
        ConnectFailures.record(homeServer.id, failure);
        addTearDown(() => ConnectFailures.clear(homeServer.id));

        final result = await diagnose(homeServer);

        expect(result.verdict, expectedVerdict, reason: failure.value);
        expect(result.engineFailure, failure);
        expect(result.alternative, isNull);
      }

      expect(connects, 0);
    });

    test('Doctor never probes or offers a Home server as an alternative', () async {
      var homeConnects = 0;
      final homeListener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      homeListener.listen((socket) {
        homeConnects++;
        socket.destroy();
      });
      addTearDown(homeListener.close);

      final deadListener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = deadListener.port;
      await deadListener.close();

      final result = await diagnose(
        _key('ordinary-dead', '127.0.0.1:$deadPort'),
        others: [home('home-alt', '127.0.0.1:${homeListener.port}')],
      );

      expect(result.verdict, DiagnosisVerdict.serverRefused);
      expect(result.alternative, isNull);
      expect(homeConnects, 0);
    });

    test('NetworkCheck skips Home (P2P) servers completely', () async {
      final (tcp, tls) = (<String>[], <String>[]);
      final results = await run(check(tcp: tcp, tls: tls), [
        home('home-netcheck', '192.0.2.10:3478', subscriptionId: '12'),
      ]);

      expect(results, isEmpty);
      expect(tcp, isEmpty);
      expect(tls, isEmpty);
    });

    test('Chain diagnosis never sends TCP/TLS probes to hop 2 (protects hop 2 IP)', () async {
      var hop2Connects = 0;
      final hop2Listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      hop2Listener.listen((socket) {
        hop2Connects++;
        socket.destroy();
      });
      addTearDown(hop2Listener.close);

      final hop1 = _key('hop1', '127.0.0.1:1');
      final hop2 = _key('hop2', '127.0.0.1:${hop2Listener.port}');
      final chain = ChainTarget(
        chain: const Chain(
          id: '7',
          name: 'Oslo > Reykjavik',
          hops: [
            ChainHop(position: 0, serverId: 'hop1', serverName: 'Oslo'),
            ChainHop(position: 1, serverId: 'hop2', serverName: 'Reykjavik'),
          ],
        ),
        firstServer: hop1,
        secondServer: hop2,
      );

      final diagnostics = ConnectionDiagnostics(
        subscriptionRepository: _Subscriptions(),
        serverRepository: _Servers(),
      );

      // 1) Engine reports proxyServerRefused on hop 2 -> verdict without probing hop 2.
      ConnectFailures.record(chain.targetKey, ConnectFailure.proxyServerRefused);
      addTearDown(() => ConnectFailures.clear(chain.targetKey));
      final refused = await diagnostics.runChain(chain, onStep: (_, _) {});
      expect(refused.verdict, DiagnosisVerdict.serverRefused);
      expect(refused.engineFailure, ConnectFailure.proxyServerRefused);
      expect(refused.alternative, isNull);
      expect(hop2Connects, 0);

      // 2) Engine reports proxyServerTimeout -> verdict without probing hop 2.
      ConnectFailures.record(chain.targetKey, ConnectFailure.proxyServerTimeout);
      final timedOut = await diagnostics.runChain(chain, onStep: (_, _) {});
      expect(timedOut.verdict, DiagnosisVerdict.serverTimeout);
      expect(timedOut.engineFailure, ConnectFailure.proxyServerTimeout);
      expect(hop2Connects, 0);

      // 3) No engine failure recorded -> still zero TCP/TLS probes to hop 2.
      ConnectFailures.clear(chain.targetKey);
      final silent = await diagnostics.runChain(chain, onStep: (_, _) {});
      expect(silent.verdict, DiagnosisVerdict.inconclusive);
      expect(silent.alternative, isNull);
      expect(hop2Connects, 0);
    });
  });
}
