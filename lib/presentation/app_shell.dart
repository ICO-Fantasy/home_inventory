import 'package:flutter/material.dart';

import '../features/catalog/presentation/catalog_entry_dialog.dart';
import '../features/catalog/presentation/catalog_page.dart';
import '../features/inventory/presentation/inventory_home_page.dart';
import '../features/settings/presentation/settings_page.dart';

/// 四个菜单共享的界面预览状态，后续由业务层和本地存储替换。
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _titles = ['家', '仓库', '物品', '设置'];
  var _selectedIndex = 0;
  var _homeName = '我的家';
  final _warehouses = <CatalogEntry>[];
  final _items = <CatalogEntry>[];

  Future<void> _editEntry(
    List<CatalogEntry> entries,
    String label, [
    int? index,
  ]) async {
    final current = index == null ? null : entries[index];
    final usedTags = [..._warehouses, ..._items]
        .where((entry) => !identical(entry, current))
        .map((entry) => entry.tag)
        .where((tag) => tag.isNotEmpty)
        .toSet();
    final result = await showDialog<CatalogEntry>(
      context: context,
      builder: (context) =>
          CatalogEntryDialog(label: label, entry: current, usedTags: usedTags),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (index == null) {
        entries.add(result);
      } else {
        entries[index] = result;
      }
    });
  }

  Future<void> _deleteEntry(List<CatalogEntry> entries, int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('删除“${entries[index].name}”？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) setState(() => entries.removeAt(index));
  }

  Future<void> _renameHome() async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _HomeNameDialog(name: _homeName),
    );
    if (mounted && result != null) setState(() => _homeName = result);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      InventoryHomePage(homeName: _homeName),
      CatalogPage(
        label: '仓库',
        icon: Icons.warehouse_outlined,
        entries: _warehouses,
        onAdd: () => _editEntry(_warehouses, '仓库'),
        onEdit: (index) => _editEntry(_warehouses, '仓库', index),
        onDelete: (index) => _deleteEntry(_warehouses, index),
      ),
      CatalogPage(
        label: '物品',
        icon: Icons.inventory_2_outlined,
        entries: _items,
        onAdd: () => _editEntry(_items, '物品'),
        onEdit: (index) => _editEntry(_items, '物品', index),
        onDelete: (index) => _deleteEntry(_items, index),
      ),
      SettingsPage(homeName: _homeName, onRename: _renameHome),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_selectedIndex])),
      body: SafeArea(
        child: IndexedStack(index: _selectedIndex, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '家',
          ),
          NavigationDestination(
            icon: Icon(Icons.warehouse_outlined),
            selectedIcon: Icon(Icons.warehouse),
            label: '仓库',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: '物品',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }
}

class _HomeNameDialog extends StatefulWidget {
  const _HomeNameDialog({required this.name});
  final String name;

  @override
  State<_HomeNameDialog> createState() => _HomeNameDialogState();
}

class _HomeNameDialogState extends State<_HomeNameDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('家庭名称'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: TextFormField(
            controller: _name,
            autofocus: true,
            maxLength: 60,
            decoration: const InputDecoration(labelText: '家庭名称'),
            validator: (value) =>
                value == null || value.trim().isEmpty ? '请输入名称' : null,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, _name.text.trim());
            }
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}
