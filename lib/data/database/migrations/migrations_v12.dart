import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// servers.block_quic - QUIC off, see ServerData.blockQuic.
class MigrationsV12 implements Migrations {
  const MigrationsV12();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['block_quic']);
  }
}
