import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpn_plugin/data/logs_reader.dart';
import 'package:vpn_plugin/domain/configuration_codec.dart';
import 'package:vpn_plugin/domain/query_log_encoder.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/configuration.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/endpoint_address.dart';
import 'package:vpn_plugin/models/logs/log_record.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/models/p2p_address.dart';
import 'package:vpn_plugin/models/query_log_row.dart';
import 'package:vpn_plugin/models/tunnel_ping.dart';
import 'package:vpn_plugin/platform_api.g.dart';

/// {@template vpn_plugin}
/// A plugin that provides VPN functionality across multiple platforms.
///
/// Defines the interface for managing VPN connections, monitoring connection
/// state changes, and accessing VPN traffic logs.
/// {@endtemplate}
abstract class VpnPlugin {
  /// {@template vpn_plugin_start}
  /// Starts the VPN connection with the specified configuration.
  ///
  /// The connection process is asynchronous. To monitor the actual connection
  /// state, observe the [states] stream.
  ///
  /// Throws a [PlatformException] if the VPN service fails to start.
  /// {@endtemplate}
  Future<void> start({required Configuration configuration});

  /// Starts a two-hop VPN chain: [firstConfiguration] runs without a TUN and
  /// exposes a loopback SOCKS5 proxy; [configuration] holds the TUN and reaches
  /// its server through that proxy.
  ///
  /// [firstHopAddresses] lists any extra numeric IPs of the first hop (e.g.
  /// resolved from its hostname before starting) so desktop routes exempt them
  /// from the second hop's TUN.
  Future<void> startChain({
    required Configuration firstConfiguration,
    required Configuration configuration,
    List<String> firstHopAddresses = const [],
  });

  /// {@template vpn_plugin_stop}
  /// Stops the active VPN connection.
  ///
  /// To confirm the connection has fully terminated, observe the [states] stream
  /// for the [VpnManagerState.disconnected] state.
  ///
  /// Throws a [PlatformException] if the VPN service cannot be stopped.
  /// {@endtemplate}
  Future<void> stop();

  /// {@template vpn_plugin_get_current_state}
  /// Retrieves the current state of the VPN connection.
  ///
  /// For continuous updates on state changes, use the [states] stream instead.
  ///
  /// Throws a [PlatformException] if the state cannot be retrieved.
  /// {@endtemplate}
  Future<VpnManagerState> getCurrentState();

  /// {@template vpn_plugin_update_configuration}
  /// Updates the VPN configuration for an existing VPN profile on iOS/macOS.
  ///
  /// This method has effect **only on iOS/macOS**. On other platforms it performs
  /// no changes.
  ///
  /// The platform implementation should update the system VPN profile
  /// if the [config] is specified or delete the profile
  /// entirely if it is `null`.
  ///
  /// Throws a [PlatformException] if the configuration cannot be updated on
  /// iOS/macOS.
  /// {@endtemplate}
  Future<void> updateConfiguration({required Configuration? configuration});

  /// {@template vpn_plugin_states}
  /// Stream of VPN connection state changes.
  ///
  /// Emits a new value whenever the VPN connection state changes.
  /// The stream is a broadcast stream, so multiple listeners can subscribe.
  /// {@endtemplate}
  abstract final Stream<VpnManagerState> states;

  /// {@template vpn_plugin_query_log}
  /// Stream of VPN traffic query logs.
  ///
  /// Emits [QueryLogRow] objects representing network traffic passing through the VPN.
  /// {@endtemplate}
  abstract final Stream<QueryLogRow> queryLog;

  /// Why the server couldn't be reached, from our engine build (Android,
  /// Linux); empty elsewhere. Live only: emitted just before the state
  /// change it explains.
  abstract final Stream<ConnectFailure> connectFailures;

  /// What the engine saw in the last session to the endpoint, from our engine
  /// build (Android, Linux); empty elsewhere. Live only: emitted when a
  /// session to the endpoint dies of something the engine can name.
  abstract final Stream<NetDiagnostic> netDiagnostics;

  /// The ping in milliseconds of the endpoint the engine picked, sent once
  /// per connect after the choice (our engine build, Android; item 13 of
  /// 1.5.9.5). Live only; empty where the platform has no such record.
  abstract final Stream<int> tunnelPings;

  /// The IP where the server given by name was reached with the right
  /// certificate, once per connect (our engine build of 1.6). Live only.
  abstract final Stream<String> endpointAddresses;

  /// The `"IP:port"` / `"[IPv6]:port"` where the home server (P2P) answered
  /// after certificate verification (`VPN_EVENT_P2P_ADDRESS`). Live only.
  /// Never write this value to logs or problem reports.
  abstract final Stream<String> p2pAddresses;

  /// Per-hop state changes when running a two-hop chain (hop 1 = first server,
  /// hop 2 = exit server with TUN). Live only.
  abstract final Stream<ChainHopState> hopStates;

  /// Per-hop connection failures when running a two-hop chain (hop 1 or hop 2).
  /// Emitted right before the [hopStates] transition it explains. Live only.
  abstract final Stream<ChainHopFailure> hopFailures;

  Future<List<LogRecord>> exportLogsFor(List<String> paths);

  Future<List<String>> fetchLogsPath();

  Future<void> clearLogs();

  /// Active loopback SOCKS5 proxy for app-internal HTTP requests while VPN is connected.
  Future<AppProxyInfo?> getAppProxyInfo();
}

/// {@template vpn_plugin_impl}
/// Default implementation of [VpnPlugin] that communicates with platform-specific code.
///
/// Uses platform channels to communicate with native VPN implementations.
/// {@endtemplate}
class VpnPluginImpl implements VpnPlugin {
  /// {@template vpn_plugin_impl_constructor}
  /// Creates a new [VpnPluginImpl] instance.
  ///
  /// Optionally accepts custom [channel] and [logChannel] for platform communication,
  /// primarily useful for testing.
  /// {@endtemplate}
  VpnPluginImpl({
    IVpnManager? api,
    EventChannel? channel,
    EventChannel? logChannel,
    EventChannel? failureChannel,
    EventChannel? diagnosticChannel,
    EventChannel? pingChannel,
    EventChannel? addressChannel,
    EventChannel? p2pAddressChannel,
    EventChannel? hopChannel,
  }) : _api = api ?? IVpnManager(),
       _logsReader = LogsReader(),
       _codec = const ConfigurationCodec(),
       _vpnChannel = channel ?? const EventChannel('vpn_plugin_event_channel'),
       _queryLogChannel = logChannel ?? const EventChannel('vpn_plugin_event_channel_query_log'),
       _failureChannel = failureChannel ?? const EventChannel('vpn_plugin_event_channel_failures'),
       _diagnosticChannel = diagnosticChannel ?? const EventChannel('vpn_plugin_event_channel_diagnostics'),
       _pingChannel = pingChannel ?? const EventChannel('vpn_plugin_event_channel_pings'),
       _addressChannel = addressChannel ?? const EventChannel('vpn_plugin_event_channel_addresses'),
       _p2pAddressChannel = p2pAddressChannel ?? const EventChannel('vpn_plugin_event_channel_p2p_addresses'),
       _hopChannel = hopChannel ?? const EventChannel('vpn_plugin_event_channel_hops');

  final ConfigurationCodec _codec;
  final IVpnManager _api;
  final EventChannel _vpnChannel;
  final EventChannel _queryLogChannel;
  final EventChannel _failureChannel;
  final EventChannel _diagnosticChannel;
  final EventChannel _pingChannel;
  final EventChannel _addressChannel;
  final EventChannel _p2pAddressChannel;
  final EventChannel _hopChannel;
  final LogsReader _logsReader;
  SharedPreferences? _storage;

  @override
  Future<VpnManagerState> getCurrentState() => _api.getCurrentState();

  @override
  Future<AppProxyInfo?> getAppProxyInfo() async {
    try {
      return await _api.getAppProxyInfo();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  final _logEncoder = QueryLogEncoder();

  /// {@macro vpn_plugin_start}
  @override
  Future<void> start({required Configuration configuration}) {
    final config = _codec.encode(configuration);
    return _api.start(config: config);
  }

  @override
  Future<void> startChain({
    required Configuration firstConfiguration,
    required Configuration configuration,
    List<String> firstHopAddresses = const [],
  }) {
    final firstConfig = _codec.encoder.encodeFirstHop(firstConfiguration);
    final config = _codec.encoder.encodeSecondHop(configuration);
    return _api.startChain(
      firstConfig: firstConfig,
      config: config,
      firstHopAddresses: firstHopAddresses,
    );
  }

  /// {@macro vpn_plugin_update_configuration}
  @override
  Future<void> updateConfiguration({required Configuration? configuration}) {
    String? config;

    if (configuration != null) {
      config = const ConfigurationEncoder().convert(configuration);
    }

    return _api.updateConfiguration(config: config);
  }

  /// {@macro vpn_plugin_stop}
  @override
  Future<void> stop() => _api.stop();

  /// {@macro vpn_plugin_states}
  @override
  Stream<VpnManagerState> get states => _vpnChannel.receiveBroadcastStream().map(_mapNativeToState).distinct();

  /// {@macro vpn_plugin_query_log}
  @override
  Stream<QueryLogRow> get queryLog => _queryLogChannel.receiveBroadcastStream().map(
    (e) => _logEncoder.convert(jsonDecode(e.toString()) as Map<String, Object?>),
  );

  @override
  late final Stream<ConnectFailure> connectFailures =
      _failureChannel
          .receiveBroadcastStream()
          // No handler on this platform (MissingPluginException): no failures.
          .handleError((Object _) {})
          .map(ConnectFailure.fromValue)
          .where((f) => f != null)
          .cast<ConnectFailure>();

  @override
  late final Stream<NetDiagnostic> netDiagnostics =
      _diagnosticChannel
          .receiveBroadcastStream()
          // No handler on this platform (MissingPluginException): no diagnostics.
          .handleError((Object _) {})
          .map((dynamic raw) => NetDiagnostic.parse(raw as String?))
          .where((d) => d != null)
          .cast<NetDiagnostic>();

  @override
  late final Stream<int> tunnelPings =
      _pingChannel
          .receiveBroadcastStream()
          // No handler on this platform (MissingPluginException): no pings.
          .handleError((Object _) {})
          .map(TunnelPing.fromValue)
          .where((ms) => ms != null)
          .cast<int>();

  @override
  late final Stream<String> endpointAddresses =
      _addressChannel
          .receiveBroadcastStream()
          // No handler on this platform (MissingPluginException): no addresses.
          .handleError((Object _) {})
          .map(EndpointAddress.ipOf)
          .where((ip) => ip != null)
          .cast<String>();

  @override
  late final Stream<String> p2pAddresses =
      _p2pAddressChannel
          .receiveBroadcastStream()
          // No handler on this platform (MissingPluginException): no addresses.
          .handleError((Object _) {})
          .map(P2pAddress.parse)
          .where((addr) => addr != null)
          .cast<String>();

  late final Stream<Object?> _hopEvents = _hopChannel
      .receiveBroadcastStream()
      // No handler on this platform (MissingPluginException): no hop events.
      .handleError((Object _) {});

  @override
  late final Stream<ChainHopState> hopStates =
      _hopEvents.map(ChainHopState.fromRaw).where((e) => e != null).cast<ChainHopState>();

  @override
  late final Stream<ChainHopFailure> hopFailures =
      _hopEvents.map(ChainHopFailure.fromRaw).where((e) => e != null).cast<ChainHopFailure>();

  /// Converts raw platform-specific state values to [VpnManagerState] enum values.
  static VpnManagerState _mapNativeToState(dynamic raw) {
    if (raw is int) {
      switch (raw) {
        case 0:
          return VpnManagerState.disconnected;
        case 1:
          return VpnManagerState.connecting;
        case 2:
          return VpnManagerState.connected;
        case 3:
          return VpnManagerState.waitingForRecovery;
        case 4:
          return VpnManagerState.recovering;
        case 5:
          return VpnManagerState.waitingForNetwork;
      }
    }

    return VpnManagerState.disconnected;
  }

  @override
  Future<List<LogRecord>> exportLogsFor(List<String> paths) async {
    final records = <LogRecord>[];
    for (final path in paths) {
      records.addAll(await _logsReader.readLogs(path));
    }

    return records;
  }

  @override
  Future<List<String>> fetchLogsPath() async {
    _storage ??= await SharedPreferences.getInstance();
    final logsPaths = await _api.exportLogs();
    await _storage!.setStringList('logs_paths_vpn_plugin', logsPaths);
    return logsPaths;
  }

  @override
  Future<void> clearLogs() async {
    await _api.clearLogs();

    _storage ??= await SharedPreferences.getInstance();
    final logPaths = _storage?.getStringList('logs_paths_vpn_plugin');
    if (logPaths?.isEmpty ?? true) {
      return;
    }

    for (final path in logPaths!) {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    }

    await _storage?.remove('logs_paths_vpn_plugin');
  }
}
