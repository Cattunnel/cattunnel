import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// The NineLives key the subscription sent and the local switch that decides
/// whether the engine gets it (ServerData.xhttpServerKey and
/// ServerData.xhttpEncryptionEnabled).
class MigrationsV17 implements Migrations {
  const MigrationsV17();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const [
      'xhttp_server_key',
      'xhttp_encryption_enabled',
    ]);
  }
}
