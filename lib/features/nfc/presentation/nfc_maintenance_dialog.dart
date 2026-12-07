import 'dart:async';

import 'package:flutter/material.dart';

import '../../catalog/domain/catalog_models.dart';
import '../data/nfc_service.dart';

/// Physical erasure is verified before the catalog record enters the recycle bin.
class NfcMaintenanceDialog extends StatefulWidget {
  const NfcMaintenanceDialog({
    super.key,
    required this.service,
    required this.inspect,
    required this.onDelete,
  });
  final NfcService service;
  final Future<({CatalogEntry entry, bool isItem})?> Function(String uuid)
  inspect;
  final Future<void> Function(
    String uuid,
    TagDeleteMode mode,
    String expectedId,
  )
  onDelete;

  @override
  State<NfcMaintenanceDialog> createState() => _NfcMaintenanceDialogState();
}

class _NfcMaintenanceDialogState extends State<NfcMaintenanceDialog>
    with WidgetsBindingObserver {
  TagDeleteMode _mode = TagDeleteMode.reset;
  bool _busy = false;
  bool _closing = false;
  String _message = '选择模式后开始扫描。原数据将进入回收站保留 24 小时。';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_close());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!_closing) unawaited(widget.service.cancel());
    super.dispose();
  }

  Future<void> _close([bool changed = false]) async {
    if (_closing) return;
    _closing = true;
    await widget.service.cancel();
    if (!mounted) return;
    final route = ModalRoute.of(context);
    Navigator.of(context).popUntil((candidate) => candidate == route);
    if (mounted) Navigator.pop(context, changed);
  }

  Future<void> _run() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = '请贴近要处理的标签';
    });
    try {
      final uuid = await widget.service.scan();
      if (!mounted || _closing) return;
      if (uuid == null) throw StateError('标签为空，没有可删除的 UUID');
      final owner = await widget.inspect(uuid);
      if (!mounted || _closing) return;
      if (owner == null && _mode == TagDeleteMode.reset) {
        throw StateError('此 UUID 没有绑定有效记录，无需重置');
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_mode == TagDeleteMode.reset ? '确认重置' : '确认删除'),
          content: Text(
            '${owner == null ? '未绑定标签' : '${owner.isItem ? '物品' : '仓库'}：${owner.entry.name}'}\nUUID：$uuid\n\n'
            '${_mode == TagDeleteMode.reset ? '保留标签 UUID，解除绑定。' : '再次贴靠后把标签写为空。'}'
            '\n原数据进入回收站，24 小时后自动永久清理。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('确认'),
            ),
          ],
        ),
      );
      if (!mounted || _closing) return;
      if (confirmed != true) return;
      if (_mode == TagDeleteMode.erase) {
        setState(() => _message = '请移开后重新贴靠同一标签，清空并验证后再删除数据');
        final cleared = await widget.service.scan(clearUuid: uuid);
        if (!mounted || _closing) return;
        if (cleared != uuid) throw StateError('未完成标签清空，数据未删除');
      }
      if (owner != null) await widget.onDelete(uuid, _mode, owner.entry.id!);
      if (!mounted || _closing) return;
      await _close(true);
    } catch (error) {
      if (mounted && !_closing) {
        setState(
          () => _message = error is StateError ? error.message : '操作失败：$error',
        );
      }
    } finally {
      if (mounted && !_closing) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) unawaited(_close());
    },
    child: AlertDialog(
      title: const Text('删除 NFC 与数据', style: TextStyle(color: Colors.red)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<TagDeleteMode>(
              initialValue: _mode,
              items: const [
                DropdownMenuItem(
                  value: TagDeleteMode.reset,
                  child: Text('重置：保留标签 UUID'),
                ),
                DropdownMenuItem(
                  value: TagDeleteMode.erase,
                  child: Text('删除：把标签写为空'),
                ),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _mode = value!),
            ),
            const SizedBox(height: 16),
            Text(_message),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: LinearProgressIndicator(),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _close, child: const Text('取消')),
        TextButton(
          onPressed: _busy ? null : _run,
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: const Text('开始扫描'),
        ),
      ],
    ),
  );
}
