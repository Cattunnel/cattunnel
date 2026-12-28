import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

class MigrationsV2 implements Migrations {
  const MigrationsV2();

  @override
  Future<void> migrate(GeneratedDatabase db, Migrator m) async {
    await m.createTable(db.tableNamed('certificate_table'));
    await db.addColumnsIfMissing(m, 'servers', const ['tls_prefix', 'ipv6_enabled']);
  }
}
