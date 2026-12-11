import 'package:flutter/material.dart';
import '../domain/catalog_models.dart';

class ItemFilters extends StatelessWidget {
  const ItemFilters({
    super.key,
    required this.data,
    required this.filter,
    required this.onChanged,
  });
  final CatalogData data;
  final ItemFilter filter;
  final ValueChanged<ItemFilter> onChanged;

  Widget _select(
    String label,
    String? value,
    List<CatalogChoice> choices,
    ValueChanged<String?> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label:$value'),
    initialValue: value ?? '',
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      const DropdownMenuItem(value: '', child: Text('全部')),
      for (final choice in choices)
        DropdownMenuItem(value: choice.id, child: Text(choice.name)),
    ],
    onChanged: (value) => change(value == '' ? null : value),
  );

  @override
  Widget build(BuildContext context) {
    final attributes = data.attributes.where(
      (a) => filter.categoryId == null || a.categoryId == filter.categoryId,
    );
    return ExpansionTile(
      title: const Text('筛选物品'),
      subtitle: filter.activeCount == 0
          ? null
          : Text('已启用 ${filter.activeCount} 项条件'),
      initiallyExpanded: false,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      children: [
        FilterChip(
          label: const Text('未绑定 NFC'),
          selected: filter.unboundNfcOnly,
          onSelected: (selected) => onChanged(
            ItemFilter(
              categoryId: filter.categoryId,
              typeId: filter.typeId,
              warehouseId: filter.warehouseId,
              options: filter.options,
              unboundNfcOnly: selected,
            ),
          ),
        ),
        _select(
          '筛选仓库',
          filter.warehouseId,
          data.warehouses
              .map((entry) => CatalogChoice(entry.id!, entry.name))
              .toList(),
          (value) => onChanged(
            ItemFilter(
              unboundNfcOnly: filter.unboundNfcOnly,
              categoryId: filter.categoryId,
              typeId: filter.typeId,
              warehouseId: value,
              options: filter.options,
            ),
          ),
        ),
        _select(
          '筛选分类',
          filter.categoryId,
          data.categories,
          (value) => onChanged(
            ItemFilter(
              unboundNfcOnly: filter.unboundNfcOnly,
              categoryId: value,
              warehouseId: filter.warehouseId,
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('父标签仅作分组。同组子标签满足任一项，不同组同时满足。'),
        for (final attribute in attributes)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${data.categories.where((c) => c.id == attribute.categoryId).firstOrNull?.name ?? ''} / ${attribute.name}',
                ),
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
                        selected:
                            filter.options[attribute.id]?.contains(option.id) ??
                            false,
                        onSelected: (selected) {
                          final options = {
                            for (final entry in filter.options.entries)
                              entry.key: {...entry.value},
                          };
                          final values = options.putIfAbsent(
                            attribute.id,
                            () => <String>{},
                          );
                          if (selected) {
                            values.add(option.id);
                          } else {
                            values.remove(option.id);
                          }
                          onChanged(
                            ItemFilter(
                              unboundNfcOnly: filter.unboundNfcOnly,
                              categoryId: filter.categoryId,
                              typeId: filter.typeId,
                              warehouseId: filter.warehouseId,
                              options: options,
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        TextButton(
          onPressed: () => onChanged(const ItemFilter()),
          child: const Text('清除筛选'),
        ),
      ],
    );
  }
}
