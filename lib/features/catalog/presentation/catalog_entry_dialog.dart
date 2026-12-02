import 'package:flutter/material.dart';

import 'catalog_page.dart';

class CatalogEntryDialog extends StatefulWidget {
  const CatalogEntryDialog({
    super.key,
    required this.label,
    this.entry,
    required this.usedTags,
  });

  final String label;
  final CatalogEntry? entry;
  final Set<String> usedTags;

  @override
  State<CatalogEntryDialog> createState() => _CatalogEntryDialogState();
}

class _CatalogEntryDialogState extends State<CatalogEntryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.entry?.name);
  late final _tag = TextEditingController(text: widget.entry?.tag);

  @override
  void dispose() {
    _name.dispose();
    _tag.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      CatalogEntry(name: _name.text.trim(), tag: _tag.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.entry == null ? '新增' : '编辑'}${widget.label}'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                decoration: const InputDecoration(
                  labelText: 'NFC 标签标识（可选）',
                  helperText: '暂支持手动填写，扫描绑定尚未接入。',
                  helperMaxLines: 3,
                ),
                validator: (value) {
                  final tag = value?.trim() ?? '';
                  return tag.isNotEmpty && widget.usedTags.contains(tag)
                      ? '此标签已被物品或仓库使用'
                      : null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}
