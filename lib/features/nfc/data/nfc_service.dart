import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nfc_manager/ndef_record.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_android.dart';

/// The tag contains a single UTF-8 NDEF text record whose text is a UUID.
class NfcUuidCodec {
  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static NdefMessage encode(String uuid) {
    if (!_uuid.hasMatch(uuid)) throw const FormatException('UUID 格式无效');
    return NdefMessage(
      records: [
        NdefRecord(
          typeNameFormat: TypeNameFormat.wellKnown,
          type: Uint8List.fromList([0x54]),
          identifier: Uint8List(0),
          payload: Uint8List.fromList([
            2,
            0x65,
            0x6e,
            ...utf8.encode(uuid.toLowerCase()),
          ]),
        ),
      ],
    );
  }

  /// Null means genuinely empty. Unknown/malformed content must never be erased.
  static String? decode(NdefMessage? message) {
    final records = message?.records ?? [];
    if (records.isEmpty ||
        records.every((r) => r.typeNameFormat == TypeNameFormat.empty)) {
      return null;
    }
    if (records.length != 1) {
      throw const FormatException('标签含有其他数据，无法作为 UUID 标签使用');
    }
    final record = records.single;
    final bytes = record.payload;
    if (record.typeNameFormat != TypeNameFormat.wellKnown ||
        record.type.length != 1 ||
        record.type.single != 0x54 ||
        bytes.isEmpty ||
        bytes.first & 0xc0 != 0 ||
        bytes.length < 1 + (bytes.first & 0x3f)) {
      throw const FormatException('标签内容不是 UTF-8 UUID 文本');
    }
    final text = utf8.decode(bytes.sublist(1 + (bytes.first & 0x3f)));
    if (text.isEmpty) return null;
    if (!_uuid.hasMatch(text)) throw const FormatException('标签已有数据，但不是有效 UUID');
    return text.toLowerCase();
  }
}

abstract class NfcService {
  /// A write is permitted only if the newly scanned tag is empty.
  Future<String?> scan({String? writeUuid, bool formatIfNeeded = false});
  Future<void> cancel();
}

class NfcNeedsFormatting implements Exception {}

class AndroidNfcService implements NfcService {
  Completer<String?>? _pending;
  bool _handling = false;
  Future<void>? _starting;
  int _generation = 0;

  @override
  Future<String?> scan({String? writeUuid, bool formatIfNeeded = false}) async {
    if (_pending != null) throw StateError('正在扫描，请稍候');
    final generation = ++_generation;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw StateError('请在支持 NFC 的 Android 真机上使用');
    }
    final manager = NfcManager.instance;
    final availability = await manager.checkAvailability();
    if (generation != _generation) return null;
    if (availability != NfcAvailability.enabled) {
      throw StateError(
        availability == NfcAvailability.disabled
            ? '请先在系统设置中开启 NFC'
            : '此设备不支持 NFC',
      );
    }
    final pending = Completer<String?>();
    _pending = pending;
    _handling = false;
    try {
      _starting = manager.startSession(
        pollingOptions: NfcPollingOption.values.toSet(),
        onDiscovered: (tag) async {
          if (_pending != pending || pending.isCompleted || _handling) return;
          _handling = true;
          try {
            final ndef = NdefAndroid.from(tag);
            final formatable = NdefFormatableAndroid.from(tag);
            if (ndef == null && formatable == null) {
              throw StateError('此标签不支持 NDEF 读写');
            }
            if (ndef == null && (!formatIfNeeded || writeUuid == null)) {
              throw NfcNeedsFormatting();
            }
            final value = ndef == null
                ? null
                : NfcUuidCodec.decode(await ndef.getNdefMessage());
            if (_pending != pending || pending.isCompleted) return;
            if (writeUuid != null) {
              if (value != null) throw StateError('标签已有 UUID，请重新扫描查看，未覆盖原数据');
              final message = NfcUuidCodec.encode(writeUuid);
              if (ndef != null) {
                if (!ndef.isWritable) throw StateError('标签只读，无法写入');
                if (message.byteLength > ndef.maxSize) {
                  throw StateError('标签容量不足');
                }
                await ndef.writeNdefMessage(message);
              } else {
                await formatable!.format(message);
              }
            }
            if (!pending.isCompleted) pending.complete(writeUuid ?? value);
          } catch (error, stack) {
            if (!pending.isCompleted) pending.completeError(error, stack);
          }
        },
      );
      await _starting;
      return await pending.future.timeout(
        const Duration(seconds: 45),
        onTimeout: () => throw StateError('扫描超时，请重试'),
      );
    } finally {
      if (_pending == pending) {
        _pending = null;
        await manager.stopSession();
      }
      _starting = null;
    }
  }

  @override
  Future<void> cancel() async {
    _generation++;
    final pending = _pending;
    if (pending == null) return;
    // Wait for native session creation before stopping, avoiding a late session.
    try {
      await _starting;
    } catch (_) {
      /* scan reports the start failure */
    }
    if (!pending.isCompleted) pending.complete(null);
  }
}
