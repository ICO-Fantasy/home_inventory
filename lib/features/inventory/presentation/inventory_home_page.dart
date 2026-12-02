import 'package:flutter/material.dart';

class InventoryHomePage extends StatelessWidget {
  const InventoryHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('家庭库存')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            Text('管理家中每一件物品', style: TextStyle(fontSize: 24)),
            SizedBox(height: 8),
            Text('一个 NFC 标签对应一件物品，仓库可按需绑定标签。'),
            SizedBox(height: 24),
            Card(
              child: ListTile(
                leading: Icon(Icons.nfc),
                title: Text('先扫描物品'),
                subtitle: Text('扫描物品 → 选择出入库 → 选择仓库 → 确认登记'),
              ),
            ),
            Card(
              child: ListTile(
                leading: Icon(Icons.warehouse_outlined),
                title: Text('先扫描仓库'),
                subtitle: Text('扫描仓库 → 选择出入库 → 扫描物品 → 确认登记'),
              ),
            ),
            SizedBox(height: 24),
            Text('当前为项目初始化版本。数据库、NFC 和同步功能尚未接入。'),
          ],
        ),
      ),
    );
  }
}
