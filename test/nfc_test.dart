import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/nfc/data/nfc_service.dart';
import 'package:home_inventory/features/nfc/presentation/nfc_scan_dialog.dart';
import 'package:home_inventory/presentation/app_shell.dart';
import 'package:nfc_manager/ndef_record.dart';

const uuid = '01234567-89ab-4cde-8fab-0123456789ab';

class FakeNfcService implements NfcService {
  FakeNfcService(this.steps);
  final List<FutureOr<String?> Function(String? writeUuid)> steps;
  final writes = <String>[];
  final formats = <bool>[];
  bool cancelled = false;

  @override
  Future<String?> scan({String? writeUuid, bool formatIfNeeded = false}) async {
    formats.add(formatIfNeeded);
    if (writeUuid != null) writes.add(writeUuid);
    return await steps.removeAt(0)(writeUuid);
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
  }
}

void main() {
  testWidgets('blank tag can be initialized and assigned to a new item', (
    tester,
  ) async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);
    final repository = InventoryRepository(database);
    await repository.initialize();
    String? written;
    final service = FakeNfcService([
      (_) => null,
      (value) {
        written = value;
        return value;
      },
      (_) => written,
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(repository: repository, nfcService: service),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('扫描 NFC 标签'));
    await tester.pumpAndSettle();
    expect((await repository.load()).items, isEmpty);
    await tester.tap(find.text('写入 UUID'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('登记新物品'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '新物品');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final item = (await repository.load()).items.single;
    expect(item.name, '新物品');
    expect(item.tag, written);
    await expectLater(
      repository.save(
        CatalogEntry(name: '重复', tag: written!.toUpperCase()),
        isItem: false,
      ),
      throwsStateError,
    );
  });

  testWidgets('formatting requires explicit initialization action', (
    tester,
  ) async {
    String? written;
    final service = FakeNfcService([
      (_) => throw NfcNeedsFormatting(),
      (value) {
        written = value;
        return value;
      },
      (_) => written,
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => scanNfcUuid(context, service),
            child: const Text('scan'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await tester.pumpAndSettle();
    expect(service.writes, isEmpty);
    await tester.tap(find.text('初始化并写入 UUID'));
    await tester.pumpAndSettle();
    expect(service.formats, [false, true, false]);
  });

  testWidgets('cancel closes scanner and ignores a late scan callback', (
    tester,
  ) async {
    final pending = Completer<String?>();
    final service = FakeNfcService([(_) => pending.future]);
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await scanNfcUuid(context, service);
            },
            child: const Text('scan'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    pending.complete(uuid);
    await tester.pumpAndSettle();
    expect(service.cancelled, isTrue);
    expect(service.writes, isEmpty);
    expect(result, isNull);
    expect(find.byType(NfcScanDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('UUID uses NDEF text and round trips with canonical case', () {
    final message = NfcUuidCodec.encode(uuid.toUpperCase());
    expect(NfcUuidCodec.decode(message), uuid);
    expect(message.byteLength, 43);
    expect(NfcUuidCodec.decode(null), isNull);
    expect(NfcUuidCodec.decode(const NdefMessage(records: [])), isNull);
    expect(() => NfcUuidCodec.encode('not uuid'), throwsFormatException);
  });

  test(
    'foreign, multiple and malformed records are rejected, not treated as empty',
    () {
      final malformed = NdefRecord(
        typeNameFormat: TypeNameFormat.wellKnown,
        type: Uint8List.fromList([0x54]),
        identifier: Uint8List(0),
        payload: Uint8List.fromList([63, 1]),
      );
      expect(
        () => NfcUuidCodec.decode(NdefMessage(records: [malformed])),
        throwsFormatException,
      );
      expect(
        () => NfcUuidCodec.decode(
          NdefMessage(
            records: [...NfcUuidCodec.encode(uuid).records, malformed],
          ),
        ),
        throwsFormatException,
      );
      final foreign = NdefRecord(
        typeNameFormat: TypeNameFormat.media,
        type: Uint8List.fromList([1]),
        identifier: Uint8List(0),
        payload: Uint8List(0),
      );
      expect(
        () => NfcUuidCodec.decode(NdefMessage(records: [foreign])),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'blank tag requires write action and verification before returning UUID',
    (tester) async {
      String? generated;
      final verify = Completer<String?>();
      final service = FakeNfcService([
        (_) => null,
        (value) {
          generated = value;
          return value;
        },
        (_) => verify.future,
      ]);
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await scanNfcUuid(context, service);
              },
              child: const Text('scan'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('scan'));
      await tester.pumpAndSettle();
      expect(service.writes, isEmpty);
      await tester.tap(find.text('写入 UUID'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(generated, isNotNull);
      expect(result, isNull);
      verify.complete(generated);
      await tester.pumpAndSettle();
      expect(result, generated);
      expect(service.writes, hasLength(1));
    },
  );

  testWidgets('failed verification never returns a UUID for binding', (
    tester,
  ) async {
    final service = FakeNfcService([
      (_) => null,
      (value) => value,
      (_) => uuid,
    ]);
    await tester.pumpWidget(MaterialApp(home: NfcScanDialog(service: service)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('写入 UUID'));
    await tester.pumpAndSettle();
    expect(find.textContaining('验证不一致'), findsOneWidget);
    expect(find.text('重新扫描'), findsOneWidget);
  });

  testWidgets('read errors allow retry without writing', (tester) async {
    final service = FakeNfcService([
      (_) => throw StateError('请开启 NFC'),
      (_) => null,
    ]);
    await tester.pumpWidget(MaterialApp(home: NfcScanDialog(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('请开启 NFC'), findsOneWidget);
    await tester.tap(find.text('重新扫描'));
    await tester.pumpAndSettle();
    expect(find.text('写入 UUID'), findsOneWidget);
    expect(service.writes, isEmpty);
  });

  testWidgets('scan opens saved item; warehouse edit persists entry and exit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = AppDatabase(executor: NativeDatabase.memory());
    addTearDown(database.close);
    final repository = InventoryRepository(database);
    await repository.initialize();
    await repository.save(const CatalogEntry(name: '衣柜'), isItem: false);
    await repository.save(
      const CatalogEntry(name: '棉被', tag: uuid),
      isItem: true,
    );
    final service = FakeNfcService([(_) => uuid, (_) => uuid]);
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(repository: repository, nfcService: service),
      ),
    );
    await tester.pumpAndSettle();
    for (final warehouse in ['衣柜', '不在库']) {
      await tester.tap(find.byTooltip('扫描 NFC 标签'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, '棉被'), findsOneWidget);
      await tester.ensureVisible(
        find.byType(DropdownButtonFormField<String>).first,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(warehouse).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      final item = (await repository.load()).items.single;
      expect(item.warehouseId, warehouse == '不在库' ? isNull : isNotNull);
      expect(item.tag, uuid);
    }
    expect(service.writes, isEmpty);
  });

  testWidgets(
    'unknown UUID can bind existing untagged item without creating a duplicate',
    (tester) async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final repository = InventoryRepository(database);
      await repository.initialize();
      await repository.save(const CatalogEntry(name: '书'), isItem: true);
      final id = (await repository.load()).items.single.id;
      final service = FakeNfcService([(_) => uuid]);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(repository: repository, nfcService: service),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('扫描 NFC 标签'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('绑定已有物品：书'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      final item = (await repository.load()).items.single;
      expect(item.id, id);
      expect(item.tag, uuid);
      expect((await repository.findNfcTag(uuid.toUpperCase()))!.entry.id, id);
      await repository.delete(id!, isItem: true);
      await expectLater(repository.findNfcTag(uuid), throwsStateError);
    },
  );
}
