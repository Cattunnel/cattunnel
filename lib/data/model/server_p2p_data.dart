import 'package:flutter/foundation.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';

/// Home server (P2P) settings persisted alongside a [ServerData] row.
///
/// The app always configures rendezvous services as a list (separate key per
/// service, tag 0x7A = 1). Secrets ([key], [known], [lastAddress]) are masked
/// in [toString] so they never reach logs or problem reports.
@immutable
class ServerP2pData {
  static const maxServices = P2pSettings.maxServices;
  static const maxKnown = P2pSettings.maxKnown;

  /// On the Home screen the user can enter up to 3 addresses; the 4th slot is
  /// reserved for the remembered [lastAddress], which goes first.
  static const maxManualKnown = 3;

  /// Base64 of 32 bytes. Stored encrypted via `SecretColumn`.
  final String key;

  /// Introducing services ("IP:port").
  final List<String> services;

  /// Whether packets are masked on the direct path.
  final bool mask;

  /// Manually entered known addresses of the home ("IP:port").
  final List<String> known;

  /// Remembered last verified global address of the home ("IP:port"), or `''`.
  /// Stored encrypted via `SecretColumn`.
  final String lastAddress;

  /// When [lastAddress] was last observed.
  final DateTime? lastSeen;

  /// Whether to remember [lastAddress] from engine events.
  final bool remember;

  /// Whether to knock known/remembered addresses on the first attempt.
  /// When false: first attempt omits `known_addresses`, retry includes them.
  final bool knockFirst;

  const ServerP2pData({
    required this.key,
    this.services = const [],
    this.mask = true,
    this.known = const [],
    this.lastAddress = '',
    this.lastSeen,
    this.remember = true,
    this.knockFirst = true,
  });

  factory ServerP2pData.fromPlugin(P2pSettings p2p) {
    if (!p2p.serviceKeys) {
      throw const FormatException(
        'Shared service key (tag 0x7A = 0) is not supported; configure rendezvous as a list',
      );
    }

    return ServerP2pData(
      key: p2p.key,
      services: List<String>.unmodifiable(p2p.rendezvous),
      mask: p2p.mask,
      known: List<String>.unmodifiable(p2p.knownAddresses),
    );
  }

  /// Whether any known or remembered address is available for knocking.
  bool get hasKnownAddresses => (remember && lastAddress.isNotEmpty) || known.isNotEmpty;

  /// Whether the settings satisfy engine validation rules.
  bool get isValid => toPlugin(isRetry: true).isValid;

  /// Known addresses sent to the engine for this attempt.
  ///
  /// When [knockFirst] is false and introducing [services] exist, the first
  /// attempt (`isRetry == false`) omits `known_addresses` so no KNOCK packets
  /// go out until the services fail and a retry begins.
  ///
  /// When included, [lastAddress] (if [remember] is true) goes first, followed
  /// by [known], deduplicated and capped at [maxKnown].
  List<String> effectiveKnownAddresses({bool isRetry = false}) {
    if (!isRetry && !knockFirst && services.isNotEmpty) {
      return const [];
    }

    final result = <String>[];
    final seen = <String>{};

    void addCandidate(String raw) {
      if (result.length >= maxKnown) return;
      final normalized = P2pSettings.normalizeAddress(raw);
      if (normalized != null && seen.add(normalized)) {
        result.add(normalized);
      }
    }

    if (remember && lastAddress.isNotEmpty) {
      addCandidate(lastAddress);
    }
    for (final address in known) {
      addCandidate(address);
    }

    return result;
  }

  /// Converts to engine [P2pSettings] for connecting.
  P2pSettings toPlugin({bool isRetry = false}) => P2pSettings(
    key: key,
    mask: mask,
    rendezvous: services,
    knownAddresses: effectiveKnownAddresses(isRetry: isRetry),
  );

  /// Converts to [P2pSettings] for export in a `tt://` deep link.
  ///
  /// Never includes the device-remembered [lastAddress].
  P2pSettings toShareablePlugin() => P2pSettings(
    key: key,
    mask: mask,
    rendezvous: services,
    knownAddresses: known,
  );

  ServerP2pData copyWith({
    String? key,
    List<String>? services,
    bool? mask,
    List<String>? known,
    String? lastAddress,
    DateTime? lastSeen,
    bool clearLastSeen = false,
    bool? remember,
    bool? knockFirst,
  }) => ServerP2pData(
    key: key ?? this.key,
    services: services ?? this.services,
    mask: mask ?? this.mask,
    known: known ?? this.known,
    lastAddress: lastAddress ?? this.lastAddress,
    lastSeen: clearLastSeen ? null : (lastSeen ?? this.lastSeen),
    remember: remember ?? this.remember,
    knockFirst: knockFirst ?? this.knockFirst,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ServerP2pData &&
        other.key == key &&
        listEquals(other.services, services) &&
        other.mask == mask &&
        listEquals(other.known, known) &&
        other.lastAddress == lastAddress &&
        other.lastSeen == lastSeen &&
        other.remember == remember &&
        other.knockFirst == knockFirst;
  }

  @override
  int get hashCode => Object.hash(
    key,
    Object.hashAll(services),
    mask,
    Object.hashAll(known),
    lastAddress,
    lastSeen,
    remember,
    knockFirst,
  );

  @override
  String toString() =>
      'ServerP2pData('
      'key: ***, '
      'services: ${services.length}, '
      'mask: $mask, '
      'known: ${known.length}, '
      'hasLastAddress: ${lastAddress.isNotEmpty}, '
      'remember: $remember, '
      'knockFirst: $knockFirst)';
}
