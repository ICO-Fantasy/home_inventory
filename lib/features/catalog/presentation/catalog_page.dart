import 'package:flutter/material.dart';
import '../domain/catalog_models.dart';
import 'catalog_entry_card.dart';

class CatalogPage extends StatelessWidget {
  const CatalogPage({
    super.key,
    required this.label,
    required this.icon,
    required this.entries,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    this.filters,
    this.describe,
    this.emptyText,
    this.tags,
    this.onPreview,
    this.onBind,
  });
  final String label;
  final IconData icon;
  final List<CatalogEntry> entries;
  final VoidCallback onAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;
  final Widget? filters;
  final String Function(CatalogEntry)? describe;
  final String? emptyText;
  final List<CatalogCardTag> Function(CatalogEntry)? tags;
  final ValueChanged<CatalogEntry>? onPreview;
  final ValueChanged<CatalogEntry>? onBind;

  @override
  Widget build(BuildContext context) => ListView(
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
      ?filters,
      const SizedBox(height: 20),
      if (entries.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Column(
            children: [
              Icon(icon, size: 56),
              const SizedBox(height: 12),
              Text(emptyText ?? '还没有$label'),
              const Text('可新增记录，或清除筛选条件查看。'),
            ],
          ),
        ),
      for (var index = 0; index < entries.length; index++)
        CatalogEntryCard(
          entry: entries[index],
          label: label,
          icon: icon,
          subtitle: describe?.call(entries[index]) ?? '仓库',
          tags: tags?.call(entries[index]) ?? const [],
          onEdit: () => onEdit(index),
          onDelete: () => onDelete(index),
          onBind: entries[index].tag.isEmpty && onBind != null
              ? () => onBind!(entries[index])
              : null,
          onPreview: entries[index].preview == null
              ? null
              : () => onPreview?.call(entries[index]),
        ),
      const SizedBox(height: 20),
      const Text('数据已保存至本机，重启后保留。'),
    ],
  );
}
