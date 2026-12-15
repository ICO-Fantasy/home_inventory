import 'sync_change.dart';

/// Transport boundary shared by LAN, remote HTTP and Bluetooth adapters.
abstract interface class SyncTransport {
  Future<SyncBatch> pull({
    required String homeId,
    required int afterSequence,
    int limit = 100,
  });

  Future<void> push(SyncBatch batch);
}
