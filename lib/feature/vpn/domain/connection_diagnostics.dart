import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/common/utils/host_port.dart';
import 'package:trusttunnel/common/utils/physical_net.dart';
import 'package:trusttunnel/data/domain/subscription_sync_service.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/subscription_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/data/repository/subscription_repository.dart';
import 'package:trusttunnel/feature/server/servers/domain/server_latency_tester.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_auto.dart';
import 'package:trusttunnel/feature/vpn/domain/connect_failures.dart';
import 'package:trusttunnel/feature/vpn/domain/h2_connect_probe.dart';
import 'package:trusttunnel/feature/vpn/domain/net_diagnostics.dart';
import 'package:trusttunnel/feature/vpn/domain/network_fingerprint.dart';
import 'package:trusttunnel/feature/vpn/domain/network_state.dart';
import 'package:trusttunnel/feature/vpn/domain/networks_memory.dart';
import 'package:trusttunnel/feature/vpn/domain/server_tls.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';

enum DiagnosisStep { internet, dns, server, tls, access }

enum DiagnosisStepStatus { pending, running, ok, failed, skipped }

/// Inline DNS failure note displayed on the "Server name" step even when the
/// last working address succeeded.
enum DnsNote { silent, lying }

enum DiagnosisVerdict {
  /// The system says there is no network.
  noInternet,

  /// The network is there, but it needs a login before it lets anything
  /// through (a hotel or an airport wifi).
  captivePortal,

  /// The network is there and reaches the internet, but the path to the
  /// server is cut: the engine's own verdict (a frozen address, a cut
  /// after a fixed number of bytes, a session that went silent).
  networkCuts,

  /// The app already knows the plain connection is cut in this network
  /// (anti-DPI "auto" remembered it): the bypass is the answer, not "no
  /// internet", even when the reference host is unreachable too.
  bypassNeeded,

  /// TCP connect to the server timed out - IP blocked, or the host is down.
  serverTimeout,

  /// The server host actively refused TCP - it's up, but nothing listens.
  serverRefused,

  /// TCP to the server connects, but the TLS handshake dies or goes silent:
  /// a filter cuts the secure connection to it (by name or by address -
  /// telling these apart would take a handshake with our name to someone
  /// else's host, which is itself a probe through the filter).
  tlsBlocked,

  /// The server accepted our credentials, yet the tunnel doesn't come up -
  /// traffic is being choked after the handshake (TSPU-style throttling).
  trafficBlocked,

  /// The subscription replies 404 - the account was disabled/expired, or
  /// the link was revoked (the server deliberately doesn't tell these apart).
  accessEnded,

  /// The subscription handed out different credentials - they've been
  /// updated locally, reconnecting should work.
  keysUpdated,

  /// The server rejected our credentials, and they're the latest ones the
  /// subscription has (or there's no subscription to ask).
  keysRejected,

  /// The network path looks fine, but neither the server nor the
  /// subscription gave a clear answer about the credentials.
  inconclusive,

  /// The device clock is outside the validity of our own server's
  /// certificate: certificate checks fail on that alone ("not yet valid" /
  /// "expired"). Turning on automatic date and time fixes it.
  clockWrong,

  /// The engine's ClientHello to this server got no answer a moment ago
  /// (ConnectFailures): a filter froze the address for a couple of minutes.
  /// Not probed - each handshake would keep it frozen.
  addressFrozen,

  /// Something else answered at the server's address: its certificate is not
  /// our server's. The credentials were not sent.
  foreignServer,

  /// Home (P2P): the home device is not registered at the introducing services.
  p2pOffline,

  /// Home (P2P): no introducing service answered.
  p2pNoService,

  /// Home (P2P): the home is online, but NAT did not allow a direct path.
  p2pNoPath,

  /// Home (P2P): no services are set and the home did not answer at its known address.
  p2pNoAnswer,

  /// DNS of this network did not answer; fell back to the last working IP.
  dnsSilent,

  /// DNS of this network gave a bogus/foreign IP; fell back to the last working IP.
  dnsLying,

  /// DNS did not answer and no previously working IP is saved yet.
  dnsNoSavedAddress,

  /// The key's port did not answer TCP, while another port on the same IP
  /// (from another key of the user) is open.
  portBlocked,

  /// Connected under another SNI name of the same server (from sniPool).
  sniBlocked,

  /// HTTP/3 (QUIC) key did not pass, while TCP to the same server works.
  udpBlocked,
}

class ConnectionDiagnosis {
  final DiagnosisVerdict verdict;

  /// The same server with refreshed credentials ([DiagnosisVerdict.keysUpdated]).
  final Server? updatedServer;

  /// Another server of the same subscription that accepted a TCP connection
  /// right now, offered when the current one looks blocked (or the key on
  /// another open port of the same server for [DiagnosisVerdict.portBlocked]).
  final Server? alternative;

  /// A NineLives key of the same subscription offered when the connection is
  /// cut after the first kilobytes.
  final Server? nineLivesAlternative;

  /// What the engine said about the last session to this server, when it
  /// said something about the path rather than about the credentials.
  final NetDiagnostic? engine;

  /// Raw engine failure code (e.g. P2P or chain proxy failure) when the
  /// diagnosis comes directly from the engine without active probes.
  final ConnectFailure? engineFailure;

  /// What the anti-DPI "auto" ended with while the dialog was waiting, if
  /// that round was for this server.
  final AntiDpiRound? auto;

  /// Whether our server's certificate was there; null when nobody looked.
  final bool? ownCertificate;

  /// Closed / open ports on the same server for [DiagnosisVerdict.portBlocked].
  final int? closedPort;
  final int? openPort;

  /// Fallback IP that succeeded when DNS failed, or the new IP after a move.
  final String? resolvedIp;

  /// Working SNI name confirmed for [DiagnosisVerdict.sniBlocked].
  final String? workingSni;

  /// Optional DNS note shown next to the "Server name" step.
  final DnsNote? dnsNote;

  const ConnectionDiagnosis({
    required this.verdict,
    this.updatedServer,
    this.alternative,
    this.nineLivesAlternative,
    this.engine,
    this.engineFailure,
    this.auto,
    this.ownCertificate,
    this.closedPort,
    this.openPort,
    this.resolvedIp,
    this.workingSni,
    this.dnsNote,
  });
}

enum _ProbeOutcome { ok, timeout, refused, failed }

enum _AuthOutcome { accepted, rejected, unknown }

enum _SubscriptionOutcome { notFound, updated, unchanged, failed }

/// What one handshake with our server showed.
class _ServerProbe {
  /// The server answered the handshake (a TLS alert or an untrusted
  /// certificate count too).
  final bool reached;

  /// Whether the server accepted our credentials, when it got that far.
  final _AuthOutcome auth;

  /// The device clock is outside the validity of the certificate it showed.
  final bool clockWrong;

  /// True for our server's certificate, false for somebody else's, null when
  /// there was none or it could not be told.
  final bool? ownCertificate;

  const _ServerProbe({
    required this.reached,
    this.auth = _AuthOutcome.unknown,
    this.clockWrong = false,
    this.ownCertificate,
  });
}

/// {@template connection_diagnostics}
/// Works out *why* a VPN connection is stuck, one layer at a time: internet
/// at all (the system's word) -> TCP to the server -> TLS with its SNI ->
/// credentials (asked from the server itself, then from the subscription).
///
/// Packets go only where the app connects anyway: the server itself, other
/// servers of the same subscription, the subscription host. No reference
/// hosts: a probe to someone else's host carrying our server's name is a
/// probe through the filter and tells it our name.
///
/// Runs over the plain network even while the tunnel is still trying: the
/// vendor VPN service excludes CatTunnel's own package from the tunnel
/// (`addDisallowedApplication(packageName)`), so these sockets never loop
/// through the half-up VPN. On Windows [PhysicalNet] pins them to the
/// physical adapter instead.
///
/// Server-side behavior this relies on (TrustTunnel endpoint, see its
/// `core.rs`/`tls_demultiplexer.rs`): connections with an unknown SNI or an
/// unacceptable ALPN are dropped without a TLS alert, `client_random_prefix`
/// rules default to allow, and a CONNECT with bad credentials gets
/// `auth_failure_status_code` (one of 403/404/405/407).
/// {@endtemplate}
class ConnectionDiagnostics {
  static const _tcpTimeout = Duration(seconds: 5);
  static const _tlsTimeout = Duration(seconds: 6);

  /// Offer both, so the server picks whichever tunnel protocol it has on -
  /// an ALPN it can't use makes it drop the connection like DPI would.
  static const _tunnelAlpn = ['h2', 'http/1.1'];

  static const _authProbeTarget = 'ya.ru:443';
  static const _authRejectedCodes = {403, 404, 405, 407};

  /// Subscription 404s count toward the main host's fail2ban `nginx-sub`
  /// jail (10 per 10 minutes bans the whole IP - often a family's shared
  /// one), so a repeatedly stuck connection must not refetch on every run.
  static const _subscriptionCheckCooldown = Duration(minutes: 5);
  static final _recentSubscriptionChecks = <String, (DateTime, _SubscriptionOutcome)>{};

  /// A network verdict for a server is reused this long instead of probing
  /// it again. Every probe is a TLS handshake to the server's SNI on top of
  /// the engine's own retries, and a burst of handshakes to one name is
  /// reportedly what TSPU's behavioural "freeze" (June 2026, ~120 s
  /// blackhole) keys on - retrying inside it only extends it. See
  /// the public reports on TSPU behaviour.
  static const _probeCooldown = Duration(minutes: 2);
  static final _recentVerdicts = <String, (DateTime, ConnectionDiagnosis)>{};

  static const _networkVerdicts = {
    DiagnosisVerdict.serverTimeout,
    DiagnosisVerdict.serverRefused,
    DiagnosisVerdict.tlsBlocked,
    DiagnosisVerdict.trafficBlocked,
    DiagnosisVerdict.portBlocked,
    DiagnosisVerdict.udpBlocked,
  };

  final SubscriptionRepository _subscriptionRepository;
  final ServerRepository _serverRepository;
  final bool _trustUserCas;

  /// The app's memory of the networks. Without it the diagnosis still
  /// works, it just cannot say that this network is already known to cut
  /// the plain connection.
  final SharedPreferences? _preferences;

  final Future<String?> Function(Server server)? _lastAddress;
  final Future<void> Function(Server server, String ip)? _saveAddress;
  final Future<List<InternetAddress>> Function(String host)? _lookup;

  const ConnectionDiagnostics({
    required SubscriptionRepository subscriptionRepository,
    required ServerRepository serverRepository,
    bool trustUserCas = false,
    SharedPreferences? preferences,
    Future<String?> Function(Server server)? lastAddress,
    Future<void> Function(Server server, String ip)? saveAddress,
    Future<List<InternetAddress>> Function(String host)? lookup,
  }) : _subscriptionRepository = subscriptionRepository,
       _serverRepository = serverRepository,
       _trustUserCas = trustUserCas,
       _preferences = preferences,
       _lastAddress = lastAddress,
       _saveAddress = saveAddress,
       _lookup = lookup;

  /// Diagnoses any [ActiveTarget] (ordinary server, Home P2P, or 2-hop chain).
  Future<ConnectionDiagnosis> runTarget(
    ActiveTarget target, {
    required List<Server> otherServers,
    required void Function(DiagnosisStep step, DiagnosisStepStatus status) onStep,
    String? ip,
  }) => switch (target) {
    OrdinaryServerTarget(:final server) => run(server, otherServers: otherServers, onStep: onStep, ip: ip),
    HomeServerTarget(:final server) => run(server, otherServers: const [], onStep: onStep),
    ChainTarget() => runChain(target, onStep: onStep),
  };

  /// Diagnoses a 2-hop chain without ever sending direct TCP/TLS probes to the
  /// second hop (doing so would reveal the second server's IP to the ISP).
  ///
  /// Hop 2 relies strictly on engine failure/diagnostic events; chains never
  /// offer an alternative server.
  Future<ConnectionDiagnosis> runChain(
    ChainTarget target, {
    required void Function(DiagnosisStep step, DiagnosisStepStatus status) onStep,
  }) async {
    void skipAll() {
      for (final step in DiagnosisStep.values) {
        onStep(step, DiagnosisStepStatus.skipped);
      }
    }

    final first = target.firstServer;
    final second = target.secondServer;
    if (first == null || second == null) {
      skipAll();

      return const ConnectionDiagnosis(verdict: DiagnosisVerdict.inconclusive);
    }

    onStep(DiagnosisStep.internet, DiagnosisStepStatus.running);
    final network = await NetworkStates.current();
    switch (network) {
      case NetworkState.none || NetworkState.captivePortal:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.failed);
        for (final later in DiagnosisStep.values.where((s) => s.index > DiagnosisStep.internet.index)) {
          onStep(later, DiagnosisStepStatus.skipped);
        }

        return ConnectionDiagnosis(
          verdict: network == NetworkState.captivePortal ? DiagnosisVerdict.captivePortal : DiagnosisVerdict.noInternet,
        );
      case NetworkState.validated:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.ok);
      case NetworkState.unvalidated || NetworkState.unknown:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.skipped);
    }

    // Engine's own words for the chain / second hop: never probe hop 2 directly.
    final hop2Failure =
        ConnectFailures.recent(target.targetKey, within: engineFailureWindow) ??
        ConnectFailures.recent(second.id, within: engineFailureWindow);
    if (hop2Failure != null) {
      final verdict = switch (hop2Failure) {
        ConnectFailure.proxyServerRefused => DiagnosisVerdict.serverRefused,
        ConnectFailure.proxyServerTimeout || ConnectFailure.proxyServerUnreachable => DiagnosisVerdict.serverTimeout,
        ConnectFailure.helloReset => DiagnosisVerdict.tlsBlocked,
        ConnectFailure.helloNoAnswer => DiagnosisVerdict.addressFrozen,
        ConnectFailure.p2pOffline => DiagnosisVerdict.p2pOffline,
        ConnectFailure.p2pNoService => DiagnosisVerdict.p2pNoService,
        ConnectFailure.p2pNoPath => DiagnosisVerdict.p2pNoPath,
        ConnectFailure.p2pNoAnswer => DiagnosisVerdict.p2pNoAnswer,
        ConnectFailure.connect ||
        ConnectFailure.proxyConfig ||
        ConnectFailure.proxyUnreachable ||
        ConnectFailure.proxyAuth ||
        ConnectFailure.proxyError => DiagnosisVerdict.inconclusive,
      };
      onStep(DiagnosisStep.dns, DiagnosisStepStatus.skipped);
      onStep(DiagnosisStep.server, DiagnosisStepStatus.failed);
      onStep(DiagnosisStep.tls, DiagnosisStepStatus.skipped);
      onStep(DiagnosisStep.access, DiagnosisStepStatus.skipped);

      return ConnectionDiagnosis(verdict: verdict, engineFailure: hop2Failure);
    }

    final hop2Diag =
        NetDiagnostics.recent(target.targetKey, within: NetDiagnostics.freshWindow) ??
        NetDiagnostics.recent(second.id, within: NetDiagnostics.freshWindow);
    if (hop2Diag != null && isCutVerdict(hop2Diag)) {
      for (final later in DiagnosisStep.values.where((s) => s.index > DiagnosisStep.internet.index)) {
        onStep(later, DiagnosisStepStatus.skipped);
      }

      return ConnectionDiagnosis(verdict: DiagnosisVerdict.networkCuts, engine: hop2Diag);
    }

    // Only hop 1 may be checked (if hop 1 is P2P, _runP2p sends zero probes too);
    // hop 2 is never probed and no alternative server is offered.
    if (first.serverData.isP2p) {
      return _runP2p(first, onStep: onStep);
    }

    final hop1Failure = ConnectFailures.recent(first.id, within: engineFailureWindow);
    final hop1Diag = NetDiagnostics.recent(first.id, within: NetDiagnostics.freshWindow);
    if (hop1Failure != null || (hop1Diag != null && isCutVerdict(hop1Diag)) || ConnectFailures.isFrozen(first.serverData.ipAddress)) {
      return run(first, otherServers: const [], onStep: onStep);
    }

    onStep(DiagnosisStep.dns, DiagnosisStepStatus.skipped);
    onStep(DiagnosisStep.server, DiagnosisStepStatus.skipped);
    onStep(DiagnosisStep.tls, DiagnosisStepStatus.skipped);
    onStep(DiagnosisStep.access, DiagnosisStepStatus.skipped);

    return const ConnectionDiagnosis(verdict: DiagnosisVerdict.inconclusive);
  }

  /// {@macro connection_diagnostics}
  ///
  /// [onStep] reports progress for the UI; [otherServers] are candidates for
  /// [ConnectionDiagnosis.alternative]. [ip]: ask this address instead of the
  /// one the server's name resolves to.
  Future<ConnectionDiagnosis> run(
    Server server, {
    required List<Server> otherServers,
    required void Function(DiagnosisStep step, DiagnosisStepStatus status) onStep,
    String? ip,
  }) async {
    // Doctor finding 7: a Home (P2P) server has no direct server TCP endpoint
    // (the key's address belongs to an introducing service). Use only the
    // engine's words/codes and send zero TCP/TLS probes.
    if (server.serverData.isP2p) {
      return _runP2p(server, onStep: onStep);
    }
    final fingerprint = await NetworkFingerprints.current(kind: await AntiDpiAuto.networkKind());
    final kind = fingerprint.kind;
    final network = fingerprint.key;
    // The address and the network too: a verdict for the old one says
    // nothing once the user or the subscription has changed it, and the
    // same server may be cut in one network and fine in another.
    final cacheKey = '${server.id}|${server.serverData.ipAddress}|${ip ?? ''}|$network';
    await _learnAddresses([server, ...otherServers]);
    if (ConnectFailures.isFrozen(server.serverData.ipAddress) || ip != null && ConnectFailures.isFrozen(ip)) {
      for (final step in DiagnosisStep.values) {
        onStep(step, DiagnosisStepStatus.skipped);
      }

      return ConnectionDiagnosis(
        verdict: DiagnosisVerdict.addressFrozen,
        alternative: await _findWorkingServer(otherServers),
      );
    }
    final recent = _recentVerdicts[cacheKey];
    if (recent != null && DateTime.now().difference(recent.$1) < _probeCooldown) {
      for (final step in DiagnosisStep.values) {
        onStep(step, DiagnosisStepStatus.skipped);
      }

      return recent.$2;
    }

    // The anti-DPI "auto" is switching techniques right now. Its
    // handshakes and ours would go to one name at the same time, and three
    // of them close to each other are what a filter's "freeze" keys on. So
    // we wait for the round to end (it is bounded itself) instead of
    // adding to it, and then say what it ended with.
    final waitedForRound = AntiDpiAuto.running.value;
    final round = await AntiDpiAuto.waitForRound(serverId: server.id);
    if (AntiDpiAuto.running.value) {
      for (final step in DiagnosisStep.values) {
        onStep(step, DiagnosisStepStatus.skipped);
      }

      return const ConnectionDiagnosis(verdict: DiagnosisVerdict.inconclusive);
    }
    if (round != null && (round.failed || waitedForRound)) {
      for (final step in DiagnosisStep.values) {
        onStep(step, DiagnosisStepStatus.skipped);
      }

      return round.failed
          ? ConnectionDiagnosis(verdict: DiagnosisVerdict.addressFrozen, auto: round)
          : ConnectionDiagnosis(verdict: DiagnosisVerdict.inconclusive, auto: round);
    }

    // The app already knows this network cuts the plain connection. Saying
    // "no internet" here would be wrong even when the reference host does
    // not answer either: the bypass is on, and that is the way through. The
    // probes would also be more handshakes into the filter.
    final preferences = _preferences;
    if (preferences != null &&
        AntiDpiAuto(preferences).directFails(serverId: server.id, network: network, kind: kind)) {
      for (final step in DiagnosisStep.values) {
        onStep(step, DiagnosisStepStatus.skipped);
      }

      return const ConnectionDiagnosis(verdict: DiagnosisVerdict.bypassNeeded);
    }

    final diagnosis = await _run(server, otherServers: otherServers, onStep: onStep, ip: ip, network: network);
    if (_networkVerdicts.contains(diagnosis.verdict)) {
      _recentVerdicts[cacheKey] = (DateTime.now(), diagnosis);
    }
    await _rememberNetworkFinding(server, network: network, diagnosis: diagnosis);

    return diagnosis;
  }

  Future<void> _rememberNetworkFinding(
    Server server, {
    required String network,
    required ConnectionDiagnosis diagnosis,
  }) async {
    final prefs = _preferences;
    if (prefs == null || network.isEmpty) return;
    final reason = switch (diagnosis.verdict) {
      DiagnosisVerdict.dnsSilent => 'dns_silent',
      DiagnosisVerdict.dnsLying => 'dns_lying',
      DiagnosisVerdict.portBlocked => 'port_blocked',
      DiagnosisVerdict.tlsBlocked => 'tls_blocked',
      DiagnosisVerdict.sniBlocked => 'sni_blocked',
      DiagnosisVerdict.networkCuts when diagnosis.engine?.isCut == true => 'cut_after_bytes',
      DiagnosisVerdict.udpBlocked => 'udp_blocked',
      DiagnosisVerdict.serverTimeout => 'address_blocked',
      DiagnosisVerdict.addressFrozen => 'address_frozen',
      _ => null,
    };
    if (reason != null) {
      await NetworksMemory.rememberReason(prefs, serverId: server.id, network: network, reason: reason);
    }
    if (diagnosis.workingSni != null && diagnosis.workingSni!.isNotEmpty) {
      await NetworksMemory.rememberSni(prefs, serverId: server.id, network: network, sni: diagnosis.workingSni!);
    }
  }

  /// Another key of the same subscription that uses NineLives (XHTTP), offered
  /// as a manual button when connections break after the first kilobytes.
  static Server? _findNineLivesAlternative(Server current, List<Server> otherServers) {
    final sub = current.serverData.subscriptionName;
    final subId = current.serverData.subscriptionId;
    for (final other in otherServers) {
      if (other.id == current.id || other.serverData.isP2p) continue;
      if (!other.serverData.xhttpEnabled) continue;
      final sameSub =
          (subId != null && other.serverData.subscriptionId == subId) ||
          (sub != null && other.serverData.subscriptionName == sub);
      if (sameSub) return other;
    }

    return null;
  }

  static bool _isNowhereAddress(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal || address.isMulticast) return true;
    final raw = address.rawAddress;
    if (raw.every((byte) => byte == 0)) return true;
    if (raw.length == 16) return raw[0] & 0xfe == 0xfc;

    return raw[0] == 10 ||
        (raw[0] == 172 && raw[1] & 0xf0 == 16) ||
        (raw[0] == 192 && raw[1] == 168) ||
        (raw[0] == 100 && raw[1] & 0xc0 == 64);
  }

  static bool _isPrivateOrFakeIp(InternetAddress address) {
    if (_isNowhereAddress(address)) return true;
    final raw = address.rawAddress;

    return raw.length == 4 && raw[0] == 198 && raw[1] & 0xfe == 18;
  }

  /// How long the engine's own failed attempt (ConnectFailures) stands for
  /// the server's state: the engine retries within seconds, so an older one
  /// says little.
  static const engineFailureWindow = Duration(seconds: 30);

  /// Whether the engine's verdict says the path to the server was cut: a
  /// frozen address, a cut after a fixed number of bytes, a session that
  /// went silent. An error from the server is not the network's doing.
  @visibleForTesting
  static bool isCutVerdict(NetDiagnostic verdict) => verdict.isHandshakeFreeze || verdict.isCut || verdict.isStall;

  Future<ConnectionDiagnosis> _run(
    Server server, {
    required List<Server> otherServers,
    required void Function(DiagnosisStep step, DiagnosisStepStatus status) onStep,
    required String? ip,
    required String network,
  }) async {
    void skipFrom(DiagnosisStep step) {
      for (final later in DiagnosisStep.values.where((s) => s.index > step.index)) {
        onStep(later, DiagnosisStepStatus.skipped);
      }
    }

    Future<ConnectionDiagnosis> networkFailure(DiagnosisStep step, DiagnosisVerdict verdict) async {
      onStep(step, DiagnosisStepStatus.failed);
      skipFrom(step);

      return ConnectionDiagnosis(verdict: verdict, alternative: await _findWorkingServer(otherServers));
    }

    // 0. What the engine saw in the last session to this server: a frozen
    // address, a cut after a fixed number of bytes, a session that went
    // silent. That is the network's verdict, and no probe of ours can say
    // more - every probe is another handshake to the same name, and a burst
    // of them is what a filter's "freeze" keys on.
    final engine = NetDiagnostics.recent(server.id, within: NetDiagnostics.freshWindow);
    if (engine != null && isCutVerdict(engine)) {
      onStep(DiagnosisStep.internet, DiagnosisStepStatus.ok);
      skipFrom(DiagnosisStep.internet);

      return ConnectionDiagnosis(
        verdict: DiagnosisVerdict.networkCuts,
        engine: engine,
        alternative: await _findWorkingServer(otherServers),
        nineLivesAlternative: engine.isCut ? _findNineLivesAlternative(server, otherServers) : null,
      );
    }

    // 1. Internet at all: the system's word, and only the system's.
    onStep(DiagnosisStep.internet, DiagnosisStepStatus.running);
    final netState = await NetworkStates.current();
    switch (netState) {
      case NetworkState.none || NetworkState.captivePortal:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.failed);
        skipFrom(DiagnosisStep.internet);

        // No network: another server would not help either.
        return ConnectionDiagnosis(
          verdict: netState == NetworkState.captivePortal ? DiagnosisVerdict.captivePortal : DiagnosisVerdict.noInternet,
        );
      case NetworkState.validated:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.ok);
      case NetworkState.unvalidated || NetworkState.unknown:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.skipped);
    }

    // 2. What the engine itself got from the server a moment ago.
    final engineFailure = ConnectFailures.recent(server.id, within: engineFailureWindow);
    if (engineFailure == ConnectFailure.helloReset) {
      onStep(DiagnosisStep.dns, DiagnosisStepStatus.skipped);
      onStep(DiagnosisStep.server, DiagnosisStepStatus.ok);

      return networkFailure(DiagnosisStep.tls, DiagnosisVerdict.tlsBlocked);
    }

    // 2.5. Server name -> address (ordinary DNS). If the key already uses a
    // numeric IP (or an explicit IP override was passed), no lookup is needed.
    final (keyHost, port) = ServerLatencyTester.parseAddress(server.serverData.ipAddress);
    final hostName = ip == null ? serverNameOf(keyHost) : null;
    String host = ip ?? keyHost;
    String? savedIp;
    DnsNote? dnsNote;
    var isMovedCandidate = false;

    if (hostName == null) {
      onStep(DiagnosisStep.dns, DiagnosisStepStatus.ok);
    } else {
      onStep(DiagnosisStep.dns, DiagnosisStepStatus.running);
      savedIp = await _safeLastAddress(server);
      List<InternetAddress> found;
      try {
        final resolver = _lookup ?? InternetAddress.lookup;
        found = await resolver(hostName).timeout(const Duration(seconds: 3));
      } on Object {
        found = const [];
      }
      final usable = found.where((a) => !_isNowhereAddress(a)).map((a) => a.address).toList();
      if (usable.isNotEmpty) {
        ConnectFailures.learn(hostName, [...usable, if (savedIp != null) savedIp]);
      }

      if (found.isEmpty) {
        onStep(DiagnosisStep.dns, DiagnosisStepStatus.failed);
        if (savedIp == null || savedIp.isEmpty) {
          skipFrom(DiagnosisStep.dns);

          return const ConnectionDiagnosis(verdict: DiagnosisVerdict.dnsNoSavedAddress, dnsNote: DnsNote.silent);
        }
        dnsNote = DnsNote.silent;
        host = savedIp;
      } else if (usable.isEmpty) {
        onStep(DiagnosisStep.dns, DiagnosisStepStatus.failed);
        if (savedIp == null || savedIp.isEmpty) {
          skipFrom(DiagnosisStep.dns);

          return const ConnectionDiagnosis(verdict: DiagnosisVerdict.dnsNoSavedAddress, dnsNote: DnsNote.lying);
        }
        dnsNote = DnsNote.lying;
        host = savedIp;
      } else {
        host = savedIp != null && usable.contains(savedIp) ? savedIp : usable.first;
        isMovedCandidate = savedIp != null && !usable.contains(savedIp);
        onStep(DiagnosisStep.dns, DiagnosisStepStatus.ok);
      }
    }

    // 3. TCP to the server itself: a TCP connect carries no handshake and
    // no name, and tells a refusal from silence.
    onStep(DiagnosisStep.server, DiagnosisStepStatus.running);
    final tcp = await _tcp(host, port);
    if (tcp != _ProbeOutcome.ok) {
      // Check other ports of the SAME server from the user's own keys
      // (never hardcoded ports).
      final openPortMatch = await _findOpenPortOnSameServer(server, host: host, keyHost: keyHost, closedPort: port, otherServers: otherServers);
      if (openPortMatch != null) {
        onStep(DiagnosisStep.server, DiagnosisStepStatus.failed);
        skipFrom(DiagnosisStep.server);

        return ConnectionDiagnosis(
          verdict: DiagnosisVerdict.portBlocked,
          closedPort: port,
          openPort: openPortMatch.$2,
          alternative: openPortMatch.$1,
          dnsNote: dnsNote,
        );
      }

      return networkFailure(
        DiagnosisStep.server,
        tcp == _ProbeOutcome.refused ? DiagnosisVerdict.serverRefused : DiagnosisVerdict.serverTimeout,
      );
    }
    onStep(DiagnosisStep.server, DiagnosisStepStatus.ok);

    // UDP blocked check: HTTP/3 (QUIC) key failed to connect at engine level,
    // while TCP to the same server succeeded (1 TCP probe, 0 extra TLS).
    if (server.serverData.vpnProtocol == VpnProtocol.quic &&
        dnsNote == null &&
        engineFailure == ConnectFailure.connect) {
      skipFrom(DiagnosisStep.server);

      return const ConnectionDiagnosis(verdict: DiagnosisVerdict.udpBlocked);
    }

    // 4. TLS with our SNI, to our server only. One handshake per IP.
    onStep(DiagnosisStep.tls, DiagnosisStepStatus.running);
    final sni = ServerTls.sniOf(server);
    final probe = await _probeServer(server, host, port, sni: sni);
    if (probe.clockWrong) {
      onStep(DiagnosisStep.tls, DiagnosisStepStatus.failed);
      skipFrom(DiagnosisStep.tls);

      return const ConnectionDiagnosis(verdict: DiagnosisVerdict.clockWrong);
    }
    if (probe.ownCertificate == false) {
      // If DNS returned a new IP that showed a foreign cert, try the saved IP
      // once (1 handshake on that IP): if ours answers there, DNS lied.
      if (isMovedCandidate && savedIp != null && savedIp.isNotEmpty && !ConnectFailures.isFrozen(savedIp)) {
        final fallbackProbe = await _probeServer(server, savedIp, port, sni: sni);
        if (fallbackProbe.ownCertificate == true) {
          onStep(DiagnosisStep.dns, DiagnosisStepStatus.failed);
          onStep(DiagnosisStep.tls, DiagnosisStepStatus.ok);
          onStep(DiagnosisStep.access, DiagnosisStepStatus.ok);

          return ConnectionDiagnosis(
            verdict: DiagnosisVerdict.dnsLying,
            dnsNote: DnsNote.lying,
            resolvedIp: savedIp,
            ownCertificate: true,
          );
        }
      }
      onStep(DiagnosisStep.tls, DiagnosisStepStatus.failed);
      skipFrom(DiagnosisStep.tls);

      return const ConnectionDiagnosis(verdict: DiagnosisVerdict.foreignServer, ownCertificate: false);
    }
    if (!probe.reached) {
      return networkFailure(DiagnosisStep.tls, DiagnosisVerdict.tlsBlocked);
    }

    // DNS fallback succeeded with our server's certificate!
    if (dnsNote != null && (probe.ownCertificate == true || probe.reached)) {
      onStep(DiagnosisStep.tls, DiagnosisStepStatus.ok);
      onStep(DiagnosisStep.access, DiagnosisStepStatus.ok);

      return ConnectionDiagnosis(
        verdict: dnsNote == DnsNote.silent ? DiagnosisVerdict.dnsSilent : DiagnosisVerdict.dnsLying,
        dnsNote: dnsNote,
        resolvedIp: host,
        ownCertificate: probe.ownCertificate,
      );
    }

    // Server moved cleanly to a new IP and proved its own certificate: update silently.
    if (isMovedCandidate && probe.ownCertificate == true) {
      final parsed = InternetAddress.tryParse(host);
      if (parsed != null && !_isPrivateOrFakeIp(parsed)) {
        try {
          await _saveAddress?.call(server, host);
        } on Object {
          // Saving moved address is best-effort.
        }
      }
    }

    onStep(DiagnosisStep.tls, DiagnosisStepStatus.ok);
    final auth = probe.auth;

    // 5. The path is clear - ask the server whether it takes our keys.
    onStep(DiagnosisStep.access, DiagnosisStepStatus.running);
    if (auth == _AuthOutcome.accepted) {
      onStep(DiagnosisStep.access, DiagnosisStepStatus.ok);
      if (server.serverData.vpnProtocol == VpnProtocol.quic) {
        return ConnectionDiagnosis(
          verdict: DiagnosisVerdict.udpBlocked,
          ownCertificate: probe.ownCertificate,
        );
      }

      return ConnectionDiagnosis(
        verdict: DiagnosisVerdict.trafficBlocked,
        alternative: await _findWorkingServer(otherServers),
        nineLivesAlternative: _findNineLivesAlternative(server, otherServers),
        ownCertificate: probe.ownCertificate,
      );
    }

    final diagnosis = await _checkSubscription(server, authRejected: auth == _AuthOutcome.rejected);
    onStep(
      DiagnosisStep.access,
      diagnosis.verdict == DiagnosisVerdict.keysUpdated ? DiagnosisStepStatus.ok : DiagnosisStepStatus.failed,
    );

    return ConnectionDiagnosis(
      verdict: diagnosis.verdict,
      updatedServer: diagnosis.updatedServer,
      ownCertificate: probe.ownCertificate,
    );
  }

  Future<String?> _safeLastAddress(Server server) async {
    try {
      return await _lastAddress?.call(server);
    } on Object {
      return null;
    }
  }

  /// Checks other ports from the user's own keys that point to the same
  /// server address/host, never inventing hardcoded ports.
  Future<(Server, int)?> _findOpenPortOnSameServer(
    Server current, {
    required String host,
    required String keyHost,
    required int closedPort,
    required List<Server> otherServers,
  }) async {
    final seenPorts = <int>{closedPort};
    for (final other in otherServers) {
      if (other.id == current.id || other.serverData.isP2p) continue;
      if (ConnectFailures.isFrozen(other.serverData.ipAddress)) continue;
      final (otherHost, otherPort) = ServerLatencyTester.parseAddress(other.serverData.ipAddress);
      if (seenPorts.contains(otherPort)) continue;
      final sameHost = otherHost.toLowerCase() == host.toLowerCase() || otherHost.toLowerCase() == keyHost.toLowerCase();
      if (!sameHost) continue;
      seenPorts.add(otherPort);
      if (await _tcp(host, otherPort) == _ProbeOutcome.ok) {
        return (other, otherPort);
      }
    }

    return null;
  }

  /// The IPs where servers given by name worked last time: without them a
  /// freeze of the IP does not reach the key with the name.
  Future<void> _learnAddresses(List<Server> servers) async {
    for (final server in servers) {
      final name = serverNameOf(parseHostPort(server.serverData.ipAddress).$1);
      if (name == null) continue;
      try {
        final ip = await _lastAddress?.call(server);
        if (ip != null) ConnectFailures.learn(name, [ip]);
      } on Object {
        // Without the saved address the name stands for itself.
      }
    }
  }

  Future<ConnectionDiagnosis> _checkSubscription(Server server, {required bool authRejected}) async {
    final fallback = ConnectionDiagnosis(
      verdict: authRejected ? DiagnosisVerdict.keysRejected : DiagnosisVerdict.inconclusive,
    );

    final subscriptionName = server.serverData.subscriptionName;
    if (subscriptionName == null) {
      return fallback;
    }

    final subscriptions = await _subscriptionRepository.getAllSubscriptions();
    final subscription = subscriptions.firstWhereOrNull((s) => s.name == subscriptionName);
    if (subscription == null) {
      return fallback;
    }

    final cacheKey = subscription.id ?? subscription.name;
    final recent = _recentSubscriptionChecks[cacheKey];
    final useRecent = recent != null && DateTime.now().difference(recent.$1) < _subscriptionCheckCooldown;
    final outcome = useRecent ? recent.$2 : await _refreshSubscription(subscription);

    if (!useRecent && outcome != _SubscriptionOutcome.updated) {
      _recentSubscriptionChecks[cacheKey] = (DateTime.now(), outcome);
    }

    switch (outcome) {
      case _SubscriptionOutcome.notFound:
        return const ConnectionDiagnosis(verdict: DiagnosisVerdict.accessEnded);
      case _SubscriptionOutcome.unchanged:
      case _SubscriptionOutcome.failed:
        return fallback;
      case _SubscriptionOutcome.updated:
        break;
    }

    final refreshed = await _serverRepository.getServerById(id: server.id);
    if (refreshed == null) {
      return fallback;
    }

    final before = server.serverData;
    final after = refreshed.serverData;
    final changed =
        before.username != after.username ||
        before.password != after.password ||
        before.ipAddress != after.ipAddress ||
        before.domain != after.domain ||
        before.customSni != after.customSni;

    return changed ? ConnectionDiagnosis(verdict: DiagnosisVerdict.keysUpdated, updatedServer: refreshed) : fallback;
  }

  /// Refreshes the subscription. [_SubscriptionOutcome.updated] only means
  /// the fetch worked - whether *this* server's credentials changed is
  /// decided by the caller.
  Future<_SubscriptionOutcome> _refreshSubscription(SubscriptionData subscription) async {
    try {
      await _subscriptionRepository.refresh(subscription: subscription);

      return _SubscriptionOutcome.updated;
    } on SubscriptionFetchException catch (e) {
      return e.statusCode == 404 ? _SubscriptionOutcome.notFound : _SubscriptionOutcome.failed;
    } catch (_) {
      return _SubscriptionOutcome.failed;
    }
  }

  /// Diagnosis for a Home (P2P) server: zero TCP/TLS probes, only system
  /// network state and engine failure/diagnostic codes.
  Future<ConnectionDiagnosis> _runP2p(
    Server server, {
    required void Function(DiagnosisStep step, DiagnosisStepStatus status) onStep,
  }) async {
    void skipFrom(DiagnosisStep step) {
      for (final later in DiagnosisStep.values.where((s) => s.index > step.index)) {
        onStep(later, DiagnosisStepStatus.skipped);
      }
    }

    onStep(DiagnosisStep.internet, DiagnosisStepStatus.running);
    final network = await NetworkStates.current();
    switch (network) {
      case NetworkState.none || NetworkState.captivePortal:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.failed);
        skipFrom(DiagnosisStep.internet);

        return ConnectionDiagnosis(
          verdict: network == NetworkState.captivePortal ? DiagnosisVerdict.captivePortal : DiagnosisVerdict.noInternet,
        );
      case NetworkState.validated:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.ok);
      case NetworkState.unvalidated || NetworkState.unknown:
        onStep(DiagnosisStep.internet, DiagnosisStepStatus.skipped);
    }

    final engine = NetDiagnostics.recent(server.id, within: NetDiagnostics.freshWindow);
    if (engine != null && isCutVerdict(engine)) {
      skipFrom(DiagnosisStep.internet);

      return ConnectionDiagnosis(verdict: DiagnosisVerdict.networkCuts, engine: engine);
    }

    final failure = ConnectFailures.recent(server.id, within: engineFailureWindow);
    if (failure != null) {
      final verdict = switch (failure) {
        ConnectFailure.p2pOffline => DiagnosisVerdict.p2pOffline,
        ConnectFailure.p2pNoService => DiagnosisVerdict.p2pNoService,
        ConnectFailure.p2pNoPath => DiagnosisVerdict.p2pNoPath,
        ConnectFailure.p2pNoAnswer => DiagnosisVerdict.p2pNoAnswer,
        ConnectFailure.helloReset => DiagnosisVerdict.tlsBlocked,
        ConnectFailure.helloNoAnswer => DiagnosisVerdict.addressFrozen,
        _ => DiagnosisVerdict.inconclusive,
      };
      onStep(DiagnosisStep.dns, DiagnosisStepStatus.skipped);
      onStep(DiagnosisStep.server, DiagnosisStepStatus.failed);
      skipFrom(DiagnosisStep.server);

      return ConnectionDiagnosis(verdict: verdict, engineFailure: failure);
    }

    skipFrom(DiagnosisStep.internet);

    return const ConnectionDiagnosis(verdict: DiagnosisVerdict.inconclusive);
  }

  /// First of [servers] that accepts a TCP connection right now (probed
  /// in parallel, one connect each), in their original order. No TLS: a
  /// handshake carries the name, and these servers are not the ones the
  /// person is connecting to. A frozen address or Home (P2P) server is never
  /// touched.
  Future<Server?> _findWorkingServer(List<Server> servers) async {
    final candidates = servers
        .where((server) => !server.serverData.isP2p && !ConnectFailures.isFrozen(server.serverData.ipAddress))
        .toList();
    final results = await Future.wait(
      candidates.map((candidate) async {
        final (host, port) = ServerLatencyTester.parseAddress(candidate.serverData.ipAddress);

        return await _tcp(host, port) == _ProbeOutcome.ok;
      }),
    );

    return candidates.whereIndexed((index, _) => results[index]).firstOrNull;
  }

  /// Whether the device clock explains a certificate our own server showed:
  /// [now] is before the certificate's start or after its end. Our
  /// certificates are renewed well before they end, so outside the window
  /// it is the clock, not the certificate.
  @visibleForTesting
  static bool clockOutside({required DateTime notBefore, required DateTime notAfter, required DateTime now}) =>
      now.isBefore(notBefore) || now.isAfter(notAfter);

  static bool _clockWrongFor(X509Certificate certificate) => clockOutside(
    notBefore: certificate.startValidity,
    notAfter: certificate.endValidity,
    now: DateTime.now(),
  );

  Future<_ProbeOutcome> _tcp(String host, int port) async {
    final pinned = await PhysicalNet.probeTcp(host, port, timeout: _tcpTimeout);
    if (pinned != null) {
      return switch (pinned) {
        'ok' => _ProbeOutcome.ok,
        'timeout' => _ProbeOutcome.timeout,
        'refused' => _ProbeOutcome.refused,
        _ => _ProbeOutcome.failed,
      };
    }

    try {
      final socket = await Socket.connect(host, port, timeout: _tcpTimeout);
      socket.destroy();

      return _ProbeOutcome.ok;
    } on SocketException catch (e) {
      final code = e.osError?.errorCode;
      final message = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();

      // ECONNREFUSED: 111 on Linux/Android.
      if (code == 111 || message.contains('refused')) {
        return _ProbeOutcome.refused;
      }
      if (message.contains('timed out')) {
        return _ProbeOutcome.timeout;
      }

      return _ProbeOutcome.failed;
    } catch (_) {
      return _ProbeOutcome.failed;
    }
  }

  /// Whether a TLS handshake with [sni] got an answer from the server.
  ///
  /// Certificates aren't judged here (nothing secret is sent), and a TLS
  /// alert still counts as "reached it". What DPI does is reset/close the
  /// connection mid-handshake ("Connection terminated during handshake" -
  /// also a [HandshakeException], so only alerts count) or silently drop it
  /// (timeout).
  Future<_ServerProbe> _tls(String host, int port, {required String sni}) async {
    Socket? socket;
    var clockWrong = false;
    try {
      socket = await PhysicalNet.connect(host, port, timeout: _tcpTimeout);
      final secure = await SecureSocket.secure(
        socket,
        host: sni,
        onBadCertificate: (certificate) {
          clockWrong = _clockWrongFor(certificate);

          return true;
        },
        supportedProtocols: _tunnelAlpn,
      ).timeout(_tlsTimeout);
      final certificate = secure.peerCertificate;
      if (certificate != null && _clockWrongFor(certificate)) {
        clockWrong = true;
      }
      secure.destroy();

      return _ServerProbe(reached: true, clockWrong: clockWrong);
    } on HandshakeException catch (e) {
      final alert = '${e.message} ${e.osError?.message ?? ''}'.toUpperCase().contains('ALERT');

      return _ServerProbe(reached: alert, clockWrong: clockWrong);
    } catch (_) {
      return _ServerProbe(reached: false, clockWrong: clockWrong);
    } finally {
      socket?.destroy();
    }
  }

  /// Whether [certificate] names [domain], by its text: the handshake checked
  /// another name (the key's own SNI), so its verdict is not about [domain].
  static bool _names(X509Certificate certificate, String domain) {
    final text = latin1.decode(certificate.der).toLowerCase();
    final dot = domain.indexOf('.');

    return text.contains(domain.toLowerCase()) || dot > 0 && text.contains('*${domain.substring(dot).toLowerCase()}');
  }

  /// TLS to the server and, on the same connection, whether it accepts our
  /// credentials: one handshake to its address, whatever comes out of it
  /// (see [_probeCooldown] for why that matters).
  ///
  /// The credential check is a CONNECT with Basic proxy auth over the protocol
  /// the server chose, the same way the VPN client authenticates; any status
  /// outside [_authRejectedCodes] means the auth itself passed. Credentials
  /// only ever go to a *verified* peer (see [ServerTls] - the same trust the
  /// VPN engine uses), so a TLS-intercepting middlebox, e.g. one holding the
  /// Russian Ministry root, can't harvest them.
  ///
  /// "Reached" = the server answered the handshake (a TLS alert counts too).
  /// A silent timeout or a connection closed mid-handshake is a filter: both
  /// tunnel protocols were offered, so the server had no reason to drop it.
  Future<_ServerProbe> _probeServer(Server server, String host, int port, {required String sni}) async {
    final context = await ServerTls.contextFor(server, trustUserCas: _trustUserCas);
    if (context == null) {
      return _tls(host, port, sni: sni);
    }

    Socket? socket;
    SecureSocket? secure;
    X509Certificate? refused;
    try {
      socket = await PhysicalNet.connect(host, port, timeout: _tcpTimeout);
      secure = await SecureSocket.secure(
        socket,
        host: sni,
        context: context,
        // Called only when verification failed; the answer stays "no".
        onBadCertificate: (certificate) {
          refused = certificate;

          return false;
        },
        supportedProtocols: _tunnelAlpn,
      ).timeout(_tlsTimeout);
    } on HandshakeException catch (e) {
      socket?.destroy();
      final certificate = refused;
      if (certificate != null) {
        final clockWrong = _clockWrongFor(certificate);
        final domain = server.serverData.domain;
        final unclear = clockWrong || sni != domain && _names(certificate, domain);

        return _ServerProbe(reached: true, clockWrong: clockWrong, ownCertificate: unclear ? null : false);
      }
      final message = '${e.message} ${e.osError?.message ?? ''}'.toUpperCase();

      return _ServerProbe(reached: message.contains('ALERT') || message.contains('CERTIFICATE'));
    } catch (_) {
      socket?.destroy();

      return const _ServerProbe(reached: false);
    }

    try {
      final credentials = base64.encode(utf8.encode('${server.serverData.username}:${server.serverData.password}'));
      final status = await _connectStatus(secure, credentials).timeout(_tlsTimeout);

      return _ServerProbe(
        reached: true,
        auth: switch (status) {
          null => _AuthOutcome.unknown,
          final code when _authRejectedCodes.contains(code) => _AuthOutcome.rejected,
          _ => _AuthOutcome.accepted,
        },
        ownCertificate: true,
      );
    } catch (_) {
      return const _ServerProbe(reached: true, ownCertificate: true);
    } finally {
      secure.destroy();
      socket.destroy();
    }
  }

  Future<int?> _connectStatus(SecureSocket secure, String credentials) async {
    if (secure.selectedProtocol == 'h2') {
      secure.add(H2ConnectProbe.request(target: _authProbeTarget, credentials: credentials));
      await secure.flush();

      return H2ConnectProbe.statusFrom(secure);
    }
    secure.write(
      'CONNECT $_authProbeTarget HTTP/1.1\r\n'
      'Host: $_authProbeTarget\r\n'
      'Proxy-Authorization: Basic $credentials\r\n'
      '\r\n',
    );
    await secure.flush();
    final statusLine = await utf8.decoder.bind(secure).transform(const LineSplitter()).first;

    return int.tryParse(statusLine.split(' ').elementAtOrNull(1) ?? '');
  }
}
