import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/settings/presentation/tag_colors_dialog.dart';

void main() {
  for (final small in [false, true]) {
    testWidgets(
      'continuous picker adjusts independent colors and retains hue from black/white; small=$small',
      (tester) async {
        tester.view.physicalSize = small
            ? const Size(320, 568)
            : const Size(430, 932);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        if (small) {
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        }
        ({int textColor, int backgroundColor})? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result =
                        await showDialog<
                          ({int textColor, int backgroundColor})
                        >(
                          context: context,
                          builder: (_) => const TagColorsDialog(
                            attribute: CatalogAttribute(
                              'parent',
                              '颜色',
                              true,
                              [],
                              textColor: 0xff000000,
                              backgroundColor: 0xffffffff,
                            ),
                            colorIndex: 1,
                          ),
                        );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();

        Future<void> visible(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
        }

        Future<void> adjust() async {
          final slider = find.byType(ColorPickerSlider);
          await visible(slider);
          var bounds = tester.getRect(slider);
          await tester.tapAt(
            Offset(bounds.left + bounds.width * .6, bounds.center.dy),
          );
          await tester.pumpAndSettle();
          // Achromatic colors must retain the chosen hue before saturation changes.
          expect(
            tester
                .widget<ColorPicker>(find.byType(ColorPicker))
                .pickerHsvColor!
                .hue,
            greaterThan(100),
          );
          final area = find.byType(ColorPickerArea);
          await visible(area);
          bounds = tester.getRect(area);
          await tester.dragFrom(
            Offset(
              bounds.left + bounds.width * .5,
              bounds.top + bounds.height * .5,
            ),
            Offset(bounds.width * .2, -bounds.height * .2),
          );
          await tester.pumpAndSettle();
        }

        await adjust();
        final text = tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text;
        expect(text, isNot('000000'));
        expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).last)
              .controller!
              .text,
          'FFFFFF',
        );
        final background = find.widgetWithText(ChoiceChip, '背景');
        await visible(background);
        await tester.tap(background);
        await tester.pumpAndSettle();
        await adjust();
        expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          text,
        );
        final backgroundHex = tester
            .widget<TextFormField>(find.byType(TextFormField).last)
            .controller!
            .text;
        expect(backgroundHex, isNot('FFFFFF'));
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(result!.textColor, 0xff000000 | int.parse(text, radix: 16));
        expect(
          result!.backgroundColor,
          0xff000000 | int.parse(backgroundHex, radix: 16),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
