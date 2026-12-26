import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../../../core/utils/nai_resolution_adapter.dart';
import '../gallery/nai_image_metadata.dart';
import 'image_operation.dart';
import 'image_params.dart';

enum GeneratedImageKind { completed, failedStreamSnapshot }

/// 生成的图像（带唯一ID）
class GeneratedImage {
  final String id;
  final Uint8List bytes;

  /// Only retained when auto-save failed after adding request metadata.
  /// The canvas still displays the unmodified server response.
  final Uint8List? retrySaveBytes;
  Uint8List get bytesForSave => retrySaveBytes ?? bytes;
  final DateTime createdAt;
  final int width;
  final int height;
  final GeneratedImageKind kind;
  final NaiImageMetadata? metadata;
  final int? seed;
  final ImageOperation? operation;
  final Uint8List? originalBytes;

  /// Frozen full-source mask from this inpaint request, for OLD comparison.
  final Uint8List? inpaintMaskBytes;

  /// Display-only source inserted before the three new variation images.
  final bool isVariationOriginal;

  /// 已保存的文件路径（如果有）
  /// 当图像被保存到磁盘后，此字段会被填充
  final String? filePath;

  /// 所属生成运行 ID（同一批次分组的依据；外部登记图可为 null）。
  final int? generationRunId;

  /// 批次内槽位序号（0-based，按生成顺序稳定排序）。
  final int? batchIndex;

  GeneratedImage({
    required this.id,
    required this.bytes,
    this.retrySaveBytes,
    required this.width,
    required this.height,
    DateTime? createdAt,
    this.kind = GeneratedImageKind.completed,
    this.metadata,
    this.seed,
    this.operation,
    this.originalBytes,
    this.inpaintMaskBytes,
    this.isVariationOriginal = false,
    this.filePath,
    this.generationRunId,
    this.batchIndex,
  }) : createdAt = createdAt ?? DateTime.now();

  /// 创建新的生成图像（自动生成ID）
  factory GeneratedImage.create(
    Uint8List bytes, {
    required int width,
    required int height,
    GeneratedImageKind kind = GeneratedImageKind.completed,
    NaiImageMetadata? metadata,
    ImageParams? sourceParams,
    ImageOperation? operation,
    Uint8List? originalBytes,
    int? generationRunId,
    int? batchIndex,
    bool isVariationOriginal = false,
  }) {
    final encodedSize = NaiResolutionAdapter.readImageSize(bytes);
    return GeneratedImage(
      id: const Uuid().v4(),
      bytes: bytes,
      width: encodedSize?.$1 ?? width,
      height: encodedSize?.$2 ?? height,
      kind: kind,
      metadata: metadata,
      seed:
          metadata?.seed ??
          (sourceParams != null &&
                  sourceParams.nSamples == 1 &&
                  sourceParams.seed >= 0
              ? sourceParams.seed
              : null),
      operation:
          operation ??
          (sourceParams == null
              ? null
              : ImageOperation.fromParams(sourceParams)),
      originalBytes: _snapshot(originalBytes ?? sourceParams?.sourceImage),
      inpaintMaskBytes: sourceParams?.action == ImageGenerationAction.infill
          ? _snapshot(sourceParams?.maskImage)
          : null,
      isVariationOriginal: isVariationOriginal,
      generationRunId: generationRunId,
      batchIndex: batchIndex,
    );
  }

  /// 创建已保存到文件的图像副本
  GeneratedImage copyWithFilePath(String path, {Uint8List? savedBytes}) =>
      withSavePayload(savedBytes ?? bytesForSave, filePath: path);

  /// A sequence retries the exact prepared PNG, even before it has a path.
  GeneratedImage withSavePayload(Uint8List payload, {String? filePath}) {
    return GeneratedImage(
      id: id,
      bytes: payload,
      width: width,
      height: height,
      createdAt: createdAt,
      kind: kind,
      metadata: metadata,
      seed: seed,
      filePath: filePath,
      operation: operation,
      originalBytes: originalBytes,
      inpaintMaskBytes: inpaintMaskBytes,
      isVariationOriginal: isVariationOriginal,
      generationRunId: generationRunId,
      batchIndex: batchIndex,
    );
  }

  /// 回填批次归属（生成服务产出的图像由 provider 统一打 runId/batchIndex），
  /// 或在超出内存预算时释放旧条目的对比快照字节。
  GeneratedImage copyWith({
    Uint8List? retrySaveBytes,
    int? generationRunId,
    int? batchIndex,
    bool clearComparisonBytes = false,
  }) {
    return GeneratedImage(
      id: id,
      bytes: bytes,
      retrySaveBytes: retrySaveBytes ?? this.retrySaveBytes,
      width: width,
      height: height,
      createdAt: createdAt,
      kind: kind,
      metadata: metadata,
      seed: seed,
      filePath: filePath,
      operation: operation,
      originalBytes: clearComparisonBytes ? null : originalBytes,
      inpaintMaskBytes: clearComparisonBytes ? null : inpaintMaskBytes,
      isVariationOriginal: isVariationOriginal,
      generationRunId: generationRunId ?? this.generationRunId,
      batchIndex: batchIndex ?? this.batchIndex,
    );
  }

  /// 获取宽高比
  double get aspectRatio => width / height;

  bool get isFailedStreamSnapshot =>
      kind == GeneratedImageKind.failedStreamSnapshot;

  bool get canCompareOriginal =>
      !isFailedStreamSnapshot &&
      !isVariationOriginal &&
      originalBytes?.isNotEmpty == true;

  static Uint8List? _snapshot(Uint8List? bytes) =>
      bytes == null ? null : Uint8List.fromList(bytes);

  bool get canSave => kind == GeneratedImageKind.completed;

  bool get canFavorite => kind == GeneratedImageKind.completed;

  bool get canUseAsGenerationInput => kind == GeneratedImageKind.completed;

  bool get canBulkSelect => kind == GeneratedImageKind.completed;

  bool get canDrag => kind == GeneratedImageKind.completed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeneratedImage &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
