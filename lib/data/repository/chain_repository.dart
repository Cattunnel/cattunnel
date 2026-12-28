import 'package:trusttunnel/data/datasources/chain_datasource.dart';
import 'package:trusttunnel/data/model/chain.dart';

abstract class ChainRepository {
  Future<List<Chain>> getAllChains();

  Future<Chain?> getChainById({required String id});

  Future<Chain?> getSelectedChain();

  Future<Chain> addChain({required ChainData request});

  Future<void> updateChain({required String id, required ChainData request});

  Future<void> removeChain({required String id});

  Future<void> setSelectedChainId({required String? id});

  Future<void> setPositions({required List<String> orderedIds});
}

class ChainRepositoryImpl implements ChainRepository {
  final ChainDataSource _chainDataSource;

  ChainRepositoryImpl({required ChainDataSource chainDataSource}) : _chainDataSource = chainDataSource;

  @override
  Future<List<Chain>> getAllChains() => _chainDataSource.getAllChains();

  @override
  Future<Chain?> getChainById({required String id}) => _chainDataSource.getChainById(id: id);

  @override
  Future<Chain?> getSelectedChain() => _chainDataSource.getSelectedChain();

  @override
  Future<Chain> addChain({required ChainData request}) => _chainDataSource.addChain(request: request);

  @override
  Future<void> updateChain({required String id, required ChainData request}) =>
      _chainDataSource.updateChain(id: id, request: request);

  @override
  Future<void> removeChain({required String id}) => _chainDataSource.removeChain(id: id);

  @override
  Future<void> setSelectedChainId({required String? id}) => _chainDataSource.setSelectedChainId(id: id);

  @override
  Future<void> setPositions({required List<String> orderedIds}) =>
      _chainDataSource.setPositions(orderedIds: orderedIds);
}
