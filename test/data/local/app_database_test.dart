import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/local/app_database.dart';

void main() {
  test('initializes schema version and enables foreign keys', () async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);

    final version = await database
        .customSelect('PRAGMA user_version')
        .getSingle();
    final foreignKeys = await database
        .customSelect('PRAGMA foreign_keys')
        .getSingle();
    expect(version.read<int>('user_version'), 1);
    expect(foreignKeys.read<int>('foreign_keys'), 1);
  });

  test(
    'persists across connections and rolls back failed transactions',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'inventory_sqlite_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/test.sqlite');
      final database = AppDatabase(executor: NativeDatabase(file));
      try {
        // Test-only table keeps verification independent of pending domain rules.
        await database.customStatement(
          'CREATE TABLE probe (value TEXT NOT NULL)',
        );
        await database.customStatement(
          "INSERT INTO probe VALUES ('committed')",
        );
        await expectLater(
          database.transaction(() async {
            await database.customStatement(
              "INSERT INTO probe VALUES ('rolled back')",
            );
            throw StateError('simulated interrupted operation');
          }),
          throwsStateError,
        );
      } finally {
        await database.close();
      }

      final reopened = AppDatabase(executor: NativeDatabase(file));
      try {
        final rows = await reopened
            .customSelect('SELECT value FROM probe')
            .get();
        expect(rows.map((row) => row.read<String>('value')), ['committed']);
      } finally {
        await reopened.close();
      }
    },
  );
}
