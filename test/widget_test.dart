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
  testWidgets('四菜单切换、主页在库与出库统计和家庭名称同步', (tester) async {
    await tester.pumpWidget(const HomeInventoryApp());
    expect(find.text('出库数'), findsOneWidget);
    expect(find.text('在库数'), findsOneWidget);
    expect(find.text('入库数'), findsNothing);
    expect(find.text('0'), findsNWidgets(2));
    expect(find.textContaining('当前在库物品数'), findsOneWidget);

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
    await tester.pumpWidget(const HomeInventoryApp());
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
    await tester.pumpWidget(const HomeInventoryApp());
    for (final label in ['家', '仓库', '物品', '设置']) {
      await selectMenu(tester, label);
      expect(tester.takeException(), isNull);
    }
  });
}
