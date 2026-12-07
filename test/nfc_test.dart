import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/features/catalog/presentation/catalog_entry_dialog.dart';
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
  final storedContents = <NfcStoredContent?>[];
  bool cancelled = false;
  Future<void> Function(String? uuid)? onTag;
  Future<void> Function(Object error)? onError;

  @override
  Future<void> listen({
    required Future<void> Function(String? uuid) onTag,
    required Future<void> Function(Object error) onError,
  }) async {
    this.onTag = onTag;
    this.onError = onError;
  }

  @override
  Future<String?> scan({
    String? writeUuid,
    String? clearUuid,
    bool formatIfNeeded = false,
    Future<bool> Function(NfcStoredContent? content)? authorizeWrite,
  }) async {
    formats.add(formatIfNeeded);
    if (writeUuid != null && authorizeWrite != null) {
      final content = storedContents.isEmpty
          ? null
          : storedContents.removeAt(0);
      if (!await authorizeWrite(content)) throw StateError('已取消覆盖');
    }
    if (writeUuid != null) writes.add(writeUuid);
    return await steps.removeAt(0)(writeUuid);
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
    onTag = null;
    onError = null;
  }
}

void main() {
  for (final isItem in [true, false]) {
    testWidgets(
      'saved unbound ${isItem ? 'item' : 'warehouse'} binds by direct blank tap',
      (tester) async {
        final database = AppDatabase(executor: NativeDatabase.memory());
        addTearDown(database.close);
        final repository = InventoryRepository(database);
        await repository.initialize();
        await repository.save(const CatalogEntry(name: '直接贴靠'), isItem: isItem);
        final data = await repository.load();
        final entry = (isItem ? data.items : data.warehouses).single;
        final service = FakeNfcService([(value) => value, (_) => entry.id]);
        await tester.pumpWidget(
          MaterialApp(
            home: AppShell(repository: repository, nfcService: service),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(isItem ? '物品' : '仓库').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('直接贴靠'));
        await tester.pumpAndSettle();
        final detected = service.onTag!(null);
        await tester.pumpAndSettle();
        await detected;
        expect(service.writes, [entry.id]);
        expect((await repository.findNfcTag(entry.id!))!.entry.id, entry.id);
        expect(find.byType(CatalogEntryDialog), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.byType(CatalogEntryDialog), findsNothing);
      },
    );
  }

  testWidgets(
    'normal continuous mode skips occupied tags and never allocates records',
    (tester) async {
      final initial = Completer<String?>();
      final next = Completer<String?>();
      String? written;
      final service = FakeNfcService([
        (_) => initial.future,
        (value) {
          written = value;
          return value;
        },
        (_) => written,
        (_) => next.future,
      ]);
      service.storedContents.add(
        const NfcStoredContent(uuid: uuid, text: uuid),
      );
      final verified = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: NfcScanDialog(
            service: service,
            onVerified: (value) async => verified.add(value),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('连续模式'));
      await tester.pump();
      await tester.tap(find.text('连续写入空标签'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(verified, [written]);
      expect(service.writes, hasLength(2));
      expect(find.textContaining('此标签已有内容'), findsOneWidget);
      expect(find.byType(NfcScanDialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      initial.complete(null);
      next.complete(null);
      await tester.pump();
    },
  );

  testWidgets('unbound editor accepts a blank tag without pressing bind', (
    tester,
  ) async {
    Future<void> Function()? emptyDetected;
    var binds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CatalogEntryDialog(
          label: '物品',
          entry: const CatalogEntry(id: uuid, name: '待绑定'),
          usedTags: const {},
          listenForEmptyTag: (callback) async => emptyDetected = callback,
          bindEmptyTag: () async {
            binds++;
            return uuid;
          },
          bindTag: () async => throw StateError('must not use explicit bind'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await emptyDetected!();
    await tester.pumpAndSettle();
    expect(binds, 1);
    expect(find.text(uuid), findsOneWidget);
    await emptyDetected!();
    expect(binds, 1);
  });

  testWidgets(
    'batch force write verifies each UUID and waits for the next tag',
    (tester) async {
      final initial = Completer<String?>();
      final next = Completer<String?>();
      String? written;
      final verified = <String>[];
      final service = FakeNfcService([
        (_) => initial.future,
        (value) {
          written = value;
          return value;
        },
        (_) => written,
        (_) => next.future,
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: NfcScanDialog(
            service: service,
            onVerified: (value) async => verified.add(value),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.text('强制写入'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(verified, [written]);
      expect(service.writes, hasLength(2));
      expect(service.writes[0], isNot(service.writes[1]));
      expect(find.text('已完成 1 个标签'), findsOneWidget);
      expect(find.byType(NfcScanDialog), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      initial.complete(null);
      next.complete(null);
      await tester.pump();
    },
  );

  testWidgets('force write replaces a pending scan and verifies the new UUID', (
    tester,
  ) async {
    final pending = Completer<String?>();
    String? written;
    final service = FakeNfcService([
      (_) => pending.future,
      (value) {
        written = value;
        return value;
      },
      (_) => written,
    ]);
    service.storedContents.add(const NfcStoredContent(text: 'old content'));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => scanNfcUuid(context, service),
              child: const Text('scan'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('强制写入'));
    await tester.pumpAndSettle();
    expect(service.writes, [written]);
    expect(written, isNotNull);
    expect(find.byType(NfcScanDialog), findsNothing);
    pending.complete(null);
    await tester.pumpAndSettle();
  });

  test(
    'binding rollback preserves both records when the confirmed owner changes',
    () async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final repository = InventoryRepository(database);
      await repository.initialize();
      await repository.save(
        const CatalogEntry(name: '旧仓库', tag: uuid),
        isItem: false,
      );
      await repository.save(const CatalogEntry(name: '待绑定物品'), isItem: true);
      final snapshot = await repository.load();
      final old = snapshot.warehouses.single;
      final target = snapshot.items.single;
      await repository.save(old.withTag('changed'), isItem: false);
      await expectLater(
        repository.bindNfcTag(
          target.id!,
          isItem: true,
          replace: (entry: old, isItem: false),
        ),
        throwsStateError,
      );
      final data = await repository.load();
      expect(data.warehouses.single.tag, 'changed');
      expect(data.items.single.tag, isEmpty);
    },
  );

  testWidgets(
    'foreground scans classify items, warehouses and undefined contents without a scan button',
    (tester) async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final repository = InventoryRepository(database);
      await repository.initialize();
      const warehouseUuid = '11234567-89ab-4cde-8fab-0123456789ab';
      await repository.save(
        const CatalogEntry(name: '物品A', tag: uuid),
        isItem: true,
      );
      await repository.save(
        const CatalogEntry(name: '仓库A', tag: warehouseUuid),
        isItem: false,
      );
      final service = FakeNfcService([]);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(repository: repository, nfcService: service),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.onTag, isNotNull);
      for (final value in [uuid, warehouseUuid]) {
        final scan = service.onTag!(value);
        await tester.pumpAndSettle();
        expect(find.text(value == uuid ? '编辑物品' : '编辑仓库'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        await scan;
      }
      final unknown = service.onTag!('21234567-89ab-4cde-8fab-0123456789ab');
      await tester.pumpAndSettle();
      expect(find.text('未定义标签'), findsOneWidget);
      await tester.tap(find.text('稍后绑定'));
      await tester.pumpAndSettle();
      await unknown;
      final text = service.onError!(NfcUndefinedContent('hello NFC'));
      await tester.pumpAndSettle();
      expect(find.text('未定义标签'), findsOneWidget);
      expect(find.text('hello NFC'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await text;
      expect(service.writes, isEmpty);
    },
  );

  testWidgets(
    'foreground blank tag enters write mode and resumes listening after cancellation',
    (tester) async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final pendingWrite = Completer<String?>();
      final service = FakeNfcService([(_) => pendingWrite.future]);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(
            repository: InventoryRepository(database),
            nfcService: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scan = service.onTag!(null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('请移开后再次贴近空标签'), findsOneWidget);
      expect(service.writes, hasLength(1));
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await scan;
      expect(service.onTag, isNotNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(service.onTag, isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(service.onTag, isNotNull);
    },
  );

  testWidgets(
    'filter unbound items then bind the next tag to the item UUID without losing draft edits',
    (tester) async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final repository = InventoryRepository(database);
      await repository.initialize();
      await repository.save(const CatalogEntry(name: '未绑定物品'), isItem: true);
      await repository.save(
        const CatalogEntry(name: '已绑定物品', tag: uuid),
        isItem: true,
      );
      final target = (await repository.load()).items.singleWhere(
        (item) => item.tag.isEmpty,
      );
      final service = FakeNfcService([(value) => value, (_) => target.id]);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(repository: repository, nfcService: service),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, '物品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('筛选物品'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, '未绑定 NFC'));
      await tester.pumpAndSettle();
      expect(find.text('已绑定物品'), findsNothing);
      await tester.tap(find.text('筛选物品'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('未绑定物品'));
      await tester.tap(find.text('未绑定物品'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '编辑中的名称');
      await tester.ensureVisible(find.text('绑定 NFC'));
      await tester.tap(find.text('绑定 NFC'));
      await tester.pumpAndSettle();
      expect(service.writes, [target.id]);
      expect((await repository.findNfcTag(target.id!))!.entry.id, target.id);
      expect(find.widgetWithText(TextFormField, '编辑中的名称'), findsOneWidget);
      expect(service.onTag, isNotNull);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      final item = (await repository.load()).items.singleWhere(
        (item) => item.id == target.id,
      );
      expect(item.name, '未绑定物品');
      expect(item.tag, target.id);
      expect(
        await repository.filterItems(const ItemFilter(unboundNfcOnly: true)),
        isEmpty,
      );
    },
  );

  for (final approve in [false, true, null]) {
    testWidgets('overwriting an assigned tag requires confirmation: $approve', (
      tester,
    ) async {
      final database = AppDatabase(executor: NativeDatabase.memory());
      addTearDown(database.close);
      final repository = InventoryRepository(database);
      await repository.initialize();
      await repository.save(
        const CatalogEntry(name: '原仓库', tag: uuid),
        isItem: false,
      );
      await repository.save(const CatalogEntry(name: '目标物品'), isItem: true);
      final target = (await repository.load()).items.single;
      final service = FakeNfcService([(value) => value, (_) => target.id])
        ..storedContents.add(const NfcStoredContent(uuid: uuid, text: uuid));
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(repository: repository, nfcService: service),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, '物品'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('目标物品'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('绑定 NFC'));
      await tester.tap(find.text('绑定 NFC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('确认覆盖 NFC 标签'), findsOneWidget);
      expect(find.textContaining('原仓库'), findsOneWidget);
      expect(service.writes, isEmpty);
      if (approve == null) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();
        expect(find.text('确认覆盖 NFC 标签'), findsNothing);
        expect(find.byType(NfcScanDialog), findsNothing);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
      } else {
        await tester.tap(find.text(approve ? '确认覆盖' : '取消').last);
        await tester.pumpAndSettle();
      }
      final data = await repository.load();
      if (approve == true) {
        expect(data.warehouses.single.tag, isEmpty);
        expect(data.items.single.tag, target.id);
        expect(service.writes, [target.id]);
        expect(service.onTag, isNotNull);
      } else {
        expect(data.warehouses.single.tag, uuid);
        expect(data.items.single.tag, isEmpty);
        expect(service.writes, isEmpty);
        if (approve == false) {
          await tester.tap(find.text('取消').last);
          await tester.pumpAndSettle();
        }
      }
    });
  }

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
    'blank tag automatically waits for writing and verifies before returning UUID',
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
    expect(find.textContaining('验证不一致'), findsOneWidget);
    expect(find.text('重新扫描'), findsOneWidget);
  });

  testWidgets('read errors allow retry without writing', (tester) async {
    final service = FakeNfcService([
      (_) => throw StateError('请开启 NFC'),
      (_) => null,
      (_) => throw StateError('等待重新贴靠'),
    ]);
    await tester.pumpWidget(MaterialApp(home: NfcScanDialog(service: service)));
    await tester.pumpAndSettle();
    expect(find.text('请开启 NFC'), findsOneWidget);
    await tester.tap(find.text('重新扫描'));
    await tester.pumpAndSettle();
    expect(find.text('等待重新贴靠'), findsOneWidget);
    expect(service.writes, hasLength(1));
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
      expect(await repository.findNfcTag(uuid), isNull);
      await repository.save(
        const CatalogEntry(name: '重新使用标签', tag: uuid),
        isItem: false,
      );
      expect((await repository.findNfcTag(uuid))!.isItem, isFalse);
      await repository.releaseNfcTag(uuid);
      expect(await repository.findNfcTag(uuid), isNull);
      expect((await repository.load()).warehouses.single.tag, isEmpty);
    },
  );
}
