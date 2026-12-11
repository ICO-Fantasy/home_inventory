import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';

void main() {
  late AppDatabase database;
  late InventoryRepository repository;
  setUp(() async {
    database = AppDatabase(executor: NativeDatabase.memory());
    repository = InventoryRepository(database);
    await repository.initialize();
  });
  tearDown(() => database.close());

  Future<({String category, String parent, String child})> taxonomy(
    String categoryName,
  ) async {
    await repository.saveTaxonomy(TaxonomyKind.category, categoryName);
    final category = (await repository.load()).categories
        .singleWhere((c) => c.name == categoryName)
        .id;
    await repository.saveTaxonomy(
      TaxonomyKind.parentTag,
      '颜色',
      parentId: category,
    );
    final parent = (await repository.load())
        .attributesForCategory(category)
        .single
        .id;
    await repository.saveTaxonomy(
      TaxonomyKind.childTag,
      '红色',
      parentId: parent,
    );
    final child = (await repository.load())
        .attributesForCategory(category)
        .single
        .options
        .single
        .id;
    return (category: category, parent: parent, child: child);
  }

  test(
    'direct category selection, scoped labels and child-only filter values',
    () async {
      final clothes = await taxonomy('衣物');
      final bedding = await taxonomy('床品');
      await repository.save(
        CatalogEntry(
          name: '红衣',
          categoryId: clothes.category,
          optionIds: {clothes.child},
        ),
        isItem: true,
      );
      await repository.save(
        CatalogEntry(name: '未设置标签的衣物', categoryId: clothes.category),
        isItem: true,
      );
      await repository.save(
        CatalogEntry(
          name: '红床单',
          categoryId: bedding.category,
          optionIds: {bedding.child},
        ),
        isItem: true,
      );
      expect(
        await repository.filterItems(ItemFilter(categoryId: clothes.category)),
        hasLength(2),
      );
      final matches = await repository.filterItems(
        ItemFilter(
          options: {
            clothes.parent: {clothes.child},
          },
        ),
      );
      final item = (await repository.load()).items.singleWhere(
        (i) => i.name == '红衣',
      );
      expect(matches, [item.id]);
      expect(item.typeId, isNull);
      expect(item.categoryId, clothes.category);
      expect(
        await repository.filterItems(
          ItemFilter(
            options: {
              clothes.parent: {clothes.parent},
            },
          ),
        ),
        isEmpty,
      );
      await expectLater(
        repository.save(
          CatalogEntry(
            name: '非法标签',
            categoryId: clothes.category,
            optionIds: {bedding.child},
          ),
          isItem: true,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.save(
          const CatalogEntry(name: '非法分类', categoryId: 'missing'),
          isItem: true,
        ),
        throwsStateError,
      );
      expect((await repository.load()).items, hasLength(3));
    },
  );

  test(
    'rename retains associations; duplicate and empty names are rejected',
    () async {
      final tree = await taxonomy('衣物');
      await repository.save(
        CatalogEntry(
          name: '衣服',
          categoryId: tree.category,
          optionIds: {tree.child},
        ),
        isItem: true,
      );
      await repository.saveTaxonomy(
        TaxonomyKind.category,
        ' 衣服分类 ',
        id: tree.category,
      );
      await repository.saveTaxonomy(
        TaxonomyKind.parentTag,
        '色系',
        id: tree.parent,
        parentId: tree.category,
      );
      await repository.saveTaxonomy(
        TaxonomyKind.childTag,
        '深红',
        id: tree.child,
        parentId: tree.parent,
      );
      final data = await repository.load();
      expect(data.categories.single.name, '衣服分类');
      expect(data.attributes.single.name, '色系');
      expect(data.attributes.single.options.single.name, '深红');
      expect(data.items.single.optionIds, {tree.child});
      expect(data.items.single.categoryId, tree.category);
      await expectLater(
        repository.saveTaxonomy(TaxonomyKind.category, '衣服分类'),
        throwsStateError,
      );
      await expectLater(
        repository.saveTaxonomy(
          TaxonomyKind.parentTag,
          '色系',
          parentId: tree.category,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.saveTaxonomy(
          TaxonomyKind.childTag,
          '深红',
          parentId: tree.parent,
        ),
        throwsStateError,
      );
      await expectLater(
        repository.saveTaxonomy(TaxonomyKind.category, ' '),
        throwsStateError,
      );
      await expectLater(
        repository.saveTaxonomy(
          TaxonomyKind.parentTag,
          '标签',
          parentId: 'missing',
        ),
        throwsStateError,
      );
      await expectLater(
        repository.saveTaxonomy(
          TaxonomyKind.childTag,
          '标签',
          id: tree.child,
          parentId: 'missing',
        ),
        throwsStateError,
      );
    },
  );

  test(
    'child deletion clears live and recycled associations and keeps item data',
    () async {
      final tree = await taxonomy('衣物');
      await repository.saveTaxonomy(
        TaxonomyKind.childTag,
        '蓝色',
        parentId: tree.parent,
      );
      final blue = (await repository.load()).attributes.single.options
          .singleWhere((o) => o.name == '蓝色')
          .id;
      await repository.save(
        CatalogEntry(
          name: '衣服',
          tag: 'tag',
          categoryId: tree.category,
          optionIds: {tree.child, blue},
          images: [
            CatalogPhoto(id: 'photo', bytes: Uint8List.fromList([1, 2, 3])),
          ],
        ),
        isItem: true,
      );
      await repository.save(
        CatalogEntry(
          name: '已删除衣服',
          categoryId: tree.category,
          optionIds: {tree.child},
        ),
        isItem: true,
      );
      final original = (await repository.load()).items.first;
      await repository.delete(
        (await repository.load()).items.last.id!,
        isItem: true,
      );
      expect(
        (await repository.taxonomyImpact(
          TaxonomyKind.childTag,
          tree.child,
        )).items,
        2,
      );
      await repository.deleteTaxonomy(TaxonomyKind.childTag, tree.child);
      var data = await repository.load();
      expect(data.items.single.id, original.id);
      expect(data.items.single.tag, 'tag');
      expect(data.items.single.categoryId, tree.category);
      expect(data.items.single.optionIds, {blue});
      expect(
        await repository.loadImages(original.id!, isItem: true),
        hasLength(1),
      );
      await repository.restore((await repository.loadRecycleBin()).single);
      data = await repository.load();
      expect(data.items.last.optionIds, isEmpty);
      await repository.saveTaxonomy(
        TaxonomyKind.childTag,
        '红色',
        parentId: tree.parent,
      );
      expect((await repository.load()).attributes.single.options, hasLength(2));
    },
  );

  test(
    'parent and category cascade only their subtree and preserve every item',
    () async {
      final clothes = await taxonomy('衣物');
      final bedding = await taxonomy('床品');
      await repository.save(
        CatalogEntry(
          name: '衣服',
          categoryId: clothes.category,
          optionIds: {clothes.child},
        ),
        isItem: true,
      );
      await repository.save(
        CatalogEntry(
          name: '床单',
          categoryId: bedding.category,
          optionIds: {bedding.child},
        ),
        isItem: true,
      );
      final impact = await repository.taxonomyImpact(
        TaxonomyKind.category,
        clothes.category,
      );
      expect((impact.parents, impact.children, impact.items), (1, 1, 1));
      await repository.deleteTaxonomy(TaxonomyKind.parentTag, clothes.parent);
      var data = await repository.load();
      expect(data.items.first.categoryId, clothes.category);
      expect(data.items.first.optionIds, isEmpty);
      expect(data.items.last.optionIds, {bedding.child});
      await repository.saveTaxonomy(
        TaxonomyKind.parentTag,
        '颜色',
        parentId: clothes.category,
      );
      final parent = (await repository.load())
          .attributesForCategory(clothes.category)
          .single
          .id;
      await repository.saveTaxonomy(
        TaxonomyKind.childTag,
        '蓝色',
        parentId: parent,
      );
      await repository.deleteTaxonomy(TaxonomyKind.category, clothes.category);
      data = await repository.load();
      expect(data.categories.single.id, bedding.category);
      expect(data.attributes.single.id, bedding.parent);
      expect(data.items, hasLength(2));
      expect(data.items.first.categoryId, isNull);
      expect(data.items.last.optionIds, {bedding.child});
      expect(
        await database.customSelect('PRAGMA foreign_key_check').get(),
        isEmpty,
      );
      await expectLater(
        repository.deleteTaxonomy(TaxonomyKind.category, clothes.category),
        throwsStateError,
      );
    },
  );
}
