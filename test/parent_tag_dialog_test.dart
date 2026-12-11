import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/settings/presentation/parent_tag_dialog.dart';

void main() {
  testWidgets(
    'parent editor enables ordering, moves child tags and cancels without a result',
    (tester) async {
      ParentTagEdit? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<ParentTagEdit>(
                    context: context,
                    builder: (_) => const ParentTagDialog(
                      name: '尺码',
                      attribute: CatalogAttribute('size', '尺码', true, [
                        CatalogChoice('small', '小'),
                        CatalogChoice('large', '大'),
                      ]),
                    ),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('打开'));
      await tap(find.byType(SwitchListTile));
      await tap(find.byTooltip('上移大'));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('large'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('small'))).dy),
      );
      await tap(find.text('取消'));
      expect(result, isNull);
      await tap(find.text('打开'));
      await tap(find.byType(SwitchListTile));
      await tap(find.byTooltip('下移小'));
      await tap(find.text('保存'));
      expect(result!.sortEnabled, isTrue);
      expect(result!.optionOrder, ['large', 'small']);
      expect(tester.takeException(), isNull);
    },
  );
}
