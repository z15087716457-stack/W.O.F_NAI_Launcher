import 'gallery_delete_pool_store.dart';

class GalleryTrashService {
  const GalleryTrashService({
    required this.restoreIndex,
    this.pool = const GalleryDeletePoolStore(),
  });
  final Future<void> Function(List<String>) restoreIndex;
  final GalleryDeletePoolStore pool;

  /// 先隐藏索引。入池失败时只恢复这次新增的记录，保留之前的软删除。
  Future<void> delete(
    List<String> paths, {
    required Future<void> Function(List<String>) markDeleted,
  }) async {
    final pending = (await pool.load()).toSet();
    final targets = paths.toSet().difference(pending).toList();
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
  Future<void> undoDelete(List<String> paths) =>
      pool.restore(paths, () => restoreIndex(paths));

  Future<List<String>> restore(List<String> paths) async {
    final pending = (await pool.load()).toSet();
    final targets = paths.where(pending.contains).toSet().toList();
    if (targets.isEmpty) return [];
    await undoDelete(targets);
    return targets;
  }

  Future<List<String>> purge(List<String> paths) => pool.purge(paths);
}
