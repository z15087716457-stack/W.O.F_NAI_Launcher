import '../providers/generation/generation_models.dart';
import 'dropped_file_reader.dart';

Map<String, Object> buildHistoryInternalDragLocalData(String? imageId) {
  return {
    'source': 'history_internal',
    if (imageId != null && imageId.isNotEmpty) 'imageId': imageId,
  };
}

bool isGalleryInternalDragLocalData(Object? localData) {
  return localData is Map && localData['source'] == 'gallery_internal';
}

String? galleryInternalDragPathFromLocalData(Object? localData) {
  if (localData is! Map) return null;

  final source = localData['source'];
  final path = localData['path'];
  if (source == 'gallery_internal' && path is String && path.isNotEmpty) {
    return path;
  }
  return null;
}

List<String>? galleryInternalDragPathsFromLocalData(Object? localData) {
  if (localData is! Map) return null;

  final source = localData['source'];
  if (source != 'gallery_internal') return null;

  final paths = localData['paths'];
  if (paths is List) {
    final list = paths.whereType<String>().where((p) => p.isNotEmpty).toList();
    if (list.isNotEmpty) return list;
  }

  final path = localData['path'];
  if (path is String && path.isNotEmpty) {
    return [path];
  }

  return null;
}

bool isHistoryInternalDragLocalData(Object? localData) {
  return localData is Map && localData['source'] == 'history_internal';
}

DroppedFileData? resolveInternalHistoryDropPayload(
  Object? localData,
  ImageGenerationState state,
) {
  if (!isHistoryInternalDragLocalData(localData)) return null;
  final data = localData as Map;
  final imageId = data['imageId'];
  if (imageId is! String || imageId.trim().isEmpty) return null;

  final image = state.findImageById(imageId);
  if (image == null || !image.canDrag) return null;
  return DroppedFileData(
    fileName: 'history_${image.id}.png',
    bytes: image.bytes,
  );
}
