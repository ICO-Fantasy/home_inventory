import '../inventory_repository.dart';
import 'sync_peer.dart';
import 'sync_transport.dart';

class SyncCoordinator {
  const SyncCoordinator(this.repository);

  final InventoryRepository repository;

  Future<void> synchronize(
    SyncPeer peer,
    SyncTransport transport, {
    int limit = 100,
  }) async {
    if (!peer.enabled) return;
    final outgoing = await repository.exportSyncBatchForPeer(
      peer.id,
      limit: limit,
    );
    if (outgoing.changes.isNotEmpty) await transport.push(outgoing);
    final incoming = await transport.pull(
      homeId: repository.homeId,
      afterSequence: peer.lastSequence,
      limit: limit,
    );
    if (incoming.homeId != repository.homeId) {
      throw StateError('同步家庭不匹配');
    }
    await repository.applySyncBatchFromPeer(peer.id, incoming);
  }
}
