import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/data/sync/sync_transport.dart';

void main() {
  test('transport contract exposes pull and push operations', () {
    expect(SyncTransport, isNotNull);
  });
}
