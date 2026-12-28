// configuration_codeconfig.dart
//
// Unified bidirectional codec for the backend INI-like configuration.
//
// This file defines:
// - [ConfigurationCodec], [ConfigurationEncoder], [ConfigurationDecoder]
// - A minimal INI-ish document model ([IniDocument], [IniSection], [IniValue])
//
// The config format is INI-like with sections and key/value pairs.
// Values support TOML-like multiline strings using triple quotes: `""" ... """`.

import 'dart:convert';
import 'dart:io';

import 'package:meta/meta.dart';
import 'package:vpn_plugin/domain/cattail_settings.dart';
import 'package:vpn_plugin/domain/desync_string.dart';
import 'package:vpn_plugin/domain/rotation_addresses.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/configuration_log_level.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/ini_document.dart';
import 'package:vpn_plugin/models/outbound_socks.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';
import 'package:vpn_plugin/models/socks.dart';
import 'package:vpn_plugin/models/tun.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';
import 'package:vpn_plugin/models/vpn_mode.dart';

/// {@category VPN}
/// {@subCategory Configuration}
///
/// Stable backend keys and section names.
///
/// This class is the single source of truth for the textual configuration
/// layout used by [ConfigurationEncoder] and [ConfigurationDecoder].
abstract final class ConfigurationCodecKeys {
  // Top-level keys
  /// Top-level log level key.
  static const logLevel = 'loglevel';

  /// Top-level VPN mode key.
  static const vpnMode = 'vpn_mode';

  /// Top-level kill switch toggle key.
  static const killSwitchEnabled = 'killswitch_enabled';

  /// Top-level post-quantum group toggle key.
  static const postQuantumGroupEnabled = 'post_quantum_group_enabled';

  /// Top-level internal loopback SOCKS5 app-proxy toggle key.
  static const appProxyEnabled = 'app_proxy_enabled';

  /// Top-level exclusions list key.
  static const exclusions = 'exclusions';

  // Sections
  /// `[endpoint]` section name.
  static const endpointSection = 'endpoint';

  /// `[listener]` section name.
  static const listenerSection = 'listener';

  /// `[listener.tun]` section name.
  static const tunSection = 'listener.tun';

  /// `[listener.socks]` section name.
  static const socksSection = 'listener.socks';

  // Endpoint keys
  /// Endpoint name
  static const name = 'name';

  /// Endpoint host name key.
  static const hostname = 'hostname';

  /// Endpoint DNS upstreams list key.
  static const dnsUpStreams = 'dns_upstreams';

  /// Endpoint addresses list key.
  static const addresses = 'addresses';

  /// The last verified "IP:port" of an endpoint given by name.
  static const lastKnownAddress = 'last_known_address';

  /// Endpoint IPv6 capability key.
  static const hasIpv6 = 'has_ipv6';

  /// Endpoint username key.
  static const username = 'username';

  /// Endpoint password key.
  static const password = 'password';

  /// Custom SNI addresses list key.
  static const customSni = 'custom_sni';

  /// Endpoint TLS client random key.
  static const clientRandom = 'client_random';

  /// Endpoint skip verification key.
  static const skipVerification = 'skip_verification';

  /// Endpoint certificate (PEM) key.
  static const certificate = 'certificate';

  /// Endpoint upstream protocol key.
  static const upstreamProtocol = 'upstream_protocol';

  /// Endpoint upstream fallback protocol key.
  static const upstreamFallbackProtocol = 'upstream_fallback_protocol';

  /// Endpoint anti-DPI toggle key.
  static const antiDpi = 'anti_dpi';
  static const antiDpiMode = 'anti_dpi_mode';

  /// Engine 1.3 ClientHello fingerprint (see Endpoint.tlsProfile).
  static const tlsProfile = 'tls_profile';

  /// The values the app writes; the engine knows `openssl`/`default` too,
  /// but those look like no browser at all.
  static const tlsProfiles = {'chrome', 'chrome_canary', 'firefox', 'okhttp'};

  /// Chromium major version mirrored from engine `core/src/utils.cpp` (`sec-ch-ua` and Chrome profile label).
  static const engineChromeMajor = 157;

  /// Engine 1.3 TLS authorization key (see Endpoint.clientRandomAuthKey).
  static const clientRandomAuthKey = 'client_random_auth_key';

  /// A usable key: even-length hex, at least 16 bytes (the setup wizard
  /// refuses shorter ones too).
  static bool isValidAuthKey(String key) =>
      key.length >= 32 && key.length.isEven && RegExp(r'^[0-9a-fA-F]+$').hasMatch(key);

  /// Own engine build: a custom split, see Endpoint.antiDpiDesync.
  static const antiDpiDesync = 'anti_dpi_desync';

  /// Own engine build: HTTP/2 padding, see Endpoint.h2PaddingFrames.
  static const h2PaddingFrames = 'h2_padding_frames';

  /// The engine clamps to this too.
  static const h2PaddingFramesMax = 64;

  /// Own engine build: the lower bound of the number of the padded frames of
  /// a stream, see Endpoint.h2PaddingFramesMin.
  static const h2PaddingFramesMin = 'h2_padding_frames_min';

  /// The engine clamps to this too.
  static const h2PaddingFramesMinMax = 64;

  /// Own engine build: count the padded frames per stream, see
  /// Endpoint.h2PaddingPerStream.
  static const h2PaddingPerStream = 'h2_padding_per_stream';

  /// Own engine build: the lower bound of the junk of a frame, see
  /// Endpoint.h2PaddingMinBytes.
  static const h2PaddingMinBytes = 'h2_padding_min_bytes';

  /// Own engine build: the upper bound of the junk of a frame, see
  /// Endpoint.h2PaddingMaxBytes.
  static const h2PaddingMaxBytes = 'h2_padding_max_bytes';

  /// The engine clamps to this too (the Pad Length field is one byte).
  static const h2PaddingBytesMax = 256;

  /// Own engine build: the junk budget of a stream, see
  /// Endpoint.h2PaddingStreamBytes.
  static const h2PaddingStreamBytes = 'h2_padding_stream_bytes';

  /// Own engine build: the junk budget of a session, see
  /// Endpoint.h2PaddingSessionBytes.
  static const h2PaddingSessionBytes = 'h2_padding_session_bytes';

  /// The engine clamps the budgets to this too.
  static const h2PaddingBytesBudgetMax = 1048576;

  /// Own engine build: the base of the interval between the keepalive
  /// signals of an idle session, see Endpoint.keepaliveIntervalSecs.
  static const keepaliveIntervalSecs = 'keepalive_interval_secs';

  /// The engine clamps to this too.
  static const keepaliveIntervalSecsMax = 3600;

  /// Own engine build: the keepalive signal, see Endpoint.keepaliveSignal.
  static const keepaliveSignal = 'keepalive_signal';

  /// Own engine build: the lifetime of a session, see
  /// Endpoint.sessionLifetimeSecs.
  static const sessionLifetimeSecs = 'session_lifetime_secs';

  /// The engine clamps to this too.
  static const sessionLifetimeSecsMax = 86400;

  /// Own engine build: the XHTTP transport, see Endpoint.xhttpEnabled.
  static const xhttpEnable = 'xhttp_enable';

  /// Own engine build: the path prefix of the XHTTP requests, see
  /// Endpoint.xhttpPath.
  static const xhttpPath = 'xhttp_path';

  /// Own engine build: the public key of the endpoint, see
  /// Endpoint.xhttpServerKey.
  static const xhttpServerKey = 'xhttp_server_key';

  /// NineLives/XHTTP uplink PAD (0x06) configuration keys and bounds.
  static const xhttpPadFrames = 'xhttp_pad_frames';
  static const xhttpPadMinBytes = 'xhttp_pad_min_bytes';
  static const xhttpPadMaxBytes = 'xhttp_pad_max_bytes';
  static const xhttpPadBudget = 'xhttp_pad_budget';
  static const xhttpPadFramesMax = 64;
  static const xhttpPadBytesMax = 1024;
  static const xhttpPadBudgetMax = 65536;

  /// CatTunnel 1.5.10 (127): c2s upload frame & CONNECT/XHTTP XMUX flat keys under `[endpoint]`.
  static const connectUploadFrame = 'connect_upload_frame';
  static const xhttpUploadFrame = 'xhttp_upload_frame';
  static const connectXmuxConnsMin = 'connect_xmux_conns_min';
  static const connectXmuxConnsMax = 'connect_xmux_conns_max';
  static const connectXmuxStreamsMin = 'connect_xmux_streams_min';
  static const connectXmuxStreamsMax = 'connect_xmux_streams_max';
  static const connectXmuxPauseMinMs = 'connect_xmux_pause_min_ms';
  static const connectXmuxPauseMaxMs = 'connect_xmux_pause_max_ms';
  static const connectXmuxHandshakesPerMin = 'connect_xmux_handshakes_per_min';
  static const connectXmuxLifetimeMinSecs = 'connect_xmux_lifetime_min_secs';
  static const connectXmuxLifetimeMaxSecs = 'connect_xmux_lifetime_max_secs';
  static const xhttpXmuxConnsMin = 'xhttp_xmux_conns_min';
  static const xhttpXmuxConnsMax = 'xhttp_xmux_conns_max';
  static const xhttpXmuxStreamsMin = 'xhttp_xmux_streams_min';
  static const xhttpXmuxStreamsMax = 'xhttp_xmux_streams_max';
  static const xhttpXmuxPauseMinMs = 'xhttp_xmux_pause_min_ms';
  static const xhttpXmuxPauseMaxMs = 'xhttp_xmux_pause_max_ms';
  static const xhttpXmuxHandshakesPerMin = 'xhttp_xmux_handshakes_per_min';
  static const xhttpXmuxLifetimeMinSecs = 'xhttp_xmux_lifetime_min_secs';
  static const xhttpXmuxLifetimeMaxSecs = 'xhttp_xmux_lifetime_max_secs';

  /// CatTunnel 1.5.10 (134): unified pad module keys under `[endpoint]`.
  static const padMode = 'pad_mode';
  static const padScheme = 'pad_scheme';
  static const xhttpTlsPad = 'xhttp_tls_pad';

  /// CatTunnel: engine `sni_pool` (own build) - ready SNI names without the
  /// main one (see Endpoint.sniPool). Absent - the engine uses one name.
  static const sniPool = 'sni_pool';

  /// The engine's `VPN_SNI_POOL_MAX`.
  static const sniPoolMax = 8;

  /// CatTunnel 9a: one `[[endpoint.rotation]]` table per server of the
  /// timed rotation (subscription tag 0x53), with its `address` and its own
  /// `sni_pool`.
  static const rotationSection = 'endpoint.rotation';
  static const rotationAddress = 'address';
  static const rotationSniPool = 'sni_pool';

  /// CatTunnel 9a: the range of the random rotation term in `[endpoint]`
  /// (tags 0x54/0x55). Absent - the engine takes the session lifetime.
  static const rotationMinSecs = 'rotation_min_secs';
  static const rotationMaxSecs = 'rotation_max_secs';

  /// CatTunnel: the noisy disguise, `[endpoint.cattail]` (tags 0x56-0x59).
  static const cattailSection = 'endpoint.cattail';
  static const cattailEnabled = 'enabled';
  static const cattailPorts = 'ports';
  static const cattailKey = 'key';
  static const cattailPattern = 'pattern';
  static const cattailMaxBurstBytes = 'max_burst_bytes';

  /// A usable endpoint key: base64 of 32 bytes (an Ed25519 public key).
  static bool isValidXhttpServerKey(String key) {
    if (key.length != 44) return false;
    try {
      return base64Decode(key).length == 32;
    } on FormatException {
      return false;
    }
  }

  /// Own engine build: refuse QUIC, see Endpoint.blockQuic.
  static const blockQuic = 'block_quic';

  /// Read from `tt://` links only; never written for the engine.
  static const ruExit = 'ru_exit';

  /// CatTunnel 1.6: a home server, `[endpoint.p2p]` (tags 0x75-0x7A).
  static const p2pSection = 'endpoint.p2p';
  static const p2pEnabled = 'enabled';
  static const p2pKey = 'key';
  static const p2pMask = 'mask';
  static const p2pRendezvous = 'rendezvous';
  static const p2pKnownAddresses = 'known_addresses';

  /// CatTunnel 1.6: the proxy to the server, `[outbound_socks5]`; its
  /// address, username and password have the names of the SOCKS keys below.
  static const outboundSocksSection = 'outbound_socks5';
  static const firstHopAddresses = 'first_hop_addresses';

  // Tun keys
  /// TUN included routes list key.
  static const includedRoutes = 'included_routes';

  /// TUN excluded routes list key.
  static const excludedRoutes = 'excluded_routes';

  /// TUN MTU key.
  static const mtuSize = 'mtu_size';

  // Socks keys
  /// Android per-app split tunneling (CatTunnel engine patch).
  static const excludedApps = 'excluded_apps';

  /// Android per-app split tunneling: only these apps use the VPN.
  static const includedApps = 'included_apps';

  /// SOCKS listener bind address key.
  static const socksAddress = 'address';

  /// SOCKS auth username key.
  static const socksUsername = 'username';

  /// SOCKS auth password key.
  static const socksPassword = 'password';
}

/// {@category VPN}
/// {@subCategory Configuration}
///
/// A bidirectional codec for converting between [Configuration] and backend
/// INI-like configuration text.
///
/// This is a convenience wrapper around [ConfigurationEncoder] and
/// [ConfigurationDecoder].
final class ConfigurationCodec extends Codec<Configuration, String> {
  @override
  final ConfigurationEncoder encoder;

  @override
  final ConfigurationDecoder decoder;

  /// Creates a [ConfigurationCodec].
  ///
  /// Both encoder and decoder are stateless and can be reused.
  const ConfigurationCodec({
    this.encoder = const ConfigurationEncoder(),
    this.decoder = const ConfigurationDecoder(),
  });
}

/// {@category VPN}
/// {@subCategory Configuration}
///
/// Encodes a [Configuration] into the backend INI-like configuration text.
///
@immutable
final class ConfigurationEncoder extends Converter<Configuration, String> {
  static const _escapeCharsEncoder = _EscapeCharsEncoder();

  /// Creates an encoder.
  const ConfigurationEncoder();

  @override
  String convert(Configuration config) => _encode(
    config,
    vpnMode: config.vpnMode,
    killSwitchEnabled: config.killSwitchEnabled,
    appProxyEnabled: true,
    exclusions: config.endpoint.exclusions,
    includeTun: true,
  );

  /// Encodes [config] as the first hop of a two-hop chain: no `[listener.tun]`,
  /// `killswitch_enabled = true`, `vpn_mode = "general"`, empty `exclusions`,
  /// and no `app_proxy_enabled`. The platform adds `[listener.socks]` with a
  /// fresh loopback port and credentials on every start.
  String encodeFirstHop(Configuration config) => _encode(
    config,
    vpnMode: VpnMode.general,
    killSwitchEnabled: true,
    appProxyEnabled: false,
    exclusions: const [],
    includeTun: false,
  );

  /// Encodes [config] as the second (exit) hop of a two-hop chain: keeps the
  /// TUN listener and routing profile, and forces `killswitch_enabled = true`
  /// as required by the engine for `[outbound_socks5]`. The platform adds
  /// `[outbound_socks5]` on every start.
  String encodeSecondHop(Configuration config) => _encode(
    config,
    vpnMode: config.vpnMode,
    killSwitchEnabled: true,
    appProxyEnabled: true,
    exclusions: config.endpoint.exclusions,
    includeTun: true,
  );

  String _encode(
    Configuration config, {
    required VpnMode vpnMode,
    required bool killSwitchEnabled,
    required bool appProxyEnabled,
    required List<String> exclusions,
    required bool includeTun,
  }) {
    final IniDocument document = IniDocument();

    final IniSection top = document.section(null);
    top.setString(ConfigurationCodecKeys.logLevel, config.logLevel.value);
    top.setString(ConfigurationCodecKeys.vpnMode, vpnMode.value);
    top.setBool(ConfigurationCodecKeys.killSwitchEnabled, killSwitchEnabled);
    top.setBool(ConfigurationCodecKeys.postQuantumGroupEnabled, config.postQuantumGroupEnabled);
    // The app's own requests go through the engine that has the TUN.
    if (config.listensOnSocks) {
      top.setBool(ConfigurationCodecKeys.appProxyEnabled, false);
    } else if (appProxyEnabled) {
      top.setBool(ConfigurationCodecKeys.appProxyEnabled, true);
    }
    top.setStringList(ConfigurationCodecKeys.exclusions, exclusions);

    final IniSection endpoint = document.section(ConfigurationCodecKeys.endpointSection);

    endpoint.setString(ConfigurationCodecKeys.hostname, config.endpoint.hostName);
    endpoint.setStringList(ConfigurationCodecKeys.addresses, _normalizeAddresses(config.endpoint.addresses));
    // Written only when there is one: configs of a first connect stay as they were.
    if (config.endpoint.lastKnownAddress.isNotEmpty) {
      endpoint.setString(ConfigurationCodecKeys.lastKnownAddress, config.endpoint.lastKnownAddress);
    }
    endpoint.setBool(ConfigurationCodecKeys.hasIpv6, config.endpoint.hasIpv6);
    endpoint.setString(ConfigurationCodecKeys.username, config.endpoint.username);
    endpoint.setString(ConfigurationCodecKeys.password, config.endpoint.password);
    // With an auth key the random is derived from it; a fixed prefix next to
    // it would only mark the connection again.
    final authKey = config.endpoint.clientRandomAuthKey.trim();
    final useAuthKey = ConfigurationCodecKeys.isValidAuthKey(authKey);
    endpoint.setString(ConfigurationCodecKeys.clientRandom, '');
    if (useAuthKey) {
      endpoint.setString(ConfigurationCodecKeys.clientRandomAuthKey, authKey.toLowerCase());
    }
    endpoint.setString(ConfigurationCodecKeys.customSni, config.endpoint.customSni);
    final sniPool =
        config.endpoint.sniPool.where((name) => name.isNotEmpty).take(ConfigurationCodecKeys.sniPoolMax).toList();
    if (sniPool.isNotEmpty) {
      endpoint.setStringList(ConfigurationCodecKeys.sniPool, sniPool);
    }
    if (config.endpoint.rotationEnabled) {
      final rotation = RotationAddresses.entriesOf(config.endpoint.rotationAddresses, config.endpoint.addresses);
      for (final entry in rotation) {
        final table = document.addArrayTable(ConfigurationCodecKeys.rotationSection)
          ..setString(ConfigurationCodecKeys.rotationAddress, entry.address);
        if (entry.sniPool.isNotEmpty) table.setStringList(ConfigurationCodecKeys.rotationSniPool, entry.sniPool);
      }
      var low = RotationAddresses.clampSecs(config.endpoint.rotationMinSecs);
      var high = RotationAddresses.clampSecs(config.endpoint.rotationMaxSecs);
      if (low > 0 && high > 0 && low > high) (low, high) = (high, low);
      if (rotation.isNotEmpty && low > 0) endpoint.setInt(ConfigurationCodecKeys.rotationMinSecs, low);
      if (rotation.isNotEmpty && high > 0) endpoint.setInt(ConfigurationCodecKeys.rotationMaxSecs, high);
    }
    endpoint.setBool(ConfigurationCodecKeys.skipVerification, config.endpoint.skipVerification);
    endpoint.setMultilinePem(ConfigurationCodecKeys.certificate, config.endpoint.certificate);
    endpoint.setString(ConfigurationCodecKeys.upstreamProtocol, config.endpoint.upStreamProtocol.value);
    endpoint.setString(
      ConfigurationCodecKeys.upstreamFallbackProtocol,
      config.endpoint.upStreamFallbackProtocol?.value ?? '',
    );
    endpoint.setBool(ConfigurationCodecKeys.antiDpi, config.endpoint.antiDpi);
    // Only for the DPI2 techniques: 0 is the engine default, and "auto" is
    // resolved by the app before it gets here.
    final antiDpiMode = config.endpoint.antiDpiMode;
    if (config.endpoint.antiDpi && antiDpiMode >= 1 && antiDpiMode <= 3) {
      endpoint.setInt(ConfigurationCodecKeys.antiDpiMode, antiDpiMode);
    }
    // Resolved by the app; an older engine ignores the key.
    if (ConfigurationCodecKeys.tlsProfiles.contains(config.endpoint.tlsProfile)) {
      endpoint.setString(ConfigurationCodecKeys.tlsProfile, config.endpoint.tlsProfile);
    }
    final antiDpiDesync = DesyncString.normalize(config.endpoint.antiDpiDesync);
    if (config.endpoint.antiDpi && antiDpiDesync.isNotEmpty && DesyncString.validate(antiDpiDesync) == null) {
      endpoint.setString(ConfigurationCodecKeys.antiDpiDesync, antiDpiDesync);
    }
    if (config.endpoint.h2PaddingFrames > 0) {
      endpoint.setInt(
        ConfigurationCodecKeys.h2PaddingFrames,
        config.endpoint.h2PaddingFrames.clamp(1, ConfigurationCodecKeys.h2PaddingFramesMax),
      );
      // The shaper settings only matter while the padding is on.
      endpoint.setInt(
        ConfigurationCodecKeys.h2PaddingFramesMin,
        config.endpoint.h2PaddingFramesMin.clamp(0, ConfigurationCodecKeys.h2PaddingFramesMinMax),
      );
      endpoint.setBool(ConfigurationCodecKeys.h2PaddingPerStream, config.endpoint.h2PaddingPerStream);
      endpoint.setInt(
        ConfigurationCodecKeys.h2PaddingMinBytes,
        config.endpoint.h2PaddingMinBytes.clamp(0, ConfigurationCodecKeys.h2PaddingBytesMax),
      );
      endpoint.setInt(
        ConfigurationCodecKeys.h2PaddingMaxBytes,
        config.endpoint.h2PaddingMaxBytes.clamp(0, ConfigurationCodecKeys.h2PaddingBytesMax),
      );
      endpoint.setInt(
        ConfigurationCodecKeys.h2PaddingStreamBytes,
        config.endpoint.h2PaddingStreamBytes.clamp(0, ConfigurationCodecKeys.h2PaddingBytesBudgetMax),
      );
      endpoint.setInt(
        ConfigurationCodecKeys.h2PaddingSessionBytes,
        config.endpoint.h2PaddingSessionBytes.clamp(0, ConfigurationCodecKeys.h2PaddingBytesBudgetMax),
      );
    }
    // Write disabled values too: omitting them delegates to engine defaults.
    endpoint.setInt(
      ConfigurationCodecKeys.keepaliveIntervalSecs,
      config.endpoint.keepaliveIntervalSecs.clamp(0, ConfigurationCodecKeys.keepaliveIntervalSecsMax),
    );
    if (config.endpoint.keepaliveIntervalSecs > 0 &&
        Endpoint.keepaliveSignals.contains(config.endpoint.keepaliveSignal)) {
      endpoint.setString(ConfigurationCodecKeys.keepaliveSignal, config.endpoint.keepaliveSignal);
    }
    endpoint.setInt(
      ConfigurationCodecKeys.sessionLifetimeSecs,
      config.endpoint.sessionLifetimeSecs.clamp(0, ConfigurationCodecKeys.sessionLifetimeSecsMax),
    );
    endpoint.setBool(ConfigurationCodecKeys.xhttpEnable, config.endpoint.xhttpEnabled);
    if (config.endpoint.xhttpEnabled) {
      final path = config.endpoint.xhttpPath;
      if (path.isNotEmpty && path.startsWith('/')) {
        endpoint.setString(ConfigurationCodecKeys.xhttpPath, path);
      }
      final key = config.endpoint.xhttpServerKey.trim();
      if (key.isNotEmpty) {
        endpoint.setString(ConfigurationCodecKeys.xhttpServerKey, key);
      }
      final padFrames = config.endpoint.xhttpPadFrames.clamp(0, ConfigurationCodecKeys.xhttpPadFramesMax);
      if (padFrames > 0) {
        final padMin = config.endpoint.xhttpPadMinBytes.clamp(0, ConfigurationCodecKeys.xhttpPadBytesMax);
        final padMax = config.endpoint.xhttpPadMaxBytes.clamp(padMin, ConfigurationCodecKeys.xhttpPadBytesMax);
        final padBudget = config.endpoint.xhttpPadBudget.clamp(0, ConfigurationCodecKeys.xhttpPadBudgetMax);
        endpoint.setInt(ConfigurationCodecKeys.xhttpPadFrames, padFrames);
        endpoint.setInt(ConfigurationCodecKeys.xhttpPadMinBytes, padMin);
        endpoint.setInt(ConfigurationCodecKeys.xhttpPadMaxBytes, padMax);
        endpoint.setInt(ConfigurationCodecKeys.xhttpPadBudget, padBudget);
      }
    }
    if (config.endpoint.blockQuic) {
      endpoint.setBool(ConfigurationCodecKeys.blockQuic, true);
    }
    final tuning = config.endpoint.tuning;
    if (tuning.connectUploadFrame != UploadFrameBounds.defaultBytes) {
      endpoint.setInt(
        ConfigurationCodecKeys.connectUploadFrame,
        UploadFrameBounds.normalize(tuning.connectUploadFrame),
      );
    }
    if (tuning.xhttpUploadFrame != UploadFrameBounds.defaultBytes) {
      endpoint.setInt(
        ConfigurationCodecKeys.xhttpUploadFrame,
        UploadFrameBounds.normalize(tuning.xhttpUploadFrame),
      );
    }
    void writeXmux(XmuxSettings raw, XmuxSettings def, String prefix, {required bool isXhttp}) {
      final x = raw.normalize(isXhttp: isXhttp);
      if (x.connsMin != def.connsMin) endpoint.setInt('${prefix}conns_min', x.connsMin);
      if (x.connsMax != def.connsMax) endpoint.setInt('${prefix}conns_max', x.connsMax);
      if (x.streamsMin != def.streamsMin) endpoint.setInt('${prefix}streams_min', x.streamsMin);
      if (x.streamsMax != def.streamsMax) endpoint.setInt('${prefix}streams_max', x.streamsMax);
      if (x.handshakePauseMinMs != def.handshakePauseMinMs) {
        endpoint.setInt('${prefix}pause_min_ms', x.handshakePauseMinMs);
      }
      if (x.handshakePauseMaxMs != def.handshakePauseMaxMs) {
        endpoint.setInt('${prefix}pause_max_ms', x.handshakePauseMaxMs);
      }
      if (x.handshakesPerMin != def.handshakesPerMin) {
        endpoint.setInt('${prefix}handshakes_per_min', x.handshakesPerMin);
      }
      if (x.tlsLifetimeMinSecs != def.tlsLifetimeMinSecs) {
        endpoint.setInt('${prefix}lifetime_min_secs', x.tlsLifetimeMinSecs);
      }
      if (x.tlsLifetimeMaxSecs != def.tlsLifetimeMaxSecs) {
        endpoint.setInt('${prefix}lifetime_max_secs', x.tlsLifetimeMaxSecs);
      }
    }

    writeXmux(tuning.connectXmux, XmuxSettings.connectDefault, 'connect_xmux_', isXhttp: false);
    writeXmux(tuning.xhttpXmux, XmuxSettings.xhttpDefault, 'xhttp_xmux_', isXhttp: true);
    final padMode = PadMode.normalize(tuning.padMode);
    if (padMode != PadMode.off) {
      endpoint.setString(ConfigurationCodecKeys.padMode, padMode);
    }
    final padScheme = PadMode.normalizeScheme(tuning.padScheme);
    if (padScheme.isNotEmpty) {
      endpoint.setString(ConfigurationCodecKeys.padScheme, padScheme);
    }
    if (tuning.xhttpTlsPad) {
      endpoint.setBool(ConfigurationCodecKeys.xhttpTlsPad, true);
    }
    endpoint.setStringList(ConfigurationCodecKeys.dnsUpStreams, config.endpoint.dnsUpStreams);
    endpoint.setString(ConfigurationCodecKeys.name, _escapeCharsEncoder.convert(config.endpoint.name));

    // CatTail goes under CONNECT only (no NineLives over it in 1.5.9.5), and
    // only with what the engine needs to dial: ports and the key.
    final cattailPorts = CattailSettings.normalizePorts(config.endpoint.cattailPorts);
    final cattailKey = config.endpoint.cattailKey.trim();
    if (config.endpoint.cattailEnabled &&
        !config.endpoint.xhttpEnabled &&
        cattailPorts != null &&
        CattailSettings.isValidKey(cattailKey)) {
      final cattail =
          document.section(ConfigurationCodecKeys.cattailSection)
            ..setBool(ConfigurationCodecKeys.cattailEnabled, true)
            ..setString(ConfigurationCodecKeys.cattailPorts, cattailPorts)
            ..setString(ConfigurationCodecKeys.cattailKey, cattailKey);
      final pattern = CattailSettings.normalizePattern(config.endpoint.cattailPattern);
      if (pattern != null && pattern.isNotEmpty) cattail.setString(ConfigurationCodecKeys.cattailPattern, pattern);
      final maxBurst = CattailSettings.normalizeMaxBurstBytes(config.endpoint.cattailMaxBurstBytes);
      if (maxBurst != null) cattail.setInt(ConfigurationCodecKeys.cattailMaxBurstBytes, maxBurst);
    }

    if (config.endpoint.p2p case final p2p?) {
      final section =
          document.section(ConfigurationCodecKeys.p2pSection)
            ..setBool(ConfigurationCodecKeys.p2pEnabled, true)
            ..setString(ConfigurationCodecKeys.p2pKey, p2p.key)
            ..setBool(ConfigurationCodecKeys.p2pMask, p2p.mask);
      // The form matters: with a list every service has its own key.
      if (p2p.serviceKeys || p2p.rendezvous.isEmpty) {
        section.setStringList(ConfigurationCodecKeys.p2pRendezvous, p2p.rendezvous);
      } else {
        section.setString(ConfigurationCodecKeys.p2pRendezvous, p2p.rendezvous.first);
      }
      if (p2p.knownAddresses.isNotEmpty) {
        section.setStringList(ConfigurationCodecKeys.p2pKnownAddresses, p2p.knownAddresses);
      }
    }

    if (config.outboundSocks case final proxy?) {
      document.section(ConfigurationCodecKeys.outboundSocksSection)
        ..setString(ConfigurationCodecKeys.socksAddress, proxy.address)
        ..setString(ConfigurationCodecKeys.socksUsername, proxy.username)
        ..setString(ConfigurationCodecKeys.socksPassword, proxy.password)
        ..setStringList(ConfigurationCodecKeys.firstHopAddresses, proxy.firstHopAddresses);
    }

    if (config.listensOnSocks) {
      document.section(ConfigurationCodecKeys.listenerSection);
      document.section(ConfigurationCodecKeys.socksSection)
        ..setString(ConfigurationCodecKeys.socksAddress, config.socks.address)
        ..setString(ConfigurationCodecKeys.socksUsername, config.socks.username)
        ..setString(ConfigurationCodecKeys.socksPassword, config.socks.password);

      return document.toString();
    }

    if (includeTun) {
      document.section(ConfigurationCodecKeys.listenerSection);

      final IniSection tun = document.section(ConfigurationCodecKeys.tunSection);
      tun.setStringList(ConfigurationCodecKeys.includedRoutes, config.tun.includedRoutes);
      tun.setStringList(ConfigurationCodecKeys.excludedRoutes, config.tun.excludedRoutes);
      tun.setInt(ConfigurationCodecKeys.mtuSize, config.tun.mtuSize);
      // Only when set: the desktop CLI and the unpatched engine never see them.
      if (config.tun.excludedApps.isNotEmpty) {
        tun.setStringList(ConfigurationCodecKeys.excludedApps, config.tun.excludedApps);
      }
      if (config.tun.includedApps.isNotEmpty) {
        tun.setStringList(ConfigurationCodecKeys.includedApps, config.tun.includedApps);
      }
    }

    return document.toString();
  }

  /// Normalizes endpoint addresses:
  /// - If an address has no explicit port, appends [ IniConst.defaultPort ].
  /// - If an IPv6 literal has no port, wraps it in brackets before appending.
  List<String> _normalizeAddresses(List<String> addresses) => addresses.map(_normalizeAddress).toList(growable: false);

  /// Normalizes a single endpoint address.
  String _normalizeAddress(String address) {
    final bool isIpv6Literal = _looksLikeIpv6Literal(address);
    final String portDivider = isIpv6Literal ? IniConst.ipv6PortDivider : IniConst.ipv4PortDivider;
    final List<String> parts = address.split(portDivider);

    final bool hasPort = parts.length != 1;
    if (hasPort) return address;

    final String host = isIpv6Literal ? '[$address]' : address;
    return '$host:${IniConst.defaultPort}';
  }

  /// Detects an IPv6 literal by the presence of multiple `:` characters.
  bool _looksLikeIpv6Literal(String address) => RegExp(':').allMatches(address).length > 1;
}

/// {@category VPN}
/// {@subCategory Configuration}
///
/// Decodes backend INI-like configuration text into a [Configuration].
@immutable
final class ConfigurationDecoder extends Converter<String, Configuration> {
  static const _escapeCharsDecoder = _EscapeCharsDecoder();

  /// Creates a decoder.
  const ConfigurationDecoder();

  @override
  Configuration convert(String input) {
    final IniDocument document = IniDocument.parse(input);

    final IniSection top = document.section(null);
    final IniSection endpoint = document.section(ConfigurationCodecKeys.endpointSection);
    final IniSection tun = document.section(ConfigurationCodecKeys.tunSection);
    final IniSection socks = document.section(ConfigurationCodecKeys.socksSection);

    final String logLevelStr = top.getString(ConfigurationCodecKeys.logLevel) ?? ConfigurationLogLevel.debug.value;
    final String vpnModeStr = top.getString(ConfigurationCodecKeys.vpnMode) ?? VpnMode.general.value;

    final bool killSwitchEnabled = top.getBool(ConfigurationCodecKeys.killSwitchEnabled) ?? true;
    final bool postQuantumGroupEnabled = top.getBool(ConfigurationCodecKeys.postQuantumGroupEnabled) ?? true;

    final List<String> exclusions = top.getStringList(ConfigurationCodecKeys.exclusions) ?? const <String>[];

    final String hostName = endpoint.getString(ConfigurationCodecKeys.hostname) ?? '';
    final List<String> addresses = endpoint.getStringList(ConfigurationCodecKeys.addresses) ?? const <String>[];
    final bool hasIpv6 = endpoint.getBool(ConfigurationCodecKeys.hasIpv6) ?? false;

    final String username = endpoint.getString(ConfigurationCodecKeys.username) ?? '';
    final String password = endpoint.getString(ConfigurationCodecKeys.password) ?? '';
    final String clientRandom = endpoint.getString(ConfigurationCodecKeys.clientRandom) ?? '';
    final bool skipVerification = endpoint.getBool(ConfigurationCodecKeys.skipVerification) ?? false;
    final String customSni = endpoint.getString(ConfigurationCodecKeys.customSni) ?? '';
    final List<String> sniPool =
        (endpoint.getStringList(ConfigurationCodecKeys.sniPool) ?? const <String>[])
            .where((name) => name.isNotEmpty)
            .take(ConfigurationCodecKeys.sniPoolMax)
            .toList();
    final rotationAddresses = RotationAddresses.normalizeList([
      for (final table in document.arrayTables(ConfigurationCodecKeys.rotationSection))
        [
          table.getString(ConfigurationCodecKeys.rotationAddress) ?? '',
          ...?table.getStringList(ConfigurationCodecKeys.rotationSniPool),
        ].join(' '),
    ], addresses);
    final rotationMinSecs = RotationAddresses.clampSecs(endpoint.getInt(ConfigurationCodecKeys.rotationMinSecs) ?? 0);
    final rotationMaxSecs = RotationAddresses.clampSecs(endpoint.getInt(ConfigurationCodecKeys.rotationMaxSecs) ?? 0);
    final IniSection cattail = document.section(ConfigurationCodecKeys.cattailSection);
    final String cattailKeyRaw = (cattail.getString(ConfigurationCodecKeys.cattailKey) ?? '').trim();

    final List<String> dnsUpStreams = endpoint.getStringList(ConfigurationCodecKeys.dnsUpStreams) ?? const <String>[];
    final String name = _escapeCharsDecoder.convert(endpoint.getString(ConfigurationCodecKeys.name) ?? 'Server');

    final String certificate = _normalizePem(endpoint.getString(ConfigurationCodecKeys.certificate) ?? '');

    final String upstreamProtocolStr =
        endpoint.getString(ConfigurationCodecKeys.upstreamProtocol) ?? UpStreamProtocol.http2.value;
    final String upstreamFallbackProtocolStr =
        endpoint.getString(ConfigurationCodecKeys.upstreamFallbackProtocol) ?? '';
    final bool antiDpi = endpoint.getBool(ConfigurationCodecKeys.antiDpi) ?? false;
    final bool ruExit = endpoint.getBool(ConfigurationCodecKeys.ruExit) ?? false;
    final int antiDpiModeRaw = endpoint.getInt(ConfigurationCodecKeys.antiDpiMode) ?? 0;
    // 4 ("auto") comes only from a tt:// link (DeepLinkPayloadDecoder).
    final int antiDpiMode = antiDpiModeRaw >= 1 && antiDpiModeRaw <= 4 ? antiDpiModeRaw : 0;
    final String tlsProfileRaw = endpoint.getString(ConfigurationCodecKeys.tlsProfile) ?? '';
    final String tlsProfile = ConfigurationCodecKeys.tlsProfiles.contains(tlsProfileRaw) ? tlsProfileRaw : '';
    final String authKeyRaw = (endpoint.getString(ConfigurationCodecKeys.clientRandomAuthKey) ?? '').trim();
    final String clientRandomAuthKey =
        ConfigurationCodecKeys.isValidAuthKey(authKeyRaw) ? authKeyRaw.toLowerCase() : '';
    final String antiDpiDesyncRaw = DesyncString.normalize(
      endpoint.getString(ConfigurationCodecKeys.antiDpiDesync) ?? '',
    );
    final String antiDpiDesync = DesyncString.validate(antiDpiDesyncRaw) == null ? antiDpiDesyncRaw : '';
    final int h2PaddingFrames = (endpoint.getInt(ConfigurationCodecKeys.h2PaddingFrames) ?? 0).clamp(
      0,
      ConfigurationCodecKeys.h2PaddingFramesMax,
    );
    final int h2PaddingFramesMin =
        (endpoint.getInt(ConfigurationCodecKeys.h2PaddingFramesMin) ?? Endpoint.h2PaddingFramesMinDefault).clamp(
          0,
          ConfigurationCodecKeys.h2PaddingFramesMinMax,
        );
    final bool h2PaddingPerStream = endpoint.getBool(ConfigurationCodecKeys.h2PaddingPerStream) ?? true;
    final int h2PaddingMinBytes =
        (endpoint.getInt(ConfigurationCodecKeys.h2PaddingMinBytes) ?? Endpoint.h2PaddingMinBytesDefault).clamp(
          0,
          ConfigurationCodecKeys.h2PaddingBytesMax,
        );
    final int h2PaddingMaxBytes =
        (endpoint.getInt(ConfigurationCodecKeys.h2PaddingMaxBytes) ?? Endpoint.h2PaddingMaxBytesDefault).clamp(
          0,
          ConfigurationCodecKeys.h2PaddingBytesMax,
        );
    final int h2PaddingStreamBytes =
        (endpoint.getInt(ConfigurationCodecKeys.h2PaddingStreamBytes) ?? Endpoint.h2PaddingStreamBytesDefault).clamp(
          0,
          ConfigurationCodecKeys.h2PaddingBytesBudgetMax,
        );
    final int h2PaddingSessionBytes =
        (endpoint.getInt(ConfigurationCodecKeys.h2PaddingSessionBytes) ?? Endpoint.h2PaddingSessionBytesDefault).clamp(
          0,
          ConfigurationCodecKeys.h2PaddingBytesBudgetMax,
        );
    final int keepaliveIntervalSecs = (endpoint.getInt(ConfigurationCodecKeys.keepaliveIntervalSecs) ?? 0).clamp(
      0,
      ConfigurationCodecKeys.keepaliveIntervalSecsMax,
    );
    final String keepaliveSignalRaw = endpoint.getString(ConfigurationCodecKeys.keepaliveSignal) ?? '';
    final String keepaliveSignal = Endpoint.keepaliveSignals.contains(keepaliveSignalRaw) ? keepaliveSignalRaw : '';
    final int sessionLifetimeSecs = (endpoint.getInt(ConfigurationCodecKeys.sessionLifetimeSecs) ?? 0).clamp(
      0,
      ConfigurationCodecKeys.sessionLifetimeSecsMax,
    );
    final bool xhttpEnabled = endpoint.getBool(ConfigurationCodecKeys.xhttpEnable) ?? false;
    final String xhttpPathRaw = (endpoint.getString(ConfigurationCodecKeys.xhttpPath) ?? '').trim();
    final String xhttpPath = xhttpPathRaw.startsWith('/') ? xhttpPathRaw : '';
    final String xhttpServerKey = (endpoint.getString(ConfigurationCodecKeys.xhttpServerKey) ?? '').trim();
    final int xhttpPadFrames = (endpoint.getInt(ConfigurationCodecKeys.xhttpPadFrames) ?? Endpoint.xhttpPadFramesDefault)
        .clamp(0, ConfigurationCodecKeys.xhttpPadFramesMax);
    final int xhttpPadMinBytes =
        (endpoint.getInt(ConfigurationCodecKeys.xhttpPadMinBytes) ?? Endpoint.xhttpPadMinBytesDefault).clamp(
          0,
          ConfigurationCodecKeys.xhttpPadBytesMax,
        );
    final int xhttpPadMaxBytes =
        (endpoint.getInt(ConfigurationCodecKeys.xhttpPadMaxBytes) ?? Endpoint.xhttpPadMaxBytesDefault).clamp(
          xhttpPadMinBytes,
          ConfigurationCodecKeys.xhttpPadBytesMax,
        );
    final int xhttpPadBudget = (endpoint.getInt(ConfigurationCodecKeys.xhttpPadBudget) ?? Endpoint.xhttpPadBudgetDefault)
        .clamp(0, ConfigurationCodecKeys.xhttpPadBudgetMax);
    final bool blockQuic = endpoint.getBool(ConfigurationCodecKeys.blockQuic) ?? false;

    final List<String> includedRoutes =
        tun.getStringList(ConfigurationCodecKeys.includedRoutes) ?? IniConst.defaultTunRoutes;
    final List<String> excludedRoutes = tun.getStringList(ConfigurationCodecKeys.excludedRoutes) ?? const <String>[];
    final int mtuSize = tun.getInt(ConfigurationCodecKeys.mtuSize) ?? IniConst.defaultTunMtu;
    final List<String> excludedApps = tun.getStringList(ConfigurationCodecKeys.excludedApps) ?? const <String>[];
    final List<String> includedApps = tun.getStringList(ConfigurationCodecKeys.includedApps) ?? const <String>[];

    final String socksAddress = socks.getString(ConfigurationCodecKeys.socksAddress) ?? IniConst.defaultSocksAddress;
    final String socksUsername = socks.getString(ConfigurationCodecKeys.socksUsername) ?? '';
    final String socksPassword = socks.getString(ConfigurationCodecKeys.socksPassword) ?? '';

    return Configuration(
      logLevel: _enumByValue(
        ConfigurationLogLevel.values,
        logLevelStr,
        (e) => e.value,
        fallback: ConfigurationLogLevel.debug,
      ),
      killSwitchEnabled: killSwitchEnabled,
      postQuantumGroupEnabled: postQuantumGroupEnabled,
      vpnMode: _enumByValue(VpnMode.values, vpnModeStr, (e) => e.value, fallback: VpnMode.general),
      endpoint: Endpoint(
        name: name,
        hostName: hostName,
        hasIpv6: hasIpv6,
        username: username,
        password: password,
        customSni: customSni,
        upStreamProtocol: _enumByValue(
          UpStreamProtocol.values,
          upstreamProtocolStr,
          (e) => e.value,
          fallback: UpStreamProtocol.http2,
        ),
        upStreamFallbackProtocol:
            upstreamFallbackProtocolStr.isEmpty
                ? null
                : _enumByValue(
                  UpStreamProtocol.values,
                  upstreamFallbackProtocolStr,
                  (e) => e?.value ?? '',
                  fallback: UpStreamProtocol.http2,
                ),
        addresses: addresses,
        lastKnownAddress: endpoint.getString(ConfigurationCodecKeys.lastKnownAddress) ?? '',
        dnsUpStreams: dnsUpStreams,
        exclusions: exclusions,
        clientRandom: clientRandom,
        skipVerification: skipVerification,
        certificate: certificate,
        antiDpi: antiDpi,
        // A custom split is mode 5 (ServerData.antiDpiCustom) in the app.
        antiDpiMode: antiDpiDesync.isNotEmpty ? 5 : antiDpiMode,
        tlsProfile: tlsProfile,
        clientRandomAuthKey: clientRandomAuthKey,
        antiDpiDesync: antiDpiDesync,
        h2PaddingFrames: h2PaddingFrames,
        h2PaddingFramesMin: h2PaddingFramesMin,
        h2PaddingPerStream: h2PaddingPerStream,
        h2PaddingMinBytes: h2PaddingMinBytes,
        h2PaddingMaxBytes: h2PaddingMaxBytes,
        h2PaddingStreamBytes: h2PaddingStreamBytes,
        h2PaddingSessionBytes: h2PaddingSessionBytes,
        keepaliveIntervalSecs: keepaliveIntervalSecs,
        keepaliveSignal: keepaliveSignal,
        sessionLifetimeSecs: sessionLifetimeSecs,
        xhttpEnabled: xhttpEnabled,
        xhttpPath: xhttpPath,
        xhttpServerKey: xhttpServerKey,
        xhttpPadFrames: xhttpPadFrames,
        xhttpPadMinBytes: xhttpPadMinBytes,
        xhttpPadMaxBytes: xhttpPadMaxBytes,
        xhttpPadBudget: xhttpPadBudget,
        sniPool: sniPool,
        rotationAddresses: rotationAddresses,
        rotationEnabled: rotationAddresses.isNotEmpty,
        rotationMinSecs: rotationMinSecs,
        rotationMaxSecs: rotationMaxSecs,
        cattailEnabled: cattail.getBool(ConfigurationCodecKeys.cattailEnabled) ?? false,
        cattailPorts:
            CattailSettings.normalizePorts(cattail.getString(ConfigurationCodecKeys.cattailPorts) ?? '') ?? '',
        cattailKey: CattailSettings.isValidKey(cattailKeyRaw) ? cattailKeyRaw : '',
        cattailPattern:
            CattailSettings.normalizePattern(cattail.getString(ConfigurationCodecKeys.cattailPattern) ?? '') ?? '',
        cattailMaxBurstBytes:
            CattailSettings.normalizeMaxBurstBytes(cattail.getInt(ConfigurationCodecKeys.cattailMaxBurstBytes)) ??
            CattailSettings.defaultMaxBurstBytes,
        tuning: _decodeTuning(endpoint),
        blockQuic: blockQuic,
        ruExit: ruExit,
        p2p: _decodeP2p(document.section(ConfigurationCodecKeys.p2pSection)),
      ),
      listensOnSocks: socks.entries.isNotEmpty && tun.entries.isEmpty,
      outboundSocks: _decodeOutboundSocks(document.section(ConfigurationCodecKeys.outboundSocksSection)),
      tun: Tun(
        includedRoutes: includedRoutes,
        excludedRoutes: excludedRoutes,
        mtuSize: mtuSize,
        excludedApps: excludedApps,
        includedApps: includedApps,
      ),
      socks: Socks(
        address: socksAddress,
        username: socksUsername,
        password: socksPassword,
      ),
    );
  }

  /// Normalizes a PEM string:
  /// - Converts platform line terminators to `\n`.
  /// - Does not strip meaningful whitespace.
  static String _normalizePem(String value) {
    if (value.isEmpty) return '';
    return value.replaceAll(Platform.lineTerminator, '\n');
  }

  static P2pSettings? _decodeP2p(IniSection section) {
    if (!(section.getBool(ConfigurationCodecKeys.p2pEnabled) ?? false)) return null;
    final services = section.getStringList(ConfigurationCodecKeys.p2pRendezvous);
    final single = services == null ? section.getString(ConfigurationCodecKeys.p2pRendezvous) : null;
    final p2p = P2pSettings(
      key: (section.getString(ConfigurationCodecKeys.p2pKey) ?? '').trim(),
      mask: section.getBool(ConfigurationCodecKeys.p2pMask) ?? true,
      rendezvous: services ?? [if (single != null) single],
      knownAddresses: section.getStringList(ConfigurationCodecKeys.p2pKnownAddresses) ?? const [],
      serviceKeys: single == null,
    );
    // Without a valid section this would connect as an ordinary server.
    if (!p2p.isValid) throw const FormatException('Invalid [endpoint.p2p] section');

    return p2p;
  }

  static OutboundSocks? _decodeOutboundSocks(IniSection section) {
    final address = section.getString(ConfigurationCodecKeys.socksAddress);

    return address == null
        ? null
        : OutboundSocks(
          address: address,
          username: section.getString(ConfigurationCodecKeys.socksUsername) ?? '',
          password: section.getString(ConfigurationCodecKeys.socksPassword) ?? '',
          firstHopAddresses: section.getStringList(ConfigurationCodecKeys.firstHopAddresses) ?? const [],
        );
  }

  static TransportTuning _decodeTuning(IniSection endpoint) {
    int readFrame(String key) {
      final rawInt = endpoint.getInt(key);
      if (rawInt != null) return UploadFrameBounds.normalize(rawInt);
      return switch (endpoint.getString(key)?.trim()) {
        'browser' => 4096,
        'nginx' => 8192,
        _ => UploadFrameBounds.defaultBytes,
      };
    }

    XmuxSettings readXmux(String prefix, XmuxSettings def, {required bool isXhttp}) => XmuxSettings(
      connsMin: endpoint.getInt('${prefix}conns_min') ?? def.connsMin,
      connsMax: endpoint.getInt('${prefix}conns_max') ?? def.connsMax,
      streamsMin: endpoint.getInt('${prefix}streams_min') ?? def.streamsMin,
      streamsMax: endpoint.getInt('${prefix}streams_max') ?? def.streamsMax,
      handshakePauseMinMs: endpoint.getInt('${prefix}pause_min_ms') ?? def.handshakePauseMinMs,
      handshakePauseMaxMs: endpoint.getInt('${prefix}pause_max_ms') ?? def.handshakePauseMaxMs,
      handshakesPerMin: endpoint.getInt('${prefix}handshakes_per_min') ?? def.handshakesPerMin,
      tlsLifetimeMinSecs: endpoint.getInt('${prefix}lifetime_min_secs') ?? def.tlsLifetimeMinSecs,
      tlsLifetimeMaxSecs: endpoint.getInt('${prefix}lifetime_max_secs') ?? def.tlsLifetimeMaxSecs,
    ).normalize(isXhttp: isXhttp);

    return TransportTuning(
      connectUploadFrame: readFrame(ConfigurationCodecKeys.connectUploadFrame),
      xhttpUploadFrame: readFrame(ConfigurationCodecKeys.xhttpUploadFrame),
      connectXmux: readXmux('connect_xmux_', XmuxSettings.connectDefault, isXhttp: false),
      xhttpXmux: readXmux('xhttp_xmux_', XmuxSettings.xhttpDefault, isXhttp: true),
      padMode: PadMode.normalize(endpoint.getString(ConfigurationCodecKeys.padMode)),
      padScheme: PadMode.normalizeScheme(endpoint.getString(ConfigurationCodecKeys.padScheme)),
      xhttpTlsPad: endpoint.getBool(ConfigurationCodecKeys.xhttpTlsPad) ?? false,
    );
  }

  static T _enumByValue<T>(
    List<T> values,
    String raw,
    String Function(T) valueOf, {
    T? fallback,
  }) {
    for (final T v in values) {
      if (valueOf(v) == raw) return v;
    }
    if (fallback != null) return fallback;
    throw FormatException('Unknown enum value "$raw" for $T');
  }
}

class _EscapeCharsEncoder extends Converter<String, String> {
  const _EscapeCharsEncoder();

  @override
  String convert(String input) {
    final encoded = jsonEncode(input);
    return encoded.substring(1, encoded.length - 1);
  }
}

class _EscapeCharsDecoder extends Converter<String, String> {
  const _EscapeCharsDecoder();

  @override
  String convert(String input) => jsonDecode('"$input"') as String;
}
