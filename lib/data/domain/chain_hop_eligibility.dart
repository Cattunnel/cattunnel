import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';

/// Why a server cannot be placed as the second hop of a chain.
enum ChainSecondHopIneligibility {
  /// The referenced server was deleted.
  serverMissing,

  /// The server is already selected as the first hop.
  sameAsFirst,

  /// The key uses HTTP/3 (QUIC), which the engine forbids over SOCKS5.
  http3,

  /// CatTail is enabled in this key, which the engine forbids for hop 2.
  catTail,

  /// A Home (P2P) server can only be the first hop, never the second.
  p2pOnlyFirst,
}

/// Rules governing which servers can occupy the first and second hop of a chain.
abstract final class ChainHopEligibility {
  /// Any existing server (including Home P2P, HTTP/3, CatTail) can be hop 1.
  static bool canBeFirstHop(Server? candidate) => candidate != null;

  /// Returns why [candidate] cannot be the second hop after [first], or `null`
  /// if it is eligible.
  static ChainSecondHopIneligibility? secondHopIssue({
    required Server? first,
    required Server? candidate,
  }) {
    if (candidate == null) return ChainSecondHopIneligibility.serverMissing;
    if (first != null && candidate.id == first.id) {
      return ChainSecondHopIneligibility.sameAsFirst;
    }
    final data = candidate.serverData;
    if (data.isP2p) return ChainSecondHopIneligibility.p2pOnlyFirst;
    if (data.vpnProtocol == VpnProtocol.quic) {
      return ChainSecondHopIneligibility.http3;
    }
    if (data.cattailEnabled) return ChainSecondHopIneligibility.catTail;

    return null;
  }

  /// Whether [candidate] can be placed as hop 2 after [first].
  static bool canBeSecondHop({
    required Server? first,
    required Server? candidate,
  }) => secondHopIssue(first: first, candidate: candidate) == null;
}
