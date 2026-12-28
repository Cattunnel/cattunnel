import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// 1.5.10: NineLives/XHTTP uplink PAD frame parameters (tags 0x5A..0x5D).
/// Old rows get PAD disabled (`xhttp_pad_frames = 0`) with default bounds.
class MigrationsV21 implements Migrations {
  const MigrationsV21();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const [
      'xhttp_pad_frames',
      'xhttp_pad_min_bytes',
      'xhttp_pad_max_bytes',
      'xhttp_pad_budget',
    ]);
  }
}
