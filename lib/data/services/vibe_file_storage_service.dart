import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/utils/app_logger.dart';
import '../../core/utils/file_name_sanitizer.dart';
import '../../core/utils/novelai_vibe_codec.dart';
import '../../core/utils/vibe_export_utils.dart';
import '../../core/utils/vibe_file_parser.dart';
import '../../core/utils/vibe_library_path_helper.dart';
import '../models/vibe/vibe_library_entry.dart';
import '../models/vibe/vibe_reference.dart';

class VibeFolderSyncResult {
  const VibeFolderSyncResult({
    required this.scannedCount,
    required this.upsertedCount,
    required this.deletedCount,
    required this.failedCount,
    required this.errors,
  });

  final int scannedCount;
  final int upsertedCount;
  final int deletedCount;
  final int failedCount;
  final List<String> errors;
}

class VibeStoredImportParams {
  const VibeStoredImportParams({
    required this.strength,
    required this.infoExtracted,
  });

  final double strength;
  final double infoExtracted;
}

/// Vibe 文件系统存储服务
///
/// 负责 vibes 文件夹内的文件读写、重命名、删除以及与 Hive 条目的同步。
class VibeFileStorageService {
  static const String _singleFileExtension = '.naiv4vibe';
  static const String _bundleFileExtension = '.naiv4vibebundle';
  static const String _tag = 'VibeFileStorage';

  /// Store an already parsed original file without discarding other models or
  /// encoding variants. A fresh native filename never overwrites a library file.
  Future<String> saveOriginalVibeFile(
    Uint8List bytes, {
    required String name,
    required bool bundle,
  }) async {
    final directory = await _ensureVibeDirectory();
    return _writeNewFile(
      directory,
      name,
      bundle ? _bundleFileExtension : _singleFileExtension,
      bytes,
    );
  }

  // Reserve the actual path exclusively. Two simultaneous exports can both
  // observe the same name as unused before either has finished writing.
  Future<String> _writeNewFile(
    String directory,
    String name,
    String extension,
    List<int> bytes,
  ) async {
    while (true) {
      final filename = await _generateUniqueFileName(
        directory,
        name,
        extension,
      );
      final file = File(p.join(directory, filename));
      try {
        await file.create(exclusive: true);
      } on PathExistsException {
        continue;
      }
      try {
        await file.writeAsBytes(bytes, flush: true);
        return file.path;
      } catch (_) {
        if (await file.exists()) await file.delete();
        rethrow;
      }
    }
  }

  /// 保存单个 Vibe 到 .naiv4vibe 文件
  Future<String> saveVibeToFile(
    VibeReference vibe, {
    String? customName,
    String defaultModel = 'nai-diffusion-4-full',
    Map<String, dynamic>? preservedEncodings,
  }) async {
    final directoryPath = await _ensureVibeDirectory();
    final baseName = _normalizeFileBaseName(customName ?? vibe.displayName);
    try {
      final jsonString = _buildNaiv4VibeJson(
        vibe,
        displayName: customName ?? vibe.displayName,
        defaultModel: defaultModel,
        preservedEncodings: preservedEncodings,
      );
      final filePath = await _writeNewFile(
        directoryPath,
        baseName,
        _singleFileExtension,
        utf8.encode(jsonString),
      );
      AppLogger.i('Vibe 文件保存成功: $filePath', _tag);
      return filePath;
    } catch (e, stackTrace) {
      AppLogger.e('保存 Vibe 文件失败: $baseName', e, stackTrace, _tag);
      rethrow;
    }
  }

  /// 覆盖单个 .naiv4vibe 文件，但尽量保留已有结构和其他模型编码
  Future<void> overwriteVibeFile(
    String filePath,
    VibeReference vibe, {
    required String displayName,
    String defaultModel = 'nai-diffusion-4-full',
    Map<String, dynamic>? preservedEncodings,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw StateError('Vibe 文件不存在: $filePath');
    }

    final extension = p.extension(filePath).toLowerCase();
    if (extension != _singleFileExtension) {
      throw UnsupportedError('仅支持覆盖单个 $_singleFileExtension 文件');
    }

    Map<String, dynamic> jsonData;
    try {
      final existingJson = await file.readAsString();
      final decoded = jsonDecode(existingJson);
      jsonData = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{};
    } on FormatException {
      jsonData = <String, dynamic>{};
    }

    final vibeForFile = vibe.normalizedForLibraryStorage();
    final replacement = NovelAiVibeCodec.buildSingleMap(
      vibeForFile,
      name: displayName,
      fallbackModel: defaultModel,
      preservedEncodings: preservedEncodings,
    );
    _mergeCompatibleImageEncodings(jsonData, replacement);

    final content = NovelAiVibeCodec.encodeJson(replacement);
    await _writeFileAtomically(
      filePath,
      (staged) => staged.writeAsString(content, flush: true),
    );
    AppLogger.i('Vibe 文件覆盖成功: $filePath', _tag);
  }

  /// 原子恢复 Vibe 文件原始字节（用于批量保存或参数更新失败后的回滚）。
  Future<void> restoreVibeFileBytes(String filePath, Uint8List bytes) async {
    await _writeFileAtomically(
      filePath,
      (staged) => staged.writeAsBytes(bytes, flush: true),
    );
    AppLogger.i('Vibe 文件已回滚恢复: $filePath', _tag);
  }

  Future<void> _writeFileAtomically(
    String filePath,
    Future<void> Function(File stagedFile) writeStaged,
  ) async {
    final targetFile = File(filePath);
    final parentDir = targetFile.parent;
    if (!await parentDir.exists()) {
      await parentDir.create(recursive: true);
    }
    final parent = await parentDir.resolveSymbolicLinks();
    final staging = await Directory(parent).createTemp('.vibe-write-');
    final staged = File(p.join(staging.path, 'staged.tmp'));
    try {
      await writeStaged(staged);
      // Both paths are on the same volume. Keep the old file in place until
      // the flushed replacement is ready, even if the process stops here.
      await staged.rename(filePath);
    } finally {
      try {
        if (await staged.exists()) await staged.delete();
        await staging.delete();
      } on FileSystemException catch (e) {
        AppLogger.w('Could not clean Vibe staging directory: $e', _tag);
      }
    }
  }

  /// 保存多个 Vibe 到 .naiv4vibebundle 文件
  Future<String> saveBundleToFile(
    List<VibeReference> vibes, {
    String? bundleName,
    String defaultModel = NovelAiVibeCodec.defaultModel,
    List<Map<String, dynamic>?>? preservedEncodings,
  }) async {
    if (vibes.isEmpty) {
      throw ArgumentError('vibes 不能为空');
    }

    final directoryPath = await _ensureVibeDirectory();
    final baseName = _normalizeFileBaseName(bundleName ?? 'vibe-bundle');
    try {
      final jsonString = _buildBundleJson(
        vibes,
        defaultModel: defaultModel,
        preservedEncodings: preservedEncodings,
      );
      final filePath = await _writeNewFile(
        directoryPath,
        baseName,
        _bundleFileExtension,
        utf8.encode(jsonString),
      );
      AppLogger.i('Vibe Bundle 保存成功: $filePath', _tag);
      return filePath;
    } catch (e, stackTrace) {
      AppLogger.e('保存 Vibe Bundle 失败: $baseName', e, stackTrace, _tag);
      rethrow;
    }
  }

  /// 用完整新文件替换库条目；索引提交失败时恢复原文件。
  Future<void> replaceLibraryFile({
    required String previousPath,
    required String name,
    required List<VibeReference> vibes,
    required bool bundle,
    required Future<void> Function(String filePath) onCommit,
    List<Map<String, dynamic>?>? preservedEncodings,
  }) async {
    if (vibes.isEmpty || (!bundle && vibes.length != 1)) {
      throw ArgumentError('Invalid replacement reference count');
    }
    final extension = bundle ? _bundleFileExtension : _singleFileExtension;
    final targetPath = p.setExtension(previousPath, extension);
    final samePath = _normalizePath(targetPath) == _normalizePath(previousPath);
    if (!samePath && await File(targetPath).exists()) {
      throw FileSystemException(
        'Replacement target already exists',
        targetPath,
      );
    }
    final parent = await Directory(
      p.dirname(previousPath),
    ).resolveSymbolicLinks();
    final staging = await Directory(parent).createTemp('.vibe-replace-');
    final staged = File(p.join(staging.path, 'replacement.tmp'));
    final backup = File(p.join(staging.path, 'previous.tmp'));
    var movedPrevious = false;
    var installed = false;
    var retainStaging = false;
    try {
      final content = bundle
          ? _buildBundleJson(
              vibes,
              defaultModel: NovelAiVibeCodec.defaultModel,
              preservedEncodings: preservedEncodings,
            )
          : _buildNaiv4VibeJson(
              vibes.single,
              displayName: name,
              defaultModel: NovelAiVibeCodec.defaultModel,
              preservedEncodings:
                  preservedEncodings != null && preservedEncodings.isNotEmpty
                  ? preservedEncodings.first
                  : null,
            );
      await staged.writeAsString(content, flush: true);
      if (await File(previousPath).exists()) {
        await File(previousPath).rename(backup.path);
        movedPrevious = true;
      }
      await staged.rename(targetPath);
      installed = true;
      await onCommit(targetPath);
    } catch (error) {
      try {
        if (installed) await File(targetPath).delete();
        if (movedPrevious) await backup.rename(previousPath);
      } catch (rollbackError) {
        retainStaging = true;
        throw StateError(
          '$error; Vibe replacement rollback failed: $rollbackError; retained: ${staging.path}',
        );
      }
      rethrow;
    } finally {
      if (!retainStaging) {
        if (!p.isWithin(parent, p.absolute(staging.path))) {
          throw StateError('Vibe replacement staging escaped its parent');
        }
        await staging.delete(recursive: true);
      }
    }
  }

  /// 覆盖已有 .naiv4vibebundle 文件
  Future<void> overwriteBundleFile(
    String filePath,
    List<VibeReference> vibes, {
    String defaultModel = NovelAiVibeCodec.defaultModel,
  }) async {
    if (vibes.isEmpty) {
      throw ArgumentError('vibes 不能为空');
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw StateError('Vibe Bundle 文件不存在: $filePath');
    }

    final extension = p.extension(filePath).toLowerCase();
    if (extension != _bundleFileExtension) {
      throw UnsupportedError('仅支持覆盖 $_bundleFileExtension 文件');
    }

    try {
      final replacement = NovelAiVibeCodec.buildBundleMap(
        vibes,
        fallbackModel: defaultModel,
      );
      // Editing one child must retain compatible encodings for other models
      // and information levels, including the untouched bundle children.
      Object? existing;
      try {
        existing = jsonDecode(await file.readAsString());
      } on FormatException {
        // Keep the existing native repair path for a corrupt bundle file.
      }
      final previous = existing is Map ? existing['vibes'] : null;
      if (previous is List) {
        final nextList = replacement['vibes'] as List;
        for (var i = 0; i < nextList.length; i++) {
          final next = nextList[i] as Map<String, dynamic>;
          final old =
              previous
                  .whereType<Map>()
                  .where((v) => _isCompatibleVibeMap(v, next))
                  .firstOrNull ??
              (i < previous.length && previous[i] is Map
                  ? previous[i] as Map
                  : null);
          if (old != null) {
            _mergeCompatibleImageEncodings(
              Map<String, dynamic>.from(old),
              next,
            );
          }
        }
      }
      await _writeFileAtomically(
        filePath,
        (staged) => staged.writeAsString(
          NovelAiVibeCodec.encodeJson(replacement),
          flush: true,
        ),
      );
      AppLogger.i('Vibe Bundle 文件覆盖成功: $filePath', _tag);
    } catch (e, stackTrace) {
      AppLogger.e('覆盖 Vibe Bundle 失败: $filePath', e, stackTrace, _tag);
      rethrow;
    }
  }

  /// 从文件读取 Vibe 数据
  ///
  /// 对 bundle 文件返回第一个可用 Vibe。
  Future<VibeReference?> loadVibeFromFile(
    String filePath, {
    String? preferredModel,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        AppLogger.w('文件不存在: $filePath', _tag);
        return null;
      }

      final bytes = await file.readAsBytes();
      final fileName = p.basename(filePath);
      final extension = p.extension(fileName).toLowerCase();

      if (extension == _singleFileExtension &&
          !VibeExportUtils.validateNaiv4VibeJson(utf8.decode(bytes))) {
        AppLogger.w('文件格式校验失败: $filePath', _tag);
      }

      final references = await VibeFileParser.parseFile(
        fileName,
        bytes,
        preferredModel: preferredModel,
      );
      if (references.isEmpty) {
        AppLogger.w('未解析到 Vibe 数据: $filePath', _tag);
        return null;
      }

      return references.first;
    } catch (e, stackTrace) {
      AppLogger.e('读取 Vibe 文件失败: $filePath', e, stackTrace, _tag);
      return null;
    }
  }

  /// 读取文件内全部 Vibe 及完整多模型 `encodings` 映射。
  Future<List<ParsedVibeItem>> loadDetailedVibesFromFile(
    String filePath, {
    String? preferredModel,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return const [];
      final bytes = await file.readAsBytes();
      return await VibeFileParser.parseFileDetailed(
        p.basename(filePath),
        bytes,
        preferredModel: preferredModel,
      );
    } catch (e, stackTrace) {
      AppLogger.e('读取详细 Vibe 文件失败: $filePath', e, stackTrace, _tag);
      return const [];
    }
  }

  /// 读取磁盘 Vibe / Bundle 文件中每条 Vibe 的多模型 `encodings` 映射。
  Future<List<Map<String, dynamic>?>> loadFileEncodings(String filePath) async {
    try {
      final extension = p.extension(filePath).toLowerCase();
      if (extension != _singleFileExtension &&
          extension != _bundleFileExtension) {
        return const [];
      }
      final file = File(filePath);
      if (!await file.exists()) return const [];
      final decoded = jsonDecode(await file.readAsString());
      return _extractEncodingsFromDecodedFile(decoded);
    } catch (_) {
      return const [];
    }
  }

  /// 同步读取磁盘 Vibe / Bundle 文件的 `encodings` 映射，仅用于无异步上下文时的状态兜底。
  static List<Map<String, dynamic>?> readFileEncodingsSync(String filePath) {
    try {
      final extension = p.extension(filePath).toLowerCase();
      if (extension != _singleFileExtension &&
          extension != _bundleFileExtension) {
        return const [];
      }
      final file = File(filePath);
      if (!file.existsSync()) return const [];
      final decoded = jsonDecode(file.readAsStringSync());
      return _extractEncodingsFromDecodedFile(decoded);
    } catch (_) {
      return const [];
    }
  }

  static List<Map<String, dynamic>?> _extractEncodingsFromDecodedFile(
    Object? decoded,
  ) {
    if (decoded is! Map) return const [];
    final vibes = decoded['vibes'];
    if (vibes is List) {
      return [
        for (final item in vibes)
          item is Map
              ? NovelAiVibeCodec.extractEncodingsMap(
                  Map<String, dynamic>.from(item),
                )
              : null,
      ];
    }
    return [
      NovelAiVibeCodec.extractEncodingsMap(Map<String, dynamic>.from(decoded)),
    ];
  }

  /// 轻量读取文件里保存的导入参数。
  ///
  /// 用于列表页/导入页纠正 Hive 中的旧参数快照，避免回读整份重对象。
  Future<VibeStoredImportParams?> loadImportParams(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return null;
      }

      final extension = p.extension(filePath).toLowerCase();
      if (extension != _singleFileExtension &&
          extension != _bundleFileExtension) {
        return null;
      }

      final jsonString = await file.readAsString();
      final decoded = jsonDecode(jsonString);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }

      final importInfo = switch (extension) {
        _singleFileExtension =>
          (decoded['importInfo'] as Map?)?.cast<String, dynamic>(),
        _bundleFileExtension => _extractBundleImportInfo(decoded),
        _ => null,
      };

      if (importInfo == null) {
        return null;
      }

      return VibeStoredImportParams(
        strength: _extractStoredStrength(importInfo, 0.6),
        infoExtracted: _extractStoredInfoExtracted(importInfo, 0.7),
      );
    } catch (e, stackTrace) {
      AppLogger.e('读取 Vibe 导入参数失败: $filePath', e, stackTrace, _tag);
      return null;
    }
  }

  /// 删除 Vibe 文件
  Future<bool> deleteVibeFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return true;
      }
      await file.delete();
      AppLogger.i('删除 Vibe 文件成功: $filePath', _tag);
      return true;
    } catch (e, stackTrace) {
      AppLogger.e('删除 Vibe 文件失败: $filePath', e, stackTrace, _tag);
      return false;
    }
  }

  /// 重命名 Vibe 文件（自动处理文件名冲突）
  Future<String?> renameVibeFile(String oldPath, String newName) async {
    try {
      final oldFile = File(oldPath);
      if (!await oldFile.exists()) {
        AppLogger.w('重命名失败，文件不存在: $oldPath', _tag);
        return null;
      }

      final extension = p.extension(oldPath).toLowerCase();
      final targetExtension = extension == _bundleFileExtension
          ? _bundleFileExtension
          : _singleFileExtension;
      final baseName = _normalizeFileBaseName(newName);
      final directoryPath = p.dirname(oldPath);
      final uniqueFileName = await _generateUniqueFileName(
        directoryPath,
        baseName,
        targetExtension,
      );
      final newPath = p.join(directoryPath, uniqueFileName);

      await oldFile.rename(newPath);
      AppLogger.i('重命名 Vibe 文件成功: $oldPath -> $newPath', _tag);
      return newPath;
    } catch (e, stackTrace) {
      AppLogger.e('重命名 Vibe 文件失败: $oldPath', e, stackTrace, _tag);
      return null;
    }
  }

  /// 从 bundle 中批量提取 vibe。
  ///
  /// 导入多个子 Vibe 时必须走这个入口，避免按索引重复读取和解析整份 bundle。
  Future<List<VibeReference>> extractVibesFromBundle(
    String bundlePath, {
    int startIndex = 0,
    int? limit,
    String? preferredModel,
  }) async {
    try {
      final file = File(bundlePath);
      if (!await file.exists()) {
        AppLogger.w('Bundle 文件不存在: $bundlePath', _tag);
        return const [];
      }

      final safeStartIndex = startIndex < 0 ? 0 : startIndex;
      final safeLimit = limit == null || limit >= 0 ? limit : 0;
      if (safeLimit == 0) {
        return const [];
      }

      final bytes = await file.readAsBytes();
      final vibes = await VibeFileParser.fromBundle(
        p.basename(bundlePath),
        bytes,
        preferredModel: preferredModel,
      );

      if (safeStartIndex >= vibes.length) {
        AppLogger.w(
          'Bundle 起始索引越界: $safeStartIndex, length: ${vibes.length}',
          _tag,
        );
        return const [];
      }

      final endIndex = safeLimit == null
          ? vibes.length
          : (safeStartIndex + safeLimit)
                .clamp(safeStartIndex, vibes.length)
                .toInt();
      return vibes.sublist(safeStartIndex, endIndex);
    } catch (e, stackTrace) {
      AppLogger.e('从 Bundle 批量提取 Vibe 失败: $bundlePath', e, stackTrace, _tag);
      return const [];
    }
  }

  /// 从 bundle 中提取单个 vibe
  Future<VibeReference?> extractVibeFromBundle(
    String bundlePath,
    int index, {
    String? preferredModel,
  }) async {
    if (index < 0) {
      AppLogger.w('Bundle 索引越界: $index', _tag);
      return null;
    }

    final vibes = await extractVibesFromBundle(
      bundlePath,
      startIndex: index,
      limit: 1,
      preferredModel: preferredModel,
    );
    return vibes.isEmpty ? null : vibes.first;
  }

  /// 从 bundle 中提取前 N 个缩略图
  Future<List<Uint8List>> extractPreviewsFromBundle(
    String bundlePath, {
    int maxCount = 4,
  }) async {
    if (maxCount <= 0) return const [];

    try {
      final file = File(bundlePath);
      if (!await file.exists()) {
        AppLogger.w('Bundle 文件不存在: $bundlePath', _tag);
        return const [];
      }

      final jsonString = await file.readAsString();
      final data = jsonDecode(jsonString) as Map<String, dynamic>;
      final vibesRaw = data['vibes'];
      // 类型验证：确保 vibes 是列表
      if (vibesRaw is! List<dynamic>) {
        AppLogger.w('Bundle 文件格式错误: vibes 不是列表', _tag);
        return const [];
      }
      final previews = <Uint8List>[];

      for (final item in vibesRaw.take(maxCount)) {
        // 类型验证：确保每个元素是 Map
        if (item is! Map<String, dynamic>) {
          AppLogger.w('Bundle 文件格式错误: vibe 条目不是对象', _tag);
          continue;
        }

        final thumbnail =
            _decodeBase64Image(item['thumbnail']) ??
            _decodeBase64Image(item['image']);
        if (thumbnail != null) previews.add(thumbnail);
      }

      return previews;
    } catch (e, stackTrace) {
      AppLogger.e('提取 Bundle 缩略图失败: $bundlePath', e, stackTrace, _tag);
      return const [];
    }
  }

  Uint8List? _decodeBase64Image(String? base64String) {
    if (base64String == null || base64String.isEmpty) return null;
    try {
      final commaIndex = base64String.startsWith('data:')
          ? base64String.indexOf(',')
          : -1;
      final payload = commaIndex >= 0
          ? base64String.substring(commaIndex + 1)
          : base64String;
      return base64Decode(payload);
    } catch (_) {
      return null;
    }
  }

  /// 获取 vibes 文件夹中所有 Vibe 文件
  Future<List<FileSystemEntity>> _listVibeFiles(String directoryPath) async {
    final entities = await Directory(directoryPath).list().toList();
    return entities.where((entity) {
      if (entity is! File) return false;
      final extension = p.extension(entity.path).toLowerCase();
      return extension == _singleFileExtension ||
          extension == _bundleFileExtension;
    }).toList();
  }

  /// 扫描文件夹并与 Hive 条目同步（不直接操作 Hive）
  Future<VibeFolderSyncResult> syncFolderToHive({
    required List<VibeLibraryEntry> existingEntries,
    required Future<void> Function(VibeLibraryEntry entry) onUpsertEntry,
    Future<void> Function(VibeLibraryEntry entry)? onDeleteEntry,
  }) async {
    final errors = <String>[];
    var scannedCount = 0;
    var upsertedCount = 0;
    var deletedCount = 0;
    var failedCount = 0;

    final existingPathMap = <String, VibeLibraryEntry>{
      for (final entry in existingEntries)
        if (entry.filePath != null && entry.filePath!.isNotEmpty)
          _normalizePath(entry.filePath!): entry,
    };

    final currentPathSet = <String>{};
    final helper = VibeLibraryPathHelper.instance;
    final directories = await helper.getReadPaths();
    final currentRoot = _normalizePath(directories.first);
    // A never-used default need not exist yet. A missing directory referenced
    // by stored entries remains a read failure, never an empty-library deletion.
    if (!helper.hasCustomPath &&
        !await Directory(directories.first).exists() &&
        !existingPathMap.keys.any(
          (path) => _normalizePath(p.dirname(path)) == currentRoot,
        )) {
      directories.removeAt(0);
    }
    final files = [
      for (final path in directories) ...await _listVibeFiles(path),
    ];
    final roots = directories.map(_normalizePath).toSet();

    // 分批并行处理文件，避免同时打开太多文件句柄
    const batchSize = 4;
    final fileList = files.whereType<File>().toList();

    for (var i = 0; i < fileList.length; i += batchSize) {
      final batch = fileList.sublist(
        i,
        i + batchSize > fileList.length ? fileList.length : i + batchSize,
      );

      // 并行处理当前批次
      final batchResults = await Future.wait(
        batch.map((entity) async {
          final filePath = entity.path;
          final normalizedPath = _normalizePath(filePath);

          try {
            final existingEntry = existingPathMap[normalizedPath];
            final discovered = await _buildEntryFromFile(
              filePath,
              existingEntry,
            );

            return (
              path: normalizedPath,
              entry: discovered,
              error: discovered == null ? '解析失败: $filePath' : null,
            );
          } catch (e, stackTrace) {
            AppLogger.e('同步文件到 Hive 条目失败: $filePath', e, stackTrace, _tag);
            return (
              path: normalizedPath,
              entry: null,
              error: '同步失败: $filePath, error: $e',
            );
          }
        }),
      );

      // 处理批次结果
      for (final result in batchResults) {
        scannedCount++;
        currentPathSet.add(result.path);

        if (result.error != null) {
          failedCount++;
          errors.add(result.error!);
        } else if (result.entry != null) {
          await onUpsertEntry(result.entry!);
          upsertedCount++;
        }
      }
    }

    // 删除已不存在的条目
    if (onDeleteEntry != null) {
      for (final entry in existingEntries) {
        final filePath = entry.filePath;
        if (filePath == null || filePath.isEmpty) continue;
        if (!roots.contains(_normalizePath(p.dirname(filePath)))) continue;

        final normalizedPath = _normalizePath(filePath);
        if (currentPathSet.contains(normalizedPath)) continue;

        try {
          await onDeleteEntry(entry);
          deletedCount++;
        } catch (e, stackTrace) {
          failedCount++;
          errors.add('删除失效条目失败: $filePath, error: $e');
          AppLogger.e('删除失效条目失败: $filePath', e, stackTrace, _tag);
        }
      }
    }

    return VibeFolderSyncResult(
      scannedCount: scannedCount,
      upsertedCount: upsertedCount,
      deletedCount: deletedCount,
      failedCount: failedCount,
      errors: errors,
    );
  }

  Future<VibeLibraryEntry?> _buildEntryFromFile(
    String filePath,
    VibeLibraryEntry? existingEntry,
  ) async {
    try {
      final extension = p.extension(filePath).toLowerCase();
      final fallbackName = p.basenameWithoutExtension(filePath);

      if (extension == _bundleFileExtension) {
        return await _buildBundleEntryFromFile(
          filePath,
          fallbackName,
          existingEntry,
        );
      }

      final vibe = await loadVibeFromFile(filePath);
      if (vibe == null) return null;

      return _mergeWithExistingEntry(
        generatedEntry: _buildSingleEntry(filePath, fallbackName, vibe),
        existingEntry: existingEntry,
        filePath: filePath,
      );
    } catch (e, stackTrace) {
      AppLogger.e('构建条目失败: $filePath', e, stackTrace, _tag);
      return null;
    }
  }

  Future<VibeLibraryEntry?> _buildBundleEntryFromFile(
    String filePath,
    String fallbackName,
    VibeLibraryEntry? existingEntry,
  ) async {
    final file = File(filePath);
    final bytes = await file.readAsBytes();
    final vibes = await VibeFileParser.fromBundle(p.basename(filePath), bytes);
    if (vibes.isEmpty) return null;

    final previews = await extractPreviewsFromBundle(filePath);
    final names = vibes.map((item) => item.displayName).toList(growable: false);
    final generatedEntry = _buildBundleEntry(filePath, fallbackName, vibes);

    final encodings = vibes.map((v) => v.vibeEncoding).toList(growable: false);
    final strengths = vibes.map((v) => v.strength).toList(growable: false);
    final infoExtracted = vibes
        .map((v) => v.infoExtracted)
        .toList(growable: false);
    final encodingModels = vibes
        .map((v) => v.encodingModel)
        .toList(growable: false);

    return _mergeWithExistingEntry(
      generatedEntry: generatedEntry,
      existingEntry: existingEntry,
      filePath: filePath,
    ).copyWith(
      bundleId: existingEntry?.bundleId ?? p.basenameWithoutExtension(filePath),
      bundledVibeNames: names,
      bundledVibePreviews: previews.isEmpty
          ? existingEntry?.bundledVibePreviews
          : previews,
      bundledVibeEncodings: encodings,
      bundledVibeStrengths: strengths,
      bundledVibeInfoExtracted: infoExtracted,
      bundledVibeEncodingModels: encodingModels,
    );
  }

  VibeLibraryEntry _buildBundleEntry(
    String filePath,
    String fileName,
    List<VibeReference> references,
  ) {
    final firstVibe = references.first;

    return VibeLibraryEntry.fromVibeReference(
      name: fileName,
      vibeData: firstVibe,
      thumbnail: firstVibe.thumbnail,
      filePath: filePath,
      isFavorite: false,
    );
  }

  VibeLibraryEntry _buildSingleEntry(
    String filePath,
    String fileName,
    VibeReference reference,
  ) {
    return VibeLibraryEntry.fromVibeReference(
      name: fileName,
      vibeData: reference,
      thumbnail: reference.thumbnail,
      filePath: filePath,
      isFavorite: false,
    );
  }

  VibeLibraryEntry _mergeWithExistingEntry({
    required VibeLibraryEntry generatedEntry,
    required VibeLibraryEntry? existingEntry,
    required String filePath,
  }) {
    if (existingEntry == null) {
      return generatedEntry.copyWith(filePath: filePath);
    }

    // 保留用户设置的元数据，但 name 保持与文件名一致（用户可以通过重命名文件来重命名条目）
    return generatedEntry.copyWith(
      id: existingEntry.id,
      categoryId: existingEntry.categoryId,
      tags: existingEntry.tags,
      isFavorite: existingEntry.isFavorite,
      usedCount: existingEntry.usedCount,
      lastUsedAt: existingEntry.lastUsedAt,
      createdAt: existingEntry.createdAt,
      thumbnail: existingEntry.thumbnail,
      filePath: filePath,
      bundleId: existingEntry.bundleId,
      bundledVibeNames: existingEntry.bundledVibeNames,
      bundledVibePreviews: existingEntry.bundledVibePreviews,
      bundledVibeEncodings: existingEntry.bundledVibeEncodings,
      bundledVibeStrengths: existingEntry.bundledVibeStrengths,
      bundledVibeInfoExtracted: existingEntry.bundledVibeInfoExtracted,
      bundledVibeEncodingModels: existingEntry.bundledVibeEncodingModels,
    );
  }

  Future<String> _ensureVibeDirectory() async {
    final path = await VibeLibraryPathHelper.instance.getPath();

    try {
      final directory = Directory(path);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
        AppLogger.i('创建 Vibe 文件目录: $path', _tag);
      }
      return path;
    } catch (e, stackTrace) {
      AppLogger.e('创建 Vibe 文件目录失败: $path', e, stackTrace, _tag);
      rethrow;
    }
  }

  Future<String> _generateUniqueFileName(
    String directory,
    String baseName,
    String extension,
  ) async {
    final normalizedBaseName = _normalizeFileBaseName(baseName);
    var candidate = '$normalizedBaseName$extension';
    var counter = 2;

    while (await FileSystemEntity.type(
          p.join(directory, candidate),
          followLinks: false,
        ) !=
        FileSystemEntityType.notFound) {
      candidate = '$normalizedBaseName ($counter)$extension';
      counter++;
    }

    return candidate;
  }

  String _normalizePath(String filePath) {
    return p.normalize(filePath).toLowerCase();
  }

  String _normalizeFileBaseName(String name) {
    return FileNameSanitizer.sanitize(name, fallback: 'vibe', maxLength: 120);
  }

  Map<String, dynamic>? _extractBundleImportInfo(
    Map<String, dynamic> jsonData,
  ) {
    final vibes = jsonData['vibes'] as List<dynamic>?;
    if (vibes == null || vibes.isEmpty) {
      return null;
    }

    final first = vibes.first;
    if (first is! Map) {
      return null;
    }

    return (first['importInfo'] as Map?)?.cast<String, dynamic>();
  }

  double _extractStoredStrength(
    Map<String, dynamic>? importInfo,
    double defaultValue,
  ) {
    final strengthValue = importInfo?['strength'];
    return switch (strengthValue) {
      final double v => VibeReference.sanitizeStrength(v),
      final int v => VibeReference.sanitizeStrength(v.toDouble()),
      final String v => VibeReference.sanitizeStrength(
        double.tryParse(v) ?? defaultValue,
      ),
      _ => defaultValue,
    };
  }

  double _extractStoredInfoExtracted(
    Map<String, dynamic>? importInfo,
    double defaultValue,
  ) {
    final infoValue = importInfo?['information_extracted'];
    return switch (infoValue) {
      final double v => VibeReference.sanitizeInfoExtracted(v),
      final int v => VibeReference.sanitizeInfoExtracted(v.toDouble()),
      final String v => VibeReference.sanitizeInfoExtracted(
        double.tryParse(v) ?? defaultValue,
      ),
      _ => defaultValue,
    };
  }

  String _buildNaiv4VibeJson(
    VibeReference vibe, {
    required String displayName,
    required String defaultModel,
    Map<String, dynamic>? preservedEncodings,
  }) {
    return NovelAiVibeCodec.encodeJson(
      NovelAiVibeCodec.buildSingleMap(
        vibe.normalizedForLibraryStorage(),
        name: displayName,
        fallbackModel: defaultModel,
        preservedEncodings: preservedEncodings,
      ),
    );
  }

  String _buildBundleJson(
    List<VibeReference> vibes, {
    String defaultModel = NovelAiVibeCodec.defaultModel,
    List<Map<String, dynamic>?>? preservedEncodings,
  }) {
    return NovelAiVibeCodec.encodeJson(
      NovelAiVibeCodec.buildBundleMap(
        vibes,
        fallbackModel: defaultModel,
        preservedEncodings: preservedEncodings,
      ),
    );
  }

  bool _isCompatibleVibeMap(
    Map<dynamic, dynamic> existing,
    Map<String, dynamic> replacement,
  ) {
    final existingType = existing['type'];
    final replacementType = replacement['type'];
    if (!{'image', 'encoding'}.contains(existingType) ||
        existingType != replacementType) {
      return false;
    }
    if (existing['id'] == replacement['id']) {
      return true;
    }
    if (existingType == 'encoding') {
      final replacementId = replacement['id'];
      if (replacementId is String) {
        return NovelAiVibeCodec.allEncodings(existing['encodings']).any(
          (encoding) => NovelAiVibeCodec.hashString(encoding) == replacementId,
        );
      }
    }
    return false;
  }

  void _mergeCompatibleImageEncodings(
    Map<String, dynamic> existing,
    Map<String, dynamic> replacement,
  ) {
    if (!_isCompatibleVibeMap(existing, replacement)) {
      return;
    }

    final replacementEncodings = replacement['encodings'];
    if (replacementEncodings is! Map<String, dynamic>) {
      return;
    }

    NovelAiVibeCodec.mergeEncodingsMap(
      replacementEncodings,
      existing['encodings'],
    );
  }
}
