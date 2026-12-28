import 'package:flutter/foundation.dart';

/// The SOCKS5 proxy the engine goes to its server through (engine
/// `[outbound_socks5]`). In a chain that is the listener of the first server's
/// engine.
@immutable
final class OutboundSocks {
  /// "host:port".
  final String address;
  final String username;
  final String password;

  /// The IPs the proxy itself connects to, without ports. They must stay out
  /// of the tunnel, or the first connection would go into itself.
  final List<String> firstHopAddresses;

  const OutboundSocks({
    required this.address,
    required this.firstHopAddresses,
    this.username = '',
    this.password = '',
  });

  @override
  bool operator ==(Object other) =>
      other is OutboundSocks &&
      other.address == address &&
      other.username == username &&
      other.password == password &&
      listEquals(other.firstHopAddresses, firstHopAddresses);

  @override
  int get hashCode => Object.hash(address, username, password, Object.hashAll(firstHopAddresses));

  @override
  String toString() => 'OutboundSocks(address: $address, username: ***, password: ***)';
}
