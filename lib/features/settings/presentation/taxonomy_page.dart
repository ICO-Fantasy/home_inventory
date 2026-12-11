import 'package:flutter/material.dart';

import '../../catalog/domain/catalog_models.dart';
import 'tag_colors_dialog.dart';
import 'parent_tag_dialog.dart';

class TaxonomyPage extends StatefulWidget {
  const TaxonomyPage({
    super.key,
    required this.load,
    required this.save,
    required this.impact,
    required this.delete,
    required this.saveColors,
  });

  final Future<CatalogData> Function() load;
  final Future<void> Function(
    TaxonomyKind kind,
    String name, {
    String? id,
    String? parentId,
    bool? sortEnabled,
    List<String>? optionOrder,
  })
  save;
  final Future<TaxonomyImpact> Function(TaxonomyKind kind, String id) impact;
  final Future<void> Function(TaxonomyKind kind, String id) delete;
  final Future<void> Function(
    String id, {
    required int textColor,
    required int backgroundColor,
  })
  saveColors;

  @override
  State<TaxonomyPage> createState() => _TaxonomyPageState();
}

class _TaxonomyPageState extends State<TaxonomyPage> {
  CatalogData? _data;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final data = await widget.load();
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '读取失败，请重试：$error');
    }
  }

  String _label(TaxonomyKind kind) => switch (kind) {
    TaxonomyKind.category => '分类',
    TaxonomyKind.parentTag => '父标签',
    TaxonomyKind.childTag => '子标签',
  };

  Future<void> _edit(
    TaxonomyKind kind, {
    String? id,
    String? name,
    String? parentId,
  }) async {
    if (_busy) return;
    if (kind == TaxonomyKind.parentTag) {
      final attribute = _data!.attributes.where((a) => a.id == id).firstOrNull;
      final result = await showDialog<ParentTagEdit>(
        context: context,
        builder: (_) => ParentTagDialog(name: name ?? '', attribute: attribute),
      );
      if (!mounted || result == null) return;
      await _run(
        () => widget.save(
          kind,
          result.name,
          id: id,
          parentId: parentId,
          sortEnabled: result.sortEnabled,
          optionOrder: result.optionOrder,
        ),
      );
      return;
    }
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _TaxonomyNameDialog(
        title: '${id == null ? '新增' : '修改'}${_label(kind)}',
        name: name ?? '',
      ),
    );
    if (!mounted || result == null) return;
    await _run(() => widget.save(kind, result, id: id, parentId: parentId));
  }

  Future<T?> _run<T>(Future<T> Function() action) async {
    setState(() => _busy = true);
    try {
      final result = await action();
      await _reload();
      return result;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error is StateError ? error.message : '操作失败：$error'),
          ),
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editColors(CatalogAttribute attribute) async {
    if (_busy) return;
    final result = await showDialog<({int textColor, int backgroundColor})>(
      context: context,
      builder: (_) => TagColorsDialog(
        attribute: attribute,
        colorIndex: _data!.attributes.indexOf(attribute) + 1,
      ),
    );
    if (!mounted || result == null) return;
    await _run(
      () => widget.saveColors(
        attribute.id,
        textColor: result.textColor,
        backgroundColor: result.backgroundColor,
      ),
    );
  }

  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _delete(TaxonomyKind kind, String id, String name) async {
    if (_busy) return;
    final first = await _confirm(
      '删除${_label(kind)}',
      '要删除“$name”吗？${kind == TaxonomyKind.childTag ? '' : '其下所有标签也会同步删除。'}',
      '继续',
    );
    if (!mounted || !first) return;
    final impact = await _run(() => widget.impact(kind, id));
    if (!mounted || impact == null) return;
    final confirmed = await _confirm(
      '再次确认删除',
      '将删除${_label(kind)}“$name”${impact.parents > 0 ? '、${impact.parents} 个父标签' : ''}${impact.children > 0 ? '、${impact.children} 个子标签' : ''}。\n\n'
          '将清除 ${impact.items} 件物品的相关关联（含回收站中的物品），保留物品、图片及其他信息。\n\n此操作无法撤销。',
      '确认删除',
    );
    if (mounted && confirmed) await _run(() => widget.delete(kind, id));
  }

  Widget _actions(
    TaxonomyKind kind,
    String id,
    String name, {
    String? parentId,
    VoidCallback? onColors,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (onColors != null)
        IconButton(
          tooltip: '设置标签颜色',
          icon: const Icon(Icons.palette_outlined),
          onPressed: onColors,
        ),
      IconButton(
        tooltip: '修改${_label(kind)}',
        icon: const Icon(Icons.edit_outlined),
        onPressed: () => _edit(kind, id: id, name: name, parentId: parentId),
      ),
      IconButton(
        tooltip: '删除${_label(kind)}',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _delete(kind, id, name),
      ),
    ],
  );

  Widget _category(CatalogChoice category, CatalogData data) {
    final parents = data.attributesForCategory(category.id);
    return Card(
      child: ExpansionTile(
        key: PageStorageKey('category:${category.id}'),
        title: Text(category.name),
        subtitle: Text('${parents.length} 个父标签'),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          _actions(TaxonomyKind.category, category.id, category.name),
          for (final parent in parents)
            ExpansionTile(
              key: PageStorageKey('parent:${parent.id}'),
              title: Text(parent.name),
              subtitle: Text('${parent.options.length} 个子标签'),
              children: [
                _actions(
                  TaxonomyKind.parentTag,
                  parent.id,
                  parent.name,
                  parentId: category.id,
                  onColors: () => _editColors(parent),
                ),
                for (final option in parent.options)
                  ListTile(
                    title: Align(
                      alignment: Alignment.centerLeft,
                      child: Chip(
                        label: Text(option.name),
                        labelStyle: parent.textColor == null
                            ? null
                            : TextStyle(color: Color(parent.textColor!)),
                        backgroundColor: parent.backgroundColor == null
                            ? null
                            : Color(parent.backgroundColor!),
                      ),
                    ),
                    trailing: _actions(
                      TaxonomyKind.childTag,
                      option.id,
                      option.name,
                      parentId: parent.id,
                    ),
                  ),
                TextButton.icon(
                  onPressed: () =>
                      _edit(TaxonomyKind.childTag, parentId: parent.id),
                  icon: const Icon(Icons.add),
                  label: const Text('新增子标签'),
                ),
              ],
            ),
          TextButton.icon(
            onPressed: () =>
                _edit(TaxonomyKind.parentTag, parentId: category.id),
            icon: const Icon(Icons.add),
            label: const Text('新增父标签'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('修改分类和标签')),
      body: SafeArea(
        child: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: AbsorbPointer(
                absorbing: _busy,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      '分类 → 父标签 → 子标签，例如：衣物 → 颜色 → 红色。父标签仅作分组，物品和筛选均选择子标签。',
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: data == null
                          ? null
                          : () => _edit(TaxonomyKind.category),
                      icon: const Icon(Icons.add),
                      label: const Text('新增分类'),
                    ),
                    if (_error != null) ...[
                      Text(_error!),
                      TextButton(onPressed: _reload, child: const Text('重试')),
                    ] else if (data == null)
                      const Center(child: CircularProgressIndicator())
                    else if (data.categories.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('暂无分类，请先新增分类，再添加父标签和子标签。'),
                      )
                    else
                      for (final category in data.categories)
                        _category(category, data),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaxonomyNameDialog extends StatefulWidget {
  const _TaxonomyNameDialog({required this.title, required this.name});
  final String title;
  final String name;
  @override
  State<_TaxonomyNameDialog> createState() => _TaxonomyNameDialogState();
}

class _TaxonomyNameDialogState extends State<_TaxonomyNameDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: TextFormField(
          controller: _name,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: '名称'),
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
