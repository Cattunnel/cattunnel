import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/cattail_settings.dart';

void main() {
  test('CattailSettings.isValidKey rejects doc example and uniform keys', () {
    // Public example key from docs/cattail.md
    expect(CattailSettings.isValidKey('g2fW9G91Lz7uboQGuUmXpHgApYSIGuxuf2GPPYoEQJ0='), isFalse);
    // All-zero and uniform 32-byte keys
    expect(CattailSettings.isValidKey(base64Encode(List<int>.filled(32, 0))), isFalse);
    expect(CattailSettings.isValidKey(base64Encode(List<int>.filled(32, 0x11))), isFalse);
    expect(CattailSettings.isValidKey(base64Encode(List<int>.filled(32, 0xFF))), isFalse);
    // Valid non-uniform 32-byte key
    expect(CattailSettings.isValidKey(base64Encode(List<int>.generate(32, (i) => i + 1))), isTrue);
  });

  test('CattailSettings.isValidKey accepts prod-format 32-byte base64 keys', () {
    // Standard 32 random bytes encoded as base64.
    expect(CattailSettings.isValidKey('AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8='), isTrue);

    final rng = Random(20261210);
    for (var i = 0; i < 64; i++) {
      final raw = List<int>.generate(32, (_) => rng.nextInt(256));
      final encoded = base64Encode(raw);
      expect(encoded.length, 44);
      expect(CattailSettings.isValidKey(encoded), isTrue, reason: 'key #$i: $encoded');
      expect(CattailSettings.isValidKey(CattailSettings.keyFromTag(raw)), isTrue, reason: 'tag key #$i');
    }
  });
}
