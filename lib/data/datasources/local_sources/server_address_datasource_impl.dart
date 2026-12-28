import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/app_database.dart' as db;
import 'package:trusttunnel/data/datasources/server_address_datasource.dart';

class ServerAddressDataSourceImpl implements ServerAddressDataSource {
  final db.AppDatabase database;

  const ServerAddressDataSourceImpl({required this.database});

  @override
  Future<String?> ipOf({required String serverId, required String host}) async {
    final row = await (database.select(
      database.serverAddress,
    )..where((a) => a.serverId.equals(int.parse(serverId)))).getSingleOrNull();

    return row?.host == host ? row?.ip : null;
  }

  @override
  Future<void> save({required String serverId, required String host, required String ip}) => database.transaction(
    () async {
      final id = int.parse(serverId);
      // The server may be gone by the time its connection reports.
      final exists = await (database.select(database.servers)..where((s) => s.id.equals(id))).getSingleOrNull();
      if (exists == null) return;
      await database.serverAddress.insertOnConflictUpdate(
        db.ServerAddressCompanion.insert(
          serverId: Value(id),
          host: host,
          ip: ip,
          seenAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    },
  );
}
