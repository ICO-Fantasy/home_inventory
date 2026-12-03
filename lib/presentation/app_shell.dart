import 'dart:async';
import 'package:flutter/material.dart';
import '../data/local/app_database.dart';
import '../data/inventory_repository.dart';
import '../data/demo_inventory.dart';
import '../features/nfc/data/nfc_service.dart';
import '../features/nfc/presentation/nfc_scan_dialog.dart';
import '../features/catalog/domain/catalog_models.dart';
import '../features/catalog/presentation/catalog_entry_dialog.dart';
import '../features/catalog/presentation/catalog_page.dart';
import '../features/catalog/presentation/catalog_entry_card.dart';
import '../features/catalog/presentation/catalog_images.dart';
import '../features/catalog/presentation/item_filters.dart';
import '../features/inventory/presentation/inventory_home_page.dart';
import '../features/settings/presentation/settings_page.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.repository, this.nfcService});
  final InventoryRepository? repository;
  final NfcService? nfcService;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _titles = ['家', '仓库', '物品', '设置'];
  late final _repository =
      widget.repository ?? InventoryRepository(AppDatabase());
  CatalogData? _data;
  List<CatalogEntry> _visibleItems = [];
  ItemFilter _filter = const ItemFilter();
  var _selectedIndex = 0;
  var _busy = false;
  String? _error;
  var _loadVersion = 0;
  late final _nfc = widget.nfcService ?? AndroidNfcService();
  bool _nfcFlow = false;

  Future<void> _scanNfc() async {
    if (_busy || _nfcFlow || _data == null) return;
    setState(() => _nfcFlow = true);
    try {
      final uuid = await scanNfcUuid(context, _nfc);
      if (!mounted || uuid == null) return;
      await _refresh();
      final match = await _repository.findNfcTag(uuid);
      if (!mounted) return;
      if (match != null) {
        await _editEntry(match.isItem, match.entry);
      } else {
        final entry = await showDialog<CatalogEntry>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('UUID 尚未绑定物品'),
            children: [
              SimpleDialogOption(
                onPressed: () =>
                    Navigator.pop(context, CatalogEntry(name: '', tag: uuid)),
                child: const Text('登记新物品'),
              ),
              for (final item in _data!.items.where((item) => item.tag.isEmpty))
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, item.withTag(uuid)),
                  child: Text('绑定已有物品：${item.name}'),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context),
                child: const Text('稍后绑定'),
              ),
            ],
          ),
        );
        if (mounted && entry != null) await _editEntry(true, entry);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error is StateError ? error.message : '扫描失败：$error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _nfcFlow = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    if (widget.repository == null) unawaited(_repository.database.close());
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      await _repository.initialize();
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = '数据库打开失败：$error');
    }
  }

  Future<void> _refresh() async {
    final version = ++_loadVersion;
    final data = await _repository.load();
    final filter = _validFilter(data);
    final ids = (await _repository.filterItems(filter)).toSet();
    if (!mounted || version != _loadVersion) return;
    setState(() {
      _data = data;
      _filter = filter;
      _visibleItems = data.items
          .where((entry) => ids.contains(entry.id))
          .toList();
    });
  }

  ItemFilter _validFilter(CatalogData data) {
    final categoryId = data.categories.any((c) => c.id == _filter.categoryId)
        ? _filter.categoryId
        : null;
    final types = data.types.where(
      (t) => categoryId == null || t.parentId == categoryId,
    );
    final typeId = types.any((t) => t.id == _filter.typeId)
        ? _filter.typeId
        : null;
    final allowed = types
        .where((t) => typeId == null || t.id == typeId)
        .expand((t) => data.attributesFor(t.id))
        .expand((a) => a.options)
        .map((o) => o.id)
        .toSet();
    return ItemFilter(
      categoryId: categoryId,
      typeId: typeId,
      warehouseId: data.warehouses.any((w) => w.id == _filter.warehouseId)
          ? _filter.warehouseId
          : null,
      options: {
        for (final entry in _filter.options.entries)
          entry.key: entry.value.intersection(allowed),
      },
    );
  }

  Future<void> _write(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error is StateError ? error.message : '保存失败：$error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editEntry(bool isItem, [CatalogEntry? current]) async {
    if (_busy) return;
    CatalogEntry? editable = current;
    if (current?.id != null) {
      setState(() => _busy = true);
      try {
        editable = current!.withImages(
          await _repository.loadImages(current.id!, isItem: isItem),
        );
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('图片读取失败，请重试')));
        }
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    if (!mounted) return;
    final data = _data!;
    final usedTags = [...data.warehouses, ...data.items]
        .where((entry) => entry.id != current?.id)
        .map((entry) => entry.tag.toLowerCase())
        .where((tag) => tag.isNotEmpty)
        .toSet();
    final result = await showDialog<CatalogEntry>(
      context: context,
      builder: (context) => CatalogEntryDialog(
        label: isItem ? '物品' : '仓库',
        entry: editable,
        usedTags: usedTags,
        data: isItem ? data : null,
        scanTag: () => scanNfcUuid(context, _nfc),
      ),
    );
    if (!mounted || result == null) return;
    await _write(() => _repository.save(result, isItem: isItem));
  }

  Future<void> _deleteEntry(bool isItem, CatalogEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('删除“${entry.name}”？'),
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
    if (!mounted || confirmed != true) return;
    await _write(() => _repository.delete(entry.id!, isItem: isItem));
  }

  Future<void> _renameHome() async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _HomeNameDialog(name: _data!.homeName),
    );
    if (!mounted || result == null) return;
    await _write(() => _repository.renameHome(result));
  }

  Future<void> _addDemo() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加测试数据'),
        content: const Text('添加 2 个仓库、7 件物品及分类属性，不会覆盖已有数据。测试数据会保存在本机，是否继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _write(() => addDemoInventory(_repository));
  }

  Future<void> _changeFilter(ItemFilter filter) async {
    setState(() => _filter = filter);
    try {
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('筛选失败：$error')));
      }
    }
  }

  String _describe(CatalogEntry entry) =>
      _data!.warehouses
          .where((warehouse) => warehouse.id == entry.warehouseId)
          .firstOrNull
          ?.name ??
      '不在库';

  String _warehouseSummary(CatalogEntry entry) =>
      '${_data!.items.where((item) => item.warehouseId == entry.id).length} 件物品';

  List<CatalogCardTag> _itemTags(CatalogEntry entry) {
    final data = _data!;
    final type = data.types
        .where((type) => type.id == entry.typeId)
        .firstOrNull;
    return [
      if (type != null) CatalogCardTag(type.name, colorIndex: 0),
      for (var index = 0; index < data.attributes.length; index++)
        for (final option in data.attributes[index].options.where(
          (option) => entry.optionIds.contains(option.id),
        ))
          CatalogCardTag(option.name, colorIndex: index + 1),
      if (entry.tag.isNotEmpty) const CatalogCardTag('NFC', colorIndex: 5),
    ];
  }

  Future<void> _viewImages(bool isItem, CatalogEntry entry) async {
    if (_busy) return;
    setState(() => _busy = true);
    List<CatalogPhoto> images;
    try {
      images = await _repository.loadImages(entry.id!, isItem: isItem);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片读取失败，请重试')));
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || images.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (context) => CatalogImageViewer(images: images),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final pages = data == null
        ? <Widget>[]
        : [
            InventoryHomePage(
              onScan: _busy || _nfcFlow ? null : _scanNfc,
              homeName: data.homeName,
              inStock: data.items
                  .where((item) => item.warehouseId != null)
                  .length,
            ),
            CatalogPage(
              label: '仓库',
              icon: Icons.warehouse_outlined,
              entries: data.warehouses,
              describe: _warehouseSummary,
              tags: (entry) => [
                if (entry.tag.isNotEmpty)
                  const CatalogCardTag('NFC', colorIndex: 5),
              ],
              onPreview: (entry) => _viewImages(false, entry),
              onAdd: () => _editEntry(false),
              onEdit: (index) => _editEntry(false, data.warehouses[index]),
              onDelete: (index) => _deleteEntry(false, data.warehouses[index]),
            ),
            CatalogPage(
              label: '物品',
              icon: Icons.inventory_2_outlined,
              entries: _visibleItems,
              emptyText: _filter.activeCount == 0 ? null : '没有符合条件的物品',
              describe: _describe,
              tags: _itemTags,
              onPreview: (entry) => _viewImages(true, entry),
              filters: ItemFilters(
                data: data,
                filter: _filter,
                onChanged: _changeFilter,
              ),
              onAdd: () => _editEntry(true),
              onEdit: (index) => _editEntry(true, _visibleItems[index]),
              onDelete: (index) => _deleteEntry(true, _visibleItems[index]),
            ),
            SettingsPage(
              homeName: data.homeName,
              onRename: _renameHome,
              onAddDemo: _addDemo,
            ),
          ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_selectedIndex]),
        actions: [
          IconButton(
            tooltip: '扫描 NFC 标签',
            onPressed: _busy || _nfcFlow || data == null ? null : _scanNfc,
            icon: const Icon(Icons.nfc),
          ),
        ],
      ),
      body: SafeArea(
        child: data == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          TextButton(onPressed: _open, child: const Text('重试')),
                        ],
                      ),
              )
            : Column(
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: _busy,
                      child: IndexedStack(
                        index: _selectedIndex,
                        children: pages,
                      ),
                    ),
                  ),
                ],
              ),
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
