import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// Ready SNI names of a server without its main one (subscription tag 0x52,
/// ServerData.sniPool), stored as a JSON array.
class MigrationsV18 implements Migrations {
  const MigrationsV18();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['sni_pool']);
  }
}
