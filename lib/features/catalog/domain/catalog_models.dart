import 'dart:typed_data';

class CatalogPhoto {
  const CatalogPhoto({required this.id, required this.bytes});
  final String id;
  final Uint8List bytes;
}

enum TagDeleteMode { reset, erase }

enum TaxonomyKind { category, parentTag, childTag }

class TaxonomyImpact {
  const TaxonomyImpact({
    required this.parents,
    required this.children,
    required this.items,
  });
  final int parents;
  final int children;
  final int items;
}

class RecycleEntry {
  const RecycleEntry({
    required this.entry,
    required this.isItem,
    required this.deletedAt,
    required this.mode,
    this.oldUuid,
  });
  final CatalogEntry entry;
  final bool isItem;
  final DateTime deletedAt;
  final String mode;
  final String? oldUuid;
  DateTime get expiresAt => deletedAt.add(const Duration(hours: 24));
}

class CatalogEntry {
  const CatalogEntry({
    this.id,
    required this.name,
    this.tag = '',
    this.typeId,
    this.categoryId,
    this.warehouseId,
    this.optionIds = const {},
    this.images,
    this.previewImage,
  });

  final String? id;
  final String name;
  final String tag;
  final String? typeId;
  final String? categoryId;
  final String? warehouseId;
  final Set<String> optionIds;

  /// Null leaves existing images unchanged when saving an entry.
  final List<CatalogPhoto>? images;
  final CatalogPhoto? previewImage;

  CatalogEntry withTag(String tag) => CatalogEntry(
    id: id,
    name: name,
    tag: tag,
    typeId: typeId,
    categoryId: categoryId,
    warehouseId: warehouseId,
    optionIds: optionIds,
    images: images,
    previewImage: previewImage,
  );

  CatalogPhoto? get preview =>
      images == null ? previewImage : images!.firstOrNull;

  CatalogEntry withImages(List<CatalogPhoto> images) => CatalogEntry(
    id: id,
    name: name,
    tag: tag,
    typeId: typeId,
    categoryId: categoryId,
    warehouseId: warehouseId,
    optionIds: optionIds,
    images: images,
  );
}

class CatalogChoice {
  const CatalogChoice(this.id, this.name, {this.parentId});
  final String id;
  final String name;
  final String? parentId;
}

class CatalogAttribute {
  const CatalogAttribute(
    this.id,
    this.name,
    this.multiple,
    this.options, {
    this.categoryId,
    this.textColor,
    this.backgroundColor,
    this.sortEnabled = false,
  });
  final String id;
  final String name;
  final bool multiple;
  final List<CatalogChoice> options;
  final String? categoryId;
  final int? textColor;
  final int? backgroundColor;
  final bool sortEnabled;
}

class CatalogData {
  const CatalogData({
    required this.homeName,
    required this.warehouses,
    required this.items,
    required this.categories,
    required this.types,
    required this.attributes,
    required this.typeAttributes,
  });
  final String homeName;
  final List<CatalogEntry> warehouses;
  final List<CatalogEntry> items;
  final List<CatalogChoice> categories;
  final List<CatalogChoice> types;
  final List<CatalogAttribute> attributes;
  final Map<String, Set<String>> typeAttributes;

  List<CatalogAttribute> attributesForCategory(String? categoryId) =>
      categoryId == null
      ? []
      : attributes.where((a) => a.categoryId == categoryId).toList();

  List<CatalogAttribute> attributesFor(String? typeId) => attributes
      .where(
        (attribute) => typeAttributes[typeId]?.contains(attribute.id) ?? false,
      )
      .toList();
}

class ItemFilter {
  const ItemFilter({
    this.categoryId,
    this.typeId,
    this.warehouseId,
    this.options = const {},
    this.unboundNfcOnly = false,
  });
  final String? categoryId;
  final String? typeId;
  final String? warehouseId;
  final Map<String, Set<String>> options;
  final bool unboundNfcOnly;

  int get activeCount =>
      (categoryId == null ? 0 : 1) +
      (typeId == null ? 0 : 1) +
      (warehouseId == null ? 0 : 1) +
      (unboundNfcOnly ? 1 : 0) +
      options.values.where((values) => values.isNotEmpty).length;
}
