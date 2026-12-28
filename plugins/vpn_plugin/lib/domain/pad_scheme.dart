// Structured parser, validator, and canonical formatter for unified PAD schemes
// (`cattunnel-pad/src/scheme.rs`, tag 0x73).
//
// Format:
// `v=1;tls=<min>-<max>/<count>[@<prob>];hdr=...;ctrl=...;data=...;cap=<bytes>;sbuf=<bytes>;buf=<bytes>`

enum PadClassKind {
  tls('tls', PadScheme.maxTlsClassBytes, PadScheme.maxTlsClassCount),
  hdr('hdr', PadScheme.maxHdrClassBytes, PadScheme.maxOtherClassCount),
  ctrl('ctrl', PadScheme.maxCtrlClassBytes, PadScheme.maxOtherClassCount),
  data('data', PadScheme.maxDataClassBytes, PadScheme.maxOtherClassCount);

  final String key;
  final int maxBytes;
  final int maxCount;

  const PadClassKind(this.key, this.maxBytes, this.maxCount);
}

enum PadSchemeErrorKind {
  tooLong,
  invalidChars,
  missingVersion,
  unsupportedVersion,
  malformedToken,
  unknownKey,
  invertedRange,
  constantPaddingForbidden,
  outOfBounds,
}

final class PadSchemeError {
  final PadSchemeErrorKind kind;
  final String? field;

  const PadSchemeError(this.kind, {this.field});

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is PadSchemeError && other.kind == kind && other.field == field;

  @override
  int get hashCode => Object.hash(kind, field);

  @override
  String toString() => 'PadSchemeError($kind${field == null ? '' : ', field: $field'})';
}

/// Rule for one message class (`cattunnel-pad/src/scheme.rs:84-163`).
final class PadClassRule {
  static const int countWildcard = 255;

  static const PadClassRule off = PadClassRule(
    minBytes: 0,
    maxBytes: 0,
    count: 0,
  );

  final int minBytes;
  final int maxBytes;

  /// 0 = disabled, 1..maxCount = first N messages, [countWildcard] (255) = `*` (all).
  final int count;

  /// Per-step probability in percent (1..100, default 100).
  final int probPct;

  const PadClassRule({
    required this.minBytes,
    required this.maxBytes,
    required this.count,
    this.probPct = 100,
  });

  bool get isWildcard => count == countWildcard;

  bool get isEnabled => count > 0 && maxBytes > 0 && probPct > 0;

  bool get isExplicitOff => count == 0 && minBytes == 0 && maxBytes == 0;

  PadClassRule copyWith({
    int? minBytes,
    int? maxBytes,
    int? count,
    int? probPct,
  }) => PadClassRule(
    minBytes: minBytes ?? this.minBytes,
    maxBytes: maxBytes ?? this.maxBytes,
    count: count ?? this.count,
    probPct: probPct ?? this.probPct,
  );

  PadSchemeError? validate(PadClassKind kind) {
    if (isExplicitOff) return null;
    if (minBytes < 0 || maxBytes < 0 || count < 0) {
      return PadSchemeError(PadSchemeErrorKind.outOfBounds, field: kind.key);
    }
    if (minBytes > maxBytes) {
      return PadSchemeError(PadSchemeErrorKind.invertedRange, field: kind.key);
    }
    if (minBytes == maxBytes && minBytes > 0) {
      return PadSchemeError(PadSchemeErrorKind.constantPaddingForbidden, field: kind.key);
    }
    if (maxBytes > kind.maxBytes) {
      return PadSchemeError(PadSchemeErrorKind.outOfBounds, field: kind.key);
    }
    if (count > kind.maxCount && count != countWildcard) {
      return PadSchemeError(PadSchemeErrorKind.outOfBounds, field: kind.key);
    }
    if (probPct < 1 || probPct > 100) {
      return PadSchemeError(PadSchemeErrorKind.outOfBounds, field: kind.key);
    }
    return null;
  }

  String? formatCanonical(String key) {
    if (!isEnabled) return null;
    return formatRaw(key);
  }

  /// Formats even an invalid/in-progress rule (e.g. `min == max > 0`) when enabled-like,
  /// so the form can preserve user edits and let `validateData` flag them.
  String? formatRaw(String key) {
    if (isExplicitOff) return null;
    final countStr = isWildcard ? '*' : '$count';
    if (probPct == 100) {
      return '$key=$minBytes-$maxBytes/$countStr';
    }
    return '$key=$minBytes-$maxBytes/$countStr@$probPct';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PadClassRule &&
          other.minBytes == minBytes &&
          other.maxBytes == maxBytes &&
          other.count == count &&
          other.probPct == probPct;

  @override
  int get hashCode => Object.hash(minBytes, maxBytes, count, probPct);
}

final class PadSchemeParseResult {
  final PadScheme? scheme;
  final PadSchemeError? error;

  const PadSchemeParseResult.ok(this.scheme) : error = null;
  const PadSchemeParseResult.err(this.error, {this.scheme});

  bool get isValid => error == null && scheme != null;
}

/// Complete parsed padding scheme (`cattunnel-pad/src/scheme.rs:8-19, 200-446`).
final class PadScheme {
  static const int version = 1;
  static const int maxStrLen = 256;
  static const int maxRecordCap = 16384;
  static const int minRecordCap = 1024;
  static const int maxTlsClassBytes = 2048;
  static const int maxHdrClassBytes = 256;
  static const int maxCtrlClassBytes = 512;
  static const int maxDataClassBytes = 1024;
  static const int maxTlsClassCount = 16;
  static const int maxOtherClassCount = 64;
  static const int maxStreamBudget = 65536;
  static const int maxSessionBudget = 1048576;

  static final RegExp _allowedChars = RegExp(r'^[a-z0-9=;/@*-]+$');

  static const PadScheme off = PadScheme();

  /// CatWhiskers ("Усы"), the padding technology picked by name in the key form.
  /// Includes ctrl since 19.12 (owner: keys and servers run ctrl=40-90/*).
  static const String catWhiskersScheme =
      'v=1;tls=64-320/*;hdr=16-96/*;ctrl=40-90/*;data=16-128/*@20;cap=16384;sbuf=8192;buf=262144';

  /// Returns true when [raw] parses to the canonical CatWhiskers preset.
  static bool isCatWhiskers(String raw) {
    final parsed = parse(raw);
    return parsed.isValid && parsed.scheme!.toCanonicalString() == catWhiskersScheme;
  }

  final PadClassRule tls;
  final PadClassRule hdr;
  final PadClassRule ctrl;
  final PadClassRule data;
  final int cap;
  final int streamBudget;
  final int sessionBudget;

  const PadScheme({
    this.tls = PadClassRule.off,
    this.hdr = PadClassRule.off,
    this.ctrl = PadClassRule.off,
    this.data = PadClassRule.off,
    this.cap = 0,
    this.streamBudget = 0,
    this.sessionBudget = 0,
  });

  bool get isEnabled =>
      sessionBudget > 0 && (tls.isEnabled || hdr.isEnabled || ctrl.isEnabled || data.isEnabled);

  bool get hasAnyRule => !tls.isExplicitOff || !hdr.isExplicitOff || !ctrl.isExplicitOff || !data.isExplicitOff;

  PadClassRule ruleFor(PadClassKind kind) => switch (kind) {
    PadClassKind.tls => tls,
    PadClassKind.hdr => hdr,
    PadClassKind.ctrl => ctrl,
    PadClassKind.data => data,
  };

  PadScheme copyWith({
    PadClassRule? tls,
    PadClassRule? hdr,
    PadClassRule? ctrl,
    PadClassRule? data,
    int? cap,
    int? streamBudget,
    int? sessionBudget,
  }) => PadScheme(
    tls: tls ?? this.tls,
    hdr: hdr ?? this.hdr,
    ctrl: ctrl ?? this.ctrl,
    data: data ?? this.data,
    cap: cap ?? this.cap,
    streamBudget: streamBudget ?? this.streamBudget,
    sessionBudget: sessionBudget ?? this.sessionBudget,
  );

  PadScheme withRule(PadClassKind kind, PadClassRule rule) => switch (kind) {
    PadClassKind.tls => copyWith(tls: rule),
    PadClassKind.hdr => copyWith(hdr: rule),
    PadClassKind.ctrl => copyWith(ctrl: rule),
    PadClassKind.data => copyWith(data: rule),
  };

  PadSchemeError? validate() {
    for (final kind in PadClassKind.values) {
      final err = ruleFor(kind).validate(kind);
      if (err != null) return err;
    }
    if (cap < 0 || (cap != 0 && (cap < minRecordCap || cap > maxRecordCap))) {
      return const PadSchemeError(PadSchemeErrorKind.outOfBounds, field: 'cap');
    }
    if (streamBudget < 0 || streamBudget > maxStreamBudget) {
      return const PadSchemeError(PadSchemeErrorKind.outOfBounds, field: 'sbuf');
    }
    if (sessionBudget < 0 || sessionBudget > maxSessionBudget) {
      return const PadSchemeError(PadSchemeErrorKind.outOfBounds, field: 'buf');
    }
    return null;
  }

  /// Canonical string matching `cattunnel-pad/src/scheme.rs:427-446`.
  String toCanonicalString() {
    if (!isEnabled && cap == 0) {
      return '';
    }
    final parts = <String>['v=$version'];
    for (final kind in PadClassKind.values) {
      final formatted = ruleFor(kind).formatCanonical(kind.key);
      if (formatted != null) parts.add(formatted);
    }
    if (cap > 0) parts.add('cap=$cap');
    if (streamBudget > 0) parts.add('sbuf=$streamBudget');
    if (sessionBudget > 0) parts.add('buf=$sessionBudget');
    return parts.join(';');
  }

  /// Formats current fields including in-progress invalid values (e.g. `min == max > 0`
  /// or `cap=512`), returning `''` only when everything is off/zero.
  String toDraftString() {
    if (!hasAnyRule && cap == 0 && streamBudget == 0 && sessionBudget == 0) {
      return '';
    }
    final parts = <String>['v=$version'];
    for (final kind in PadClassKind.values) {
      final formatted = ruleFor(kind).formatRaw(kind.key);
      if (formatted != null) parts.add(formatted);
    }
    if (cap != 0) parts.add('cap=$cap');
    if (streamBudget != 0) parts.add('sbuf=$streamBudget');
    if (sessionBudget != 0) parts.add('buf=$sessionBudget');
    return parts.join(';');
  }

  static PadScheme? tryParse(String raw) {
    final res = parse(raw);
    return res.isValid ? res.scheme : null;
  }

  /// Parses [raw] and validates it against all `cattunnel-pad` bounds.
  /// When syntax is valid but a value violates bounds (e.g. `min == max > 0`),
  /// the returned [PadSchemeParseResult] carries both `error` and the parsed `scheme`
  /// so the UI can populate fields and highlight the offending rule.
  static PadSchemeParseResult parse(String raw) {
    final s = raw.trim();
    if (s.isEmpty) {
      return const PadSchemeParseResult.ok(PadScheme.off);
    }
    if (s.length > maxStrLen) {
      return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.tooLong));
    }
    if (!_allowedChars.hasMatch(s)) {
      return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.invalidChars));
    }

    var tls = PadClassRule.off;
    var hdr = PadClassRule.off;
    var ctrl = PadClassRule.off;
    var data = PadClassRule.off;
    var cap = 0;
    var sbuf = 0;
    var buf = 0;
    var sawVersion = false;

    for (final token in s.split(';')) {
      if (token.isEmpty) continue;
      final eq = token.indexOf('=');
      if (eq <= 0) {
        return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.malformedToken));
      }
      final key = token.substring(0, eq);
      final val = token.substring(eq + 1);

      switch (key) {
        case 'v':
          final v = int.tryParse(val);
          if (v == null) {
            return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.malformedToken, field: 'v'));
          }
          if (v != version) {
            return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.unsupportedVersion, field: 'v'));
          }
          sawVersion = true;
        case 'tls':
          final parsed = _parseClassRule(val, 'tls');
          if (parsed.error != null) return PadSchemeParseResult.err(parsed.error);
          tls = parsed.rule!;
        case 'hdr':
          final parsed = _parseClassRule(val, 'hdr');
          if (parsed.error != null) return PadSchemeParseResult.err(parsed.error);
          hdr = parsed.rule!;
        case 'ctrl':
          final parsed = _parseClassRule(val, 'ctrl');
          if (parsed.error != null) return PadSchemeParseResult.err(parsed.error);
          ctrl = parsed.rule!;
        case 'data':
          final parsed = _parseClassRule(val, 'data');
          if (parsed.error != null) return PadSchemeParseResult.err(parsed.error);
          data = parsed.rule!;
        case 'cap':
          final n = int.tryParse(val);
          if (n == null) {
            return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.malformedToken, field: 'cap'));
          }
          cap = n;
        case 'sbuf':
          final n = int.tryParse(val);
          if (n == null) {
            return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.malformedToken, field: 'sbuf'));
          }
          sbuf = n;
        case 'buf':
          final n = int.tryParse(val);
          if (n == null) {
            return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.malformedToken, field: 'buf'));
          }
          buf = n;
        default:
          return PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.unknownKey, field: key));
      }
    }

    if (!sawVersion) {
      return const PadSchemeParseResult.err(PadSchemeError(PadSchemeErrorKind.missingVersion));
    }

    final scheme = PadScheme(
      tls: tls,
      hdr: hdr,
      ctrl: ctrl,
      data: data,
      cap: cap,
      streamBudget: sbuf,
      sessionBudget: buf,
    );
    final err = scheme.validate();
    if (err != null) {
      return PadSchemeParseResult.err(err, scheme: scheme);
    }
    return PadSchemeParseResult.ok(scheme);
  }

  static ({PadClassRule? rule, PadSchemeError? error}) _parseClassRule(String val, String field) {
    String rangeAndCount = val;
    int probPct = 100;
    final atIdx = val.indexOf('@');
    if (atIdx >= 0) {
      rangeAndCount = val.substring(0, atIdx);
      final pStr = val.substring(atIdx + 1);
      final parsedP = int.tryParse(pStr);
      if (parsedP == null) {
        return (rule: null, error: PadSchemeError(PadSchemeErrorKind.malformedToken, field: field));
      }
      probPct = parsedP;
    }

    final slashIdx = rangeAndCount.indexOf('/');
    if (slashIdx <= 0) {
      return (rule: null, error: PadSchemeError(PadSchemeErrorKind.malformedToken, field: field));
    }
    final rangeStr = rangeAndCount.substring(0, slashIdx);
    final countStr = rangeAndCount.substring(slashIdx + 1);

    final dashIdx = rangeStr.indexOf('-');
    if (dashIdx <= 0) {
      return (rule: null, error: PadSchemeError(PadSchemeErrorKind.malformedToken, field: field));
    }
    final minBytes = int.tryParse(rangeStr.substring(0, dashIdx));
    final maxBytes = int.tryParse(rangeStr.substring(dashIdx + 1));
    if (minBytes == null || maxBytes == null) {
      return (rule: null, error: PadSchemeError(PadSchemeErrorKind.malformedToken, field: field));
    }

    final int count;
    if (countStr == '*') {
      count = PadClassRule.countWildcard;
    } else {
      final parsedCount = int.tryParse(countStr);
      if (parsedCount == null) {
        return (rule: null, error: PadSchemeError(PadSchemeErrorKind.malformedToken, field: field));
      }
      count = parsedCount;
    }

    return (
      rule: PadClassRule(minBytes: minBytes, maxBytes: maxBytes, count: count, probPct: probPct),
      error: null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PadScheme &&
          other.tls == tls &&
          other.hdr == hdr &&
          other.ctrl == ctrl &&
          other.data == data &&
          other.cap == cap &&
          other.streamBudget == streamBudget &&
          other.sessionBudget == sessionBudget;

  @override
  int get hashCode => Object.hash(tls, hdr, ctrl, data, cap, streamBudget, sessionBudget);
}
