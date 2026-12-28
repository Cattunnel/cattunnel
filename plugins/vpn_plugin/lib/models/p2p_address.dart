import 'dart:io';

/// Where the home server (P2P) answered after its certificate was verified, as
/// `"IP:port"` or `"[IPv6]:port"`. Android forwards `AppNotifier.onP2pAddress`,
/// desktops the tail of `P2P_ADDRESS IP:port` (`cli_output.h`).
///
/// This is somebody's home address: never write it to logs or problem reports.
abstract final class P2pAddress {
  static final _shape = RegExp(r'^(?:\[([0-9A-Fa-f:.]+)\]|([0-9.]+)):(\d{1,5})$');

  /// Validates and returns the `"IP:port"` / `"[IPv6]:port"` address, or null.
  static String? parse(Object? raw) {
    if (raw is! String) return null;
    final match = _shape.firstMatch(raw);
    if (match == null) return null;
    final ip = match.group(1) ?? match.group(2);
    final port = int.tryParse(match.group(3) ?? '');
    if (ip == null || port == null || port < 1 || port > 65535) return null;
    return InternetAddress.tryParse(ip) != null ? raw : null;
  }
}
