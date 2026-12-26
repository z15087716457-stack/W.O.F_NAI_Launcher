import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';

import '../../../core/database/datasources/gallery_data_source.dart';
import '../../../core/database/database.dart';
import '../../../core/cache/thumbnail_cache_service.dart';
import '../../../core/exceptions/gallery_exceptions.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/gallery_path_utils.dart';
import '../../models/gallery/local_image_record.dart';
import '../../models/gallery/nai_image_metadata.dart';
import '../../repositories/gallery_folder_repository.dart';
import '../image_metadata_service.dart';
import 'gallery_filter_service.dart';
import 'gallery_delete_pool_store.dart';
import 'gallery_file_changes.dart';
import 'gallery_sort.dart';
import 'gallery_stream_scanner.dart';
import 'scan_state_manager.dart';
import 'scan_config.dart' show ScanConfig;
import '../../../core/utils/localization_extension.dart';

part 'unified_gallery_service.g.dart';

/// 连续画廊的轻量条目（[LocalGalleryService.getTimelineEntries]）。
///
/// 只带路径、排序 stat 缓存里的修改时间与 gallery_images 的宽高，
/// 不做收藏 / 标签 / 元数据构建；整库排版与日期分组只依赖这些字段。
class GalleryTimelineEntry {
  final String path;
  final DateTime modifiedAt;
  final int? width;
  final int? height;
  final int? size;

  const GalleryTimelineEntry({
    required this.path,
    required this.modifiedAt,
    this.width,
    this.height,
    this.size,
  });

  bool get hasDimensions =>
      width != null && height != null && width! > 0 && height! > 0;

  /// 宽高比（宽/高）；无尺寸或非法时为 null（排版按 1.0 处理）
  double? get aspectRatio {
    if (!hasDimensions) return null;
    final ratio = width! / height!;
    return ratio.isFinite ? ratio : null;
  }
}

enum GalleryStartupIndexAction { none, fullScan }

GalleryStartupIndexAction chooseStartupIndexAction({
  required int databaseImageCount,
  required int fileSystemImageCount,
}) {
  if (databaseImageCount > 0 && databaseImageCount == fileSystemImageCount) {
    return GalleryStartupIndexAction.none;
  }
  return GalleryStartupIndexAction.fullScan;
}

bool shouldRunRefreshIndexScan({
  required bool scanRequested,
  required bool isBackgroundScanning,
}) {
  return scanRequested && !isBackgroundScanning;
}

bool isFavoriteOnlyFastFilter(FilterCriteria criteria) {
  return criteria.showFavoritesOnly &&
      criteria.searchQuery.trim().isEmpty &&
      criteria.dateStart == null &&
      criteria.dateEnd == null &&
      criteria.selectedTags.isEmpty &&
      criteria.filterModels.isEmpty &&
      criteria.filterSamplers.isEmpty &&
      criteria.filterMinSteps == null &&
      criteria.filterMaxSteps == null &&
      criteria.filterMinCfg == null &&
      criteria.filterMaxCfg == null &&
      criteria.filterResolutions.isEmpty &&
      criteria.filterOrientation == null &&
      criteria.nsfwMode == null &&
      criteria.minWidth == null &&
      criteria.minHeight == null &&
      criteria.maxWidth == null &&
      criteria.maxHeight == null &&
      criteria.minFileSize == null &&
      criteria.maxFileSize == null &&
      criteria.metadataStatuses.isEmpty &&
      criteria.categoryId == null &&
      criteria.categoryFolderPath == null &&
      criteria.collectionId == null &&
      !criteria.naiOnly;
}

/// 画廊服务接口
///
/// 定义了本地画廊模块的核心操作，包括：
/// - 初始化和索引管理
/// - 分页数据获取
/// - 过滤和搜索
/// - 收藏管理
/// - 元数据操作
/// A read-only library query, independent of the visible gallery's filters.
class GalleryQueryPage {
  const GalleryQueryPage({
    required this.records,
    required this.totalCount,
    this.nextOffset,
  });
  final List<LocalImageRecord> records;
  final int totalCount;
  final int? nextOffset;
}

abstract class LocalGalleryService {
  /// 服务是否已初始化
  bool get isInitialized;

  /// 初始化画廊服务
  ///
  /// 执行以下操作：
  /// 1. 扫描图片文件夹获取文件列表
  /// 2. 建立数据库索引
  /// 3. 加载首页数据
  ///
  /// 返回初始化后的文件列表
  ///
  /// 可能抛出：
  /// - [GalleryPermissionDeniedException] 权限不足
  /// - [GalleryScanException] 扫描失败
  Future<List<File>> initialize();

  /// 获取指定页面的图片记录
  ///
  /// [page] 页码（从0开始）
  /// [pageSize] 每页大小
  ///
  /// 返回该页面的图片记录列表
  ///
  /// 可能抛出：
  /// - [GalleryNotInitializedException] 服务未初始化
  /// - [GalleryDatabaseException] 数据库错误
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize});

  Future<GalleryQueryPage> queryRecords(
    FilterCriteria criteria, {
    int offset = 0,
    int limit = 50,
    GallerySort sort = const GallerySort.modifiedAtDesc(),
  });

  /// Resolve only tracked library files, without changing the visible dataset.
  Future<List<LocalImageRecord>> getLibraryRecordsForPaths(List<String> paths);

  /// 当前过滤与排序下的全部条目（路径、修改时间、宽高），供连续画廊排版。
  ///
  /// 宽高来自 gallery_images 并在服务内缓存；未入库或无尺寸的条目宽高为
  /// null。DB 失败时退化为无尺寸条目，不抛异常。
  Future<List<GalleryTimelineEntry>> getTimelineEntries();

  /// Read-only scope query; does not change visible filters or sort state.
  Future<List<GalleryTimelineEntry>> getTimelineForFilter(
    FilterCriteria criteria, {
    GallerySort? sort,
  });

  /// 按路径批量加载完整记录（复用排序 stat 缓存，按传入顺序返回；
  /// 已不存在的文件跳过）。
  Future<List<LocalImageRecord>> getRecordsForPaths(List<String> paths);

  /// 应用过滤条件
  ///
  /// [criteria] 过滤条件
  ///
  /// 可能抛出：
  /// - [GalleryFilterException] 过滤失败
  Future<void> applyFilter(FilterCriteria criteria);

  /// 切换图片收藏状态
  ///
  /// [filePath] 图片文件路径
  ///
  /// 返回切换后的收藏状态
  ///
  /// 可能抛出：
  /// - [GalleryNotInitializedException] 服务未初始化
  /// - [GalleryDatabaseException] 数据库错误
  Future<bool> toggleFavorite(String filePath);

  /// 检查图片是否已收藏
  ///
  /// [filePath] 图片文件路径
  Future<bool> isFavorite(String filePath);

  /// 获取当前画廊文件中的收藏图片数量
  Future<int> getFavoriteCount();

  /// 批量取消收藏（同时移出所有收藏集）——「从收藏根移除」语义
  ///
  /// [filePaths] 图片文件路径列表
  ///
  /// 返回实际取消收藏的图片数量
  ///
  /// 可能抛出：
  /// - [GalleryNotInitializedException] 服务未初始化
  /// - [GalleryDatabaseException] 数据库错误
  Future<int> unfavoriteImages(List<String> filePaths);

  /// 获取图片元数据
  ///
  /// [filePath] 图片文件路径
  ///
  /// 返回图片的 NAI 元数据，如果没有则返回 null
  ///
  /// 可能抛出：
  /// - [GalleryMetadataException] 元数据解析失败
  Future<NaiImageMetadata?> getMetadata(String filePath);

  /// 刷新画廊数据
  ///
  /// 扫描前可通过 [onFilesRefreshed] 发布磁盘上的文件列表。
  /// 提供该回调的手动刷新会等待现有扫描结束，再同步本次索引。
  ///
  /// 可能抛出：
  /// - [GalleryScanException] 扫描失败
  Future<void> refresh({
    bool scan = true,
    Future<void> Function()? onFilesRefreshed,
  });

  /// Reconcile native filesystem events without enumerating other directories.
  Future<Set<String>> applyFileChanges(GalleryFileChanges changes);

  /// 立即添加新图像到画廊（不触发全量扫描）
  ///
  /// 用于图像生成后即时显示新保存的图像，避免等待全量扫描
  ///
  /// [filePath] 新图像的文件路径
  /// [metadata] 可选的图像元数据
  ///
  /// 返回是否成功添加
  Future<bool> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  });

  /// 获取当前过滤后的文件总数
  int get filteredCount;

  /// 获取所有文件总数
  int get totalCount;

  /// 获取当前过滤条件
  FilterCriteria get currentFilter;

  /// 设置搜索关键词
  Future<void> setSearchQuery(String query);

  /// 设置日期范围过滤
  Future<void> setDateRange(DateTime? start, DateTime? end);

  /// 设置仅显示收藏
  Future<void> setShowFavoritesOnly(bool value);

  /// 设置排序（字段 + 方向）
  Future<void> setSort(GallerySort sort);

  /// 清除所有过滤条件
  Future<void> clearFilters();

  /// 关闭服务并释放资源
  Future<void> dispose();

  /// 根据路径列表获取图片记录
  ///
  /// [paths] 图片文件路径列表
  ///
  /// 返回对应的图片记录列表，如果某些路径不存在则跳过
  Future<List<LocalImageRecord>> getRecordsByPaths(List<String> paths);

  /// 从内存文件列表移除指定路径（删除池软删后调用，不触发重扫）。
  ///
  /// 删除池的文件仍在盘上：软删后必须同时从内存列表摘除，否则下一次
  /// 分页查询会再次看到它。DB 侧的 is_deleted 标记保证扫描/搜索链路
  /// 不会再把它带回来。
  void removeImagesFromMemory(List<String> paths);

  /// 获取当前过滤结果中的所有图片路径。
  ///
  /// 未应用过滤时返回全部图片；应用搜索/筛选后返回筛选结果。
  Future<List<String>> getFilteredImagePaths();
}

/// 画廊服务实现
class LocalGalleryServiceImpl implements LocalGalleryService {
  // 依赖服务
  final GalleryDataSource _dataSource;
  final GalleryFilterService _filterService;

  // 状态
  bool _isInitialized = false;
  final Lock _fileListLock = Lock();
  List<File> _allFiles = [];
  List<File> _filteredFiles = [];
  FilterCriteria _currentFilter = const FilterCriteria();
  int _filterGeneration = 0;
  String? _activeFilterOperationId;

  /// 图像宽高缓存（连续画廊排版用）；[_dimensionsChecked] 记录已查过 DB
  /// 的路径（含无尺寸条目），避免反复补查。refresh 时整体失效。
  final Map<String, (int, int)> _dimensions = {};
  final Set<String> _dimensionsChecked = {};

  /// 当前排序（默认修改时间 新→旧，与历史行为一致）
  GallerySort _sort = const GallerySort.modifiedAtDesc();

  /// 文件 stat 缓存（排序用；initialize 时填充，之后增量补齐）
  /// created=文件创建时间（内存路径的「创建时间」口径），area=图像面积 w×h（DB 补齐）
  final Map<String, ({DateTime modified, DateTime created, int size, int area})>
  _fileStats = {};

  /// 排序用小写文件名键缓存（path → 小写 basename）。
  ///
  /// 文件名既是「按文件名排序」的主键，也是其他排序键并列时的兜底键；
  /// 原先在比较器里 `p.basename(...).toLowerCase()` 每次比较都分配字符串
  /// （4.9 万张图全量排序约 80 万次比较）。这里在排序前一次性预处理
  /// （每个路径只算一次），比较器只读缓存。
  final Map<String, String> _lowerBaseNames = {};

  /// 缺省排序键（stat 缓存缺失时按最小键处理，与历史行为一致）
  static final ({DateTime modified, DateTime created, int size, int area})
  _missingSortStats = (
    modified: DateTime(0),
    created: DateTime(0),
    size: 0,
    area: 0,
  );

  /// `_allFiles` 是否需要在下次收藏变更时全量重排。
  ///
  /// [refresh] 重建的文件列表只按「修改时间/大小/文件名」有序；排序字段是
  /// 创建时间/图像尺寸时与当前排序不一致。历史上这种不一致由「收藏变更触发
  /// 全量重排」顺带修正，这里保留同样的可观察序列——只把常规收藏变更
  /// （列表本就有序）降为单点归位。
  bool _allFilesNeedsResort = false;

  /// `queryRecords` 分页排序缓存：同一筛选、排序、数据版本与候选集下复用已排序列表，
  /// 避免翻页时重复全量过滤和排序；发现磁盘文件缺失时就地移除以收敛总数。
  final LinkedHashMap<String, ({int dataRevision, List<File> sortedFiles})>
  _queryPageCache = LinkedHashMap();
  static const int _maxQueryPageCacheEntries = 8;

  void _invalidateQueryPageCache() => _queryPageCache.clear();

  /// 排序比较次数累计（仅测试断言「收藏变更不再触发全量重排」用）
  @visibleForTesting
  int sortComparisonsForTesting = 0;

  LocalGalleryServiceImpl({
    required GalleryDataSource dataSource,
    required GalleryFilterService filterService,
  }) : _dataSource = dataSource,
       _filterService = filterService;

  @override
  bool get isInitialized => _isInitialized;

  List<File> get _effectiveFiles =>
      _currentFilter.hasFilters ? _filteredFiles : _allFiles;

  @override
  int get filteredCount =>
      _currentFilter.hasFilters ? _filteredFiles.length : totalCount;

  @override
  int get totalCount => _allFiles.length;

  /// Unfiltered active sources. The database also retains detached folders.
  Iterable<String> get trackedImagePaths => _allFiles.map((file) => file.path);

  @visibleForTesting
  List<File> get allFilesForTesting => List.unmodifiable(_allFiles);

  @override
  FilterCriteria get currentFilter => _currentFilter;

  String _resolveTrackedFilePath(String filePath) {
    final normalizedPath = normalizeGalleryFilePath(filePath);
    final targetKey = galleryFilePathKey(normalizedPath);
    for (final file in _allFiles) {
      if (galleryFilePathKey(file.path) == targetKey) {
        return file.path;
      }
    }
    return normalizedPath;
  }

  bool _isTrackedFilePath(String filePath) {
    final targetKey = galleryFilePathKey(filePath);
    return _allFiles.any((file) => galleryFilePathKey(file.path) == targetKey);
  }

  /// 文件尚未跟踪时插入列表头部（未按排序归位，由调用方决定如何安放）。
  ///
  /// 返回是否发生了插入。
  bool _trackFileIfMissing(File file) {
    if (_isTrackedFilePath(file.path)) return false;
    _allFiles.insert(0, file);
    return true;
  }

  /// 按归一化路径键原地去重（保留首次出现的顺序），避免并发刷新/增量变更引入重复路径。
  void _dedupeFileListInPlace(List<File> files) {
    final seenKeys = <String>{};
    files.retainWhere((file) => seenKeys.add(galleryFilePathKey(file.path)));
  }

  /// 补齐缺失的 stat 缓存（排序需要）；面积需要 DB 尺寸，一并补上。
  ///
  /// 初始化（[_getAllImageFiles]）时所有条目都以 area: 0 入缓存，
  /// 因此这里对「无条目」和「有条目但 area==0」都要走 DB 补齐，
  /// 否则按图像尺寸排序永远拿到 0 面积而退化成文件名序。
  /// 面积缺失或无尺寸的哨兵标记（避免重复向 DB 发起无意义的尺寸查询）
  static const int _sentinelArea = -1;

  /// 补齐缺失的 stat 缓存（排序需要）；面积需要 DB 尺寸，仅在尺寸排序时补齐。
  ///
  /// 初始化（[_getAllImageFiles]）时所有条目都以 area: 0 入缓存。
  /// 仅当当前排序字段为 [GallerySortField.imageDimensions] 时才发起 DB 尺寸补齐；
  /// 查过 DB 但无尺寸（宽/高为空或 0）的文件标记为 [_sentinelArea] 哨兵，避免死循环补查。
  Future<void> _ensureFileStats(
    List<File> files, {
    GallerySort? querySort,
  }) async {
    // 1. stat 只补完全缺失的条目（所有排序都依赖 modified/size 等基础属性）
    final missingStatFiles = files
        .where((file) => !_fileStats.containsKey(file.path))
        .toList();
    if (missingStatFiles.isNotEmpty) {
      await Future.wait(
        missingStatFiles.map((file) async {
          try {
            final stat = await file.stat();
            // created 与 DB created_at 口径一致：扫描路径写入的就是文件 mtime
            _fileStats[file.path] = (
              modified: stat.modified,
              created: stat.modified,
              size: stat.size,
              area: 0,
            );
          } catch (_) {
            // stat 失败的文件保留缺省值，排序时按最小键处理
          }
        }),
      );
    }

    // 2. 仅当按尺寸排序时才执行 DB 面积补齐；其他排序直接跳过
    if ((querySort ?? _sort).field != GallerySortField.imageDimensions) return;

    // 3. 面积过滤：仅查未补齐过的条目（entry.area == 0 表示尚未查过；_sentinelArea 表示已查过确认无尺寸）
    final needArea = files.where((file) {
      final entry = _fileStats[file.path];
      return entry == null || entry.area == 0;
    }).toList();
    if (needArea.isEmpty) return;

    // 面积：从 gallery_images 的 width×height 补齐（无尺寸文件置为哨兵）
    final paths = needArea.map((file) => file.path).toList();
    try {
      final pathToIdMap = await _dataSource.getImageIdsByPaths(paths);
      final imageIds = pathToIdMap.values.whereType<int>().toList();
      final records = imageIds.isNotEmpty
          ? await _dataSource.getImagesByIds(imageIds)
          : <GalleryImageRecord>[];
      final recordByPath = {for (final r in records) r.filePath: r};

      for (final file in needArea) {
        final entry = _fileStats[file.path];
        if (entry == null) continue;
        final record = recordByPath[file.path];
        final width = record?.width;
        final height = record?.height;
        final hasDimensions =
            width != null && height != null && width > 0 && height > 0;

        _fileStats[file.path] = (
          modified: entry.modified,
          created: entry.created,
          size: entry.size,
          area: hasDimensions ? width * height : _sentinelArea,
        );
      }
    } catch (e) {
      AppLogger.w(
        'Failed to resolve image dimensions for sort: $e',
        'LocalGalleryService',
      );
    }
  }

  /// 预计算排序用的小写文件名键（每个路径只算一次；比较器只读缓存）
  void _precomputeLowerBaseNames(Iterable<File> files) {
    for (final file in files) {
      final path = file.path;
      if (!_lowerBaseNames.containsKey(path)) {
        _lowerBaseNames[path] = p.basename(path).toLowerCase();
      }
    }
  }

  /// 小写文件名键：优先读预处理缓存，缓存缺失时现算并回填（与旧比较器同口径）
  String _lowerBaseNameOf(String path) =>
      _lowerBaseNames[path] ??= p.basename(path).toLowerCase();

  /// 当前排序下的比较（与旧 [_sortFileListByCache] 内联比较器逐项同义）
  int _compareBySortKey(File a, File b, {GallerySort? sort}) {
    sortComparisonsForTesting++;
    final keyA = _fileStats[a.path] ?? _missingSortStats;
    final keyB = _fileStats[b.path] ?? _missingSortStats;
    return (sort ?? _sort).compareFiles(
      modifiedAtA: keyA.modified,
      modifiedAtB: keyB.modified,
      fileSizeA: keyA.size,
      fileSizeB: keyB.size,
      fileNameKeyA: _lowerBaseNameOf(a.path),
      fileNameKeyB: _lowerBaseNameOf(b.path),
      createdAtA: keyA.created,
      createdAtB: keyB.created,
      imageAreaA: keyA.area > 0 ? keyA.area : 0,
      imageAreaB: keyB.area > 0 ? keyB.area : 0,
    );
  }

  void _sortFileListByCache(List<File> files, {GallerySort? sort}) {
    _precomputeLowerBaseNames(files);
    files.sort((a, b) => _compareBySortKey(a, b, sort: sort));
  }

  /// 把 [file] 移到当前排序下的正确位置（二分查找插入点 + O(N) 位移）。
  ///
  /// 前置：列表中其余元素已按当前排序有序。排序字段不含收藏维度，收藏变更
  /// 不改变其他文件的排序键，因此无需全量重排。List.sort 不稳定，键完全
  /// 相同的并列元素与全量重排可能出现次序差异；键互异时结果一致。
  void _moveFileToSortedPosition(File file) {
    final currentIndex = _allFiles.indexOf(file);
    if (currentIndex < 0) return;
    _allFiles.removeAt(currentIndex);

    var low = 0;
    var high = _allFiles.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_compareBySortKey(_allFiles[mid], file) <= 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    _allFiles.insert(low, file);
  }

  /// 按当前排序重排文件列表（先补 stat 缓存再排序）
  Future<void> _sortFileList(List<File> files) async {
    await _ensureFileStats(files);
    _sortFileListByCache(files);
  }

  Future<void> _syncTrackedFile(File file) =>
      _fileListLock.synchronized(() async {
        if (!_isInitialized) return;
        final inserted = _trackFileIfMissing(file);
        // 与旧路径同口径补齐排序键（stat；尺寸排序时含 DB 面积补齐）
        await _ensureFileStats(_allFiles);
        if (_allFilesNeedsResort) {
          _allFilesNeedsResort = false;
          _sortFileListByCache(_allFiles);
        } else if (inserted) {
          _moveFileToSortedPosition(file);
        }
        _dedupeFileListInPlace(_allFiles);
        if (_currentFilter.hasFilters) {
          await applyFilter(_currentFilter);
        } else {
          _filteredFiles = _allFiles;
        }
      });

  // ============================================================
  // 初始化
  // ============================================================

  bool _isInitializing = false;
  bool _isBackgroundScanning = false;

  @override
  Future<List<File>> initialize() async {
    // ✅ 防止并发初始化
    if (_isInitializing) {
      AppLogger.d(
        'Gallery initialization already in progress, waiting...',
        'LocalGalleryService',
      );
      // 等待初始化完成
      while (_isInitializing) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
      return _allFiles;
    }

    if (_isInitialized && _allFiles.isNotEmpty) {
      return _allFiles;
    }

    _isInitializing = true;

    try {
      // 1. 从文件系统获取所有图片
      final files = await _getAllImageFiles();
      _allFiles = files;

      _filteredFiles = files;

      AppLogger.i(
        'Found ${files.length} image files in file system',
        'LocalGalleryService',
      );

      _isInitialized = true;

      // 2. 后台执行索引初始化（不阻塞）
      _initializeIndexInBackground();

      return files;
    } on GalleryException {
      rethrow;
    } catch (e) {
      throw GalleryScanException(
        message: 'Failed to initialize gallery',
        cause: e,
      );
    } finally {
      _isInitializing = false;
    }
  }

  /// 从已收录的图库来源获取所有图片文件
  ///
  /// 整个目录遍历（剪枝跳过缩略图目录）、批量 stat、软删过滤与初始排序全部在
  /// 后台 Isolate 内完成，避免主 UI 线程被数万次文件流事件与 O(N log N) 排序阻塞。
  Future<List<File>> _getAllImageFiles() async {
    final rootDirs = await GalleryFolderRepository.instance.getAllRootDirs();
    if (rootDirs.isEmpty) return <File>[];

    // 软删排除（以 DB is_deleted 为准）：删除池的文件仍在盘上，
    // 不排除的话 refresh 后「已删」图会复活。
    var deletedPaths = const <String>{};
    try {
      deletedPaths = await _dataSource.getDeletedImagePaths();
    } catch (e) {
      AppLogger.w(
        'Failed to load deleted paths for file list: $e',
        'LocalGalleryService',
      );
    }

    final rootPaths = rootDirs.map((dir) => dir.path).toList(growable: false);
    final sortField = _sort.field;
    final sortDirection = _sort.direction;

    try {
      final enumerated = await _runEnumerateAndSortGalleryFilesInIsolate(
        rootPaths: rootPaths,
        deletedPaths: deletedPaths,
        sortField: sortField,
        sortDirection: sortDirection,
      );

      final files = <File>[];
      const hydrateChunkSize = 5000;
      for (var i = 0; i < enumerated.length; i++) {
        final entry = enumerated[i];
        final modified = DateTime.fromMicrosecondsSinceEpoch(entry.modifiedUs);
        _fileStats[entry.path] = (
          modified: modified,
          created: modified,
          size: entry.size,
          area: 0,
        );
        _lowerBaseNames[entry.path] = entry.lowerBaseName;
        files.add(File(entry.path));

        if ((i + 1) % hydrateChunkSize == 0 && i + 1 < enumerated.length) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      }

      return files;
    } catch (e) {
      AppLogger.e('Failed to get image files', e, null, 'LocalGalleryService');
      throw GalleryFileSystemException(
        path: e is FileSystemException ? e.path : null,
        operation: FileSystemOperation.list,
        message: 'Failed to list image files',
        cause: e,
      );
    }
  }

  /// 后台索引初始化
  Future<void> _initializeIndexInBackground() async {
    // ✅ 防止并发后台扫描
    if (_isBackgroundScanning) {
      AppLogger.d(
        'Background scan already in progress, skipping',
        'LocalGalleryService',
      );
      return;
    }

    _isBackgroundScanning = true;
    AppLogger.i(
      'Starting background index initialization',
      'LocalGalleryService',
    );

    try {
      // 按当前已配置图库源统计 DB 记录数，避免已移除源的历史保留记录
      // 导致数量永不相等、每次启动都误触发全量扫描。
      final rootDirs = await GalleryFolderRepository.instance.getAllRootDirs();
      final rootPaths = rootDirs.map((dir) => dir.path).toList(growable: false);
      final existingCount = rootPaths.isEmpty
          ? 0
          : await _dataSource.countImagesInRoots(rootPaths);
      AppLogger.i(
        'Database has $existingCount images in configured roots, file system has ${_allFiles.length} images',
        'LocalGalleryService',
      );

      switch (chooseStartupIndexAction(
        databaseImageCount: existingCount,
        fileSystemImageCount: _allFiles.length,
      )) {
        case GalleryStartupIndexAction.none:
          final mismatch = await _hasOfflineIndexMismatch(rootPaths);
          if (mismatch) {
            AppLogger.i(
              'Startup index mismatch detected with equal file count (${_allFiles.length}); scanning changes',
              'LocalGalleryService',
            );
            await _scanIndex();
          } else {
            AppLogger.i(
              'Skipping startup metadata scan: database and file system signatures match',
              'LocalGalleryService',
            );
          }
        case GalleryStartupIndexAction.fullScan:
          AppLogger.i(
            'Performing startup file index scan (${_allFiles.length} files)',
            'LocalGalleryService',
          );
          await _scanIndex();
      }

      AppLogger.i(
        'Background index initialization completed',
        'LocalGalleryService',
      );
    } catch (e, stack) {
      AppLogger.e(
        'Background index initialization failed',
        e,
        stack,
        'LocalGalleryService',
      );
      // 打印更详细的错误信息
      AppLogger.e(
        'Error details: ${e.toString()}',
        null,
        null,
        'LocalGalleryService',
      );
      AppLogger.e(
        'Stack trace: ${stack.toString()}',
        null,
        null,
        'LocalGalleryService',
      );
      // 后台错误不影响主流程
    } finally {
      _isBackgroundScanning = false;
    }
  }

  /// 轻量核对内存中的磁盘文件快照（规范路径、大小、修改时间）与数据库活跃记录。
  ///
  /// 无额外磁盘 I/O：复用 `_getAllImageFiles()` 已读取的 `_fileStats`。
  /// 仅当数量相等时调用，用来识别离线改名、同名替换和等量增删。
  Future<bool> _hasOfflineIndexMismatch(List<String> rootPaths) async {
    final distinctRoots = galleryDistinctRoots(rootPaths);
    if (distinctRoots.isEmpty) return false;
    final diskVersions = <String, (int, int)>{};
    for (final file in List<File>.of(_allFiles)) {
      final stat = _fileStats[file.path];
      if (stat == null) return true;
      diskVersions[galleryFilePathKey(file.path)] = (
        stat.size,
        stat.modified.millisecondsSinceEpoch,
      );
    }

    var afterId = 0;
    const pageSize = 5000;
    var matchedInRoots = 0;
    while (true) {
      final page = await _dataSource.getActiveFileVersionPage(
        afterId: afterId,
        limit: pageSize,
      );
      if (page.isEmpty) break;
      for (final row in page) {
        afterId = row.id;
        if (!distinctRoots.any(
          (root) => galleryPathIsWithin(root, row.filePath),
        )) {
          continue;
        }
        final disk = diskVersions[galleryFilePathKey(row.filePath)];
        if (disk == null ||
            disk.$1 != row.fileSize ||
            disk.$2 != row.modifiedAtMs) {
          return true;
        }
        matchedInRoots++;
      }
      if (page.length < pageSize) break;
    }
    return matchedInRoots != diskVersions.length;
  }

  Future<bool> _scanIndex({bool waitForTurn = false}) async {
    final rootDirs = await GalleryFolderRepository.instance.getAllRootDirs();
    if (rootDirs.isEmpty) return false;

    if (!waitForTurn && ScanStateManager.instance.isScanning) {
      AppLogger.w('[UGS] 已有扫描在进行中，跳过后台索引请求', 'LocalGalleryService');
      return false;
    }

    final scanner = GalleryStreamScanner(dataSource: _dataSource);
    return scanner.startScanning(rootDirs);
  }

  // ============================================================
  // 分页获取
  // ============================================================

  @override
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize}) async {
    _ensureInitialized();

    final effectivePageSize = pageSize ?? 50;
    final totalPages = (_effectiveFiles.length / effectivePageSize).ceil();

    if (page < 0 || (totalPages > 0 && page >= totalPages)) {
      return [];
    }

    final start = page * effectivePageSize;
    final end = min(start + effectivePageSize, _effectiveFiles.length);
    final batch = _effectiveFiles.sublist(start, end);

    return _loadRecords(batch);
  }

  @override
  Future<List<GalleryTimelineEntry>> getTimelineEntries() async {
    _ensureInitialized();

    final files = List<File>.of(_effectiveFiles);
    if (files.isEmpty) return const [];
    _dedupeFileListInPlace(files);
    await _ensureFileStats(files);
    await _ensureDimensions(files);
    return [
      for (final file in files)
        GalleryTimelineEntry(
          path: file.path,
          modifiedAt: (_fileStats[file.path] ?? _missingSortStats).modified,
          width: _dimensions[file.path]?.$1,
          height: _dimensions[file.path]?.$2,
          size: (_fileStats[file.path] ?? _missingSortStats).size,
        ),
    ];
  }

  @override
  Future<List<GalleryTimelineEntry>> getTimelineForFilter(
    FilterCriteria criteria, {
    GallerySort? sort,
  }) async {
    _ensureInitialized();
    final deletedKeys = (await _dataSource.getDeletedImagePaths())
        .map(galleryFilePathKey)
        .toSet();
    final roots = await GalleryFolderRepository.instance.getAllRootDirs();
    final tracked = [
      for (final file in List<File>.of(_allFiles))
        if (!deletedKeys.contains(galleryFilePathKey(file.path)) &&
            roots.any((root) => galleryPathIsWithin(root.path, file.path)))
          file,
    ];
    final filter = GalleryFilterService(_dataSource);
    final order = sort ?? _filterService.sort;
    filter.setSort(order);
    final result = await filter.applyFilters(tracked, criteria);
    await _ensureFileStats(result.files, querySort: order);
    _sortFileListByCache(result.files, sort: order);
    await _ensureDimensions(result.files);
    return [
      for (final file in result.files)
        GalleryTimelineEntry(
          path: file.path,
          modifiedAt: (_fileStats[file.path] ?? _missingSortStats).modified,
          width: _dimensions[file.path]?.$1,
          height: _dimensions[file.path]?.$2,
          size: (_fileStats[file.path] ?? _missingSortStats).size,
        ),
    ];
  }

  @override
  Future<GalleryQueryPage> queryRecords(
    FilterCriteria criteria, {
    int offset = 0,
    int limit = 50,
    GallerySort sort = const GallerySort.modifiedAtDesc(),
  }) async {
    _ensureInitialized();
    if (offset < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Expected offset >= 0 and limit 1..100');
    }
    // Separate filter/cancellation/cache state: an Agent query must not cancel
    // a user's filter operation or replace its current criteria and sorting.
    final tracked = List<File>.of(_allFiles);
    final deletedKeys = (await _dataSource.getDeletedImagePaths())
        .map(galleryFilePathKey)
        .toSet();
    final roots = await GalleryFolderRepository.instance.getAllRootDirs();
    final files = [
      for (final f in tracked)
        if (!deletedKeys.contains(galleryFilePathKey(f.path)) &&
            roots.any((root) => galleryPathIsWithin(root.path, f.path)))
          f,
    ];
    final candidateKey = GalleryFilterService.candidateSetSignature(files);
    final queryKey =
        '${criteria.cacheKey}|sort:${sort.cacheKey}|set:$candidateKey|rev:${_dataSource.dataRevision}';
    final cached = _queryPageCache.remove(queryKey);
    List<File> candidates;
    if (cached != null && cached.dataRevision == _dataSource.dataRevision) {
      candidates = cached.sortedFiles;
      _queryPageCache[queryKey] = cached;
    } else {
      final filter = GalleryFilterService(_dataSource);
      filter.setSort(sort);
      final result = await filter.applyFilters(files, criteria);
      candidates = List<File>.of(result.files);
      await _ensureFileStats(candidates, querySort: sort);
      _sortFileListByCache(candidates, sort: sort);
      _queryPageCache[queryKey] = (
        dataRevision: _dataSource.dataRevision,
        sortedFiles: candidates,
      );
      while (_queryPageCache.length > _maxQueryPageCacheEntries) {
        _queryPageCache.remove(_queryPageCache.keys.first);
      }
    }

    final existingBatch = <File>[];
    var cursor = offset;
    while (cursor < candidates.length && existingBatch.length < limit) {
      final remaining = limit - existingBatch.length;
      final window = candidates.skip(cursor).take(remaining).toList();
      final checks = await Future.wait(
        window.map((file) async => (file: file, exists: await file.exists())),
      );
      final missingKeys = <String>{};
      for (final check in checks) {
        if (check.exists) {
          existingBatch.add(check.file);
        } else {
          missingKeys.add(galleryFilePathKey(check.file.path));
        }
      }
      if (missingKeys.isNotEmpty) {
        candidates.removeWhere(
          (file) => missingKeys.contains(galleryFilePathKey(file.path)),
        );
        // cursor 只需前进本次实际保留的条目数；缺失条目已被就地移除。
        cursor += checks.length - missingKeys.length;
      } else {
        cursor += checks.length;
      }
    }

    final totalCount = candidates.length;
    final nextOffset = cursor < totalCount ? cursor : null;
    return GalleryQueryPage(
      records: await _loadRecords(existingBatch),
      totalCount: totalCount,
      nextOffset: nextOffset,
    );
  }

  @override
  Future<List<LocalImageRecord>> getLibraryRecordsForPaths(
    List<String> paths,
  ) async {
    _ensureInitialized();
    final wanted = paths.map(galleryFilePathKey).toSet();
    final deleted = (await _dataSource.getDeletedImagePaths())
        .map(galleryFilePathKey)
        .toSet();
    final roots = await GalleryFolderRepository.instance.getAllRootDirs();
    return _loadExistingLibraryRecords([
      for (final file in _allFiles)
        if (wanted.contains(galleryFilePathKey(file.path)) &&
            !deleted.contains(galleryFilePathKey(file.path)) &&
            roots.any((root) => galleryPathIsWithin(root.path, file.path)))
          file,
    ]);
  }

  Future<List<LocalImageRecord>> _loadExistingLibraryRecords(
    List<File> files,
  ) async {
    final existing = await Future.wait(
      files.map((file) async => await file.exists() ? file : null),
    );
    return _loadRecords(existing.whereType<File>().toList());
  }

  /// 补齐宽高缓存：缺得多时一次读全表，少量时按路径批查。
  Future<void> _ensureDimensions(List<File> files) async {
    final missing = [
      for (final file in files)
        if (!_dimensionsChecked.contains(file.path)) file.path,
    ];
    if (missing.isEmpty) return;
    try {
      final found = missing.length > 4000
          ? await _dataSource.getAllImageDimensions()
          : await _dataSource.getImageDimensionsByPaths(missing);
      _dimensions.addAll(found);
      _dimensionsChecked.addAll(missing);
    } catch (e) {
      // 排版是纯展示路径：DB 失败不抛出，退化为无尺寸条目（下次再查）
      AppLogger.w(
        'Timeline dimensions fallback to size-less entries: $e',
        'LocalGalleryService',
      );
    }
  }

  @override
  Future<List<LocalImageRecord>> getRecordsForPaths(List<String> paths) async {
    _ensureInitialized();
    if (paths.isEmpty) return const [];
    return _loadRecords([for (final path in paths) File(path)]);
  }

  @override
  Future<List<String>> getFilteredImagePaths() async {
    _ensureInitialized();

    return _effectiveFiles.map((file) => file.path).toList(growable: false);
  }

  /// 加载图片记录列表
  Future<List<LocalImageRecord>> _loadRecords(List<File> files) async {
    if (files.isEmpty) return [];

    // 获取文件状态信息：优先复用排序 stat 缓存（初始化/扫描时已 stat 过），
    // 缓存 miss 才真正 stat 且用 Future.wait 并行。
    // 显示用途允许缓存值略旧于磁盘当下值（扫描器签名自持 stat，不受影响）。
    final fileStats = <String, ({DateTime modified, int size})>{};
    final missingStatFiles = <File>[];
    for (final file in files) {
      final cached = _fileStats[file.path];
      if (cached != null) {
        fileStats[file.path] = (modified: cached.modified, size: cached.size);
      } else {
        missingStatFiles.add(file);
      }
    }
    if (missingStatFiles.isNotEmpty) {
      await Future.wait(
        missingStatFiles.map((file) async {
          try {
            final stat = await file.stat();
            // stat 不会对缺失文件抛异常：notFound 直接跳过，不产出记录
            if (stat.type == FileSystemEntityType.notFound) return;
            fileStats[file.path] = (modified: stat.modified, size: stat.size);
            // 回填排序缓存（与 _ensureFileStats 同口径：created=modified、area=0）
            _fileStats[file.path] = (
              modified: stat.modified,
              created: stat.modified,
              size: stat.size,
              area: 0,
            );
          } catch (e) {
            AppLogger.w(
              'Failed to stat file: ${file.path}',
              'LocalGalleryService',
            );
          }
        }),
      );
    }

    // 批量获取数据库信息
    final paths = files.map((f) => f.path).toList();
    final pathToIdMap = await _dataSource.getImageIdsByPaths(
      paths,
      includeDeleted: true,
    );

    // 收集有效的图片ID
    final imageIds = pathToIdMap.values.whereType<int>().toList();

    // 并行获取收藏、标签、元数据
    // 页路径不消费 full_prompt_text（约 100MB 全库文本），查询时跳过该列
    final results = await Future.wait([
      if (imageIds.isNotEmpty)
        _dataSource.getFavoritesByImageIds(imageIds)
      else
        Future.value(<int, bool>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getTagsByImageIds(imageIds)
      else
        Future.value(<int, List<String>>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getMetadataByImageIds(
          imageIds,
          includeFullPromptText: false,
        )
      else
        Future.value(<int, GalleryMetadataRecord?>{}),
    ]);

    final favoritesMap = results[0] as Map<int, bool>;
    final tagsMap = results[1] as Map<int, List<String>>;
    final metadataMap = results[2] as Map<int, GalleryMetadataRecord?>;

    // 构建记录列表
    final records = <LocalImageRecord>[];

    for (final file in files) {
      try {
        final stat = fileStats[file.path];
        if (stat == null) continue;

        final imageId = pathToIdMap[file.path];
        bool isFavorite = false;
        List<String> tags = [];
        NaiImageMetadata? metadata;
        MetadataStatus metadataStatus = MetadataStatus.none;

        if (imageId != null) {
          isFavorite = favoritesMap[imageId] ?? false;
          tags = tagsMap[imageId] ?? [];

          final metadataRecord = metadataMap[imageId];
          if (metadataRecord != null) {
            metadata = _buildMetadataFromRecord(metadataRecord);
            metadataStatus = metadata.hasData
                ? MetadataStatus.success
                : MetadataStatus.none;
          }
        }

        records.add(
          LocalImageRecord(
            path: file.path,
            size: stat.size,
            modifiedAt: stat.modified,
            isFavorite: isFavorite,
            tags: tags,
            metadata: metadata,
            metadataStatus: metadataStatus,
          ),
        );
      } catch (e) {
        AppLogger.w(
          'Failed to load record for ${file.path}',
          'LocalGalleryService',
        );
        records.add(
          LocalImageRecord(
            path: file.path,
            size: 0,
            modifiedAt: DateTime.now(),
          ),
        );
      }
    }

    return records;
  }

  /// 从数据库记录构建元数据
  NaiImageMetadata _buildMetadataFromRecord(GalleryMetadataRecord record) {
    final metadata = NaiImageMetadata(
      prompt: record.prompt,
      negativePrompt: record.negativePrompt,
      seed: record.seed,
      sampler: record.sampler,
      steps: record.steps,
      scale: record.scale,
      width: record.width,
      height: record.height,
      model: record.model,
      smea: record.smea,
      smeaDyn: record.smeaDyn,
      noiseSchedule: record.noiseSchedule,
      cfgRescale: record.cfgRescale,
      ucPreset: record.ucPreset,
      qualityToggle: record.qualityToggle,
      isImg2Img: record.isImg2Img,
      strength: record.strength,
      noise: record.noise,
      software: record.software,
      source: record.source,
      version: record.version,
      rawJson: record.rawJson,
    );
    return metadata.upgradeFromRawJsonIfNeeded();
  }

  @override
  void removeImagesFromMemory(List<String> paths) {
    if (paths.isEmpty) return;
    final removedKeys = paths.map(galleryFilePathKey).toSet();
    _allFiles.removeWhere(
      (file) => removedKeys.contains(galleryFilePathKey(file.path)),
    );
    _filteredFiles.removeWhere(
      (file) => removedKeys.contains(galleryFilePathKey(file.path)),
    );
    for (final path in paths) {
      _fileStats.remove(path);
      _lowerBaseNames.remove(path);
      _dimensions.remove(path);
      _dimensionsChecked.remove(path);
    }
    if (Platform.isWindows) {
      _fileStats.removeWhere(
        (key, _) => removedKeys.contains(galleryFilePathKey(key)),
      );
      _lowerBaseNames.removeWhere(
        (key, _) => removedKeys.contains(galleryFilePathKey(key)),
      );
      _dimensions.removeWhere(
        (key, _) => removedKeys.contains(galleryFilePathKey(key)),
      );
      _dimensionsChecked.removeWhere(
        (key) => removedKeys.contains(galleryFilePathKey(key)),
      );
    }
    // 过滤缓存键含文件数与 DB revision，批量软删已 bump revision，
    // 无需手动清缓存；这里再清一次兜底（防 revision 竞态）。
    _filterService.clearCache();
    _invalidateQueryPageCache();
  }

  @override
  Future<List<LocalImageRecord>> getRecordsByPaths(List<String> paths) async {
    _ensureInitialized();

    if (paths.isEmpty) return [];

    // 过滤出存在的文件
    final existingFiles = <File>[];
    for (final path in paths) {
      final file = File(_resolveTrackedFilePath(path));
      if (await file.exists()) {
        existingFiles.add(file);
      }
    }

    if (existingFiles.isEmpty) return [];

    // 获取文件状态信息
    final fileStats = <File, FileStat>{};
    for (final file in existingFiles) {
      try {
        fileStats[file] = await file.stat();
      } catch (e) {
        AppLogger.w('Failed to stat file: ${file.path}', 'LocalGalleryService');
      }
    }

    // 批量获取数据库信息
    final filePaths = existingFiles.map((f) => f.path).toList();
    final pathToIdMap = await _dataSource.getImageIdsByPaths(filePaths);

    // 收集有效的图片ID
    final imageIds = pathToIdMap.values.whereType<int>().toList();

    // 并行获取收藏、标签、元数据
    final results = await Future.wait([
      if (imageIds.isNotEmpty)
        _dataSource.getFavoritesByImageIds(imageIds)
      else
        Future.value(<int, bool>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getTagsByImageIds(imageIds)
      else
        Future.value(<int, List<String>>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getMetadataByImageIds(imageIds)
      else
        Future.value(<int, GalleryMetadataRecord?>{}),
    ]);

    final favoritesMap = results[0] as Map<int, bool>;
    final tagsMap = results[1] as Map<int, List<String>>;
    final metadataMap = results[2] as Map<int, GalleryMetadataRecord?>;

    // 构建记录列表
    final records = <LocalImageRecord>[];

    for (final file in existingFiles) {
      try {
        final stat = fileStats[file];
        if (stat == null) continue;

        final imageId = pathToIdMap[file.path];
        bool isFavorite = false;
        List<String> tags = [];
        NaiImageMetadata? metadata;
        MetadataStatus metadataStatus = MetadataStatus.none;

        if (imageId != null) {
          isFavorite = favoritesMap[imageId] ?? false;
          tags = tagsMap[imageId] ?? [];

          final metadataRecord = metadataMap[imageId];
          if (metadataRecord != null) {
            metadata = _buildMetadataFromRecord(metadataRecord);
            metadataStatus = metadata.hasData
                ? MetadataStatus.success
                : MetadataStatus.none;
          }
        }

        records.add(
          LocalImageRecord(
            path: file.path,
            size: stat.size,
            modifiedAt: stat.modified,
            isFavorite: isFavorite,
            tags: tags,
            metadata: metadata,
            metadataStatus: metadataStatus,
          ),
        );
      } catch (e) {
        AppLogger.w(
          'Failed to load record for ${file.path}',
          'LocalGalleryService',
        );
        // 跳过加载失败的记录
      }
    }

    return records;
  }

  // ============================================================
  // 过滤
  // ============================================================

  @override
  Future<void> applyFilter(FilterCriteria criteria) async {
    _ensureInitialized();

    final generation = ++_filterGeneration;
    final previousOperationId = _activeFilterOperationId;
    if (previousOperationId != null) {
      _filterService.cancelFilter(previousOperationId);
      _activeFilterOperationId = null;
    }

    _currentFilter = criteria;

    if (!criteria.hasFilters) {
      if (generation == _filterGeneration) {
        _filteredFiles = _allFiles;
      }
      return;
    }

    if (isFavoriteOnlyFastFilter(criteria)) {
      final favoriteRecords = await _dataSource.queryFavoriteImages(
        limit: max(1, _allFiles.length),
      );
      if (generation != _filterGeneration || _currentFilter != criteria) {
        return;
      }

      final pathToFile = {
        for (final file in _allFiles) galleryFilePathKey(file.path): file,
      };
      _filteredFiles = [
        for (final record in favoriteRecords)
          if (pathToFile[galleryFilePathKey(record.filePath)] != null)
            pathToFile[galleryFilePathKey(record.filePath)]!,
      ];
      await _sortFileList(_filteredFiles);
      return;
    }

    final operationId = 'local_gallery_filter_$generation';
    _activeFilterOperationId = operationId;

    try {
      final result = await _filterService.applyFilters(
        List<File>.of(_allFiles),
        criteria,
        operationId: operationId,
      );
      if (generation != _filterGeneration || _currentFilter != criteria) {
        return;
      }
      final filtered = List<File>.of(result.files);
      _dedupeFileListInPlace(filtered);
      _filteredFiles = filtered;
      // 过滤管道（advancedSearch 结果 → allFiles 求交 → post 过滤）会打乱
      // 相对顺序，这里按当前排序再排一遍，保证与所选排序一致。
      await _sortFileList(_filteredFiles);
    } on FilterCancelledException {
      if (generation == _filterGeneration) {
        rethrow;
      }
    } catch (e) {
      throw GalleryFilterException(
        filterCriteria: criteria.toString(),
        message: 'Failed to apply filter',
        cause: e,
      );
    } finally {
      if (_activeFilterOperationId == operationId) {
        _activeFilterOperationId = null;
      }
    }
  }

  @override
  Future<void> setSearchQuery(String query) async {
    await applyFilter(_currentFilter.copyWith(searchQuery: query));
  }

  @override
  Future<void> setDateRange(DateTime? start, DateTime? end) async {
    await applyFilter(_currentFilter.copyWith(dateStart: start, dateEnd: end));
  }

  @override
  Future<void> setShowFavoritesOnly(bool value) async {
    await applyFilter(_currentFilter.copyWith(showFavoritesOnly: value));
  }

  @override
  Future<void> setSort(GallerySort sort) =>
      _fileListLock.synchronized(() async {
        if (_sort == sort) return;

        _sort = sort;
        _filterService.setSort(sort);

        await _sortFileList(_allFiles);
        // 全量重排后列表与当前排序一致，无需再做收藏变更时的兜底重排
        _allFilesNeedsResort = false;
        if (_currentFilter.hasFilters) {
          await _sortFileList(_filteredFiles);
        }
      });

  @override
  Future<void> clearFilters() async {
    await applyFilter(const FilterCriteria());
  }

  // ============================================================
  // 收藏
  // ============================================================

  @override
  Future<bool> toggleFavorite(String filePath) async {
    _ensureInitialized();

    try {
      final resolvedPath = _resolveTrackedFilePath(filePath);
      final file = File(resolvedPath);
      final imageId = await _dataSource.getImageIdByPath(resolvedPath);

      if (imageId != null) {
        final isFavorite = await _dataSource.toggleFavorite(imageId);
        // 根-子集模型：取消心形 = 从「收藏」根移除 = 同时移出所有收藏集
        if (!isFavorite) {
          await _dataSource.removeImagesFromAllCollections([imageId]);
        }
        await _syncTrackedFile(file);
        return isFavorite;
      }

      // 图片不在数据库中，先按画廊可见路径索引，避免历史路径和扫描路径分裂。
      if (await file.exists()) {
        final stat = await file.stat();
        final fileName = p.basename(resolvedPath);
        final newId = await _dataSource.upsertImage(
          filePath: resolvedPath,
          fileName: fileName,
          fileSize: stat.size,
          createdAt: stat.changed,
          modifiedAt: stat.modified,
        );
        final isFavorite = await _dataSource.toggleFavorite(newId);
        await _syncTrackedFile(file);
        return isFavorite;
      }

      return false;
    } catch (e) {
      throw GalleryDatabaseException(
        operation: DatabaseOperation.update,
        message: 'Failed to toggle favorite for $filePath',
        cause: e,
      );
    }
  }

  @override
  Future<bool> isFavorite(String filePath) async {
    _ensureInitialized();

    try {
      final imageId = await _dataSource.getImageIdByPath(
        _resolveTrackedFilePath(filePath),
      );
      if (imageId != null) {
        return await _dataSource.isFavorite(imageId);
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<int> getFavoriteCount() async {
    _ensureInitialized();

    if (_allFiles.isEmpty) return 0;

    final favoritePaths = await _dataSource.getFavoriteFilePaths();
    if (favoritePaths.isEmpty) return 0;

    final visiblePaths = {
      for (final file in _allFiles) galleryFilePathKey(file.path),
    };
    return favoritePaths
        .where((path) => visiblePaths.contains(galleryFilePathKey(path)))
        .length;
  }

  @override
  Future<int> unfavoriteImages(List<String> filePaths) async {
    _ensureInitialized();

    try {
      final resolvedPaths = [
        for (final path in filePaths) _resolveTrackedFilePath(path),
      ];
      final pathToId = await _dataSource.getImageIdsByPaths(resolvedPaths);
      final imageIds = pathToId.values.whereType<int>().toSet().toList();
      if (imageIds.isEmpty) return 0;

      final removed = await _dataSource.removeFavorites(imageIds);
      // 根-子集模型：从「收藏」根移除 = 同时移出所有子集
      final clearedFromCollections = await _dataSource
          .removeImagesFromAllCollections(imageIds);
      if (removed > 0 || clearedFromCollections > 0) {
        // 重放当前过滤，让移除的图片从收藏根/集合视图即时消失
        await _syncTrackedFile(File(resolvedPaths.first));
      }
      return removed;
    } catch (e) {
      throw GalleryDatabaseException(
        operation: DatabaseOperation.update,
        message: 'Failed to unfavorite ${filePaths.length} images',
        cause: e,
      );
    }
  }

  // ============================================================
  // 元数据
  // ============================================================

  @override
  Future<NaiImageMetadata?> getMetadata(String filePath) async {
    _ensureInitialized();

    try {
      return await ImageMetadataService().getMetadataImmediate(filePath);
    } catch (e) {
      throw GalleryMetadataException(
        imagePath: filePath,
        phase: MetadataErrorPhase.parsing,
        message: 'Failed to get metadata for $filePath',
        cause: e,
      );
    }
  }

  // ============================================================
  // 添加新图像（即时显示优化）
  // ============================================================

  /// 立即添加新图像到画廊（不触发全量扫描）
  ///
  /// 用于图像生成后即时显示新保存的图像，避免等待全量扫描
  ///
  /// [filePath] 新图像的文件路径
  /// [metadata] 可选的图像元数据
  ///
  /// 返回是否成功添加
  @override
  Future<bool> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  }) async {
    _ensureInitialized();

    try {
      final normalizedPath = normalizeGalleryFilePath(filePath);
      final roots = await GalleryFolderRepository.instance.getSourcePaths();
      if (!roots.any((root) => galleryPathIsWithin(root, normalizedPath))) {
        return false;
      }
      final file = File(normalizedPath);
      if (!await file.exists()) {
        AppLogger.w(
          '[AddNewImage] File does not exist: $filePath',
          'LocalGalleryService',
        );
        return false;
      }

      final stat = await file.stat();
      final fileName = p.basename(file.path);
      var existing = (await _dataSource.readImagesForPaths([
        file.path,
      ])).firstOrNull;
      if (existing?.isDeleted == true) {
        final pendingKeys = (await const GalleryDeletePoolStore().load())
            .map(galleryFilePathKey)
            .toSet();
        if (pendingKeys.contains(galleryFilePathKey(file.path))) {
          return false;
        }
        // 已彻底删除但历史软删行残留时，写入的新文件不得继承旧记录状态或被唯一键阻塞。
        await _dataSource.purgeDeletedImageRowsByPaths([file.path]);
        existing = null;
      }
      if (existing != null &&
          existing.lastScannedAt != null &&
          existing.fileSize == stat.size &&
          existing.modifiedAt.millisecondsSinceEpoch ==
              stat.modified.millisecondsSinceEpoch &&
          (existing.metadataStatus == MetadataStatus.success ||
              existing.metadataStatus == MetadataStatus.imported)) {
        await _syncTrackedFile(file);
        return true;
      }

      metadata ??= await ImageMetadataService().getMetadataForScan(file.path);
      final metadataStatus = metadata == null
          ? MetadataStatus.failed
          : metadata.hasData
          ? MetadataStatus.success
          : MetadataStatus.none;

      final imageId = await _dataSource.upsertImage(
        filePath: file.path,
        fileName: fileName,
        fileSize: stat.size,
        width: metadata?.width,
        height: metadata?.height,
        aspectRatio: _calculateAspectRatio(metadata?.width, metadata?.height),
        createdAt: existing?.createdAt ?? stat.modified,
        modifiedAt: stat.modified,
        resolutionKey: metadata?.width != null && metadata?.height != null
            ? '${metadata!.width}x${metadata.height}'
            : null,
        isFavorite: existing?.isFavorite,
        lastScannedAt: metadata == null ? null : DateTime.now(),
        metadataStatus: metadataStatus,
      );

      // 2. 如果有元数据，保存到数据库
      if (metadata != null) {
        await _dataSource.upsertMetadata(imageId, metadata);
      }

      // 3. 添加到 _allFiles 并按当前排序归位（不假设"最新在最前"）
      _fileStats[file.path] = (
        modified: stat.modified,
        created: stat.modified,
        size: stat.size,
        area: _calculateArea(metadata?.width, metadata?.height),
      );
      _dimensionsChecked.remove(file.path);
      _dimensions.remove(file.path);
      _invalidateQueryPageCache();
      await _syncTrackedFile(file);

      AppLogger.i(
        '[AddNewImage] Added new image immediately: $fileName (ID: $imageId)',
        'LocalGalleryService',
      );
      return true;
    } catch (e, stack) {
      AppLogger.e(
        '[AddNewImage] Failed to add new image: $filePath',
        e,
        stack,
        'LocalGalleryService',
      );
      return false;
    }
  }

  // ============================================================
  // 刷新和重建
  // ============================================================

  @override
  Future<Set<String>> applyFileChanges(GalleryFileChanges changes) async {
    _ensureInitialized();
    final folders = GalleryFolderRepository.instance;
    final roots = await folders.getSourcePaths();
    bool inLibrary(String path) =>
        roots.any((root) => galleryPathIsWithin(root, path));
    final candidates = {
      for (final path in changes.files)
        if (inLibrary(path)) galleryFilePathKey(path): path,
    };
    final directories = changes.directories
        .where(
          (directory) =>
              inLibrary(directory) &&
              !changes.directories.any(
                (parent) =>
                    parent != directory &&
                    galleryPathIsWithin(parent, directory),
              ),
        )
        .toList();
    final allFilesSnapshot = List<File>.of(_allFiles);
    for (final directory in directories) {
      for (final file in allFilesSnapshot) {
        if (galleryPathIsWithin(directory, file.path)) {
          candidates[galleryFilePathKey(file.path)] = file.path;
        }
      }
      if (!await Directory(directory).exists()) continue;
      await for (final entity in Directory(
        directory,
      ).list(recursive: true, followLinks: false)) {
        if (entity is File &&
            const ScanConfig().isSupportedExtension(entity.path) &&
            !const ScanConfig().isThumbnailPath(entity.path)) {
          candidates[galleryFilePathKey(entity.path)] = entity.path;
        }
      }
    }
    final initialTracked = {
      for (final file in allFilesSnapshot)
        galleryFilePathKey(file.path): file.path,
    };
    final paths = [
      for (final entry in candidates.entries)
        initialTracked[entry.key] ?? entry.value,
    ];
    final index = await GalleryStreamScanner.instance(dataSource: _dataSource)
        .indexChangedPaths(
          paths,
          directoryMoves: {
            for (final move in changes.directoryMoves.entries)
              if (inLibrary(move.key) && inLibrary(move.value))
                move.key: move.value,
          },
        );
    return _fileListLock.synchronized(() async {
      if (!_isInitialized) return <String>{};
      final tracked = {
        for (final file in _allFiles) galleryFilePathKey(file.path): file.path,
      };
      final changed = index.changed.toSet();
      for (final path in paths) {
        if (tracked.containsKey(galleryFilePathKey(path)) !=
            index.files.containsKey(path)) {
          changed.add(path);
        }
      }
      if (changed.isEmpty) return changed;
      for (final path in changed) {
        _dimensions.remove(path);
        _dimensionsChecked.remove(path);
        await ThumbnailCacheService.instance.deleteThumbnail(path);
      }
      final added = <File>[];
      final addedKeys = <String>{};
      for (final path in changed) {
        final stat = index.files[path];
        if (stat == null) continue;
        if (!addedKeys.add(galleryFilePathKey(path))) continue;
        final file = File(path);
        _fileStats[path] = (
          modified: stat.modified,
          created: stat.modified,
          size: stat.size,
          area: 0,
        );
        added.add(file);
      }
      await _ensureFileStats(added);
      if (_allFilesNeedsResort) {
        await _ensureFileStats(_allFiles);
      }
      final preparedStats =
          <String, ({DateTime modified, DateTime created, int size, int area})>{
            for (final file in added)
              if (_fileStats[file.path] case final stat?) file.path: stat,
          };
      removeImagesFromMemory(changed.toList());
      _fileStats.addAll(preparedStats);
      if (_allFilesNeedsResort) {
        _allFiles.addAll(added);
        _dedupeFileListInPlace(_allFiles);
        _sortFileListByCache(_allFiles);
        _allFilesNeedsResort = false;
      } else {
        for (final file in added) {
          _allFiles.add(file);
          _moveFileToSortedPosition(file);
        }
        _dedupeFileListInPlace(_allFiles);
      }
      _invalidateQueryPageCache();
      await applyFilter(_currentFilter);
      return changed;
    });
  }

  @override
  Future<void> refresh({
    bool scan = true,
    Future<void> Function()? onFilesRefreshed,
  }) async {
    _ensureInitialized();

    try {
      await _fileListLock.synchronized(() async {
        if (!_isInitialized) return;
        final files = await _getAllImageFiles();
        if (!_isInitialized) return;

        _allFiles = files;
        _dimensions.clear();
        _dimensionsChecked.clear();
        // refresh 重建的列表只按「修改时间/大小/文件名」有序：与当前排序可能
        // 不一致时，沿用旧的「下次收藏变更触发全量重排」可观察序列。
        _allFilesNeedsResort = true;
        _filterService.clearCache();
        _invalidateQueryPageCache();
        await applyFilter(_currentFilter);
      });

      if (onFilesRefreshed != null) {
        await onFilesRefreshed();
        if (scan) {
          if (!await _scanIndex(waitForTurn: true)) {
            throw const GalleryScanException(
              message: 'Gallery index scan did not complete',
            );
          }
          // 提前发布列表时读到的宽高在索引完成后重新读取。
          _dimensions.clear();
          _dimensionsChecked.clear();
        }
      } else if (shouldRunRefreshIndexScan(
        scanRequested: scan,
        isBackgroundScanning: _isBackgroundScanning,
      )) {
        await _scanIndex();
      }
    } catch (e) {
      if (e is GalleryException) rethrow;
      throw GalleryScanException(
        message: 'Failed to refresh gallery',
        cause: e,
      );
    }
  }

  // ============================================================
  // 工具方法
  // ============================================================

  /// 计算宽高比
  double? _calculateAspectRatio(int? width, int? height) {
    if (width != null && height != null && height > 0) {
      return width / height;
    }
    return null;
  }

  /// 计算图像面积（width×height）；任一缺失返回 0
  int _calculateArea(int? width, int? height) {
    if (width == null || height == null) return 0;
    return width * height;
  }

  void _ensureInitialized() {
    if (!_isInitialized) {
      throw const GalleryNotInitializedException();
    }
  }

  @override
  Future<void> dispose() async {
    _isInitialized = false;
    _allFiles = [];
    _filteredFiles = [];
    _currentFilter = const FilterCriteria();
  }
}

// ============================================================
// Riverpod Provider
// ============================================================

/// 画廊服务 Provider
///
/// 提供 [LocalGalleryService] 的单例实例
/// 依赖于 [galleryDataSourceProvider] 和 [galleryFilterServiceProvider]
@Riverpod(keepAlive: true)
class GalleryService extends _$GalleryService {
  LocalGalleryService? _service;

  @override
  LocalGalleryService build() {
    // 初始化时创建服务实例
    _initializeService();

    ref.onDispose(() {
      _service?.dispose();
      _service = null;
    });

    // 返回一个未初始化的占位服务，直到异步初始化完成
    return _PlaceholderGalleryService();
  }

  Future<void> _initializeService() async {
    try {
      // 等待数据库准备就绪
      final dbManager = DatabaseManager.instance;
      final dataSource = dbManager.getDataSource<GalleryDataSource>('gallery');

      if (dataSource == null) {
        throw const GalleryDatabaseException(
          message: 'GalleryDataSource not available',
        );
      }

      final filterService = GalleryFilterService(dataSource);

      _service = LocalGalleryServiceImpl(
        dataSource: dataSource,
        filterService: filterService,
      );

      // 初始化服务
      await _service!.initialize();

      // 通知状态更新
      state = _service!;
    } on GalleryPermissionDeniedException catch (e) {
      AppLogger.e('Gallery permission denied', e, null, 'GalleryService');
      // 创建错误状态的服务
      state = ErrorGalleryService(
        error: currentL10n.gallery_folderInaccessible(e.message),
      );
    } on GalleryScanException catch (e) {
      AppLogger.e('Gallery scan failed', e, null, 'GalleryService');
      state = ErrorGalleryService(
        error: currentL10n.gallery_scanFailed(e.message),
      );
    } catch (e) {
      AppLogger.e(
        'Failed to initialize gallery service',
        e,
        null,
        'GalleryService',
      );
      // 创建错误状态的服务，让调用方知道初始化失败
      state = ErrorGalleryService(
        error: currentL10n.gallery_galleryInitFailed('$e'),
      );
    }
  }

  /// 重新初始化服务
  Future<void> reinitialize() async {
    await _service?.dispose();
    _service = null;
    await _initializeService();
  }
}

/// 错误状态服务实现
///
/// 当初始化失败时使用，所有操作都会抛出包含错误信息的异常
class ErrorGalleryService implements LocalGalleryService {
  final String error;

  const ErrorGalleryService({required this.error});

  @override
  bool get isInitialized => false;

  @override
  int get filteredCount => 0;

  @override
  int get totalCount => 0;

  @override
  FilterCriteria get currentFilter => const FilterCriteria();

  dynamic _throwError() {
    throw GalleryDatabaseException(message: error);
  }

  @override
  Future<List<File>> initialize() => _throwError();

  @override
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize}) =>
      _throwError();

  @override
  Future<GalleryQueryPage> queryRecords(
    FilterCriteria criteria, {
    int offset = 0,
    int limit = 50,
    GallerySort sort = const GallerySort.modifiedAtDesc(),
  }) => _throwError();

  @override
  Future<List<LocalImageRecord>> getLibraryRecordsForPaths(
    List<String> paths,
  ) => _throwError();

  @override
  Future<List<GalleryTimelineEntry>> getTimelineEntries() => _throwError();
  @override
  Future<List<GalleryTimelineEntry>> getTimelineForFilter(
    FilterCriteria criteria, {
    GallerySort? sort,
  }) => _throwError();

  @override
  Future<List<LocalImageRecord>> getRecordsForPaths(List<String> paths) =>
      _throwError();

  @override
  Future<void> applyFilter(FilterCriteria criteria) => _throwError();

  @override
  Future<bool> toggleFavorite(String filePath) => _throwError();

  @override
  Future<bool> isFavorite(String filePath) => _throwError();

  @override
  Future<int> getFavoriteCount() => _throwError();

  @override
  Future<int> unfavoriteImages(List<String> filePaths) => _throwError();

  @override
  Future<NaiImageMetadata?> getMetadata(String filePath) => _throwError();

  @override
  Future<void> refresh({
    bool scan = true,
    Future<void> Function()? onFilesRefreshed,
  }) => _throwError();

  @override
  Future<Set<String>> applyFileChanges(GalleryFileChanges changes) =>
      _throwError();

  @override
  Future<bool> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  }) => _throwError();

  @override
  Future<void> setSearchQuery(String query) => _throwError();

  @override
  Future<void> setDateRange(DateTime? start, DateTime? end) => _throwError();

  @override
  Future<void> setShowFavoritesOnly(bool value) => _throwError();

  @override
  Future<void> setSort(GallerySort sort) => _throwError();

  @override
  Future<void> clearFilters() => _throwError();

  @override
  Future<void> dispose() async {}

  @override
  Future<List<LocalImageRecord>> getRecordsByPaths(List<String> paths) =>
      _throwError();

  @override
  void removeImagesFromMemory(List<String> paths) {}

  @override
  Future<List<String>> getFilteredImagePaths() => _throwError();
}

/// 占位服务实现
///
/// 在真实服务初始化完成前使用，所有操作都会抛出 [GalleryNotInitializedException]
class _PlaceholderGalleryService implements LocalGalleryService {
  @override
  bool get isInitialized => false;

  @override
  int get filteredCount => 0;

  @override
  int get totalCount => 0;

  @override
  FilterCriteria get currentFilter => const FilterCriteria();

  dynamic _throwNotInitialized() {
    throw const GalleryNotInitializedException(
      message: 'Gallery service is initializing, please wait...',
    );
  }

  @override
  Future<List<File>> initialize() => _throwNotInitialized();

  @override
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize}) =>
      _throwNotInitialized();

  @override
  Future<GalleryQueryPage> queryRecords(
    FilterCriteria criteria, {
    int offset = 0,
    int limit = 50,
    GallerySort sort = const GallerySort.modifiedAtDesc(),
  }) => _throwNotInitialized();

  @override
  Future<List<LocalImageRecord>> getLibraryRecordsForPaths(
    List<String> paths,
  ) => _throwNotInitialized();

  @override
  Future<List<GalleryTimelineEntry>> getTimelineEntries() =>
      _throwNotInitialized();
  @override
  Future<List<GalleryTimelineEntry>> getTimelineForFilter(
    FilterCriteria criteria, {
    GallerySort? sort,
  }) => _throwNotInitialized();

  @override
  Future<List<LocalImageRecord>> getRecordsForPaths(List<String> paths) =>
      _throwNotInitialized();

  @override
  Future<void> applyFilter(FilterCriteria criteria) => _throwNotInitialized();

  @override
  Future<bool> toggleFavorite(String filePath) => _throwNotInitialized();

  @override
  Future<bool> isFavorite(String filePath) => _throwNotInitialized();

  @override
  Future<int> getFavoriteCount() => _throwNotInitialized();

  @override
  Future<int> unfavoriteImages(List<String> filePaths) =>
      _throwNotInitialized();

  @override
  Future<NaiImageMetadata?> getMetadata(String filePath) =>
      _throwNotInitialized();

  @override
  Future<void> refresh({
    bool scan = true,
    Future<void> Function()? onFilesRefreshed,
  }) => _throwNotInitialized();

  @override
  Future<Set<String>> applyFileChanges(GalleryFileChanges changes) =>
      _throwNotInitialized();

  @override
  Future<bool> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  }) => _throwNotInitialized();

  @override
  Future<void> setSearchQuery(String query) => _throwNotInitialized();

  @override
  Future<void> setDateRange(DateTime? start, DateTime? end) =>
      _throwNotInitialized();

  @override
  Future<void> setShowFavoritesOnly(bool value) => _throwNotInitialized();

  @override
  Future<void> setSort(GallerySort sort) => _throwNotInitialized();

  @override
  Future<void> clearFilters() => _throwNotInitialized();

  @override
  Future<void> dispose() async {}

  @override
  Future<List<LocalImageRecord>> getRecordsByPaths(List<String> paths) =>
      _throwNotInitialized();

  @override
  void removeImagesFromMemory(List<String> paths) {
    _throwNotInitialized();
  }

  @override
  Future<List<String>> getFilteredImagePaths() => _throwNotInitialized();
}

typedef _EnumeratedGalleryFile = ({
  String path,
  int modifiedUs,
  int size,
  String lowerBaseName,
});

Future<List<_EnumeratedGalleryFile>> _runEnumerateAndSortGalleryFilesInIsolate({
  required List<String> rootPaths,
  required Set<String> deletedPaths,
  required GallerySortField sortField,
  required GallerySortDirection sortDirection,
}) {
  return Isolate.run(
    () => _enumerateAndSortGalleryFilesWorker(
      rootPaths: rootPaths,
      deletedPaths: deletedPaths,
      sortField: sortField,
      sortDirection: sortDirection,
    ),
  );
}

List<_EnumeratedGalleryFile> _enumerateAndSortGalleryFilesWorker({
  required List<String> rootPaths,
  required Set<String> deletedPaths,
  required GallerySortField sortField,
  required GallerySortDirection sortDirection,
}) {
  const supportedExtensions = {'.png', '.jpg', '.jpeg', '.webp'};
  const scanConfig = ScanConfig();
  final excludedDirNames = scanConfig.thumbnailDirNames.toSet();
  final seenKeys = <String>{};
  final deletedKeys = deletedPaths.isEmpty
      ? const <String>{}
      : deletedPaths.map(galleryFilePathKey).toSet();
  final entries = <_EnumeratedGalleryFile>[];

  for (final rootPath in rootPaths) {
    final rootDir = Directory(rootPath);
    if (!rootDir.existsSync()) continue;

    final dirsToVisit = <Directory>[rootDir];
    while (dirsToVisit.isNotEmpty) {
      final current = dirsToVisit.removeLast();
      final List<FileSystemEntity> children;
      if (identical(current, rootDir)) {
        children = current.listSync(recursive: false, followLinks: false);
      } else {
        try {
          children = current.listSync(recursive: false, followLinks: false);
        } catch (_) {
          continue;
        }
      }

      for (final entity in children) {
        if (entity is Directory) {
          if (excludedDirNames.contains(p.basename(entity.path))) {
            continue;
          }
          dirsToVisit.add(entity);
        } else if (entity is File) {
          final filePath = entity.path;
          if (scanConfig.isThumbnailPath(filePath)) continue;
          final ext = p.extension(filePath).toLowerCase();
          if (!supportedExtensions.contains(ext)) continue;

          final key = galleryFilePathKey(filePath);
          if (!seenKeys.add(key)) continue;
          if (deletedKeys.contains(key)) continue;

          try {
            final stat = entity.statSync();
            if (stat.type != FileSystemEntityType.file) continue;
            entries.add((
              path: filePath,
              modifiedUs: stat.modified.microsecondsSinceEpoch,
              size: stat.size,
              lowerBaseName: p.basename(filePath).toLowerCase(),
            ));
          } catch (_) {
            // stat 失败跳过，保持与历史行为一致
          }
        }
      }
    }
  }

  final sort = GallerySort(field: sortField, direction: sortDirection);
  entries.sort(
    (a, b) => sort.compareFiles(
      modifiedAtA: DateTime.fromMicrosecondsSinceEpoch(a.modifiedUs),
      modifiedAtB: DateTime.fromMicrosecondsSinceEpoch(b.modifiedUs),
      fileSizeA: a.size,
      fileSizeB: b.size,
      fileNameKeyA: a.lowerBaseName,
      fileNameKeyB: b.lowerBaseName,
    ),
  );

  return entries;
}
