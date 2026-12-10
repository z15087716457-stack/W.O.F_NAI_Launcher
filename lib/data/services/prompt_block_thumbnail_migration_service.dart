import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/storage/prompt_block_storage.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/prompt_block_thumbnails.dart';
import '../../core/utils/thumbnail_image_normalizer.dart';
import '../models/prompt_block/prompt_block.dart';

/// 块预览图托管目录迁移与存量压缩服务（幂等，自动在块库加载前执行）。
///
/// 职责：
/// 1. 首次升级时，将历史 `Documents/prompt_block_thumbnails/` 中的封面及附加图
///    （含归档块）按新压缩规格转存至启动器 `user-data/prompt_block_thumbnails/`，
///    同时压缩已在托管目录中但体积过大的未压缩 PNG；
/// 2. 写库前生成块数据 JSON 备份，所有新文件校验落盘并更新 Hive 后，才删除旧
///    `Documents` 副本；单张失败不阻塞其他块，且保留旗标未落盘以便下次重试；
/// 3. 日后整包挪盘导致 `user-data` 绝对路径变化时，自动按文件名将块预览图
///    重绑至新 `user-data/prompt_block_thumbnails/`，无需重新编码。
class PromptBlockThumbnailMigrationService {
  PromptBlockThumbnailMigrationService({
    required PromptBlockStorage blockStorage,
    Future<Directory> Function()? targetDirectoryProvider,
    Future<Directory?> Function()? legacyDirectoryProvider,
    Future<Directory> Function(Directory targetDir)? backupDirectoryProvider,
    int maxLongEdge = blockThumbnailMaxLongEdge,
    int jpegQuality = blockThumbnailJpegQuality,
    int targetDirRecompressThresholdBytes = _defaultTargetRecompressBytes,
    int? concurrency,
  }) : _blockStorage = blockStorage,
       _targetDirectoryProvider =
           targetDirectoryProvider ?? promptBlockThumbnailDirectory,
       _legacyDirectoryProvider =
           legacyDirectoryProvider ?? _defaultLegacyDirectory,
       _backupDirectoryProvider =
           backupDirectoryProvider ?? _defaultBackupDirectory,
       _maxLongEdge = maxLongEdge,
       _jpegQuality = jpegQuality,
       _targetDirRecompressThresholdBytes = targetDirRecompressThresholdBytes,
       _concurrency = concurrency ?? _defaultConcurrency();

  final PromptBlockStorage _blockStorage;
  final Future<Directory> Function() _targetDirectoryProvider;
  final Future<Directory?> Function() _legacyDirectoryProvider;
  final Future<Directory> Function(Directory targetDir)
  _backupDirectoryProvider;
  final int _maxLongEdge;
  final int _jpegQuality;
  final int _targetDirRecompressThresholdBytes;
  final int _concurrency;

  static const String doneMetaKey = 'promptBlockThumbnailStorageMigratedV1';
  static const String managedDirMetaKey = 'promptBlockThumbnailStorageDir';
  static const int _defaultTargetRecompressBytes = 512 * 1024;

  static const Set<String> _recompressibleExtensions = <String>{
    '.png',
    '.bmp',
    '.tif',
    '.tiff',
    '.tga',
  };

  static int _defaultConcurrency() =>
      math.max(1, math.min(4, Platform.numberOfProcessors ~/ 2));

  static Future<Directory?> _defaultLegacyDirectory() async {
    try {
      return await legacyPromptBlockThumbnailDirectory();
    } catch (_) {
      return null;
    }
  }

  static Future<Directory> _defaultBackupDirectory(Directory targetDir) async {
    return Directory(
      p.join(
        targetDir.parent.path,
        'hive',
        'backup_before_thumbnail_migration',
      ),
    );
  }

  /// 执行迁移或挪盘重绑；出错不阻塞应用启动。
  Future<void> run() async {
    Directory targetDir;
    try {
      targetDir = await _targetDirectoryProvider();
    } catch (_) {
      // 无插件绑定的纯单测环境无法解析目录，直接跳过且不落旗标。
      return;
    }

    final normalizedTarget = _canonicalPath(targetDir.path);
    final done = await _blockStorage.getMeta(doneMetaKey) == '1';
    final recordedDir = await _blockStorage.getMeta(managedDirMetaKey);
    final dirMatches =
        recordedDir != null && _pathEquals(recordedDir, normalizedTarget);

    if (done && dirMatches) return;

    try {
      if (done) {
        final relinked = await _relinkMovedThumbnails(
          targetDir: targetDir,
          previousManagedDir: recordedDir,
        );
        await _blockStorage.putMeta(managedDirMetaKey, normalizedTarget);
        if (relinked > 0) {
          AppLogger.i(
            'Relinked $relinked block thumbnails after launcher relocation '
                'to ${targetDir.path}',
            'PromptBlockThumbnailMigration',
          );
        }
        return;
      }

      final legacyDir = await _legacyDirectoryProvider();
      final result = await _migrateAndCompress(
        targetDir: targetDir,
        legacyDir: legacyDir,
      );
      if (result.failed == 0) {
        await _blockStorage.putMeta(doneMetaKey, '1');
        await _blockStorage.putMeta(managedDirMetaKey, normalizedTarget);
      }
      if (result.migrated > 0 ||
          result.relinked > 0 ||
          result.failed > 0 ||
          result.missing > 0) {
        AppLogger.i(
          'Block thumbnail migration finished: migrated=${result.migrated}, '
              'relinked=${result.relinked}, missing=${result.missing}, '
              'failed=${result.failed}, savedBytes=${result.savedBytes}',
          'PromptBlockThumbnailMigration',
        );
      }
    } catch (error, stackTrace) {
      AppLogger.e(
        'Block thumbnail migration failed',
        error,
        stackTrace,
        'PromptBlockThumbnailMigration',
      );
    }
  }

  Future<_MigrationStats> _migrateAndCompress({
    required Directory targetDir,
    required Directory? legacyDir,
  }) async {
    final blocks = await _blockStorage.getBlocks();
    if (blocks.isEmpty) {
      return const _MigrationStats();
    }

    final sameLegacyAndTarget =
        legacyDir != null && _pathEquals(legacyDir.path, targetDir.path);
    final effectiveLegacy = sameLegacyAndTarget ? null : legacyDir;

    // 收集所有块引用的去重路径，保证共享同一张预览图的多个块同步更新。
    final distinctPaths = <String, String>{};
    for (final block in blocks) {
      for (final image in block.thumbnails) {
        if (image.path.isEmpty) continue;
        distinctPaths.putIfAbsent(_pathKey(image.path), () => image.path);
      }
    }
    if (distinctPaths.isEmpty) {
      return const _MigrationStats();
    }

    final plannedTasks = <_MigrateFileTask>[];
    final replacements = <String, String>{};
    final legacyFilesToRemove = <String>{};
    final replacedTargetFilesToRemove = <String>{};
    final reservedStems = <String>{};

    var relinked = 0;
    var missing = 0;

    // 预先登记 targetDir 内已存在但不需要本次改写的 stem，避免命名冲突。
    for (final path in distinctPaths.values) {
      if (isPathWithinDirectory(path, targetDir.path) &&
          !await _shouldRecompressInTarget(path)) {
        reservedStems.add(p.basenameWithoutExtension(path).toLowerCase());
      }
    }

    for (final sourcePath in distinctPaths.values) {
      final inTarget = isPathWithinDirectory(sourcePath, targetDir.path);
      final inLegacy =
          effectiveLegacy != null &&
          isPathWithinDirectory(sourcePath, effectiveLegacy.path);

      if (inTarget) {
        final file = File(sourcePath);
        if (!await file.exists()) {
          final found = await _findExistingInTarget(targetDir, sourcePath);
          if (found != null) {
            replacements[_pathKey(sourcePath)] = found;
            relinked++;
          } else {
            missing++;
          }
          continue;
        }
        if (await _shouldRecompressInTarget(sourcePath)) {
          final stem = _allocateStem(sourcePath, reservedStems);
          plannedTasks.add(
            _MigrateFileTask(
              sourcePath: sourcePath,
              fileStem: stem,
              fromLegacy: false,
              inPlaceTarget: true,
            ),
          );
        }
        continue;
      }

      if (inLegacy) {
        final file = File(sourcePath);
        if (!await file.exists()) {
          // 上次迁移若在中途完成部分文件删除，此处尝试按同 stem 认领目标文件。
          final found = await _findExistingInTarget(targetDir, sourcePath);
          if (found != null) {
            replacements[_pathKey(sourcePath)] = found;
            relinked++;
          } else {
            missing++;
          }
          continue;
        }
        final stem = _allocateStem(sourcePath, reservedStems);
        plannedTasks.add(
          _MigrateFileTask(
            sourcePath: sourcePath,
            fileStem: stem,
            fromLegacy: true,
            inPlaceTarget: false,
          ),
        );
        continue;
      }

      // 托管目录之外：仅当原路径失效且父目录名为 prompt_block_thumbnails 时尝试重绑。
      if (!await File(sourcePath).exists() &&
          _looksLikeManagedFolder(sourcePath)) {
        final found = await _findExistingInTarget(targetDir, sourcePath);
        if (found != null) {
          replacements[_pathKey(sourcePath)] = found;
          relinked++;
        }
      }
    }

    var migrated = 0;
    var failed = 0;
    var savedBytes = 0;

    if (plannedTasks.isNotEmpty) {
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      final results = await _runBoundedPool<_MigrateFileTask, _TaskOutcome>(
        plannedTasks,
        concurrency: _concurrency,
        worker: (task) => _processOneTask(task, targetDir),
      );
      for (final outcome in results) {
        if (outcome.failed) {
          failed++;
          continue;
        }
        if (outcome.destinationPath == null) {
          continue;
        }
        final srcKey = _pathKey(outcome.sourcePath);
        if (!_pathEquals(outcome.sourcePath, outcome.destinationPath!)) {
          replacements[srcKey] = outcome.destinationPath!;
        }
        migrated++;
        savedBytes += outcome.savedBytes;
        if (outcome.fromLegacy) {
          legacyFilesToRemove.add(outcome.sourcePath);
        } else if (outcome.inPlaceTarget &&
            !_pathEquals(outcome.sourcePath, outcome.destinationPath!)) {
          replacedTargetFilesToRemove.add(outcome.sourcePath);
        }
      }
    }

    // 重建被更新路径的块列表。
    final modifiedBlocks = <PromptBlock>[];
    if (replacements.isNotEmpty) {
      for (final block in blocks) {
        final images = block.thumbnails;
        var changed = false;
        final updated = <PromptBlockThumbnail>[];
        for (final image in images) {
          final nextPath = replacements[_pathKey(image.path)];
          if (nextPath != null && nextPath != image.path) {
            changed = true;
            updated.add(image.copyWith(path: nextPath));
          } else {
            updated.add(image);
          }
        }
        if (changed) {
          modifiedBlocks.add(block.withThumbnails(updated));
        }
      }
    }

    // 写库前先做 JSON 快照备份，再一次性批量落盘 Hive。
    if (modifiedBlocks.isNotEmpty) {
      await _writePreMigrationBackup(blocks, targetDir);
      await _blockStorage.putBlocks(modifiedBlocks);
    }

    // 只有 Hive 写入成功后才清理旧文件，并二次确认没有任何剩余块仍引用它。
    final stillReferenced = <String>{};
    if (legacyFilesToRemove.isNotEmpty ||
        replacedTargetFilesToRemove.isNotEmpty) {
      final currentBlocks = await _blockStorage.getBlocks();
      for (final block in currentBlocks) {
        for (final image in block.thumbnails) {
          if (image.path.isNotEmpty) {
            stillReferenced.add(_pathKey(image.path));
          }
        }
      }
    }

    if (effectiveLegacy != null) {
      for (final oldPath in legacyFilesToRemove) {
        if (stillReferenced.contains(_pathKey(oldPath))) continue;
        if (!isPathWithinDirectory(oldPath, effectiveLegacy.path)) continue;
        await _safeDeleteFile(oldPath);
      }
      await _deleteDirectoryIfEmpty(effectiveLegacy);
    }

    for (final oldTargetPath in replacedTargetFilesToRemove) {
      if (stillReferenced.contains(_pathKey(oldTargetPath))) continue;
      if (!isPathWithinDirectory(oldTargetPath, targetDir.path)) continue;
      await _safeDeleteFile(oldTargetPath);
    }

    return _MigrationStats(
      migrated: migrated,
      relinked: relinked,
      missing: missing,
      failed: failed,
      savedBytes: savedBytes,
    );
  }

  Future<int> _relinkMovedThumbnails({
    required Directory targetDir,
    required String? previousManagedDir,
  }) async {
    if (!await targetDir.exists()) return 0;
    final blocks = await _blockStorage.getBlocks();
    if (blocks.isEmpty) return 0;

    final modifiedBlocks = <PromptBlock>[];
    var relinked = 0;

    for (final block in blocks) {
      final images = block.thumbnails;
      if (images.isEmpty) continue;
      var changed = false;
      final updated = <PromptBlockThumbnail>[];
      for (final image in images) {
        final path = image.path;
        if (path.isEmpty || isPathWithinDirectory(path, targetDir.path)) {
          updated.add(image);
          continue;
        }
        final wasPreviousManaged =
            previousManagedDir != null &&
            isPathWithinDirectory(path, previousManagedDir);
        if (!wasPreviousManaged && !_looksLikeManagedFolder(path)) {
          updated.add(image);
          continue;
        }
        if (await File(path).exists()) {
          updated.add(image);
          continue;
        }
        final candidate = await _findExistingInTarget(targetDir, path);
        if (candidate != null) {
          changed = true;
          relinked++;
          updated.add(image.copyWith(path: candidate));
        } else {
          updated.add(image);
        }
      }
      if (changed) {
        modifiedBlocks.add(block.withThumbnails(updated));
      }
    }

    if (modifiedBlocks.isNotEmpty) {
      await _blockStorage.putBlocks(modifiedBlocks);
    }
    return relinked;
  }

  Future<bool> _shouldRecompressInTarget(String path) async {
    final ext = p.extension(path).toLowerCase();
    if (!_recompressibleExtensions.contains(ext)) return false;
    final file = File(path);
    if (!await file.exists()) return false;
    final length = await file.length();
    return length > _targetDirRecompressThresholdBytes;
  }

  Future<_TaskOutcome> _processOneTask(
    _MigrateFileTask task,
    Directory targetDir,
  ) async {
    try {
      final sourceFile = File(task.sourcePath);
      final sourceBytes = await sourceFile.readAsBytes();
      final sourceLength = sourceBytes.length;

      String destPath;
      try {
        destPath = await savePromptBlockThumbnailToDirectory(
          sourceBytes,
          targetDir,
          fileStem: task.fileStem,
          maxLongEdge: _maxLongEdge,
          jpegQuality: _jpegQuality,
        );
      } on FormatException {
        if (task.inPlaceTarget) {
          // 目标目录内的非标准图原地保留，不改路径。
          return _TaskOutcome(
            sourcePath: task.sourcePath,
            destinationPath: null,
            fromLegacy: false,
            inPlaceTarget: true,
            savedBytes: 0,
          );
        }
        // 无法解码但真实存在于旧目录的文件，回退为字节复制搬出 C 盘。
        final ext = p.extension(task.sourcePath);
        final fallbackPath = p.join(targetDir.path, '${task.fileStem}$ext');
        final tempFile = File('$fallbackPath.${const Uuid().v4()}.tmp');
        try {
          await tempFile.writeAsBytes(sourceBytes, flush: true);
          final targetFile = File(fallbackPath);
          if (await targetFile.exists()) {
            await targetFile.delete();
          }
          await tempFile.rename(fallbackPath);
        } catch (_) {
          await _safeDeleteFile(tempFile.path);
          rethrow;
        }
        destPath = fallbackPath;
      }

      final destFile = File(destPath);
      if (!await destFile.exists()) {
        return _TaskOutcome.failure(task.sourcePath);
      }
      final destLength = await destFile.length();
      if (destLength <= 0) {
        await _safeDeleteFile(destPath);
        return _TaskOutcome.failure(task.sourcePath);
      }

      return _TaskOutcome(
        sourcePath: task.sourcePath,
        destinationPath: destPath,
        fromLegacy: task.fromLegacy,
        inPlaceTarget: task.inPlaceTarget,
        savedBytes: math.max(0, sourceLength - destLength),
      );
    } catch (error, stackTrace) {
      AppLogger.w(
        'Failed to migrate block thumbnail ${task.sourcePath}: $error',
        'PromptBlockThumbnailMigration',
      );
      AppLogger.d('$stackTrace', 'PromptBlockThumbnailMigration');
      return _TaskOutcome.failure(task.sourcePath);
    }
  }

  Future<void> _writePreMigrationBackup(
    List<PromptBlock> originalBlocks,
    Directory targetDir,
  ) async {
    try {
      final backupDir = await _backupDirectoryProvider(targetDir);
      if (!await backupDir.exists()) {
        await backupDir.create(recursive: true);
      }
      final snapshotFile = File(
        p.join(backupDir.path, 'blocks_before_thumbnail_migration.json'),
      );
      if (await snapshotFile.exists()) {
        // 保留首次迁移前的原始快照，避免重试覆盖最初始状态。
        return;
      }
      final payload = jsonEncode({
        'createdAt': DateTime.now().toIso8601String(),
        'targetDirectory': targetDir.path,
        'blockCount': originalBlocks.length,
        'blocks': originalBlocks.map((b) => b.toJson()).toList(),
      });
      final tempFile = File('${snapshotFile.path}.tmp');
      await tempFile.writeAsString(payload, flush: true);
      await tempFile.rename(snapshotFile.path);
    } catch (error) {
      AppLogger.w(
        'Could not write pre-migration thumbnail backup snapshot: $error',
        'PromptBlockThumbnailMigration',
      );
    }
  }

  Future<String?> _findExistingInTarget(
    Directory targetDir,
    String sourcePath,
  ) async {
    if (!await targetDir.exists()) return null;
    final exactName = p.basename(sourcePath);
    final stem = p.basenameWithoutExtension(sourcePath);
    final candidates = <String>[
      p.join(targetDir.path, exactName),
      p.join(targetDir.path, '$stem.jpg'),
      p.join(targetDir.path, '$stem.png'),
    ];
    for (final candidate in candidates) {
      final file = File(candidate);
      if (await file.exists() && await file.length() > 0) {
        return file.path;
      }
    }
    return null;
  }

  String _allocateStem(String sourcePath, Set<String> reservedStems) {
    final baseStem = p.basenameWithoutExtension(sourcePath);
    var candidate = baseStem.isEmpty ? const Uuid().v4() : baseStem;
    var index = 1;
    while (!reservedStems.add(candidate.toLowerCase())) {
      candidate = '${baseStem}_$index';
      index++;
    }
    return candidate;
  }

  bool _looksLikeManagedFolder(String path) =>
      p.basename(p.dirname(path)).toLowerCase() ==
      promptBlockThumbnailsFolderName;

  Future<void> _safeDeleteFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> _deleteDirectoryIfEmpty(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      if (await dir.list(followLinks: false).isEmpty) {
        await dir.delete();
      }
    } catch (_) {}
  }

  static String _canonicalPath(String path) => p.normalize(p.absolute(path));

  static String _pathKey(String path) {
    final normalized = p.normalize(path);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static bool _pathEquals(String a, String b) =>
      _pathKey(p.absolute(a)) == _pathKey(p.absolute(b));

  static Future<List<R>> _runBoundedPool<T, R>(
    List<T> items, {
    required int concurrency,
    required Future<R> Function(T item) worker,
  }) async {
    if (items.isEmpty) return const [];
    final results = List<R?>.filled(items.length, null);
    var nextIndex = 0;
    final workerCount = math.min(math.max(1, concurrency), items.length);

    Future<void> runWorker() async {
      while (true) {
        final current = nextIndex++;
        if (current >= items.length) return;
        results[current] = await worker(items[current]);
      }
    }

    await Future.wait(List.generate(workerCount, (_) => runWorker()));
    return results.cast<R>();
  }
}

class _MigrateFileTask {
  const _MigrateFileTask({
    required this.sourcePath,
    required this.fileStem,
    required this.fromLegacy,
    required this.inPlaceTarget,
  });

  final String sourcePath;
  final String fileStem;
  final bool fromLegacy;
  final bool inPlaceTarget;
}

class _TaskOutcome {
  const _TaskOutcome({
    required this.sourcePath,
    required this.destinationPath,
    required this.fromLegacy,
    required this.inPlaceTarget,
    required this.savedBytes,
  }) : failed = false;

  const _TaskOutcome.failure(this.sourcePath)
    : destinationPath = null,
      fromLegacy = false,
      inPlaceTarget = false,
      savedBytes = 0,
      failed = true;

  final String sourcePath;
  final String? destinationPath;
  final bool fromLegacy;
  final bool inPlaceTarget;
  final int savedBytes;
  final bool failed;
}

class _MigrationStats {
  const _MigrationStats({
    this.migrated = 0,
    this.relinked = 0,
    this.missing = 0,
    this.failed = 0,
    this.savedBytes = 0,
  });

  final int migrated;
  final int relinked;
  final int missing;
  final int failed;
  final int savedBytes;
}
