import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/features/nfc/data/nfc_service.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';
// Transport fixtures exercise the plugin codec without a physical NFC device.
// ignore: implementation_imports
import 'package:nfc_manager/src/nfc_manager_android/pigeon.g.dart';

const targetUuid = '11234567-89ab-4cde-8fab-0123456789ab';
const oldUuid = '01234567-89ab-4cde-8fab-0123456789ab';

class FakeManager implements NfcManager {
  final opened = Completer<void>();
  Future<NfcAvailability> availability = Future.value(NfcAvailability.enabled);
  void Function(NfcTag)? discovered;
  int starts = 0, stops = 0;

  @override
  Future<NfcAvailability> checkAvailability() => availability;
  @override
  Future<bool> isAvailable() async =>
      await availability == NfcAvailability.enabled;
  @override
  Future<void> startSession({
    required Set<NfcPollingOption> pollingOptions,
    required void Function(NfcTag) onDiscovered,
    String? alertMessageIos,
    bool invalidateAfterFirstReadIos = true,
    void Function(NfcReaderSessionErrorIos)? onSessionErrorIos,
    bool noPlatformSoundsAndroid = false,
  }) async {
    starts++;
    discovered = onDiscovered;
    if (!opened.isCompleted) opened.complete();
  }

  @override
  Future<void> stopSession({
    String? alertMessageIos,
    String? errorMessageIos,
  }) async {
    stops++;
  }
}

NdefMessagePigeon message(String uuid) => NdefMessagePigeon(
  records: NfcUuidCodec.encode(uuid).records
      .map(
        (r) => NdefRecordPigeon(
          tnf: TypeNameFormatPigeon.values.byName(r.typeNameFormat.name),
          type: r.type,
          id: r.identifier,
          payload: r.payload,
        ),
      )
      .toList(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const read = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.nfc_manager.HostApiPigeon.ndefGetNdefMessage',
    HostApiPigeon.pigeonChannelCodec,
  );
  const write = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.nfc_manager.HostApiPigeon.ndefWriteNdefMessage',
    HostApiPigeon.pigeonChannelCodec,
  );
  late NdefMessagePigeon current;
  late NfcTag tag;
  var writes = 0;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    current = message(oldUuid);
    writes = 0;
    tag = NfcTag(
      data: TagPigeon(
        handle: 'test',
        id: Uint8List.fromList([1]),
        techList: ['android.nfc.tech.Ndef'],
        ndef: NdefPigeon(
          type: 'org.nfcforum.ndef.type2',
          canMakeReadOnly: false,
          isWritable: true,
          maxSize: 144,
        ),
      ),
    );
    messenger.setMockDecodedMessageHandler<Object?>(
      read,
      (_) async => [current],
    );
    messenger.setMockDecodedMessageHandler<Object?>(write, (args) async {
      writes++;
      current = (args! as List<Object?>)[1]! as NdefMessagePigeon;
      return <Object?>[null];
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockDecodedMessageHandler<Object?>(read, null);
    messenger.setMockDecodedMessageHandler<Object?>(write, null);
  });

  test(
    'clear writes an empty NDEF record and verifies before completing',
    () async {
      final manager = FakeManager();
      final service = AndroidNfcService(manager);
      final clearing = service.scan(clearUuid: oldUuid);
      await manager.opened.future;
      manager.discovered!(tag);
      expect(await clearing, oldUuid);
      expect(writes, 1);
      expect(current.records.single.tnf, TypeNameFormatPigeon.empty);
      await service.cancel();
    },
  );

  test('clear refuses a different UUID without writing', () async {
    final manager = FakeManager();
    final service = AndroidNfcService(manager);
    final clearing = service.scan(clearUuid: targetUuid);
    final result = expectLater(clearing, throwsStateError);
    await manager.opened.future;
    manager.discovered!(tag);
    await result;
    expect(writes, 0);
    await service.cancel();
  });

  test('completed scan retains reader mode until cancellation', () async {
    final manager = FakeManager();
    final service = AndroidNfcService(manager);
    final scan = service.scan();
    await manager.opened.future;
    manager.discovered!(tag);
    expect(await scan, oldUuid);
    expect(manager.stops, 0);
    await service.listen(onTag: (_) async {}, onError: (_) async {});
    expect(manager.stops, 0);
    await service.cancel();
    expect(manager.stops, 1);
  });

  for (final approve in [false, true]) {
    test('native write waits for overwrite confirmation: $approve', () async {
      final manager = FakeManager();
      final service = AndroidNfcService(manager);
      final approval = Completer<bool>();
      final requested = Completer<void>();
      final scan = service.scan(
        writeUuid: targetUuid,
        authorizeWrite: (content) {
          expect(content!.uuid, oldUuid);
          requested.complete();
          return approval.future;
        },
      );
      final result = expectLater(
        scan,
        approve ? completion(targetUuid) : throwsStateError,
      );
      await manager.opened.future;
      manager.discovered!(tag);
      await requested.future;
      expect(writes, 0);
      approval.complete(approve);
      await result;
      expect(writes, approve ? 1 : 0);
      expect(current, message(approve ? targetUuid : oldUuid));
      expect(manager.stops, 0);
      await service.cancel();
      expect(manager.stops, 1);
    });
  }

  test('cancel while confirming prevents a late physical write', () async {
    final manager = FakeManager();
    final service = AndroidNfcService(manager);
    final approval = Completer<bool>();
    final requested = Completer<void>();
    final scan = service.scan(
      writeUuid: targetUuid,
      authorizeWrite: (_) {
        requested.complete();
        return approval.future;
      },
    );
    await manager.opened.future;
    manager.discovered!(tag);
    await requested.future;
    await service.cancel();
    expect(await scan, isNull);
    approval.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(writes, 0);
    expect(current, message(oldUuid));
  });

  test(
    'cancel during availability check cannot start a late listener',
    () async {
      final gate = Completer<NfcAvailability>();
      final manager = FakeManager()..availability = gate.future;
      final service = AndroidNfcService(manager);
      final listening = service.listen(
        onTag: (_) async {},
        onError: (_) async {},
      );
      await Future<void>.delayed(Duration.zero);
      await service.cancel();
      gate.complete(NfcAvailability.enabled);
      await listening;
      expect(manager.starts, 0);
    },
  );

  test(
    'foreground session remains open and ignores duplicates during presentation',
    () async {
      final manager = FakeManager();
      final service = AndroidNfcService(manager);
      final presented = Completer<void>();
      final release = Completer<void>();
      var count = 0;
      await service.listen(
        onTag: (uuid) async {
          expect(uuid, oldUuid);
          count++;
          if (!presented.isCompleted) presented.complete();
          await release.future;
        },
        onError: (error) async => fail('$error'),
      );
      manager.discovered!(tag);
      manager.discovered!(tag);
      await presented.future;
      expect(count, 1);
      expect(manager.stops, 0);
      release.complete();
      await Future<void>.delayed(Duration.zero);
      await service.cancel();
      manager.discovered!(tag);
      await Future<void>.delayed(Duration.zero);
      expect(count, 1);
      expect(manager.stops, 1);
    },
  );
}
