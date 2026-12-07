import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/nfc_service.dart';

Future<String?> scanNfcUuid(
  BuildContext context,
  NfcService service, {
  String? targetUuid,
  bool initialEmpty = false,
  bool initialNeedsFormat = false,
  Future<bool> Function(NfcStoredContent? content)? authorizeWrite,
  Future<void> Function(String uuid)? onVerified,
}) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => NfcScanDialog(
    service: service,
    targetUuid: targetUuid,
    initialEmpty: initialEmpty,
    initialNeedsFormat: initialNeedsFormat,
    authorizeWrite: authorizeWrite,
    onVerified: onVerified,
  ),
);

class NfcScanDialog extends StatefulWidget {
  const NfcScanDialog({
    super.key,
    required this.service,
    this.targetUuid,
    this.initialEmpty = false,
    this.initialNeedsFormat = false,
    this.authorizeWrite,
    this.onVerified,
  });
  final NfcService service;
  final String? targetUuid;
  final bool initialEmpty;
  final bool initialNeedsFormat;
  final Future<bool> Function(NfcStoredContent? content)? authorizeWrite;
  final Future<void> Function(String uuid)? onVerified;
  @override
  State<NfcScanDialog> createState() => _NfcScanDialogState();
}

class _NfcScanDialogState extends State<NfcScanDialog>
    with WidgetsBindingObserver {
  String _message = '请将 NFC 贴纸靠近手机感应区';
  String? _writtenUuid;
  bool _scanning = false;
  bool _empty = false;
  bool _closing = false;
  bool _needsFormat = false;
  int _scanVersion = 0;
  bool _forceWriting = false;
  bool _batch = false;
  bool _batchRunning = false;
  bool _batchForce = false;
  bool _allowOverwrite = false;
  String? _batchError;
  int _completed = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _needsFormat = widget.initialNeedsFormat;
    if (widget.initialEmpty && !widget.initialNeedsFormat) {
      _scan(write: true, emptyOnly: true);
    } else if (widget.initialNeedsFormat) {
      _empty = true;
      _message = '标签尚未格式化，确认是空白标签后可初始化并写入 UUID。';
    } else {
      _scan(write: widget.targetUuid != null);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _close();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_scanning && !_closing) unawaited(widget.service.cancel());
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await widget.service.cancel();
    if (mounted) {
      final route = ModalRoute.of(context);
      final navigator = Navigator.of(context);
      navigator.popUntil((candidate) => candidate == route);
      if (route != null && route.isActive) navigator.removeRoute(route);
    }
  }

  Future<void> _scan({
    bool write = false,
    bool force = false,
    bool emptyOnly = false,
  }) async {
    if (_scanning && !force && !(_batch && emptyOnly)) return;
    final version = ++_scanVersion;
    setState(() {
      _scanning = true;
      _forceWriting = force;
      if (force) _batchRunning = _batch;
      if (write && _batch && emptyOnly) _batchRunning = true;
      if (write && _batchRunning) _batchForce = force;
      _empty = false;
      _message = force
          ? '强制写入已启用，请移开后重新贴近标签，原有内容将被新 UUID 覆盖。'
          : write
          ? widget.targetUuid == null
                ? '请移开后再次贴近空标签，写入期间请保持贴近'
                : '请贴近标签，将写入当前记录的 UUID；已有内容会先弹框确认覆盖。'
          : _writtenUuid == null
          ? '请将 NFC 贴纸靠近手机感应区'
          : 'UUID 已写入，请移开后再次贴近同一标签，验证数据';
    });
    try {
      final uuid = write
          ? widget.targetUuid?.toLowerCase() ?? const Uuid().v4()
          : null;
      final value = await widget.service.scan(
        writeUuid: uuid,
        formatIfNeeded: write && _needsFormat,
        authorizeWrite: emptyOnly
            ? (content) async {
                if (content != null) {
                  throw StateError('此标签已有内容，未写入。请使用空标签，或选择强制写入。');
                }
                return true;
              }
            : force
            ? (content) async {
                if (widget.authorizeWrite != null) {
                  return widget.authorizeWrite!(content);
                }
                return true;
              }
            : widget.authorizeWrite,
      );
      if (!mounted || _closing || version != _scanVersion) return;
      if (write) {
        if (value == null) return;
        _writtenUuid = uuid;
        setState(() => _scanning = false);
        await _scan();
        return;
      }
      if (_writtenUuid != null && value != _writtenUuid) {
        throw StateError('验证不一致，请扫描刚刚写入的标签；尚未绑定物品');
      }
      if (value != null) {
        if (_writtenUuid != null) {
          await widget.onVerified?.call(value);
          if (!mounted || _closing || version != _scanVersion) return;
          _completed++;
          if (_batchRunning) {
            _writtenUuid = null;
            setState(() => _scanning = false);
            unawaited(
              _scan(write: true, force: _batchForce, emptyOnly: !_batchForce),
            );
            return;
          }
        }
        _scanning = false;
        Navigator.pop(context, value);
        return;
      }
      setState(() => _scanning = false);
      await _scan(write: true, emptyOnly: true);
    } on NfcNeedsFormatting {
      if (mounted && !_closing && version == _scanVersion) {
        setState(() {
          _needsFormat = true;
          _empty = _writtenUuid == null;
          _message = _writtenUuid == null
              ? '标签尚未格式化，无法判断原始数据。确认是空白贴纸后，可初始化为 NDEF 并写入 UUID。'
              : '此标签尚未格式化，请扫描刚刚写入的标签进行验证。';
        });
      }
    } catch (error) {
      if (mounted && !_closing && version == _scanVersion && _batchRunning) {
        setState(() {
          _batchError = error is StateError ? error.message : '本次处理失败：$error';
          _scanning = false;
        });
        unawaited(
          _scan(write: true, force: _batchForce, emptyOnly: !_batchForce),
        );
        return;
      }
      if (mounted && version == _scanVersion) {
        setState(
          () => _message = error is StateError
              ? error.message
              : error is FormatException
              ? error.message
              : '读写失败，请重试：$error',
        );
      }
    } finally {
      if (mounted && version == _scanVersion) {
        setState(() {
          _scanning = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) _close();
    },
    child: AlertDialog(
      title: const Text('扫描 NFC 标签'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.nfc, size: 48),
          const SizedBox(height: 16),
          Text(_message),
          if (_completed > 0) Text('已完成 $_completed 个标签'),
          if (_batchError != null) Text('$_batchError\n请移开标签后更换下一张'),
          if (widget.targetUuid == null)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('连续模式'),
              subtitle: const Text('每张标签写入不同的新 UUID，验证后继续下一张'),
              value: _batch,
              onChanged: _batchRunning
                  ? null
                  : (value) => setState(() => _batch = value ?? false),
            ),
          if (_batch && !_batchRunning)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('强制覆写'),
              subtitle: const Text('允许连续覆盖已有内容的标签'),
              value: _allowOverwrite,
              onChanged: (value) =>
                  setState(() => _allowOverwrite = value ?? false),
            ),
          if (_batch && !_batchRunning)
            TextButton(
              onPressed: () => _scan(
                write: true,
                emptyOnly: !_allowOverwrite,
                force: _allowOverwrite,
              ),
              child: Text(_allowOverwrite ? '开始连续覆写' : '连续写入空标签'),
            ),
          if (widget.targetUuid == null &&
              _writtenUuid == null &&
              !(_forceWriting && _scanning)) ...[
            const SizedBox(height: 12),
            const Text('强制写入会用新的 UUID 覆盖标签原有内容。'),
            TextButton(
              onPressed: () => _scan(write: true, force: true),
              child: const Text('强制写入'),
            ),
          ],
          if (_scanning)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: _close, child: const Text('取消')),
        if (!_scanning)
          FilledButton(
            onPressed: () => _scan(
              write:
                  _empty || widget.targetUuid != null && _writtenUuid == null,
            ),
            child: Text(
              _empty ? (_needsFormat ? '初始化并写入 UUID' : '写入 UUID') : '重新扫描',
            ),
          ),
      ],
    ),
  );
}
