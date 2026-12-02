import 'package:flutter/material.dart';

class InventoryHomePage extends StatelessWidget {
  const InventoryHomePage({super.key, required this.homeName});

  final String homeName;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('我的家', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        Text(homeName, style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 8),
        const Text('让每一件物品，都有自己的位置。'),
        const SizedBox(height: 24),
        const Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _MovementCard(label: '在库数', icon: Icons.inventory_2_outlined),
            _MovementCard(label: '出库数', icon: Icons.north_east),
          ],
        ),
        const SizedBox(height: 12),
        const Text('在库数为当前在库物品数，出库数为累计出库次数。登记功能尚未接入，当前均为 0。'),
        const SizedBox(height: 28),
        Text('登记方式', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.nfc),
            title: Text('先扫描物品'),
            subtitle: Text('扫描物品 → 选择出入库 → 选择仓库 → 确认登记'),
          ),
        ),
        const Card(
          child: ListTile(
            leading: Icon(Icons.warehouse_outlined),
            title: Text('先扫描仓库'),
            subtitle: Text('扫描仓库 → 选择出入库 → 扫描物品 → 确认登记'),
          ),
        ),
        const SizedBox(height: 12),
        const Text('NFC 扫描将在后续版本开放。'),
      ],
    );
  }
}

class _MovementCard extends StatelessWidget {
  const _MovementCard({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 156,
      child: Card.filled(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon),
              const SizedBox(height: 16),
              Text('0', style: Theme.of(context).textTheme.headlineLarge),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}
