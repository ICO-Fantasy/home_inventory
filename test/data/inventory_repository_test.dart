import 'dart:io';
import 'dart:convert';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/local/app_database.dart' hide SyncChange, SyncPeer;
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/demo_inventory.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:home_inventory/data/sync/sync_change.dart';

void main() {
  late AppDatabase database;
  late InventoryRepository repository;
  setUp(() async {
    database = AppDatabase(executor: NativeDatabase.memory());
    repository = InventoryRepository(database);
    await repository.initialize();
  });
  tearDown(() => database.close());

  test(
    'demo filters combine category, type, warehouse and OR within each attribute',
    () async {
      await addDemoInventory(repository);
      final data = await repository.load();
      expect(data.items, hasLength(7));
      String option(String name) => data.attributes
          .expand((a) => a.options)
          .singleWhere((o) => o.name == name)
          .id;
      final season = data.attributes.singleWhere((a) => a.name == '适用季节');
      final texture = data.attributes.singleWhere((a) => a.name == '触感');
      final matches = await repository.filterItems(
        ItemFilter(
          categoryId: data.categories.singleWhere((c) => c.name == '床上用品').id,
          typeId: data.types.singleWhere((t) => t.name == '被套').id,
          warehouseId: data.warehouses.singleWhere((w) => w.name == '卧室衣柜').id,
          options: {
            season.id: {option('夏'), option('冬')},
            texture.id: {option('毛茸茸')},
          },
        ),
      );
      expect(matches, [data.items.singleWhere((i) => i.name == '冬季绒面被套').id]);
      expect(
        await repository.filterItems(
          ItemFilter(
            options: {
              season.id: {option('夏')},
              texture.id: {option('毛茸茸')},
            },
          ),
        ),
        isEmpty,
      );
      expect(await repository.filterItems(const ItemFilter()), hasLength(7));
      await expectLater(addDemoInventory(repository), throwsStateError);
      expect((await repository.load()).items, hasLength(7));
    },
  );

  test(
    'edits preserve identity and soft deletion removes items from queries',
    () async {
      await repository.save(const CatalogEntry(name: '初始物品'), isItem: true);
      final item = (await repository.load()).items.single;
      await repository.save(
        CatalogEntry(id: item.id, name: '修改后', tag: 'tag-1'),
        isItem: true,
      );
      expect((await repository.load()).items.single.name, '修改后');
      await expectLater(
        repository.save(
          const CatalogEntry(name: '仓库', tag: 'tag-1'),
          isItem: false,
        ),
        throwsStateError,
      );
      await repository.delete(item.id!, isItem: true);
      expect((await repository.load()).items, isEmpty);
      expect(await repository.filterItems(const ItemFilter()), isEmpty);
    },
  );

  test('warehouse changes append inventory movement history', () async {
    await repository.save(const CatalogEntry(name: '储物柜'), isItem: false);
    final warehouse = (await repository.load()).warehouses.single;
    await repository.save(
      CatalogEntry(name: '物品', warehouseId: warehouse.id),
      isItem: true,
    );
    final item = (await repository.load()).items.single;
    await repository.save(
      CatalogEntry(id: item.id, name: item.name, warehouseId: null),
      isItem: true,
    );
    final rows = await database.customSelect(
      'SELECT from_warehouse_id, to_warehouse_id FROM inventory_movements '
      'WHERE home_id = ? AND item_id = ? ORDER BY occurred_at, id',
      variables: [Variable(repository.homeId), Variable(item.id!)],
    ).get();
    expect(rows, hasLength(2));
    expect(rows[0].readNullable<String>('from_warehouse_id'), isNull);
    expect(rows[0].read<String>('to_warehouse_id'), warehouse.id);
    expect(rows[1].read<String>('from_warehouse_id'), warehouse.id);
    expect(rows[1].readNullable<String>('to_warehouse_id'), isNull);
  });

  test('core writes append sync changes in transaction order', () async {
    await repository.save(const CatalogEntry(name: '物品'), isItem: true);
    final item = (await repository.load()).items.single;
    await repository.delete(item.id!, isItem: true);
    final changes = await repository.loadSyncChanges();
    expect(changes, hasLength(2));
    expect(changes.map((row) => row.read<String>('operation')), containsAll(['upsert', 'delete']));
    expect(changes.map((row) => row.readNullable<int>('sequence')).whereType<int>().toSet(), hasLength(2));
    final upsert = changes.singleWhere((row) => row.read<String>('operation') == 'upsert');
    final deleted = changes.singleWhere((row) => row.read<String>('operation') == 'delete');
    expect(upsert.read<String>('entity_id'), item.id);
    final payload = jsonDecode(upsert.read<String>('payload')) as Map<String, dynamic>;
    expect(payload['name'], '物品');
    expect(jsonDecode(deleted.read<String>('payload'))['deletedAt'], isA<int>());
    expect(await repository.loadSyncChanges(limit: 1), hasLength(1));
    expect(() => repository.loadSyncChanges(limit: 0), throwsArgumentError);
  });

  test('sync import applies newer snapshots and ignores stale snapshots', () async {
    final changedAt = DateTime.now().toUtc().millisecondsSinceEpoch;
    await repository.applySyncChange(
      entityType: 'item',
      entityId: 'remote-item',
      operation: 'upsert',
      changedAt: changedAt,
      payload: const {'name': '远程物品'},
    );
    await repository.applySyncChange(
      entityType: 'item',
      entityId: 'remote-item',
      operation: 'upsert',
      changedAt: changedAt - 1,
      payload: const {'name': '旧名称'},
    );
    expect((await repository.load()).items.single.name, '远程物品');
    expect(await repository.loadSyncChanges(), isEmpty);
  });

  test('sync changes export as transport objects', () async {
    await repository.save(const CatalogEntry(name: '可导出物品'), isItem: true);
    final changes = await repository.exportSyncChanges();
    expect(changes.single.entityType, 'item');
    expect(changes.single.payload['name'], '可导出物品');
    final batch = await repository.exportSyncBatch();
    expect(batch.homeId, repository.homeId);
    expect(batch.changes, hasLength(1));
    expect((await repository.exportSyncBatch(afterSequence: batch.changes.single.sequence)).changes, isEmpty);
    await expectLater(
      repository.applySyncBatch(
        SyncBatch(homeId: 'other-home', afterSequence: 0, changes: batch.changes),
      ),
      throwsStateError,
    );
  });

  test('sync peer cursors are independent and persistent', () async {
    expect(await repository.getPeerSequence('phone-2'), 0);
    await repository.savePeerSequence('phone-2', 4);
    await repository.savePeerSequence('tablet-3', 2);
    expect(await repository.getPeerSequence('phone-2'), 4);
    expect(await repository.getPeerSequence('tablet-3'), 2);
    await expectLater(repository.savePeerSequence('phone-2', -1), throwsArgumentError);
    await repository.savePeer(
      peerId: 'phone-2',
      endpoint: 'http://192.168.1.20:8080',
      transport: 'http',
    );
    expect(
      (await repository.loadPeers()).singleWhere((peer) => peer.id == 'phone-2').endpoint,
      'http://192.168.1.20:8080',
    );
    await expectLater(
      repository.savePeer(peerId: 'phone-2', transport: 'serial'),
      throwsArgumentError,
    );
  });

  test('sync batch rolls back when a later change is invalid', () async {
    final batch = SyncBatch(
      homeId: repository.homeId,
      afterSequence: 0,
      changes: const [
        SyncChange(
          entityType: 'item',
          entityId: 'batch-item',
          operation: 'upsert',
          changedAt: 100,
          sequence: 1,
          payload: {'name': '批次物品'},
        ),
        SyncChange(
          entityType: 'unknown',
          entityId: 'invalid',
          operation: 'upsert',
          changedAt: 101,
          sequence: 2,
          payload: {'name': '无效'},
        ),
      ],
    );
    await expectLater(repository.applySyncBatch(batch), throwsArgumentError);
    expect((await repository.load()).items, isEmpty);
  });

  test('peer import advances cursor only after successful batch', () async {
    const change = SyncChange(
      entityType: 'item',
      entityId: 'peer-item',
      operation: 'upsert',
      changedAt: 100,
      sequence: 8,
      payload: {'name': '节点物品'},
    );
    await repository.applySyncBatchFromPeer(
      'phone-2',
      SyncBatch(homeId: repository.homeId, afterSequence: 0, changes: const [change]),
    );
    expect(await repository.getPeerSequence('phone-2'), 8);
    expect((await repository.exportSyncBatchForPeer('phone-2')).changes, isEmpty);
  });

  test(
    'rejects occupied warehouse deletion and invalid attributes without partial writes',
    () async {
      await addDemoInventory(repository);
      final data = await repository.load();
      await expectLater(
        repository.delete(data.warehouses.first.id!, isItem: false),
        throwsStateError,
      );
      final rice = data.types.singleWhere((type) => type.name == '大米');
      await expectLater(
        repository.save(
          CatalogEntry(
            name: '非法属性',
            typeId: rice.id,
            optionIds: {data.attributes.first.options.first.id},
          ),
          isItem: true,
        ),
        throwsStateError,
      );
      expect((await repository.load()).items, hasLength(7));
      expect((await repository.load()).warehouses, hasLength(2));
    },
  );

  test(
    'file database retains family identity, settings and catalog after restart',
    () async {
      await database.close();
      final directory = await Directory.systemTemp.createTemp(
        'inventory_repository_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/inventory.sqlite');
      final first = AppDatabase(executor: NativeDatabase(file));
      final writer = InventoryRepository(first);
      late String homeId;
      try {
        await writer.initialize();
        homeId = writer.homeId;
        await writer.renameHome('测试家庭');
        await addDemoInventory(writer);
      } finally {
        await first.close();
      }
      final second = AppDatabase(executor: NativeDatabase(file));
      try {
        final reader = InventoryRepository(second);
        await reader.initialize();
        final data = await reader.load();
        expect(reader.homeId, homeId);
        expect(data.homeName, '测试家庭');
        expect(data.items, hasLength(7));
        expect(
          data.items.singleWhere((item) => item.name == '冬季绒面被套').optionIds,
          hasLength(4),
        );
      } finally {
        await second.close();
      }
    },
  );
}
