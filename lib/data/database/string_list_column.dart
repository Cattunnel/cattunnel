import 'dart:convert';

import 'package:drift/drift.dart';

/// A list of non-empty strings stored as a JSON array in one text column.
/// An empty string represents an empty list.
class StringListColumn extends TypeConverter<List<String>, String> {
  const StringListColumn();

  @override
  List<String> fromSql(String fromDb) {
    if (fromDb.isEmpty) return const [];
    try {
      final value = jsonDecode(fromDb);
      if (value is List) {
        return value.whereType<String>().where((item) => item.isNotEmpty).toList();
      }
    } on FormatException {
      // Corrupted value: treat as empty rather than failing the row read.
    }
    return const [];
  }

  @override
  String toSql(List<String> value) {
    final items = value.where((item) => item.isNotEmpty).toList();
    return items.isEmpty ? '' : jsonEncode(items);
  }
}
