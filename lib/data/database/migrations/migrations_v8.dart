import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// servers.ru_exit - a key with a Russian exit, for people abroad (only
/// Russian apps go through it).
class MigrationsV8 implements Migrations {
  const MigrationsV8();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['ru_exit']);
  }
}
