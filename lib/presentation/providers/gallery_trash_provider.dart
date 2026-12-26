import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/datasources/gallery_data_source.dart';
import '../../core/utils/gallery_path_utils.dart';
import '../../data/services/gallery/gallery_delete_pool_store.dart';
import '../../data/services/gallery/gallery_trash_service.dart';
import '../../data/services/gallery/unified_gallery_service.dart';

final galleryTrashServiceProvider = Provider(
  (ref) => GalleryTrashService(
    restoreIndex: (paths) async {
      final manager = await ref.read(databaseManagerProvider.future);
      final source = manager.getDataSource<GalleryDataSource>('gallery');
      if (source == null) throw StateError('Gallery database unavailable');
      await source.batchRestoreDeleted(paths);
    },
    purgeIndex: (paths) async {
      final manager = await ref.read(databaseManagerProvider.future);
      final source = manager.getDataSource<GalleryDataSource>('gallery');
      if (source == null) return;
      await source.purgeDeletedImageRowsByPaths(paths);
    },
  ),
);

final galleryTrashCountProvider = FutureProvider.autoDispose<int>((ref) async {
  const pool = GalleryDeletePoolStore();
  final subscription = pool.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(subscription.cancel);
  return (await pool.load()).length;
});

/// Explicit deletion-pool scope. It never changes the normal library query.
final galleryTrashTimelineProvider = FutureProvider<List<GalleryTimelineEntry>>(
  (ref) async {
    final poolEntries = await const GalleryDeletePoolStore().loadEntries();
    if (poolEntries.isEmpty) return [];
    final paths = poolEntries.keys.toList(growable: false);
    final manager = await ref.read(databaseManagerProvider.future);
    final source = manager.getDataSource<GalleryDataSource>('gallery');
    final dimensions = source == null
        ? <String, (int, int)>{}
        : await source.getImageDimensionsByPaths(paths, includeDeleted: true);
    final dimsByKey = {
      for (final entry in dimensions.entries)
        galleryFilePathKey(entry.key): entry.value,
    };
    final entries = <GalleryTimelineEntry>[];
    for (var start = 0; start < paths.length; start += 64) {
      final batch = paths.skip(start).take(64).toList(growable: false);
      final stats = await Future.wait([
        for (final path in batch) File(path).stat(),
      ]);
      final stamps = await Future.wait([
        for (final path in batch)
          GalleryDeletePoolStore.matchesFileStamp(
            File(path),
            poolEntries[path],
          ),
      ]);
      for (final (i, path) in batch.indexed) {
        final stat = stats[i];
        if (stat.type != FileSystemEntityType.file) continue;
        // 已被同名新文件替换的条目不属于原待删文件，禁止以旧尺寸继续暴露在回收站。
        final matched = stamps[i];
        if (matched == false) continue;
        final dim = matched == true
            ? dimsByKey[galleryFilePathKey(path)]
            : null;
        entries.add(
          GalleryTimelineEntry(
            path: path,
            modifiedAt: stat.modified,
            width: dim?.$1,
            height: dim?.$2,
            size: stat.size,
          ),
        );
      }
    }
    return entries;
  },
);
