import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/utils/mirror_addresses.dart';
import 'package:trusttunnel/common/utils/tunnel_http_client.dart';

const _host = 'mirror.example.test';

/// The system resolver of the test: [_host] leads to [address].
base class _Dns extends IOOverrides {
  String address;

  _Dns(this.address);

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) => super.socketConnect(
    host == _host ? address : host,
    port,
    sourceAddress: sourceAddress,
    sourcePort: sourcePort,
    timeout: timeout,
  );
}

/// A mirror that counts the TLS connections offered to it.
class _Mirror {
  final ServerSocket _socket;
  final String body;
  int connections = 0;

  _Mirror(this._socket, SecurityContext context, this.body) {
    _socket.listen((socket) async {
      connections++;
      try {
        final secure = await SecureSocket.secureServer(socket, context);
        secure.listen((_) {
          secure.write('HTTP/1.1 200 OK\r\nContent-Length: ${body.length}\r\nConnection: close\r\n\r\n$body');
          unawaited(secure.close());
        }, onError: (_) {});
      } on IOException {
        // The client refused the certificate.
      }
    });
  }

  int get port => _socket.port;

  Future<void> close() => _socket.close();
}

void main() {
  late Directory dir;
  late SecurityContext right, wrong;

  SecurityContext certificate(String name) {
    final made = Process.runSync('openssl', [
      'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2', '-subj', '/CN=$name', //
      '-addext', 'subjectAltName=DNS:$name', '-keyout', '${dir.path}/$name.key', '-out', '${dir.path}/$name.pem',
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');

    return SecurityContext()
      ..useCertificateChain('${dir.path}/$name.pem')
      ..usePrivateKey('${dir.path}/$name.key');
  }

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('cattunnel_mirror_');
    right = certificate(_host);
    wrong = certificate('other.example.test');
    SecurityContext.defaultContext.setTrustedCertificates('${dir.path}/$_host.pem');
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  late _Mirror good, bad;
  late MirrorAddresses addresses;
  late _Dns dns;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    addresses = MirrorAddresses(await SharedPreferences.getInstance());
    good = _Mirror(await ServerSocket.bind('127.0.0.1', 0), right, 'keys');
    bad = _Mirror(await ServerSocket.bind('127.0.0.2', good.port), wrong, 'fake');
    dns = _Dns('127.0.0.1');
    TunnelHttpRouter.lookup = (_) async => [InternetAddress(dns.address)];
  });

  tearDown(() async {
    TunnelHttpRouter.lookup = InternetAddress.lookup;
    TunnelHttpRouter.reset();
    await good.close();
    await bad.close();
  });

  Future<String> read() => IOOverrides.runWithIOOverrides(() async {
    final client = TunnelHttpRouter.createClient(addresses: addresses);
    try {
      return await client.read(Uri.parse('https://$_host:${good.port}/sub'));
    } finally {
      client.close();
    }
  }, dns);

  test('a good answer by name saves the address', () async {
    expect(addresses.ipOf(_host), isNull);
    expect(await read(), 'keys');
    expect(addresses.ipOf(_host), '127.0.0.1');
  });

  test('DNS leads to a wrong certificate: one attempt at the saved address', () async {
    await addresses.save(_host, '127.0.0.1');
    dns.address = '127.0.0.2';
    expect(await read(), 'keys');
    expect((bad.connections, good.connections), (1, 1));
    expect(addresses.ipOf(_host), '127.0.0.1');
  });

  test('DNS is silent: straight to the saved address', () async {
    await addresses.save(_host, '127.0.0.1');
    TunnelHttpRouter.lookup = (host) => throw SocketException('Failed host lookup: $host');
    dns.address = '127.0.0.2';
    expect(await read(), 'keys');
    expect((bad.connections, good.connections), (0, 1));
  });

  test('the saved address has a wrong certificate too: no third attempt', () async {
    await addresses.save(_host, '127.0.0.2');
    TunnelHttpRouter.lookup = (host) => throw SocketException('Failed host lookup: $host');
    await expectLater(read(), throwsA(isA<HandshakeException>()));
    expect((bad.connections, good.connections), (1, 0));
  });

  test('the first connection was not there yet: the wrong certificate stays an error', () async {
    dns.address = '127.0.0.2';
    await expectLater(read(), throwsA(isA<HandshakeException>()));
    expect((bad.connections, good.connections), (1, 0));
    expect(addresses.ipOf(_host), isNull);
  });

  test('the mirror moved: the new address replaces the old one', () async {
    await addresses.save(_host, '127.0.0.9');
    expect(await read(), 'keys');
    expect(addresses.ipOf(_host), '127.0.0.1');
  });

  test('a certificate accepted by its pin only does not make the address good', () async {
    dns.address = '127.0.0.2';
    final body = await IOOverrides.runWithIOOverrides(() async {
      final client = TunnelHttpRouter.createClient(badCertificateCallback: (_, _, _) => true, addresses: addresses);
      try {
        return await client.read(Uri.parse('https://$_host:${good.port}/sub'));
      } finally {
        client.close();
      }
    }, dns);
    expect(body, 'fake');
    expect(addresses.ipOf(_host), isNull);
  });

  test('with the VPN on, https goes through the tunnel proxy inside TLS', () async {
    final proxy = await ServerSocket.bind('127.0.0.1', 0);
    addTearDown(proxy.close);
    final first = Completer<int>();
    proxy.listen((client) {
      var step = 0;
      Socket? upstream;
      client.listen((data) async {
        switch (step++) {
          case 0:
            client.add([5, 2]);
          case 1:
            client.add([1, 0]);
          case 2:
            upstream = await Socket.connect('127.0.0.1', good.port);
            upstream!.listen(client.add, onDone: client.destroy, onError: (_) => client.destroy());
            client.add([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
          default:
            if (!first.isCompleted) first.complete(data.first);
            upstream!.add(data);
        }
      }, onError: (_) {});
    });
    TunnelHttpRouter.setVpnState(
      connected: true,
      proxy: TunnelProxyEndpoint(host: '127.0.0.1', port: proxy.port, username: 'u', password: 'p'),
    );
    final client = TunnelHttpRouter.createClient();
    addTearDown(client.close);
    final body = client
        .read(Uri.parse('https://$_host:${good.port}/sub'))
        .then<Object>((b) => b, onError: (Object e) => e);
    // 0x16: a TLS handshake record. Plain HTTP would start with 'G'.
    expect(await first.future, 0x16);
    expect(await body, 'keys');
  });
}
