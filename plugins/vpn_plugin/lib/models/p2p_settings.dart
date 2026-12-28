import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:vpn_plugin/domain/cattail_settings.dart';

/// How to reach a home server directly (engine `[endpoint.p2p]`): the key it
/// shares with this device, the services that introduce the two, and the
/// addresses to try without them.
@immutable
final class P2pSettings {
  /// The engine's `VPN_P2P_SERVICES_MAX` and `VPN_P2P_KNOWN_MAX`.
  static const maxServices = 4;
  static const maxKnown = 4;

  /// Base64 of 32 bytes. A secret.
  final String key;

  /// Whether the packets are masked; the home must have the same value.
  final bool mask;

  /// The introducing services, "IP:port".
  final List<String> rendezvous;

  /// The addresses of the home itself, "IP:port". Private: not for logs.
  final List<String> knownAddresses;

  /// Whether every service has its own key. A home whose settings hold a list
  /// of services does, a home with a single string does not.
  final bool serviceKeys;

  const P2pSettings({
    required this.key,
    this.mask = true,
    this.rendezvous = const [],
    this.knownAddresses = const [],
    this.serviceKeys = true,
  });

  /// The rules of the engine: a config that breaks them does not start.
  bool get isValid =>
      CattailSettings.isValidKey(key) &&
      rendezvous.length + knownAddresses.length > 0 &&
      _isAddressList(rendezvous, serviceKeys ? maxServices : 1) &&
      _isAddressList(knownAddresses, maxKnown);

  static bool _isAddressList(List<String> addresses, int max) =>
      addresses.length <= max && addresses.map(normalizeAddress).nonNulls.toSet().length == addresses.length;

  static final _shape = RegExp(r'^(?:\[([0-9A-Fa-f:.]+)\]|([0-9.]+)):(\d{1,5})$');

  /// "IP:port" ("[IPv6]:port") in one form, or null for anything else: a name,
  /// port 0, an address nobody can have.
  static String? normalizeAddress(String raw) {
    final match = _shape.firstMatch(raw.trim());
    if (match == null) return null;
    final address = InternetAddress.tryParse(match.group(1) ?? match.group(2)!);
    final port = int.parse(match.group(3)!);
    if (address == null || port < 1 || port > 65535 || address.rawAddress.every((byte) => byte == 0)) return null;

    return address.type == InternetAddressType.IPv6 ? '[${address.address}]:$port' : '${address.address}:$port';
  }

  @override
  bool operator ==(Object other) =>
      other is P2pSettings &&
      other.key == key &&
      other.mask == mask &&
      other.serviceKeys == serviceKeys &&
      listEquals(other.rendezvous, rendezvous) &&
      listEquals(other.knownAddresses, knownAddresses);

  @override
  int get hashCode =>
      Object.hash(key, mask, serviceKeys, Object.hashAll(rendezvous), Object.hashAll(knownAddresses));

  @override
  String toString() =>
      'P2pSettings(key: ***, mask: $mask, rendezvous: ${rendezvous.length}, '
      'knownAddresses: ${knownAddresses.length}, serviceKeys: $serviceKeys)';
}
