import 'package:collection/collection.dart';
import 'package:trusttunnel/data/datasources/auto_connect_on_launch_settings_datasource.dart';
import 'package:trusttunnel/data/datasources/chain_datasource.dart';
import 'package:trusttunnel/data/datasources/server_datasource.dart';
import 'package:trusttunnel/data/model/active_target.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/model/server.dart';

/// Shared source of "what to connect" (ordinary server | Home P2P | 2-hop chain)
/// for the main screen, auto-connect on launch, Quick Settings tile, and tray.
abstract class ActiveTargetRepository {
  /// Returns the currently selected target (never both a server and a chain).
  Future<ActiveTarget?> getSelected();

  /// Returns the target to use for auto-connect / Quick Settings tile:
  /// the selected target in DB, or the legacy persisted `lastServerId` fallback.
  Future<ActiveTarget?> getLastTarget();

  /// Transactionally selects a server (clearing any selected chain).
  Future<void> selectServer(String? serverId);

  /// Transactionally selects a chain (clearing any selected server).
  Future<void> selectChain(String? chainId);

  /// Wraps a [Server] as an [OrdinaryServerTarget] or [HomeServerTarget].
  ActiveTarget targetForServer(Server server);

  /// Resolves a [Chain]'s hop servers into a [ChainTarget].
  Future<ChainTarget> resolveChain(Chain chain);
}

class ActiveTargetRepositoryImpl implements ActiveTargetRepository {
  final ServerDataSource _serverDataSource;
  final ChainDataSource _chainDataSource;
  final AutoConnectOnLaunchSettingsDataSource? _autoConnectDataSource;

  ActiveTargetRepositoryImpl({
    required ServerDataSource serverDataSource,
    required ChainDataSource chainDataSource,
    AutoConnectOnLaunchSettingsDataSource? autoConnectDataSource,
  }) : _serverDataSource = serverDataSource,
       _chainDataSource = chainDataSource,
       _autoConnectDataSource = autoConnectDataSource;

  @override
  ActiveTarget targetForServer(Server server) =>
      server.serverData.isP2p ? HomeServerTarget(server) : OrdinaryServerTarget(server);

  @override
  Future<ActiveTarget?> getSelected() async {
    final selectedChain = await _chainDataSource.getSelectedChain();
    if (selectedChain != null) {
      return resolveChain(selectedChain);
    }

    final servers = await _serverDataSource.getAllServers();
    final selectedServer = servers.firstWhereOrNull((s) => s.serverData.selected);
    if (selectedServer == null) return null;

    return targetForServer(selectedServer);
  }

  @override
  Future<ActiveTarget?> getLastTarget() async {
    final selected = await getSelected();
    if (selected != null) return selected;

    final lastServerId = await _autoConnectDataSource?.getLastServerId();
    if (lastServerId == null) return null;

    try {
      final server = await _serverDataSource.getServerById(id: lastServerId);

      return targetForServer(server);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> selectServer(String? serverId) async {
    await _serverDataSource.setSelectedServerId(id: serverId);
    await _autoConnectDataSource?.setLastServerId(serverId);
  }

  @override
  Future<void> selectChain(String? chainId) async {
    await _chainDataSource.setSelectedChainId(id: chainId);
    if (chainId != null) {
      await _autoConnectDataSource?.setLastServerId(null);
    }
  }

  @override
  Future<ChainTarget> resolveChain(Chain chain) async {
    final servers = await _serverDataSource.getAllServers();
    final byId = {for (final s in servers) s.id: s};
    final firstId = chain.firstHop?.serverId;
    final secondId = chain.secondHop?.serverId;

    return ChainTarget(
      chain: chain,
      firstServer: firstId == null ? null : byId[firstId],
      secondServer: secondId == null ? null : byId[secondId],
    );
  }
}
