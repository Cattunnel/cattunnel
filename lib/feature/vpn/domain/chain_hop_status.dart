import 'package:flutter/foundation.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';

/// Live per-hop progress and failure state for an active two-hop chain.
@immutable
final class ChainHopStatus {
  final String chainId;
  final VpnState? hop1State;
  final VpnState? hop2State;
  final ChainHopFailure? lastFailure;

  const ChainHopStatus({
    required this.chainId,
    this.hop1State,
    this.hop2State,
    this.lastFailure,
  });

  ChainHopStatus copyWith({
    VpnState? hop1State,
    VpnState? hop2State,
    ChainHopFailure? lastFailure,
    bool clearFailure = false,
  }) => ChainHopStatus(
    chainId: chainId,
    hop1State: hop1State ?? this.hop1State,
    hop2State: hop2State ?? this.hop2State,
    lastFailure: clearFailure ? null : (lastFailure ?? this.lastFailure),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChainHopStatus &&
          other.chainId == chainId &&
          other.hop1State == hop1State &&
          other.hop2State == hop2State &&
          other.lastFailure == lastFailure;

  @override
  int get hashCode => Object.hash(chainId, hop1State, hop2State, lastFailure);
}
