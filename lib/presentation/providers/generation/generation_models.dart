import 'dart:async';
import 'dart:typed_data';

import '../../../data/models/image/image_stream_chunk.dart';
import '../../../data/models/image/image_params.dart';

import '../../../data/models/image/generated_image.dart';

export '../../../data/models/image/generated_image.dart';

/// 生成状态
enum GenerationStatus { idle, generating, completed, error, cancelled }

enum GenerationBatchEventKind { start, complete }

class GenerationBatchEvent {
  const GenerationBatchEvent({
    required this.kind,
    this.generationRunId = -1,
    required this.batchIndex,
    required this.slotStart,
    required this.slotCount,
    required this.totalSlots,
    this.images = const [],
    this.actualParams,
    this.error,
    this.elapsedMs,
  });

  final GenerationBatchEventKind kind;
  final int generationRunId;
  final int batchIndex;
  final int slotStart;
  final int slotCount;
  final int totalSlots;
  final List<GeneratedImage> images;
  final ImageParams? actualParams;
  final Object? error;
  final int? elapsedMs;
}

typedef GenerationBatchCallback =
    FutureOr<void> Function(GenerationBatchEvent event);

/// 探索任务专用单张生成结果（`ImageGenerationNotifier.generateForExplore`）。
///
/// 与主生成链的区别在于能把单张结果带回给调用方（主 `generate()` 返回
/// void）。`filePath` 依赖自动保存开关；`imageBytes` 始终携带，
/// 供探索 run 目录自包含副本直写兜底。
class ExploreGenerationResult {
  const ExploreGenerationResult({
    required this.imageBytes,
    required this.seed,
    required this.elapsedMs,
    required this.imageWidth,
    required this.imageHeight,
    this.filePath,
  });

  final Uint8List imageBytes;
  final String? filePath;
  final int seed;
  final int elapsedMs;
  final int imageWidth;
  final int imageHeight;
}

/// 单个流式预览槽位。
class StreamPreviewSlot {
  const StreamPreviewSlot({
    required this.imageNumber,
    required this.totalImages,
    required this.progress,
    this.previewBytes,
    this.inpaintPreviewPlacement,
  });

  final int imageNumber;
  final int totalImages;
  final double progress;
  final Uint8List? previewBytes;
  final InpaintStreamPreviewPlacement? inpaintPreviewPlacement;

  StreamPreviewSlot copyWith({
    int? imageNumber,
    int? totalImages,
    double? progress,
    Uint8List? previewBytes,
    InpaintStreamPreviewPlacement? inpaintPreviewPlacement,
    bool clearInpaintPreviewPlacement = false,
  }) {
    return StreamPreviewSlot(
      imageNumber: imageNumber ?? this.imageNumber,
      totalImages: totalImages ?? this.totalImages,
      progress: progress ?? this.progress,
      previewBytes: previewBytes ?? this.previewBytes,
      inpaintPreviewPlacement: clearInpaintPreviewPlacement
          ? null
          : (inpaintPreviewPlacement ?? this.inpaintPreviewPlacement),
    );
  }
}

/// 图像生成状态
class ImageGenerationState {
  /// 从点击生成到完成保持不变，连接画布占位、预览帧与最终图片。
  final int? generationRunId;
  final bool isSaving;
  final GenerationStatus status;
  final List<GeneratedImage> currentImages;
  final List<GeneratedImage> history;

  /// A save failure is recoverable from memory and never authorizes generation.
  final Set<String> failedSaveIds;
  final String? errorMessage;
  final double progress;
  final int currentImage; // 当前第几张 (1-based)
  final int totalImages; // 总共几张

  /// 流式预览图像（渐进式生成过程中的最新预览）
  final Uint8List? streamPreview;

  /// Inpaint 当前流式预览在原始图上的覆盖位置。
  final InpaintStreamPreviewPlacement? inpaintPreviewPlacement;

  /// 当前请求中的流式预览槽位（用于一次请求多张时稳定历史位置）。
  final List<StreamPreviewSlot> streamPreviewSlots;

  /// 当前批次的分辨率（点击生成时捕获）
  final int? batchWidth;
  final int? batchHeight;

  /// 中央区域显示的图像（独立于历史记录，清除历史时保留）
  final List<GeneratedImage> displayImages;

  /// 中央区域显示图像的分辨率
  final int? displayWidth;
  final int? displayHeight;

  const ImageGenerationState({
    this.generationRunId,
    this.isSaving = false,
    this.status = GenerationStatus.idle,
    this.currentImages = const [],
    this.history = const [],
    this.failedSaveIds = const {},
    this.errorMessage,
    this.progress = 0.0,
    this.currentImage = 0,
    this.totalImages = 0,
    this.streamPreview,
    this.inpaintPreviewPlacement,
    this.streamPreviewSlots = const [],
    this.batchWidth,
    this.batchHeight,
    this.displayImages = const [],
    this.displayWidth,
    this.displayHeight,
  });

  ImageGenerationState copyWith({
    int? generationRunId,
    bool? isSaving,
    GenerationStatus? status,
    List<GeneratedImage>? currentImages,
    List<GeneratedImage>? history,
    Set<String>? failedSaveIds,
    String? errorMessage,
    double? progress,
    int? currentImage,
    int? totalImages,
    Uint8List? streamPreview,
    InpaintStreamPreviewPlacement? inpaintPreviewPlacement,
    List<StreamPreviewSlot>? streamPreviewSlots,
    bool clearStreamPreview = false,
    bool clearInpaintPreviewPlacement = false,
    int? batchWidth,
    int? batchHeight,
    List<GeneratedImage>? displayImages,
    int? displayWidth,
    int? displayHeight,
  }) {
    var failed = failedSaveIds ?? this.failedSaveIds;
    if (failed.isNotEmpty &&
        (currentImages != null || history != null || displayImages != null)) {
      failed = failed.intersection({
        for (final list in [
          currentImages ?? this.currentImages,
          history ?? this.history,
          displayImages ?? this.displayImages,
        ])
          for (final image in list)
            if (image.filePath == null) image.id,
      });
    }
    return ImageGenerationState(
      failedSaveIds: failed,
      generationRunId: generationRunId ?? this.generationRunId,
      isSaving: isSaving ?? this.isSaving,
      status: status ?? this.status,
      currentImages: currentImages ?? this.currentImages,
      history: history ?? this.history,
      errorMessage: errorMessage,
      progress: progress ?? this.progress,
      currentImage: currentImage ?? this.currentImage,
      totalImages: totalImages ?? this.totalImages,
      streamPreview: clearStreamPreview
          ? null
          : (streamPreview ?? this.streamPreview),
      inpaintPreviewPlacement:
          clearStreamPreview || clearInpaintPreviewPlacement
          ? null
          : (inpaintPreviewPlacement ?? this.inpaintPreviewPlacement),
      streamPreviewSlots: clearStreamPreview
          ? (streamPreviewSlots ?? const [])
          : (streamPreviewSlots ?? this.streamPreviewSlots),
      batchWidth: batchWidth ?? this.batchWidth,
      batchHeight: batchHeight ?? this.batchHeight,
      displayImages: displayImages ?? this.displayImages,
      displayWidth: displayWidth ?? this.displayWidth,
      displayHeight: displayHeight ?? this.displayHeight,
    );
  }

  bool get isGenerating => isSaving || status == GenerationStatus.generating;
  bool get hasImages => displayImages.isNotEmpty;

  /// 是否有流式预览图像
  bool get hasStreamPreview =>
      (streamPreview != null && streamPreview!.isNotEmpty) ||
      streamPreviewSlots.any((slot) => slot.previewBytes?.isNotEmpty == true);
}

extension ImageGenerationStateImages on ImageGenerationState {
  /// Images in the same order as the history panel: current batch first, then
  /// newest-to-oldest history, with duplicate ids removed.
  List<GeneratedImage> get mergedPanelImages {
    final seen = <String>{};
    return [
      for (final image in [...currentImages, ...history])
        if (seen.add(image.id)) image,
    ];
  }

  List<GeneratedImage> get selectableMergedImages =>
      mergedPanelImages.where((image) => image.canBulkSelect).toList();

  /// Resolves all state-backed drag/preview sources. [displayImages] must be
  /// checked separately because clearing history intentionally preserves it.
  GeneratedImage? findImageById(String? id) {
    if (id == null || id.isEmpty) return null;
    final seen = <String>{};
    for (final image in [...currentImages, ...history, ...displayImages]) {
      if (!seen.add(image.id)) continue;
      if (image.id == id) return image;
    }
    return null;
  }

  List<GeneratedImage> detailSequenceFor(GeneratedImage target) {
    final merged = mergedPanelImages;
    if (merged.any((image) => image.id == target.id)) return merged;

    final display = <GeneratedImage>[];
    final seen = <String>{};
    for (final image in displayImages) {
      if (seen.add(image.id)) display.add(image);
    }
    if (display.any((image) => image.id == target.id)) return display;
    return [target];
  }
}

/// Minimum newest history entries always retained in RAM regardless of size.
const int kGenerationHistoryMinRetainedImages = 24;

/// Newest entries whose OLD/NEW comparison snapshots are always retained.
const int kGenerationHistoryComparisonRetentionCount = 16;

/// Memory budget for older OLD/NEW comparison snapshots (`originalBytes` +
/// `inpaintMaskBytes`) beyond [kGenerationHistoryComparisonRetentionCount].
const int kGenerationHistoryMaxComparisonBytes = 32 * 1024 * 1024;

/// Soft retention cap for entries already persisted to disk (`filePath != null`).
const int kGenerationHistorySavedMaxCount = 60;
const int kGenerationHistorySavedMaxBytes = 160 * 1024 * 1024;

/// Hard retention ceiling even when auto-save is off (unsaved images).
const int kGenerationHistoryHardMaxCount = 160;
const int kGenerationHistoryHardMaxBytes = 320 * 1024 * 1024;

/// Bounds in-memory generation history to prevent unbounded RAM growth over long
/// sessions while protecting active/pinned/recent images and prioritizing
/// eviction of already-saved entries (which remain permanently in the gallery).
List<GeneratedImage> trimGenerationHistory(
  List<GeneratedImage> history, {
  Set<String> protectedIds = const {},
  int minRetainedImages = kGenerationHistoryMinRetainedImages,
  int comparisonRetentionCount = kGenerationHistoryComparisonRetentionCount,
  int maxComparisonBytes = kGenerationHistoryMaxComparisonBytes,
  int savedMaxCount = kGenerationHistorySavedMaxCount,
  int savedMaxBytes = kGenerationHistorySavedMaxBytes,
  int hardMaxCount = kGenerationHistoryHardMaxCount,
  int hardMaxBytes = kGenerationHistoryHardMaxBytes,
}) {
  if (history.isEmpty) return history;
  final kept = <GeneratedImage>[];
  final seen = <String>{};
  var usedBytes = 0;
  var usedComparisonBytes = 0;
  var changed = false;

  for (var i = 0; i < history.length; i++) {
    var entry = history[i];
    if (!seen.add(entry.id)) {
      changed = true;
      continue;
    }

    final isProtected = protectedIds.contains(entry.id);
    final inMinWindow = kept.length < minRetainedImages;
    final compBytes =
        (entry.originalBytes?.length ?? 0) +
        (entry.inpaintMaskBytes?.length ?? 0);
    if (!isProtected &&
        kept.length >= comparisonRetentionCount &&
        compBytes > 0) {
      if (usedComparisonBytes + compBytes > maxComparisonBytes) {
        entry = entry.copyWith(clearComparisonBytes: true);
        changed = true;
      } else {
        usedComparisonBytes += compBytes;
      }
    }

    final entryBytes =
        entry.bytes.length +
        (entry.retrySaveBytes?.length ?? 0) +
        (entry.originalBytes?.length ?? 0) +
        (entry.inpaintMaskBytes?.length ?? 0);

    if (!isProtected && !inMinWindow) {
      final isSaved = entry.filePath != null && entry.filePath!.isNotEmpty;
      final overBudget = isSaved
          ? (kept.length >= savedMaxCount ||
                usedBytes + entryBytes > savedMaxBytes)
          : (kept.length >= hardMaxCount ||
                usedBytes + entryBytes > hardMaxBytes);
      if (overBudget) {
        changed = true;
        continue;
      }
    }

    usedBytes += entryBytes;
    kept.add(entry);
  }

  return changed ? kept : history;
}
