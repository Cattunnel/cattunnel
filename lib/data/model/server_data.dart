import 'package:flutter/foundation.dart';
import 'package:trusttunnel/common/models/value_data.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/server_transport_configs.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:vpn_plugin/domain/desync_string.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/endpoint.dart';

/// {@template server}
/// A fully resolved VPN server configuration used by the app.
///
/// `Server` combines server connection credentials and transport parameters
/// with the associated []. This is a convenient domain model for
/// UI and business logic where you need both server details and routing rules
/// in one place.
///
/// Instances are immutable and use value-based equality.
/// {@endtemplate}
@immutable
class ServerData {
  /// User-visible server name.
  final String name;

  /// Server IP address (usually IPv4/IPv6 literal as stored by the app).
  final String ipAddress;

  /// Server host name used for TLS (SNI / certificate verification).
  final String domain;

  /// Username used for authentication.
  final String username;

  /// Password used for authentication.
  final String password;

  /// Transport protocol used to communicate with the server.
  final VpnProtocol vpnProtocol;

  /// DNS upstream addresses associated with this server.
  ///
  /// The list is expected to be treated as immutable by callers.
  final List<String> dnsServers;

  /// Routing profile applied when connecting to this server.
  final String routingProfileId;

  /// Whether this server is marked as the currently selected one.
  final bool selected;

  final Certificate? certificate;

  final bool ipv6;

  /// Engine anti-DPI: the first byte of the TLS ClientHello goes out alone,
  /// the rest 25 ms later, so a filter reading the SNI from one packet
  /// misses it. HTTP/2 (TCP) only.
  final bool antiDpi;

  /// With [antiDpi], how the ClientHello goes out (own engine build, patch
  /// 0001-anti-dpi-desync): 0 - the split above, 1..3 - the DPI2 techniques
  /// (engine `anti_dpi_mode`), [antiDpiAuto] - 1, 2, 3 in turn, remembering
  /// what worked for this server and network (see AntiDpiAuto). The upstream
  /// engine ignores 1..3 and does the split.
  final int antiDpiMode;

  static const antiDpiAuto = 4;

  /// [antiDpiMode] for the split in [antiDpiDesync].
  static const antiDpiCustom = 5;

  /// With [antiDpiCustom]: a custom split in byedpi syntax (engine
  /// `anti_dpi_desync`, see DesyncString), normalized; empty otherwise.
  final String antiDpiDesync;

  /// TLS ClientHello fingerprint the engine mimics (engine 1.3 `tls_profile`):
  /// [tlsProfileAuto] - this device's default browser (TlsProfileAuto), or
  /// one of [tlsProfiles].
  final String tlsProfile;

  static const tlsProfileAuto = '';

  static const tlsProfiles = ['chrome', 'chrome_canary', 'firefox', 'okhttp'];

  /// TLS authorization key (engine 1.3 `client_random_auth_key`, hex): part of
  /// the ClientHello random is derived from it and the SNI, so the server
  /// recognizes the client without a fixed prefix on the wire. Empty - off
  /// (then [tlsPrefix], if any, is used).
  final String tlsAuthKey;

  /// The mode the engine gets: 0 without [antiDpi] or for an unknown value.
  int get engineAntiDpiMode => antiDpi && antiDpiMode >= 1 && antiDpiMode <= 3 ? antiDpiMode : 0;

  /// HTTP/2 padding: the first this many frames of every stream carry
  /// 0-255 random bytes (engine `h2_padding_frames`, own build); 0 - off.
  /// Hides the sizes of the tunnel's first requests.
  final int h2PaddingFrames;

  /// What "on" means in the form. The engine draws the number of the frames
  /// of a stream at random from 2 to this value, and the size of every frame
  /// at random from 1 to 256 bytes.
  static const h2PaddingDefaultFrames = 4;

  /// HTTP/2 padding: the lower bound of the number of the padded frames of a
  /// stream (engine `h2_padding_frames_min`). The engine draws the number at
  /// random between this value and [h2PaddingFrames].
  final int h2PaddingFramesMin;

  /// HTTP/2 padding: count the padded frames per stream, not per session
  /// (engine `h2_padding_per_stream`).
  final bool h2PaddingPerStream;

  /// HTTP/2 padding: the lower bound of the junk of a frame, in bytes
  /// (engine `h2_padding_min_bytes`).
  final int h2PaddingMinBytes;

  /// HTTP/2 padding: the upper bound of the junk of a frame, in bytes
  /// (engine `h2_padding_max_bytes`).
  final int h2PaddingMaxBytes;

  /// HTTP/2 padding: the junk budget of a stream, in bytes
  /// (engine `h2_padding_stream_bytes`).
  final int h2PaddingStreamBytes;

  /// HTTP/2 padding: the junk budget of a session, in bytes
  /// (engine `h2_padding_session_bytes`).
  final int h2PaddingSessionBytes;

  /// Keepalive: the base of the interval between the keepalive signals of an
  /// idle session, in seconds (engine `keepalive_interval_secs`); 0 - off.
  /// The engine draws the real interval at random from this value to four
  /// times this value.
  final int keepaliveIntervalSecs;

  /// Keepalive: the signal the client sends on an idle session
  /// (engine `keepalive_signal`): `check` or `ping`; empty - the engine
  /// default (`check`).
  final String keepaliveSignal;

  /// The lifetime of a session, in seconds (engine `session_lifetime_secs`);
  /// 0 - as long as the server keeps it.
  final int sessionLifetimeSecs;

  /// XHTTP: carry the TCP connections of the apps in a pair of HTTP/2 streams
  /// instead of the CONNECT requests (engine `xhttp_enable`); off - the
  /// CONNECT requests.
  final bool xhttpEnabled;

  /// XHTTP: the path prefix of the requests (engine `xhttp_path`); empty -
  /// the engine default (`/api/v2/`).
  final String xhttpPath;

  /// NineLives: the server's public key from the subscription (tag 0x51,
  /// engine `xhttp_server_key`). Empty - the server sent no key.
  final String xhttpServerKey;

  /// NineLives: uplink PAD frame parameters (tags 0x5A..0x5D, 0 frames = off).
  final int xhttpPadFrames;
  final int xhttpPadMinBytes;
  final int xhttpPadMaxBytes;
  final int xhttpPadBudget;

  /// Effective user-selected upload frame + XMUX settings (tags 0x5E..0x71).
  final TransportTuning transportTuning;

  /// Server-key ceiling imported from `tt://` (manual values are clamped to this).
  final TransportTuning transportLimits;

  /// Values sent to the engine: always clamped to [transportLimits].
  TransportTuning get effectiveTransportTuning => transportTuning.clampToCeiling(transportLimits);

  /// Unified pad module fields (tags 0x72..0x74); defaults populated when tags are absent.
  String get padMode => effectiveTransportTuning.padMode;
  String get padScheme => effectiveTransportTuning.padScheme;
  bool get xhttpTlsPad => effectiveTransportTuning.xhttpTlsPad;

  /// Ready SNI names without the main one (subscription tag 0x52, engine
  /// `sni_pool`), so the parallel TLS sessions of a pool present different
  /// names. Empty - the engine uses one name.
  final List<String> sniPool;

  /// 9a: the servers of the timed rotation from tag 0x53 or a local edit,
  /// each `host:port` or `host:port sni1 sni2` (see Endpoint). The switch
  /// may be off while the list is kept for later.
  final List<String> rotationAddresses;
  final bool rotationEnabled;

  /// 9a: the range of the random rotation term, seconds; 0 - the session lifetime.
  final int rotationMinSecs;
  final int rotationMaxSecs;

  /// CatTail, the noisy disguise (tags 0x56-0x59, see Endpoint). The
  /// subscription gives the default, a manual change needs "above the subscription".
  final bool cattailEnabled;
  final String cattailPorts;
  final String cattailKey;
  final String cattailPattern;

  /// NineLives: encrypt the XHTTP body inside TLS (the local switch). The key
  /// itself is kept when this is off, only the engine does not get it.
  final bool xhttpEncryptionEnabled;

  /// QUIC off: the engine refuses UDP to port 443 (`block_quic`, own build),
  /// browsers and apps fall back to TCP inside the tunnel.
  final bool blockQuic;

  /// The NineLives key the engine gets whenever XHTTP is on (owner 13.12: a key
  /// on the server means encryption is required, no key means TLS only).
  /// [xhttpEncryptionEnabled] is kept in the database for old rows only: a 1.5.10
  /// server with a key refuses a session without the key exchange.
  String get engineXhttpServerKey => nineLivesConfig.effectiveServerKey;

  H2PaddingConfig get h2PaddingConfig => H2PaddingConfig(
    frames: h2PaddingFrames,
    framesMin: h2PaddingFramesMin,
    perStream: h2PaddingPerStream,
    minBytes: h2PaddingMinBytes,
    maxBytes: h2PaddingMaxBytes,
    streamBytes: h2PaddingStreamBytes,
    sessionBytes: h2PaddingSessionBytes,
  );

  KeepaliveConfig get keepaliveConfig => KeepaliveConfig(
    intervalSecs: keepaliveIntervalSecs,
    signal: keepaliveSignal,
    sessionLifetimeSecs: sessionLifetimeSecs,
  );

  NineLivesConfig get nineLivesConfig => NineLivesConfig(
    enabled: xhttpEnabled,
    path: xhttpPath,
    serverKey: xhttpServerKey,
    encryptionEnabled: xhttpEncryptionEnabled,
    padFrames: xhttpPadFrames,
    padMinBytes: xhttpPadMinBytes,
    padMaxBytes: xhttpPadMaxBytes,
    padBudget: xhttpPadBudget,
  );

  RotationConfig get rotationConfig => RotationConfig(
    addresses: rotationAddresses,
    enabled: rotationEnabled,
    minSecs: rotationMinSecs,
    maxSecs: rotationMaxSecs,
  );

  CatTailConfig get catTailConfig => CatTailConfig(
    enabled: cattailEnabled,
    ports: cattailPorts,
    key: cattailKey,
    pattern: cattailPattern,
  );

  /// The custom split the engine gets: empty unless [antiDpiCustom] with a
  /// valid string (an invalid one would make the engine reject the key).
  String get engineAntiDpiDesync =>
      antiDpi && antiDpiMode == antiDpiCustom && DesyncString.validate(antiDpiDesync) == null
      ? DesyncString.normalize(antiDpiDesync)
      : '';

  /// A key with a Russian exit, for people abroad: only Russian apps go
  /// through it, everything else directly (the reverse of the usual rule).
  final bool ruExit;

  final String? tlsPrefix;

  final String? customSni;

  /// Display name of the subscription that manages this server, if any.
  ///
  /// `null` means the server was added manually and is never touched by a
  /// subscription refresh.
  final String? subscriptionName;

  final String? subscriptionId;
  final bool subscriptionOverride;

  /// The subscription no longer lists this server, but it is selected, so the
  /// row stays until another server is selected.
  final bool missingFromSubscription;

  /// Home server (P2P) settings; null for an ordinary server.
  final ServerP2pData? p2p;

  /// Whether this entry is a Home (P2P) server.
  bool get isP2p => p2p != null;

  /// {@macro server}
  const ServerData({
    required this.name,
    required this.ipAddress,
    required this.domain,
    required this.username,
    required this.password,
    required this.vpnProtocol,
    required this.dnsServers,
    required this.routingProfileId,
    required this.ipv6,
    this.antiDpi = false,
    this.antiDpiMode = 0,
    this.tlsProfile = tlsProfileAuto,
    this.tlsAuthKey = '',
    this.antiDpiDesync = '',
    this.h2PaddingFrames = 0,
    this.h2PaddingFramesMin = Endpoint.h2PaddingFramesMinDefault,
    this.h2PaddingPerStream = true,
    this.h2PaddingMinBytes = Endpoint.h2PaddingMinBytesDefault,
    this.h2PaddingMaxBytes = Endpoint.h2PaddingMaxBytesDefault,
    this.h2PaddingStreamBytes = Endpoint.h2PaddingStreamBytesDefault,
    this.h2PaddingSessionBytes = Endpoint.h2PaddingSessionBytesDefault,
    this.keepaliveIntervalSecs = 0,
    this.keepaliveSignal = '',
    this.sessionLifetimeSecs = 0,
    this.xhttpEnabled = false,
    this.xhttpPath = '',
    this.xhttpServerKey = '',
    this.xhttpPadFrames = 0,
    this.xhttpPadMinBytes = Endpoint.xhttpPadMinBytesDefault,
    this.xhttpPadMaxBytes = Endpoint.xhttpPadMaxBytesDefault,
    this.xhttpPadBudget = Endpoint.xhttpPadBudgetDefault,
    this.transportTuning = const TransportTuning(),
    this.transportLimits = const TransportTuning(),
    this.sniPool = const [],
    this.rotationAddresses = const [],
    this.rotationEnabled = false,
    this.rotationMinSecs = 0,
    this.rotationMaxSecs = 0,
    this.cattailEnabled = false,
    this.cattailPorts = '',
    this.cattailKey = '',
    this.cattailPattern = '',
    this.xhttpEncryptionEnabled = true,
    this.blockQuic = false,
    this.ruExit = false,
    this.certificate,
    this.tlsPrefix,
    this.customSni,
    this.selected = false,
    this.subscriptionName,
    this.subscriptionId,
    this.subscriptionOverride = false,
    this.missingFromSubscription = false,
    this.p2p,
  });

  const ServerData.empty({
    this.name = '',
    this.ipAddress = '',
    this.domain = '',
    this.username = '',
    this.password = '',
    this.vpnProtocol = VpnProtocol.http2,
    this.dnsServers = const [],
    this.routingProfileId = '',
    this.ipv6 = true,
    this.antiDpi = false,
    this.antiDpiMode = 0,
    this.tlsProfile = tlsProfileAuto,
    this.tlsAuthKey = '',
    this.antiDpiDesync = '',
    this.h2PaddingFrames = 0,
    this.h2PaddingFramesMin = Endpoint.h2PaddingFramesMinDefault,
    this.h2PaddingPerStream = true,
    this.h2PaddingMinBytes = Endpoint.h2PaddingMinBytesDefault,
    this.h2PaddingMaxBytes = Endpoint.h2PaddingMaxBytesDefault,
    this.h2PaddingStreamBytes = Endpoint.h2PaddingStreamBytesDefault,
    this.h2PaddingSessionBytes = Endpoint.h2PaddingSessionBytesDefault,
    this.keepaliveIntervalSecs = 0,
    this.keepaliveSignal = '',
    this.sessionLifetimeSecs = 0,
    this.xhttpEnabled = false,
    this.xhttpPath = '',
    this.xhttpServerKey = '',
    this.xhttpPadFrames = 0,
    this.xhttpPadMinBytes = Endpoint.xhttpPadMinBytesDefault,
    this.xhttpPadMaxBytes = Endpoint.xhttpPadMaxBytesDefault,
    this.xhttpPadBudget = Endpoint.xhttpPadBudgetDefault,
    this.transportTuning = const TransportTuning(),
    this.transportLimits = const TransportTuning(),
    this.sniPool = const [],
    this.rotationAddresses = const [],
    this.rotationEnabled = false,
    this.rotationMinSecs = 0,
    this.rotationMaxSecs = 0,
    this.cattailEnabled = false,
    this.cattailPorts = '',
    this.cattailKey = '',
    this.cattailPattern = '',
    this.xhttpEncryptionEnabled = true,
    this.blockQuic = false,
    this.ruExit = false,
    this.certificate,
    this.tlsPrefix,
    this.customSni,
    this.selected = false,
    this.subscriptionName,
    this.subscriptionId,
    this.subscriptionOverride = false,
    this.missingFromSubscription = false,
    this.p2p,
  });

  @override
  int get hashCode => Object.hashAll([
    name,
    ipAddress,
    domain,
    username,
    password,
    vpnProtocol,
    Object.hashAll(dnsServers),
    routingProfileId,
    selected,
    certificate,
    ipv6,
    antiDpi,
    antiDpiMode,
    tlsProfile,
    tlsAuthKey,
    antiDpiDesync,
    h2PaddingFrames,
    h2PaddingFramesMin,
    h2PaddingPerStream,
    h2PaddingMinBytes,
    h2PaddingMaxBytes,
    h2PaddingStreamBytes,
    h2PaddingSessionBytes,
    keepaliveIntervalSecs,
    keepaliveSignal,
    sessionLifetimeSecs,
    xhttpEnabled,
    xhttpPath,
    xhttpServerKey,
    xhttpPadFrames,
    xhttpPadMinBytes,
    xhttpPadMaxBytes,
    xhttpPadBudget,
    transportTuning,
    transportLimits,
    sniPool,
    Object.hashAll(rotationAddresses),
    rotationEnabled,
    rotationMinSecs,
    rotationMaxSecs,
    cattailEnabled,
    cattailPorts,
    cattailKey,
    cattailPattern,
    xhttpEncryptionEnabled,
    blockQuic,
    ruExit,
    tlsPrefix,
    customSni,
    subscriptionName,
    subscriptionId,
    subscriptionOverride,
    missingFromSubscription,
    p2p,
  ]);

  @override
  String toString() =>
      'ServerData('
      'name: $name, '
      'ipAddress: $ipAddress, '
      'domain: $domain, '
      'customSni: $customSni, '
      'username: $username, '
      'vpnProtocol: $vpnProtocol, '
      'dnsServers: $dnsServers, '
      'routingProfile: $routingProfileId, '
      'selected: $selected,'
      'ipv6: $ipv6,'
      'antiDpi: $antiDpi,'
      'antiDpiMode: $antiDpiMode,'
      'tlsProfile: $tlsProfile,'
      'tlsAuthKey: ${tlsAuthKey.isEmpty ? '' : '***'},'
      'antiDpiDesync: $antiDpiDesync,'
      'h2PaddingFrames: $h2PaddingFrames,'
      'h2PaddingFramesMin: $h2PaddingFramesMin,'
      'h2PaddingPerStream: $h2PaddingPerStream,'
      'h2PaddingMinBytes: $h2PaddingMinBytes,'
      'h2PaddingMaxBytes: $h2PaddingMaxBytes,'
      'h2PaddingStreamBytes: $h2PaddingStreamBytes,'
      'h2PaddingSessionBytes: $h2PaddingSessionBytes,'
      'keepaliveIntervalSecs: $keepaliveIntervalSecs,'
      'keepaliveSignal: $keepaliveSignal,'
      'sessionLifetimeSecs: $sessionLifetimeSecs,'
      'xhttpEnabled: $xhttpEnabled,'
      'xhttpPath: $xhttpPath,'
      'xhttpServerKey: ${xhttpServerKey.isEmpty ? '' : '***'},'
      'xhttpPadFrames: $xhttpPadFrames,'
      'xhttpPadMinBytes: $xhttpPadMinBytes,'
      'xhttpPadMaxBytes: $xhttpPadMaxBytes,'
      'xhttpPadBudget: $xhttpPadBudget,'
      'transportTuning: $transportTuning,'
      'transportLimits: $transportLimits,'
      'sniPool: $sniPool,'
      'rotationAddresses: $rotationAddresses,'
      'rotationEnabled: $rotationEnabled,'
      'rotationMinSecs: $rotationMinSecs,'
      'rotationMaxSecs: $rotationMaxSecs,'
      'cattailEnabled: $cattailEnabled,'
      'cattailPorts: $cattailPorts,'
      'cattailKey: ${cattailKey.isEmpty ? '' : '***'},'
      'cattailPattern: $cattailPattern,'
      'xhttpEncryptionEnabled: $xhttpEncryptionEnabled,'
      'blockQuic: $blockQuic,'
      'ruExit: $ruExit,'
      'tlsPrefix: $tlsPrefix,'
      'certificate: $certificate,'
      'subscriptionName: $subscriptionName,'
      'p2p: $p2p,'
      ')';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ServerData &&
        other.name.trim() == name.trim() &&
        other.ipAddress == ipAddress &&
        other.domain == domain &&
        other.username == username &&
        other.password == password &&
        other.vpnProtocol == vpnProtocol &&
        listEquals(other.dnsServers, dnsServers) &&
        other.routingProfileId == routingProfileId &&
        other.selected == selected &&
        other.ipv6 == ipv6 &&
        other.antiDpi == antiDpi &&
        other.antiDpiMode == antiDpiMode &&
        other.tlsProfile == tlsProfile &&
        other.tlsAuthKey == tlsAuthKey &&
        other.antiDpiDesync == antiDpiDesync &&
        other.h2PaddingFrames == h2PaddingFrames &&
        other.h2PaddingFramesMin == h2PaddingFramesMin &&
        other.h2PaddingPerStream == h2PaddingPerStream &&
        other.h2PaddingMinBytes == h2PaddingMinBytes &&
        other.h2PaddingMaxBytes == h2PaddingMaxBytes &&
        other.h2PaddingStreamBytes == h2PaddingStreamBytes &&
        other.h2PaddingSessionBytes == h2PaddingSessionBytes &&
        other.keepaliveIntervalSecs == keepaliveIntervalSecs &&
        other.keepaliveSignal == keepaliveSignal &&
        other.sessionLifetimeSecs == sessionLifetimeSecs &&
        other.xhttpEnabled == xhttpEnabled &&
        other.xhttpPath == xhttpPath &&
        other.xhttpServerKey == xhttpServerKey &&
        other.xhttpPadFrames == xhttpPadFrames &&
        other.xhttpPadMinBytes == xhttpPadMinBytes &&
        other.xhttpPadMaxBytes == xhttpPadMaxBytes &&
        other.xhttpPadBudget == xhttpPadBudget &&
        other.transportTuning == transportTuning &&
        other.transportLimits == transportLimits &&
        listEquals(other.sniPool, sniPool) &&
        listEquals(other.rotationAddresses, rotationAddresses) &&
        other.rotationEnabled == rotationEnabled &&
        other.rotationMinSecs == rotationMinSecs &&
        other.rotationMaxSecs == rotationMaxSecs &&
        other.cattailEnabled == cattailEnabled &&
        other.cattailPorts == cattailPorts &&
        other.cattailKey == cattailKey &&
        other.cattailPattern == cattailPattern &&
        other.xhttpEncryptionEnabled == xhttpEncryptionEnabled &&
        other.blockQuic == blockQuic &&
        other.ruExit == ruExit &&
        other.tlsPrefix == tlsPrefix &&
        other.certificate == certificate &&
        other.customSni == customSni &&
        other.subscriptionName == subscriptionName &&
        other.subscriptionId == subscriptionId &&
        other.subscriptionOverride == subscriptionOverride &&
        other.missingFromSubscription == missingFromSubscription &&
        other.p2p == p2p;
  }

  /// Creates a copy of this server with the given fields replaced.
  ///
  /// Fields that are not provided retain their original values.
  ServerData copyWith({
    bool? subscriptionOverride,
    String? name,
    String? ipAddress,
    String? domain,
    String? username,
    String? password,
    VpnProtocol? vpnProtocol,
    List<String>? dnsServers,
    String? routingProfileId,
    bool? selected,
    bool? ipv6,
    bool? antiDpi,
    int? antiDpiMode,
    String? tlsProfile,
    String? tlsAuthKey,
    String? antiDpiDesync,
    int? h2PaddingFrames,
    int? h2PaddingFramesMin,
    bool? h2PaddingPerStream,
    int? h2PaddingMinBytes,
    int? h2PaddingMaxBytes,
    int? h2PaddingStreamBytes,
    int? h2PaddingSessionBytes,
    int? keepaliveIntervalSecs,
    String? keepaliveSignal,
    int? sessionLifetimeSecs,
    bool? xhttpEnabled,
    String? xhttpPath,
    String? xhttpServerKey,
    int? xhttpPadFrames,
    int? xhttpPadMinBytes,
    int? xhttpPadMaxBytes,
    int? xhttpPadBudget,
    TransportTuning? transportTuning,
    TransportTuning? transportLimits,
    List<String>? sniPool,
    List<String>? rotationAddresses,
    bool? rotationEnabled,
    int? rotationMinSecs,
    int? rotationMaxSecs,
    bool? cattailEnabled,
    String? cattailPorts,
    String? cattailKey,
    String? cattailPattern,
    bool? xhttpEncryptionEnabled,
    bool? blockQuic,
    bool? ruExit,
    ValueData<Certificate>? certificate,
    ValueData<String>? tlsPrefix,
    ValueData<String>? customSni,
    ValueData<ServerP2pData>? p2p,
  }) => ServerData(
    name: name ?? this.name,
    ipAddress: ipAddress ?? this.ipAddress,
    domain: domain ?? this.domain,
    username: username ?? this.username,
    password: password ?? this.password,
    vpnProtocol: vpnProtocol ?? this.vpnProtocol,
    dnsServers: dnsServers ?? this.dnsServers,
    routingProfileId: routingProfileId ?? this.routingProfileId,
    selected: selected ?? this.selected,
    ipv6: ipv6 ?? this.ipv6,
    antiDpi: antiDpi ?? this.antiDpi,
    antiDpiMode: antiDpiMode ?? this.antiDpiMode,
    tlsProfile: tlsProfile ?? this.tlsProfile,
    tlsAuthKey: tlsAuthKey ?? this.tlsAuthKey,
    antiDpiDesync: antiDpiDesync ?? this.antiDpiDesync,
    h2PaddingFrames: h2PaddingFrames ?? this.h2PaddingFrames,
    h2PaddingFramesMin: h2PaddingFramesMin ?? this.h2PaddingFramesMin,
    h2PaddingPerStream: h2PaddingPerStream ?? this.h2PaddingPerStream,
    h2PaddingMinBytes: h2PaddingMinBytes ?? this.h2PaddingMinBytes,
    h2PaddingMaxBytes: h2PaddingMaxBytes ?? this.h2PaddingMaxBytes,
    h2PaddingStreamBytes: h2PaddingStreamBytes ?? this.h2PaddingStreamBytes,
    h2PaddingSessionBytes: h2PaddingSessionBytes ?? this.h2PaddingSessionBytes,
    keepaliveIntervalSecs: keepaliveIntervalSecs ?? this.keepaliveIntervalSecs,
    keepaliveSignal: keepaliveSignal ?? this.keepaliveSignal,
    sessionLifetimeSecs: sessionLifetimeSecs ?? this.sessionLifetimeSecs,
    xhttpEnabled: xhttpEnabled ?? this.xhttpEnabled,
    xhttpPath: xhttpPath ?? this.xhttpPath,
    xhttpServerKey: xhttpServerKey ?? this.xhttpServerKey,
    xhttpPadFrames: xhttpPadFrames ?? this.xhttpPadFrames,
    xhttpPadMinBytes: xhttpPadMinBytes ?? this.xhttpPadMinBytes,
    xhttpPadMaxBytes: xhttpPadMaxBytes ?? this.xhttpPadMaxBytes,
    xhttpPadBudget: xhttpPadBudget ?? this.xhttpPadBudget,
    transportTuning: transportTuning ?? this.transportTuning,
    transportLimits: transportLimits ?? this.transportLimits,
    sniPool: sniPool ?? this.sniPool,
    rotationAddresses: rotationAddresses ?? this.rotationAddresses,
    rotationEnabled: rotationEnabled ?? this.rotationEnabled,
    rotationMinSecs: rotationMinSecs ?? this.rotationMinSecs,
    rotationMaxSecs: rotationMaxSecs ?? this.rotationMaxSecs,
    cattailEnabled: cattailEnabled ?? this.cattailEnabled,
    cattailPorts: cattailPorts ?? this.cattailPorts,
    cattailKey: cattailKey ?? this.cattailKey,
    cattailPattern: cattailPattern ?? this.cattailPattern,
    xhttpEncryptionEnabled: xhttpEncryptionEnabled ?? this.xhttpEncryptionEnabled,
    blockQuic: blockQuic ?? this.blockQuic,
    ruExit: ruExit ?? this.ruExit,
    certificate: certificate != null ? certificate.value : this.certificate,
    tlsPrefix: tlsPrefix != null ? tlsPrefix.value : this.tlsPrefix,
    customSni: customSni != null ? customSni.value : this.customSni,
    subscriptionName: subscriptionName,
    subscriptionId: subscriptionId,
    subscriptionOverride: subscriptionOverride ?? this.subscriptionOverride,
    missingFromSubscription: missingFromSubscription,
    p2p: p2p != null ? p2p.value : this.p2p,
  );
}
