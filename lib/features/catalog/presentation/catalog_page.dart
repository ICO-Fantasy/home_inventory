import 'package:flutter/material.dart';

/// GUI 预览数据，仅在本次运行中保留，不代表已持久化的库存实体。
class CatalogEntry {
  const CatalogEntry({required this.name, this.tag = ''});

  final String name;
  final String tag;
}

class CatalogPage extends StatelessWidget {
  const CatalogPage({
    super.key,
    required this.label,
    required this.icon,
    required this.entries,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final String label;
  final IconData icon;
  final List<CatalogEntry> entries;
  final VoidCallback onAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('$label管理', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text('共 ${entries.length} 个$label'),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: Text('新增$label'),
          ),
        ),
        const SizedBox(height: 20),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: 56,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text('还没有$label'),
                const SizedBox(height: 8),
                Text('点击“新增$label”开始整理。'),
              ],
            ),
          ),
        for (var index = 0; index < entries.length; index++)
          Card(
            child: ListTile(
              leading: Icon(icon),
              title: Text(entries[index].name),
              subtitle: Text(
                entries[index].tag.isEmpty
                    ? '未绑定 NFC 标签'
                    : 'NFC：${entries[index].tag}',
              ),
              onTap: () => onEdit(index),
              trailing: PopupMenuButton<String>(
                tooltip: '$label操作',
                onSelected: (value) =>
                    value == 'edit' ? onEdit(index) : onDelete(index),
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'edit', child: Text('编辑')),
                  PopupMenuItem(value: 'delete', child: Text('删除')),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        const Text('界面预览：数据仅在本次运行中保留，重启后清空。'),
      ],
    );
  }
}
