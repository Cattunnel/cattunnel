import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// 1.5.10 (127): Upload frame caps (0x5E-0x5F) and CONNECT/XHTTP XMUX policy (0x60-0x71).
/// Old rows get `''` = exact RC defaults and default ceilings.
class MigrationsV22 implements Migrations {
  const MigrationsV22();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const [
      'transport_tuning',
      'transport_limits',
    ]);
  }
}
