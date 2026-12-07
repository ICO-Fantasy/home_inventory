import 'dart:async';

import 'package:flutter/material.dart';

import '../../catalog/domain/catalog_models.dart';

class RecycleBinDialog extends StatefulWidget {
  const RecycleBinDialog({
    super.key,
    required this.loadEntries,
    required this.restore,
  });
  final Future<List<RecycleEntry>> Function() loadEntries;
  final Future<bool> Function(RecycleEntry entry) restore;

  @override
  State<RecycleBinDialog> createState() => _RecycleBinDialogState();
}

class _RecycleBinDialogState extends State<RecycleBinDialog> {
  List<RecycleEntry>? _entries;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final entries = await widget.loadEntries();
      if (!mounted) return;
      setState(() => _entries = entries);
    } catch (error) {
      if (mounted) setState(() => _message = '回收站加载失败：$error');
    }
  }

  Future<void> _restore(RecycleEntry entry) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bound = await widget.restore(entry);
      if (!mounted) return;
      setState(
        () => _message = bound
            ? '已恢复 ${entry.entry.name}'
            : '已恢复 ${entry.entry.name}，当前未绑定 NFC',
      );
      await _load();
    } catch (error) {
      if (mounted) {
        setState(
          () => _message = error is StateError ? error.message : '恢复失败：$error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('回收站'),
    content: SizedBox(
      width: 460,
      height: MediaQuery.sizeOf(context).height * 0.55,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('保留 24 小时；原 UUID 绑定新数据后，旧数据立即永久清理。'),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_message!),
            ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _entries == null
                ? const Center(child: CircularProgressIndicator())
                : _entries!.isEmpty
                ? const Center(child: Text('回收站为空'))
                : ListView(
                    children: [
                      for (final deleted in _entries!)
                        ListTile(
                          title: Text(
                            '${deleted.isItem ? '物品' : '仓库'}：${deleted.entry.name}',
                          ),
                          subtitle: Text(
                            '原 UUID：${deleted.oldUuid ?? '未绑定'}\n'
                            '删除：${deleted.deletedAt.toLocal().toString().split('.').first}\n'
                            '到期：${deleted.expiresAt.toLocal().toString().split('.').first}',
                          ),
                          isThreeLine: true,
                          trailing: TextButton(
                            onPressed: _busy ? null : () => _restore(deleted),
                            child: const Text('恢复'),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  );
}
