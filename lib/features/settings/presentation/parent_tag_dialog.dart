import 'package:flutter/material.dart';

import '../../catalog/domain/catalog_models.dart';

typedef ParentTagEdit = ({
  String name,
  bool sortEnabled,
  List<String> optionOrder,
});

class ParentTagDialog extends StatefulWidget {
  const ParentTagDialog({super.key, required this.name, this.attribute});
  final String name;
  final CatalogAttribute? attribute;

  @override
  State<ParentTagDialog> createState() => _ParentTagDialogState();
}

class _ParentTagDialogState extends State<ParentTagDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late bool _sortEnabled = widget.attribute?.sortEnabled ?? false;
  late final _options = [...?widget.attribute?.options];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _move(int index, int offset) => setState(() {
    final option = _options.removeAt(index);
    _options.insert(index + offset, option);
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.attribute == null ? '新增' : '修改'}父标签'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                maxLength: 60,
                decoration: const InputDecoration(labelText: '名称'),
                validator: (value) =>
                    value == null || value.trim().isEmpty ? '请输入名称' : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('支持排序'),
                subtitle: const Text('允许物品按本组子标签的顺序排序'),
                value: _sortEnabled,
                onChanged: (value) => setState(() => _sortEnabled = value),
              ),
              if (_sortEnabled) ...[
                const Text('用上移、下移确定子标签顺序。升序从上到下，新增子标签追加到末尾。'),
                if (_options.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('暂无子标签，添加后可在此调整顺序。'),
                  ),
                for (var index = 0; index < _options.length; index++)
                  Row(
                    key: ValueKey(_options[index].id),
                    children: [
                      Text('${index + 1}. '),
                      Expanded(child: Text(_options[index].name)),
                      IconButton(
                        tooltip: '上移${_options[index].name}',
                        onPressed: index == 0 ? null : () => _move(index, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: '下移${_options[index].name}',
                        onPressed: index == _options.length - 1
                            ? null
                            : () => _move(index, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
              ],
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
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop<ParentTagEdit>(context, (
              name: _name.text.trim(),
              sortEnabled: _sortEnabled,
              optionOrder: _options.map((o) => o.id).toList(),
            ));
          }
        },
        child: const Text('保存'),
      ),
    ],
  );
}
