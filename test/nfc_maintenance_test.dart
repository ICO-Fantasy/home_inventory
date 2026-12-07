import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/nfc/data/nfc_service.dart';
import 'package:home_inventory/features/nfc/presentation/nfc_maintenance_dialog.dart';

const uuid = '01234567-89ab-4cde-8fab-0123456789ab';

class MaintenanceNfc implements NfcService {
  final cleared = <String>[];
  Future<String?>? clearResult;
  @override
  Future<String?> scan({
    String? writeUuid,
    String? clearUuid,
    bool formatIfNeeded = false,
    Future<bool> Function(NfcStoredContent?)? authorizeWrite,
  }) async {
    if (clearUuid != null) {
      cleared.add(clearUuid);
      return await (clearResult ?? Future.value(clearUuid));
    }
    return uuid;
  }

  @override
  Future<void> listen({
    required Future<void> Function(String?) onTag,
    required Future<void> Function(Object) onError,
  }) async {}
  @override
  Future<void> cancel() async {}
}

void main() {
  late AppDatabase database;
  late InventoryRepository repository;
  late MaintenanceNfc service;
  setUp(() async {
    database = AppDatabase(executor: NativeDatabase.memory());
    repository = InventoryRepository(database);
    await repository.initialize();
    await repository.save(
      const CatalogEntry(name: '测试物品', tag: uuid),
      isItem: true,
    );
    service = MaintenanceNfc();
  });
  tearDown(() => database.close());

  Future<void> open(WidgetTester tester, {bool erase = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => NfcMaintenanceDialog(
                  service: service,
                  inspect: repository.findNfcTag,
                  onDelete: (uuid, mode, id) =>
                      repository.delete(id, isItem: true, mode: mode.name),
                ),
              ),
              child: const Text('open'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    if (erase) {
      await tester.tap(find.byType(DropdownButtonFormField<TagDeleteMode>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除：把标签写为空').last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('开始扫描'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('reset confirms deletion without writing the physical tag', (
    tester,
  ) async {
    await open(tester);
    expect(await repository.findNfcTag(uuid), isNotNull);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(service.cleared, isEmpty);
    expect(await repository.findNfcTag(uuid), isNull);
    expect((await repository.loadRecycleBin()).single.mode, 'reset');
  });

  testWidgets(
    'erase waits for physical clear verification before soft deletion',
    (tester) async {
      final verified = Completer<String?>();
      service.clearResult = verified.future;
      await open(tester, erase: true);
      await tester.tap(find.text('确认'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(service.cleared, [uuid]);
      expect(await repository.findNfcTag(uuid), isNotNull);
      verified.complete(uuid);
      await tester.pumpAndSettle();
      expect(await repository.findNfcTag(uuid), isNull);
      expect((await repository.loadRecycleBin()).single.mode, 'erase');
    },
  );

  testWidgets('failed physical clearing preserves the active record', (
    tester,
  ) async {
    final result = Completer<String?>();
    service.clearResult = result.future;
    await open(tester, erase: true);
    await tester.tap(find.text('确认'));
    await tester.pump();
    result.completeError(StateError('标签只读'));
    await tester.pumpAndSettle();
    expect(find.text('标签只读'), findsOneWidget);
    expect(await repository.findNfcTag(uuid), isNotNull);
    expect(await repository.loadRecycleBin(), isEmpty);
  });
}
