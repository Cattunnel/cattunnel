import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/app_database.dart' as db;
import 'package:trusttunnel/data/datasources/server_p2p_datasource.dart';
import 'package:trusttunnel/data/model/server_p2p_data.dart';
import 'package:vpn_plugin/models/p2p_settings.dart';

/// Drift-backed implementation of [ServerP2pDataSource].
class ServerP2pDataSourceImpl implements ServerP2pDataSource {
  final db.AppDatabase database;

  ServerP2pDataSourceImpl({required this.database});

  @override
  Future<ServerP2pData?> getByServerId({required String serverId}) async {
    final parsedId = int.tryParse(serverId);
    if (parsedId == null) return null;

    final row = await (database.select(
      database.serverP2p,
    )..where((t) => t.serverId.equals(parsedId))).getSingleOrNull();

    return row == null ? null : fromRow(row);
  }

  @override
  Future<Map<String, ServerP2pData>> getAll() async {
    final rows = await database.select(database.serverP2p).get();

    return {for (final row in rows) row.serverId.toString(): fromRow(row)};
  }

  @override
  Future<void> save({required String serverId, required ServerP2pData data}) async {
    final parsedId = int.parse(serverId);
    final effectiveLastAddress = data.remember ? data.lastAddress : '';
    final effectiveLastSeen = data.remember ? data.lastSeen?.toIso8601String() : null;

    await database.serverP2p.insertOnConflictUpdate(
      db.ServerP2pCompanion.insert(
        serverId: Value(parsedId),
        key: data.key,
        services: Value(data.services),
        mask: Value(data.mask),
        known: Value(data.known),
        lastAddress: Value(effectiveLastAddress),
        lastSeen: Value(effectiveLastSeen),
        remember: Value(data.remember),
        knockFirst: Value(data.knockFirst),
      ),
    );
  }

  @override
  Future<void> recordLastAddress({
    required String serverId,
    required String address,
    DateTime? seenAt,
  }) async {
    final parsedId = int.tryParse(serverId);
    if (parsedId == null) return;

    final normalized = P2pSettings.normalizeAddress(address);
    if (normalized == null) return;

    final existing = await (database.select(
      database.serverP2p,
    )..where((t) => t.serverId.equals(parsedId))).getSingleOrNull();
    if (existing == null || !existing.remember) return;

    await (database.serverP2p.update()..where((t) => t.serverId.equals(parsedId))).write(
      db.ServerP2pCompanion(
        lastAddress: Value(normalized),
        lastSeen: Value((seenAt ?? DateTime.now()).toUtc().toIso8601String()),
      ),
    );
  }

  @override
  Future<void> forgetLastAddress({required String serverId}) async {
    final parsedId = int.tryParse(serverId);
    if (parsedId == null) return;

    await (database.serverP2p.update()..where((t) => t.serverId.equals(parsedId))).write(
      const db.ServerP2pCompanion(
        lastAddress: Value(''),
        lastSeen: Value(null),
      ),
    );
  }

  @override
  Future<void> setRemember({required String serverId, required bool remember}) async {
    final parsedId = int.tryParse(serverId);
    if (parsedId == null) return;

    await (database.serverP2p.update()..where((t) => t.serverId.equals(parsedId))).write(
      remember
          ? const db.ServerP2pCompanion(remember: Value(true))
          : const db.ServerP2pCompanion(
              remember: Value(false),
              lastAddress: Value(''),
              lastSeen: Value(null),
            ),
    );
  }

  @override
  Future<void> setKnockFirst({required String serverId, required bool knockFirst}) async {
    final parsedId = int.tryParse(serverId);
    if (parsedId == null) return;

    await (database.serverP2p.update()..where((t) => t.serverId.equals(parsedId))).write(
      db.ServerP2pCompanion(knockFirst: Value(knockFirst)),
    );
  }

  @override
  Future<void> delete({required String serverId}) async {
    final parsedId = int.tryParse(serverId);
    if (parsedId == null) return;

    await database.serverP2p.deleteWhere((t) => t.serverId.equals(parsedId));
  }

  static ServerP2pData fromRow(db.ServerP2pRow row) => ServerP2pData(
    key: row.key,
    services: row.services,
    mask: row.mask,
    known: row.known,
    lastAddress: row.remember ? row.lastAddress : '',
    lastSeen: row.remember && row.lastSeen != null ? DateTime.tryParse(row.lastSeen!) : null,
    remember: row.remember,
    knockFirst: row.knockFirst,
  );
}
