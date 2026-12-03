import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/local/app_database.dart';

void main() {
  late AppDatabase database;

  setUp(() async {
    database = AppDatabase(executor: NativeDatabase.memory());
    final fixture = await File('test/fixtures/inventory.sql').readAsString();
    await database.transaction(() async {
      for (final statement in fixture.split(';')) {
        if (statement.trim().isNotEmpty) {
          await database.customStatement(statement);
        }
      }
    });
  });

  tearDown(() => database.close());

  test('filters bedding by type, winter and fuzzy texture', () async {
    final rows = await database.customSelect('''
      SELECT i.name FROM items i
      JOIN item_types t ON t.id = i.type_id
      JOIN categories c ON c.id = t.category_id
      WHERE i.deleted_at IS NULL AND c.name = '床上用品' AND t.name = '被套'
      AND EXISTS (
        SELECT 1 FROM item_attribute_values v
        JOIN attribute_options o ON o.id = v.option_id
        JOIN attribute_definitions a ON a.id = v.attribute_id
        WHERE v.item_id = i.id AND a.name = '适用季节' AND o.value = '冬'
      )
      AND EXISTS (
        SELECT 1 FROM item_attribute_values v
        JOIN attribute_options o ON o.id = v.option_id
        JOIN attribute_definitions a ON a.id = v.attribute_id
        WHERE v.item_id = i.id AND a.name = '触感' AND o.value = '毛茸茸'
      )
    ''').get();
    expect(rows.map((row) => row.read<String>('name')), ['冬季绒面被套']);
    final seasons = await database.customSelect('''
      SELECT o.value FROM item_attribute_values v
      JOIN attribute_options o ON o.id = v.option_id
      JOIN attribute_definitions a ON a.id = v.attribute_id
      WHERE a.name = '适用季节' ORDER BY o.value
    ''').get();
    expect(
      seasons.map((row) => row.read<String>('value')),
      containsAll(['秋', '冬']),
    );
  });

  test(
    'allows untagged records and rejects cross-home warehouse references',
    () async {
      final rows = await database
          .customSelect('SELECT * FROM items WHERE nfc_tag_id IS NULL')
          .get();
      expect(rows, hasLength(2));
      await expectLater(
        database.customStatement("UPDATE items SET home_id = 'other-home'"),
        throwsException,
      );
    },
  );

  test(
    'rejects duplicate values and options belonging to a different attribute',
    () async {
      await expectLater(
        database.customStatement(
          'INSERT INTO item_attribute_values SELECT * FROM item_attribute_values LIMIT 1',
        ),
        throwsException,
      );
      await expectLater(
        database.customStatement(
          "UPDATE item_attribute_values SET option_id = '50000000-0000-4000-8000-000000000004' WHERE attribute_id = '40000000-0000-4000-8000-000000000001'",
        ),
        throwsException,
      );
    },
  );
}
