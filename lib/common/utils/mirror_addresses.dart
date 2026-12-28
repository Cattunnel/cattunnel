import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The IP where each subscription host last answered with the right
/// certificate. Kept by host, not by server: a mirror serves whole
/// subscriptions and has no row in the server table.
class MirrorAddresses {
  static const _key = 'subscription_mirror_addresses';

  final SharedPreferences _preferences;

  const MirrorAddresses(this._preferences);

  String? ipOf(String host) => _read()[host];

  Future<void> save(String host, String ip) async {
    final all = _read();
    if (all[host] == ip) return;
    await _preferences.setString(_key, jsonEncode({...all, host: ip}));
  }

  Map<String, String> _read() {
    try {
      return Map<String, String>.from(jsonDecode(_preferences.getString(_key) ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }
}
