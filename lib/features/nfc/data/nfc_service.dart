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

  /// Null means empty; unknown content stays distinct so it cannot be silently erased.
  static String? decode(NdefMessage? message) {
    final records = message?.records ?? [];
    if (records.isEmpty ||
        records.every((r) => r.typeNameFormat == TypeNameFormat.empty)) {
      return null;
    }
    if (records.length != 1) {
      throw NfcUndefinedContent(describe(message!));
    }
    final record = records.single;
    final bytes = record.payload;
    if (record.typeNameFormat != TypeNameFormat.wellKnown ||
        record.type.length != 1 ||
        record.type.single != 0x54 ||
        bytes.isEmpty ||
        bytes.first & 0xc0 != 0 ||
        bytes.length < 1 + (bytes.first & 0x3f)) {
      throw NfcUndefinedContent(describe(message!));
    }
    String text;
    try {
      text = utf8.decode(bytes.sublist(1 + (bytes.first & 0x3f)));
    } on FormatException {
      throw NfcUndefinedContent(describe(message!));
    }
    if (text.isEmpty) return null;
    if (!_uuid.hasMatch(text)) throw NfcUndefinedContent(text);
    return text.toLowerCase();
  }

  static String describe(NdefMessage message) => message.records
      .map((record) {
        final bytes = record.payload;
        if (record.typeNameFormat == TypeNameFormat.wellKnown &&
            record.type.length == 1 &&
            record.type.single == 0x54 &&
            bytes.isNotEmpty &&
            bytes.first & 0xc0 == 0 &&
            bytes.length >= 1 + (bytes.first & 0x3f)) {
          return utf8.decode(
            bytes.sublist(1 + (bytes.first & 0x3f)),
            allowMalformed: true,
          );
        }
        return '非文本记录（${bytes.length} 字节）：${bytes.take(64).map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}';
      })
      .join('\n');
}

class NfcStoredContent {
  const NfcStoredContent({required this.text, this.uuid});
  final String text;
  final String? uuid;
}

class NfcUndefinedContent extends FormatException {
  NfcUndefinedContent(this.content) : super('未定义的 NFC 内容');
  final String content;
}

abstract class NfcService {
  Future<void> listen({
    required Future<void> Function(String? uuid) onTag,
    required Future<void> Function(Object error) onError,
  });

  /// [authorizeWrite] receives null for an empty tag; other content needs approval.
  Future<String?> scan({
    String? writeUuid,
    String? clearUuid,
    bool formatIfNeeded = false,
    Future<bool> Function(NfcStoredContent? content)? authorizeWrite,
  });
  Future<void> cancel();
}

class NfcNeedsFormatting implements Exception {}

class AndroidNfcService implements NfcService {
  AndroidNfcService([this._manager]);
  NfcManager? _manager;
  Completer<String?>? _pending;
  Future<void>? _starting;
  Future<void>? _stopping;
  bool _active = false;
  int _generation = 0;

  Future<int?> _prepare() async {
    final generation = ++_generation;
    // Preserve Reader Mode when replacing a foreground operation.
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(null);
    if (_stopping != null) await _stopping;
    try {
      await _starting;
    } catch (_) {
      // Allow retry after a previous start failure.
    }
    if (generation != _generation) return null;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw StateError('请在支持 NFC 的 Android 真机上使用');
    }
    final manager = _manager ??= NfcManager.instance;
    final availability = await manager.checkAvailability();
    if (generation != _generation) return null;
    if (availability != NfcAvailability.enabled) {
      throw StateError(
        availability == NfcAvailability.disabled
            ? '请先在系统设置中开启 NFC'
            : '此设备不支持 NFC',
      );
    }
    return generation;
  }

  @override
  Future<void> listen({
    required Future<void> Function(String? uuid) onTag,
    required Future<void> Function(Object error) onError,
  }) async {
    final generation = await _prepare();
    if (generation == null || generation != _generation) return;
    var handling = false;
    _active = true;
    _starting = _manager!.startSession(
      pollingOptions: NfcPollingOption.values.toSet(),
      onDiscovered: (tag) async {
        if (generation != _generation || handling) return;
        handling = true;
        try {
          final uuid = await _readOrWrite(
            tag,
            isActive: () => generation == _generation && _active,
          );
          if (generation == _generation) await onTag(uuid);
        } catch (error) {
          if (generation == _generation) await onError(error);
        } finally {
          handling = false;
        }
      },
    );
    try {
      await _starting;
    } catch (_) {
      await _stopNative();
      rethrow;
    }
  }

  @override
  Future<String?> scan({
    String? writeUuid,
    String? clearUuid,
    bool formatIfNeeded = false,
    Future<bool> Function(NfcStoredContent? content)? authorizeWrite,
  }) async {
    writeUuid = writeUuid?.toLowerCase();
    clearUuid = clearUuid?.toLowerCase();
    if (writeUuid != null && clearUuid != null) {
      throw ArgumentError('不能同时写入和清空标签');
    }
    final generation = await _prepare();
    if (generation == null || generation != _generation) return null;
    final pending = Completer<String?>();
    _pending = pending;
    var handling = false;
    try {
      _active = true;
      _starting = _manager!.startSession(
        pollingOptions: NfcPollingOption.values.toSet(),
        onDiscovered: (tag) async {
          if (generation != _generation || pending.isCompleted || handling) {
            return;
          }
          handling = true;
          try {
            final value = await _readOrWrite(
              tag,
              isActive: () =>
                  generation == _generation &&
                  _pending == pending &&
                  !pending.isCompleted,
              writeUuid: writeUuid,
              clearUuid: clearUuid,
              formatIfNeeded: formatIfNeeded,
              authorizeWrite: authorizeWrite,
            );
            if (!pending.isCompleted) pending.complete(value);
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
      if (_pending == pending) _pending = null;
      // Keep Reader Mode while the UI awaits confirmation; cancel releases it.
    }
  }

  Future<String?> _readOrWrite(
    NfcTag tag, {
    required bool Function() isActive,
    String? writeUuid,
    String? clearUuid,
    bool formatIfNeeded = false,
    Future<bool> Function(NfcStoredContent? content)? authorizeWrite,
  }) async {
    final ndef = NdefAndroid.from(tag);
    final formatable = NdefFormatableAndroid.from(tag);
    if (ndef == null && formatable == null) throw StateError('此标签不支持 NDEF 读写');
    if (ndef == null && (!formatIfNeeded || writeUuid == null)) {
      throw NfcNeedsFormatting();
    }
    final original = ndef == null ? null : await ndef.getNdefMessage();
    String? value;
    NfcStoredContent? existing;
    try {
      value = NfcUuidCodec.decode(original);
      if (value != null) existing = NfcStoredContent(uuid: value, text: value);
    } on NfcUndefinedContent catch (error) {
      if (writeUuid == null) rethrow;
      existing = NfcStoredContent(text: error.content);
    }
    if (clearUuid != null) {
      if (value != clearUuid) throw StateError('标签 UUID 已变化，请重新扫描');
      if (ndef == null || !ndef.isWritable) throw StateError('标签只读，无法清空');
      final empty = NdefMessage(
        records: [
          NdefRecord(
            typeNameFormat: TypeNameFormat.empty,
            type: Uint8List(0),
            identifier: Uint8List(0),
            payload: Uint8List(0),
          ),
        ],
      );
      if (!isActive()) return null;
      await ndef.writeNdefMessage(empty);
      if (!isActive()) return null;
      if (NfcUuidCodec.decode(await ndef.getNdefMessage()) != null) {
        throw StateError('清空标签后验证失败，未删除数据');
      }
      return clearUuid;
    }
    if (writeUuid == null) return value;
    final message = NfcUuidCodec.encode(writeUuid);
    if (ndef != null) {
      if (!ndef.isWritable && value != writeUuid) throw StateError('标签只读，无法写入');
      if (message.byteLength > ndef.maxSize) throw StateError('标签容量不足');
    }
    if (authorizeWrite != null) {
      if (!await authorizeWrite(existing)) {
        throw StateError('已取消覆盖，标签和绑定关系均未改变');
      }
    } else if (existing != null && value != writeUuid) {
      throw StateError('标签已有数据，未覆盖原内容');
    }
    if (!isActive()) return null;
    if (ndef != null && await ndef.getNdefMessage() != original) {
      throw StateError('标签内容已改变，请重新扫描');
    }
    if (!isActive()) return null;
    if (ndef != null) {
      if (value != writeUuid) await ndef.writeNdefMessage(message);
    } else {
      await formatable!.format(message);
    }
    return writeUuid;
  }

  Future<void> _stopNative() async {
    if (_stopping != null) return _stopping;
    try {
      await _starting;
    } catch (_) {
      /* preserve the original start error */
    }
    if (_stopping != null) return _stopping;
    if (!_active) return;
    _active = false;
    final stopping = _manager!.stopSession();
    _stopping = stopping;
    try {
      await stopping;
    } finally {
      _stopping = null;
    }
  }

  @override
  Future<void> cancel() async {
    _generation++;
    await _endSession();
  }

  Future<void> _endSession() async {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(null);
    await _stopNative();
  }
}
