import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// servers.anti_dpi_desync - the custom anti-DPI split, see
/// ServerData.antiDpiDesync; servers.h2_padding_frames, see
/// ServerData.h2PaddingFrames.
class MigrationsV11 implements Migrations {
  const MigrationsV11();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const ['anti_dpi_desync', 'h2_padding_frames']);
  }
}
