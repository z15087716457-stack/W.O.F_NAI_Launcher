import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../models/prompt_assistant_models.dart';

import '../../../../core/network/prompt_image_upload.dart';

export '../../../../core/network/prompt_image_upload.dart';

class PromptAssistantRequest {
  const PromptAssistantRequest({
    required this.sessionId,
    required this.provider,
    required this.model,
    required this.systemPrompt,
    required this.userParts,
    required this.apiKey,
    this.modelConfig,
    this.taskName,
    this.trackConnectionHealth = true,
  });

  final String sessionId;
  final ProviderConfig provider;
  final String model;
  final String systemPrompt;
  final List<PromptAssistantContentPart> userParts;

  /// Stored provider flags are compatibility data, not capability gates.
  /// With a model config, images follow its capability (unknown = text only,
  /// matching the unlit "image input" capability in the providers page).
  /// Legacy raw-message callers without a model config keep sending images.
  List<PromptAssistantContentPart> get modelUserParts =>
      modelConfig == null ||
          (modelConfig!.supportsVision ??
                  modelConfig!.catalogEntry?.supportsVision) ==
              true
      ? userParts
      : userParts.where((part) => part is! PromptAssistantImagePart).toList();
  final String? apiKey;
  final ModelConfig? modelConfig;
  final String? taskName;
  final bool trackConnectionHealth;
}

abstract class PromptAssistantProviderAdapter {
  const PromptAssistantProviderAdapter();

  Future<List<String>> fetchModels({
    required Dio dio,
    required ProviderConfig provider,
    required String? apiKey,
  });

  Future<String> complete({
    required Dio dio,
    required PromptAssistantRequest request,
    required CancelToken cancelToken,
  });
}

String normalizedBaseUrl(String baseUrl) {
  return baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
}

String imageDataUri(PromptAssistantImagePart part) {
  return 'data:${part.mimeType};base64,${base64Encode(part.bytes)}';
}

Future<PromptAssistantRequest> optimizePromptAssistantRequestImagesForUpload(
  PromptAssistantRequest request, {
  int maxBytes = promptAssistantImageUploadMaxBytes,
  bool normalizeToJpeg = true,
}) async {
  var changed = false;
  final parts = <PromptAssistantContentPart>[];

  for (final part in request.userParts) {
    if (part is PromptAssistantImagePart) {
      final optimized = await optimizePromptAssistantImagePartForUpload(
        part,
        maxBytes: maxBytes,
        normalizeToJpeg: normalizeToJpeg,
      );
      changed = changed || !identical(optimized, part);
      parts.add(optimized);
    } else {
      parts.add(part);
    }
  }

  if (!changed) return request;
  return PromptAssistantRequest(
    sessionId: request.sessionId,
    provider: request.provider,
    model: request.model,
    systemPrompt: request.systemPrompt,
    userParts: parts,
    apiKey: request.apiKey,
    modelConfig: request.modelConfig,
    taskName: request.taskName,
    trackConnectionHealth: request.trackConnectionHealth,
  );
}

Map<String, dynamic> promptAssistantHeaders(
  ProviderConfig provider,
  Map<String, dynamic> defaults, {
  ModelConfig? model,
}) {
  final headers = Map<String, dynamic>.from(defaults);
  for (final entry in [
    ...provider.requestHeaders.entries,
    ...?model?.requestOverrides?.headers.entries,
  ]) {
    headers.removeWhere(
      (name, _) => name.toLowerCase() == entry.key.toLowerCase(),
    );
    headers[entry.key] = entry.value;
  }
  return headers;
}

Map<String, dynamic> promptAssistantRequestBody(
  PromptAssistantRequest request,
  Map<String, dynamic> defaults,
) {
  final options = request.modelConfig?.requestOverrides;
  if (options == null) return defaults;
  final error = options.validate(request.model);
  if (error != null) throw FormatException(error);
  return options.applyBody(defaults);
}

Duration promptAssistantTimeout(ProviderConfig provider) =>
    Duration(seconds: provider.timeoutSeconds.clamp(10, 600));

String contentToText(dynamic content) {
  if (content is String) {
    return content;
  }
  if (content is List) {
    return content.map(contentToText).where((e) => e.isNotEmpty).join();
  }
  if (content is Map) {
    return contentToText(
      content['text'] ??
          content['content'] ??
          content['value'] ??
          content['output_text'],
    );
  }
  return '';
}

String? extractErrorMessage(Map<String, dynamic> obj) {
  final error = obj['error'];
  if (error is String && error.trim().isNotEmpty) {
    return error.trim();
  }
  if (error is Map<String, dynamic>) {
    final message = error['message'] ?? error['error'] ?? error['type'];
    if (message is String && message.trim().isNotEmpty) {
      return message.trim();
    }
  }
  return null;
}

List<String> extractModelNames(dynamic raw) {
  final names = <String>[];

  void addName(dynamic value) {
    if (value is String && value.trim().isNotEmpty) {
      final trimmed = value.trim();
      names.add(
        trimmed.startsWith('models/')
            ? trimmed.substring('models/'.length)
            : trimmed,
      );
    }
  }

  const nonChatTypes = {
    'embedding',
    'embeddings',
    'image',
    'video',
    'audio',
    'decision',
    'live',
  };
  const nonChatApis = {'embeddings', 'systemone', 'images', 'videos', 'live'};

  bool isNonChatModel(Map<String, dynamic> item) {
    final type = item['type'];
    if (type is String && nonChatTypes.contains(type.trim().toLowerCase())) {
      return true;
    }
    final recommended = item['recommended_api'];
    if (recommended is String &&
        nonChatApis.contains(recommended.trim().toLowerCase())) {
      return true;
    }
    return false;
  }

  if (raw is Map<String, dynamic>) {
    final data = raw['data'];
    if (data is List) {
      for (final item in data) {
        if (item is Map<String, dynamic>) {
          if (isNonChatModel(item)) continue;
          addName(item['id'] ?? item['name'] ?? item['model']);
        } else {
          addName(item);
        }
      }
    }
    final models = raw['models'];
    if (models is List) {
      for (final item in models) {
        if (item is Map<String, dynamic>) {
          final methods = item['supportedGenerationMethods'];
          if (methods is List &&
              methods.isNotEmpty &&
              !methods.contains('generateContent')) {
            continue;
          }
          addName(item['name'] ?? item['model'] ?? item['id']);
        } else {
          addName(item);
        }
      }
    }
  } else if (raw is List) {
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        addName(item['id'] ?? item['name'] ?? item['model']);
      } else {
        addName(item);
      }
    }
  }

  final dedup = <String>{};
  return names.where((name) => dedup.add(name)).toList();
}

String? detectImageMime(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46) {
    return 'image/gif';
  }
  return null;
}

({Uint8List bytes, String mimeType})? parseDataUriImage(String value) {
  final match = RegExp(r'^data:([^;]+);base64,(.+)$').firstMatch(value);
  if (match == null) return null;
  return (bytes: base64Decode(match.group(2)!), mimeType: match.group(1)!);
}
