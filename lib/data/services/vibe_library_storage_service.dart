import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:nai_launcher/core/utils/app_support_directory.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

import '../../core/utils/app_logger.dart';
import '../../core/utils/display_thumbnail_utils.dart';
import '../../core/utils/file_name_sanitizer.dart';
import '../../core/utils/vibe_performance_diagnostics.dart';
import '../models/vibe/vibe_library_category.dart';
import '../models/vibe/vibe_library_entry.dart';
import '../models/vibe/vibe_reference.dart';
import 'vibe_file_storage_service.dart';

part 'vibe_library_storage_categories.dart';
part 'vibe_library_workbench_save.dart';
part 'vibe_library_storage_lifecycle.dart';
part 'vibe_library_storage_types.dart';
part 'vibe_library_storage_service.g.dart';

/// Vibe 库存储服务
///
/// 负责 Vibe 库条目和分类的 CRUD 操作
/// 使用 Hive 本地存储，支持搜索、筛选和使用统计
class VibeLibraryStorageService
    with VibeLibraryStorageLifecycle, VibeLibraryStorageCategories {
  static const String _entriesBoxName = 'vibe_library_entries';
  static const String _displayEntriesBoxName =
      'vibe_library_display_entries_v2';
  static const String _thumbnailCacheBoxName =
      'vibe_library_thumbnail_cache_v2';
  static const String _categoriesBoxName = 'vibe_library_categories';
  static const String _displayCacheReadyKey =
      'vibe_library_display_cache_ready_v2';
  static const String _tag = 'VibeLibrary';

  VibeLibraryStorageService({
    VibeFileStorageService? fileStorage,
    Future<Uint8List?> Function(Uint8List)? thumbnailNormalizer,
  }) : _fileStorage = fileStorage ?? VibeFileStorageService(),
       _thumbnailNormalizer =
           thumbnailNormalizer ?? DisplayThumbnailUtils.normalize;

  Box<VibeLibraryEntry>? _entriesBox;
  LazyBox<VibeLibraryEntry>? _lazyEntriesBox;
  Box<VibeLibraryEntry>? _displayEntriesBox;
  LazyBox<Uint8List>? _thumbnailCacheBox;
  Box<VibeLibraryCategory>? _categoriesBox;
  Future<void>? _entriesInitFuture;
  Future<void>? _lazyEntriesInitFuture;
  Future<void>? _displayEntriesInitFuture;
  Future<void>? _thumbnailCacheInitFuture;
  Future<void>? _categoriesInitFuture;
  Future<void> _thumbnailLoadQueue = Future.value();
  final Map<String, Future<Uint8List?>> _thumbnailLoadsById = {};
  final VibeFileStorageService _fileStorage;
  final Future<Uint8List?> Function(Uint8List) _thumbnailNormalizer;
  final _thumbnailRevisions = <String, int>{};
  var _nextThumbnailRevision = 0;
  var _baseThumbnailRevision = 0;

  int getDisplayThumbnailRevision(String id) =>
      _thumbnailRevisions[id] ?? _baseThumbnailRevision;

  Uint8List? _pickDisplayThumbnailSource(VibeLibraryEntry entry) {
    final thumbnail = entry.thumbnail;
    final vibeThumbnail = entry.vibeThumbnail;
    final rawImageData = entry.rawImageData;
    // Imports can store the same embedded preview in both thumbnail fields.
    // A distinct cover or a bundle cover takes precedence over the source.
    if (!entry.isBundle &&
        rawImageData != null &&
        rawImageData.isNotEmpty &&
        (thumbnail == null ||
            thumbnail.isEmpty ||
            listEquals(thumbnail, vibeThumbnail))) {
      return rawImageData;
    }
    if (thumbnail != null && thumbnail.isNotEmpty) {
      return thumbnail;
    }

    if (vibeThumbnail != null && vibeThumbnail.isNotEmpty) {
      return vibeThumbnail;
    }

    final previews = entry.bundledVibePreviews;
    if (previews != null && previews.isNotEmpty && previews.first.isNotEmpty) {
      return previews.first;
    }

    if (rawImageData != null && rawImageData.isNotEmpty) {
      return rawImageData;
    }

    return null;
  }

  Future<Uint8List?> _loadAndCacheDisplayThumbnail(String id) async {
    final span = VibePerformanceDiagnostics.start(
      'storage.loadDisplayThumbnail',
      details: {'id': id},
    );
    final revision = getDisplayThumbnailRevision(id);
    var found = false;
    var cached = false;
    var sourceBytes = 0;
    var resultBytes = 0;
    try {
      await _ensureThumbnailCacheBox();
      final existing = await _thumbnailCacheBox!.get(id);
      if (existing != null && existing.isNotEmpty) {
        cached = true;
        resultBytes = existing.length;
        return existing;
      }

      final entry = await _readStoredEntry(id);
      if (entry == null) {
        return null;
      }
      found = true;

      final source = _pickDisplayThumbnailSource(entry);
      if (source == null) {
        return null;
      }
      sourceBytes = source.length;

      final thumbnail = await _thumbnailNormalizer(source);
      if (thumbnail == null || thumbnail.isEmpty) {
        return null;
      }

      resultBytes = thumbnail.length;
      if (revision == getDisplayThumbnailRevision(id)) {
        await _thumbnailCacheBox!.put(id, thumbnail);
      }
      return thumbnail;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to load display thumbnail', e, stackTrace, _tag);
      return null;
    } finally {
      span.finish(
        details: {
          'found': found,
          'cached': cached,
          'sourceBytes': sourceBytes,
          'resultBytes': resultBytes,
        },
      );
    }
  }

  Future<Uint8List?> _queueDisplayThumbnailLoad(String id) {
    final queued = _thumbnailLoadQueue.then(
      (_) => _loadAndCacheDisplayThumbnail(id),
    );
    _thumbnailLoadQueue = queued.then<void>((_) {}, onError: (_) {});
    return queued;
  }

  /// 按需读取列表缩略图。
  ///
  /// 列表展示缓存本身不再携带图片字节，避免打开 Vibe 库时一次性加载
  /// 大量缩略图。卡片可调用该方法串行生成/读取小缩略图缓存。
  Future<Uint8List?> getDisplayThumbnail(String id) async {
    await _ensureThumbnailCacheBox();
    final cached = await _thumbnailCacheBox!.get(id);
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    final activeLoad = _thumbnailLoadsById[id];
    if (activeLoad != null) {
      return activeLoad;
    }

    final load = _queueDisplayThumbnailLoad(id);
    _thumbnailLoadsById[id] = load;
    try {
      return await load;
    } finally {
      if (identical(_thumbnailLoadsById[id], load)) {
        _thumbnailLoadsById.remove(id);
      }
    }
  }

  Future<List<VibeLibraryEntry>> _rebuildDisplayEntriesCache() async {
    final span = VibePerformanceDiagnostics.start(
      'storage.rebuildDisplayEntriesCache',
    );
    var entryCount = 0;
    try {
      await _ensureDisplayEntriesBox();

      final displayEntries = <VibeLibraryEntry>[];
      await _forEachStoredEntryLazily((entry) async {
        displayEntries.add(entry.toDisplayEntry());

        // Hive lazy reads still decode the entry payload. Yield periodically so
        // the first library open can keep painting instead of monopolizing UI.
        await Future<void>.delayed(Duration.zero);
      });

      final entriesById = {for (final entry in displayEntries) entry.id: entry};

      await _displayEntriesBox!.clear();
      if (entriesById.isNotEmpty) {
        await _displayEntriesBox!.putAll(entriesById);
      }
      await _setDisplayCacheReady(true);

      entryCount = displayEntries.length;
      AppLogger.i(
        'Vibe display cache rebuilt: ${displayEntries.length} entries',
        _tag,
      );
      return displayEntries;
    } finally {
      span.finish(details: {'entries': entryCount});
    }
  }

  Future<VibeLibraryEntry?> _readStoredEntry(String id) async {
    if (_entriesBox != null && _entriesBox!.isOpen) {
      return _entriesBox!.get(id);
    }

    await _ensureLazyEntriesBox();
    return _lazyEntriesBox!.get(id);
  }

  Future<void> _putStoredEntry(VibeLibraryEntry entry) async {
    if (_entriesBox != null && _entriesBox!.isOpen) {
      await _entriesBox!.put(entry.id, entry);
      return;
    }

    await _ensureLazyEntriesBox();
    await _lazyEntriesBox!.put(entry.id, entry);
  }

  Future<void> _deleteStoredEntry(String id) async {
    if (_entriesBox != null && _entriesBox!.isOpen) {
      await _entriesBox!.delete(id);
      return;
    }

    await _ensureLazyEntriesBox();
    await _lazyEntriesBox!.delete(id);
  }

  Future<void> _clearStoredEntries() async {
    if (_entriesBox != null && _entriesBox!.isOpen) {
      await _entriesBox!.clear();
      return;
    }

    await _ensureLazyEntriesBox();
    await _lazyEntriesBox!.clear();
  }

  Future<void> _forEachStoredEntryLazily(
    Future<void> Function(VibeLibraryEntry entry) visit,
  ) async {
    if (_entriesBox != null && _entriesBox!.isOpen) {
      for (final entry in _entriesBox!.values) {
        await visit(entry);
      }
      return;
    }

    await _ensureLazyEntriesBox();
    final keys = _lazyEntriesBox!.keys.toList(growable: false);
    for (final key in keys) {
      final entry = await _lazyEntriesBox!.get(key);
      if (entry != null) {
        await visit(entry);
      }
    }
  }

  Future<VibeLibraryEntry?> _firstStoredEntryWhere(
    bool Function(VibeLibraryEntry entry) test,
  ) async {
    var checkedCount = 0;

    if (_entriesBox != null && _entriesBox!.isOpen) {
      for (final entry in _entriesBox!.values) {
        if (test(entry)) return entry;
        checkedCount++;
        if (checkedCount % 4 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      return null;
    }

    await _ensureLazyEntriesBox();
    final keys = _lazyEntriesBox!.keys.toList(growable: false);
    for (final key in keys) {
      final entry = await _lazyEntriesBox!.get(key);
      if (entry != null && test(entry)) {
        return entry;
      }
      checkedCount++;
      if (checkedCount % 4 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    return null;
  }

  bool _bytesEqual(Uint8List? left, Uint8List? right) {
    if (identical(left, right)) return true;
    if (left == null || right == null) return false;
    if (left.length != right.length) return false;

    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  Future<VibeLibraryEntry?> findMatchingEntry(VibeReference vibe) async {
    return VibePerformanceDiagnostics.measure(
      'storage.findMatchingEntry',
      () async {
        if (vibe.vibeEncoding.isNotEmpty) {
          final match = await _firstStoredEntryWhere((entry) {
            return entry.vibeEncoding.isNotEmpty &&
                entry.vibeEncoding == vibe.vibeEncoding;
          });
          if (match != null) return match;
        }

        final thumbnail = vibe.thumbnail;
        if (thumbnail != null && thumbnail.isNotEmpty) {
          return _firstStoredEntryWhere((entry) {
            return entry.hasThumbnail &&
                _bytesEqual(entry.thumbnail, thumbnail);
          });
        }

        return null;
      },
      details: {
        'hasEncoding': vibe.vibeEncoding.isNotEmpty,
        'hasThumbnail': vibe.thumbnail?.isNotEmpty == true,
      },
      resultDetails: (entry) => {'found': entry != null},
    );
  }

  Future<VibeLibraryEntry?> findOverwriteCandidate(
    List<VibeReference> vibes,
  ) async {
    return VibePerformanceDiagnostics.measure(
      'storage.findOverwriteCandidate',
      () async {
        if (vibes.length != 1) {
          return null;
        }

        final vibe = vibes.single;
        return _firstStoredEntryWhere((entry) {
          return matchesOriginalVibe(entry, vibe);
        });
      },
      details: {'vibes': vibes.length},
      resultDetails: (entry) => {'found': entry != null},
    );
  }

  Future<VibeLibraryEntry?> findEntryByName(String name) async {
    return VibePerformanceDiagnostics.measure(
      'storage.findEntryByName',
      () async {
        final normalizedName = name.trim().toLowerCase();
        if (normalizedName.isEmpty) {
          return null;
        }

        return _firstStoredEntryWhere((entry) {
          return entry.name.trim().toLowerCase() == normalizedName;
        });
      },
      details: {'hasName': name.trim().isNotEmpty},
      resultDetails: (entry) => {'found': entry != null},
    );
  }

  // ==================== Entry CRUD ====================

  /// Read one native record without opening its reference file. This retains
  /// legacy inline data and lets callers identify missing-file entries.
  Future<VibeLibraryEntry?> getEntryRecord(String id) => _readStoredEntry(id);

  /// 保存条目（新增或更新）
  Future<VibeLibraryEntry> saveEntry(
    VibeLibraryEntry entry, {
    Map<String, dynamic>? preservedEncodings,
  }) async {
    try {
      var entryToSave = entry.normalizedForLibraryStorage();
      final filePath = entryToSave.filePath;
      var stored = false;
      if (filePath == null || filePath.isEmpty) {
        final previous = await _readStoredEntry(entry.id);
        final previousPath = previous?.filePath;
        if (previousPath != null && previousPath.isNotEmpty) {
          entryToSave = await _replaceEntryFile(
            entryToSave,
            previousPath,
            [entryToSave.toVibeReference()],
            bundle: false,
            preservedEncodings: preservedEncodings == null
                ? null
                : [preservedEncodings],
          );
          stored = true;
        } else {
          entryToSave = await _saveEntryFile(
            entryToSave,
            preservedEncodings: preservedEncodings,
          );
        }
      }

      if (!stored) await _putStoredEntry(entryToSave);
      await _upsertDisplayEntryIfReady(entryToSave);
      await _deleteDisplayThumbnailCache(entryToSave.id);
      AppLogger.d('Entry saved: ${entryToSave.displayName}', _tag);
      return entryToSave;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to save entry', e, stackTrace, _tag);
      rethrow;
    }
  }

  Future<VibeLibraryEntry> _replaceEntryFile(
    VibeLibraryEntry entry,
    String previousPath,
    List<VibeReference> vibes, {
    required bool bundle,
    List<Map<String, dynamic>?>? preservedEncodings,
  }) async {
    late VibeLibraryEntry saved;
    await _fileStorage.replaceLibraryFile(
      previousPath: previousPath,
      name: entry.name,
      vibes: vibes,
      bundle: bundle,
      preservedEncodings: preservedEncodings,
      onCommit: (path) async {
        saved = entry.copyWith(
          filePath: path,
          bundleId: bundle ? p.basenameWithoutExtension(path) : null,
        );
        await _putStoredEntry(saved);
      },
    );
    return saved;
  }

  /// Parsed .naiv4vibe/.naiv4vibebundle import, preserving the original file's
  /// complete model/variant encodings. The entry remains native library data.
  Future<VibeLibraryEntry> importOriginalVibeFile(
    Uint8List bytes, {
    required List<VibeReference> parsed,
    required String name,
    required bool bundle,
  }) async {
    if (parsed.isEmpty || bytes.length > 64 * 1024 * 1024) {
      throw ArgumentError('Invalid original Vibe file');
    }
    final filePath = await _fileStorage.saveOriginalVibeFile(
      bytes,
      name: name,
      bundle: bundle,
    );
    var entry = VibeLibraryEntry.fromVibeReference(
      name: p.basenameWithoutExtension(filePath),
      vibeData: parsed.first,
      filePath: filePath,
    );
    if (bundle) {
      entry = entry.copyWith(
        bundleId: p.basenameWithoutExtension(filePath),
        bundledVibeNames: parsed.map((v) => v.displayName).toList(),
        bundledVibePreviews: parsed
            .where((v) => v.thumbnail != null)
            .take(4)
            .map((v) => v.thumbnail!)
            .toList(),
        bundledVibeEncodings: parsed.map((v) => v.vibeEncoding).toList(),
        bundledVibeStrengths: parsed.map((v) => v.strength).toList(),
        bundledVibeInfoExtracted: parsed.map((v) => v.infoExtracted).toList(),
        bundledVibeEncodingModels: parsed.map((v) => v.encodingModel).toList(),
      );
    }
    await _putStoredEntry(entry);
    await _upsertDisplayEntryIfReady(entry);
    await _deleteDisplayThumbnailCache(entry.id);
    return entry;
  }

  /// 显式保存条目参数。
  ///
  /// 仅在用户明确点击“保存参数”时调用；若条目绑定了单个 Vibe 文件，
  /// 会同步把文件里的 importInfo 一起更新，避免重新打开时被旧文件参数覆盖。
  Future<VibeLibraryEntry?> saveEntryParams(
    String id, {
    required double strength,
    required double infoExtracted,
    VibeReference? persistedVibeData,
  }) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return null;

      final updatedEntry = persistedVibeData != null
          ? entry.updateVibeData(persistedVibeData)
          : entry.updateStrength(strength).updateInfoExtracted(infoExtracted);

      final filePath = updatedEntry.filePath;
      Uint8List? previous;
      if (!updatedEntry.isBundle && filePath != null && filePath.isNotEmpty) {
        previous = await File(filePath).readAsBytes();
        await _fileStorage.overwriteVibeFile(
          filePath,
          updatedEntry.toVibeReference(),
          displayName: updatedEntry.displayName,
        );
      }

      try {
        await _putStoredEntry(updatedEntry);
      } catch (_) {
        if (previous != null) {
          await _fileStorage.restoreVibeFileBytes(filePath!, previous);
        }
        rethrow;
      }
      await _upsertDisplayEntryIfReady(updatedEntry);
      await _deleteDisplayThumbnailCache(updatedEntry.id);
      return await getEntry(updatedEntry.id) ?? updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to save entry params', e, stackTrace, _tag);
      rethrow;
    }
  }

  /// 显式保存 bundle 中某个子 Vibe 的参数，并同步覆盖 bundle 文件。
  Future<VibeLibraryEntry?> saveBundleChildParams(
    String id, {
    required int childIndex,
    required double strength,
    required double infoExtracted,
    VibeReference? persistedVibeData,
  }) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null || !entry.isBundle) return null;

      final filePath = entry.filePath;
      if (filePath == null || filePath.isEmpty) return null;

      var vibes = await _fileStorage.extractVibesFromBundle(filePath);
      if (vibes.isEmpty) {
        vibes = _buildBundleVibeReferences(entry);
      }
      if (childIndex < 0 || childIndex >= vibes.length) return null;

      final updatedVibes = List<VibeReference>.from(vibes);
      final currentChild = updatedVibes[childIndex];
      updatedVibes[childIndex] = (persistedVibeData ?? currentChild)
          .copyWith(
            displayName: currentChild.displayName,
            bundleSource: currentChild.bundleSource,
            strength: VibeReference.sanitizeStrength(strength),
            infoExtracted: VibeReference.sanitizeInfoExtracted(infoExtracted),
          )
          .normalizedForLibraryStorage();

      final previews = updatedVibes
          .where((v) => v.thumbnail != null)
          .take(4)
          .map((v) => v.thumbnail!)
          .toList();
      final updatedEntry = entry.copyWith(
        bundledVibeNames: updatedVibes
            .map((v) => v.displayName)
            .toList(growable: false),
        bundledVibePreviews: previews.isEmpty ? null : previews,
        bundledVibeEncodings: updatedVibes
            .map((v) => v.vibeEncoding)
            .toList(growable: false),
        bundledVibeStrengths: updatedVibes
            .map((v) => v.strength)
            .toList(growable: false),
        bundledVibeInfoExtracted: updatedVibes
            .map((v) => v.infoExtracted)
            .toList(growable: false),
        bundledVibeEncodingModels: updatedVibes
            .map((v) => v.encodingModel)
            .toList(growable: false),
      );

      // The writer can fail after replacing the file as well as before it.
      // Keep both writes within the rollback boundary.
      final previous = await File(filePath).readAsBytes();
      try {
        await _fileStorage.overwriteBundleFile(filePath, updatedVibes);
        await _putStoredEntry(updatedEntry);
      } catch (_) {
        final file = File(filePath);
        if (!await file.exists() ||
            !listEquals(previous, await file.readAsBytes())) {
          await _fileStorage.restoreVibeFileBytes(filePath, previous);
        }
        rethrow;
      }
      await _upsertDisplayEntryIfReady(updatedEntry);
      await _deleteDisplayThumbnailCache(updatedEntry.id);
      return await getEntry(updatedEntry.id) ?? updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to save bundle child params', e, stackTrace, _tag);
      rethrow;
    }
  }

  /// 保存 Bundle 条目（新增或更新）
  Future<VibeLibraryEntry> saveBundleEntry(
    List<VibeReference> vibes, {
    required String name,
    String? categoryId,
    List<String>? tags,
    VibeLibraryEntry? replaceEntry,
    List<Map<String, dynamic>?>? preservedEncodings,
  }) async {
    try {
      if (vibes.isEmpty) throw ArgumentError('vibes cannot be empty');

      var entry = VibeLibraryEntry.fromVibeReference(
        name: name,
        vibeData: vibes.first,
        categoryId: categoryId,
        tags: tags,
      );

      final existingEntry = replaceEntry;
      if (existingEntry != null) {
        entry = entry.copyWith(
          id: existingEntry.id,
          isFavorite: existingEntry.isFavorite,
          usedCount: existingEntry.usedCount,
          lastUsedAt: existingEntry.lastUsedAt,
          createdAt: existingEntry.createdAt,
        );
      }

      entry = entry.copyWith(
        bundledVibeNames: vibes.map((v) => v.displayName).toList(),
        bundledVibePreviews: () {
          final previews = vibes
              .where((v) => v.thumbnail != null)
              .take(4)
              .map((v) => v.thumbnail!)
              .toList();
          return previews.isEmpty ? null : previews;
        }(),
        bundledVibeEncodings: vibes.map((v) => v.vibeEncoding).toList(),
        bundledVibeStrengths: vibes.map((v) => v.strength).toList(),
        bundledVibeInfoExtracted: vibes.map((v) => v.infoExtracted).toList(),
        bundledVibeEncodingModels: vibes.map((v) => v.encodingModel).toList(),
      );

      final previousPath = replaceEntry?.filePath;
      if (previousPath != null && previousPath.isNotEmpty) {
        entry = await _replaceEntryFile(
          entry,
          previousPath,
          vibes,
          bundle: true,
          preservedEncodings: preservedEncodings,
        );
      } else {
        final filePath = await _fileStorage.saveBundleToFile(
          vibes,
          bundleName: name,
          preservedEncodings: preservedEncodings,
        );
        entry = entry.copyWith(
          name: p.basenameWithoutExtension(filePath),
          filePath: filePath,
          bundleId: p.basenameWithoutExtension(filePath),
        );
        await _putStoredEntry(entry);
      }
      await _upsertDisplayEntryIfReady(entry);
      await _deleteDisplayThumbnailCache(entry.id);
      AppLogger.d('Bundle entry saved: ${entry.displayName}', _tag);
      return entry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to save bundle entry', e, stackTrace, _tag);
      rethrow;
    }
  }

  Future<VibeLibraryEntry?> getEntrySnapshot(String id) => _readStoredEntry(id);

  /// 根据 ID 获取条目；传入 [preferredModel] 时优先从磁盘文件选取该模型对应的编码。
  Future<VibeLibraryEntry?> getEntry(
    String id, {
    String? preferredModel,
  }) async {
    final span = VibePerformanceDiagnostics.start(
      'storage.getEntry',
      details: {'id': id},
    );
    var found = false;
    var hasFile = false;
    var fileLoaded = false;
    var fileMissing = false;
    var isBundle = false;
    var previewsLoaded = false;
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return null;
      found = true;
      isBundle = entry.isBundle;

      final filePath = entry.filePath;
      if (filePath == null || filePath.isEmpty) return entry;
      hasFile = true;

      final vibeData = await _fileStorage.loadVibeFromFile(
        filePath,
        preferredModel: preferredModel,
      );
      if (vibeData == null) {
        fileMissing = true;
        AppLogger.w('Entry file missing or invalid: $filePath', _tag);
        return null;
      }
      fileLoaded = true;

      // 旧库里存在“文件只保存编码，原图仍只留在 Hive 条目里”的情况。
      // 回读文件时要保住这份原图来源，否则条目会意外失去重新编码能力。
      // 也兼容曾经错误写成 type=image、但 Hive 条目里仍有 encoding 的文件。
      final effectiveThumbnail =
          vibeData.thumbnail ?? entry.vibeThumbnail ?? entry.thumbnail;
      final effectiveRawImageData = vibeData.rawImageData ?? entry.rawImageData;
      final effectiveVibeEncoding = vibeData.vibeEncoding.isNotEmpty
          ? vibeData.vibeEncoding
          : entry.vibeEncoding;
      final effectiveEncodingModel =
          vibeData.encodingModel ?? entry.encodingModel;
      var mergedEntry = entry
          .updateVibeData(
            vibeData.copyWith(
              vibeEncoding: effectiveVibeEncoding,
              thumbnail: effectiveThumbnail,
              rawImageData: effectiveRawImageData,
              encodingModel: effectiveEncodingModel,
            ),
          )
          .copyWith(filePath: filePath);
      if (entry.isBundle) {
        final bundleVibes = await _fileStorage.extractVibesFromBundle(
          filePath,
          preferredModel: preferredModel,
        );
        if (bundleVibes.isNotEmpty) {
          mergedEntry = mergedEntry.copyWith(
            bundledVibeNames: bundleVibes
                .map((v) => v.displayName)
                .toList(growable: false),
            bundledVibeEncodings: bundleVibes
                .map((v) => v.vibeEncoding)
                .toList(growable: false),
            bundledVibeStrengths: bundleVibes
                .map((v) => v.strength)
                .toList(growable: false),
            bundledVibeInfoExtracted: bundleVibes
                .map((v) => v.infoExtracted)
                .toList(growable: false),
            bundledVibeEncodingModels: bundleVibes
                .map((v) => v.encodingModel)
                .toList(growable: false),
          );
        }

        final previews = await _fileStorage.extractPreviewsFromBundle(filePath);
        if (previews.isNotEmpty) {
          previewsLoaded = true;
          mergedEntry = mergedEntry.copyWith(bundledVibePreviews: previews);
        }
      }

      return mergedEntry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to get entry', e, stackTrace, _tag);
      return null;
    } finally {
      span.finish(
        details: {
          'found': found,
          'hasFile': hasFile,
          'fileLoaded': fileLoaded,
          'fileMissing': fileMissing,
          'isBundle': isBundle,
          'previewsLoaded': previewsLoaded,
        },
      );
    }
  }

  /// 读取 bundle 条目中的指定子 Vibe。
  Future<VibeReference?> loadBundleChildVibe(
    String id,
    int childIndex, {
    String? preferredModel,
  }) async {
    if (childIndex < 0) return null;

    try {
      final entry = await _readStoredEntry(id);
      if (entry == null || !entry.isBundle) return null;

      final filePath = entry.filePath;
      if (filePath == null || filePath.isEmpty) return null;

      return await _fileStorage.extractVibeFromBundle(
        filePath,
        childIndex,
        preferredModel: preferredModel,
      );
    } catch (e, stackTrace) {
      AppLogger.e('Failed to load bundle child vibe', e, stackTrace, _tag);
      return null;
    }
  }

  /// 获取所有条目
  Future<List<VibeLibraryEntry>> getAllEntries() async {
    return VibePerformanceDiagnostics.measure(
      'storage.getAllEntries',
      () async {
        await _ensureInit();
        try {
          final entries = _entriesBox!.values.toList(growable: false);
          return await Future.wait(entries.map(_resolveEntryDisplayParams));
        } catch (e, stackTrace) {
          AppLogger.e(
            'Failed to get all entries: $e',
            'VibeLibrary',
            stackTrace,
          );
          return [];
        }
      },
      resultDetails: (entries) => {'entries': entries.length},
    );
  }

  /// 获取展示列表用的轻量条目。
  ///
  /// 该路径不会读取或解析每个 .naiv4vibe/.naiv4vibebundle 文件，也不会把
  /// vibeEncoding、rawImageData、bundle encodings 等重负载放进 UI 状态。
  /// 需要真正导入、导出、编辑时，再通过 getEntry(id) 按需读取完整数据。
  Future<List<VibeLibraryEntry>> getDisplayEntries() async {
    final span = VibePerformanceDiagnostics.start('storage.getDisplayEntries');
    var cacheReady = false;
    var rebuilt = false;
    var entryCount = 0;
    try {
      await _ensureDisplayEntriesBox();
      cacheReady = await _isDisplayCacheReady();
      if (cacheReady) {
        final entries = _displayEntriesBox!.values.toList(growable: false);
        entryCount = entries.length;
        return entries;
      }

      rebuilt = true;
      final entries = await _rebuildDisplayEntriesCache();
      entryCount = entries.length;
      return entries;
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to get display entries: $e',
        'VibeLibrary',
        stackTrace,
      );
      rethrow;
    } finally {
      span.finish(
        details: {
          'cacheReady': cacheReady,
          'rebuilt': rebuilt,
          'entries': entryCount,
        },
      );
    }
  }

  /// 根据分类 ID 获取条目
  Future<List<VibeLibraryEntry>> getEntriesByCategory(
    String? categoryId,
  ) async {
    final entries = await getAllEntries();
    return entries.where((entry) => entry.categoryId == categoryId).toList();
  }

  Future<VibeLibraryEntry> _resolveEntryDisplayParams(
    VibeLibraryEntry entry,
  ) async {
    final filePath = entry.filePath;
    if (filePath == null || filePath.isEmpty) {
      return entry;
    }

    final storedParams = await _fileStorage.loadImportParams(filePath);
    if (storedParams == null) {
      return entry;
    }

    if (entry.strength == storedParams.strength &&
        entry.infoExtracted == storedParams.infoExtracted) {
      return entry;
    }

    return entry.copyWith(
      strength: storedParams.strength,
      infoExtracted: storedParams.infoExtracted,
    );
  }

  /// 删除条目
  ///
  /// 注意：即使文件删除失败，也会删除 Hive 条目以保持数据一致性。
  /// 文件删除失败会被记录但不会阻止条目删除。
  Future<bool> deleteEntry(String id) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return false;

      final filePath = entry.filePath;
      if (filePath != null && filePath.isNotEmpty) {
        final fileDeleted = await _fileStorage.deleteVibeFile(filePath);
        if (!fileDeleted) {
          AppLogger.w(
            'File delete failed but continuing to delete Hive entry: $id',
            _tag,
          );
          // 不返回 false，继续删除 Hive 条目以保持数据一致性
        }
      }

      await _deleteStoredEntry(id);
      await _deleteDisplayEntryIfReady(id);
      await _deleteDisplayThumbnailCache(id);
      AppLogger.d('Entry deleted: $id', _tag);
      return true;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to delete entry', e, stackTrace, _tag);
      return false;
    }
  }

  /// 批量删除条目
  Future<int> deleteEntries(List<String> ids) async {
    var deletedCount = 0;
    try {
      for (final id in ids) {
        final deleted = await deleteEntry(id);
        if (deleted) {
          deletedCount++;
        }
      }
      AppLogger.d('Entries deleted: $deletedCount', _tag);
      return deletedCount;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to delete entries', e, stackTrace, _tag);
      return deletedCount;
    }
  }

  /// 搜索条目
  Future<List<VibeLibraryEntry>> searchEntries(String query) async {
    await _ensureInit();
    try {
      final allEntries = _entriesBox!.values.toList();
      if (query.isEmpty) return allEntries;

      final lowerQuery = query.toLowerCase();
      return allEntries.where((entry) {
        return entry.name.toLowerCase().contains(lowerQuery) ||
            entry.vibeDisplayName.toLowerCase().contains(lowerQuery) ||
            entry.tags.any((tag) => tag.toLowerCase().contains(lowerQuery));
      }).toList();
    } catch (e, stackTrace) {
      AppLogger.e('Failed to search entries: $e', 'VibeLibrary', stackTrace);
      return [];
    }
  }

  /// 获取收藏的条目
  Future<List<VibeLibraryEntry>> getFavoriteEntries() async {
    await _ensureInit();
    try {
      return _entriesBox!.values.where((entry) => entry.isFavorite).toList();
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to get favorite entries: $e',
        'VibeLibrary',
        stackTrace,
      );
      return [];
    }
  }

  /// 获取最近使用的条目（按最后使用时间排序）
  Future<List<VibeLibraryEntry>> getRecentEntries({int limit = 20}) async {
    try {
      await _ensureInit();
      final entries = _entriesBox!.values
          .where((entry) => entry.lastUsedAt != null)
          .toList();
      entries.sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!));
      return entries.take(limit).toList();
    } catch (e, stackTrace) {
      AppLogger.e('Failed to get recent entries', e, stackTrace, _tag);
      return [];
    }
  }

  /// 获取最近使用的轻量展示条目（按最后使用时间排序）。
  ///
  /// 用于生成页/画布的最近列表，避免仅为了展示最近项就打开完整条目 Box。
  Future<List<VibeLibraryEntry>> getRecentDisplayEntries({
    int limit = 20,
  }) async {
    return VibePerformanceDiagnostics.measure(
      'storage.getRecentDisplayEntries',
      () async {
        final entries = await getDisplayEntries();
        final recentEntries = entries
            .where((entry) => entry.lastUsedAt != null)
            .toList(growable: false);
        recentEntries.sort((a, b) => b.lastUsedAt!.compareTo(a.lastUsedAt!));
        return recentEntries.take(limit).toList(growable: false);
      },
      details: {'limit': limit},
      resultDetails: (entries) => {'entries': entries.length},
    );
  }

  /// 增加使用次数
  Future<VibeLibraryEntry?> incrementUsedCount(String id) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return null;

      final updatedEntry = entry.recordUsage();
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      AppLogger.d(
        'Entry usage incremented: ${entry.displayName}',
        'VibeLibrary',
      );
      return updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to increment used count: $e',
        'VibeLibrary',
        stackTrace,
      );
      return null;
    }
  }

  Future<VibeLibraryEntry?> setFavorite(String id, bool favorite) async {
    final entry = await _readStoredEntry(id);
    if (entry == null) return null;
    final updated = entry.copyWith(isFavorite: favorite);
    await _putStoredEntry(updated);
    await _upsertDisplayEntryIfReady(updated);
    return updated;
  }

  /// 切换收藏状态
  Future<VibeLibraryEntry?> toggleFavorite(String id) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return null;

      final updatedEntry = entry.toggleFavorite();
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      AppLogger.d(
        'Entry favorite toggled: ${entry.displayName}',
        'VibeLibrary',
      );
      return updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to toggle favorite: $e', 'VibeLibrary', stackTrace);
      return null;
    }
  }

  /// 更新条目分类
  Future<VibeLibraryEntry?> updateEntryCategory(
    String id,
    String? categoryId,
  ) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return null;

      final updatedEntry = entry.copyWith(categoryId: categoryId);
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      AppLogger.d(
        'Entry category updated: ${entry.displayName}',
        'VibeLibrary',
      );
      return updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to update entry category: $e',
        'VibeLibrary',
        stackTrace,
      );
      return null;
    }
  }

  /// 更新条目标签
  Future<VibeLibraryEntry?> updateEntryTags(
    String id,
    List<String> tags,
  ) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return null;

      final updatedEntry = entry.copyWith(tags: tags);
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      AppLogger.d('Entry tags updated: ${entry.displayName}', 'VibeLibrary');
      return updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to update entry tags: $e', 'VibeLibrary', stackTrace);
      return null;
    }
  }

  /// 更新条目缩略图
  Future<VibeLibraryEntry?> updateEntryThumbnail(
    String id,
    Uint8List? thumbnail,
  ) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) return null;

      final updatedEntry = entry.copyWith(thumbnail: thumbnail);
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      await _deleteDisplayThumbnailCache(id);
      AppLogger.d(
        'Entry thumbnail updated: ${entry.displayName}',
        'VibeLibrary',
      );
      return updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to update entry thumbnail: $e',
        'VibeLibrary',
        stackTrace,
      );
      return null;
    }
  }

  /// 获取条目数量
  Future<int> getEntriesCount() async {
    await _ensureInit();
    try {
      return _entriesBox!.length;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to get entries count: $e', 'VibeLibrary', stackTrace);
      return 0;
    }
  }

  /// 获取指定分类的条目数量
  Future<int> getEntriesCountByCategory(String? categoryId) async {
    await _ensureInit();
    try {
      return _entriesBox!.values
          .where((entry) => entry.categoryId == categoryId)
          .length;
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to get entries count by category: $e',
        'VibeLibrary',
        stackTrace,
      );
      return 0;
    }
  }

  /// 检查条目是否存在
  Future<bool> entryExists(String id) async {
    try {
      if (_entriesBox != null && _entriesBox!.isOpen) {
        return _entriesBox!.containsKey(id);
      }

      await _ensureLazyEntriesBox();
      return _lazyEntriesBox!.containsKey(id);
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to check entry existence: $e',
        'VibeLibrary',
        stackTrace,
      );
      return false;
    }
  }

  /// 清除所有条目
  Future<void> clearAllEntries() async {
    try {
      await _clearStoredEntries();
      await _ensureDisplayEntriesBox();
      await _displayEntriesBox!.clear();
      await _ensureThumbnailCacheBox();
      _baseThumbnailRevision = ++_nextThumbnailRevision;
      _thumbnailRevisions.clear();
      _thumbnailLoadsById.clear();
      await _thumbnailCacheBox!.clear();
      await _setDisplayCacheReady(true);
      AppLogger.i('All entries cleared', 'VibeLibrary');
    } catch (e, stackTrace) {
      AppLogger.e('Failed to clear all entries: $e', 'VibeLibrary', stackTrace);
      rethrow;
    }
  }

  /// 获取当前已索引的 Vibe 条目 ID 集合（仅元数据）。
  Future<Set<String>> getAllEntryIds() async {
    await _ensureInit();
    return _entriesBox!.keys.whereType<String>().toSet();
  }

  /// 按 ID 列表读取当前已索引的 Vibe 元数据快照（仅内存副本，用于撤销失败回滚）。
  Future<Map<String, VibeLibraryEntry>> getEntriesByIds(
    Iterable<String> ids,
  ) async {
    final targetIds = ids.toSet();
    if (targetIds.isEmpty) return const {};
    await _ensureInit();
    return {
      for (final id in targetIds)
        if (_entriesBox!.get(id) case final entry?) id: entry,
    };
  }

  /// 仅移除指定 ID 的 Vibe Hive 索引、展示缓存与缩略图缓存；绝不移动或删除磁盘原件。
  Future<void> unlinkEntryMetadata(Iterable<String> ids) async {
    final targetIds = ids.toSet();
    if (targetIds.isEmpty) return;
    await _ensureInit();
    await _entriesBox!.deleteAll(targetIds);
    for (final id in targetIds) {
      await _deleteDisplayEntryIfReady(id);
      await _deleteDisplayThumbnailCache(id);
    }
  }

  /// 撤销中途失败时恢复已卸载的 Vibe 元数据索引；绝不触碰磁盘原件。
  Future<void> restoreEntryMetadata(
    Map<String, VibeLibraryEntry> entries,
  ) async {
    if (entries.isEmpty) return;
    await _ensureInit();
    await _entriesBox!.putAll(entries);
    for (final entry in entries.values) {
      await _upsertDisplayEntryIfReady(entry);
      await _deleteDisplayThumbnailCache(entry.id);
    }
  }

  /// 扫描文件夹并同步到 Hive
  Future<VibeFolderSyncResult> syncWithFileSystem({
    bool removeMissingEntries = true,
    void Function(String id)? onEntryAdded,
  }) async {
    final span = VibePerformanceDiagnostics.start(
      'storage.syncWithFileSystem',
      details: {'removeMissingEntries': removeMissingEntries},
    );
    VibeFolderSyncResult? syncResult;
    try {
      await _ensureInit();
      final existingEntries = _entriesBox!.values.toList(growable: false);

      final result = await _fileStorage.syncFolderToHive(
        existingEntries: existingEntries,
        onUpsertEntry: (entry) async {
          final isNew = !_entriesBox!.containsKey(entry.id);
          await _entriesBox!.put(entry.id, entry);
          if (isNew) onEntryAdded?.call(entry.id);
          await _upsertDisplayEntryIfReady(entry);
          await _deleteDisplayThumbnailCache(entry.id);
        },
        onDeleteEntry: removeMissingEntries
            ? (entry) async {
                await _entriesBox!.delete(entry.id);
                await _deleteDisplayEntryIfReady(entry.id);
                await _deleteDisplayThumbnailCache(entry.id);
              }
            : null,
      );
      syncResult = result;

      AppLogger.i(
        'File system sync completed: scanned=${result.scannedCount}, '
        'upserted=${result.upsertedCount}, deleted=${result.deletedCount}, '
        'failed=${result.failedCount}',
        _tag,
      );
      return result;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to sync with file system', e, stackTrace, _tag);
      return VibeFolderSyncResult(
        scannedCount: 0,
        upsertedCount: 0,
        deletedCount: 0,
        failedCount: 1,
        errors: [e.toString()],
      );
    } finally {
      span.finish(
        details: {
          'scanned': syncResult?.scannedCount,
          'upserted': syncResult?.upsertedCount,
          'deleted': syncResult?.deletedCount,
          'failed': syncResult?.failedCount,
        },
      );
    }
  }

  /// 重命名条目文件并更新路径
  Future<VibeLibraryEntry?> updateEntryFile(String id, String newName) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) {
        return null;
      }

      final filePath = entry.filePath;
      if (filePath == null || filePath.isEmpty) {
        AppLogger.w('Skip renaming entry without filePath: $id', _tag);
        return null;
      }

      final renamedPath = await _fileStorage.renameVibeFile(filePath, newName);
      if (renamedPath == null) {
        return null;
      }

      final updatedEntry = entry.copyWith(
        name: newName.trim(),
        filePath: renamedPath,
      );
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      AppLogger.d('Entry file renamed: $filePath -> $renamedPath', _tag);
      return updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to update entry file', e, stackTrace, _tag);
      return null;
    }
  }

  /// 重命名条目名称，并同步重命名文件后更新条目路径
  Future<VibeEntryRenameResult> renameEntry(
    String entryId,
    String newName,
  ) async {
    try {
      final trimmedName = newName.trim();
      if (trimmedName.isEmpty) {
        return const VibeEntryRenameResult.failure(
          VibeEntryRenameError.invalidName,
        );
      }

      final entry = await _readStoredEntry(entryId);
      if (entry == null) {
        return const VibeEntryRenameResult.failure(
          VibeEntryRenameError.entryNotFound,
        );
      }

      var hasConflict = false;
      await _forEachStoredEntryLazily((candidate) async {
        if (candidate.id != entryId &&
            candidate.name.trim().toLowerCase() == trimmedName.toLowerCase()) {
          hasConflict = true;
        }
      });
      if (hasConflict) {
        return const VibeEntryRenameResult.failure(
          VibeEntryRenameError.nameConflict,
        );
      }

      final filePath = entry.filePath;
      if (filePath == null || filePath.isEmpty) {
        return const VibeEntryRenameResult.failure(
          VibeEntryRenameError.filePathMissing,
        );
      }

      final renamedPath = await _fileStorage.renameVibeFile(
        filePath,
        trimmedName,
      );
      if (renamedPath == null) {
        return const VibeEntryRenameResult.failure(
          VibeEntryRenameError.fileRenameFailed,
        );
      }

      final updatedEntry = entry.copyWith(
        name: trimmedName,
        filePath: renamedPath,
      );
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      AppLogger.d('Entry renamed: $filePath -> $renamedPath', _tag);
      return VibeEntryRenameResult.success(updatedEntry);
    } catch (e, stackTrace) {
      AppLogger.e('Failed to rename entry', e, stackTrace, _tag);
      return const VibeEntryRenameResult.failure(
        VibeEntryRenameError.fileRenameFailed,
      );
    }
  }

  /// 更新 bundle 预览缓存
  Future<VibeLibraryEntry?> updateEntryPreviews(
    String id, {
    int maxCount = 4,
  }) async {
    try {
      final entry = await _readStoredEntry(id);
      if (entry == null) {
        return null;
      }

      final filePath = entry.filePath;
      if (filePath == null || filePath.isEmpty || !entry.isBundle) {
        return entry;
      }

      final previews = await _fileStorage.extractPreviewsFromBundle(
        filePath,
        maxCount: maxCount,
      );
      final updatedEntry = entry.copyWith(bundledVibePreviews: previews);
      await _putStoredEntry(updatedEntry);
      await _upsertDisplayEntryIfReady(updatedEntry);
      AppLogger.d('Entry previews updated: ${entry.displayName}', _tag);
      return updatedEntry;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to update entry previews', e, stackTrace, _tag);
      return null;
    }
  }

  Future<VibeLibraryEntry> _saveEntryFile(
    VibeLibraryEntry entry, {
    Map<String, dynamic>? preservedEncodings,
    List<Map<String, dynamic>?>? bundledPreservedEncodings,
  }) async {
    try {
      final vibeData = entry.toVibeReference();
      final savedPath = entry.isBundle
          ? await _fileStorage.saveBundleToFile(
              _buildBundleVibeReferences(entry),
              bundleName: entry.name,
              preservedEncodings:
                  bundledPreservedEncodings ??
                  (preservedEncodings == null ? null : [preservedEncodings]),
            )
          : await _fileStorage.saveVibeToFile(
              vibeData,
              customName: entry.name,
              preservedEncodings: preservedEncodings,
            );

      if (savedPath.isEmpty) {
        throw StateError('Saved vibe file path is empty');
      }

      // 从实际保存的文件路径提取文件名（不含扩展名），确保 name 与文件名一致
      final actualFileName = p.basenameWithoutExtension(savedPath);

      return entry.copyWith(filePath: savedPath, name: actualFileName);
    } catch (e, stackTrace) {
      AppLogger.e('Failed to save entry file', e, stackTrace, _tag);
      rethrow;
    }
  }

  /// 构建 bundle 中所有 vibes 的 VibeReference 列表
  List<VibeReference> _buildBundleVibeReferences(VibeLibraryEntry entry) {
    final encodings = entry.bundledVibeEncodings;
    final names = entry.bundledVibeNames;
    final previews = entry.bundledVibePreviews;
    final strengths = entry.bundledVibeStrengths;
    final infoExtracted = entry.bundledVibeInfoExtracted;
    final encodingModels = entry.bundledVibeEncodingModels;

    if (encodings == null || encodings.isEmpty) {
      // 如果没有存储编码列表，只返回第一个 vibe
      return [entry.toVibeReference()];
    }

    final results = <VibeReference>[];
    for (var i = 0; i < encodings.length; i++) {
      final encoding = encodings[i];
      final name = names != null && i < names.length
          ? names[i]
          : '${entry.name}#$i';
      final thumbnail = previews != null && i < previews.length
          ? previews[i]
          : null;
      final strength = strengths != null && i < strengths.length
          ? strengths[i]
          : entry.strength;
      final info = infoExtracted != null && i < infoExtracted.length
          ? infoExtracted[i]
          : entry.infoExtracted;
      final encodingModel = encodingModels != null && i < encodingModels.length
          ? encodingModels[i]
          : entry.encodingModel;

      results.add(
        VibeReference(
          displayName: name,
          vibeEncoding: encoding,
          thumbnail: thumbnail,
          strength: strength,
          infoExtracted: info,
          encodingModel: encodingModel,
          sourceType: VibeSourceType.naiv4vibebundle,
        ),
      );
    }

    return results;
  }

  // ==================== Generation State Persistence ====================

  static const String _generationStateKey = 'generation_state';
  static const String _generationStateFileName = 'generation_state.json';
  String? _generationStateFilePath;
  // All provider containers in this isolate share the same state file.
  static final _generationStateIo = Lock();
  int _generationStateWriteSeq = 0;
  String? _lastQuarantinedGenerationStatePath;
  int _quarantinedGenerationStateCount = 0;

  String? get lastQuarantinedGenerationStatePath =>
      _lastQuarantinedGenerationStatePath;
  int get quarantinedGenerationStateCount => _quarantinedGenerationStateCount;

  Future<T> _enqueueGenerationStateIo<T>(Future<T> Function() action) =>
      _generationStateIo.synchronized(action);

  File _buildGenerationStateTempFile(File target) {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final name =
        '.${p.basename(target.path)}.$pid.$stamp.${++_generationStateWriteSeq}.tmp';
    return File(p.join(target.parent.path, name));
  }

  Future<void> _renameGenerationStateWithRetry(File src, String dest) async {
    const delays = [15, 40, 80];
    for (var i = 0; ; i++) {
      try {
        await src.rename(dest);
        return;
      } on FileSystemException catch (e) {
        final code = e.osError?.errorCode;
        final retryable = Platform.isWindows && (code == 5 || code == 32);
        if (!retryable || i >= delays.length) rethrow;
        await Future<void>.delayed(Duration(milliseconds: delays[i]));
      }
    }
  }

  Future<void> _writeGenerationStateFileAtomically(
    File target,
    String content,
  ) async {
    await target.parent.create(recursive: true);
    final tmp = _buildGenerationStateTempFile(target);
    try {
      await tmp.writeAsBytes(utf8.encode(content), flush: true);
      await _renameGenerationStateWithRetry(tmp, target.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
  }

  File _backupFile(Directory dir, String reason) {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return File(p.join(dir.path, 'generation_state.$reason.$stamp.json'));
  }

  /// Keep the complete original before dropping any unreadable or excess item.
  Future<String> backupGenerationStateBeforeRewrite(
    String original, {
    required bool damaged,
  }) => _enqueueGenerationStateIo(() async {
    final file = await _resolveGenerationStateFile(createDirectory: true);
    final backup = _backupFile(file.parent, damaged ? 'corrupt' : 'overflow');
    await _writeGenerationStateFileAtomically(backup, original);
    return backup.path;
  });

  Future<String?> _quarantineCorruptFileLocked(File file) async {
    if (!await file.exists()) return null;
    final backup = _backupFile(file.parent, 'corrupt');
    await _renameGenerationStateWithRetry(file, backup.path);
    await _removeLegacyGenerationStatePreference();
    _lastQuarantinedGenerationStatePath = backup.path;
    _quarantinedGenerationStateCount++;
    AppLogger.w('Quarantined corrupt generation state to ${backup.path}', _tag);
    return backup.path;
  }

  Future<File> _resolveGenerationStateFile({
    required bool createDirectory,
  }) async {
    final path = _generationStateFilePath ??= p.join(
      (await getApplicationSupportDirectory()).path,
      'generation_state',
      _generationStateFileName,
    );
    final file = File(path);
    if (createDirectory) await file.parent.create(recursive: true);
    return file;
  }

  /// 保存生成参数中的 Vibe 和精准参考状态
  Future<void> saveGenerationState({
    required List<Map<String, dynamic>> vibeReferences,
    required List<Map<String, dynamic>> preciseReferences,
    required bool normalizeVibeStrength,
  }) async {
    try {
      await saveGenerationStateJson(
        jsonEncode({
          'vibeReferences': vibeReferences,
          'preciseReferences': preciseReferences,
          'normalizeVibeStrength': normalizeVibeStrength,
          'savedAt': DateTime.now().toIso8601String(),
        }),
      );
      AppLogger.d(
        'Generation state saved: ${vibeReferences.length} vibes, ${preciseReferences.length} precise refs',
        _tag,
      );
    } catch (e, stackTrace) {
      AppLogger.e('Failed to save generation state', e, stackTrace, _tag);
    }
  }

  /// 仅在目标路径已解析且无在途异步 IO 时执行同目录同步原子写盘，供销毁前最后刷盘使用。
  bool trySaveGenerationStateJsonSync(String stateJson) {
    final cachedPath = _generationStateFilePath;
    if (cachedPath == null || _generationStateIo.locked) return false;
    final target = File(cachedPath);
    File? tmp;
    try {
      target.parent.createSync(recursive: true);
      tmp = _buildGenerationStateTempFile(target);
      tmp.writeAsBytesSync(utf8.encode(stateJson), flush: true);
      tmp.renameSync(target.path);
      AppLogger.d('Generation state JSON saved synchronously to file', _tag);
      return true;
    } catch (e) {
      try {
        if (tmp != null && tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      AppLogger.w('Synchronous generation state flush failed: $e', _tag);
      return false;
    }
  }

  /// 保存已序列化的生成状态（同目录临时文件落盘并原子替换）。
  Future<void> saveGenerationStateJson(String stateJson) {
    return _enqueueGenerationStateIo(() async {
      final span = VibePerformanceDiagnostics.start(
        'storage.saveGenerationStateJson',
        details: {'chars': stateJson.length},
      );
      var target = 'none';
      try {
        final file = await _resolveGenerationStateFile(createDirectory: true);
        // A fallback preference would be hidden by the old file at next launch.
        await _writeGenerationStateFileAtomically(file, stateJson);
        target = 'file';
        await _removeLegacyGenerationStatePreference();
      } finally {
        span.finish(details: {'target': target});
      }
    });
  }

  /// 隔离损坏的参考图生成状态存档，保留同目录原始副本并解除主档阻塞。
  Future<String?> quarantineCorruptGenerationState({String? rawContent}) {
    return _enqueueGenerationStateIo(() async {
      try {
        final file = await _resolveGenerationStateFile(createDirectory: false);
        if (await file.exists()) {
          if (rawContent == null || await file.readAsString() != rawContent) {
            return null; // Changed since the failed decode. Reload on next save.
          }
          return await _quarantineCorruptFileLocked(file);
        }
        final prefs = await SharedPreferences.getInstance();
        if (rawContent == null ||
            prefs.getString(_generationStateKey) != rawContent) {
          return null;
        }
        final backup = _backupFile(file.parent, 'corrupt');
        await _writeGenerationStateFileAtomically(backup, rawContent);
        await prefs.remove(_generationStateKey);
        _lastQuarantinedGenerationStatePath = backup.path;
        _quarantinedGenerationStateCount++;
        return backup.path;
      } catch (e, stackTrace) {
        AppLogger.e(
          'Failed to quarantine corrupt generation state',
          e,
          stackTrace,
          _tag,
        );
        return null;
      }
    });
  }

  /// 加载生成参数状态
  Future<Map<String, dynamic>?> loadGenerationState() async {
    try {
      final jsonString = await loadGenerationStateJson();
      if (jsonString == null) return null;
      final stateData = jsonDecode(jsonString) as Map<String, dynamic>;
      AppLogger.d('Generation state loaded', _tag);
      return stateData;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to load generation state', e, stackTrace, _tag);
      return null;
    }
  }

  /// 加载已序列化的生成状态。
  Future<String?> loadGenerationStateJson() {
    return _enqueueGenerationStateIo(() async {
      final span = VibePerformanceDiagnostics.start(
        'storage.loadGenerationStateJson',
      );
      var source = 'missing';
      var chars = 0;
      try {
        final file = await _resolveGenerationStateFile(createDirectory: false);
        // Only a definitively absent file can fall back to legacy preferences.
        try {
          final bytes = await file.readAsBytes();
          try {
            final jsonString = utf8.decode(bytes);
            source = 'file';
            chars = jsonString.length;
            return jsonString;
          } on FormatException {
            source = 'corrupt_file';
            await _quarantineCorruptFileLocked(file);
            return null;
          }
        } on PathNotFoundException {
          if (await FileSystemEntity.type(file.path) !=
              FileSystemEntityType.notFound) {
            rethrow;
          }
        }
        final prefs = await SharedPreferences.getInstance();
        final jsonString = prefs.getString(_generationStateKey);
        if (jsonString != null) {
          source = 'sharedPreferences';
          chars = jsonString.length;
          AppLogger.d(
            'Generation state JSON loaded from SharedPreferences',
            _tag,
          );
        }
        return jsonString;
      } catch (e, stackTrace) {
        AppLogger.e(
          'Failed to load generation state JSON',
          e,
          stackTrace,
          _tag,
        );
        rethrow;
      } finally {
        span.finish(details: {'source': source, 'chars': chars});
      }
    });
  }

  Future<void> _removeLegacyGenerationStatePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(_generationStateKey)) {
        await prefs.remove(_generationStateKey);
      }
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to remove legacy generation state preference',
        e,
        stackTrace,
        _tag,
      );
    }
  }

  /// 清除保存的生成状态
  Future<void> clearGenerationState() {
    return _enqueueGenerationStateIo(() async {
      try {
        final file = await _resolveGenerationStateFile(createDirectory: false);
        if (await file.exists()) await file.delete();
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_generationStateKey);
        AppLogger.d('Generation state cleared', _tag);
      } catch (e, stackTrace) {
        AppLogger.e('Failed to clear generation state: $e', _tag, stackTrace);
      }
    });
  }
}

/// Provider
@Riverpod(keepAlive: true)
VibeLibraryStorageService vibeLibraryStorageService(Ref ref) {
  return VibeLibraryStorageService(fileStorage: VibeFileStorageService());
}
