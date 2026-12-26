import 'dart:typed_data';
import '../../../core/utils/inpaint_focus_region.dart';
import '../../../core/utils/max_enhance_utils.dart';
import '../../../core/utils/nai_resolution_adapter.dart';

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/model_spec.dart';
import '../../../core/enums/precise_ref_type.dart';
import '../../../core/enums/quality_tag_preset.dart';
import '../vibe/vibe_reference.dart';

part 'image_params.freezed.dart';
part 'image_params.g.dart';

/// 图像生成动作类型
enum ImageGenerationAction { generate, img2img, infill }

extension ImageGenerationActionExtension on ImageGenerationAction {
  String get value {
    switch (this) {
      case ImageGenerationAction.generate:
        return 'generate';
      case ImageGenerationAction.img2img:
        return 'img2img';
      case ImageGenerationAction.infill:
        return 'infill';
    }
  }
}

/// 精准参考配置，支持的类型与参数由模型能力决定。
@freezed
class PreciseReference with _$PreciseReference {
  const factory PreciseReference({
    /// 参考图像数据
    required Uint8List image,

    /// Precise Reference 类型
    required PreciseRefType type,

    /// 为空时使用参考类型的默认值。
    bool? preferSameOutfit,

    /// 参考强度（数值输入不设前端上下限，滑条范围 0-1）
    @Default(1.0) double strength,

    /// 保真度（数值输入不设前端上下限，滑条范围 0-1）
    @Default(1.0) double fidelity,

    /// 是否参与下一次生成请求。
    @Default(true) bool enabled,
  }) = _PreciseReference;
}

extension PreciseReferenceExtension on PreciseReference {
  bool get effectivePreferSameOutfit =>
      preferSameOutfit ?? type.defaultPreferSameOutfit;

  bool isSupportedBy(ModelSpec spec) =>
      spec.characterReferences &&
      (spec.outfitReferences || type != PreciseRefType.outfit);

  String toApiCaption(ModelSpec spec) =>
      type.toApiStringForModel(spec, preferSameOutfit: preferSameOutfit);

  double effectiveFidelity(ModelSpec spec) =>
      spec.characterReferenceFidelity ? fidelity : 1.0;
}

/// 多角色提示词配置 (仅 V4 模型支持)
@freezed
class CharacterPrompt with _$CharacterPrompt {
  const CharacterPrompt._();

  const factory CharacterPrompt({
    /// 角色描述提示词
    required String prompt,

    /// 角色负向提示词
    @Default('') String negativePrompt,

    /// 角色位置 X (0-1, 可选)
    double? positionX,

    /// 角色位置 Y (0-1, 可选)
    double? positionY,

    /// 角色位置 (A1-E5 网格, 可选, V4+ 使用)
    String? position,
  }) = _CharacterPrompt;

  /// 转换为 API 请求格式
  Map<String, dynamic> toApiJson() => {
    'prompt': prompt,
    if (negativePrompt.isNotEmpty) 'uc': negativePrompt,
    if (position != null) 'position': position,
    // 如果使用旧版坐标格式
    if (position == null && positionX != null && positionY != null)
      'position': {'x': positionX, 'y': positionY},
  };
}

/// 图像生成参数模型
@freezed
class ImageParams with _$ImageParams {
  const factory ImageParams({
    // ========== 基础参数 ==========

    /// 正向提示词
    @Default('') String prompt,

    /// 负向提示词 (空字符串让后端根据 ucPreset 自动填充)
    @Default('') String negativePrompt,

    /// 模型
    @Default('nai-diffusion-4-full') String model,

    /// 图像宽度 (必须是64的倍数)
    @Default(832) int width,

    /// 图像高度 (必须是64的倍数)
    @Default(1216) int height,

    /// 采样步数
    @Default(28) int steps,

    /// CFG Scale
    @Default(5.0) double scale,

    /// 采样器
    @Default('k_euler_ancestral') String sampler,

    /// 随机种子 (-1 表示随机)
    @Default(-1) int seed,

    /// Official variations use a separate noise seed, one below the image seed.
    @JsonKey(includeFromJson: false, includeToJson: false) int? extraNoiseSeed,

    /// 生成数量
    @Default(1) int nSamples,

    /// SMEA Auto (V3 模型，自动根据分辨率启用 SMEA)
    @Default(true) bool smeaAuto,

    /// SMEA 优化 (V3 模型)
    @Default(false) bool smea,

    /// SMEA DYN 变体 (V3 模型)
    @Default(false) bool smeaDyn,

    /// CFG Rescale (V4 模型)
    @Default(0.0) double cfgRescale,

    /// 噪声调度 (V4+ 模型默认 karras，V3 默认 native)
    @Default('karras') String noiseSchedule,

    // ========== 高级参数 ==========

    /// UC 预设 (0=Heavy, 1=Light, 2=Human Focus, 3=None)
    @Default(0) int ucPreset,

    /// 旧质量标签开关。关闭时强制等效 None；开启时使用 [qualityTagPreset]。
    @Default(true) bool qualityToggle,

    /// 原生质量词档位（V5 支持 Standard/Light/None）。
    @Default(QualityTagPreset.standard) QualityTagPreset qualityTagPreset,

    /// 添加原始图像
    @Default(true) bool addOriginalImage,

    /// 参数版本默认值；V4/V4.5 请求为 3，V5 请求由构造器覆盖为 4。
    @Default(3) int paramsVersion,

    /// 多样性增强 (V4+ 夏季更新)
    @Default(false) bool varietyPlus,

    /// Decrisp 动态阈值 (V3 模型)
    @Default(false) bool decrisp,

    /// 使用坐标模式 (V4+ 多角色)
    @Default(false) bool useCoords,

    /// 透明背景开关（V5 专属，官方 Transparent BG）。
    ///
    /// 开启后等效提示词追加 `transparent background`，并在请求中携带
    /// `tag_hint_transparent_background` 与 `straight_alpha`。
    @Default(false) bool transparentBackground,

    /// 增强 Max✨ 档（V5 专属）：请求携带 `upscaled_enhance`，
    /// 服务端端到端放大（2x、3MP 面积上限），宽高保持源图。
    @Default(false) bool upscaledEnhance,

    /// 福瑞模式（官网 `modelMode` = Furry）。
    ///
    /// 机制 = 向 `v4_prompt.base_caption` 注入 `fur dataset, ` 前缀
    /// （与官网及社区实现一致），不是独立模型。仅 V4+ 模型生效。
    @Default(false) bool furryMode,

    /// 当前 img2img 是否来自增强（Enhance）工作流。
    ///
    /// 仅请求层使用：非 Max 增强按官方 enhancePromptAdd 行为向提示词
    /// 注入 `, -2::upscaled, blurry::,`。
    @Default(false)
    @JsonKey(includeFromJson: false, includeToJson: false)
    bool enhanceWorkflow,

    // ========== 生成动作 ==========

    /// 生成动作类型
    @Default(ImageGenerationAction.generate) ImageGenerationAction action,

    // ========== img2img 参数 ==========

    /// 源图像 (img2img/inpainting 使用)
    @JsonKey(includeFromJson: false, includeToJson: false)
    Uint8List? sourceImage,

    /// 变化强度 (0-1)，越高变化越大
    @Default(0.7) double strength,

    /// 噪声量 (0-1)
    @Default(0.0) double noise,

    // ========== Inpainting 参数 ==========

    /// 蒙版图像 (白色区域为修补区域)
    @JsonKey(includeFromJson: false, includeToJson: false) Uint8List? maskImage,

    @JsonKey(includeFromJson: false, includeToJson: false)
    InpaintFocusRegion? inpaintFocusRegion,

    /// 局部重绘强度 (0-1)
    @Default(1.0) double inpaintStrength,

    /// Inpaint 蒙版闭运算迭代次数
    @Default(0)
    @JsonKey(includeFromJson: false, includeToJson: false)
    int inpaintMaskClosingIterations,

    /// Inpaint 蒙版扩边迭代次数
    @Default(0)
    @JsonKey(includeFromJson: false, includeToJson: false)
    int inpaintMaskExpansionIterations,

    /// 当前 infill 请求是否来自扩图画布。
    @Default(false)
    @JsonKey(includeFromJson: false, includeToJson: false)
    bool isOutpaint,

    // ========== Vibe Transfer 参数 ==========

    /// V4 Vibe 参考列表 (支持预编码和原始图片)
    @Default([])
    @JsonKey(includeFromJson: false, includeToJson: false)
    List<VibeReference> vibeReferencesV4,

    /// 是否标准化多个 Vibe 参考的强度值
    @Default(true) bool normalizeVibeStrength,

    // ========== Precise Reference 参数 (仅 V4+ 模型) ==========

    /// Precise Reference 图列表
    @Default([])
    @JsonKey(includeFromJson: false, includeToJson: false)
    List<PreciseReference> preciseReferences,

    // ========== 多角色参数 (仅 V4 模型) ==========

    /// 角色列表
    @Default([])
    @JsonKey(includeFromJson: false, includeToJson: false)
    List<CharacterPrompt> characters,

    // ========== UI 状态 ==========

    /// 高级选项面板展开状态
    @Default(true)
    @JsonKey(includeFromJson: false, includeToJson: false)
    bool advancedOptionsExpanded,
  }) = _ImageParams;

  factory ImageParams.fromJson(Map<String, dynamic> json) =>
      _$ImageParamsFromJson(json);
}

/// ImageParams 扩展方法
extension ImageParamsExtension on ImageParams {
  /// Turbo and active precise references are mutually exclusive.
  ImageParams get withCompatiblePreciseReferenceModel {
    final baseModel = ImageModels.baseModelForTurboModel(model);
    return baseModel != null && hasEffectivePreciseReferences
        ? copyWith(model: ImageModels.resolveBaseModel(baseModel))
        : this;
  }

  /// A request-only projection. Stored Full settings and negative drafts stay intact.
  ImageParams get constrainedForModel {
    final compatible = withCompatiblePreciseReferenceModel;
    final spec = compatible.modelSpec;
    if (!spec.isTurbo) return compatible;
    return copyWith(
      steps: spec.fixedSteps!,
      sampler: spec.fixedSampler!,
      cfgRescale: 0,
      ucPreset: spec.fixedUcPreset!,
      negativePrompt: '',
      characters: [
        for (final character in characters)
          character.copyWith(negativePrompt: ''),
      ],
    );
  }

  int get effectiveSteps => modelSpec.fixedSteps ?? steps;
  String get effectiveSampler => modelSpec.fixedSampler ?? sampler;
  double get effectiveCfgRescale => modelSpec.cfgRescale ? cfgRescale : 0;

  /// Focus coordinates refer to the original source and mask, even when the
  /// full-frame generation size was adapted during import.
  (int, int) get inpaintCanvasSize {
    final source = sourceImage;
    if (action == ImageGenerationAction.infill &&
        inpaintFocusRegion != null &&
        source != null) {
      return NaiResolutionAdapter.readImageSize(source) ?? (width, height);
    }
    return (width, height);
  }

  InpaintFocusRegion? get effectiveInpaintFocusRegion {
    final focus = inpaintFocusRegion;
    if (action != ImageGenerationAction.infill || focus == null) return null;
    final (w, h) = inpaintCanvasSize;
    return focus.clamped(w, h);
  }

  ({int width, int height}) get effectiveInpaintRequestSize =>
      effectiveInpaintFocusRegion?.requestSize ??
      (width: width, height: height);

  /// Max Enhance sends the original dimensions for server-side scaling.
  bool get usesMaxEnhance =>
      action == ImageGenerationAction.img2img &&
      upscaledEnhance &&
      MaxEnhanceMath.isEligible(model, width, height);

  /// Validate the dimensions actually sent, including a focused inpaint crop.
  bool get hasValidRequestSize {
    if (usesMaxEnhance) return true;
    final size = effectiveInpaintRequestSize;
    return NaiResolutionAdapter.isOfficialImportCompatible(
      size.width,
      size.height,
    );
  }

  /// 检查是否为 V3 模型
  bool get isV3Model =>
      model.contains('diffusion-3') || model.contains('diffusion-furry-3');

  /// 检查是否为 V4 及更高版本模型（含 V5）。
  ///
  /// 决定请求是否走 `v4_prompt` 结构，V5 同样如此。
  bool get isV4Model => ModelSpecs.of(model).isV4OrLater;

  /// 检查是否为 V4.5 模型。
  bool get isV45Model => model.contains('diffusion-4-5');

  /// 检查是否为 V5 模型
  bool get isV5Model => ModelSpecs.of(model).isV5;

  /// 旧布尔关闭时强制 None；开启时使用所选原生档位。
  QualityTagPreset get effectiveQualityTagPreset =>
      qualityToggle ? qualityTagPreset : QualityTagPreset.none;

  bool get effectiveQualityToggle =>
      effectiveQualityTagPreset != QualityTagPreset.none;

  /// 当前模型的能力描述。
  ModelSpec get modelSpec => ModelSpecs.of(model);

  /// 检查是否为 Inpainting 模型
  bool get isInpaintingModel => model.contains('inpainting');

  /// 网页端在重绘、局部重绘、DDIM 和 V4+ 请求中禁用 SMEA。
  /// V3 自动模式只在超过 1472×1472 时启用，旧模型阈值为 832×1280。
  bool get effectiveSmea {
    if (isV4Model ||
        action != ImageGenerationAction.generate ||
        sampler.contains('ddim')) {
      return false;
    }
    if (!smeaAuto) return smea;

    final autoThreshold = isV3Model ? 2166785 : 1064961;
    return width * height >= autoThreshold;
  }

  bool get effectiveSmeaDyn {
    if (isV4Model ||
        action != ImageGenerationAction.generate ||
        sampler.contains('ddim') ||
        smeaAuto) {
      return false;
    }
    return smea && smeaDyn;
  }

  /// 检查是否启用了多角色
  bool get hasCharacters => characters.isNotEmpty;

  /// 检查是否启用了 V4 Vibe Transfer
  bool get hasVibeReferencesV4 => enabledVibeReferencesV4.isNotEmpty;

  /// 检查是否有任何 Vibe 参考
  bool get hasAnyVibeReferences => enabledVibeReferencesV4.isNotEmpty;

  /// 检查是否启用了 Precise Reference
  bool get hasPreciseReferences => enabledPreciseReferences.isNotEmpty;

  /// 计算 Precise Reference 数量 (消耗 Anlas)
  int get preciseReferenceCount => enabledPreciseReferences.length;

  /// 计算 Precise Reference 成本 (每张 5 Anlas)
  int get preciseReferenceCost => preciseReferenceCount * 5;

  /// 启用的 V4 Vibe Transfer 参考。
  List<VibeReference> get enabledVibeReferencesV4 =>
      vibeReferencesV4.where((reference) => reference.enabled).toList();

  /// 启用的 Precise Reference 参考。
  List<PreciseReference> get enabledPreciseReferences =>
      preciseReferences.where((reference) => reference.enabled).toList();

  List<CharacterPrompt> get effectiveCharactersForRequest {
    final spec = modelSpec;
    if (!spec.characterPrompts || spec.maxCharacters <= 0) {
      return const [];
    }
    return characters.take(spec.maxCharacters).toList(growable: false);
  }

  int get overLimitCharacterCount {
    final allowed = modelSpec.characterPrompts ? modelSpec.maxCharacters : 0;
    return characters.length > allowed ? characters.length - allowed : 0;
  }

  bool get hasOverLimitCharacters => overLimitCharacterCount > 0;

  bool get hasOverLimitPreciseStrength {
    final spec = modelSpec;
    if (!spec.characterReferences ||
        (action == ImageGenerationAction.infill && !spec.charRefInpainting)) {
      return false;
    }
    return enabledPreciseReferences.any(
      (reference) =>
          reference.isSupportedBy(spec) &&
          reference.strength > spec.characterReferenceStrengthMax,
    );
  }

  List<PreciseReference> get effectivePreciseReferencesForRequest {
    final spec = modelSpec;
    if (!spec.characterReferences ||
        (action == ImageGenerationAction.infill && !spec.charRefInpainting)) {
      return const [];
    }
    return enabledPreciseReferences
        .where((reference) => reference.isSupportedBy(spec))
        .take(ModelSpec.maxPreciseReferences)
        .map(
          (reference) => reference.strength > spec.characterReferenceStrengthMax
              ? reference.copyWith(strength: spec.characterReferenceStrengthMax)
              : reference,
        )
        .toList(growable: false);
  }

  bool get hasEffectivePreciseReferences =>
      effectivePreciseReferencesForRequest.isNotEmpty;

  int get effectivePreciseReferenceCount =>
      effectivePreciseReferencesForRequest.length;

  bool get preciseReferencesSuspendedForInpaint =>
      modelSpec.characterReferences &&
      !modelSpec.charRefInpainting &&
      action == ImageGenerationAction.infill &&
      hasPreciseReferences;

  bool get hasUnsupportedOutfitReferences =>
      modelSpec.characterReferences &&
      !modelSpec.outfitReferences &&
      enabledPreciseReferences.any(
        (reference) => reference.type == PreciseRefType.outfit,
      );

  /// 检查是否为 img2img 模式
  bool get isImg2Img =>
      action == ImageGenerationAction.img2img && sourceImage != null;

  /// 检查是否为 inpainting 模式
  bool get isInpainting =>
      action == ImageGenerationAction.infill &&
      sourceImage != null &&
      maskImage != null;
}

/// 图像生成请求模型
@freezed
class ImageGenerationRequest with _$ImageGenerationRequest {
  const factory ImageGenerationRequest({
    required String input,
    required String model,
    required String action,
    required ImageGenerationParameters parameters,
  }) = _ImageGenerationRequest;

  factory ImageGenerationRequest.fromJson(Map<String, dynamic> json) =>
      _$ImageGenerationRequestFromJson(json);
}

/// 图像生成参数（API 请求格式）
@freezed
class ImageGenerationParameters with _$ImageGenerationParameters {
  const factory ImageGenerationParameters({
    required int width,
    required int height,
    required int steps,
    required double scale,
    required String sampler,
    required int seed,
    @JsonKey(name: 'n_samples') required int nSamples,
    @JsonKey(name: 'negative_prompt') required String negativePrompt,
    @Default(false) bool smea,
    @JsonKey(name: 'smea_dyn') @Default(false) bool smeaDyn,
    @JsonKey(name: 'cfg_rescale') @Default(0.0) double cfgRescale,
    @JsonKey(name: 'noise_schedule') @Default('native') String noiseSchedule,
    // img2img 参数
    String? image,
    double? strength,
    double? noise,
    // inpainting 参数
    String? mask,
    @JsonKey(name: 'inpaintImg2ImgStrength') double? inpaintStrength,
    // vibe transfer 参数
    @JsonKey(name: 'reference_image_multiple')
    List<String>? referenceImageMultiple,
    @JsonKey(name: 'reference_strength_multiple')
    List<double>? referenceStrengthMultiple,
    @JsonKey(name: 'reference_information_extracted_multiple')
    List<double>? referenceInformationExtractedMultiple,
  }) = _ImageGenerationParameters;

  factory ImageGenerationParameters.fromJson(Map<String, dynamic> json) =>
      _$ImageGenerationParametersFromJson(json);
}
