import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/utils/gallery_path_utils.dart';

/// DB 管理图库可见性，删除池保留入池时的文件特征，供重启与手动清理复核。
class GalleryDeletePoolStore {
  const GalleryDeletePoolStore();

  static final _changes = StreamController<void>.broadcast();
  static final _lock = Lock();
  Stream<void> get changes => _changes.stream;

  static String _stamp(FileStat stat) =>
      '${stat.size}:${stat.modified.microsecondsSinceEpoch}';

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
      if (!await prefs.setString(StorageKeys.galleryDeletePool, jsonEncode(entries))) {
        throw StateError('Failed to persist gallery delete pool');
      }
    } catch (_) {
      await prefs.reload();
      rethrow;
    }
    _changes.add(null);
  }

  Future<List<String>> load() async => (await _read()).keys.toList();

  Future<void> relocateDirectory(
    String oldRoot,
    String newRoot, {
    Map<String, String> aliases = const {},
  }) => _lock.synchronized(() async {
    final current = await _read();
    final mappings = {...aliases, oldRoot: newRoot};
    final updated = <String, String?>{};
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
        path = '${mapping.value}${Platform.pathSeparator}$relative';
        changed = true;
        break;
      }
      updated[path] = entry.value;
    }
    if (changed) await _save(updated);
  });

  Future<void> addAll(List<String> paths) => _lock.synchronized(() async {
    if (paths.isEmpty) return;
    final entries = await _read();
    for (final path in paths) {
      if (entries.containsKey(path)) continue;
      final stat = await FileStat.stat(path);
      entries[path] = stat.type == FileSystemEntityType.file
          ? _stamp(stat)
          : null;
    }
    await _save(entries);
  });

  Future<List<String>> removeAll(List<String> paths) => _remove(paths, null);

  Future<List<String>> _remove(
    List<String> paths,
    Future<void> Function()? restoreIndex,
  ) => _lock.synchronized(() async {
    final entries = await _read();
    final before = Map.of(entries);
    final removed = paths.where(entries.containsKey).toSet();
    if (removed.isNotEmpty) {
      entries.removeWhere((path, _) => removed.contains(path));
      await _save(entries);
    }
    if (restoreIndex != null) {
      try {
        await restoreIndex();
      } catch (_) {
        if (removed.isNotEmpty) await _save(before);
        rethrow;
      }
    }
    return removed.toList();
  });

  Future<void> restore(
    List<String> paths,
    Future<void> Function() restoreIndex,
  ) async {
    await _remove(paths, restoreIndex);
  }

  Future<void> clear() => _lock.synchronized(() => _save({}));

  Future<int> cleanupPendingFiles() async => (await purge()).length;

  /// 路径被复用或文件不可用时保留池项，用户仍可恢复并检查。
  Future<List<String>> purge([List<String>? paths]) =>
      _lock.synchronized(() async {
        final entries = await _read();
        final removed = <String>[];
        for (final path in paths?.toSet() ?? entries.keys.toSet()) {
          if (!entries.containsKey(path)) continue;
          final file = File(path);
          try {
            final stat = await file.stat();
            if (stat.type != FileSystemEntityType.notFound) {
              if (stat.type != FileSystemEntityType.file ||
                  _stamp(stat) != entries[path]) {
                continue;
              }
              await file.delete();
            }
            entries.remove(path);
            removed.add(path);
          } on FileSystemException {
            continue;
          }
        }
        if (removed.isNotEmpty) await _save(entries);
        return removed;
      });
}
