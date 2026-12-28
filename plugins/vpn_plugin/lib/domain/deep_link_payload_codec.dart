// deep_link_payload_codec.dart
//
// Encoder for the TrustTunnel shareable deep-link payload.
//
// This is a different wire format from [ConfigurationCodec]'s INI-like text:
// it's the compact binary TLV (tag-length-value) format used inside a
// `tt://?<payload>` link, matching the reference implementation published on
// the official TrustTunnel website's offline QR-code generator page. Tags and
// lengths use QUIC-style variable-length integers (RFC 9000 §16): the two
// high bits of the first byte select a 1/2/4/8-byte encoding, the remaining
// bits (plus any following bytes) hold the value, big-endian.
//
// Decoding on Android/iOS/macOS goes through the native `DeepLink.decode`
// (see [DeepLinkManager]). Windows and Linux have no native decoder, so
// [DeepLinkPayloadDecoder] does the same in Dart, following the reference
// implementation (TrustTunnel `deeplink` crate v1.0.33, decode.rs/cert.rs,
// and TrustTunnelClient's deeplink-ffi, which wraps it for the native side).

import 'dart:convert';

import 'package:vpn_plugin/domain/cattail_settings.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/desync_string.dart';
import 'package:vpn_plugin/domain/rotation_addresses.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/ini_document.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';

abstract final class _DeepLinkPayloadTag {
  static const version = 0x00;
  static const hostname = 0x01;
  static const address = 0x02;
  static const customSni = 0x03;
  static const hasIpv6 = 0x04;
  static const username = 0x05;
  static const password = 0x06;
  static const skipVerification = 0x07;
  static const certificate = 0x08;
  static const upstreamProtocol = 0x09;
  static const antiDpi = 0x0A;
  static const clientRandomPrefix = 0x0B;
  static const name = 0x0C;
  static const dnsUpstreams = 0x0D;

  /// Upstream (TrustTunnel 1.3, DEEP_LINK.md): TLS authorization key, UTF-8
  /// hex (see Endpoint.clientRandomAuthKey).
  static const clientRandomAuthKey = 0x0F;

  /// CatTunnel: Russian-exit key. Far from the upstream range, so a future
  /// upstream tag can't collide; the upstream decoder skips unknown tags.
  static const ruExit = 0x40;

  /// CatTunnel: anti-DPI technique, one byte: 1..3 or 4 = auto (see
  /// Endpoint.antiDpiMode). Absent - the default is used.
  static const antiDpiMode = 0x41;

  /// CatTunnel: ClientHello fingerprint, UTF-8 (chrome, firefox,
  /// okhttp; see Endpoint.tlsProfile). Absent - the default is used.
  static const tlsProfile = 0x42;

  /// CatTunnel: custom anti-DPI split, UTF-8 byedpi syntax (see
  /// Endpoint.antiDpiDesync); the app shows it as mode 5. An invalid string
  /// is dropped. Absent - the default is used.
  static const antiDpiDesync = 0x43;

  /// CatTunnel: HTTP/2 padding, one byte: frames to pad, 1..64 (see
  /// Endpoint.h2PaddingFrames). Absent - the default is used.
  static const h2PaddingFrames = 0x44;

  /// CatTunnel: refuse QUIC (UDP 443), bool (see Endpoint.blockQuic).
  /// Absent - the default is used.
  static const blockQuic = 0x45;
  static const h2PaddingFramesMin = 0x46;
  static const h2PaddingPerStream = 0x47;
  static const h2PaddingMinBytes = 0x48;
  static const h2PaddingMaxBytes = 0x49;
  static const h2PaddingStreamBytes = 0x4A;
  static const h2PaddingSessionBytes = 0x4B;
  static const keepaliveIntervalSecs = 0x4C;
  static const keepaliveSignal = 0x4D;
  static const sessionLifetimeSecs = 0x4E;
  static const xhttpEnabled = 0x4F;
  static const xhttpPath = 0x50;

  /// CatTunnel: base64 Ed25519 public key of the endpoint (44 chars, 32
  /// bytes), the pair of its `xhttp_secret_key` (see
  /// Endpoint.xhttpServerKey). Absent or malformed - no endpoint check.
  static const xhttpServerKey = 0x51;

  /// CatTunnel: ready SNI names without the main one (see Endpoint.sniPool),
  /// as a string sequence. Absent - the engine uses one name.
  static const sniPool = 0x52;

  /// CatTunnel 9a: the servers of the timed rotation, a string sequence,
  /// each `host:port` or `host:port sni1 sni2` (see RotationAddresses).
  /// Absent - no rotation.
  static const rotationAddresses = 0x53;

  /// CatTunnel 9a: the bounds of the random rotation term, varint seconds.
  static const rotationMinSecs = 0x54;
  static const rotationMaxSecs = 0x55;

  /// CatTunnel: CatTail on (bool), its ports (`20000-40000` or a list),
  /// its endpoint key (32 bytes) and the padding scheme (text), ~/oc/cattail.md.
  static const cattailEnabled = 0x56;
  static const cattailPorts = 0x57;
  static const cattailKey = 0x58;
  static const cattailPattern = 0x59;

  /// CatTunnel 1.5.10: NineLives/XHTTP uplink PAD (0x06) parameters.
  /// Absent -> PAD disabled (frames = 0). Old clients skip unknown tags.
  static const xhttpPadFrames = 0x5A;
  static const xhttpPadMinBytes = 0x5B;
  static const xhttpPadMaxBytes = 0x5C;
  static const xhttpPadBudget = 0x5D;

  /// CatTunnel 1.5.10 (127): c2s upload DATA frame caps (1024..16375, default 16375 omitted).
  static const connectUploadFrame = 0x5E;
  static const xhttpUploadFrame = 0x5F;

  /// CatTunnel 1.5.10 (127): CONNECT XMUX pool policy (omitted when at RC defaults).
  static const connectXmuxConnsMin = 0x60;
  static const connectXmuxConnsMax = 0x61;
  static const connectXmuxStreamsMin = 0x62;
  static const connectXmuxStreamsMax = 0x63;
  static const connectXmuxPauseMinMs = 0x64;
  static const connectXmuxPauseMaxMs = 0x65;
  static const connectXmuxHandshakesPerMin = 0x66;
  static const connectXmuxLifetimeMinSecs = 0x67;
  static const connectXmuxLifetimeMaxSecs = 0x68;

  /// CatTunnel 1.5.10 (127): XHTTP XMUX pool policy (omitted when at RC defaults).
  static const xhttpXmuxConnsMin = 0x69;
  static const xhttpXmuxConnsMax = 0x6A;
  static const xhttpXmuxStreamsMin = 0x6B;
  static const xhttpXmuxStreamsMax = 0x6C;
  static const xhttpXmuxPauseMinMs = 0x6D;
  static const xhttpXmuxPauseMaxMs = 0x6E;
  static const xhttpXmuxHandshakesPerMin = 0x6F;
  static const xhttpXmuxLifetimeMinSecs = 0x70;
  static const xhttpXmuxLifetimeMaxSecs = 0x71;

  /// CatTunnel 1.5.10 (134): unified pad module tags (omitted when at defaults).
  static const padMode = 0x72;
  static const padScheme = 0x73;
  static const xhttpTlsPad = 0x74;

  /// CatTunnel 1.6: a home server ([P2pSettings]), only in links of
  /// [homePayloadVersion]. [p2pEnabled] says the link is a home, the key is 32
  /// raw bytes, both lists are string sequences.
  static const p2pEnabled = 0x75;
  static const p2pKey = 0x76;
  static const p2pMask = 0x77;
  static const p2pRendezvous = 0x78;
  static const p2pKnownAddresses = 0x79;
  static const p2pServiceKeys = 0x7A;
  static const p2pTags = {p2pEnabled, p2pKey, p2pMask, p2pRendezvous, p2pKnownAddresses, p2pServiceKeys};
}

const _payloadVersion = 0x01;

/// The version of a link with a home server, "2P" in ASCII. Far from the
/// numbers of the upstream: a client that skips unknown tags must refuse the
/// link, not take the home for an ordinary server.
const homePayloadVersion = 0x3250;

/// {@template deep_link_payload_encoder}
/// Encodes an [Endpoint] into the base64url TLV payload used by `tt://` links.
///
/// The returned string is the payload only (no `tt://?` prefix), so callers
/// can build either a full URI or an embeddable QR value as needed.
/// {@endtemplate}
final class DeepLinkPayloadEncoder extends Converter<Endpoint, String> {
  const DeepLinkPayloadEncoder();

  @override
  String convert(Endpoint input) {
    final rotation =
        input.rotationEnabled
            ? RotationAddresses.normalizeList(input.rotationAddresses, input.addresses)
            : const <String>[];
    final rotationMin = RotationAddresses.clampSecs(input.rotationMinSecs);
    final rotationMax = RotationAddresses.clampSecs(input.rotationMaxSecs);
    final cattailPorts = CattailSettings.normalizePorts(input.cattailPorts);
    final cattailPattern = CattailSettings.normalizePattern(input.cattailPattern) ?? '';
    final chunks = <List<int>>[
      _tlv(_DeepLinkPayloadTag.version, _writeVarint(input.p2p == null ? _payloadVersion : homePayloadVersion)),
      if (input.name.isNotEmpty) _tlvString(_DeepLinkPayloadTag.name, input.name),
      _tlvString(_DeepLinkPayloadTag.hostname, input.hostName),
      for (final address in input.addresses) _tlvString(_DeepLinkPayloadTag.address, address),
      _tlvString(_DeepLinkPayloadTag.username, input.username),
      _tlvString(_DeepLinkPayloadTag.password, input.password),
      _tlv(_DeepLinkPayloadTag.upstreamProtocol, [_upstreamProtocolByte(input.upStreamProtocol)]),
      if (input.customSni.isNotEmpty) _tlvString(_DeepLinkPayloadTag.customSni, input.customSni),
      if (input.clientRandom.isNotEmpty) _tlvString(_DeepLinkPayloadTag.clientRandomPrefix, input.clientRandom),
      if (ConfigurationCodecKeys.isValidAuthKey(input.clientRandomAuthKey))
        _tlvString(_DeepLinkPayloadTag.clientRandomAuthKey, input.clientRandomAuthKey.toLowerCase()),
      if (!input.hasIpv6) _tlvBool(_DeepLinkPayloadTag.hasIpv6, false),
      if (input.antiDpi) _tlvBool(_DeepLinkPayloadTag.antiDpi, true),
      if (input.ruExit) _tlvBool(_DeepLinkPayloadTag.ruExit, true),
      if (input.antiDpi && input.antiDpiMode >= 1 && input.antiDpiMode <= 4)
        _tlv(_DeepLinkPayloadTag.antiDpiMode, [input.antiDpiMode]),
      if (input.tlsProfile.isNotEmpty) _tlvString(_DeepLinkPayloadTag.tlsProfile, input.tlsProfile),
      if (input.antiDpi && input.antiDpiDesync.isNotEmpty && DesyncString.validate(input.antiDpiDesync) == null)
        _tlvString(_DeepLinkPayloadTag.antiDpiDesync, DesyncString.normalize(input.antiDpiDesync)),
      if (input.h2PaddingFrames > 0)
        _tlv(_DeepLinkPayloadTag.h2PaddingFrames, [
          input.h2PaddingFrames.clamp(1, ConfigurationCodecKeys.h2PaddingFramesMax),
        ]),
      _tlv(_DeepLinkPayloadTag.h2PaddingFramesMin, _writeVarint(input.h2PaddingFramesMin.clamp(0, 64))),
      _tlvBool(_DeepLinkPayloadTag.h2PaddingPerStream, input.h2PaddingPerStream),
      _tlv(_DeepLinkPayloadTag.h2PaddingMinBytes, _writeVarint(input.h2PaddingMinBytes.clamp(0, 256))),
      _tlv(_DeepLinkPayloadTag.h2PaddingMaxBytes, _writeVarint(input.h2PaddingMaxBytes.clamp(0, 256))),
      _tlv(_DeepLinkPayloadTag.h2PaddingStreamBytes, _writeVarint(input.h2PaddingStreamBytes.clamp(0, 1048576))),
      _tlv(_DeepLinkPayloadTag.h2PaddingSessionBytes, _writeVarint(input.h2PaddingSessionBytes.clamp(0, 1048576))),
      _tlv(_DeepLinkPayloadTag.keepaliveIntervalSecs, _writeVarint(input.keepaliveIntervalSecs.clamp(0, 3600))),
      _tlvString(_DeepLinkPayloadTag.keepaliveSignal, input.keepaliveSignal),
      _tlv(_DeepLinkPayloadTag.sessionLifetimeSecs, _writeVarint(input.sessionLifetimeSecs.clamp(0, 86400))),
      _tlvBool(_DeepLinkPayloadTag.xhttpEnabled, input.xhttpEnabled),
      _tlvString(_DeepLinkPayloadTag.xhttpPath, input.xhttpPath),
      if (ConfigurationCodecKeys.isValidXhttpServerKey(input.xhttpServerKey))
        _tlvString(_DeepLinkPayloadTag.xhttpServerKey, input.xhttpServerKey),
      if (input.xhttpEnabled && input.xhttpPadFrames > 0) ...[
        _tlv(
          _DeepLinkPayloadTag.xhttpPadFrames,
          _writeVarint(input.xhttpPadFrames.clamp(0, ConfigurationCodecKeys.xhttpPadFramesMax)),
        ),
        _tlv(
          _DeepLinkPayloadTag.xhttpPadMinBytes,
          _writeVarint(input.xhttpPadMinBytes.clamp(0, ConfigurationCodecKeys.xhttpPadBytesMax)),
        ),
        _tlv(
          _DeepLinkPayloadTag.xhttpPadMaxBytes,
          _writeVarint(
            input.xhttpPadMaxBytes.clamp(
              input.xhttpPadMinBytes.clamp(0, ConfigurationCodecKeys.xhttpPadBytesMax),
              ConfigurationCodecKeys.xhttpPadBytesMax,
            ),
          ),
        ),
        _tlv(
          _DeepLinkPayloadTag.xhttpPadBudget,
          _writeVarint(input.xhttpPadBudget.clamp(0, ConfigurationCodecKeys.xhttpPadBudgetMax)),
        ),
      ],
      if (input.sniPool.isNotEmpty)
        _tlv(
          _DeepLinkPayloadTag.sniPool,
          _encodeStringSequence(
            input.sniPool.where((name) => name.isNotEmpty).take(ConfigurationCodecKeys.sniPoolMax).toList(),
          ),
        ),
      if (rotation.isNotEmpty)
        _tlv(
          _DeepLinkPayloadTag.rotationAddresses,
          _encodeStringSequence(rotation),
        ),
      if (rotation.isNotEmpty && rotationMin > 0) _tlv(_DeepLinkPayloadTag.rotationMinSecs, _writeVarint(rotationMin)),
      if (rotation.isNotEmpty && rotationMax > 0) _tlv(_DeepLinkPayloadTag.rotationMaxSecs, _writeVarint(rotationMax)),
      if (input.cattailEnabled) _tlvBool(_DeepLinkPayloadTag.cattailEnabled, true),
      if (cattailPorts != null) _tlvString(_DeepLinkPayloadTag.cattailPorts, cattailPorts),
      if (CattailSettings.isValidKey(input.cattailKey.trim()))
        _tlv(_DeepLinkPayloadTag.cattailKey, base64Decode(input.cattailKey.trim())),
      if (cattailPattern.isNotEmpty) _tlvString(_DeepLinkPayloadTag.cattailPattern, cattailPattern),
      if (input.tuning.connectUploadFrame != UploadFrameBounds.defaultBytes)
        _tlv(
          _DeepLinkPayloadTag.connectUploadFrame,
          _writeVarint(UploadFrameBounds.normalize(input.tuning.connectUploadFrame)),
        ),
      if (input.tuning.xhttpUploadFrame != UploadFrameBounds.defaultBytes)
        _tlv(
          _DeepLinkPayloadTag.xhttpUploadFrame,
          _writeVarint(UploadFrameBounds.normalize(input.tuning.xhttpUploadFrame)),
        ),
      ..._encodeXmux(input.tuning.connectXmux, XmuxSettings.connectDefault, isXhttp: false),
      ..._encodeXmux(input.tuning.xhttpXmux, XmuxSettings.xhttpDefault, isXhttp: true),
      if (PadMode.toTagByte(input.tuning.padMode) != 0)
        _tlv(_DeepLinkPayloadTag.padMode, [PadMode.toTagByte(input.tuning.padMode)]),
      if (PadMode.normalizeScheme(input.tuning.padScheme).isNotEmpty)
        _tlvString(_DeepLinkPayloadTag.padScheme, PadMode.normalizeScheme(input.tuning.padScheme)),
      if (input.tuning.xhttpTlsPad) _tlvBool(_DeepLinkPayloadTag.xhttpTlsPad, true),
      if (input.blockQuic) _tlvBool(_DeepLinkPayloadTag.blockQuic, true),
      if (input.skipVerification) _tlvBool(_DeepLinkPayloadTag.skipVerification, true),
      if (input.certificate.isNotEmpty) _tlv(_DeepLinkPayloadTag.certificate, _pemToDer(input.certificate)),
      if (input.dnsUpStreams.isNotEmpty)
        _tlv(_DeepLinkPayloadTag.dnsUpstreams, _encodeStringSequence(input.dnsUpStreams)),
      if (input.p2p case final p2p?) ..._encodeP2p(p2p),
    ];

    return base64Url.encode(chunks.expand((chunk) => chunk).toList()).replaceAll('=', '');
  }

  List<List<int>> _encodeP2p(P2pSettings p2p) {
    if (!p2p.isValid) throw ArgumentError('Invalid settings of a home server');

    return [
      _tlvBool(_DeepLinkPayloadTag.p2pEnabled, true),
      _tlv(_DeepLinkPayloadTag.p2pKey, base64Decode(p2p.key)),
      _tlvBool(_DeepLinkPayloadTag.p2pMask, p2p.mask),
      if (p2p.rendezvous.isNotEmpty)
        _tlv(_DeepLinkPayloadTag.p2pRendezvous, _encodeStringSequence(p2p.rendezvous)),
      if (p2p.knownAddresses.isNotEmpty)
        _tlv(_DeepLinkPayloadTag.p2pKnownAddresses, _encodeStringSequence(p2p.knownAddresses)),
      _tlvBool(_DeepLinkPayloadTag.p2pServiceKeys, p2p.serviceKeys),
    ];
  }

  int _upstreamProtocolByte(UpStreamProtocol protocol) => switch (protocol) {
    UpStreamProtocol.http2 => 0x01,
    UpStreamProtocol.http3 => 0x02,
  };

  List<int> _encodeStringSequence(List<String> values) => [
    for (final value in values) ...[
      ..._writeVarint(utf8.encode(value).length),
      ...utf8.encode(value),
    ],
  ];

  /// Decodes one or more concatenated PEM `CERTIFICATE` blocks into their
  /// raw DER bytes, concatenated — matching the reference encoder.
  List<int> _pemToDer(String pem) {
    final der = <int>[];
    final buffer = StringBuffer();
    var inBlock = false;

    for (final rawLine in pem.split('\n')) {
      final line = rawLine.trim();

      if (line == '-----BEGIN CERTIFICATE-----') {
        inBlock = true;
        buffer.clear();
        continue;
      }

      if (line == '-----END CERTIFICATE-----') {
        inBlock = false;
        if (buffer.isNotEmpty) {
          der.addAll(base64.decode(buffer.toString()));
        }
        continue;
      }

      if (inBlock && line.isNotEmpty) {
        buffer.write(line);
      }
    }

    return der;
  }

  List<int> _tlvString(int tag, String value) => _tlv(tag, utf8.encode(value));

  List<int> _tlvBool(int tag, bool value) => _tlv(tag, [value ? 0x01 : 0x00]);

  List<int> _tlv(int tag, List<int> value) => [
    ..._writeVarint(tag),
    ..._writeVarint(value.length),
    ...value,
  ];

  List<List<int>> _encodeXmux(XmuxSettings raw, XmuxSettings def, {required bool isXhttp}) {
    final x = raw.normalize(isXhttp: isXhttp);
    final base = isXhttp ? _DeepLinkPayloadTag.xhttpXmuxConnsMin : _DeepLinkPayloadTag.connectXmuxConnsMin;
    return [
      if (x.connsMin != def.connsMin) _tlv(base + 0, _writeVarint(x.connsMin)),
      if (x.connsMax != def.connsMax) _tlv(base + 1, _writeVarint(x.connsMax)),
      if (x.streamsMin != def.streamsMin) _tlv(base + 2, _writeVarint(x.streamsMin)),
      if (x.streamsMax != def.streamsMax) _tlv(base + 3, _writeVarint(x.streamsMax)),
      if (x.handshakePauseMinMs != def.handshakePauseMinMs) _tlv(base + 4, _writeVarint(x.handshakePauseMinMs)),
      if (x.handshakePauseMaxMs != def.handshakePauseMaxMs) _tlv(base + 5, _writeVarint(x.handshakePauseMaxMs)),
      if (x.handshakesPerMin != def.handshakesPerMin) _tlv(base + 6, _writeVarint(x.handshakesPerMin)),
      if (x.tlsLifetimeMinSecs != def.tlsLifetimeMinSecs) _tlv(base + 7, _writeVarint(x.tlsLifetimeMinSecs)),
      if (x.tlsLifetimeMaxSecs != def.tlsLifetimeMaxSecs) _tlv(base + 8, _writeVarint(x.tlsLifetimeMaxSecs)),
    ];
  }

  List<int> _writeVarint(int value) {
    if (value <= 0x3f) {
      return [value];
    }

    if (value <= 0x3fff) {
      return [(value >> 8) | 0x40, value & 0xff];
    }

    if (value <= 0x3fffffff) {
      return [(value >> 24) | 0x80, (value >> 16) & 0xff, (value >> 8) & 0xff, value & 0xff];
    }

    throw ArgumentError.value(value, 'value', 'Varint value too large to encode');
  }
}

/// {@template deep_link_payload_decoder}
/// Decodes a `tt://?<payload>` (or `tt://<payload>`) link into the same
/// `[endpoint]` configuration text the native `DeepLink.decode` returns, so
/// [ConfigurationDecoder] fills in every other setting the same way on all
/// platforms.
///
/// Throws [FormatException] on anything the reference decoder rejects:
/// another scheme, bad base64, a truncated TLV, a newer payload version,
/// invalid UTF-8/booleans/protocol, a non-hex client random prefix, or a
/// missing hostname/address/username/password (a home server needs no address).
/// {@endtemplate}
final class DeepLinkPayloadDecoder extends Converter<String, String> {
  const DeepLinkPayloadDecoder();

  @override
  String convert(String input) {
    const prefix = 'tt://';
    final uri = input.trim();
    if (!uri.startsWith(prefix)) {
      throw const FormatException('Not a tt:// link');
    }
    final encoded = uri.substring(prefix.length).replaceFirst(RegExp(r'^\?'), '');

    final List<int> payload;
    try {
      payload = base64Url.decode(base64Url.normalize(encoded));
    } on FormatException {
      throw const FormatException('tt:// link: invalid base64');
    }

    String? hostname;
    String? username;
    String? password;
    String? name;
    var customSni = '';
    const clientRandom = '';
    var hasIpv6 = true;
    var skipVerification = false;
    var antiDpi = false;
    var ruExit = false;
    var antiDpiMode = 0;
    var tlsProfile = '';
    var clientRandomAuthKey = '';
    var antiDpiDesync = '';
    var h2PaddingFrames = 0;
    var blockQuic = false;
    var protocol = UpStreamProtocol.http2;
    var certificate = '';
    final addresses = <String>[];
    var dnsUpstreams = <String>[];
    var sniPool = <String>[];
    var rotationAddresses = <String>[];
    bool? cattailEnabled;
    var cattailPorts = '';
    var cattailKey = '';
    var cattailPattern = '';

    int? version;
    final p2p = <int, List<int>>{};
    final extended = <String, Object>{};
    var offset = 0;
    while (offset < payload.length) {
      final (tag, afterTag) = _readVarint(payload, offset);
      final (length, afterLength) = _readVarint(payload, afterTag);
      if (afterLength + length > payload.length) {
        throw FormatException('tt:// link: truncated field $tag');
      }
      final value = payload.sublist(afterLength, afterLength + length);
      offset = afterLength + length;

      switch (tag) {
        case _DeepLinkPayloadTag.version:
          version = _readVarint(value, 0).$1;
          if (version > _payloadVersion && version != homePayloadVersion) {
            throw FormatException('tt:// link: unsupported version $version');
          }
        case final tag when _DeepLinkPayloadTag.p2pTags.contains(tag):
          p2p[tag] = value;
        case _DeepLinkPayloadTag.hostname:
          hostname = _string(value);
        case _DeepLinkPayloadTag.address:
          addresses.add(_string(value));
        case _DeepLinkPayloadTag.customSni:
          customSni = _string(value);
        case _DeepLinkPayloadTag.hasIpv6:
          hasIpv6 = _bool(value);
        case _DeepLinkPayloadTag.username:
          username = _string(value);
        case _DeepLinkPayloadTag.password:
          password = _string(value);
        case _DeepLinkPayloadTag.skipVerification:
          skipVerification = _bool(value);
        case _DeepLinkPayloadTag.certificate:
          certificate = _derToPem(value);
        case _DeepLinkPayloadTag.upstreamProtocol:
          protocol = switch (value) {
            [0x01] => UpStreamProtocol.http2,
            [0x02] => UpStreamProtocol.http3,
            _ => throw const FormatException('tt:// link: invalid upstream protocol'),
          };
        case _DeepLinkPayloadTag.antiDpi:
          antiDpi = _bool(value);
        case _DeepLinkPayloadTag.ruExit:
          ruExit = _bool(value);
        case _DeepLinkPayloadTag.antiDpiMode:
          // An unknown value from a newer generator: keep the app's pick.
          antiDpiMode = value.length == 1 && value[0] >= 1 && value[0] <= 4 ? value[0] : 0;
        case _DeepLinkPayloadTag.tlsProfile:
          // Unknown values (a newer generator) leave the app's pick alone.
          final profile = _string(value);
          tlsProfile = ConfigurationCodecKeys.tlsProfiles.contains(profile) ? profile : '';
        case _DeepLinkPayloadTag.clientRandomAuthKey:
          final key = _string(value).trim();
          clientRandomAuthKey = ConfigurationCodecKeys.isValidAuthKey(key) ? key.toLowerCase() : '';
        case _DeepLinkPayloadTag.antiDpiDesync:
          final desync = DesyncString.normalize(_string(value));
          antiDpiDesync = DesyncString.validate(desync) == null ? desync : '';
        case _DeepLinkPayloadTag.h2PaddingFrames:
          h2PaddingFrames = value.length == 1 && value[0] <= ConfigurationCodecKeys.h2PaddingFramesMax ? value[0] : 0;
        case _DeepLinkPayloadTag.blockQuic:
          blockQuic = _bool(value);
        case _DeepLinkPayloadTag.h2PaddingFramesMin:
          extended['h2_padding_frames_min'] = _boundedInt(value, 64, tag);
        case _DeepLinkPayloadTag.h2PaddingPerStream:
          extended['h2_padding_per_stream'] = _bool(value);
        case _DeepLinkPayloadTag.h2PaddingMinBytes:
          extended['h2_padding_min_bytes'] = _boundedInt(value, 256, tag);
        case _DeepLinkPayloadTag.h2PaddingMaxBytes:
          extended['h2_padding_max_bytes'] = _boundedInt(value, 256, tag);
        case _DeepLinkPayloadTag.h2PaddingStreamBytes:
          extended['h2_padding_stream_bytes'] = _boundedInt(value, 1048576, tag);
        case _DeepLinkPayloadTag.h2PaddingSessionBytes:
          extended['h2_padding_session_bytes'] = _boundedInt(value, 1048576, tag);
        case _DeepLinkPayloadTag.keepaliveIntervalSecs:
          extended['keepalive_interval_secs'] = _boundedInt(value, 3600, tag);
        case _DeepLinkPayloadTag.keepaliveSignal:
          extended['keepalive_signal'] = _string(value);
        case _DeepLinkPayloadTag.sessionLifetimeSecs:
          extended['session_lifetime_secs'] = _boundedInt(value, 86400, tag);
        case _DeepLinkPayloadTag.xhttpEnabled:
          extended['xhttp_enable'] = _bool(value);
        case _DeepLinkPayloadTag.xhttpPath:
          extended['xhttp_path'] = _string(value);
        case _DeepLinkPayloadTag.xhttpServerKey:
          final key = _string(value);
          if (ConfigurationCodecKeys.isValidXhttpServerKey(key)) extended['xhttp_server_key'] = key;
        case _DeepLinkPayloadTag.sniPool:
          sniPool =
              _stringSequence(value).where((name) => name.isNotEmpty).take(ConfigurationCodecKeys.sniPoolMax).toList();
        case _DeepLinkPayloadTag.rotationAddresses:
          rotationAddresses = _stringSequence(value);
        case _DeepLinkPayloadTag.rotationMinSecs:
          extended[ConfigurationCodecKeys.rotationMinSecs] = _boundedInt(value, RotationAddresses.maxSecs, tag);
        case _DeepLinkPayloadTag.rotationMaxSecs:
          extended[ConfigurationCodecKeys.rotationMaxSecs] = _boundedInt(value, RotationAddresses.maxSecs, tag);
        case _DeepLinkPayloadTag.cattailEnabled:
          cattailEnabled = _bool(value);
        case _DeepLinkPayloadTag.cattailPorts:
          // A wrong list from a newer generator is dropped, not fatal.
          cattailPorts = CattailSettings.normalizePorts(_string(value)) ?? '';
        case _DeepLinkPayloadTag.cattailKey:
          cattailKey = CattailSettings.keyFromTag(value);
        case _DeepLinkPayloadTag.cattailPattern:
          cattailPattern = CattailSettings.normalizePattern(_string(value)) ?? '';
        case _DeepLinkPayloadTag.xhttpPadFrames:
          extended[ConfigurationCodecKeys.xhttpPadFrames] = _boundedInt(
            value,
            ConfigurationCodecKeys.xhttpPadFramesMax, tag);
        case _DeepLinkPayloadTag.xhttpPadMinBytes:
          extended[ConfigurationCodecKeys.xhttpPadMinBytes] = _boundedInt(
            value,
            ConfigurationCodecKeys.xhttpPadBytesMax, tag);
        case _DeepLinkPayloadTag.xhttpPadMaxBytes:
          extended[ConfigurationCodecKeys.xhttpPadMaxBytes] = _boundedInt(
            value,
            ConfigurationCodecKeys.xhttpPadBytesMax, tag);
        case _DeepLinkPayloadTag.xhttpPadBudget:
          extended[ConfigurationCodecKeys.xhttpPadBudget] = _boundedInt(
            value,
            ConfigurationCodecKeys.xhttpPadBudgetMax, tag);
        case _DeepLinkPayloadTag.connectUploadFrame:
          final v = _boundedInt(value, UploadFrameBounds.maxBytes, tag);
          if (v >= UploadFrameBounds.minBytes) extended[ConfigurationCodecKeys.connectUploadFrame] = v;
        case _DeepLinkPayloadTag.xhttpUploadFrame:
          final v = _boundedInt(value, UploadFrameBounds.maxBytes, tag);
          if (v >= UploadFrameBounds.minBytes) extended[ConfigurationCodecKeys.xhttpUploadFrame] = v;
        case _DeepLinkPayloadTag.connectXmuxConnsMin:
          extended[ConfigurationCodecKeys.connectXmuxConnsMin] = _boundedInt(value, XmuxSettings.connsMaxBound, tag);
        case _DeepLinkPayloadTag.connectXmuxConnsMax:
          extended[ConfigurationCodecKeys.connectXmuxConnsMax] = _boundedInt(value, XmuxSettings.connsMaxBound, tag);
        case _DeepLinkPayloadTag.connectXmuxStreamsMin:
          extended[ConfigurationCodecKeys.connectXmuxStreamsMin] = _boundedInt(value, XmuxSettings.streamsMaxBound, tag);
        case _DeepLinkPayloadTag.connectXmuxStreamsMax:
          extended[ConfigurationCodecKeys.connectXmuxStreamsMax] = _boundedInt(value, XmuxSettings.streamsMaxBound, tag);
        case _DeepLinkPayloadTag.connectXmuxPauseMinMs:
          extended[ConfigurationCodecKeys.connectXmuxPauseMinMs] = _boundedInt(value, XmuxSettings.pauseMaxMsBound, tag);
        case _DeepLinkPayloadTag.connectXmuxPauseMaxMs:
          extended[ConfigurationCodecKeys.connectXmuxPauseMaxMs] = _boundedInt(value, XmuxSettings.pauseMaxMsBound, tag);
        case _DeepLinkPayloadTag.connectXmuxHandshakesPerMin:
          extended[ConfigurationCodecKeys.connectXmuxHandshakesPerMin] = _boundedInt(
            value,
            XmuxSettings.handshakesPerMinMaxBound, tag);
        case _DeepLinkPayloadTag.connectXmuxLifetimeMinSecs:
          extended[ConfigurationCodecKeys.connectXmuxLifetimeMinSecs] = _boundedInt(
            value,
            XmuxSettings.lifetimeMaxSecsBound, tag);
        case _DeepLinkPayloadTag.connectXmuxLifetimeMaxSecs:
          extended[ConfigurationCodecKeys.connectXmuxLifetimeMaxSecs] = _boundedInt(
            value,
            XmuxSettings.lifetimeMaxSecsBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxConnsMin:
          extended[ConfigurationCodecKeys.xhttpXmuxConnsMin] = _boundedInt(value, XmuxSettings.connsMaxBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxConnsMax:
          extended[ConfigurationCodecKeys.xhttpXmuxConnsMax] = _boundedInt(value, XmuxSettings.connsMaxBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxStreamsMin:
          extended[ConfigurationCodecKeys.xhttpXmuxStreamsMin] = _boundedInt(value, XmuxSettings.streamsMaxBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxStreamsMax:
          extended[ConfigurationCodecKeys.xhttpXmuxStreamsMax] = _boundedInt(value, XmuxSettings.streamsMaxBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxPauseMinMs:
          extended[ConfigurationCodecKeys.xhttpXmuxPauseMinMs] = _boundedInt(value, XmuxSettings.pauseMaxMsBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxPauseMaxMs:
          extended[ConfigurationCodecKeys.xhttpXmuxPauseMaxMs] = _boundedInt(value, XmuxSettings.pauseMaxMsBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxHandshakesPerMin:
          extended[ConfigurationCodecKeys.xhttpXmuxHandshakesPerMin] = _boundedInt(
            value,
            XmuxSettings.handshakesPerMinMaxBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxLifetimeMinSecs:
          extended[ConfigurationCodecKeys.xhttpXmuxLifetimeMinSecs] = _boundedInt(
            value,
            XmuxSettings.lifetimeMaxSecsBound, tag);
        case _DeepLinkPayloadTag.xhttpXmuxLifetimeMaxSecs:
          extended[ConfigurationCodecKeys.xhttpXmuxLifetimeMaxSecs] = _boundedInt(
            value,
            XmuxSettings.lifetimeMaxSecsBound, tag);
        case _DeepLinkPayloadTag.padMode:
          if (value.length == 1 && value[0] <= 2) {
            extended[ConfigurationCodecKeys.padMode] = PadMode.fromTagByte(value[0]);
          }
        case _DeepLinkPayloadTag.padScheme:
          final scheme = PadMode.normalizeScheme(_string(value));
          if (scheme.isNotEmpty) {
            extended[ConfigurationCodecKeys.padScheme] = scheme;
          }
        case _DeepLinkPayloadTag.xhttpTlsPad:
          extended[ConfigurationCodecKeys.xhttpTlsPad] = _bool(value);
        case _DeepLinkPayloadTag.clientRandomPrefix:
          // Fixed ClientHello prefixes fingerprint the connection. Ignore tag 0x0B.
          break;
        case _DeepLinkPayloadTag.name:
          name = _string(value);
        case _DeepLinkPayloadTag.dnsUpstreams:
          dnsUpstreams = _stringSequence(value);
        default:
          // Unknown tags from a newer generator are skipped, like the reference.
          break;
      }
    }

    if (hostname == null) throw const FormatException('tt:// link: no hostname');
    final home = version == homePayloadVersion ? _home(p2p) : null;
    if (home == null && p2p.containsKey(_DeepLinkPayloadTag.p2pEnabled)) {
      throw const FormatException('tt:// link: a home server in a link of an ordinary version');
    }
    // A home is found through its services: it may have no address.
    if (addresses.isEmpty && home == null) throw const FormatException('tt:// link: no address');
    if (username == null) throw const FormatException('tt:// link: no username');
    if (password == null) throw const FormatException('tt:// link: no password');

    final document = IniDocument();
    final endpoint =
        document.section('endpoint')
          ..setString('hostname', hostname)
          ..setStringList('addresses', addresses)
          ..setBool('has_ipv6', hasIpv6)
          ..setString('username', username)
          ..setString('password', password)
          ..setString('client_random', clientRandom)
          ..setBool('skip_verification', skipVerification)
          ..setMultilinePem('certificate', certificate)
          ..setString('upstream_protocol', protocol.value)
          ..setBool('anti_dpi', antiDpi)
          ..setBool('ru_exit', ruExit)
          ..setInt('anti_dpi_mode', antiDpiMode)
          ..setString('tls_profile', tlsProfile)
          ..setString('client_random_auth_key', clientRandomAuthKey)
          ..setString('anti_dpi_desync', antiDpiDesync)
          ..setInt('h2_padding_frames', h2PaddingFrames)
          ..setBool('block_quic', blockQuic)
          ..setString('custom_sni', customSni)
          ..setStringList('sni_pool', sniPool)
          ..setStringList('dns_upstreams', dnsUpstreams);
    for (final entry in extended.entries) {
      switch (entry.value) {
        case final bool value:
          endpoint.setBool(entry.key, value);
        case final int value:
          endpoint.setInt(entry.key, value);
        case final String value:
          endpoint.setString(entry.key, value);
      }
    }
    for (final entry in RotationAddresses.entriesOf(rotationAddresses, addresses)) {
      final table = document.addArrayTable(ConfigurationCodecKeys.rotationSection)
        ..setString(ConfigurationCodecKeys.rotationAddress, entry.address);
      if (entry.sniPool.isNotEmpty) table.setStringList(ConfigurationCodecKeys.rotationSniPool, entry.sniPool);
    }
    if (cattailEnabled != null || cattailPorts.isNotEmpty || cattailKey.isNotEmpty || cattailPattern.isNotEmpty) {
      final cattail = document.section(ConfigurationCodecKeys.cattailSection)
        ..setBool(ConfigurationCodecKeys.cattailEnabled, cattailEnabled ?? false);
      if (cattailPorts.isNotEmpty) cattail.setString(ConfigurationCodecKeys.cattailPorts, cattailPorts);
      if (cattailKey.isNotEmpty) cattail.setString(ConfigurationCodecKeys.cattailKey, cattailKey);
      if (cattailPattern.isNotEmpty) cattail.setString(ConfigurationCodecKeys.cattailPattern, cattailPattern);
    }
    if (home != null) {
      final section =
          document.section(ConfigurationCodecKeys.p2pSection)
            ..setBool(ConfigurationCodecKeys.p2pEnabled, true)
            ..setString(ConfigurationCodecKeys.p2pKey, home.key)
            ..setBool(ConfigurationCodecKeys.p2pMask, home.mask)
            ..setStringList(ConfigurationCodecKeys.p2pKnownAddresses, home.knownAddresses);
      if (home.serviceKeys || home.rendezvous.isEmpty) {
        section.setStringList(ConfigurationCodecKeys.p2pRendezvous, home.rendezvous);
      } else {
        section.setString(ConfigurationCodecKeys.p2pRendezvous, home.rendezvous.first);
      }
    }
    if (name != null) {
      // ConfigurationDecoder un-escapes the name (JSON string rules).
      final escaped = jsonEncode(name);
      endpoint.setString('name', escaped.substring(1, escaped.length - 1));
    }

    return document.toString();
  }

  static P2pSettings _home(Map<int, List<int>> tags) {
    List<int> tag(int number) => tags[number] ?? const [];
    if (!tags.containsKey(_DeepLinkPayloadTag.p2pEnabled) || !_bool(tag(_DeepLinkPayloadTag.p2pEnabled))) {
      throw const FormatException('tt:// link: the version of a home server without a home server');
    }
    final serviceKeys =
        !tags.containsKey(_DeepLinkPayloadTag.p2pServiceKeys) || _bool(tag(_DeepLinkPayloadTag.p2pServiceKeys));
    if (!serviceKeys) {
      throw const FormatException(
        'tt:// link: shared service key (tag 0x7A = 0) is not supported; configure rendezvous as a list',
      );
    }
    final p2p = P2pSettings(
      key: base64Encode(tag(_DeepLinkPayloadTag.p2pKey)),
      mask: !tags.containsKey(_DeepLinkPayloadTag.p2pMask) || _bool(tag(_DeepLinkPayloadTag.p2pMask)),
      rendezvous: _stringSequence(tag(_DeepLinkPayloadTag.p2pRendezvous)),
      knownAddresses: _stringSequence(tag(_DeepLinkPayloadTag.p2pKnownAddresses)),
      serviceKeys: serviceKeys,
    );
    if (!p2p.isValid) throw const FormatException('tt:// link: invalid settings of a home server');

    return p2p;
  }

  static int _boundedInt(List<int> value, int max, int tag) {
    final (number, end) = _readVarint(value, 0);
    if (end != value.length) {
      throw const FormatException('tt:// link: invalid numeric field');
    }
    if (number > max) {
      TransportLog.warning(
        'tt:// link: tag 0x${tag.toRadixString(16).padLeft(2, '0')} value $number clamped to $max',
      );
      return max;
    }
    return number;
  }

  static String _string(List<int> value) {
    try {
      return utf8.decode(value);
    } on FormatException {
      throw const FormatException('tt:// link: invalid UTF-8');
    }
  }

  static bool _bool(List<int> value) => switch (value) {
    [0x00] => false,
    [0x01] => true,
    _ => throw const FormatException('tt:// link: invalid boolean'),
  };

  static List<String> _stringSequence(List<int> data) {
    final result = <String>[];
    var offset = 0;
    while (offset < data.length) {
      final (length, start) = _readVarint(data, offset);
      if (start + length > data.length) {
        throw const FormatException('tt:// link: truncated list entry');
      }
      result.add(_string(data.sublist(start, start + length)));
      offset = start + length;
    }

    return result;
  }

  /// QUIC-style varint (see the encoder): returns the value and the offset
  /// right after it.
  static (int, int) _readVarint(List<int> data, int offset) {
    if (offset >= data.length) {
      throw const FormatException('tt:// link: truncated varint');
    }
    final length = 1 << (data[offset] >> 6);
    if (offset + length > data.length) {
      throw const FormatException('tt:// link: truncated varint');
    }
    var value = data[offset] & 0x3f;
    for (var i = 1; i < length; i++) {
      value = (value << 8) | data[offset + i];
    }

    return (value, offset + length);
  }

  /// Concatenated DER certificates (the link's form) back to PEM blocks, as
  /// the reference `der_to_pem` does: split on the outer ASN.1 SEQUENCEs,
  /// base64 in 64-character lines.
  static String _derToPem(List<int> der) {
    final blocks = <String>[];
    var offset = 0;
    while (offset < der.length) {
      if (der[offset] != 0x30 || offset + 1 >= der.length) {
        throw const FormatException('tt:// link: invalid certificate');
      }
      var bodyLength = der[offset + 1];
      var headerEnd = offset + 2;
      if (bodyLength >= 0x80) {
        final count = bodyLength & 0x7f;
        // At most 4 length bytes: more would wrap the int (a negative or
        // zero-advance length looped forever on a crafted link).
        if (count == 0 || count > 4 || headerEnd + count > der.length) {
          throw const FormatException('tt:// link: invalid certificate');
        }
        bodyLength = 0;
        for (var i = 0; i < count; i++) {
          bodyLength = (bodyLength << 8) | der[headerEnd + i];
        }
        headerEnd += count;
      }
      final end = headerEnd + bodyLength;
      if (bodyLength <= 0 || end > der.length) {
        throw const FormatException('tt:// link: truncated certificate');
      }

      final b64 = base64.encode(der.sublist(offset, end));
      final lines = [
        for (var i = 0; i < b64.length; i += 64) b64.substring(i, i + 64 > b64.length ? b64.length : i + 64),
      ];
      blocks.add('-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----');
      offset = end;
    }

    return blocks.isEmpty ? '' : '${blocks.join('\n')}\n';
  }
}
