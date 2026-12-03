import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Shared SQLite entry point for mobile and desktop repositories.
@DriftDatabase(include: {'inventory.drift'})
class AppDatabase extends _$AppDatabase {
  AppDatabase({QueryExecutor? executor})
    : super(executor ?? driftDatabase(name: 'home_inventory'));

  @override
  int get schemaVersion => 4;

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
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
