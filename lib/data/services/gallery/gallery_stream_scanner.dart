import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:synchronized/synchronized.dart';

import '../../../core/database/datasources/gallery_data_source.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/gallery_path_utils.dart';
import '../../models/gallery/local_image_record.dart';
import '../../models/gallery/nai_image_metadata.dart';
import '../image_metadata_service.dart';
import '../metadata/hash_calculator.dart';
import 'gallery_delete_pool_store.dart';
import 'scan_config.dart';
import 'scan_state_manager.dart';
import 'tag_index_import_service.dart';

typedef ExistingFileCacheEntry = (int, int, int, MetadataStatus, DateTime?);

class GalleryFileIndexUpdate {
  final Map<String, FileStat> files = {};
  final Set<String> changed = {};
}

/// 文件处理阶段
enum FileProcessingStage {
  discovered, // 发现文件
  indexing, // 索引中（检查是否需要处理）
  extracting, // 提取元数据中
  caching, // 缓存元数据
  completed, // 完成
  skipped, // 跳过（无需处理）
  error, // 错误
}

/// 单文件处理结果
class FileProcessingResult {
  final String path;
  final FileProcessingStage stage;
  final NaiImageMetadata? metadata;
  final bool isNewFile;
  final bool metadataUpdated;
  final String? error;

  FileProcessingResult({
    required this.path,
    required this.stage,
    this.metadata,
    this.isNewFile = false,
    this.metadataUpdated = false,
    this.error,
  });
}

/// 流式扫描统计
class StreamScanStats {
  final int totalDiscovered; // 发现的文件总数
  final int processed; // 已处理数量
  final int skipped; // 跳过数量
  final int withMetadata; // 有元数据的数量
  final int failed; // 失败的数量
  final String currentFile; // 当前处理的文件
  final FileProcessingStage currentStage; // 当前阶段
  final double progress; // 总体进度 (0.0 - 1.0)

  StreamScanStats({
    this.totalDiscovered = 0,
    this.processed = 0,
    this.skipped = 0,
    this.withMetadata = 0,
    this.failed = 0,
    this.currentFile = '',
    this.currentStage = FileProcessingStage.discovered,
    this.progress = 0.0,
  });

  StreamScanStats copyWith({
    int? totalDiscovered,
    int? processed,
    int? skipped,
    int? withMetadata,
    int? failed,
    String? currentFile,
    FileProcessingStage? currentStage,
    double? progress,
  }) {
    return StreamScanStats(
      totalDiscovered: totalDiscovered ?? this.totalDiscovered,
      processed: processed ?? this.processed,
      skipped: skipped ?? this.skipped,
      withMetadata: withMetadata ?? this.withMetadata,
      failed: failed ?? this.failed,
      currentFile: currentFile ?? this.currentFile,
      currentStage: currentStage ?? this.currentStage,
      progress: progress ?? this.progress,
    );
  }

  /// 计算剩余文件数
  int get remaining => totalDiscovered - processed - skipped;

  /// 计算覆盖率
  double get coverage =>
      totalDiscovered > 0 ? withMetadata / totalDiscovered : 0.0;
}

/// 画廊流式扫描器
///
/// 真正的流式处理：发现文件 → 立即处理 → 实时更新
/// 每处理一张图就更新UI，而不是先收集所有文件
///
/// 【单例模式】使用 [instance] 获取全局唯一实例，防止并发扫描
///
/// 【批处理】DB 写入（upsertImage/upsertMetadata）改为收集后每
/// [_flushBatchSize] 个文件一个事务批量刷盘（进度通知同步节流），
/// 避免 UI isolate 被逐文件 SQLite 事务和进度 setState 堵死。
class GalleryStreamScanner {
  // 单例实例
  static GalleryStreamScanner? _instance;

  /// 获取全局唯一实例
  ///
  /// [dataSource] 数据源，仅在首次创建实例时需要
  static GalleryStreamScanner instance({
    GalleryDataSource? dataSource,
    int flushBatchSize = 200,
  }) {
    if (_instance == null) {
      if (dataSource == null) {
        throw StateError('首次创建 GalleryStreamScanner 需要提供 dataSource');
      }
      _instance = GalleryStreamScanner._internal(
        dataSource: dataSource,
        flushBatchSize: flushBatchSize,
      );
    }
    return _instance!;
  }

  /// 重置单例（用于测试）
  static void resetInstance() {
    _instance?._cleanup();
    _instance = null;
  }

  /// 清理资源
  void _cleanup() {
    if (!_statsController.isClosed) {
      _statsController.close();
    }
    if (!_resultController.isClosed) {
      _resultController.close();
    }
  }

  final GalleryDataSource _dataSource;
  final ScanStateManager _stateManager = ScanStateManager.instance;
  final _metadataService = ImageMetadataService();

  /// 批量刷盘大小（测试可注入小值）
  final int _flushBatchSize;

  /// 批处理缓冲：图片记录 + 对齐的元数据（null=无元数据）
  final List<GalleryImageRecord> _pendingImageRecords = [];
  final List<NaiImageMetadata?> _pendingMetadata = [];

  /// 进度通知节流
  DateTime? _lastProgressEmit;
  DateTime? _lastStateEmit;
  static const Duration _progressEmitInterval = Duration(milliseconds: 250);

  // 状态
  bool _isRunning = false;
  bool _shouldCancel = false;

  // 互斥锁，防止并发扫描
  final _scanLock = Lock();

  /// Physical file operations share the scan lock, so a scanner cannot commit
  /// an old path after the file and its native index have been relocated.
  Future<T> withFilesystemMutation<T>(Future<T> Function() action) =>
      _scanLock.synchronized(action);

  /// Index only event paths under the same lock used by native file operations.
  /// Missing paths in this batch provide rename candidates; unrelated files and
  /// the scan progress state are untouched.
  Future<GalleryFileIndexUpdate> indexChangedPaths(
    List<String> paths, {
    Map<String, String> directoryMoves = const {},
  }) => _scanLock.synchronized(() async {
    final result = GalleryFileIndexUpdate();
    for (final move in directoryMoves.entries) {
      await GalleryDeletePoolStore.relocateDirectoryWithIndex(
        relocateIndex: (oldRoot, newRoot, aliases) => _dataSource
            .relocateDirectoryRecords(oldRoot, newRoot, aliases: aliases),
        oldRoot: move.key,
        newRoot: move.value,
      );
    }
    final records = await _dataSource.readImagesForPaths(paths);
    final byPath = {
      for (final record in records) galleryFilePathKey(record.filePath): record,
    };
    final missing = <String, GalleryImageRecord>{};
    for (final path in paths) {
      final stat = await File(path).stat();
      final record = byPath[galleryFilePathKey(path)];
      if (stat.type == FileSystemEntityType.file && record?.isDeleted != true) {
        result.files[path] = stat;
      } else if (record != null && !record.isDeleted) {
        missing[path] = record;
      }
    }
    final pending = <GalleryImageRecord>[];
    final metadata = <NaiImageMetadata?>[];
    for (final entry in result.files.entries) {
      final path = entry.key, stat = entry.value;
      var existing = byPath[galleryFilePathKey(path)];
      if (existing == null) {
        final source = missing.values
            .where(
              (record) =>
                  record.fileSize == stat.size &&
                  record.modifiedAt.millisecondsSinceEpoch ==
                      stat.modified.millisecondsSinceEpoch,
            )
            .firstOrNull;
        if (source != null) {
          await _dataSource.updateFilePath(
            source.id!,
            path,
            newFileName: p.basename(path),
          );
          existing = source.copyWith(filePath: path);
          missing.remove(source.filePath);
          result.changed.addAll([source.filePath, path]);
        }
      }
      if (existing != null &&
          existing.fileSize == stat.size &&
          existing.modifiedAt.millisecondsSinceEpoch ==
              stat.modified.millisecondsSinceEpoch &&
          existing.lastScannedAt != null) {
        continue;
      }
      FileHashCalculator().invalidatePath(path);
      final parsed = await _metadataService.getMetadataForScan(path);
      final preserveImported =
          existing?.metadataStatus == MetadataStatus.imported &&
          parsed?.hasData != true;
      final width = parsed?.width, height = parsed?.height;
      pending.add(
        GalleryImageRecord(
          filePath: path,
          fileName: p.basename(path),
          fileSize: stat.size,
          width: width,
          height: height,
          aspectRatio: _calculateAspectRatio(width, height),
          createdAt: existing?.createdAt ?? stat.modified,
          modifiedAt: stat.modified,
          indexedAt: DateTime.now(),
          dateYmd:
              stat.modified.year * 10000 +
              stat.modified.month * 100 +
              stat.modified.day,
          lastScannedAt: parsed == null ? null : DateTime.now(),
          metadataStatus: preserveImported
              ? MetadataStatus.imported
              : parsed == null
              ? MetadataStatus.failed
              : parsed.hasData
              ? MetadataStatus.success
              : MetadataStatus.none,
          resolutionKey: width != null && height != null
              ? '${width}x$height'
              : null,
          isFavorite: existing?.isFavorite ?? false,
        ),
      );
      metadata.add(preserveImported ? null : parsed);
      result.changed.add(path);
    }
    final ids = await _dataSource.batchUpsertImages(pending);
    await _dataSource.batchUpsertMetadata([
      for (var i = 0; i < ids.length; i++)
        if (metadata[i] != null) MapEntry(ids[i], metadata[i]!),
    ]);
    await _dataSource.batchMarkAsDeleted(missing.keys.toList());
    result.changed.addAll(missing.keys);
    return result;
  });

  // 统计
  final _statsController = StreamController<StreamScanStats>.broadcast();
  final _resultController = StreamController<FileProcessingResult>.broadcast();

  // 缓存
  final _existingMap = <String, ExistingFileCacheEntry>{};

  /// 软删路径键集合（DB is_deleted=1）。
  ///
  /// 删除池的文件仍在盘上，扫描发现它们时不能重新索引——
  /// 否则 batchUpsert 会把 is_deleted 复位成 0，DB 软删失效导致复活。
  final Set<String> _deletedPathKeys = {};

  Stream<StreamScanStats> get statsStream => _statsController.stream;
  Stream<FileProcessingResult> get resultStream => _resultController.stream;

  /// 私有构造函数
  GalleryStreamScanner._internal({
    required GalleryDataSource dataSource,
    int flushBatchSize = 200,
  }) : _dataSource = dataSource,
       _flushBatchSize = flushBatchSize;

  /// @deprecated 使用 [instance] 代替
  ///
  /// 公共构造函数（向后兼容）
  ///
  /// ⚠️ 警告：直接创建实例可能导致并发扫描问题。
  /// 请优先使用 [GalleryStreamScanner.instance(dataSource: dataSource)]
  factory GalleryStreamScanner({
    required GalleryDataSource dataSource,
    int flushBatchSize = 200,
  }) {
    return instance(dataSource: dataSource, flushBatchSize: flushBatchSize);
  }

  /// 开始流式扫描（支持多图库源）
  ///
  /// [rootDirs] 图库源目录列表（主源 + 额外源），依次串行扫描，进度按多源累计
  /// [onFileProcessed] - 每个文件处理完成时的回调
  /// [checkConsistency] - 是否在扫描前检查数据一致性（删除不存在的文件记录）
  /// [retryMissingMetadata] - 是否重新尝试历史上标记为无元数据的文件
  /// [retryFailedMetadata] - 是否重新尝试历史上提取失败的文件
  ///
  /// 使用互斥锁保证同一时间只有一个扫描任务在运行，完成时返回 true。
  Future<bool> startScanning(
    List<Directory> rootDirs, {
    void Function(FileProcessingResult result, StreamScanStats stats)?
    onFileProcessed,
    bool checkConsistency = true,
    bool retryMissingMetadata = false,
    bool retryFailedMetadata = false,
  }) {
    return _scanLock.synchronized(() async {
      if (_isRunning) {
        AppLogger.w(
          '[StreamScan] Scanner already running',
          'GalleryStreamScanner',
        );
        return false;
      }

      if (rootDirs.isEmpty) {
        AppLogger.w(
          '[StreamScan] No root directories to scan',
          'GalleryStreamScanner',
        );
        return false;
      }

      // 【导入先行保护】标签索引导入进行中时拒绝扫描：
      // 导入的记录带 last_scanned_at + size/mtime 签名，扫描走 skip 快进；
      // 若此时扫描会裸解析全部文件，破坏导入先行流程
      if (TagIndexImportService.isImporting) {
        AppLogger.w(
          '[StreamScan] 标签索引导入进行中，跳过本次扫描（导入完成后刷新即可）',
          'GalleryStreamScanner',
        );
        return false;
      }

      _isRunning = true;
      _shouldCancel = false;
      _pendingImageRecords.clear();
      _pendingMetadata.clear();
      _lastProgressEmit = null;
      _lastStateEmit = null;

      AppLogger.i(
        '[StreamScan] Starting stream scan: '
            '${rootDirs.map((d) => d.path).join(' | ')}',
        'GalleryStreamScanner',
      );

      try {
        // 1. 预加载数据库记录（分页读取轻量签名，避免 5 万+ 图库在主线程一次性反序列化）
        final existingMetadataCount = await _preloadExistingRecords();

        final retryPriorityPaths = buildRetryPriorityPaths(
          _existingMap,
          retryMissingMetadata: retryMissingMetadata,
          retryFailedMetadata: retryFailedMetadata,
        );

        // 2. 在后台 Isolate 一次性完成目录遍历（剪枝跳过 .thumbs）、去重与文件 stat，
        //    同时产出磁盘文件全集供一致性检查差集使用，消除重复扫盘和主线程逐文件 stat。
        AppLogger.i(
          '[StreamScan] Discovering files in background isolate...',
          'GalleryStreamScanner',
        );
        final rootPaths = rootDirs
            .map((dir) => dir.path)
            .toList(growable: false);
        final discovery = await _runDiscoverScanFilesInIsolate(
          rootPaths: rootPaths,
          priorityPaths: retryPriorityPaths,
        );
        if (_shouldCancel) {
          return false;
        }
        final diskFileKeys = discovery.diskFileKeys;
        final discoveredFiles = discovery.files;
        final totalFiles = diskFileKeys.length;
        AppLogger.i(
          '[StreamScan] Total files to scan: $totalFiles',
          'GalleryStreamScanner',
        );

        // 3. 【P4】检查数据一致性：删除数据库中不存在于文件系统的记录
        //    改为「磁盘文件全集 − DB 路径集」差集 + 候选逐个 exists 确认，
        //    健康库上零 exists；只处理位于当前已配置图库源内的记录，
        //    源被移除后其记录不受影响
        if (checkConsistency) {
          await _fixDataConsistency(rootDirs, diskFileKeys);
        }

        // 4. 启动扫描状态管理器（使用固定的总文件数）
        // 使用异步版本确保与 ScanStateManager 的状态同步
        final scanStarted = await _stateManager.startScanAsync(
          type: ScanType.incremental,
          rootPath: rootDirs.first.path,
          total: totalFiles, // 【修复】使用固定的总数
          existingInDatabase: _existingMap.length,
          metadataCacheCount: existingMetadataCount,
        );

        if (!scanStarted) {
          AppLogger.w(
            '[StreamScan] Scan start was rejected by ScanStateManager',
            'GalleryStreamScanner',
          );
          return false;
        }

        // 5. 流式处理：复用后台 Isolate 预取的 stat 签名，按帧时间片让出主线程
        var stats = StreamScanStats(totalDiscovered: totalFiles);
        var processedCount = 0;
        var skippedCount = 0; // 【调试】统计跳过的文件数
        final frameSliceWatch = Stopwatch()..start();

        for (final discovered in discoveredFiles) {
          if (_shouldCancel) break;

          // 立即处理这个文件（复用预取 stat，skip 路径零文件系统 I/O）
          final result = await _processSingleFile(
            File(discovered.path),
            stats,
            precomputedSize: discovered.size,
            precomputedModifiedMs: discovered.modifiedMs,
            retryMissingMetadata: retryMissingMetadata,
            retryFailedMetadata: retryFailedMetadata,
          );

          // 更新统计
          processedCount++;
          final isProcessed =
              result.stage == FileProcessingStage.completed ||
              result.stage == FileProcessingStage.error;
          final isSkipped = result.stage == FileProcessingStage.skipped;
          final isError = result.stage == FileProcessingStage.error;

          if (isSkipped) skippedCount++;

          stats = stats.copyWith(
            processed: isProcessed ? stats.processed + 1 : stats.processed,
            skipped: isSkipped ? stats.skipped + 1 : stats.skipped,
            withMetadata: result.metadata != null && result.metadata!.hasData
                ? stats.withMetadata + 1
                : stats.withMetadata,
            failed: isError ? stats.failed + 1 : stats.failed,
            currentFile: p.basename(discovered.path),
            // 【修复】不覆盖 currentStage，保留 _processSingleFile 内部设置的阶段
            progress: totalFiles > 0 ? processedCount / totalFiles : 0.0,
          );

          // 【调试】每100个文件打印一次跳过统计
          if (processedCount % 100 == 0) {
            AppLogger.d(
              '[StreamScan] Progress: $processedCount/$totalFiles, '
                  'skipped: $skippedCount (${(skippedCount / processedCount * 100).toStringAsFixed(1)}%)',
              'GalleryStreamScanner',
            );
          }

          // 发送结果（result 流无监听者，保持逐文件；stats 流节流）
          _resultController.add(result);
          _emitProgress(stats);

          // 回调
          onFileProcessed?.call(result, stats);

          // 更新 ScanStateManager（节流，避免每文件 setState）
          _updateScanState(
            processed: processedCount,
            total: totalFiles,
            currentFile: p.basename(discovered.path),
            phase: _stageToPhase(result.stage),
          );

          // 【批处理】缓冲满一批就事务刷盘，或单帧工作超过 6ms 时让出完整事件循环片
          if (_pendingImageRecords.length >= _flushBatchSize) {
            await _flushBatch();
            await Future.delayed(const Duration(milliseconds: 1));
            frameSliceWatch.reset();
          } else if (frameSliceWatch.elapsedMilliseconds >= 6) {
            await Future.delayed(const Duration(milliseconds: 1));
            frameSliceWatch.reset();
          }
        }

        await _flushBatch();
        if (_shouldCancel) {
          _stateManager.cancelScan();
          return false;
        }

        // 扫描完成：强制最后一次进度通知
        _emitProgress(stats, force: true);
        _updateScanState(
          processed: processedCount,
          total: totalFiles,
          currentFile: '',
          phase: ScanPhase.completed,
          force: true,
        );
        _stateManager.completeScan();
        AppLogger.i(
          '[StreamScan] Scan completed: ${stats.totalDiscovered} discovered, '
              '${stats.processed} processed, ${stats.withMetadata} with metadata, '
              '${stats.skipped} skipped (${(stats.skipped / stats.totalDiscovered * 100).toStringAsFixed(1)}%)',
          'GalleryStreamScanner',
        );
        return true;
      } catch (e, stack) {
        AppLogger.e(
          '[StreamScan] Scan failed',
          e,
          stack,
          'GalleryStreamScanner',
        );
        _stateManager.errorScan(e.toString());
        return false;
      } finally {
        _isRunning = false;
        // 批处理缓冲在异常/取消时丢弃（最多一帧的未落库记录，下次扫描补齐）
        _pendingImageRecords.clear();
        _pendingMetadata.clear();
        // 注意：不要在这里关闭 StreamController，因为它们是广播流
        // 在单例模式下需要保持开放以支持多次扫描
      }
    });
  }

  /// 关闭扫描器并释放资源
  ///
  /// ⚠️ 警告：只有在确定不再使用扫描器时才调用此方法
  /// 单例模式下通常不需要手动关闭
  Future<void> dispose() async {
    await _scanLock.synchronized(() async {
      _shouldCancel = true;
      _isRunning = false;
      if (!_statsController.isClosed) {
        await _statsController.close();
      }
      if (!_resultController.isClosed) {
        await _resultController.close();
      }
    });
  }

  /// 取消扫描
  void cancel() {
    _shouldCancel = true;
    AppLogger.i('[StreamScan] Scan cancelled by user', 'GalleryStreamScanner');
  }

  /// 文件签名到路径的映射（用于检测移动/重命名）
  /// 签名格式: "size:mtime"
  final Map<String, String> _signatureToPath = {};

  /// 路径到文件ID的映射（用于移动检测）
  final Map<String, int> _pathToId = {};
  final Map<String, String> _existingByKey = {};

  /// 预加载现有记录（按主键 id 分页读取轻量签名，避免主线程长帧阻塞）
  Future<int> _preloadExistingRecords() async {
    _existingMap.clear();
    _signatureToPath.clear();
    _pathToId.clear();
    _existingByKey.clear();
    _deletedPathKeys.clear();
    var metadataCount = 0;

    // 软删路径集合：扫描时跳过（文件可能在盘上，但 DB 已标记删除）
    try {
      final deletedPaths = await _dataSource.getDeletedImagePaths();
      _deletedPathKeys
        ..clear()
        ..addAll(deletedPaths.map(galleryFilePathKey));
    } catch (e) {
      AppLogger.w(
        '[StreamScan] Failed to load deleted paths: $e',
        'GalleryStreamScanner',
      );
    }

    const pageSize = 5000;
    var lastId = 0;
    while (true) {
      if (_shouldCancel) break;
      final page = await _dataSource.getScanSignaturesPage(
        afterId: lastId,
        limit: pageSize,
      );
      if (page.isEmpty) break;

      for (final img in page) {
        _existingMap[img.filePath] = (
          img.fileSize,
          img.modifiedAtMs,
          img.id,
          img.metadataStatus,
          img.lastScannedAt,
        );
        _pathToId[img.filePath] = img.id;
        _existingByKey[galleryFilePathKey(img.filePath)] = img.filePath;

        // 建立签名映射（用于检测移动/重命名）
        final signature = '${img.fileSize}:${img.modifiedAtMs}';
        _signatureToPath[signature] = img.filePath;

        // 统计已有元数据的记录
        if (img.metadataStatus == MetadataStatus.success) {
          metadataCount++;
        }
        lastId = img.id;
      }

      if (page.length < pageSize) break;
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }

    AppLogger.i(
      '[StreamScan] Preloaded ${_existingMap.length} existing records, '
          '$metadataCount with metadata',
      'GalleryStreamScanner',
    );
    return metadataCount;
  }

  /// 修复数据一致性
  ///
  /// 以「本次目录遍历产出的磁盘文件全集 − 数据库记录路径集」得到候选，
  /// 仅对候选逐个 [File.exists] 确认（防遍历被权限/深度截断造成误判），
  /// 再批量标删。健康库上候选为空 → 全库 4.9 万条逐一 exists 降为 0 次。
  ///
  /// 检查数据库中所有未删除的记录，如果文件不存在则标记为已删除
  /// 只处理位于当前已配置图库源内的记录——不在任何已配置源下的记录
  /// 一律不动（防止源被移除后记录被清）
  /// 返回被标记为删除的记录数量
  Future<int> _fixDataConsistency(
    List<Directory> rootDirs,
    Set<String> diskFileKeys,
  ) async {
    AppLogger.i(
      '[StreamScan] Checking data consistency...',
      'GalleryStreamScanner',
    );

    final normalizedRootPrefixes = rootDirs
        .map((dir) {
          var key = galleryFilePathKey(dir.path);
          while (key.endsWith('/') || key.endsWith(r'\')) {
            key = key.substring(0, key.length - 1);
          }
          return (exact: key, prefix: '$key${Platform.pathSeparator}');
        })
        .toList(growable: false);

    final orphanedPaths = <String>[];
    var checked = 0;
    final frameSliceWatch = Stopwatch()..start();

    for (final entry in _existingMap.entries) {
      if (_shouldCancel) break;

      final path = entry.key;
      final pathKey = galleryFilePathKey(path);

      // 只检查位于当前已配置源内的记录
      var isWithinRoots = false;
      for (final root in normalizedRootPrefixes) {
        if (pathKey == root.exact || pathKey.startsWith(root.prefix)) {
          isWithinRoots = true;
          break;
        }
      }
      if (!isWithinRoots) {
        AppLogger.d(
          '[StreamScan] Skip orphan check (outside configured roots): $path',
          'GalleryStreamScanner',
        );
        continue;
      }

      // 目录遍历已见到的文件不可能是孤儿（同一库遍历期间文件存在即有效）；
      // 仅对「遍历未见」的少数候选做存在性确认——遍历截断时文件实际仍在
      // 盘上，此处 exists 命中即排除，不误标
      if (!diskFileKeys.contains(pathKey)) {
        final file = File(path);
        if (!await file.exists()) {
          orphanedPaths.add(path);
        }
      }

      checked++;
      if (checked % 2000 == 0 && frameSliceWatch.elapsedMilliseconds >= 6) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        frameSliceWatch.reset();
      }
    }

    if (orphanedPaths.isNotEmpty) {
      await _dataSource.batchMarkAsDeleted(orphanedPaths);
      // 从本地缓存中移除
      for (final path in orphanedPaths) {
        _existingMap.remove(path);
      }
      AppLogger.i(
        '[StreamScan] Marked ${orphanedPaths.length} orphaned records as deleted',
        'GalleryStreamScanner',
      );
    }

    return orphanedPaths.length;
  }

  /// 处理单个文件
  Future<FileProcessingResult> _processSingleFile(
    File file,
    StreamScanStats stats, {
    int? precomputedSize,
    int? precomputedModifiedMs,
    bool retryMissingMetadata = false,
    bool retryFailedMetadata = false,
  }) async {
    final path = file.path;
    final fileName = p.basename(path);

    // 软删文件跳过：文件仍在盘上（删除池），扫描不得重新索引，
    // 否则 upsert 会复位 is_deleted 导致「已删」图复活。
    if (_deletedPathKeys.contains(galleryFilePathKey(path))) {
      _stateManager.incrementSkippedCount(notify: false);
      return FileProcessingResult(
        path: path,
        stage: FileProcessingStage.skipped,
      );
    }

    // 【修复】在 try 外获取 existing，确保 catch 块也能访问；
    // Windows 下通过规范路径键命中仅大小写/分隔符不同的已有记录。
    final pathKey = galleryFilePathKey(path);
    final existingKey = _existingByKey[pathKey];
    final existing =
        _existingMap[path] ??
        (existingKey != null ? _existingMap[existingKey] : null);

    try {
      // 阶段1: 索引检查
      _updateStage(stats, FileProcessingStage.indexing, fileName);

      final int fileSize;
      final int modifiedAtMs;
      if (precomputedSize != null && precomputedModifiedMs != null) {
        fileSize = precomputedSize;
        modifiedAtMs = precomputedModifiedMs;
      } else {
        final stat = await file.stat();
        fileSize = stat.size;
        modifiedAtMs = stat.modified.millisecondsSinceEpoch;
      }

      // 【调试日志】打印缓存命中情况
      if (existing != null) {
        final (_, _, _, metadataStatus, lastScannedAt) = existing;
        AppLogger.d(
          '[StreamScan] Cache hit: $fileName, '
              'status=${metadataStatus.name}, lastScannedAt=$lastScannedAt',
          'GalleryStreamScanner',
        );
      } else {
        AppLogger.d(
          '[StreamScan] Cache miss: $fileName',
          'GalleryStreamScanner',
        );
      }

      // 【新增】检测移动/重命名：检查是否有相同签名（size+mtime）的旧记录
      // 加固防劫持：仅当原路径文件已不存在时，才判定为移动；原文件仍在磁盘则按新文件入库
      final signature = '$fileSize:$modifiedAtMs';
      final movedFromPath = _signatureToPath[signature];
      final bool isMoved =
          movedFromPath != null &&
          movedFromPath != path &&
          !await File(movedFromPath).exists();

      final bool needsUpdate;
      if (existing == null && !isMoved) {
        needsUpdate = true; // 真正的新文件
      } else if (isMoved) {
        needsUpdate = true; // 移动/重命名，需要更新路径
      } else if (existing != null) {
        final (existingSize, existingMtime, _, metadataStatus, lastScannedAt) =
            existing;
        if (fileSize != existingSize || modifiedAtMs != existingMtime) {
          needsUpdate = true; // 文件已变化
        } else if (lastScannedAt == null) {
          needsUpdate = true; // 从未扫描（迁移后的旧数据）
        } else if (metadataStatus == MetadataStatus.none) {
          needsUpdate = retryMissingMetadata;
          AppLogger.d(
            retryMissingMetadata
                ? '[StreamScan] Retry missing metadata: $fileName, '
                      'last scanned at $lastScannedAt'
                : '[StreamScan] Skip re-scan (no metadata): $fileName, '
                      'last scanned at $lastScannedAt',
            'GalleryStreamScanner',
          );
        } else if (metadataStatus == MetadataStatus.failed) {
          needsUpdate = retryFailedMetadata;
          AppLogger.d(
            retryFailedMetadata
                ? '[StreamScan] Retry failed metadata: $fileName, '
                      'last scanned at $lastScannedAt'
                : '[StreamScan] Skip re-scan (failed metadata): $fileName, '
                      'last scanned at $lastScannedAt',
            'GalleryStreamScanner',
          );
        } else {
          needsUpdate = false; // 无需处理
        }
      } else {
        needsUpdate = false;
      }

      if (!needsUpdate) {
        // 【新增】增加跳过计数（通知由外层 _updateScanState 统一 250ms 节流推送）
        _stateManager.incrementSkippedCount(notify: false);
        return FileProcessingResult(
          path: path,
          stage: FileProcessingStage.skipped,
        );
      }

      // 【新增】处理移动/重命名：直接更新路径，不重新提取元数据
      if (isMoved) {
        final oldImageId = _pathToId[movedFromPath];
        // 【修复】检查目标路径是否已存在于数据库中，避免 UNIQUE 约束冲突
        final targetPathExists =
            _existingMap.containsKey(path) ||
            _existingByKey.containsKey(pathKey);
        if (oldImageId != null && !targetPathExists) {
          AppLogger.d(
            '[StreamScan] Detected move/rename: $movedFromPath -> $path',
            'GalleryStreamScanner',
          );

          // 更新文件路径
          await _dataSource.updateFilePath(
            oldImageId,
            path,
            newFileName: fileName,
          );

          // 更新本地缓存
          final oldRecord = _existingMap.remove(movedFromPath);
          _existingByKey.remove(galleryFilePathKey(movedFromPath));
          if (oldRecord != null) {
            _existingMap[path] = (
              fileSize,
              modifiedAtMs,
              oldImageId,
              oldRecord.$4,
              DateTime.now(),
            );
            _existingByKey[pathKey] = path;
          }
          _pathToId.remove(movedFromPath);
          _pathToId[path] = oldImageId;

          // 清除该签名的映射（避免重复匹配）
          _signatureToPath.remove(signature);

          return FileProcessingResult(
            path: path,
            stage: FileProcessingStage.completed,
            isNewFile: false,
            metadataUpdated: false,
          );
        }
      }

      // 阶段2: 提取元数据（仅对真正的新文件或变更文件）
      // 【隔离解析】走 getMetadataForScan：缓存命中快速路径，
      // 未命中交给 Isolate worker 池（读文件 + PNG 解码 + stealth LSB
      // 提取全部在 worker 内），UI isolate 不再被逐像素解码阻塞
      _updateStage(stats, FileProcessingStage.extracting, fileName);
      FileHashCalculator().invalidatePath(path);
      final metadata = await _metadataService.getMetadataForScan(file.path);

      // 阶段3: 缓冲写入（不直接落库，攒满一批由 _flushBatch 事务刷盘）
      _updateStage(stats, FileProcessingStage.caching, fileName);

      final isNewFile = existing == null;
      final preserveImported =
          existing?.$4 == MetadataStatus.imported && metadata?.hasData != true;
      final metadataStatus = preserveImported
          ? MetadataStatus.imported
          : metadata == null
          ? MetadataStatus.failed
          : metadata.hasData
          ? MetadataStatus.success
          : MetadataStatus.none;

      // 入批处理缓冲（image_id 在批量刷盘后回填）
      final modifiedAt = DateTime.fromMillisecondsSinceEpoch(modifiedAtMs);
      _pendingImageRecords.add(
        GalleryImageRecord(
          filePath: path,
          fileName: fileName,
          fileSize: fileSize,
          width: metadata?.width,
          height: metadata?.height,
          aspectRatio: _calculateAspectRatio(metadata?.width, metadata?.height),
          createdAt: modifiedAt,
          modifiedAt: modifiedAt,
          indexedAt: DateTime.now(),
          lastScannedAt: metadata == null ? null : DateTime.now(),
          dateYmd:
              modifiedAt.year * 10000 + modifiedAt.month * 100 + modifiedAt.day,
          resolutionKey: metadata?.width != null && metadata?.height != null
              ? '${metadata!.width}x${metadata.height}'
              : null,
          metadataStatus: metadataStatus,
        ),
      );
      _pendingMetadata.add(preserveImported ? null : metadata);

      // 阶段4: 完成（DB 与内存缓存的落库/回填在 _flushBatch 中完成）
      return FileProcessingResult(
        path: path,
        stage: FileProcessingStage.completed,
        metadata: metadata,
        isNewFile: isNewFile,
        metadataUpdated: metadata != null && metadata.hasData,
      );
    } catch (e) {
      AppLogger.w(
        '[StreamScan] Error processing $fileName: $e',
        'GalleryStreamScanner',
      );

      // 【修复】增加失败计数（通知由外层 _updateScanState 节流推送）
      _stateManager.incrementFailedCount(notify: false);

      // 【修复】即使处理失败，也更新缓存标记为已扫描
      // 避免每次扫描都重复处理有问题的文件
      if (existing != null) {
        final (existingSize, existingMtime, existingId, _, _) = existing;
        _existingMap[path] = (
          existingSize,
          existingMtime,
          existingId,
          MetadataStatus.failed,
          DateTime.now(), // 标记为已扫描，即使失败
        );
      }

      return FileProcessingResult(
        path: path,
        stage: FileProcessingStage.error,
        error: e.toString(),
      );
    }
  }

  /// 更新当前阶段
  ///
  /// 【重要】同时更新 _statsController 和 ScanStateManager，
  /// 确保 UI 能实时看到阶段变化（走 250ms 节流，避免高频 setState）
  void _updateStage(
    StreamScanStats stats,
    FileProcessingStage stage,
    String fileName,
  ) {
    _emitProgress(stats.copyWith(currentStage: stage, currentFile: fileName));

    _updateScanState(currentFile: fileName, phase: _stageToPhase(stage));
  }

  /// 批量刷盘：图片记录 + 元数据 + FTS 一次事务落库（分批 500 条内层）
  ///
  /// 返回的 image_id 顺序与 [_pendingImageRecords] 对齐，
  /// 用于回填 [_existingMap]/[_pathToId]（下次扫描 skip 判定的基础）。
  Future<void> _flushBatch() async {
    if (_pendingImageRecords.isEmpty) return;

    final records = List<GalleryImageRecord>.of(_pendingImageRecords);
    final metadataList = List<NaiImageMetadata?>.of(_pendingMetadata);
    _pendingImageRecords.clear();
    _pendingMetadata.clear();

    final ids = await _dataSource.batchUpsertImages(records);

    // 元数据批量写入（image_id 在刷盘后回填）
    final metadataEntries = <MapEntry<int, NaiImageMetadata>>[];
    final metadataPaths = <String>[];
    for (var i = 0; i < records.length; i++) {
      final metadata = metadataList[i];
      if (metadata != null) {
        metadataEntries.add(MapEntry(ids[i], metadata));
        metadataPaths.add(records[i].filePath);
      }
    }
    if (metadataEntries.isNotEmpty) {
      await _dataSource.batchUpsertMetadata(metadataEntries);
      for (var i = 0; i < metadataEntries.length; i++) {
        if (!metadataEntries[i].value.hasData) continue;
        await _metadataService.cacheMetadata(
          metadataPaths[i],
          metadataEntries[i].value,
        );
        _stateManager.incrementMetadataCacheCount(notify: false);
      }
    }

    // 回填内存缓存（lastScannedAt 确保下次扫描跳过已处理文件）
    for (var i = 0; i < records.length; i++) {
      final record = records[i];
      final id = ids[i];
      _existingMap[record.filePath] = (
        record.fileSize,
        record.modifiedAt.millisecondsSinceEpoch,
        id,
        record.metadataStatus,
        record.lastScannedAt,
      );
      _pathToId[record.filePath] = id;
    }

    AppLogger.d(
      '[StreamScan] Flushed batch: ${records.length} records, '
          '${metadataEntries.length} metadata',
      'GalleryStreamScanner',
    );
  }

  /// 进度通知节流（≥250ms 一次；[force] 时强制发送）
  void _emitProgress(StreamScanStats stats, {bool force = false}) {
    if (!force && _lastProgressEmit != null) {
      final elapsed = DateTime.now().difference(_lastProgressEmit!);
      if (elapsed < _progressEmitInterval) return;
    }
    _lastProgressEmit = DateTime.now();
    _statsController.add(stats);
  }

  /// ScanStateManager 进度节流（同上，避免每文件触发 UI setState）
  void _updateScanState({
    int? processed,
    int? total,
    String? currentFile,
    ScanPhase? phase,
    bool force = false,
  }) {
    if (!force && _lastStateEmit != null) {
      final elapsed = DateTime.now().difference(_lastStateEmit!);
      if (elapsed < _progressEmitInterval) return;
    }
    _lastStateEmit = DateTime.now();
    _stateManager.updateProgress(
      processed: processed,
      total: total,
      currentFile: currentFile,
      phase: phase,
    );
  }

  /// 计算宽高比
  double? _calculateAspectRatio(int? width, int? height) {
    if (width != null && height != null && height > 0) {
      return width / height;
    }
    return null;
  }

  /// 转换阶段到 ScanPhase
  ScanPhase _stageToPhase(FileProcessingStage stage) {
    switch (stage) {
      case FileProcessingStage.discovered:
      case FileProcessingStage.indexing:
        return ScanPhase.scanning;
      case FileProcessingStage.extracting:
        return ScanPhase.parsing;
      case FileProcessingStage.caching:
        return ScanPhase.indexing;
      case FileProcessingStage.completed:
      case FileProcessingStage.skipped:
        return ScanPhase.completed;
      case FileProcessingStage.error:
        return ScanPhase.idle;
    }
  }
}

typedef _DiscoveredScanFile = ({String path, int size, int modifiedMs});

Future<({List<_DiscoveredScanFile> files, Set<String> diskFileKeys})>
_runDiscoverScanFilesInIsolate({
  required List<String> rootPaths,
  required List<String> priorityPaths,
}) {
  return Isolate.run(
    () => _discoverScanFilesWorker(
      rootPaths: rootPaths,
      priorityPaths: priorityPaths,
    ),
  );
}

({List<_DiscoveredScanFile> files, Set<String> diskFileKeys})
_discoverScanFilesWorker({
  required List<String> rootPaths,
  required List<String> priorityPaths,
}) {
  final files = <_DiscoveredScanFile>[];
  final emittedKeys = <String>{};
  final diskFileKeys = <String>{};

  for (final path in priorityPaths) {
    if (!isGalleryIndexableImage(path)) continue;
    final file = File(path);
    try {
      final stat = file.statSync();
      if (stat.type != FileSystemEntityType.file) continue;
      final key = galleryFilePathKey(path);
      if (emittedKeys.add(key)) {
        files.add((
          path: path,
          size: stat.size,
          modifiedMs: stat.modified.millisecondsSinceEpoch,
        ));
      }
    } catch (_) {
      // 忽略无法访问的文件
    }
  }

  for (final rootPath in rootPaths) {
    final rootDir = Directory(rootPath);
    if (!rootDir.existsSync()) continue;

    final dirsToVisit = <Directory>[rootDir];
    while (dirsToVisit.isNotEmpty) {
      final current = dirsToVisit.removeLast();
      List<FileSystemEntity> entries;
      try {
        entries = current.listSync(recursive: false, followLinks: false);
      } catch (_) {
        continue;
      }

      for (final entity in entries) {
        if (entity is Directory) {
          if (p.basename(entity.path) == '.thumbs') continue;
          dirsToVisit.add(entity);
        } else if (entity is File && isGalleryIndexableImage(entity.path)) {
          final key = galleryFilePathKey(entity.path);
          diskFileKeys.add(key);
          if (!emittedKeys.add(key)) continue;
          try {
            final stat = entity.statSync();
            if (stat.type != FileSystemEntityType.file) continue;
            files.add((
              path: entity.path,
              size: stat.size,
              modifiedMs: stat.modified.millisecondsSinceEpoch,
            ));
          } catch (_) {
            // 忽略无法访问的文件
          }
        }
      }
    }
  }

  return (files: files, diskFileKeys: diskFileKeys);
}

List<String> buildRetryPriorityPaths(
  Map<String, ExistingFileCacheEntry> existingMap, {
  required bool retryMissingMetadata,
  required bool retryFailedMetadata,
}) {
  final candidates =
      existingMap.entries.where((entry) {
        final status = entry.value.$4;
        return (retryMissingMetadata && status == MetadataStatus.none) ||
            (retryFailedMetadata && status == MetadataStatus.failed);
      }).toList()..sort((a, b) {
        final aScannedAt = a.value.$5;
        final bScannedAt = b.value.$5;

        if (aScannedAt == null && bScannedAt == null) {
          return a.key.compareTo(b.key);
        }
        if (aScannedAt == null) return -1;
        if (bScannedAt == null) return 1;

        final compare = aScannedAt.compareTo(bScannedAt);
        if (compare != 0) {
          return compare;
        }

        return a.key.compareTo(b.key);
      });

  return candidates.map((entry) => entry.key).toList(growable: false);
}
