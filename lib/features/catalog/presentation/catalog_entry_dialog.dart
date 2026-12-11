import 'dart:async';
import 'package:flutter/material.dart';
import '../domain/catalog_models.dart';
import '../../../../data/catalog_image_picker.dart';
import 'catalog_images.dart';

class CatalogEntryDialog extends StatefulWidget {
  const CatalogEntryDialog({
    super.key,
    required this.label,
    this.entry,
    required this.usedTags,
    this.data,
    this.pickImages,
    this.scanTag,
    this.bindTag,
    this.bindEmptyTag,
    this.listenForEmptyTag,
  });
  final String label;
  final CatalogEntry? entry;
  final Set<String> usedTags;
  final CatalogData? data;
  final Future<List<CatalogPhoto>> Function()? pickImages;
  final Future<String?> Function()? scanTag;
  final Future<String?> Function()? bindTag;
  final Future<String?> Function()? bindEmptyTag;
  final Future<void> Function(Future<void> Function() onEmpty)?
  listenForEmptyTag;
  @override
  State<CatalogEntryDialog> createState() => _CatalogEntryDialogState();
}

class _CatalogEntryDialogState extends State<CatalogEntryDialog>
    with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.entry?.name);
  late final _tag = TextEditingController(text: widget.entry?.tag);
  late String? _categoryId =
      widget.entry?.categoryId ??
      widget.data?.types
          .where((t) => t.id == widget.entry?.typeId)
          .firstOrNull
          ?.parentId;
  late String? _warehouseId = widget.entry?.warehouseId;
  late final _options = {...?widget.entry?.optionIds};
  late List<CatalogPhoto> _images = [...?widget.entry?.images];
  bool _pickingImages = false;
  String? _imageError;
  bool _scanningTag = false;
  bool _bound = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if ((widget.entry?.tag.isEmpty ?? true) &&
        widget.listenForEmptyTag != null) {
      unawaited(_listenForEmptyTag());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_scanningTag &&
        !_bound &&
        _tag.text.isEmpty &&
        widget.listenForEmptyTag != null) {
      unawaited(_listenForEmptyTag());
    }
  }

  Future<void> _listenForEmptyTag() async {
    try {
      await widget.listenForEmptyTag!(() async {
        if (!mounted || _scanningTag || _bound || _tag.text.isNotEmpty) return;
        if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
        if (widget.bindEmptyTag != null) await _bindTag(empty: true);
      });
    } catch (_) {
      // Explicit NFC controls remain available when passive listening fails.
    }
  }

  Future<void> _bindTag({bool empty = false}) async {
    setState(() => _scanningTag = true);
    try {
      final uuid = await (empty ? widget.bindEmptyTag!() : widget.bindTag!());
      if (mounted && uuid != null) {
        setState(() {
          _tag.text = uuid;
          _bound = true;
        });
      }
    } finally {
      if (mounted) setState(() => _scanningTag = false);
      if (mounted && !_bound && widget.listenForEmptyTag != null) {
        await _listenForEmptyTag();
      }
    }
  }

  Future<void> _scanTag() async {
    setState(() => _scanningTag = true);
    try {
      final uuid = await widget.scanTag!();
      if (mounted && uuid != null) setState(() => _tag.text = uuid);
    } finally {
      if (mounted) setState(() => _scanningTag = false);
    }
  }

  Future<void> _addImages() async {
    setState(() {
      _pickingImages = true;
      _imageError = null;
    });
    try {
      final images =
          await (widget.pickImages?.call() ?? CatalogImagePicker().pick());
      if (mounted) setState(() => _images = [..._images, ...images]);
    } catch (error) {
      if (mounted) setState(() => _imageError = '无法读取图片，请重新选择。');
    } finally {
      if (mounted) setState(() => _pickingImages = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _name.dispose();
    _tag.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      CatalogEntry(
        id: widget.entry?.id,
        name: _name.text.trim(),
        tag: _tag.text.trim(),
        categoryId: _categoryId,
        warehouseId: _warehouseId,
        optionIds: {..._options},
        images: [..._images],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.entry?.id == null ? '新增' : '编辑'}${widget.label}'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                maxLength: 60,
                decoration: InputDecoration(labelText: '${widget.label}名称'),
                validator: (value) =>
                    value == null || value.trim().isEmpty ? '请输入名称' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _tag,
                readOnly: _bound,
                decoration: const InputDecoration(
                  labelText: 'NFC 标签标识（可选）',
                  helperText: '可扫描标签填入 UUID；空标签可先写入再绑定。',
                  helperMaxLines: 3,
                ),
                validator: (value) =>
                    (value?.trim().isNotEmpty ?? false) &&
                        widget.usedTags.contains(value!.trim().toLowerCase())
                    ? '此标签已被物品或仓库使用'
                    : null,
              ),
              if (widget.bindTag != null && !_bound)
                FilledButton.icon(
                  onPressed: _scanningTag ? null : _bindTag,
                  icon: const Icon(Icons.nfc),
                  label: const Text('绑定 NFC'),
                ),
              if (widget.scanTag != null && widget.bindTag == null)
                TextButton.icon(
                  onPressed: _scanningTag ? null : _scanTag,
                  icon: const Icon(Icons.nfc),
                  label: const Text('扫描或初始化 NFC 标签'),
                ),
              if (widget.data != null)
                const Text('选择仓库后保存为入库或移库；选择“不在库”后保存为出库。'),
              if (widget.data case final data?) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _warehouseId ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '所在仓库'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('不在库')),
                    for (final warehouse in data.warehouses)
                      DropdownMenuItem(
                        value: warehouse.id,
                        child: Text(warehouse.name),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _warehouseId = value == '' ? null : value),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _categoryId ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '物品分类'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('未分类')),
                    for (final category in data.categories)
                      DropdownMenuItem(
                        value: category.id,
                        child: Text(category.name),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _categoryId = value == '' ? null : value;
                    final allowed = data
                        .attributesForCategory(_categoryId)
                        .expand(
                          (attribute) =>
                              attribute.options.map((option) => option.id),
                        )
                        .toSet();
                    _options.removeWhere((option) => !allowed.contains(option));
                  }),
                ),
                const SizedBox(height: 8),
                if (data.categories.isEmpty)
                  const Text('暂无分类，请先到设置 → 修改分类和标签中新增分类。'),
                const Text('切换分类会清除不适用的子标签；取消可保留原记录。'),
                for (final attribute in data.attributesForCategory(
                  _categoryId,
                )) ...[
                  const SizedBox(height: 12),
                  Text(attribute.name),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final option in attribute.options)
                        FilterChip(
                          label: Text(option.name),
                          labelStyle: attribute.textColor == null
                              ? null
                              : TextStyle(color: Color(attribute.textColor!)),
                          backgroundColor: attribute.backgroundColor == null
                              ? null
                              : Color(attribute.backgroundColor!),
                          selectedColor: attribute.backgroundColor == null
                              ? null
                              : Color(attribute.backgroundColor!),
                          checkmarkColor: attribute.textColor == null
                              ? null
                              : Color(attribute.textColor!),
                          selected: _options.contains(option.id),
                          onSelected: (selected) => setState(() {
                            if (!attribute.multiple) {
                              _options.removeAll(
                                attribute.options.map((option) => option.id),
                              );
                            }
                            if (selected) {
                              _options.add(option.id);
                            } else {
                              _options.remove(option.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ],
              ],
              CatalogImageEditor(
                images: _images,
                onChanged: (images) => setState(() => _images = images),
                onAdd: _addImages,
                busy: _pickingImages,
                error: _imageError,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _pickingImages || _scanningTag ? null : _save,
        child: const Text('保存'),
      ),
    ],
  );
}
