import 'package:drift/drift.dart';
import 'package:trusttunnel/data/database/migrations/migrations.dart';

class MigrationsV3 implements Migrations {
  static const _sniDivider = '|';

  const MigrationsV3();

  @override
  Future<void> migrate(GeneratedDatabase db, Migrator m) async {
    await db.addColumnsIfMissing(m, 'servers', const ['custom_sni']);

    final rows = await db
        .customSelect(
          'SELECT id, domain FROM servers WHERE domain LIKE ?',
          variables: [Variable.withString('%$_sniDivider%')],
        )
        .get();

    for (final row in rows) {
      final parts = row.read<String>('domain').split(_sniDivider);
      if (parts.length != 2) {
        continue;
      }

      await db.customStatement(
        'UPDATE servers SET custom_sni = ?, domain = ? WHERE id = ?',
        [parts[0], parts[1], row.read<int>('id')],
      );
    }
  }
}
