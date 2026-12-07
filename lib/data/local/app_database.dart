import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Shared SQLite entry point for mobile and desktop repositories.
@DriftDatabase(include: {'inventory.drift'})
class AppDatabase extends _$AppDatabase {
  AppDatabase({QueryExecutor? executor})
    : super(executor ?? driftDatabase(name: 'home_inventory'));

  @override
  int get schemaVersion => 5;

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
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
