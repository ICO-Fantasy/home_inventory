import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/sync/sync_change.dart';

void main() {
  test('sync change round trips as JSON', () {
    const original = SyncChange(
      entityType: 'item',
      entityId: 'item-1',
      operation: 'upsert',
      changedAt: 42,
      sequence: 7,
      payload: {'name': '物品'},
    );
    final decoded = SyncChange.decode(original.encode());
    expect(decoded.toJson(), original.toJson());
  });

  test('sync change rejects malformed JSON', () {
    expect(() => SyncChange.decode('{"entityType":"item"}'), throwsFormatException);
  });

  test('sync batch round trips home and cursor metadata', () {
    const batch = SyncBatch(
      homeId: 'home-1',
      afterSequence: 3,
      changes: [
        SyncChange(
          entityType: 'warehouse',
          entityId: 'warehouse-1',
          operation: 'delete',
          changedAt: 8,
          sequence: 4,
          payload: {'id': 'warehouse-1', 'deletedAt': 8},
        ),
      ],
    );
    expect(SyncBatch.decode(batch.encode()).toJson(), batch.toJson());
  });

  test('sync batch rejects invalid cursor', () {
    expect(
      () => SyncBatch.fromJson({
        'homeId': 'home',
        'afterSequence': -1,
        'changes': [],
      }),
      throwsFormatException,
    );
  });
}
