import 'package:flutter_test/flutter_test.dart';
import 'package:trusttunnel/feature/server/server_details/domain/key_field_source.dart';

void main() {
  group('KeyFieldSource.resolve', () {
    test('absent key tag resolves to defaultValue', () {
      expect(
        KeyFieldMeta.resolve(hasKeyTag: false),
        KeyFieldSource.defaultValue,
      );
      expect(
        KeyFieldMeta.resolve(hasKeyTag: false, fromSubscription: true),
        KeyFieldSource.defaultValue,
      );
    });

    test('present key tag resolves to key or subscription', () {
      expect(
        KeyFieldMeta.resolve(hasKeyTag: true),
        KeyFieldSource.key,
      );
      expect(
        KeyFieldMeta.resolve(hasKeyTag: true, fromSubscription: true),
        KeyFieldSource.subscription,
      );
    });

    test('explicit user override resolves to user regardless of key tag', () {
      expect(
        KeyFieldMeta.resolve(hasKeyTag: false, userOverride: true),
        KeyFieldSource.user,
      );
      expect(
        KeyFieldMeta.resolve(hasKeyTag: true, fromSubscription: true, userOverride: true),
        KeyFieldSource.user,
      );
    });
  });

  group('KeyFieldMeta', () {
    test('preserves label, source, detail, allowedValues, ownerNote and readOnly', () {
      const meta = KeyFieldMeta(
        label: 'Префикс пути',
        source: KeyFieldSource.key,
        detail: 'Путь запросов NineLives',
        allowedValues: 'Начинается с /',
        ownerNote: 'Задаётся в ключе или пользователем',
      );
      expect(meta.label, 'Префикс пути');
      expect(meta.source, KeyFieldSource.key);
      expect(meta.detail, 'Путь запросов NineLives');
      expect(meta.allowedValues, 'Начинается с /');
      expect(meta.ownerNote, 'Задаётся в ключе или пользователем');
      expect(meta.readOnly, isFalse);
    });
  });
}
