import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../data/models/vibe/vibe_reference.dart';
import '../../data/services/metadata/unified_metadata_parser.dart';
import 'app_logger.dart';
import 'novelai_vibe_codec.dart';
import 'vibe_image_embedder.dart';
import 'localization_extension.dart';

/// 单条 Vibe 的解析结果，除活动模型对应的 [vibe] 外，完整保留文件内全部模型的
/// 官方 `encodings` 映射，避免多模型 Vibe 在导入或格式转换途中丢失其他模型编码。
class ParsedVibeItem {
  const ParsedVibeItem({required this.vibe, this.encodings});

  final VibeReference vibe;

  /// 完整官方 `encodings` 映射（若有），结构为
  /// `{ modelKey: { variantKey: { 'encoding': '...', 'params': {...} } } }`。
  final Map<String, dynamic>? encodings;

  Set<String> get encodedModels {
    final models = NovelAiVibeCodec.extractEncodedModels(encodings);
    if (models.isEmpty && vibe.hasVibeEncoding && vibe.encodingModel != null) {
      final normalized = NovelAiVibeCodec.normalizeModelOrNull(
        vibe.encodingModel,
      );
      if (normalized != null) return {normalized};
    }
    return models;
  }

  bool hasEncodingForModel(String model) {
    final normalized = NovelAiVibeCodec.normalizeModelOrNull(model);
    if (normalized == null) return false;
    return encodedModels.contains(normalized);
  }
}

/// Vibe 文件解析器
///
/// 支持以下格式:
/// - PNG 文件 (带 NovelAI_Vibe_Encoding_Base64 iTXt 元数据)
/// - .naiv4vibe JSON 文件
/// - .naiv4vibebundle JSON 包
/// - 其他图片格式 (作为原始图片处理)
class VibeFileParser {
  /// PNG iTXt 块中的 Vibe 编码关键字（官方格式）
  static const String _iTXtKeyword = 'NovelAI_Vibe_Encoding_Base64';

  /// NAI 官方 iTXt 关键字（嵌入图片使用）
  static const String _naiDataKeyword = 'naidata';

  /// 最大处理的文件大小（20MB）
  static const int _maxFileSize = 20 * 1024 * 1024;

  /// 解析超时时间
  static const Duration _parseTimeout = Duration(seconds: 5);

  /// 支持的图片扩展名
  static const List<String> _imageExtensions = [
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  ];

  /// 从文件字节和文件名解析 Vibe 参考
  ///
  /// 根据文件扩展名自动选择解析方式
  /// 支持智能检测：
  /// - 文件名包含 .naiv4vibebundle 但扩展名为 .png 时，优先尝试 bundle 解析
  /// - PNG 文件如果 iTXt 解析失败，尝试检测是否包含 JSON bundle 数据
  static Future<List<VibeReference>> parseFile(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    final items = await parseFileDetailed(
      fileName,
      bytes,
      defaultStrength: defaultStrength,
      preferredModel: preferredModel,
    );
    return [for (final item in items) item.vibe];
  }

  /// 解析文件并保留每条 Vibe 的完整多模型 `encodings` 映射。
  static Future<List<ParsedVibeItem>> parseFileDetailed(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    final extension = fileName.split('.').last.toLowerCase();
    final lowerFileName = fileName.toLowerCase();

    // 智能检测：文件名包含 .naiv4vibebundle 但扩展名为 .png
    // 这种情况通常是用户将 bundle 文件重命名为 .png
    if (lowerFileName.contains('.naiv4vibebundle') && extension == 'png') {
      AppLogger.i(
        'Detected bundle in filename, trying bundle parsing first: $fileName',
        'VibeParser',
      );
      try {
        final result = await fromBundleDetailed(
          fileName,
          bytes,
          defaultStrength: defaultStrength,
          preferredModel: preferredModel,
        );
        AppLogger.i(
          'Successfully parsed as bundle: ${result.length} vibes found',
          'VibeParser',
        );
        return result;
      } catch (e) {
        AppLogger.i(
          'Bundle parsing failed, falling back to PNG parsing: $e',
          'VibeParser',
        );
      }
    }

    switch (extension) {
      case 'png':
        return _fromPngDetailed(
          fileName,
          bytes,
          defaultStrength,
          preferredModel: preferredModel,
        );

      case 'naiv4vibe':
        return [
          await fromNaiV4VibeDetailed(
            fileName,
            bytes,
            defaultStrength: defaultStrength,
            preferredModel: preferredModel,
          ),
        ];

      case 'naiv4vibebundle':
        return fromBundleDetailed(
          fileName,
          bytes,
          defaultStrength: defaultStrength,
          preferredModel: preferredModel,
        );

      case 'json':
        return fromJsonDetailed(
          fileName,
          bytes,
          defaultStrength: defaultStrength,
          preferredModel: preferredModel,
        );

      default:
        // 其他图片格式作为原始图片处理
        if (_imageExtensions.contains(extension)) {
          return [
            ParsedVibeItem(
              vibe: VibeReference(
                displayName: fileName,
                vibeEncoding: '',
                thumbnail: bytes,
                rawImageData: bytes,
                strength: defaultStrength,
                sourceType: VibeSourceType.rawImage,
              ),
            ),
          ];
        }
        throw FormatException('Unsupported file type: $extension');
    }
  }

  /// 单条读取接口；文件导入使用列表接口保留 Bundle 全部内容。
  static Future<VibeReference> fromPng(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async => (await _fromPngDetailed(
    fileName,
    bytes,
    defaultStrength,
    preferredModel: preferredModel,
  )).first.vibe;

  static Future<List<ParsedVibeItem>> _fromPngDetailed(
    String fileName,
    Uint8List bytes,
    double defaultStrength, {
    String? preferredModel,
  }) async {
    final items = await extractBundleDetailedFromPng(
      bytes,
      fileName: fileName,
      defaultStrength: defaultStrength,
      preferredModel: preferredModel,
    );
    if (items.isNotEmpty) return items;
    return [
      ParsedVibeItem(
        vibe: VibeReference(
          displayName: fileName,
          vibeEncoding: '',
          thumbnail: bytes,
          rawImageData: bytes,
          strength: defaultStrength,
          sourceType: VibeSourceType.rawImage,
        ),
      ),
    ];
  }

  /// 读取 PNG 内的全部参考；仅未包含参考数据时返回空列表。
  static Future<List<VibeReference>> extractBundleFromPng(
    Uint8List bytes, {
    String fileName = 'bundle.png',
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    final items = await extractBundleDetailedFromPng(
      bytes,
      fileName: fileName,
      defaultStrength: defaultStrength,
      preferredModel: preferredModel,
    );
    return [for (final item in items) item.vibe];
  }

  /// 读取 PNG 内的全部参考及完整多模型 `encodings` 映射。
  static Future<List<ParsedVibeItem>> extractBundleDetailedFromPng(
    Uint8List bytes, {
    String fileName = 'bundle.png',
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    if (bytes.length > _maxFileSize) {
      throw const FormatException('Vibe PNG exceeds the 20MB size limit');
    }
    return compute(
      _parsePngDetailedIsolate,
      _PngParseParams(
        fileName: fileName,
        bytes: bytes,
        defaultStrength: defaultStrength,
        preferredModel: preferredModel,
      ),
    ).timeout(_parseTimeout);
  }

  static Future<List<ParsedVibeItem>> _parsePngDetailedIsolate(
    _PngParseParams params,
  ) async {
    final info = img.PngDecoder().startDecode(params.bytes);
    if (info is! img.PngInfo) throw const FormatException('Invalid PNG image');

    Future<List<ParsedVibeItem>> parsePayload(
      Map<String, dynamic> payload,
    ) async {
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      final items = payload.containsKey('vibes')
          ? await fromBundleDetailed(
              params.fileName,
              bytes,
              defaultStrength: params.defaultStrength,
              preferredModel: params.preferredModel,
            )
          : [
              await fromNaiV4VibeDetailed(
                params.fileName,
                bytes,
                defaultStrength: params.defaultStrength,
                preferredModel: params.preferredModel,
              ),
            ];
      return [
        for (final item in items)
          ParsedVibeItem(
            vibe: item.vibe.copyWith(
              sourceType: VibeSourceType.png,
              thumbnail: item.vibe.thumbnail ?? params.bytes,
            ),
            encodings: item.encodings,
          ),
      ];
    }

    final naiData = VibeImageEmbedder.extractNaiDataFromPng(params.bytes);
    if (naiData != null) return parsePayload(naiData);
    final textData = UnifiedMetadataParser.extractPngTextData(params.bytes);
    final encodedBundle = textData[_naiDataKeyword];
    if (encodedBundle != null) {
      return parsePayload(
        jsonDecode(utf8.decode(base64Decode(encodedBundle)))
            as Map<String, dynamic>,
      );
    }
    final encoding = textData[_iTXtKeyword];
    if (encoding != null) {
      if (encoding.isEmpty) throw const FormatException('Empty Vibe encoding');
      return [
        ParsedVibeItem(
          vibe: VibeReference(
            displayName: params.fileName,
            vibeEncoding: encoding,
            thumbnail: params.bytes,
            rawImageData: params.bytes,
            strength: params.defaultStrength,
            sourceType: VibeSourceType.png,
          ),
        ),
      ];
    }
    final embeddedJson = _extractEmbeddedJsonFromTextData(textData);
    if (embeddedJson == null) return [];
    return parsePayload(jsonDecode(embeddedJson) as Map<String, dynamic>);
  }

  /// 从 textData 中提取嵌入的 JSON 数据
  ///
  /// 检查 textData 中是否包含 JSON 数据
  static String? _extractEmbeddedJsonFromTextData(
    Map<String, String> textData,
  ) {
    for (final entry in textData.entries) {
      final text = entry.value;
      try {
        // 检查是否包含 JSON 特征
        if (text.contains('"identifier"') ||
            text.contains('"novelai-vibe-transfer"') ||
            text.contains('"encodings"')) {
          // 尝试找到 JSON 开始位置
          final jsonStart = text.indexOf('{');
          if (jsonStart != -1) {
            final jsonText = text.substring(jsonStart);
            // 验证是否为有效 JSON
            jsonDecode(jsonText);
            return jsonText;
          }
        }
      } catch (e) {
        // 不是有效的 JSON，继续检查下一个 entry
        continue;
      }
    }
    return null;
  }

  /// 从导入信息中提取强度值
  static double _extractStrength(
    Map<String, dynamic>? importInfo,
    double defaultValue,
  ) {
    final strengthValue = importInfo?['strength'];
    return switch (strengthValue) {
      final double v => v,
      final int v => v.toDouble(),
      final String v => double.tryParse(v) ?? defaultValue,
      _ => defaultValue,
    };
  }

  /// 从导入信息中提取信息提取值
  static double _extractInformationExtracted(
    Map<String, dynamic>? importInfo,
    double defaultValue,
  ) {
    final infoValue = importInfo?['information_extracted'];
    return switch (infoValue) {
      final double v => VibeReference.sanitizeInfoExtracted(v),
      final int v => VibeReference.sanitizeInfoExtracted(v.toDouble()),
      final String v => VibeReference.sanitizeInfoExtracted(
        double.tryParse(v) ?? defaultValue,
      ),
      _ => defaultValue,
    };
  }

  /// 从 .naiv4vibe 文件解析 Vibe 参考
  static Future<VibeReference> fromNaiV4Vibe(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async => (await fromNaiV4VibeDetailed(
    fileName,
    bytes,
    defaultStrength: defaultStrength,
    preferredModel: preferredModel,
  )).vibe;

  /// 从 .naiv4vibe 文件解析 Vibe 参考及完整多模型 `encodings` 映射。
  static Future<ParsedVibeItem> fromNaiV4VibeDetailed(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    final jsonString = utf8.decode(bytes);
    final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
    return _parseSingleVibeMap(
      fileName,
      jsonData,
      defaultStrength: defaultStrength,
      preferredModel: preferredModel,
    );
  }

  static ParsedVibeItem _parseSingleVibeMap(
    String fileName,
    Map<String, dynamic> jsonData, {
    required double defaultStrength,
    String? preferredModel,
  }) {
    final name = jsonData['name'] as String? ?? fileName;
    final strength = _extractStrength(
      jsonData['importInfo'] as Map<String, dynamic>?,
      defaultStrength,
    );
    final infoExtracted = _extractInformationExtracted(
      jsonData['importInfo'] as Map<String, dynamic>?,
      0.7,
    );
    final rawImageData = _extractRawImageFromJson(jsonData);
    final thumbnail = _extractThumbnailFromJson(jsonData);
    final type = jsonData['type'] as String?;
    final encodingDetails = _extractEncodingDetails(
      jsonData,
      preferredModel: preferredModel,
    );
    final preservedEncodings = NovelAiVibeCodec.extractEncodingsMap(jsonData);

    if (type == 'image') {
      if (rawImageData == null || rawImageData.isEmpty) {
        throw ArgumentError(currentL10n.vibeFile_missingRawImage(fileName));
      }

      return ParsedVibeItem(
        vibe: VibeReference(
          displayName: name,
          vibeEncoding: encodingDetails?.encoding ?? '',
          thumbnail: thumbnail,
          rawImageData: rawImageData,
          strength: VibeReference.sanitizeStrength(strength),
          infoExtracted: infoExtracted,
          encodingModel: encodingDetails?.model,
          sourceType: encodingDetails == null
              ? VibeSourceType.rawImage
              : VibeSourceType.naiv4vibe,
        ),
        encodings: preservedEncodings,
      );
    }

    if (encodingDetails == null) {
      final hasEncodings = jsonData.containsKey('encodings');
      throw ArgumentError(
        '文件缺少有效的 Vibe encoding: $fileName '
        '(type=$type, hasEncodings=$hasEncodings). '
        '此文件可能已损坏或不完整，建议删除后重新保存。',
      );
    }

    return ParsedVibeItem(
      vibe: VibeReference(
        displayName: name,
        vibeEncoding: encodingDetails.encoding,
        thumbnail: thumbnail,
        rawImageData: rawImageData,
        strength: VibeReference.sanitizeStrength(strength),
        infoExtracted: infoExtracted,
        encodingModel: encodingDetails.model,
        sourceType: VibeSourceType.naiv4vibe,
      ),
      encodings: preservedEncodings,
    );
  }

  /// 解析 JSON 格式 Vibe（兼容原生单文件、Bundle 及纯编码导出 JSON）。
  static Future<List<ParsedVibeItem>> fromJsonDetailed(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('Unsupported JSON vibe format: $fileName');
    }

    final identifier = decoded['identifier'];
    if (identifier == NovelAiVibeCodec.bundleIdentifier) {
      return fromBundleDetailed(
        fileName,
        bytes,
        defaultStrength: defaultStrength,
        preferredModel: preferredModel,
      );
    }
    if (identifier == NovelAiVibeCodec.singleIdentifier) {
      return [
        _parseSingleVibeMap(
          fileName,
          decoded,
          defaultStrength: defaultStrength,
          preferredModel: preferredModel,
        ),
      ];
    }

    final vibesRaw = decoded['vibes'];
    if (vibesRaw is! List || vibesRaw.isEmpty) {
      throw FormatException('Unsupported JSON vibe format: $fileName');
    }

    final results = <ParsedVibeItem>[];
    for (var i = 0; i < vibesRaw.length; i++) {
      final raw = vibesRaw[i];
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      if (item['identifier'] == NovelAiVibeCodec.singleIdentifier) {
        results.add(
          _parseSingleVibeMap(
            '$fileName#$i',
            item,
            defaultStrength: defaultStrength,
            preferredModel: preferredModel,
          ),
        );
        continue;
      }

      final name = item['name'] as String? ?? '$fileName#$i';
      final strength = VibeReference.sanitizeStrength(
        switch (item['strength']) {
          final double v => v,
          final int v => v.toDouble(),
          final String v => double.tryParse(v) ?? defaultStrength,
          _ => defaultStrength,
        },
      );
      final infoExtracted = VibeReference.sanitizeInfoExtracted(
        switch (item['information_extracted']) {
          final double v => v,
          final int v => v.toDouble(),
          final String v => double.tryParse(v) ?? 0.7,
          _ => 0.7,
        },
      );

      final encodingsMap = NovelAiVibeCodec.cloneEncodingsMap(
        item['encodings'],
      );
      final directEncoding = item['encoding'] is String
          ? (item['encoding'] as String).trim()
          : '';
      final directModel = item['model'] is String
          ? NovelAiVibeCodec.normalizeModelOrNull(item['model'] as String)
          : null;
      final alreadyInEncodings =
          directEncoding.isNotEmpty &&
          NovelAiVibeCodec.allEncodings(encodingsMap).contains(directEncoding);
      if (directEncoding.isNotEmpty &&
          !alreadyInEncodings &&
          (directModel != null || encodingsMap.isEmpty)) {
        final modelKey = NovelAiVibeCodec.encodingKeyForModel(
          directModel ?? NovelAiVibeCodec.defaultModel,
        );
        NovelAiVibeCodec.mergeEncodingsMap(encodingsMap, {
          modelKey: {
            'unknown': {
              'encoding': directEncoding,
              'params': {'information_extracted': infoExtracted},
            },
          },
        });
      }

      final syntheticJson = <String, dynamic>{
        'encodings': encodingsMap,
        'importInfo': <String, dynamic>{
          if (directModel != null) 'model': directModel,
          'information_extracted': infoExtracted,
          'strength': strength,
        },
      };
      final selected = _extractEncodingDetails(
        syntheticJson,
        preferredModel: preferredModel,
      );
      final encoding = selected?.encoding ?? directEncoding;
      if (encoding.isEmpty) continue;

      results.add(
        ParsedVibeItem(
          vibe: VibeReference(
            displayName: name,
            vibeEncoding: encoding,
            strength: strength,
            infoExtracted: infoExtracted,
            encodingModel: selected?.model ?? directModel,
            sourceType: vibesRaw.length > 1
                ? VibeSourceType.naiv4vibebundle
                : VibeSourceType.naiv4vibe,
          ),
          encodings: encodingsMap.isEmpty ? null : encodingsMap,
        ),
      );
    }

    if (results.isEmpty) {
      throw FormatException('No valid vibes found in JSON: $fileName');
    }
    return results;
  }

  /// 从 JSON 数据中提取缩略图
  static Uint8List? _extractThumbnailFromJson(Map<String, dynamic> jsonData) {
    try {
      final thumbnailBase64 = jsonData['thumbnail'] as String?;
      if (thumbnailBase64 != null && thumbnailBase64.isNotEmpty) {
        final base64Data = _extractBase64FromDataUri(thumbnailBase64);
        if (base64Data != null) {
          return base64Decode(base64Data);
        }
      }

      // 如果没有 thumbnail 字段，尝试从 image 字段提取
      final imageBase64 = jsonData['image'] as String?;
      if (imageBase64 != null && imageBase64.isNotEmpty) {
        final base64Data = _extractBase64FromDataUri(imageBase64);
        if (base64Data != null) {
          return base64Decode(base64Data);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.d('Error extracting thumbnail from JSON: $e', 'VibeParser');
      }
    }
    return null;
  }

  /// 从 JSON 数据中提取原始图片
  static Uint8List? _extractRawImageFromJson(Map<String, dynamic> jsonData) {
    try {
      final imageBase64 = jsonData['image'] as String?;
      if (imageBase64 != null && imageBase64.isNotEmpty) {
        final base64Data = _extractBase64FromDataUri(imageBase64);
        if (base64Data != null) {
          return base64Decode(base64Data);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.d('Error extracting raw image from JSON: $e', 'VibeParser');
      }
    }
    return null;
  }

  /// 从 Data URI 中提取 base64 数据
  /// 格式: data:image/jpeg;base64,/9j/4AAQSkZJRgABAQ...
  static String? _extractBase64FromDataUri(String dataUri) {
    if (dataUri.startsWith('data:')) {
      final commaIndex = dataUri.indexOf(',');
      if (commaIndex != -1 && commaIndex < dataUri.length - 1) {
        return dataUri.substring(commaIndex + 1);
      }
    }
    // 如果不是 Data URI 格式，假设是纯 base64
    return dataUri;
  }

  /// 从 .naiv4vibebundle 文件解析多个 Vibe 参考
  static Future<List<VibeReference>> fromBundle(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    final items = await fromBundleDetailed(
      fileName,
      bytes,
      defaultStrength: defaultStrength,
      preferredModel: preferredModel,
    );
    return [for (final item in items) item.vibe];
  }

  /// 从 .naiv4vibebundle 文件解析多个 Vibe 参考及完整多模型 `encodings` 映射。
  static Future<List<ParsedVibeItem>> fromBundleDetailed(
    String fileName,
    Uint8List bytes, {
    double defaultStrength = 0.6,
    String? preferredModel,
  }) async {
    final jsonString = utf8.decode(bytes);
    final bundleData = jsonDecode(jsonString) as Map<String, dynamic>;
    final vibesList = bundleData['vibes'] as List<dynamic>? ?? [];

    final results = <ParsedVibeItem>[];

    for (var i = 0; i < vibesList.length; i++) {
      try {
        final vibeItem = vibesList[i];
        // 验证元素类型，跳过非 Map 类型的元素
        if (vibeItem is! Map<String, dynamic>) {
          if (kDebugMode) {
            AppLogger.d(
              'Skipping invalid vibe entry $i in bundle: expected Map but got ${vibeItem.runtimeType}',
              'VibeParser',
            );
          }
          continue;
        }
        final vibeJson = vibeItem;
        final name = vibeJson['name'] as String? ?? '$fileName#$i';
        final strength = _extractStrength(
          vibeJson['importInfo'] as Map<String, dynamic>?,
          defaultStrength,
        );
        final infoExtracted = _extractInformationExtracted(
          vibeJson['importInfo'] as Map<String, dynamic>?,
          0.7,
        );

        final encodingDetails = _extractEncodingDetails(
          vibeJson,
          preferredModel: preferredModel,
        );
        final rawImageData = _extractRawImageFromJson(vibeJson);
        final preservedEncodings = NovelAiVibeCodec.extractEncodingsMap(
          vibeJson,
        );
        if (encodingDetails != null ||
            (rawImageData != null && rawImageData.isNotEmpty)) {
          final thumbnail = _extractThumbnailFromJson(vibeJson);
          results.add(
            ParsedVibeItem(
              vibe: VibeReference(
                displayName: name,
                vibeEncoding: encodingDetails?.encoding ?? '',
                thumbnail: thumbnail,
                rawImageData: rawImageData,
                strength: VibeReference.sanitizeStrength(strength),
                infoExtracted: infoExtracted,
                encodingModel:
                    encodingDetails?.model ??
                    _extractEncodingModelFromJson(
                      vibeJson,
                      preferredModel: preferredModel,
                    ),
                sourceType: encodingDetails == null
                    ? VibeSourceType.rawImage
                    : VibeSourceType.naiv4vibebundle,
              ),
              encodings: preservedEncodings,
            ),
          );
        }
      } catch (e) {
        if (kDebugMode) {
          AppLogger.d(
            'Error parsing vibe entry $i in bundle: $e',
            'VibeParser',
          );
        }
      }
    }

    if (results.isEmpty) {
      throw ArgumentError('No valid vibes found in bundle: $fileName');
    }

    return results;
  }

  static String? _extractEncodingModelFromJson(
    Map<String, dynamic> jsonData, {
    String? preferredModel,
  }) {
    final encodingModel = _extractEncodingDetails(
      jsonData,
      preferredModel: preferredModel,
    )?.model;
    if (encodingModel != null) {
      return encodingModel;
    }
    final importInfo = jsonData['importInfo'];
    final model = importInfo is Map ? importInfo['model'] : null;
    return model is String
        ? NovelAiVibeCodec.normalizeModelOrNull(model)
        : null;
  }

  static ({String encoding, String? model})? _extractEncodingDetails(
    Map<String, dynamic> jsonData, {
    String? preferredModel,
  }) {
    final selected = NovelAiVibeCodec.selectEncodingForModel(
      jsonData,
      preferredModel: preferredModel,
    );
    if (selected == null) return null;
    return (encoding: selected.encoding, model: selected.model);
  }

  /// 检查文件扩展名是否为支持的图片格式
  static bool isSupportedImageExtension(String extension) {
    final ext = extension.toLowerCase();
    return _imageExtensions.contains(ext) ||
        ext == 'naiv4vibe' ||
        ext == 'naiv4vibebundle';
  }

  /// 检查文件名是否为支持的格式
  static bool isSupportedFile(String fileName) {
    final extension = fileName.split('.').last.toLowerCase();
    return isSupportedImageExtension(extension);
  }
}

/// PNG 解析参数（用于 Isolate）
class _PngParseParams {
  final String fileName;
  final Uint8List bytes;
  final double defaultStrength;
  final String? preferredModel;

  _PngParseParams({
    required this.fileName,
    required this.bytes,
    required this.defaultStrength,
    this.preferredModel,
  });
}
