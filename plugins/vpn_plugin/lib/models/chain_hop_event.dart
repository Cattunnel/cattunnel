import 'package:flutter/foundation.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/platform_api.g.dart';

/// State change of one hop in a two-hop VPN chain.
///
/// [hop] is `1` for the first hop (closest to this device, no TUN) and `2` for
/// the second/exit hop (holds the TUN).
@immutable
final class ChainHopState {
  static const int firstHop = 1;
  static const int secondHop = 2;

  final int hop;
  final VpnManagerState state;

  const ChainHopState({
    required this.hop,
    required this.state,
  });

  /// Parses the native `{"hop": int, "state": int}` map, or null if not one.
  static ChainHopState? fromRaw(Object? raw) {
    if (raw is! Map) return null;
    final hop = raw['hop'];
    final state = raw['state'];
    if (hop is! int || (hop != firstHop && hop != secondHop)) return null;
    if (state is! int || state < 0 || state >= VpnManagerState.values.length) return null;
    return ChainHopState(hop: hop, state: VpnManagerState.values[state]);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is ChainHopState && other.hop == hop && other.state == state;

  @override
  int get hashCode => Object.hash(hop, state);

  @override
  String toString() => 'ChainHopState(hop: $hop, state: $state)';
}

/// Connection failure reported by one hop in a two-hop VPN chain.
///
/// Emitted right before the [ChainHopState] transition it explains, so the UI
/// can tell which hop failed (e.g. hop 1 connected, hop 2 timed out).
@immutable
final class ChainHopFailure {
  static const int firstHop = 1;
  static const int secondHop = 2;

  final int hop;
  final ConnectFailure failure;

  const ChainHopFailure({
    required this.hop,
    required this.failure,
  });

  /// Parses the native `{"hop": int, "failure": String}` map, or null if not one.
  static ChainHopFailure? fromRaw(Object? raw) {
    if (raw is! Map) return null;
    final hop = raw['hop'];
    if (hop is! int || (hop != firstHop && hop != secondHop)) return null;
    final failure = ConnectFailure.fromValue(raw['failure']);
    if (failure == null) return null;
    return ChainHopFailure(hop: hop, failure: failure);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is ChainHopFailure && other.hop == hop && other.failure == failure;

  @override
  int get hashCode => Object.hash(hop, failure);

  @override
  String toString() => 'ChainHopFailure(hop: $hop, failure: $failure)';
}
