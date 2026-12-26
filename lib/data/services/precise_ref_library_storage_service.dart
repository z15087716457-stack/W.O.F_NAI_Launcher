import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../core/enums/precise_ref_type.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/display_thumbnail_utils.dart';
import '../../core/utils/gallery_path_utils.dart';
import '../../core/utils/precise_ref_library_path_helper.dart';
import '../models/precise_ref/precise_ref_library_entry.dart';

part 'precise_ref_library_storage_service.g.dart';

class InvalidPreciseRefImageException implements Exception {
  const InvalidPreciseRefImageException();

  @override
  String toString() => 'Unsupported or corrupt image data';
}

/// Classification result produced when inspecting or linking reference entries
/// from a previous installation across one or more directories.
class PreciseRefMigrationReport {
  const PreciseRefMigrationReport({
    this.recoverable = const {},
    this.alreadyLinked = const [],
    this.needsRelocation = const [],
    this.skipped = const [],
    this.failures = const {},
  });

  /// Entry ID -> resolved existing image path on disk.
  final Map<String, String> recoverable;
  final List<String> alreadyLinked;
  final List<String> needsRelocation;
  final List<String> skipped;

  /// Entry ID -> reason code (`unmanaged_file` | `missing_file` | `duplicate`).
  final Map<String, String> failures;

  List<String> get linkedIds => recoverable.keys.toList(growable: false);
}

/// Injectable filesystem boundary used by storage recovery tests.
class PreciseRefLibraryFileSystem {
  const PreciseRefLibraryFileSystem();

  Future<void> writeBytes(String path, Uint8List bytes) async {
    await File(path).writeAsBytes(bytes, flush: true);
  }

  Future<Uint8List> readBytes(String path) => File(path).readAsBytes();

  Future<bool> exists(String path) => File(path).exists();

  Future<void> delete(String path) => File(path).delete();

  Future<void> rename(String from, String to) async {
    await File(from).rename(to);
  }

  Stream<FileSystemEntity> list(String directory) =>
      Directory(directory).list();
}

/// 精准参考库存储服务
///
/// 原图以独立文件落盘，Hive 保存轻量元数据与按需读取的展示缩略图缓存。
class PreciseRefLibraryStorageService {
  PreciseRefLibraryStorageService({
    String? overrideDirectory,
    PreciseRefLibraryFileSystem fileSystem =
        const PreciseRefLibraryFileSystem(),
  }) : _overrideDirectory = overrideDirectory,
       _fileSystem = fileSystem;

  static const String entriesBoxName = 'precise_ref_library_entries';
  static const String _thumbnailCacheBoxName =
      'precise_ref_library_thumbnails_v2';
  static const String _legacyThumbnailCacheBoxName =
      'precise_ref_library_thumbnails_v1';
  static const String _importingMarker = '.importing-';
  static const String _deletingMarker = '.deleting-';
  static const String _tag = 'PreciseRefLibrary';
  static final RegExp _managedImageFileName = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.(png|jpe?g|webp|gif|bmp)$',
    caseSensitive: false,
  );

  final String? _overrideDirectory;
  final PreciseRefLibraryFileSystem _fileSystem;
  Box<PreciseRefLibraryEntry>? _entriesBox;
  LazyBox<Uint8List>? _thumbnailCacheBox;
  LazyBox<Uint8List>? _legacyThumbnailCacheBox;
  Future<void>? _initFuture;
  final Map<String, Future<Uint8List?>> _thumbnailLoadsById = {};
  final Set<String> _deletingIds = {};

  /// 初始化（注册 Adapter、打开 box 并修复中断操作留下的暂存文件）。
  Future<void> init() {
    return _initFuture ??= _doInit().catchError((Object e, StackTrace s) {
      _initFuture = null;
      AppLogger.e('精准参考库存储初始化失败', e, s, _tag);
      throw e;
    });
  }

  static void registerEntryAdapter() {
    if (!Hive.isAdapterRegistered(26)) {
      Hive.registerAdapter(PreciseRefLibraryEntryAdapter());
    }
  }

  Future<void> _doInit() async {
    registerEntryAdapter();
    _entriesBox ??= await Hive.openBox<PreciseRefLibraryEntry>(entriesBoxName);
    _thumbnailCacheBox ??= await Hive.openLazyBox<Uint8List>(
      _thumbnailCacheBoxName,
    );
    await _reconcileStorage();
  }

  /// 获取原图保存目录（确保存在）。
  Future<String> _resolveImageDirectory() async {
    final dir =
        _overrideDirectory ??
        await PreciseRefLibraryPathHelper.instance.getPath();
    await PreciseRefLibraryPathHelper.instance.ensurePathExists(dir);
    return dir;
  }

  /// 按字节魔数检测受支持的图片扩展名。
  static String detectImageExtension(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return '.png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return '.jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return '.webp';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61) {
      return '.gif';
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return '.bmp';
    }
    throw const InvalidPreciseRefImageException();
  }

  /// 获取全部条目。
  Future<List<PreciseRefLibraryEntry>> getAllEntries() async {
    await init();
    return _entriesBox!.values.toList();
  }

  /// Classify managed reference originals across every discovered folder
  /// without moving, modifying, or deleting any file on disk.
  Future<PreciseRefMigrationReport> inspectExistingEntries(
    Iterable<PreciseRefLibraryEntry> entries,
    Iterable<String> sourceFolders, {
    required String? targetFolder,
    Map<String, String> replacements = const {},
    bool checkExistingBox = true,
  }) async {
    if (checkExistingBox) {
      await init();
    }
    final normalizedReplacements = <String, String>{
      for (final entry in replacements.entries)
        _pathKey(entry.key): p.normalize(entry.value),
    };
    final replacementRoots = <({String rawOld, String keyOld, String newPath})>[
      for (final entry in replacements.entries)
        (
          rawOld: p.normalize(entry.key),
          keyOld: _pathKey(entry.key),
          newPath: p.normalize(entry.value),
        ),
    ]..sort((a, b) => b.keyOld.length.compareTo(a.keyOld.length));
    String? resolveReplacementDir(String dir) {
      final dirKey = _pathKey(dir);
      final exact = normalizedReplacements[dirKey];
      if (exact != null) return exact;
      for (final mapping in replacementRoots) {
        if (!galleryPathIsWithin(mapping.rawOld, dir)) continue;
        final normalizedOld = normalizeGalleryFilePath(
          mapping.rawOld,
        ).replaceAll(RegExp(r'[\\/]+$'), '');
        final normalizedDir = normalizeGalleryFilePath(dir);
        final relative = normalizedDir
            .substring(normalizedOld.length)
            .replaceFirst(RegExp(r'^[\\/]+'), '');
        final targetRoot = mapping.newPath.length > 1
            ? mapping.newPath.replaceAll(RegExp(r'[\\/]+$'), '')
            : mapping.newPath;
        return relative.isEmpty ? targetRoot : p.join(targetRoot, relative);
      }
      return null;
    }

    final allowedKeys = <String>{
      for (final folder in sourceFolders) _pathKey(folder),
      if (targetFolder != null && targetFolder.isNotEmpty)
        _pathKey(targetFolder),
    };
    final box = checkExistingBox || Hive.isBoxOpen(entriesBoxName)
        ? _entriesBox
        : null;
    final seenIds = <String>{};
    final recoverable = <String, String>{};
    final alreadyLinked = <String>[];
    final needsRelocation = <String>[];
    final skipped = <String>[];
    final failures = <String, String>{};

    for (final entry in entries) {
      if (!seenIds.add(entry.id)) {
        skipped.add(entry.id);
        failures.putIfAbsent(entry.id, () => 'duplicate');
        continue;
      }
      final name = p.basename(entry.imagePath);
      final entryDir = p.normalize(p.dirname(entry.imagePath));
      final entryDirKey = _pathKey(entryDir);
      if (!_managedImageFileName.hasMatch(name) ||
          p.basenameWithoutExtension(name) != entry.id) {
        skipped.add(entry.id);
        failures[entry.id] = 'unmanaged_file';
        continue;
      }
      final replacedDir = resolveReplacementDir(entryDir);
      if (!allowedKeys.contains(entryDirKey) && replacedDir == null) {
        skipped.add(entry.id);
        failures[entry.id] = 'outside_known_folders';
        continue;
      }
      final candidates = <String>[
        if (replacedDir != null) p.join(replacedDir, name),
        if (targetFolder != null &&
            targetFolder.isNotEmpty &&
            entryDirKey == _pathKey(targetFolder))
          p.join(targetFolder, name),
        p.join(entryDir, name),
        if (targetFolder != null && targetFolder.isNotEmpty)
          p.join(targetFolder, name),
      ];
      String? resolvedPath;
      final checked = <String>{};
      for (final candidate in candidates) {
        final key = _pathKey(candidate);
        if (!checked.add(key)) continue;
        if (await _fileSystem.exists(candidate)) {
          resolvedPath = candidate;
          break;
        }
      }
      if (box != null && box.containsKey(entry.id)) {
        final current = box.get(entry.id);
        final currentExists =
            current != null &&
            current.imagePath.isNotEmpty &&
            await _fileSystem.exists(current.imagePath);
        if (currentExists) {
          alreadyLinked.add(entry.id);
        } else {
          // 既有条目断链时不静默覆写，显式报告需重定位以便人工确认。
          needsRelocation.add(entry.id);
          failures[entry.id] = resolvedPath != null
              ? 'existing_broken_link'
              : 'missing_file';
        }
        continue;
      }
      if (resolvedPath != null) {
        recoverable[entry.id] = resolvedPath;
      } else {
        needsRelocation.add(entry.id);
        failures[entry.id] = 'missing_file';
      }
    }

    return PreciseRefMigrationReport(
      recoverable: Map.unmodifiable(recoverable),
      alreadyLinked: List.unmodifiable(alreadyLinked),
      needsRelocation: List.unmodifiable(needsRelocation),
      skipped: List.unmodifiable(skipped),
      failures: Map.unmodifiable(failures),
    );
  }

  /// Link managed originals across every discovered folder confirmed in the
  /// migration preview, keeping existing files untouched in place.
  Future<PreciseRefMigrationReport> linkExistingEntriesFromFolders(
    Iterable<PreciseRefLibraryEntry> entries,
    Iterable<String> sourceFolders,
    String targetFolder, {
    Map<String, String> replacements = const {},
  }) async {
    await init();
    final report = await inspectExistingEntries(
      entries,
      sourceFolders,
      targetFolder: targetFolder,
      replacements: replacements,
      checkExistingBox: true,
    );
    final byId = <String, PreciseRefLibraryEntry>{};
    for (final entry in entries) {
      byId.putIfAbsent(entry.id, () => entry);
    }
    final linked = <String, PreciseRefLibraryEntry>{};
    for (final item in report.recoverable.entries) {
      if (_entriesBox!.containsKey(item.key)) continue;
      final entry = byId[item.key];
      if (entry != null) {
        linked[item.key] = entry.copyWith(imagePath: item.value);
      }
    }
    if (linked.isNotEmpty) await _entriesBox!.putAll(linked);
    return PreciseRefMigrationReport(
      recoverable: Map.unmodifiable({
        for (final id in linked.keys) id: report.recoverable[id]!,
      }),
      alreadyLinked: report.alreadyLinked,
      needsRelocation: report.needsRelocation,
      skipped: report.skipped,
      failures: report.failures,
    );
  }

  /// Link managed originals under the folder confirmed in the migration preview.
  Future<List<String>> linkExistingEntries(
    Iterable<PreciseRefLibraryEntry> entries,
    String sourceFolder,
    String targetFolder,
  ) async {
    final report = await linkExistingEntriesFromFolders(entries, [
      sourceFolder,
    ], targetFolder);
    return report.linkedIds;
  }

  /// 从图片字节导入新条目。
  ///
  /// 图片先写入带 importing 标记的暂存文件。元数据持久化成功后再原子重命名，
  /// 启动对账可以恢复进程中断留下的任一阶段。
  Future<PreciseRefLibraryEntry> importFromBytes(
    Uint8List bytes, {
    required String name,
    PreciseRefType type = PreciseRefType.characterAndStyle,
    double strength = 1.0,
    double fidelity = 1.0,
    bool? preferSameOutfit,
  }) async {
    await init();
    final extension = detectImageExtension(bytes);
    final thumbnail = await DisplayThumbnailUtils.normalize(bytes);
    if (thumbnail == null || thumbnail.isEmpty) {
      throw const InvalidPreciseRefImageException();
    }

    final dir = await _resolveImageDirectory();
    final id = const Uuid().v4();
    final filePath = p.join(dir, '$id$extension');
    final stagingPath =
        '$filePath$_importingMarker${DateTime.now().microsecondsSinceEpoch}';
    final entry = PreciseRefLibraryEntry.create(
      id: id,
      name: name,
      imagePath: filePath,
      type: type,
      strength: strength,
      fidelity: fidelity,
      preferSameOutfit: preferSameOutfit,
    );

    var metadataWritten = false;
    try {
      await _fileSystem.writeBytes(stagingPath, bytes);
      await _entriesBox!.put(id, entry);
      metadataWritten = true;
      await _fileSystem.rename(stagingPath, filePath);
    } catch (e, s) {
      var metadataRolledBack = !metadataWritten;
      if (metadataWritten) {
        try {
          await _entriesBox!.delete(id);
          metadataRolledBack = true;
        } catch (rollbackError, rollbackStack) {
          AppLogger.e('回滚精准参考元数据失败', rollbackError, rollbackStack, _tag);
        }
      }
      if (metadataRolledBack) {
        await _deleteIfExists(stagingPath);
      }
      AppLogger.e('精准参考入库失败', e, s, _tag);
      rethrow;
    }

    try {
      await _thumbnailCacheBox!.put(id, thumbnail);
    } catch (e) {
      AppLogger.w('保存精准参考缩略图失败: $e', _tag);
    }

    AppLogger.i('精准参考入库: ${entry.name} ($id)', _tag);
    return entry;
  }

  /// 更新条目元数据（不触碰磁盘文件）。
  Future<PreciseRefLibraryEntry?> updateEntry(
    String id, {
    String? name,
    PreciseRefType? type,
    double? strength,
    double? fidelity,
    bool? preferSameOutfit,
    bool resetPreferSameOutfit = false,
  }) async {
    await init();
    final entry = _entriesBox!.get(id);
    if (entry == null) return null;

    final trimmedName = name?.trim();
    final updated = entry.copyWith(
      name: (trimmedName == null || trimmedName.isEmpty)
          ? entry.name
          : trimmedName,
      typeIndex: type?.index ?? entry.typeIndex,
      strength: strength ?? entry.strength,
      fidelity: fidelity ?? entry.fidelity,
      preferSameOutfit:
          preferSameOutfit ??
          (resetPreferSameOutfit || (type != null && type != entry.type)
              ? null
              : entry.preferSameOutfit),
    );
    await _entriesBox!.put(id, updated);
    return updated;
  }

  /// 删除条目（元数据 + 缩略图缓存 + 磁盘文件）。
  ///
  /// 原图先重命名为 deleting 暂存文件；若元数据删除失败则立即恢复。
  /// 进程中断时，启动对账会根据元数据是否仍存在决定恢复或清理暂存文件。
  Future<bool> deleteEntry(String id) async {
    await init();
    final entry = _entriesBox!.get(id);
    if (entry == null) return false;

    _deletingIds.add(id);
    String? tombstonePath;
    try {
      if (await _fileSystem.exists(entry.imagePath)) {
        tombstonePath =
            '${entry.imagePath}$_deletingMarker'
            '${DateTime.now().microsecondsSinceEpoch}';
        try {
          await _fileSystem.rename(entry.imagePath, tombstonePath);
        } catch (e, s) {
          AppLogger.e('暂存待删除精准参考原图失败', e, s, _tag);
          return false;
        }
      }

      try {
        await _entriesBox!.delete(id);
      } catch (e, s) {
        await _restoreStagedFile(entry.imagePath, tombstonePath);
        AppLogger.e('删除精准参考元数据失败', e, s, _tag);
        rethrow;
      }

      try {
        await _thumbnailCacheBox!.delete(id);
      } catch (e) {
        AppLogger.w('删除精准参考缩略图缓存失败: $e', _tag);
      }
      if (tombstonePath != null) {
        await _deleteIfExists(tombstonePath);
      }
      return true;
    } finally {
      _deletingIds.remove(id);
    }
  }

  Future<PreciseRefLibraryEntry?> setFavorite(String id, bool favorite) async {
    await init();
    final entry = _entriesBox!.get(id);
    if (entry == null) return null;
    final updated = entry.copyWith(isFavorite: favorite);
    await _entriesBox!.put(id, updated);
    return updated;
  }

  /// 切换收藏状态。
  Future<PreciseRefLibraryEntry?> toggleFavorite(String id) async {
    await init();
    final entry = _entriesBox!.get(id);
    if (entry == null) return null;
    final updated = entry.toggleFavorite();
    await _entriesBox!.put(id, updated);
    return updated;
  }

  /// 记录一次使用。
  Future<PreciseRefLibraryEntry?> recordUsage(String id) async {
    await init();
    final entry = _entriesBox!.get(id);
    if (entry == null) return null;
    final updated = entry.recordUsage();
    await _entriesBox!.put(id, updated);
    return updated;
  }

  /// 获取展示缩略图（LazyBox 缓存优先，未命中时生成并回写）。
  Future<Uint8List?> getDisplayThumbnail(String id) async {
    try {
      await init();
      if (_deletingIds.contains(id)) return null;

      final cached = await _thumbnailCacheBox!.get(id);
      if (cached != null && cached.isNotEmpty) {
        return cached;
      }

      final activeLoad = _thumbnailLoadsById[id];
      if (activeLoad != null) return await activeLoad;

      final load = _loadAndCacheDisplayThumbnail(id);
      _thumbnailLoadsById[id] = load;
      try {
        return await load;
      } finally {
        if (identical(_thumbnailLoadsById[id], load)) {
          _thumbnailLoadsById.remove(id);
        }
      }
    } catch (e, s) {
      AppLogger.e('加载精准参考缩略图失败', e, s, _tag);
      return null;
    }
  }

  Future<Uint8List?> _loadAndCacheDisplayThumbnail(String id) async {
    if (_deletingIds.contains(id)) return null;
    final bytes = await readImageBytes(id);
    final thumbnail = bytes == null
        ? null
        : await DisplayThumbnailUtils.normalize(bytes);
    if (_deletingIds.contains(id) || _entriesBox!.get(id) == null) {
      return null;
    }
    if (thumbnail == null) {
      // Keep a legacy preview available when its original cannot be read.
      if (_legacyThumbnailCacheBox == null) {
        if (!await Hive.boxExists(_legacyThumbnailCacheBoxName)) return null;
        _legacyThumbnailCacheBox = await Hive.openLazyBox<Uint8List>(
          _legacyThumbnailCacheBoxName,
        );
      }
      return _legacyThumbnailCacheBox!.get(id);
    }
    await _thumbnailCacheBox!.put(id, thumbnail);
    return thumbnail;
  }

  /// 读取原图字节（文件丢失返回 null）。
  Future<Uint8List?> readImageBytes(String id) async {
    await init();
    if (_deletingIds.contains(id)) return null;
    final entry = _entriesBox!.get(id);
    if (entry == null) return null;
    try {
      if (!await _fileSystem.exists(entry.imagePath)) {
        AppLogger.w('精准参考原图文件丢失: ${entry.imagePath}', _tag);
        return null;
      }
      return await _fileSystem.readBytes(entry.imagePath);
    } catch (e) {
      AppLogger.w('读取精准参考原图失败: $e', _tag);
      return null;
    }
  }

  Future<void> _reconcileStorage() async {
    try {
      final directory = await _resolveImageDirectory();
      final entries = _entriesBox!.values.toList();
      final entryIds = entries.map((entry) => entry.id).toSet();
      final referencedPaths = entries
          .map((entry) => _pathKey(entry.imagePath))
          .toSet();

      final orphanCacheKeys = _thumbnailCacheBox!.keys
          .where((key) => key is! String || !entryIds.contains(key))
          .toList();
      if (orphanCacheKeys.isNotEmpty) {
        await _thumbnailCacheBox!.deleteAll(orphanCacheKeys);
      }

      final directories = _overrideDirectory != null
          ? [directory]
          : await PreciseRefLibraryPathHelper.instance.getReadPaths();
      // Only this installation's private directory owns unclaimed staging files.
      final privatePath =
          _overrideDirectory ??
          await PreciseRefLibraryPathHelper.instance.getDefaultPath();
      for (final path in directories) {
        final private = _pathKey(path) == _pathKey(privatePath);
        await for (final entity in _fileSystem.list(path)) {
          if (entity is! File) continue;
          await _reconcileFile(entity.path, referencedPaths, private);
        }
      }
    } catch (e, s) {
      AppLogger.e('精准参考库存储对账失败', e, s, _tag);
    }
  }

  Future<void> _reconcileFile(
    String filePath,
    Set<String> referencedPaths,
    bool private,
  ) async {
    try {
      // A completed original may have been moved here before its catalog.
      final name = p.basename(filePath);
      final markerIndex = _stagingMarkerIndex(name);
      if (markerIndex < 0) return;
      final original = name.substring(0, markerIndex);
      if (!_managedImageFileName.hasMatch(original)) return;
      final originalPath = p.join(p.dirname(filePath), original);
      final isReferenced = referencedPaths.contains(_pathKey(originalPath));
      if (!private && !isReferenced) return;
      if (isReferenced && !await _fileSystem.exists(originalPath)) {
        await _fileSystem.rename(filePath, originalPath);
      } else {
        await _fileSystem.delete(filePath);
      }
    } catch (e) {
      AppLogger.w('清理精准参考孤立文件失败: $filePath ($e)', _tag);
    }
  }

  static int _stagingMarkerIndex(String filePath) {
    final importingIndex = filePath.lastIndexOf(_importingMarker);
    final deletingIndex = filePath.lastIndexOf(_deletingMarker);
    return importingIndex > deletingIndex ? importingIndex : deletingIndex;
  }

  static String _pathKey(String path) {
    final normalized = p.normalize(p.absolute(path));
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  Future<void> _restoreStagedFile(
    String originalPath,
    String? stagedPath,
  ) async {
    if (stagedPath == null ||
        !await _fileSystem.exists(stagedPath) ||
        await _fileSystem.exists(originalPath)) {
      return;
    }
    try {
      await _fileSystem.rename(stagedPath, originalPath);
    } catch (e, s) {
      AppLogger.e('恢复精准参考原图失败', e, s, _tag);
    }
  }

  Future<void> _deleteIfExists(String path) async {
    try {
      if (await _fileSystem.exists(path)) {
        await _fileSystem.delete(path);
      }
    } catch (e) {
      AppLogger.w('清理精准参考暂存文件失败: $path ($e)', _tag);
    }
  }

  /// 关闭 box（测试用）。
  Future<void> close() async {
    await _entriesBox?.close();
    await _thumbnailCacheBox?.close();
    await _legacyThumbnailCacheBox?.close();
    _entriesBox = null;
    _thumbnailCacheBox = null;
    _legacyThumbnailCacheBox = null;
    _initFuture = null;
    _thumbnailLoadsById.clear();
    _deletingIds.clear();
  }
}

@Riverpod(keepAlive: true)
PreciseRefLibraryStorageService preciseRefLibraryStorageService(Ref ref) {
  return PreciseRefLibraryStorageService();
}
