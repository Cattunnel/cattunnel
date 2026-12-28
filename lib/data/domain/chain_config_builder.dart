import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:trusttunnel/common/utils/host_port.dart';
import 'package:trusttunnel/data/domain/chain_hop_eligibility.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:vpn_plugin/domain/rotation_addresses.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/configuration_log_level.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/outbound_socks.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

/// Ephemeral loopback SOCKS5 listener parameters shared between hop 1 and hop 2
/// for a single chain launch. Credentials are masked in [toString].
@immutable
final class ChainProxyCredentials {
  final int port;
  final String username;
  final String password;

  const ChainProxyCredentials({
    required this.port,
    required this.username,
    required this.password,
  });

  String get address => '127.0.0.1:$port';

  @override
  bool operator ==(Object other) =>
      other is ChainProxyCredentials &&
      other.port == port &&
      other.username == username &&
      other.password == password;

  @override
  int get hashCode => Object.hash(port, username, password);

  @override
  String toString() => 'ChainProxyCredentials(address: $address, username: ***, password: ***)';
}

/// Pair of engine configurations for a 2-hop chain.
@immutable
final class ChainConfigs {
  final Configuration firstHop;
  final Configuration secondHop;
  final ChainProxyCredentials proxy;

  const ChainConfigs({
    required this.firstHop,
    required this.secondHop,
    required this.proxy,
  });

  @override
  String toString() => 'ChainConfigs(firstHop: ${firstHop.endpoint.name}, secondHop: ${secondHop.endpoint.name})';
}

/// Builds the engine configurations of both hops of a chain:
///
/// - **Hop 1**: `killswitch_enabled = true`, `vpn_mode = "general"`, no
///   exclusions, `[listener.socks]` on `127.0.0.1:<random port>` with one-time
///   credentials (never logged), no TUN.
/// - **Hop 2**: `[outbound_socks5]` pointing to hop 1's listener with
///   `first_hop_addresses` (including all rotation / P2P IPs of hop 1),
///   `killswitch_enabled = true`, anti-DPI stripped (without mutating the
///   stored key), `skip_verification = false`, padding stripped if
///   `secondHopPadOff` is true, and all routing/exclusions/per-app split on
///   hop 2 only.
abstract final class ChainConfigBuilder {
  static const _minPort = 10000;
  static const _portSpan = 55000; // 10000..64999
  static const _secretBytes = 16;

  static final _secureRandom = Random.secure();

  /// Generates a random loopback port and one-time SOCKS5 username & password.
  static ChainProxyCredentials generateProxyCredentials({Random? random, int? port}) {
    final rng = random ?? _secureRandom;
    final chosenPort = port ?? (_minPort + rng.nextInt(_portSpan));
    if (chosenPort < 1 || chosenPort > 65535) {
      throw ArgumentError.value(chosenPort, 'port', 'Port must be 1..65535');
    }

    return ChainProxyCredentials(
      port: chosenPort,
      username: _randomToken(rng),
      password: _randomToken(rng),
    );
  }

  static String _randomToken(Random rng) {
    final bytes = List<int>.generate(_secretBytes, (_) => rng.nextInt(256));

    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// Collects all IP literals (without ports or IPv6 brackets) that hop 1 may
  /// connect to, so hop 2's TUN excludes them via `first_hop_addresses`.
  static List<String> collectFirstHopAddresses(
    ServerData firstServer, {
    String lastKnownAddress = '',
    Iterable<String> extraResolvedIps = const [],
    bool firstHopIsRetry = false,
  }) {
    final ips = <String>[];
    final seen = <String>{};

    void addHostPort(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final (host, _) = parseHostPort(trimmed);
      final parsed = InternetAddress.tryParse(host);
      if (parsed != null && seen.add(parsed.address)) {
        ips.add(parsed.address);
      }
    }

    addHostPort(firstServer.ipAddress);
    addHostPort(lastKnownAddress);

    if (firstServer.rotationEnabled && firstServer.rotationAddresses.isNotEmpty) {
      final primary = firstServer.ipAddress.isEmpty ? const <String>[] : [firstServer.ipAddress];
      for (final entry in RotationAddresses.entriesOf(firstServer.rotationAddresses, primary)) {
        addHostPort(entry.address);
      }
    }

    if (firstServer.p2p case final p2p?) {
      for (final service in p2p.services) {
        addHostPort(service);
      }
      for (final known in p2p.effectiveKnownAddresses(isRetry: firstHopIsRetry)) {
        addHostPort(known);
      }
    }

    for (final rawIp in extraResolvedIps) {
      addHostPort(rawIp);
    }

    return ips;
  }

  /// Builds the pair of engine configurations for [firstServer] -> [secondServer].
  ///
  /// [firstEndpoint] and [secondEndpoint] are the prepared endpoints (with
  /// resolved CA certificates, TLS profiles, etc.). [secondTun] and
  /// [secondVpnMode] carry the routing profile, excluded routes, and per-app
  /// split for hop 2 only.
  ///
  /// Throws [ArgumentError] if [secondServer] is ineligible as hop 2.
  static ChainConfigs build({
    required Server firstServer,
    required Server secondServer,
    required Endpoint firstEndpoint,
    required Endpoint secondEndpoint,
    required VpnMode secondVpnMode,
    required Tun secondTun,
    required bool secondHopPadOff,
    ConfigurationLogLevel logLevel = ConfigurationLogLevel.debug,
    bool postQuantumGroupEnabled = true,
    String firstLastKnownAddress = '',
    Iterable<String> firstExtraResolvedIps = const [],
    bool firstHopIsRetry = false,
    Random? random,
    int? socksPort,
  }) {
    final issue = ChainHopEligibility.secondHopIssue(first: firstServer, candidate: secondServer);
    if (issue != null) {
      throw ArgumentError('Ineligible second hop (${secondServer.serverData.name}): ${issue.name}');
    }

    final proxy = generateProxyCredentials(random: random, port: socksPort);
    final firstHopAddresses = collectFirstHopAddresses(
      firstServer.serverData,
      lastKnownAddress: firstLastKnownAddress,
      extraResolvedIps: firstExtraResolvedIps,
      firstHopIsRetry: firstHopIsRetry,
    );

    final hop1Endpoint = _copyEndpoint(
      firstEndpoint,
      exclusions: const [],
    );

    final hop2Endpoint = _copyEndpoint(
      secondEndpoint,
      antiDpi: false,
      antiDpiMode: 0,
      antiDpiDesync: '',
      skipVerification: false,
      cattailEnabled: false,
      clearP2p: true,
      h2PaddingFrames: secondHopPadOff ? 0 : secondEndpoint.h2PaddingFrames,
      xhttpPadFrames: secondHopPadOff ? 0 : secondEndpoint.xhttpPadFrames,
      tuning: secondHopPadOff
          ? secondEndpoint.tuning.copyWith(
              padMode: PadMode.off,
              padScheme: '',
              padSchemeCleared: true,
              xhttpTlsPad: false,
            )
          : secondEndpoint.tuning,
    );

    final firstHop = Configuration(
      logLevel: logLevel,
      vpnMode: VpnMode.general,
      endpoint: hop1Endpoint,
      tun: const Tun(),
      socks: Socks(
        address: proxy.address,
        username: proxy.username,
        password: proxy.password,
      ),
      postQuantumGroupEnabled: postQuantumGroupEnabled,
      listensOnSocks: true,
    );

    final secondHop = Configuration(
      logLevel: logLevel,
      vpnMode: secondVpnMode,
      endpoint: hop2Endpoint,
      tun: secondTun,
      socks: const Socks(),
      postQuantumGroupEnabled: postQuantumGroupEnabled,
      outboundSocks: OutboundSocks(
        address: proxy.address,
        username: proxy.username,
        password: proxy.password,
        firstHopAddresses: firstHopAddresses,
      ),
    );

    return ChainConfigs(firstHop: firstHop, secondHop: secondHop, proxy: proxy);
  }

  static Endpoint _copyEndpoint(
    Endpoint source, {
    List<String>? exclusions,
    bool? antiDpi,
    int? antiDpiMode,
    String? antiDpiDesync,
    bool? skipVerification,
    bool? cattailEnabled,
    bool clearP2p = false,
    int? h2PaddingFrames,
    int? xhttpPadFrames,
    TransportTuning? tuning,
  }) => Endpoint(
    name: source.name,
    hostName: source.hostName,
    addresses: source.addresses,
    lastKnownAddress: source.lastKnownAddress,
    p2p: clearP2p ? null : source.p2p,
    dnsUpStreams: source.dnsUpStreams,
    exclusions: exclusions ?? source.exclusions,
    username: source.username,
    password: source.password,
    clientRandom: source.clientRandom,
    certificate: source.certificate,
    customSni: source.customSni,
    upStreamProtocol: source.upStreamProtocol,
    upStreamFallbackProtocol: source.upStreamFallbackProtocol,
    antiDpi: antiDpi ?? source.antiDpi,
    antiDpiMode: antiDpiMode ?? source.antiDpiMode,
    tlsProfile: source.tlsProfile,
    clientRandomAuthKey: source.clientRandomAuthKey,
    antiDpiDesync: antiDpiDesync ?? source.antiDpiDesync,
    h2PaddingFrames: h2PaddingFrames ?? source.h2PaddingFrames,
    h2PaddingFramesMin: source.h2PaddingFramesMin,
    h2PaddingPerStream: source.h2PaddingPerStream,
    h2PaddingMinBytes: source.h2PaddingMinBytes,
    h2PaddingMaxBytes: source.h2PaddingMaxBytes,
    h2PaddingStreamBytes: source.h2PaddingStreamBytes,
    h2PaddingSessionBytes: source.h2PaddingSessionBytes,
    keepaliveIntervalSecs: source.keepaliveIntervalSecs,
    keepaliveSignal: source.keepaliveSignal,
    sessionLifetimeSecs: source.sessionLifetimeSecs,
    xhttpEnabled: source.xhttpEnabled,
    xhttpPath: source.xhttpPath,
    xhttpServerKey: source.xhttpServerKey,
    xhttpPadFrames: xhttpPadFrames ?? source.xhttpPadFrames,
    xhttpPadMinBytes: source.xhttpPadMinBytes,
    xhttpPadMaxBytes: source.xhttpPadMaxBytes,
    xhttpPadBudget: source.xhttpPadBudget,
    sniPool: source.sniPool,
    rotationAddresses: source.rotationAddresses,
    rotationEnabled: source.rotationEnabled,
    rotationMinSecs: source.rotationMinSecs,
    rotationMaxSecs: source.rotationMaxSecs,
    cattailEnabled: cattailEnabled ?? source.cattailEnabled,
    cattailPorts: source.cattailPorts,
    cattailKey: source.cattailKey,
    cattailPattern: source.cattailPattern,
    cattailMaxBurstBytes: source.cattailMaxBurstBytes,
    tuning: tuning ?? source.tuning,
    blockQuic: source.blockQuic,
    ruExit: source.ruExit,
    hasIpv6: source.hasIpv6,
    skipVerification: skipVerification ?? source.skipVerification,
  );
}
