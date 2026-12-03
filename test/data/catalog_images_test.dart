import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';

void main() {
  test(
    'item and warehouse images retain order and preview after reopening',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'inventory_images_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/inventory.sqlite');
      final first = CatalogPhoto(
        id: 'photo-1',
        bytes: Uint8List.fromList([1, 2, 3]),
      );
      final second = CatalogPhoto(
        id: 'photo-2',
        bytes: Uint8List.fromList([4, 5, 6]),
      );
      final db = AppDatabase(executor: NativeDatabase(file));
      late String itemId, warehouseId;
      try {
        final repository = InventoryRepository(db);
        await repository.initialize();
        await repository.save(
          CatalogEntry(name: '带图片物品', images: [first, second]),
          isItem: true,
        );
        await repository.save(
          CatalogEntry(
            name: '带图片仓库',
            images: [CatalogPhoto(id: 'warehouse-photo', bytes: first.bytes)],
          ),
          isItem: false,
        );
        final data = await repository.load();
        itemId = data.items.single.id!;
        warehouseId = data.warehouses.single.id!;
        expect(data.items.single.preview!.id, first.id);
        expect(
          data.items.single.images,
          isNull,
          reason: 'List loads only the first image',
        );
        await repository.save(
          data.items.single.withImages([second, first]),
          isItem: true,
        );
        // Saving unrelated fields must not accidentally erase images.
        await repository.save(
          CatalogEntry(id: itemId, name: '改名物品'),
          isItem: true,
        );
      } finally {
        await db.close();
      }
      final reopened = AppDatabase(executor: NativeDatabase(file));
      try {
        final repository = InventoryRepository(reopened);
        await repository.initialize();
        final data = await repository.load();
        expect(data.items.single.preview!.id, second.id);
        expect(data.items.single.preview!.bytes, second.bytes);
        expect(
          (await repository.loadImages(
            itemId,
            isItem: true,
          )).map((photo) => photo.id),
          [second.id, first.id],
        );
        expect(
          (await repository.loadImages(
            warehouseId,
            isItem: false,
          )).single.bytes,
          first.bytes,
        );
        await repository.save(data.items.single.withImages([]), isItem: true);
        expect((await repository.load()).items.single.preview, isNull);
        expect(await repository.loadImages(itemId, isItem: true), isEmpty);
      } finally {
        await reopened.close();
      }
    },
  );

  test('invalid image write rolls back both record and images', () async {
    final db = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(db.close);
    final repository = InventoryRepository(db);
    await repository.initialize();
    await repository.save(
      CatalogEntry(
        name: '原记录',
        images: [
          CatalogPhoto(id: 'photo', bytes: Uint8List.fromList([1])),
        ],
      ),
      isItem: true,
    );
    final item = (await repository.load()).items.single;
    await expectLater(
      repository.save(
        CatalogEntry(
          id: item.id,
          name: '不能部分保存',
          images: [CatalogPhoto(id: 'empty', bytes: Uint8List(0))],
        ),
        isItem: true,
      ),
      throwsStateError,
    );
    final after = (await repository.load()).items.single;
    expect(after.name, '原记录');
    expect(after.preview!.id, 'photo');
  });
}
