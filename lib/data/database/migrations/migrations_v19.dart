import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// Server order as in the subscription (servers.subscription_position), the
/// favorite_servers table and the server_groups table (group labels, order).
/// Existing subscription rows get their order by row id, the best the old data
/// can tell.
class MigrationsV19 implements Migrations {
  const MigrationsV19();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['subscription_position']);

    await database.customStatement(
      'UPDATE servers SET subscription_position = ('
      'SELECT COUNT(*) FROM servers s2 '
      'WHERE s2.subscription_id = servers.subscription_id AND s2.id < servers.id'
      ') WHERE subscription_id IS NOT NULL AND subscription_position IS NULL',
    );

    if (!await database.tableExists('favorite_servers')) {
      await m.createTable(database.tableNamed('favorite_servers'));
    }

    if (!await database.tableExists('server_groups')) {
      await m.createTable(database.tableNamed('server_groups'));
    }
  }
}
