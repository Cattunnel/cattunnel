import 'package:trusttunnel/common/controller/concurrency/sequential_controller_handler.dart';
import 'package:trusttunnel/common/controller/controller/state_controller.dart';
import 'package:trusttunnel/common/error/exception_utils.dart';
import 'package:trusttunnel/common/error/model/presentation_exception.dart';
import 'package:trusttunnel/data/model/chain.dart';
import 'package:trusttunnel/data/repository/chain_repository.dart';
import 'package:trusttunnel/data/repository/server_repository.dart';
import 'package:trusttunnel/feature/server/servers/controller/servers_states.dart';

/// {@template products_controller}
/// Controller for managing servers, chains, and selection state.
/// {@endtemplate}
final class ServersController extends BaseStateController<ServersState> with SequentialControllerHandler {
  final ServerRepository _repository;
  final ChainRepository? _chainRepository;

  /// {@macro products_controller}
  ServersController({
    required ServerRepository repository,
    ChainRepository? chainRepository,
    super.initialState = const ServersState.initial(),
  }) : _repository = repository,
       _chainRepository = chainRepository;

  void fetchServers() {
    handle(
      () async {
        setState(
          ServersState.loading(
            servers: state.servers,
            chains: state.chains,
          ),
        );

        final servers = await _repository.getAllServers();
        final chains = await _chainRepository?.getAllChains() ?? const <Chain>[];

        setState(
          ServersState.idle(
            servers: servers,
            chains: chains,
          ),
        );
      },
      errorHandler: _onError,
      completionHandler: _onCompleted,
    );
  }

  /// Selects a server (and clears any selected chain).
  void selectServer(String? serverId) {
    handle(
      () async {
        final operatingServers = state.servers;
        final operatingChains = state.chains;

        setState(
          ServersState.loading(
            servers: operatingServers,
            chains: operatingChains,
          ),
        );

        await _repository.setSelectedServerId(id: serverId);

        final servers = operatingServers
            .map(
              (e) => e.copyWith(serverData: e.serverData.copyWith(selected: e.id == serverId)),
            )
            .toList();
        final chains = serverId == null
            ? operatingChains
            : operatingChains.map((c) => c.copyWith(selected: false)).toList();

        setState(
          ServersState.idle(
            servers: servers,
            chains: chains,
          ),
        );
      },
      errorHandler: _onError,
      completionHandler: _onCompleted,
    );
  }

  /// Selects a chain (and clears any selected server).
  void selectChain(String? chainId) {
    final chainRepo = _chainRepository;
    if (chainRepo == null) return;
    handle(
      () async {
        final operatingServers = state.servers;
        final operatingChains = state.chains;

        setState(
          ServersState.loading(
            servers: operatingServers,
            chains: operatingChains,
          ),
        );

        await chainRepo.setSelectedChainId(id: chainId);

        final servers = chainId == null
            ? operatingServers
            : operatingServers.map((e) => e.copyWith(serverData: e.serverData.copyWith(selected: false))).toList();
        final chains = operatingChains.map((c) => c.copyWith(selected: c.id == chainId)).toList();

        setState(
          ServersState.idle(
            servers: servers,
            chains: chains,
          ),
        );
      },
      errorHandler: _onError,
      completionHandler: _onCompleted,
    );
  }

  /// Flips the favorite mark of [serverId] and updates the list in place.
  void toggleFavorite(String serverId) {
    handle(
      () async {
        final operatingServers = state.servers;
        final current = operatingServers.where((e) => e.id == serverId).firstOrNull;
        if (current == null) return;

        final favorite = !current.favorite;
        await _repository.setFavorite(serverId: serverId, favorite: favorite);

        setState(
          ServersState.idle(
            servers: operatingServers.map((e) => e.id == serverId ? e.copyWith(favorite: favorite) : e).toList(),
            chains: state.chains,
          ),
        );
      },
      errorHandler: _onError,
      completionHandler: _onCompleted,
    );
  }

  PresentationException _parseException(
    Object? exception,
  ) => ExceptionUtils.toPresentationException(
    exception: exception,
  );

  Future<void> _onError(Object? error, StackTrace _) async {
    final presentationException = _parseException(error);

    setState(
      ServersState.exception(
        exception: presentationException,
        servers: state.servers,
        chains: state.chains,
      ),
    );
  }

  Future<void> _onCompleted() async => setState(
    ServersState.idle(
      servers: state.servers,
      chains: state.chains,
    ),
  );
}
