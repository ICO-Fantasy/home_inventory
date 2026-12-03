import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/catalog/presentation/catalog_entry_dialog.dart';
import 'package:home_inventory/features/catalog/presentation/catalog_images.dart';

Future<CatalogPhoto> _photo(String id, Color color) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(color, ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return CatalogPhoto(id: id, bytes: bytes!.buffer.asUint8List());
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  testWidgets(
    'multi-image editing supports preview selection and removal before save',
    (tester) async {
      final first = (await tester.runAsync(() => _photo('first', Colors.red)))!;
      final second = (await tester.runAsync(
        () => _photo('second', Colors.blue),
      ))!;
      CatalogEntry? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await showDialog<CatalogEntry>(
                    context: context,
                    builder: (context) => CatalogEntryDialog(
                      label: '物品',
                      entry: const CatalogEntry(id: 'item', name: '测试图片'),
                      usedTags: const {},
                      pickImages: () async => [first, second],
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
      await tester.ensureVisible(find.text('添加图片'));
      await tester.tap(find.text('添加图片'));
      await tester.pumpAndSettle();
      expect(find.byType(CatalogImageEditor), findsOneWidget);
      expect(find.text('预览图'), findsOneWidget);
      final previewButtons = find.byTooltip('设为预览图');
      await tester.ensureVisible(previewButtons.last);
      await tester.tap(previewButtons.last);
      await tester.pumpAndSettle();
      final editor = tester.widget<CatalogImageEditor>(
        find.byType(CatalogImageEditor),
      );
      expect(editor.images.map((photo) => photo.id), ['second', 'first']);
      final removeButtons = find.byTooltip('移除图片');
      await tester.ensureVisible(removeButtons.last);
      await tester.tap(removeButtons.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(saved!.images!.single.id, 'second');
      expect(saved!.name, '测试图片');
      expect(tester.takeException(), isNull);
    },
  );
}
