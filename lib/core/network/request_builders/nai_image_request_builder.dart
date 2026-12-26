import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../constants/api_constants.dart';
import '../../constants/model_spec.dart';
import '../../services/effective_vibe_references.dart';
import '../../utils/app_logger.dart';
import '../../utils/inpaint_mask_utils.dart';
import '../../utils/inpaint_focus_region.dart';
import '../../utils/localization_extension.dart';
import '../../utils/nai_resolution_adapter.dart';
import '../../utils/nai_api_utils.dart';
import '../../utils/nai_weight_syntax.dart';
import '../../utils/prompt_semantics_utils.dart';
import '../generation_failure.dart';
import '../../../data/models/character/character_prompt.dart'
    show CharacterPositionLayout;
import '../../../data/models/image/image_params.dart';
import '../../../data/models/vibe/vibe_reference.dart';

/// Raised when encoding an enabled Vibe reference fails or returns empty data.
///
/// Encoding calls may have already billed on the server (for example on a
/// timeout), so this failure is intentionally non-transient and non-retryable.
class VibeEncodingFailure extends GenerationFailure {
  const VibeEncodingFailure(
    super.message, {
    required this.vibeIndex,
    this.vibeName,
    this.vibeEncodingMap = const {},
    super.statusCode,
    super.retryAfter,
  }) : super(network: false);

  factory VibeEncodingFailure.from(
    Object error, {
    required int vibeIndex,
    String? vibeName,
    Map<int, String> vibeEncodingMap = const {},
  }) {
    if (error is VibeEncodingFailure) {
      if (vibeEncodingMap.isEmpty) return error;
      return VibeEncodingFailure(
        error.message,
        vibeIndex: error.vibeIndex,
        vibeName: error.vibeName ?? vibeName,
        vibeEncodingMap: Map<int, String>.unmodifiable({
          ...vibeEncodingMap,
          ...error.vibeEncodingMap,
        }),
        statusCode: error.statusCode,
        retryAfter: error.retryAfter,
      );
    }
    final base = GenerationFailure.from(error);
    final prefix = currentL10n.enhance_vibeEncodeFailed('');
    var trimmed = base.message.trim();
    if (trimmed.startsWith('Exception: ')) {
      trimmed = trimmed.substring('Exception: '.length).trim();
    }
    final raw = trimmed.isEmpty
        ? currentL10n.vibe_import_encodingFailed
        : trimmed;
    final message = prefix.isNotEmpty && raw.startsWith(prefix)
        ? raw
        : currentL10n.enhance_vibeEncodeFailed(raw);
    return VibeEncodingFailure(
      message,
      vibeIndex: vibeIndex,
      vibeName: vibeName,
      vibeEncodingMap: Map<int, String>.unmodifiable(vibeEncodingMap),
      statusCode: base.statusCode,
      retryAfter: base.retryAfter,
    );
  }

  factory VibeEncodingFailure.emptyResult({
    required int vibeIndex,
    String? vibeName,
    Map<int, String> vibeEncodingMap = const {},
  }) => VibeEncodingFailure(
    currentL10n.enhance_vibeEncodeFailed(
      currentL10n.vibe_import_encodingFailed,
    ),
    vibeIndex: vibeIndex,
    vibeName: vibeName,
    vibeEncodingMap: Map<int, String>.unmodifiable(vibeEncodingMap),
  );

  final int vibeIndex;
  final String? vibeName;
  final Map<int, String> vibeEncodingMap;

  @override
  bool get isTransient => false;

  @override
  bool get canRetry => false;
}

typedef EncodeVibeFn =
    Future<String> Function(
      Uint8List image, {
      required String model,
      double informationExtracted,
    });

class NAIImageRequestBuildResult {
  NAIImageRequestBuildResult({
    required this.seed,
    required this.effectivePrompt,
    required this.effectiveNegativePrompt,
    required this.requestParameters,
    required this.requestData,
    this.vibeEncodingMap = const {},
    this.normalizedSourceImageBytes,
    this.inpaintMaskArtifacts,
    this.inpaintFocusRegion,
    this.fullInpaintSourceImageBytes,
  });

  final int seed;
  final String effectivePrompt;
  final String effectiveNegativePrompt;
  final Map<String, dynamic> requestParameters;
  final Map<String, dynamic> requestData;
  final Map<int, String> vibeEncodingMap;
  final Uint8List? normalizedSourceImageBytes;
  final NovelAiInpaintMaskArtifacts? inpaintMaskArtifacts;
  final InpaintFocusRegion? inpaintFocusRegion;
  final Uint8List? fullInpaintSourceImageBytes;
}

class NAIImageRequestBuilder {
  NAIImageRequestBuilder({
    required ImageParams params,
    required this.encodeVibe,
    List<PreciseReference>? preciseReferences,
  }) : params =
           (preciseReferences == null
                   ? params
                   : params.copyWith(preciseReferences: preciseReferences))
               .constrainedForModel;

  final ImageParams params;
  final EncodeVibeFn encodeVibe;
  late final _preciseReferences = params.effectivePreciseReferencesForRequest;

  /// Shared sampler compatibility projection for both normal and stream requests.
  static String resolveSamplerForModel(String sampler, String model) {
    if (sampler == Samplers.ddim || sampler == Samplers.ddimV3) {
      if (model.contains('diffusion-3')) {
        return Samplers.ddimV3;
      }
      if (ModelSpecs.of(model).isV4OrLater || model == 'N/A') {
        return Samplers.kEulerAncestral;
      }
    }
    return sampler;
  }

  Map<String, dynamic> buildBaseParameters({
    required String sampler,
    required int seed,
    required String effectiveNegativePrompt,
    required bool isStream,
  }) {
    final size = params.effectiveInpaintRequestSize;
    if (!params.hasValidRequestSize) {
      throw ArgumentError(
        'Invalid image request size ${size.width}x${size.height}. '
        'Use multiples of 64 up to ${NaiResolutionAdapter.officialMaxPixels} pixels.',
      );
    }
    final resolvedSampler =
        params.modelSpec.fixedSampler ??
        resolveSamplerForModel(sampler, params.model);
    final requestParameters = <String, dynamic>{
      'params_version': params.paramsVersion,
      'width': size.width,
      'height': size.height,
      'scale': NAIApiUtils.toJsonNumber(params.scale),
      'sampler': resolvedSampler,
      'steps': params.steps,
      'n_samples': params.nSamples,
      'ucPreset': UcPresets.requestValueForModel(
        params.model,
        UcPresets.getPresetTypeFromInt(params.ucPreset, model: params.model),
      ),
      'qualityToggle': params.effectiveQualityToggle,
      'autoSmea': false,
      'dynamic_thresholding': params.isV3Model && params.decrisp,
      'controlnet_strength': 1,
      'legacy': false,
      'add_original_image': params.action == ImageGenerationAction.infill
          ? false
          : params.addOriginalImage,
      'cfg_rescale': NAIApiUtils.toJsonNumber(params.cfgRescale),
      'noise_schedule': params.isV4Model
          ? (params.noiseSchedule == 'native' ? 'karras' : params.noiseSchedule)
          : params.noiseSchedule,
      'normalize_reference_strength_multiple': true,
      'inpaintImg2ImgStrength': NAIApiUtils.toJsonNumber(
        params.inpaintStrength,
      ),
      'seed': seed,
      'negative_prompt': effectiveNegativePrompt,
      'deliberate_euler_ancestral_bug': false,
      'prefer_brownian': true,
      if (isStream) 'stream': 'msgpack',
    };

    // V5 不支持 Variety+：UI 隐藏后存储值可能是残留的 true，这里按能力表拦截
    final varietyPlus = params.varietyPlus && params.modelSpec.varietyPlus;
    requestParameters['skip_cfg_above_sigma'] = varietyPlus
        ? 58.0 * sqrt(4.0 * (size.width / 8) * (size.height / 8) / 63232)
        : null;

    // V5 透明背景：官方请求层参数（bundle 7416 K 函数）。
    // straight_alpha 是输出 alpha 编码模式（官方设置默认 straight=true），
    // tag_hint_* 为服务端标签提示（质量词 Standard/Light/None、UC 预设数字编码）。
    if (params.modelSpec.transparency) {
      requestParameters['tag_hint_transparent_background'] =
          params.transparentBackground;
      requestParameters['straight_alpha'] = true;
      requestParameters['tag_hint_qt'] = QualityTags.toTagHintValue(
        params.effectiveQualityTagPreset,
      );
      requestParameters['tag_hint_uc_preset'] = UcPresets.toTagHintValue(
        UcPresets.effectiveTypeForModel(
          params.model,
          UcPresets.getPresetTypeFromInt(params.ucPreset, model: params.model),
        ),
      );
    }

    // V5 增强 Max✨：宽高保持源图，由服务端端到端放大。
    // 能力位门控：模型切走后残留的开启状态不再发出。
    if (params.upscaledEnhance && params.modelSpec.maxEnhance) {
      requestParameters['upscaled_enhance'] = true;
    }

    if (!params.isV4Model) {
      requestParameters['sm'] = params.effectiveSmea;
      requestParameters['sm_dyn'] = params.effectiveSmeaDyn;
      requestParameters['uc'] = effectiveNegativePrompt;
    }

    return requestParameters;
  }

  void buildV4Parameters(
    Map<String, dynamic> requestParameters, {
    required String effectivePrompt,
    required String effectiveNegativePrompt,
  }) {
    requestParameters['params_version'] = params.isV5Model ? 4 : 3;
    requestParameters['use_coords'] = params.useCoords;
    requestParameters['legacy_v3_extend'] = false;
    requestParameters['legacy_uc'] = false;

    final charCaptions = <Map<String, dynamic>>[];
    final negativeCharCaptions = <Map<String, dynamic>>[];
    final characterPrompts = <Map<String, dynamic>>[];

    final maxCharacters = params.modelSpec.maxCharacters;
    if (params.characters.length > maxCharacters) {
      throw StateError(
        'Character count ${params.characters.length} exceeds limit $maxCharacters for ${params.model}.',
      );
    }
    final effectiveCharacters = params.effectiveCharactersForRequest;

    for (var index = 0; index < effectiveCharacters.length; index++) {
      final char = effectiveCharacters[index];
      // 连续坐标直传（0-1），与位置画布所见即所得
      final fallbackPosition = CharacterPositionLayout.positionForIndex(
        index,
        effectiveCharacters.length,
      );
      var x = fallbackPosition.column;
      var y = fallbackPosition.row;
      if (char.positionX != null && char.positionY != null) {
        x = char.positionX!.clamp(0.0, 1.0);
        y = char.positionY!.clamp(0.0, 1.0);
      }

      charCaptions.add({
        'centers': [
          {'x': x, 'y': y},
        ],
        'char_caption': char.prompt,
      });

      negativeCharCaptions.add({
        'centers': [
          {'x': x, 'y': y},
        ],
        'char_caption': char.negativePrompt,
      });

      characterPrompts.add({
        'center': {'x': x, 'y': y},
        'prompt': char.prompt,
        'uc': char.negativePrompt,
        'enabled': true,
      });
    }

    // 福瑞模式（官网 modelMode=Furry）：向 base_caption 注入 `fur dataset, `
    // 前缀，与官网及社区实现一致；仅写入 v4_prompt，不污染 input 字段。
    final v4BaseCaption = params.furryMode
        ? 'fur dataset, $effectivePrompt'
        : effectivePrompt;

    requestParameters['v4_prompt'] = {
      'caption': {'base_caption': v4BaseCaption, 'char_captions': charCaptions},
      'use_coords': params.useCoords,
      'use_order': true,
    };

    requestParameters['v4_negative_prompt'] = {
      'caption': {
        'base_caption': effectiveNegativePrompt,
        'char_captions': negativeCharCaptions,
      },
      'legacy_uc': false,
    };

    requestParameters['characterPrompts'] = characterPrompts;
  }

  Future<String> _encodeRequiredVibe(
    VibeReference vibe, {
    required int index,
    required Map<int, String> completedEncodings,
    required String logTag,
  }) async {
    try {
      final encoding = await encodeVibe(
        vibe.rawImageData!,
        model: params.model,
        informationExtracted: vibe.infoExtracted,
      );
      if (encoding.trim().isEmpty) {
        AppLogger.w(
          '$logTag: Failed to encode raw image at index $index (empty result)',
          'ImgGen',
        );
        throw VibeEncodingFailure.emptyResult(
          vibeIndex: index,
          vibeName: vibe.displayName,
          vibeEncodingMap: completedEncodings,
        );
      }
      return encoding;
    } on VibeEncodingFailure {
      rethrow;
    } catch (e) {
      AppLogger.e(
        '$logTag: Failed to encode raw image at index $index: $e',
        'ImgGen',
      );
      throw VibeEncodingFailure.from(
        e,
        vibeIndex: index,
        vibeName: vibe.displayName,
        vibeEncodingMap: completedEncodings,
      );
    }
  }

  Future<Map<int, String>> buildVibeTransferParameters(
    Map<String, dynamic> requestParameters, {
    required bool isStream,
  }) async {
    final vibeEncodingMap = <int, String>{};
    final spec = params.modelSpec;
    if (!spec.encodedVibes || effectiveVibeReferences(params, spec).isEmpty) {
      return vibeEncodingMap;
    }

    requestParameters['normalize_reference_strength_multiple'] =
        params.normalizeVibeStrength;

    if (!isStream) {
      final allEncodings = <String>[];
      final allStrengths = <double>[];
      final allInfoExtracted = <double>[];

      for (int i = 0; i < params.vibeReferencesV4.length; i++) {
        final vibe = params.vibeReferencesV4[i];
        if (!vibe.enabled) {
          continue;
        }

        if (vibe.needsEncodingForModel(params.model)) {
          AppLogger.d(
            'V4 Vibe: Encoding rawImage at index $i (2 Anlas)...',
            'ImgGen',
          );
          final encoding = await _encodeRequiredVibe(
            vibe,
            index: i,
            completedEncodings: vibeEncodingMap,
            logTag: 'V4 Vibe',
          );
          allEncodings.add(encoding);
          allStrengths.add(vibe.strength);
          allInfoExtracted.add(vibe.infoExtracted);
          vibeEncodingMap[i] = encoding;
          AppLogger.d(
            'V4 Vibe: Encoded raw image at index $i successfully, hash length: ${encoding.length}',
            'ImgGen',
          );
        } else if (vibe.vibeEncoding.isNotEmpty &&
            vibe.isEncodingCompatibleWithModel(params.model)) {
          allEncodings.add(vibe.vibeEncoding);
          allStrengths.add(vibe.strength);
          allInfoExtracted.add(vibe.infoExtracted);
          vibeEncodingMap[i] = vibe.vibeEncoding;
          AppLogger.d('V4 Vibe: Using pre-encoded vibe at index $i', 'ImgGen');
        } else if (vibe.vibeEncoding.isNotEmpty) {
          AppLogger.w(
            'V4 Vibe: Skipping incompatible pre-encoded vibe at index $i '
                '(encodingModel=${vibe.encodingModel}, target=${params.model})',
            'ImgGen',
          );
        }
      }

      if (allEncodings.isNotEmpty) {
        requestParameters['reference_image_multiple'] = allEncodings;
        requestParameters['reference_strength_multiple'] = allStrengths;
        requestParameters['reference_information_extracted_multiple'] =
            allInfoExtracted;

        AppLogger.d(
          'V4 Vibe Transfer: ${vibeEncodingMap.length} vibes with encodings',
          'ImgGen',
        );
      }

      return vibeEncodingMap;
    }

    final encodedVibes = params.vibeReferencesV4
        .asMap()
        .entries
        .where((entry) => entry.value.enabled)
        .where((entry) => !entry.value.needsEncodingForModel(params.model))
        .where(
          (entry) =>
              entry.value.vibeEncoding.isNotEmpty &&
              entry.value.isEncodingCompatibleWithModel(params.model),
        )
        .toList();
    final rawImageVibes = params.vibeReferencesV4
        .asMap()
        .entries
        .where((entry) => entry.value.enabled)
        .where((entry) => entry.value.needsEncodingForModel(params.model))
        .toList();

    final allEncodings = <String>[];
    final allStrengths = <double>[];
    final allInfoExtracted = <double>[];

    for (final entry in encodedVibes) {
      final vibe = entry.value;
      allEncodings.add(vibe.vibeEncoding);
      allStrengths.add(vibe.strength);
      allInfoExtracted.add(vibe.infoExtracted);
      vibeEncodingMap[entry.key] = vibe.vibeEncoding;
    }

    if (rawImageVibes.isNotEmpty) {
      AppLogger.d(
        'V4 Vibe (Stream): Encoding ${rawImageVibes.length} raw images (2 Anlas each)...',
        'ImgGen',
      );
      for (final entry in rawImageVibes) {
        final vibe = entry.value;
        final encoding = await _encodeRequiredVibe(
          vibe,
          index: entry.key,
          completedEncodings: vibeEncodingMap,
          logTag: 'V4 Vibe (Stream)',
        );
        allEncodings.add(encoding);
        allStrengths.add(vibe.strength);
        allInfoExtracted.add(vibe.infoExtracted);
        vibeEncodingMap[entry.key] = encoding;
        AppLogger.d(
          'V4 Vibe (Stream): Encoded raw image at index ${entry.key} successfully',
          'ImgGen',
        );
      }
    }

    if (allEncodings.isNotEmpty) {
      requestParameters['reference_image_multiple'] = allEncodings;
      requestParameters['reference_strength_multiple'] = allStrengths;
      requestParameters['reference_information_extracted_multiple'] =
          allInfoExtracted;

      AppLogger.d(
        'V4 Vibe Transfer (Stream): ${encodedVibes.length} encoded + ${rawImageVibes.length} raw = ${allEncodings.length} total vibes',
        'ImgGen',
      );
    }

    return vibeEncodingMap;
  }

  Future<void> buildPreciseReferenceParameters(
    Map<String, dynamic> requestParameters,
  ) async {
    if (_preciseReferences.isEmpty) {
      return;
    }

    final spec = params.modelSpec;
    final referenceImages = <String>[];
    for (final reference in _preciseReferences) {
      final imageBytes = await NAIApiUtils.normalizePreciseReferenceForModel(
        reference.image,
        spec,
      );
      referenceImages.add(base64Encode(imageBytes));
    }

    requestParameters['normalize_reference_strength_multiple'] = true;
    requestParameters['director_reference_images'] = referenceImages;
    requestParameters['director_reference_descriptions'] = _preciseReferences
        .map(
          (r) => {
            'caption': {
              'base_caption': r.toApiCaption(spec),
              'char_captions': [],
            },
            'legacy_uc': false,
          },
        )
        .toList();
    requestParameters['director_reference_information_extracted'] =
        _preciseReferences.map((_) => 1).toList();
    requestParameters['director_reference_strength_values'] = _preciseReferences
        .map((r) => r.strength)
        .toList();
    requestParameters['director_reference_secondary_strength_values'] =
        _preciseReferences.map((r) => 1.0 - r.effectiveFidelity(spec)).toList();
  }

  Future<Uint8List> _normalizeRequestSourceImage(Uint8List sourceImage) async {
    return await NaiResolutionAdapter.normalizeImageForRequestAsync(
          sourceImage,
          targetWidth: params.width,
          targetHeight: params.height,
        ) ??
        sourceImage;
  }

  /// 非最大档增强（Enhance）时按官方 enhancePromptAdd 行为注入防糊负权重词。
  ///
  /// 官方（bundle 7416 generateEnhance）对 V4.5/V5 在提示词中插入
  /// `, -2::upscaled, blurry::,`——插在 `text:` 块之前，无则追加末尾；
  /// Max✨ 档不注入。已含该词或非增强工作流时原样返回。
  String _applyEnhancePromptAdditions(String prompt) {
    if (!params.enhanceWorkflow || params.upscaledEnhance) {
      return prompt;
    }
    // 官方 enhancePromptAdd 能力位：V4.5/V5 为 true，V4.0 及更早为 false。
    final spec = params.modelSpec;
    if (!(params.isV45Model || spec.isV5) ||
        prompt.contains('upscaled, blurry')) {
      return prompt;
    }
    final addition = ', ${NaiWeightSyntax.wrap('-2', 'upscaled, blurry')},';
    final textBlock = RegExp(
      r'(?:^|\s|[,.:[\]{}、。])text:(?!:)',
      caseSensitive: false,
    ).firstMatch(prompt);
    if (textBlock == null) {
      return '$prompt$addition';
    }
    final insertAt = textBlock.end - 'text:'.length;
    return prompt.replaceRange(insertAt, insertAt, addition.substring(2));
  }

  Future<NAIImageRequestBuildResult> build({
    required String sampler,
    bool isStream = false,
  }) async {
    if (sampler.isEmpty) {
      throw ArgumentError.value(sampler, 'sampler', 'Sampler cannot be empty');
    }

    final seed = params.seed == -1 ? Random().nextInt(4294967295) : params.seed;

    final baseModel = ImageModels.resolveBaseModel(params.model);
    final requestModel = params.action == ImageGenerationAction.infill
        ? ImageModels.resolveInpaintingModel(baseModel)
        : params.model;
    final promptSemantics = buildPromptSemanticsSnapshot(
      prompt: params.prompt,
      negativePrompt: params.negativePrompt,
      model: baseModel,
      qualityToggle: params.qualityToggle,
      qualityTagPreset: params.effectiveQualityTagPreset,
      ucPreset: params.ucPreset,
      transparentBackground: params.transparentBackground,
    );
    final effectivePrompt = _applyEnhancePromptAdditions(
      promptSemantics.effectivePrompt,
    );
    final effectiveNegativePrompt = promptSemantics.effectiveNegativePrompt;

    final requestParameters = buildBaseParameters(
      sampler: sampler,
      seed: seed,
      effectiveNegativePrompt: effectiveNegativePrompt,
      isStream: isStream,
    );
    Uint8List? normalizedSourceImageBytes;
    NovelAiInpaintMaskArtifacts? inpaintMaskArtifacts;
    InpaintFocusRegion? focusRegion;
    Uint8List? fullSourceImage;

    if (params.isV4Model) {
      buildV4Parameters(
        requestParameters,
        effectivePrompt: effectivePrompt,
        effectiveNegativePrompt: effectiveNegativePrompt,
      );
    }

    if (params.action == ImageGenerationAction.img2img &&
        params.sourceImage != null) {
      final normalizedSource = await _normalizeRequestSourceImage(
        params.sourceImage!,
      );
      normalizedSourceImageBytes = normalizedSource;
      requestParameters['image'] = base64Encode(normalizedSource);
      requestParameters['strength'] = params.strength;
      requestParameters['noise'] = params.noise;
      if (params.extraNoiseSeed != null) {
        requestParameters['extra_noise_seed'] = params.extraNoiseSeed;
        requestParameters['color_correct'] = false;
      }
    }

    if (params.action == ImageGenerationAction.infill &&
        params.sourceImage != null &&
        params.maskImage != null) {
      var maskBytes = params.maskImage!;
      final targetWidth = requestParameters['width'] as int;
      final targetHeight = requestParameters['height'] as int;
      final Uint8List normalizedSource;
      focusRegion = params.effectiveInpaintFocusRegion;
      if (focusRegion != null) {
        // Crop both originals before resizing. The original canvas is also
        // needed to place the preview and composite the returned patch.
        fullSourceImage = params.sourceImage!;
        final cropped = await focusRegion.cropBytes(fullSourceImage);
        final resized =
            await NaiResolutionAdapter.normalizeImageForRequestAsync(
              cropped,
              targetWidth: targetWidth,
              targetHeight: targetHeight,
            );
        if (resized == null) {
          throw StateError('Failed to resize focused inpaint source');
        }
        normalizedSource = resized;
        maskBytes = await focusRegion.cropBytes(maskBytes);
      } else {
        normalizedSource = await _normalizeRequestSourceImage(
          params.sourceImage!,
        );
      }
      inpaintMaskArtifacts =
          await InpaintMaskUtils.prepareNovelAiInpaintMaskArtifactsAsync(
            maskBytes,
            targetWidth: targetWidth,
            targetHeight: targetHeight,
            closingIterations: params.inpaintMaskClosingIterations,
            expansionIterations: params.inpaintMaskExpansionIterations,
          );
      normalizedSourceImageBytes = normalizedSource;
      requestParameters['image'] = base64Encode(normalizedSource);
      requestParameters['mask'] = base64Encode(
        inpaintMaskArtifacts.requestMaskBytes,
      );
      requestParameters['strength'] = NAIApiUtils.toJsonNumber(params.strength);
      requestParameters['noise'] = NAIApiUtils.toJsonNumber(params.noise);
      if (ImageModels.supportsImg2ImgInpainting(requestModel) &&
          params.inpaintStrength != 1.0) {
        requestParameters['img2img'] = {
          'strength': NAIApiUtils.toJsonNumber(params.inpaintStrength),
          'color_correct': true,
        };
      }
    }

    final vibeEncodingMap = await buildVibeTransferParameters(
      requestParameters,
      isStream: isStream,
    );

    await buildPreciseReferenceParameters(requestParameters);

    final requestData = <String, dynamic>{
      'input': effectivePrompt,
      'model': requestModel,
      'action': params.action.value,
      'parameters': requestParameters,
      'use_new_shared_trial': true,
    };

    return NAIImageRequestBuildResult(
      seed: seed,
      effectivePrompt: effectivePrompt,
      effectiveNegativePrompt: effectiveNegativePrompt,
      requestParameters: requestParameters,
      requestData: requestData,
      vibeEncodingMap: vibeEncodingMap,
      normalizedSourceImageBytes: normalizedSourceImageBytes,
      inpaintMaskArtifacts: inpaintMaskArtifacts,
      inpaintFocusRegion: focusRegion,
      fullInpaintSourceImageBytes: fullSourceImage,
    );
  }
}
