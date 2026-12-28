/// The custom anti-DPI split the engine takes as `anti_dpi_desync` (patch
/// 0001-anti-dpi-desync, `desync_plan_parse` in net/src/tcp_socket.cpp):
/// byedpi syntax, e.g. `-o1+s -d3+s -t3`. The engine rejects the whole endpoint
/// on a bad string, so the app checks it with the same rules first.
abstract final class DesyncString {
  static const maxParts = 8;
  static const minTtl = 1;
  static const maxTtl = 64;

  /// The first problem in [text], or null if the engine accepts it. Blank is
  /// accepted (no custom split).
  static DesyncStringError? validate(String text) {
    var parts = 0;
    var oobPending = false;
    var hasTtlOption = false;
    var hasTtlPart = false;
    for (final token in text.split(RegExp(r'[ \t]+')).where((t) => t.isNotEmpty)) {
      if (token.startsWith('-t')) {
        final ttlMatch = _ttl.firstMatch(token);
        if (hasTtlOption || ttlMatch == null) {
          return DesyncStringError(DesyncStringErrorReason.ttl, token);
        }
        final ttl = int.parse(ttlMatch.group(1)!);
        if (ttl < minTtl || ttl > maxTtl) {
          return DesyncStringError(DesyncStringErrorReason.ttl, token);
        }
        hasTtlOption = true;
        continue;
      }
      final match = _part.firstMatch(token);
      if (match == null) {
        final kind = token.length >= 2 && token[0] == '-' ? token[1] : '';
        final reason = switch (kind) {
          's' || 'o' || 'd' || 'r' => DesyncStringErrorReason.position,
          _ => DesyncStringErrorReason.unknown,
        };
        return DesyncStringError(reason, token);
      }
      if (int.parse(match.group(3)!) > 1500) {
        return DesyncStringError(DesyncStringErrorReason.position, token);
      }
      if (++parts > maxParts) {
        return DesyncStringError(DesyncStringErrorReason.tooMany, token);
      }
      switch (match.group(1)) {
        case 'o':
          oobPending = true;
        case 'd':
          oobPending = false;
          hasTtlPart = true;
      }
    }
    if (oobPending) {
      return const DesyncStringError(DesyncStringErrorReason.oobWithoutTtl, '-o');
    }
    if (hasTtlOption && !hasTtlPart) {
      return const DesyncStringError(DesyncStringErrorReason.ttl, '-t');
    }
    return null;
  }

  /// [text] with single spaces, as stored and sent to the engine.
  static String normalize(String text) => text.trim().split(RegExp(r'[ \t]+')).where((t) => t.isNotEmpty).join(' ');

  static final _part = RegExp(r'^-([sodr])(-?)(\d{1,4})(\+[sh])?$');
  static final _ttl = RegExp(r'^-t(\d{1,3})$');
}

enum DesyncStringErrorReason {
  /// Not `-s`, `-o`, `-d` or `-r`.
  unknown,

  /// Legacy error reason kept for enum compatibility (TLS record split `-r` is now supported).
  recordSplit,

  /// Missing or out of -1500..1500, or a suffix other than `+s`/`+h`.
  position,

  /// More than [DesyncString.maxParts] parts.
  tooMany,

  /// An `-o` with no `-d` after it stalls the server.
  oobWithoutTtl,

  /// `-t` out of 1..64, repeated, or with no `-d` part.
  ttl,
}

final class DesyncStringError {
  final DesyncStringErrorReason reason;

  /// The part at fault.
  final String token;

  const DesyncStringError(this.reason, this.token);

  @override
  String toString() => 'DesyncStringError($reason, $token)';
}
