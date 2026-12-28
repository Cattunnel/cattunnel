import 'package:flutter/foundation.dart';

/// Grouped view of HTTP/2 traffic-shaping padding parameters on a server.
@immutable
class H2PaddingConfig {
  final int frames;
  final int framesMin;
  final bool perStream;
  final int minBytes;
  final int maxBytes;
  final int streamBytes;
  final int sessionBytes;

  const H2PaddingConfig({
    required this.frames,
    required this.framesMin,
    required this.perStream,
    required this.minBytes,
    required this.maxBytes,
    required this.streamBytes,
    required this.sessionBytes,
  });

  bool get enabled => frames > 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is H2PaddingConfig &&
          other.frames == frames &&
          other.framesMin == framesMin &&
          other.perStream == perStream &&
          other.minBytes == minBytes &&
          other.maxBytes == maxBytes &&
          other.streamBytes == streamBytes &&
          other.sessionBytes == sessionBytes;

  @override
  int get hashCode => Object.hash(
    frames,
    framesMin,
    perStream,
    minBytes,
    maxBytes,
    streamBytes,
    sessionBytes,
  );
}

/// Grouped view of idle-session keepalive and lifetime parameters.
@immutable
class KeepaliveConfig {
  final int intervalSecs;
  final String signal;
  final int sessionLifetimeSecs;

  const KeepaliveConfig({
    required this.intervalSecs,
    required this.signal,
    required this.sessionLifetimeSecs,
  });

  bool get enabled => intervalSecs > 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KeepaliveConfig &&
          other.intervalSecs == intervalSecs &&
          other.signal == signal &&
          other.sessionLifetimeSecs == sessionLifetimeSecs;

  @override
  int get hashCode => Object.hash(intervalSecs, signal, sessionLifetimeSecs);
}

/// Grouped view of NineLives (XHTTP + inner encryption + PAD) parameters.
@immutable
class NineLivesConfig {
  final bool enabled;
  final String path;
  final String serverKey;
  final bool encryptionEnabled;
  final int padFrames;
  final int padMinBytes;
  final int padMaxBytes;
  final int padBudget;

  const NineLivesConfig({
    required this.enabled,
    required this.path,
    required this.serverKey,
    required this.encryptionEnabled,
    required this.padFrames,
    required this.padMinBytes,
    required this.padMaxBytes,
    required this.padBudget,
  });

  /// Not gated by [encryptionEnabled]: a server with a key refuses a session
  /// without the key exchange.
  String get effectiveServerKey => enabled ? serverKey : '';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NineLivesConfig &&
          other.enabled == enabled &&
          other.path == path &&
          other.serverKey == serverKey &&
          other.encryptionEnabled == encryptionEnabled &&
          other.padFrames == padFrames &&
          other.padMinBytes == padMinBytes &&
          other.padMaxBytes == padMaxBytes &&
          other.padBudget == padBudget;

  @override
  int get hashCode => Object.hash(
    enabled,
    path,
    serverKey,
    encryptionEnabled,
    padFrames,
    padMinBytes,
    padMaxBytes,
    padBudget,
  );
}

/// Grouped view of timed endpoint IP/SNI rotation parameters.
@immutable
class RotationConfig {
  final List<String> addresses;
  final bool enabled;
  final int minSecs;
  final int maxSecs;

  const RotationConfig({
    required this.addresses,
    required this.enabled,
    required this.minSecs,
    required this.maxSecs,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RotationConfig &&
          listEquals(other.addresses, addresses) &&
          other.enabled == enabled &&
          other.minSecs == minSecs &&
          other.maxSecs == maxSecs;

  @override
  int get hashCode => Object.hash(Object.hashAll(addresses), enabled, minSecs, maxSecs);
}

/// Grouped view of CatTail disguise parameters.
@immutable
class CatTailConfig {
  final bool enabled;
  final String ports;
  final String key;
  final String pattern;

  const CatTailConfig({
    required this.enabled,
    required this.ports,
    required this.key,
    required this.pattern,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatTailConfig &&
          other.enabled == enabled &&
          other.ports == ports &&
          other.key == key &&
          other.pattern == pattern;

  @override
  int get hashCode => Object.hash(enabled, ports, key, pattern);
}
