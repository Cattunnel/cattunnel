import 'dart:convert';

/// One CONNECT with proxy credentials over HTTP/2, enough to read its status.
///
/// Our servers choose h2 whenever it is offered, and a second handshake just
/// to ask over HTTP/1.1 would be one more knock on the same address.
abstract final class H2ConnectProbe {
  static const _headersFrame = 0x1;
  static const _resetFrame = 0x3;
  static const _settingsFrame = 0x4;
  static const _goAwayFrame = 0x7;
  static const _endHeaders = 0x4;
  static const _padded = 0x8;
  static const _priority = 0x20;

  // Indexes of the HPACK static table (RFC 7541, appendix A).
  static const _authorityIndex = 1;
  static const _methodIndex = 2;
  static const _proxyAuthorizationIndex = 49;
  static const _statuses = {8: 200, 9: 204, 10: 206, 11: 304, 12: 400, 13: 404, 14: 500};

  static List<int> request({required String target, required String credentials}) => [
    ...ascii.encode('PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n'),
    ..._frame(_settingsFrame, 0, 0, const []),
    ..._frame(_headersFrame, _endHeaders, 1, [
      ..._literal(_methodIndex, 'CONNECT'),
      ..._literal(_authorityIndex, target),
      ..._literal(_proxyAuthorizationIndex, 'Basic $credentials'),
    ]),
  ];

  /// The status of the answer, or null when the server closed without one.
  static Future<int?> statusFrom(Stream<List<int>> bytes) async {
    final buffer = <int>[];
    await for (final chunk in bytes) {
      buffer.addAll(chunk);
      while (buffer.length >= 9) {
        final length = buffer[0] << 16 | buffer[1] << 8 | buffer[2];
        if (buffer.length < 9 + length) break;
        final payload = buffer.sublist(9, 9 + length);
        switch (buffer[3]) {
          case _headersFrame:
            return _statusOf(_headerBlock(payload, buffer[4]));
          case _resetFrame || _goAwayFrame:
            return null;
        }
        buffer.removeRange(0, 9 + length);
      }
    }

    return null;
  }

  static List<int> _frame(int type, int flags, int stream, List<int> payload) => [
    payload.length >> 16 & 0xff,
    payload.length >> 8 & 0xff,
    payload.length & 0xff,
    type,
    flags,
    0,
    0,
    0,
    stream,
    ...payload,
  ];

  /// "Never indexed": the credentials stay out of the compression table.
  static List<int> _literal(int nameIndex, String value) {
    final bytes = ascii.encode(value);

    return [..._integer(0x10, 4, nameIndex), ..._integer(0, 7, bytes.length), ...bytes];
  }

  static List<int> _integer(int flags, int prefixBits, int value) {
    final limit = (1 << prefixBits) - 1;
    if (value < limit) return [flags | value];
    final bytes = [flags | limit];
    var rest = value - limit;
    while (rest >= 0x80) {
      bytes.add(rest & 0x7f | 0x80);
      rest >>= 7;
    }

    return bytes..add(rest);
  }

  static List<int> _headerBlock(List<int> payload, int flags) {
    final padding = flags & _padded != 0 ? payload.first : 0;
    final start = (flags & _padded != 0 ? 1 : 0) + (flags & _priority != 0 ? 5 : 0);
    final end = payload.length - padding;

    return start < end ? payload.sublist(start, end) : const [];
  }

  /// ":status" is always the first header of an answer; only table size
  /// updates may stand before it.
  static int? _statusOf(List<int> block) {
    var i = 0;
    while (i < block.length && block[i] & 0xe0 == 0x20) {
      if (block[i++] & 0x1f != 0x1f) continue;
      while (i < block.length && block[i++] & 0x80 != 0) {}
    }
    if (i >= block.length) return null;
    final first = block[i];
    if (first & 0x80 != 0) return _statuses[first & 0x7f];
    if (!_statuses.containsKey(first & (first & 0x40 != 0 ? 0x3f : 0x0f)) || i + 1 >= block.length) return null;
    final length = block[i + 1] & 0x7f;
    if (i + 2 + length > block.length) return null;
    final value = block.sublist(i + 2, i + 2 + length);

    return int.tryParse(block[i + 1] & 0x80 != 0 ? _huffmanDigits(value) : String.fromCharCodes(value));
  }

  /// Digits only (RFC 7541, appendix B): 0-2 take five bits, 3-9 take six.
  static String _huffmanDigits(List<int> bytes) {
    final bits = bytes.map((b) => b.toRadixString(2).padLeft(8, '0')).join();
    final digits = StringBuffer();
    var i = 0;
    while (i + 5 <= bits.length) {
      final short = int.parse(bits.substring(i, i + 5), radix: 2);
      if (short <= 2) {
        digits.write(short);
        i += 5;
        continue;
      }
      if (i + 6 > bits.length) break;
      final long = int.parse(bits.substring(i, i + 6), radix: 2) - 0x19;
      if (long < 0 || long > 6) break;
      digits.write(long + 3);
      i += 6;
    }

    return digits.toString();
  }
}
