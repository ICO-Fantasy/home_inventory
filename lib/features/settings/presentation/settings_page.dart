import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.homeName,
    required this.onRename,
  });

  final String homeName;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    return ListView(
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
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.storage_outlined),
                title: Text('本地数据库'),
                subtitle: Text('尚未接入；当前表单数据重启后清空。'),
              ),
              Divider(height: 1),
              ListTile(
                leading: Icon(Icons.sync),
                title: Text('网络与蓝牙同步'),
                subtitle: Text('后续支持 homeID、节点地址和同步记录设置。'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
