import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

class MigrationsV6 implements Migrations {
  const MigrationsV6();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    // Coming from v4 or older, MigrationsV5 has just created `subscriptions`
    // from the *current* table definition - which already has this column -
    // so adding it again would fail with "duplicate column name".
    await database.addColumnsIfMissing(m, 'subscriptions', const ['age_private_key']);
  }
}
