import 'dart:io';

/// Where the engine reached the server given by name and found the right
/// certificate, as "IP:port" ("[IPv6]:port"). Android forwards the text of the
/// record `{"cattunnel_endpoint_address":"IP:port"}` (AddressRecord.kt), the
/// desktops the tail of the log line `ENDPOINT_ADDRESS IP:port` (cli_output.h).
abstract final class EndpointAddress {
  static final _shape = RegExp(r'^(?:\[([0-9A-Fa-f:.]+)\]|([0-9.]+)):(\d{1,5})$');

  /// The IP without its port, or null for anything else.
  static String? ipOf(Object? raw) {
    if (raw is! String) return null;
    final match = _shape.firstMatch(raw);
    final ip = match?.group(1) ?? match?.group(2);
    return ip != null && InternetAddress.tryParse(ip) != null ? ip : null;
  }
}
