import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// servers.client_random_auth_key - the TLS auth key, see
/// ServerData.tlsAuthKey.
class MigrationsV13 implements Migrations {
  const MigrationsV13();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['client_random_auth_key']);
  }
}
