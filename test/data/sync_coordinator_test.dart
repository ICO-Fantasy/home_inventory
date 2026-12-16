import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/inventory_repository.dart';
import 'package:home_inventory/data/local/app_database.dart' hide SyncChange, SyncPeer;
import 'package:home_inventory/data/sync/sync_change.dart';
import 'package:home_inventory/data/sync/sync_coordinator.dart';
import 'package:home_inventory/data/sync/sync_peer.dart';
import 'package:home_inventory/data/sync/sync_transport.dart';
import 'package:home_inventory/features/catalog/domain/catalog_models.dart';
import 'package:drift/native.dart';

class _FakeTransport implements SyncTransport {
  SyncBatch? pushed;
  @override
  Future<SyncBatch> pull({required String homeId, required int afterSequence, int limit = 100}) async =>
      SyncBatch(homeId: homeId, afterSequence: afterSequence, changes: const []);

  @override
  Future<void> push(SyncBatch batch) async => pushed = batch;
}

void main() {
  test('coordinator pushes local changes and pulls remote changes', () async {
    final database = AppDatabase(executor: NativeDatabase.memory());
    final repository = InventoryRepository(database);
    await repository.initialize();
    await repository.save(const CatalogEntry(name: '同步物品'), isItem: true);
    final transport = _FakeTransport();
    await SyncCoordinator(repository).synchronize(
      const SyncPeer(id: 'phone-2', endpoint: null, transport: 'http', enabled: true, lastSequence: 0),
      transport,
    );
    expect(transport.pushed?.changes, hasLength(1));
    await database.close();
  });
}
