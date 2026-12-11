import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.homeName,
    required this.onRename,
    required this.onAddDemo,
    required this.onDeleteNfc,
    required this.onRecycleBin,
    required this.onManageTaxonomy,
  });
  final String homeName;
  final VoidCallback onRename;
  final VoidCallback onAddDemo;
  final VoidCallback onDeleteNfc;
  final VoidCallback onRecycleBin;
  final VoidCallback onManageTaxonomy;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('家庭设置', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 16),
      Card(
        child: ListTile(
          leading: const Icon(Icons.home_outlined),
          title: const Text('家庭名称'),
          subtitle: Text(homeName),
          trailing: const Icon(Icons.edit_outlined),
          onTap: onRename,
        ),
      ),
      const SizedBox(height: 24),
      Card(
        child: ListTile(
          leading: const Icon(Icons.category_outlined),
          title: const Text('修改分类和标签'),
          subtitle: const Text('新增、修改或删除分类、父标签和子标签'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onManageTaxonomy,
        ),
      ),
      Text('数据与同步', style: Theme.of(context).textTheme.titleLarge),
      Card(
        child: ListTile(
          leading: const Icon(Icons.delete_outline, color: Colors.red),
          title: const Text('删除 NFC 与数据', style: TextStyle(color: Colors.red)),
          subtitle: const Text('重置保留 UUID，或清空标签；原数据暂存回收站 24 小时。'),
          onTap: onDeleteNfc,
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.restore_from_trash_outlined),
          title: const Text('回收站'),
          subtitle: const Text('查看最近删除的数据并恢复'),
          onTap: onRecycleBin,
        ),
      ),
      const SizedBox(height: 12),
      const Card(
        child: ListTile(
          leading: Icon(Icons.storage_outlined),
          title: Text('本地数据库'),
          subtitle: Text('已启用 SQLite，仓库、物品和家庭名称会保存在本机。'),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.science_outlined),
          title: const Text('添加测试数据'),
          subtitle: const Text('添加床上用品、厨房食品和筛选属性，仅添加一次。'),
          onTap: onAddDemo,
        ),
      ),
      const Card(
        child: ListTile(
          leading: Icon(Icons.sync),
          title: Text('局域网与蓝牙同步'),
          subtitle: Text('尚未接入。'),
        ),
      ),
    ],
  );
}
