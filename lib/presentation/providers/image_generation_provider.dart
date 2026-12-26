import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import '../../data/models/image/image_operation.dart';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:image/image.dart' as img;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/network/generation_failure.dart';
import '../../core/network/request_builders/nai_image_request_builder.dart'
    show VibeEncodingFailure;
import '../../core/services/anlas_calculator.dart';
import '../../core/services/desktop_app_shutdown_service.dart';
import '../../core/utils/localization_extension.dart';
import 'generation/image_workflow_controller.dart';
import 'generation/local_upscale_provider.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/image_save_utils.dart';
import '../../core/utils/image_share_sanitizer.dart';
import '../../core/utils/inpaint_mask_utils.dart';
import '../../core/utils/nai_resolution_adapter.dart';
import '../../core/utils/pica_lanczos_resizer.dart';
import '../../core/utils/prompt_input_normalization.dart';
import '../../core/utils/prompt_preset_resolution.dart';
import '../../core/services/character_conversion_service.dart';
import '../../data/services/image_metadata_service.dart';
import '../../data/services/gallery/gallery_image_writer.dart';
import '../../data/models/upscale/local_upscale_models.dart';
import '../../data/datasources/remote/nai_image_generation_api_service.dart';
import '../../data/models/character/character_prompt.dart' as ui_character;

import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/image/image_params.dart';
import '../../data/models/image/image_stream_chunk.dart';
import '../../data/repositories/gallery_folder_repository.dart';
import '../../data/services/statistics_cache_service.dart';
import '../utils/official_image_variations.dart';
import 'alias_resolver_service.dart';
import 'character_prompt_provider.dart';
import '../../data/providers/auth_provider.dart';
import 'canvas_settings_provider.dart';
import 'image_save_settings_provider.dart';
import 'local_gallery_provider.dart';
import 'pill_roll_coordinator.dart';
import 'pill_workspace_provider.dart';
import 'quality_preset_provider.dart';
import 'subscription_provider.dart';
import 'tips_provider.dart';
import 'uc_preset_provider.dart';

import 'generation/generation_models.dart';
import 'generation/generation_params_notifier.dart';
import 'generation/generation_settings_notifiers.dart';

export 'generation/generation_models.dart';
export 'generation/generation_params_notifier.dart';
export 'generation/generation_auxiliary_notifiers.dart';
export 'generation/generation_settings_notifiers.dart';
export 'generation/reference_panel_notifier.dart';

// Simplified ImageGenerationProvider - new exports
export 'generation/image_generation_service.dart';
export 'generation/batch_generation_notifier.dart';
export 'generation/stream_generation_notifier.dart';
export 'generation/metadata_preload_notifier.dart';
export 'generation/retry_policy_notifier.dart';

part 'image_generation_provider.g.dart';

typedef CreatorFrame = ({GeneratedImage image, ImageParams params});

class GenerationRetryRequest {
  const GenerationRetryRequest({
    required this.params,
    required this.count,
    required this.workflow,
    required this.accountId,
    this.operation,
    this.original,
  });
  final ImageParams params;
  final int count;
  final ImageWorkflowState workflow;
  final String? accountId;
  final ImageOperation? operation;
  final GeneratedImage? original;

  GenerationRetryRequest withParams(ImageParams value) =>
      GenerationRetryRequest(
        params: value,
        count: count,
        workflow: workflow,
        accountId: accountId,
        operation: operation,
        original: original,
      );
}

class _RememberedStreamPreview {
  const _RememberedStreamPreview({
    required this.bytes,
    required this.params,
    this.inpaintPreviewPlacement,
  });

  final Uint8List bytes;
  final ImageParams params;
  final InpaintStreamPreviewPlacement? inpaintPreviewPlacement;
}

/// Separate canvas, progress, cancellation and retry state. Only the account,
/// billing and transport are shared with the main generation provider.
final styleGenerationProvider =
    NotifierProvider<ImageGenerationNotifier, ImageGenerationState>(
      _StyleGenerationNotifier.new,
    );

class _StyleGenerationNotifier extends ImageGenerationNotifier {
  @override
  bool get _style => true;
}

/// 图像生成状态 Notifier
@Riverpod(keepAlive: true)
class ImageGenerationNotifier extends _$ImageGenerationNotifier {
  bool get _style => false;

  bool get _otherCanvasBusy {
    final other = _style
        ? imageGenerationNotifierProvider
        : styleGenerationProvider;
    return ref.exists(other) && ref.read(other).isGenerating;
  }

  @override
  ImageGenerationState build() {
    ref.onDispose(() {
      _disposed = true;
      _invalidateGenerationRun();
    });
    return const ImageGenerationState();
  }

  void _retainSharePreparationCacheForCurrentHistory() {
    if (_style) return;
    final retainedImageIds = <String>{
      for (final image in state.currentImages) image.id,
      for (final image in state.history) image.id,
    };
    unawaited(
      ShareImagePreparationService.instance.retainHistoryImageIds(
        retainedImageIds,
      ),
    );
  }

  static const int _randomSeedExclusiveUpperBound = 4294967295;

  bool _isCancelled = false;
  bool _disposed = false;
  int _generationRunCounter = 0;
  int _activeGenerationRunId = 0;
  ImageOperation? _activeImageOperation;
  UpscaleWorkflowSettings? _activeLocalEnhance;
  // Covers the handoff from publishing the last enhanced slot to the normal
  // batch save. A synchronous cancel in that window takes over the save once.
  bool _enhancementAwaitingCommit = false;
  GenerationRetryRequest? _lastRequest;
  GenerationRetryRequest? get lastRequest => _lastRequest;

  Future<void> retry(GenerationRetryRequest request) => _withPostBillingRefresh(
    () => _generate(
      request.params,
      imagesPerRequestOverride: request.count,
      operation: request.operation,
      variationOriginal: request.original,
      workflowOverride: request.workflow,
      retry: true,
    ),
  );
  // Completed slots belong to this run until published or handed to local
  // enhancement. Preview frames never enter this map.
  final _pendingFinalImages = <int, GeneratedImage>{};
  final Map<String, _RememberedStreamPreview> _streamPreviewsForSnapshots =
      <String, _RememberedStreamPreview>{};
  final Set<String> _failedStreamSnapshotKeys = <String>{};

  int _startGenerationRun({ImageOperation? operation}) {
    _activeImageOperation = operation;
    _activeLocalEnhance = null;
    _enhancementAwaitingCommit = false;
    _pendingFinalImages.clear();
    _isCancelled = false;
    _lastRequest = null;
    _activeGenerationRunId = ++_generationRunCounter;
    _streamPreviewsForSnapshots.clear();
    _failedStreamSnapshotKeys.clear();
    return _activeGenerationRunId;
  }

  void _invalidateGenerationRun() {
    _isCancelled = true;
    _activeGenerationRunId = ++_generationRunCounter;
  }

  bool _isCurrentGenerationRun(int generationRunId) =>
      generationRunId == _activeGenerationRunId;

  bool _shouldAbortGenerationRun(int generationRunId) =>
      _isCancelled || !_isCurrentGenerationRun(generationRunId);

  Future<void> _emitBatchEvent(
    GenerationBatchCallback? callback,
    GenerationBatchEvent event,
  ) async {
    if (callback == null) return;
    try {
      await callback(event);
    } catch (error, stackTrace) {
      AppLogger.e(
        'Generation batch callback failed',
        error,
        stackTrace,
        'Generation',
      );
    }
  }

  ImageParams _materializeRandomSeed(ImageParams params) {
    if (params.seed != -1) return params;

    return params.copyWith(
      seed: Random().nextInt(_randomSeedExclusiveUpperBound),
    );
  }

  String _streamSnapshotKey(int generationRunId, int imageNumber) =>
      '$generationRunId:$imageNumber';

  void _rememberStreamPreview({
    required Uint8List bytes,
    required ImageParams params,
    required int generationRunId,
    required int imageNumber,
    InpaintStreamPreviewPlacement? inpaintPreviewPlacement,
  }) {
    if (_shouldAbortGenerationRun(generationRunId) || bytes.isEmpty) {
      return;
    }

    _streamPreviewsForSnapshots[_streamSnapshotKey(
      generationRunId,
      imageNumber,
    )] = _RememberedStreamPreview(
      bytes: Uint8List.fromList(bytes),
      params: params,
      inpaintPreviewPlacement: inpaintPreviewPlacement?.copyWith(
        sourceImage: Uint8List.fromList(inpaintPreviewPlacement.sourceImage),
        maskImage: inpaintPreviewPlacement.maskImage == null
            ? null
            : Uint8List.fromList(inpaintPreviewPlacement.maskImage!),
      ),
    );
  }

  void _clearRememberedStreamPreview({int? generationRunId, int? imageNumber}) {
    if (generationRunId != null && imageNumber != null) {
      _streamPreviewsForSnapshots.remove(
        _streamSnapshotKey(generationRunId, imageNumber),
      );
      return;
    }

    _streamPreviewsForSnapshots.clear();
  }

  bool _appendFailedStreamSnapshotToHistory({
    required int generationRunId,
    required int imageNumber,
  }) {
    if (!_isCurrentGenerationRun(generationRunId)) return false;

    final key = _streamSnapshotKey(generationRunId, imageNumber);
    final rememberedPreview = _streamPreviewsForSnapshots[key];
    if (rememberedPreview == null || rememberedPreview.bytes.isEmpty) {
      return false;
    }
    if (!_failedStreamSnapshotKeys.add(key)) return false;

    final previewBytes = _materializeRememberedStreamPreview(rememberedPreview);
    final params = rememberedPreview.params;
    final resolvedSize =
        _resolveImageSize(
          previewBytes,
          width: rememberedPreview.inpaintPreviewPlacement == null
              ? params.width
              : null,
          height: rememberedPreview.inpaintPreviewPlacement == null
              ? params.height
              : null,
        ) ??
        (params.width, params.height);
    final snapshot = GeneratedImage.create(
      previewBytes,
      width: resolvedSize.$1,
      height: resolvedSize.$2,
      kind: GeneratedImageKind.failedStreamSnapshot,
      sourceParams: params,
      operation: _activeImageOperation,
      metadata: _metadataFromParams(
        params,
        outputWidth: resolvedSize.$1,
        outputHeight: resolvedSize.$2,
      ),
      generationRunId: generationRunId,
      batchIndex: imageNumber - 1,
    );

    state = state.copyWith(
      history: _boundedHistory([snapshot, ...state.history]),
      clearStreamPreview: true,
    );
    _retainSharePreparationCacheForCurrentHistory();
    _clearRememberedStreamPreview(
      generationRunId: generationRunId,
      imageNumber: imageNumber,
    );
    return true;
  }

  Uint8List _materializeRememberedStreamPreview(
    _RememberedStreamPreview rememberedPreview,
  ) {
    final placement = rememberedPreview.inpaintPreviewPlacement;
    if (placement == null || !placement.isValid) {
      return rememberedPreview.bytes;
    }

    final materialized = _compositeInpaintStreamPreview(
      previewBytes: rememberedPreview.bytes,
      inpaintPreviewPlacement: placement,
    );
    return materialized ?? rememberedPreview.bytes;
  }

  Uint8List? _compositeInpaintStreamPreview({
    required Uint8List previewBytes,
    required InpaintStreamPreviewPlacement inpaintPreviewPlacement,
  }) {
    final source = img.decodeImage(inpaintPreviewPlacement.sourceImage);
    final preview = img.decodeImage(previewBytes);
    final mask = inpaintPreviewPlacement.maskImage == null
        ? null
        : img.decodeImage(inpaintPreviewPlacement.maskImage!);
    if (source == null || preview == null) {
      return null;
    }

    final dstX = (inpaintPreviewPlacement.xPercent * source.width)
        .round()
        .clamp(0, max(0, source.width - 1))
        .toInt();
    final dstY = (inpaintPreviewPlacement.yPercent * source.height)
        .round()
        .clamp(0, max(0, source.height - 1))
        .toInt();
    final dstW = (inpaintPreviewPlacement.widthPercent * source.width)
        .round()
        .clamp(1, max(1, source.width - dstX))
        .toInt();
    final dstH = (inpaintPreviewPlacement.heightPercent * source.height)
        .round()
        .clamp(1, max(1, source.height - dstY))
        .toInt();

    final img.Image resizedPreview;
    final img.Image? resizedMask;
    if (mask == null) {
      resizedPreview = PicaLanczosResizer.resizeImage(
        preview,
        width: dstW,
        height: dstH,
      );
      resizedMask = null;
    } else {
      final requestPreview = PicaLanczosResizer.resizeImage(
        preview,
        width: mask.width,
        height: mask.height,
      );
      final requestPatch = InpaintMaskUtils.applyCompositeMaskToGeneratedImage(
        requestPreview,
        mask,
      );
      resizedPreview = PicaLanczosResizer.resizeImage(
        requestPatch,
        width: dstW,
        height: dstH,
      );
      resizedMask = null;
    }
    final composed = img.Image.from(source, noAnimation: true);
    img.compositeImage(
      composed,
      resizedPreview,
      dstX: dstX,
      dstY: dstY,
      dstW: dstW,
      dstH: dstH,
      mask: resizedMask,
      blend: mask == null ? img.BlendMode.direct : img.BlendMode.alpha,
    );

    return Uint8List.fromList(img.encodePng(composed, level: 1));
  }

  bool _appendFailedStreamSnapshotsForCurrentSlots(int generationRunId) {
    var appended = false;
    final slots = state.streamPreviewSlots;
    if (slots.isNotEmpty) {
      for (final slot in slots.reversed) {
        appended =
            _appendFailedStreamSnapshotToHistory(
              generationRunId: generationRunId,
              imageNumber: slot.imageNumber,
            ) ||
            appended;
      }
      return appended;
    }

    if (state.currentImage > 0) {
      appended = _appendFailedStreamSnapshotToHistory(
        generationRunId: generationRunId,
        imageNumber: state.currentImage,
      );
    }
    return appended;
  }

  List<StreamPreviewSlot> _replaceStreamPreviewSlot(
    List<StreamPreviewSlot> slots,
    StreamPreviewSlot replacement,
  ) {
    var replaced = false;
    final updated = <StreamPreviewSlot>[
      for (final slot in slots)
        if (slot.imageNumber == replacement.imageNumber) replacement else slot,
    ];
    replaced = slots.any((slot) => slot.imageNumber == replacement.imageNumber);
    if (!replaced) updated.add(replacement);

    return updated..sort((a, b) => a.imageNumber.compareTo(b.imageNumber));
  }

  NaiImageMetadata _metadataFromParams(
    ImageParams params, {
    int? outputWidth,
    int? outputHeight,
  }) {
    assert(
      (outputWidth == null) == (outputHeight == null),
      'Output width and height must be provided together.',
    );
    final metadataParams = outputWidth != null && outputHeight != null
        ? params.copyWith(width: outputWidth, height: outputHeight)
        : params;
    final (charCaptions, charNegCaptions) = _buildCharacterCaptions(
      metadataParams,
    );
    final commentJson = ImageSaveUtils.buildCommentJson(
      params: metadataParams,
      actualSeed: metadataParams.seed,
      charCaptions: charCaptions,
      charNegCaptions: charNegCaptions,
      useCoords: metadataParams.useCoords,
    );
    final rawJson = jsonEncode(commentJson);
    return NaiImageMetadata.fromNaiComment({
      'Comment': rawJson,
      'Software': 'NovelAI',
      'Source': _modelSourceName(metadataParams.model),
    }, rawJson: rawJson);
  }

  (
    List<Map<String, dynamic>> charCaptions,
    List<Map<String, dynamic>> charNegCaptions,
  )
  _buildCharacterCaptions(ImageParams params) {
    final charCaptions = <Map<String, dynamic>>[];
    final charNegCaptions = <Map<String, dynamic>>[];

    for (final char in params.effectiveCharactersForRequest) {
      final useCharacterPosition =
          params.useCoords && char.positionX != null && char.positionY != null;
      final x = useCharacterPosition ? char.positionX!.clamp(0.0, 1.0) : 0.5;
      final y = useCharacterPosition ? char.positionY!.clamp(0.0, 1.0) : 0.5;
      charCaptions.add({
        'char_caption': char.prompt,
        'centers': [
          {'x': x, 'y': y},
        ],
      });
      charNegCaptions.add({
        'char_caption': char.negativePrompt,
        'centers': [
          {'x': x, 'y': y},
        ],
      });
    }

    return (charCaptions, charNegCaptions);
  }

  String _modelSourceName(String model) {
    if (model.contains('diffusion-5')) {
      if (model.contains('curated')) {
        return 'NovelAI Diffusion V5 Curated';
      }
      return 'NovelAI Diffusion V5 Full';
    }
    if (model.contains('diffusion-4-5')) {
      if (model.contains('curated')) {
        return 'NovelAI Diffusion V4.5 Curated';
      }
      return 'NovelAI Diffusion V4.5 Full';
    }
    if (model.contains('diffusion-4')) {
      if (model.contains('curated')) {
        return 'NovelAI Diffusion V4 Curated';
      }
      return 'NovelAI Diffusion V4 Full';
    }
    if (model.contains('furry') && model.contains('-3')) {
      return 'NovelAI Furry Diffusion V3';
    }
    if (model.contains('diffusion-3')) {
      return 'NovelAI Diffusion V3';
    }
    if (model.contains('diffusion-2')) {
      return 'NovelAI Diffusion V2';
    }
    if (model.contains('furry')) {
      return 'NovelAI Furry Diffusion';
    }
    return 'NovelAI';
  }

  Future<ImageParams?> _prepareVibesForGeneration(
    ImageParams params, {
    required int generationRunId,
    bool syncCurrentState = true,
  }) async {
    if (!AnlasCalculator.usesVibeReferences(params)) {
      return params;
    }

    String? account() => ref.exists(authNotifierProvider)
        ? ref.read(authNotifierProvider).accountId
        : null;
    final owner = account();
    bool isCurrent() =>
        !_shouldAbortGenerationRun(generationRunId) && account() == owner;
    final notifier = ref.read(generationParamsNotifierProvider.notifier);
    final encodedVibes = await notifier.ensureVibeReferencesEncoded(
      params.vibeReferencesV4,
      model: params.model,
      requestParams: params,
      syncCurrentState: syncCurrentState,
      isCurrent: isCurrent,
    );

    if (_shouldAbortGenerationRun(generationRunId)) return null;
    if (account() != owner) {
      _lastRequest = null;
      cancel();
      return null;
    }
    if (identical(encodedVibes, params.vibeReferencesV4)) {
      return params;
    }

    return params.copyWith(vibeReferencesV4: encodedVibes);
  }

  Future<ImageParams?> _prepareGenerationParams(
    ImageParams params,
    int generationRunId, {
    bool preserveSnapshot = false,
    PromptPresetResolution Function(ImageParams)? resolvePresets,
  }) async {
    try {
      return await _prepareVibesForGeneration(
        preserveSnapshot
            ? params
            : preparePromptParams(params, resolvePresets: resolvePresets),
        generationRunId: generationRunId,
        syncCurrentState: !preserveSnapshot,
      );
    } catch (error) {
      // 准备参数时占位已经出现；失败必须结束加载，旧请求不能改写新请求。
      if (!_shouldAbortGenerationRun(generationRunId)) {
        // A rejected reference is not a submitted prompt snapshot. Repeating
        // the incomplete snapshot would also skip prompt preparation.
        _lastRequest = null;
        state = state.copyWith(
          status: GenerationStatus.error,
          errorMessage: error.toString(),
          progress: 0.0,
          currentImage: 0,
          totalImages: 0,
          clearStreamPreview: true,
        );
      }
      return null;
    }
  }

  PromptPresetResolution Function(ImageParams) _capturePromptPresets(
    String model,
  ) {
    final qualityState = ref.read(qualityPresetNotifierProvider);
    final qualityContent = ref
        .read(qualityPresetNotifierProvider.notifier)
        .getEffectiveContent(model);
    final ucState = ref.read(ucPresetNotifierProvider);
    final ucPresetContent = ref
        .read(ucPresetNotifierProvider.notifier)
        .getEffectiveContent(model);

    return (params) => resolvePromptPresetSettings(
      model: model,
      prompt: params.prompt,
      negativePrompt: params.negativePrompt,
      qualityMode: qualityState.mode,
      qualityContent: qualityContent,
      ucPresetType: ucState.presetType,
      ucPresetContent: ucPresetContent,
      useCustomUcPreset: ucState.isCustom,
    );
  }

  /// 请求副本管线：别名 → 固定词 → 预设 → 角色转换 → SD 转换 → 格式化。
  /// 批次循环每批重跑，让重 roll 的块实例投影逐张生效；
  /// vibes 编码（`_prepareVibesForGeneration`）不在其中，只跑一次。
  ImageParams preparePromptParams(
    ImageParams params, {
    bool useParamsCharacters = false,
    bool useParamsQualityPreset = false,
    bool useParamsUcPreset = false,
    PromptPresetResolution Function(ImageParams)? resolvePresets,
  }) {
    var effectiveParams = params;

    // 解析别名（将 <词库名> 展开为实际内容）
    final aliasResolver = ref.read(aliasResolverServiceProvider.notifier);
    final promptWithAliases = aliasResolver.resolveAliases(
      effectiveParams.prompt,
    );
    final negativeWithAliases = aliasResolver.resolveAliases(
      effectiveParams.negativePrompt,
    );
    if (promptWithAliases != effectiveParams.prompt ||
        negativeWithAliases != effectiveParams.negativePrompt) {
      AppLogger.d('Resolved aliases in prompts', 'AliasResolver');
      effectiveParams = effectiveParams.copyWith(
        prompt: promptWithAliases,
        negativePrompt: negativeWithAliases,
      );
    }

    final presetResolution = useParamsQualityPreset && useParamsUcPreset
        ? null
        : (resolvePresets ?? _capturePromptPresets(params.model))(
            effectiveParams,
          );
    if (presetResolution != null) {
      effectiveParams = effectiveParams.copyWith(
        prompt: useParamsQualityPreset
            ? effectiveParams.prompt
            : presetResolution.prompt,
        negativePrompt: useParamsUcPreset
            ? effectiveParams.negativePrompt
            : presetResolution.negativePrompt,
      );
    }

    final characterConfig = useParamsCharacters
        ? null
        : ref.read(characterPromptNotifierProvider);
    final apiCharacters = useParamsCharacters
        ? [
            for (final character in effectiveParams.characters)
              character.copyWith(
                prompt: aliasResolver.resolveAliases(character.prompt),
                negativePrompt: aliasResolver.resolveAliases(
                  character.negativePrompt,
                ),
              ),
          ]
        : _convertCharactersToApiFormat(characterConfig!);

    final autoFormat = ref.read(autoFormatPromptSettingsProvider);
    final sdAutoConvert = ref.read(sdSyntaxAutoConvertSettingsProvider);
    String normalize(String text) => PromptInputNormalization.normalize(
      text,
      autoFormat: autoFormat,
      sdAutoConvert: sdAutoConvert,
    ).text;

    // NAI 官方预设保持为 API 开关；自定义预设展开成显式提示词，避免官方预设重复生效。
    return effectiveParams
        .copyWith(
          prompt: normalize(effectiveParams.prompt),
          negativePrompt: normalize(effectiveParams.negativePrompt),
          qualityToggle: useParamsQualityPreset
              ? effectiveParams.effectiveQualityToggle
              : presetResolution!.qualityToggle,
          qualityTagPreset: useParamsQualityPreset
              ? effectiveParams.effectiveQualityTagPreset
              : presetResolution!.qualityTagPreset,
          ucPreset: useParamsUcPreset
              ? effectiveParams.ucPreset
              : presetResolution!.ucPreset,
          characters: [
            for (final character in apiCharacters)
              character.copyWith(
                prompt: normalize(character.prompt),
                negativePrompt: normalize(character.negativePrompt),
              ),
          ],
          useCoords:
              apiCharacters.isNotEmpty &&
              (useParamsCharacters
                  ? effectiveParams.useCoords
                  : !characterConfig!.globalAiChoice),
        )
        .constrainedForModel;
  }

  Future<void> generate(
    ImageParams params, {
    GenerationBatchCallback? onBatchEvent,
    int? imagesPerRequestOverride,
    ImageOperation? operation,
    ImageWorkflowState? workflowOverride,
  }) => _withPostBillingRefresh(
    () => _generate(
      params,
      onBatchEvent: onBatchEvent,
      imagesPerRequestOverride: imagesPerRequestOverride,
      operation: operation,
      workflowOverride: workflowOverride,
    ),
  );

  /// 探索页手动生成：不继承主画布临时工具（增强/超分），并强制单张请求。
  Future<void> generateForExploreManual(
    ImageParams params, {
    GenerationBatchCallback? onBatchEvent,
    required ImageWorkflowState workflow,
  }) => _withPostBillingRefresh(
    () => _generate(
      params,
      onBatchEvent: onBatchEvent,
      imagesPerRequestOverride: 1,
      workflowOverride: workflow,
    ),
  );

  /// Official source-based action. Batch preferences and draft prompt lanes
  /// do not participate, and the original is displayed without saving it again.
  Future<void> generateOfficialVariations(
    ImageParams params, {
    required GeneratedImage original,
  }) => _withPostBillingRefresh(
    () => _generate(
      params.copyWith(nSamples: 1),
      imagesPerRequestOverride: OfficialImageVariations.count,
      operation: ImageOperation.variations,
      variationOriginal: original,
    ),
  );

  /// Frozen source-image generation does not synchronize or roll the sidebar.
  Future<void> generateSourceImage(
    ImageParams params, {
    required ImageOperation operation,
    GeneratedImage? original,
    GenerationBatchCallback? onBatchEvent,
  }) => _withPostBillingRefresh(
    () => _generate(
      params.copyWith(nSamples: 1),
      imagesPerRequestOverride: operation == ImageOperation.variations
          ? OfficialImageVariations.count
          : 1,
      operation: operation,
      variationOriginal: operation == ImageOperation.variations
          ? original
          : null,
      onBatchEvent: onBatchEvent,
      preservePromptSnapshot: true,
    ),
  );

  /// 探索任务专用生成入口（画风探索阶段 B）：单张、强制 nSamples=1、
  /// 随机种子实体化后把真实 seed 随结果带回；**不清空主 UI 当前图、
  /// 不触发全局 roll**（探索 runner 自控 roll 节奏）。
  /// 失败/取消返回 null，错误信息留在 `state.errorMessage`。
  ///
  /// 与 [generate] 共享冷却门禁、提示词管线与 vibe 编码；
  /// 但绕开批次分支（批次循环按 imagesPerRequest 共享提示词，
  /// 探索每张候选有独立 roll 快照，不能共用）。
  Future<ExploreGenerationResult?> generateForExplore(ImageParams params) {
    return _withPostBillingRefresh(() => _generateForExplore(params));
  }

  /// Hand the exact bytes and resolved parameters to the session. A failed
  /// disk write must be retryable without another generation request.
  Future<CreatorFrame?> generateCreatorFrame(ImageParams snapshot) async {
    if (_style) throw StateError('Main canvas required');
    CreatorFrame? frame;
    await _withPostBillingRefresh(
      () => _generateForExplore(
        snapshot.copyWith(seed: -1, nSamples: 1),
        onCreatorFrame: (result) => frame = result,
      ),
    );
    return frame;
  }

  Future<GeneratedImage> saveCreatorFrame(CreatorFrame frame) async {
    final current = state.findImageById(frame.image.id);
    final path = current?.filePath;
    if (current != null &&
        path != null &&
        await GalleryImageWriter.matches(path, current.bytes)) {
      return current;
    }
    final saved = await _saveImagesToGallery(
      [frame.image],
      frame.params,
      saveImages: true,
      freezeSequenceFrame: true,
    );
    return saved.single;
  }

  /// Independent style drafts own their characters, presets and references.
  /// Return the resolved snapshot so subsequent draws can reuse encoded vibes.
  Future<ExploreGenerationResult?> generateStyleSnapshot(
    ImageParams params, {
    required void Function(ImageParams) onPrepared,
  }) {
    if (!_style) {
      throw StateError('Use styleGenerationProvider for style drafts');
    }
    final snapshot = preparePromptParams(
      params.copyWith(nSamples: 1),
      useParamsCharacters: true,
      useParamsQualityPreset: true,
      useParamsUcPreset: true,
    );
    return _withPostBillingRefresh(
      () => _generateForExplore(snapshot, onPrepared: onPrepared),
    );
  }

  /// 生成结束后的余额刷新包裹：无论成败都调度一次余额刷新——
  /// 失败/取消的请求服务端也可能已部分计费，刷新让余额尽快回到真实值。
  Future<T> _withPostBillingRefresh<T>(Future<T> Function() body) {
    return body().whenComplete(() {
      // 独立测试/工具环境未启动订阅链路时，不应仅为刷新余额
      // 而触发认证和平台存储初始化。
      if (!_disposed && ref.exists(subscriptionNotifierProvider)) {
        ref
            .read(subscriptionNotifierProvider.notifier)
            .schedulePostBillingRefresh();
      }
    });
  }

  Future<ExploreGenerationResult?> _generateForExplore(
    ImageParams params, {
    void Function(ImageParams)? onPrepared,
    void Function(CreatorFrame)? onCreatorFrame,
  }) async {
    // 与 _generate 共用同一在途门禁：探索生成同样不得顶替
    // 当前 run 或把冷却计数花在注定被丢弃的调用上。
    if (state.isGenerating ||
        _otherCanvasBusy ||
        (ref.exists(imageWorkflowControllerProvider) &&
            ref.read(imageWorkflowControllerProvider).isToolRunning) ||
        (ref.exists(localUpscaleTaskProvider) &&
            ref.read(localUpscaleTaskProvider).running)) {
      return null;
    }

    final generationRunId = _startGenerationRun();

    // 不清空 currentImages：探索生成不该打断主 UI 当前图的展示；
    // 完成时 _generateSingle 会整体替换 currentImages（新列表实例），
    // 记账的 identical 判定与失败快照语义均不受影响。
    state = state.copyWith(
      generationRunId: generationRunId,
      status: GenerationStatus.generating,
      isSaving: false,
      progress: 0.0,
      currentImage: 1,
      totalImages: 1,
      clearStreamPreview: true,
      batchWidth: params.width,
      batchHeight: params.height,
    );

    final idsBefore = <String>{
      for (final image in state.currentImages) image.id,
      for (final image in state.history) image.id,
    };

    final stopwatch = Stopwatch()..start();
    final preparedParams = await _prepareGenerationParams(
      params.copyWith(nSamples: 1),
      generationRunId,
      preserveSnapshot: onPrepared != null || onCreatorFrame != null,
    );
    if (preparedParams == null || _shouldAbortGenerationRun(generationRunId)) {
      return null;
    }

    // 随机种子在进入请求前实体化，结果对象带回真实 seed（复现链）。
    final materializedParams = _materializeRandomSeed(preparedParams);
    final failure = await _generateSingle(
      materializedParams,
      1,
      1,
      generationRunId,
      onPrepared: onPrepared,
      onCreatorFrame: onCreatorFrame,
    );
    // A creator session must save a delivered frame before propagating a
    // late terminal status. Other explore callers receive the error directly.
    if (failure != null && failure.stopsRun && onCreatorFrame == null) {
      throw failure;
    }
    stopwatch.stop();

    // 与生成前快照比 id 找新图：currentImages 优先，history 兜底。
    if (_shouldAbortGenerationRun(generationRunId)) return null;
    final produced =
        _findNewCompletedImage(state.currentImages, idsBefore) ??
        _findNewCompletedImage(state.history, idsBefore);
    if (produced == null) {
      return null;
    }
    return ExploreGenerationResult(
      imageBytes: produced.bytes,
      filePath: produced.filePath,
      seed: materializedParams.seed,
      elapsedMs: stopwatch.elapsedMilliseconds,
      imageWidth: produced.width,
      imageHeight: produced.height,
    );
  }

  GeneratedImage? _findNewCompletedImage(
    List<GeneratedImage> images,
    Set<String> idsBefore,
  ) {
    for (final image in images) {
      if (!idsBefore.contains(image.id) && image.canSave) return image;
    }
    return null;
  }

  Future<void> _generate(
    ImageParams params, {
    GenerationBatchCallback? onBatchEvent,
    int? imagesPerRequestOverride,
    ImageOperation? operation,
    GeneratedImage? variationOriginal,
    ImageWorkflowState? workflowOverride,
    bool retry = false,
    bool preservePromptSnapshot = false,
  }) async {
    final preserveSnapshot = retry || preservePromptSnapshot;
    // 同步在途门禁：已有生成进行中时直接丢弃本次调用。
    // 必须先于冷却扣减与 _startGenerationRun——重入若走到 run 创建，
    // 会顶替当前 run 标识，使在途请求脱离取消/陈旧更新防护；
    // 取消后 isGenerating 已回落，cancel→重新生成不受影响。
    if (state.isGenerating ||
        _otherCanvasBusy ||
        (ref.exists(imageWorkflowControllerProvider) &&
            ref.read(imageWorkflowControllerProvider).isToolRunning) ||
        (ref.exists(localUpscaleTaskProvider) &&
            ref.read(localUpscaleTaskProvider).running)) {
      return;
    }

    final generationRunId = _startGenerationRun();
    final original = variationOriginal?.copyWith(
      generationRunId: generationRunId,
      batchIndex: -1,
    );
    List<GeneratedImage> withOriginal(List<GeneratedImage> images) => [
      if (original != null) original,
      ...images,
    ];

    _activeImageOperation = operation;
    // Explicit source actions already own their params. An unrelated canvas
    // tool (especially upscale) must not become their retry pricing mode.
    final requestWorkflow =
        workflowOverride ??
        (operation == null && ref.exists(imageWorkflowControllerProvider)
            ? ref.read(imageWorkflowControllerProvider)
            : null) ??
        const ImageWorkflowState();
    if (operation == null) {
      final workflow = requestWorkflow;
      if (workflow.isEnhance && workflow.enhance.localUpscale) {
        _activeLocalEnhance = workflow.upscale;
      }
    }
    // Freeze the buffers before the first await, including OLD's full-source mask.
    final effectiveParams = params.copyWith(
      sourceImage: params.sourceImage == null
          ? null
          : Uint8List.fromList(params.sourceImage!),
      maskImage: params.maskImage == null
          ? null
          : Uint8List.fromList(params.maskImage!),
    );

    final preparedPrompt =
        preserveSnapshot || operation == ImageOperation.variations;
    final resolvePresets = preparedPrompt
        ? null
        : _capturePromptPresets(params.model);

    // 只有没有新编辑的草稿才能在提交后重抽。
    Map<String, PillWorkspaceState> readPromptLanes() => {
      for (final scope in PillWorkspaceNotifier.activeScopes)
        if (ref.exists(pillWorkspaceProvider(scope)))
          scope: ref.read(pillWorkspaceProvider(scope)),
    };
    final promptCharacters = ref.read(characterPromptNotifierProvider);
    final promptLanes = readPromptLanes();

    final configuredBatchSize =
        imagesPerRequestOverride ?? ref.read(imagesPerRequestProvider) ?? 1;
    final batchSize = AnlasCalculator.batchSizeFor(
      effectiveParams,
      configuredBatchSize,
    );
    _lastRequest = GenerationRetryRequest(
      params: effectiveParams,
      count: batchSize,
      workflow: requestWorkflow,
      accountId: ref.exists(authNotifierProvider)
          ? ref.read(authNotifierProvider).accountId
          : null,
      operation: operation,
      original: variationOriginal,
    );
    state = state.copyWith(
      generationRunId: generationRunId,
      currentImages: withOriginal([]),
      isSaving: false,
      status: GenerationStatus.generating,
      progress: 0.0,
      currentImage: 1,
      totalImages: batchSize,
      clearStreamPreview: true,
      batchWidth: effectiveParams.width,
      batchHeight: effectiveParams.height,
    );

    Future<void> emit(
      GenerationBatchEventKind kind, {
      List<GeneratedImage> images = const [],
      ImageParams? actualParams,
      Object? error,
      int? elapsedMs,
    }) => _emitBatchEvent(
      onBatchEvent,
      GenerationBatchEvent(
        kind: kind,
        generationRunId: generationRunId,
        batchIndex: 0,
        slotStart: 1,
        slotCount: batchSize,
        totalSlots: batchSize,
        images: images,
        actualParams: actualParams,
        error: error,
        elapsedMs: elapsedMs,
      ),
    );

    const complete = GenerationBatchEventKind.complete;

    if (_activeLocalEnhance != null) {
      try {
        final models = await ref.read(localUpscaleModelsProvider.future);
        if (_shouldAbortGenerationRun(generationRunId)) return;
        if (!models.any(
          (model) =>
              model.installed && model.id == _activeLocalEnhance!.localModel,
        )) {
          _lastRequest = null;
          state = state.copyWith(
            status: GenerationStatus.error,
            errorMessage: currentL10n.localUpscale_notInstalled,
            clearStreamPreview: true,
          );
          await emit(complete, error: state.errorMessage);
          return;
        }
      } catch (_) {
        if (_shouldAbortGenerationRun(generationRunId)) return;
        _lastRequest = null;
        state = state.copyWith(
          status: GenerationStatus.error,
          errorMessage: currentL10n.localUpscale_modelMissing,
          clearStreamPreview: true,
        );
        return emit(complete, error: state.errorMessage);
      }
    }

    final preparedParams = await _prepareGenerationParams(
      effectiveParams,
      generationRunId,
      preserveSnapshot: preparedPrompt,
      resolvePresets: resolvePresets,
    );
    if (_shouldAbortGenerationRun(generationRunId)) return;
    if (preparedParams == null) {
      return emit(complete, error: state.errorMessage);
    }
    // 一次点击对应一次请求。多图共享一组参数，失败重试复用实际发送的种子。
    final ImageParams request;
    if (batchSize == 1) {
      request = _materializeRandomSeed(preparedParams.copyWith(nSamples: 1));
    } else if (operation == ImageOperation.variations &&
        (!retry || preparedParams.seed == -1)) {
      // Official variations pair the noise seed with its successor.
      final noiseSeed = Random().nextInt(_randomSeedExclusiveUpperBound);
      request = preparedParams.copyWith(
        nSamples: batchSize,
        seed: noiseSeed + 1,
        extraNoiseSeed: noiseSeed,
      );
    } else {
      request = _materializeRandomSeed(
        preparedParams.copyWith(nSamples: batchSize),
      );
    }
    _lastRequest = _lastRequest!.withParams(request);

    await emit(GenerationBatchEventKind.start);
    if (_shouldAbortGenerationRun(generationRunId)) {
      return emit(complete, error: 'cancelled');
    }

    final stopwatch = Stopwatch()..start();
    if (batchSize == 1) {
      final singleFuture = _generateSingle(request, 1, 1, generationRunId);
      if (!preparedPrompt &&
          ref.read(characterPromptNotifierProvider) == promptCharacters &&
          mapEquals(readPromptLanes(), promptLanes)) {
        ref.read(pillRollCoordinatorProvider).rollAllLanesAndSync();
      }
      await singleFuture;
      if (_shouldAbortGenerationRun(generationRunId)) {
        await emit(complete, error: 'cancelled');
        return;
      }
      return emit(
        complete,
        images: state.status == GenerationStatus.completed
            ? state.currentImages
            : const [],
        error: state.status == GenerationStatus.error
            ? state.errorMessage
            : state.status == GenerationStatus.cancelled
            ? 'cancelled'
            : null,
        elapsedMs: stopwatch.elapsedMilliseconds,
      );
    }

    state = state.copyWith(
      batchWidth: request.width,
      batchHeight: request.height,
    );
    var allImages = <GeneratedImage>[];
    GenerationFailure? lastBatchError;
    ImageParams? actualParams;
    var retryable = false;
    try {
      final (originals, interruption, actual) = await _generateBatchWithStream(
        request,
        1,
        batchSize,
        generationRunId,
      );
      if (_shouldAbortGenerationRun(generationRunId)) {
        await emit(complete, error: 'cancelled');
        return;
      }
      final generated = await _completeGeneratedImages(
        originals,
        actual,
        generationRunId,
      );
      if (_shouldAbortGenerationRun(generationRunId)) {
        await emit(complete, error: 'cancelled');
        return;
      }
      _pendingFinalImages.clear();
      _enhancementAwaitingCommit = false;
      if (generated.isNotEmpty) {
        state = state.copyWith(
          currentImages: withOriginal(generated),
          history: _prependCompletedHistory(withOriginal(generated)),
          clearStreamPreview: true,
        );
        _retainSharePreparationCacheForCurrentHistory();
        allImages = await _autoSaveIfEnabled(generated, actual);
      }
      actualParams = actual;
      lastBatchError = interruption;
    } catch (e) {
      if (_shouldAbortGenerationRun(generationRunId)) {
        await emit(complete, error: 'cancelled');
        return;
      }
      _appendFailedStreamSnapshotsForCurrentSlots(generationRunId);
      lastBatchError = GenerationFailure.from(e);
      retryable = lastBatchError.canRetry;
      AppLogger.e('生成请求失败: $lastBatchError');
    }
    await emit(
      complete,
      images: allImages,
      actualParams: actualParams,
      error: lastBatchError,
      elapsedMs: stopwatch.elapsedMilliseconds,
    );
    if (_shouldAbortGenerationRun(generationRunId)) return;
    if (!retryable) _lastRequest = null;
    // A manual retry may have finished while the gallery index was updating.
    final completedImages = withOriginal([
      for (final image in allImages) state.findImageById(image.id) ?? image,
    ]);
    state = state.copyWith(
      status: lastBatchError == null
          ? GenerationStatus.completed
          : GenerationStatus.error,
      errorMessage: lastBatchError?.message,
      currentImages: completedImages,
      displayImages: completedImages,
      displayWidth: allImages.isEmpty
          ? preparedParams.width
          : allImages.first.width,
      displayHeight: allImages.isEmpty
          ? preparedParams.height
          : allImages.first.height,
      progress: lastBatchError == null ? 1.0 : allImages.length / batchSize,
      currentImage: 0,
      totalImages: 0,
      clearStreamPreview: true,
    );

    // 注意：生成完成音效由 GenerationCompletionWatcher 统一监听
  }

  Set<String> _protectedHistoryIds({
    List<GeneratedImage>? currentImages,
    List<GeneratedImage>? displayImages,
  }) {
    final protected = <String>{
      for (final image in currentImages ?? state.currentImages) image.id,
      for (final image in displayImages ?? state.displayImages) image.id,
    };
    if (ref.exists(canvasPinnedNotifierProvider)) {
      protected.addAll(ref.read(canvasPinnedNotifierProvider));
    }
    return protected;
  }

  List<GeneratedImage> _boundedHistory(
    List<GeneratedImage> history, {
    List<GeneratedImage>? currentImages,
    List<GeneratedImage>? displayImages,
  }) => trimGenerationHistory(
    history,
    protectedIds: _protectedHistoryIds(
      currentImages: currentImages,
      displayImages: displayImages,
    ),
  );

  List<GeneratedImage> _prependCompletedHistory(List<GeneratedImage> images) {
    final ids = images.map((image) => image.id).toSet();
    final merged = [
      ...images,
      ...state.history.where((image) => !ids.contains(image.id)),
    ];
    return _boundedHistory(
      merged,
      currentImages: [...images, ...state.currentImages],
    );
  }

  /// Only publish the final enhanced image. Raw bytes stay temporary during
  /// inference and are recovered only when enhancement fails or is cancelled.
  Future<List<GeneratedImage>> _completeGeneratedImages(
    List<GeneratedImage> originals,
    ImageParams params,
    int runId,
  ) async {
    final settings = _activeLocalEnhance;
    final result = <GeneratedImage>[];
    for (final raw in originals) {
      if (_shouldAbortGenerationRun(runId)) break;
      if (settings == null) {
        result.add(raw);
        continue;
      }
      state = state.copyWith(streamPreview: raw.bytes);
      _clearRememberedStreamPreview(
        generationRunId: runId,
        imageNumber: raw.batchIndex! + 1,
      );
      LocalUpscaleResult? upscaled;
      try {
        final source = ImageSaveUtils.hasEmbeddedNovelAiMetadata(raw.bytes)
            ? raw.bytes
            : await (() {
                final (charCaptions, charNegCaptions) = _buildCharacterCaptions(
                  params,
                );
                return ImageSaveUtils.rebuildImageBytesWithMetadata(
                  imageBytes: raw.bytes,
                  params: params,
                  actualSeed: raw.metadata?.seed ?? params.seed,
                  charCaptions: charCaptions,
                  charNegCaptions: charNegCaptions,
                  useCoords: params.useCoords,
                );
              })();
        if (_shouldAbortGenerationRun(runId)) break;
        final output = await ref
            .read(localUpscaleTaskProvider.notifier)
            .processGenerated(
              source,
              modelId: settings.localModel,
              scale: settings.localScale,
              seedvr2Options: settings.selectedSeedvr2Options,
            );
        if (_shouldAbortGenerationRun(runId)) break;
        if (ref.read(localUpscaleTaskProvider).error ==
            LocalUpscaleError.cancelled) {
          // Cancel before removing this raw slot. All returned images, including
          // unprocessed ones, must remain available on the canvas and in history.
          cancel();
          break;
        }
        if (output != null) {
          final bytes = await ImageSaveUtils.inheritSourceMetadata(
            imageBytes: output.bytes,
            sourceBytes: source,
            width: output.width,
            height: output.height,
          );
          upscaled = LocalUpscaleResult(bytes, output.width, output.height);
        }
      } catch (error, stackTrace) {
        AppLogger.e(
          'Local enhancement failed',
          error,
          stackTrace,
          'Generation',
        );
      } finally {
        if (_isCurrentGenerationRun(runId)) {
          _pendingFinalImages.remove(raw.batchIndex);
        }
      }
      if (_shouldAbortGenerationRun(runId)) break;
      final completed = upscaled == null
          ? raw
          : GeneratedImage.create(
              upscaled.bytes,
              width: upscaled.width,
              height: upscaled.height,
              operation: ImageOperation.upscale,
              generationRunId: runId,
              batchIndex: raw.batchIndex,
            );
      result.add(completed);
      _enhancementAwaitingCommit = true;
      state = state.copyWith(
        currentImages: [...state.currentImages, completed],
        history: _prependCompletedHistory([completed]),
        clearStreamPreview: true,
      );
    }
    if (!_shouldAbortGenerationRun(runId) && result.isNotEmpty) {
      ref.read(tipJournalProvider).generated(result.length, params.seed);
    }
    return result;
  }

  /// 自动保存图像（如果启用）
  Future<List<GeneratedImage>> _autoSaveIfEnabled(
    List<GeneratedImage> images,
    ImageParams params,
  ) => _saveImagesToGallery(
    images,
    params,
    saveImages: ref.read(imageSaveSettingsNotifierProvider).autoSave,
  );

  /// Put a local source on the canvas without generating, saving or rebuilding
  /// metadata from the current draft. Repeated imports reuse the existing tile.
  GeneratedImage? registerSourceImage(Uint8List imageBytes) {
    if (state.isGenerating || imageBytes.isEmpty) return null;
    (int, int)? size;
    try {
      size = _resolveImageSize(imageBytes);
    } catch (_) {
      // Some decoders throw on truncated input instead of returning null.
      return null;
    }
    if (size == null || size.$1 <= 0 || size.$2 <= 0) return null;

    final existing = [...state.mergedPanelImages, ...state.displayImages]
        .where(
          (image) =>
              image.canUseAsGenerationInput &&
              listEquals(image.bytes, imageBytes),
        )
        .firstOrNull;
    final image =
        existing ??
        GeneratedImage.create(
          Uint8List.fromList(imageBytes),
          width: size.$1,
          height: size.$2,
        );
    final nextCurrent = [
      image,
      ...state.currentImages.where((entry) => entry.id != image.id),
    ];
    final nextDisplay = [
      image,
      ...state.displayImages.where((entry) => entry.id != image.id),
    ];
    state = state.copyWith(
      status: GenerationStatus.completed,
      currentImages: nextCurrent,
      history: state.history.any((entry) => entry.id == image.id)
          ? state.history
          : _boundedHistory(
              [image, ...state.history],
              currentImages: nextCurrent,
              displayImages: nextDisplay,
            ),
      displayImages: nextDisplay,
      displayWidth: image.width,
      displayHeight: image.height,
      clearStreamPreview: true,
    );
    _retainSharePreparationCacheForCurrentHistory();
    if (existing == null) _preloadMetadataInBackground([image]);
    return image;
  }

  /// 将外部结果登记到历史记录，并可选地直接保存到本地图库
  ///
  /// [addToDisplay] 为 true 时，将图像插入当前结果和中央预览列表首位。
  /// [replaceCurrentDisplay] 为 true 时，将当前结果和中央预览替换为该图像，
  /// 既有图像仍保留在历史记录中。
  Future<String?> registerExternalImage(
    Uint8List imageBytes, {
    required ImageParams params,
    int? width,
    int? height,
    bool saveToLocal = false,
    String? saveDirectoryPath,
    bool syncToGalleryIndex = true,
    bool addToDisplay = false,
    bool replaceCurrentDisplay = false,
    ImageOperation? operation,
    Uint8List? originalBytes,
    bool Function()? canApply,
    bool Function()? canReplaceDisplay,
    void Function(GeneratedImage image, bool displayed)? onRegistered,
  }) async {
    assert(
      !addToDisplay || !replaceCurrentDisplay,
      'addToDisplay and replaceCurrentDisplay cannot both be true.',
    );

    final resolvedSize =
        _resolveImageSize(imageBytes, width: width, height: height) ??
        (params.width, params.height);

    final effectiveParams = params.copyWith(
      width: resolvedSize.$1,
      height: resolvedSize.$2,
    );
    final alignedBytes = await ImageSaveUtils.alignEmbeddedResolution(
      imageBytes: imageBytes,
      width: resolvedSize.$1,
      height: resolvedSize.$2,
    );
    final Uint8List normalizedBytes;
    if (alignedBytes != null) {
      normalizedBytes = alignedBytes;
    } else if (operation != null && originalBytes != null) {
      normalizedBytes = await ImageSaveUtils.inheritSourceMetadata(
        imageBytes: imageBytes,
        sourceBytes: originalBytes,
        width: resolvedSize.$1,
        height: resolvedSize.$2,
      );
    } else {
      final existingMetadata = await ImageMetadataService()
          .getMetadataFromBytes(imageBytes);
      final (charCaptions, charNegCaptions) = _buildCharacterCaptions(
        effectiveParams,
      );
      normalizedBytes = await ImageSaveUtils.rebuildImageBytesWithMetadata(
        imageBytes: imageBytes,
        params: effectiveParams,
        actualSeed: existingMetadata?.seed,
        charCaptions: charCaptions,
        charNegCaptions: charNegCaptions,
        useCoords: effectiveParams.useCoords,
      );
    }

    final generatedImage = GeneratedImage.create(
      normalizedBytes,
      width: resolvedSize.$1,
      height: resolvedSize.$2,
      operation: operation,
      originalBytes: originalBytes,
    );

    if (canApply != null && !canApply()) return null;
    final replaceDisplay =
        replaceCurrentDisplay && (canReplaceDisplay?.call() ?? true);
    final appendDisplay = addToDisplay && (canReplaceDisplay?.call() ?? true);
    final shouldDisplay = appendDisplay || replaceDisplay;
    final nextCurrent = replaceDisplay
        ? [generatedImage]
        : appendDisplay
        ? [generatedImage, ...state.currentImages]
        : state.currentImages;
    final nextDisplay = replaceDisplay
        ? [generatedImage]
        : appendDisplay
        ? [generatedImage, ...state.displayImages]
        : state.displayImages;
    state = state.copyWith(
      currentImages: nextCurrent,
      history: _boundedHistory(
        [generatedImage, ...state.history],
        currentImages: nextCurrent,
        displayImages: nextDisplay,
      ),
      displayImages: nextDisplay,
      displayWidth: shouldDisplay ? resolvedSize.$1 : state.displayWidth,
      displayHeight: shouldDisplay ? resolvedSize.$2 : state.displayHeight,
    );
    _retainSharePreparationCacheForCurrentHistory();

    onRegistered?.call(generatedImage, shouldDisplay);

    if (saveToLocal) {
      await _saveImagesToGallery(
        [generatedImage],
        effectiveParams,
        saveImages: true,
        saveDirectoryPath: saveDirectoryPath,
        syncToGalleryIndex: syncToGalleryIndex,
      );
      return _firstSavedPathForImage(generatedImage.id);
    }

    _preloadMetadataInBackground([generatedImage]);
    return null;
  }

  /// Tool results keep their own identity and operation. They must not acquire
  /// the unrelated prompt currently typed in the generation sidebar.
  List<GeneratedImage> registerToolResults(
    List<Uint8List> images, {
    required ImageOperation operation,
    required Uint8List originalBytes,
  }) {
    final runId = ++_generationRunCounter;
    final results = <GeneratedImage>[];
    for (final entry in images.indexed) {
      final size = _resolveImageSize(entry.$2);
      if (size == null) continue;
      results.add(
        GeneratedImage.create(
          entry.$2,
          width: size.$1,
          height: size.$2,
          generationRunId: runId,
          batchIndex: entry.$1,
          operation: operation,
          originalBytes: originalBytes,
        ),
      );
    }
    if (results.isEmpty) return const [];
    state = state.copyWith(
      history: _boundedHistory([...results, ...state.history]),
    );
    _retainSharePreparationCacheForCurrentHistory();
    _preloadMetadataInBackground(results);
    return results;
  }

  String? _firstSavedPathForImage(String id) {
    for (final image in state.history) {
      if (image.id == id && image.filePath != null) {
        return image.filePath;
      }
    }
    return null;
  }

  final _pendingSaves = <String, Future<void>>{};

  Future<void>? pendingSave(String imageId) => _pendingSaves[imageId];

  Future<List<GeneratedImage>> _saveImagesToGallery(
    List<GeneratedImage> images,
    ImageParams params, {
    required bool saveImages,
    bool freezeSequenceFrame = false,
    String? saveDirectoryPath,
    bool syncToGalleryIndex = true,
  }) async {
    if (!saveImages) return images;
    final results = [...images];
    final writing = Completer<void>();
    final unregister = DesktopAppShutdownService.registerCleanup(
      () => writing.future,
      name: 'Generated image writes',
    );
    for (final image in images) {
      _pendingSaves[image.id] = writing.future;
    }
    final failed = <String>{};
    final savedImages = <GeneratedImage>[];
    final savedFilePaths = <String>[];
    var savedCount = 0;
    try {
      final (charCaptions, charNegCaptions) = _buildCharacterCaptions(params);

      for (final (index, image) in images.indexed) {
        Uint8List? payload;
        try {
          // 从图片元数据中提取实际的 seed（文件名与元数据嵌入共用）
          final hasEmbeddedMetadata = ImageSaveUtils.hasEmbeddedNovelAiMetadata(
            image.bytes,
          );
          int actualSeed = params.seed;
          if (actualSeed < 0 || hasEmbeddedMetadata) {
            final extractedMeta = await ImageMetadataService()
                .getMetadataFromBytes(image.bytes);
            if (extractedMeta != null &&
                extractedMeta.seed != null &&
                extractedMeta.seed! >= 0) {
              actualSeed = extractedMeta.seed!;
            } else if (actualSeed < 0) {
              actualSeed = Random().nextInt(4294967295);
            }
          }

          // Keep exactly the payload associated with this request, even
          // when resolving or creating the destination subsequently fails.
          final bytes =
              hasEmbeddedMetadata || image.operation == ImageOperation.upscale
              ? image.bytes
              : await ImageSaveUtils.rebuildImageBytesWithMetadata(
                  imageBytes: image.bytes,
                  params: params.copyWith(
                    width: image.width,
                    height: image.height,
                  ),
                  actualSeed: actualSeed,
                  charCaptions: charCaptions,
                  charNegCaptions: charNegCaptions,
                  useCoords: params.useCoords,
                );
          payload = bytes;
          final saveDirPath = saveDirectoryPath ??=
              await GalleryFolderRepository.instance.getRootPath();
          if (saveDirPath == null || saveDirPath.isEmpty) {
            throw StateError(currentL10n.imageViewer_notSaved);
          }
          final filePath = await GalleryImageWriter.writeNew(
            rootPath: saveDirPath,
            bytes: bytes,
            seed: actualSeed,
          );
          savedCount++;
          savedFilePaths.add(filePath);

          // 更新 filePath 到 GeneratedImage
          final updatedImage = image.copyWithFilePath(
            filePath,
            savedBytes: bytes,
          );
          results[index] = updatedImage;
          savedImages.add(updatedImage);
        } catch (e) {
          if (payload != null && !identical(payload, image.bytes)) {
            // The sequence owns the prepared frame until it is written.
            // Ordinary auto-save keeps the server response on the canvas.
            results[index] = freezeSequenceFrame
                ? image.withSavePayload(payload)
                : image.copyWith(retrySaveBytes: payload);
          }
          failed.add(image.id);
          AppLogger.e('自动保存图像失败: $e');
        }
        if (!_disposed && state.findImageById(image.id) != null) {
          _updateImageInState(image.id, results[index]);
        }
        final saved = results[index];
        if (saved.filePath != null) {
          await _recordPinSave(saved.id, saved.filePath!, saved.bytes);
        }
      }

      if (!_disposed && failed.isNotEmpty) {
        final missing = failed.where((id) {
          final image = state.findImageById(id);
          return image != null && image.filePath == null;
        });
        state = state.copyWith(
          errorMessage: state.errorMessage,
          failedSaveIds: {...state.failedSaveIds, ...missing},
        );
      }
    } finally {
      for (final image in images) {
        if (_pendingSaves[image.id] == writing.future) {
          _pendingSaves.remove(image.id);
        }
      }
      writing.complete();
      unregister();
    }
    try {
      if (!_disposed && savedCount > 0) {
        if (syncToGalleryIndex) {
          // 【优化】使用即时添加新图像，避免全量扫描延迟
          final galleryNotifier = ref.read(
            localGalleryNotifierProvider.notifier,
          );
          final addedCount = await galleryNotifier.addNewlySavedImages(
            savedFilePaths,
          );

          // 如果即时添加失败或数量不匹配，回退到传统刷新方式
          if (addedCount < savedCount) {
            AppLogger.w(
              '[AutoSave] Immediate add returned $addedCount, expected $savedCount. Falling back to refresh.',
              'AutoSave',
            );
            await galleryNotifier.refresh();
          } else {
            AppLogger.i(
              '[AutoSave] Added $addedCount new images immediately without full scan',
              'AutoSave',
            );
          }
        }

        // 增量更新统计缓存，避免下次启动时完全重新计算
        try {
          final cacheService = ref.read(statisticsCacheServiceProvider);
          await cacheService.incrementImageCount(savedCount);
        } catch (e) {
          AppLogger.w('统计缓存增量更新失败: $e', 'AutoSave');
        }

        if (savedImages.isNotEmpty) {
          _preloadMetadataInBackground(savedImages);
        }

        AppLogger.d('自动保存完成: $savedCount 张图像', 'AutoSave');
      }
    } catch (e) {
      AppLogger.e('图片已写入，图库同步失败: $e');
    }
    return results;
  }

  bool _isStreamingNotAllowed(String error) {
    final lower = error.toLowerCase();
    return lower.contains('streaming is not allowed') ||
        lower.contains('streaming not allowed') ||
        lower.contains('stream is not allowed') ||
        lower.contains('stream not allowed');
  }

  /// Encodings belong to the submitted slots. Only update a draft slot if it
  /// still holds the reference that was submitted with the same model.
  ImageParams _applyVibeEncodings(
    ImageParams submitted,
    Map<int, String> encodings,
  ) {
    final vibes = [...submitted.vibeReferencesV4];
    final draft = _style ? null : ref.read(generationParamsNotifierProvider);
    for (final MapEntry(key: index, value: encoding) in encodings.entries) {
      if (index < 0 || index >= vibes.length || encoding.isEmpty) continue;
      final source = vibes[index];
      if (source.vibeEncoding == encoding) continue;
      vibes[index] = source.withEncodedVibe(encoding, model: submitted.model);
      if (draft != null &&
          draft.model == submitted.model &&
          index < draft.vibeReferencesV4.length &&
          identical(draft.vibeReferencesV4[index], source)) {
        ref
            .read(generationParamsNotifierProvider.notifier)
            .updateVibeReference(index, vibeEncoding: encoding);
      }
    }
    return submitted.copyWith(vibeReferencesV4: vibes);
  }

  /// 使用流式 API 生成批次图像（支持预览）
  ///
  /// [params] 生成参数（nSamples 表示本次请求要生成的图片数量）
  /// [currentStart] 当前批次起始图像编号
  /// [total] 总图像数量
  Future<(List<GeneratedImage>, GenerationFailure?, ImageParams)>
  _generateBatchWithStream(
    ImageParams params,
    int currentStart,
    int total,
    int generationRunId,
  ) async {
    final apiService = ref.read(naiImageGenerationApiServiceProvider);
    final requestParams = _materializeRandomSeed(params);
    final batchSize = max(1, requestParams.nSamples);
    var receivedProgress = false;

    int imageNumberForSample(int sampleIndex) {
      final sampleOffset = sampleIndex.clamp(0, batchSize - 1).toInt();
      return currentStart + sampleOffset;
    }

    // Each sample reports its own step. Count each slot exactly once even
    // when previews for several samples arrive interleaved.
    void publishSlot(StreamPreviewSlot slot) {
      final slots = _replaceStreamPreviewSlot(state.streamPreviewSlots, slot);
      final work = slots.fold<double>(0, (sum, s) => sum + s.progress);
      state = state.copyWith(
        currentImage: slot.imageNumber,
        progress: ((currentStart - 1 + work) / total).clamp(0.0, 1.0),
        streamPreview: slot.previewBytes,
        inpaintPreviewPlacement: slot.inpaintPreviewPlacement,
        clearInpaintPreviewPlacement: slot.inpaintPreviewPlacement == null,
        streamPreviewSlots: slots,
      );
    }

    final initialSlots = [
      for (var i = 0; i < batchSize; i++)
        StreamPreviewSlot(
          imageNumber: currentStart + i,
          totalImages: total,
          progress: 0.0,
        ),
    ];
    state = state.copyWith(
      currentImage: currentStart,
      progress: (currentStart - 1) / total,
      streamPreviewSlots: initialSlots,
      clearStreamPreview: true,
    );

    final finalImages = _pendingFinalImages;
    var resultParams = requestParams;
    void acceptFinal(int index, Uint8List bytes) {
      finalImages[index] = GeneratedImage.create(
        bytes,
        width: resultParams.width,
        height: resultParams.height,
        sourceParams: resultParams,
        operation: _activeImageOperation,
        generationRunId: generationRunId,
        batchIndex: index,
      );
      _clearRememberedStreamPreview(
        generationRunId: generationRunId,
        imageNumber: imageNumberForSample(index),
      );
    }

    (List<GeneratedImage>, GenerationFailure?, ImageParams) finish(
      GenerationFailure? interruption,
    ) {
      // A surplus image at slot 2 cannot fill a hole at slot 1.
      final partial = initialSlots.any(
        (slot) => !finalImages.containsKey(slot.imageNumber - currentStart),
      );
      if (partial) {
        _appendFailedStreamSnapshotsForCurrentSlots(generationRunId);
      }
      return (
        _orderedFinalImages(),
        partial ||
                interruption?.stopsRun == true ||
                interruption is GenerationArchiveFailure
            ? interruption ?? GenerationFailure.missingImages
            : null,
        resultParams,
      );
    }

    try {
      await for (final chunk in apiService.generateImageStream(requestParams)) {
        if (_shouldAbortGenerationRun(generationRunId)) {
          return (const <GeneratedImage>[], null, requestParams);
        }
        if (chunk.hasError) {
          throw chunk.failure ?? GenerationFailure.stream(chunk.error!);
        }

        receivedProgress = true;
        final imageNumber = imageNumberForSample(chunk.sampleIndex);
        if (chunk.hasPreview && !finalImages.containsKey(chunk.sampleIndex)) {
          _rememberStreamPreview(
            bytes: chunk.previewImage!,
            params: requestParams,
            generationRunId: generationRunId,
            imageNumber: imageNumber,
            inpaintPreviewPlacement: chunk.inpaintPreviewPlacement,
          );
          final slot = StreamPreviewSlot(
            imageNumber: imageNumber,
            totalImages: total,
            progress: chunk.progress.clamp(0.0, 0.99).toDouble(),
            previewBytes: chunk.previewImage,
            inpaintPreviewPlacement: chunk.inpaintPreviewPlacement,
          );
          publishSlot(slot);
        }

        if (chunk.isComplete && chunk.hasFinalImage) {
          if (chunk.vibeEncodings?.isNotEmpty == true) {
            resultParams = _applyVibeEncodings(
              resultParams,
              chunk.vibeEncodings!,
            );
          }
          acceptFinal(chunk.sampleIndex, chunk.finalImage!);
          // Keep surplus results, but never replace a requested preview slot.
          if (chunk.sampleIndex < 0 || chunk.sampleIndex >= batchSize) continue;
          final slot = StreamPreviewSlot(
            imageNumber: imageNumber,
            totalImages: total,
            progress: 1.0,
            previewBytes: chunk.finalImage,
          );
          publishSlot(slot);
        }
      }

      if (_shouldAbortGenerationRun(generationRunId)) {
        return (const <GeneratedImage>[], null, requestParams);
      }
      if (finalImages.isEmpty) throw GenerationFailure.missingImages;
      return finish(null);
    } catch (error) {
      if (_shouldAbortGenerationRun(generationRunId)) {
        return (const <GeneratedImage>[], null, requestParams);
      }
      final failure = GenerationFailure.from(error);
      if (failure is VibeEncodingFailure) {
        _applyVibeEncodings(resultParams, failure.vibeEncodingMap);
        throw failure;
      }
      if (finalImages.isNotEmpty) return finish(failure);
      if (failure is GenerationArchiveFailure) throw failure;
      // 仅服务端明确拒绝流式且尚无进度时切换协议。断流时请求可能已计费。
      if (receivedProgress || !_isStreamingNotAllowed(failure.message)) {
        throw failure;
      }
    }

    final images = batchSize == 1
        ? await apiService.generateImage(requestParams, onProgress: (_, __) {})
        : (
            await apiService.generateImageCancellable(
              requestParams,
              onProgress: (_, __) {},
            ),
            const <int, String>{},
          );
    if (_shouldAbortGenerationRun(generationRunId)) {
      return (const <GeneratedImage>[], null, requestParams);
    }
    if (images.$1.isEmpty) {
      throw const GenerationFailure('No images returned from generation');
    }
    if (images.$2.isNotEmpty) {
      resultParams = _applyVibeEncodings(resultParams, images.$2);
    }
    for (final (index, bytes) in images.$1.indexed) {
      acceptFinal(index, bytes);
    }
    return finish(null);
  }

  List<GeneratedImage> _orderedFinalImages() =>
      _pendingFinalImages.values.toList()
        ..sort((a, b) => a.batchIndex!.compareTo(b.batchIndex!));

  Future<GenerationFailure?> _generateSingle(
    ImageParams params,
    int current,
    int total,
    int generationRunId, {
    void Function(ImageParams)? onPrepared,
    void Function(CreatorFrame)? onCreatorFrame,
  }) async {
    if (_shouldAbortGenerationRun(generationRunId)) return null;
    try {
      final (
        images,
        interruption,
        actualParams,
      ) = await _generateBatchWithStream(
        params,
        current,
        total,
        generationRunId,
      );
      if (_shouldAbortGenerationRun(generationRunId)) return null;
      final generatedList = await _completeGeneratedImages(
        images,
        actualParams,
        generationRunId,
      );
      if (_shouldAbortGenerationRun(generationRunId)) return null;
      _pendingFinalImages.clear();
      _enhancementAwaitingCommit = false;
      // A response may carry new Vibe encodings. Keep them on this canvas.
      onPrepared?.call(actualParams);
      _lastRequest = null;
      final terminal =
          interruption is GenerationArchiveFailure ||
              interruption?.stopsRun == true
          ? interruption
          : null;
      state = state.copyWith(
        isSaving:
            onCreatorFrame == null &&
            ref.read(imageSaveSettingsNotifierProvider).autoSave,
        status: terminal == null
            ? GenerationStatus.completed
            : GenerationStatus.error,
        errorMessage: terminal?.message,
        currentImages: generatedList,
        displayImages: generatedList,
        displayWidth: generatedList.first.width,
        displayHeight: generatedList.first.height,
        history: _style ? const [] : _prependCompletedHistory(generatedList),
        progress: 1.0,
        currentImage: 0,
        totalImages: 0,
        clearStreamPreview: true,
      );
      _retainSharePreparationCacheForCurrentHistory();
      if (onCreatorFrame != null) {
        onCreatorFrame((image: generatedList.first, params: actualParams));
      } else {
        try {
          await _autoSaveIfEnabled(generatedList, actualParams);
        } finally {
          if (!_disposed &&
              _isCurrentGenerationRun(generationRunId) &&
              state.isSaving) {
            state = state.copyWith(isSaving: false);
          }
        }
      }
      _preloadMetadataInBackground(generatedList);
      return terminal;
    } catch (error) {
      if (_shouldAbortGenerationRun(generationRunId)) return null;
      final failure = GenerationFailure.from(error);
      if (!failure.canRetry) _lastRequest = null;
      _appendFailedStreamSnapshotsForCurrentSlots(generationRunId);
      state = state.copyWith(
        status: GenerationStatus.error,
        errorMessage: failure.message,
        progress: 0.0,
        currentImage: 0,
        totalImages: 0,
        clearStreamPreview: true,
      );
      return failure;
    }
  }

  /// 取消当前请求并停止后续生成。
  void cancel() {
    if (state.isSaving || (!state.isGenerating && _otherCanvasBusy)) return;
    final generationRunId = _activeGenerationRunId;
    final apiService = ref.exists(naiImageGenerationApiServiceProvider)
        ? ref.read(naiImageGenerationApiServiceProvider)
        : null;

    // Completed enhancements were already published, but their batch has
    // not reached auto-save yet. The remaining slots still hold the raw PNGs.
    final pendingImages = _orderedFinalImages();
    _pendingFinalImages.clear();
    if (pendingImages.isNotEmpty || _enhancementAwaitingCommit) {
      _enhancementAwaitingCommit = false;
      final retained = [...state.currentImages, ...pendingImages];
      state = state.copyWith(
        currentImages: retained,
        displayImages: retained,
        displayWidth: retained.first.width,
        displayHeight: retained.first.height,
        history: _style ? const [] : _prependCompletedHistory(retained),
      );
      _retainSharePreparationCacheForCurrentHistory();
      final submitted = _lastRequest?.params;
      if (!_style && submitted != null) {
        final completed = retained
            .where(
              (image) =>
                  image.generationRunId == generationRunId &&
                  !image.isVariationOriginal &&
                  image.canSave &&
                  image.filePath == null,
            )
            .toList();
        unawaited(_autoSaveIfEnabled(completed, submitted));
      }
    }

    _appendFailedStreamSnapshotsForCurrentSlots(generationRunId);
    _invalidateGenerationRun();
    if (_activeLocalEnhance != null && ref.exists(localUpscaleTaskProvider)) {
      ref.read(localUpscaleTaskProvider.notifier).cancel();
    }
    apiService?.cancelGeneration();

    state = state.copyWith(
      status: GenerationStatus.cancelled,
      progress: 0.0,
      currentImage: 0,
      totalImages: 0,
      clearStreamPreview: true,
    );
  }

  /// 清除当前图像
  void clearCurrent() {
    state = state.copyWith(currentImages: [], status: GenerationStatus.idle);
    _retainSharePreparationCacheForCurrentHistory();
  }

  /// 清除错误
  void clearError() {
    if (state.status == GenerationStatus.error) {
      state = state.copyWith(status: GenerationStatus.idle, errorMessage: null);
    } else if (state.failedSaveIds.isNotEmpty) {
      state = state.copyWith(failedSaveIds: const {});
    }
  }

  /// 清除历史记录（包含当前批次图像）
  void clearHistory() {
    state = state.copyWith(currentImages: [], history: []);
    _retainSharePreparationCacheForCurrentHistory();
  }

  /// 从历史/当前批次/显示列表中移除指定图像（官网底栏 delete image(s)）。
  /// 只移除内存记录；已保存到磁盘的文件保留不删。
  void removeImages(Set<String> imageIds) {
    if (imageIds.isEmpty) return;
    state = state.copyWith(
      currentImages: state.currentImages
          .where((img) => !imageIds.contains(img.id))
          .toList(),
      history: state.history
          .where((img) => !imageIds.contains(img.id))
          .toList(),
      displayImages: state.displayImages
          .where((img) => !imageIds.contains(img.id))
          .toList(),
    );
    _retainSharePreparationCacheForCurrentHistory();
  }

  /// 更新显示图像列表
  ///
  /// 用于保存图像后更新 filePath 等信息
  void updateDisplayImages(List<GeneratedImage> images) {
    state = state.copyWith(displayImages: images);
  }

  /// 更新指定生成图像的本地文件路径。
  Future<void> updateImageFilePath(
    String imageId,
    String filePath, {
    Uint8List? savedBytes,
  }) async {
    if (_disposed) return;
    final image = state.findImageById(imageId);
    if (image != null && image.filePath != filePath) {
      _updateImageInState(
        imageId,
        image.copyWithFilePath(filePath, savedBytes: savedBytes),
      );
    }
    await _recordPinSave(imageId, filePath, savedBytes ?? image?.bytesForSave);
  }

  Future<void> _recordPinSave(String id, String path, Uint8List? bytes) async {
    if (_style || _disposed || !ref.exists(canvasPinnedNotifierProvider)) {
      return;
    }
    try {
      await ref
          .read(canvasPinnedNotifierProvider.notifier)
          .recordGallerySave(id, path, bytes);
    } catch (error) {
      // A pin index error does not invalidate a completed gallery write.
      AppLogger.w(
        'Failed to update pinned image after saving: $error',
        'Generation',
      );
    }
  }

  /// 更新状态中的单个图像
  ///
  /// 用于自动保存后更新图像的 filePath
  void _updateImageInState(String imageId, GeneratedImage updatedImage) {
    // 更新 currentImages
    final updatedCurrentImages = state.currentImages.map((img) {
      return img.id == imageId ? updatedImage : img;
    }).toList();

    // 更新 displayImages
    final updatedDisplayImages = state.displayImages.map((img) {
      return img.id == imageId ? updatedImage : img;
    }).toList();

    // 更新 history（已落盘条目立即纳入保存态内存预算）
    final updatedHistory = _boundedHistory(
      state.history.map((img) {
        return img.id == imageId ? updatedImage : img;
      }).toList(),
      currentImages: updatedCurrentImages,
      displayImages: updatedDisplayImages,
    );

    state = state.copyWith(
      errorMessage: state.errorMessage,
      currentImages: updatedCurrentImages,
      history: updatedHistory,
      displayImages: updatedDisplayImages,
    );
    _retainSharePreparationCacheForCurrentHistory();

    AppLogger.d(
      'Updated filePath for image $imageId: ${updatedImage.filePath}',
      'AutoSave',
    );
  }

  /// 将 UI 层的角色提示词配置转换为 API 层的格式
  ///
  /// [config] UI 层的角色提示词配置
  /// 返回 API 层的 CharacterPrompt 列表
  ///
  /// 注意：此方法会统一解析角色提示词中的别名
  List<CharacterPrompt> _convertCharactersToApiFormat(
    ui_character.CharacterPromptConfig config,
  ) {
    final aliasResolver = ref.read(aliasResolverServiceProvider.notifier);
    return CharacterConversionService(
      aliasResolver: aliasResolver.resolveAliases,
    ).convert(config).characters;
  }

  // ============================================================
  // 后台元数据解析（生成完成后立即启动）
  // ============================================================

  /// 后台并行解析图像元数据
  ///
  /// 在图像生成完成后立即启动，将图像加入预加载队列。
  /// 队列会按顺序处理，支持连续生成多张图像时的排队机制。
  /// 这样用户打开详情页时元数据已经准备好了，无需等待。
  void _preloadMetadataInBackground(List<GeneratedImage> images) {
    if (images.isEmpty) return;

    final service = ImageMetadataService();

    AppLogger.d(
      'Enqueuing ${images.length} images for metadata preloading',
      'MetadataPreload',
    );

    // 将图像加入预加载队列
    for (final image in images) {
      service.enqueuePreload(
        taskId: image.id,
        filePath: image.filePath,
        bytes: image.filePath == null ? image.bytes : null,
      );
    }

    // 输出队列状态
    final status = service.getPreloadQueueStatus();
    AppLogger.d(
      'Preload queue status: length=${status['queueLength']}, '
          'processing=${status['processingCount']}, isProcessing=${status['isProcessing']}',
      'MetadataPreload',
    );
  }

  (int, int)? _resolveImageSize(
    Uint8List imageBytes, {
    int? width,
    int? height,
  }) {
    final encodedSize = NaiResolutionAdapter.readImageSize(imageBytes);
    if (encodedSize != null) {
      return encodedSize;
    }

    if (width != null && height != null) {
      return (width, height);
    }

    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      return null;
    }

    return (decoded.width, decoded.height);
  }
}
