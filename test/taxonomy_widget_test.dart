import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/app.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/catalog/presentation/catalog_entry_card.dart';

void main() {
  late AppDatabase database;
  late InventoryRepository repository;
  setUp(() async {
    database = AppDatabase(executor: NativeDatabase.memory());
    repository = InventoryRepository(database);
    await repository.initialize();
  });
  tearDown(() => database.close());

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        160,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> name(WidgetTester tester, String value) async {
    await tester.enterText(find.byType(TextFormField).first, value);
    await tap(tester, find.text('保存'));
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.pumpWidget(HomeInventoryApp(repository: repository));
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(NavigationDestination, '设置'));
    await tap(tester, find.text('修改分类和标签'));
  }

  testWidgets('taxonomy remains scrollable on a small screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await repository.saveTaxonomy(TaxonomyKind.category, '较长的衣物分类名称');
    final category = (await repository.load()).categories.single.id;
    await repository.saveTaxonomy(
      TaxonomyKind.parentTag,
      '较长的颜色父标签',
      parentId: category,
    );
    final parent = (await repository.load()).attributes.single.id;
    await repository.saveTaxonomy(
      TaxonomyKind.childTag,
      '较长的深红色子标签',
      parentId: parent,
    );
    await openSettings(tester);
    await tap(tester, find.text('较长的衣物分类名称'));
    await tap(tester, find.text('较长的颜色父标签'));
    await tester.ensureVisible(find.byTooltip('修改子标签'));
    expect(find.text('较长的深红色子标签'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'settings creates and renames a hierarchy; new item selects category and child; only child is filterable',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openSettings(tester);
      await tap(tester, find.text('新增分类'));
      await name(tester, '衣物');
      await tap(tester, find.text('衣物'));
      await tap(tester, find.text('新增父标签'));
      await name(tester, '颜色');
      await tap(tester, find.text('颜色'));
      await tap(tester, find.text('新增子标签'));
      await name(tester, '红色');
      await tap(tester, find.byTooltip('修改子标签'));
      await name(tester, '深红');
      expect(
        (await repository.load()).attributes.single.options.single.name,
        '深红',
      );
      expect(
        tester.getCenter(find.byTooltip('设置标签颜色')).dy,
        tester.getCenter(find.byTooltip('修改父标签')).dy,
      );
      expect(
        tester.getCenter(find.byTooltip('设置标签颜色')).dy,
        tester.getCenter(find.byTooltip('删除父标签')).dy,
      );
      await tap(tester, find.byTooltip('设置标签颜色'));
      await tester.enterText(find.byType(TextFormField).first, 'invalid');
      await tap(tester, find.text('保存'));
      expect(find.text('请输入有效的六位颜色值'), findsOneWidget);
      await tap(tester, find.text('取消'));
      expect((await repository.load()).attributes.single.textColor, isNull);
      await tap(tester, find.byTooltip('设置标签颜色'));
      await tester.enterText(find.byType(TextFormField).first, '#123456');
      await tester.enterText(find.byType(TextFormField).last, 'ABCDEF');
      await tap(tester, find.text('保存'));
      expect((await repository.load()).attributes.single.textColor, 0xff123456);
      expect(
        (await repository.load()).attributes.single.backgroundColor,
        0xffabcdef,
      );
      await tap(tester, find.byTooltip('Back'));
      await tap(tester, find.widgetWithText(NavigationDestination, '物品'));
      await tap(tester, find.text('新增物品'));
      await tester.enterText(find.byType(TextFormField).first, '红衣');
      final categoryField = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.decoration.labelText == '物品分类',
      );
      await tap(tester, categoryField);
      await tap(tester, find.text('衣物').last);
      final draftChip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, '深红'),
      );
      expect(draftChip.labelStyle!.color, const Color(0xff123456));
      expect(draftChip.backgroundColor, const Color(0xffabcdef));
      await tap(tester, find.widgetWithText(FilterChip, '深红'));
      await tap(tester, find.text('保存'));
      final cardTag = tester
          .widget<CatalogCardTags>(find.byType(CatalogCardTags))
          .tags
          .singleWhere((tag) => tag.label == '深红');
      expect(cardTag.textColor, 0xff123456);
      expect(cardTag.backgroundColor, 0xffabcdef);
      final data = await repository.load();
      expect(data.items.single.categoryId, data.categories.single.id);
      expect(data.items.single.optionIds, {
        data.attributes.single.options.single.id,
      });
      await tap(tester, find.text('筛选物品'));
      expect(find.widgetWithText(FilterChip, '颜色'), findsNothing);
      expect(find.text('筛选类型'), findsNothing);
      final filterChip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, '深红'),
      );
      expect(filterChip.labelStyle!.color, const Color(0xff123456));
      expect(filterChip.selectedColor, const Color(0xffabcdef));
      await tap(tester, find.widgetWithText(FilterChip, '深红'));
      await tap(tester, find.text('筛选物品'));
      expect(find.text('共 1 个物品'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category cascade requires both confirmations and cancellation keeps associations',
    (tester) async {
      await repository.saveTaxonomy(TaxonomyKind.category, '衣物');
      final category = (await repository.load()).categories.single.id;
      await repository.saveTaxonomy(
        TaxonomyKind.parentTag,
        '颜色',
        parentId: category,
      );
      final parent = (await repository.load()).attributes.single.id;
      await repository.saveTaxonomy(
        TaxonomyKind.childTag,
        '红色',
        parentId: parent,
      );
      final child =
          (await repository.load()).attributes.single.options.single.id;
      await repository.save(
        CatalogEntry(name: '红衣', categoryId: category, optionIds: {child}),
        isItem: true,
      );
      await openSettings(tester);
      await tap(tester, find.text('衣物'));
      await tap(tester, find.byTooltip('删除分类'));
      await tap(tester, find.text('取消'));
      expect((await repository.load()).categories, hasLength(1));
      await tap(tester, find.byTooltip('删除分类'));
      await tap(tester, find.text('继续'));
      expect(find.text('再次确认删除'), findsOneWidget);
      expect((await repository.load()).items.single.optionIds, {child});
      await tap(tester, find.text('取消'));
      expect((await repository.load()).categories, hasLength(1));
      await tap(tester, find.byTooltip('删除分类'));
      await tap(tester, find.text('继续'));
      await tap(tester, find.text('确认删除'));
      final data = await repository.load();
      expect(data.categories, isEmpty);
      expect(data.attributes, isEmpty);
      expect(data.items.single.name, '红衣');
      expect(data.items.single.categoryId, isNull);
      expect(data.items.single.optionIds, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
