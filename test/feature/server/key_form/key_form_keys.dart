import 'package:trusttunnel/common/utils/routing_profile_utils.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/routing_mode.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/routing_profile_data.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:vpn_plugin/domain/pad_scheme.dart';
import 'package:vpn_plugin/domain/xmux_settings.dart';

RoutingProfile _profile(String id, String name) => RoutingProfile(
  id: id,
  data: RoutingProfileData(name: name, defaultMode: RoutingMode.vpn, bypassRules: const [], vpnRules: const []),
);

final keyFormProfiles = [_profile(RoutingProfileUtils.defaultRoutingProfileId, 'По умолчанию'), _profile('77', 'Работа')];

const pickedCertificate = Certificate(name: 'home.pem', data: 'PEM');
const _serverKey = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
const _cattailKey = 'AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=';
const _customScheme = 'v=1;tls=64-320/8;hdr=16-96/2;cap=16384;sbuf=8192;buf=65536';

const _connect = ServerData.empty(
  name: 'Рейкьявик',
  ipAddress: '198.51.100.10:443',
  domain: 'vpn.example.org',
  username: 'alice',
  password: 'secret',
  routingProfileId: RoutingProfileUtils.defaultRoutingProfileId,
);

const _tightPool = XmuxSettings(
  connsMin: 1,
  connsMax: 2,
  streamsMin: 4,
  streamsMax: 16,
  handshakePauseMinMs: 3000,
  handshakePauseMaxMs: 9000,
  handshakesPerMin: 3,
  tlsLifetimeMinSecs: 600,
  tlsLifetimeMaxSecs: 1200,
);

/// Everything a key can carry, so a field the form drops shows up as a diff.
final _full = _connect.copyWith(
  dnsServers: ['192.0.2.53'],
  ipv6: false,
  antiDpi: true,
  antiDpiMode: ServerData.antiDpiCustom,
  antiDpiDesync: '-s1 -d3+s',
  tlsProfile: 'chrome',
  tlsAuthKey: '00112233445566778899aabbccddeeff',
  h2PaddingFrames: 6,
  h2PaddingFramesMin: 3,
  h2PaddingPerStream: false,
  h2PaddingMinBytes: 8,
  h2PaddingMaxBytes: 128,
  h2PaddingStreamBytes: 2048,
  h2PaddingSessionBytes: 4096,
  keepaliveIntervalSecs: 120,
  keepaliveSignal: 'check',
  sessionLifetimeSecs: 900,
  xhttpPath: '/nl-stream',
  xhttpServerKey: _serverKey,
  xhttpPadFrames: 5,
  sniPool: ['a.example.org', 'b.example.org'],
  rotationAddresses: ['198.51.100.20:443 c.example.org', '198.51.100.21:443'],
  rotationMinSecs: 600,
  rotationMaxSecs: 1200,
  cattailPorts: '20000-40000',
  cattailKey: _serverKey,
  blockQuic: true,
  transportTuning: const TransportTuning(padMode: PadMode.tls, padScheme: _customScheme),
  transportLimits: const TransportTuning(padMode: PadMode.tls, padScheme: _customScheme),
);

ServerData _subscribed(ServerData data, {bool override = false}) => ServerData(
  name: data.name,
  ipAddress: data.ipAddress,
  domain: data.domain,
  username: data.username,
  password: data.password,
  vpnProtocol: data.vpnProtocol,
  dnsServers: data.dnsServers,
  routingProfileId: data.routingProfileId,
  ipv6: data.ipv6,
  antiDpi: true,
  antiDpiMode: ServerData.antiDpiAuto,
  xhttpEnabled: data.xhttpEnabled,
  xhttpPath: data.xhttpPath,
  xhttpServerKey: data.xhttpServerKey,
  rotationAddresses: const ['198.51.100.20:443'],
  transportTuning: data.transportTuning,
  transportLimits: data.transportLimits,
  subscriptionId: '5',
  subscriptionName: 'Семейная',
  subscriptionOverride: override,
);

const _catWhiskers = TransportTuning(
  padMode: PadMode.tls,
  padScheme: PadScheme.catWhiskersScheme,
  xhttpTlsPad: true,
);

final _nineLives = _connect.copyWith(
  xhttpEnabled: true,
  xhttpPath: '/nl-stream',
  xhttpServerKey: _serverKey,
  transportTuning: _catWhiskers,
  transportLimits: _catWhiskers,
);

/// The keys the old and the new form are compared on.
final Map<String, ServerData> keyFormKeys = {
  'connect': _connect,
  'connect_catwhiskers': _connect.copyWith(transportTuning: _catWhiskers, transportLimits: _catWhiskers),
  'connect_h2_scheme': _connect.copyWith(
    transportTuning: const TransportTuning(padMode: PadMode.h2, padScheme: 'v=1;hdr=16-96/2;data=16-64/4;sbuf=8192;buf=65536'),
  ),
  'full': _full,
  'ninelives': _nineLives,
  'ninelives_custom_pad': _full.copyWith(
    xhttpEnabled: true,
    transportTuning: const TransportTuning(xhttpTlsPad: true, padScheme: _customScheme),
  ),
  'cattail': _connect.copyWith(cattailEnabled: true, cattailPorts: '20000-40000', cattailKey: _cattailKey),
  'rotation': _connect.copyWith(
    rotationEnabled: true,
    rotationAddresses: ['198.51.100.20:443 c.example.org', '198.51.100.21:443'],
    rotationMinSecs: 600,
    rotationMaxSecs: 1200,
  ),
  'xmux_limits': _connect.copyWith(
    transportTuning: const TransportTuning(connectUploadFrame: 8192, connectXmux: _tightPool),
    transportLimits: const TransportTuning(connectUploadFrame: 12000, connectXmux: _tightPool),
  ),
  'xmux_ninelives': _nineLives.copyWith(
    transportTuning: const TransportTuning(xhttpUploadFrame: 8192, xhttpXmux: _tightPool),
    transportLimits: const TransportTuning(xhttpUploadFrame: 12000, xhttpXmux: _tightPool),
  ),
  'http3': _full.copyWith(vpnProtocol: VpnProtocol.quic),
  'http3_from_ninelives': _nineLives.copyWith(vpnProtocol: VpnProtocol.quic),
  'subscription': _subscribed(_nineLives),
  'subscription_override': _subscribed(_connect, override: true),
};

Map<String, Object?> serverDataFields(ServerData d) => {
  'name': d.name,
  'ipAddress': d.ipAddress,
  'domain': d.domain,
  'username': d.username,
  'password': d.password,
  'vpnProtocol': d.vpnProtocol.name,
  'dnsServers': d.dnsServers,
  'routingProfileId': d.routingProfileId,
  'selected': d.selected,
  'certificate': d.certificate?.name,
  'ipv6': d.ipv6,
  'antiDpi': d.antiDpi,
  'antiDpiMode': d.antiDpiMode,
  'antiDpiDesync': d.antiDpiDesync,
  'tlsProfile': d.tlsProfile,
  'tlsAuthKey': d.tlsAuthKey,
  'h2PaddingFrames': d.h2PaddingFrames,
  'h2PaddingFramesMin': d.h2PaddingFramesMin,
  'h2PaddingPerStream': d.h2PaddingPerStream,
  'h2PaddingMinBytes': d.h2PaddingMinBytes,
  'h2PaddingMaxBytes': d.h2PaddingMaxBytes,
  'h2PaddingStreamBytes': d.h2PaddingStreamBytes,
  'h2PaddingSessionBytes': d.h2PaddingSessionBytes,
  'keepaliveIntervalSecs': d.keepaliveIntervalSecs,
  'keepaliveSignal': d.keepaliveSignal,
  'sessionLifetimeSecs': d.sessionLifetimeSecs,
  'xhttpEnabled': d.xhttpEnabled,
  'xhttpPath': d.xhttpPath,
  'xhttpServerKey': d.xhttpServerKey,
  'xhttpEncryptionEnabled': d.xhttpEncryptionEnabled,
  'xhttpPadFrames': d.xhttpPadFrames,
  'xhttpPadMinBytes': d.xhttpPadMinBytes,
  'xhttpPadMaxBytes': d.xhttpPadMaxBytes,
  'xhttpPadBudget': d.xhttpPadBudget,
  'connectUploadFrame': d.transportTuning.connectUploadFrame,
  'xhttpUploadFrame': d.transportTuning.xhttpUploadFrame,
  'connectXmux': d.transportTuning.connectXmux.toJson(),
  'xhttpXmux': d.transportTuning.xhttpXmux.toJson(),
  'padMode': d.transportTuning.padMode,
  'padScheme': d.transportTuning.padScheme,
  'padSchemeCleared': d.transportTuning.padSchemeCleared,
  'xhttpTlsPad': d.transportTuning.xhttpTlsPad,
  'transportLimits': d.transportLimits.encodeJson(),
  'sniPool': d.sniPool,
  'rotationAddresses': d.rotationAddresses,
  'rotationEnabled': d.rotationEnabled,
  'rotationMinSecs': d.rotationMinSecs,
  'rotationMaxSecs': d.rotationMaxSecs,
  'cattailEnabled': d.cattailEnabled,
  'cattailPorts': d.cattailPorts,
  'cattailKey': d.cattailKey,
  'cattailPattern': d.cattailPattern,
  'blockQuic': d.blockQuic,
  'ruExit': d.ruExit,
  'tlsPrefix': d.tlsPrefix,
  'customSni': d.customSni,
  'subscriptionId': d.subscriptionId,
  'subscriptionName': d.subscriptionName,
  'subscriptionOverride': d.subscriptionOverride,
  'missingFromSubscription': d.missingFromSubscription,
};
