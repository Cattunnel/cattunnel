import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/app_database.dart' as db;
import 'package:trusttunnel/data/datasources/chain_datasource.dart';
import 'package:trusttunnel/data/model/chain.dart';

/// Drift-backed implementation of [ChainDataSource].
class ChainDataSourceImpl implements ChainDataSource {
  final db.AppDatabase database;

  ChainDataSourceImpl({required this.database});

  @override
  Future<List<Chain>> getAllChains() async {
    final rows = await (database.select(
      database.chains,
    )..orderBy([(c) => OrderingTerm.asc(c.position), (c) => OrderingTerm.asc(c.id)])).get();
    if (rows.isEmpty) return const [];

    final hopRows = await (database.select(
      database.chainHops,
    )..orderBy([(h) => OrderingTerm.asc(h.chainId), (h) => OrderingTerm.asc(h.position)])).get();

    final hopsByChain = <int, List<ChainHop>>{};
    for (final hop in hopRows) {
      (hopsByChain[hop.chainId] ??= []).add(_hopFromRow(hop));
    }

    return [
      for (final row in rows) _chainFromRow(row, hopsByChain[row.id] ?? const []),
    ];
  }

  @override
  Future<Chain?> getChainById({required String id}) async {
    final parsedId = int.tryParse(id);
    if (parsedId == null) return null;

    final row = await (database.select(database.chains)..where((c) => c.id.equals(parsedId))).getSingleOrNull();
    if (row == null) return null;

    final hops = await _hopsFor(parsedId);

    return _chainFromRow(row, hops);
  }

  @override
  Future<Chain?> getSelectedChain() async {
    final row = await (database.select(database.chains)..where((c) => c.selected.equals(true))).getSingleOrNull();
    if (row == null) return null;

    final hops = await _hopsFor(row.id);

    return _chainFromRow(row, hops);
  }

  @override
  Future<Chain> addChain({required ChainData request}) => database.transaction(() async {
    if (request.selected) {
      await _clearSelection();
    }

    final chainId = await database.chains.insertOne(
      db.ChainsCompanion.insert(
        name: request.name,
        selected: Value(request.selected),
        position: Value(request.position),
      ),
    );

    final hops = _normalizedHops(request.hops);
    await _insertHops(chainId, hops);

    return Chain(
      id: chainId.toString(),
      name: request.name,
      selected: request.selected,
      position: request.position,
      hops: hops,
    );
  });

  @override
  Future<void> updateChain({required String id, required ChainData request}) => database.transaction(() async {
    final parsedId = int.parse(id);

    if (request.selected) {
      await _clearSelection();
    }

    await (database.chains.update()..where((c) => c.id.equals(parsedId))).write(
      db.ChainsCompanion(
        name: Value(request.name),
        selected: Value(request.selected),
        position: Value(request.position),
      ),
    );

    await database.chainHops.deleteWhere((h) => h.chainId.equals(parsedId));
    await _insertHops(parsedId, _normalizedHops(request.hops));
  });

  @override
  Future<void> removeChain({required String id}) => database.transaction(() async {
    final parsedId = int.parse(id);
    await database.chainHops.deleteWhere((h) => h.chainId.equals(parsedId));
    await database.chains.deleteWhere((c) => c.id.equals(parsedId));
  });

  @override
  Future<void> setSelectedChainId({required String? id}) => database.transaction(() async {
    await _clearSelection();

    if (id != null) {
      await (database.chains.update()..where((c) => c.id.equals(int.parse(id)))).write(
        const db.ChainsCompanion(selected: Value(true)),
      );
    }

    // Same rule as ServerDataSourceImpl.setSelectedServerId: once a stale
    // missing-from-subscription server is no longer selected, drop it while
    // preserving chain_hops.server_name.
    final stale = await (database.select(
      database.servers,
    )..where((s) => s.missingFromSubscription.equals(true) & s.selected.equals(false))).get();
    for (final row in stale) {
      await (database.chainHops.update()..where((h) => h.serverId.equals(row.id))).write(
        const db.ChainHopsCompanion(serverId: Value(null)),
      );
      await database.serverP2p.deleteWhere((p) => p.serverId.equals(row.id));
      await database.dnsServers.deleteWhere((d) => d.serverId.equals(row.id));
      await database.certificateTable.deleteWhere((c) => c.serverId.equals(row.id));
      await database.serverAddress.deleteWhere((a) => a.serverId.equals(row.id));
      await database.servers.deleteWhere((s) => s.id.equals(row.id));
    }
  });

  @override
  Future<void> setPositions({required List<String> orderedIds}) => database.transaction(() async {
    for (final (index, id) in orderedIds.indexed) {
      await (database.chains.update()..where((c) => c.id.equals(int.parse(id)))).write(
        db.ChainsCompanion(position: Value(index)),
      );
    }
  });

  Future<void> _clearSelection() async {
    await (database.servers.update()..where((s) => s.selected.equals(true))).write(
      const db.ServersCompanion(selected: Value(false)),
    );
    await (database.chains.update()..where((c) => c.selected.equals(true))).write(
      const db.ChainsCompanion(selected: Value(false)),
    );
  }

  Future<List<ChainHop>> _hopsFor(int chainId) async {
    final rows = await (database.select(database.chainHops)
          ..where((h) => h.chainId.equals(chainId))
          ..orderBy([(h) => OrderingTerm.asc(h.position)]))
        .get();

    return rows.map(_hopFromRow).toList();
  }

  List<ChainHop> _normalizedHops(List<ChainHop> hops) => [
    for (final (index, hop) in hops.indexed)
      ChainHop(
        position: index,
        serverId: hop.serverId,
        serverName: hop.serverName,
        padOff: hop.padOff,
      ),
  ];

  Future<void> _insertHops(int chainId, List<ChainHop> hops) async {
    if (hops.isEmpty) return;
    await database.chainHops.insertAll(
      hops.map(
        (hop) => db.ChainHopsCompanion.insert(
          chainId: chainId,
          position: hop.position,
          serverId: Value(hop.serverId == null ? null : int.parse(hop.serverId!)),
          serverName: hop.serverName,
          padOff: Value(hop.padOff),
        ),
      ),
    );
  }

  static Chain _chainFromRow(db.ChainRow row, List<ChainHop> hops) => Chain(
    id: row.id.toString(),
    name: row.name,
    selected: row.selected,
    position: row.position,
    hops: hops,
  );

  static ChainHop _hopFromRow(db.ChainHopRow row) => ChainHop(
    position: row.position,
    serverId: row.serverId?.toString(),
    serverName: row.serverName,
    padOff: row.padOff,
  );
}
