import 'package:flutter/foundation.dart';

/// One hop inside a [Chain].
///
/// When the referenced server is deleted (manually or by a subscription sync),
/// [serverId] becomes `null` while [serverName] is kept so the UI can explain
/// which server is missing.
@immutable
class ChainHop {
  /// 0-based order of the hop (0 = first server, 1 = second server).
  final int position;

  /// Referenced server id, or `null` if that server was deleted.
  final String? serverId;

  /// Persisted display name of the server at the time the chain was saved.
  final String serverName;

  /// Whether padding is turned off for this hop (applicable to hop 2).
  final bool padOff;

  const ChainHop({
    required this.position,
    required this.serverId,
    required this.serverName,
    this.padOff = false,
  });

  bool get isServerMissing => serverId == null;

  ChainHop copyWith({
    int? position,
    String? serverId,
    bool clearServerId = false,
    String? serverName,
    bool? padOff,
  }) => ChainHop(
    position: position ?? this.position,
    serverId: clearServerId ? null : (serverId ?? this.serverId),
    serverName: serverName ?? this.serverName,
    padOff: padOff ?? this.padOff,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ChainHop &&
        other.position == position &&
        other.serverId == serverId &&
        other.serverName == serverName &&
        other.padOff == padOff;
  }

  @override
  int get hashCode => Object.hash(position, serverId, serverName, padOff);

  @override
  String toString() =>
      'ChainHop(position: $position, serverId: $serverId, serverName: $serverName, padOff: $padOff)';
}

/// Unsaved chain payload for create/update operations.
@immutable
class ChainData {
  final String name;
  final List<ChainHop> hops;
  final int position;
  final bool selected;

  const ChainData({
    required this.name,
    required this.hops,
    this.position = 0,
    this.selected = false,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ChainData &&
        other.name == name &&
        other.position == position &&
        other.selected == selected &&
        listEquals(other.hops, hops);
  }

  @override
  int get hashCode => Object.hash(name, position, selected, Object.hashAll(hops));

  @override
  String toString() => 'ChainData(name: $name, position: $position, selected: $selected, hops: $hops)';
}

/// A saved chain of servers (two servers in 1.6; DB schema supports N hops).
@immutable
class Chain {
  final String id;
  final String name;
  final bool selected;
  final int position;
  final List<ChainHop> hops;

  const Chain({
    required this.id,
    required this.name,
    required this.hops,
    this.selected = false,
    this.position = 0,
  });

  ChainHop? get firstHop => hops.isNotEmpty ? hops[0] : null;

  ChainHop? get secondHop => hops.length >= 2 ? hops[1] : null;

  bool get hasMissingServer => hops.any((hop) => hop.isServerMissing);

  ChainHop? get missingHop {
    for (final hop in hops) {
      if (hop.isServerMissing) return hop;
    }

    return null;
  }

  Chain copyWith({
    String? id,
    String? name,
    bool? selected,
    int? position,
    List<ChainHop>? hops,
  }) => Chain(
    id: id ?? this.id,
    name: name ?? this.name,
    selected: selected ?? this.selected,
    position: position ?? this.position,
    hops: hops ?? this.hops,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is Chain &&
        other.id == id &&
        other.name == name &&
        other.selected == selected &&
        other.position == position &&
        listEquals(other.hops, hops);
  }

  @override
  int get hashCode => Object.hash(id, name, selected, position, Object.hashAll(hops));

  @override
  String toString() => 'Chain(id: $id, name: $name, selected: $selected, position: $position, hops: $hops)';
}
