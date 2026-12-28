import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:trusttunnel/common/utils/host_port.dart';
import 'package:trusttunnel/common/utils/mirror_addresses.dart';

/// Loopback authenticated SOCKS5 listener exposed by the VPN engine while connected.
final class TunnelProxyEndpoint {
  final String host;
  final int port;
  final String username;
  final String password;

  const TunnelProxyEndpoint({
    required this.host,
    required this.port,
    required this.username,
    required this.password,
  });
}

/// Thrown when VPN is connected but the internal tunnel SOCKS5 proxy is unavailable.
///
/// App-internal HTTP requests must never silently fall back to direct network
/// connections while the VPN tunnel is active.
class TunnelProxyUnavailableException implements IOException {
  final String message;

  const TunnelProxyUnavailableException([this.message = 'VPN tunnel HTTP proxy is not available']);

  @override
  String toString() => 'TunnelProxyUnavailableException: $message';
}

/// Central routing policy for app-internal HTTP requests (subscriptions, code exchange, updates).
///
/// Policy:
/// - When VPN is disconnected: direct HTTP is allowed (e.g. initial subscription load).
/// - When VPN is connected: traffic MUST go through the engine's loopback authenticated
///   SOCKS5 proxy (with remote DNS via ATYP=DOMAINNAME). Direct fallback is strictly forbidden.
abstract final class TunnelHttpRouter {
  /// How long DNS may think when there is a saved address to go to instead.
  static const _lookupTimeout = Duration(seconds: 3);
  static const _connectTimeout = Duration(seconds: 7);

  /// Replaced in tests: a silent DNS can't be had from the real one.
  static Future<List<InternetAddress>> Function(String host) lookup = InternetAddress.lookup;

  static bool _vpnConnected = false;
  static TunnelProxyEndpoint? _proxy;

  static bool get isVpnConnected => _vpnConnected;
  static TunnelProxyEndpoint? get proxy => _proxy;

  /// Update the active VPN state and optional loopback SOCKS5 proxy endpoint.
  static void setVpnState({
    required bool connected,
    TunnelProxyEndpoint? proxy,
  }) {
    _vpnConnected = connected;
    _proxy = connected ? proxy : null;
  }

  /// Reset to disconnected/direct state (primarily for tests).
  static void reset() {
    _vpnConnected = false;
    _proxy = null;
  }

  /// Create a `dart:io` [HttpClient] configured according to the current VPN state.
  ///
  /// With [addresses] a direct https connection remembers the IP that showed
  /// the right certificate, and goes there once when the name is not found or
  /// leads to a wrong certificate.
  static HttpClient createIoHttpClient({
    bool Function(X509Certificate cert, String host, int port)? badCertificateCallback,
    MirrorAddresses? addresses,
  }) {
    final client = HttpClient();
    if (badCertificateCallback != null) {
      client.badCertificateCallback = badCertificateCallback;
    }

    if (!_vpnConnected) {
      if (addresses != null) {
        client.connectionFactory = (uri, proxyHost, proxyPort) => proxyHost != null
            ? Socket.startConnect(proxyHost, proxyPort!)
            : _connectDirect(uri, addresses, badCertificateCallback);
      }

      return client;
    }

    final activeProxy = _proxy;
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
      if (activeProxy == null) {
        throw const TunnelProxyUnavailableException();
      }
      final task = await _connectViaSocks5(activeProxy, uri.host, uri.port);
      if (uri.scheme != 'https') return task;

      // HttpClient takes the factory's socket as it is: TLS is on us.
      return ConnectionTask.fromSocket(_secure(await task.socket, uri, badCertificateCallback), task.cancel);
    };
    return client;
  }

  /// Create a `package:http` [http.Client] configured according to the current VPN state.
  static http.Client createClient({
    bool Function(X509Certificate cert, String host, int port)? badCertificateCallback,
    MirrorAddresses? addresses,
  }) {
    if (!_vpnConnected && badCertificateCallback == null) {
      final client = http.Client();
      // Not an IOClient: http.runWithClient put its own one here.
      if (addresses == null || client is! IOClient) return client;
      client.close();
    }

    return IOClient(createIoHttpClient(badCertificateCallback: badCertificateCallback, addresses: addresses));
  }

  static Future<SecureSocket> _secure(
    Socket socket,
    Uri uri,
    bool Function(X509Certificate cert, String host, int port)? badCertificateCallback,
  ) async {
    try {
      return await SecureSocket.secure(
        socket,
        host: uri.host,
        onBadCertificate: (certificate) => badCertificateCallback?.call(certificate, uri.host, uri.port) ?? false,
      );
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  }

  static Future<ConnectionTask<Socket>> _connectDirect(
    Uri uri,
    MirrorAddresses addresses,
    bool Function(X509Certificate cert, String host, int port)? badCertificateCallback,
  ) async {
    if (uri.scheme != 'https') return Socket.startConnect(uri.host, uri.port);

    final name = serverNameOf(uri.host);
    final saved = name == null ? null : addresses.ipOf(name);
    String? reached;
    var unverified = false;
    var refused = false;
    bool onBadCertificate(X509Certificate certificate, String host, int port) {
      unverified = true;
      final accepted = badCertificateCallback?.call(certificate, host, port) ?? false;
      refused = !accepted;

      return accepted;
    }

    // The same name goes into SNI and the certificate check for either target.
    Future<SecureSocket> connect(String target) async {
      unverified = refused = false;
      final socket = await Socket.connect(target, uri.port, timeout: _connectTimeout);
      reached = socket.remoteAddress.address;

      return _secure(socket, uri, onBadCertificate);
    }

    SecureSocket socket;
    if (saved != null && !await _resolves(uri.host)) {
      socket = await connect(saved);
    } else {
      try {
        socket = await connect(uri.host);
      } on HandshakeException {
        // A handshake that was cut is not DNS lying: only a wrong certificate is.
        if (!refused || saved == null || saved == reached) rethrow;
        socket = await connect(saved);
      }
    }
    if (name != null && !unverified && reached != null) {
      unawaited(addresses.save(name, reached!));
    }

    return ConnectionTask.fromSocket(Future.value(socket), socket.destroy);
  }

  static Future<bool> _resolves(String host) async {
    try {
      return (await lookup(host).timeout(_lookupTimeout)).isNotEmpty;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  static Future<ConnectionTask<Socket>> _connectViaSocks5(
    TunnelProxyEndpoint proxy,
    String targetHost,
    int targetPort,
  ) async {
    final upstream = await Socket.connect(
      proxy.host,
      proxy.port,
      timeout: const Duration(seconds: 10),
    );

    final reader = _SocketByteReader(upstream);
    try {
      await _performSocks5Handshake(upstream, reader, proxy, targetHost, targetPort);
    } catch (_) {
      reader.dispose();
      upstream.destroy();
      rethrow;
    }

    // Bridge over a single-shot loopback socket so Dart's HttpClient receives a
    // pristine native Socket (required for SecureSocket.secure + TOFU pinning).
    final bridge = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final acceptedFuture = bridge.first;
    final clientSocketFuture = Socket.connect(InternetAddress.loopbackIPv4, bridge.port);

    final accepted = await acceptedFuture;
    await bridge.close();

    // Forward any bytes already buffered after the SOCKS5 reply before piping.
    final leftover = reader.takeBuffered();
    if (leftover.isNotEmpty) {
      accepted.add(leftover);
    }

    final upstreamSub = reader.attachPipe(
      onData: accepted.add,
      onDone: () => accepted.close().ignore(),
      onError: (_) => accepted.destroy(),
    );
    final clientSub = accepted.listen(
      upstream.add,
      onDone: () => upstream.close().ignore(),
      onError: (_) => upstream.destroy(),
      cancelOnError: true,
    );

    void cleanup() {
      upstreamSub.cancel().ignore();
      clientSub.cancel().ignore();
      upstream.destroy();
      accepted.destroy();
    }

    return ConnectionTask.fromSocket(clientSocketFuture, cleanup);
  }

  static Future<void> _performSocks5Handshake(
    Socket upstream,
    _SocketByteReader reader,
    TunnelProxyEndpoint proxy,
    String targetHost,
    int targetPort,
  ) async {
    final hasAuth = proxy.username.isNotEmpty || proxy.password.isNotEmpty;
    if (hasAuth) {
      upstream.add(const [0x05, 0x01, 0x02]); // SOCKS5, 1 method: username/password (RFC 1929)
    } else {
      upstream.add(const [0x05, 0x01, 0x00]); // SOCKS5, 1 method: no auth
    }
    await upstream.flush();

    final methodReply = await reader.readExact(2);
    if (methodReply[0] != 0x05) {
      throw const SocketException('SOCKS5 proxy returned invalid protocol version');
    }
    if (hasAuth) {
      if (methodReply[1] != 0x02) {
        throw const SocketException('SOCKS5 proxy rejected username/password auth');
      }
      final userBytes = utf8.encode(proxy.username);
      final passBytes = utf8.encode(proxy.password);
      if (userBytes.length > 255 || passBytes.length > 255) {
        throw const SocketException('SOCKS5 credentials exceed 255 bytes');
      }
      final authReq = BytesBuilder(copy: false)
        ..addByte(0x01)
        ..addByte(userBytes.length)
        ..add(userBytes)
        ..addByte(passBytes.length)
        ..add(passBytes);
      upstream.add(authReq.takeBytes());
      await upstream.flush();

      final authReply = await reader.readExact(2);
      if (authReply[0] != 0x01 || authReply[1] != 0x00) {
        throw const SocketException('SOCKS5 authentication failed');
      }
    } else if (methodReply[1] != 0x00) {
      throw const SocketException('SOCKS5 proxy rejected no-auth method');
    }

    // CONNECT request with ATYP = DOMAINNAME (0x03) so DNS resolves remotely inside the tunnel.
    final hostBytes = utf8.encode(targetHost);
    if (hostBytes.isEmpty || hostBytes.length > 255) {
      throw const SocketException('Invalid SOCKS5 target host length');
    }
    final connectReq = BytesBuilder(copy: false)
      ..add(const [0x05, 0x01, 0x00, 0x03])
      ..addByte(hostBytes.length)
      ..add(hostBytes)
      ..addByte((targetPort >> 8) & 0xff)
      ..addByte(targetPort & 0xff);
    upstream.add(connectReq.takeBytes());
    await upstream.flush();

    final header = await reader.readExact(4);
    if (header[0] != 0x05 || header[1] != 0x00) {
      throw SocketException('SOCKS5 CONNECT failed with code ${header[1]}');
    }
    final atyp = header[3];
    if (atyp == 0x01) {
      await reader.readExact(4 + 2);
    } else if (atyp == 0x04) {
      await reader.readExact(16 + 2);
    } else if (atyp == 0x03) {
      final len = (await reader.readExact(1))[0];
      await reader.readExact(len + 2);
    } else {
      throw SocketException('SOCKS5 reply has unsupported ATYP $atyp');
    }
  }
}

/// Incremental reader over a single-subscription [Socket] stream that can seamlessly
/// hand off remaining bytes and future chunks to a bidirectional pipe.
final class _SocketByteReader {
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  late final StreamSubscription<Uint8List> _sub;
  Completer<void>? _waiter;
  Object? _error;
  bool _done = false;
  void Function(Uint8List data)? _onData;
  void Function()? _onDone;
  void Function(Object error)? _onError;

  _SocketByteReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        if (_onData != null) {
          _onData!(chunk);
          return;
        }
        _buffer.add(chunk);
        _wake();
      },
      onError: (Object err) {
        _error = err;
        if (_onError != null) {
          _onError!(err);
          return;
        }
        _wake();
      },
      onDone: () {
        _done = true;
        if (_onDone != null) {
          _onDone!();
          return;
        }
        _wake();
      },
      cancelOnError: true,
    );
  }

  void _wake() {
    final w = _waiter;
    _waiter = null;
    if (w != null && !w.isCompleted) {
      w.complete();
    }
  }

  Future<Uint8List> readExact(int count) async {
    while (_buffer.length < count) {
      if (_error != null) {
        throw _error!;
      }
      if (_done) {
        throw const SocketException('Unexpected EOF during SOCKS5 handshake');
      }
      _waiter ??= Completer<void>();
      await _waiter!.future.timeout(const Duration(seconds: 10));
    }
    final all = _buffer.takeBytes();
    final result = Uint8List.sublistView(all, 0, count);
    if (all.length > count) {
      _buffer.add(Uint8List.sublistView(all, count));
    }
    return result;
  }

  Uint8List takeBuffered() => _buffer.takeBytes();

  StreamSubscription<Uint8List> attachPipe({
    required void Function(Uint8List data) onData,
    required void Function() onDone,
    required void Function(Object error) onError,
  }) {
    _onData = onData;
    _onDone = onDone;
    _onError = onError;
    if (_error != null) {
      onError(_error!);
    } else if (_done) {
      onDone();
    }
    return _sub;
  }

  void dispose() {
    _sub.cancel().ignore();
  }
}
