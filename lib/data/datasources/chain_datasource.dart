import 'package:trusttunnel/data/model/chain.dart';

/// Persistence interface for server chains (`chains` + `chain_hops`).
abstract class ChainDataSource {
  Future<List<Chain>> getAllChains();

  Future<Chain?> getChainById({required String id});

  Future<Chain?> getSelectedChain();

  Future<Chain> addChain({required ChainData request});

  Future<void> updateChain({required String id, required ChainData request});

  Future<void> removeChain({required String id});

  /// Marks the chain with [id] as selected and unselects every other chain and
  /// every server in one transaction so a server and a chain are never selected
  /// at the same time.
  Future<void> setSelectedChainId({required String? id});

  Future<void> setPositions({required List<String> orderedIds});
}
