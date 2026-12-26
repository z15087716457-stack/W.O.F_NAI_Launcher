import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/image/image_params.dart';
import '../../data/services/image_metadata_service.dart';
import '../../data/services/metadata/unified_metadata_parser.dart';
import '../constants/api_constants.dart';
import '../enums/quality_tag_preset.dart';
import '../services/effective_vibe_references.dart';
import 'app_logger.dart';
import 'gallery_path_utils.dart';
import 'gallery_storage_layout.dart';
import 'prompt_semantics_utils.dart';

/// 统一图像保存工具类
///
/// 整合所有图像保存路径，确保元数据完整嵌入
/// 替代分散在各处的图像保存逻辑
class ImageSaveUtils {
  ImageSaveUtils._();

  /// 构建完整的元数据 Comment JSON
  ///
  /// [params] - 图像生成参数
  /// [actualSeed] - 实际使用的种子
  /// [charCaptions] - 角色提示词列表（V4多角色）
  /// [charNegCaptions] - 角色负面提示词列表
  /// [useCoords] - 是否使用坐标模式
  static Map<String, dynamic> buildCommentJson({
    required ImageParams params,
    required int actualSeed,
    List<Map<String, dynamic>>? charCaptions,
    List<Map<String, dynamic>>? charNegCaptions,
    bool? useCoords,
    String? promptOverride,
  }) {
    final spec = params.modelSpec;
    final effectivePromptText = promptOverride ?? params.prompt;
    final effectiveUseCoords = useCoords ?? params.useCoords;
    final commentJson = <String, dynamic>{
      'prompt': effectivePromptText,
      'uc': params.negativePrompt,
      'seed': actualSeed,
      'steps': params.steps,
      'width': params.width,
      'height': params.height,
      'scale': params.scale,
      'uncond_scale': 0.0,
      'cfg_rescale': params.cfgRescale,
      'n_samples': 1,
      'noise_schedule': params.noiseSchedule,
      'sampler': params.sampler,
      'sm': params.smea,
      'sm_dyn': params.smeaDyn,
      'model': params.model,
      'quality_toggle': params.effectiveQualityToggle,
      if (params.isV5Model) ...{
        'tag_hint_qt': QualityTags.toTagHintValue(
          params.effectiveQualityTagPreset,
        ),
        'tag_hint_uc_preset': UcPresets.toTagHintValue(
          UcPresets.effectiveTypeForModel(
            params.model,
            UcPresets.getPresetTypeFromInt(
              params.ucPreset,
              model: params.model,
            ),
          ),
        ),
      },
      if (spec.transparency)
        'tag_hint_transparent_background': params.transparentBackground,
      if (spec.v4Prompts && params.furryMode) 'furry_mode': true,
      if (spec.maxEnhance && params.upscaledEnhance) 'upscaled_enhance': true,
      'uc_preset': params.ucPreset,
      // NAI官方格式字段
      'version': params.isV4Model ? 1 : 'v3',
      'legacy_v3_extend': false,
      // img2img / inpainting 参数
      if (params.isImg2Img || params.isInpainting) ...{
        'strength': params.strength,
        'noise': params.noise,
      },
    };

    // V4多角色提示词
    if (params.isV4Model) {
      final effectiveCharacters = params.effectiveCharactersForRequest;
      final resolvedCharCaptions =
          charCaptions ??
          [
            for (final char in effectiveCharacters)
              {
                'char_caption': char.prompt,
                if (char.positionX != null && char.positionY != null)
                  'centers': [
                    {'x': char.positionX, 'y': char.positionY},
                  ],
              },
          ];
      final resolvedCharNegCaptions =
          charNegCaptions ??
          [
            for (final char in effectiveCharacters)
              {
                'char_caption': char.negativePrompt,
                if (char.positionX != null && char.positionY != null)
                  'centers': [
                    {'x': char.positionX, 'y': char.positionY},
                  ],
              },
          ];
      final baseCaption =
          params.furryMode &&
              !effectivePromptText.trimLeft().toLowerCase().startsWith(
                'fur dataset,',
              )
          ? 'fur dataset, $effectivePromptText'
          : effectivePromptText;
      commentJson['v4_prompt'] = {
        'caption': {
          'base_caption': baseCaption,
          'char_captions': resolvedCharCaptions,
        },
        'use_coords': effectiveUseCoords,
        'use_order': true,
        'legacy_uc': false,
      };
      commentJson['v4_negative_prompt'] = {
        'caption': {
          'base_caption': params.negativePrompt,
          'char_captions': resolvedCharNegCaptions,
        },
        'use_coords': false,
        'use_order': false,
        'legacy_uc': false,
      };
    }

    final validVibes = effectiveVibeReferences(
      params,
      spec,
    ).where((vibe) => vibe.vibeEncoding.isNotEmpty).toList();
    if (validVibes.isNotEmpty) {
      commentJson['reference_image_multiple'] = validVibes
          .map((v) => v.vibeEncoding)
          .toList();
      commentJson['reference_strength_multiple'] = validVibes
          .map((v) => v.strength)
          .toList();
      commentJson['reference_information_extracted_multiple'] = validVibes
          .map((v) => v.infoExtracted)
          .toList();
    }

    // 只记录参与本次请求的精准参考配置，避免嵌入过大的参考图。
    final preciseReferences = params.effectivePreciseReferencesForRequest;
    if (preciseReferences.isNotEmpty) {
      commentJson['use_precise_ref'] = true;
      commentJson['precise_ref_type'] = preciseReferences.first.toApiCaption(
        spec,
      );
      commentJson['director_reference_descriptions'] = [
        for (final reference in preciseReferences)
          {
            'caption': {
              'base_caption': reference.toApiCaption(spec),
              'char_captions': [],
            },
          },
      ];
      commentJson['director_reference_strength_values'] = [
        for (final reference in preciseReferences) reference.strength,
      ];
      commentJson['director_reference_secondary_strength_values'] = [
        for (final reference in preciseReferences)
          1.0 - reference.effectiveFidelity(spec),
      ];
    }

    if (spec.varietyPlus) {
      commentJson['variety_plus'] = params.varietyPlus;
    }

    return commentJson;
  }

  /// Reconstructs a full [NaiImageMetadata] snapshot (with [NaiImageMetadata.rawJson])
  /// from an effective [ImageParams] frame using the shared [buildCommentJson] converter.
  static NaiImageMetadata metadataFromImageParams({
    required ImageParams params,
    required int actualSeed,
    String? promptOverride,
    bool? useCoords,
    bool includePreciseReferenceImages = false,
  }) {
    final commentJson = buildCommentJson(
      params: params,
      actualSeed: actualSeed,
      promptOverride: promptOverride,
      useCoords: useCoords,
    );
    if (includePreciseReferenceImages) {
      final preciseReferences = params.effectivePreciseReferencesForRequest;
      if (preciseReferences.isNotEmpty) {
        commentJson['director_reference_images'] = [
          for (final reference in preciseReferences)
            base64Encode(reference.image),
        ];
      }
    }
    final metadataMap = buildMetadata(
      commentJson: commentJson,
      params: params.copyWith(prompt: promptOverride ?? params.prompt),
    );
    return NaiImageMetadata.fromNaiComment(
      metadataMap,
      rawJson: jsonEncode(metadataMap),
    );
  }

  /// 构建完整的元数据 Map
  ///
  /// [commentJson] - Comment字段的JSON对象
  /// [params] - 图像生成参数（用于获取模型信息）
  static Map<String, dynamic> buildMetadata({
    required Map<String, dynamic> commentJson,
    required ImageParams params,
  }) {
    return {
      'Description': params.prompt,
      'Software': 'NovelAI',
      'Source': _getModelSourceName(params.model),
      'Comment': jsonEncode(commentJson),
    };
  }

  /// 根据传入参数重建图像内嵌元数据。
  ///
  /// 如果原图已经带有 NovelAI 文本块，则优先保留原有的
  /// `Description`、`Software`、`Source`，仅用新的参数覆盖 Comment。
  static Future<Uint8List> rebuildImageBytesWithMetadata({
    required Uint8List imageBytes,
    required ImageParams params,
    int? actualSeed,
    List<Map<String, dynamic>>? charCaptions,
    List<Map<String, dynamic>>? charNegCaptions,
    bool? useCoords,
    bool useStealth = false,
    bool preserveExistingNovelAiMetadata = false,
  }) async {
    final existingMetadata = _extractEmbeddedPngMetadata(imageBytes);
    if (preserveExistingNovelAiMetadata &&
        _hasReadableNovelAiMetadata(imageBytes, existingMetadata)) {
      AppLogger.i(
        'Preserving existing NovelAI metadata without rewriting image bytes',
        'ImageSaveUtils',
      );
      return imageBytes;
    }

    final embeddedSeed = existingMetadata?.commentJson['seed'];
    final normalizedSeed =
        actualSeed ??
        (embeddedSeed is int
            ? embeddedSeed
            : embeddedSeed is num
            ? embeddedSeed.toInt()
            : params.seed);
    final rebuiltCommentJson = buildCommentJson(
      params: params,
      actualSeed: normalizedSeed,
      charCaptions: charCaptions,
      charNegCaptions: charNegCaptions,
      useCoords: useCoords,
    );
    final commentJson = existingMetadata?.commentJson == null
        ? rebuiltCommentJson
        : {...existingMetadata!.commentJson, ...rebuiltCommentJson};

    return _embedNaiAlignedMetadata(
      imageBytes: imageBytes,
      commentJson: commentJson,
      description:
          existingMetadata?.description ??
          buildPromptSemanticsSnapshot(
            prompt: params.prompt,
            negativePrompt: params.negativePrompt,
            model: params.model,
            qualityToggle: params.qualityToggle,
            qualityTagPreset: params.effectiveQualityTagPreset,
            ucPreset: params.ucPreset,
            transparentBackground: params.transparentBackground,
          ).effectivePrompt,
      source: existingMetadata?.source ?? _getModelSourceName(params.model),
      software: existingMetadata?.software ?? 'NovelAI',
      useStealth: useStealth,
    );
  }

  /// 保存图像并嵌入完整元数据
  ///
  /// [imageBytes] - 图像字节数据
  /// [filePath] - 目标文件路径
  /// [params] - 图像生成参数
  /// [actualSeed] - 实际使用的种子
  /// [charCaptions] - 角色提示词列表
  /// [charNegCaptions] - 角色负面提示词列表
  /// [useStealth] - 是否使用stealth编码（默认false）
  /// [preserveExistingNovelAiMetadata] - 原图已有 NovelAI 元数据时不重写 PNG 字节。
  ///
  /// 返回保存后的文件
  static Future<File> saveImageWithMetadata({
    required Uint8List imageBytes,
    required String filePath,
    required ImageParams params,
    required int actualSeed,
    List<Map<String, dynamic>>? charCaptions,
    List<Map<String, dynamic>>? charNegCaptions,
    bool? useCoords,
    bool useStealth = false,
    bool preserveExistingNovelAiMetadata = true,
  }) async {
    final embeddedBytes = await rebuildImageBytesWithMetadata(
      imageBytes: imageBytes,
      params: params,
      actualSeed: actualSeed,
      charCaptions: charCaptions,
      charNegCaptions: charNegCaptions,
      useCoords: useCoords,
      useStealth: useStealth,
      preserveExistingNovelAiMetadata: preserveExistingNovelAiMetadata,
    );

    // 确保目录存在
    final file = File(filePath);
    final dir = file.parent;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // 写入文件
    await file.writeAsBytes(embeddedBytes);

    AppLogger.i('Image saved with metadata: $filePath', 'ImageSaveUtils');

    return file;
  }

  /// 简化版保存（用于不需要完整参数的场景）
  ///
  /// [imageBytes] - 图像字节数据
  /// [filePath] - 目标文件路径
  /// [metadata] - 预构建的元数据Map
  /// [useStealth] - 是否使用stealth编码
  /// 仅构建嵌入预置元数据的字节（不写文件），供原子保存接口使用。
  static Future<Uint8List> buildPrebuiltMetadataBytes({
    required Uint8List imageBytes,
    required Map<String, dynamic> metadata,
    bool useStealth = false,
  }) async {
    final normalized = _normalizePrebuiltMetadata(metadata);
    return _embedNaiAlignedMetadata(
      imageBytes: imageBytes,
      commentJson: normalized.commentJson,
      description: normalized.description,
      software: normalized.software,
      source: normalized.source,
      useStealth: useStealth,
    );
  }

  static Future<File> saveWithPrebuiltMetadata({
    required Uint8List imageBytes,
    required String filePath,
    required Map<String, dynamic> metadata,
    bool useStealth = false,
  }) async {
    final embeddedBytes = await buildPrebuiltMetadataBytes(
      imageBytes: imageBytes,
      metadata: metadata,
      useStealth: useStealth,
    );

    // 确保目录存在
    final file = File(filePath);
    final dir = file.parent;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // 写入文件
    await file.writeAsBytes(embeddedBytes);

    AppLogger.i(
      'Image saved with prebuilt metadata: $filePath',
      'ImageSaveUtils',
    );

    return file;
  }

  static bool hasEmbeddedNovelAiMetadata(Uint8List imageBytes) {
    return _hasReadableNovelAiMetadata(
      imageBytes,
      _extractEmbeddedPngMetadata(imageBytes),
    );
  }

  /// Align only the size of a PNG result's NovelAI metadata. Matching metadata
  /// keeps the original bytes; null means the caller must supply missing metadata.
  static Future<Uint8List?> alignEmbeddedResolution({
    required Uint8List imageBytes,
    required int width,
    required int height,
  }) async {
    final parsed = UnifiedMetadataParser.parseFromImageBytes(imageBytes);
    if (!parsed.success ||
        parsed.sourceFormat?.toLowerCase().contains('novelai') != true) {
      return null;
    }
    final source = parsed.metadata!;
    if (source.width == width && source.height == height) return imageBytes;
    return _embedSourceMetadataWithResolution(
      imageBytes: imageBytes,
      sourceBytes: imageBytes,
      source: source,
      width: width,
      height: height,
    );
  }

  /// Use the inpaint reply's recipe on the composited display pixels.
  static Future<Uint8List> attachInpaintResponseMetadata({
    required Uint8List displayBytes,
    required Uint8List responseBytes,
    required int width,
    required int height,
  }) async {
    var fields = const <String, String>{};
    if (UnifiedMetadataParser.isPngHeader(responseBytes)) {
      try {
        fields = UnifiedMetadataParser.extractPngTextData(responseBytes);
      } on FormatException {
        // A broken ancillary chunk should not discard a successful image.
      }
    }
    final display = UnifiedMetadataParser.embedPngTextFields(
      displayBytes,
      fields,
    );
    final text = UnifiedMetadataParser.parseFromTextData(fields);
    final parsed = text.success
        ? text
        : UnifiedMetadataParser.parseFromImageBytes(responseBytes);
    final recipe = parsed.metadata;
    if (recipe == null ||
        parsed.sourceFormat?.toLowerCase().contains('novelai') != true ||
        (fields.containsKey('Comment') &&
            recipe.width == width &&
            recipe.height == height)) {
      return display;
    }
    try {
      return await _embedSourceMetadataWithResolution(
        imageBytes: display,
        sourceBytes: responseBytes,
        source: recipe,
        width: width,
        height: height,
      );
    } on FormatException {
      return display;
    }
  }

  /// A derived image inherits its source metadata, never the current draft.
  /// Outputs with their own metadata and sources without metadata stay intact.
  static Future<Uint8List> inheritSourceMetadata({
    required Uint8List imageBytes,
    required Uint8List sourceBytes,
    required int width,
    required int height,
  }) async {
    if (hasEmbeddedNovelAiMetadata(imageBytes)) return imageBytes;
    final parsed = UnifiedMetadataParser.parseFromImageBytes(sourceBytes);
    if (!parsed.success ||
        parsed.sourceFormat?.toLowerCase().contains('novelai') != true) {
      return imageBytes;
    }
    return _embedSourceMetadataWithResolution(
      imageBytes: imageBytes,
      sourceBytes: sourceBytes,
      source: parsed.metadata!,
      width: width,
      height: height,
    );
  }

  static Future<Uint8List> _embedSourceMetadataWithResolution({
    required Uint8List imageBytes,
    required Uint8List sourceBytes,
    required NaiImageMetadata source,
    required int width,
    required int height,
  }) {
    final raw = _tryDecodeJsonMap(source.rawJson ?? '');
    if (raw == null) {
      throw const FormatException('NovelAI metadata has no JSON payload');
    }
    // 更新信封内的实际参数，保留信封形状、未知字段、角色和参考数据。
    final key = raw.containsKey('prompt')
        ? null
        : raw.containsKey('params')
        ? 'params'
        : 'Comment';
    final value = key == null ? raw : raw[key];
    final parameters = value is String
        ? jsonDecode(value) as Map<String, dynamic>
        : Map<String, dynamic>.from(value as Map);
    final resized = {...parameters, 'width': width, 'height': height};
    final commentJson = key == null
        ? resized
        : {...raw, key: value is String ? jsonEncode(resized) : resized};
    final sourceText = UnifiedMetadataParser.isPngHeader(sourceBytes)
        ? UnifiedMetadataParser.extractPngTextData(sourceBytes)
        : const <String, String>{};
    return _embedNaiAlignedMetadata(
      imageBytes: imageBytes,
      commentJson: commentJson,
      description:
          sourceText['Description'] ??
          raw['Description'] as String? ??
          raw['description'] as String? ??
          source.prompt,
      software: sourceText['Software'] ?? source.software ?? 'NovelAI',
      source: sourceText['Source'] ?? source.source ?? 'NovelAI',
      useStealth: false,
    );
  }

  /// 从元数据重新构建 ImageParams
  ///
  /// 用于导入图像时恢复生成参数
  static ImageParams? rebuildParamsFromMetadata(NaiImageMetadata metadata) {
    try {
      final restoredNegativePrompt = metadata.ucPreset != null
          ? UcPresets.stripPresetByInt(
              metadata.negativePrompt,
              metadata.model ?? 'nai-diffusion-4-full',
              metadata.ucPreset!,
            )
          : metadata.negativePrompt;
      final qualityTagPreset = _qualityTagPresetFromMetadata(metadata);
      var params = ImageParams(
        prompt: metadata.prompt,
        negativePrompt: restoredNegativePrompt,
        model: metadata.model ?? 'nai-diffusion-4-full',
        width: metadata.width ?? 832,
        height: metadata.height ?? 1216,
        steps: metadata.steps ?? 28,
        scale: metadata.scale ?? 5.0,
        sampler: metadata.sampler ?? 'k_euler_ancestral',
        seed: metadata.seed ?? -1,
        cfgRescale: metadata.cfgRescale ?? 0.0,
        noiseSchedule: metadata.noiseSchedule ?? 'karras',
        smea: metadata.smea ?? false,
        smeaDyn: metadata.smeaDyn ?? false,
        varietyPlus: metadata.varietyPlus ?? false,
        qualityToggle:
            metadata.qualityToggle ?? qualityTagPreset != QualityTagPreset.none,
        qualityTagPreset: qualityTagPreset,
        ucPreset: metadata.ucPreset ?? UcPresets.noneApiValue,
      );

      // 恢复Vibe数据
      if (metadata.vibeReferences.isNotEmpty) {
        params = params.copyWith(vibeReferencesV4: metadata.vibeReferences);
      }

      // 恢复多角色数据
      if (metadata.characterPrompts.isNotEmpty) {
        final characters = metadata.characterPrompts.map((prompt) {
          return CharacterPrompt(
            prompt: prompt,
            // 其他字段使用默认值，因为元数据中可能不完整
          );
        }).toList();
        params = params.copyWith(characters: characters);
      }

      return params;
    } catch (e, stack) {
      AppLogger.e(
        'Failed to rebuild params from metadata',
        e,
        stack,
        'ImageSaveUtils',
      );
      return null;
    }
  }

  static QualityTagPreset _qualityTagPresetFromMetadata(
    NaiImageMetadata metadata,
  ) {
    final rawJson = metadata.rawJson;
    if (rawJson != null && rawJson.isNotEmpty) {
      final decoded = _tryDecodeJsonMap(rawJson);
      if (decoded != null) {
        final comment = _unwrapCommentIfWrapped(decoded);
        final rawHint = comment['tag_hint_qt'];
        final hint = rawHint is num ? rawHint.toInt() : null;
        final preset = QualityTagPreset.fromTagHintValue(hint);
        if (preset != null) {
          return preset;
        }
      }
    }

    return metadata.qualityToggle == true
        ? QualityTagPreset.standard
        : QualityTagPreset.none;
  }

  /// 获取模型显示名称
  static String _getModelSourceName(String model) {
    if (model.contains('diffusion-5')) {
      return 'NovelAI Diffusion V5';
    } else if (model.contains('diffusion-4-5')) {
      return 'NovelAI Diffusion V4.5';
    } else if (model.contains('diffusion-4')) {
      return 'NovelAI Diffusion V4';
    } else if (model.contains('diffusion-3')) {
      return 'NovelAI Diffusion V3';
    } else if (model.contains('diffusion-2')) {
      return 'NovelAI Diffusion V2';
    }
    return 'NovelAI';
  }

  static _EmbeddedPngMetadata? _extractEmbeddedPngMetadata(Uint8List bytes) {
    if (!UnifiedMetadataParser.isPngHeader(bytes)) {
      return null;
    }

    try {
      final textData = UnifiedMetadataParser.extractPngTextData(bytes);
      final rawComment = textData['Comment'];
      if (rawComment == null || rawComment.isEmpty) {
        return null;
      }

      final commentJson = _tryDecodeJsonMap(rawComment);
      if (commentJson == null || !commentJson.containsKey('prompt')) {
        return null;
      }

      return _EmbeddedPngMetadata(
        commentJson: commentJson,
        description:
            textData['Description'] ?? (commentJson['prompt'] as String? ?? ''),
        software: textData['Software'] ?? 'NovelAI',
        source: textData['Source'] ?? 'NovelAI',
      );
    } catch (_) {
      return null;
    }
  }

  static bool _hasReadableNovelAiMetadata(
    Uint8List imageBytes,
    _EmbeddedPngMetadata? embeddedMetadata,
  ) {
    if (embeddedMetadata != null) {
      return true;
    }

    final result = UnifiedMetadataParser.parseFromImageBytes(imageBytes);
    if (!result.success) {
      return false;
    }
    final sourceFormat = result.sourceFormat?.toLowerCase() ?? '';
    final software = result.metadata?.software?.toLowerCase() ?? '';
    final source = result.metadata?.source?.toLowerCase() ?? '';
    return sourceFormat.contains('novelai') ||
        software.contains('novelai') ||
        source.contains('novelai');
  }

  /// 对齐 NAI 官网格式写入 PNG 文本块：
  /// - Comment: 纯参数 JSON（根级含 prompt/seed/...）
  /// - Description/Software/Source: 独立 tEXt 字段
  static Future<Uint8List> _embedNaiAlignedMetadata({
    required Uint8List imageBytes,
    required Map<String, dynamic> commentJson,
    required String description,
    String software = 'NovelAI',
    required String source,
    bool useStealth = false,
  }) async {
    final commentText = jsonEncode(commentJson);
    AppLogger.d(
      'Embedding aligned metadata: commentKeys=${commentJson.keys.take(20).toList()}',
      'ImageSaveUtils',
    );

    var output = imageBytes;
    if (useStealth) {
      output = await UnifiedMetadataParser.embedMetadata(
        output,
        commentText,
        useStealth: true,
      );
    } else {
      output = UnifiedMetadataParser.embedTextChunkOnly(
        output,
        'Comment',
        commentText,
      );
    }

    output = UnifiedMetadataParser.embedTextChunkOnly(
      output,
      'Description',
      description,
    );
    output = UnifiedMetadataParser.embedTextChunkOnly(
      output,
      'Software',
      software,
    );
    output = UnifiedMetadataParser.embedTextChunkOnly(output, 'Source', source);
    return output;
  }

  static _NormalizedPrebuiltMetadata _normalizePrebuiltMetadata(
    Map<String, dynamic> metadata,
  ) {
    final description =
        (metadata['Description'] as String?) ??
        (metadata['prompt'] as String?) ??
        '';
    final software = (metadata['Software'] as String?) ?? 'NovelAI';
    final source = (metadata['Source'] as String?) ?? 'NovelAI';

    final commentJson = _extractCommentJson(metadata);
    return _NormalizedPrebuiltMetadata(
      description: description,
      software: software,
      source: source,
      commentJson: commentJson,
    );
  }

  static Map<String, dynamic> _extractCommentJson(
    Map<String, dynamic> metadata,
  ) {
    final rawComment = metadata['Comment'];
    if (rawComment is Map<String, dynamic>) {
      return rawComment;
    }
    if (rawComment is String && rawComment.isNotEmpty) {
      final decoded = _tryDecodeJsonMap(rawComment);
      if (decoded != null) {
        return _unwrapCommentIfWrapped(decoded);
      }
    }

    if (metadata.containsKey('prompt')) {
      return Map<String, dynamic>.from(metadata);
    }

    return <String, dynamic>{};
  }

  static Map<String, dynamic>? _tryDecodeJsonMap(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {
      // noop
    }
    return null;
  }

  /// 原子保存图片到未分类目录：<根目录>/Uncategorized/HH-mm-ss-<seed>.png
  ///
  /// 所有图库保存入口必须走这里：路径选择、独占防冲突、写入、
  /// 失败清理都在一个方法内完成，调用方无需感知占位文件。
  /// - [seed] 为 null 或小于 0（未确定）时用毫秒时间戳代替，保证文件名唯一
  /// - 独占创建原子保留路径，并发保存不会拿到同一路径后相互覆盖
  /// - 写入失败时删除占位文件后重新抛出，不留空 PNG 进图库扫描
  /// - 仅名称冲突（候选已存在）才追加 -2、-3 序号；目录只读、磁盘满等
  ///   不可恢复错误直接抛出，避免无限循环
  static Future<String> saveBytesToGalleryPath({
    required String rootPath,
    required Uint8List bytes,
    int? seed,
    DateTime? now,
    Set<String> excludedPathKeys = const {},
  }) async {
    final time = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final dir = Directory(galleryUncategorizedPath(rootPath));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final seedPart = (seed != null && seed >= 0)
        ? '$seed'
        : '${time.millisecondsSinceEpoch}';
    final baseName =
        '${two(time.hour)}-${two(time.minute)}-${two(time.second)}-$seedPart';
    var candidate = p.join(dir.path, '$baseName.png');
    var suffix = 2;
    File file;
    while (true) {
      // A missing file can still have a pending deletion or a hidden index row.
      if (excludedPathKeys.contains(galleryFilePathKey(candidate))) {
        candidate = p.join(dir.path, '$baseName-$suffix.png');
        suffix++;
        continue;
      }
      try {
        // 阶段一：独占创建。仅此阶段捕获“路径已存在”，
        // 其他 FileSystemException（权限、只读等）直接抛出，避免无限循环。
        file = await File(candidate).create(exclusive: true);
        break;
      } on FileSystemException {
        if (!await File(candidate).exists()) rethrow;
        candidate = p.join(dir.path, '$baseName-$suffix.png');
        suffix++;
      }
    }
    // 阶段二：写入。失败时尽力删除占位文件，再抛出原始写入异常。
    // 写入异常不进入创建阶段的冲突重试，避免清理失败时误判为名称冲突而循环。
    try {
      await file.writeAsBytes(bytes, flush: true);
    } catch (e) {
      try {
        await file.delete();
      } catch (_) {
        // 清理失败不掩盖原始写入异常
      }
      rethrow;
    }
    return candidate;
  }

  /// 在未分类目录中查找与 [bytes] 完全一致的文件，再兼容当日旧日期目录。
  ///
  /// 按文件名中的 seed 粗筛（含 `-2`、`-3` 冲突序号变体），再按长度和
  /// 逐字节比对确认，命中返回文件路径，未命中返回 null。
  /// [seed] 为 null 或负值时不做猜测（不同图可能同尺寸），直接返回 null。
  ///
  /// 用于「打开文件夹」「保存图像」等手动入口的去重：当图像对象缺失
  /// filePath 回写时，避免把相同字节重复另存为副本。
  static Future<String?> findIdenticalGalleryFile({
    required String rootPath,
    required Uint8List bytes,
    required int? seed,
    DateTime? now,
    bool matchWithoutSeed = false,
    Set<String> excludedPathKeys = const {},
  }) async {
    final hasSeed = seed != null && seed >= 0;
    if (!hasSeed && !matchWithoutSeed) return null;
    final time = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final dateFolder = '${time.year}-${two(time.month)}-${two(time.day)}';
    final directories = [
      Directory(galleryUncategorizedPath(rootPath)),
      Directory(p.join(rootPath, dateFolder)),
    ];

    final plainSuffix = '-$seed.png';
    final variantPattern = RegExp('-$seed-\\d+\\.png\$');
    for (final dir in directories) {
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        if (excludedPathKeys.isNotEmpty &&
            excludedPathKeys.contains(galleryFilePathKey(entity.path))) {
          continue;
        }
        final name = p.basename(entity.path);
        if (hasSeed &&
            !name.endsWith(plainSuffix) &&
            !variantPattern.hasMatch(name)) {
          continue;
        }
        if (!hasSeed && p.extension(name).toLowerCase() != '.png') continue;
        if (await fileMatchesBytes(entity, bytes)) return entity.path;
      }
    }
    return null;
  }

  /// Missing, unreadable and replaced files are never a successful save.
  static Future<bool> fileMatchesBytes(File file, Uint8List bytes) async {
    try {
      if (await file.length() != bytes.length) return false;
      return await _fileBytesEqual(file, bytes);
    } on FileSystemException {
      return false;
    }
  }

  /// 逐块比对文件内容与内存字节，避免一次性读入大文件
  static Future<bool> _fileBytesEqual(File file, Uint8List bytes) async {
    final raf = await file.open();
    try {
      final buffer = Uint8List(64 * 1024);
      var offset = 0;
      while (offset < bytes.length) {
        final read = await raf.readInto(buffer);
        if (read <= 0) return false;
        for (var i = 0; i < read; i++) {
          if (buffer[i] != bytes[offset + i]) return false;
        }
        offset += read;
      }
      return offset == bytes.length && await raf.readByte() == -1;
    } finally {
      await raf.close();
    }
  }

  /// 解析图片的真实 seed：优先用已有元数据，否则从 PNG 字节解析。
  ///
  /// 用于保存入口的文件名，保证非自动保存路径（详情页保存、
  /// 历史补存、批量保存、定位前补存等）也能拿到真实 seed。
  /// 解析不到时返回 null，由调用方决定文件名兜底。
  static Future<int?> resolveSeed({
    NaiImageMetadata? metadata,
    Uint8List? bytes,
  }) async {
    if (metadata?.seed != null && metadata!.seed! >= 0) {
      return metadata.seed;
    }
    if (bytes != null) {
      final extracted = await ImageMetadataService().getMetadataFromBytes(
        bytes,
      );
      if (extracted?.seed != null && extracted!.seed! >= 0) {
        return extracted.seed;
      }
    }
    return null;
  }

  /// 兼容历史“外层包装”结构：{Description, Software, Source, Comment:"{...}"}
  static Map<String, dynamic> _unwrapCommentIfWrapped(
    Map<String, dynamic> map,
  ) {
    final nested = map['Comment'];
    if (map.containsKey('prompt')) {
      return map;
    }
    if (nested is Map<String, dynamic>) {
      return nested;
    }
    if (nested is String && nested.isNotEmpty) {
      return _tryDecodeJsonMap(nested) ?? map;
    }
    return map;
  }
}

class _NormalizedPrebuiltMetadata {
  final String description;
  final String software;
  final String source;
  final Map<String, dynamic> commentJson;

  const _NormalizedPrebuiltMetadata({
    required this.description,
    required this.software,
    required this.source,
    required this.commentJson,
  });
}

class _EmbeddedPngMetadata {
  final Map<String, dynamic> commentJson;
  final String description;
  final String software;
  final String source;

  const _EmbeddedPngMetadata({
    required this.commentJson,
    required this.description,
    required this.software,
    required this.source,
  });
}
