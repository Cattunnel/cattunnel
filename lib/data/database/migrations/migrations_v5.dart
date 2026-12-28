import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

class MigrationsV5 implements Migrations {
  const MigrationsV5();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await m.createTable(database.tableNamed('subscriptions'));
    await database.addColumnsIfMissing(m, 'servers', const ['subscription_id']);
  }
}
