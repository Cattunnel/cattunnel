import 'package:trusttunnel/common/utils/display_name.dart';
import 'package:trusttunnel/common/utils/upstream_protocol_encoder.dart';
import 'package:trusttunnel/data/model/certificate.dart';
import 'package:trusttunnel/data/model/server_data.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:trusttunnel/data/model/vpn_protocol.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/endpoint.dart';
import 'package:vpn_plugin/models/upstream_protocol.dart';

/// A new (unsaved) server from a decoded `tt://` link or config file.
ServerData serverDataFromEndpoint(Endpoint endpoint, {required String routingProfileId}) => ServerData.empty(
  name: sanitizeDisplayName(endpoint.name),
  ipAddress: endpoint.addresses.isEmpty ? '' : endpoint.addresses.first,
  domain: endpoint.hostName,
  username: endpoint.username,
  password: endpoint.password,
  // TODO: Create encoder
  // Konstantin Gorynin <k.gorynin@adguard.com>, 09 March 2026
  vpnProtocol: endpoint.upStreamProtocol == UpStreamProtocol.http2 ? VpnProtocol.http2 : VpnProtocol.quic,
  dnsServers: endpoint.dnsUpStreams,
  routingProfileId: routingProfileId,
  ipv6: endpoint.hasIpv6,
  antiDpi: endpoint.antiDpi,
  antiDpiMode: endpoint.antiDpiMode,
  tlsProfile: endpoint.tlsProfile,
  tlsAuthKey: endpoint.clientRandomAuthKey,
  antiDpiDesync: endpoint.antiDpiDesync,
  h2PaddingFrames: endpoint.h2PaddingFrames,
  h2PaddingFramesMin: endpoint.h2PaddingFramesMin,
  h2PaddingPerStream: endpoint.h2PaddingPerStream,
  h2PaddingMinBytes: endpoint.h2PaddingMinBytes,
  h2PaddingMaxBytes: endpoint.h2PaddingMaxBytes,
  h2PaddingStreamBytes: endpoint.h2PaddingStreamBytes,
  h2PaddingSessionBytes: endpoint.h2PaddingSessionBytes,
  keepaliveIntervalSecs: endpoint.keepaliveIntervalSecs,
  keepaliveSignal: endpoint.keepaliveSignal,
  sessionLifetimeSecs: endpoint.sessionLifetimeSecs,
  xhttpEnabled: endpoint.xhttpEnabled,
  xhttpPath: endpoint.xhttpPath,
  xhttpServerKey: endpoint.xhttpServerKey,
  xhttpPadFrames: endpoint.xhttpPadFrames,
  xhttpPadMinBytes: endpoint.xhttpPadMinBytes,
  xhttpPadMaxBytes: endpoint.xhttpPadMaxBytes,
  xhttpPadBudget: endpoint.xhttpPadBudget,
  transportTuning: endpoint.tuning,
  transportLimits: endpoint.tuning,
  sniPool: endpoint.sniPool,
  rotationAddresses: endpoint.rotationAddresses,
  rotationEnabled: endpoint.rotationEnabled,
  rotationMinSecs: endpoint.rotationMinSecs,
  rotationMaxSecs: endpoint.rotationMaxSecs,
  cattailEnabled: endpoint.cattailEnabled,
  cattailPorts: endpoint.cattailPorts,
  cattailKey: endpoint.cattailKey,
  cattailPattern: endpoint.cattailPattern,
  blockQuic: endpoint.blockQuic,
  ruExit: endpoint.ruExit,
  certificate: endpoint.certificate.isEmpty
      ? null
      : Certificate(
          name: 'certificate.pem',
          data: endpoint.certificate,
        ),
  customSni: endpoint.customSni,
  p2p: endpoint.p2p == null ? null : ServerP2pData.fromPlugin(endpoint.p2p!),
);

/// Converts a saved [ServerData] into an [Endpoint] for `tt://` deep-link export,
/// preserving NineLives, CatTail, rotation, and expert settings.
Endpoint endpointFromServerData(ServerData server) => Endpoint(
  name: server.name,
  hostName: server.domain,
  hasIpv6: server.ipv6,
  antiDpi: server.antiDpi,
  antiDpiMode: server.antiDpiMode,
  tlsProfile: server.tlsProfile,
  clientRandomAuthKey: server.tlsAuthKey,
  // A string left over from an earlier custom pick stays local.
  antiDpiDesync: server.engineAntiDpiDesync,
  h2PaddingFrames: server.h2PaddingFrames,
  h2PaddingFramesMin: server.h2PaddingFramesMin,
  h2PaddingPerStream: server.h2PaddingPerStream,
  h2PaddingMinBytes: server.h2PaddingMinBytes,
  h2PaddingMaxBytes: server.h2PaddingMaxBytes,
  h2PaddingStreamBytes: server.h2PaddingStreamBytes,
  h2PaddingSessionBytes: server.h2PaddingSessionBytes,
  keepaliveIntervalSecs: server.keepaliveIntervalSecs,
  keepaliveSignal: server.keepaliveSignal,
  sessionLifetimeSecs: server.sessionLifetimeSecs,
  xhttpEnabled: server.xhttpEnabled,
  xhttpPath: server.xhttpPath,
  xhttpServerKey: server.xhttpServerKey,
  xhttpPadFrames: server.xhttpPadFrames,
  xhttpPadMinBytes: server.xhttpPadMinBytes,
  xhttpPadMaxBytes: server.xhttpPadMaxBytes,
  xhttpPadBudget: server.xhttpPadBudget,
  tuning: server.effectiveTransportTuning,
  blockQuic: server.blockQuic,
  ruExit: server.ruExit,
  certificate: server.certificate?.data ?? '',
  // Ignore legacy fixed prefixes stored before 1.5.9.
  // ignore: avoid_redundant_argument_values
  clientRandom: '',
  customSni: server.customSni ?? '',
  sniPool: server.sniPool,
  rotationAddresses: server.rotationAddresses,
  rotationEnabled: server.rotationEnabled,
  rotationMinSecs: server.rotationMinSecs,
  rotationMaxSecs: server.rotationMaxSecs,
  cattailEnabled: server.cattailEnabled,
  cattailPorts: server.cattailPorts,
  cattailKey: server.cattailKey,
  cattailPattern: server.cattailPattern,
  username: server.username,
  password: server.password,
  addresses: server.ipAddress.isEmpty ? const [] : [server.ipAddress],
  dnsUpStreams: server.dnsServers,
  upStreamProtocol: UpStreamProtocolEncoder().convert(server.vpnProtocol),
  p2p: server.p2p?.toShareablePlugin(),
);

/// A new server from a trusttunnel_client config (TOML) - what the bot's
/// "Config for Linux / PC" button (tt2conf.py) sends. Only [endpoint] is
/// used: routing, lists and the rest come from the app's own settings.
///
/// Throws [FormatException] if [config] isn't such a config.
ServerData serverDataFromConfigFile(String config, {required String routingProfileId}) {
  final Configuration configuration;
  try {
    configuration = const ConfigurationCodec().decode(config);
  } on Object catch (e) {
    throw FormatException('Not a trusttunnel_client config: $e');
  }
  final endpoint = configuration.endpoint;
  if (endpoint.hostName.isEmpty ||
      (endpoint.addresses.isEmpty && endpoint.p2p == null) ||
      endpoint.username.isEmpty ||
      endpoint.password.isEmpty) {
    throw const FormatException('The config has no [endpoint] with hostname, addresses, username and password');
  }
  // The INI reader already turns TOML escapes (`\"`, `\\`) into characters;
  // unescaping again broke passwords with a backslash (`a\\nb` became a newline).
  final server = serverDataFromEndpoint(endpoint, routingProfileId: routingProfileId);
  // The CLI config has no name key; tt2conf.py puts the name in the first
  // comment line ("# 🇩🇪 Германия 1"). The decoder's fallback is "Server".
  final commentName = _firstCommentLine(config);

  return commentName == null || endpoint.name != 'Server' ? server : server.copyWith(name: commentName);
}

String? _firstCommentLine(String config) {
  final first = config.trimLeft().split('\n').first.trim();
  if (!first.startsWith('#')) return null;
  final text = first.substring(1).trim();

  final name = sanitizeDisplayName(text);

  return name.isEmpty ? null : name;
}
