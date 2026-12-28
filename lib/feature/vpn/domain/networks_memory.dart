import 'package:shared_preferences/shared_preferences.dart';
import 'package:trusttunnel/feature/vpn/domain/anti_dpi_auto.dart';
import 'package:trusttunnel/feature/vpn/domain/daily_bypass_preferences.dart';
import 'package:trusttunnel/feature/vpn/domain/network_fingerprint.dart';

/// What the app remembers about one network.
///
/// The gateway and the DNS servers are not here on purpose: the screen of
/// the networks shows what the app knows, and the addresses of the network
/// are nobody else's business.
class RememberedNetwork {
  /// The key of the network: a hash, nothing else.
  final String key;

  /// The kind of the network: "wifi", "mobile", "ethernet" or "other".
  final String kind;

  /// The name the person gave it.
  final String? name;

  /// Until when the plain connection does not work here.
  final DateTime? directFailsUntil;

  /// The techniques that worked here, over the servers.
  final List<int> modes;

  /// The technique that worked here, per server id.
  final Map<String, int> modeByServer;

  /// When it last worked here, per server id (older versions did not keep it).
  final Map<String, DateTime> seenByServer;

  final Set<String> failedServerIds;

  /// The last diagnosed reason remembered here, per server id (until midnight).
  final Map<String, String> reasonByServer;

  /// The SNI name that worked here, per server id (until midnight).
  final Map<String, String> sniByServer;

  const RememberedNetwork({
    required this.key,
    required this.kind,
    required this.name,
    required this.directFailsUntil,
    required this.modes,
    this.modeByServer = const {},
    this.seenByServer = const {},
    this.failedServerIds = const {},
    this.reasonByServer = const {},
    this.sniByServer = const {},
  });

  /// Whether the app knows that the plain connection does not work here.
  bool get needsDpi => directFailsUntil != null;

  /// Whether the app knows anything about this network.
  bool get isKnown =>
      needsDpi ||
      modes.isNotEmpty ||
      failedServerIds.isNotEmpty ||
      reasonByServer.isNotEmpty ||
      sniByServer.isNotEmpty;
}

/// The networks the app knows something about.
///
/// The memory is per server and per network: the key of a network is a hash
/// of its fingerprint (the gateway, the DNS servers, the search domains), so
/// the home Wi-Fi and the university are two networks and not one "wifi".
abstract final class NetworksMemory {
  /// The diagnosed reason that applied in this network, per server (until midnight).
  static const reasonKeyPrefix = 'net_reason';
  static const reasonSeenKeyPrefix = 'net_reason_seen';

  /// The working SNI name remembered in this network, per server (until midnight).
  static const sniKeyPrefix = 'net_sni';
  static const sniSeenKeyPrefix = 'net_sni_seen';

  static String reasonKey(String serverId, String network) => '$reasonKeyPrefix.$serverId.$network';
  static String reasonSeenKey(String serverId, String network) => '$reasonSeenKeyPrefix.$serverId.$network';
  static String sniKey(String serverId, String network) => '$sniKeyPrefix.$serverId.$network';
  static String sniSeenKey(String serverId, String network) => '$sniSeenKeyPrefix.$serverId.$network';

  /// Remembers the diagnosed [reason] for [serverId] in [network] until midnight.
  static Future<void> rememberReason(
    SharedPreferences preferences, {
    required String serverId,
    required String network,
    required String reason,
    DateTime? now,
  }) async {
    await preferences.setString(reasonKey(serverId, network), reason);
    await preferences.setInt(reasonSeenKey(serverId, network), (now ?? DateTime.now()).millisecondsSinceEpoch);
  }

  /// Returns today's remembered reason for [serverId] in [network], or `null`.
  static String? rememberedReason(
    SharedPreferences preferences, {
    required String serverId,
    required String network,
    DateTime? now,
  }) {
    final seenAt = preferences.getInt(reasonSeenKey(serverId, network));
    if (seenAt == null ||
        !DailyBypassPreferences.sameDay(DateTime.fromMillisecondsSinceEpoch(seenAt), now ?? DateTime.now())) {
      return null;
    }

    return preferences.getString(reasonKey(serverId, network));
  }

  /// Remembers the working [sni] name for [serverId] in [network] until midnight.
  static Future<void> rememberSni(
    SharedPreferences preferences, {
    required String serverId,
    required String network,
    required String sni,
    DateTime? now,
  }) async {
    await preferences.setString(sniKey(serverId, network), sni);
    await preferences.setInt(sniSeenKey(serverId, network), (now ?? DateTime.now()).millisecondsSinceEpoch);
  }

  /// Returns today's remembered working SNI for [serverId] in [network], or `null`.
  static String? rememberedSni(
    SharedPreferences preferences, {
    required String serverId,
    required String network,
    DateTime? now,
  }) {
    final seenAt = preferences.getInt(sniSeenKey(serverId, network));
    if (seenAt == null ||
        !DailyBypassPreferences.sameDay(DateTime.fromMillisecondsSinceEpoch(seenAt), now ?? DateTime.now())) {
      return null;
    }

    return preferences.getString(sniKey(serverId, network));
  }

  /// Every network the app knows something about, the freshest first.
  ///
  /// [bySubscription]: ids of the servers whose subscription itself asks for
  /// the bypass. What worked for them says nothing about the network, so it
  /// is not shown (marks older versions wrote move away on the next connect,
  /// see [AntiDpiAuto.moveToSubscription]).
  static List<RememberedNetwork> all(
    SharedPreferences preferences, {
    DateTime? now,
    Set<String> bySubscription = const {},
  }) {
    final at = now ?? DateTime.now();
    final kinds = <String, String>{};
    final written = <String, int>{};

    final modes = <String, Set<int>>{};
    final failed = <String, Set<String>>{};
    final byServer = <String, Map<String, int>>{};
    final seen = <String, Map<String, DateTime>>{};
    final reasons = <String, Map<String, String>>{};
    final snis = <String, Map<String, String>>{};

    for (final key in preferences.getKeys()) {
      if (key.startsWith(NetworkFingerprint.kindKey(''))) {
        kinds[key.substring(NetworkFingerprint.kindKey('').length)] = preferences.getString(key) ?? 'other';
        continue;
      }
      if (key.startsWith('${AntiDpiAuto.failedKeyPrefix}.')) {
        final network = _networkOf(key, AntiDpiAuto.failedKeyPrefix);
        final server = _serverOf(key, AntiDpiAuto.failedKeyPrefix);
        final value = preferences.getInt(key);
        if (network != null &&
            server != null &&
            value != null &&
            !bySubscription.contains(server) &&
            DailyBypassPreferences.sameDay(DateTime.fromMillisecondsSinceEpoch(value), at)) {
          (failed[network] ??= {}).add(server);
        }
        continue;
      }
      if (key.startsWith(AntiDpiAuto.directSinceKeyPrefix)) continue;
      if (key.startsWith(AntiDpiAuto.directKeyPrefix)) {
        final network = _networkOf(key, AntiDpiAuto.directKeyPrefix);
        final value = preferences.getInt(key);
        if (network == null || value == null) continue;
        written[network] = value;
        continue;
      }
      if (key.startsWith(AntiDpiAuto.seenKeyPrefix)) {
        final network = _networkOf(key, AntiDpiAuto.seenKeyPrefix);
        final server = _serverOf(key, AntiDpiAuto.seenKeyPrefix);
        final value = preferences.getInt(key);
        if (network == null || server == null || value == null) continue;
        (seen[network] ??= {})[server] = DateTime.fromMillisecondsSinceEpoch(value);
        continue;
      }
      if (key.startsWith('${AntiDpiAuto.modeKeyPrefix}.')) {
        final network = _networkOf(key, AntiDpiAuto.modeKeyPrefix);
        final server = _serverOf(key, AntiDpiAuto.modeKeyPrefix);
        final mode = preferences.getInt(key);
        if (network == null || server == null || mode == null) continue;
        if (bySubscription.contains(server)) continue;
        final seenAt = preferences.getInt(AntiDpiAuto.seenKey(server, network));
        if (seenAt == null || !DailyBypassPreferences.sameDay(DateTime.fromMillisecondsSinceEpoch(seenAt), at))
          continue;
        (modes[network] ??= <int>{}).add(mode);
        (byServer[network] ??= {})[server] = mode;
        continue;
      }
      if (key.startsWith('$reasonKeyPrefix.')) {
        final network = _networkOf(key, reasonKeyPrefix);
        final server = _serverOf(key, reasonKeyPrefix);
        final reason = preferences.getString(key);
        if (network == null || server == null || reason == null || reason.isEmpty) continue;
        final seenAt = preferences.getInt(reasonSeenKey(server, network));
        if (seenAt == null || !DailyBypassPreferences.sameDay(DateTime.fromMillisecondsSinceEpoch(seenAt), at)) {
          continue;
        }
        (reasons[network] ??= {})[server] = reason;
        continue;
      }
      if (key.startsWith('$sniKeyPrefix.')) {
        final network = _networkOf(key, sniKeyPrefix);
        final server = _serverOf(key, sniKeyPrefix);
        final sni = preferences.getString(key);
        if (network == null || server == null || sni == null || sni.isEmpty) continue;
        final seenAt = preferences.getInt(sniSeenKey(server, network));
        if (seenAt == null || !DailyBypassPreferences.sameDay(DateTime.fromMillisecondsSinceEpoch(seenAt), at)) {
          continue;
        }
        (snis[network] ??= {})[server] = sni;
      }
    }

    // Facts about this network expire at local midnight.
    final direct = <String, DateTime>{};
    for (final entry in written.entries) {
      final network = entry.key;
      final until = DailyBypassPreferences.midnightAfter(DateTime.fromMillisecondsSinceEpoch(entry.value));
      if (until.isAfter(at)) {
        direct[network] = until;
      }
    }

    final networks = <String, RememberedNetwork>{};
    for (final key in {...kinds.keys, ...direct.keys, ...modes.keys, ...failed.keys, ...reasons.keys, ...snis.keys}) {
      final known = modes[key]?.toList();
      known?.sort();
      networks[key] = RememberedNetwork(
        key: key,
        kind: kinds[key] ?? 'other',
        name: NetworkFingerprint.customName(preferences, key),
        directFailsUntil: direct[key],
        modes: known ?? const [],
        modeByServer: byServer[key] ?? const {},
        failedServerIds: failed[key] ?? const {},
        seenByServer: {
          for (final entry in (seen[key] ?? const <String, DateTime>{}).entries)
            if (byServer[key]?.containsKey(entry.key) ?? false) entry.key: entry.value,
        },
        reasonByServer: reasons[key] ?? const {},
        sniByServer: snis[key] ?? const {},
      );
    }

    final list = networks.values.where((network) => network.isKnown).toList();
    list.sort((a, b) {
      final untilA = a.directFailsUntil;
      final untilB = b.directFailsUntil;
      if (untilA != null && untilB != null) return untilA.compareTo(untilB);
      if (untilA != null) return -1;
      if (untilB != null) return 1;

      return a.key.compareTo(b.key);
    });

    return list;
  }

  /// Forgets one network: the label, the hint and the name.
  static Future<void> forget(SharedPreferences preferences, String key) async {
    for (final prefKey in preferences.getKeys().toList()) {
      if (_belongsTo(prefKey, key)) {
        await preferences.remove(prefKey);
      }
    }
  }

  /// Forgets every network.
  static Future<void> forgetAll(SharedPreferences preferences) async {
    for (final prefKey in preferences.getKeys().toList()) {
      if (_isNetworkKey(prefKey)) {
        await preferences.remove(prefKey);
      }
    }
  }

  /// Whether the key of the memory belongs to the network.
  static bool _belongsTo(String prefKey, String key) {
    if (prefKey == NetworkFingerprint.nameKey(key) || prefKey == NetworkFingerprint.kindKey(key)) return true;
    for (final prefix in [
      AntiDpiAuto.modeKeyPrefix,
      AntiDpiAuto.cursorKeyPrefix,
      AntiDpiAuto.cursorSeenKeyPrefix,
      AntiDpiAuto.directKeyPrefix,
      AntiDpiAuto.directSinceKeyPrefix,
      AntiDpiAuto.subHintKeyPrefix,
      AntiDpiAuto.seenKeyPrefix,
      AntiDpiAuto.failedKeyPrefix,
      reasonKeyPrefix,
      reasonSeenKeyPrefix,
      sniKeyPrefix,
      sniSeenKeyPrefix,
    ]) {
      if (_networkOf(prefKey, prefix) == key) return true;
    }

    return false;
  }

  /// Whether the key of the memory is about a network at all.
  static bool _isNetworkKey(String prefKey) =>
      prefKey.startsWith(NetworkFingerprint.kindKey('')) ||
      prefKey.startsWith(NetworkFingerprint.nameKey('')) ||
      prefKey.startsWith(AntiDpiAuto.modeKeyPrefix) ||
      prefKey.startsWith(AntiDpiAuto.cursorKeyPrefix) ||
      prefKey.startsWith(AntiDpiAuto.directKeyPrefix) ||
      prefKey.startsWith(AntiDpiAuto.directSinceKeyPrefix) ||
      prefKey.startsWith(AntiDpiAuto.subHintKeyPrefix) ||
      prefKey.startsWith(AntiDpiAuto.seenKeyPrefix) ||
      prefKey.startsWith(AntiDpiAuto.failedKeyPrefix) ||
      prefKey.startsWith(reasonKeyPrefix) ||
      prefKey.startsWith(reasonSeenKeyPrefix) ||
      prefKey.startsWith(sniKeyPrefix) ||
      prefKey.startsWith(sniSeenKeyPrefix);

  /// The network of a key of the memory: the last part of the key is the
  /// network, the rest is the server.
  static String? _networkOf(String key, String prefix) {
    if (!key.startsWith(prefix)) return null;
    final rest = key.substring(prefix.length);
    final parts = rest.split('.');
    if (parts.length < 2) return null;

    return parts.last;
  }

  /// The server of a key of the memory: everything between the prefix and
  /// the network.
  static String? _serverOf(String key, String prefix) {
    if (!key.startsWith('$prefix.')) return null;
    final rest = key.substring(prefix.length + 1);
    final cut = rest.lastIndexOf('.');
    if (cut <= 0) return null;

    return rest.substring(0, cut);
  }
}
