import 'package:uuid/uuid.dart';
import '../features/catalog/domain/catalog_models.dart';
import 'inventory_repository.dart';

/// Demo data is added only by the explicit settings action.
Future<void> addDemoInventory(
  InventoryRepository repository,
) => repository.database.transaction(() async {
  final db = repository.database;
  final marker = await db
      .customSelect("SELECT value FROM local_settings WHERE key = 'demo_added'")
      .get();
  if (marker.isNotEmpty) throw StateError('测试数据已经添加过，不会重复添加');
  const uuid = Uuid();
  final home = repository.homeId;
  final now = DateTime.now().toUtc().millisecondsSinceEpoch;
  Future<String> named(
    String table,
    String name, {
    String? parentColumn,
    String? parent,
  }) async {
    final id = uuid.v4();
    final columns = [
      'id',
      'home_id',
      'name',
      'created_at',
      'updated_at',
      ?parentColumn,
    ];
    await db.customStatement(
      'INSERT INTO $table (${columns.join(',')}) VALUES (${List.filled(columns.length, '?').join(',')})',
      [id, home, name, now, now, if (parentColumn != null) parent],
    );
    return id;
  }

  final bedroom = await named('warehouses', '卧室衣柜');
  final kitchen = await named('warehouses', '厨房储物柜');
  final bedding = await named('categories', '床上用品');
  final food = await named('categories', '厨房食品');
  final types = <String, String>{};
  for (final name in ['枕头', '枕套', '四件套', '被套', '床单', '罐头', '大米', '香料']) {
    types[name] = await named(
      'item_types',
      name,
      parentColumn: 'category_id',
      parent: ['罐头', '大米', '香料'].contains(name) ? food : bedding,
    );
  }
  final options = <String, String>{};
  for (final definition in <String, List<String>>{
    '适用季节': ['春', '夏', '秋', '冬'],
    '材质': ['棉', '聚酯纤维', '天丝'],
    '触感': ['毛茸茸', '光滑'],
  }.entries) {
    final attribute = uuid.v4();
    await db.customStatement(
      'INSERT INTO attribute_definitions (id, home_id, name, selection_mode, created_at, updated_at, category_id) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [attribute, home, definition.key, 'multiple', now, now, bedding],
    );
    for (final value in definition.value) {
      final option = uuid.v4();
      options[value] = option;
      await db.customStatement(
        'INSERT INTO attribute_options (id, home_id, attribute_id, value, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
        [option, home, attribute, value, now, now],
      );
    }
    for (final name in ['枕头', '枕套', '四件套', '被套', '床单']) {
      await db.customStatement('INSERT INTO type_attributes VALUES (?, ?, ?)', [
        home,
        types[name],
        attribute,
      ]);
    }
  }
  for (final example in [
    ('冬季绒面被套', '被套', bedroom, ['秋', '冬', '聚酯纤维', '毛茸茸']),
    ('夏季天丝四件套', '四件套', bedroom, ['夏', '天丝', '光滑']),
    ('春秋棉质床单', '床单', bedroom, ['春', '秋', '棉', '光滑']),
    ('备用枕套', '枕套', null, ['棉']),
    ('东北大米', '大米', kitchen, <String>[]),
    ('番茄罐头', '罐头', kitchen, <String>[]),
    ('黑胡椒', '香料', kitchen, <String>[]),
  ]) {
    await repository.save(
      CatalogEntry(
        name: example.$1,
        typeId: types[example.$2],
        warehouseId: example.$3,
        optionIds: example.$4.map((name) => options[name]!).toSet(),
      ),
      isItem: true,
    );
  }
  await db.customStatement(
    "INSERT INTO local_settings VALUES ('demo_added', 'true')",
  );
});
