import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/app.dart';
import 'package:home_inventory/features/inventory/presentation/inventory_home_page.dart';

void main() {
  testWidgets('首页说明两种登记流程和当前功能状态', (tester) async {
    await tester.pumpWidget(const HomeInventoryApp());

    expect(find.text('家庭库存'), findsOneWidget);
    expect(find.text('先扫描物品'), findsOneWidget);
    expect(find.text('先扫描仓库'), findsOneWidget);
    expect(find.textContaining('尚未接入'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏幕和大字体下仍可查看初始化说明', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: InventoryHomePage(),
        ),
      ),
    );
    await tester.scrollUntilVisible(find.textContaining('尚未接入'), 200);
    await tester.pumpAndSettle();

    final noticeRect = tester.getRect(find.textContaining('尚未接入'));
    expect(noticeRect.overlaps(const Rect.fromLTWH(0, 0, 320, 480)), isTrue);
    expect(tester.takeException(), isNull);
  });
}
