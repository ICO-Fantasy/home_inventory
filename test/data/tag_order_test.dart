import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';

void main() {
  test(
    'version 7 migrates tag order; manual order, enable flag and associations persist',
    () async {
      final directory = await Directory.systemTemp.createTemp('tag_order_');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/inventory.sqlite');
      final original = AppDatabase(executor: NativeDatabase(file));
      final writer = InventoryRepository(original);
      await writer.initialize();
      await writer.saveTaxonomy(TaxonomyKind.category, '衣物');
      final category = (await writer.load()).categories.single.id;
      await writer.saveTaxonomy(
        TaxonomyKind.parentTag,
        '尺码',
        parentId: category,
      );
      final parent = (await writer.load()).attributes.single.id;
      for (final name in ['小', '中', '大']) {
        await writer.saveTaxonomy(
          TaxonomyKind.childTag,
          name,
          parentId: parent,
        );
      }
      final ids = (await writer.load()).attributes.single.options
          .map((o) => o.id)
          .toList();
      for (var i = 0; i < ids.length; i++) {
        await original.customStatement(
          'UPDATE attribute_options SET created_at = ? WHERE id = ?',
          [i, ids[i]],
        );
      }
      await writer.saveTagColors(
        parent,
        textColor: 0xff123456,
        backgroundColor: 0xffabcdef,
      );
      await writer.save(
        CatalogEntry(name: '衣服', categoryId: category, optionIds: {ids.first}),
        isItem: true,
      );
      await original.customStatement(
        'ALTER TABLE attribute_definitions DROP COLUMN sort_enabled',
      );
      await original.customStatement(
        'ALTER TABLE attribute_options DROP COLUMN sort_order',
      );
      await original.customStatement('PRAGMA user_version = 7');
      await original.close();

      final upgraded = AppDatabase(executor: NativeDatabase(file));
      final editor = InventoryRepository(upgraded);
      await editor.initialize();
      var data = await editor.load();
      expect(data.attributes.single.sortEnabled, isFalse);
      expect(data.attributes.single.options.map((o) => o.id), ids);
      await expectLater(
        editor.saveTaxonomy(
          TaxonomyKind.parentTag,
          '不应改名',
          id: parent,
          parentId: category,
          sortEnabled: true,
          optionOrder: [ids.first, ids.first, ids.last],
        ),
        throwsStateError,
      );
      expect((await editor.load()).attributes.single.name, '尺码');
      await expectLater(
        editor.saveTaxonomy(
          TaxonomyKind.parentTag,
          '尺码',
          id: parent,
          parentId: category,
          sortEnabled: true,
        ),
        throwsStateError,
      );
      final reverse = ids.reversed.toList();
      await editor.saveTaxonomy(
        TaxonomyKind.parentTag,
        '尺码',
        id: parent,
        parentId: category,
        sortEnabled: true,
        optionOrder: reverse,
      );
      await editor.saveTaxonomy(TaxonomyKind.childTag, '加大', parentId: parent);
      data = await editor.load();
      expect(data.attributes.single.options.take(3).map((o) => o.id), reverse);
      expect(data.attributes.single.options.last.name, '加大');
      await upgraded.close();

      final reopened = AppDatabase(executor: NativeDatabase(file));
      addTearDown(reopened.close);
      final reader = InventoryRepository(reopened);
      await reader.initialize();
      data = await reader.load();
      expect(data.attributes.single.sortEnabled, isTrue);
      expect(data.attributes.single.options.take(3).map((o) => o.id), reverse);
      expect(data.attributes.single.textColor, 0xff123456);
      expect(data.items.single.optionIds, {ids.first});
      await reader.saveTaxonomy(
        TaxonomyKind.parentTag,
        '尺码',
        id: parent,
        parentId: category,
        sortEnabled: false,
      );
      expect(
        (await reader.load()).attributes.single.options.map((o) => o.id),
        data.attributes.single.options.map((o) => o.id),
      );
    },
  );
}
