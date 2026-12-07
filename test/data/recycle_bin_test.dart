import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart' hide RecycleEntry;
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';

const tag = '01234567-89ab-4cde-8fab-0123456789ab';

void main() {
  late AppDatabase database;
  late InventoryRepository repository;
  late DateTime now;
  setUp(() async {
    now = DateTime.utc(2026, 12, 7, 10);
    database = AppDatabase(executor: NativeDatabase.memory());
    repository = InventoryRepository(database, clock: () => now);
    await repository.initialize();
  });
  tearDown(() => database.close());

  Future<String> addItem({String uuid = tag}) async {
    await repository.save(
      CatalogEntry(
        name: '旧物品',
        tag: uuid,
        images: [
          CatalogPhoto(id: 'image', bytes: Uint8List.fromList([1, 2, 3])),
        ],
      ),
      isItem: true,
    );
    return (await repository.load()).items.single.id!;
  }

  test(
    'reset releases UUID while retaining data and images for restoration',
    () async {
      final id = await addItem();
      await repository.delete(id, isItem: true, mode: 'reset');
      expect((await repository.load()).items, isEmpty);
      expect(await repository.findNfcTag(tag), isNull);
      final deleted = (await repository.loadRecycleBin()).single;
      expect(deleted.oldUuid, tag);
      expect(deleted.entry.tag, isEmpty);
      expect(deleted.expiresAt, now.add(const Duration(hours: 24)));
      expect(await repository.restore(deleted), isTrue);
      expect((await repository.findNfcTag(tag))!.entry.id, id);
      expect(await repository.loadImages(id, isItem: true), hasLength(1));
      expect(await repository.loadRecycleBin(), isEmpty);
    },
  );

  test(
    'new binding to a reset UUID permanently removes only its old data',
    () async {
      final id = await addItem();
      await repository.delete(id, isItem: true, mode: 'reset');
      final deleted = (await repository.loadRecycleBin()).single;
      await repository.save(
        const CatalogEntry(name: '新物品', tag: tag),
        isItem: true,
      );
      expect((await repository.findNfcTag(tag))!.entry.name, '新物品');
      expect(await repository.loadRecycleBin(), isEmpty);
      expect(await repository.loadImages(id, isItem: true), isEmpty);
      expect(
        await database
            .customSelect("SELECT id FROM items WHERE id = '$id'")
            .get(),
        isEmpty,
      );
      await expectLater(repository.restore(deleted), throwsStateError);
    },
  );

  test('failed replacement keeps the reset record and its images', () async {
    final id = await addItem();
    await repository.delete(id, isItem: true, mode: 'reset');
    await expectLater(
      repository.save(
        const CatalogEntry(name: '无效', tag: tag, warehouseId: 'missing'),
        isItem: true,
      ),
      throwsStateError,
    );
    expect(await repository.loadRecycleBin(), hasLength(1));
    expect(await repository.loadImages(id, isItem: true), hasLength(1));
  });

  test('expiry retains entries before 24h and purges at exactly 24h', () async {
    final id = await addItem();
    await repository.delete(id, isItem: true);
    final expires = (await repository.loadRecycleBin()).single.expiresAt;
    now = now
        .add(const Duration(hours: 24))
        .subtract(const Duration(milliseconds: 1));
    await repository.purgeExpired();
    expect(await repository.loadRecycleBin(), hasLength(1));
    now = expires;
    await repository.purgeExpired();
    expect(await repository.loadRecycleBin(), isEmpty);
    expect(await repository.loadImages(id, isItem: true), isEmpty);
  });

  test('restart catches up expired deletions', () async {
    final id = await addItem();
    await repository.delete(id, isItem: true);
    now = now.add(const Duration(hours: 25));
    final reopened = InventoryRepository(database, clock: () => now);
    await reopened.initialize();
    expect(await reopened.loadRecycleBin(), isEmpty);
    expect(await database.customSelect('SELECT id FROM items').get(), isEmpty);
  });

  test(
    'occupied UUID restores a normal deletion without NFC binding',
    () async {
      final id = await addItem();
      await repository.delete(id, isItem: true);
      final deleted = (await repository.loadRecycleBin()).single;
      await repository.save(
        const CatalogEntry(name: '新物品', tag: tag),
        isItem: true,
      );
      expect(await repository.loadRecycleBin(), hasLength(1));
      expect(await repository.restore(deleted), isFalse);
      final data = await repository.load();
      expect(data.items.singleWhere((e) => e.id == id).tag, isEmpty);
      expect((await repository.findNfcTag(tag))!.entry.name, '新物品');
    },
  );

  test(
    'erased tag restores data without claiming its former physical UUID',
    () async {
      final id = await addItem();
      await repository.delete(id, isItem: true, mode: 'erase');
      expect(
        await repository.restore((await repository.loadRecycleBin()).single),
        isFalse,
      );
      expect((await repository.load()).items.single.tag, isEmpty);
    },
  );

  test(
    'occupied warehouse rejection changes neither data nor recycle bin',
    () async {
      await repository.save(
        const CatalogEntry(name: '仓库', tag: tag),
        isItem: false,
      );
      final warehouse = (await repository.load()).warehouses.single;
      await repository.save(
        CatalogEntry(name: '在库物品', warehouseId: warehouse.id),
        isItem: true,
      );
      await expectLater(
        repository.delete(warehouse.id!, isItem: false, mode: 'reset'),
        throwsStateError,
      );
      expect(await repository.loadRecycleBin(), isEmpty);
      expect((await repository.findNfcTag(tag))!.entry.id, warehouse.id);
    },
  );
}
