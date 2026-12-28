import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// servers.tls_profile - the ClientHello fingerprint, see
/// ServerData.tlsProfile.
class MigrationsV10 implements Migrations {
  const MigrationsV10();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['tls_profile']);
  }
}
