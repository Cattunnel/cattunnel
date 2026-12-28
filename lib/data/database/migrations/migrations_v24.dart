import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// 1.6 single migration: last verified server address (server_address),
/// chains (chains, chain_hops) and home P2P servers (server_p2p).
class MigrationsV24 implements Migrations {
  const MigrationsV24();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    for (final name in const ['server_address', 'chains', 'chain_hops', 'server_p2p']) {
      if (!await database.tableExists(name)) {
        await m.createTable(database.tableNamed(name));
      }
    }
    await database.customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_one_selected_chain '
      'ON chains(selected) WHERE selected = 1',
    );
  }
}
