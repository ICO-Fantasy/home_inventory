import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/catalog/presentation/catalog_entry_card.dart';

void main() {
  testWidgets('card tags render configured foreground and background colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 120,
            height: 64,
            child: CatalogCardTags(
              tags: [
                CatalogCardTag(
                  '红色',
                  colorIndex: 0,
                  textColor: 0xff123456,
                  backgroundColor: 0xffabcdef,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(
      tester.widget<Text>(find.text('红色')).style!.color,
      const Color(0xff123456),
    );
    final decoration =
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: find.byType(CatalogCardTags),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;
    expect(decoration.color, const Color(0xffabcdef));
  });
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'card keeps two text lines and whole tags at text scale $scale',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Center(
                  child: SizedBox(
                    width: 280,
                    child: CatalogEntryCard(
                      entry: const CatalogEntry(name: '很长的物品名称也不能挤占右侧标签'),
                      subtitle: '卧室衣柜',
                      icon: Icons.inventory_2_outlined,
                      label: '物品',
                      tags: [
                        const CatalogCardTag('这个标签超过右侧区域宽度必须隐藏', colorIndex: 0),
                        for (var index = 0; index < 12; index++)
                          CatalogCardTag('标$index', colorIndex: index),
                      ],
                      onEdit: () {},
                      onDelete: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('这个标签超过右侧区域宽度必须隐藏'), findsNothing);
        final region = tester.getRect(find.byType(CatalogCardTags));
        expect(region.width, lessThanOrEqualTo(144));
        expect(region.height, 64);
        final rendered = find.descendant(
          of: find.byType(CatalogCardTags),
          matching: find.byType(Text),
        );
        expect(rendered.evaluate().length, lessThan(12));
        for (final element in rendered.evaluate()) {
          final text = element.widget as Text;
          expect(
            text.style!.fontSize,
            greaterThanOrEqualTo(CatalogCardTags.minFontSize),
          );
          final bounds = tester.getRect(find.byWidget(text));
          expect(bounds.left, greaterThanOrEqualTo(region.left));
          expect(bounds.right, lessThanOrEqualTo(region.right + .01));
          expect(bounds.bottom, lessThanOrEqualTo(region.bottom + .01));
        }
        final name = tester.getRect(find.text('很长的物品名称也不能挤占右侧标签'));
        final warehouse = tester.getRect(find.text('卧室衣柜'));
        expect(name.left, warehouse.left);
        expect(warehouse.top, greaterThan(name.bottom));
      },
    );
  }
}
