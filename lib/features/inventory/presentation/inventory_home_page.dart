import 'package:flutter/material.dart';

class InventoryHomePage extends StatelessWidget {
  const InventoryHomePage({
    super.key,
    required this.homeName,
    required this.inStock,
    required this.outboundCount,
    this.onScan,
    this.onWarehouseFirstScan,
  });
  final String homeName;
  final int inStock;
  final int outboundCount;
  final VoidCallback? onScan;
  final VoidCallback? onWarehouseFirstScan;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('我的家', style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      Text(homeName, style: Theme.of(context).textTheme.headlineLarge),
      const SizedBox(height: 8),
      const Text('让每一件物品都有自己的位置。'),
      const SizedBox(height: 24),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _MovementCard(
            label: '在库数',
            icon: Icons.inventory_2_outlined,
            count: '$inStock',
          ),
          _MovementCard(label: '出库数', icon: Icons.north_east, count: '$outboundCount'),
        ],
      ),
      const SizedBox(height: 12),
      const Text('在库数为当前已分配仓库的物品数。出库数需要累计流水，尚未接入，暂不统计。'),
      const SizedBox(height: 28),
      Text('登记方式', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      const Card(
        child: ListTile(
          leading: Icon(Icons.edit_outlined),
          title: Text('手动登记'),
          subtitle: Text('在物品页新增或编辑，选择仓库、分类和子标签后保存。'),
        ),
      ),
      Card(
        child: ListTile(
          leading: Icon(Icons.nfc),
          onTap: onScan,
          title: Text('NFC 登记'),
          subtitle: Text('点击扫描标签，查看物品或初始化空标签。'),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.warehouse_outlined),
          onTap: onWarehouseFirstScan,
          title: const Text('仓库优先登记'),
          subtitle: const Text('先扫描仓库标签，再扫描物品标签完成入库。'),
        ),
      ),
    ],
  );
}

class _MovementCard extends StatelessWidget {
  const _MovementCard({
    required this.label,
    required this.icon,
    required this.count,
  });
  final String label;
  final IconData icon;
  final String count;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 156,
    child: Card.filled(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon),
            const SizedBox(height: 16),
            Text(count, style: Theme.of(context).textTheme.headlineLarge),
            Text(label),
          ],
        ),
      ),
    ),
  );
}
