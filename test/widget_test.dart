import 'package:drift/native.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/demo_inventory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/app.dart';

Future<void> selectMenu(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(NavigationDestination, label));
  await tester.pumpAndSettle();
}

Future<void> saveEntry(
  WidgetTester tester,
  String name, {
  String tag = '',
}) async {
  await tester.enterText(find.byType(TextFormField).first, name);
  await tester.enterText(find.byType(TextFormField).last, tag);
  await tester.tap(find.text('保存'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('数据库样例可按季节和触感组合筛选并清除条件', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);
    final repository = InventoryRepository(database);
    await repository.initialize();
    await addDemoInventory(repository);
    await tester.pumpWidget(HomeInventoryApp(repository: repository));
    await tester.pumpAndSettle();
    await selectMenu(tester, '物品');
    expect(find.text('共 7 个物品'), findsOneWidget);
    await tester.tap(find.text('筛选物品'));
    await tester.pumpAndSettle();
    for (final label in ['冬', '毛茸茸']) {
      final chip = find.widgetWithText(FilterChip, label);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('筛选物品'));
    await tester.tap(find.text('筛选物品'));
    await tester.pumpAndSettle();
    expect(find.text('共 1 个物品'), findsOneWidget);
    expect(find.text('冬季绒面被套'), findsOneWidget);
    expect(find.text('夏季天丝四件套'), findsNothing);
    await tester.tap(find.text('筛选物品'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('清除筛选'));
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('筛选物品'));
    await tester.tap(find.text('筛选物品'));
    await tester.pumpAndSettle();
    expect(find.text('共 7 个物品'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('四菜单切换、主页在库与出库统计和家庭名称同步', (tester) async {
    await pumpDatabaseApp(tester);
    expect(find.text('出库数'), findsOneWidget);
    expect(find.text('在库数'), findsOneWidget);
    expect(find.text('入库数'), findsNothing);
    expect(find.text('0'), findsNWidgets(2));

    await selectMenu(tester, '设置');
    await tester.tap(find.text('家庭名称'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '温暖的小家');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await selectMenu(tester, '家');
    expect(find.text('温暖的小家'), findsOneWidget);
    await selectMenu(tester, '物品');
    expect(find.text('还没有物品'), findsOneWidget);
  });

  testWidgets('仓库新增编辑删除、取消删除及跨菜单标签去重', (tester) async {
    await pumpDatabaseApp(tester);
    await selectMenu(tester, '仓库');
    await tester.tap(find.text('新增仓库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('请输入名称'), findsOneWidget);
    await saveEntry(tester, '储物间', tag: 'tag-001');
    expect(find.text('储物间'), findsOneWidget);

    await tester.tap(find.text('储物间'));
    await tester.pumpAndSettle();
    await saveEntry(tester, '厨房', tag: 'tag-001');
    expect(find.text('厨房'), findsOneWidget);

    await selectMenu(tester, '物品');
    await tester.tap(find.text('新增物品'));
    await tester.pumpAndSettle();
    await saveEntry(tester, '水杯', tag: 'tag-001');
    expect(find.text('此标签已被物品或仓库使用'), findsOneWidget);
    await saveEntry(tester, '水杯', tag: 'tag-002');
    expect(find.text('水杯'), findsOneWidget);

    await selectMenu(tester, '家');
    expect(find.text('0'), findsNWidgets(2));
    await selectMenu(tester, '仓库');
    await tester.tap(find.byTooltip('仓库操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('厨房'), findsOneWidget);
    await tester.tap(find.byTooltip('仓库操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('还没有仓库'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏幕和大字体下四个页面可滚动且无布局异常', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpDatabaseApp(tester);
    for (final label in ['家', '仓库', '物品', '设置']) {
      await selectMenu(tester, label);
      expect(tester.takeException(), isNull);
    }
  });
}

Future<void> pumpDatabaseApp(WidgetTester tester) async {
  final database = AppDatabase(executor: NativeDatabase.memory());
  final repository = InventoryRepository(database);
  addTearDown(database.close);
  await tester.pumpWidget(HomeInventoryApp(repository: repository));
  await tester.pumpAndSettle();
}
