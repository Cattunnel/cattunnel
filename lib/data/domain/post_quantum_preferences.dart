import 'package:shared_preferences/shared_preferences.dart';

/// User toggle for post-quantum TLS key exchange (X25519MLKEM768).
///
/// Defaults to `true` to match Chrome's ClientHello fingerprint. Turning it
/// off shrinks ClientHello (e.g. for networks that reject multi-packet
/// handshakes), at the cost of no longer matching Chrome's JA4 fingerprint.
abstract final class PostQuantumPreferences {
  static const key = 'post_quantum_group_enabled';

  static bool enabled(SharedPreferences preferences) => preferences.getBool(key) ?? true;

  static Future<void> setEnabled(SharedPreferences preferences, bool value) => preferences.setBool(key, value);
}
