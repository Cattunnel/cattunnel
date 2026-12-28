import 'dart:io';

/// Splits a stored server address into host and port, 443 when there is none.
/// An IPv6 literal comes back without its brackets.
(String, int) parseHostPort(String address) {
  final trimmed = address.trim();

  // IPv6 literal with an explicit port: "[::1]:443".
  if (trimmed.startsWith('[')) {
    final closingBracket = trimmed.indexOf(']');
    if (closingBracket != -1) {
      final host = trimmed.substring(1, closingBracket);
      final rest = trimmed.substring(closingBracket + 1);
      final port = rest.startsWith(':') ? int.tryParse(rest.substring(1)) : null;

      return (host, port ?? 443);
    }
  }

  // Bare IPv6 literal has multiple colons and no explicit port here.
  if (trimmed.split(':').length > 2) {
    return (trimmed, 443);
  }

  final lastColon = trimmed.lastIndexOf(':');

  if (lastColon <= 0) {
    return (trimmed, 443);
  }

  final host = trimmed.substring(0, lastColon);
  final port = int.tryParse(trimmed.substring(lastColon + 1));

  return (host, port ?? 443);
}

/// The name a server is given by, or null when the key holds an IP.
String? serverNameOf(String host) => host.isEmpty || InternetAddress.tryParse(host) != null ? null : host;

/// "IP:port", an IPv6 address in brackets.
String joinIpPort(String ip, int port) => ip.contains(':') ? '[$ip]:$port' : '$ip:$port';
