import 'dart:async';
import 'dart:typed_data';
import '../../../core/utils/inpaint_focus_region.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/storage_keys.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/max_enhance_utils.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/models/upscale/local_upscale_models.dart';
import '../../utils/native_image_enhance.dart';
import 'generation_params_notifier.dart';

enum ImageWorkflowMode { base, inpaint, enhance, upscale }

enum UpscaleBackend { local, comfyui, novelai }

List<double> canvasEnhanceFactors(String model, int width, int height) =>
    NativeImageEnhance.factors(model, width, height);

ImageParams canvasEnhanceRequest(
  ImageParams draft,
  EnhanceWorkflowSettings settings,
  Uint8List source,
  int width,
  int height,
) {
  if (settings.localUpscale) {
    return draft.copyWith(enhanceWorkflow: false, upscaledEnhance: false);
  }
  final model = ImageModels.resolveBaseModel(draft.model);
  final max =
      settings.maxUpscale && MaxEnhanceMath.isEligible(model, width, height);
  final factors = canvasEnhanceFactors(model, width, height);
  final factor = factors.contains(settings.upscaleFactor)
      ? settings.upscaleFactor
      : 1.0;
  final target = max
      ? (width: width, height: height)
      : NativeImageEnhance.targetSize(width, height, factor);
  const magnitudes = [
    (0.2, 0.0),
    (0.4, 0.0),
    (0.5, 0.0),
    (0.6, 0.0),
    (0.7, 0.1),
  ];
  final strengthNoise = settings.showIndividualSettings
      ? (settings.strength, settings.noise)
      : magnitudes[(settings.magnitude.clamp(0, 1) * 4).round()];
  return draft.copyWith(
    model: model,
    sourceImage: source,
    maskImage: null,
    inpaintFocusRegion: null,
    action: ImageGenerationAction.img2img,
    isOutpaint: false,
    enhanceWorkflow: true,
    upscaledEnhance: max,
    width: target.width,
    height: target.height,
    strength: strengthNoise.$1,
    noise: strengthNoise.$2,
  );
}

enum ComfyUpscaleModule { regular, seedvr2, rtx }

String defaultComfyUpscaleModelForModule(ComfyUpscaleModule module) {
  return switch (module) {
    ComfyUpscaleModule.seedvr2 => UpscaleWorkflowSettings.defaultComfyModel,
    ComfyUpscaleModule.regular => '',
    ComfyUpscaleModule.rtx => '',
  };
}

const String comfySeedvr2UpscaleTemplateId = 'builtin_seedvr2_upscale';
const String comfySeedvr2TiledUpscaleTemplateId =
    'builtin_seedvr2_tiled_upscale';
const String comfyModelUpscaleTemplateId = 'builtin_comfy_model_upscale';
const String comfyRtxUpscaleTemplateId = 'builtin_rtx_upscale';

bool isComfySeedvr2UpscaleModel(String model) {
  return model.trim().toLowerCase().contains('seedvr2');
}

List<String> filterComfyUpscaleModelsForModule(
  Iterable<String> availableModels, {
  required ComfyUpscaleModule module,
}) {
  final normalizedModels = availableModels
      .map((model) => model.trim())
      .where((model) => model.isNotEmpty)
      .toList(growable: false);

  return switch (module) {
    ComfyUpscaleModule.seedvr2 =>
      normalizedModels
          .where(isComfySeedvr2UpscaleModel)
          .toList(growable: false),
    ComfyUpscaleModule.regular =>
      normalizedModels
          .where((model) => !isComfySeedvr2UpscaleModel(model))
          .toList(growable: false),
    ComfyUpscaleModule.rtx => const [],
  };
}

String? resolveComfyUpscaleModelForModule(
  Iterable<String> availableModels, {
  required ComfyUpscaleModule module,
  required String currentModel,
}) {
  if (module == ComfyUpscaleModule.rtx) return null;

  final modelsForModule = filterComfyUpscaleModelsForModule(
    availableModels,
    module: module,
  );
  if (modelsForModule.isNotEmpty) {
    return selectPreferredUpscaleModel(
      modelsForModule,
      currentModel: currentModel,
    );
  }

  final trimmedCurrent = currentModel.trim();
  if (trimmedCurrent.isEmpty) return null;
  final currentIsSeedvr2 = isComfySeedvr2UpscaleModel(trimmedCurrent);
  return switch (module) {
    ComfyUpscaleModule.seedvr2 when currentIsSeedvr2 => trimmedCurrent,
    ComfyUpscaleModule.regular when !currentIsSeedvr2 => trimmedCurrent,
    _ => null,
  };
}

int calculateComfySeedvr2TargetResolution({
  required int sourceWidth,
  required int sourceHeight,
  required double scale,
}) {
  final shortestSide = sourceWidth < sourceHeight ? sourceWidth : sourceHeight;
  final safeShortestSide = shortestSide < 1 ? 1 : shortestSide;
  final safeScale = scale
      .clamp(UpscaleWorkflowSettings.minScale, UpscaleWorkflowSettings.maxScale)
      .toDouble();
  final resolution = (safeShortestSide * safeScale).round();
  return resolution.clamp(1, 16384).toInt();
}

int calculateComfySeedvr2TiledTargetResolution({
  required int sourceWidth,
  required int sourceHeight,
  required double scale,
}) {
  final longestSide = sourceWidth > sourceHeight ? sourceWidth : sourceHeight;
  final safeLongestSide = longestSide < 16 ? 16 : longestSide;
  final safeScale = scale
      .clamp(UpscaleWorkflowSettings.minScale, UpscaleWorkflowSettings.maxScale)
      .toDouble();
  final resolution = (safeLongestSide * safeScale).round();
  return resolution.clamp(16, 16384).toInt();
}

String selectPreferredUpscaleModel(
  Iterable<String> availableModels, {
  String? currentModel,
}) {
  final normalizedModels = availableModels
      .map((model) => model.trim())
      .where((model) => model.isNotEmpty)
      .toList(growable: false);
  if (normalizedModels.isEmpty) {
    return currentModel?.trim().isNotEmpty == true
        ? currentModel!.trim()
        : UpscaleWorkflowSettings.defaultComfyModel;
  }

  final normalizedCurrent = currentModel?.trim();
  if (normalizedCurrent != null &&
      normalizedModels.contains(normalizedCurrent)) {
    return normalizedCurrent;
  }

  for (final model in normalizedModels) {
    final lower = model.toLowerCase();
    if (lower.contains('3b') && lower.contains('q4')) {
      return model;
    }
  }

  return normalizedModels.first;
}

bool shouldAutoPersistResolvedUpscaleModel({
  required bool isComfyBackend,
  required bool hasFetchedFromServer,
  required Iterable<String> availableModels,
  required String currentModel,
  required String resolvedModel,
}) {
  if (!isComfyBackend || !hasFetchedFromServer) return false;
  if (availableModels.isEmpty) return false;
  return resolvedModel != currentModel;
}

/// 决定 SeedVR2 是否把 DiT 的输入输出组件（embedding 与归一化层）也卸载到
/// CPU 内存。
///
/// 上游把这个开关描述为「在 blocks_to_swap 之上进一步压低显存」的手段，默认
/// 关闭，只在显存确实吃紧时才建议打开；它同样要求 offload_device 已设置。
/// 启动器此前把它固定为 true，导致用户即使把 [blocksToSwap] 调到 0，仍有一部分
/// 权重留在内存里、每次前向都要经 PCIe 往返。
///
/// [blocksToSwap] 为用户在界面上设定的层数，范围见
/// [UpscaleWorkflowSettings.minSeedvr2BlocksToSwap] 与
/// [UpscaleWorkflowSettings.maxSeedvr2BlocksToSwap]。
bool resolveSeedvr2SwapIoComponents(int blocksToSwap) {
  return blocksToSwap >= seedvr2SwapIoComponentsThreshold;
}

/// [resolveSeedvr2SwapIoComponents] 启用输入输出组件卸载的层数阈值。
///
/// 取值落在默认档（[UpscaleWorkflowSettings.defaultSeedvr2BlocksToSwap]）与
/// 上游给 8GB 显存的推荐档（32）之间：停在中低档位说明显存尚有余量，不值得
/// 为有限的显存收益换来每次前向都要付的 PCIe 往返；用户主动调到该档位以上，
/// 才说明显存确实吃紧、需要这个额外手段。
const int seedvr2SwapIoComponentsThreshold = 24;

/// 图生图「超分」子模式设置
class UpscaleWorkflowSettings {
  const UpscaleWorkflowSettings({
    this.backend = defaultBackend,
    this.localModel = 'anime',
    this.localScale = 1.5,
    this.localSeedvr2Model = 'seedvr2-3b',
    this.localSeedvr2Options = const {},
    this.comfyModule = defaultComfyModule,
    this.comfyScale = defaultComfyScale,
    this.comfyModel = defaultComfyModel,
    this.comfyRegularModel = defaultComfyRegularModel,
    this.comfySeedvr2Model = defaultComfyModel,
    this.seedvr2VaeTileSize = defaultSeedvr2VaeTileSize,
    this.seedvr2Tiled = false,
    this.seedvr2TileSize = defaultSeedvr2TileSize,
    this.seedvr2BlocksToSwap = defaultSeedvr2BlocksToSwap,
  });

  static const UpscaleBackend defaultBackend = UpscaleBackend.local;
  static const ComfyUpscaleModule defaultComfyModule =
      ComfyUpscaleModule.seedvr2;
  static const double defaultComfyScale = 1.5;
  static const String defaultComfyModel = 'seedvr2_ema_3b_q4.safetensors';
  static const String defaultComfyRegularModel = '';
  static const int defaultSeedvr2VaeTileSize = 1024;
  static const int defaultSeedvr2TileSize = 1024;

  /// SeedVR2 DiT 主干中放在 CPU 内存、推理时再逐层搬进显存的层数。
  ///
  /// 这个值决定权重在显存和内存之间怎么切分：调高省显存但吃内存并变慢，
  /// 调低反之。默认取上游建议的起步值，保证 8GB 显存搭配默认的 3B 量化模型
  /// 可以直接跑起来；显存充裕的用户可以在界面上调低以释放内存。
  static const int defaultSeedvr2BlocksToSwap = 16;

  final UpscaleBackend backend;
  final String localModel;
  final double localScale;
  final String localSeedvr2Model;
  final Map<String, Seedvr2Options> localSeedvr2Options;
  Seedvr2Options get selectedSeedvr2Options =>
      (localSeedvr2Options[localModel] ?? const Seedvr2Options()).normalized(
        localModel,
      );
  final ComfyUpscaleModule comfyModule;
  final double comfyScale;
  final String comfyModel;
  final String comfyRegularModel;
  final String comfySeedvr2Model;
  final int seedvr2VaeTileSize;
  final bool seedvr2Tiled;
  final int seedvr2TileSize;
  final int seedvr2BlocksToSwap;

  static const double minScale = 1.0;
  static const double maxScale = 2.0;
  static const int minSeedvr2VaeTileSize = 128;
  static const int maxSeedvr2VaeTileSize = 4096;
  static const int minSeedvr2TileSize = 256;
  static const int maxSeedvr2TileSize = 4096;
  static const int minSeedvr2BlocksToSwap = 0;

  /// 上游节点对 7B 模型的上限即为 36；更小的模型层数不足时会自行截断。
  static const int maxSeedvr2BlocksToSwap = 36;

  UpscaleWorkflowSettings copyWith({
    UpscaleBackend? backend,
    String? localModel,
    double? localScale,
    String? localSeedvr2Model,
    Map<String, Seedvr2Options>? localSeedvr2Options,
    ComfyUpscaleModule? comfyModule,
    double? comfyScale,
    String? comfyModel,
    String? comfyRegularModel,
    String? comfySeedvr2Model,
    int? seedvr2VaeTileSize,
    bool? seedvr2Tiled,
    int? seedvr2TileSize,
    int? seedvr2BlocksToSwap,
  }) {
    return UpscaleWorkflowSettings(
      backend: backend ?? this.backend,
      localModel: localModel ?? this.localModel,
      localScale: localScale ?? this.localScale,
      localSeedvr2Model: localSeedvr2Model ?? this.localSeedvr2Model,
      localSeedvr2Options: localSeedvr2Options ?? this.localSeedvr2Options,
      comfyModule: comfyModule ?? this.comfyModule,
      comfyScale: comfyScale ?? this.comfyScale,
      comfyModel: comfyModel ?? this.comfyModel,
      comfyRegularModel: comfyRegularModel ?? this.comfyRegularModel,
      comfySeedvr2Model: comfySeedvr2Model ?? this.comfySeedvr2Model,
      seedvr2VaeTileSize: seedvr2VaeTileSize ?? this.seedvr2VaeTileSize,
      seedvr2Tiled: seedvr2Tiled ?? this.seedvr2Tiled,
      seedvr2TileSize: seedvr2TileSize ?? this.seedvr2TileSize,
      seedvr2BlocksToSwap: seedvr2BlocksToSwap ?? this.seedvr2BlocksToSwap,
    );
  }

  String comfyModelForModule(ComfyUpscaleModule module) {
    return switch (module) {
      ComfyUpscaleModule.regular => comfyRegularModel,
      ComfyUpscaleModule.seedvr2 => comfySeedvr2Model,
      ComfyUpscaleModule.rtx => comfyModel,
    };
  }

  UpscaleWorkflowSettings copyWithComfyModelForModule(
    ComfyUpscaleModule module,
    String model,
  ) {
    final normalizedModel = model.trim();
    return switch (module) {
      ComfyUpscaleModule.regular => copyWith(
        comfyModel: normalizedModel,
        comfyRegularModel: normalizedModel,
      ),
      ComfyUpscaleModule.seedvr2 => copyWith(
        comfyModel: normalizedModel,
        comfySeedvr2Model: normalizedModel,
      ),
      ComfyUpscaleModule.rtx => copyWith(comfyModel: normalizedModel),
    };
  }
}

class EnhanceWorkflowSettings {
  const EnhanceWorkflowSettings({
    this.magnitude = 0.5,
    this.showIndividualSettings = false,
    this.upscaleFactor = 1.0,
    this.strength = 0.5,
    this.noise = 0.0,
    this.maxUpscale = false,
    this.localUpscale = false,
  });

  final double magnitude;
  final bool showIndividualSettings;
  final double upscaleFactor;
  final double strength;
  final double noise;

  /// V5 Max✨ 档：开启后忽略 [upscaleFactor]，请求带 `upscaled_enhance`
  /// 由服务端端到端放大。
  final bool maxUpscale;

  /// Generate with the current draft, then upscale each result locally.
  final bool localUpscale;

  EnhanceWorkflowSettings copyWith({
    double? magnitude,
    bool? showIndividualSettings,
    double? upscaleFactor,
    double? strength,
    double? noise,
    bool? maxUpscale,
    bool? localUpscale,
  }) {
    return EnhanceWorkflowSettings(
      magnitude: magnitude ?? this.magnitude,
      showIndividualSettings:
          showIndividualSettings ?? this.showIndividualSettings,
      upscaleFactor: upscaleFactor ?? this.upscaleFactor,
      strength: strength ?? this.strength,
      noise: noise ?? this.noise,
      maxUpscale: maxUpscale ?? this.maxUpscale,
      localUpscale: localUpscale ?? this.localUpscale,
    );
  }
}

class ImageWorkflowState {
  const ImageWorkflowState({
    this.mode = ImageWorkflowMode.base,
    this.sourceWidth,
    this.sourceHeight,
    this.sourceImageWidth,
    this.sourceImageHeight,
    this.baseWidth,
    this.baseHeight,
    this.baseStrength,
    this.baseNoise,
    this.enhance = const EnhanceWorkflowSettings(),
    this.upscale = const UpscaleWorkflowSettings(),
    this.isPanelExpanded = false,
    this.isToolRunning = false,
    this.isOutpaint = false,
    this.temporaryEnhanceSource,
    this.enhanceUsesGenerationSize = false,
  });

  final ImageWorkflowMode mode;
  final int? sourceWidth;
  final int? sourceHeight;
  final int? sourceImageWidth;
  final int? sourceImageHeight;
  final int? baseWidth;
  final int? baseHeight;
  final double? baseStrength;
  final double? baseNoise;
  final EnhanceWorkflowSettings enhance;
  final UpscaleWorkflowSettings upscale;
  final bool isPanelExpanded;
  final bool isToolRunning;
  final bool isOutpaint;

  /// A canvas Enhance source belongs to the tool, never to the img2img draft.
  final Uint8List? temporaryEnhanceSource;
  final bool enhanceUsesGenerationSize;

  bool get isEnhance => mode == ImageWorkflowMode.enhance;
  bool get isInpaint => mode == ImageWorkflowMode.inpaint;
  bool get isUpscale => mode == ImageWorkflowMode.upscale;

  ImageWorkflowState copyWith({
    ImageWorkflowMode? mode,
    int? sourceWidth,
    int? sourceHeight,
    int? sourceImageWidth,
    int? sourceImageHeight,
    int? baseWidth,
    int? baseHeight,
    double? baseStrength,
    double? baseNoise,
    EnhanceWorkflowSettings? enhance,
    UpscaleWorkflowSettings? upscale,
    bool? isPanelExpanded,
    bool? isToolRunning,
    bool? isOutpaint,
    Uint8List? temporaryEnhanceSource,
    bool? enhanceUsesGenerationSize,
    bool clearSourceSize = false,
    bool clearBaseSnapshot = false,
  }) {
    return ImageWorkflowState(
      mode: mode ?? this.mode,
      temporaryEnhanceSource:
          temporaryEnhanceSource ?? this.temporaryEnhanceSource,
      enhanceUsesGenerationSize:
          enhanceUsesGenerationSize ?? this.enhanceUsesGenerationSize,
      sourceWidth: clearSourceSize ? null : (sourceWidth ?? this.sourceWidth),
      sourceHeight: clearSourceSize
          ? null
          : (sourceHeight ?? this.sourceHeight),
      sourceImageWidth: clearSourceSize
          ? null
          : (sourceImageWidth ?? this.sourceImageWidth),
      sourceImageHeight: clearSourceSize
          ? null
          : (sourceImageHeight ?? this.sourceImageHeight),
      baseWidth: clearBaseSnapshot ? null : (baseWidth ?? this.baseWidth),
      baseHeight: clearBaseSnapshot ? null : (baseHeight ?? this.baseHeight),
      baseStrength: clearBaseSnapshot
          ? null
          : (baseStrength ?? this.baseStrength),
      baseNoise: clearBaseSnapshot ? null : (baseNoise ?? this.baseNoise),
      enhance: enhance ?? this.enhance,
      upscale: upscale ?? this.upscale,
      isPanelExpanded: isPanelExpanded ?? this.isPanelExpanded,
      isToolRunning: isToolRunning ?? this.isToolRunning,
      isOutpaint: isOutpaint ?? this.isOutpaint,
    );
  }
}

final imageWorkflowControllerProvider =
    NotifierProvider<ImageWorkflowController, ImageWorkflowState>(
      ImageWorkflowController.new,
    );

/// Request/cost projection. Reading it never writes into the user's draft.
final generationRequestParamsProvider = Provider<ImageParams>((ref) {
  final params = ref.watch(generationParamsNotifierProvider);
  final workflow = ref.watch(imageWorkflowControllerProvider);
  final enabled = ref.watch(generationImg2ImgEnabledProvider);
  return projectGenerationRequest(
    ref
        .read(imageWorkflowControllerProvider.notifier)
        .paramsForGeneration(params),
    workflow,
    enabled: enabled,
  );
});

/// Apply workflow visibility and model limits only after merging draft edits.
ImageParams projectGenerationRequest(
  ImageParams request,
  ImageWorkflowState workflow, {
  required bool enabled,
}) {
  if (enabled ||
      workflow.isEnhance && !workflow.enhance.localUpscale ||
      workflow.isUpscale) {
    return request.constrainedForModel;
  }
  return request
      .copyWith(
        model: ImageModels.resolveBaseModel(request.model),
        action: ImageGenerationAction.generate,
        sourceImage: null,
        maskImage: null,
        inpaintFocusRegion: null,
        isOutpaint: false,
        enhanceWorkflow: false,
        upscaledEnhance: false,
      )
      .constrainedForModel;
}

/// The sidebar continues to show its own workflow while a canvas tool is open.
final draftImageWorkflowProvider = Provider<ImageWorkflowState>((ref) {
  ref.watch(imageWorkflowControllerProvider);
  return ref.read(imageWorkflowControllerProvider.notifier).draftWorkflow;
});

/// Style Explore request/cost projection: honors the draft img2img toggle
/// (stripping source/mask/action when img2img is off) and never inherits a
/// main-page canvas enhance/upscale tool.
final exploreRequestParamsProvider = Provider<ImageParams>((ref) {
  final params = ref.watch(generationParamsNotifierProvider);
  final enabled = ref.watch(generationImg2ImgEnabledProvider);
  final base = enabled
      ? params.copyWith(enhanceWorkflow: false, upscaledEnhance: false)
      : params.copyWith(
          model: ImageModels.resolveBaseModel(params.model),
          action: ImageGenerationAction.generate,
          sourceImage: null,
          maskImage: null,
          inpaintFocusRegion: null,
          isOutpaint: false,
          enhanceWorkflow: false,
          upscaledEnhance: false,
        );
  return base.withCompatiblePreciseReferenceModel.constrainedForModel;
});

final generationImg2ImgEnabledProvider =
    NotifierProvider<GenerationImg2ImgEnabled, bool>(
      GenerationImg2ImgEnabled.new,
    );

class GenerationImg2ImgEnabled extends Notifier<bool> {
  Future<void> _pending = Future.value();
  @override
  bool build() =>
      ref
          .read(localStorageServiceProvider)
          .getSetting<bool>(
            StorageKeys.generationImg2ImgEnabled,
            defaultValue: true,
          ) ??
      true;
  void set(bool value) {
    if (state == value) return;
    state = value;
    final storage = ref.read(localStorageServiceProvider);
    _pending = _pending.then((_) => _persist(storage, value));
  }

  Future<void> flush() => _pending;

  Future<void> _persist(LocalStorageService storage, bool value) async {
    try {
      await storage.setSetting(StorageKeys.generationImg2ImgEnabled, value);
    } catch (_) {
      AppLogger.w('Could not persist image input preference', 'ImageWorkflow');
    }
  }
}

class ImageWorkflowController extends Notifier<ImageWorkflowState> {
  int _sourceImageRequestId = 0;
  int _temporaryToolToken = 0;
  int? _toolAppliedWidth;
  int? _toolAppliedHeight;
  bool _isDisposed = false;
  ImageParams? _toolParamsSnapshot;
  ImageWorkflowState? _toolWorkflowSnapshot;
  Uint8List? _toolSource;

  ImageWorkflowState get draftWorkflow => state.temporaryEnhanceSource != null
      ? (_toolWorkflowSnapshot ?? state)
      : state;

  /// Ownership token for the currently active temporary canvas enhance session.
  /// Returns null when no temporary enhance session is active (including
  /// persistent sidebar enhance mode).
  int? captureTemporaryEnhanceToken() =>
      !_isDisposed && state.temporaryEnhanceSource != null
      ? _temporaryToolToken
      : null;

  /// Releases a temporary enhance session only if it is still owned by [token]
  /// and no tool run is active. Never touches persistent sidebar enhance mode
  /// or a newer temporary tool session.
  bool releaseTemporaryEnhance(int token) {
    if (_isDisposed ||
        state.isToolRunning ||
        token != _temporaryToolToken ||
        state.temporaryEnhanceSource == null) {
      return false;
    }
    closeTemporaryTool();
    return true;
  }

  /// Draft params projection isolated from any active temporary canvas tool.
  /// Preserves explicit size edits made after opening a temporary upscale tool,
  /// while never inheriting the temporary tool's source image or flags.
  ImageParams get isolatedDraftParams {
    final saved = _toolParamsSnapshot;
    if (saved == null || !identical(_params.sourceImage, _toolSource)) {
      return _params;
    }
    return snapshotDraftParams.copyWith(
      width: _params.width == _toolAppliedWidth ? saved.width : _params.width,
      height: _params.height == _toolAppliedHeight
          ? saved.height
          : _params.height,
    );
  }

  /// Draft workflow isolated from any active temporary canvas tool
  /// (enhance or upscale), keeping the snapshot's own enhance/upscale
  /// settings so they always stay aligned with the live draft params.
  ImageWorkflowState get isolatedDraftWorkflow =>
      state.temporaryEnhanceSource != null ||
          (_toolParamsSnapshot != null &&
              identical(_params.sourceImage, _toolSource))
      ? (_toolWorkflowSnapshot ?? state)
      : state;

  /// Records that the draft width/height were explicitly written after a
  /// temporary upscale tool opened, so [isolatedDraftParams] preserves the new
  /// value even when it happens to match the upscale image's dimensions.
  void markDraftSizeOverridden({bool width = false, bool height = false}) {
    if (width) _toolAppliedWidth = null;
    if (height) _toolAppliedHeight = null;
  }

  /// Draft counterpart of [paramsForGeneration] that reads
  /// [isolatedDraftWorkflow] so enhance flags and local-upscale gating share
  /// the exact same workflow source.
  ImageParams draftParamsForGeneration(ImageParams draft) {
    final target = isolatedDraftWorkflow;
    if (target.isEnhance && target.enhance.localUpscale) {
      return draft.copyWith(enhanceWorkflow: false, upscaledEnhance: false);
    }
    return draft;
  }

  /// Saving configuration must not adopt a toolbar's temporary image as the
  /// sidebar source. Keep current prompt/seed/reference edits in that projection.
  ImageParams get snapshotDraftParams {
    final saved = _toolParamsSnapshot;
    if (saved == null || !identical(_params.sourceImage, _toolSource)) {
      return _params;
    }
    return _params.copyWith(
      sourceImage: saved.sourceImage,
      maskImage: saved.maskImage,
      inpaintFocusRegion: saved.inpaintFocusRegion,
      width: saved.width,
      height: saved.height,
      action: saved.action,
      strength: saved.strength,
      noise: saved.noise,
      inpaintStrength: saved.inpaintStrength,
      isOutpaint: saved.isOutpaint,
      enhanceWorkflow: saved.enhanceWorkflow,
      upscaledEnhance: saved.upscaledEnhance,
    );
  }

  ImageWorkflowState get snapshotDraftWorkflow =>
      (_toolWorkflowSnapshot ?? state).copyWith(
        enhance: state.enhance,
        upscale: state.upscale,
      );

  /// The caller validates, backs up and rechecks the draft and workflow first.
  /// Clear temporary ownership so closing a former tool cannot undo the load.
  void restoreConfiguration(
    ImageParams params,
    ImageWorkflowState workflow, {
    bool? img2ImgEnabled,
  }) {
    if (state.isToolRunning) {
      throw StateError('Cannot restore an active image workflow');
    }
    _sourceImageRequestId++;
    _temporaryToolToken++;
    _toolAppliedWidth = null;
    _toolAppliedHeight = null;
    _toolParamsSnapshot = null;
    _toolWorkflowSnapshot = null;
    _toolSource = null;
    if (img2ImgEnabled != null) {
      ref.read(generationImg2ImgEnabledProvider.notifier).set(img2ImgEnabled);
    }
    _paramsNotifier.restoreAgentSnapshot(params);
    state = ImageWorkflowState(
      mode: workflow.mode,
      sourceWidth: workflow.sourceWidth,
      sourceHeight: workflow.sourceHeight,
      sourceImageWidth: workflow.sourceImageWidth,
      sourceImageHeight: workflow.sourceImageHeight,
      baseWidth: workflow.baseWidth,
      baseHeight: workflow.baseHeight,
      baseStrength: workflow.baseStrength,
      baseNoise: workflow.baseNoise,
      enhance: workflow.enhance,
      upscale: workflow.upscale,
      isPanelExpanded: workflow.mode != ImageWorkflowMode.base,
      isOutpaint: workflow.isOutpaint,
    );
    _persistEnhanceSettings(state.enhance);
    _persistUpscaleSettings(state.upscale);
    unawaited(
      _storage.setSetting(
        StorageKeys.localUpscaleBackend,
        state.upscale.backend.name,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.localUpscaleModel,
        state.upscale.localModel,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.localUpscaleScale,
        state.upscale.localScale,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.localSeedvr2Model,
        state.upscale.localSeedvr2Model,
      ),
    );
    unawaited(
      _storage.setSetting(StorageKeys.localSeedvr2Options, {
        for (final e in state.upscale.localSeedvr2Options.entries)
          e.key: e.value.toJson(),
      }),
    );
  }

  ImageParams paramsForGeneration(ImageParams draft) {
    if (state.isEnhance && state.enhance.localUpscale) {
      return draft.copyWith(enhanceWorkflow: false, upscaledEnhance: false);
    }
    final source = state.temporaryEnhanceSource;
    if (source == null) return draft;
    final width = state.enhanceUsesGenerationSize
        ? draft.width
        : state.sourceWidth ?? draft.width;
    final height = state.enhanceUsesGenerationSize
        ? draft.height
        : state.sourceHeight ?? draft.height;
    return canvasEnhanceRequest(draft, state.enhance, source, width, height);
  }

  /// A toolbar operation owns a temporary source. Reopening another tool keeps
  /// the original draft snapshot until the temporary operation is dismissed.
  void openTemporaryTool(
    Uint8List image,
    ImageWorkflowMode mode, {
    bool enhanceUsesGenerationSize = false,
  }) {
    if (state.isToolRunning) return;
    if (state.temporaryEnhanceSource != null || _toolSource != null) {
      closeTemporaryTool();
    }
    _temporaryToolToken++;
    if (mode == ImageWorkflowMode.enhance) {
      _toolWorkflowSnapshot = state;
      _toolAppliedWidth = null;
      _toolAppliedHeight = null;
      final size = _resolveImageSize(image);
      state = ImageWorkflowState(
        mode: ImageWorkflowMode.enhance,
        temporaryEnhanceSource: image,
        enhanceUsesGenerationSize: enhanceUsesGenerationSize,
        sourceWidth: size?.$1,
        sourceHeight: size?.$2,
        sourceImageWidth: size?.$1,
        sourceImageHeight: size?.$2,
        enhance: state.enhance,
        upscale: state.upscale,
      );
      if (!availableEnhanceFactors.contains(state.enhance.upscaleFactor)) {
        state = state.copyWith(
          enhance: state.enhance.copyWith(upscaleFactor: 1),
        );
      }
      return;
    }
    _toolParamsSnapshot = _params;
    _toolWorkflowSnapshot = state;
    enterBaseMode(clearMask: true);
    replaceSourceImage(image, autoAdapt: false);
    _toolSource = _params.sourceImage;
    enterUpscaleMode();
    _toolAppliedWidth = _params.width;
    _toolAppliedHeight = _params.height;
  }

  void closeTemporaryTool() {
    if (state.isToolRunning) return;
    _temporaryToolToken++;
    final retainWidth = _toolAppliedWidth == null;
    final retainHeight = _toolAppliedHeight == null;
    _toolAppliedWidth = null;
    _toolAppliedHeight = null;
    if (state.temporaryEnhanceSource != null) {
      final draft = _toolWorkflowSnapshot ?? _buildDefaultState();
      _toolWorkflowSnapshot = null;
      state = draft.copyWith(enhance: state.enhance, upscale: state.upscale);
      return;
    }
    final params = _toolParamsSnapshot;
    final workflow = _toolWorkflowSnapshot;
    final source = _toolSource;
    _toolParamsSnapshot = null;
    _toolWorkflowSnapshot = null;
    _toolSource = null;
    if (params != null &&
        workflow != null &&
        identical(_params.sourceImage, source)) {
      final enhance = state.enhance;
      final upscale = state.upscale;
      _sourceImageRequestId++;
      _paramsNotifier.restoreImageToolFields(
        params.copyWith(
          width: retainWidth ? _params.width : params.width,
          height: retainHeight ? _params.height : params.height,
        ),
      );
      state = workflow.copyWith(enhance: enhance, upscale: upscale);
    } else if (state.isEnhance || state.isUpscale) {
      enterBaseMode(clearMask: false);
    }
  }

  ImageWorkflowState _buildDefaultState({
    EnhanceWorkflowSettings? enhance,
    UpscaleWorkflowSettings? upscale,
  }) {
    return ImageWorkflowState(
      enhance: enhance ?? const EnhanceWorkflowSettings(),
      upscale: upscale ?? const UpscaleWorkflowSettings(),
    );
  }

  @override
  ImageWorkflowState build() {
    _isDisposed = false;
    ref.onDispose(() {
      _isDisposed = true;
      _sourceImageRequestId++;
    });

    final persistedScale = _readPersistedUpscaleScale();
    final legacyPersistedModel = _readPersistedStringSetting(
      StorageKeys.comfyuiUpscaleModel,
      defaultValue: UpscaleWorkflowSettings.defaultComfyModel,
    );
    final persistedBackend = _readPersistedUpscaleBackend();
    final persistedComfyModule = _readPersistedComfyUpscaleModule(
      fallbackModel: legacyPersistedModel,
    );
    final persistedRegularModel = _readPersistedComfyModelForModule(
      ComfyUpscaleModule.regular,
      legacyModel: legacyPersistedModel,
    );
    final persistedSeedvr2Model = _readPersistedComfyModelForModule(
      ComfyUpscaleModule.seedvr2,
      legacyModel: legacyPersistedModel,
    );
    final regularModel = persistedRegularModel.trim();
    final seedvr2Model = persistedSeedvr2Model.trim().isNotEmpty
        ? persistedSeedvr2Model.trim()
        : UpscaleWorkflowSettings.defaultComfyModel;
    final rtxModel = legacyPersistedModel.trim().isNotEmpty
        ? legacyPersistedModel.trim()
        : seedvr2Model;
    final currentModel = switch (persistedComfyModule) {
      ComfyUpscaleModule.regular => regularModel,
      ComfyUpscaleModule.seedvr2 => seedvr2Model,
      ComfyUpscaleModule.rtx => rtxModel,
    };
    final persistedSeedvr2VaeTileSize = _readPersistedIntSetting(
      StorageKeys.comfyuiSeedvr2VaeTileSize,
      defaultValue: UpscaleWorkflowSettings.defaultSeedvr2VaeTileSize,
      min: UpscaleWorkflowSettings.minSeedvr2VaeTileSize,
      max: UpscaleWorkflowSettings.maxSeedvr2VaeTileSize,
    );
    final persistedSeedvr2Tiled =
        _storage.getSetting<bool>(
          StorageKeys.comfyuiSeedvr2Tiled,
          defaultValue: false,
        ) ??
        false;
    final persistedSeedvr2TileSize = _readPersistedIntSetting(
      StorageKeys.comfyuiSeedvr2TileSize,
      defaultValue: UpscaleWorkflowSettings.defaultSeedvr2TileSize,
      min: UpscaleWorkflowSettings.minSeedvr2TileSize,
      max: UpscaleWorkflowSettings.maxSeedvr2TileSize,
    );
    final persistedSeedvr2BlocksToSwap = _readPersistedIntSetting(
      StorageKeys.comfyuiSeedvr2BlocksToSwap,
      defaultValue: UpscaleWorkflowSettings.defaultSeedvr2BlocksToSwap,
      min: UpscaleWorkflowSettings.minSeedvr2BlocksToSwap,
      max: UpscaleWorkflowSettings.maxSeedvr2BlocksToSwap,
    );
    final persistedEnhance = _readPersistedEnhanceSettings();

    return _buildDefaultState(
      enhance: persistedEnhance,
      upscale: UpscaleWorkflowSettings(
        backend: persistedBackend,
        localModel: _readPersistedStringSetting(
          StorageKeys.localUpscaleModel,
          defaultValue: 'anime',
        ),
        localScale:
            (_storage.getSetting<num>(
                      StorageKeys.localUpscaleScale,
                      defaultValue: 1.5,
                    ) ??
                    1.5)
                .toDouble()
                .clamp(1.0, 4.0),
        localSeedvr2Model:
            advancedUpscaleCatalog
                .where(
                  (model) =>
                      model.method == LocalUpscaleMethod.seedvr2 &&
                      model.id ==
                          _storage.getSetting(StorageKeys.localSeedvr2Model),
                )
                .firstOrNull
                ?.id ??
            'seedvr2-3b',
        localSeedvr2Options: _readLocalSeedvr2Options(),
        comfyModule: persistedComfyModule,
        comfyScale: persistedScale,
        comfyModel: currentModel,
        comfyRegularModel: regularModel,
        comfySeedvr2Model: seedvr2Model,
        seedvr2VaeTileSize: persistedSeedvr2VaeTileSize,
        seedvr2Tiled: persistedSeedvr2Tiled,
        seedvr2TileSize: persistedSeedvr2TileSize,
        seedvr2BlocksToSwap: persistedSeedvr2BlocksToSwap,
      ),
    );
  }

  GenerationParamsNotifier get _paramsNotifier =>
      ref.read(generationParamsNotifierProvider.notifier);

  ImageParams get _params => ref.read(generationParamsNotifierProvider);
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  double _readPersistedUpscaleScale() {
    final rawValue = _storage.getSetting(StorageKeys.comfyuiUpscaleScale);
    if (rawValue is int) {
      return rawValue.toDouble().clamp(
        UpscaleWorkflowSettings.minScale,
        UpscaleWorkflowSettings.maxScale,
      );
    }
    if (rawValue is double) {
      return rawValue.clamp(
        UpscaleWorkflowSettings.minScale,
        UpscaleWorkflowSettings.maxScale,
      );
    }
    return UpscaleWorkflowSettings.defaultComfyScale;
  }

  String _readPersistedStringSetting(String key, {String defaultValue = ''}) {
    final rawValue = _storage.getSetting(key);
    if (rawValue is String && rawValue.trim().isNotEmpty) {
      return rawValue.trim();
    }
    return defaultValue;
  }

  UpscaleBackend _readPersistedUpscaleBackend() {
    final rawValue = _storage.getSetting<String>(
      StorageKeys.localUpscaleBackend,
      defaultValue: _storage.getSetting<String>(
        StorageKeys.comfyuiUpscaleBackend,
      ),
    );
    for (final backend in UpscaleBackend.values) {
      if (backend.name == rawValue) {
        return backend == UpscaleBackend.comfyui
            ? UpscaleBackend.local
            : backend;
      }
    }
    return UpscaleWorkflowSettings.defaultBackend;
  }

  ComfyUpscaleModule _readPersistedComfyUpscaleModule({
    required String fallbackModel,
  }) {
    final rawValue = _storage.getSetting<String>(
      StorageKeys.comfyuiUpscaleModule,
      defaultValue: null,
    );
    for (final module in ComfyUpscaleModule.values) {
      if (module.name == rawValue) {
        return module;
      }
    }
    return isComfySeedvr2UpscaleModel(fallbackModel)
        ? ComfyUpscaleModule.seedvr2
        : ComfyUpscaleModule.regular;
  }

  String _readPersistedComfyModelForModule(
    ComfyUpscaleModule module, {
    required String legacyModel,
  }) {
    final key = switch (module) {
      ComfyUpscaleModule.regular => StorageKeys.comfyuiUpscaleRegularModel,
      ComfyUpscaleModule.seedvr2 => StorageKeys.comfyuiUpscaleSeedvr2Model,
      ComfyUpscaleModule.rtx => null,
    };

    if (key != null) {
      final moduleModel = _readPersistedStringSetting(key);
      if (moduleModel.isNotEmpty) return moduleModel;
    }

    final normalizedLegacyModel = legacyModel.trim();
    if (normalizedLegacyModel.isEmpty) {
      return defaultComfyUpscaleModelForModule(module);
    }

    final legacyIsSeedvr2 = isComfySeedvr2UpscaleModel(normalizedLegacyModel);
    return switch (module) {
      ComfyUpscaleModule.regular when !legacyIsSeedvr2 => normalizedLegacyModel,
      ComfyUpscaleModule.seedvr2 when legacyIsSeedvr2 => normalizedLegacyModel,
      ComfyUpscaleModule.rtx => normalizedLegacyModel,
      _ => defaultComfyUpscaleModelForModule(module),
    };
  }

  int _readPersistedIntSetting(
    String key, {
    required int defaultValue,
    required int min,
    required int max,
  }) {
    final rawValue = _storage.getSetting(key);
    final intValue = switch (rawValue) {
      final int value => value,
      final double value => value.round(),
      final String value => int.tryParse(value) ?? defaultValue,
      _ => defaultValue,
    };
    return intValue.clamp(min, max).toInt();
  }

  EnhanceWorkflowSettings _readPersistedEnhanceSettings() {
    final rawMagnitude = _storage.getSetting(
      StorageKeys.workflowEnhanceMagnitude,
    );
    final rawShowIndividual = _storage.getSetting<bool>(
      StorageKeys.workflowEnhanceShowIndividualSettings,
      defaultValue: const EnhanceWorkflowSettings().showIndividualSettings,
    );
    final rawUpscaleFactor = _storage.getSetting(
      StorageKeys.workflowEnhanceUpscaleFactor,
    );
    final rawStrength = _storage.getSetting(
      StorageKeys.workflowEnhanceStrength,
    );
    final rawNoise = _storage.getSetting(StorageKeys.workflowEnhanceNoise);
    final rawMaxUpscale = _storage.getSetting<bool>(
      StorageKeys.workflowEnhanceMaxUpscale,
    );

    double asDouble(dynamic value, double fallback) {
      if (value is int) return value.toDouble();
      if (value is double) return value;
      return fallback;
    }

    return EnhanceWorkflowSettings(
      magnitude: asDouble(
        rawMagnitude,
        const EnhanceWorkflowSettings().magnitude,
      ).clamp(0.0, 1.0),
      showIndividualSettings:
          rawShowIndividual ??
          const EnhanceWorkflowSettings().showIndividualSettings,
      upscaleFactor: asDouble(
        rawUpscaleFactor,
        const EnhanceWorkflowSettings().upscaleFactor,
      ).clamp(1.0, 2.0),
      strength: asDouble(
        rawStrength,
        const EnhanceWorkflowSettings().strength,
      ).clamp(0.0, 1.0),
      noise: asDouble(
        rawNoise,
        const EnhanceWorkflowSettings().noise,
      ).clamp(0.0, 1.0),
      maxUpscale: rawMaxUpscale ?? const EnhanceWorkflowSettings().maxUpscale,
      localUpscale:
          _storage.getSetting<bool>(
            StorageKeys.workflowEnhanceLocal,
            defaultValue: false,
          ) ??
          false,
    );
  }

  void _persistUpscaleSettings(UpscaleWorkflowSettings settings) {
    final activeModel = settings.comfyModel.trim();
    final regularModel = settings.comfyRegularModel.trim();
    final seedvr2Model = settings.comfySeedvr2Model.trim();
    if (activeModel.isNotEmpty) {
      unawaited(
        _storage.setSetting(StorageKeys.comfyuiUpscaleModel, activeModel),
      );
    }
    if (regularModel.isNotEmpty) {
      unawaited(
        _storage.setSetting(
          StorageKeys.comfyuiUpscaleRegularModel,
          regularModel,
        ),
      );
    }
    if (seedvr2Model.isNotEmpty) {
      unawaited(
        _storage.setSetting(
          StorageKeys.comfyuiUpscaleSeedvr2Model,
          seedvr2Model,
        ),
      );
    }
    unawaited(
      _storage.setSetting(StorageKeys.comfyuiUpscaleScale, settings.comfyScale),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.comfyuiUpscaleBackend,
        settings.backend.name,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.comfyuiUpscaleModule,
        settings.comfyModule.name,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.comfyuiSeedvr2VaeTileSize,
        settings.seedvr2VaeTileSize,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.comfyuiSeedvr2Tiled,
        settings.seedvr2Tiled,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.comfyuiSeedvr2TileSize,
        settings.seedvr2TileSize,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.comfyuiSeedvr2BlocksToSwap,
        settings.seedvr2BlocksToSwap,
      ),
    );
  }

  void _persistEnhanceSettings(EnhanceWorkflowSettings settings) {
    unawaited(
      _storage.setSetting(
        StorageKeys.workflowEnhanceLocal,
        settings.localUpscale,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.workflowEnhanceMagnitude,
        settings.magnitude,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.workflowEnhanceShowIndividualSettings,
        settings.showIndividualSettings,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.workflowEnhanceUpscaleFactor,
        settings.upscaleFactor,
      ),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.workflowEnhanceStrength,
        settings.strength,
      ),
    );
    unawaited(
      _storage.setSetting(StorageKeys.workflowEnhanceNoise, settings.noise),
    );
    unawaited(
      _storage.setSetting(
        StorageKeys.workflowEnhanceMaxUpscale,
        settings.maxUpscale,
      ),
    );
  }

  /// 设置源图像，自动同步到 NovelAI Web 的 Image2Image 导入分辨率
  ///
  /// 官网会按当前参数尺寸、模型族和图片宽高比选择 64-grid 分辨率，
  /// 并在发送请求前把源图 resize 到同一尺寸；导入阶段保留原始图片字节。
  void replaceSourceImage(
    Uint8List imageBytes, {
    int? sourceWidth,
    int? sourceHeight,
    bool autoAdapt = true,
  }) {
    if (state.isToolRunning) return;
    _sourceImageRequestId++;

    int? effectiveWidth = sourceWidth;
    int? effectiveHeight = sourceHeight;
    NaiImportImageInfo? importInfo;

    if (autoAdapt) {
      importInfo = NaiResolutionAdapter.describeImageForImport(
        imageBytes,
        currentWidth: sourceWidth ?? _params.width,
        currentHeight: sourceHeight ?? _params.height,
        isStableDiffusionFamily: _usesStableDiffusionImportBounds(
          _params.model,
        ),
      );
      if (importInfo != null) {
        effectiveWidth = importInfo.width;
        effectiveHeight = importInfo.height;
      }
    }

    _commitSourceImage(
      imageBytes,
      effectiveWidth: effectiveWidth,
      effectiveHeight: effectiveHeight,
      importInfo: importInfo,
    );
  }

  /// 异步设置源图像，用于拖入/文件选择等用户交互入口。
  ///
  /// 大图的尺寸解析会在后台 isolate 中执行；Lanczos3 重采样延迟到请求阶段。
  Future<void> replaceSourceImageAsync(
    Uint8List imageBytes, {
    int? sourceWidth,
    int? sourceHeight,
    bool autoAdapt = true,
  }) async {
    if (state.isToolRunning) return;
    if (!autoAdapt) {
      replaceSourceImage(
        imageBytes,
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        autoAdapt: false,
      );
      return;
    }

    final requestId = ++_sourceImageRequestId;
    final params = _params;
    final importContext = _sourceImportContext;
    final importInfo = await NaiResolutionAdapter.describeImageForImportAsync(
      imageBytes,
      currentWidth: sourceWidth ?? params.width,
      currentHeight: sourceHeight ?? params.height,
      isStableDiffusionFamily: _usesStableDiffusionImportBounds(params.model),
    );

    if (_isDisposed ||
        requestId != _sourceImageRequestId ||
        importContext != _sourceImportContext) {
      return;
    }

    _commitSourceImage(
      imageBytes,
      effectiveWidth: importInfo?.width ?? sourceWidth,
      effectiveHeight: importInfo?.height ?? sourceHeight,
      importInfo: importInfo,
    );
  }

  // Only source-dependent edits cancel an import; prompt edits remain valid.
  Object get _sourceImportContext => (
    _params.sourceImage,
    _params.maskImage,
    _params.width,
    _params.height,
    _params.model,
    state.mode,
    state.isOutpaint,
    state.isToolRunning,
  );

  void _commitSourceImage(
    Uint8List effectiveBytes, {
    int? effectiveWidth,
    int? effectiveHeight,
    NaiImportImageInfo? importInfo,
  }) {
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    if (importInfo != null && importInfo.sizeChanged) {
      AppLogger.i(
        'Image import size adapted: ${importInfo.resizeDescription}',
        'ImageWorkflow',
      );
    }

    ref.read(generationImg2ImgEnabledProvider.notifier).set(true);
    _paramsNotifier.setSourceImage(effectiveBytes);
    _paramsNotifier.updateIsOutpaint(false);

    final requestSize = _resolveImageSize(
      effectiveBytes,
      width: effectiveWidth,
      height: effectiveHeight,
    );
    final sourceImageSize = importInfo == null
        ? _resolveImageSize(effectiveBytes)
        : (importInfo.originalWidth, importInfo.originalHeight);
    state = state.copyWith(
      sourceWidth: requestSize?.$1,
      sourceHeight: requestSize?.$2,
      sourceImageWidth: sourceImageSize?.$1,
      sourceImageHeight: sourceImageSize?.$2,
      isOutpaint: false,
    );

    switch (state.mode) {
      case ImageWorkflowMode.enhance:
        _ensureBaseSnapshot();
        _applyEnhanceToParams();
        break;
      case ImageWorkflowMode.upscale:
        _ensureBaseSnapshot();
        _applySourceSizeToParams();
        break;
      case ImageWorkflowMode.inpaint:
        _restoreBaseParams();
        _applySourceSizeToParams();
        _paramsNotifier.setMaskImage(null);
        state = state.copyWith(
          mode: ImageWorkflowMode.base,
          isOutpaint: false,
          clearBaseSnapshot: true,
        );
        _paramsNotifier.updateAction(ImageGenerationAction.img2img);
        break;
      case ImageWorkflowMode.base:
        _ensureBaseSnapshot();
        _applySourceSizeToParams();
        _paramsNotifier.updateAction(ImageGenerationAction.img2img);
        break;
    }
  }

  void clearSourceImage() {
    if (state.isToolRunning) return;
    _sourceImageRequestId++;
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    if (state.baseWidth != null || state.baseHeight != null) {
      _restoreBaseParams();
    } else if (ImageModels.isInpaintingModel(_params.model)) {
      _paramsNotifier.updateModel(
        ImageModels.resolveBaseModel(_params.model),
        persist: false,
      );
    }

    _paramsNotifier.clearImg2Img();
    _paramsNotifier.setMaskImage(null);
    state = _buildDefaultState(enhance: state.enhance, upscale: state.upscale);
  }

  void setPanelExpanded(bool value) {
    if (state.temporaryEnhanceSource != null) {
      _toolWorkflowSnapshot = draftWorkflow.copyWith(isPanelExpanded: value);
      state = state.copyWith();
      return;
    }
    state = state.copyWith(isPanelExpanded: value);
  }

  void setToolRunning(bool value) =>
      state = state.copyWith(isToolRunning: value);

  void setSourceImageDimensions(int? width, int? height) {
    state = state.copyWith(sourceWidth: width, sourceHeight: height);
    if (state.mode == ImageWorkflowMode.enhance) {
      _applyEnhanceToParams();
    }
  }

  /// Synchronize an explicit external target size (e.g. bridge set_params)
  /// without mutating original source image pixel dimensions. Keeps the base
  /// snapshot aligned so enhance/upscale/inpaint/base transitions and
  /// clearSourceImage restore the confirmed size.
  void syncTargetSize(int width, int height) {
    if (state.temporaryEnhanceSource != null || _params.sourceImage == null) {
      return;
    }
    state = state.copyWith(
      sourceWidth: width,
      sourceHeight: height,
      baseWidth: width,
      baseHeight: height,
      baseStrength: state.baseStrength ?? _params.strength,
      baseNoise: state.baseNoise ?? _params.noise,
    );
  }

  void enterUpscaleMode() {
    if (state.isToolRunning) return;
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    if (_params.sourceImage == null) {
      return;
    }

    if (state.mode == ImageWorkflowMode.enhance) {
      _restoreBaseParams();
    }
    if (state.mode == ImageWorkflowMode.inpaint) {
      _restoreBaseParams();
    }

    _ensureBaseSnapshot();
    state = state.copyWith(
      mode: ImageWorkflowMode.upscale,
      isPanelExpanded: true,
      isOutpaint: false,
    );
    _applySourceSizeToParams();
    _paramsNotifier.updateIsOutpaint(false);
    _paramsNotifier.updateAction(ImageGenerationAction.img2img);
  }

  void exitUpscaleMode() {
    if (state.isToolRunning) return;
    if (state.mode != ImageWorkflowMode.upscale) {
      return;
    }

    _restoreBaseParams();
    state = state.copyWith(
      mode: ImageWorkflowMode.base,
      isOutpaint: false,
      clearBaseSnapshot: true,
    );
    _paramsNotifier.updateIsOutpaint(false);
    _paramsNotifier.updateAction(
      _params.sourceImage != null
          ? ImageGenerationAction.img2img
          : ImageGenerationAction.generate,
    );
  }

  void updateUpscaleComfyScale(double scale) {
    final nextSettings = state.upscale.copyWith(
      comfyScale: scale.clamp(
        UpscaleWorkflowSettings.minScale,
        UpscaleWorkflowSettings.maxScale,
      ),
    );
    state = state.copyWith(upscale: nextSettings);
    _persistUpscaleSettings(nextSettings);
  }

  void updateUpscaleComfyModel(String model) {
    final nextSettings = state.upscale.copyWithComfyModelForModule(
      state.upscale.comfyModule,
      model,
    );
    state = state.copyWith(upscale: nextSettings);
    _persistUpscaleSettings(nextSettings);
  }

  void updateComfyUpscaleModule(ComfyUpscaleModule module) {
    final nextSettings = state.upscale.copyWith(
      comfyModule: module,
      comfyModel: state.upscale.comfyModelForModule(module),
    );
    state = state.copyWith(upscale: nextSettings);
    _persistUpscaleSettings(nextSettings);
  }

  void updateUpscaleBackend(UpscaleBackend backend) {
    if (state.isToolRunning) return;
    final nextSettings = state.upscale.copyWith(backend: backend);
    state = state.copyWith(upscale: nextSettings);
    unawaited(
      _storage.setSetting(StorageKeys.localUpscaleBackend, backend.name),
    );
  }

  Future<void> setDefaultUpscale(
    UpscaleBackend backend, {
    String? model,
  }) async {
    if (state.isToolRunning) throw StateError('busy');
    final original = state.upscale;
    final seed = advancedUpscaleCatalog.any(
      (item) => item.id == model && item.method == LocalUpscaleMethod.seedvr2,
    );
    final changes = <String, Object>{
      StorageKeys.localUpscaleBackend: backend.name,
      if (model != null) StorageKeys.localUpscaleModel: model,
      if (seed) StorageKeys.localSeedvr2Model: model!,
    };
    final before = {
      for (final key in changes.keys) key: _storage.getSetting<Object?>(key),
    };
    final touched = <String>[];
    bool unchanged() =>
        !_isDisposed &&
        !state.isToolRunning &&
        state.upscale.backend == original.backend &&
        state.upscale.localModel == original.localModel &&
        state.upscale.localSeedvr2Model == original.localSeedvr2Model;
    try {
      for (final entry in changes.entries) {
        if (!unchanged() ||
            _storage.getSetting<Object?>(entry.key) != before[entry.key]) {
          throw StateError('Upscale preferences changed while saving');
        }
        touched.add(entry.key);
        await _storage.setSetting(entry.key, entry.value);
      }
      if (!unchanged()) {
        throw StateError('Upscale preferences changed while saving');
      }
      state = state.copyWith(
        upscale: state.upscale.copyWith(
          backend: backend,
          localModel: model,
          localSeedvr2Model: seed ? model : null,
        ),
      );
    } catch (_) {
      for (final key in touched.reversed) {
        if (_storage.getSetting<Object?>(key) == changes[key]) {
          if (before[key] == null) {
            await _storage.deleteSetting(key);
          } else {
            await _storage.setSetting(key, before[key]);
          }
        }
      }
      rethrow;
    }
  }

  int get sourceRevision => _sourceImageRequestId;
  bool get isDisposed => _isDisposed;

  Map<String, Seedvr2Options> _readLocalSeedvr2Options() {
    final raw = _storage.getSetting(StorageKeys.localSeedvr2Options);
    return Map.unmodifiable({
      for (final id
          in advancedUpscaleCatalog
              .where((model) => model.method == LocalUpscaleMethod.seedvr2)
              .map((model) => model.id))
        if (raw is Map && raw[id] is Map)
          id: Seedvr2Options.fromJson(raw[id], modelId: id),
    });
  }

  void updateLocalUpscaleModel(String model) {
    if (state.isToolRunning) return;
    final seedvr2 = advancedUpscaleCatalog.any(
      (item) => item.id == model && item.method == LocalUpscaleMethod.seedvr2,
    );
    state = state.copyWith(
      upscale: state.upscale.copyWith(
        localModel: model,
        localSeedvr2Model: seedvr2 ? model : null,
      ),
    );
    unawaited(_storage.setSetting(StorageKeys.localUpscaleModel, model));
    if (seedvr2) {
      unawaited(_storage.setSetting(StorageKeys.localSeedvr2Model, model));
    }
  }

  void updateLocalSeedvr2Options(Seedvr2Options options) {
    if (state.isToolRunning) return;
    final id = state.upscale.localModel;
    if (!id.startsWith('seedvr2-')) return;
    unawaited(setLocalSeedvr2Options(id, options));
  }

  Future<void> setLocalSeedvr2Options(String id, Seedvr2Options options) async {
    if (state.isToolRunning) throw StateError('busy');
    if (!advancedUpscaleCatalog.any(
      (item) => item.id == id && item.method == LocalUpscaleMethod.seedvr2,
    )) {
      throw ArgumentError.value(id, 'id');
    }
    final values = Map<String, Seedvr2Options>.unmodifiable({
      ...state.upscale.localSeedvr2Options,
      id: options.normalized(id),
    });
    state = state.copyWith(
      upscale: state.upscale.copyWith(localSeedvr2Options: values),
    );
    await _storage.setSetting(StorageKeys.localSeedvr2Options, {
      for (final entry in values.entries) entry.key: entry.value.toJson(),
    });
  }

  void updateLocalUpscaleScale(double scale) {
    if (state.isToolRunning || !scale.isFinite) return;
    final value = scale.clamp(1.0, 4.0);
    state = state.copyWith(upscale: state.upscale.copyWith(localScale: value));
    unawaited(_storage.setSetting(StorageKeys.localUpscaleScale, value));
  }

  void updateSeedvr2VaeTileSize(double value) {
    final nextSettings = state.upscale.copyWith(
      seedvr2VaeTileSize: value
          .round()
          .clamp(
            UpscaleWorkflowSettings.minSeedvr2VaeTileSize,
            UpscaleWorkflowSettings.maxSeedvr2VaeTileSize,
          )
          .toInt(),
    );
    state = state.copyWith(upscale: nextSettings);
    _persistUpscaleSettings(nextSettings);
  }

  void updateSeedvr2Tiled(bool value) {
    final nextSettings = state.upscale.copyWith(seedvr2Tiled: value);
    state = state.copyWith(upscale: nextSettings);
    _persistUpscaleSettings(nextSettings);
  }

  void updateSeedvr2TileSize(double value) {
    final nextSettings = state.upscale.copyWith(
      seedvr2TileSize: value
          .round()
          .clamp(
            UpscaleWorkflowSettings.minSeedvr2TileSize,
            UpscaleWorkflowSettings.maxSeedvr2TileSize,
          )
          .toInt(),
    );
    state = state.copyWith(upscale: nextSettings);
    _persistUpscaleSettings(nextSettings);
  }

  void updateSeedvr2BlocksToSwap(double value) {
    final nextSettings = state.upscale.copyWith(
      seedvr2BlocksToSwap: value
          .round()
          .clamp(
            UpscaleWorkflowSettings.minSeedvr2BlocksToSwap,
            UpscaleWorkflowSettings.maxSeedvr2BlocksToSwap,
          )
          .toInt(),
    );
    state = state.copyWith(upscale: nextSettings);
    _persistUpscaleSettings(nextSettings);
  }

  void applyInpaintEditorResult({
    Uint8List? sourceImage,
    int? sourceWidth,
    int? sourceHeight,
    required Uint8List? maskImage,
    InpaintFocusRegion? focusRegion,
    bool sourceIsOutpaint = true,
    bool useExactSourceDimensions = false,
  }) {
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    final hasReplacementSource = sourceImage != null;
    if (hasReplacementSource) {
      if (sourceWidth == null || sourceHeight == null) {
        throw ArgumentError(
          sourceIsOutpaint
              ? 'Outpaint source dimensions are required'
              : 'Editor source dimensions are required',
        );
      }
      if (sourceIsOutpaint &&
          !NaiResolutionAdapter.isCompatible(sourceWidth, sourceHeight)) {
        throw ArgumentError('Outpaint source dimensions must be 64-compatible');
      }
    }

    if (_params.sourceImage == null && !hasReplacementSource) {
      return;
    }
    ref.read(generationImg2ImgEnabledProvider.notifier).set(true);

    if (state.mode == ImageWorkflowMode.enhance ||
        state.mode == ImageWorkflowMode.upscale) {
      _restoreBaseParams();
    }

    NaiImportImageInfo? importInfo;
    if (hasReplacementSource) {
      _paramsNotifier.setSourceImage(sourceImage);
      if (!useExactSourceDimensions) {
        importInfo = NaiResolutionAdapter.describeImageForImport(
          sourceImage,
          currentWidth: _params.width,
          currentHeight: _params.height,
          isStableDiffusionFamily: _usesStableDiffusionImportBounds(
            _params.model,
          ),
        );
      }
    }

    _ensureBaseSnapshot();

    final actualSourceWidth = hasReplacementSource
        ? (importInfo?.originalWidth ?? sourceWidth)
        : (state.sourceImageWidth ?? state.sourceWidth);
    final actualSourceHeight = hasReplacementSource
        ? (importInfo?.originalHeight ?? sourceHeight)
        : (state.sourceImageHeight ?? state.sourceHeight);
    final nextIsOutpaint = hasReplacementSource
        ? sourceIsOutpaint
        : state.isOutpaint;
    state = state.copyWith(
      mode: ImageWorkflowMode.inpaint,
      sourceWidth: hasReplacementSource
          ? (importInfo?.width ?? sourceWidth)
          : null,
      sourceHeight: hasReplacementSource
          ? (importInfo?.height ?? sourceHeight)
          : null,
      sourceImageWidth: hasReplacementSource ? actualSourceWidth : null,
      sourceImageHeight: hasReplacementSource ? actualSourceHeight : null,
      isPanelExpanded: true,
      isOutpaint: nextIsOutpaint,
    );

    _applySourceSizeToParams();
    _paramsNotifier.setMaskImage(maskImage, focusRegion: focusRegion);
    _syncInpaintRequestState();
  }

  void enterEnhanceMode() {
    if (state.isToolRunning) return;
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    if (_params.sourceImage == null) {
      return;
    }

    if (state.mode == ImageWorkflowMode.upscale) {
      _restoreBaseParams();
    }

    _ensureBaseSnapshot();
    state = state.copyWith(
      mode: ImageWorkflowMode.enhance,
      isPanelExpanded: true,
      isOutpaint: false,
    );
    _paramsNotifier.updateIsOutpaint(false);
    if (!availableEnhanceFactors.contains(state.enhance.upscaleFactor)) {
      state = state.copyWith(
        enhance: state.enhance.copyWith(upscaleFactor: 1.0),
      );
    }
    _applyEnhanceToParams();
  }

  void exitEnhanceMode() {
    if (state.isToolRunning) return;
    if (state.temporaryEnhanceSource != null) {
      closeTemporaryTool();
      return;
    }
    if (state.mode != ImageWorkflowMode.enhance) {
      return;
    }

    _restoreBaseParams();
    state = state.copyWith(
      mode: ImageWorkflowMode.base,
      isOutpaint: false,
      clearBaseSnapshot: true,
    );
    _paramsNotifier.updateIsOutpaint(false);
    _paramsNotifier.updateAction(
      _params.sourceImage != null
          ? ImageGenerationAction.img2img
          : ImageGenerationAction.generate,
    );
  }

  void enterInpaintMode() {
    if (state.isToolRunning) return;
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    if (_params.sourceImage == null) {
      return;
    }

    if (state.mode == ImageWorkflowMode.enhance) {
      _restoreBaseParams();
    }
    if (state.mode == ImageWorkflowMode.upscale) {
      _restoreBaseParams();
    }

    _ensureBaseSnapshot();
    state = state.copyWith(
      mode: ImageWorkflowMode.inpaint,
      isPanelExpanded: true,
      isOutpaint: false,
    );

    _applySourceSizeToParams();
    _syncInpaintRequestState();
  }

  void enterBaseMode({bool clearMask = true}) {
    if (state.isToolRunning) return;
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    final shouldRestoreBaseSnapshot =
        state.mode == ImageWorkflowMode.enhance ||
        state.mode == ImageWorkflowMode.inpaint ||
        state.mode == ImageWorkflowMode.upscale;

    if (shouldRestoreBaseSnapshot) {
      _restoreBaseParams();
    }

    if (clearMask) {
      _paramsNotifier.setMaskImage(null);
    }

    state = state.copyWith(
      mode: ImageWorkflowMode.base,
      isOutpaint: false,
      clearBaseSnapshot: shouldRestoreBaseSnapshot,
    );
    _applySourceSizeToParams();
    _paramsNotifier.updateIsOutpaint(false);
    _paramsNotifier.updateAction(
      _params.sourceImage != null
          ? ImageGenerationAction.img2img
          : ImageGenerationAction.generate,
    );
  }

  void onMaskChanged(Uint8List? mask) {
    if (state.temporaryEnhanceSource != null) closeTemporaryTool();
    _paramsNotifier.setMaskImage(mask);
    if (state.mode == ImageWorkflowMode.inpaint) {
      _syncInpaintRequestState();
    }
  }

  void updateEnhanceMagnitude(double value) {
    final resolved = _resolveMagnitude(value);
    final nextSettings = state.enhance.copyWith(
      magnitude: value.clamp(0.0, 1.0),
      strength: state.enhance.showIndividualSettings
          ? state.enhance.strength
          : resolved.$1,
      noise: state.enhance.showIndividualSettings
          ? state.enhance.noise
          : resolved.$2,
    );
    state = state.copyWith(enhance: nextSettings);
    _persistEnhanceSettings(nextSettings);

    if (!state.enhance.showIndividualSettings) {
      _applyEnhanceToParams();
    }
  }

  void toggleEnhanceIndividualSettings(bool value) {
    final resolved = _resolveMagnitude(state.enhance.magnitude);
    final nextSettings = state.enhance.copyWith(
      showIndividualSettings: value,
      strength: value ? _params.strength : resolved.$1,
      noise: value ? _params.noise : resolved.$2,
    );
    state = state.copyWith(enhance: nextSettings);
    _persistEnhanceSettings(nextSettings);
    _applyEnhanceToParams();
  }

  void updateEnhanceUpscaleFactor(double factor) {
    if (!availableEnhanceFactors.contains(factor)) return;
    final nextSettings = state.enhance.copyWith(
      upscaleFactor: factor,
      maxUpscale: false,
      localUpscale: false,
    );
    state = state.copyWith(enhance: nextSettings);
    _persistEnhanceSettings(nextSettings);
    _applyEnhanceToParams();
  }

  /// 切换 V5 Max✨ 档（服务端端到端放大）。
  ///
  /// 关闭时回落到已保存的放大倍数档。
  void setEnhanceMaxUpscale(bool enabled) {
    final nextSettings = state.enhance.copyWith(
      maxUpscale: enabled,
      localUpscale: false,
    );
    state = state.copyWith(enhance: nextSettings);
    _persistEnhanceSettings(nextSettings);
    _applyEnhanceToParams();
  }

  /// Generate at the draft dimensions, then upscale each result locally.
  void setEnhanceLocalUpscale() {
    final settings = state.enhance.copyWith(localUpscale: true);
    state = state.copyWith(enhance: settings);
    _persistEnhanceSettings(settings);
    if (state.temporaryEnhanceSource == null) _restoreBaseParams();
  }

  /// Canvas settings follow the next request, not an upscaled preview's pixels.
  bool get isEnhanceMaxUpscaleEligible => MaxEnhanceMath.isEligible(
    ImageModels.resolveBaseModel(_params.model),
    state.enhanceUsesGenerationSize ? _params.width : state.sourceWidth,
    state.enhanceUsesGenerationSize ? _params.height : state.sourceHeight,
  );

  List<double> get availableEnhanceFactors {
    final width = state.enhanceUsesGenerationSize
        ? _params.width
        : state.sourceWidth ?? _params.width;
    final height = state.enhanceUsesGenerationSize
        ? _params.height
        : state.sourceHeight ?? _params.height;
    return canvasEnhanceFactors(
      ImageModels.resolveBaseModel(_params.model),
      width,
      height,
    );
  }

  void updateEnhanceIndividualSettings({double? strength, double? noise}) {
    final nextSettings = state.enhance.copyWith(
      showIndividualSettings: true,
      strength: strength ?? state.enhance.strength,
      noise: noise ?? state.enhance.noise,
    );
    state = state.copyWith(enhance: nextSettings);
    _persistEnhanceSettings(nextSettings);
    _applyEnhanceToParams();
  }

  void _ensureBaseSnapshot() {
    if (state.baseWidth != null &&
        state.baseHeight != null &&
        state.baseStrength != null &&
        state.baseNoise != null) {
      return;
    }

    state = state.copyWith(
      baseWidth: _params.width,
      baseHeight: _params.height,
      baseStrength: _params.strength,
      baseNoise: _params.noise,
    );
  }

  void _restoreBaseParams() {
    if (state.baseWidth != null && state.baseHeight != null) {
      _paramsNotifier.updateSize(
        state.baseWidth!,
        state.baseHeight!,
        persist: false,
      );
    }
    if (state.baseStrength != null) {
      _paramsNotifier.updateStrength(state.baseStrength!);
    }
    if (state.baseNoise != null) {
      _paramsNotifier.updateNoise(state.baseNoise!);
    }
    // 离开增强模式时清掉请求层标记（防糊词注入与 upscaled_enhance）。
    _paramsNotifier.updateEnhanceWorkflow(false);
    _paramsNotifier.updateUpscaledEnhance(false);
  }

  void _applyEnhanceToParams() {
    if (state.enhance.localUpscale) return;
    if (state.temporaryEnhanceSource != null) return;
    if (_params.sourceImage == null) {
      return;
    }

    final baseWidth = state.sourceWidth ?? state.baseWidth ?? _params.width;
    final baseHeight = state.sourceHeight ?? state.baseHeight ?? _params.height;
    // Max✨ 档仅对可用模型生效（模型切换后残留的开启状态自动降级）。
    final maxEnabled = state.enhance.maxUpscale && isEnhanceMaxUpscaleEligible;
    final target = maxEnabled
        ? (width: baseWidth, height: baseHeight)
        : NativeImageEnhance.targetSize(
            baseWidth,
            baseHeight,
            state.enhance.upscaleFactor,
          );
    final resolved = state.enhance.showIndividualSettings
        ? (state.enhance.strength, state.enhance.noise)
        : _resolveMagnitude(state.enhance.magnitude);

    _paramsNotifier.updateSize(target.width, target.height, persist: false);
    _paramsNotifier.updateEnhanceWorkflow(true);
    _paramsNotifier.updateUpscaledEnhance(maxEnabled);
    _paramsNotifier.updateStrength(resolved.$1);
    _paramsNotifier.updateNoise(resolved.$2);
    _paramsNotifier.updateAction(ImageGenerationAction.img2img);
  }

  void _applySourceSizeToParams() {
    final width = state.sourceWidth;
    final height = state.sourceHeight;
    if (width == null || height == null) {
      return;
    }

    _paramsNotifier.updateSize(width, height, persist: false);
  }

  void _syncInpaintRequestState() {
    if (state.mode != ImageWorkflowMode.inpaint) {
      return;
    }

    if (_params.maskImage != null) {
      _paramsNotifier.updateIsOutpaint(state.isOutpaint);
      _paramsNotifier.updateAction(ImageGenerationAction.infill);
      return;
    }

    _paramsNotifier.updateIsOutpaint(false);
    _paramsNotifier.updateAction(ImageGenerationAction.img2img);
  }

  (double, double) _resolveMagnitude(double magnitude) {
    return NativeImageEnhance.magnitude(magnitude);
  }

  bool _usesStableDiffusionImportBounds(String model) {
    final baseModel = ImageModels.resolveBaseModel(model);
    return baseModel == ImageModels.animeCurated ||
        baseModel == ImageModels.animeFull ||
        baseModel == ImageModels.furry;
  }

  (int, int)? _resolveImageSize(
    Uint8List imageBytes, {
    int? width,
    int? height,
  }) {
    if (width != null && height != null) {
      return (width, height);
    }

    return NaiResolutionAdapter.readImageSize(imageBytes);
  }
}
