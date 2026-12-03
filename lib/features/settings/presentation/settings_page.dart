import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.homeName,
    required this.onRename,
    required this.onAddDemo,
  });
  final String homeName;
  final VoidCallback onRename;
  final VoidCallback onAddDemo;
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
      Text('数据与同步', style: Theme.of(context).textTheme.titleLarge),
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
