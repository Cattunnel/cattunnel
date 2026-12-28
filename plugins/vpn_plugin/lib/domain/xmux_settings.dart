import 'dart:convert';
import 'dart:developer' as developer;

abstract final class TransportLog {
  static void Function(String message)? writer;

  static void warning(String message) {
    developer.log(message, name: 'transport');
    writer?.call(message);
  }
}

/// Client-to-server HTTP/2 DATA frame bounds (bytes) shared with engine/server.
final class UploadFrameBounds {
  const UploadFrameBounds._();

  static const int minBytes = 1024;
  static const int maxBytes = 16375;
  static const int defaultBytes = maxBytes;

  static int normalize(int? value) {
    if (value == null || value <= 0 || value > maxBytes) return defaultBytes;
    return value < minBytes ? minBytes : value;
  }

  /// Client can only reduce below the ceiling from the server key.
  static int clampToCeiling(int requested, int ceiling) {
    final effReq = normalize(requested);
    final effCeil = normalize(ceiling);
    return effReq < effCeil ? effReq : effCeil;
  }
}

/// Configurable XMUX (TLS pool) policy for one protocol (CONNECT or XHTTP).
final class XmuxSettings {
  static const int connsMinBound = 1;
  static const int connsMaxBound = 16;
  static const int streamsMinBound = 1;
  static const int streamsMaxBound = 256;
  static const int pauseMinMsBound = 100;
  static const int pauseMaxMsBound = 60000;
  static const int handshakesPerMinMinBound = 1;
  static const int handshakesPerMinMaxBound = 30;
  static const int lifetimeMinSecsBound = 60;
  static const int lifetimeMaxSecsBound = 86400;

  static const XmuxSettings connectDefault = XmuxSettings(
    connsMin: 2,
    connsMax: 4,
    streamsMin: 24,
    streamsMax: 48,
    handshakePauseMinMs: 2000,
    handshakePauseMaxMs: 6000,
    handshakesPerMin: 3,
    tlsLifetimeMinSecs: 0,
    tlsLifetimeMaxSecs: 0,
  );

  static const XmuxSettings xhttpDefault = XmuxSettings(
    connsMin: 2,
    connsMax: 4,
    streamsMin: 0,
    streamsMax: 0,
    handshakePauseMinMs: 2000,
    handshakePauseMaxMs: 6000,
    handshakesPerMin: 3,
    tlsLifetimeMinSecs: 1800,
    tlsLifetimeMaxSecs: 3000,
  );

  final int connsMin;
  final int connsMax;
  final int streamsMin;
  final int streamsMax;
  final int handshakePauseMinMs;
  final int handshakePauseMaxMs;
  final int handshakesPerMin;
  final int tlsLifetimeMinSecs;
  final int tlsLifetimeMaxSecs;

  const XmuxSettings({
    required this.connsMin,
    required this.connsMax,
    required this.streamsMin,
    required this.streamsMax,
    required this.handshakePauseMinMs,
    required this.handshakePauseMaxMs,
    required this.handshakesPerMin,
    required this.tlsLifetimeMinSecs,
    required this.tlsLifetimeMaxSecs,
  });

  XmuxSettings copyWith({
    int? connsMin,
    int? connsMax,
    int? streamsMin,
    int? streamsMax,
    int? handshakePauseMinMs,
    int? handshakePauseMaxMs,
    int? handshakesPerMin,
    int? tlsLifetimeMinSecs,
    int? tlsLifetimeMaxSecs,
  }) => XmuxSettings(
    connsMin: connsMin ?? this.connsMin,
    connsMax: connsMax ?? this.connsMax,
    streamsMin: streamsMin ?? this.streamsMin,
    streamsMax: streamsMax ?? this.streamsMax,
    handshakePauseMinMs: handshakePauseMinMs ?? this.handshakePauseMinMs,
    handshakePauseMaxMs: handshakePauseMaxMs ?? this.handshakePauseMaxMs,
    handshakesPerMin: handshakesPerMin ?? this.handshakesPerMin,
    tlsLifetimeMinSecs: tlsLifetimeMinSecs ?? this.tlsLifetimeMinSecs,
    tlsLifetimeMaxSecs: tlsLifetimeMaxSecs ?? this.tlsLifetimeMaxSecs,
  );

  XmuxSettings normalize({required bool isXhttp}) {
    final d = isXhttp ? xhttpDefault : connectDefault;
    final cMin = (connsMin <= 0 ? d.connsMin : connsMin).clamp(connsMinBound, connsMaxBound);
    var cMax = (connsMax <= 0 ? d.connsMax : connsMax).clamp(connsMinBound, connsMaxBound);
    if (cMax < cMin) cMax = cMin;

    int sMin;
    int sMax;
    if (isXhttp && streamsMin == 0 && streamsMax == 0) {
      sMin = 0;
      sMax = 0;
    } else {
      final rawMin = streamsMin <= 0 ? (isXhttp ? streamsMax : d.streamsMin) : streamsMin;
      final rawMax = streamsMax <= 0 ? (isXhttp ? streamsMin : d.streamsMax) : streamsMax;
      sMin = rawMin.clamp(streamsMinBound, streamsMaxBound);
      sMax = rawMax.clamp(streamsMinBound, streamsMaxBound);
      if (sMax < sMin) sMax = sMin;
    }

    final pMin = (handshakePauseMinMs <= 0 ? d.handshakePauseMinMs : handshakePauseMinMs)
        .clamp(pauseMinMsBound, pauseMaxMsBound);
    var pMax = (handshakePauseMaxMs <= 0 ? d.handshakePauseMaxMs : handshakePauseMaxMs)
        .clamp(pauseMinMsBound, pauseMaxMsBound);
    if (pMax < pMin) pMax = pMin;

    final hpm = (handshakesPerMin <= 0 ? d.handshakesPerMin : handshakesPerMin)
        .clamp(handshakesPerMinMinBound, handshakesPerMinMaxBound);

    int lMin;
    int lMax;
    if (!isXhttp && tlsLifetimeMinSecs == 0 && tlsLifetimeMaxSecs == 0) {
      lMin = 0;
      lMax = 0;
    } else {
      final rawLMin = tlsLifetimeMinSecs <= 0
          ? (isXhttp ? d.tlsLifetimeMinSecs : tlsLifetimeMaxSecs)
          : tlsLifetimeMinSecs;
      final rawLMax = tlsLifetimeMaxSecs <= 0
          ? (isXhttp ? d.tlsLifetimeMaxSecs : tlsLifetimeMinSecs)
          : tlsLifetimeMaxSecs;
      lMin = rawLMin.clamp(lifetimeMinSecsBound, lifetimeMaxSecsBound);
      lMax = rawLMax.clamp(lifetimeMinSecsBound, lifetimeMaxSecsBound);
      if (lMax < lMin) lMax = lMin;
    }

    return XmuxSettings(
      connsMin: cMin,
      connsMax: cMax,
      streamsMin: sMin,
      streamsMax: sMax,
      handshakePauseMinMs: pMin,
      handshakePauseMaxMs: pMax,
      handshakesPerMin: hpm,
      tlsLifetimeMinSecs: lMin,
      tlsLifetimeMaxSecs: lMax,
    );
  }

  /// Clamp manual values so they never exceed the server-key ceiling (same rules as engine `vpn_xmux_clamp_to_ceiling`).
  XmuxSettings clampToCeiling(XmuxSettings ceiling, {required bool isXhttp}) {
    final r = normalize(isXhttp: isXhttp);
    final c = ceiling.normalize(isXhttp: isXhttp);

    final cMax = r.connsMax > c.connsMax ? c.connsMax : r.connsMax;
    final cMin = r.connsMin > cMax ? cMax : r.connsMin;

    var sMin = r.streamsMin;
    var sMax = r.streamsMax;
    if (c.streamsMax > 0) {
      if (sMax == 0 || sMax > c.streamsMax) sMax = c.streamsMax;
      if (sMin == 0 || sMin > sMax) sMin = c.streamsMin < sMax ? c.streamsMin : sMax;
    }

    final pMin = r.handshakePauseMinMs < c.handshakePauseMinMs ? c.handshakePauseMinMs : r.handshakePauseMinMs;
    final pMax = r.handshakePauseMaxMs < pMin ? pMin : r.handshakePauseMaxMs;

    final hpm = r.handshakesPerMin > c.handshakesPerMin ? c.handshakesPerMin : r.handshakesPerMin;

    var lMin = r.tlsLifetimeMinSecs;
    var lMax = r.tlsLifetimeMaxSecs;
    if (c.tlsLifetimeMaxSecs > 0) {
      if (lMin == 0 || lMin < c.tlsLifetimeMinSecs) lMin = c.tlsLifetimeMinSecs;
      if (lMin > c.tlsLifetimeMaxSecs) lMin = c.tlsLifetimeMaxSecs;
      if (lMax == 0 || lMax > c.tlsLifetimeMaxSecs) lMax = c.tlsLifetimeMaxSecs;
      if (lMax < lMin) lMax = lMin;
    }

    return XmuxSettings(
      connsMin: cMin,
      connsMax: cMax,
      streamsMin: sMin,
      streamsMax: sMax,
      handshakePauseMinMs: pMin,
      handshakePauseMaxMs: pMax,
      handshakesPerMin: hpm,
      tlsLifetimeMinSecs: lMin,
      tlsLifetimeMaxSecs: lMax,
    );
  }

  Map<String, int> toJson() => {
    'conns_min': connsMin,
    'conns_max': connsMax,
    'streams_min': streamsMin,
    'streams_max': streamsMax,
    'pause_min_ms': handshakePauseMinMs,
    'pause_max_ms': handshakePauseMaxMs,
    'hpm': handshakesPerMin,
    'lifetime_min_secs': tlsLifetimeMinSecs,
    'lifetime_max_secs': tlsLifetimeMaxSecs,
  };

  factory XmuxSettings.fromJson(
    Map<String, Object?>? map, {
    required bool isXhttp,
    String label = 'xmux',
  }) {
    final d = isXhttp ? xhttpDefault : connectDefault;
    if (map == null) return d;
    int read(String k, int fallback) {
      final v = map[k];
      if (v == null) return fallback;
      if (v is int) return v;
      TransportLog.warning('transport tuning: $label.$k is not an integer, default kept');
      return fallback;
    }
    return XmuxSettings(
      connsMin: read('conns_min', d.connsMin),
      connsMax: read('conns_max', d.connsMax),
      streamsMin: read('streams_min', d.streamsMin),
      streamsMax: read('streams_max', d.streamsMax),
      handshakePauseMinMs: read('pause_min_ms', d.handshakePauseMinMs),
      handshakePauseMaxMs: read('pause_max_ms', d.handshakePauseMaxMs),
      handshakesPerMin: read('hpm', d.handshakesPerMin),
      tlsLifetimeMinSecs: read('lifetime_min_secs', d.tlsLifetimeMinSecs),
      tlsLifetimeMaxSecs: read('lifetime_max_secs', d.tlsLifetimeMaxSecs),
    ).normalize(isXhttp: isXhttp);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is XmuxSettings &&
          other.connsMin == connsMin &&
          other.connsMax == connsMax &&
          other.streamsMin == streamsMin &&
          other.streamsMax == streamsMax &&
          other.handshakePauseMinMs == handshakePauseMinMs &&
          other.handshakePauseMaxMs == handshakePauseMaxMs &&
          other.handshakesPerMin == handshakesPerMin &&
          other.tlsLifetimeMinSecs == tlsLifetimeMinSecs &&
          other.tlsLifetimeMaxSecs == tlsLifetimeMaxSecs;

  @override
  int get hashCode => Object.hash(
    connsMin,
    connsMax,
    streamsMin,
    streamsMax,
    handshakePauseMinMs,
    handshakePauseMaxMs,
    handshakesPerMin,
    tlsLifetimeMinSecs,
    tlsLifetimeMaxSecs,
  );
}

/// Unified padding mode for CONNECT (tag 0x72, CatTunnel 1.5.10).
abstract final class PadMode {
  static const String off = 'off';
  static const String tls = 'tls';
  static const String h2 = 'h2';

  static String normalize(String? raw) => switch (raw?.trim().toLowerCase()) {
    tls => tls,
    h2 => h2,
    _ => off,
  };

  static int toTagByte(String mode) => switch (normalize(mode)) {
    tls => 0x01,
    h2 => 0x02,
    _ => 0x00,
  };

  static String fromTagByte(int b) => switch (b) {
    0x01 => tls,
    0x02 => h2,
    _ => off,
  };

  static final RegExp _schemePattern = RegExp(r'^[a-z0-9=;/@*-]{1,256}$');

  static String normalizeScheme(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || !_schemePattern.hasMatch(trimmed)) return '';
    return trimmed;
  }
}

/// Combined per-server upload frame + CONNECT/XHTTP XMUX + pad tuning (tags 0x5E..0x74).
final class TransportTuning {
  final int connectUploadFrame;
  final int xhttpUploadFrame;
  final XmuxSettings connectXmux;
  final XmuxSettings xhttpXmux;
  final String padMode;
  final String padScheme;
  final bool padSchemeCleared;
  final bool xhttpTlsPad;

  const TransportTuning({
    this.connectUploadFrame = UploadFrameBounds.defaultBytes,
    this.xhttpUploadFrame = UploadFrameBounds.defaultBytes,
    this.connectXmux = XmuxSettings.connectDefault,
    this.xhttpXmux = XmuxSettings.xhttpDefault,
    this.padMode = PadMode.off,
    this.padScheme = '',
    this.padSchemeCleared = false,
    this.xhttpTlsPad = false,
  });

  bool get isDefault =>
      connectUploadFrame == UploadFrameBounds.defaultBytes &&
      xhttpUploadFrame == UploadFrameBounds.defaultBytes &&
      connectXmux == XmuxSettings.connectDefault &&
      xhttpXmux == XmuxSettings.xhttpDefault &&
      PadMode.normalize(padMode) == PadMode.off &&
      PadMode.normalizeScheme(padScheme).isEmpty &&
      !padSchemeCleared &&
      !xhttpTlsPad;

  TransportTuning copyWith({
    int? connectUploadFrame,
    int? xhttpUploadFrame,
    XmuxSettings? connectXmux,
    XmuxSettings? xhttpXmux,
    String? padMode,
    String? padScheme,
    bool? padSchemeCleared,
    bool? xhttpTlsPad,
  }) => TransportTuning(
    connectUploadFrame: connectUploadFrame ?? this.connectUploadFrame,
    xhttpUploadFrame: xhttpUploadFrame ?? this.xhttpUploadFrame,
    connectXmux: connectXmux ?? this.connectXmux,
    xhttpXmux: xhttpXmux ?? this.xhttpXmux,
    padMode: padMode ?? this.padMode,
    padScheme: padScheme ?? this.padScheme,
    padSchemeCleared: padSchemeCleared ?? (padScheme != null ? padScheme.trim().isEmpty : this.padSchemeCleared),
    xhttpTlsPad: xhttpTlsPad ?? this.xhttpTlsPad,
  );

  TransportTuning clampToCeiling(TransportTuning ceiling) => TransportTuning(
    connectUploadFrame: UploadFrameBounds.clampToCeiling(connectUploadFrame, ceiling.connectUploadFrame),
    xhttpUploadFrame: UploadFrameBounds.clampToCeiling(xhttpUploadFrame, ceiling.xhttpUploadFrame),
    connectXmux: connectXmux.clampToCeiling(ceiling.connectXmux, isXhttp: false),
    xhttpXmux: xhttpXmux.clampToCeiling(ceiling.xhttpXmux, isXhttp: true),
    padMode: PadMode.normalize(padMode),
    padScheme: padSchemeCleared ? '' : PadMode.normalizeScheme(padScheme.isNotEmpty ? padScheme : ceiling.padScheme),
    padSchemeCleared: padSchemeCleared,
    xhttpTlsPad: xhttpTlsPad,
  );

  /// Compact JSON for DB persistence; returns `''` when all values are at RC defaults.
  String encodeJson() {
    if (isDefault) return '';
    final map = <String, Object>{};
    if (connectUploadFrame != UploadFrameBounds.defaultBytes) {
      map['connect_upload_frame'] = connectUploadFrame;
    }
    if (xhttpUploadFrame != UploadFrameBounds.defaultBytes) {
      map['xhttp_upload_frame'] = xhttpUploadFrame;
    }
    if (connectXmux != XmuxSettings.connectDefault) {
      map['connect_xmux'] = connectXmux.toJson();
    }
    if (xhttpXmux != XmuxSettings.xhttpDefault) {
      map['xhttp_xmux'] = xhttpXmux.toJson();
    }
    final normMode = PadMode.normalize(padMode);
    if (normMode != PadMode.off) {
      map['pad_mode'] = normMode;
    }
    final normScheme = PadMode.normalizeScheme(padScheme);
    if (normScheme.isNotEmpty) {
      map['pad_scheme'] = normScheme;
    } else if (padSchemeCleared) {
      map['pad_scheme_cleared'] = true;
    }
    if (xhttpTlsPad) {
      map['xhttp_tls_pad'] = true;
    }
    return map.isEmpty ? '' : jsonEncode(map);
  }

  static TransportTuning decodeJson(String raw) {
    if (raw.trim().isEmpty) return const TransportTuning();
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on Object {
      TransportLog.warning('transport tuning: invalid JSON, defaults kept');
      return const TransportTuning();
    }
    if (decoded is! Map<String, Object?>) {
      TransportLog.warning('transport tuning: JSON is not an object, defaults kept');
      return const TransportTuning();
    }
    final map = decoded;
    int? readInt(String key) {
      final v = map[key];
      if (v == null) return null;
      if (v is int) return v;
      TransportLog.warning('transport tuning: $key is not an integer, default kept');
      return null;
    }

    XmuxSettings? readXmux(String key, {required bool isXhttp}) {
      final v = map[key];
      if (v == null) return null;
      if (v is! Map) {
        TransportLog.warning('transport tuning: $key is not an object, default kept');
        return null;
      }
      return XmuxSettings.fromJson(v.cast<String, Object?>(), isXhttp: isXhttp, label: key);
    }

    final rawPadMode = map['pad_mode'];
    final rawPadScheme = map['pad_scheme'];
    final rawPadSchemeCleared = map['pad_scheme_cleared'];
    final rawXhttpTlsPad = map['xhttp_tls_pad'];
    final normScheme = rawPadScheme is String ? PadMode.normalizeScheme(rawPadScheme) : '';

    return TransportTuning(
      connectUploadFrame: UploadFrameBounds.normalize(readInt('connect_upload_frame')),
      xhttpUploadFrame: UploadFrameBounds.normalize(readInt('xhttp_upload_frame')),
      connectXmux: readXmux('connect_xmux', isXhttp: false) ?? XmuxSettings.connectDefault,
      xhttpXmux: readXmux('xhttp_xmux', isXhttp: true) ?? XmuxSettings.xhttpDefault,
      padMode: rawPadMode is String ? PadMode.normalize(rawPadMode) : PadMode.off,
      padScheme: normScheme,
      padSchemeCleared: normScheme.isEmpty && (rawPadSchemeCleared is bool ? rawPadSchemeCleared : false),
      xhttpTlsPad: rawXhttpTlsPad is bool ? rawXhttpTlsPad : false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransportTuning &&
          other.connectUploadFrame == connectUploadFrame &&
          other.xhttpUploadFrame == xhttpUploadFrame &&
          other.connectXmux == connectXmux &&
          other.xhttpXmux == xhttpXmux &&
          PadMode.normalize(other.padMode) == PadMode.normalize(padMode) &&
          PadMode.normalizeScheme(other.padScheme) == PadMode.normalizeScheme(padScheme) &&
          other.padSchemeCleared == padSchemeCleared &&
          other.xhttpTlsPad == xhttpTlsPad;

  @override
  int get hashCode => Object.hash(
    connectUploadFrame,
    xhttpUploadFrame,
    connectXmux,
    xhttpXmux,
    PadMode.normalize(padMode),
    PadMode.normalizeScheme(padScheme),
    padSchemeCleared,
    xhttpTlsPad,
  );
}
