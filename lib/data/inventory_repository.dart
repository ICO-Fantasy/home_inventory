import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../features/catalog/domain/catalog_models.dart';
import 'sync/sync_change.dart';
import 'sync/sync_peer.dart';
import 'local/app_database.dart' hide RecycleEntry, SyncChange, SyncPeer;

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
    final options = await _select(
      'SELECT * FROM attribute_options WHERE home_id = ? AND deleted_at IS NULL ORDER BY sort_order, created_at, id',
      [homeId],
    );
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
              categoryId: row.readNullable('category_id'),
              textColor: row.readNullable('text_color'),
              backgroundColor: row.readNullable('background_color'),
              sortEnabled: row.read<int>('sort_enabled') == 1,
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

  Future<int> countOutboundMovements() async {
    final row = await database.customSelect(
      'SELECT COUNT(*) AS count FROM inventory_movements '
      'WHERE home_id = ? AND to_warehouse_id IS NULL',
      variables: [Variable(homeId)],
    ).getSingle();
    return row.read<int>('count');
  }

  Future<List<QueryRow>> loadSyncChanges({int after = 0, int limit = 100}) {
    if (after < 0) throw ArgumentError.value(after, 'after');
    if (limit <= 0 || limit > 1000) throw ArgumentError.value(limit, 'limit');
    return _select(
      'SELECT * FROM sync_changes WHERE home_id = ? AND sequence > ? '
      'ORDER BY sequence, changed_at, id LIMIT $limit',
      [homeId, '$after'],
    );
  }

  Future<List<SyncChange>> exportSyncChanges({int after = 0, int limit = 100}) async {
    final rows = await loadSyncChanges(after: after, limit: limit);
    return rows
        .map(
          (row) => SyncChange(
            entityType: row.read<String>('entity_type'),
            entityId: row.read<String>('entity_id'),
            operation: row.read<String>('operation'),
            changedAt: row.read<int>('changed_at'),
            sequence: row.read<int>('sequence'),
            payload: jsonDecode(row.read<String>('payload')) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<SyncBatch> exportSyncBatch({int afterSequence = 0, int limit = 100}) async =>
      SyncBatch(
        homeId: homeId,
        afterSequence: afterSequence,
        changes: await exportSyncChanges(after: afterSequence, limit: limit),
      );

  Future<SyncBatch> exportSyncBatchForPeer(String peerId, {int limit = 100}) async {
    final afterSequence = await getPeerSequence(peerId);
    return exportSyncBatch(afterSequence: afterSequence, limit: limit);
  }

  Future<int> getPeerSequence(String peerId) async {
    final rows = await _select(
      'SELECT last_sequence FROM sync_peers WHERE home_id = ? AND peer_id = ?',
      [homeId, peerId],
    );
    return rows.isEmpty ? 0 : rows.single.read<int>('last_sequence');
  }

  Future<void> savePeer({
    required String peerId,
    String? endpoint,
    String transport = 'http',
    bool enabled = true,
  }) async {
    if (peerId.trim().isEmpty) throw ArgumentError.value(peerId, 'peerId');
    if (transport != 'http' && transport != 'bluetooth') {
      throw ArgumentError.value(transport, 'transport');
    }
    final now = _clock().toUtc().millisecondsSinceEpoch;
    await database.customStatement(
      'INSERT INTO sync_peers '
      '(home_id, peer_id, endpoint, transport, enabled, updated_at) VALUES (?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(home_id, peer_id) DO UPDATE SET endpoint = excluded.endpoint, '
      'transport = excluded.transport, enabled = excluded.enabled, updated_at = excluded.updated_at',
      [homeId, peerId, endpoint, transport, enabled ? 1 : 0, now],
    );
  }

  Future<List<SyncPeer>> loadPeers() async {
    final rows = await _select(
      'SELECT peer_id, endpoint, transport, enabled, last_sequence '
      'FROM sync_peers WHERE home_id = ? ORDER BY peer_id',
      [homeId],
    );
    return rows
        .map(
          (row) => SyncPeer(
            id: row.read<String>('peer_id'),
            endpoint: row.readNullable<String>('endpoint'),
            transport: row.read<String>('transport'),
            enabled: row.read<int>('enabled') == 1,
            lastSequence: row.read<int>('last_sequence'),
          ),
        )
        .toList();
  }

  Future<void> savePeerSequence(String peerId, int sequence) async {
    if (sequence < 0) throw ArgumentError.value(sequence, 'sequence');
    final now = _clock().toUtc().millisecondsSinceEpoch;
    await database.customStatement(
      'INSERT INTO sync_peers (home_id, peer_id, last_sequence, updated_at) '
      'VALUES (?, ?, ?, ?) ON CONFLICT(home_id, peer_id) DO UPDATE SET '
      'last_sequence = excluded.last_sequence, updated_at = excluded.updated_at',
      [homeId, peerId, sequence, now],
    );
  }

  Future<int> _nextSyncSequence() async {
    final row = await database.customSelect(
      'SELECT COALESCE(MAX(sequence), 0) + 1 AS next_sequence FROM sync_changes',
    ).getSingle();
    return row.read<int>('next_sequence');
  }

  Future<void> applySyncChange({
    required String entityType,
    required String entityId,
    required String operation,
    required int changedAt,
    required Map<String, dynamic> payload,
  }) async {
    if (entityType != 'item' && entityType != 'warehouse') {
      throw ArgumentError.value(entityType, 'entityType');
    }
    if (operation != 'upsert' && operation != 'delete') {
      throw ArgumentError.value(operation, 'operation');
    }
    await database.transaction(() async {
      final table = entityType == 'item' ? 'items' : 'warehouses';
      final current = await _select(
        'SELECT updated_at FROM $table WHERE home_id = ? AND id = ?',
        [homeId, entityId],
      );
      if (current.isNotEmpty && current.single.read<int>('updated_at') >= changedAt) {
        return;
      }
      if (operation == 'delete') {
        await database.customStatement(
          'UPDATE $table SET deleted_at = ?, updated_at = ?, nfc_tag_id = NULL '
          'WHERE home_id = ? AND id = ?',
          [changedAt, changedAt, homeId, entityId],
        );
        return;
      }
      final name = payload['name'] as String?;
      if (name == null || name.trim().isEmpty) {
        throw ArgumentError('payload.name must not be empty');
      }
      final tag = payload['nfcTagId'] as String?;
      if (current.isEmpty) {
        await database.customStatement(
          'INSERT INTO $table (id, home_id, name, nfc_tag_id, updated_at, created_at'
          '${entityType == 'item' ? ', warehouse_id, type_id, category_id' : ''}) '
          'VALUES (?, ?, ?, ?, ?, ?${entityType == 'item' ? ', ?, ?, ?' : ''})',
          [
            entityId,
            homeId,
            name.trim(),
            tag,
            changedAt,
            changedAt,
            if (entityType == 'item') ...[
              payload['warehouseId'],
              payload['typeId'],
              payload['categoryId'],
            ],
          ],
        );
      } else {
        await database.customStatement(
          'UPDATE $table SET name = ?, nfc_tag_id = ?, updated_at = ?, deleted_at = NULL '
          '${entityType == 'item' ? ', warehouse_id = ?, type_id = ?, category_id = ?' : ''} '
          'WHERE home_id = ? AND id = ?',
          [
            name.trim(),
            tag,
            changedAt,
            if (entityType == 'item') ...[
              payload['warehouseId'],
              payload['typeId'],
              payload['categoryId'],
            ],
            homeId,
            entityId,
          ],
        );
      }
    });
  }

  Future<void> applySyncChangeObject(SyncChange change) => applySyncChange(
    entityType: change.entityType,
    entityId: change.entityId,
    operation: change.operation,
    changedAt: change.changedAt,
    payload: change.payload,
  );

  Future<void> applySyncBatch(SyncBatch batch) async {
    if (batch.homeId != homeId) {
      throw StateError('同步家庭不匹配');
    }
    await database.transaction(() async {
      for (final change in batch.changes) {
        await applySyncChangeObject(change);
      }
    });
  }

  Future<void> applySyncBatchFromPeer(String peerId, SyncBatch batch) async {
    await database.transaction(() async {
      await applySyncBatch(batch);
      final lastSequence = batch.changes.fold<int>(
        batch.afterSequence,
        (current, change) => change.sequence > current ? change.sequence : current,
      );
      await savePeerSequence(peerId, lastSequence);
    });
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
    categoryId: values == null ? null : row.readNullable('category_id'),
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
      conditions.add('i.category_id = ?');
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

  Future<void> saveTaxonomy(
    TaxonomyKind kind,
    String name, {
    String? id,
    String? parentId,
    bool? sortEnabled,
    List<String>? optionOrder,
  }) => database.transaction(() async {
    if ((sortEnabled != null || optionOrder != null) &&
        kind != TaxonomyKind.parentTag) {
      throw StateError('只有父标签可以设置排序');
    }
    if (sortEnabled == true && optionOrder == null) {
      throw StateError('请先确认子标签顺序');
    }
    if (optionOrder != null) {
      final current = await _select(
        'SELECT id FROM attribute_options WHERE home_id = ? AND attribute_id = ? AND deleted_at IS NULL',
        [homeId, id ?? ''],
      );
      final ids = current.map((row) => row.read<String>('id')).toSet();
      if (optionOrder.length != ids.length ||
          optionOrder.toSet().length != optionOrder.length ||
          !ids.containsAll(optionOrder)) {
        throw StateError('子标签已变化，请刷新后重新排列');
      }
    }
    name = name.trim();
    if (name.isEmpty || name.length > 60) throw StateError('请输入 1–60 字的名称');
    final (table, column, parentColumn) = switch (kind) {
      TaxonomyKind.category => ('categories', 'name', null),
      TaxonomyKind.parentTag => (
        'attribute_definitions',
        'name',
        'category_id',
      ),
      TaxonomyKind.childTag => ('attribute_options', 'value', 'attribute_id'),
    };
    if (parentColumn != null) {
      final parentTable = kind == TaxonomyKind.parentTag
          ? 'categories'
          : 'attribute_definitions';
      final parents = await _select(
        'SELECT id FROM $parentTable WHERE home_id = ? AND id = ? AND deleted_at IS NULL',
        [homeId, parentId ?? ''],
      );
      if (parents.isEmpty) throw StateError('上级分类或标签不存在，请刷新后重试');
    }
    if (id != null) {
      final existing = await _select(
        'SELECT id FROM $table WHERE home_id = ? AND id = ? AND deleted_at IS NULL'
        '${parentColumn == null ? '' : ' AND $parentColumn = ?'}',
        [homeId, id, if (parentColumn != null) parentId!],
      );
      if (existing.isEmpty) throw StateError('分类或标签已不存在，请刷新后重试');
    }
    final duplicates = await _select(
      'SELECT id FROM $table WHERE home_id = ? AND $column = ? AND id != ? AND deleted_at IS NULL'
      '${parentColumn == null ? '' : ' AND $parentColumn = ?'}',
      [homeId, name, id ?? '', if (parentColumn != null) parentId!],
    );
    if (duplicates.isNotEmpty) throw StateError('同一层级已存在这个名称');
    final now = _clock().toUtc().millisecondsSinceEpoch;
    final targetId = id ?? _uuid.v4();
    if (id != null) {
      await database.customStatement(
        'UPDATE $table SET $column = ?, updated_at = ? WHERE id = ? AND home_id = ?',
        [name, now, id, homeId],
      );
    } else {
      await database.customStatement(
        'INSERT INTO $table (id, home_id, $column, created_at, updated_at'
        '${parentColumn == null ? '' : ', $parentColumn'}${kind == TaxonomyKind.parentTag ? ', selection_mode' : ''}) '
        'VALUES (?, ?, ?, ?, ?${parentColumn == null ? '' : ', ?'}${kind == TaxonomyKind.parentTag ? ', ?' : ''})',
        [
          targetId,
          homeId,
          name,
          now,
          now,
          if (parentColumn != null) parentId,
          if (kind == TaxonomyKind.parentTag) 'multiple',
        ],
      );
      if (kind == TaxonomyKind.childTag) {
        await database.customStatement(
          'UPDATE attribute_options SET sort_order = '
          '(SELECT COALESCE(MAX(sort_order), -1) + 1 FROM attribute_options WHERE home_id = ? AND attribute_id = ? AND id != ? AND deleted_at IS NULL) WHERE home_id = ? AND id = ?',
          [homeId, parentId, targetId, homeId, targetId],
        );
      }
    }
    if (sortEnabled != null) {
      await database.customStatement(
        'UPDATE attribute_definitions SET sort_enabled = ? WHERE home_id = ? AND id = ?',
        [sortEnabled ? 1 : 0, homeId, targetId],
      );
    }
    if (optionOrder != null) {
      for (var index = 0; index < optionOrder.length; index++) {
        await database.customStatement(
          'UPDATE attribute_options SET sort_order = ?, updated_at = ? WHERE home_id = ? AND attribute_id = ? AND id = ?',
          [index, now, homeId, targetId, optionOrder[index]],
        );
      }
    }
  });

  Future<void> saveTagColors(
    String id, {
    required int textColor,
    required int backgroundColor,
  }) => database.transaction(() async {
    if ([
      textColor,
      backgroundColor,
    ].any((color) => color < 0xff000000 || color > 0xffffffff)) {
      throw StateError('请选择有效的字体颜色和背景颜色');
    }
    final parents = await _select(
      'SELECT id FROM attribute_definitions WHERE home_id = ? AND id = ? AND deleted_at IS NULL',
      [homeId, id],
    );
    if (parents.isEmpty) throw StateError('父标签已不存在，请刷新后重试');
    await database.customStatement(
      'UPDATE attribute_definitions SET text_color = ?, background_color = ?, updated_at = ? WHERE home_id = ? AND id = ?',
      [
        textColor,
        backgroundColor,
        _clock().toUtc().millisecondsSinceEpoch,
        homeId,
        id,
      ],
    );
  });

  Future<TaxonomyImpact> taxonomyImpact(TaxonomyKind kind, String id) async {
    final data = await load();
    final parents = data.attributes
        .where(
          (a) => kind == TaxonomyKind.category
              ? a.categoryId == id
              : kind == TaxonomyKind.parentTag && a.id == id,
        )
        .toList();
    final options = kind == TaxonomyKind.childTag
        ? {id}
        : parents.expand((a) => a.options).map((o) => o.id).toSet();
    final rows = await _select(
      'SELECT i.id FROM items i WHERE i.home_id = ? AND ('
      '${kind == TaxonomyKind.category ? 'i.category_id = ? OR ' : ''}'
      'EXISTS (SELECT 1 FROM item_attribute_values v WHERE v.home_id = i.home_id AND v.item_id = i.id '
      'AND v.option_id IN (${options.isEmpty ? "''" : List.filled(options.length, '?').join(',')})))',
      [homeId, if (kind == TaxonomyKind.category) id, ...options],
    );
    return TaxonomyImpact(
      parents: kind == TaxonomyKind.category ? parents.length : 0,
      children: kind == TaxonomyKind.childTag ? 0 : options.length,
      items: rows.length,
    );
  }

  /// Remove the subtree and its associations, including those on recycled items.
  Future<void> deleteTaxonomy(
    TaxonomyKind kind,
    String id,
  ) => database.transaction(() async {
    final data = await load();
    final exists = switch (kind) {
      TaxonomyKind.category => data.categories.any((c) => c.id == id),
      TaxonomyKind.parentTag => data.attributes.any((a) => a.id == id),
      TaxonomyKind.childTag => data.attributes.any(
        (a) => a.options.any((o) => o.id == id),
      ),
    };
    if (!exists) throw StateError('分类或标签已不存在，请刷新后重试');
    final parents = data.attributes
        .where(
          (a) => kind == TaxonomyKind.category
              ? a.categoryId == id
              : kind == TaxonomyKind.parentTag && a.id == id,
        )
        .toList();
    final options = kind == TaxonomyKind.childTag
        ? {id}
        : parents.expand((a) => a.options).map((o) => o.id).toSet();
    final now = _clock().toUtc().millisecondsSinceEpoch;
    for (final option in options) {
      await database.customStatement(
        'UPDATE items SET updated_at = ? WHERE home_id = ? AND id IN '
        '(SELECT item_id FROM item_attribute_values WHERE home_id = ? AND option_id = ?)',
        [now, homeId, homeId, option],
      );
      await database.customStatement(
        'DELETE FROM item_attribute_values WHERE home_id = ? AND option_id = ?',
        [homeId, option],
      );
      await database.customStatement(
        'DELETE FROM attribute_options WHERE home_id = ? AND id = ?',
        [homeId, option],
      );
    }
    for (final parent in parents) {
      await database.customStatement(
        'DELETE FROM type_attributes WHERE home_id = ? AND attribute_id = ?',
        [homeId, parent.id],
      );
      await database.customStatement(
        'UPDATE attribute_definitions SET deleted_at = ?, updated_at = ? WHERE home_id = ? AND id = ?',
        [now, now, homeId, parent.id],
      );
    }
    if (kind == TaxonomyKind.category) {
      await database.customStatement(
        'UPDATE items SET category_id = NULL, type_id = NULL, updated_at = ? WHERE home_id = ? AND category_id = ?',
        [now, homeId, id],
      );
      await database.customStatement(
        'UPDATE item_types SET deleted_at = ?, updated_at = ? WHERE home_id = ? AND category_id = ?',
        [now, now, homeId, id],
      );
      await database.customStatement(
        'UPDATE categories SET deleted_at = ?, updated_at = ? WHERE home_id = ? AND id = ?',
        [now, now, homeId, id],
      );
    }
  });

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
    final categoryId =
        entry.categoryId ??
        data.types.where((t) => t.id == entry.typeId).firstOrNull?.parentId;
    String? previousWarehouseId;
    if (isItem && entry.id != null) {
      final previous = await _select(
        'SELECT warehouse_id FROM items WHERE id = ? AND home_id = ? AND deleted_at IS NULL',
        [entry.id!, homeId],
      );
      if (previous.isNotEmpty) {
        previousWarehouseId = previous.single.readNullable<String>('warehouse_id');
      }
    }
    if (isItem) {
      if (categoryId != null &&
          !data.categories.any((c) => c.id == categoryId)) {
        throw StateError('分类不存在，请重新选择');
      }
      if (entry.typeId != null &&
          !data.types.any((type) => type.id == entry.typeId)) {
        throw StateError('物品类型不存在');
      }
      if (entry.typeId != null &&
          data.types.singleWhere((type) => type.id == entry.typeId).parentId !=
              categoryId) {
        throw StateError('物品类型不属于当前分类');
      }
      if (entry.warehouseId != null &&
          !data.warehouses.any(
            (warehouse) => warehouse.id == entry.warehouseId,
          )) {
        throw StateError('仓库不存在');
      }
      final attributes = data.attributesForCategory(categoryId);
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
        'UPDATE items SET type_id = ?, category_id = ?, warehouse_id = ? WHERE id = ? AND home_id = ?',
        [entry.typeId, categoryId, entry.warehouseId, id, homeId],
      );
      await database.customStatement(
        'DELETE FROM item_attribute_values WHERE item_id = ? AND home_id = ?',
        [id, homeId],
      );
      for (final attribute in data.attributesForCategory(categoryId)) {
        for (final option in attribute.options.where(
          (option) => entry.optionIds.contains(option.id),
        )) {
          await database.customStatement(
            'INSERT INTO item_attribute_values VALUES (?, ?, ?, ?)',
            [homeId, id, attribute.id, option.id],
          );
        }
      }
      if (previousWarehouseId != entry.warehouseId) {
        await database.customStatement(
          'INSERT INTO inventory_movements '
          '(id, home_id, item_id, from_warehouse_id, to_warehouse_id, occurred_at) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [_uuid.v4(), homeId, id, previousWarehouseId, entry.warehouseId, now],
        );
      }
    }
    if (entry.images case final images?) {
      await _saveImages(id, images, isItem: isItem);
    }
    final sequence = await _nextSyncSequence();
    await database.customStatement(
      'INSERT INTO sync_changes '
      '(id, home_id, entity_type, entity_id, operation, changed_at, payload, sequence) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        _uuid.v4(),
        homeId,
        isItem ? 'item' : 'warehouse',
        id,
        'upsert',
        now,
        jsonEncode({
          'id': id,
          'name': entry.name.trim(),
          'nfcTagId': tag.isEmpty ? null : tag,
          if (isItem) 'warehouseId': entry.warehouseId,
          if (isItem) 'typeId': entry.typeId,
          if (isItem) 'categoryId': categoryId,
        }),
        sequence,
      ],
    );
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
    await database.customStatement(
      'INSERT INTO sync_changes '
      '(id, home_id, entity_type, entity_id, operation, changed_at, payload, sequence) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        _uuid.v4(),
        homeId,
        isItem ? 'item' : 'warehouse',
        id,
        'delete',
        now,
        jsonEncode({'id': id, 'deletedAt': now}),
        await _nextSyncSequence(),
      ],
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
