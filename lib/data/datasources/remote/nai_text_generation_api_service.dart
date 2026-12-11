import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/proxy_service.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../presentation/providers/proxy_settings_provider.dart';
import '../../models/text_studio/text_studio_models.dart';

/// 单次流式输出片段（正文与思考过程严格分离，绝不污染正文）。
class TextStreamChunk {
  const TextStreamChunk({
    required this.delta,
    this.reasoningDelta = '',
    required this.tokensGenerated,
    required this.tokensPerSecond,
    this.done = false,
  });

  final String delta;
  final String reasoningDelta;
  final int tokensGenerated;
  final double tokensPerSecond;
  final bool done;
}

/// 跨 chunk 剥离混在正文里的 `<think>...</think>` 思考标签状态机。
class ThinkTagStreamSplitter {
  bool _inThink = false;
  String _pending = '';

  static const _openTag = '<think>';
  static const _closeTag = '</think>';

  ({String content, String reasoning}) push(String input) {
    if (input.isEmpty) return (content: '', reasoning: '');
    _pending += input;
    final contentBuf = StringBuffer();
    final reasoningBuf = StringBuffer();

    while (_pending.isNotEmpty) {
      if (_inThink) {
        final endIdx = _pending.indexOf(_closeTag);
        if (endIdx >= 0) {
          reasoningBuf.write(_pending.substring(0, endIdx));
          _pending = _pending.substring(endIdx + _closeTag.length);
          _inThink = false;
          continue;
        }
        final hold = _partialTagSuffixLength(_pending, _closeTag);
        final safeLen = _pending.length - hold;
        if (safeLen > 0) {
          reasoningBuf.write(_pending.substring(0, safeLen));
          _pending = _pending.substring(safeLen);
        }
        break;
      } else {
        final startIdx = _pending.indexOf(_openTag);
        if (startIdx >= 0) {
          contentBuf.write(_pending.substring(0, startIdx));
          _pending = _pending.substring(startIdx + _openTag.length);
          _inThink = true;
          continue;
        }
        final hold = _partialTagSuffixLength(_pending, _openTag);
        final safeLen = _pending.length - hold;
        if (safeLen > 0) {
          contentBuf.write(_pending.substring(0, safeLen));
          _pending = _pending.substring(safeLen);
        }
        break;
      }
    }
    return (
      content: contentBuf.toString(),
      reasoning: reasoningBuf.toString(),
    );
  }

  ({String content, String reasoning}) flush() {
    if (_pending.isEmpty) return (content: '', reasoning: '');
    final rem = _pending;
    _pending = '';
    return _inThink ? (content: '', reasoning: rem) : (content: rem, reasoning: '');
  }

  static int _partialTagSuffixLength(String text, String tag) {
    final maxCheck = text.length < tag.length - 1 ? text.length : tag.length - 1;
    for (var len = maxCheck; len >= 1; len--) {
      if (text.endsWith(tag.substring(0, len))) return len;
    }
    return 0;
  }
}

/// 上游文本生成接口返回的规范化错误（包含解码且脱敏后的响应体摘要）。
class TextGenerationApiException implements Exception {
  const TextGenerationApiException({
    required this.message,
    this.statusCode,
  });

  final int? statusCode;
  final String message;

  @override
  String toString() => message;
}

/// 文本生成请求参数。
class TextGenerationRequest {
  const TextGenerationRequest({
    required this.model,
    required this.assembly,
    required this.params,
    this.externalApiKey,
    this.sessionId,
    this.externalHeaders = const {},
    this.externalBodyOverrides = const {},
  });

  final TextModelOption model;
  final TextContextAssembly assembly;
  final TextGenerationParams params;
  final String? externalApiKey;
  final String? sessionId;
  final Map<String, String> externalHeaders;
  final Map<String, dynamic> externalBodyOverrides;
}

/// 新一代 NovelAI 文本生成与外部 OpenAI 兼容流式客户端。
///
/// 使用可中断 HTTP/1.1 适配器，点击停止时立即中断连接，不占用服务端并发。
class NaiTextGenerationApiService {
  NaiTextGenerationApiService({
    required Dio dio,
    required Future<String?> Function() readNaiAccessToken,
  }) : _dio = dio,
       _readNaiAccessToken = readNaiAccessToken;

  final Dio _dio;
  final Future<String?> Function() _readNaiAccessToken;

  static const String _openCodeSessionHeader = 'x-opencode-session';
  static const int _thirdPartySuggestionsMaxTokensCap = 4096;
  static const Set<String> _protectedOverrideBodyKeys = {
    'model',
    'stream',
    'messages',
    'input',
    'system',
    'contents',
    'systemInstruction',
    'system_instruction',
    'instructions',
  };

  /// 解析目标协议的完整请求地址。
  static String resolveEndpointUrl(
    TextModelOption model, {
    bool stream = true,
  }) {
    if (model.isOfficialNai) {
      return '${ApiConstants.textBaseUrl}${ApiConstants.textChatCompletionsEndpoint}';
    }
    var raw = (model.baseUrl ?? '').trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty && model.providerPreset == 'pollinations') {
      raw = 'https://gen.pollinations.ai/v1';
    }
    switch (model.protocol) {
      case 'openaiResponses':
        if (raw.endsWith('/responses')) return raw;
        if (raw.endsWith('/v1') || raw.endsWith('/oa/v1')) {
          return '$raw/responses';
        }
        return '$raw/v1/responses';
      case 'anthropicMessages':
        if (raw.endsWith('/messages')) return raw;
        if (raw.endsWith('/v1')) return '$raw/messages';
        return '$raw/v1/messages';
      case 'geminiGenerateContent':
        final base = raw.endsWith('/v1beta') || raw.endsWith('/v1')
            ? raw
            : '$raw/v1beta';
        final suffix = stream ? ':streamGenerateContent?alt=sse' : ':generateContent';
        return '$base/models/${Uri.encodeComponent(model.modelId)}$suffix';
      default:
        if (raw.endsWith('/chat/completions')) return raw;
        if (raw.endsWith('/v1') || raw.endsWith('/oa/v1')) {
          return '$raw/chat/completions';
        }
        return '$raw/v1/chat/completions';
    }
  }

  static bool _isOfficialOpenCodeEndpoint(TextModelOption model, String url) {
    if (model.isOfficialOpenCode) return true;
    final uri = Uri.tryParse(url.trim());
    return uri != null &&
        uri.hasScheme &&
        uri.host.toLowerCase() == 'opencode.ai';
  }

  static bool _hasExternalAuth(
    TextModelOption model,
    String normalizedToken,
    Map<String, String> externalHeaders,
  ) {
    if (normalizedToken.isNotEmpty) return true;
    if (model.protocol == 'ollamaChatCompletions') return true;
    for (final entry in externalHeaders.entries) {
      final key = entry.key.trim().toLowerCase();
      if ((key == 'authorization' ||
              key == 'x-api-key' ||
              key == 'x-goog-api-key' ||
              key == 'api-key') &&
          entry.value.trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  /// 构建请求头（合并服务商/模型自定义头，并为官方 OpenCode 端点注入 `x-opencode-session`）。
  static Map<String, String> buildHeaders(
    TextModelOption model,
    String token, {
    required bool stream,
    String? endpointUrl,
    String? sessionId,
    Map<String, String> externalHeaders = const {},
  }) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': stream ? 'text/event-stream' : 'application/json',
      if (model.isOfficialNai) 'User-Agent': ApiConstants.userAgent,
    };
    if (token.isNotEmpty) {
      if (!model.isOfficialNai && model.protocol == 'anthropicMessages') {
        headers['x-api-key'] = token;
      } else if (!model.isOfficialNai &&
          model.protocol == 'geminiGenerateContent') {
        headers['x-goog-api-key'] = token;
      } else {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    if (!model.isOfficialNai && model.protocol == 'anthropicMessages') {
      headers['anthropic-version'] = '2023-06-01';
    }
    if (!model.isOfficialNai && externalHeaders.isNotEmpty) {
      for (final entry in externalHeaders.entries) {
        final key = entry.key.trim();
        if (key.isEmpty) continue;
        headers.removeWhere(
          (existing, _) => existing.toLowerCase() == key.toLowerCase(),
        );
        headers[key] = entry.value;
      }
    }
    if (!model.isOfficialNai &&
        _isOfficialOpenCodeEndpoint(
          model,
          endpointUrl ?? (model.baseUrl ?? ''),
        )) {
      final hasSession = headers.keys.any(
        (key) => key.toLowerCase() == _openCodeSessionHeader,
      );
      if (!hasSession) {
        final normalizedSession = (sessionId ?? '').trim();
        headers[_openCodeSessionHeader] = normalizedSession.isNotEmpty
            ? normalizedSession
            : 'text-studio-session';
      }
    }
    return headers;
  }

  static Map<String, dynamic> _mergeBodyOverrides(
    Map<String, dynamic> base,
    Map<String, dynamic> overrides,
  ) {
    if (overrides.isEmpty) return base;
    Map<String, dynamic> mergeMaps(
      Map<String, dynamic> target,
      Map<String, dynamic> patch, {
      required bool topLevel,
    }) {
      final result = Map<String, dynamic>.from(target);
      for (final entry in patch.entries) {
        if (topLevel && _protectedOverrideBodyKeys.contains(entry.key)) {
          continue;
        }
        final current = result[entry.key];
        final incoming = entry.value;
        if (current is Map && incoming is Map) {
          result[entry.key] = mergeMaps(
            Map<String, dynamic>.from(current),
            Map<String, dynamic>.from(incoming),
            topLevel: false,
          );
        } else {
          result[entry.key] = incoming;
        }
      }
      return result;
    }

    return mergeMaps(base, overrides, topLevel: true);
  }

  /// 仅用于显式标记为旧版 `anthropicBudget` / `geminiBudget` 协议的模型计算思考预算。
  static int _computeLegacyThinkingBudget(
    String effort,
    TextModelOption model, {
    int? anthropicMax,
  }) {
    final minimum = model.budgetMin ?? (anthropicMax != null ? 1024 : 128);
    final catalogMaximum = model.budgetMax ?? 32768;
    final maximum = anthropicMax != null
        ? math.min(catalogMaximum, math.max(0, anthropicMax - 1))
        : catalogMaximum;
    final proposed = switch (effort) {
      'minimal' => minimum,
      'low' => 1024,
      'medium' || 'on' => 8192,
      'high' || 'xhigh' || 'max' => catalogMaximum,
      _ => 8192,
    };
    if (maximum < minimum) return maximum;
    return proposed.clamp(minimum, maximum);
  }

  /// 构建对应协议的流式请求体（官方 NAI 与第三方模型严格分流，防前沿模型报 HTTP 400）。
  static Map<String, dynamic> buildRequestBody(TextGenerationRequest req) {
    final p = req.params;
    final effort = p.reasoningEffort;

    if (req.model.isOfficialNai) {
      final limit = req.model.effectiveMaxOutputTokensLimit;
      final baseMax = p.maxTokens.clamp(80, limit);
      bool? enableThinking;
      if (effort == 'off' || effort == 'none') {
        enableThinking = false;
      } else if (effort != 'auto') {
        enableThinking = true;
      }
      final effectiveMaxTokens = enableThinking == true
          ? math.max(baseMax, (baseMax + 2048).clamp(2048, limit))
          : baseMax;
      final body = <String, dynamic>{
        'model': req.model.modelId,
        'messages': req.assembly.messages,
        'stream': true,
        if (!p.isDefaultPreset) 'temperature': p.temperature,
        if (!p.isDefaultPreset) 'top_p': p.topP,
        'max_tokens': effectiveMaxTokens,
        if (enableThinking != null) 'enable_thinking': enableThinking,
      };
      if (req.assembly.stopSequences.isNotEmpty) {
        body['stop'] = req.assembly.stopSequences;
      }
      return body;
    }

    final systemMsg = req.assembly.messages
        .where((m) => m['role'] == 'system')
        .map((m) => m['content'] ?? '')
        .join('\n\n');
    final nonSystemMsgs = req.assembly.messages
        .where((m) => m['role'] != 'system')
        .toList(growable: false);
    final configuredMax = req.model.configuredMaxOutputTokens;
    final isOff = effort == 'off' || effort == 'none';

    switch (req.model.protocol) {
      case 'openaiResponses':
        final body = <String, dynamic>{
          'model': req.model.modelId,
          if (systemMsg.isNotEmpty) 'instructions': systemMsg,
          'input': nonSystemMsgs
              .map((m) => {'role': m['role'], 'content': m['content']})
              .toList(growable: false),
          'stream': true,
          if (configuredMax != null) 'max_output_tokens': configuredMax,
        };
        if (effort != 'auto') {
          body['reasoning'] = {
            'effort': switch (effort) {
              'off' || 'none' => 'none',
              'on' => 'medium',
              _ => effort,
            },
          };
        }
        if (p.sendThirdPartySampling) {
          if (p.sendTemperature) body['temperature'] = p.temperature;
          if (p.sendTopP) body['top_p'] = p.topP;
        }
        return _mergeBodyOverrides(body, req.externalBodyOverrides);

      case 'anthropicMessages':
        final anthropicMax =
            configuredMax ?? req.model.catalogMaxOutputTokens ?? 64000;
        final thinkingActive = effort != 'auto' && !isOff;
        final body = <String, dynamic>{
          'model': req.model.modelId,
          if (systemMsg.isNotEmpty) 'system': systemMsg,
          'messages': nonSystemMsgs,
          'stream': true,
          'max_tokens': anthropicMax,
        };
        if (isOff) {
          body['thinking'] = {'type': 'disabled'};
        } else if (thinkingActive) {
          if (req.model.reasoningFormat == 'anthropicBudget') {
            body['thinking'] = {
              'type': 'enabled',
              'budget_tokens': _computeLegacyThinkingBudget(
                effort,
                req.model,
                anthropicMax: anthropicMax,
              ),
            };
          } else {
            if (req.model.reasoningProtocol == 'adaptive') {
              body['thinking'] = {'type': 'adaptive'};
            }
            body['output_config'] = {
              'effort': effort == 'on' ? 'medium' : effort,
            };
          }
        }
        // Anthropic 开启思考时严格禁止传 temperature / top_p
        if (p.sendThirdPartySampling && !thinkingActive) {
          if (p.sendTemperature) {
            body['temperature'] = p.temperature.clamp(0.0, 1.0);
          } else if (p.sendTopP) {
            body['top_p'] = p.topP;
          }
          if (p.sendStopSequences && req.assembly.stopSequences.isNotEmpty) {
            body['stop_sequences'] = req.assembly.stopSequences;
          }
        }
        return _mergeBodyOverrides(body, req.externalBodyOverrides);

      case 'geminiGenerateContent':
        final genConfig = <String, dynamic>{
          if (configuredMax != null) 'maxOutputTokens': configuredMax,
        };
        if (p.sendThirdPartySampling) {
          if (p.sendTemperature) genConfig['temperature'] = p.temperature;
          if (p.sendTopP) genConfig['topP'] = p.topP;
          if (p.sendStopSequences && req.assembly.stopSequences.isNotEmpty) {
            genConfig['stopSequences'] = req.assembly.stopSequences;
          }
        }
        if (effort != 'auto') {
          if (isOff) {
            genConfig['thinkingConfig'] = {'thinkingBudget': 0};
          } else if (req.model.reasoningFormat == 'geminiBudget') {
            genConfig['thinkingConfig'] = {
              'thinkingBudget': _computeLegacyThinkingBudget(effort, req.model),
              'includeThoughts': true,
            };
          } else {
            final level = (effort == 'on' ? 'medium' : effort).toUpperCase();
            genConfig['thinkingConfig'] = {
              'thinkingLevel': level,
              'includeThoughts': true,
            };
          }
        }
        return _mergeBodyOverrides({
          if (systemMsg.isNotEmpty)
            'systemInstruction': {
              'parts': [
                {'text': systemMsg},
              ],
            },
          'contents': nonSystemMsgs
              .map(
                (m) => {
                  'role': m['role'] == 'assistant' ? 'model' : 'user',
                  'parts': [
                    {'text': m['content'] ?? ''},
                  ],
                },
              )
              .toList(growable: false),
          if (genConfig.isNotEmpty) 'generationConfig': genConfig,
        }, req.externalBodyOverrides);

      default:
        // OpenAI Chat Completions / Ollama 兼容协议（对齐 model_request_options.dart）
        final maxTokensField = req.model.providerPreset == 'openaiChat'
            ? 'max_completion_tokens'
            : 'max_tokens';
        final body = <String, dynamic>{
          'model': req.model.modelId,
          'messages': req.assembly.messages,
          'stream': true,
          if (configuredMax != null) maxTokensField: configuredMax,
        };
        if (effort != 'auto') {
          final mapped = switch (effort) {
            'off' => 'none',
            'on' => 'medium',
            _ => effort,
          };
          if (req.model.vendor == 'deepseek') {
            body['thinking'] = {'type': isOff ? 'disabled' : 'enabled'};
            if (!isOff) body['reasoning_effort'] = mapped;
          } else if (req.model.vendor == 'qwen' &&
              req.model.reasoningFormat == 'qwenToggle') {
            body['enable_thinking'] = !isOff;
          } else {
            body['reasoning_effort'] = mapped;
          }
        }
        if (p.sendThirdPartySampling) {
          if (p.sendTemperature) body['temperature'] = p.temperature;
          if (p.sendTopP) body['top_p'] = p.topP;
          if (p.sendStopSequences && req.assembly.stopSequences.isNotEmpty) {
            body['stop'] = req.assembly.stopSequences;
          }
        }
        return _mergeBodyOverrides(body, req.externalBodyOverrides);
    }
  }

  /// 从单行 SSE `data: ...` 提取正文与思考增量；支持多协议与 `[DONE]`。
  static ({String content, String reasoning, bool done}) extractSseEvent(
    String line, {
    String protocol = 'openaiChatCompletions',
  }) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('data:')) {
      return (content: '', reasoning: '', done: false);
    }
    final payload = trimmed.substring(5).trim();
    if (payload.isEmpty) return (content: '', reasoning: '', done: false);
    if (payload == '[DONE]') return (content: '', reasoning: '', done: true);
    try {
      final json = jsonDecode(payload);
      if (json is! Map<String, dynamic>) {
        return (content: '', reasoning: '', done: false);
      }

      if (protocol == 'anthropicMessages') {
        final type = json['type'] as String?;
        if (type == 'message_stop') {
          return (content: '', reasoning: '', done: true);
        }
        if (type == 'content_block_delta') {
          final delta = json['delta'];
          if (delta is Map<String, dynamic>) {
            if (delta['type'] == 'text_delta' && delta['text'] is String) {
              return (
                content: delta['text'] as String,
                reasoning: '',
                done: false,
              );
            }
            if (delta['type'] == 'thinking_delta' &&
                delta['thinking'] is String) {
              return (
                content: '',
                reasoning: delta['thinking'] as String,
                done: false,
              );
            }
          }
        }
        return (content: '', reasoning: '', done: false);
      }

      if (protocol == 'openaiResponses') {
        final type = json['type'] as String?;
        if (type == 'response.completed') {
          return (content: '', reasoning: '', done: true);
        }
        if (type == 'response.output_text.delta' && json['delta'] is String) {
          return (
            content: json['delta'] as String,
            reasoning: '',
            done: false,
          );
        }
        if ((type == 'response.reasoning_summary_text.delta' ||
                type == 'response.reasoning.delta') &&
            json['delta'] is String) {
          return (
            content: '',
            reasoning: json['delta'] as String,
            done: false,
          );
        }
        return (content: '', reasoning: '', done: false);
      }

      if (protocol == 'geminiGenerateContent') {
        final candidates = json['candidates'];
        if (candidates is List && candidates.isNotEmpty) {
          final first = candidates.first;
          if (first is Map<String, dynamic>) {
            final contentObj = first['content'];
            final parts = contentObj is Map<String, dynamic>
                ? contentObj['parts']
                : null;
            if (parts is List) {
              final cBuf = StringBuffer();
              final rBuf = StringBuffer();
              for (final part in parts) {
                if (part is Map<String, dynamic> && part['text'] is String) {
                  if (part['thought'] == true) {
                    rBuf.write(part['text']);
                  } else {
                    cBuf.write(part['text']);
                  }
                }
              }
              return (
                content: cBuf.toString(),
                reasoning: rBuf.toString(),
                done: false,
              );
            }
          }
        }
        return (content: '', reasoning: '', done: false);
      }

      // OpenAI Chat Completions / NAI / Ollama 兼容格式
      final choices = json['choices'];
      if (choices is! List || choices.isEmpty) {
        return (content: '', reasoning: '', done: false);
      }
      final first = choices.first;
      if (first is! Map<String, dynamic>) {
        return (content: '', reasoning: '', done: false);
      }
      final delta = first['delta'];
      if (delta is Map<String, dynamic>) {
        final content = delta['content'] is String
            ? delta['content'] as String
            : '';
        final reasoning = delta['reasoning_content'] is String
            ? delta['reasoning_content'] as String
            : (delta['reasoning'] is String ? delta['reasoning'] as String : '');
        return (content: content, reasoning: reasoning, done: false);
      }
      final text = first['text'];
      if (text is String) return (content: text, reasoning: '', done: false);
    } catch (_) {
      // 忽略心跳或非标准片段
    }
    return (content: '', reasoning: '', done: false);
  }

  /// 兼容旧调用：从单行 SSE `data: ...` 提取文本增量；`[DONE]` 返回 null。
  static String? extractDeltaFromSseLine(String line) {
    final ev = extractSseEvent(line);
    if (ev.done) return null;
    return ev.content;
  }

  Stream<TextStreamChunk> generateStream(
    TextGenerationRequest request, {
    CancelToken? cancelToken,
  }) async* {
    final token = request.model.isOfficialNai
        ? await _readNaiAccessToken()
        : request.externalApiKey;
    final normalized = (token ?? '')
        .replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
        .trim();
    if (request.model.isOfficialNai) {
      if (normalized.isEmpty) {
        throw StateError('MISSING_NAI_TOKEN');
      }
    } else if (!_hasExternalAuth(
      request.model,
      normalized,
      request.externalHeaders,
    )) {
      throw StateError('MISSING_EXTERNAL_API_KEY');
    }

    final url = resolveEndpointUrl(request.model, stream: true);
    final body = buildRequestBody(request);
    final protocol = request.model.isOfficialNai
        ? 'openaiChatCompletions'
        : request.model.protocol;
    final receiveTimeout = request.model.isOfficialNai
        ? const Duration(seconds: 120)
        : Duration(seconds: (request.model.timeoutSeconds ?? 120).clamp(15, 600));
    AppLogger.i(
      'TextStudio request model=${request.model.modelId} protocol=$protocol official=${request.model.isOfficialNai} tokens~${request.assembly.totalTokens}',
      'TEXT_STUDIO',
    );

    final Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        url,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: buildHeaders(
            request.model,
            normalized,
            stream: true,
            endpointUrl: url,
            sessionId: request.sessionId,
            externalHeaders: request.externalHeaders,
          ),
          receiveTimeout: receiveTimeout,
        ),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      final formatted = await formatDioError(
        e,
        secrets: [normalized, ...request.externalHeaders.values],
      );
      throw TextGenerationApiException(
        statusCode: e.response?.statusCode,
        message: formatted,
      );
    }

    final stream = response.data?.stream;
    if (stream == null) {
      throw StateError('EMPTY_STREAM_RESPONSE');
    }

    final stopwatch = Stopwatch()..start();
    final splitter = ThinkTagStreamSplitter();
    var chunkCount = 0;
    var buffer = '';

    await for (final Uint8List bytes in stream) {
      buffer += utf8.decode(bytes, allowMalformed: true);
      while (true) {
        final nlIndex = buffer.indexOf('\n');
        if (nlIndex < 0) break;
        final line = buffer.substring(0, nlIndex);
        buffer = buffer.substring(nlIndex + 1);
        final ev = extractSseEvent(line, protocol: protocol);
        if (ev.done) {
          final tail = splitter.flush();
          if (tail.content.isNotEmpty || tail.reasoning.isNotEmpty) {
            final secs = stopwatch.elapsedMilliseconds / 1000.0;
            yield TextStreamChunk(
              delta: tail.content,
              reasoningDelta: tail.reasoning,
              tokensGenerated: chunkCount,
              tokensPerSecond: secs > 0.05 ? chunkCount / secs : 0,
            );
          }
          final secs = stopwatch.elapsedMilliseconds / 1000.0;
          yield TextStreamChunk(
            delta: '',
            tokensGenerated: chunkCount,
            tokensPerSecond: secs > 0.05 ? chunkCount / secs : 0,
            done: true,
          );
          return;
        }
        final split = splitter.push(ev.content);
        final reasoningOut = '${ev.reasoning}${split.reasoning}';
        if (split.content.isNotEmpty || reasoningOut.isNotEmpty) {
          if (split.content.isNotEmpty) chunkCount++;
          final secs = stopwatch.elapsedMilliseconds / 1000.0;
          yield TextStreamChunk(
            delta: split.content,
            reasoningDelta: reasoningOut,
            tokensGenerated: chunkCount,
            tokensPerSecond: secs > 0.05 ? chunkCount / secs : 0,
          );
        }
      }
    }

    if (buffer.trim().isNotEmpty) {
      final ev = extractSseEvent(buffer, protocol: protocol);
      final split = splitter.push(ev.content);
      final reasoningOut = '${ev.reasoning}${split.reasoning}';
      if (split.content.isNotEmpty || reasoningOut.isNotEmpty) {
        if (split.content.isNotEmpty) chunkCount++;
        final secs = stopwatch.elapsedMilliseconds / 1000.0;
        yield TextStreamChunk(
          delta: split.content,
          reasoningDelta: reasoningOut,
          tokensGenerated: chunkCount,
          tokensPerSecond: secs > 0.05 ? chunkCount / secs : 0,
        );
      }
    }

    final flushed = splitter.flush();
    if (flushed.content.isNotEmpty || flushed.reasoning.isNotEmpty) {
      final secs = stopwatch.elapsedMilliseconds / 1000.0;
      yield TextStreamChunk(
        delta: flushed.content,
        reasoningDelta: flushed.reasoning,
        tokensGenerated: chunkCount,
        tokensPerSecond: secs > 0.05 ? chunkCount / secs : 0,
      );
    }

    final secs = stopwatch.elapsedMilliseconds / 1000.0;
    yield TextStreamChunk(
      delta: '',
      tokensGenerated: chunkCount,
      tokensPerSecond: secs > 0.05 ? chunkCount / secs : 0,
      done: true,
    );
  }

  /// 解析行动建议请求应下发的最终思考档位（`'min'` 表示自动取模型与服务商已配置最低可用档位）。
  static String? resolveSuggestionsReasoningEffort(
    TextModelOption model,
    String configured,
  ) {
    final normalized = configured.trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'min') {
      return model.lowestReasoningEffort;
    }
    if (normalized == 'auto') return null;
    if (model.acceptsReasoningEffort(normalized)) {
      return normalized;
    }
    return model.lowestReasoningEffort;
  }

  /// 构建轻量「行动/对话建议」请求体（短输出，严格 JSON 数组，自动下发目标思考强度防止高思考拖慢响应）。
  ///
  /// - [targetMode] 为 `null` 时（回合结束自动刷新）：一次请求同时产出「行动（do）」与「对话（say）」两池建议，切模式零等待。
  /// - [targetMode] 为 `doAction` / `sayAction` 时（用户手动点换一批）：定向只刷新该模式的一批新选项。
  static Map<String, dynamic> buildSuggestionsRequestBody({
    required TextModelOption model,
    required TextStory story,
    List<TextAdventureSuggestion> avoidSuggestions = const [],
    Map<String, dynamic> externalBodyOverrides = const {},
    String reasoningEffort = 'min',
    TextComposerMode? targetMode,
  }) {
    const maxOutputTokens = 768;
    final recentBlocks = story.blocks
        .where((b) => !b.source.isOoc)
        .map((b) => b.activeText.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    final tail = recentBlocks.length > 4
        ? recentBlocks.sublist(recentBlocks.length - 4)
        : recentBlocks;
    var excerpt = tail.join('\n\n');
    if (excerpt.length > 1800) {
      excerpt = excerpt.substring(excerpt.length - 1800);
    }
    final langProbe = '$excerpt ${story.title} ${story.memory}';
    final isZh = RegExp(r'[\u4E00-\u9FFF]').hasMatch(langProbe);

    // 第三方故事彻底忽略旧 NAI adventureNotes，改为读取置顶动态面板摘要
    final notesLine = story.isThirdPartyEngine
        ? story.boardCards
              .where((c) => c.pinToContext)
              .map((c) => c.toContextSnippet())
              .where((s) => s.isNotEmpty)
              .join('\n')
        : story.adventureNotes.toContextLine();
    final avoidTexts = avoidSuggestions
        .map((s) => s.displayLabel.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    final bool onlyDo = targetMode == TextComposerMode.doAction;
    final bool onlySay = targetMode == TextComposerMode.sayAction;
    final String systemPrompt;
    const String styleHintZh =
        '\n可选语义修饰（坚持极度克制：日常选项必须省略这些字段保持纯净；仅当某条选项具有明显致命危险/禁忌契约/神谕或强异象暗示时，同一模式内最多给 1 条附加）：'
        '"icon"（像素图标键如 skull/eye/sword/flame/key/shield/spark/warning/prism）、'
        '"tone"（danger/warn/mystic/emerald/accent 或 #RRGGBB）、'
        '"shape"（clean/chamfer/seal/jagged）、'
        '"fx"（none/blood/ember/glint/tremor/glitch/pulse）、'
        '"hint"（悬停短提示）。';
    const String styleHintEn =
        '\nOptional visual cues (STRICT RESTRAINT: leave them omitted on normal turns; only when a choice clearly carries lethal peril, forbidden pact, oracle weight, or anomaly, attach them to at most ONE option per mode): '
        '"icon" (pixel key e.g. skull/eye/sword/flame/key/shield/spark/warning/prism), '
        '"tone" (danger/warn/mystic/emerald/accent or #RRGGBB), '
        '"shape" (clean/chamfer/seal/jagged), '
        '"fx" (none/blood/ember/glint/tremor/glitch/pulse), '
        '"hint" (brief tooltip).';
    if (onlyDo) {
      systemPrompt = isZh
          ? '你是经典 CRPG 风格的文本冒险「行动」选项设计师。请根据当前剧情与状态，为玩家设计 3 到 4 个截然不同的纯行动（do）选项（不要输出对话/台词）。'
                '每条都须标明 "mode":"do"，并包含：\n'
                '1. "label"：简短动作方向标签（4到8个汉字，例如“提灯探查井底”“检查门沿刻痕”）；\n'
                '2. "text"：点击后填入输入框的完整动作描写（16到44个汉字，不要以“你”开头）。'
                '$styleHintZh\n'
                '严格只输出 JSON 数组：[{"mode":"do","label":"...","text":"..."}]'
          : 'You are a classic CRPG text-adventure ACTION designer. Design 3 to 4 distinct pure action ("do") choices based on the latest scene (no spoken dialogue). '
                'Every item must use "mode":"do" and include:\n'
                '1. "label": a short action intent tag (2 to 5 words);\n'
                '2. "text": a vivid playable action without leading "You" (10 to 28 words).'
                '$styleHintEn\n'
                'Output only a strict JSON array: [{"mode":"do","label":"...","text":"..."}]';
    } else if (onlySay) {
      systemPrompt = isZh
          ? '你是经典 CRPG 风格的文本冒险「对话」选项设计师。请根据当前剧情与在场角色，为玩家设计 3 到 4 句语气、态度截然不同的纯台词（say）选项（若独处可设计自言自语或对外呼喊试探）。'
                '每条都须标明 "mode":"say"，并包含：\n'
                '1. "label"：简短台词方向/态度标签（4到8个汉字，例如“轻声试探”“强硬质问”“岔开话题”）；\n'
                '2. "text"：角色直接说出的完整台词（12到40个汉字，不要带引号外框、不要夹杂动作旁白）。'
                '$styleHintZh\n'
                '严格只输出 JSON 数组：[{"mode":"say","label":"...","text":"..."}]'
          : 'You are a classic CRPG text-adventure DIALOGUE designer. Design 3 to 4 distinct spoken lines ("say") with varied tones/attitudes (if alone, design calling out or speaking aloud to oneself). '
                'Every item must use "mode":"say" and include:\n'
                '1. "label": a short intent/tone tag (2 to 5 words);\n'
                '2. "text": pure spoken dialogue without surrounding quotes or stage directions (8 to 26 words).'
                '$styleHintEn\n'
                'Output only a strict JSON array: [{"mode":"say","label":"...","text":"..."}]';
    } else {
      systemPrompt = isZh
          ? '你是经典 CRPG（如质量效应、辐射、博德之门）风格的文本冒险选项设计师。请根据当前剧情与状态，同时产出两组截然不同的下一步选项：2到4条纯行动（"mode":"do"）与 2到4条纯对话台词（"mode":"say"，若独处可给自言自语或对外呼喊试探），方便玩家在行动与对话间无缝切换。'
                '每条都须包含以下字段：\n'
                '1. "mode"："do" 或 "say"；\n'
                '2. "label"：简短的方向或态度标签（4到8个汉字，例如“提灯探查井底”“强硬质问”“检查门沿刻痕”），用于显示在紧凑按钮上；\n'
                '3. "text"：点击后填入输入框的完整演出文本（14到44个汉字，贴合当前场景细节）。其中 do 类型写具体动作描写（不要以“你”开头），say 类型写角色直接说出的完整台词（不要带引号外框、不要夹杂动作旁白）。'
                '$styleHintZh\n'
                '严格只输出 JSON 数组，格式如 [{"mode":"do","label":"...","text":"..."},{"mode":"say","label":"...","text":"..."}]'
          : 'You are a classic CRPG choice designer for a text adventure. Based on the latest scene, generate BOTH 2 to 4 distinct action choices ("mode":"do") AND 2 to 4 distinct spoken dialogue choices ("mode":"say"; if alone, use speaking aloud or calling out) in a single JSON array. '
                'Each item must include:\n'
                '1. "mode": "do" or "say";\n'
                '2. "label": a short intent/direction tag (2 to 5 words) for a compact button;\n'
                '3. "text": full playable action or spoken line (10 to 28 words). For "do", write concrete action without leading "You"; for "say", write pure spoken dialogue without surrounding quotes or stage directions.'
                '$styleHintEn\n'
                'Output only a strict JSON array: [{"mode":"do","label":"...","text":"..."},{"mode":"say","label":"...","text":"..."}]';
    }

    final userBuf = StringBuffer();
    if (notesLine.isNotEmpty) {
      userBuf.writeln(isZh ? '当前状态：$notesLine' : 'Current state: $notesLine');
    }
    if (excerpt.isNotEmpty) {
      userBuf.writeln(isZh ? '最近剧情：\n$excerpt' : 'Recent story:\n$excerpt');
    } else if (story.memory.trim().isNotEmpty) {
      userBuf.writeln(
        isZh
            ? '背景设定：\n${story.memory.trim()}'
            : 'Background:\n${story.memory.trim()}',
      );
    }
    if (avoidTexts.isNotEmpty) {
      userBuf.writeln(
        isZh
            ? '请给出与以下已有方向完全不同的新角度：${avoidTexts.join(' / ')}'
            : 'Provide fresh directions distinct from: ${avoidTexts.join(' / ')}',
      );
    }
    userBuf.write(
      isZh ? '请直接返回 JSON 数组：' : 'Return the JSON array now:',
    );

    final resolvedEffort = resolveSuggestionsReasoningEffort(
      model,
      reasoningEffort,
    );
    final isEffortOff = resolvedEffort == 'off' || resolvedEffort == 'none';

    if (!model.isOfficialNai) {
      final configuredMax = model.configuredMaxOutputTokens;
      final cappedMax = configuredMax != null
          ? math.min(configuredMax, _thirdPartySuggestionsMaxTokensCap)
          : null;
      switch (model.protocol) {
        case 'openaiResponses':
          final body = <String, dynamic>{
            'model': model.modelId,
            'instructions': systemPrompt,
            'input': [
              {'role': 'user', 'content': userBuf.toString()},
            ],
            'stream': false,
            if (cappedMax != null) 'max_output_tokens': cappedMax,
          };
          if (resolvedEffort != null) {
            body['reasoning'] = {
              'effort': switch (resolvedEffort) {
                'off' || 'none' => 'none',
                'on' => 'medium',
                _ => resolvedEffort,
              },
            };
          }
          return _mergeBodyOverrides(body, externalBodyOverrides);
        case 'anthropicMessages':
          final anthropicMax = math.min(
            configuredMax ?? model.catalogMaxOutputTokens ?? 4096,
            _thirdPartySuggestionsMaxTokensCap,
          );
          final body = <String, dynamic>{
            'model': model.modelId,
            'system': systemPrompt,
            'messages': [
              {'role': 'user', 'content': userBuf.toString()},
            ],
            'stream': false,
            'max_tokens': anthropicMax,
          };
          if (resolvedEffort != null) {
            if (isEffortOff) {
              body['thinking'] = {'type': 'disabled'};
            } else if (model.reasoningFormat == 'anthropicBudget') {
              body['thinking'] = {
                'type': 'enabled',
                'budget_tokens': _computeLegacyThinkingBudget(
                  resolvedEffort,
                  model,
                  anthropicMax: anthropicMax,
                ),
              };
            } else {
              if (model.reasoningProtocol == 'adaptive') {
                body['thinking'] = {'type': 'adaptive'};
              }
              body['output_config'] = {
                'effort': resolvedEffort == 'on' ? 'medium' : resolvedEffort,
              };
            }
          }
          return _mergeBodyOverrides(body, externalBodyOverrides);
        case 'geminiGenerateContent':
          final genConfig = <String, dynamic>{
            if (cappedMax != null) 'maxOutputTokens': cappedMax,
          };
          if (resolvedEffort != null) {
            if (isEffortOff) {
              genConfig['thinkingConfig'] = {'thinkingBudget': 0};
            } else if (model.reasoningFormat == 'geminiBudget') {
              genConfig['thinkingConfig'] = {
                'thinkingBudget': _computeLegacyThinkingBudget(
                  resolvedEffort,
                  model,
                ),
              };
            } else {
              final level =
                  (resolvedEffort == 'on' ? 'medium' : resolvedEffort)
                      .toUpperCase();
              genConfig['thinkingConfig'] = {'thinkingLevel': level};
            }
          }
          return _mergeBodyOverrides({
            'systemInstruction': {
              'parts': [
                {'text': systemPrompt},
              ],
            },
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': userBuf.toString()},
                ],
              },
            ],
            if (genConfig.isNotEmpty) 'generationConfig': genConfig,
          }, externalBodyOverrides);
        default:
          final maxTokensField = model.providerPreset == 'openaiChat'
              ? 'max_completion_tokens'
              : 'max_tokens';
          final body = <String, dynamic>{
            'model': model.modelId,
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              {'role': 'user', 'content': userBuf.toString()},
            ],
            'stream': false,
            if (cappedMax != null) maxTokensField: cappedMax,
          };
          if (resolvedEffort != null) {
            final mapped = switch (resolvedEffort) {
              'off' => 'none',
              'on' => 'medium',
              _ => resolvedEffort,
            };
            if (model.vendor == 'deepseek') {
              body['thinking'] = {'type': isEffortOff ? 'disabled' : 'enabled'};
              if (!isEffortOff) body['reasoning_effort'] = mapped;
            } else if (model.vendor == 'qwen' &&
                model.reasoningFormat == 'qwenToggle') {
              body['enable_thinking'] = !isEffortOff;
            } else {
              body['reasoning_effort'] = mapped;
            }
          }
          return _mergeBodyOverrides(body, externalBodyOverrides);
      }
    }

    // 官方 NAI `/oa/v1/chat/completions` 在 stream: false 时仅返 token_ids 且 text 为空，
    // 必须走 stream: true；默认 lowestReasoningEffort 为 off → enable_thinking: false（~2s 返回）。
    final officialThinking = resolvedEffort != null && !isEffortOff;
    return {
      'model': model.modelId,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userBuf.toString()},
      ],
      'stream': true,
      'enable_thinking': officialThinking,
      'temperature': avoidTexts.isNotEmpty ? 0.92 : 0.78,
      'top_p': 0.9,
      'max_tokens': officialThinking ? 2048 : maxOutputTokens,
    };
  }

  /// 解析模型返回的快捷建议文本，兼容严格 JSON（含短标签 label + 完整内容 text）、Markdown 代码块与常见列表兜底格式。
  static List<TextAdventureSuggestion> parseSuggestionsResponse(
    String raw, {
    TextComposerMode? forcedMode,
  }) {
    final parsed = _parseSuggestionsRaw(raw);
    if (forcedMode == null ||
        (forcedMode != TextComposerMode.doAction &&
            forcedMode != TextComposerMode.sayAction)) {
      return parsed;
    }
    return List.unmodifiable([
      for (final s in parsed)
        s.mode == forcedMode ? s : s.copyWith(mode: forcedMode),
    ]);
  }

  static List<TextAdventureSuggestion> _parseSuggestionsRaw(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
        .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
        .trim();
    if (cleaned.isEmpty) return const [];

    String normalizeText(String input) {
      var t = input.trim();
      t = t.replaceFirst(RegExp(r'^[>\-•*]\s*'), '');
      t = t.replaceFirst(RegExp(r'^\d+[.)、]\s*'), '');
      if ((t.startsWith('“') && t.endsWith('”')) ||
          (t.startsWith('"') && t.endsWith('"')) ||
          (t.startsWith('「') && t.endsWith('」'))) {
        if (t.length > 2) t = t.substring(1, t.length - 1).trim();
      }
      t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.length > 140) t = '${t.substring(0, 139).trim()}…';
      return t;
    }

    String normalizeLabel(String rawLabel, String fallbackText) {
      var lb = rawLabel.trim();
      lb = lb.replaceFirst(RegExp(r'^[\[\(【（]'), '');
      lb = lb.replaceFirst(RegExp(r'[\]\)】）]$'), '');
      lb = lb.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (lb.isEmpty) {
        final clause = fallbackText
            .split(RegExp(r'[，。！？,.!?；;]'))
            .first
            .trim();
        lb = clause.isNotEmpty ? clause : fallbackText;
      }
      if (lb.length > 14) lb = '${lb.substring(0, 13).trim()}…';
      return lb;
    }

    String normalizeTone(String rawTone) {
      final s = rawTone.trim();
      if (s.isEmpty) return '';
      final lower = s.toLowerCase();
      const valid = {'accent', 'warn', 'danger', 'mystic', 'emerald', 'muted'};
      if (valid.contains(lower)) return lower;
      if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return s.toUpperCase();
      if (RegExp(r'^#[0-9A-Fa-f]{3}$').hasMatch(s)) {
        return '#${s[1]}${s[1]}${s[2]}${s[2]}${s[3]}${s[3]}'.toUpperCase();
      }
      return '';
    }

    List<TextAdventureSuggestion> dedupeSuggestions(
      Iterable<TextAdventureSuggestion> items,
    ) {
      final seen = <String>{};
      final fxCountByMode = <TextComposerMode, int>{};
      final out = <TextAdventureSuggestion>[];
      for (final item in items) {
        final t = normalizeText(item.text);
        if (t.length < 2) continue;
        final key = t.toLowerCase();
        if (seen.add(key)) {
          final lb = normalizeLabel(item.label, t);
          var fx = item.fx;
          if (fx != TextChoiceFx.none) {
            final used = fxCountByMode[item.mode] ?? 0;
            if (used >= 1) {
              fx = TextChoiceFx.none;
            } else {
              fxCountByMode[item.mode] = used + 1;
            }
          }
          out.add(
            item.copyWith(
              label: lb,
              text: t,
              fx: fx,
            ),
          );
        }
      }
      return List.unmodifiable(out);
    }

    // 1) 尝试解析 JSON 数组或包含数组的对象
    try {
      dynamic decoded;
      try {
        decoded = jsonDecode(cleaned);
      } catch (_) {
        final start = cleaned.indexOf('[');
        final end = cleaned.lastIndexOf(']');
        if (start >= 0 && end > start) {
          decoded = jsonDecode(cleaned.substring(start, end + 1));
        }
      }
      List<dynamic>? list;
      if (decoded is List) {
        list = decoded;
      } else if (decoded is Map<String, dynamic>) {
        final nested =
            decoded['suggestions'] ?? decoded['choices'] ?? decoded['options'];
        if (nested is List) list = nested;
      }
      if (list != null) {
        final parsed = <TextAdventureSuggestion>[];
        for (final entry in list) {
          if (entry is Map) {
            final map = Map<String, dynamic>.from(entry);
            final modeRaw = (map['mode'] ?? map['type'] ?? 'do')
                .toString()
                .trim()
                .toLowerCase();
            final labelRaw =
                (map['label'] ?? map['short'] ?? map['title'] ?? map['summary'] ?? '')
                    .toString();
            final textRaw =
                (map['text'] ?? map['content'] ?? map['action'] ?? '')
                    .toString();
            final mode =
                modeRaw.contains('say') ||
                    modeRaw.contains('dialog') ||
                    modeRaw.contains('话') ||
                    modeRaw.contains('说')
                ? TextComposerMode.sayAction
                : TextComposerMode.doAction;
            final rawIcon = (map['icon'] ?? '').toString().trim();
            final icon = rawIcon.isEmpty
                ? ''
                : resolveTextPixelIconKey(rawIcon, fallback: 'spark');
            final tone = normalizeTone((map['tone'] ?? '').toString());
            final shape = TextChoiceShape.fromName(map['shape']?.toString());
            final fx = TextChoiceFx.fromName(map['fx']?.toString());
            final hint = (map['hint'] ?? '').toString().trim();
            parsed.add(
              TextAdventureSuggestion(
                mode: mode,
                label: labelRaw,
                text: textRaw.trim().isNotEmpty ? textRaw : labelRaw,
                icon: icon,
                tone: tone,
                shape: shape,
                fx: fx,
                hint: hint.length > 96 ? '${hint.substring(0, 95).trim()}…' : hint,
              ),
            );
          } else if (entry is String) {
            parsed.add(
              TextAdventureSuggestion(
                mode: TextComposerMode.doAction,
                text: entry,
              ),
            );
          }
        }
        final result = dedupeSuggestions(parsed);
        if (result.isNotEmpty) return result;
      }
    } catch (_) {
      // 回落到逐行解析
    }

    // 2) 兜底按行解析（支持 "1. [Do] 短标题 | 完整内容" 或 "Say: ..."）
    final fallback = <TextAdventureSuggestion>[];
    for (final rawLine in cleaned.split('\n')) {
      var line = rawLine.trim();
      if (line.isEmpty || line.startsWith('{') || line.startsWith('[')) {
        continue;
      }
      line = line.replaceFirst(RegExp(r'^\d+[.)、]\s*'), '');
      line = line.replaceFirst(RegExp(r'^[-•*]\s*'), '');
      var mode = TextComposerMode.doAction;
      final sayPrefix = RegExp(
        r'^(?:\[(?:say|对话)\]|(?:say|对话|说)\s*[:：])\s*',
        caseSensitive: false,
      );
      final doPrefix = RegExp(
        r'^(?:\[(?:do|行动)\]|(?:do|行动|动作)\s*[:：]|>\s*)',
        caseSensitive: false,
      );
      if (sayPrefix.hasMatch(line)) {
        mode = TextComposerMode.sayAction;
        line = line.replaceFirst(sayPrefix, '');
      } else if (doPrefix.hasMatch(line)) {
        mode = TextComposerMode.doAction;
        line = line.replaceFirst(doPrefix, '');
      } else if ((line.startsWith('“') && line.endsWith('”')) ||
          (line.startsWith('"') && line.endsWith('"'))) {
        mode = TextComposerMode.sayAction;
      }
      var label = '';
      var body = line;
      final pipeIdx = line.indexOf('|');
      if (pipeIdx > 0 && pipeIdx < 24 && pipeIdx < line.length - 1) {
        label = line.substring(0, pipeIdx).trim();
        body = line.substring(pipeIdx + 1).trim();
      }
      fallback.add(TextAdventureSuggestion(mode: mode, label: label, text: body));
    }
    return dedupeSuggestions(fallback);
  }

  /// 调用当前模型轻量生成贴合剧情的冒险快捷建议。
  Future<List<TextAdventureSuggestion>> generateSuggestions({
    required TextModelOption model,
    required TextStory story,
    String? externalApiKey,
    String? sessionId,
    Map<String, String> externalHeaders = const {},
    Map<String, dynamic> externalBodyOverrides = const {},
    List<TextAdventureSuggestion> avoidSuggestions = const [],
    String reasoningEffort = 'min',
    TextComposerMode? targetMode,
    CancelToken? cancelToken,
  }) async {
    final token = model.isOfficialNai
        ? await _readNaiAccessToken()
        : externalApiKey;
    final normalized = (token ?? '')
        .replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
        .trim();
    if (model.isOfficialNai) {
      if (normalized.isEmpty) {
        throw StateError('MISSING_NAI_TOKEN');
      }
    } else if (!_hasExternalAuth(model, normalized, externalHeaders)) {
      throw StateError('MISSING_EXTERNAL_API_KEY');
    }

    final useStream = model.isOfficialNai;
    final url = resolveEndpointUrl(model, stream: useStream);
    final body = buildSuggestionsRequestBody(
      model: model,
      story: story,
      avoidSuggestions: avoidSuggestions,
      externalBodyOverrides: externalBodyOverrides,
      reasoningEffort: reasoningEffort,
      targetMode: targetMode,
    );
    final effectiveSessionId = (sessionId ?? '').trim().isNotEmpty
        ? sessionId!.trim()
        : 'text-studio-${story.id}';

    if (useStream) {
      final Response<ResponseBody> response;
      try {
        response = await _dio.post<ResponseBody>(
          url,
          data: body,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            headers: buildHeaders(
              model,
              normalized,
              stream: true,
              endpointUrl: url,
              sessionId: effectiveSessionId,
            ),
            receiveTimeout: const Duration(seconds: 35),
          ),
        );
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        final formatted = await formatDioError(e, secrets: [normalized]);
        throw TextGenerationApiException(
          statusCode: e.response?.statusCode,
          message: formatted,
        );
      }
      final stream = response.data?.stream;
      if (stream == null) return const [];
      final splitter = ThinkTagStreamSplitter();
      final contentBuf = StringBuffer();
      var buffer = '';
      await for (final Uint8List bytes in stream) {
        buffer += utf8.decode(bytes, allowMalformed: true);
        while (true) {
          final nlIndex = buffer.indexOf('\n');
          if (nlIndex < 0) break;
          final line = buffer.substring(0, nlIndex);
          buffer = buffer.substring(nlIndex + 1);
          final ev = extractSseEvent(line, protocol: 'openaiChatCompletions');
          if (ev.done) {
            final tail = splitter.flush();
            if (tail.content.isNotEmpty) contentBuf.write(tail.content);
            return parseSuggestionsResponse(
        contentBuf.toString(),
        forcedMode: targetMode,
      );
          }
          final split = splitter.push(ev.content);
          if (split.content.isNotEmpty) contentBuf.write(split.content);
        }
      }
      if (buffer.trim().isNotEmpty) {
        final ev = extractSseEvent(buffer, protocol: 'openaiChatCompletions');
        final split = splitter.push(ev.content);
        if (split.content.isNotEmpty) contentBuf.write(split.content);
      }
      final tail = splitter.flush();
      if (tail.content.isNotEmpty) contentBuf.write(tail.content);
      return parseSuggestionsResponse(
        contentBuf.toString(),
        forcedMode: targetMode,
      );
    }

    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        url,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.json,
          headers: buildHeaders(
            model,
            normalized,
            stream: false,
            endpointUrl: url,
            sessionId: effectiveSessionId,
            externalHeaders: externalHeaders,
          ),
          receiveTimeout: Duration(
            seconds: (model.timeoutSeconds ?? 45).clamp(20, 90),
          ),
        ),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      final formatted = await formatDioError(
        e,
        secrets: [normalized, ...externalHeaders.values],
      );
      throw TextGenerationApiException(
        statusCode: e.response?.statusCode,
        message: formatted,
      );
    }

    final data = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (data is! Map<String, dynamic>) return const [];
    final content = _extractNonStreamContent(
      data,
      protocol: model.protocol,
    );
    return parseSuggestionsResponse(content, forcedMode: targetMode);
  }

  /// 读取并解码 Dio 错误响应体（兼容 `ResponseType.stream` 的 `ResponseBody`），脱敏后返回可读错误摘要。
  static Future<String> formatDioError(
    DioException err, {
    Iterable<String> secrets = const [],
  }) async {
    final code = err.response?.statusCode;
    String? detail;
    final raw = err.response?.data;
    if (raw is ResponseBody) {
      try {
        final bytes = <int>[];
        const maxBytes = 8192;
        await for (final chunk in raw.stream.timeout(
          const Duration(seconds: 2),
        )) {
          final remaining = maxBytes - bytes.length;
          if (remaining <= 0) break;
          if (chunk.length <= remaining) {
            bytes.addAll(chunk);
          } else {
            bytes.addAll(chunk.sublist(0, remaining));
            break;
          }
        }
        if (bytes.isNotEmpty) {
          detail = _extractErrorDetail(utf8.decode(bytes, allowMalformed: true));
        }
      } catch (_) {
        // 读取流失败时回退到 Dio 消息
      }
    } else if (raw != null) {
      detail = _extractErrorDetail(raw);
    }
    detail ??= err.message ?? err.error?.toString() ?? 'Request failed';
    final sanitized = _redactSecrets(detail, secrets);
    return code != null ? 'HTTP $code: $sanitized' : sanitized;
  }

  static String? _extractErrorDetail(dynamic raw) {
    dynamic data = raw;
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.isEmpty) return null;
      try {
        data = jsonDecode(trimmed);
      } catch (_) {
        return _previewErrorText(trimmed);
      }
    }
    if (data is Map) {
      final map = data.map((k, v) => MapEntry(k.toString(), v));
      final errObj = map['error'];
      if (errObj is String && errObj.trim().isNotEmpty) {
        return _previewErrorText(errObj);
      }
      if (errObj is Map) {
        final nested =
            errObj['message'] ?? errObj['error'] ?? errObj['detail'] ?? errObj['type'];
        if (nested is String && nested.trim().isNotEmpty) {
          return _previewErrorText(nested);
        }
      }
      final topMsg = map['message'] ?? map['detail'];
      if (topMsg is String && topMsg.trim().isNotEmpty) {
        return _previewErrorText(topMsg);
      }
      try {
        return _previewErrorText(jsonEncode(map));
      } catch (_) {
        return _previewErrorText(map.toString());
      }
    }
    return _previewErrorText(data.toString());
  }

  static String _previewErrorText(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= 320) return compact;
    return '${compact.substring(0, 320)}...';
  }

  static String _redactSecrets(String text, Iterable<String> secrets) {
    var out = text;
    for (final secret in secrets) {
      final trimmed = secret.trim();
      if (trimmed.length >= 6 && out.contains(trimmed)) {
        out = out.replaceAll(trimmed, '[redacted]');
      }
    }
    return out;
  }

  static String _stripThinkTags(String raw) {
    if (!raw.contains('<think>')) return raw;
    final splitter = ThinkTagStreamSplitter();
    final a = splitter.push(raw);
    final b = splitter.flush();
    return '${a.content}${b.content}';
  }

  static String _extractNonStreamContent(
    Map<String, dynamic> data, {
    required String protocol,
  }) {
    String raw = '';
    if (protocol == 'anthropicMessages') {
      final content = data['content'];
      if (content is List) {
        raw = content
            .whereType<Map<String, dynamic>>()
            .where((b) => b['type'] == 'text' && b['text'] is String)
            .map((b) => b['text'] as String)
            .join();
      }
      return _stripThinkTags(raw);
    }
    if (protocol == 'openaiResponses') {
      if (data['output_text'] is String) {
        return _stripThinkTags(data['output_text'] as String);
      }
      final output = data['output'];
      if (output is List) {
        final buf = StringBuffer();
        for (final item in output.whereType<Map<String, dynamic>>()) {
          final parts = item['content'];
          if (parts is List) {
            for (final p in parts.whereType<Map<String, dynamic>>()) {
              if (p['type'] == 'output_text' && p['text'] is String) {
                buf.write(p['text']);
              }
            }
          }
        }
        raw = buf.toString();
      }
      return _stripThinkTags(raw);
    }
    if (protocol == 'geminiGenerateContent') {
      final candidates = data['candidates'];
      if (candidates is List && candidates.isNotEmpty) {
        final first = candidates.first;
        if (first is Map<String, dynamic>) {
          final parts = (first['content'] as Map<String, dynamic>?)?['parts'];
          if (parts is List) {
            raw = parts
                .whereType<Map<String, dynamic>>()
                .where((p) => p['thought'] != true && p['text'] is String)
                .map((p) => p['text'] as String)
                .join();
          }
        }
      }
      return _stripThinkTags(raw);
    }
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) return '';
    final first = choices.first;
    if (first is! Map<String, dynamic>) return '';
    final message = first['message'];
    if (message is Map<String, dynamic> && message['content'] is String) {
      raw = message['content'] as String;
    } else if (first['text'] is String) {
      raw = first['text'] as String;
    }
    return _stripThinkTags(raw);
  }
}

final textGenerationDioProvider = Provider<Dio>((ref) {
  final proxyAddress = ref.watch(currentProxyAddressProvider);
  final dio = Dio(
    BaseOptions(
      connectTimeout: ApiConstants.connectTimeout,
      receiveTimeout: const Duration(seconds: 120),
    ),
  );
  dio.httpClientAdapter = ProxyService.httpAdapter(proxyAddress);
  return dio;
});

final naiTextGenerationApiServiceProvider =
    Provider<NaiTextGenerationApiService>((ref) {
      final dio = ref.watch(textGenerationDioProvider);
      final secureStorage = ref.read(secureStorageServiceProvider);
      return NaiTextGenerationApiService(
        dio: dio,
        readNaiAccessToken: secureStorage.getAccessToken,
      );
    });
