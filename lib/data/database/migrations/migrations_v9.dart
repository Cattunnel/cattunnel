import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// servers.anti_dpi_mode - which anti-DPI technique (DPI2), see
/// ServerData.antiDpiMode.
class MigrationsV9 implements Migrations {
  const MigrationsV9();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['anti_dpi_mode']);
  }
}
