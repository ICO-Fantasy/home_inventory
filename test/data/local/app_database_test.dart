import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/local/app_database.dart';

void main() {
  test(
    'version 4 migration releases deleted UUIDs and preserves recycle data',
    () async {
      final directory = await Directory.systemTemp.createTemp('inventory_v4_');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/inventory.sqlite');
      final original = AppDatabase(executor: NativeDatabase(file));
      await original.customStatement(
        "INSERT INTO items (id, home_id, name, nfc_tag_id, created_at, updated_at, deleted_at) VALUES ('old', 'home', 'deleted item', 'tag', 1, 2, 2)",
      );
      await original.customStatement('DROP TABLE recycle_entries');
      await original.customStatement('PRAGMA user_version = 4');
      await original.close();
      final upgraded = AppDatabase(executor: NativeDatabase(file));
      addTearDown(upgraded.close);
      final row = await upgraded
          .customSelect('SELECT * FROM items')
          .getSingle();
      expect(row.readNullable<String>('nfc_tag_id'), isNull);
      expect(row.read<int>('deleted_at'), 2);
      final recycled = await upgraded
          .customSelect('SELECT * FROM recycle_entries')
          .getSingle();
      expect(recycled.read<String>('old_uuid'), 'tag');
      expect(recycled.read<String>('entity_id'), 'old');
      await upgraded.customStatement(
        "INSERT INTO items (id, home_id, name, nfc_tag_id, created_at, updated_at) VALUES ('new', 'home', 'replacement', 'tag', 3, 3)",
      );
    },
  );

  test('upgrades version 3 with settings and inventory intact', () async {
    final directory = await Directory.systemTemp.createTemp('inventory_v3_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/inventory.sqlite');
    final original = AppDatabase(executor: NativeDatabase(file));
    try {
      await original.customStatement(
        "INSERT INTO local_settings VALUES ('home_name', '保留的家庭')",
      );
      await original.customStatement(
        "INSERT INTO warehouses (id, home_id, name, created_at, updated_at) VALUES ('warehouse', 'home', '旧仓库', 0, 0)",
      );
      await original.customStatement('DROP TABLE catalog_images');
      await original.customStatement('PRAGMA user_version = 3');
    } finally {
      await original.close();
    }
    final upgraded = AppDatabase(executor: NativeDatabase(file));
    try {
      expect(
        (await upgraded.customSelect('SELECT name FROM warehouses').getSingle())
            .read<String>('name'),
        '旧仓库',
      );
      expect(
        (await upgraded
                .customSelect('SELECT value FROM local_settings')
                .getSingle())
            .read<String>('value'),
        '保留的家庭',
      );
      expect(
        await upgraded.customSelect('SELECT * FROM catalog_images').get(),
        isEmpty,
      );
    } finally {
      await upgraded.close();
    }
  });

  test('upgrades version 2 and preserves inventory rows', () async {
    final directory = await Directory.systemTemp.createTemp('inventory_v2_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/inventory.sqlite');
    final original = AppDatabase(executor: NativeDatabase(file));
    try {
      await original.customStatement(
        "INSERT INTO warehouses (id, home_id, name, created_at, updated_at) VALUES ('warehouse', 'home', '保留的仓库', 0, 0)",
      );
      await original.customStatement('DROP TABLE catalog_images');
      await original.customStatement('DROP TABLE local_settings');
      await original.customStatement('PRAGMA user_version = 2');
    } finally {
      await original.close();
    }
    final upgraded = AppDatabase(executor: NativeDatabase(file));
    try {
      final row = await upgraded
          .customSelect('SELECT name FROM warehouses')
          .getSingle();
      expect(row.read<String>('name'), '保留的仓库');
      await upgraded.customStatement(
        "INSERT INTO local_settings VALUES ('probe', 'works')",
      );
    } finally {
      await upgraded.close();
    }
  });

  test(
    'upgrades the empty version 1 database without losing existing data',
    () async {
      final database = AppDatabase(
        executor: NativeDatabase.memory(
          setup: (raw) {
            raw.execute('PRAGMA user_version = 1');
            raw.execute('CREATE TABLE migration_probe (value TEXT)');
            raw.execute("INSERT INTO migration_probe VALUES ('preserved')");
          },
        ),
      );
      addTearDown(database.close);
      final tables = await database
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      expect(
        tables.map((row) => row.read<String>('name')),
        containsAll([
          'warehouses',
          'items',
          'categories',
          'item_types',
          'attribute_definitions',
          'attribute_options',
          'type_attributes',
          'item_attribute_values',
        ]),
      );
      final probe = await database
          .customSelect('SELECT value FROM migration_probe')
          .getSingle();
      expect(probe.read<String>('value'), 'preserved');
    },
  );

  test('initializes schema version and enables foreign keys', () async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);

    final version = await database
        .customSelect('PRAGMA user_version')
        .getSingle();
    final foreignKeys = await database
        .customSelect('PRAGMA foreign_keys')
        .getSingle();
    expect(version.read<int>('user_version'), 5);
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
