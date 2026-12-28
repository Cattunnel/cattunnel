import 'package:drift/drift.dart';

abstract class Migrations {
  Future<void> migrate(GeneratedDatabase db, Migrator m);
}

/// Schema-agnostic table and column lookup helpers so individual migration
/// files depend only on Drift's [GeneratedDatabase], avoiding import cycles
/// with `AppDatabase`.
extension MigrationDatabaseHelpers on GeneratedDatabase {
  TableInfo<Table, Object?> tableNamed(String name) => allTables.firstWhere((table) => table.actualTableName == name);

  Future<Set<String>> columnNamesOf(String tableName) async {
    final rows = await customSelect('PRAGMA table_info($tableName)').get();

    return rows.map((row) => row.read<String>('name')).toSet();
  }

  Future<bool> tableExists(String tableName) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(tableName)],
    ).get();

    return rows.isNotEmpty;
  }

  Future<void> addColumnsIfMissing(
    Migrator m,
    String tableName,
    List<String> columnNames,
  ) async {
    final table = tableNamed(tableName);
    final existing = await columnNamesOf(tableName);
    for (final columnName in columnNames) {
      if (existing.contains(columnName)) continue;
      final column = table.$columns.firstWhere((c) => c.$name == columnName);
      await m.addColumn(table, column);
    }
  }
}
