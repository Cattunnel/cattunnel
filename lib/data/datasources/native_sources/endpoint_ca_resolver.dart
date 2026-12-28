import 'package:trusttunnel/data/model/server_data.dart';

/// Picks the CA store the VPN engine verifies an endpoint against.
///
/// The engine (TrustTunnelClient `client.cpp`) verifies against the config's
/// `certificate` when present, otherwise against Android's `AndroidCAStore` -
/// which includes *user-installed* CAs such as the Russian Ministry of Digital
/// Development root - or the Windows/Linux system store, where the Gosuslugi
/// installer puts the same root; whoever holds it could forge the endpoint
/// certificate and read the tunnel (credentials included). So:
///  1. the server's own certificate (pinned / self-signed PEM) - unchanged;
///  2. otherwise the system roots minus the Russian ones, unless the user
///     explicitly allowed user CAs in the Cyber security section;
///  3. otherwise empty - the engine's default behavior.
class EndpointCaResolver {
  final bool Function() _isTrustUserCasEnabled;
  final Future<String?> Function() _loadSystemCaBundle;
  String? _systemBundle;

  EndpointCaResolver({
    bool Function()? isTrustUserCasEnabled,
    Future<String?> Function()? loadSystemCaBundle,
  }) : _isTrustUserCasEnabled = isTrustUserCasEnabled ?? _neverTrustUserCas,
       _loadSystemCaBundle = loadSystemCaBundle ?? _noSystemBundle;

  static bool _neverTrustUserCas() => false;

  static Future<String?> _noSystemBundle() async => null;

  Future<String> certificateFor(ServerData server) async {
    final own = server.certificate?.data;
    if (own != null && own.trim().isNotEmpty) {
      return own;
    }

    if (_isTrustUserCasEnabled()) {
      return '';
    }

    // Built once per process from the device's live store; Android CA
    // updates show up after the next app restart.
    return _systemBundle ??= await _loadSystemCaBundle() ?? '';
  }
}
