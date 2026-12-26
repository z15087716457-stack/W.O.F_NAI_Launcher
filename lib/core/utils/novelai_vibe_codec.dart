import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../data/models/vibe/vibe_reference.dart';
import '../constants/api_constants.dart';

/// Serializes Vibes using the format consumed by NovelAI's web importer.
class NovelAiVibeCodec {
  NovelAiVibeCodec._();

  static const String singleIdentifier = 'novelai-vibe-transfer';
  static const String bundleIdentifier = 'novelai-vibe-transfer-bundle';
  static const int version = 1;
  static const String defaultModel = ImageModels.animeDiffusionV4Full;

  static Map<String, dynamic> buildSingleMap(
    VibeReference vibe, {
    String? name,
    String fallbackModel = defaultModel,
    bool includeThumbnail = true,
    bool includeEncoding = true,
    DateTime? createdAt,
    Map<String, dynamic>? preservedEncodings,
  }) {
    final extraEncodings = includeEncoding
        ? cloneEncodingsMap(preservedEncodings)
        : <String, dynamic>{};
    var encoding = includeEncoding ? vibe.vibeEncoding.trim() : '';
    final rawImage = _nonEmptyBytes(vibe.rawImageData);
    final thumbnail = _nonEmptyBytes(vibe.thumbnail);
    final imageBytes = rawImage ?? (encoding.isEmpty ? thumbnail : null);
    final isImageType = imageBytes != null;

    if (encoding.isEmpty && !isImageType && extraEncodings.isNotEmpty) {
      encoding = firstEncoding(extraEncodings) ?? '';
    }

    if (!isImageType && encoding.isEmpty) {
      throw StateError('Vibe has no image or encoding data');
    }

    final explicitModel = normalizeModelOrNull(vibe.encodingModel);
    final matchedExtraModel = encoding.isNotEmpty && extraEncodings.isNotEmpty
        ? findModelForEncoding(extraEncodings, encoding)
        : null;
    final model =
        explicitModel ?? matchedExtraModel ?? normalizeModel(fallbackModel);
    final modelKey = encodingKeyForModel(model);
    final params = <String, dynamic>{
      'information_extracted': VibeReference.sanitizeInfoExtracted(
        vibe.infoExtracted,
      ),
    };

    final encodings = <String, dynamic>{};
    final alreadyPreservedInModel =
        encoding.isNotEmpty &&
        _modelVariantsContainEncoding(extraEncodings[modelKey], encoding);
    if (encoding.isNotEmpty && !alreadyPreservedInModel) {
      final variantKey = isImageType ? encodingParamsKey(params) : 'unknown';
      encodings[modelKey] = <String, dynamic>{
        variantKey: <String, dynamic>{'encoding': encoding, 'params': params},
      };
    }
    if (extraEncodings.isNotEmpty) {
      mergeEncodingsMap(encodings, extraEncodings);
    }

    final String type;
    final String id;
    final String? image;
    if (isImageType) {
      type = 'image';
      image = base64Encode(imageBytes);
      id = hashString(image);
    } else {
      type = 'encoding';
      image = null;
      id = hashString(encoding);
    }

    return <String, dynamic>{
      'identifier': singleIdentifier,
      'version': version,
      'type': type,
      if (image != null) 'image': image,
      'id': id,
      'encodings': encodings,
      'name': name ?? vibe.displayName,
      if (includeThumbnail && thumbnail != null)
        'thumbnail': imageDataUri(thumbnail),
      'createdAt': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
      'importInfo': <String, dynamic>{
        'model': model,
        'information_extracted': VibeReference.sanitizeInfoExtracted(
          vibe.infoExtracted,
        ),
        'strength': VibeReference.sanitizeStrength(vibe.strength),
      },
    };
  }

  static Map<String, dynamic> buildBundleMap(
    Iterable<VibeReference> vibes, {
    String fallbackModel = defaultModel,
    bool includeThumbnails = true,
    bool includeEncoding = true,
    List<Map<String, dynamic>?>? preservedEncodings,
  }) {
    final entries = <Map<String, dynamic>>[];
    var index = 0;
    for (final vibe in vibes) {
      final preserved =
          preservedEncodings != null && index < preservedEncodings.length
          ? preservedEncodings[index]
          : null;
      entries.add(
        buildSingleMap(
          vibe,
          fallbackModel: fallbackModel,
          includeThumbnail: includeThumbnails,
          includeEncoding: includeEncoding,
          preservedEncodings: preserved,
        ),
      );
      index++;
    }
    if (entries.isEmpty) {
      throw ArgumentError.value(vibes, 'vibes', 'must not be empty');
    }

    return <String, dynamic>{
      'identifier': bundleIdentifier,
      'version': version,
      'vibes': entries,
    };
  }

  static String encodeJson(Map<String, dynamic> value) {
    return const JsonEncoder.withIndent('  ').convert(value);
  }

  static bool validateSingleMap(Map<String, dynamic> value) {
    if (value['identifier'] != singleIdentifier ||
        value['version'] != version) {
      return false;
    }

    final id = value['id'];
    if (id is! String || !RegExp(r'^[\da-f]{64}$').hasMatch(id)) {
      return false;
    }

    final type = value['type'];
    if (type == 'image') {
      final image = value['image'];
      if (image is! String || image.isEmpty || hashString(image) != id) {
        return false;
      }
    } else if (type == 'encoding') {
      final encodings = allEncodings(value['encodings']);
      if (encodings.isEmpty ||
          !encodings.any((encoding) => hashString(encoding) == id)) {
        return false;
      }
    } else {
      return false;
    }

    final thumbnail = value['thumbnail'];
    if (thumbnail != null &&
        (thumbnail is! String ||
            !RegExp(r'^data:image/[^;]+;base64,').hasMatch(thumbnail))) {
      return false;
    }

    final importInfo = value['importInfo'];
    if (importInfo is! Map ||
        importInfo['model'] is! String ||
        importInfo['information_extracted'] is! num ||
        importInfo['strength'] is! num) {
      return false;
    }

    return true;
  }

  static bool validateBundleMap(Map<String, dynamic> value) {
    if (value['identifier'] != bundleIdentifier ||
        value['version'] != version) {
      return false;
    }
    final vibes = value['vibes'];
    if (vibes is! List || vibes.isEmpty) {
      return false;
    }
    return vibes.every(
      (entry) =>
          entry is Map && validateSingleMap(Map<String, dynamic>.from(entry)),
    );
  }

  static String? firstEncoding(Object? encodingsValue) {
    final encodings = allEncodings(encodingsValue);
    return encodings.isEmpty ? null : encodings.first;
  }

  static List<String> allEncodings(Object? encodingsValue) {
    if (encodingsValue is! Map) {
      return const [];
    }
    final result = <String>[];
    for (final modelValue in encodingsValue.values) {
      if (modelValue is! Map) {
        continue;
      }
      for (final variantValue in modelValue.values) {
        if (variantValue is Map) {
          final encoding = variantValue['encoding'];
          if (encoding is String && encoding.isNotEmpty) {
            result.add(encoding);
          }
        }
      }
    }
    return result;
  }

  /// 深拷贝官方 `encodings` 结构，仅保留含有效非空 `encoding` 的条目。
  static Map<String, dynamic> cloneEncodingsMap(Object? encodingsValue) {
    if (encodingsValue is! Map) {
      return <String, dynamic>{};
    }
    final result = <String, dynamic>{};
    for (final modelEntry in encodingsValue.entries) {
      final modelKey = modelEntry.key.toString();
      final variants = modelEntry.value;
      if (variants is! Map) continue;
      final clonedVariants = <String, dynamic>{};
      for (final variantEntry in variants.entries) {
        final variantKey = variantEntry.key.toString();
        final value = variantEntry.value;
        if (value is! Map) continue;
        final encoding = value['encoding'];
        if (encoding is! String || encoding.isEmpty) continue;
        final clonedValue = <String, dynamic>{'encoding': encoding};
        final params = value['params'];
        if (params is Map) {
          clonedValue['params'] = _deepCloneJsonMap(params);
        }
        for (final extra in value.entries) {
          final key = extra.key.toString();
          if (key == 'encoding' || key == 'params') continue;
          clonedValue[key] = _deepCloneJsonValue(extra.value);
        }
        clonedVariants[variantKey] = clonedValue;
      }
      if (clonedVariants.isNotEmpty) {
        result[modelKey] = clonedVariants;
      }
    }
    return result;
  }

  static Map<String, dynamic>? extractEncodingsMap(
    Map<String, dynamic> singleJson,
  ) {
    final cloned = cloneEncodingsMap(singleJson['encodings']);
    return cloned.isEmpty ? null : cloned;
  }

  /// 将 [extra] 中的模型与参数变体合并进 [target]，不覆盖 [target] 已有同键项。
  static void mergeEncodingsMap(Map<String, dynamic> target, Object? extra) {
    final clonedExtra = cloneEncodingsMap(extra);
    for (final modelEntry in clonedExtra.entries) {
      final extraVariants = modelEntry.value;
      if (extraVariants is! Map<String, dynamic>) continue;
      final existingVariants = target[modelEntry.key];
      if (existingVariants is Map<String, dynamic>) {
        for (final variantEntry in extraVariants.entries) {
          existingVariants.putIfAbsent(
            variantEntry.key,
            () => variantEntry.value,
          );
        }
      } else {
        target[modelEntry.key] = extraVariants;
      }
    }
  }

  /// 在 `encodings` 映射中查找精确匹配 [encoding] 对应的规范化模型 ID。
  static String? findModelForEncoding(Object? encodingsValue, String encoding) {
    if (encodingsValue is! Map || encoding.isEmpty) return null;
    for (final modelEntry in encodingsValue.entries) {
      final model = modelForEncodingKey(modelEntry.key.toString());
      if (model == null) continue;
      if (_modelVariantsContainEncoding(modelEntry.value, encoding)) {
        return model;
      }
    }
    return null;
  }

  static bool _modelVariantsContainEncoding(
    Object? variantsValue,
    String encoding,
  ) {
    if (variantsValue is! Map || encoding.isEmpty) return false;
    for (final variant in variantsValue.values) {
      if (variant is Map && variant['encoding'] == encoding) {
        return true;
      }
    }
    return false;
  }

  /// 返回 `encodings` 映射中全部含有效编码的规范化 NovelAI 模型 ID 集合。
  static Set<String> extractEncodedModels(Object? encodingsValue) {
    if (encodingsValue is! Map) return const <String>{};
    final models = <String>{};
    for (final modelEntry in encodingsValue.entries) {
      final model = modelForEncodingKey(modelEntry.key.toString());
      if (model == null) continue;
      final variants = modelEntry.value;
      if (variants is! Map) continue;
      final hasValid = variants.values.any(
        (v) =>
            v is Map &&
            v['encoding'] is String &&
            (v['encoding'] as String).isNotEmpty,
      );
      if (hasValid) models.add(model);
    }
    return models;
  }

  /// 从单条 Vibe JSON 的 `encodings` 中按目标模型与参数选择最匹配的编码。
  ///
  /// 优先级：[preferredModel] > `importInfo.model` > 其余已存在模型。
  /// 同模型下优先匹配 `information_extracted`，其次 `'unknown'`，最后首个有效变体。
  static ({String encoding, String? model, double? infoExtracted})?
  selectEncodingForModel(
    Map<String, dynamic> jsonData, {
    String? preferredModel,
    double? preferredInfoExtracted,
    bool fallbackToOtherModel = true,
  }) {
    final encodingsValue = jsonData['encodings'];
    if (encodingsValue is! Map) {
      return null;
    }

    final importInfo = jsonData['importInfo'];
    final importedModel = importInfo is Map && importInfo['model'] is String
        ? normalizeModelOrNull(importInfo['model'] as String)
        : null;
    final normalizedPreferred = normalizeModelOrNull(preferredModel);
    final preferredModelKey = normalizedPreferred == null
        ? null
        : encodingKeyForModel(normalizedPreferred);
    final importedModelKey = importedModel == null
        ? null
        : encodingKeyForModel(importedModel);
    final informationExtracted =
        preferredInfoExtracted ??
        (importInfo is Map
            ? switch (importInfo['information_extracted']) {
                final num value => value.toDouble(),
                final String value => double.tryParse(value),
                _ => null,
              }
            : null);

    final modelEntries = encodingsValue.entries.toList(growable: false);
    int priorityOf(Object? key) {
      if (preferredModelKey != null && key == preferredModelKey) return 0;
      if (importedModelKey != null && key == importedModelKey) return 1;
      return 2;
    }

    modelEntries.sort(
      (left, right) => priorityOf(left.key).compareTo(priorityOf(right.key)),
    );

    for (final modelEntry in modelEntries) {
      final modelKey = modelEntry.key.toString();
      if (!fallbackToOtherModel &&
          preferredModelKey != null &&
          modelKey != preferredModelKey) {
        continue;
      }
      final modelEncodings = modelEntry.value;
      if (modelEncodings is! Map) {
        continue;
      }

      MapEntry<dynamic, dynamic>? fallback;
      MapEntry<dynamic, dynamic>? unknown;
      MapEntry<dynamic, dynamic>? matchingParams;
      for (final variant in modelEncodings.entries) {
        final value = variant.value;
        if (value is! Map) {
          continue;
        }
        final encoding = value['encoding'];
        if (encoding is! String || encoding.isEmpty) {
          continue;
        }
        fallback ??= variant;
        if (variant.key == 'unknown') {
          unknown ??= variant;
        }
        final params = value['params'];
        final parameterValue = params is Map
            ? params['information_extracted']
            : null;
        if (informationExtracted != null &&
            parameterValue is num &&
            parameterValue.toDouble() == informationExtracted) {
          matchingParams ??= variant;
        }
      }

      final selected = matchingParams ?? unknown ?? fallback;
      if (selected == null) {
        continue;
      }
      final selectedValue = selected.value as Map;
      final selectedParams = selectedValue['params'];
      final selectedInfo = selectedParams is Map
          ? switch (selectedParams['information_extracted']) {
              final num value => value.toDouble(),
              final String value => double.tryParse(value),
              _ => null,
            }
          : null;
      return (
        encoding: selectedValue['encoding'] as String,
        model: modelForEncodingKey(modelKey) ?? importedModel,
        infoExtracted: selectedInfo,
      );
    }

    return null;
  }

  static Map<String, dynamic> _deepCloneJsonMap(Map<dynamic, dynamic> map) {
    return <String, dynamic>{
      for (final entry in map.entries)
        entry.key.toString(): _deepCloneJsonValue(entry.value),
    };
  }

  static Object? _deepCloneJsonValue(Object? value) {
    if (value is Map) return _deepCloneJsonMap(value);
    if (value is List) {
      return [for (final item in value) _deepCloneJsonValue(item)];
    }
    return value;
  }

  static String normalizeModel(String model) {
    return normalizeModelOrNull(model) ?? defaultModel;
  }

  static String? normalizeModelOrNull(String? model) {
    return switch (model?.trim()) {
      ImageModels.animeDiffusionV4Curated ||
      ImageModels.animeDiffusionV4CuratedInpainting =>
        ImageModels.animeDiffusionV4Curated,
      ImageModels.animeDiffusionV4Full ||
      ImageModels.animeDiffusionV4FullInpainting =>
        ImageModels.animeDiffusionV4Full,
      ImageModels.animeDiffusionV45Curated ||
      ImageModels.animeDiffusionV45CuratedInpainting =>
        ImageModels.animeDiffusionV45Curated,
      ImageModels.animeDiffusionV45Full ||
      ImageModels.animeDiffusionV45FullInpainting =>
        ImageModels.animeDiffusionV45Full,
      _ => null,
    };
  }

  static String encodingKeyForModel(String model) {
    return switch (normalizeModel(model)) {
      ImageModels.animeDiffusionV4Curated => 'v4curated',
      ImageModels.animeDiffusionV4Full => 'v4full',
      ImageModels.animeDiffusionV45Curated => 'v4-5curated',
      ImageModels.animeDiffusionV45Full => 'v4-5full',
      _ => 'v4full',
    };
  }

  static String? modelForEncodingKey(String key) {
    return switch (key) {
      'v4curated' => ImageModels.animeDiffusionV4Curated,
      'v4full' => ImageModels.animeDiffusionV4Full,
      'v4-5curated' => ImageModels.animeDiffusionV45Curated,
      'v4-5full' => ImageModels.animeDiffusionV45Full,
      _ => null,
    };
  }

  static String encodingParamsKey(Map<String, dynamic> params) {
    final entries =
        params.entries
            .where((entry) => entry.value != null)
            .toList(growable: false)
          ..sort((left, right) => left.key.compareTo(right.key));
    final canonical = entries
        .map((entry) {
          final value = entry.value;
          final encoded = value is Map || value is List
              ? jsonEncode(value)
              : _javascriptPrimitiveString(value);
          return '${entry.key}:$encoded';
        })
        .join(',');
    return hashString(canonical);
  }

  static String hashString(String value) {
    return sha256.convert(utf8.encode(value)).toString();
  }

  static String imageDataUri(Uint8List bytes) {
    return 'data:${_imageMimeType(bytes)};base64,${base64Encode(bytes)}';
  }

  static Uint8List? _nonEmptyBytes(Uint8List? bytes) {
    return bytes == null || bytes.isEmpty ? null : bytes;
  }

  static String _javascriptPrimitiveString(Object? value) {
    if (value is double && value.isFinite && value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return '$value';
  }

  static String _imageMimeType(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP') {
      return 'image/webp';
    }
    if (bytes.length >= 6) {
      final signature = ascii.decode(bytes.sublist(0, 6), allowInvalid: true);
      if (signature == 'GIF87a' || signature == 'GIF89a') {
        return 'image/gif';
      }
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4d) {
      return 'image/bmp';
    }
    return 'image/png';
  }
}
