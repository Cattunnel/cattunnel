import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/common/utils/limited_http.dart';
import 'package:trusttunnel/common/utils/tunnel_http_client.dart';

/// Minimal local SOCKS5 server (RFC 1928 + RFC 1929 username/password auth) for unit tests.
final class _MockSocks5Server {
  final ServerSocket _server;
  final String expectedUser;
  final String expectedPass;
  final InternetAddress targetIp;
  final int targetPort;

  int authSuccesses = 0;
  int authFailures = 0;
  final List<String> requestedDomains = [];

  _MockSocks5Server._(
    this._server, {
    required this.expectedUser,
    required this.expectedPass,
    required this.targetIp,
    required this.targetPort,
  }) {
    _server.listen(_handleClient);
  }

  int get port => _server.port;

  static Future<_MockSocks5Server> start({
    required String expectedUser,
    required String expectedPass,
    required InternetAddress targetIp,
    required int targetPort,
  }) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    return _MockSocks5Server._(
      server,
      expectedUser: expectedUser,
      expectedPass: expectedPass,
      targetIp: targetIp,
      targetPort: targetPort,
    );
  }

  Future<void> close() => _server.close();

  Future<void> _handleClient(Socket client) async {
    final chunks = BytesBuilder(copy: false);
    Completer<void>? waiter;
    var done = false;
    void Function(Uint8List)? pipeTo;
    void Function()? pipeDone;

    final sub = client.listen(
      (data) {
        final pipe = pipeTo;
        if (pipe != null) {
          pipe(data);
          return;
        }
        chunks.add(data);
        final w = waiter;
        waiter = null;
        if (w != null && !w.isCompleted) w.complete();
      },
      onDone: () {
        done = true;
        pipeDone?.call();
        final w = waiter;
        waiter = null;
        if (w != null && !w.isCompleted) w.complete();
      },
      onError: (_) {
        done = true;
        pipeDone?.call();
      },
    );

    Future<Uint8List> readExact(int n) async {
      while (chunks.length < n) {
        if (done) throw const SocketException('EOF');
        waiter ??= Completer<void>();
        await waiter!.future;
      }
      final all = chunks.takeBytes();
      final out = Uint8List.sublistView(all, 0, n);
      if (all.length > n) chunks.add(Uint8List.sublistView(all, n));
      return out;
    }

    try {
      final hdr = await readExact(2);
      if (hdr[0] != 0x05) return;
      final methods = await readExact(hdr[1]);
      if (!methods.contains(0x02)) {
        client.add(const [0x05, 0xff]);
        await client.flush();
        return;
      }
      client.add(const [0x05, 0x02]);
      await client.flush();

      final authVerLen = await readExact(2);
      final user = utf8.decode(await readExact(authVerLen[1]));
      final passLen = (await readExact(1))[0];
      final pass = utf8.decode(await readExact(passLen));
      if (user != expectedUser || pass != expectedPass) {
        authFailures++;
        client.add(const [0x01, 0x01]);
        await client.flush();
        return;
      }
      authSuccesses++;
      client.add(const [0x01, 0x00]);
      await client.flush();

      final req = await readExact(4);
      if (req[0] != 0x05 || req[1] != 0x01 || req[3] != 0x03) {
        client.add(const [0x05, 0x08, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
        await client.flush();
        return;
      }
      final domainLen = (await readExact(1))[0];
      final domain = utf8.decode(await readExact(domainLen));
      await readExact(2); // port
      requestedDomains.add(domain);

      final upstream = await Socket.connect(targetIp, targetPort);
      client.add(const [0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 0]);
      await client.flush();

      final leftover = chunks.takeBytes();
      if (leftover.isNotEmpty) upstream.add(leftover);

      pipeTo = upstream.add;
      pipeDone = () => upstream.close().ignore();
      upstream.listen(
        client.add,
        onDone: () => client.close().ignore(),
        onError: (_) => client.destroy(),
      );
    } catch (_) {
      await sub.cancel();
      client.destroy();
    }
  }
}

void main() {
  tearDown(TunnelHttpRouter.reset);

  test('VPN disconnected uses direct HTTP; VPN connected never falls back to direct', () async {
    var directHits = 0;
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen((req) {
      directHits++;
      req.response
        ..statusCode = 200
        ..write('hello-origin');
      req.response.close();
    });
    addTearDown(origin.close);

    // 1. Disconnected: direct HTTP works (initial subscription fetch).
    TunnelHttpRouter.setVpnState(connected: false);
    final (code1, body1) = await getLimited(
      Uri.parse('http://127.0.0.1:${origin.port}/sub'),
      maxBytes: 4096,
      timeout: const Duration(seconds: 5),
    );
    expect(code1, 200);
    expect(utf8.decode(body1), 'hello-origin');
    expect(directHits, 1);

    // 2. Connected with NO proxy: must fail and NEVER touch origin directly.
    TunnelHttpRouter.setVpnState(connected: true);
    await expectLater(
      getLimited(
        Uri.parse('http://127.0.0.1:${origin.port}/sub'),
        maxBytes: 4096,
        timeout: const Duration(seconds: 5),
      ),
      throwsA(isA<TunnelProxyUnavailableException>()),
    );
    expect(directHits, 1, reason: 'must never fall back to direct HTTP while VPN is connected');

    // 3. Connected with valid authenticated SOCKS5 proxy: routes through proxy using DOMAINNAME.
    final socks = await _MockSocks5Server.start(
      expectedUser: 'app',
      expectedPass: 'secret-token',
      targetIp: InternetAddress.loopbackIPv4,
      targetPort: origin.port,
    );
    addTearDown(socks.close);

    TunnelHttpRouter.setVpnState(
      connected: true,
      proxy: TunnelProxyEndpoint(
        host: '127.0.0.1',
        port: socks.port,
        username: 'app',
        password: 'secret-token',
      ),
    );
    final (code2, body2) = await getLimited(
      Uri.parse('http://sub.internal.test:${origin.port}/sub'),
      maxBytes: 4096,
      timeout: const Duration(seconds: 5),
    );
    expect(code2, 200);
    expect(utf8.decode(body2), 'hello-origin');
    expect(socks.authSuccesses, 1);
    expect(socks.requestedDomains, ['sub.internal.test']);

    // 4. Connected with wrong SOCKS5 password: must fail and NEVER fall back to direct.
    final hitsBeforeBadAuth = directHits;
    TunnelHttpRouter.setVpnState(
      connected: true,
      proxy: TunnelProxyEndpoint(
        host: '127.0.0.1',
        port: socks.port,
        username: 'app',
        password: 'wrong-password',
      ),
    );
    await expectLater(
      getLimited(
        Uri.parse('http://127.0.0.1:${origin.port}/sub'),
        maxBytes: 4096,
        timeout: const Duration(seconds: 5),
      ),
      throwsA(isA<Exception>()),
    );
    expect(socks.authFailures, 1);
    expect(directHits, hitsBeforeBadAuth);
  });
}
