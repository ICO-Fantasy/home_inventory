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
}
