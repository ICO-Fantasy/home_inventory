import 'dart:ui' as ui;
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../features/catalog/domain/catalog_models.dart';

class CatalogImagePicker {
  final _picker = ImagePicker();

  Future<List<CatalogPhoto>> pick() async {
    final files = await _picker.pickMultiImage(
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
      requestFullMetadata: false,
    );
    final images = <CatalogPhoto>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      // Reject files Flutter cannot display before saving them as a preview.
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 64);
      codec.dispose();
      images.add(CatalogPhoto(id: const Uuid().v4(), bytes: bytes));
    }
    return images;
  }
}
