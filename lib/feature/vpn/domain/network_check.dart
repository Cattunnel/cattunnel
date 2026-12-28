import 'dart:async';
import 'dart:io';

import 'package:trusttunnel/common/utils/host_port.dart';
import 'package:trusttunnel/common/utils/physical_net.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_auto.dart';
import 'package:trusttunnel/feature/vpn/domain/connect_failures.dart';
import 'package:trusttunnel/feature/vpn/domain/connection_diagnostics.dart';

/// What the network's DNS said about a server.
enum DnsCheck {
  /// Nothing to compare the answer with.
  unknown,

  /// The address of the key, or the one that worked last time.
  match,

  /// Another address, and our server is there: it moved.
  moved,

  /// Another address, and nothing told whose it is.
  different,

  /// No answer.
  silent,

  /// An address that is not our server's.
  lies,
}

class NetworkCheckResult {
  final Server server;
  final List<String> resolvedAddresses;
  final DnsCheck dns;
  final Map<int, bool> tcp;
  final ConnectionDiagnosis? diagnosis;
  final bool frozen;

  /// The key whose handshake already answered for this address.
  final Server? sharedWith;

  const NetworkCheckResult({
    required this.server,
    this.resolvedAddresses = const [],
    this.dns = DnsCheck.unknown,
    this.tcp = const {},
    this.diagnosis,
    this.frozen = false,
    this.sharedWith,
  });
}

class _Key {
  final Server server;
  final String host;
  final int port;

  /// The IP where a server given by name worked last time.
  final String? lastIp;

  List<String> resolved = const [];
  DnsCheck dns = DnsCheck.unknown;

  /// Where the checks of this key go, null when no address is known.
  String? ip;

  _Key(this.server, this.host, this.port, this.lastIp);

  bool get named => serverNameOf(host) != null;
}

/// A bounded, explicit check of subscription endpoints. No foreign targets,
/// changes to the VPN, or inferred bypass-memory writes.
///
/// It goes over addresses, not keys: the keys of one IP share its ports and
/// its only TLS handshake.
class NetworkCheck {
  static bool _running = false;
  bool _cancelled = false;
  final Future<List<InternetAddress>> Function(String) lookup;
  final Future<bool> Function(String, int) tcpProbe;
  final Future<ConnectionDiagnosis> Function(Server server, {required String ip}) diagnose;
  final Future<void> Function(Duration) pause;
  final bool Function(String address) isFrozen;
  final Future<String?> Function(Server server) lastAddress;
  final Future<void> Function(Server server, String ip) saveAddress;

  NetworkCheck({
    required this.diagnose,
    Future<List<InternetAddress>> Function(String)? lookup,
    Future<bool> Function(String, int)? tcpProbe,
    Future<void> Function(Duration)? pause,
    bool Function(String address)? isFrozen,
    Future<String?> Function(Server server)? lastAddress,
    Future<void> Function(Server server, String ip)? saveAddress,
  }) : lookup = lookup ?? InternetAddress.lookup,
       tcpProbe = tcpProbe ?? _tcp,
       pause = pause ?? Future<void>.delayed,
       isFrozen = isFrozen ?? ConnectFailures.isFrozen,
       lastAddress = lastAddress ?? ((_) async => null),
       saveAddress = saveAddress ?? ((_, _) async {});

  void cancel() => _cancelled = true;

  bool get _stopped => _cancelled || AntiDpiAuto.running.value;

  static Future<bool> _tcp(String host, int port) async {
    const timeout = Duration(seconds: 3);
    try {
      final physical = await PhysicalNet.probeTcp(host, port, timeout: timeout);
      if (physical != null) return physical == 'ok';
      final socket = await PhysicalNet.connect(host, port, timeout: timeout);
      socket.destroy();
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> run(List<Server> servers, {required void Function(NetworkCheckResult) onResult}) async {
    if (_running || AntiDpiAuto.running.value) return;
    _running = true;
    try {
      final names = <String, Future<List<InternetAddress>>>{};
      final keys = await Future.wait(
        servers
            .where((s) => !s.serverData.isP2p && (s.serverData.subscriptionId != null || s.serverData.subscriptionName != null))
            .map((server) => _locate(server, names)),
      );
      final groups = <String, List<_Key>>{};
      for (final key in keys) {
        if (_stopped) return;
        final ip = key.ip;
        if (ip == null) {
          onResult(
            NetworkCheckResult(
              server: key.server,
              resolvedAddresses: key.resolved,
              dns: key.dns,
              frozen: isFrozen(key.host),
            ),
          );
        } else {
          (groups[ip] ??= []).add(key);
        }
      }

      final checked = <String, (Server, ConnectionDiagnosis)>{};
      for (final MapEntry(key: ip, value: group) in groups.entries) {
        if (_stopped) return;
        await _checkAddress(ip, group, checked, onResult);
        if (_stopped) return;
        await pause(const Duration(seconds: 1));
      }
    } finally {
      _running = false;
    }
  }

  Future<List<InternetAddress>> _resolve(String name) async {
    try {
      return await lookup(name).timeout(const Duration(seconds: 3));
    } on Object {
      return const [];
    }
  }

  /// Asks the DNS of the network and decides which IP the checks go to.
  Future<_Key> _locate(Server server, Map<String, Future<List<InternetAddress>>> names) async {
    final (host, port) = parseHostPort(server.serverData.ipAddress);
    final name = serverNameOf(host);
    final lastIp = name == null ? null : await lastAddress(server);
    final key = _Key(server, host, port, lastIp);
    if (name == null) {
      key.ip = host;
      if (isFrozen(host)) return key;
    }

    final asked = name ?? server.serverData.domain;
    final found = await (names[asked] ??= _resolve(asked));
    key.resolved = found.map((a) => a.address).toList();
    final usable = found.where((a) => !isNowhere(a)).map((a) => a.address).toList();
    final expected = name == null ? InternetAddress.tryParse(host)?.address : lastIp;
    if (found.isEmpty) {
      key.dns = DnsCheck.silent;
    } else if (usable.isEmpty) {
      key.dns = DnsCheck.lies;
    } else if (expected != null) {
      key.dns = usable.contains(expected) ? DnsCheck.match : DnsCheck.different;
    }
    if (name != null) {
      ConnectFailures.learn(name, [...usable, if (lastIp != null) lastIp]);
      key.ip = key.dns == DnsCheck.match ? lastIp : usable.firstOrNull ?? lastIp;
    }

    return key;
  }

  Future<void> _checkAddress(
    String ip,
    List<_Key> group,
    Map<String, (Server, ConnectionDiagnosis)> checked,
    void Function(NetworkCheckResult) onResult,
  ) async {
    bool frozen() => isFrozen(ip) || group.any((key) => isFrozen(key.host));

    final tcp = <int, bool>{};
    for (final port in {for (final key in group) key.port}) {
      if (_stopped) return;
      if (frozen()) break;
      tcp[port] = await tcpProbe(ip, port);
      await pause(const Duration(seconds: 1));
    }
    if (_stopped) return;

    final stopped = frozen();
    if (!stopped && !checked.containsKey(ip)) {
      final asked = group.firstWhere((key) => tcp[key.port] ?? false, orElse: () => group.first);
      checked[ip] = (asked.server, await diagnose(asked.server, ip: ip));
      if (_cancelled) return;
      await _judgeDns(ip, group, asked, checked);
      if (_cancelled) return;
    }

    final answer = checked[ip];
    for (final key in group) {
      final own = answer?.$1.id == key.server.id;
      onResult(
        NetworkCheckResult(
          server: key.server,
          resolvedAddresses: key.resolved,
          dns: key.dns,
          tcp: tcp,
          diagnosis: stopped || !own ? null : answer?.$2,
          sharedWith: stopped || own ? null : answer?.$1,
          frozen: stopped,
        ),
      );
    }
  }

  /// An address the key has not used before proves itself by the certificate.
  Future<void> _judgeDns(
    String ip,
    List<_Key> group,
    _Key asked,
    Map<String, (Server, ConnectionDiagnosis)> checked,
  ) async {
    final ours = checked[ip]?.$2.ownCertificate;
    if (ours == null || !asked.named || asked.lastIp == ip) return;
    final sameName = group.where((key) => key.host == asked.host).toList();
    if (ours) {
      for (final key in sameName) {
        key.dns = key.lastIp == null ? DnsCheck.match : DnsCheck.moved;
        if (!_isPrivate(InternetAddress(ip))) await saveAddress(key.server, ip);
      }

      return;
    }

    final lastIp = asked.lastIp;
    if (lastIp == null || isFrozen(lastIp)) return;
    if (!checked.containsKey(lastIp)) {
      await pause(const Duration(seconds: 1));
      if (_stopped) return;
      checked[lastIp] = (asked.server, await diagnose(asked.server, ip: lastIp));
    }
    if (checked[lastIp]!.$2.ownCertificate ?? false) {
      for (final key in sameName) {
        key.dns = DnsCheck.lies;
      }
    }
  }

  /// An answer no server of ours can have: "0.0.0.0", this device, a home network.
  static bool isNowhere(InternetAddress address) =>
      address.isLoopback ||
      address.isLinkLocal ||
      address.isMulticast ||
      address.rawAddress.every((byte) => byte == 0) ||
      _isPrivate(address, fakeIp: false);

  /// [fakeIp]: 198.18.0.0/15 too, the made-up addresses of a router's proxy.
  /// A server does answer behind them, but only in this network.
  static bool _isPrivate(InternetAddress address, {bool fakeIp = true}) {
    final raw = address.rawAddress;
    if (raw.length == 16) return raw[0] & 0xfe == 0xfc;

    return raw[0] == 10 ||
        raw[0] == 172 && raw[1] & 0xf0 == 16 ||
        raw[0] == 192 && raw[1] == 168 ||
        raw[0] == 100 && raw[1] & 0xc0 == 64 ||
        fakeIp && raw[0] == 198 && raw[1] & 0xfe == 18;
  }
}
