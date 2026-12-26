import 'dart:io';
import 'dart:typed_data';

import 'package:synchronized/synchronized.dart';

import '../../../core/utils/gallery_path_utils.dart';
import '../../../core/utils/image_save_utils.dart';
import 'gallery_delete_pool_store.dart';

/// A successful save must outlive the next startup cleanup. Saving again
/// creates a separate copy instead of undoing an explicit gallery deletion.
abstract final class GalleryImageWriter {
  static const _pool = GalleryDeletePoolStore();
  static final _manualWrites = Lock();

  static Future<Set<String>> _pendingKeys() async =>
      (await _pool.load()).map(galleryFilePathKey).toSet();

  static Future<bool> matches(String path, Uint8List bytes) async =>
      path.isNotEmpty &&
      await ImageSaveUtils.fileMatchesBytes(File(path), bytes) &&
      !(await _pendingKeys()).contains(galleryFilePathKey(path));

  /// Automatic saves keep distinct slots, even when two outputs are identical.
  static Future<String> writeNew({
    required String rootPath,
    required Uint8List bytes,
    required int? seed,
  }) async => ImageSaveUtils.saveBytesToGalleryPath(
    rootPath: rootPath,
    bytes: bytes,
    seed: seed,
    excludedPathKeys: await _pendingKeys(),
  );

  /// Serialize the search and exclusive create across independent history IDs.
  static Future<String> saveManual({
    required String rootPath,
    required Uint8List bytes,
    required int? seed,
    String? knownPath,
  }) => _manualWrites.synchronized(() async {
    if (knownPath != null && await matches(knownPath, bytes)) return knownPath;
    final existing = await ImageSaveUtils.findIdenticalGalleryFile(
      rootPath: rootPath,
      bytes: bytes,
      seed: seed,
      matchWithoutSeed: true,
      excludedPathKeys: await _pendingKeys(),
    );
    if (existing != null &&
        !(await _pendingKeys()).contains(galleryFilePathKey(existing))) {
      return existing;
    }
    return writeNew(rootPath: rootPath, bytes: bytes, seed: seed);
  });
}
