import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';

void main() {
  test(
    'version 6 gains persistent parent colors without changing item associations',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'inventory_v6_colors_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/inventory.sqlite');
      final original = AppDatabase(executor: NativeDatabase(file));
      final writer = InventoryRepository(original);
      await writer.initialize();
      await writer.saveTaxonomy(TaxonomyKind.category, '衣物');
      final category = (await writer.load()).categories.single.id;
      await writer.saveTaxonomy(
        TaxonomyKind.parentTag,
        '颜色',
        parentId: category,
      );
      final parent = (await writer.load()).attributes.single.id;
      await writer.saveTaxonomy(TaxonomyKind.childTag, '红色', parentId: parent);
      final child = (await writer.load()).attributes.single.options.single.id;
      await writer.save(
        CatalogEntry(name: '衣服', categoryId: category, optionIds: {child}),
        isItem: true,
      );
      await original.customStatement(
        'ALTER TABLE attribute_definitions DROP COLUMN text_color',
      );
      await original.customStatement(
        'ALTER TABLE attribute_definitions DROP COLUMN background_color',
      );
      await original.customStatement('PRAGMA user_version = 6');
      await _removeVersion8Columns(original);
      await original.close();

      final upgraded = AppDatabase(executor: NativeDatabase(file));
      final editor = InventoryRepository(upgraded);
      await editor.initialize();
      final migrated = await editor.load();
      expect(migrated.attributes.single.textColor, isNull);
      expect(migrated.attributes.single.backgroundColor, isNull);
      expect(migrated.items.single.optionIds, {child});
      await editor.saveTagColors(
        parent,
        textColor: 0xff123456,
        backgroundColor: 0xffabcdef,
      );
      await editor.saveTaxonomy(
        TaxonomyKind.parentTag,
        '色系',
        id: parent,
        parentId: category,
      );
      await expectLater(
        editor.saveTagColors(
          parent,
          textColor: -1,
          backgroundColor: 0xff000000,
        ),
        throwsStateError,
      );
      await expectLater(
        editor.saveTagColors(
          'missing',
          textColor: 0xff000000,
          backgroundColor: 0xffffffff,
        ),
        throwsStateError,
      );
      await upgraded.close();

      final reopened = AppDatabase(executor: NativeDatabase(file));
      addTearDown(reopened.close);
      final reader = InventoryRepository(reopened);
      await reader.initialize();
      final data = await reader.load();
      expect(data.attributes.single.name, '色系');
      expect(data.attributes.single.textColor, 0xff123456);
      expect(data.attributes.single.backgroundColor, 0xffabcdef);
      expect(data.items.single.categoryId, category);
      expect(data.items.single.optionIds, {child});
    },
  );
  test(
    'version 5 migrates categories and splits shared tags without losing selections',
    () async {
      final directory = await Directory.systemTemp.createTemp('inventory_v5_');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/inventory.sqlite');
      final original = AppDatabase(executor: NativeDatabase(file));
      final writer = InventoryRepository(original);
      await writer.initialize();
      await writer.saveTaxonomy(TaxonomyKind.category, '衣物');
      await writer.saveTaxonomy(TaxonomyKind.category, '床品');
      final categories = (await writer.load()).categories;
      await writer.saveTaxonomy(
        TaxonomyKind.parentTag,
        '颜色',
        parentId: categories.first.id,
      );
      final parent = (await writer.load()).attributes.single;
      await writer.saveTaxonomy(
        TaxonomyKind.childTag,
        '红色',
        parentId: parent.id,
      );
      final option = (await writer.load()).attributes.single.options.single;
      for (var i = 0; i < categories.length; i++) {
        await original.customStatement(
          'INSERT INTO item_types (id, home_id, category_id, name, created_at, updated_at) VALUES (?, ?, ?, ?, 1, 1)',
          ['type-$i', writer.homeId, categories[i].id, '旧类型$i'],
        );
        await original.customStatement(
          'INSERT INTO type_attributes VALUES (?, ?, ?)',
          [writer.homeId, 'type-$i', parent.id],
        );
        await original.customStatement(
          'INSERT INTO items (id, home_id, name, type_id, created_at, updated_at) VALUES (?, ?, ?, ?, 1, 1)',
          ['item-$i', writer.homeId, '旧物品$i', 'type-$i'],
        );
        await original.customStatement(
          'INSERT INTO item_attribute_values VALUES (?, ?, ?, ?)',
          [writer.homeId, 'item-$i', parent.id, option.id],
        );
      }
      await _removeVersion6Columns(original);
      await original.customStatement('PRAGMA user_version = 5');
      await original.close();

      final upgraded = AppDatabase(executor: NativeDatabase(file));
      addTearDown(upgraded.close);
      final reader = InventoryRepository(upgraded);
      await reader.initialize();
      final data = await reader.load();
      expect(data.attributes, hasLength(2));
      for (var i = 0; i < categories.length; i++) {
        final group = data.attributesForCategory(categories[i].id).single;
        final item = data.items.singleWhere((item) => item.id == 'item-$i');
        expect(group.name, '颜色');
        expect(group.options.single.name, '红色');
        expect(item.categoryId, categories[i].id);
        expect(item.optionIds, {group.options.single.id});
      }
      expect(
        await upgraded.customSelect('PRAGMA foreign_key_check').get(),
        isEmpty,
      );
      await reader.deleteTaxonomy(TaxonomyKind.category, categories.first.id);
      final remaining = await reader.load();
      expect(remaining.items, hasLength(2));
      expect(
        remaining.items.singleWhere((i) => i.id == 'item-1').optionIds,
        isNotEmpty,
      );
    },
  );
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
      await _removeVersion6Columns(original);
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
      await _removeVersion6Columns(original);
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
      await _removeVersion6Columns(original);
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
    expect(version.read<int>('user_version'), 14);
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

Future<void> _removeVersion6Columns(AppDatabase database) async {
  await _removeVersion8Columns(database);
  await database.customStatement(
    'ALTER TABLE attribute_definitions DROP COLUMN text_color',
  );
  await database.customStatement(
    'ALTER TABLE attribute_definitions DROP COLUMN background_color',
  );
  await database.customStatement('ALTER TABLE items DROP COLUMN category_id');
  await database.customStatement(
    'ALTER TABLE attribute_definitions DROP COLUMN category_id',
  );
}

Future<void> _removeVersion8Columns(AppDatabase database) async {
  await database.customStatement(
    'ALTER TABLE attribute_definitions DROP COLUMN sort_enabled',
  );
  await database.customStatement(
    'ALTER TABLE attribute_options DROP COLUMN sort_order',
  );
}
