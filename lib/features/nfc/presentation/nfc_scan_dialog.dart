import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/nfc_service.dart';

Future<String?> scanNfcUuid(BuildContext context, NfcService service) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => NfcScanDialog(service: service),
    );

class NfcScanDialog extends StatefulWidget {
  const NfcScanDialog({super.key, required this.service});
  final NfcService service;
  @override
  State<NfcScanDialog> createState() => _NfcScanDialogState();
}

class _NfcScanDialogState extends State<NfcScanDialog>
    with WidgetsBindingObserver {
  String _message = '请将 NFC 贴纸靠近手机感应区';
  String? _writtenUuid;
  bool _scanning = false;
  bool _empty = false;
  bool _writing = false;
  bool _closing = false;
  bool _needsFormat = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scan();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _close();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(widget.service.cancel());
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await widget.service.cancel();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _scan({bool write = false}) async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _empty = false;
      _writing = write;
      _message = write
          ? '请移开后再次贴近空标签，写入期间请保持贴近'
          : _writtenUuid == null
          ? '请将 NFC 贴纸靠近手机感应区'
          : 'UUID 已写入，请移开后再次贴近同一标签，验证数据';
    });
    try {
      final uuid = write ? const Uuid().v4() : null;
      final value = await widget.service.scan(
        writeUuid: uuid,
        formatIfNeeded: write && _needsFormat,
      );
      if (!mounted || _closing) return;
      if (write) {
        _writtenUuid = uuid;
        setState(() => _scanning = false);
        await _scan();
        return;
      }
      if (_writtenUuid != null && value != _writtenUuid) {
        throw StateError('验证不一致，请扫描刚刚写入的标签；尚未绑定物品');
      }
      if (value != null) {
        Navigator.pop(context, value);
        return;
      }
      setState(() {
        _empty = true;
        _message = '已读取标签：数据为空。可先写入 UUID，再登记物品。';
      });
    } on NfcNeedsFormatting {
      if (mounted && !_closing) {
        setState(() {
          _needsFormat = true;
          _empty = _writtenUuid == null;
          _message = _writtenUuid == null
              ? '标签尚未格式化，无法判断原始数据。确认是空白贴纸后，可初始化为 NDEF 并写入 UUID。'
              : '此标签尚未格式化，请扫描刚刚写入的标签进行验证。';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message = error is StateError
              ? error.message
              : error is FormatException
              ? error.message
              : '读写失败，请重试：$error',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _scanning = false;
          _writing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !_writing) _close();
    },
    child: AlertDialog(
      title: const Text('扫描 NFC 标签'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.nfc, size: 48),
          const SizedBox(height: 16),
          Text(_message),
          if (_scanning)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _writing ? null : _close,
          child: const Text('取消'),
        ),
        if (!_scanning)
          FilledButton(
            onPressed: () => _scan(write: _empty),
            child: Text(
              _empty ? (_needsFormat ? '初始化并写入 UUID' : '写入 UUID') : '重新扫描',
            ),
          ),
      ],
    ),
  );
}
