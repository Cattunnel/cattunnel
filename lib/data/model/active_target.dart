import 'package:flutter/foundation.dart';
import 'package:trusttunnel/data/domain/chain_hop_eligibility.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';

/// Shared representation of "what to connect" for the main screen,
/// auto-connect on launch, Quick Settings tile, tray menu, and Doctor.
@immutable
sealed class ActiveTarget {
  const ActiveTarget();

  /// User-visible title for the main screen, tray, and notifications.
  String get displayName;

  /// Stable identifier encoding the kind and row id (`server:<id>` or `chain:<id>`).
  String get targetKey;

  /// Whether kill switch is mandatory and cannot be disabled.
  bool get requiresKillSwitch => false;

  /// Whether automatic failover to another server is permitted.
  bool get allowsAutoFailover => false;

  /// Whether Doctor may send direct TCP/TLS probes to this target's endpoint.
  bool get allowsDirectProbes => true;
}

/// A regular VPN server.
@immutable
final class OrdinaryServerTarget extends ActiveTarget {
  final Server server;

  const OrdinaryServerTarget(this.server);

  @override
  String get displayName => server.serverData.name;

  @override
  String get targetKey => 'server:${server.id}';

  @override
  bool get allowsAutoFailover => true;

  @override
  bool operator ==(Object other) => other is OrdinaryServerTarget && other.server == server;

  @override
  int get hashCode => Object.hash(OrdinaryServerTarget, server);

  @override
  String toString() => 'OrdinaryServerTarget(id: ${server.id}, name: ${server.serverData.name})';
}

/// A Home (P2P) server reached directly via introducing services or known addresses.
@immutable
final class HomeServerTarget extends ActiveTarget {
  final Server server;

  const HomeServerTarget(this.server);

  ServerP2pData get p2p => server.serverData.p2p!;

  @override
  String get displayName => server.serverData.name;

  @override
  String get targetKey => 'server:${server.id}';

  @override
  bool get allowsAutoFailover => false;

  @override
  bool get allowsDirectProbes => false;

  @override
  bool operator ==(Object other) => other is HomeServerTarget && other.server == server;

  @override
  int get hashCode => Object.hash(HomeServerTarget, server);

  @override
  String toString() => 'HomeServerTarget(id: ${server.id}, name: ${server.serverData.name})';
}

/// A chain of two servers (`firstServer` -> `secondServer`).
@immutable
final class ChainTarget extends ActiveTarget {
  final Chain chain;

  /// Resolved first hop server, or `null` if deleted.
  final Server? firstServer;

  /// Resolved second hop server, or `null` if deleted.
  final Server? secondServer;

  const ChainTarget({
    required this.chain,
    required this.firstServer,
    required this.secondServer,
  });

  bool get secondHopPadOff => chain.secondHop?.padOff ?? false;

  ChainSecondHopIneligibility? get secondHopIssue =>
      ChainHopEligibility.secondHopIssue(first: firstServer, candidate: secondServer);

  /// Whether both servers exist and the second hop satisfies eligibility rules.
  bool get isReady => firstServer != null && secondServer != null && secondHopIssue == null;

  /// Name of the first missing server in the chain, if any.
  String? get missingServerName {
    if (firstServer == null) return chain.firstHop?.serverName;
    if (secondServer == null) return chain.secondHop?.serverName;

    return null;
  }

  String get firstHopDisplayName => firstServer?.serverData.name ?? chain.firstHop?.serverName ?? '';

  String get secondHopDisplayName => secondServer?.serverData.name ?? chain.secondHop?.serverName ?? '';

  @override
  String get displayName => chain.name;

  @override
  String get targetKey => 'chain:${chain.id}';

  @override
  bool get requiresKillSwitch => true;

  @override
  bool get allowsAutoFailover => false;

  @override
  bool get allowsDirectProbes => false;

  @override
  bool operator ==(Object other) =>
      other is ChainTarget &&
      other.chain == chain &&
      other.firstServer == firstServer &&
      other.secondServer == secondServer;

  @override
  int get hashCode => Object.hash(ChainTarget, chain, firstServer, secondServer);

  @override
  String toString() =>
      'ChainTarget(id: ${chain.id}, name: ${chain.name}, '
      'firstId: ${firstServer?.id}, secondId: ${secondServer?.id})';
}
