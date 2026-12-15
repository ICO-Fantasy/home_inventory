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
import '../features/settings/presentation/taxonomy_page.dart';
import '../features/settings/presentation/recycle_bin_dialog.dart';
import '../features/nfc/presentation/nfc_maintenance_dialog.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.repository, this.nfcService});
  final InventoryRepository? repository;
  final NfcService? nfcService;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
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
  bool _listening = false;
  bool _foreground = true;
  bool _binding = false;
  int _listenerVersion = 0;
  int _outboundCount = 0;
  String _nfcStatus = 'NFC 正在准备';

  Future<void> _startListening() async {
    if (!mounted || !_foreground || _data == null || _nfcFlow || _listening) {
      return;
    }
    final version = ++_listenerVersion;
    try {
      await _nfc.listen(onTag: _onForegroundTag, onError: _onForegroundError);
      if (!mounted || !_foreground || version != _listenerVersion) return;
      setState(() {
        _listening = true;
        _nfcStatus = 'NFC 已就绪，贴近标签即可读取';
      });
    } catch (error) {
      if (mounted && version == _listenerVersion) {
        setState(() {
          _listening = false;
          _nfcStatus = error is StateError ? error.message : 'NFC 监听失败，请重试';
        });
      }
    }
  }

  Future<void> _pauseListening({bool releaseSession = false}) async {
    _listenerVersion++;
    _listening = false;
    if (releaseSession) await _nfc.cancel();
  }

  bool get _canPresentTag =>
      mounted &&
      _foreground &&
      !_busy &&
      !_nfcFlow &&
      (ModalRoute.of(context)?.isCurrent ?? false);

  Future<void> _onForegroundTag(String? uuid) async {
    if (!_canPresentTag) return;
    setState(() => _nfcFlow = true);
    try {
      if (uuid == null) {
        await _pauseListening();
        if (!mounted || !_foreground) return;
        uuid = await scanNfcUuid(context, _nfc, initialEmpty: true);
      }
      if (mounted && _foreground && uuid != null) await _presentUuid(uuid);
    } catch (error) {
      _showNfcError(error);
    } finally {
      if (mounted) {
        setState(() => _nfcFlow = false);
        await _startListening();
      }
    }
  }

  Future<void> _onForegroundError(Object error) async {
    if (!_canPresentTag) return;
    if (error is NfcNeedsFormatting) {
      setState(() => _nfcFlow = true);
      try {
        await _pauseListening();
        if (!mounted || !_foreground) return;
        final uuid = await scanNfcUuid(context, _nfc, initialNeedsFormat: true);
        if (mounted && _foreground && uuid != null) await _presentUuid(uuid);
      } catch (error) {
        _showNfcError(error);
      } finally {
        if (mounted) {
          setState(() => _nfcFlow = false);
          await _startListening();
        }
      }
    } else if (error is NfcUndefinedContent) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('未定义标签'),
          content: SingleChildScrollView(child: SelectableText(error.content)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } else {
      _showNfcError(error);
    }
  }

  void _showNfcError(Object error) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is StateError ? error.message : 'NFC 操作失败：$error',
          ),
        ),
      );
    }
  }

  Future<void> _scanNfc() async {
    if (_busy || _nfcFlow || _data == null) return;
    setState(() => _nfcFlow = true);
    try {
      await _pauseListening();
      if (!mounted || !_foreground) return;
      String? overwrittenUuid;
      final uuid = await scanNfcUuid(
        context,
        _nfc,
        authorizeWrite: (content) async {
          overwrittenUuid = content?.uuid;
          return true;
        },
        onVerified: (uuid) async {
          if (overwrittenUuid != null && overwrittenUuid != uuid) {
            await _repository.releaseNfcTag(overwrittenUuid!);
          }
          overwrittenUuid = null;
          await _refresh();
        },
      );
      if (!mounted || uuid == null) return;
      await _presentUuid(uuid);
    } catch (error) {
      _showNfcError(error);
    } finally {
      if (mounted) {
        setState(() => _nfcFlow = false);
        await _startListening();
      }
    }
  }

  Future<void> _scanWarehouseFirst() async {
    if (_busy || _nfcFlow || _data == null) return;
    setState(() => _nfcFlow = true);
    try {
      await _pauseListening();
      if (!mounted || !_foreground) return;
      final warehouseUuid = await scanNfcUuid(context, _nfc);
      if (!mounted || warehouseUuid == null) return;
      final warehouse = await _repository.findNfcTag(warehouseUuid);
      if (!mounted || warehouse == null || warehouse.isItem) {
        throw StateError('请先扫描已登记的仓库标签');
      }
      final itemUuid = await scanNfcUuid(context, _nfc);
      if (!mounted || itemUuid == null) return;
      final item = await _repository.findNfcTag(itemUuid);
      if (!mounted || item == null || !item.isItem) {
        throw StateError('请扫描已登记的物品标签');
      }
      await _editEntry(
        true,
        CatalogEntry(
          id: item.entry.id,
          name: item.entry.name,
          tag: item.entry.tag,
          typeId: item.entry.typeId,
          categoryId: item.entry.categoryId,
          warehouseId: warehouse.entry.id,
          optionIds: item.entry.optionIds,
          images: item.entry.images,
          previewImage: item.entry.previewImage,
        ),
      );
    } catch (error) {
      _showNfcError(error);
    } finally {
      if (mounted) {
        setState(() => _nfcFlow = false);
        await _startListening();
      }
    }
  }

  Future<void> _presentUuid(String uuid) async {
    await _refresh();
    final match = await _repository.findNfcTag(uuid);
    if (!mounted || !_foreground) return;
    if (match != null) {
      await _editEntry(match.isItem, match.entry);
    } else {
      final selection = await showDialog<({bool isItem, CatalogEntry entry})>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('未定义标签'),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText('UUID：$uuid\n尚未定义为物品或仓库'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, (
                isItem: true,
                entry: CatalogEntry(name: '', tag: uuid),
              )),
              child: const Text('登记新物品'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, (
                isItem: false,
                entry: CatalogEntry(name: '', tag: uuid),
              )),
              child: const Text('登记新仓库'),
            ),
            for (final item in _data!.items.where((item) => item.tag.isEmpty))
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, (
                  isItem: true,
                  entry: item.withTag(uuid),
                )),
                child: Text('绑定已有物品：${item.name}'),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context),
              child: const Text('稍后绑定'),
            ),
          ],
        ),
      );
      if (mounted && selection != null) {
        await _editEntry(selection.isItem, selection.entry);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(_startListening());
      if (_data != null) unawaited(_cleanupRecycleBin());
    } else {
      unawaited(_pauseListening(releaseSession: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_pauseListening(releaseSession: true));
    if (widget.repository == null) unawaited(_repository.database.close());
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      await _repository.initialize();
      await _refresh();
      await _startListening();
    } catch (error) {
      if (mounted) setState(() => _error = '数据库打开失败：$error');
    }
  }

  Future<void> _refresh() async {
    final version = ++_loadVersion;
    final data = await _repository.load();
    final outboundCount = await _repository.countOutboundMovements();
    final filter = _validFilter(data);
    final ids = (await _repository.filterItems(filter)).toSet();
    if (!mounted || version != _loadVersion) return;
    setState(() {
      _data = data;
      _outboundCount = outboundCount;
      _filter = filter;
      _visibleItems = data.items
          .where((entry) => ids.contains(entry.id))
          .toList();
    });
  }

  Future<void> _cleanupRecycleBin() async {
    try {
      await _repository.purgeExpired();
      if (mounted) await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('回收站自动清理失败：$error')));
      }
    }
  }

  Future<void> _manageNfcTags() async {
    if (_busy || _nfcFlow) return;
    setState(() => _nfcFlow = true);
    await _pauseListening();
    try {
      if (!mounted || !_foreground) return;
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => NfcMaintenanceDialog(
          service: _nfc,
          inspect: (uuid) async {
            final owner = await _repository.findNfcTag(uuid);
            if (owner != null && !owner.isItem) {
              final data = await _repository.load();
              if (data.items.any(
                (item) => item.warehouseId == owner.entry.id,
              )) {
                throw StateError('仓库中还有物品，请先移出，标签和数据均未修改');
              }
            }
            return owner;
          },
          onDelete: (uuid, mode, expectedId) async {
            final owner = await _repository.findNfcTag(uuid);
            if (owner == null || owner.entry.id != expectedId) {
              throw StateError('绑定关系已变化，请重新核对。若标签已清空，数据仍保留。');
            }
            await _repository.delete(
              expectedId,
              isItem: owner.isItem,
              mode: mode.name,
            );
            await _refresh();
          },
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _nfcFlow = false);
        await _startListening();
      }
    }
  }

  Future<void> _openRecycleBin() async {
    if (_busy || _nfcFlow) return;
    await showDialog<void>(
      context: context,
      builder: (_) => RecycleBinDialog(
        loadEntries: _repository.loadRecycleBin,
        restore: (entry) async {
          final bound = await _repository.restore(entry);
          await _refresh();
          return bound;
        },
      ),
    );
    if (mounted) await _refresh();
  }

  ItemFilter _validFilter(CatalogData data) {
    final categoryId = data.categories.any((c) => c.id == _filter.categoryId)
        ? _filter.categoryId
        : null;
    final attributes = data.attributes.where(
      (a) => categoryId == null || a.categoryId == categoryId,
    );
    return ItemFilter(
      unboundNfcOnly: _filter.unboundNfcOnly,
      categoryId: categoryId,
      warehouseId: data.warehouses.any((w) => w.id == _filter.warehouseId)
          ? _filter.warehouseId
          : null,
      options: {
        for (final attribute in attributes)
          if (_filter.options.containsKey(attribute.id))
            attribute.id: _filter.options[attribute.id]!.intersection(
              attribute.options.map((o) => o.id).toSet(),
            ),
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
    await _pauseListening();
    if (!mounted) return;
    final result = await showDialog<CatalogEntry>(
      context: context,
      builder: (context) => CatalogEntryDialog(
        label: isItem ? '物品' : '仓库',
        entry: editable,
        usedTags: usedTags,
        data: isItem ? data : null,
        scanTag: _scanForEntry,
        bindTag: current?.id != null && current!.tag.isEmpty
            ? () => _bindEntry(current, isItem: isItem)
            : null,
        bindEmptyTag: current?.id != null && current!.tag.isEmpty
            ? () => _bindEntry(current, isItem: isItem, initialEmpty: true)
            : null,
        listenForEmptyTag: current?.id != null && current!.tag.isEmpty
            ? (onEmpty) async {
                await _pauseListening();
                if (!mounted || !_foreground) return;
                await _nfc.listen(
                  onTag: (uuid) async {
                    if (uuid == null && mounted && _foreground) await onEmpty();
                  },
                  onError: (error) async => _showNfcError(error),
                );
              }
            : null,
      ),
    );
    if (mounted && result != null) {
      await _write(() => _repository.save(result, isItem: isItem));
    }
    await _startListening();
  }

  Future<String?> _scanForEntry() async {
    await _pauseListening();
    try {
      if (!mounted || !_foreground) return null;
      return await scanNfcUuid(context, _nfc);
    } finally {
      await _startListening();
    }
  }

  Future<String?> _bindEntry(
    CatalogEntry entry, {
    required bool isItem,
    bool initialEmpty = false,
  }) async {
    if (_binding || _busy || entry.id == null) return null;
    _binding = true;
    ({CatalogEntry entry, bool isItem})? previous;
    try {
      await _pauseListening();
      final collision = await _repository.findNfcTag(entry.id!);
      if (collision != null &&
          (collision.entry.id != entry.id || collision.isItem != isItem)) {
        throw StateError('当前记录的 UUID 被其他记录占用，请先处理该绑定');
      }
      if (!mounted || !_foreground) return null;
      final uuid = await scanNfcUuid(
        context,
        _nfc,
        targetUuid: entry.id,
        initialEmpty: initialEmpty,
        authorizeWrite: (content) async {
          previous = null;
          if (content == null) return true;
          final owner = content.uuid == null
              ? null
              : await _repository.findNfcTag(content.uuid!);
          if (content.uuid == entry.id &&
              (owner == null ||
                  owner.entry.id == entry.id && owner.isItem == isItem)) {
            return true;
          }
          if (!mounted || !_foreground) return false;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('确认覆盖 NFC 标签'),
              content: SingleChildScrollView(
                child: Text(
                  owner == null
                      ? '标签已有内容：\n${content.text}\n\n是否覆盖并绑定到“${entry.name}”？'
                      : '此标签已绑定${owner.isItem ? '物品' : '仓库'}“${owner.entry.name}”。\n\n覆盖后将解除原绑定，改为绑定“${entry.name}”。',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('确认覆盖'),
                ),
              ],
            ),
          );
          if (confirmed == true) previous = owner;
          return confirmed == true;
        },
      );
      if (!mounted || !_foreground || uuid == null) return null;
      if (uuid != entry.id!.toLowerCase()) {
        throw StateError('验证的 UUID 与当前记录不一致，未保存绑定');
      }
      await _repository.bindNfcTag(
        entry.id!,
        isItem: isItem,
        replace: previous,
      );
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('NFC 绑定成功')));
      }
      return uuid;
    } catch (error) {
      _showNfcError(error);
      return null;
    } finally {
      _binding = false;
      await _startListening();
    }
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

  Future<void> _openTaxonomy() async {
    if (_busy || _nfcFlow) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TaxonomyPage(
          load: _repository.load,
          save: _repository.saveTaxonomy,
          impact: _repository.taxonomyImpact,
          saveColors: _repository.saveTagColors,
          delete: _repository.deleteTaxonomy,
        ),
      ),
    );
    if (mounted) await _refresh();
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
    final category = data.categories
        .where((category) => category.id == entry.categoryId)
        .firstOrNull;
    return [
      if (category != null) CatalogCardTag(category.name, colorIndex: 0),
      for (var index = 0; index < data.attributes.length; index++)
        for (final option in data.attributes[index].options.where(
          (option) => entry.optionIds.contains(option.id),
        ))
          CatalogCardTag(
            option.name,
            colorIndex: index + 1,
            textColor: data.attributes[index].textColor,
            backgroundColor: data.attributes[index].backgroundColor,
          ),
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
              outboundCount: _outboundCount,
              onWarehouseFirstScan: _nfcFlow ? null : _scanWarehouseFirst,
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
              onBind: (entry) => _bindEntry(entry, isItem: false),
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
              onBind: (entry) => _bindEntry(entry, isItem: true),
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
              onDeleteNfc: _manageNfcTags,
              onRecycleBin: _openRecycleBin,
              onManageTaxonomy: _openTaxonomy,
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
                  ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.nfc,
                      color: _listening
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    title: Text(_nfcStatus),
                    trailing: _listening
                        ? null
                        : TextButton(
                            onPressed: _startListening,
                            child: const Text('重试 NFC'),
                          ),
                  ),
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
