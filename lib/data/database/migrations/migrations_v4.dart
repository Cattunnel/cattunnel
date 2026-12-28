import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

class MigrationsV4 implements Migrations {
  const MigrationsV4();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await m.createTable(database.tableNamed('app_settings'));
  }
}
