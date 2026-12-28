import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

class MigrationsV7 implements Migrations {
  const MigrationsV7();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    // Same guard as MigrationsV6: a table created by an earlier step from the
    // current definition already has the column.
    await database.addColumnsIfMissing(m, 'servers', const ['anti_dpi']);
  }
}
