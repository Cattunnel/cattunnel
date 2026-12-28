import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

/// 1.5.9.5: the timed rotation between servers of one key (item 9a: the
/// addresses with their SNI pools, the switch, the range of the term) and
/// CatTail (on, ports, key, padding scheme). v19 is the server order and
/// favorites (item 12). Old rows get no rotation and no CatTail.
class MigrationsV20 implements Migrations {
  const MigrationsV20();

  @override
  Future<void> migrate(GeneratedDatabase database, Migrator m) async {
    await database.addColumnsIfMissing(m, 'servers', const [
      'rotation_addresses',
      'rotation_enabled',
      'rotation_min_secs',
      'rotation_max_secs',
      'cattail_enabled',
      'cattail_ports',
      'cattail_key',
      'cattail_pattern',
    ]);
    await database.customStatement("UPDATE servers SET tls_profile = '' WHERE tls_profile = 'safari'");
  }
}
