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

/// 文本生成请求参数。
class TextGenerationRequest {
  const TextGenerationRequest({
    required this.model,
    required this.assembly,
    required this.params,
    this.externalApiKey,
  });

  final TextModelOption model;
  final TextContextAssembly assembly;
  final TextGenerationParams params;
  final String? externalApiKey;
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

  /// 解析目标协议的完整请求地址。
  static String resolveEndpointUrl(
    TextModelOption model, {
    bool stream = true,
  }) {
    if (model.isOfficialNai) {
      return '${ApiConstants.textBaseUrl}${ApiConstants.textChatCompletionsEndpoint}';
    }
    final raw = (model.baseUrl ?? '').trim().replaceAll(RegExp(r'/+$'), '');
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

  static Map<String, String> _buildHeaders(
    TextModelOption model,
    String token, {
    required bool stream,
  }) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': stream ? 'text/event-stream' : 'application/json',
      'User-Agent': ApiConstants.userAgent,
    };
    if (!model.isOfficialNai && model.protocol == 'anthropicMessages') {
      headers['x-api-key'] = token;
      headers['anthropic-version'] = '2023-06-01';
    } else if (!model.isOfficialNai &&
        model.protocol == 'geminiGenerateContent') {
      headers['x-goog-api-key'] = token;
    } else {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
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
              'max' => 'xhigh',
              _ => effort,
            },
          };
        }
        if (p.sendThirdPartySampling) {
          if (p.sendTemperature) body['temperature'] = p.temperature;
          if (p.sendTopP) body['top_p'] = p.topP;
        }
        return body;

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
        return body;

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
        return {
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
        };

      default:
        // OpenAI Chat Completions / Ollama 兼容协议（对齐 model_request_options.dart）
        final body = <String, dynamic>{
          'model': req.model.modelId,
          'messages': req.assembly.messages,
          'stream': true,
          if (configuredMax != null) 'max_tokens': configuredMax,
        };
        if (effort != 'auto') {
          final mapped = switch (effort) {
            'off' => 'none',
            'on' => 'medium',
            'max' => 'high',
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
        return body;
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
    if (normalized.isEmpty) {
      throw StateError(
        request.model.isOfficialNai
            ? 'MISSING_NAI_TOKEN'
            : 'MISSING_EXTERNAL_API_KEY',
      );
    }

    final url = resolveEndpointUrl(request.model, stream: true);
    final body = buildRequestBody(request);
    final protocol = request.model.isOfficialNai
        ? 'openaiChatCompletions'
        : request.model.protocol;
    AppLogger.i(
      'TextStudio request model=${request.model.modelId} protocol=$protocol official=${request.model.isOfficialNai} tokens~${request.assembly.totalTokens}',
      'TEXT_STUDIO',
    );

    final response = await _dio.post<ResponseBody>(
      url,
      data: body,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        headers: _buildHeaders(request.model, normalized, stream: true),
        receiveTimeout: const Duration(seconds: 120),
      ),
    );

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

  /// 构建轻量「下一步快捷建议」请求体（非流式，短输出，严格 JSON 数组）。
  static Map<String, dynamic> buildSuggestionsRequestBody({
    required TextModelOption model,
    required TextStory story,
    List<TextAdventureSuggestion> avoidSuggestions = const [],
  }) {
    const maxOutputTokens = 768;
    final recentBlocks = story.blocks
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

    final notesLine = story.adventureNotes.toContextLine();
    final avoidTexts = avoidSuggestions
        .map((s) => s.displayLabel.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    final systemPrompt = isZh
        ? '你是经典 CRPG（如质量效应、辐射、博德之门）风格的文本冒险选项设计师。请根据当前剧情、地点与随身物品，为玩家设计截然不同的下一步选项。根据场景自行决定选项数量与行动（do）、对话（say）的搭配，只提供有意义的选择。'
              '每条都须标明 "mode"（do 或 say），并包含以下字段。\n'
              '1. "label"：简短的方向或态度标签（4到8个汉字，例如“提灯探查井底”“强硬质问”“检查门沿刻痕”），用于显示在紧凑按钮上；\n'
              '2. "text"：点击后填入输入框的完整演出文本（16到44个汉字，贴合当前场景细节与随身物品）。其中 do 类型写具体动作描写（不要以“你”开头），say 类型写角色直接说出的完整台词（不要带引号外框、不要夹杂动作旁白）。\n'
              '严格只输出 JSON 数组，格式如 [{"mode":"do","label":"...","text":"..."},{"mode":"say","label":"...","text":"..."}]'
        : 'You are a classic CRPG (Mass Effect / Fallout / Baldur\'s Gate) choice designer for a text adventure. Based on the latest scene, location, and inventory, design distinct next-step options. Choose the number of options and the mix of "do" actions and "say" dialogue to suit the scene. Include only meaningful choices. '
              'Each item must include a "mode" of "do" or "say" and the following fields.\n'
              '1. "label": a short intent/direction tag (2 to 5 words, e.g. "Lower the lantern", "Challenge firmly", "Inspect scratches") for a compact button;\n'
              '2. "text": the full, vivid playable action or spoken line (10 to 28 words) populated into the input box when clicked. For "do", describe concrete action without leading "You"; for "say", write pure spoken dialogue without surrounding quotes or stage directions.\n'
              'Output only a strict JSON array in this format: [{"mode":"do","label":"...","text":"..."},{"mode":"say","label":"...","text":"..."}]';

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

    if (!model.isOfficialNai) {
      final configuredMax = model.configuredMaxOutputTokens;
      switch (model.protocol) {
        case 'openaiResponses':
          return {
            'model': model.modelId,
            'instructions': systemPrompt,
            'input': [
              {'role': 'user', 'content': userBuf.toString()},
            ],
            'stream': false,
            if (configuredMax != null) 'max_output_tokens': configuredMax,
          };
        case 'anthropicMessages':
          return {
            'model': model.modelId,
            'system': systemPrompt,
            'messages': [
              {'role': 'user', 'content': userBuf.toString()},
            ],
            'stream': false,
            'max_tokens':
                configuredMax ?? model.catalogMaxOutputTokens ?? 4096,
          };
        case 'geminiGenerateContent':
          return {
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
            if (configuredMax != null)
              'generationConfig': {'maxOutputTokens': configuredMax},
          };
        default:
          return {
            'model': model.modelId,
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              {'role': 'user', 'content': userBuf.toString()},
            ],
            'stream': false,
            if (configuredMax != null) 'max_tokens': configuredMax,
          };
      }
    }

    // 官方 NAI `/oa/v1/chat/completions` 在 stream: false 时仅返 token_ids 且 text 为空，
    // 必须走 stream: true + enable_thinking: false 才能稳定、快速（~2s）拿到正文 JSON。
    return {
      'model': model.modelId,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': userBuf.toString()},
      ],
      'stream': true,
      'enable_thinking': false,
      'temperature': avoidTexts.isNotEmpty ? 0.92 : 0.78,
      'top_p': 0.9,
      'max_tokens': maxOutputTokens,
    };
  }

  /// 解析模型返回的快捷建议文本，兼容严格 JSON（含短标签 label + 完整内容 text）、Markdown 代码块与常见列表兜底格式。
  static List<TextAdventureSuggestion> parseSuggestionsResponse(String raw) {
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

    List<TextAdventureSuggestion> dedupeSuggestions(
      Iterable<TextAdventureSuggestion> items,
    ) {
      final seen = <String>{};
      final out = <TextAdventureSuggestion>[];
      for (final item in items) {
        final t = normalizeText(item.text);
        if (t.length < 2) continue;
        final key = t.toLowerCase();
        if (seen.add(key)) {
          final lb = normalizeLabel(item.label, t);
          out.add(TextAdventureSuggestion(mode: item.mode, label: lb, text: t));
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
            parsed.add(
              TextAdventureSuggestion(
                mode: mode,
                label: labelRaw,
                text: textRaw.trim().isNotEmpty ? textRaw : labelRaw,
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
    List<TextAdventureSuggestion> avoidSuggestions = const [],
    CancelToken? cancelToken,
  }) async {
    final token = model.isOfficialNai
        ? await _readNaiAccessToken()
        : externalApiKey;
    final normalized = (token ?? '')
        .replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '')
        .trim();
    if (normalized.isEmpty) {
      throw StateError(
        model.isOfficialNai ? 'MISSING_NAI_TOKEN' : 'MISSING_EXTERNAL_API_KEY',
      );
    }

    final useStream = model.isOfficialNai;
    final url = resolveEndpointUrl(model, stream: useStream);
    final body = buildSuggestionsRequestBody(
      model: model,
      story: story,
      avoidSuggestions: avoidSuggestions,
    );

    if (useStream) {
      final response = await _dio.post<ResponseBody>(
        url,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: _buildHeaders(model, normalized, stream: true),
          receiveTimeout: const Duration(seconds: 35),
        ),
      );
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
            return parseSuggestionsResponse(contentBuf.toString());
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
      return parseSuggestionsResponse(contentBuf.toString());
    }

    final response = await _dio.post<dynamic>(
      url,
      data: body,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.json,
        headers: _buildHeaders(model, normalized, stream: false),
        receiveTimeout: const Duration(seconds: 35),
      ),
    );

    final data = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    if (data is! Map<String, dynamic>) return const [];
    final content = _extractNonStreamContent(
      data,
      protocol: model.protocol,
    );
    return parseSuggestionsResponse(content);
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
