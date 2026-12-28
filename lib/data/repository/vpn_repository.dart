import 'dart:async';

import 'package:adguard_logger/adguard_logger.dart';
import 'package:trusttunnel/common/utils/host_port.dart';
import 'package:trusttunnel/data/datasources/server_address_datasource.dart';
import 'package:trusttunnel/data/datasources/server_p2p_datasource.dart';
import 'package:trusttunnel/data/datasources/vpn_datasource.dart';
import 'package:trusttunnel/data/domain/chain_config_builder.dart';
import 'package:trusttunnel/data/model/routing_profile.dart';
import 'package:trusttunnel/data/model/server.dart';
import 'package:trusttunnel/data/model/vpn_configuration_log_level.dart';
import 'package:trusttunnel/data/model/vpn_log.dart';
import 'package:trusttunnel/data/model/vpn_state.dart';
import 'package:vpn_plugin/models/chain_hop_event.dart';
import 'package:vpn_plugin/models/connect_failure.dart';
import 'package:vpn_plugin/models/net_diagnostic.dart';
import 'package:vpn_plugin/platform_api.g.dart' as p;

abstract class VpnRepository {
  Future<void> start({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  });

  /// Starts a two-hop VPN chain: [firstServer] is hop 1 (no TUN) and [server]
  /// is hop 2 (exit server with TUN).
  Future<void> startChain({
    required Server firstServer,
    List<String> firstHopAddresses = const [],
    required Server server,
    bool secondHopPadOff = false,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  });

  Future<Stream<VpnState>> listenToStates();

  Future<void> updateConfiguration({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  });

  Future<void> deleteConfiguration();

  Future<Stream<VpnLog>> listenToLogs();

  /// Why the server couldn't be reached (our engine build; Android, Linux).
  Stream<ConnectFailure> get connectFailures;

  /// What the engine saw in the last session to the endpoint (our engine
  /// build; Android, Linux).
  Stream<NetDiagnostic> get netDiagnostics;

  /// The ping in ms of the endpoint the engine picked, once per connect
  /// (our engine build, Android).
  Stream<int> get tunnelPings;

  /// Where the home server (P2P) answered (`IP:port`). Never logged.
  Stream<String> get p2pAddresses;

  /// Per-hop state changes when running a two-hop chain.
  Stream<ChainHopState> get hopStates;

  /// Per-hop connection failures when running a two-hop chain.
  Stream<ChainHopFailure> get hopFailures;

  Future<VpnState> requestState();

  /// Active loopback SOCKS5 proxy for app-internal HTTP requests while VPN is connected.
  Future<p.AppProxyInfo?> getAppProxyInfo();

  Future<void> stop();
}

class VpnRepositoryImpl implements VpnRepository {
  final VpnDataSource _vpnDataSource;
  final ServerAddressDataSource _addresses;
  final ServerP2pDataSource? _p2pDataSource;

  /// The server given by name that is being connected to, for the address the
  /// engine reports.
  ({String serverId, String host})? _named;
  String? _activeP2pServerId;
  bool _listeningToAddresses = false;
  bool _listeningToP2pAddresses = false;

  VpnRepositoryImpl({
    required VpnDataSource vpnDataSource,
    required ServerAddressDataSource serverAddressDataSource,
    ServerP2pDataSource? serverP2pDataSource,
  }) : _vpnDataSource = vpnDataSource,
       _addresses = serverAddressDataSource,
       _p2pDataSource = serverP2pDataSource;

  void _ensureP2pAddressListener() {
    if (_listeningToP2pAddresses || _p2pDataSource == null) return;
    _listeningToP2pAddresses = true;
    _vpnDataSource.p2pAddresses.listen(_onP2pAddress);
  }

  Future<void> _onP2pAddress(String address) async {
    final serverId = _activeP2pServerId;
    final p2p = _p2pDataSource;
    if (serverId == null || p2p == null || address.isEmpty) return;
    try {
      await p2p.recordLastAddress(serverId: serverId, address: address);
    } on Object {
      // Never log the home address.
    }
  }

  @override
  Future<void> start({
    required Server server,
    required List<String> excludedRoutes,
    required RoutingProfile routingProfile,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    if (server.serverData.isP2p) {
      _named = null;
      _activeP2pServerId = server.id;
      _ensureP2pAddressListener();
      await _vpnDataSource.start(
        server: server.serverData,
        routingProfile: routingProfile.data,
        excludedRoutes: excludedRoutes,
        logLevel: logLevel,
      );

      return;
    }

    _activeP2pServerId = null;

    final (host, port) = parseHostPort(server.serverData.ipAddress);
    final name = serverNameOf(host);
    _named = name == null ? null : (serverId: server.id, host: name);
    if (!_listeningToAddresses) {
      _listeningToAddresses = true;
      // For the life of the app, like the repository itself.
      _vpnDataSource.endpointAddresses.listen(_onEndpointAddress);
    }
    final ip = name == null ? null : await _savedIp(server.id, name);

    await _vpnDataSource.start(
      server: server.serverData,
      lastKnownAddress: ip == null ? '' : joinIpPort(ip, port),
      routingProfile: routingProfile.data,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );
  }

  @override
  Future<void> startChain({
    required Server firstServer,
    List<String> firstHopAddresses = const [],
    required Server server,
    bool secondHopPadOff = false,
    required List<String> excludedRoutes,
    required RoutingProfile routingProfile,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    _named = null;
    _activeP2pServerId = firstServer.serverData.isP2p ? firstServer.id : null;
    if (_activeP2pServerId != null) {
      _ensureP2pAddressListener();
    }
    var firstLastKnown = '';
    if (!firstServer.serverData.isP2p && firstServer.serverData.ipAddress.isNotEmpty) {
      final (firstHost, firstPort) = parseHostPort(firstServer.serverData.ipAddress);
      final firstName = serverNameOf(firstHost);
      final firstIp = firstName == null ? null : await _savedIp(firstServer.id, firstName);
      if (firstIp != null) firstLastKnown = joinIpPort(firstIp, firstPort);
    }

    var secondLastKnown = '';
    if (server.serverData.ipAddress.isNotEmpty) {
      final (host, port) = parseHostPort(server.serverData.ipAddress);
      final name = serverNameOf(host);
      final ip = name == null ? null : await _savedIp(server.id, name);
      if (ip != null) secondLastKnown = joinIpPort(ip, port);
    }

    final resolvedFirstAddresses = firstHopAddresses.isNotEmpty
        ? firstHopAddresses
        : ChainConfigBuilder.collectFirstHopAddresses(
            firstServer.serverData,
            lastKnownAddress: firstLastKnown,
          );

    await _vpnDataSource.startChain(
      firstServer: firstServer.serverData,
      firstLastKnownAddress: firstLastKnown,
      firstHopAddresses: resolvedFirstAddresses,
      server: server.serverData,
      lastKnownAddress: secondLastKnown,
      secondHopPadOff: secondHopPadOff,
      routingProfile: routingProfile.data,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );
  }

  /// The address is a spare: without it the connection goes on by name.
  Future<String?> _savedIp(String serverId, String host) async {
    try {
      return await _addresses.ipOf(serverId: serverId, host: host);
    } catch (e, st) {
      logger.logError('The last address of the server was not read', error: e, stackTrace: st);

      return null;
    }
  }

  Future<void> _onEndpointAddress(String ip) async {
    final named = _named;
    if (named == null) return;
    try {
      await _addresses.save(serverId: named.serverId, host: named.host, ip: ip);
    } catch (e, st) {
      logger.logError('The last address of the server was not saved', error: e, stackTrace: st);
    }
  }

  @override
  Future<Stream<VpnState>> listenToStates() async => _vpnDataSource.vpnState;

  @override
  Future<void> stop() {
    _named = null;
    _activeP2pServerId = null;

    return _vpnDataSource.stop();
  }

  @override
  Future<Stream<VpnLog>> listenToLogs() async => _vpnDataSource.vpnLogs;

  @override
  Stream<ConnectFailure> get connectFailures => _vpnDataSource.connectFailures;

  @override
  Stream<NetDiagnostic> get netDiagnostics => _vpnDataSource.netDiagnostics;

  @override
  Stream<int> get tunnelPings => _vpnDataSource.tunnelPings;

  @override
  Stream<String> get p2pAddresses => _vpnDataSource.p2pAddresses;

  @override
  Stream<ChainHopState> get hopStates => _vpnDataSource.hopStates;

  @override
  Stream<ChainHopFailure> get hopFailures => _vpnDataSource.hopFailures;

  @override
  Future<VpnState> requestState() => _vpnDataSource.requestState();

  @override
  Future<p.AppProxyInfo?> getAppProxyInfo() => _vpnDataSource.getAppProxyInfo();

  @override
  Future<void> updateConfiguration({
    required Server server,
    required RoutingProfile routingProfile,
    required List<String> excludedRoutes,
    required VpnConfigurationLogLevel logLevel,
  }) async {
    await _vpnDataSource.updateConfiguration(
      server: server.serverData,
      routingProfile: routingProfile.data,
      excludedRoutes: excludedRoutes,
      logLevel: logLevel,
    );
  }

  @override
  Future<void> deleteConfiguration() => _vpnDataSource.deleteConfiguration();
}
