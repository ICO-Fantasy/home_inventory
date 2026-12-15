import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';

part 'app_database.g.dart';

/// Shared SQLite entry point for mobile and desktop repositories.
@DriftDatabase(include: {'inventory.drift'})
class AppDatabase extends _$AppDatabase {
  AppDatabase({QueryExecutor? executor})
    : super(executor ?? driftDatabase(name: 'home_inventory'));

  @override
  int get schemaVersion => 14;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    onUpgrade: (migrator, from, to) async {
      // Version 1 contained no application tables.
      if (from < 2) {
        await migrator.createAll();
      } else {
        if (from < 3) await migrator.createTable(localSettings);
        if (from < 4) await migrator.createTable(catalogImages);
        if (from < 5) {
          await migrator.createTable(recycleEntries);
          for (final table in ['items', 'warehouses']) {
            await customStatement(
              'INSERT INTO recycle_entries '
              '(home_id, entity_id, is_item, old_uuid, deleted_at, mode) '
              "SELECT home_id, id, ?, nfc_tag_id, deleted_at, 'delete' FROM $table WHERE deleted_at IS NOT NULL",
              [table == 'items' ? 1 : 0],
            );
            await customStatement(
              'UPDATE $table SET nfc_tag_id = NULL WHERE deleted_at IS NOT NULL',
            );
          }
        }
        if (from < 6) {
          await migrator.addColumn(items, items.categoryId);
          await migrator.addColumn(
            attributeDefinitions,
            attributeDefinitions.categoryId,
          );
          await _migrateCategories();
        }
        if (from < 7) {
          await migrator.addColumn(
            attributeDefinitions,
            attributeDefinitions.textColor,
          );
          await migrator.addColumn(
            attributeDefinitions,
            attributeDefinitions.backgroundColor,
          );
        }
        if (from < 8) {
          await migrator.addColumn(
            attributeDefinitions,
            attributeDefinitions.sortEnabled,
          );
          await migrator.addColumn(
            attributeOptions,
            attributeOptions.sortOrder,
          );
          final options = await customSelect(
            'SELECT id, attribute_id FROM attribute_options ORDER BY created_at, id',
          ).get();
          final positions = <String, int>{};
          for (final option in options) {
            final parent = option.read<String>('attribute_id');
            final position = positions[parent] ?? 0;
            await customStatement(
              'UPDATE attribute_options SET sort_order = ? WHERE id = ?',
              [position, option.read<String>('id')],
            );
            positions[parent] = position + 1;
          }
        }
        if (from < 9) await migrator.createTable(inventoryMovements);
        if (from < 10) {
          await migrator.createTable(syncChanges);
          await customStatement(
            'CREATE INDEX IF NOT EXISTS sync_changes_home_time '
            'ON sync_changes (home_id, changed_at, id)',
          );
        }
        if (from < 11 && !await _hasSyncColumn('payload')) {
          await migrator.addColumn(syncChanges, syncChanges.payload);
        }
        if (from < 12 && !await _hasSyncColumn('sequence')) {
          await migrator.addColumn(syncChanges, syncChanges.sequence);
        }
        if (from < 13) await migrator.createTable(syncPeers);
        if (from < 14) {
          if (!await _hasColumn('sync_peers', 'endpoint')) {
            await migrator.addColumn(syncPeers, syncPeers.endpoint);
          }
          if (!await _hasColumn('sync_peers', 'transport')) {
            await migrator.addColumn(syncPeers, syncPeers.transport);
          }
          if (!await _hasColumn('sync_peers', 'enabled')) {
            await migrator.addColumn(syncPeers, syncPeers.enabled);
          }
        }
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Preserve old type-based categories and split shared parent tags per category.
  Future<void> _migrateCategories() async {
    await customStatement(
      'UPDATE items SET category_id = '
      '(SELECT category_id FROM item_types WHERE item_types.id = items.type_id)',
    );
    final definitions = await customSelect(
      'SELECT * FROM attribute_definitions',
    ).get();
    const uuid = Uuid();
    for (final definition in definitions) {
      final oldId = definition.read<String>('id');
      final home = definition.read<String>('home_id');
      final categories = await customSelect(
        'SELECT DISTINCT t.category_id FROM item_types t JOIN type_attributes a '
        'ON a.type_id = t.id AND a.home_id = t.home_id '
        'WHERE a.attribute_id = ? AND a.home_id = ?',
        variables: [Variable(oldId), Variable(home)],
      ).get();
      for (var index = 0; index < categories.length; index++) {
        final category = categories[index].read<String>('category_id');
        if (index == 0) {
          await customStatement(
            'UPDATE attribute_definitions SET category_id = ? WHERE id = ?',
            [category, oldId],
          );
          continue;
        }
        final newId = uuid.v4();
        await customStatement(
          'INSERT INTO attribute_definitions (id, home_id, name, selection_mode, category_id, created_at, updated_at, deleted_at) '
          'SELECT ?, home_id, name, selection_mode, ?, created_at, updated_at, deleted_at FROM attribute_definitions WHERE id = ?',
          [newId, category, oldId],
        );
        final options = await customSelect(
          'SELECT id FROM attribute_options WHERE attribute_id = ?',
          variables: [Variable(oldId)],
        ).get();
        for (final option in options) {
          final oldOption = option.read<String>('id');
          final newOption = uuid.v4();
          await customStatement(
            'INSERT INTO attribute_options (id, home_id, attribute_id, value, created_at, updated_at, deleted_at) '
            'SELECT ?, home_id, ?, value, created_at, updated_at, deleted_at FROM attribute_options WHERE id = ?',
            [newOption, newId, oldOption],
          );
          await customStatement(
            'UPDATE item_attribute_values SET attribute_id = ?, option_id = ? WHERE attribute_id = ? AND option_id = ? '
            'AND item_id IN (SELECT id FROM items WHERE category_id = ? AND home_id = ?)',
            [newId, newOption, oldId, oldOption, category, home],
          );
        }
        await customStatement(
          'UPDATE type_attributes SET attribute_id = ? WHERE attribute_id = ? AND home_id = ? '
          'AND type_id IN (SELECT id FROM item_types WHERE category_id = ? AND home_id = ?)',
          [newId, oldId, home, category, home],
        );
      }
    }
  }

  Future<bool> _hasSyncColumn(String name) async {
    return _hasColumn('sync_changes', name);
  }

  Future<bool> _hasColumn(String table, String name) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((row) => row.read<String>('name') == name);
  }
}
