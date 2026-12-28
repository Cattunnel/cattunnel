import 'package:trusttunnel/common/utils/host_port.dart';
import 'package:vpn_plugin/models/connect_failure.dart';

/// What the engine said about the last failed connection to each server
/// (ConnectFailure - our engine build on Android and Linux), so that nothing
/// in the app keeps knocking on an address a filter has frozen: anti-DPI
/// "auto" stops switching techniques (VpnScope) and Marsik skips his own
/// handshakes to it (ConnectionDiagnostics). VpnScope records and clears.
///
/// A failure belongs to the server, a freeze to its IP: every key with the
/// same address waits.
abstract final class ConnectFailures {
  /// How long a ClientHello without an answer counts as a frozen address.
  /// The June 2026 TSPU reports give ~120 s per freeze; the engine itself
  /// waits 60 s between its attempts then (vpn_fsm.cpp handshake_pause).
  static const freezeWindow = Duration(minutes: 2);

  static final _byServer = <String, (DateTime, ConnectFailure)>{};
  static final _byHost = <String, (DateTime, ConnectFailure)>{};

  /// The IPs known for a name, so that a key with the name and a key with the
  /// IP count as one address.
  static final _ips = <String, Set<String>>{};

  /// [address] is the server's "host:port"; empty for a home, it has none.
  static void record(String serverId, ConnectFailure failure, {String address = '', DateTime? at}) {
    final entry = (at ?? DateTime.now(), failure);
    _byServer[serverId] = entry;
    final host = _hostOf(address);
    if (host.isNotEmpty) _byHost[host] = entry;
  }

  /// The server connected: whatever failed before is over.
  static void clear(String serverId, {String address = ''}) {
    _byServer.remove(serverId);
    _byHost.removeWhere((host, _) => _same(host, _hostOf(address)));
  }

  static void learn(String host, Iterable<String> ips) => _ips[host.toLowerCase()] = ips.toSet();

  /// The last failure for [serverId], if it happened within [within].
  static ConnectFailure? recent(String serverId, {required Duration within, DateTime? now}) {
    final last = _byServer[serverId];
    if (last == null || (now ?? DateTime.now()).difference(last.$1) >= within) {
      return null;
    }

    return last.$2;
  }

  /// Whether [address] ("host" or "host:port") looks frozen right now.
  static bool isFrozen(String address, {DateTime? now}) {
    final host = _hostOf(address);
    final time = now ?? DateTime.now();

    return _byHost.entries.any(
      (entry) =>
          entry.value.$2 == ConnectFailure.helloNoAnswer &&
          time.difference(entry.value.$1) < freezeWindow &&
          _same(entry.key, host),
    );
  }

  static String _hostOf(String address) => parseHostPort(address).$1.toLowerCase();

  static bool _same(String a, String b) =>
      a.isNotEmpty && (a == b || {a, ...?_ips[a]}.intersection({b, ...?_ips[b]}).isNotEmpty);
}
