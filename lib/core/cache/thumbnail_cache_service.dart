import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../utils/app_logger.dart';
import '../utils/gallery_path_utils.dart';
import '../utils/isolate_pool.dart';

part 'thumbnail_cache_service.g.dart';

/// 缩略图尺寸类型
enum ThumbnailSize {
  /// 微型缩略图（列表预览）
  micro(80, 100),

  /// 小型缩略图（网格视图）
  small(180, 220),

  /// 中型缩略图（详情预览）
  medium(360, 440),

  /// 大型缩略图（全屏预览）
  large(720, 880);

  final int width;
  final int height;

  const ThumbnailSize(this.width, this.height);

  /// 获取尺寸标识符
  String get identifier => name;

  /// 获取文件后缀
  String get fileSuffix => '.$name';
}

/// 本地画廊缩略图质量档位。
enum GalleryThumbnailQuality { sd, hd }

/// 缩略图生成任务的不可变完整键。
class ThumbnailTaskKey {
  final String originalPath;
  final ThumbnailSize size;

  const ThumbnailTaskKey(this.originalPath, this.size);

  @override
  bool operator ==(Object other) {
    return other is ThumbnailTaskKey &&
        other.originalPath == originalPath &&
        other.size == size;
  }

  @override
  int get hashCode => Object.hash(originalPath, size);
}

/// 按显示尺寸挑选缩略图档位（纯函数，可单测）。
///
/// 物理需求宽度 = 逻辑卡片宽 × 设备像素比（DPR），
/// 选「宽度 ≥ 需求」的最小档：≤180 物理像素 → small，≤360 → medium，否则 large。
/// 宽屏少列大图自动走 medium/large（按需懒生成新缓存，旧小档留盘无害），
/// 窄列多列仍走 small 省资源。
ThumbnailSize pickThumbnailSize(
  double logicalCardWidth,
  double devicePixelRatio,
) {
  final physicalWidth = logicalCardWidth * devicePixelRatio;
  if (physicalWidth <= ThumbnailSize.small.width) {
    return ThumbnailSize.small;
  }
  if (physicalWidth <= ThumbnailSize.medium.width) {
    return ThumbnailSize.medium;
  }
  return ThumbnailSize.large;
}

// Match the generator's fit-inside sizing and integer rounding.
({int width, int height}) _fittedThumbnailSize(
  ThumbnailSize tier,
  double aspect,
) => aspect > tier.width / tier.height
    ? (width: tier.width, height: (tier.width / aspect).round())
    : (width: (tier.height * aspect).round(), height: tier.height);

/// Choose by the fitted thumbnail's pixels, not the enclosing tier's width.
/// All local-gallery layouts (including prefetch) share the same cover rule.
ThumbnailSize resolveThumbnailTier(
  double columnWidth,
  double devicePixelRatio,
  GalleryThumbnailQuality quality, {
  double? cardHeight,
  double? imageAspect,
}) {
  if (quality == GalleryThumbnailQuality.sd) return ThumbnailSize.small;
  if (cardHeight == null ||
      imageAspect == null ||
      imageAspect <= 0 ||
      !imageAspect.isFinite) {
    return pickThumbnailSize(columnWidth, devicePixelRatio);
  }
  final requiredWidth =
      math.max(columnWidth, cardHeight * imageAspect) * devicePixelRatio * 1.5;
  for (final tier in [ThumbnailSize.small, ThumbnailSize.medium]) {
    final fitted = _fittedThumbnailSize(tier, imageAspect);
    if (fitted.width >= requiredWidth &&
        fitted.height >= requiredWidth / imageAspect) {
      return tier;
    }
  }
  return ThumbnailSize.large;
}

/// Decode only one axis: specifying both axes can distort cover-cropped images.
/// Never upscale a tier in the decoder; large remains the memory ceiling.
({int? width, int? height}) thumbnailCoverDecodeSize({
  required double cardWidth,
  required double cardHeight,
  required double imageAspect,
  required double devicePixelRatio,
  required GalleryThumbnailQuality quality,
  required ThumbnailSize tier,
}) {
  final multiplier = quality == GalleryThumbnailQuality.hd ? 1.5 : 1.0;
  if (imageAspect <= 0 ||
      !imageAspect.isFinite ||
      cardWidth <= 0 ||
      !cardWidth.isFinite ||
      cardHeight <= 0 ||
      !cardHeight.isFinite ||
      devicePixelRatio <= 0 ||
      !devicePixelRatio.isFinite) {
    return (width: null, height: null);
  }
  if (imageAspect <= cardWidth / cardHeight) {
    final fitted = _fittedThumbnailSize(tier, imageAspect).width;
    return (
      width: math.max(
        1,
        math.min(fitted, (cardWidth * devicePixelRatio * multiplier).ceil()),
      ),
      height: null,
    );
  }
  final fitted = _fittedThumbnailSize(tier, imageAspect).height;
  return (
    width: null,
    height: math.max(
      1,
      math.min(fitted, (cardHeight * devicePixelRatio * multiplier).ceil()),
    ),
  );
}

/// 将封面解码尺寸统一按宽度单轴并按 [step] 像素向上对齐（封顶到当前档位实际拟合宽），
/// 既保证 `BoxFit.cover` 双轴清晰不拉伸，也消除浮点宽高比微差导致的宽/高轴切换，
/// 让同一张图在主行封面与展开抽屉略有宽差时仍可直接命中 Flutter `ImageCache`。
({int? width, int? height}) thumbnailCoverCacheDecodeSize({
  required double cardWidth,
  required double cardHeight,
  required double imageAspect,
  required double devicePixelRatio,
  required GalleryThumbnailQuality quality,
  required ThumbnailSize tier,
  int step = 64,
}) {
  if (imageAspect <= 0 ||
      !imageAspect.isFinite ||
      cardWidth <= 0 ||
      !cardWidth.isFinite ||
      cardHeight <= 0 ||
      !cardHeight.isFinite ||
      devicePixelRatio <= 0 ||
      !devicePixelRatio.isFinite) {
    return (width: null, height: null);
  }
  final multiplier = quality == GalleryThumbnailQuality.hd ? 1.5 : 1.0;
  final fittedWidth = _fittedThumbnailSize(tier, imageAspect).width;
  final rawWidth =
      (math.max(cardWidth, cardHeight * imageAspect) *
              devicePixelRatio *
              multiplier)
          .ceil();
  final bucket = step > 1 ? ((rawWidth + step - 1) ~/ step) * step : rawWidth;
  return (width: math.max(1, math.min(fittedWidth, bucket)), height: null);
}

/// 缩略图信息
class ThumbnailInfo {
  final String path;
  final int width;
  final int height;
  final DateTime createdAt;
  final ThumbnailSize size;
  DateTime lastAccessedAt;
  int accessCount;
  bool isVisible;
  int visibilityPriority;

  ThumbnailInfo({
    required this.path,
    required this.width,
    required this.height,
    required this.createdAt,
    required this.size,
    DateTime? lastAccessedAt,
    this.accessCount = 1,
    this.isVisible = false,
    this.visibilityPriority = 5,
  }) : lastAccessedAt = lastAccessedAt ?? createdAt;

  /// 记录访问
  void recordAccess() {
    accessCount++;
    lastAccessedAt = DateTime.now();
  }

  /// 更新可见性
  void updateVisibility(bool visible, {int priority = 5}) {
    isVisible = visible;
    visibilityPriority = visible ? priority : 10;
  }

  /// 转换为 JSON（用于持久化）
  Map<String, dynamic> toJson() => {
    'path': path,
    'width': width,
    'height': height,
    'createdAt': createdAt.toIso8601String(),
    'size': size.name,
    'lastAccessedAt': lastAccessedAt.toIso8601String(),
    'accessCount': accessCount,
    'isVisible': isVisible,
    'visibilityPriority': visibilityPriority,
  };

  /// 从 JSON 创建
  factory ThumbnailInfo.fromJson(Map<String, dynamic> json) {
    return ThumbnailInfo(
      path: json['path'] as String,
      width: json['width'] as int,
      height: json['height'] as int,
      createdAt: DateTime.parse(json['createdAt'] as String),
      size: ThumbnailSize.values.firstWhere(
        (s) => s.name == (json['size'] as String? ?? 'small'),
        orElse: () => ThumbnailSize.small,
      ),
      lastAccessedAt: json['lastAccessedAt'] != null
          ? DateTime.parse(json['lastAccessedAt'] as String)
          : null,
      accessCount: json['accessCount'] as int? ?? 1,
      isVisible: json['isVisible'] as bool? ?? false,
      visibilityPriority: json['visibilityPriority'] as int? ?? 5,
    );
  }
}

/// LRU 淘汰结果
class ThumbnailEvictionResult {
  /// 被淘汰的文件数量
  final int evictedCount;

  /// 释放的字节数
  final int evictedBytes;

  const ThumbnailEvictionResult({
    required this.evictedCount,
    required this.evictedBytes,
  });

  /// 无淘汰（未超限或无可删文件）
  static const ThumbnailEvictionResult empty = ThumbnailEvictionResult(
    evictedCount: 0,
    evictedBytes: 0,
  );
}

/// 缩略图缓存服务
///
/// 负责缩略图的生成、缓存和检索
///
/// 特性：
/// - 磁盘缓存缩略图，避免重复解码原始大图
/// - 支持多尺寸缩略图（micro/small/medium/large）
/// - 使用 LRU + 可见性优先级队列管理缓存
/// - 异步生成缩略图，不阻塞 UI
/// - 与原图保持相同目录结构，存储在.thumbs子目录下
/// - 防止重复初始化，确保全局状态一致性
/// - 优化的并发控制
class ThumbnailCacheService {
  static ThumbnailCacheService? _instance;
  static bool _initialized = false;

  static ThumbnailCacheService get instance {
    _instance ??= ThumbnailCacheService._internal();
    return _instance!;
  }

  ThumbnailCacheService._internal();

  /// 初始化任务缓存，防止重复初始化和轮询等待。
  Future<void>? _initFuture;

  /// 默认缩略图尺寸
  static const ThumbnailSize defaultSize = ThumbnailSize.small;

  /// 缩略图质量 (JPEG)
  static const int jpegQuality = 85;

  /// 缩略图子目录名称
  static const String thumbsDirName = '.thumbs';

  // 旧缓存可能在文件名和时间均匹配时仍返回错图。
  @visibleForTesting
  static const cacheVersionDirName = 'v2';

  /// 缩略图文件扩展名
  static const String thumbnailExt = '.thumb.jpg';

  /// 最大并发生成数
  static const int maxConcurrentGenerations = 3;

  /// 正在生成的缩略图任务集合
  final Set<ThumbnailTaskKey> _generatingThumbnails = {};

  /// 等待缩略图生成的 Completer Map（任务键 -> Completer）
  final Map<ThumbnailTaskKey, Completer<String?>> _generationCompleters = {};

  /// 缩略图生成队列（按优先级排序）
  final List<_ThumbnailTask> _taskQueue = [];

  /// 画廊根目录列表（主源 + 额外图库源，用于路径遍历验证）
  List<String> _rootPaths = const [];

  /// 最大队列长度限制
  static const int maxQueueSize = 200;

  /// 当前正在进行的生成任务数
  int _activeGenerationCount = 0;

  /// 统计信息
  final _ThumbnailStats _stats = _ThumbnailStats();

  /// 最近失败记录，避免同一任务在短时间内疯狂重试。
  final Map<ThumbnailTaskKey, DateTime> _recentFailureTimes = {};
  Duration _failureRetryCooldown = const Duration(seconds: 10);

  /// 缓存限制配置
  ///
  /// 全部图库根共享容量与文件数上限，清理回收到两项的 80%。
  static const int defaultMaxCacheSizeMB = 20 * 1024;
  static const int defaultMaxFileCount = 20 * 25000;

  @visibleForTesting
  ({int maxSizeMB, int maxFiles}) get cacheLimits =>
      (maxSizeMB: _maxCacheSizeMB, maxFiles: _maxFileCount);

  /// LRU 追踪：缩略图路径 -> 最后访问时间
  final Map<String, DateTime> _lastAccessTimes = {};

  /// 已核验缩略图路径内存热点缓存：(原图归一化路径, 档位) -> (缩略图路径, 原图大小, 原图修改时间戳)。
  /// 避免卡片重新挂载（如展开堆叠/快速回滚）时每张图再走 2~3 次磁盘 stat 导致首帧灰块。
  static const int _maxVerifiedPathEntries = 24000;
  final LinkedHashMap<
    (String, ThumbnailSize),
    ({String thumbPath, int originalSize, int originalModifiedUs})
  >
  _verifiedPaths = LinkedHashMap();

  static const String _sourceVersionPrefix = 'WOFV1:';
  static const List<int> _sourceVersionPrefixBytes = [
    0x57, // W
    0x4F, // O
    0x46, // F
    0x56, // V
    0x31, // 1
    0x3A, // :
  ];

  static bool _matchesVersionPrefix(List<int> bytes) {
    if (bytes.isEmpty) return false;
    final checkLen = math.min(bytes.length, _sourceVersionPrefixBytes.length);
    for (var i = 0; i < checkLen; i++) {
      if (bytes[i] != _sourceVersionPrefixBytes[i]) return false;
    }
    return true;
  }

  static String _sourceVersionTag(FileStat original) =>
      '$_sourceVersionPrefix${original.size}:${original.modified.microsecondsSinceEpoch}';

  /// 将源图版本写入 JPEG COM 段（FF FE），零额外 sidecar 文件，兼容现有 LRU 与清理逻辑。
  static Uint8List _embedSourceVersionInJpeg(
    Uint8List jpegBytes,
    String versionTag,
  ) {
    if (jpegBytes.length < 4 || jpegBytes[0] != 0xFF || jpegBytes[1] != 0xD8) {
      return jpegBytes;
    }
    final payload = utf8.encode(versionTag);
    final segmentLength = payload.length + 2;
    if (segmentLength > 0xFFFF) return jpegBytes;
    final out = Uint8List(jpegBytes.length + 4 + payload.length);
    out[0] = 0xFF;
    out[1] = 0xD8;
    out[2] = 0xFF;
    out[3] = 0xFE;
    out[4] = (segmentLength >> 8) & 0xFF;
    out[5] = segmentLength & 0xFF;
    out.setRange(6, 6 + payload.length, payload);
    out.setRange(6 + payload.length, out.length, jpegBytes, 2);
    return out;
  }

  static Future<String?> _readSourceVersionFromJpeg(File file) async {
    RandomAccessFile? raf;
    try {
      raf = await file.open();
      final header = await raf.read(128);
      return _parseSourceVersionFromHeader(header);
    } on FileSystemException {
      return null;
    } finally {
      await raf?.close();
    }
  }

  static String? _readSourceVersionFromJpegSync(File file) {
    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      final header = raf.readSync(128);
      return _parseSourceVersionFromHeader(header);
    } on FileSystemException {
      return null;
    } finally {
      raf?.closeSync();
    }
  }

  static String? _parseSourceVersionFromHeader(List<int> header) {
    if (header.length < 6 ||
        header[0] != 0xFF ||
        header[1] != 0xD8 ||
        header[2] != 0xFF ||
        header[3] != 0xFE) {
      return null;
    }
    final segmentLength = (header[4] << 8) | header[5];
    final payloadLength = segmentLength - 2;
    if (payloadLength <= 0 || header.length < 6 + payloadLength) {
      // 已写入 WOFV1 标记但长度损坏或被截断时返回空串，触发失效而非回落旧 mtime 规则。
      return _matchesVersionPrefix(header.sublist(6)) ? '' : null;
    }
    try {
      final tag = utf8.decode(header.sublist(6, 6 + payloadLength));
      return tag.startsWith(_sourceVersionPrefix) ? tag : null;
    } on FormatException {
      return _matchesVersionPrefix(header.sublist(6, 6 + payloadLength))
          ? ''
          : null;
    }
  }

  /// 同步查询已核验的缩略图磁盘路径（零磁盘 IO；未核验或原图版本变化后返回 null）。
  String? peekVerifiedThumbnailPath(
    String originalPath, {
    ThumbnailSize size = defaultSize,
    DateTime? originalModifiedAt,
    int? originalSize,
  }) {
    final key = (galleryFilePathKey(originalPath), size);
    final entry = _verifiedPaths[key];
    if (entry == null) return null;
    if (originalModifiedAt != null &&
        originalModifiedAt.microsecondsSinceEpoch != entry.originalModifiedUs) {
      return null;
    }
    if (originalSize != null && originalSize != entry.originalSize) {
      return null;
    }
    return entry.thumbPath;
  }

  void _recordVerifiedThumbnail(
    String originalPath,
    ThumbnailSize size,
    String thumbPath,
    int originalSize,
    int originalModifiedUs,
  ) {
    final key = (galleryFilePathKey(originalPath), size);
    _verifiedPaths.remove(key);
    _verifiedPaths[key] = (
      thumbPath: thumbPath,
      originalSize: originalSize,
      originalModifiedUs: originalModifiedUs,
    );
    while (_verifiedPaths.length > _maxVerifiedPathEntries) {
      _verifiedPaths.remove(_verifiedPaths.keys.first);
    }
  }

  /// 外部或加载失败时主动失效内存路径缓存（下一次加载将重新核验磁盘）。
  void invalidateVerifiedPath(String originalPath, {ThumbnailSize? size}) =>
      _invalidateVerifiedThumbnail(originalPath, size: size);

  void _invalidateVerifiedThumbnail(
    String originalPath, {
    ThumbnailSize? size,
  }) {
    final pathKey = galleryFilePathKey(originalPath);
    if (size != null) {
      _verifiedPaths.remove((pathKey, size));
    } else {
      for (final s in ThumbnailSize.values) {
        _verifiedPaths.remove((pathKey, s));
      }
    }
  }

  /// 可见性追踪：缩略图路径 -> 可见性信息
  final Map<String, _VisibilityInfo> _visibilityInfo = {};

  /// 缓存大小限制（MB）
  int _maxCacheSizeMB = defaultMaxCacheSizeMB;

  /// 最大文件数限制
  int _maxFileCount = defaultMaxFileCount;

  /// 初始化完成标志
  bool get isInitialized => _initialized;

  /// 初始化服务
  ///
  /// 线程安全，防止重复初始化
  Future<void> init() {
    if (_initialized) return Future.value();
    return _initFuture ??= _runInit();
  }

  Future<void> _runInit() async {
    try {
      // 清理任何残留状态
      _cleanupStaleState();

      _initialized = true;
    } finally {
      _initFuture = null;
    }
  }

  /// 清理残留状态
  void _cleanupStaleState() {
    _generatingThumbnails.clear();
    _generationCompleters.clear();
    _taskQueue.clear();
    _activeGenerationCount = 0;
    _verifiedPaths.clear();
  }

  /// 设置根目录路径集合（主源 + 额外图库源，用于路径遍历验证）
  void setRootPaths(List<String> rootPaths) {
    _rootPaths = rootPaths;
  }

  /// 设置缓存限制
  ///
  /// [maxSizeMB] 最大缓存大小（MB）
  /// [maxFiles] 最大文件数量
  void setCacheLimits({int? maxSizeMB, int? maxFiles}) {
    if (maxSizeMB != null && maxSizeMB > 0) {
      _maxCacheSizeMB = maxSizeMB;
    }
    if (maxFiles != null && maxFiles > 0) {
      _maxFileCount = maxFiles;
    }
    AppLogger.d(
      'Cache limits updated: maxSize=${_maxCacheSizeMB}MB, maxFiles=$_maxFileCount',
      'ThumbnailCache',
    );
  }

  /// 获取缩略图路径
  ///
  /// 如果缩略图已存在，直接返回路径
  /// 如果不存在，返回 null，需要调用 generateThumbnail 生成
  ///
  /// [originalPath] 原始图片路径
  /// [size] 缩略图尺寸（默认 small）
  ///
  /// 注意：此方法使用异步文件检查，不会阻塞 UI 线程
  Future<String?> getThumbnailPath(
    String originalPath, {
    ThumbnailSize size = defaultSize,
  }) async {
    final thumbnailPath = _getThumbnailPath(originalPath, size: size);
    final file = File(thumbnailPath);

    final cachedStat = await file.stat();
    if (cachedStat.type == FileSystemEntityType.file) {
      final originalStat = await File(originalPath).stat();
      if (_isCurrentThumbnail(
        cachedStat,
        originalStat,
        persistedVersion: await _readSourceVersionFromJpeg(file),
      )) {
        _stats.recordHit();
        // 记录访问时间用于 LRU
        _lastAccessTimes[galleryFilePathKey(thumbnailPath)] = DateTime.now();
        _recordVerifiedThumbnail(
          originalPath,
          size,
          thumbnailPath,
          originalStat.size,
          originalStat.modified.microsecondsSinceEpoch,
        );
        // AppLogger.d('Thumbnail cache HIT: $thumbnailPath', 'ThumbnailCache');
        return thumbnailPath;
      }
    }

    _invalidateVerifiedThumbnail(originalPath, size: size);
    _stats.recordMiss();
    // AppLogger.d('Thumbnail cache MISS: $originalPath', 'ThumbnailCache');
    return null;
  }

  /// 同步获取缩略图路径（仅用于已知缓存存在的情况）
  ///
  /// 警告：此方法使用同步文件检查，在主线程频繁调用可能阻塞 UI。
  /// 推荐使用异步版本的 [getThumbnailPath]。
  String? getThumbnailPathSync(
    String originalPath, {
    ThumbnailSize size = defaultSize,
  }) {
    final thumbnailPath = _getThumbnailPath(originalPath, size: size);
    final file = File(thumbnailPath);

    final cachedStat = file.statSync();
    if (cachedStat.type == FileSystemEntityType.file) {
      final originalStat = File(originalPath).statSync();
      if (_isCurrentThumbnail(
        cachedStat,
        originalStat,
        persistedVersion: _readSourceVersionFromJpegSync(file),
      )) {
        _stats.recordHit();
        _lastAccessTimes[galleryFilePathKey(thumbnailPath)] = DateTime.now();
        _recordVerifiedThumbnail(
          originalPath,
          size,
          thumbnailPath,
          originalStat.size,
          originalStat.modified.microsecondsSinceEpoch,
        );
        return thumbnailPath;
      }
    }

    _invalidateVerifiedThumbnail(originalPath, size: size);
    _stats.recordMiss();
    return null;
  }

  static bool _isCurrentThumbnail(
    FileStat cached,
    FileStat original, {
    String? persistedVersion,
  }) {
    if (original.type != FileSystemEntityType.file) return false;
    // 新版缩略图均带 WOFV1:size:modifiedUs 标记，按源图版本精确相等判断，
    // 防止同路径旧时间戳覆盖（含回拨 mtime）命中旧缓存；损坏标记（''）直接失效。
    if (persistedVersion != null) {
      return persistedVersion == _sourceVersionTag(original);
    }
    // 兼容升级前遗留的无标记 v2 磁盘缓存，避免升级后全库缓存失效与悬浮预热闪灰。
    return !original.modified.isAfter(cached.modified);
  }

  /// 异步获取或生成缩略图
  ///
  /// 如果缩略图已存在，直接返回路径
  /// 如果不存在，异步生成缩略图并返回路径
  ///
  /// [originalPath] 原始图片路径
  /// [size] 缩略图尺寸（默认 small）
  /// [priority] 生成优先级（数字越小优先级越高，默认 5）
  Future<String?> getOrGenerateThumbnail(
    String originalPath, {
    ThumbnailSize size = defaultSize,
    int priority = 5,
  }) async {
    if (_isInFailureCooldown(originalPath, size: size)) {
      return null;
    }

    // 首先检查缓存
    final existingPath = await getThumbnailPath(originalPath, size: size);
    if (existingPath != null) {
      return existingPath;
    }

    // 检查文件是否存在
    final originalFile = File(originalPath);
    if (!await originalFile.exists()) {
      AppLogger.w('Original file not found: $originalPath', 'ThumbnailCache');
      return null;
    }

    // 生成缩略图
    return generateThumbnail(originalPath, size: size, priority: priority);
  }

  /// 生成缩略图
  ///
  /// [originalPath] 原始图片路径
  /// [size] 缩略图尺寸（默认 small）
  /// [priority] 生成优先级（数字越小优先级越高，默认 5）
  /// 返回生成的缩略图路径，失败返回 null
  Future<String?> generateThumbnail(
    String originalPath, {
    ThumbnailSize size = defaultSize,
    int priority = 5,
  }) async {
    // 【修复】防止为缩略图生成缩略图
    if (originalPath.contains('.thumb.') ||
        originalPath.contains(
          '${Platform.pathSeparator}.thumbs${Platform.pathSeparator}',
        )) {
      // AppLogger.w('Refusing to generate thumbnail for thumbnail: $originalPath', 'ThumbnailCache');
      return null;
    }

    if (_isInFailureCooldown(originalPath, size: size)) {
      return null;
    }

    final key = ThumbnailTaskKey(originalPath, size);

    // 检查是否已在生成中或排队中
    if (_generationCompleters.containsKey(key)) {
      // AppLogger.d('Thumbnail generation already in progress: $originalPath', 'ThumbnailCache');
      // 等待生成完成
      return _waitForGeneration(key);
    }

    // 检查是否已存在（可能在等待期间其他任务已生成）
    final cached = await getThumbnailPath(originalPath, size: size);
    if (cached != null) return cached;

    // 文件检查期间可能已有另一个请求登记了本任务。
    if (_generationCompleters.containsKey(key)) return _waitForGeneration(key);

    // 如果并发数已达上限，加入队列
    if (_activeGenerationCount >= maxConcurrentGenerations) {
      // AppLogger.d('Thumbnail generation queued: $originalPath (priority: $priority)', 'ThumbnailCache');
      return _queueGeneration(originalPath, size: size, priority: priority);
    }

    // 直接生成
    return _startGeneration(originalPath, size: size);
  }

  /// 最大允许的文件大小 (50MB)
  static const int _maxFileSizeBytes = 50 * 1024 * 1024;

  Future<String?> _startGeneration(
    String originalPath, {
    required ThumbnailSize size,
  }) {
    final key = ThumbnailTaskKey(originalPath, size);
    final completer = _generationCompleters.putIfAbsent(
      key,
      () => Completer<String?>(),
    );
    _activeGenerationCount++;
    unawaited(_doGenerateThumbnail(originalPath, size: size));
    return completer.future;
  }

  /// 实际执行缩略图生成
  Future<String?> _doGenerateThumbnail(
    String originalPath, {
    required ThumbnailSize size,
  }) async {
    final key = ThumbnailTaskKey(originalPath, size);
    final thumbnailPath = _getThumbnailPath(originalPath, size: size);
    _generatingThumbnails.add(key);

    final stopwatch = Stopwatch()..start();

    try {
      // 确保缩略图目录存在
      final thumbDir = Directory(_getThumbnailDir(originalPath));
      if (!await thumbDir.exists()) {
        await thumbDir.create(recursive: true);
      }

      final originalStatBefore = await File(originalPath).stat();
      if (originalStatBefore.type != FileSystemEntityType.file) {
        throw FileSystemException('Original file not found', originalPath);
      }
      final thumbBytes = await _renderThumbnail(originalPath, size);
      final originalStatAfter = await File(originalPath).stat();
      final effectiveStat = originalStatAfter.type == FileSystemEntityType.file
          ? originalStatAfter
          : originalStatBefore;
      final versionedBytes = _embedSourceVersionInJpeg(
        thumbBytes,
        _sourceVersionTag(originalStatBefore),
      );
      await File(thumbnailPath).writeAsBytes(versionedBytes);
      _recentFailureTimes.remove(key);
      if (effectiveStat.size == originalStatBefore.size &&
          effectiveStat.modified.microsecondsSinceEpoch ==
              originalStatBefore.modified.microsecondsSinceEpoch) {
        _recordVerifiedThumbnail(
          originalPath,
          size,
          thumbnailPath,
          originalStatBefore.size,
          originalStatBefore.modified.microsecondsSinceEpoch,
        );
      } else {
        _invalidateVerifiedThumbnail(originalPath, size: size);
      }

      stopwatch.stop();
      _stats.recordGenerated();

      // AppLogger.i(
      //   'Thumbnail generated: ${originalPath.split('/').last} '
      //   '(${originalImage.width}x${originalImage.height} -> ${thumbnail.width}x${thumbnail.height}) '
      //   'in ${stopwatch.elapsedMilliseconds}ms',
      //   'ThumbnailCache',
      // );

      // 通知等待的 Completer 生成完成
      _completeGeneration(key, thumbnailPath);

      return thumbnailPath;
    } catch (e, stack) {
      _stats.recordFailed();
      _recentFailureTimes[key] = DateTime.now();
      AppLogger.e(
        'Failed to generate thumbnail for $originalPath: $e',
        e,
        stack,
        'ThumbnailCache',
      );
      // 通知等待的 Completer 生成失败
      _completeGeneration(key, null);
      return null;
    } finally {
      _generatingThumbnails.remove(key);
      _activeGenerationCount--;
      _processQueue();
    }
  }

  Future<Uint8List> _renderThumbnail(String path, ThumbnailSize size) async {
    final file = File(path);
    final length = await file.length();
    if (length > _maxFileSizeBytes) {
      throw Exception('File too large for thumbnail: $length bytes');
    }
    final bytes = await file.readAsBytes();
    final decoded = await _decodeThumbnail(bytes, size);
    return ComputeGate().runCompute(_encodeThumbnail, (
      bytes: TransferableTypedData.fromList([decoded?.pixels ?? bytes]),
      decodedSize: decoded?.size,
      size: size,
      quality: jpegQuality,
    ), debugLabel: 'thumbnail_${p.basename(path)}');
  }

  void _completeGeneration(ThumbnailTaskKey key, String? path) {
    final completer = _generationCompleters.remove(key);
    if (completer != null && !completer.isCompleted) {
      completer.complete(path);
    }
  }

  /// 将生成任务加入队列
  Future<String?> _queueGeneration(
    String originalPath, {
    required ThumbnailSize size,
    required int priority,
  }) {
    final key = ThumbnailTaskKey(originalPath, size);
    for (final task in _taskQueue) {
      if (task.key == key) {
        return _generationCompleters[key]!.future;
      }
    }

    // 检查队列是否已满
    if (_taskQueue.length >= maxQueueSize) {
      // 移除优先级最低的任务
      _taskQueue.sort(
        (a, b) => a.effectivePriority.compareTo(b.effectivePriority),
      );
      final lowestPriorityTask = _taskQueue.last;
      if (lowestPriorityTask.effectivePriority > priority) {
        _taskQueue.removeLast();
        _completeGeneration(lowestPriorityTask.key, null);
        AppLogger.w(
          'Removed lowest priority task from queue to make room',
          'ThumbnailCache',
        );
      } else {
        AppLogger.w(
          'Thumbnail generation queue is full (max $maxQueueSize), rejecting task: $originalPath',
          'ThumbnailCache',
        );
        return Future.value(null);
      }
    }

    final completer = _generationCompleters.putIfAbsent(
      key,
      () => Completer<String?>(),
    );
    _taskQueue.add(
      _ThumbnailTask(
        originalPath: originalPath,
        completer: completer,
        size: size,
        basePriority: priority,
      ),
    );

    // 重新排序队列（考虑可见性优先级）
    _sortQueueByPriority();

    return completer.future;
  }

  /// 按优先级排序队列
  void _sortQueueByPriority() {
    _taskQueue.sort(
      (a, b) => a.effectivePriority.compareTo(b.effectivePriority),
    );
  }

  /// 等待正在进行的生成任务完成
  Future<String?> _waitForGeneration(ThumbnailTaskKey key) async {
    final completer = _generationCompleters.putIfAbsent(
      key,
      () => Completer<String?>(),
    );

    return completer.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        AppLogger.w(
          'Timeout waiting for thumbnail generation: ${key.originalPath}',
          'ThumbnailCache',
        );
        return null;
      },
    );
  }

  /// 处理队列中的任务
  void _processQueue() {
    while (_taskQueue.isNotEmpty &&
        _activeGenerationCount < maxConcurrentGenerations) {
      final task = _taskQueue.removeAt(0);
      unawaited(_startGeneration(task.originalPath, size: task.size));
    }
  }

  /// 更新缩略图可见性
  ///
  /// 用于可见性感知的优先级调整
  /// [originalPath] 原始图片路径
  /// [isVisible] 是否可见
  /// [priority] 可见时的优先级（默认 1，最高优先级）
  void updateThumbnailVisibility(
    String originalPath, {
    required bool isVisible,
    int priority = 1,
  }) {
    final sourceKey = galleryFilePathKey(originalPath);
    final info = _visibilityInfo[sourceKey];
    if (info != null) {
      info.isVisible = isVisible;
      info.priority = isVisible ? priority : 5;
    } else {
      _visibilityInfo[sourceKey] = _VisibilityInfo(
        isVisible: isVisible,
        priority: isVisible ? priority : 5,
      );
    }

    // 如果有相关任务在队列中，重新排序
    bool needsReorder = false;
    for (final task in _taskQueue) {
      if (galleryFilePathsEqual(task.originalPath, originalPath)) {
        needsReorder = true;
        break;
      }
    }

    if (needsReorder) {
      _sortQueueByPriority();
    }
  }

  /// 删除缩略图
  ///
  /// [originalPath] 原始图片路径
  /// [size] 缩略图尺寸（可选，不提供则删除所有尺寸）
  Future<bool> deleteThumbnail(
    String originalPath, {
    ThumbnailSize? size,
  }) async {
    try {
      _invalidateVerifiedThumbnail(originalPath, size: size);
      if (size != null) {
        // 删除指定尺寸
        final thumbnailPath = _getThumbnailPath(originalPath, size: size);
        final file = File(thumbnailPath);

        if (await file.exists()) {
          await file.delete();
          return true;
        }
      } else {
        // 删除所有尺寸
        bool anyDeleted = false;
        for (final s in ThumbnailSize.values) {
          final thumbnailPath = _getThumbnailPath(originalPath, size: s);
          final file = File(thumbnailPath);

          if (await file.exists()) {
            await file.delete();
            anyDeleted = true;
          }
        }

        if (anyDeleted) {
          // AppLogger.d('All thumbnails deleted for: $originalPath', 'ThumbnailCache');
        }
        return anyDeleted;
      }

      return false;
    } catch (e, stack) {
      AppLogger.e(
        'Failed to delete thumbnail for $originalPath: $e',
        e,
        stack,
        'ThumbnailCache',
      );
      return false;
    }
  }

  /// 批量删除缩略图
  ///
  /// [originalPaths] 原始图片路径列表
  Future<int> deleteThumbnails(List<String> originalPaths) async {
    int deletedCount = 0;

    for (final path in originalPaths) {
      if (await deleteThumbnail(path)) {
        deletedCount++;
      }
    }

    // AppLogger.i('Batch deleted $deletedCount/${originalPaths.length} thumbnails', 'ThumbnailCache');

    return deletedCount;
  }

  /// 清理整个缩略图缓存
  ///
  /// [rootPath] 画廊根目录路径，用于定位所有 .thumbs 目录
  /// [options] 清理选项，可选参数：
  ///   - 'resetStats': bool - 是否重置统计信息（默认 true）
  ///   - 'preserveAccessTimes': bool - 是否保留访问时间记录（默认 false）
  /// 返回被删除的目录数量
  Future<int> clearCache(
    String rootPath, {
    Map<String, dynamic>? options,
  }) async {
    try {
      final rootDir = Directory(rootPath);
      if (!await rootDir.exists()) {
        AppLogger.w('Root directory not found: $rootPath', 'ThumbnailCache');
        return 0;
      }

      final resetStats = options?['resetStats'] as bool? ?? true;
      final preserveAccessTimes =
          options?['preserveAccessTimes'] as bool? ?? false;

      int deletedCount = 0;
      final List<String> deletedPaths = [];

      // 遍历所有子目录，删除 .thumbs 文件夹
      await for (final entity in rootDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is Directory) {
          final dirName = entity.path.split(Platform.pathSeparator).last;
          if (dirName == thumbsDirName) {
            // 收集要删除的文件路径
            await for (final file in entity.list(
              recursive: true,
              followLinks: false,
            )) {
              if (file is File) {
                deletedPaths.add(file.path);
              }
            }

            await entity.delete(recursive: true);
            deletedCount++;
          }
        }
      }

      // 清理访问时间记录
      _verifiedPaths.clear();
      if (!preserveAccessTimes) {
        _lastAccessTimes.clear();
        _visibilityInfo.clear();
      } else {
        // 只删除已不存在的文件的访问记录
        for (final path in deletedPaths) {
          _lastAccessTimes.remove(galleryFilePathKey(path));
        }
      }

      // 重置统计（可选）
      if (resetStats) {
        _stats.reset();
      }

      return deletedCount;
    } catch (e, stack) {
      AppLogger.e('Failed to clear cache: $e', e, stack, 'ThumbnailCache');
      return 0;
    }
  }

  /// 清理指定时间之前的缩略图（按创建时间）
  ///
  /// [rootPath] 画廊根目录路径
  /// [before] 清理此时间之前创建的缩略图
  /// 返回被删除的文件数量
  Future<int> clearCacheBefore(String rootPath, DateTime before) async {
    try {
      final rootDir = Directory(rootPath);
      if (!await rootDir.exists()) {
        return 0;
      }
      final resolvedRoot = await rootDir.resolveSymbolicLinks();

      int deletedCount = 0;

      await for (final entity in rootDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is Directory) {
          final dirName = entity.path.split(Platform.pathSeparator).last;
          if (dirName == thumbsDirName) {
            await for (final file in entity.list(
              recursive: true,
              followLinks: false,
            )) {
              if (file is File) {
                try {
                  final stat = await file.stat();
                  if (stat.modified.isBefore(before)) {
                    if (!p.isWithin(
                      resolvedRoot,
                      await file.resolveSymbolicLinks(),
                    )) {
                      continue;
                    }
                    await file.delete();
                    _lastAccessTimes.remove(galleryFilePathKey(file.path));
                    deletedCount++;
                  }
                } catch (_) {
                  // 忽略无法删除的文件
                }
              }
            }
          }
        }
      }

      if (deletedCount > 0) {
        _verifiedPaths.clear();
      }
      return deletedCount;
    } catch (e, stack) {
      AppLogger.e(
        'Failed to clear cache before date: $e',
        e,
        stack,
        'ThumbnailCache',
      );
      return 0;
    }
  }

  /// 【修复】清理嵌套的.thumbs目录
  ///
  /// 修复缩略图递归生成bug遗留的嵌套目录问题
  /// [rootPath] 画廊根目录路径
  /// 返回清理的嵌套目录数量
  Future<int> cleanupNestedThumbs(String rootPath) async {
    try {
      return await _runCleanupNestedThumbsInIsolate(rootPath);
    } catch (e, stack) {
      AppLogger.e(
        'Failed to cleanup nested thumbs: $e',
        e,
        stack,
        'ThumbnailCache',
      );
      return 0;
    }
  }

  /// 获取缓存统计
  ///
  /// 返回包含命中统计、队列状态、限制配置等信息的 Map
  Map<String, dynamic> getStats() {
    final stats = _stats.toMap();

    return {
      ...stats,

      // 队列状态
      'queueLength': _taskQueue.length,
      'activeGenerations': _activeGenerationCount,
      'maxConcurrentGenerations': maxConcurrentGenerations,

      // 限制配置
      'maxCacheSizeMB': _maxCacheSizeMB,
      'maxFileCount': _maxFileCount,

      // LRU 追踪数量
      'trackedAccessTimes': _lastAccessTimes.length,
      'trackedVisibility': _visibilityInfo.length,

      // 初始化状态
      'isInitialized': _initialized,
    };
  }

  /// 获取详细的缓存统计（包含磁盘使用情况）
  ///
  /// [rootPath] 画廊根目录路径
  Future<Map<String, dynamic>> getDetailedStats(String rootPath) async {
    final basicStats = getStats();
    final cacheSizeInfo = await getCacheSize(rootPath);

    return {...basicStats, 'diskCache': cacheSizeInfo};
  }

  /// 重置统计信息
  void resetStats() {
    _stats.reset();
    _lastAccessTimes.clear();
    _visibilityInfo.clear();
    AppLogger.d('Statistics reset', 'ThumbnailCache');
  }

  /// 获取指定目录的缩略图缓存大小
  ///
  /// [rootPath] 画廊根目录路径
  Future<Map<String, dynamic>> getCacheSize(String rootPath) async {
    try {
      final rootDir = Directory(rootPath);
      if (!await rootDir.exists()) {
        return {'fileCount': 0, 'totalSize': 0, 'totalSizeMB': 0.0};
      }

      int fileCount = 0;
      int totalSize = 0;
      final Map<String, int> sizeCounts = {};

      for (final size in ThumbnailSize.values) {
        sizeCounts[size.name] = 0;
      }

      await for (final entity in rootDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is Directory) {
          final dirName = entity.path.split(Platform.pathSeparator).last;
          if (dirName == thumbsDirName) {
            await for (final file in entity.list(
              recursive: true,
              followLinks: false,
            )) {
              if (file is File) {
                fileCount++;
                totalSize += await file.length();

                // 统计各尺寸数量
                for (final size in ThumbnailSize.values) {
                  if (file.path.contains(size.fileSuffix)) {
                    sizeCounts[size.name] = (sizeCounts[size.name] ?? 0) + 1;
                  }
                }
              }
            }
          }
        }
      }

      return {
        'fileCount': fileCount,
        'totalSize': totalSize,
        'totalSizeMB': (totalSize / 1024 / 1024).toStringAsFixed(2),
        'sizeBreakdown': sizeCounts,
      };
    } catch (e, stack) {
      AppLogger.e('Failed to get cache size: $e', e, stack, 'ThumbnailCache');
      return {'fileCount': 0, 'totalSize': 0, 'totalSizeMB': 0.0};
    }
  }

  /// 检查是否已有可用缩略图（同步版本，仅用于快速检查）
  ///
  /// 警告：此方法是同步的，如果在主线程频繁调用可能阻塞 UI。
  /// 推荐使用 [thumbnailExistsAsync] 进行异步检查。
  bool thumbnailExists(
    String originalPath, {
    ThumbnailSize size = defaultSize,
  }) => getThumbnailPathSync(originalPath, size: size) != null;

  /// 异步检查缩略图是否存在
  ///
  /// 此方法是异步的，不会阻塞 UI 线程。
  Future<bool> thumbnailExistsAsync(
    String originalPath, {
    ThumbnailSize size = defaultSize,
  }) async {
    return await getThumbnailPath(originalPath, size: size) != null;
  }

  /// 判断路径是否是可安全删除的缩略图缓存文件（目录名 + 扩展名双重校验）
  ///
  /// 只有位于 `.thumbs` 目录内、且以 `.thumb.jpg` 结尾的文件才允许删除；
  /// 原图与目录外的同名扩展名文件一律返回 false。
  @visibleForTesting
  static bool isDeletableThumbnailFile(String path) {
    if (!p.basename(path).endsWith(thumbnailExt)) {
      return false;
    }
    return p.split(path).contains(thumbsDirName);
  }

  /// 执行 LRU 淘汰
  ///
  /// [rootPath] 图库源根目录路径
  /// [targetSizeMB] 目标缓存大小（MB），默认使用 _maxCacheSizeMB 的 80%
  /// [targetFileCount] 目标文件数，默认使用 _maxFileCount 的 80%
  ///
  /// 按「最久未使用」优先淘汰，两项目标均满足才停；只删除 `.thumbs` 目录内的
  /// `.thumb.jpg` 文件，原图与目录外文件不受影响。
  /// 返回本次淘汰的数量与释放字节数。
  Future<ThumbnailEvictionResult> evictLRU(
    String rootPath, {
    int? targetSizeMB,
    int? targetFileCount,
  }) => evictLRUGlobal(
    [rootPath],
    targetSizeMB: targetSizeMB,
    targetFileCount: targetFileCount,
  );

  /// Collect all roots before sorting: a per-root quota cannot bound the total.
  Future<ThumbnailEvictionResult> evictLRUGlobal(
    Iterable<String> rootPaths, {
    int? targetSizeMB,
    int? targetFileCount,
  }) async {
    try {
      const bytesPerMB = 1024 * 1024;
      final targetBytes = targetSizeMB != null
          ? targetSizeMB * bytesPerMB
          : (_maxCacheSizeMB * bytesPerMB * .8).floor();
      final targetFiles = targetFileCount ?? (_maxFileCount * 0.8).toInt();
      final rootList = rootPaths.toList(growable: false);
      if (rootList.isEmpty) {
        return ThumbnailEvictionResult.empty;
      }

      final lastAccessSnapshot = <String, int>{
        for (final entry in _lastAccessTimes.entries)
          entry.key: entry.value.millisecondsSinceEpoch,
      };
      final visibilitySnapshot = <String, (bool, int)>{
        for (final entry in _visibilityInfo.entries)
          entry.key: (entry.value.isVisible, entry.value.priority),
      };

      final outcome = await _runEvictLRUGlobalInIsolate(
        rootPaths: rootList,
        targetBytes: targetBytes,
        targetFiles: targetFiles,
        lastAccessSnapshot: lastAccessSnapshot,
        visibilitySnapshot: visibilitySnapshot,
      );

      if (outcome.totalFiles == 0) {
        return ThumbnailEvictionResult.empty;
      }

      if (outcome.evictedCount == 0) {
        AppLogger.d(
          'LRU eviction skipped: size=${outcome.currentBytes ~/ bytesPerMB}/${targetBytes ~/ bytesPerMB}MB, '
              'files=${outcome.totalFiles}/$targetFiles',
          'ThumbnailCache',
        );
        return ThumbnailEvictionResult.empty;
      }

      final evictedKeySet = outcome.evictedKeys.toSet();
      for (final key in evictedKeySet) {
        _lastAccessTimes.remove(key);
      }
      if (evictedKeySet.isNotEmpty) {
        _verifiedPaths.removeWhere(
          (_, entry) =>
              evictedKeySet.contains(galleryFilePathKey(entry.thumbPath)),
        );
      }
      _stats.recordEvicted(outcome.evictedCount);

      return ThumbnailEvictionResult(
        evictedCount: outcome.evictedCount,
        evictedBytes: outcome.evictedBytes,
      );
    } catch (e, stack) {
      AppLogger.e('LRU eviction failed: $e', e, stack, 'ThumbnailCache');
      return ThumbnailEvictionResult.empty;
    }
  }

  /// 获取缩略图文件路径
  String _getThumbnailPath(String originalPath, {required ThumbnailSize size}) {
    final dir = _getThumbnailDir(originalPath);
    final fileName = _getThumbnailFileName(originalPath, size: size);
    return '$dir${Platform.pathSeparator}$fileName';
  }

  /// 获取缩略图目录路径
  String _getThumbnailDir(String originalPath) {
    // 路径遍历防护：验证路径不包含上级目录引用
    final normalizedPath = _normalizePath(originalPath);

    if (originalPath.contains('..') ||
        originalPath.contains('%2e%2e') ||
        originalPath.contains('%2E%2E') ||
        normalizedPath.contains('..')) {
      throw ArgumentError(
        'Invalid path: path traversal detected in "$originalPath"',
      );
    }

    // 额外验证：如果设置了根目录，确保路径在任一图库源内
    if (_rootPaths.isNotEmpty &&
        !_rootPaths.any((root) => galleryPathIsWithin(root, originalPath))) {
      throw ArgumentError(
        'Invalid path: "$originalPath" is outside of configured gallery roots '
        '$_rootPaths',
      );
    }

    return p.join(
      File(originalPath).parent.path,
      thumbsDirName,
      cacheVersionDirName,
    );
  }

  /// 规范化路径，解码 URL 编码字符
  String _normalizePath(String path) {
    return path
        .replaceAll('%2e', '.')
        .replaceAll('%2E', '.')
        .replaceAll('%2f', '/')
        .replaceAll('%2F', '/')
        .replaceAll('%5c', '\\')
        .replaceAll('%5C', '\\');
  }

  /// 获取缩略图文件名
  String _getThumbnailFileName(
    String originalPath, {
    required ThumbnailSize size,
  }) {
    final originalFileName = extractOriginalFileNameForTest(originalPath);
    if (originalFileName.isEmpty) {
      throw ArgumentError('Invalid path: filename cannot be empty');
    }

    return _buildThumbnailFileName(originalFileName, size: size);
  }

  ThumbnailTaskKey _failureKey(
    String originalPath, {
    required ThumbnailSize size,
  }) => ThumbnailTaskKey(originalPath, size);

  bool _isInFailureCooldown(
    String originalPath, {
    required ThumbnailSize size,
  }) {
    final lastFailureAt =
        _recentFailureTimes[_failureKey(originalPath, size: size)];
    if (lastFailureAt == null) {
      return false;
    }

    if (DateTime.now().difference(lastFailureAt) >= _failureRetryCooldown) {
      _recentFailureTimes.remove(_failureKey(originalPath, size: size));
      return false;
    }

    return true;
  }

  /// 距离该任务失败冷却结束还剩多久；不在冷却中（含已过期）返回 [Duration.zero]。
  ///
  /// 供上层重试调度使用：重试入队延迟到冷却截止之后再执行，
  /// 避免重试在冷却期内被直接弹回、次数被瞬间烧完。
  Duration failureCooldownRemaining(
    String originalPath, {
    ThumbnailSize size = defaultSize,
  }) {
    final key = _failureKey(originalPath, size: size);
    final lastFailureAt = _recentFailureTimes[key];
    if (lastFailureAt == null) {
      return Duration.zero;
    }

    final elapsed = DateTime.now().difference(lastFailureAt);
    if (elapsed >= _failureRetryCooldown) {
      _recentFailureTimes.remove(key);
      return Duration.zero;
    }

    return _failureRetryCooldown - elapsed;
  }

  /// 覆写失败重试冷却时长（仅测试用；生产默认 10s 不变）。
  @visibleForTesting
  void setFailureRetryCooldownForTesting(Duration cooldown) {
    _failureRetryCooldown = cooldown;
  }

  /// 注入一条失败记录（仅测试用，用于验证冷却过期/剩余时间语义）。
  @visibleForTesting
  void seedFailureRecordForTesting(
    String originalPath, {
    required DateTime failedAt,
    ThumbnailSize size = defaultSize,
  }) {
    _recentFailureTimes[_failureKey(originalPath, size: size)] = failedAt;
  }

  /// 清除一条失败记录（仅测试用，收尾防跨用例污染）。
  @visibleForTesting
  void clearFailureRecordForTesting(
    String originalPath, {
    ThumbnailSize size = defaultSize,
  }) {
    _recentFailureTimes.remove(_failureKey(originalPath, size: size));
  }

  static String _buildThumbnailFileName(
    String originalFileName, {
    required ThumbnailSize size,
  }) {
    if (originalFileName.isEmpty) {
      throw ArgumentError('Invalid path: originalFileName cannot be empty');
    }

    // 完整文件名区分同名 PNG / JPEG；旧的无扩展名缓存不再用于命中。
    return '$originalFileName${size.fileSuffix}$thumbnailExt';
  }

  @visibleForTesting
  static String extractOriginalFileNameForTest(String originalPath) {
    final normalizedPath = originalPath.replaceAll('\\', '/');
    return p.posix.basename(normalizedPath);
  }

  @visibleForTesting
  static String buildThumbnailFileNameForTest(
    String originalPath, {
    required ThumbnailSize size,
  }) {
    final originalFileName = extractOriginalFileNameForTest(originalPath);
    return _buildThumbnailFileName(originalFileName, size: size);
  }
}

/// 缩略图生成任务
class _ThumbnailTask {
  final String originalPath;
  final Completer<String?> completer;
  final ThumbnailSize size;
  final int basePriority;

  _ThumbnailTask({
    required this.originalPath,
    required this.completer,
    required this.size,
    this.basePriority = 5,
  });

  ThumbnailTaskKey get key => ThumbnailTaskKey(originalPath, size);

  /// 获取有效优先级（考虑可见性）
  int get effectivePriority {
    final service = ThumbnailCacheService.instance;
    final visibility =
        service._visibilityInfo[galleryFilePathKey(originalPath)];
    if (visibility != null && visibility.isVisible) {
      return visibility.priority;
    }
    return basePriority;
  }
}

/// 可见性信息
class _VisibilityInfo {
  bool isVisible;
  int priority;

  _VisibilityInfo({required this.isVisible, required this.priority});
}

/// 缩略图统计
class _ThumbnailStats {
  int hitCount = 0;
  int missCount = 0;
  int generatedCount = 0;
  int failedCount = 0;
  int evictedCount = 0;

  void recordHit() => hitCount++;
  void recordMiss() => missCount++;
  void recordGenerated() => generatedCount++;
  void recordFailed() => failedCount++;
  void recordEvicted([int count = 1]) => evictedCount += count;

  void reset() {
    hitCount = 0;
    missCount = 0;
    generatedCount = 0;
    failedCount = 0;
    evictedCount = 0;
  }

  Map<String, dynamic> toMap() {
    final totalRequests = hitCount + missCount;
    final hitRate = totalRequests > 0 ? (hitCount / totalRequests * 100) : 0.0;

    return {
      'hitCount': hitCount,
      'missCount': missCount,
      'generatedCount': generatedCount,
      'failedCount': failedCount,
      'evictedCount': evictedCount,
      'hitRate': '${hitRate.toStringAsFixed(1)}%',
      'hitRateValue': hitRate,
    };
  }
}

(int, int) _thumbnailDimensions(int width, int height, ThumbnailSize size) {
  final scale = math.min(size.width / width, size.height / height);
  return (
    math.max(1, (width * scale).round()),
    math.max(1, (height * scale).round()),
  );
}

Future<({Uint8List pixels, (int, int) size})?> _decodeThumbnail(
  Uint8List bytes,
  ThumbnailSize size,
) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final (width, height) = _thumbnailDimensions(
      descriptor.width,
      descriptor.height,
      size,
    );
    codec = await descriptor.instantiateCodec(
      targetWidth: width,
      targetHeight: height,
    );
    image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) return null;
    return (
      pixels: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      size: (image.width, image.height),
    );
  } on Exception {
    // Some legacy formats can only be read by the Dart decoder.
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

Uint8List _encodeThumbnail(
  ({
    TransferableTypedData bytes,
    (int, int)? decodedSize,
    ThumbnailSize size,
    int quality,
  })
  request,
) {
  final buffer = request.bytes.materialize();
  final img.Image thumbnail;
  if (request.decodedSize case (final width, final height)) {
    thumbnail = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
  } else {
    final decoded = img.decodeImage(buffer.asUint8List());
    if (decoded == null) {
      throw const FormatException('Unsupported thumbnail image');
    }
    final orientation = decoded.exif.imageIfd.orientation ?? 1;
    final swapAxes = orientation >= 5 && orientation <= 8;
    final (width, height) = _thumbnailDimensions(
      swapAxes ? decoded.height : decoded.width,
      swapAxes ? decoded.width : decoded.height,
      request.size,
    );
    thumbnail = img.copyResize(
      decoded,
      width: width,
      height: height,
      interpolation: img.Interpolation.linear,
    );
  }
  return img.encodeJpg(thumbnail, quality: request.quality);
}

Future<int> _runCleanupNestedThumbsInIsolate(String rootPath) {
  return Isolate.run(() => _cleanupNestedThumbsWorker(rootPath));
}

int _cleanupNestedThumbsWorker(String rootPath) {
  final rootDir = Directory(rootPath);
  if (!rootDir.existsSync()) return 0;

  final thumbsDirs = <Directory>[];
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
      if (entity is! Directory) continue;
      if (p.basename(entity.path) == ThumbnailCacheService.thumbsDirName) {
        thumbsDirs.add(entity);
      } else {
        dirsToVisit.add(entity);
      }
    }
  }

  var cleanedCount = 0;
  for (final thumbsDir in thumbsDirs) {
    final nestedStack = <Directory>[thumbsDir];
    while (nestedStack.isNotEmpty) {
      final current = nestedStack.removeLast();
      List<FileSystemEntity> entries;
      try {
        entries = current.listSync(recursive: false, followLinks: false);
      } catch (_) {
        continue;
      }
      for (final entity in entries) {
        if (entity is! Directory) continue;
        if (p.basename(entity.path) == ThumbnailCacheService.thumbsDirName) {
          try {
            entity.deleteSync(recursive: true);
            cleanedCount++;
          } catch (_) {
            // 忽略删除失败的目录
          }
        } else {
          nestedStack.add(entity);
        }
      }
    }
  }

  return cleanedCount;
}

class _EvictionCandidate {
  final String path;
  final String pathKey;
  final int sizeBytes;
  final int lastAccessMs;
  final bool isVisible;
  final int visibilityPriority;

  const _EvictionCandidate({
    required this.path,
    required this.pathKey,
    required this.sizeBytes,
    required this.lastAccessMs,
    required this.isVisible,
    required this.visibilityPriority,
  });
}

Future<
  ({
    int evictedCount,
    int evictedBytes,
    List<String> evictedKeys,
    int currentBytes,
    int totalFiles,
  })
>
_runEvictLRUGlobalInIsolate({
  required List<String> rootPaths,
  required int targetBytes,
  required int targetFiles,
  required Map<String, int> lastAccessSnapshot,
  required Map<String, (bool, int)> visibilitySnapshot,
}) {
  return Isolate.run(
    () => _evictLRUGlobalWorker(
      rootPaths: rootPaths,
      targetBytes: targetBytes,
      targetFiles: targetFiles,
      lastAccessSnapshot: lastAccessSnapshot,
      visibilitySnapshot: visibilitySnapshot,
    ),
  );
}

({
  int evictedCount,
  int evictedBytes,
  List<String> evictedKeys,
  int currentBytes,
  int totalFiles,
})
_evictLRUGlobalWorker({
  required List<String> rootPaths,
  required int targetBytes,
  required int targetFiles,
  required Map<String, int> lastAccessSnapshot,
  required Map<String, (bool, int)> visibilitySnapshot,
}) {
  final resolvedRoots = <String>{};
  final candidates = <String, _EvictionCandidate>{};

  for (final root in rootPaths) {
    final rootDir = Directory(root);
    if (!rootDir.existsSync()) continue;
    final String resolved;
    try {
      resolved = rootDir.resolveSymbolicLinksSync();
    } catch (_) {
      continue;
    }
    if (!resolvedRoots.add(resolved)) continue;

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
        if (entity is! Directory) continue;
        if (p.basename(entity.path) != ThumbnailCacheService.thumbsDirName) {
          dirsToVisit.add(entity);
          continue;
        }

        final thumbsParentPath = entity.parent.path;
        final thumbStack = <Directory>[entity];
        while (thumbStack.isNotEmpty) {
          final thumbDir = thumbStack.removeLast();
          List<FileSystemEntity> thumbEntries;
          try {
            thumbEntries = thumbDir.listSync(
              recursive: false,
              followLinks: false,
            );
          } catch (_) {
            continue;
          }
          for (final item in thumbEntries) {
            if (item is Directory) {
              thumbStack.add(item);
              continue;
            }
            if (item is! File ||
                !ThumbnailCacheService.isDeletableThumbnailFile(item.path)) {
              continue;
            }
            final canonicalPath = p.join(
              resolved,
              p.relative(item.path, from: root),
            );
            final dedupKey = galleryFilePathKey(canonicalPath);
            if (candidates.containsKey(dedupKey)) continue;

            try {
              final stat = item.statSync();
              if (stat.type != FileSystemEntityType.file) continue;

              var size = ThumbnailSize.small;
              for (final s in ThumbnailSize.values) {
                if (item.path.endsWith(
                  '${s.fileSuffix}${ThumbnailCacheService.thumbnailExt}',
                )) {
                  size = s;
                  break;
                }
              }

              final suffix =
                  '${size.fileSuffix}${ThumbnailCacheService.thumbnailExt}';
              final name = p.basename(item.path);
              final sourceName = name.endsWith(suffix)
                  ? name.substring(0, name.length - suffix.length)
                  : null;
              final visibility = sourceName == null
                  ? null
                  : visibilitySnapshot[galleryFilePathKey(
                      p.join(thumbsParentPath, sourceName),
                    )];

              final fileKey = galleryFilePathKey(item.path);
              candidates[dedupKey] = _EvictionCandidate(
                path: item.path,
                pathKey: fileKey,
                sizeBytes: stat.size,
                lastAccessMs:
                    lastAccessSnapshot[fileKey] ??
                    stat.modified.millisecondsSinceEpoch,
                isVisible: visibility?.$1 ?? false,
                visibilityPriority: visibility?.$2 ?? 5,
              );
            } catch (_) {
              // 忽略无法访问的文件
            }
          }
        }
      }
    }
  }

  final totalFiles = candidates.length;
  if (totalFiles == 0) {
    return (
      evictedCount: 0,
      evictedBytes: 0,
      evictedKeys: const <String>[],
      currentBytes: 0,
      totalFiles: 0,
    );
  }

  var currentBytes = 0;
  for (final info in candidates.values) {
    currentBytes += info.sizeBytes;
  }

  if (currentBytes <= targetBytes && totalFiles <= targetFiles) {
    return (
      evictedCount: 0,
      evictedBytes: 0,
      evictedKeys: const <String>[],
      currentBytes: currentBytes,
      totalFiles: totalFiles,
    );
  }

  final allThumbnails = candidates.values.toList()
    ..sort((a, b) {
      if (a.isVisible != b.isVisible) {
        return a.isVisible ? 1 : -1;
      }
      if (a.visibilityPriority != b.visibilityPriority) {
        return b.visibilityPriority.compareTo(a.visibilityPriority);
      }
      return a.lastAccessMs.compareTo(b.lastAccessMs);
    });

  var evictedCount = 0;
  var evictedBytes = 0;
  final evictedKeys = <String>[];

  for (final info in allThumbnails) {
    if (currentBytes - evictedBytes <= targetBytes &&
        totalFiles - evictedCount <= targetFiles) {
      break;
    }

    if (!ThumbnailCacheService.isDeletableThumbnailFile(info.path)) {
      continue;
    }

    try {
      final file = File(info.path);
      final resolvedPath = file.resolveSymbolicLinksSync();
      if (!resolvedRoots.any((root) => p.isWithin(root, resolvedPath)) ||
          !ThumbnailCacheService.isDeletableThumbnailFile(resolvedPath)) {
        continue;
      }
      file.deleteSync();
      evictedBytes += info.sizeBytes;
      evictedCount++;
      evictedKeys.add(info.pathKey);
    } catch (_) {
      // 忽略删除失败的文件
    }
  }

  return (
    evictedCount: evictedCount,
    evictedBytes: evictedBytes,
    evictedKeys: evictedKeys,
    currentBytes: currentBytes,
    totalFiles: totalFiles,
  );
}

/// ThumbnailCacheService Provider
///
/// 返回单例实例，确保全局状态一致性
@riverpod
ThumbnailCacheService thumbnailCacheService(Ref ref) {
  return ThumbnailCacheService.instance;
}
