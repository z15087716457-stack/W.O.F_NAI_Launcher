import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/utils/gallery_path_utils.dart';
import '../../../core/utils/file_sha256.dart';

/// DB 管理图库可见性，删除池保留入池时的文件特征，供重启与手动清理复核。
class GalleryDeletePoolStore {
  const GalleryDeletePoolStore();

  static final _changes = StreamController<void>.broadcast();
  static final _lock = Lock();
  Stream<void> get changes => _changes.stream;

  static String _stamp(FileStat stat) =>
      '${stat.size}:${stat.modified.microsecondsSinceEpoch}';

  static Future<String?> _captureStamp(File file) async {
    final before = await file.stat();
    if (before.type != FileSystemEntityType.file) return null;
    final digest = await fileSha256(file);
    final after = await file.stat();
    if (after.type != FileSystemEntityType.file ||
        _stamp(before) != _stamp(after)) {
      throw FileSystemException(
        'File changed while moving to trash',
        file.path,
      );
    }
    return '${_stamp(after)}:$digest';
  }

  static void _putMerged(
    Map<String, String?> target,
    Map<String, String> keyToPath,
    String path,
    String? stamp,
  ) {
    final key = galleryFilePathKey(path);
    final existingPath = keyToPath[key];
    if (existingPath == null) {
      keyToPath[key] = path;
      target[path] = stamp;
      return;
    }
    if (target[existingPath] != stamp) {
      target[existingPath] = null;
    }
  }

  /// 旧版只有路径，仍可恢复，但不能据此删除当前磁盘上的文件。
  Future<Map<String, String?>> _read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.galleryDeletePool);
    if (raw == null || raw.isEmpty) return {};
    try {
      final data = jsonDecode(raw);
      if (data is List) {
        return {for (final path in data.whereType<String>()) path: null};
      }
      if (data is Map<String, dynamic>) {
        return {
          for (final entry in data.entries)
            entry.key: entry.value is String ? entry.value as String : null,
        };
      }
    } on FormatException {
      // 无法还原意图时不执行清理。
    }
    return {};
  }

  Future<void> _save(Map<String, String?> entries) async {
    final prefs = await SharedPreferences.getInstance();
    // SharedPreferences 会先改内存缓存。持久化被拒绝时不能让缓存继续参与清理。
    try {
      if (!await prefs.setString(
        StorageKeys.galleryDeletePool,
        jsonEncode(entries),
      )) {
        throw StateError('Failed to persist gallery delete pool');
      }
    } catch (_) {
      await prefs.reload();
      rethrow;
    }
    _changes.add(null);
  }

  Future<List<String>> load() async => (await _read()).keys.toList();

  /// 读取删除池全部路径及其入池特征（旧版仅路径时值为 `null`）。
  Future<Map<String, String?>> loadEntries() async =>
      Map.unmodifiable(await _read());

  /// 核对当前磁盘文件是否与入池特征一致。
  ///
  /// - `true`：特征存在且与磁盘文件一致；
  /// - `false`：特征存在且磁盘文件已被替换（大小、修改时间或内容哈希不同）；
  /// - `null`：无法判定（旧版无特征记录，或文件当前不在磁盘上）。
  static Future<bool?> matchesFileStamp(File file, String? expected) async {
    if (expected == null) return null;
    try {
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) return null;
      final stamp = _stamp(stat);
      if (expected == stamp) return true;
      if (!expected.startsWith('$stamp:')) return false;
      return await _captureStamp(file) == expected;
    } on FileSystemException {
      return null;
    }
  }

  /// 仅解除已被同名新文件替换的失效删除池条目，绝不删除磁盘上的新文件。
  ///
  /// 旧版无特征记录（`null`）与仍匹配原件的条目均保持不动。
  Future<List<String>> releaseReplaced(List<String> paths) =>
      _lock.synchronized(() async {
        if (paths.isEmpty) return const [];
        final entries = await _read();
        final grouped = <String, List<String>>{};
        for (final path in entries.keys) {
          grouped.putIfAbsent(galleryFilePathKey(path), () => []).add(path);
        }
        final targetKeys = paths.map(galleryFilePathKey).toSet();
        final released = <String>[];
        for (final key in targetKeys) {
          final groupPaths = grouped[key];
          if (groupPaths == null || groupPaths.isEmpty) continue;
          final expected = entries[groupPaths.first];
          if (expected == null ||
              !groupPaths.every((path) => entries[path] == expected)) {
            continue;
          }
          final matched = await matchesFileStamp(
            File(groupPaths.first),
            expected,
          );
          if (matched != false) continue;
          for (final path in groupPaths) {
            entries.remove(path);
          }
          released.addAll(groupPaths);
        }
        if (released.isNotEmpty) await _save(entries);
        return released;
      });

  /// 目录迁移共享入口：在同一把调用链中同步更新数据库索引与删除池，
  /// 删除池更新失败时回滚数据库索引，避免两端路径分裂。
  static Future<void> relocateDirectoryWithIndex({
    required Future<void> Function(
      String oldRoot,
      String newRoot,
      Map<String, String> aliases,
    )?
    relocateIndex,
    required String oldRoot,
    required String newRoot,
    Map<String, String> aliases = const {},
    GalleryDeletePoolStore pool = const GalleryDeletePoolStore(),
  }) async {
    var indexMoved = false;
    try {
      if (relocateIndex != null) {
        await relocateIndex(oldRoot, newRoot, aliases);
        indexMoved = true;
      }
      await pool.relocateDirectory(oldRoot, newRoot, aliases: aliases);
    } catch (_) {
      if (indexMoved && relocateIndex != null) {
        final reverseAliases = {
          for (final entry in aliases.entries) entry.value: entry.key,
        };
        try {
          await relocateIndex(newRoot, oldRoot, reverseAliases);
        } catch (_) {
          // 保留原始迁移异常，避免回滚失败掩盖根因。
        }
      }
      rethrow;
    }
  }

  Future<void> relocateDirectory(
    String oldRoot,
    String newRoot, {
    Map<String, String> aliases = const {},
  }) => _lock.synchronized(() async {
    final current = await _read();
    final mappings = {...aliases, oldRoot: newRoot};
    final updated = <String, String?>{};
    final keyToPath = <String, String>{};
    var changed = false;
    for (final entry in current.entries) {
      var path = entry.key;
      for (final mapping in mappings.entries) {
        if (!galleryPathIsWithin(mapping.key, path)) continue;
        final root = normalizeGalleryFilePath(
          mapping.key,
        ).replaceAll(RegExp(r'[\\/]+$'), '');
        final relative = normalizeGalleryFilePath(
          path,
        ).substring(root.length).replaceFirst(RegExp(r'^[\\/]+'), '');
        final targetRoot = mapping.value.length > 1
            ? mapping.value.replaceAll(RegExp(r'[\\/]+$'), '')
            : mapping.value;
        path = relative.isEmpty
            ? targetRoot
            : '$targetRoot${Platform.pathSeparator}$relative';
        changed = true;
        break;
      }
      _putMerged(updated, keyToPath, path, entry.value);
    }
    if (changed) await _save(updated);
  });

  /// 仅迁移已有池项的路径，原样保留历史特征（含旧版无特征 `null`），
  /// 不得为旧记录或已被替换的文件重新签发删除授权。
  Future<void> relocatePaths(
    Map<String, String> moves, {
    Future<void> Function()? onRelocated,
  }) => _lock.synchronized(() async {
    if (moves.isEmpty) {
      if (onRelocated != null) await onRelocated();
      return;
    }
    final current = await _read();
    final before = Map.of(current);
    final movesByKey = {
      for (final entry in moves.entries)
        galleryFilePathKey(entry.key): entry.value,
    };
    final updated = <String, String?>{};
    final keyToPath = <String, String>{};
    var changed = false;
    for (final entry in current.entries) {
      final target = movesByKey[galleryFilePathKey(entry.key)];
      if (target == null) {
        _putMerged(updated, keyToPath, entry.key, entry.value);
        continue;
      }
      if (target != entry.key) changed = true;
      _putMerged(updated, keyToPath, target, entry.value);
    }
    if (changed) await _save(updated);
    if (onRelocated != null) {
      try {
        await onRelocated();
      } catch (_) {
        if (changed) await _save(before);
        rethrow;
      }
    }
  });

  Future<void> addAll(List<String> paths) => _lock.synchronized(() async {
    if (paths.isEmpty) return;
    final entries = await _read();
    final existingKeys = entries.keys.map(galleryFilePathKey).toSet();
    var changed = false;
    for (final path in paths) {
      if (!existingKeys.add(galleryFilePathKey(path))) continue;
      entries[path] = await _captureStamp(File(path));
      changed = true;
    }
    if (changed) await _save(entries);
  });

  Future<List<String>> removeAll(List<String> paths) => _remove(paths, null);

  Future<List<String>> _remove(
    List<String> paths,
    Future<void> Function(List<String> removed)? restoreIndex,
  ) => _lock.synchronized(() async {
    final entries = await _read();
    final before = Map.of(entries);
    final targetKeys = paths.map(galleryFilePathKey).toSet();
    final removed = <String>[
      for (final path in entries.keys)
        if (targetKeys.contains(galleryFilePathKey(path))) path,
    ];
    if (removed.isNotEmpty) {
      entries.removeWhere(
        (path, _) => targetKeys.contains(galleryFilePathKey(path)),
      );
      await _save(entries);
    }
    if (restoreIndex != null) {
      try {
        await restoreIndex(removed);
      } catch (_) {
        if (removed.isNotEmpty) await _save(before);
        rethrow;
      }
    }
    return removed;
  });

  Future<void> restore(
    List<String> paths,
    Future<void> Function() restoreIndex,
  ) async {
    await _remove(paths, (_) => restoreIndex());
  }

  Future<List<String>> restoreMatching(
    List<String> paths,
    Future<void> Function(List<String> removed) restoreIndex,
  ) => _remove(paths, restoreIndex);

  Future<void> clear() => _lock.synchronized(() => _save({}));

  static Future<List<String>> _resolveAllowedRoots(
    Iterable<String> allowedRoots,
  ) async {
    final resolved = <String>[];
    for (final rawRoot in allowedRoots) {
      final normalized = normalizeGalleryFilePath(rawRoot);
      if (normalized.isEmpty || !isAbsoluteGalleryPath(normalized)) continue;
      final absolute = p.normalize(p.absolute(normalized));
      try {
        final type = await FileSystemEntity.type(absolute);
        if (type != FileSystemEntityType.directory) continue;
        resolved.add(await Directory(absolute).resolveSymbolicLinks());
      } on FileSystemException {
        continue;
      }
    }
    return galleryDistinctRoots(resolved);
  }

  static bool _isWithinAnyRoot(String path, List<String> resolvedRoots) =>
      resolvedRoots.any((root) => galleryPathIsWithin(root, path));

  static Future<bool> _isMissingPathWithinRoots(
    String absolutePath,
    List<String> resolvedRoots,
  ) async {
    var ancestor = p.dirname(absolutePath);
    while (true) {
      final rawType = await FileSystemEntity.type(ancestor, followLinks: false);
      if (rawType == FileSystemEntityType.file) return false;
      final followedType = rawType == FileSystemEntityType.link
          ? await FileSystemEntity.type(ancestor)
          : rawType;
      if (rawType == FileSystemEntityType.link &&
          followedType != FileSystemEntityType.directory) {
        return false;
      }
      if (followedType == FileSystemEntityType.directory) {
        final realAncestor = await Directory(ancestor).resolveSymbolicLinks();
        return _isWithinAnyRoot(realAncestor, resolvedRoots);
      }
      final parent = p.dirname(ancestor);
      if (parent == ancestor) return false;
      ancestor = parent;
    }
  }

  static Future<bool> _allPathsWithinRoots(
    List<String> groupPaths,
    List<String> resolvedRoots, {
    required bool indexableImagesOnly,
  }) async {
    for (final rawPath in groupPaths) {
      final normalized = normalizeGalleryFilePath(rawPath);
      if (normalized.isEmpty || !isAbsoluteGalleryPath(normalized)) {
        return false;
      }
      final absolute = p.normalize(p.absolute(normalized));
      if (indexableImagesOnly && !isGalleryIndexableImage(absolute)) {
        return false;
      }
      try {
        final rawType = await FileSystemEntity.type(
          absolute,
          followLinks: false,
        );
        if (rawType == FileSystemEntityType.link) return false;
        if (rawType == FileSystemEntityType.notFound) {
          if (!await _isMissingPathWithinRoots(absolute, resolvedRoots)) {
            return false;
          }
          continue;
        }
        if (rawType != FileSystemEntityType.file) return false;
        final realFile = await File(absolute).resolveSymbolicLinks();
        if (!_isWithinAnyRoot(realFile, resolvedRoots)) return false;
        if (indexableImagesOnly && !isGalleryIndexableImage(realFile)) {
          return false;
        }
      } on FileSystemException {
        return false;
      }
    }
    return true;
  }

  /// 清理待删文件。生产启动必须经由
  /// `GalleryTrashService.cleanupPendingFilesForActiveSources()` 传入当前活跃来源。
  Future<int> cleanupPendingFiles({
    Iterable<String>? allowedRoots,
    bool indexableImagesOnly = true,
  }) async => (await _purge(
    null,
    allowedRoots: allowedRoots,
    indexableImagesOnly: indexableImagesOnly,
  )).length;

  /// 路径被复用或文件不可用时保留池项，用户仍可恢复并检查。
  Future<List<String>> purge([List<String>? paths]) => _purge(paths);

  Future<List<String>> _purge(
    List<String>? paths, {
    Iterable<String>? allowedRoots,
    bool indexableImagesOnly = false,
  }) => _lock.synchronized(() async {
    final resolvedRoots = allowedRoots == null
        ? null
        : await _resolveAllowedRoots(allowedRoots);
    if (resolvedRoots != null && resolvedRoots.isEmpty) return [];
    final entries = await _read();
    final grouped = <String, List<String>>{};
    for (final path in entries.keys) {
      grouped.putIfAbsent(galleryFilePathKey(path), () => []).add(path);
    }
    final targetKeys = paths == null
        ? grouped.keys.toList()
        : paths.map(galleryFilePathKey).toSet().toList();
    final removed = <String>[];
    for (final key in targetKeys) {
      final groupPaths = grouped[key];
      if (groupPaths == null || groupPaths.isEmpty) continue;
      if (indexableImagesOnly &&
          !groupPaths.every(
            (path) => isGalleryIndexableImage(
              p.normalize(normalizeGalleryFilePath(path)),
            ),
          )) {
        continue;
      }
      if (resolvedRoots != null &&
          !await _allPathsWithinRoots(
            groupPaths,
            resolvedRoots,
            indexableImagesOnly: indexableImagesOnly,
          )) {
        continue;
      }
      final file = File(
        resolvedRoots == null
            ? groupPaths.first
            : p.normalize(
                p.absolute(normalizeGalleryFilePath(groupPaths.first)),
              ),
      );
      try {
        final stat = await file.stat();
        if (stat.type != FileSystemEntityType.notFound) {
          if (stat.type != FileSystemEntityType.file) continue;
          if (resolvedRoots != null &&
              await FileSystemEntity.type(file.path, followLinks: false) !=
                  FileSystemEntityType.file) {
            continue;
          }
          final expected = entries[groupPaths.first];
          if (expected == null ||
              !groupPaths.every((path) => entries[path] == expected)) {
            continue;
          }
          // Legacy entries stored only size and mtime. New entries also
          // distinguish same-size replacements with a preserved mtime.
          final stamp = _stamp(stat);
          if (expected != stamp &&
              (!expected.startsWith('$stamp:') ||
                  await _captureStamp(file) != expected)) {
            continue;
          }
          await file.delete();
        }
        for (final path in groupPaths) {
          entries.remove(path);
        }
        removed.addAll(groupPaths);
      } on FileSystemException {
        continue;
      }
    }
    if (removed.isNotEmpty) await _save(entries);
    return removed;
  });
}
