import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// 1.5.10: a selected server that left its subscription is marked and goes when
/// another server is selected. Old rows get false.
class MigrationsV23 implements Migrations {
  const MigrationsV23();

  @override
  Future<void> migrate(GeneratedDatabase db, Migrator m) =>
      db.addColumnsIfMissing(m, 'servers', const ['missing_from_subscription']);
}
