import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';

void main() {
  test('canonical schemes roundtrip string -> fields -> string identically', () {
    const canonicalSchemes = [
      'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536',
      'v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144',
      'v=1;hdr=16-96/2;data=16-64/4@50;sbuf=4096;buf=32768',
      'v=1;tls=0-2048/16;hdr=0-256/64;ctrl=0-512/*@1;data=0-1024/64@99;cap=1024;sbuf=65536;buf=1048576',
      'v=1;cap=4096',
    ];

    for (final raw in canonicalSchemes) {
      final parsed = PadScheme.parse(raw);
      expect(parsed.isValid, isTrue, reason: 'Failed to parse $raw: ${parsed.error}');
      expect(parsed.scheme!.toCanonicalString(), raw);
    }
  });

  test('empty string parses to off and formats to empty string', () {
    final parsed = PadScheme.parse('');
    expect(parsed.isValid, isTrue);
    expect(parsed.scheme, PadScheme.off);
    expect(parsed.scheme!.toCanonicalString(), '');
  });

  test('prob=100 is omitted in canonical output and reordered tokens normalize', () {
    final parsed = PadScheme.parse('buf=65536;hdr=16-96/2@100;v=1;tls=64-320/8@100');
    expect(parsed.isValid, isTrue);
    expect(parsed.scheme!.toCanonicalString(), 'v=1;tls=64-320/8;hdr=16-96/2;buf=65536');
  });

  test('rejects constant non-zero padding (min == max > 0)', () {
    final res = PadScheme.parse('v=1;tls=128-128/8;buf=65536');
    expect(res.isValid, isFalse);
    expect(res.error, const PadSchemeError(PadSchemeErrorKind.constantPaddingForbidden, field: 'tls'));
    // Still carries parsed fields so UI can show them next to the error.
    expect(res.scheme?.tls.minBytes, 128);
    expect(res.scheme?.tls.maxBytes, 128);
  });

  test('enforces all cattunnel-pad bounds (scheme.rs:10-19)', () {
    expect(PadScheme.parse('v=1;tls=64-2049/8;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;tls=64-320/17;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;hdr=16-257/2;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;hdr=16-96/65;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;ctrl=16-513/2;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;data=16-1025/2;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;data=16-64/4@0;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;data=16-64/4@101;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;cap=1023').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;cap=16385').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;sbuf=65537;buf=65536').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;buf=1048577').error?.kind, PadSchemeErrorKind.outOfBounds);
    expect(PadScheme.parse('v=1;tls=300-100/8;buf=65536').error?.kind, PadSchemeErrorKind.invertedRange);
    expect(PadScheme.parse('tls=64-320/8;buf=65536').error?.kind, PadSchemeErrorKind.missingVersion);
    expect(PadScheme.parse('v=2;tls=64-320/8;buf=65536').error?.kind, PadSchemeErrorKind.unsupportedVersion);
    expect(PadScheme.parse('v=1;foo=1-2/3;buf=65536').error?.kind, PadSchemeErrorKind.unknownKey);
  });

  test('C4: identifies CatWhiskers preset in canonical or reordered form', () {
    expect(PadScheme.isCatWhiskers(PadScheme.catWhiskersScheme), isTrue);
    expect(
      PadScheme.isCatWhiskers('buf=262144;v=1;data=16-128/*@20;ctrl=40-90/*;hdr=16-96/*;tls=64-320/*;sbuf=8192;cap=16384'),
      isTrue,
    );
    expect(PadScheme.isCatWhiskers('v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536'), isFalse);
    expect(PadScheme.isCatWhiskers(''), isFalse);
    // The pre-19.12 preset without ctrl is no longer CatWhiskers.
    expect(PadScheme.isCatWhiskers('v=1;tls=64-320/*;hdr=16-96/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144'), isFalse);
  });
}
