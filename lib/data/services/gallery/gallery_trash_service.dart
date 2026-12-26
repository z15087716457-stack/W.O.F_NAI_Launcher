import 'dart:io';

import 'package:hive/hive.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/utils/gallery_path_utils.dart';
import '../../repositories/gallery_folder_repository.dart';
import 'gallery_delete_pool_store.dart';

class GalleryTrashService {
  const GalleryTrashService({
    required this.restoreIndex,
    this.purgeIndex,
    this.pool = const GalleryDeletePoolStore(),
  });
  final Future<void> Function(List<String>) restoreIndex;
  final Future<void> Function(List<String>)? purgeIndex;
  final GalleryDeletePoolStore pool;

  /// 先隐藏索引。入池失败时只恢复这次新增的记录，保留之前的软删除。
  Future<void> delete(
    List<String> paths, {
    required Future<void> Function(List<String>) markDeleted,
  }) async {
    final pendingKeys = (await pool.load()).map(galleryFilePathKey).toSet();
    final seenKeys = <String>{};
    final targets = <String>[];
    for (final path in paths) {
      final key = galleryFilePathKey(path);
      if (pendingKeys.contains(key) || !seenKeys.add(key)) continue;
      targets.add(path);
    }
    if (targets.isEmpty) return;
    await markDeleted(targets);
    try {
      await pool.addAll(targets);
    } catch (_) {
      await restoreIndex(targets);
      rethrow;
    }
  }

  /// 允许从索引撤销旧记录，即使它没有对应的删除池条目。
  Future<void> undoDelete(List<String> paths) => pool.restoreMatching(
    paths,
    (removed) => restoreIndex(<String>{...removed, ...paths}.toList()),
  );

  Future<List<String>> restore(List<String> paths) async {
    if (paths.isEmpty) return [];
    final entries = await pool.loadEntries();
    final entriesByKey = {
      for (final entry in entries.entries)
        galleryFilePathKey(entry.key): entry.value,
    };
    final allowed = <String>[];
    for (final path in paths) {
      final key = galleryFilePathKey(path);
      final stamp = entriesByKey[key];
      final matched = stamp == null
          ? null
          : await GalleryDeletePoolStore.matchesFileStamp(File(path), stamp);
      // 已被同名新文件替换的条目绝不能恢复旧软删索引，避免新文件被绑定旧元数据与尺寸。
      if (matched == false) continue;
      allowed.add(path);
    }
    if (allowed.isEmpty) return [];
    return pool.restoreMatching(allowed, (removed) async {
      if (removed.isEmpty) return;
      final removedKeys = removed.map(galleryFilePathKey).toSet();
      final targets = <String>{
        ...removed,
        for (final path in allowed)
          if (removedKeys.contains(galleryFilePathKey(path))) path,
      }.toList();
      await restoreIndex(targets);
    });
  }

  Future<List<String>> purge(List<String> paths) async {
    final removed = await pool.purge(paths);
    if (removed.isNotEmpty && purgeIndex != null) {
      await purgeIndex!(removed);
    }
    return removed;
  }

  /// 解除已被同名新图替换的失效删除池条目，并同步清除旧的软删索引行；
  /// 绝不删除磁盘上的新文件。
  Future<List<String>> releaseReplaced(List<String> paths) async {
    final released = await pool.releaseReplaced(paths);
    if (released.isNotEmpty && purgeIndex != null) {
      await purgeIndex!(released);
    }
    return released;
  }

  /// 启动自动清理入口：仅清理当前活跃图库来源内、符合图库原图规则
  /// 且文件特征未变化的待删条目；设置库未打开时跳过清理（fail-closed）。
  static Future<int> cleanupPendingFilesForActiveSources({
    GalleryDeletePoolStore pool = const GalleryDeletePoolStore(),
    Future<List<String>?> Function()? loadAllowedRoots,
  }) async {
    final allowedRoots = loadAllowedRoots != null
        ? await loadAllowedRoots()
        : Hive.isBoxOpen(StorageKeys.settingsBox)
        ? await GalleryFolderRepository.instance.getSourcePaths()
        : null;
    if (allowedRoots == null) return 0;
    return pool.cleanupPendingFiles(
      allowedRoots: allowedRoots,
      indexableImagesOnly: true,
    );
  }
}
