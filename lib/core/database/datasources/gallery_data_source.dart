import 'dart:convert';
import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../../data/models/gallery/local_image_record.dart'
    show MetadataStatus;
import '../../../data/models/gallery/gallery_collection_info.dart';
import '../../../data/models/gallery/image_collection.dart';
import '../../../data/models/gallery/gallery_dashboard_snapshot.dart';
import '../../../data/models/gallery/nai_image_metadata.dart';
import '../../../data/services/image_metadata_service.dart';
import '../../../data/services/metadata/unified_metadata_parser.dart';
import '../../constants/api_constants.dart';
import '../../utils/app_logger.dart';
import '../../utils/gallery_path_utils.dart';
import '../../utils/tag_normalizer.dart';
import 'gallery_stack_index.dart';
import '../base_data_source.dart';
import '../data_source.dart'
    show DataSourceHealth, DataSourceType, HealthStatus;
import '../utils/lru_cache.dart';

part 'gallery_data_source_records.dart';
part 'gallery_data_source_schema.dart';
part 'gallery_data_source_statistics.dart';
part 'gallery_data_source_dimensions.dart';
part 'gallery_data_source_import.dart';
part 'gallery_data_source_advanced_search.dart';
part 'gallery_data_source_collections.dart';
part 'gallery_data_source_metadata.dart';
part 'gallery_data_source_management.dart';

/// 画廊数据源
///
/// 管理本地图片画廊的数据存储和查询，支持图片元数据、标签、收藏和全文搜索。
class GalleryDataSource extends EnhancedBaseDataSource
    with GalleryDataSourceSchema {
  static final GalleryDataSource _instance = GalleryDataSource._internal();
  factory GalleryDataSource() => _instance;
  GalleryDataSource._internal();

  static const int _maxImageCacheSize = 500;
  static const int _maxQueryCacheSize = 100;
  static const int _slowQueryThresholdMs = 500;

  static const String _imagesTable = 'gallery_images';
  static const String _metadataTable = 'gallery_metadata';
  static const String _favoritesTable = 'gallery_favorites';
  static const String _tagsTable = 'gallery_tags';
  static const String _imageTagsTable = 'gallery_image_tags';
  static const String _scanLogsTable = 'gallery_scan_logs';
  static const String _ftsIndexTable = 'gallery_fts_index';
  static const String _collectionsTable = 'gallery_collections';
  static const String _collectionItemsTable = 'gallery_collection_items';

  /// 一次性迁移/回填作业的完成标记（key=value 小表，见 schema 迁移区）
  static const String _galleryMetaTable = 'gallery_meta';

  /// NAI-only 过滤的 SQL 条件（别名 `m` = gallery_metadata）。
  ///
  /// has_metadata=1 只代表「读出了生成参数」，A1111/ComfyUI 等别家工具的
  /// 图同样会命中。真 NAI 图按三通道识别，任一命中即算：
  /// - software/source 含 NovelAI 指纹（官方下载件、EXIF Source 指纹）
  /// - model 为官方 slug（nai-diffusion-*）
  /// - raw_json 含 NAI 请求特征键（ucPreset/request_type/v4_prompt/
  ///   signed_hash/noise_schedule）——stealth 隐写图无 software 时靠它
  static const String _naiOnlyCondition =
      'COALESCE(m.has_metadata, 0) = 1 AND ('
      "m.software LIKE '%NovelAI%' "
      "OR m.source LIKE '%NovelAI%' "
      "OR m.model LIKE 'nai-diffusion%' "
      "OR m.raw_json LIKE '%ucPreset%' "
      "OR m.raw_json LIKE '%request_type%' "
      "OR m.raw_json LIKE '%v4_prompt%' "
      "OR m.raw_json LIKE '%signed_hash%' "
      "OR m.raw_json LIKE '%noise_schedule%'"
      ')';

  // LRU 缓存
  final LRUCache<int, GalleryImageRecord> _imageCache = LRUCache(
    maxSize: _maxImageCacheSize,
  );
  final LRUCache<_QueryCacheKey, List<dynamic>> _queryCache = LRUCache(
    maxSize: _maxQueryCacheSize,
  );
  final Set<int> _favoriteCache = <int>{};
  bool _favoritesLoaded = false;
  int _dataRevision = 0;

  // 慢查询日志
  final List<SlowQueryLog> _slowQueryLogs = [];
  static const int _maxSlowQueryLogs = 100;

  @override
  String get name => 'gallery';

  @override
  DataSourceType get type => DataSourceType.gallery;

  @override
  Set<String> get dependencies => {};

  /// 清除所有缓存
  void clearCache() {
    _imageCache.clear();
    _queryCache.clear();
    _favoriteCache.clear();
    _favoritesLoaded = false;
    _slowQueryLogs.clear();
    AppLogger.i('Gallery cache cleared', 'GalleryDS');
  }

  /// 清除查询缓存
  void clearQueryCache() {
    _queryCache.clear();
    AppLogger.d('Gallery query cache cleared', 'GalleryDS');
  }

  /// 当前数据版本
  ///
  /// 每次会影响搜索/过滤结果的写操作完成后都会递增，
  /// 供上层缓存感知底层数据已变化。
  int get dataRevision => _dataRevision;

  void _markDataChanged() {
    _dataRevision++;
    _queryCache.clear();
  }

  Future<String> getStatisticsSignature() => _readStatisticsSignature();

  /// 获取缓存统计
  Map<String, dynamic> getCacheStatistics() => {
    'imageCache': _imageCache.statistics,
    'queryCache': _queryCache.statistics,
    'favoriteCacheSize': _favoriteCache.length,
    'slowQueryCount': _slowQueryLogs.length,
  };

  /// 获取慢查询日志
  List<SlowQueryLog> getSlowQueryLogs() => List.unmodifiable(_slowQueryLogs);

  /// 记录慢查询
  void _logSlowQuery(String operation, int durationMs, {String? details}) {
    if (durationMs < _slowQueryThresholdMs) return;

    final log = SlowQueryLog(
      operation: operation,
      durationMs: durationMs,
      timestamp: DateTime.now(),
      details: details,
    );

    _slowQueryLogs.add(log);
    if (_slowQueryLogs.length > _maxSlowQueryLogs) {
      _slowQueryLogs.removeAt(0);
    }

    AppLogger.w('Slow query: $operation took ${durationMs}ms', 'GalleryDS');
  }

  /// 包装查询并记录性能
  Future<T> _trackQuery<T>(
    String operation,
    Future<T> Function() query, {
    String? details,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      return await query();
    } finally {
      stopwatch.stop();
      _logSlowQuery(operation, stopwatch.elapsedMilliseconds, details: details);
    }
  }

  // ============================================================
  // 图片记录 CRUD 操作
  // ============================================================

  Future<int> upsertImage({
    required String filePath,
    required String fileName,
    required int fileSize,
    int? width,
    int? height,
    double? aspectRatio,
    required DateTime createdAt,
    required DateTime modifiedAt,
    String? resolutionKey,
    MetadataStatus? metadataStatus,
    bool? isFavorite,
    DateTime? lastScannedAt,
  }) async {
    final id = await executeWrite(
      'upsertImage',
      (db) async {
        final dateYmd = _formatDateYmd(modifiedAt);
        final now = DateTime.now();

        final existingResult = await db.rawQuery(
          'SELECT id FROM $_imagesTable WHERE file_path = ?',
          [filePath],
        );
        var existingId = existingResult.isNotEmpty
            ? (existingResult.first['id'] as num?)?.toInt()
            : null;
        if (existingId == null && Platform.isWindows) {
          final targetKey = galleryFilePathKey(filePath);
          final normalized = normalizeGalleryFilePath(filePath).toLowerCase();
          final aliasRows = await db.rawQuery(
            "SELECT id, file_path FROM $_imagesTable "
            "WHERE LOWER(REPLACE(file_path, '/', '\\')) = ?",
            [normalized],
          );
          for (final row in aliasRows) {
            final rowPath = row['file_path'] as String?;
            if (rowPath != null && galleryFilePathKey(rowPath) == targetKey) {
              existingId = (row['id'] as num?)?.toInt();
              break;
            }
          }
        }

        if (existingId != null) {
          _imageCache.remove(existingId);
        }

        final map = {
          'file_path': filePath,
          'file_name': fileName,
          'file_size': fileSize,
          'width': width,
          'height': height,
          'aspect_ratio': aspectRatio,
          'created_at': createdAt.millisecondsSinceEpoch,
          'modified_at': modifiedAt.millisecondsSinceEpoch,
          'indexed_at': now.millisecondsSinceEpoch,
          'last_scanned_at': lastScannedAt?.millisecondsSinceEpoch,
          'date_ymd': dateYmd,
          'resolution_key': resolutionKey,
          'metadata_status': (metadataStatus ?? MetadataStatus.none).index,
          'is_favorite': (isFavorite ?? false) ? 1 : 0,
          'is_deleted': 0,
        };

        final id =
            existingId ??
            await db.insert(
              _imagesTable,
              map,
              conflictAlgorithm: ConflictAlgorithm.abort,
            );
        if (existingId != null) {
          await db.update(
            _imagesTable,
            map,
            where: 'id = ?',
            whereArgs: [existingId],
          );
        }

        // 【优化】高频操作不记录，避免日志刷屏
        // AppLogger.d('Upserted image: $fileName (id=$id)', 'GalleryDS');
        return id;
      },
      timeout: const Duration(seconds: 30),
      maxRetries: 3,
    );

    _markDataChanged();
    return id;
  }

  Future<int?> getImageIdByPath(String filePath) async {
    try {
      return await execute(
        'getImageIdByPath',
        (db) async {
          final result = await db.rawQuery(
            'SELECT id FROM $_imagesTable WHERE file_path = ? AND is_deleted = 0',
            [filePath],
          );

          if (result.isNotEmpty) {
            return (result.first['id'] as num?)?.toInt();
          }

          if (Platform.isWindows) {
            final targetKey = galleryFilePathKey(filePath);
            final normalized = normalizeGalleryFilePath(filePath).toLowerCase();
            final aliasRows = await db.rawQuery(
              "SELECT id, file_path FROM $_imagesTable WHERE is_deleted = 0 "
              "AND LOWER(REPLACE(file_path, '/', '\\')) = ?",
              [normalized],
            );
            for (final row in aliasRows) {
              final rowPath = row['file_path'] as String?;
              if (rowPath != null && galleryFilePathKey(rowPath) == targetKey) {
                return (row['id'] as num?)?.toInt();
              }
            }
          }
          return null;
        },
        timeout: const Duration(seconds: 10),
        maxRetries: 3,
      );
    } catch (e, stack) {
      AppLogger.e(
        'Failed to get image ID by path: $filePath',
        e,
        stack,
        'GalleryDS',
      );
      return null;
    }
  }

  Future<void> updateFilePath(
    int imageId,
    String newPath, {
    String? newFileName,
    bool replaceDeletedAtTarget = false,
  }) async {
    try {
      await executeWrite(
        'updateFilePath',
        (db) async {
          final fileName =
              newFileName ?? newPath.split(Platform.pathSeparator).last;

          await db.transaction((txn) async {
            if (replaceDeletedAtTarget) {
              final staleIds = await _findDeletedIdsMatchingPaths(txn, [
                newPath,
              ], excludeId: imageId);
              await _deleteRowsByIds(txn, staleIds);
              for (final staleId in staleIds) {
                _imageCache.remove(staleId);
              }
            }

            await txn.update(
              _imagesTable,
              {
                'file_path': newPath,
                'file_name': fileName,
                'indexed_at': DateTime.now().millisecondsSinceEpoch,
                // 移动/重命名 = 记录有效，重置软删标记
                // （否则一致性检查先标删旧路径后，移动后的记录不可见）
                'is_deleted': 0,
              },
              where: 'id = ?',
              whereArgs: [imageId],
            );
          });

          _imageCache.remove(imageId);
        },
        timeout: const Duration(seconds: 10),
        maxRetries: 3,
      );

      _markDataChanged();

      AppLogger.d(
        'Updated file path for image $imageId: $newPath',
        'GalleryDS',
      );
    } catch (e, stack) {
      AppLogger.e(
        'Failed to update file path for image $imageId: $newPath',
        e,
        stack,
        'GalleryDS',
      );
      rethrow;
    }
  }

  Future<List<int>> _findDeletedIdsMatchingPaths(
    DatabaseExecutor txn,
    List<String> filePaths, {
    int? excludeId,
  }) async {
    if (filePaths.isEmpty) return const [];
    final wantedKeys = filePaths.map(galleryFilePathKey).toSet();
    final matchedIds = <int>{};

    for (final paths in chunk(filePaths, 900)) {
      final placeholders = List.filled(paths.length, '?').join(',');
      final rows = await txn.rawQuery(
        'SELECT id, file_path FROM $_imagesTable '
        'WHERE is_deleted = 1 AND file_path IN ($placeholders)',
        paths,
      );
      for (final row in rows) {
        final id = (row['id'] as num?)?.toInt();
        final path = row['file_path'] as String?;
        if (id == null || id == excludeId || path == null) continue;
        matchedIds.add(id);
        wantedKeys.remove(galleryFilePathKey(path));
      }
    }

    if (Platform.isWindows && wantedKeys.isNotEmpty) {
      final deletedRows = await txn.rawQuery(
        'SELECT id, file_path FROM $_imagesTable WHERE is_deleted = 1',
      );
      for (final row in deletedRows) {
        final id = (row['id'] as num?)?.toInt();
        final path = row['file_path'] as String?;
        if (id == null || id == excludeId || path == null) continue;
        if (wantedKeys.contains(galleryFilePathKey(path))) {
          matchedIds.add(id);
        }
      }
    }

    return matchedIds.toList(growable: false);
  }

  Future<void> _deleteRowsByIds(Transaction txn, List<int> ids) async {
    if (ids.isEmpty) return;
    for (final batchIds in chunk(ids, 900)) {
      final placeholders = List.filled(batchIds.length, '?').join(',');
      await txn.rawDelete(
        'DELETE FROM $_ftsIndexTable WHERE image_id IN ($placeholders)',
        batchIds,
      );
      await txn.rawDelete(
        'DELETE FROM $_imagesTable WHERE id IN ($placeholders) AND is_deleted = 1',
        batchIds,
      );
    }
  }

  /// 彻底删除已确认清除的软删数据库记录（按规范路径键匹配），避免旧行
  /// 占用 `file_path` 唯一约束导致后续同名新图无法入库或显示旧尺寸。
  Future<int> purgeDeletedImageRowsByPaths(List<String> filePaths) async {
    if (filePaths.isEmpty) return 0;
    final deletedIds = await executeWrite(
      'purgeDeletedImageRowsByPaths',
      (db) => db.transaction((txn) async {
        final ids = await _findDeletedIdsMatchingPaths(txn, filePaths);
        await _deleteRowsByIds(txn, ids);
        return ids;
      }),
      timeout: const Duration(seconds: 30),
      maxRetries: 3,
    );
    if (deletedIds.isNotEmpty) {
      for (final id in deletedIds) {
        _imageCache.remove(id);
      }
      _markDataChanged();
    }
    return deletedIds.length;
  }

  /// 分页读取活跃记录的轻量版本信息（路径、大小、修改时间），
  /// 用于启动时快速识别总数未变但内容已变更的离线变动。
  Future<List<({int id, String filePath, int fileSize, int modifiedAtMs})>>
  getActiveFileVersionPage({required int afterId, int limit = 5000}) async {
    return execute(
      'getActiveFileVersionPage',
      (db) async {
        final rows = await db.rawQuery(
          '''
          SELECT id, file_path, file_size, modified_at
          FROM $_imagesTable
          WHERE is_deleted = 0 AND id > ?
          ORDER BY id ASC
          LIMIT ?
          ''',
          [afterId, limit],
        );
        final page =
            <({int id, String filePath, int fileSize, int modifiedAtMs})>[];
        for (final row in rows) {
          final id = (row['id'] as num?)?.toInt();
          final filePath = row['file_path'] as String?;
          if (id == null || filePath == null) continue;
          page.add((
            id: id,
            filePath: filePath,
            fileSize: (row['file_size'] as num?)?.toInt() ?? 0,
            modifiedAtMs: (row['modified_at'] as num?)?.toInt() ?? 0,
          ));
        }
        return page;
      },
      timeout: const Duration(seconds: 30),
      maxRetries: 2,
    );
  }

  Future<Map<String, int?>> getImageIdsByPaths(
    List<String> filePaths, {
    bool includeDeleted = false,
  }) async {
    if (filePaths.isEmpty) return {};

    return _trackQuery('getImageIdsByPaths', () async {
      try {
        final result = <String, int?>{};
        final keyToId = <String, int>{};
        const batchSize = 900;
        final chunks = chunk(filePaths, batchSize);

        for (final chunk in chunks) {
          await execute(
            'getImageIdsByPaths',
            (db) async {
              final placeholders = List.filled(chunk.length, '?').join(',');

              final dbResult = await db.rawQuery('''
                  SELECT id, file_path FROM $_imagesTable
                  WHERE file_path IN ($placeholders) ${includeDeleted ? '' : 'AND +is_deleted = 0'}
                  ''', chunk);

              for (final row in dbResult) {
                final path = row['file_path'] as String?;
                final id = (row['id'] as num?)?.toInt();
                if (path == null || id == null) continue;
                result[path] = id;
                keyToId[galleryFilePathKey(path)] = id;
              }
            },
            timeout: const Duration(seconds: 30),
            maxRetries: 3,
          );
        }

        if (Platform.isWindows) {
          final missingKeys = <String>{
            for (final path in filePaths)
              if (!result.containsKey(path) &&
                  !keyToId.containsKey(galleryFilePathKey(path)))
                galleryFilePathKey(path),
          };
          if (missingKeys.isNotEmpty) {
            await execute(
              'getImageIdsByPaths#winAlias',
              (db) async {
                final rows = await db.rawQuery(
                  includeDeleted
                      ? 'SELECT id, file_path FROM $_imagesTable'
                      : 'SELECT id, file_path FROM $_imagesTable WHERE is_deleted = 0',
                );
                for (final row in rows) {
                  final path = row['file_path'] as String?;
                  final id = (row['id'] as num?)?.toInt();
                  if (path == null || id == null) continue;
                  final key = galleryFilePathKey(path);
                  if (missingKeys.contains(key)) {
                    keyToId.putIfAbsent(key, () => id);
                  }
                }
              },
              timeout: const Duration(seconds: 30),
              maxRetries: 2,
            );
          }
        }

        for (final path in filePaths) {
          result.putIfAbsent(path, () => keyToId[galleryFilePathKey(path)]);
        }

        return result;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to get image IDs by paths: ${filePaths.length} paths',
          e,
          stack,
          'GalleryDS',
        );
        return {for (final path in filePaths) path: null};
      }
    }, details: '${filePaths.length} paths');
  }

  Future<GalleryImageRecord?> getImageById(int id) async {
    final cached = _imageCache.get(id);
    if (cached != null) {
      return cached;
    }

    try {
      return await execute(
        'getImageById',
        (db) async {
          final result = await db.rawQuery(
            '''
            SELECT * FROM $_imagesTable
            WHERE id = ? AND is_deleted = 0
            ''',
            [id],
          );

          if (result.isEmpty) return null;

          final record = GalleryImageRecord.fromMap(result.first);
          _imageCache.put(id, record);

          return record;
        },
        timeout: const Duration(seconds: 10),
        maxRetries: 3,
      );
    } catch (e, stack) {
      AppLogger.e('Failed to get image by ID: $id', e, stack, 'GalleryDS');
      return null;
    }
  }

  Future<List<GalleryImageRecord>> getImagesByIds(List<int> ids) async {
    if (ids.isEmpty) return [];

    final results = <GalleryImageRecord>[];
    final missingIds = <int>[];

    // 从缓存中获取
    for (final id in ids) {
      final cached = _imageCache.get(id);
      if (cached != null) {
        results.add(cached);
      } else {
        missingIds.add(id);
      }
    }

    return _trackQuery('getImagesByIds', () async {
      // 批量查询缺失的 ID
      if (missingIds.isNotEmpty) {
        const batchSize = 900;
        final chunks = chunk(missingIds, batchSize);

        for (final batch in chunks) {
          await execute(
            'getImagesByIds.batch',
            (db) async {
              try {
                final placeholders = List.filled(batch.length, '?').join(',');

                final dbResults = await db.rawQuery('''
                    SELECT * FROM $_imagesTable
                    WHERE id IN ($placeholders) AND +is_deleted = 0
                    ''', batch);

                for (final row in dbResults) {
                  final record = GalleryImageRecord.fromMap(row);
                  results.add(record);

                  if (record.id != null) {
                    _imageCache.put(record.id!, record);
                  }
                }
              } catch (e, stack) {
                AppLogger.e(
                  'Failed to get images by IDs',
                  e,
                  stack,
                  'GalleryDS',
                );
              }
            },
            timeout: const Duration(seconds: 30),
            maxRetries: 3,
          );
        }
      }

      // 按原始顺序排序
      final idIndexMap = {for (var i = 0; i < ids.length; i++) ids[i]: i};
      results.sort((a, b) {
        final indexA = idIndexMap[a.id] ?? 0;
        final indexB = idIndexMap[b.id] ?? 0;
        return indexA.compareTo(indexB);
      });

      return results;
    }, details: '${ids.length} IDs, ${missingIds.length} missing');
  }

  Future<List<GalleryImageRecord>> queryImages({
    int limit = 50,
    int offset = 0,
    String orderBy = 'modified_at',
    bool descending = true,
  }) async {
    // 缓存键
    final cacheKey = _QueryCacheKey('queryImages', {
      'limit': limit,
      'offset': offset,
      'orderBy': orderBy,
      'descending': descending,
    });

    // 检查缓存
    final cached = _queryCache.get(cacheKey);
    if (cached != null) {
      return cached.cast<GalleryImageRecord>();
    }

    return _trackQuery('queryImages', () async {
      return await execute('queryImages', (db) async {
        try {
          final validColumns = {
            'modified_at',
            'created_at',
            'indexed_at',
            'file_name',
            'file_size',
            'id',
          };
          final safeOrderBy = validColumns.contains(orderBy)
              ? orderBy
              : 'modified_at';
          final orderDirection = descending ? 'DESC' : 'ASC';

          final results = await db.rawQuery(
            '''
              SELECT * FROM $_imagesTable
              WHERE is_deleted = 0
              ORDER BY $safeOrderBy $orderDirection
              LIMIT ? OFFSET ?
              ''',
            [limit, offset],
          );

          final records = results
              .map((row) => GalleryImageRecord.fromMap(row))
              .toList();

          // 更新缓存
          _queryCache.put(cacheKey, records);

          return records;
        } catch (e, stack) {
          AppLogger.e('Failed to query images', e, stack, 'GalleryDS');
          return [];
        }
      });
    }, details: 'limit=$limit, offset=$offset');
  }

  Future<List<GalleryImageRecord>> queryFavoriteImages({
    int limit = 50,
    int offset = 0,
    String orderBy = 'modified_at',
    bool descending = true,
  }) async {
    final cacheKey = _QueryCacheKey('queryFavoriteImages', {
      'limit': limit,
      'offset': offset,
      'orderBy': orderBy,
      'descending': descending,
    });

    final cached = _queryCache.get(cacheKey);
    if (cached != null) {
      return cached.cast<GalleryImageRecord>();
    }

    return _trackQuery('queryFavoriteImages', () async {
      return await execute('queryFavoriteImages', (db) async {
        try {
          final validImageColumns = {
            'modified_at',
            'created_at',
            'indexed_at',
            'file_name',
            'file_size',
            'id',
          };
          final useFavoriteOrder = orderBy == 'favorited_at';
          final safeOrderBy = useFavoriteOrder
              ? 'f.favorited_at'
              : validImageColumns.contains(orderBy)
              ? 'i.$orderBy'
              : 'i.modified_at';
          final orderDirection = descending ? 'DESC' : 'ASC';

          final results = await db.rawQuery(
            '''
              SELECT i.* FROM $_imagesTable i
              INNER JOIN $_favoritesTable f ON i.id = f.image_id
              WHERE i.is_deleted = 0
              ORDER BY $safeOrderBy $orderDirection
              LIMIT ? OFFSET ?
              ''',
            [limit, offset],
          );

          final records = results
              .map((row) => GalleryImageRecord.fromMap(row))
              .toList();
          _queryCache.put(cacheKey, records);
          return records;
        } catch (e, stack) {
          AppLogger.e('Failed to query favorite images', e, stack, 'GalleryDS');
          return [];
        }
      });
    }, details: 'limit=$limit, offset=$offset');
  }

  Future<void> markAsDeleted(String filePath) async {
    await executeWrite('markAsDeleted', (db) async {
      try {
        final result = await db.rawQuery(
          'SELECT id FROM $_imagesTable WHERE file_path = ?',
          [filePath],
        );

        if (result.isNotEmpty) {
          final id = (result.first['id'] as num?)?.toInt();
          if (id != null) {
            _imageCache.remove(id);
          }
        }

        await db.update(
          _imagesTable,
          {'is_deleted': 1},
          where: 'file_path = ?',
          whereArgs: [filePath],
        );

        AppLogger.d('Marked as deleted: $filePath', 'GalleryDS');
      } catch (e, stack) {
        AppLogger.e(
          'Failed to mark as deleted: $filePath',
          e,
          stack,
          'GalleryDS',
        );
        rethrow;
      }
    });

    _markDataChanged();
  }

  /// 优化的批量 upsert 方法
  ///
  /// 解决 N+1 问题：使用预处理语句批量查询现有记录
  Future<List<int>> batchUpsertImages(
    List<GalleryImageRecord> records, {
    int batchSize = 50,
  }) async {
    if (records.isEmpty) return [];

    final result = await _trackQuery('batchUpsertImages', () async {
      final results = <int>[];
      final now = DateTime.now();

      // 按批次处理
      for (var i = 0; i < records.length; i += batchSize) {
        final end = (i + batchSize < records.length)
            ? i + batchSize
            : records.length;
        final batch = records.sublist(i, end);
        final batchIndex = i ~/ batchSize;

        final batchResults = await executeWrite(
          'batchUpsertImages#batch$batchIndex.txn',
          (db) async {
            final committed = await db.transaction((txn) async {
              final batchIds = <int>[];

              // 1. 批量查询现有记录（一次查询）
              final filePaths = batch.map((r) => r.filePath).toList();
              final placeholders = List.filled(filePaths.length, '?').join(',');
              final existingResults = await txn.rawQuery('''
                SELECT id, file_path FROM $_imagesTable
                WHERE file_path IN ($placeholders)
                ''', filePaths);

              // 构建路径到 ID 的映射
              final pathToIdMap = <String, int>{};
              final keyToIdMap = <String, int>{};
              for (final row in existingResults) {
                final path = row['file_path'] as String?;
                final id = (row['id'] as num?)?.toInt();
                if (path != null && id != null) {
                  pathToIdMap[path] = id;
                  keyToIdMap[galleryFilePathKey(path)] = id;
                }
              }

              if (Platform.isWindows) {
                final missingKeys = {
                  for (final record in batch)
                    if (!pathToIdMap.containsKey(record.filePath) &&
                        !keyToIdMap.containsKey(
                          galleryFilePathKey(record.filePath),
                        ))
                      galleryFilePathKey(record.filePath),
                };
                if (missingKeys.isNotEmpty) {
                  final aliasRows = await txn.rawQuery(
                    'SELECT id, file_path FROM $_imagesTable',
                  );
                  for (final row in aliasRows) {
                    final path = row['file_path'] as String?;
                    final id = (row['id'] as num?)?.toInt();
                    if (path == null || id == null) continue;
                    final key = galleryFilePathKey(path);
                    if (missingKeys.contains(key)) {
                      keyToIdMap.putIfAbsent(key, () => id);
                    }
                  }
                }
              }

              // 2. 批量插入/更新
              for (final record in batch) {
                final dateYmd = _formatDateYmd(record.modifiedAt);
                final existingId =
                    pathToIdMap[record.filePath] ??
                    keyToIdMap[galleryFilePathKey(record.filePath)];

                if (existingId != null) {
                  _imageCache.remove(existingId);
                }

                final map = {
                  'file_path': record.filePath,
                  'file_name': record.fileName,
                  'file_size': record.fileSize,
                  'width': record.width,
                  'height': record.height,
                  'aspect_ratio': record.aspectRatio,
                  'created_at': record.createdAt.millisecondsSinceEpoch,
                  'modified_at': record.modifiedAt.millisecondsSinceEpoch,
                  'indexed_at': now.millisecondsSinceEpoch,
                  'last_scanned_at':
                      record.lastScannedAt?.millisecondsSinceEpoch,
                  'date_ymd': dateYmd,
                  'resolution_key': record.resolutionKey,
                  'metadata_status': record.metadataStatus.index,
                  'is_favorite': record.isFavorite ? 1 : 0,
                  'is_deleted': record.isDeleted ? 1 : 0,
                };

                final id =
                    existingId ??
                    await txn.insert(
                      _imagesTable,
                      map,
                      conflictAlgorithm: ConflictAlgorithm.abort,
                    );
                if (existingId != null) {
                  await txn.update(
                    _imagesTable,
                    map,
                    where: 'id = ?',
                    whereArgs: [existingId],
                  );
                }

                batchIds.add(id);
              }

              return batchIds;
            });
            _markDataChanged();
            return committed;
          },
          timeout: const Duration(seconds: 60),
        );

        results.addAll(batchResults);

        if (end < records.length) {
          await Future.delayed(const Duration(milliseconds: 10));
        }
      }

      AppLogger.i(
        'Batch upserted ${records.length} images in ${(records.length / batchSize).ceil()} batches',
        'GalleryDS',
      );

      return results;
    }, details: '${records.length} records');

    return result;
  }

  Future<void> batchMarkAsDeleted(List<String> filePaths) =>
      _setDeleted(filePaths, deleted: true);

  Future<void> batchRestoreDeleted(List<String> filePaths) =>
      _setDeleted(filePaths, deleted: false);

  Future<void> _setDeleted(
    List<String> filePaths, {
    required bool deleted,
  }) async {
    if (filePaths.isEmpty) return;
    final operation = deleted ? 'batchMarkAsDeleted' : 'batchRestoreDeleted';
    await executeWrite(operation, (db) async {
      final ids = <int>{};
      await db.transaction((txn) async {
        final missingKeys = filePaths.map(galleryFilePathKey).toSet();
        for (final paths in chunk(filePaths, 900)) {
          final where =
              "file_path IN (${List.filled(paths.length, '?').join(',')})";
          final rows = await txn.query(
            _imagesTable,
            columns: ['id', 'file_path'],
            where: where,
            whereArgs: paths,
          );
          for (final row in rows) {
            ids.add(row['id'] as int);
            missingKeys.remove(galleryFilePathKey(row['file_path'] as String));
          }
          await txn.update(
            _imagesTable,
            {'is_deleted': deleted ? 1 : 0},
            where: where,
            whereArgs: paths,
          );
        }
        if (Platform.isWindows && missingKeys.isNotEmpty) {
          final aliasRows = await txn.query(
            _imagesTable,
            columns: ['id', 'file_path'],
          );
          final aliasIds = <int>[];
          for (final row in aliasRows) {
            final path = row['file_path'] as String?;
            if (path != null &&
                missingKeys.contains(galleryFilePathKey(path))) {
              final id = row['id'] as int;
              ids.add(id);
              aliasIds.add(id);
            }
          }
          for (final batchIds in chunk(aliasIds, 900)) {
            await txn.update(
              _imagesTable,
              {'is_deleted': deleted ? 1 : 0},
              where: 'id IN (${List.filled(batchIds.length, '?').join(',')})',
              whereArgs: batchIds,
            );
          }
        }
      });
      for (final id in ids) {
        _imageCache.remove(id);
      }
      _markDataChanged();
    });
  }

  /// 获取所有软删除（is_deleted=1）文件的路径集合。
  ///
  /// 删除池的文件仍在盘上，文件系统遍历会再次看到它们；
  /// 会话内以本集合为准做排除（DB 是软删的唯一权威来源）。
  Future<Set<String>> getDeletedImagePaths() async {
    return _trackQuery('getDeletedImagePaths', () async {
      try {
        return await execute(
          'getDeletedImagePaths',
          (db) async {
            final results = await db.rawQuery('''
                SELECT file_path FROM $_imagesTable
                WHERE is_deleted = 1
                ''');
            return results
                .map((row) => row['file_path'] as String?)
                .whereType<String>()
                .toSet();
          },
          timeout: const Duration(seconds: 30),
          maxRetries: 2,
        );
      } catch (e, stack) {
        AppLogger.e('Failed to get deleted image paths', e, stack, 'GalleryDS');
        return const {};
      }
    });
  }

  Future<int> countImages({bool includeDeleted = false}) async {
    return await execute('countImages', (db) async {
      try {
        String sql = 'SELECT COUNT(*) as count FROM $_imagesTable';
        if (!includeDeleted) {
          sql += ' WHERE is_deleted = 0';
        }

        final result = await db.rawQuery(sql);
        return (result.first['count'] as num?)?.toInt() ?? 0;
      } catch (e, stack) {
        AppLogger.e('Failed to count images', e, stack, 'GalleryDS');
        return 0;
      }
    });
  }

  /// 统计位于指定图库根目录内的图片数量（排除已移除源的历史保留记录）。
  ///
  /// 用于启动时与磁盘当前源图片数对齐，避免因已移除源仍保留在库中
  /// 导致每次冷启动误判数量不一致而强制全量扫描。
  Future<int> countImagesInRoots(
    List<String> rootPaths, {
    bool includeDeleted = false,
  }) async {
    final distinctRoots = galleryDistinctRoots(rootPaths);
    if (distinctRoots.isEmpty) return 0;

    return await execute('countImagesInRoots', (db) async {
      try {
        final conditions = <String>[];
        final args = <Object>[];

        for (final root in distinctRoots) {
          var normalized = normalizeGalleryFilePath(root);
          while (normalized.endsWith('/') || normalized.endsWith(r'\')) {
            normalized = normalized.substring(0, normalized.length - 1);
          }
          if (normalized.isEmpty) continue;

          if (Platform.isWindows) {
            final lower = normalized.toLowerCase();
            final escaped = _escapeLikeWithBang(lower);
            conditions.add(
              "(LOWER(REPLACE(file_path, '/', '\\')) = ? "
              "OR LOWER(REPLACE(file_path, '/', '\\')) LIKE ? ESCAPE '!')",
            );
            args.add(lower);
            args.add('$escaped\\%');
          } else {
            final escaped = _escapeLikeWithBang(normalized);
            conditions.add("(file_path = ? OR file_path LIKE ? ESCAPE '!')");
            args.add(normalized);
            args.add('$escaped/%');
          }
        }

        if (conditions.isEmpty) return 0;

        final whereParts = <String>[
          if (!includeDeleted) 'is_deleted = 0',
          '(${conditions.join(' OR ')})',
        ];
        final sql =
            'SELECT COUNT(*) as count FROM $_imagesTable WHERE ${whereParts.join(' AND ')}';
        final result = await db.rawQuery(sql, args);
        return (result.first['count'] as num?)?.toInt() ?? 0;
      } catch (e, stack) {
        AppLogger.e('Failed to count images in roots', e, stack, 'GalleryDS');
        return 0;
      }
    });
  }

  String _escapeLikeWithBang(String input) {
    return input
        .replaceAll('!', '!!')
        .replaceAll('%', '!%')
        .replaceAll('_', '!_');
  }

  /// 按元数据状态统计图片数量
  ///
  /// 返回一个 Map: {statusName: count}
  /// statusName: 'success', 'failed', 'none', 'imported'
  Future<Map<String, int>> countImagesByMetadataStatus() async {
    return await execute('countImagesByMetadataStatus', (db) async {
      try {
        const sql =
            '''
          SELECT metadata_status, COUNT(*) as count 
          FROM $_imagesTable 
          WHERE is_deleted = 0 
          GROUP BY metadata_status
        ''';
        AppLogger.d('[GalleryDS] Executing SQL: $sql', 'GalleryDS');
        final result = await db.rawQuery(sql);
        AppLogger.d('[GalleryDS] Query result: $result', 'GalleryDS');

        final counts = <String, int>{
          'success': 0,
          'failed': 0,
          'none': 0,
          'imported': 0,
        };

        for (final row in result) {
          final statusIndex = row['metadata_status'] as int? ?? 2; // 2 = none
          final count = (row['count'] as num?)?.toInt() ?? 0;

          final statusName = switch (statusIndex) {
            0 => 'success',
            1 => 'failed',
            3 => 'imported',
            _ => 'none',
          };
          counts[statusName] = count;
          AppLogger.d(
            '[GalleryDS] Status $statusIndex ($statusName): $count',
            'GalleryDS',
          );
        }

        AppLogger.i('[GalleryDS] Final counts: $counts', 'GalleryDS');
        return counts;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to count images by metadata status',
          e,
          stack,
          'GalleryDS',
        );
        return {'success': 0, 'failed': 0, 'none': 0, 'imported': 0};
      }
    });
  }

  int _formatDateYmd(DateTime date) {
    return date.year * 10000 + date.month * 100 + date.day;
  }

  @override
  Future<void> doDispose() async {
    clearCache();
    AppLogger.i('Gallery data source disposed', 'GalleryDS');
  }

  // ============================================================
  // 元数据操作
  // ============================================================

  Future<void> upsertMetadata(int imageId, NaiImageMetadata metadata) async {
    try {
      final fullPromptText = _buildFullPromptText(metadata);
      final positivePromptText = _buildSearchablePromptText(metadata);

      await executeWrite(
        'upsertMetadata',
        (db) async {
          // REPLACE 会整行覆盖，先取旧 is_nsfw 以免冲掉导入器写入的分级
          var existingNsfw = 0;
          try {
            final oldRows = await db.rawQuery(
              'SELECT is_nsfw FROM $_metadataTable WHERE image_id = ?',
              [imageId],
            );
            if (oldRows.isNotEmpty) {
              existingNsfw = (oldRows.first['is_nsfw'] as num?)?.toInt() ?? 0;
            }
          } catch (_) {
            // 旧库迁移缺失该列时忽略，保持默认 0
          }

          await db.insert(_metadataTable, {
            'image_id': imageId,
            'prompt': metadata.prompt,
            'negative_prompt': metadata.negativePrompt,
            'seed': metadata.seed,
            'sampler': metadata.sampler,
            'steps': metadata.steps,
            'cfg_scale': metadata.scale,
            'width': metadata.width,
            'height': metadata.height,
            'model': metadata.model,
            'smea': metadata.smea == true ? 1 : 0,
            'smea_dyn': metadata.smeaDyn == true ? 1 : 0,
            'noise_schedule': metadata.noiseSchedule,
            'cfg_rescale': metadata.cfgRescale,
            'uc_preset': metadata.ucPreset,
            'quality_toggle': metadata.qualityToggle == true ? 1 : 0,
            'is_img2img': metadata.isImg2Img ? 1 : 0,
            'strength': metadata.strength,
            'noise': metadata.noise,
            'software': metadata.software,
            'source': metadata.source,
            'version': metadata.version,
            'raw_json': metadata.rawJson,
            'has_metadata': metadata.hasData ? 1 : 0,
            'is_nsfw': existingNsfw,
            'full_prompt_text': fullPromptText,
            'positive_prompt_text': positivePromptText,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 3,
      );

      await _updateFtsIndex(imageId, positivePromptText);
      _markDataChanged();

      // 【优化】高频操作不记录，避免日志刷屏
      // AppLogger.d('Upserted metadata for image: $imageId', 'GalleryDS');
    } catch (e, stack) {
      AppLogger.e('Failed to upsert metadata: $imageId', e, stack, 'GalleryDS');
      rethrow;
    }
  }

  String _buildFullPromptText(NaiImageMetadata metadata) {
    final buffer = StringBuffer();

    void append(String? value) {
      final text = value?.trim();
      if (text == null || text.isEmpty) return;
      if (buffer.isNotEmpty) {
        buffer.write(' ');
      }
      buffer.write(text);
    }

    append(metadata.prompt);
    append(metadata.negativePrompt);
    for (final cp in metadata.characterPrompts) {
      append(cp);
    }
    for (final cp in metadata.characterNegativePrompts) {
      append(cp);
    }
    append(metadata.model);
    append(metadata.sampler);
    append(metadata.software);
    append(metadata.source);
    append(metadata.version);

    return buffer.toString();
  }

  /// 拼「可搜索正向文本」（positive_prompt_text 列 / FTS 索引口径）：
  /// 与 [_buildFullPromptText] 同序但剔除主/角色负面提示词——搜索框
  /// 语义是按画面内容找图，UC 里的常驻词（worst quality、watermark
  /// 等）不应命中。
  String _buildSearchablePromptText(NaiImageMetadata metadata) {
    final buffer = StringBuffer();

    void append(String? value) {
      final text = value == null
          ? null
          : TagNormalizer.normalizeGalleryQuery(value);
      if (text == null || text.isEmpty) return;
      if (buffer.isNotEmpty) {
        buffer.write(' ');
      }
      buffer.write(text);
    }

    append(metadata.prompt);
    for (final cp in metadata.characterPrompts) {
      append(cp);
    }
    append(metadata.model);
    append(metadata.sampler);
    append(metadata.software);
    append(metadata.source);
    append(metadata.version);

    return buffer.toString();
  }

  Future<void> _updateFtsIndex(int imageId, String promptText) async {
    await executeWrite(
      '_updateFtsIndex',
      (db) async {
        try {
          await db.delete(
            _ftsIndexTable,
            where: 'image_id = ?',
            whereArgs: [imageId],
          );

          await db.insert(_ftsIndexTable, {
            'image_id': imageId,
            'prompt_text': promptText,
          });
        } catch (e) {
          AppLogger.w(
            'Failed to update FTS index for image $imageId: $e',
            'GalleryDS',
          );
        }
      },
      timeout: const Duration(seconds: 5),
      maxRetries: 1,
    );
  }

  Future<void> batchUpsertMetadata(
    List<MapEntry<int, NaiImageMetadata>> metadataList, {
    int batchSize = 50,
  }) async {
    if (metadataList.isEmpty) return;

    for (var i = 0; i < metadataList.length; i += batchSize) {
      final end = (i + batchSize < metadataList.length)
          ? i + batchSize
          : metadataList.length;
      final batch = metadataList.sublist(i, end);
      final batchIndex = i ~/ batchSize;

      await executeWrite('batchUpsertMetadata#batch$batchIndex.txn', (
        db,
      ) async {
        await db.transaction((txn) async {
          final ftsUpdates = <int, String>{};

          // REPLACE 会整行覆盖，先按 image_id 批量取旧 is_nsfw，
          // 避免冲掉导入器写入的分级（与单条 upsertMetadata 同口径）。
          final existingNsfw = <int, int>{};
          if (batch.isNotEmpty) {
            final batchImageIds = batch.map((entry) => entry.key).toList();
            final placeholders = List.filled(
              batchImageIds.length,
              '?',
            ).join(',');
            try {
              final oldRows = await txn.rawQuery(
                'SELECT image_id, is_nsfw FROM $_metadataTable '
                'WHERE image_id IN ($placeholders)',
                batchImageIds,
              );
              for (final row in oldRows) {
                final imageId = (row['image_id'] as num?)?.toInt();
                if (imageId == null) continue;
                existingNsfw[imageId] = (row['is_nsfw'] as num?)?.toInt() ?? 0;
              }
            } catch (_) {
              // 旧库迁移缺失该列时忽略，保持默认 0
            }
          }

          for (final entry in batch) {
            final imageId = entry.key;
            final metadata = entry.value;
            final fullPromptText = _buildFullPromptText(metadata);
            final positivePromptText = _buildSearchablePromptText(metadata);

            await txn.insert(_metadataTable, {
              'image_id': imageId,
              'prompt': metadata.prompt,
              'negative_prompt': metadata.negativePrompt,
              'seed': metadata.seed,
              'sampler': metadata.sampler,
              'steps': metadata.steps,
              'cfg_scale': metadata.scale,
              'width': metadata.width,
              'height': metadata.height,
              'model': metadata.model,
              'smea': metadata.smea == true ? 1 : 0,
              'smea_dyn': metadata.smeaDyn == true ? 1 : 0,
              'noise_schedule': metadata.noiseSchedule,
              'cfg_rescale': metadata.cfgRescale,
              'uc_preset': metadata.ucPreset,
              'quality_toggle': metadata.qualityToggle == true ? 1 : 0,
              'is_img2img': metadata.isImg2Img ? 1 : 0,
              'strength': metadata.strength,
              'noise': metadata.noise,
              'software': metadata.software,
              'source': metadata.source,
              'version': metadata.version,
              'raw_json': metadata.rawJson,
              'has_metadata': metadata.hasData ? 1 : 0,
              'is_nsfw': existingNsfw[imageId] ?? 0,
              'full_prompt_text': fullPromptText,
              'positive_prompt_text': positivePromptText,
            }, conflictAlgorithm: ConflictAlgorithm.replace);

            ftsUpdates[imageId] = positivePromptText;
          }

          try {
            await _batchUpdateFtsIndex(txn, ftsUpdates);
          } catch (e) {
            AppLogger.w('Failed to batch update FTS index: $e', 'GalleryDS');
          }
        });
        _markDataChanged();
      }, timeout: const Duration(seconds: 60));

      if (end < metadataList.length) {
        await Future.delayed(const Duration(milliseconds: 10));
      }
    }

    AppLogger.i(
      'Batch upserted ${metadataList.length} metadata in ${(metadataList.length / batchSize).ceil()} batches',
      'GalleryDS',
    );
  }

  Future<void> _batchUpdateFtsIndex(
    Transaction txn,
    Map<int, String> updates,
  ) async {
    if (updates.isEmpty) return;

    final placeholders = List.filled(updates.length, '?').join(',');
    await txn.rawDelete(
      'DELETE FROM $_ftsIndexTable WHERE image_id IN ($placeholders)',
      updates.keys.toList(),
    );

    final batch = txn.batch();
    for (final entry in updates.entries) {
      batch.insert(_ftsIndexTable, {
        'image_id': entry.key,
        'prompt_text': entry.value,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<GalleryMetadataRecord?> getMetadataByImageId(int imageId) async {
    try {
      // 1. 先从 ImageMetadataService 获取（统一缓存）
      final imageRecord = await getImageById(imageId);
      if (imageRecord != null) {
        final metadata = await ImageMetadataService().getMetadata(
          imageRecord.filePath,
        );
        if (metadata != null && metadata.hasData) {
          return GalleryMetadataRecord.fromNaiMetadata(imageId, metadata);
        }
      }

      // 2. 回退到数据库查询
      return await execute(
        'getMetadataByImageId',
        (db) async {
          final result = await db.rawQuery(
            '''
            SELECT * FROM $_metadataTable
            WHERE image_id = ?
            ''',
            [imageId],
          );

          if (result.isEmpty) return null;

          return GalleryMetadataRecord.fromMap(result.first);
        },
        timeout: const Duration(seconds: 10),
        maxRetries: 3,
      );
    } catch (e, stack) {
      AppLogger.e(
        'Failed to get metadata by image ID: $imageId',
        e,
        stack,
        'GalleryDS',
      );
      return null;
    }
  }

  /// 批量读取元数据记录。
  ///
  /// [includeFullPromptText] 为 false 时跳过 `full_prompt_text` 列（全库约
  /// 100MB 文本）：网格页路径只消费 prompt/参数/raw_json，不读该列，
  /// 页内查询不再把它搬进 Dart。
  Future<Map<int, GalleryMetadataRecord?>> getMetadataByImageIds(
    List<int> imageIds, {
    bool includeFullPromptText = true,
  }) async {
    if (imageIds.isEmpty) return {};

    return _trackQuery('getMetadataByImageIds', () async {
      final results = <int, GalleryMetadataRecord?>{};

      try {
        // 直接从数据库批量查询
        const batchSize = 900;
        final chunks = chunk(imageIds, batchSize);

        for (final batch in chunks) {
          await execute(
            'getMetadataByImageIds',
            (db) async {
              final placeholders = List.filled(batch.length, '?').join(',');

              final dbResults = await db.rawQuery(
                'SELECT ${includeFullPromptText ? '*' : _metadataColumnsWithoutFullPromptText} '
                'FROM $_metadataTable '
                'WHERE image_id IN ($placeholders)',
                batch,
              );

              for (final id in batch) {
                results[id] = null;
              }

              for (final row in dbResults) {
                final record = GalleryMetadataRecord.fromMap(row);
                results[record.imageId] = record;
              }
            },
            timeout: const Duration(seconds: 30),
            maxRetries: 3,
          );
        }
      } catch (e, stack) {
        AppLogger.e(
          'Failed to get metadata by image IDs: ${imageIds.length} IDs',
          e,
          stack,
          'GalleryDS',
        );
        for (final id in imageIds) {
          results.putIfAbsent(id, () => null);
        }
      }

      return results;
    }, details: '${imageIds.length} IDs');
  }

  /// 除 `full_prompt_text` 外的元数据列集（网格页路径用）。
  ///
  /// 与 [GalleryMetadataRecord.fromMap] 的消费列一一对应（缺列走各自默认值）；
  /// 不含 `has_metadata`/`is_nsfw`/`vibe_*` 等 fromMap 不消费的列。
  static const String _metadataColumnsWithoutFullPromptText =
      'image_id, prompt, negative_prompt, seed, sampler, steps, cfg_scale, '
      'width, height, model, smea, smea_dyn, noise_schedule, cfg_rescale, '
      'uc_preset, quality_toggle, is_img2img, strength, noise, software, '
      'source, version, raw_json';

  /// 批量读取完整提示词文本（标签过滤用）。
  ///
  /// 全库标签过滤只需要这一列参与匹配，避免把 raw_json 等大列搬进 Dart
  /// （全库 4.9 万行约 518MB → 84MB）。
  Future<Map<int, String>> getFullPromptTextsByImageIds(List<int> imageIds) {
    return _getPromptTextsByImageIds(imageIds, 'full_prompt_text');
  }

  /// 批量读取正向可搜索文本（标签过滤兜底匹配用）。
  ///
  /// 与搜索框同口径：主/角色负面提示词不参与匹配——标签 chip 语义是
  /// 「画面上有这个内容」，UC 里的词不该命中。
  Future<Map<int, String>> getPositivePromptTextsByImageIds(
    List<int> imageIds,
  ) {
    return _getPromptTextsByImageIds(imageIds, 'positive_prompt_text');
  }

  Future<Map<int, String>> _getPromptTextsByImageIds(
    List<int> imageIds,
    String column,
  ) async {
    if (imageIds.isEmpty) return {};

    return _trackQuery('getPromptTextsByImageIds:$column', () async {
      final results = <int, String>{};

      try {
        const batchSize = 900;
        for (final batch in chunk(imageIds, batchSize)) {
          await execute(
            'getPromptTextsByImageIds:$column',
            (db) async {
              final placeholders = List.filled(batch.length, '?').join(',');
              final dbResults = await db.rawQuery(
                'SELECT image_id, $column FROM $_metadataTable '
                'WHERE image_id IN ($placeholders)',
                batch,
              );
              for (final row in dbResults) {
                results[row['image_id'] as int] = row[column] as String? ?? '';
              }
            },
            timeout: const Duration(seconds: 30),
            maxRetries: 3,
          );
        }
      } catch (e, stack) {
        AppLogger.e(
          'Failed to get prompt texts ($column): ${imageIds.length} IDs',
          e,
          stack,
          'GalleryDS',
        );
      }

      return results;
    }, details: '${imageIds.length} IDs');
  }

  // ============================================================
  // 收藏操作
  // ============================================================

  /// 幂等添加收藏（已在收藏表中则无操作）——「入子集即入根」用。
  ///
  /// 返回是否真正新插入。
  Future<bool> addFavorite(int imageId) async {
    final inserted = await executeWrite('addFavorite', (db) async {
      // rawUpdate 返回 sqlite3_changes()：新插入=1、OR IGNORE 跳过=0
      return db.rawUpdate(
        'INSERT OR IGNORE INTO $_favoritesTable (image_id, favorited_at) '
        'VALUES (?, ?)',
        [imageId, DateTime.now().millisecondsSinceEpoch],
      );
    });
    if (inserted == 1) {
      _favoriteCache.add(imageId);
      _markDataChanged();
      AppLogger.d('Added favorite (idempotent): $imageId', 'GalleryDS');
      return true;
    }
    return false;
  }

  /// 批量取消收藏（从「收藏」根移除），返回实际取消的图片数。
  Future<int> removeFavorites(List<int> imageIds) async {
    if (imageIds.isEmpty) return 0;

    var removed = 0;
    const batchSize = 900;
    for (final chunk in chunk(imageIds, batchSize)) {
      final placeholders = List.filled(chunk.length, '?').join(',');
      removed += await executeWrite(
        'removeFavorites',
        (db) async {
          return db.rawDelete(
            'DELETE FROM $_favoritesTable WHERE image_id IN ($placeholders)',
            chunk,
          );
        },
        timeout: const Duration(seconds: 10),
        maxRetries: 3,
      );
    }
    for (final id in imageIds) {
      _favoriteCache.remove(id);
    }
    if (removed > 0) {
      _markDataChanged();
      AppLogger.i('Removed $removed favorites in batch', 'GalleryDS');
    }
    return removed;
  }

  Future<bool> toggleFavorite(int imageId) async {
    final isFavorite = await executeWrite(
      'toggleFavorite',
      (db) async {
        final exists = await db.rawQuery(
          'SELECT 1 FROM $_favoritesTable WHERE image_id = ?',
          [imageId],
        );

        final isCurrentlyFavorite = exists.isNotEmpty;

        if (isCurrentlyFavorite) {
          await db.delete(
            _favoritesTable,
            where: 'image_id = ?',
            whereArgs: [imageId],
          );
          _favoriteCache.remove(imageId);
          AppLogger.d('Removed favorite: $imageId', 'GalleryDS');
          return false;
        } else {
          await db.insert(_favoritesTable, {
            'image_id': imageId,
            'favorited_at': DateTime.now().millisecondsSinceEpoch,
          });
          _favoriteCache.add(imageId);
          AppLogger.d('Added favorite: $imageId', 'GalleryDS');
          return true;
        }
      },
      timeout: const Duration(seconds: 10),
      maxRetries: 3,
    );

    _markDataChanged();
    return isFavorite;
  }

  Future<bool> isFavorite(int imageId) async {
    if (_favoritesLoaded) {
      return _favoriteCache.contains(imageId);
    }

    return await execute(
      'isFavorite',
      (db) async {
        final result = await db.rawQuery(
          'SELECT 1 FROM $_favoritesTable WHERE image_id = ?',
          [imageId],
        );
        return result.isNotEmpty;
      },
      timeout: const Duration(seconds: 5),
      maxRetries: 2,
    );
  }

  Future<void> loadFavoritesCache() async {
    if (_favoritesLoaded) return;

    await execute(
      'loadFavoritesCache',
      (db) async {
        final results = await db.rawQuery(
          'SELECT image_id FROM $_favoritesTable',
        );

        _favoriteCache.clear();
        for (final row in results) {
          final id = (row['image_id'] as num?)?.toInt();
          if (id != null) {
            _favoriteCache.add(id);
          }
        }

        _favoritesLoaded = true;
        AppLogger.i(
          'Loaded ${_favoriteCache.length} favorites into cache',
          'GalleryDS',
        );
      },
      timeout: const Duration(seconds: 15),
      maxRetries: 2,
    );
  }

  Future<int> getFavoriteCount() async {
    return await execute(
      'getFavoriteCount',
      (db) async {
        final result = await db.rawQuery('''
          SELECT COUNT(*) as count FROM $_favoritesTable f
          INNER JOIN $_imagesTable i ON i.id = f.image_id
          WHERE i.is_deleted = 0
          ''');
        return (result.first['count'] as num?)?.toInt() ?? 0;
      },
      timeout: const Duration(seconds: 10),
      maxRetries: 3,
    );
  }

  /// 获取所有收藏图片的路径（轻量查询，仅拉取 file_path 列，用于侧栏计数等价过滤）
  Future<List<String>> getFavoriteFilePaths() async {
    return await execute(
      'getFavoriteFilePaths',
      (db) async {
        final results = await db.rawQuery('''
          SELECT i.file_path FROM $_favoritesTable f
          INNER JOIN $_imagesTable i ON i.id = f.image_id
          WHERE i.is_deleted = 0
        ''');
        return results
            .map((row) => row['file_path'] as String?)
            .whereType<String>()
            .toList(growable: false);
      },
      timeout: const Duration(seconds: 10),
      maxRetries: 3,
    );
  }

  Future<List<int>> getFavoriteImageIds() async {
    await loadFavoritesCache();
    return _favoriteCache.toList();
  }

  Future<Map<int, bool>> getFavoritesByImageIds(List<int> imageIds) async {
    if (imageIds.isEmpty) return {};

    try {
      final favoritesMap = <int, bool>{for (final id in imageIds) id: false};

      const batchSize = 900;
      final chunks = chunk(imageIds, batchSize);

      for (final chunk in chunks) {
        await execute(
          'getFavoritesByImageIds',
          (db) async {
            final placeholders = List.filled(chunk.length, '?').join(',');

            final result = await db.rawQuery('''
              SELECT image_id FROM $_favoritesTable
              WHERE image_id IN ($placeholders)
              ''', chunk);

            for (final row in result) {
              final id = (row['image_id'] as num?)?.toInt();
              if (id != null) {
                favoritesMap[id] = true;
              }
            }
          },
          timeout: const Duration(seconds: 30),
          maxRetries: 3,
        );
      }

      return favoritesMap;
    } catch (e, stack) {
      AppLogger.e(
        'Failed to get favorites by image IDs: ${imageIds.length} IDs',
        e,
        stack,
        'GalleryDS',
      );
      return {for (final id in imageIds) id: false};
    }
  }

  // ============================================================
  // FTS5 全文搜索
  // ============================================================

  List<String> _extractSearchTerms(String query) {
    return TagNormalizer.parseGalleryQuery(query);
  }

  String _escapeLikePattern(String input) {
    return input
        .replaceAll('\\', '\\\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }

  Future<List<int>> searchFullText(String query, {int limit = 100}) async {
    final searchTerms = _extractSearchTerms(query);
    if (searchTerms.isEmpty) return [];

    // 缓存键
    final cacheKey = _QueryCacheKey('searchFullText', {
      'query': searchTerms.join(','),
      'limit': limit,
    });

    // 检查缓存
    final cached = _queryCache.get(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return _trackQuery('searchFullText', () async {
      try {
        String escapeFts5(String input) => input.replaceAll('"', '""');

        final searchQuery = searchTerms
            .map((term) => '"${escapeFts5(term)}"')
            .join(' AND ');

        final results = await execute(
          'searchFullText',
          (db) async {
            final dbResults = await db.rawQuery(
              '''
                SELECT image_id FROM $_ftsIndexTable
                WHERE $_ftsIndexTable MATCH ?
                ORDER BY rank
                LIMIT ?
                ''',
              [searchQuery, limit],
            );

            return dbResults
                .map((row) => (row['image_id'] as num).toInt())
                .toList();
          },
          timeout: const Duration(seconds: 10),
          maxRetries: 3,
        );

        // 更新缓存
        _queryCache.put(cacheKey, results);

        return results;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to search full text: $query',
          e,
          stack,
          'GalleryDS',
        );
        return [];
      }
    }, details: 'query="$query"');
  }

  Future<List<int>> searchByFileName(String query, {int limit = 100}) async {
    final searchTerms = _extractSearchTerms(query);
    if (searchTerms.isEmpty) return [];

    final cacheKey = _QueryCacheKey('searchByFileName', {
      'query': searchTerms.join(','),
      'limit': limit,
    });

    final cached = _queryCache.get(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return _trackQuery('searchByFileName', () async {
      try {
        final likeArgs = <String>[];
        final likeConditions = searchTerms
            .map((term) {
              final variants = {term, term.replaceAll(' ', '_')};
              likeArgs.addAll(
                variants.map((v) => '%${_escapeLikePattern(v)}%'),
              );
              return '(${variants.map((_) => r"LOWER(file_name) LIKE ? ESCAPE '\'").join(' OR ')})';
            })
            .join(' AND ');

        final results = await execute(
          'searchByFileName',
          (db) async {
            final dbResults = await db.rawQuery(
              '''
                SELECT id FROM $_imagesTable
                WHERE is_deleted = 0 AND ($likeConditions)
                ORDER BY modified_at DESC
                LIMIT ?
                ''',
              [...likeArgs, limit],
            );

            return dbResults.map((row) => (row['id'] as num).toInt()).toList();
          },
          timeout: const Duration(seconds: 10),
          maxRetries: 3,
        );

        _queryCache.put(cacheKey, results);
        return results;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to search by file name: $query',
          e,
          stack,
          'GalleryDS',
        );
        return [];
      }
    }, details: 'query="$query"');
  }

  Future<List<int>> searchByMetadataText(
    String query, {
    int limit = 100,
  }) async {
    final searchTerms = _extractSearchTerms(query);
    if (searchTerms.isEmpty) return [];

    final cacheKey = _QueryCacheKey('searchByMetadataText', {
      'query': searchTerms.join(','),
      'limit': limit,
    });

    final cached = _queryCache.get(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return _trackQuery('searchByMetadataText', () async {
      try {
        // 可搜索列统一收敛到 positive_prompt_text：主/角色负面提示词
        // 不命中（见 _buildSearchablePromptText 口径），且单列 LIKE 比
        // 逐列 OR 少一次表达式求值。
        final termConditions = <String>[];
        final likeArgs = <String>[];

        for (final term in searchTerms) {
          final variants = {term, term.replaceAll(' ', '_')};
          termConditions.add(
            variants
                .map((variant) {
                  likeArgs.add('%${_escapeLikePattern(variant)}%');
                  return r"LOWER(m.positive_prompt_text) LIKE ? ESCAPE '\'";
                })
                .join(' OR '),
          );
        }

        final whereClause = termConditions
            .map((condition) => '($condition)')
            .join(' AND ');

        final results = await execute(
          'searchByMetadataText',
          (db) async {
            final dbResults = await db.rawQuery(
              '''
                SELECT m.image_id FROM $_metadataTable m
                INNER JOIN $_imagesTable i ON i.id = m.image_id
                WHERE i.is_deleted = 0 AND ($whereClause)
                ORDER BY i.modified_at DESC
                LIMIT ?
                ''',
              [...likeArgs, limit],
            );

            return dbResults
                .map((row) => (row['image_id'] as num).toInt())
                .toList();
          },
          timeout: const Duration(seconds: 10),
          maxRetries: 3,
        );

        _queryCache.put(cacheKey, results);
        return results;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to search by metadata text: $query',
          e,
          stack,
          'GalleryDS',
        );
        return [];
      }
    }, details: 'query="$query"');
  }

  // ============================================================
  // 标签操作
  // ============================================================

  Future<List<int>> _exactTagImageIds(
    DatabaseExecutor db,
    String tag,
    List<String>? candidatePaths,
  ) async {
    final tagRows = await db.query(_tagsTable, columns: ['name']);
    final matchingNames = tagRows
        .map((row) => row['name'] as String)
        .where((name) => TagNormalizer.normalizeGalleryQuery(name) == tag)
        .toList();
    final rows = await db.rawQuery(
      '''
      SELECT i.id, m.prompt, m.raw_json,
        i.id IN (SELECT it.image_id FROM $_imageTagsTable it
          JOIN $_tagsTable t ON t.id = it.tag_id
          WHERE t.name IN (SELECT value FROM json_each(?))) AS has_tag
      FROM $_imagesTable i
      LEFT JOIN $_metadataTable m ON m.image_id = i.id
      WHERE i.is_deleted = 0
      ${candidatePaths == null ? '' : 'AND i.file_path IN (SELECT value FROM json_each(?))'}
      AND (has_tag OR LOWER(REPLACE(m.positive_prompt_text, '_', ' ')) LIKE ? ESCAPE '\\')
    ''',
      [
        jsonEncode(matchingNames),
        if (candidatePaths != null) jsonEncode(candidatePaths),
        '%${_escapeLikePattern(tag)}%',
      ],
    );
    return rows
        .where((row) {
          if ((row['has_tag'] as num).toInt() != 0) {
            return true;
          }
          if (TagNormalizer.containsGalleryTag(
            row['prompt'] as String? ?? '',
            tag,
          )) {
            return true;
          }
          final raw = row['raw_json'] as String?;
          if (raw == null || !raw.contains('char_captions')) return false;
          final metadata = NovelAiParser().parse({'Comment': raw});
          return metadata?.characterPrompts.any(
                (p) => TagNormalizer.containsGalleryTag(p, tag),
              ) ??
              false;
        })
        .map((r) => (r['id'] as num).toInt())
        .toList();
  }

  /// Whole-tag identity for explicit selected tag chips.
  Future<List<int>> searchByExactTags(
    List<String> tags, {
    required List<String> candidatePaths,
  }) {
    return execute('searchByExactTags', (db) async {
      Set<int>? matches;
      for (final tag
          in tags
              .map(TagNormalizer.normalizeGalleryQuery)
              .where((t) => t.isNotEmpty)) {
        final ids = (await _exactTagImageIds(db, tag, candidatePaths)).toSet();
        matches = matches == null ? ids : matches.intersection(ids);
      }
      return matches?.toList() ?? <int>[];
    });
  }

  Future<void> addTag(int imageId, String tagName) async {
    if (tagName.trim().isEmpty) return;

    final normalizedTag = tagName.trim();
    final tagId = _generateTagId(normalizedTag);

    await executeWrite('addTag', (db) async {
      await db.transaction((txn) async {
        await txn.insert(_tagsTable, {
          'id': tagId,
          'name': normalizedTag,
          'usage_count': 0,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);

        await txn.insert(_imageTagsTable, {
          'image_id': imageId,
          'tag_id': tagId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);

        await txn.rawUpdate(
          '''
          UPDATE $_tagsTable
          SET usage_count = (
            SELECT COUNT(*) FROM $_imageTagsTable WHERE tag_id = ?
          )
          WHERE id = ?
          ''',
          [tagId, tagId],
        );
      });

      AppLogger.d('Added tag "$normalizedTag" to image $imageId', 'GalleryDS');
    });

    _markDataChanged();
  }

  Future<void> removeTag(int imageId, String tagName) async {
    if (tagName.trim().isEmpty) return;

    final normalizedTag = tagName.trim();
    final tagId = _generateTagId(normalizedTag);

    await executeWrite('removeTag', (db) async {
      await db.transaction((txn) async {
        await txn.delete(
          _imageTagsTable,
          where: 'image_id = ? AND tag_id = ?',
          whereArgs: [imageId, tagId],
        );

        await txn.rawUpdate(
          '''
          UPDATE $_tagsTable
          SET usage_count = (
            SELECT COUNT(*) FROM $_imageTagsTable WHERE tag_id = ?
          )
          WHERE id = ?
          ''',
          [tagId, tagId],
        );
      });

      AppLogger.d(
        'Removed tag "$normalizedTag" from image $imageId',
        'GalleryDS',
      );
    });

    _markDataChanged();
  }

  Future<List<String>> getImageTags(int imageId) async {
    return await execute('getImageTags', (db) async {
      final results = await db.rawQuery(
        '''
        SELECT t.name
        FROM $_tagsTable t
        INNER JOIN $_imageTagsTable it ON t.id = it.tag_id
        WHERE it.image_id = ?
        ORDER BY t.name ASC
        ''',
        [imageId],
      );

      return results.map<String>((row) => row['name'] as String).toList();
    });
  }

  Future<Map<int, List<String>>> getTagsByImageIds(List<int> imageIds) async {
    if (imageIds.isEmpty) return {};

    try {
      final tagsMap = <int, List<String>>{
        for (final id in imageIds) id: <String>[],
      };

      const batchSize = 900;
      final chunks = chunk(imageIds, batchSize);

      for (final chunk in chunks) {
        await execute(
          'getTagsByImageIds',
          (db) async {
            final placeholders = List.filled(chunk.length, '?').join(',');

            final results = await db.rawQuery('''
              SELECT it.image_id, t.name
              FROM $_tagsTable t
              INNER JOIN $_imageTagsTable it ON t.id = it.tag_id
              WHERE it.image_id IN ($placeholders)
              ORDER BY t.name ASC
              ''', chunk);

            for (final row in results) {
              final id = (row['image_id'] as num?)?.toInt();
              final tagName = row['name'] as String?;
              if (id != null && tagName != null) {
                tagsMap[id]!.add(tagName);
              }
            }
          },
          timeout: const Duration(seconds: 30),
          maxRetries: 3,
        );
      }

      return tagsMap;
    } catch (e, stack) {
      AppLogger.e(
        'Failed to get tags by image IDs: ${imageIds.length} IDs',
        e,
        stack,
        'GalleryDS',
      );
      return {for (final id in imageIds) id: <String>[]};
    }
  }

  Future<void> setImageTags(int imageId, List<String> tags) async {
    final normalizedTags = tags
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList();

    await executeWrite('setImageTags', (db) async {
      await db.transaction((txn) async {
        final currentTagsResult = await txn.rawQuery(
          '''
          SELECT t.id
          FROM $_tagsTable t
          INNER JOIN $_imageTagsTable it ON t.id = it.tag_id
          WHERE it.image_id = ?
          ''',
          [imageId],
        );
        final oldTagIds = currentTagsResult
            .map((row) => row['id'] as String)
            .toSet();

        await txn.delete(
          _imageTagsTable,
          where: 'image_id = ?',
          whereArgs: [imageId],
        );

        for (final tagName in normalizedTags) {
          final tagId = _generateTagId(tagName);

          await txn.insert(_tagsTable, {
            'id': tagId,
            'name': tagName,
            'usage_count': 0,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);

          await txn.insert(_imageTagsTable, {
            'image_id': imageId,
            'tag_id': tagId,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }

        final allTagIds = <String>{...oldTagIds};
        for (final tagName in normalizedTags) {
          allTagIds.add(_generateTagId(tagName));
        }

        for (final tagId in allTagIds) {
          await txn.rawUpdate(
            '''
            UPDATE $_tagsTable
            SET usage_count = (
              SELECT COUNT(*) FROM $_imageTagsTable WHERE tag_id = ?
            )
            WHERE id = ?
            ''',
            [tagId, tagId],
          );
        }
      });

      AppLogger.d(
        'Set ${normalizedTags.length} tags for image $imageId',
        'GalleryDS',
      );
    });

    _markDataChanged();
  }

  String _generateTagId(String tagName) {
    return tagName.toLowerCase().trim();
  }

  /// 批量导入标签索引条目（JSONL 索引导入专用，幂等可重导）
  ///
  /// 实现见 [gallery_data_source_import.dart] 的 [_importTagIndexEntries]。
  /// 返回 (新建数, 更新数)
  Future<(int, int)> importTagIndexEntries(
    List<TagIndexImportEntry> entries, {
    int batchSize = 500,
  }) {
    return _importTagIndexEntries(this, entries, batchSize: batchSize);
  }

  // ============================================================
  // 统计查询
  // ============================================================

  /// 按主键 id 分页读取扫描器预载所需的轻量签名行（无 ORDER BY 全表排序、无大对象构造）。
  ///
  /// 每次只跨 Isolate 搬运 [limit] 行，避免 5 万+ 图库在主线程一次性反序列化卡顿半秒以上。
  Future<
    List<
      ({
        int id,
        String filePath,
        int fileSize,
        int modifiedAtMs,
        MetadataStatus metadataStatus,
        DateTime? lastScannedAt,
      })
    >
  >
  getScanSignaturesPage({required int afterId, int limit = 5000}) async {
    return await execute(
      'getScanSignaturesPage',
      (db) async {
        final results = await db.rawQuery(
          '''
            SELECT id, file_path, file_size, modified_at, metadata_status,
              CASE WHEN metadata_status = ?
                AND file_name GLOB '[0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9]*.png'
                AND NOT EXISTS (
                  SELECT 1 FROM $_metadataTable m WHERE m.image_id = i.id
                ) THEN NULL ELSE last_scanned_at END AS last_scanned_at
            FROM $_imagesTable i
            WHERE is_deleted = 0 AND id > ?
            ORDER BY id ASC
            LIMIT ?
          ''',
          [MetadataStatus.none.index, afterId, limit],
        );

        final page =
            <
              ({
                int id,
                String filePath,
                int fileSize,
                int modifiedAtMs,
                MetadataStatus metadataStatus,
                DateTime? lastScannedAt,
              })
            >[];
        for (final row in results) {
          final id = (row['id'] as num?)?.toInt();
          final filePath = row['file_path'] as String?;
          if (id == null || filePath == null) continue;
          final statusIndex = (row['metadata_status'] as num?)?.toInt() ?? 2;
          final safeStatus =
              statusIndex >= 0 && statusIndex < MetadataStatus.values.length
              ? MetadataStatus.values[statusIndex]
              : MetadataStatus.none;
          final lastScannedMs = (row['last_scanned_at'] as num?)?.toInt();
          page.add((
            id: id,
            filePath: filePath,
            fileSize: (row['file_size'] as num?)?.toInt() ?? 0,
            modifiedAtMs: (row['modified_at'] as num?)?.toInt() ?? 0,
            metadataStatus: safeStatus,
            lastScannedAt: lastScannedMs != null
                ? DateTime.fromMillisecondsSinceEpoch(lastScannedMs)
                : null,
          ));
        }
        return page;
      },
      timeout: const Duration(seconds: 60),
      maxRetries: 3,
    );
  }

  Future<List<GalleryImageRecord>> getAllImages() async {
    return _trackQuery('getAllImages', () async {
      try {
        return await execute(
          'getAllImages',
          (db) async {
            // L8 性能优化：将全量 SELECT * 收窄为扫描器预载签名所需的核心字段
            // （id, file_path, file_size, modified_at, metadata_status, last_scanned_at, is_deleted），
            // 未选取的列（width/height/resolution/created_at 等）在 GalleryImageRecord.fromMap 中自动使用默认值填充。
            final results = await db.rawQuery(
              '''
                SELECT id, file_path, file_size, modified_at, metadata_status,
                  CASE WHEN metadata_status = ?
                    AND file_name GLOB '[0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9]*.png'
                    AND NOT EXISTS (
                      SELECT 1 FROM $_metadataTable m WHERE m.image_id = i.id
                    ) THEN NULL ELSE last_scanned_at END AS last_scanned_at,
                  is_deleted
                FROM $_imagesTable i
                WHERE is_deleted = 0
                ORDER BY modified_at DESC
                ''',
              [MetadataStatus.none.index],
            );

            return results
                .map((row) => GalleryImageRecord.fromMap(row))
                .toList();
          },
          timeout: const Duration(seconds: 60),
          maxRetries: 3,
        );
      } catch (e, stack) {
        AppLogger.e('Failed to get all images', e, stack, 'GalleryDS');
        return [];
      }
    });
  }

  Future<List<Map<String, dynamic>>> getModelDistribution() async {
    try {
      return await execute(
        'getModelDistribution',
        (db) async {
          final results = await db.rawQuery('''
            SELECT
              model,
              COUNT(*) as count
            FROM $_metadataTable
            WHERE model IS NOT NULL AND model != ''
            GROUP BY model
            ORDER BY count DESC
            ''');

          final total = results.fold<int>(
            0,
            (sum, row) => sum + (row['count'] as int),
          );

          return results.map((row) {
            final count = row['count'] as int;
            return {
              'model': row['model'] as String,
              'count': count,
              'percentage': total > 0 ? (count / total * 100) : 0.0,
            };
          }).toList();
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 3,
      );
    } catch (e, stack) {
      AppLogger.e('Failed to get model distribution', e, stack, 'GalleryDS');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> getSamplerDistribution() async {
    try {
      return await execute(
        'getSamplerDistribution',
        (db) async {
          final results = await db.rawQuery('''
            SELECT
              sampler,
              COUNT(*) as count
            FROM $_metadataTable
            WHERE sampler IS NOT NULL AND sampler != ''
            GROUP BY sampler
            ORDER BY count DESC
            ''');

          final total = results.fold<int>(
            0,
            (sum, row) => sum + (row['count'] as int),
          );

          return results.map((row) {
            final count = row['count'] as int;
            return {
              'sampler': row['sampler'] as String,
              'count': count,
              'percentage': total > 0 ? (count / total * 100) : 0.0,
            };
          }).toList();
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 3,
      );
    } catch (e, stack) {
      AppLogger.e('Failed to get sampler distribution', e, stack, 'GalleryDS');
      return [];
    }
  }

  /// 删除所有图片记录（保留文件）
  ///
  /// 用于深度清除画廊数据，强制下次重新扫描
  Future<void> deleteAllImages() async {
    try {
      await executeWrite(
        'deleteAllImages',
        (db) async {
          // 先删除关联的元数据（外键约束）
          await db.delete(_metadataTable);
          // 删除收藏记录
          await db.delete(_favoritesTable);
          // 删除图片标签关联
          await db.delete(_imageTagsTable);
          // 最后删除图片记录
          final count = await db.delete(_imagesTable);
          AppLogger.i('Deleted $count image records', 'GalleryDS');
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 2,
      );

      // 清除内存缓存
      clearCache();
    } catch (e, stack) {
      AppLogger.e('Failed to delete all images', e, stack, 'GalleryDS');
      rethrow;
    }
  }

  /// 删除所有元数据记录
  Future<void> deleteAllMetadata() async {
    try {
      await executeWrite(
        'deleteAllMetadata',
        (db) async {
          final count = await db.delete(_metadataTable);
          AppLogger.i('Deleted $count metadata records', 'GalleryDS');
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 2,
      );
    } catch (e, stack) {
      AppLogger.e('Failed to delete all metadata', e, stack, 'GalleryDS');
      rethrow;
    }
  }
}
