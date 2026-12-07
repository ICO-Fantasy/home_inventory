import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../features/catalog/domain/catalog_models.dart';
import 'local/app_database.dart' hide RecycleEntry;

class InventoryRepository {
  InventoryRepository(this.database, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final AppDatabase database;
  final DateTime Function() _clock;
  static const recycleRetention = Duration(hours: 24);
  final _uuid = const Uuid();
  late String homeId;

  Future<void> initialize() async {
    await database.transaction(() async {
      await database.customStatement(
        'INSERT OR IGNORE INTO local_settings VALUES (?, ?)',
        ['home_id', _uuid.v4()],
      );
      await database.customStatement(
        'INSERT OR IGNORE INTO local_settings VALUES (?, ?)',
        ['home_name', '我的家'],
      );
      final row = await database
          .customSelect(
            "SELECT value FROM local_settings WHERE key = 'home_id'",
          )
          .getSingle();
      homeId = row.read<String>('value');
    });
    await purgeExpired();
  }

  Future<List<QueryRow>> _select(String sql, [List<String> args = const []]) =>
      database
          .customSelect(sql, variables: args.map(Variable.new).toList())
          .get();

  Future<List<QueryRow>> _active(String table) => _select(
    'SELECT * FROM $table WHERE home_id = ? AND deleted_at IS NULL ORDER BY created_at, id',
    [homeId],
  );

  Future<CatalogData> load() async {
    final warehouses = await _active('warehouses');
    final items = await _active('items');
    final categories = await _active('categories');
    final types = await _active('item_types');
    final attributes = await _active('attribute_definitions');
    final options = await _active('attribute_options');
    final values = await _select(
      'SELECT * FROM item_attribute_values WHERE home_id = ?',
      [homeId],
    );
    final links = await _select(
      'SELECT * FROM type_attributes WHERE home_id = ?',
      [homeId],
    );
    final home = await _select(
      "SELECT value FROM local_settings WHERE key = 'home_name'",
    );
    final previews = await _select(
      'SELECT * FROM catalog_images WHERE home_id = ? AND position = 0',
      [homeId],
    );
    return CatalogData(
      homeName: home.single.read<String>('value'),
      warehouses: warehouses
          .map((row) => _entry(row, previews: previews))
          .toList(),
      items: items
          .map((row) => _entry(row, values: values, previews: previews))
          .toList(),
      categories: categories
          .map((row) => CatalogChoice(row.read('id'), row.read('name')))
          .toList(),
      types: types
          .map(
            (row) => CatalogChoice(
              row.read('id'),
              row.read('name'),
              parentId: row.read('category_id'),
            ),
          )
          .toList(),
      attributes: attributes
          .map(
            (row) => CatalogAttribute(
              row.read('id'),
              row.read('name'),
              row.read<String>('selection_mode') == 'multiple',
              options
                  .where(
                    (option) =>
                        option.read<String>('attribute_id') ==
                        row.read<String>('id'),
                  )
                  .map(
                    (option) =>
                        CatalogChoice(option.read('id'), option.read('value')),
                  )
                  .toList(),
            ),
          )
          .toList(),
      typeAttributes: {
        for (final type in types)
          type.read<String>('id'): links
              .where(
                (link) =>
                    link.read<String>('type_id') == type.read<String>('id'),
              )
              .map((link) => link.read<String>('attribute_id'))
              .toSet(),
      },
    );
  }

  CatalogEntry _entry(
    QueryRow row, {
    List<QueryRow>? values,
    required List<QueryRow> previews,
  }) => CatalogEntry(
    id: row.read('id'),
    name: row.read('name'),
    tag: row.readNullable<String>('nfc_tag_id') ?? '',
    typeId: values == null ? null : row.readNullable('type_id'),
    warehouseId: values == null ? null : row.readNullable('warehouse_id'),
    optionIds:
        values
            ?.where(
              (value) =>
                  value.read<String>('item_id') == row.read<String>('id'),
            )
            .map((value) => value.read<String>('option_id'))
            .toSet() ??
        {},
    previewImage: previews
        .where(
          (image) =>
              image.readNullable<String>(
                values == null ? 'warehouse_id' : 'item_id',
              ) ==
              row.read<String>('id'),
        )
        .map(_image)
        .firstOrNull,
  );

  CatalogPhoto _image(QueryRow row) =>
      CatalogPhoto(id: row.read('id'), bytes: row.read('bytes'));

  Future<List<CatalogPhoto>> loadImages(
    String id, {
    required bool isItem,
  }) async {
    final rows = await _select(
      'SELECT * FROM catalog_images WHERE home_id = ? AND ${isItem ? 'item_id' : 'warehouse_id'} = ? ORDER BY position',
      [homeId, id],
    );
    return rows.map(_image).toList();
  }

  Future<void> _saveImages(
    String id,
    List<CatalogPhoto> images, {
    required bool isItem,
  }) async {
    if (images.map((image) => image.id).toSet().length != images.length ||
        images.any((image) => image.bytes.isEmpty)) {
      throw StateError('图片数据无效，请重新选择');
    }
    final column = isItem ? 'item_id' : 'warehouse_id';
    await database.customStatement(
      'DELETE FROM catalog_images WHERE home_id = ? AND $column = ?',
      [homeId, id],
    );
    for (var position = 0; position < images.length; position++) {
      final image = images[position];
      await database.customStatement(
        'INSERT INTO catalog_images (id, home_id, $column, position, bytes) VALUES (?, ?, ?, ?, ?)',
        [image.id, homeId, id, position, image.bytes],
      );
    }
  }

  Future<List<String>> filterItems(ItemFilter filter) async {
    final conditions = <String>['i.home_id = ?', 'i.deleted_at IS NULL'];
    final args = <String>[homeId];
    if (filter.unboundNfcOnly) {
      conditions.add("(i.nfc_tag_id IS NULL OR trim(i.nfc_tag_id) = '')");
    }
    if (filter.categoryId != null) {
      conditions.add('t.category_id = ?');
      args.add(filter.categoryId!);
    }
    if (filter.typeId != null) {
      conditions.add('i.type_id = ?');
      args.add(filter.typeId!);
    }
    if (filter.warehouseId != null) {
      conditions.add('i.warehouse_id = ?');
      args.add(filter.warehouseId!);
    }
    for (final entry in filter.options.entries.where(
      (entry) => entry.value.isNotEmpty,
    )) {
      conditions.add(
        'EXISTS (SELECT 1 FROM item_attribute_values v WHERE v.item_id = i.id AND v.attribute_id = ? AND v.option_id IN (${List.filled(entry.value.length, '?').join(',')}))',
      );
      args.addAll([entry.key, ...entry.value]);
    }
    final rows = await _select(
      'SELECT i.id FROM items i LEFT JOIN item_types t ON t.id = i.type_id WHERE ${conditions.join(' AND ')} ORDER BY i.created_at, i.id',
      args,
    );
    return rows.map((row) => row.read<String>('id')).toList();
  }

  Future<void> renameHome(String name) => database.customStatement(
    "UPDATE local_settings SET value = ? WHERE key = 'home_name'",
    [name.trim()],
  );

  Future<({CatalogEntry entry, bool isItem})?> findNfcTag(String uuid) async {
    final data = await load();
    for (final entry in data.items) {
      if (entry.tag.toLowerCase() == uuid.toLowerCase()) {
        return (entry: entry, isItem: true);
      }
    }
    for (final entry in data.warehouses) {
      if (entry.tag.toLowerCase() == uuid.toLowerCase()) {
        return (entry: entry, isItem: false);
      }
    }
    return null;
  }

  /// Release the old association only after an overwritten tag is verified.
  Future<void> releaseNfcTag(String uuid) => database.transaction(() async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (final table in ['items', 'warehouses']) {
      await database.customStatement(
        'UPDATE $table SET nfc_tag_id = NULL, updated_at = ? '
        'WHERE home_id = ? AND lower(nfc_tag_id) = lower(?) AND deleted_at IS NULL',
        [now, homeId, uuid],
      );
    }
  });

  /// Only NFC association changes; concurrent catalog edits and images survive.
  Future<void> bindNfcTag(
    String id, {
    required bool isItem,
    ({CatalogEntry entry, bool isItem})? replace,
  }) => database.transaction(() async {
    final table = isItem ? 'items' : 'warehouses';
    final rows = await _select(
      'SELECT nfc_tag_id FROM $table WHERE id = ? AND home_id = ? AND deleted_at IS NULL',
      [id, homeId],
    );
    if (rows.isEmpty) throw StateError('记录已不存在，请刷新');
    final current = rows.single.readNullable<String>('nfc_tag_id');
    if (current != null && current.toLowerCase() != id.toLowerCase()) {
      throw StateError('此记录已绑定其他 NFC 标签，请刷新');
    }
    final duplicate = await findNfcTag(id);
    if (duplicate != null &&
        (duplicate.entry.id != id || duplicate.isItem != isItem) &&
        (replace == null ||
            replace.entry.id != duplicate.entry.id ||
            replace.isItem != duplicate.isItem)) {
      throw StateError('此 UUID 已被其他物品或仓库使用');
    }
    if (replace != null &&
        (replace.entry.id != id || replace.isItem != isItem)) {
      final previousTable = replace.isItem ? 'items' : 'warehouses';
      final previous = await _select(
        'SELECT id FROM $previousTable WHERE id = ? AND home_id = ? AND lower(nfc_tag_id) = lower(?) AND deleted_at IS NULL',
        [replace.entry.id!, homeId, replace.entry.tag],
      );
      if (previous.isEmpty) throw StateError('原绑定关系已改变，请重新扫描确认');
      await database.customStatement(
        'UPDATE $previousTable SET nfc_tag_id = NULL, updated_at = ? WHERE id = ? AND home_id = ?',
        [
          DateTime.now().toUtc().millisecondsSinceEpoch,
          replace.entry.id,
          homeId,
        ],
      );
    }
    await database.customStatement(
      'UPDATE $table SET nfc_tag_id = ?, updated_at = ? WHERE id = ? AND home_id = ?',
      [
        id.toLowerCase(),
        DateTime.now().toUtc().millisecondsSinceEpoch,
        id,
        homeId,
      ],
    );
    await _purgeReusedUuid(id);
  });

  Future<void> save(
    CatalogEntry entry, {
    required bool isItem,
  }) => database.transaction(() async {
    if (entry.name.trim().isEmpty) throw StateError('请输入名称');
    final table = isItem ? 'items' : 'warehouses';
    final id = entry.id ?? _uuid.v4();
    final tag = entry.tag.trim();
    if (tag.isNotEmpty) {
      final duplicates = await _select(
        '''
        SELECT id FROM warehouses WHERE home_id = ? AND lower(nfc_tag_id) = lower(?) AND id != ? AND deleted_at IS NULL
        UNION ALL SELECT id FROM items WHERE home_id = ? AND lower(nfc_tag_id) = lower(?) AND id != ? AND deleted_at IS NULL
      ''',
        [homeId, tag, id, homeId, tag, id],
      );
      if (duplicates.isNotEmpty) throw StateError('此标签已被物品或仓库使用');
    }
    final data = await load();
    if (isItem) {
      if (entry.typeId != null &&
          !data.types.any((type) => type.id == entry.typeId)) {
        throw StateError('物品类型不存在');
      }
      if (entry.warehouseId != null &&
          !data.warehouses.any(
            (warehouse) => warehouse.id == entry.warehouseId,
          )) {
        throw StateError('仓库不存在');
      }
      final attributes = data.attributesFor(entry.typeId);
      final allowed = attributes
          .expand((attribute) => attribute.options.map((option) => option.id))
          .toSet();
      if (!allowed.containsAll(entry.optionIds)) {
        throw StateError('所选属性不适用于当前类型');
      }
      for (final attribute in attributes) {
        if (!attribute.multiple &&
            attribute.options
                    .where((option) => entry.optionIds.contains(option.id))
                    .length >
                1) {
          throw StateError('${attribute.name}只能单选');
        }
      }
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (entry.id == null) {
      await database.customStatement(
        'INSERT INTO $table (id, home_id, name, nfc_tag_id, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
        [id, homeId, entry.name.trim(), tag.isEmpty ? null : tag, now, now],
      );
    } else {
      final existing = await _select(
        'SELECT id FROM $table WHERE id = ? AND home_id = ? AND deleted_at IS NULL',
        [id, homeId],
      );
      if (existing.isEmpty) throw StateError('记录已不存在，请刷新');
      await database.customStatement(
        'UPDATE $table SET name = ?, nfc_tag_id = ?, updated_at = ? WHERE id = ? AND home_id = ?',
        [entry.name.trim(), tag.isEmpty ? null : tag, now, id, homeId],
      );
    }
    if (isItem) {
      await database.customStatement(
        'UPDATE items SET type_id = ?, warehouse_id = ? WHERE id = ? AND home_id = ?',
        [entry.typeId, entry.warehouseId, id, homeId],
      );
      await database.customStatement(
        'DELETE FROM item_attribute_values WHERE item_id = ? AND home_id = ?',
        [id, homeId],
      );
      for (final attribute in data.attributesFor(entry.typeId)) {
        for (final option in attribute.options.where(
          (option) => entry.optionIds.contains(option.id),
        )) {
          await database.customStatement(
            'INSERT INTO item_attribute_values VALUES (?, ?, ?, ?)',
            [homeId, id, attribute.id, option.id],
          );
        }
      }
    }
    if (entry.images case final images?) {
      await _saveImages(id, images, isItem: isItem);
    }
    if (tag.isNotEmpty) await _purgeReusedUuid(tag);
  });

  Future<void> delete(
    String id, {
    required bool isItem,
    String mode = 'delete',
  }) => database.transaction(() async {
    final table = isItem ? 'items' : 'warehouses';
    final rows = await _select(
      'SELECT nfc_tag_id FROM $table WHERE id = ? AND home_id = ? AND deleted_at IS NULL',
      [id, homeId],
    );
    if (rows.isEmpty) throw StateError('记录已不存在，请刷新');
    if (!isItem) {
      final occupants = await _select(
        'SELECT id FROM items WHERE home_id = ? AND warehouse_id = ? AND deleted_at IS NULL',
        [homeId, id],
      );
      if (occupants.isNotEmpty) throw StateError('仓库中还有物品，请先移出后再删除');
    }
    final now = _clock().toUtc().millisecondsSinceEpoch;
    await database.customStatement(
      'INSERT INTO recycle_entries (home_id, entity_id, is_item, old_uuid, deleted_at, mode) VALUES (?, ?, ?, ?, ?, ?)',
      [
        homeId,
        id,
        isItem ? 1 : 0,
        rows.single.readNullable<String>('nfc_tag_id'),
        now,
        mode,
      ],
    );
    await database.customStatement(
      'UPDATE $table SET nfc_tag_id = NULL, deleted_at = ?, updated_at = ? WHERE id = ? AND home_id = ?',
      [now, now, id, homeId],
    );
  });

  Future<List<RecycleEntry>> loadRecycleBin() async {
    await purgeExpired();
    final result = <RecycleEntry>[];
    for (final isItem in [true, false]) {
      final table = isItem ? 'items' : 'warehouses';
      final rows = await _select(
        'SELECT e.*, r.old_uuid, r.mode FROM $table e JOIN recycle_entries r '
        'ON r.home_id = e.home_id AND r.entity_id = e.id AND r.is_item = ${isItem ? 1 : 0} '
        'WHERE e.home_id = ? AND e.deleted_at IS NOT NULL',
        [homeId],
      );
      result.addAll(
        rows.map(
          (row) => RecycleEntry(
            entry: _entry(row, previews: const []),
            isItem: isItem,
            deletedAt: DateTime.fromMillisecondsSinceEpoch(
              row.read<int>('deleted_at'),
              isUtc: true,
            ),
            mode: row.read<String>('mode'),
            oldUuid: row.readNullable<String>('old_uuid'),
          ),
        ),
      );
    }
    result.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return result;
  }

  Future<void> purgeExpired() => database.transaction(() async {
    final cutoff = _clock()
        .toUtc()
        .subtract(recycleRetention)
        .millisecondsSinceEpoch;
    final rows = await database
        .customSelect(
          'SELECT entity_id, is_item FROM recycle_entries WHERE home_id = ? AND deleted_at <= ?',
          variables: [Variable(homeId), Variable(cutoff)],
        )
        .get();
    for (final row in rows) {
      await _permanentlyDelete(
        row.read<String>('entity_id'),
        isItem: row.read<int>('is_item') == 1,
      );
    }
  });

  Future<void> _purgeReusedUuid(String uuid) async {
    final rows = await _select(
      "SELECT entity_id, is_item FROM recycle_entries WHERE home_id = ? AND lower(old_uuid) = lower(?) AND mode = 'reset'",
      [homeId, uuid],
    );
    for (final row in rows) {
      await _permanentlyDelete(
        row.read<String>('entity_id'),
        isItem: row.read<int>('is_item') == 1,
      );
    }
  }

  Future<void> _permanentlyDelete(String id, {required bool isItem}) async {
    final table = isItem ? 'items' : 'warehouses';
    final deleted = await _select(
      'SELECT id FROM $table WHERE home_id = ? AND id = ? AND deleted_at IS NOT NULL',
      [homeId, id],
    );
    if (deleted.isEmpty) return;
    await database.customStatement(
      'DELETE FROM catalog_images WHERE home_id = ? AND ${isItem ? 'item_id' : 'warehouse_id'} = ?',
      [homeId, id],
    );
    if (isItem) {
      await database.customStatement(
        'DELETE FROM item_attribute_values WHERE home_id = ? AND item_id = ?',
        [homeId, id],
      );
    } else {
      await database.customStatement(
        'UPDATE items SET warehouse_id = NULL WHERE home_id = ? AND warehouse_id = ?',
        [homeId, id],
      );
    }
    await database.customStatement(
      'DELETE FROM $table WHERE home_id = ? AND id = ? AND deleted_at IS NOT NULL',
      [homeId, id],
    );
    await database.customStatement(
      'DELETE FROM recycle_entries WHERE home_id = ? AND entity_id = ? AND is_item = ?',
      [homeId, id, isItem ? 1 : 0],
    );
  }

  Future<bool> restore(RecycleEntry deleted) => database.transaction(() async {
    await purgeExpired();
    final id = deleted.entry.id!;
    final table = deleted.isItem ? 'items' : 'warehouses';
    final rows = await _select(
      'SELECT old_uuid, mode FROM recycle_entries WHERE home_id = ? AND entity_id = ? AND is_item = ${deleted.isItem ? 1 : 0}',
      [homeId, id],
    );
    if (rows.isEmpty) throw StateError('记录已过期或已被新绑定覆盖');
    final oldUuid = rows.single.readNullable<String>('old_uuid');
    final erased = rows.single.read<String>('mode') == 'erase';
    final available = oldUuid == null || await findNfcTag(oldUuid) == null;
    final now = _clock().toUtc().millisecondsSinceEpoch;
    await database.customStatement(
      'UPDATE $table SET deleted_at = NULL, nfc_tag_id = ?, updated_at = ? WHERE home_id = ? AND id = ? AND deleted_at IS NOT NULL',
      [available && !erased ? oldUuid : null, now, homeId, id],
    );
    if (deleted.isItem) {
      await database.customStatement(
        'UPDATE items SET warehouse_id = NULL WHERE home_id = ? AND id = ? AND warehouse_id IS NOT NULL '
        'AND NOT EXISTS (SELECT 1 FROM warehouses w WHERE w.id = items.warehouse_id AND w.home_id = items.home_id AND w.deleted_at IS NULL)',
        [homeId, id],
      );
    }
    await database.customStatement(
      'DELETE FROM recycle_entries WHERE home_id = ? AND entity_id = ? AND is_item = ?',
      [homeId, id, deleted.isItem ? 1 : 0],
    );
    return available && !erased;
  });
}
