import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:msgpack_dart/msgpack_dart.dart' as msgpack;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/models/image_generation_artifact.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/error_mappers/api_error_mapper.dart';
import '../../../core/network/generation_failure.dart';
import '../../../core/network/generation_http_adapter.dart';
import '../../../core/network/nai_api_endpoint_service.dart';
import '../../../core/network/request_builders/nai_image_request_builder.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/inpaint_mask_utils.dart';
import '../../../core/utils/isolate_pool.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../core/utils/nai_api_utils.dart';
import '../../../core/utils/zip_utils.dart';
import '../../models/image/image_params.dart';
import '../../models/image/image_stream_chunk.dart';
import 'nai_image_enhancement_api_service.dart';

part 'nai_image_generation_api_service.g.dart';

// 管道计时开关（false=关闭，true=打开日志）
const bool _enablePipelineTracing = true;

/// NovelAI Image Generation API 服务
/// 处理图像生成相关的 API 调用，包括流式和非流式生成
class NAIImageGenerationApiService {
  final Dio _dio;
  final NAIImageEnhancementApiService _enhancementService;
  final NaiApiEndpointService _endpointService;

  NAIImageGenerationApiService(
    this._dio,
    this._enhancementService,
    this._endpointService,
  );

  /// Match the website's image/request multipart protocol. Binary image parts
  /// avoid base64's upload overhead without changing pixels or prompt metadata.
  Object _requestBody(NAIImageRequestBuildResult result) {
    final source = result.normalizedSourceImageBytes;
    if (source == null) return result.requestData;

    final parameters = Map<String, dynamic>.from(result.requestParameters);
    parameters['image'] = 'image';
    final fields = <String, dynamic>{
      'image': MultipartFile.fromBytes(
        source,
        filename: 'blob',
        contentType: DioMediaType.parse(switch (source) {
          [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, ...] => 'image/png',
          [0xff, 0xd8, 0xff, ...] => 'image/jpeg',
          _ => 'application/octet-stream',
        }),
      ),
    };
    final mask = parameters['mask'];
    if (mask is String && mask.isNotEmpty) {
      fields['mask'] = MultipartFile.fromBytes(
        base64Decode(mask),
        filename: 'blob',
        contentType: DioMediaType.parse('image/png'),
      );
      parameters['mask'] = 'mask';
    }
    // The multipart JSON references named parts for both kinds of reference.
    void attachReferences(String key, String prefix, DioMediaType contentType) {
      final references = parameters[key] as List<String>?;
      if (references == null) return;
      final names = <String>[];
      for (final (index, encoded) in references.indexed) {
        final name = '${prefix}_$index';
        fields[name] = MultipartFile.fromBytes(
          base64Decode(encoded),
          filename: 'blob',
          contentType: contentType,
        );
        names.add(name);
      }
      parameters[key] = names;
    }

    attachReferences(
      'director_reference_images',
      'director_reference',
      DioMediaType.parse('image/png'),
    );
    attachReferences(
      'reference_image_multiple',
      'vibe_reference',
      DioMediaType.parse('application/octet-stream'),
    );
    fields['request'] = MultipartFile.fromString(
      jsonEncode({...result.requestData, 'parameters': parameters}),
      filename: 'blob',
      contentType: DioMediaType.parse('application/json'),
    );
    return FormData.fromMap(fields);
  }

  Future<Response<T>> _postGeneration<T>(
    String endpoint,
    NAIImageRequestBuildResult result,
    CancelToken cancelToken,
    Options options, {
    ProgressCallback? onReceiveProgress,
  }) async {
    final url = _endpointService.imageUrl(endpoint);
    final body = _requestBody(result);
    // The desktop transport retries TCP/TLS before it ever consumes the
    // request stream. Never multiply its dial budget by replaying a POST.
    if (_dio.httpClientAdapter is GenerationHttpAdapter) {
      return _dio.post<T>(
        url,
        data: body,
        options: options,
        cancelToken: cancelToken,
        onReceiveProgress: onReceiveProgress,
      );
    }
    // Compatibility for injected adapters without a connection factory.
    var startedSending = false;
    Future<Response<T>> send(Object data) => _dio.post<T>(
      url,
      data: data,
      options: options,
      cancelToken: cancelToken,
      onSendProgress: (_, _) => startedSending = true,
      onReceiveProgress: onReceiveProgress,
    );

    try {
      return await send(body);
    } on DioException catch (error) {
      final cause = error.error;
      // dart:io reports this EOF while opening the TLS connection. Also check
      // upload progress in case a gateway redirects after receiving the POST.
      if (startedSending ||
          error.response != null ||
          error.type != DioExceptionType.unknown ||
          cause is! HandshakeException ||
          cause.message != 'Connection terminated during handshake') {
        rethrow;
      }
    }

    AppLogger.w('Generation TLS handshake closed; retry in 1s', 'ImgGen');
    final cancelled = await Future.any<DioException?>([
      Future<DioException?>.delayed(const Duration(seconds: 1), () => null),
      cancelToken.whenCancel,
    ]);
    if (cancelled != null) {
      AppLogger.w('Generation TLS retry cancelled', 'ImgGen');
      throw cancelled;
    }

    try {
      // Dio finalizes multipart before opening the connection. Clone only if
      // a second send is needed so the request body can be streamed again.
      final response = await send(body is FormData ? body.clone() : body);
      AppLogger.w('Generation TLS retry received HTTP response', 'ImgGen');
      return response;
    } on DioException catch (error) {
      AppLogger.w(
        'Generation TLS retry ended at ${dioFailureStage(error)}',
        'ImgGen',
      );
      rethrow;
    }
  }

  // ==================== 采样器映射 ====================

  /// 根据模型版本映射采样器
  ///
  /// DDIM 在不同模型版本中有不同的行为：
  /// - V1/V2: 直接使用 ddim
  /// - V3: 需要映射到 ddim_v3
  /// - V4+: 不原生支持 DDIM，回退到 Euler Ancestral
  String _mapSamplerForModel(String sampler, String model) {
    final mapped = NAIImageRequestBuilder.resolveSamplerForModel(
      sampler,
      model,
    );
    if (mapped != sampler) {
      AppLogger.i(
        'Mapped sampler $sampler -> $mapped for model: $model',
        'ImgGen',
      );
    }
    return mapped;
  }

  // ==================== 图像生成 API ====================

  /// 取消令牌
  CancelToken? _currentCancelToken;

  /// 生成图像（统一方法，支持所有模式）
  ///
  /// [params] 图像生成参数
  /// [onProgress] 进度回调
  ///
  /// 返回 (图像列表, Vibe哈希映射)
  /// - 图像列表：生成的图像字节数据
  /// - Vibe哈希映射：key=vibeReferencesV4索引, value=编码哈希
  Future<(List<Uint8List>, Map<int, String>)> generateImage(
    ImageParams params, {
    void Function(int, int)? onProgress,
  }) async {
    final result = await _generateImageArtifacts(
      params,
      onProgress: onProgress,
    );
    return (
      result.$1
          .map((artifact) => artifact.displayImageBytes)
          .toList(growable: false),
      result.$2,
    );
  }

  Future<(List<ImageGenerationArtifact>, Map<int, String>)>
  _generateImageArtifacts(
    ImageParams params, {
    void Function(int, int)? onProgress,
  }) async {
    final effectiveParams = params.constrainedForModel;

    // NovelAI 官方说明 Precise Reference 与 Vibe Transfer 不兼容。
    // 当前策略是保留 Precise Reference，并在请求构建阶段跳过 Vibe Transfer。
    final hasVibes = effectiveParams.hasVibeReferencesV4;
    if (hasVibes && effectiveParams.hasEffectivePreciseReferences) {
      AppLogger.d(
        'Both Vibe Transfer and Precise Reference are enabled; skipping vibe payload in favor of Precise Reference',
        'ImgGen',
      );
    }

    final effectivePreciseRefs =
        effectiveParams.effectivePreciseReferencesForRequest;

    final cancelToken = CancelToken();
    _currentCancelToken = cancelToken;

    try {
      // 0. 采样器版本映射
      final effectiveSampler = _mapSamplerForModel(
        effectiveParams.sampler,
        effectiveParams.model,
      );

      final requestBuildResult = await NAIImageRequestBuilder(
        params: effectiveParams,
        encodeVibe: _enhancementService.encodeVibe,
      ).build(sampler: effectiveSampler);

      final vibeEncodingMap = requestBuildResult.vibeEncodingMap;
      final effectiveNegativePrompt =
          requestBuildResult.effectiveNegativePrompt;
      final requestParameters = requestBuildResult.requestParameters;

      // 打印请求参数以便调试
      AppLogger.d(
        'Request parameters: model=${effectiveParams.model}, isV4=${effectiveParams.isV4Model}, ucPreset=${effectiveParams.ucPreset}',
        'ImgGen',
      );
      AppLogger.d(
        'Effective negative_prompt: $effectiveNegativePrompt',
        'ImgGen',
      );

      // 打印完整请求体（调试用）
      if (effectiveParams.isV4Model) {
        AppLogger.d(
          'V4 use_coords: ${requestParameters['use_coords']}',
          'ImgGen',
        );
        AppLogger.d(
          'V4 legacy_v3_extend: ${requestParameters['legacy_v3_extend']}',
          'ImgGen',
        );
        AppLogger.d(
          'V4 legacy_uc: ${requestParameters['legacy_uc']}',
          'ImgGen',
        );
        AppLogger.d(
          'V4 v4_prompt: ${requestParameters['v4_prompt']}',
          'ImgGen',
        );
        AppLogger.d(
          'V4 v4_negative_prompt: ${requestParameters['v4_negative_prompt']}',
          'ImgGen',
        );
        AppLogger.d(
          'V4 characterPrompts: ${requestParameters['characterPrompts']}',
          'ImgGen',
        );
        // 打印完整请求 JSON 以便与 Python SDK 对比
        AppLogger.d(
          'V4 FULL parameters JSON: ${jsonEncode(requestParameters)}',
          'ImgGen',
        );
      }

      // 3. 根据模式添加额外参数
      final String action = effectiveParams.action.value;

      // 4. 构造请求数据（对齐官网格式）
      final requestData = requestBuildResult.requestData;

      AppLogger.d(
        'Generating image with action: $action, model: ${effectiveParams.model}',
        'ImgGen',
      );

      // ========== 详细调试日志（对比官网格式）==========
      if (effectivePreciseRefs.isNotEmpty) {
        AppLogger.d('=== NON-STREAM CHARACTER REFERENCE DEBUG ===', 'ImgGen');
        AppLogger.d(
          'characterReferences count: ${effectivePreciseRefs.length}',
          'ImgGen',
        );
        AppLogger.d('isV4Model: ${effectiveParams.isV4Model}', 'ImgGen');

        final directorReferenceImages =
            requestParameters['director_reference_images'] as List? ?? const [];
        for (int i = 0; i < effectivePreciseRefs.length; i++) {
          final ref = effectivePreciseRefs[i];
          final encodedImageChars = i < directorReferenceImages.length
              ? (directorReferenceImages[i] as String).length
              : 0;
          AppLogger.d(
            'CharRef[$i] image: ${ref.image.length} bytes -> request base64: $encodedImageChars chars, type: ${ref.type}, strength: ${ref.strength}, fidelity: ${ref.fidelity}',
            'ImgGen',
          );
        }

        AppLogger.d(
          'director_reference_descriptions: ${jsonEncode(requestParameters['director_reference_descriptions'])}',
          'ImgGen',
        );
        AppLogger.d(
          'director_reference_information_extracted: ${requestParameters['director_reference_information_extracted']}',
          'ImgGen',
        );
        AppLogger.d(
          'director_reference_strength_values: ${requestParameters['director_reference_strength_values']}',
          'ImgGen',
        );
        AppLogger.d(
          'director_reference_secondary_strength_values: ${requestParameters['director_reference_secondary_strength_values']}',
          'ImgGen',
        );
        AppLogger.d(
          'normalize_reference_strength_multiple: ${requestParameters['normalize_reference_strength_multiple']}',
          'ImgGen',
        );

        // 打印完整请求 JSON（隐藏 base64 图像数据）
        final debugRequestData = Map<String, dynamic>.from(requestData);
        final debugParams = Map<String, dynamic>.from(
          debugRequestData['parameters'] as Map<String, dynamic>,
        );
        // 隐藏图像 base64 数据
        if (debugParams.containsKey('director_reference_images')) {
          final images = debugParams['director_reference_images'] as List;
          debugParams['director_reference_images'] = images
              .map((img) => '[BASE64_IMAGE_${(img as String).length}_chars]')
              .toList();
        }
        if (debugParams.containsKey('reference_image_multiple')) {
          final images = debugParams['reference_image_multiple'] as List;
          debugParams['reference_image_multiple'] = images
              .map((img) => '[BASE64_IMAGE_${(img as String).length}_chars]')
              .toList();
        }
        if (debugParams.containsKey('image')) {
          debugParams['image'] =
              '[BASE64_IMAGE_${(debugParams['image'] as String).length}_chars]';
        }
        debugRequestData['parameters'] = debugParams;
        AppLogger.d(
          'FULL REQUEST JSON (images hidden): ${jsonEncode(debugRequestData)}',
          'ImgGen',
        );
        AppLogger.d('==========================================', 'ImgGen');
      }

      // 5. 发送请求
      final response = await _postGeneration<Uint8List>(
        ApiConstants.generateImageEndpoint,
        requestBuildResult,
        cancelToken,
        Options(
          responseType: ResponseType.bytes,
          headers: {'Accept': 'application/x-zip-compressed'},
        ),
        onReceiveProgress: onProgress,
      );

      // 6. 解压 ZIP 响应
      final zipBytes = response.data!;
      final artifacts = await _compositeInpaintImages(
        ZipUtils.extractAllImages(zipBytes),
        params,
        requestBuildResult,
      );

      if (artifacts.isEmpty) {
        throw Exception('No images found in response');
      }

      // 返回图像和 Vibe 编码哈希映射
      return (artifacts, vibeEncodingMap);
    } finally {
      if (identical(_currentCancelToken, cancelToken)) {
        _currentCancelToken = null;
      }
    }
  }

  /// 生成图像（可取消版本） - 保持向后兼容
  ///
  /// 注意: 此方法仅返回图像列表，不返回 Vibe 哈希映射
  /// 如需获取 Vibe 哈希，请直接使用 generateImage()
  Future<List<Uint8List>> generateImageCancellable(
    ImageParams params, {
    void Function(int, int)? onProgress,
  }) async {
    final result = await generateImage(params, onProgress: onProgress);
    return result.$1; // 返回图像列表部分
  }

  Future<List<ImageGenerationArtifact>> generateImageArtifactsCancellable(
    ImageParams params, {
    void Function(int, int)? onProgress,
  }) async {
    final result = await _generateImageArtifacts(
      params,
      onProgress: onProgress,
    );
    return result.$1;
  }

  /// 取消当前生成
  void cancelGeneration() {
    final token = _currentCancelToken;
    // WARNING 级：release 文件日志可见，用于排查取消是否命中在途请求
    AppLogger.w(
      'cancelGeneration: hasInFlightToken=${token != null}',
      'ImgGen',
    );
    token?.cancel('User cancelled');
    _currentCancelToken = null;
  }

  // ==================== 流式图像生成 API ====================

  /// 流式生成图像（支持渐进式预览）
  ///
  /// [params] 图像生成参数
  ///
  /// 返回 ImageStreamChunk 流，包含渐进式预览和最终图像
  Stream<ImageStreamChunk> generateImageStream(ImageParams params) {
    final cancelToken = CancelToken();
    _currentCancelToken = cancelToken;

    return _generateImageStreamWithToken(params, cancelToken: cancelToken);
  }

  Stream<ImageStreamChunk> _generateImageStreamWithToken(
    ImageParams params, {
    required CancelToken cancelToken,
  }) async* {
    final pipelineStopwatch = Stopwatch()..start();
    const stageName = 'Inpaint';

    if (_enablePipelineTracing) {
      AppLogger.i('[Pipeline:$stageName] ===== START =====', 'PipelineTrace');
    }

    if (cancelToken.isCancelled) {
      yield ImageStreamChunk.error('Cancelled');
      return;
    }

    final effectiveParams = params.constrainedForModel;

    // NovelAI 官方说明 Precise Reference 与 Vibe Transfer 不兼容。
    // 当前策略是保留 Precise Reference，并在请求构建阶段跳过 Vibe Transfer。
    final hasVibes = effectiveParams.hasVibeReferencesV4;
    if (hasVibes && effectiveParams.hasEffectivePreciseReferences) {
      AppLogger.d(
        'Both Vibe Transfer and Precise Reference are enabled (stream); skipping vibe payload in favor of Precise Reference',
        'ImgGen',
      );
    }

    final effectivePreciseRefs =
        effectiveParams.effectivePreciseReferencesForRequest;

    try {
      if (cancelToken.isCancelled) {
        yield ImageStreamChunk.error('Cancelled');
        return;
      }

      final effectiveSampler = _mapSamplerForModel(
        effectiveParams.sampler,
        effectiveParams.model,
      );
      final buildStopwatch = Stopwatch()..start();
      final requestBuildResult = await NAIImageRequestBuilder(
        params: effectiveParams,
        encodeVibe: _enhancementService.encodeVibe,
      ).build(sampler: effectiveSampler, isStream: true);
      buildStopwatch.stop();
      if (_enablePipelineTracing) {
        AppLogger.i(
          '[Pipeline:$stageName] NAIImageRequestBuilder.build: ${buildStopwatch.elapsedMilliseconds}ms',
          'PipelineTrace',
        );
      }

      final seed = requestBuildResult.seed;
      final effectivePrompt = requestBuildResult.effectivePrompt;
      final effectiveNegativePrompt =
          requestBuildResult.effectiveNegativePrompt;
      final requestParameters = requestBuildResult.requestParameters;

      // 角色参考 (Precise Reference, V4+ 专属)
      if (effectivePreciseRefs.isNotEmpty) {
        AppLogger.d('=== CHARACTER REFERENCE DEBUG (STREAM) ===', 'ImgGen');
        AppLogger.d(
          'characterReferences count: ${effectivePreciseRefs.length}',
          'ImgGen',
        );
        AppLogger.d('isV4Model: ${effectiveParams.isV4Model}', 'ImgGen');

        final directorReferenceImages =
            requestParameters['director_reference_images'] as List? ?? const [];
        for (int i = 0; i < effectivePreciseRefs.length; i++) {
          final ref = effectivePreciseRefs[i];
          final encodedImageChars = i < directorReferenceImages.length
              ? (directorReferenceImages[i] as String).length
              : 0;
          AppLogger.d(
            'CharRef[$i] image: ${ref.image.length} bytes -> request base64: $encodedImageChars chars, type: ${ref.type}, strength: ${ref.strength}, fidelity: ${ref.fidelity}',
            'ImgGen',
          );
        }
      }

      // 构造请求数据（对齐官网格式）
      final requestData = requestBuildResult.requestData;

      // ========== 详细调试日志 ==========
      AppLogger.d('========== STREAM REQUEST DEBUG ==========', 'ImgGen');
      AppLogger.d('input (请求正面提示词): $effectivePrompt', 'ImgGen');
      AppLogger.d('model: ${effectiveParams.model}', 'ImgGen');
      AppLogger.d('action: ${effectiveParams.action.value}', 'ImgGen');
      AppLogger.d('seed: $seed', 'ImgGen');
      AppLogger.d('steps: ${effectiveParams.steps}', 'ImgGen');
      AppLogger.d('ucPreset: ${effectiveParams.ucPreset}', 'ImgGen');
      AppLogger.d('negative_prompt: $effectiveNegativePrompt', 'ImgGen');
      // 角色参考调试
      if (effectivePreciseRefs.isNotEmpty) {
        AppLogger.d('=== CHARACTER REFERENCE DEBUG ===', 'ImgGen');
        AppLogger.d(
          'characterReferences count: ${effectivePreciseRefs.length}',
          'ImgGen',
        );
        AppLogger.d(
          'director_reference_descriptions: ${jsonEncode(requestParameters['director_reference_descriptions'])}',
          'ImgGen',
        );
        AppLogger.d(
          'director_reference_information_extracted: ${requestParameters['director_reference_information_extracted']}',
          'ImgGen',
        );
        AppLogger.d(
          'director_reference_strength_values: ${requestParameters['director_reference_strength_values']}',
          'ImgGen',
        );
        AppLogger.d(
          'director_reference_secondary_strength_values: ${requestParameters['director_reference_secondary_strength_values']}',
          'ImgGen',
        );
        AppLogger.d(
          'normalize_reference_strength_multiple: ${requestParameters['normalize_reference_strength_multiple']}',
          'ImgGen',
        );
      }
      if (effectiveParams.isV4Model) {
        AppLogger.d(
          'v4_prompt: ${jsonEncode(requestParameters['v4_prompt'])}',
          'ImgGen',
        );
        AppLogger.d(
          'v4_negative_prompt: ${jsonEncode(requestParameters['v4_negative_prompt'])}',
          'ImgGen',
        );
      }
      // 打印完整请求 JSON（隐藏 base64 图像数据）
      final debugRequestData = Map<String, dynamic>.from(requestData);
      final debugParams = Map<String, dynamic>.from(
        debugRequestData['parameters'] as Map<String, dynamic>,
      );
      // 隐藏图像 base64 数据
      if (debugParams.containsKey('director_reference_images')) {
        final images = debugParams['director_reference_images'] as List;
        debugParams['director_reference_images'] = images
            .map((img) => '[BASE64_IMAGE_${(img as String).length}_chars]')
            .toList();
      }
      if (debugParams.containsKey('reference_image_multiple')) {
        final images = debugParams['reference_image_multiple'] as List;
        debugParams['reference_image_multiple'] = images
            .map((img) => '[BASE64_IMAGE_${(img as String).length}_chars]')
            .toList();
      }
      if (debugParams.containsKey('image')) {
        debugParams['image'] =
            '[BASE64_IMAGE_${(debugParams['image'] as String).length}_chars]';
      }
      debugRequestData['parameters'] = debugParams;
      AppLogger.d(
        'FULL REQUEST JSON (images hidden): ${jsonEncode(debugRequestData)}',
        'ImgGen',
      );
      AppLogger.d('==========================================', 'ImgGen');

      // 3. 发送流式请求
      final networkStopwatch = Stopwatch()..start();
      final requestSentStopwatch = Stopwatch();
      if (_enablePipelineTracing) {
        AppLogger.i(
          '[Pipeline:$stageName] Network request sending... (build_elapsed: ${buildStopwatch.elapsedMilliseconds}ms)',
          'PipelineTrace',
        );
      }

      final response = await _postGeneration<ResponseBody>(
        ApiConstants.generateImageStreamEndpoint,
        requestBuildResult,
        cancelToken,
        Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'application/x-msgpack'},
        ),
      );
      networkStopwatch.stop();
      requestSentStopwatch.start(); // 开始计时"等待服务器"
      if (_enablePipelineTracing) {
        AppLogger.i(
          '[Pipeline:$stageName] Request sent, headers received: ${networkStopwatch.elapsedMilliseconds}ms',
          'PipelineTrace',
        );
      }

      // 4. 解析 MessagePack 流
      // NovelAI 流式格式：[4字节长度前缀(big-endian)] + [MessagePack数据]
      final responseStream = response.data!.stream;
      bool firstPreviewLogged = false;
      final firstPreviewStopwatch = Stopwatch()..start();
      final serverLatencyStopwatch = Stopwatch(); // 测量从请求到第一数据的延迟
      final buffer = _StreamByteBuffer();
      bool isZipFallback = false;
      int messageCount = 0;
      final latestPreviews = <int, Uint8List>{};
      final completedSamples = <int>{};
      var invalidSample = false;
      final expectedSamples = effectiveParams.nSamples <= 0
          ? 1
          : effectiveParams.nSamples;
      final int totalSteps = effectiveParams.steps;

      await for (final chunk in responseStream) {
        if (cancelToken.isCancelled) {
          buffer.clear();
          yield ImageStreamChunk.error('Cancelled');
          return;
        }

        // 首次收到数据块时记录服务器延迟
        if (!serverLatencyStopwatch.isRunning) {
          serverLatencyStopwatch.start();
          if (_enablePipelineTracing) {
            AppLogger.i(
              '[Pipeline:$stageName] First data chunk received: ${requestSentStopwatch.elapsedMilliseconds}ms (server latency)',
              'PipelineTrace',
            );
          }
        }

        buffer.add(chunk);

        // 若响应首部为 ZIP 文件头 ("PK")，直接缓冲原始字节块，待流结束后逐条解包。
        if (!isZipFallback &&
            messageCount == 0 &&
            buffer.startsWithZipHeader()) {
          isZipFallback = true;
          continue;
        }
        if (isZipFallback) {
          continue;
        }

        // 尝试解析完整的消息（带长度前缀）
        while (true) {
          final msgBytes = buffer.takeFramedMessage();
          if (msgBytes == null) {
            // 数据不完整，等待更多数据
            break;
          }

          try {
            final decoded = msgpack.deserialize(msgBytes);
            messageCount++;

            if (decoded is Map) {
              // 转换 key 为字符串（msgpack 可能返回动态类型）
              final Map<String, dynamic> msg = {};
              decoded.forEach((key, value) {
                msg[key.toString()] = value;
              });

              // NovelAI 流式消息格式:
              // {event_type, samp_ix, step_ix, gen_id, sigma, image}
              final eventType = msg['event_type']?.toString();
              final sample = msg['samp_ix'];
              final sampleIndex = sample is int
                  ? sample
                  : sample == null
                  ? 0
                  : int.tryParse(sample.toString()) ?? -1;
              final stepIx = _optionalInt(msg['step_ix']);
              final imageData = msg['image'];

              if (eventType == 'error' || msg.containsKey('error')) {
                final errorMessage =
                    msg['message'] ??
                    msg['error'] ??
                    'Stream generation failed';
                AppLogger.e('Stream error: $errorMessage', 'Stream');
                yield ImageStreamChunk.failed(
                  GenerationFailure.stream(
                    errorMessage.toString(),
                    statusCode: _optionalInt(msg['status_code']),
                  ),
                );
                return;
              }

              // A bogus slot must never count towards completeness or replace
              // an earlier valid final. Still drain the stream for valid peers.
              if (sampleIndex < 0 ||
                  sampleIndex >= expectedSamples ||
                  (eventType == 'final' &&
                      completedSamples.contains(sampleIndex))) {
                invalidSample = true;
                continue;
              }
              // 提取图像数据
              Uint8List? imageBytes;
              if (imageData is Uint8List) {
                imageBytes = imageData;
              } else if (imageData is List<int>) {
                imageBytes = Uint8List.fromList(imageData);
              } else if (imageData is String && imageData.isNotEmpty) {
                try {
                  imageBytes = Uint8List.fromList(base64Decode(imageData));
                } catch (e) {
                  AppLogger.w(
                    'Failed to decode base64 image data: $e',
                    'Stream',
                  );
                }
              }

              if (imageBytes != null && imageBytes.isNotEmpty) {
                if (eventType == 'final') {
                  final compositeStopwatch = Stopwatch()..start();
                  if (_enablePipelineTracing) {
                    AppLogger.i(
                      '[Pipeline:$stageName] Starting composite for final image, total_elapsed: ${pipelineStopwatch.elapsedMilliseconds}ms',
                      'PipelineTrace',
                    );
                  }

                  final compositedImage = await _compositeInpaintImage(
                    imageBytes,
                    params,
                    requestBuildResult,
                  );
                  compositeStopwatch.stop();

                  completedSamples.add(sampleIndex);
                  if (_enablePipelineTracing) {
                    AppLogger.i(
                      '[Pipeline:$stageName] Composite complete: ${compositeStopwatch.elapsedMilliseconds}ms (sample $sampleIndex)',
                      'PipelineTrace',
                    );
                    AppLogger.i(
                      '[Pipeline:$stageName] ===== SUMMARY ===== build:${buildStopwatch.elapsedMilliseconds}ms network:${networkStopwatch.elapsedMilliseconds}ms server_wait:${requestSentStopwatch.elapsedMilliseconds}ms preview_to_final:${firstPreviewStopwatch.elapsedMilliseconds - serverLatencyStopwatch.elapsedMilliseconds}ms composite:${compositeStopwatch.elapsedMilliseconds}ms TOTAL:${pipelineStopwatch.elapsedMilliseconds}ms',
                      'PipelineTrace',
                    );
                  }
                  AppLogger.d(
                    'Stream final: sample $sampleIndex, ${imageBytes.length} bytes',
                    'Stream',
                  );
                  yield ImageStreamChunk.complete(
                    compositedImage.displayImageBytes,
                    sampleIndex: sampleIndex,
                    vibeEncodings: requestBuildResult.vibeEncodingMap,
                  );
                  continue;
                }

                if (eventType == null ||
                    eventType.isEmpty ||
                    eventType == 'intermediate') {
                  if (!firstPreviewLogged) {
                    firstPreviewLogged = true;
                    serverLatencyStopwatch.stop();
                    if (_enablePipelineTracing) {
                      AppLogger.i(
                        '[Pipeline:$stageName] First preview arrived: ${firstPreviewStopwatch.elapsedMilliseconds}ms (server_latency: ${serverLatencyStopwatch.elapsedMilliseconds}ms)',
                        'PipelineTrace',
                      );
                    }
                  }

                  final inpaintPreviewPlacement = _inpaintPreviewPlacement(
                    params,
                    requestBuildResult,
                  );
                  latestPreviews[sampleIndex] = imageBytes;
                  final currentStep = (stepIx ?? messageCount) + 1;
                  final progress = currentStep / totalSteps;
                  AppLogger.d(
                    'Stream preview: sample $sampleIndex, step $currentStep/$totalSteps, ${imageBytes.length} bytes',
                    'Stream',
                  );
                  yield ImageStreamChunk.progress(
                    progress: progress.clamp(0.0, 0.99),
                    sampleIndex: sampleIndex,
                    currentStep: currentStep,
                    totalSteps: totalSteps,
                    previewImage: imageBytes,
                    inpaintPreviewPlacement: inpaintPreviewPlacement,
                  );
                } else {
                  AppLogger.d(
                    'Ignoring stream image for event_type=$eventType',
                    'Stream',
                  );
                }
              }
            }
          } catch (e) {
            AppLogger.w('Stream msg parse error: $e', 'Stream');
          }
        }
      }

      // 流结束后检查最终数据
      if (_enablePipelineTracing) {
        AppLogger.i(
          '[Pipeline:$stageName] Stream ended, build:${buildStopwatch.elapsedMilliseconds}ms server_wait:${requestSentStopwatch.elapsedMilliseconds}ms total:${pipelineStopwatch.elapsedMilliseconds}ms',
          'PipelineTrace',
        );
      }
      AppLogger.d(
        'Stream ended, buffer remaining: ${buffer.length} bytes, messages: $messageCount, completed_samples: ${completedSamples.length}/$expectedSamples',
        'Stream',
      );

      if (cancelToken.isCancelled) {
        buffer.clear();
        yield ImageStreamChunk.error('Cancelled');
        return;
      }

      // 流结束但没有收到完成消息，尝试从 buffer 解析最终结果
      if (buffer.isNotEmpty) {
        final bytes = buffer.takeRemainingBytes();
        try {
          // 检查是否为 ZIP 格式（非流式回退）
          final looksLikeZip =
              isZipFallback ||
              (messageCount == 0 &&
                  bytes.length >= 2 &&
                  bytes[0] == 0x50 &&
                  bytes[1] == 0x4B);
          if (looksLikeZip) {
            AppLogger.d(
              'Stream fallback: parsing as ZIP (${bytes.length} bytes)',
              'Stream',
            );
            final batch = ZipUtils.openImageBatch(bytes);
            var deliveredCount = 0;
            var corruptedCount = 0;
            String? firstEntryError;
            try {
              if (batch.archiveError != null) {
                AppLogger.e(
                  'Stream ZIP fallback failed to decode archive: ${batch.archiveError}',
                  'Stream',
                );
                yield ImageStreamChunk.failed(
                  GenerationArchiveFailure(currentL10n.gen_archiveUnreadable),
                );
                return;
              }

              final totalEntries = batch.totalImageEntries;
              for (var i = 0; i < totalEntries; i++) {
                if (cancelToken.isCancelled) {
                  yield ImageStreamChunk.error('Cancelled');
                  return;
                }

                final entry = batch.readEntry(i);
                if (!entry.isValid) {
                  corruptedCount++;
                  firstEntryError ??= '${entry.name}: ${entry.error}';
                  AppLogger.w(
                    'Stream ZIP fallback skipped corrupt entry ${entry.name} (slot ${entry.slotIndex}): ${entry.error}',
                    'Stream',
                  );
                  continue;
                }

                final compositeStopwatch = Stopwatch()..start();
                late final ImageGenerationArtifact compositedImage;
                try {
                  compositedImage = await _compositeInpaintImage(
                    entry.data!,
                    params,
                    requestBuildResult,
                  );
                } catch (e) {
                  if (cancelToken.isCancelled) {
                    yield ImageStreamChunk.error('Cancelled');
                    return;
                  }
                  corruptedCount++;
                  firstEntryError ??= '${entry.name}: $e';
                  AppLogger.w(
                    'Stream ZIP fallback failed to composite entry ${entry.name} (slot ${entry.slotIndex}): $e',
                    'Stream',
                  );
                  continue;
                }
                compositeStopwatch.stop();

                if (cancelToken.isCancelled) {
                  yield ImageStreamChunk.error('Cancelled');
                  return;
                }

                completedSamples.add(entry.slotIndex);
                deliveredCount++;
                if (_enablePipelineTracing) {
                  AppLogger.i(
                    '[Pipeline:$stageName] ZIP fallback composite: ${compositeStopwatch.elapsedMilliseconds}ms (sample ${entry.slotIndex}, $deliveredCount/$expectedSamples) TOTAL:${pipelineStopwatch.elapsedMilliseconds}ms',
                    'PipelineTrace',
                  );
                }
                yield ImageStreamChunk.complete(
                  compositedImage.displayImageBytes,
                  sampleIndex: entry.slotIndex,
                  vibeEncodings: requestBuildResult.vibeEncodingMap,
                );
              }
            } finally {
              batch.close();
            }

            if (deliveredCount > expectedSamples) {
              AppLogger.w(
                'Stream ZIP fallback returned more images than expected '
                    '($deliveredCount/$expectedSamples)',
                'Stream',
              );
            }

            if (corruptedCount > 0 ||
                deliveredCount == 0 ||
                deliveredCount < expectedSamples) {
              final detail = corruptedCount > 0
                  ? 'ZIP response contained $corruptedCount corrupted image '
                        'entry(ies) ($deliveredCount/$expectedSamples valid)'
                        '${firstEntryError == null ? '' : ': $firstEntryError'}'
                  : 'ZIP response returned $deliveredCount/$expectedSamples '
                        'image(s)';
              AppLogger.w('Stream ZIP fallback incomplete: $detail', 'Stream');
              yield ImageStreamChunk.failed(
                GenerationArchiveFailure(
                  '$deliveredCount/$expectedSamples · ${currentL10n.gen_archiveIncomplete}',
                ),
              );
            }
            return;
          }

          // 尝试作为带长度前缀的 MessagePack 解析
          if (bytes.length >= 4) {
            final msgLength =
                (bytes[0] << 24) |
                (bytes[1] << 16) |
                (bytes[2] << 8) |
                bytes[3];
            if (bytes.length >= 4 + msgLength) {
              final msgBytes = bytes.sublist(4, 4 + msgLength);
              final decoded = msgpack.deserialize(msgBytes);
              if (decoded is Map) {
                final Map<String, dynamic> msg = {};
                decoded.forEach((key, value) {
                  msg[key.toString()] = value;
                });
                if (msg.containsKey('data')) {
                  final data = msg['data'];
                  final compositeStopwatch = Stopwatch()..start();
                  final compositedImage = await _compositeInpaintImage(
                    data is Uint8List
                        ? data
                        : data is List<int>
                        ? Uint8List.fromList(data)
                        : data is String
                        ? Uint8List.fromList(base64Decode(data))
                        : Uint8List(0),
                    params,
                    requestBuildResult,
                  );
                  compositeStopwatch.stop();
                  if (_enablePipelineTracing) {
                    AppLogger.i(
                      '[Pipeline:$stageName] Fallback msgpack composite: ${compositeStopwatch.elapsedMilliseconds}ms TOTAL:${pipelineStopwatch.elapsedMilliseconds}ms',
                      'PipelineTrace',
                    );
                  }
                  yield ImageStreamChunk.complete(
                    compositedImage.displayImageBytes,
                    vibeEncodings: requestBuildResult.vibeEncodingMap,
                  );
                  return;
                }
              }
            }
          }

          yield ImageStreamChunk.failed(GenerationFailure.missingImages);
        } catch (e) {
          AppLogger.e('Failed to parse final stream data: $e', 'Stream');
          yield ImageStreamChunk.error('Failed to parse response');
        }
      } else if (invalidSample) {
        yield ImageStreamChunk.failed(
          GenerationArchiveFailure(currentL10n.gen_archiveIncomplete),
        );
      } else if (completedSamples.length < expectedSamples) {
        AppLogger.w(
          'Stream ended without final image for all samples '
              '(${completedSamples.length}/$expectedSamples); '
              'previews=${latestPreviews.length}',
          'Stream',
        );
        yield ImageStreamChunk.failed(GenerationFailure.missingImages);
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        yield ImageStreamChunk.error('Cancelled');
      } else {
        String errorMsg;
        // 尝试读取流式响应的错误内容
        if (e.response?.data is ResponseBody) {
          try {
            final responseBody = e.response!.data as ResponseBody;
            final chunks = <int>[];
            await for (final chunk in responseBody.stream) {
              chunks.addAll(chunk);
            }
            errorMsg = NAIApiUtils.formatDioError(
              e.copyWith(
                response: Response<dynamic>(
                  requestOptions: e.requestOptions,
                  statusCode: e.response?.statusCode,
                  statusMessage: e.response?.statusMessage,
                  data: Uint8List.fromList(chunks),
                ),
              ),
            );
          } catch (readError) {
            AppLogger.e('Failed to read error response: $readError', 'ImgGen');
            errorMsg = NAIApiUtils.formatDioError(e);
          }
        } else {
          errorMsg = NAIApiUtils.formatDioError(e);
        }
        AppLogger.e('Stream generation failed: $errorMsg', 'ImgGen');
        yield ImageStreamChunk.failed(
          GenerationFailure.from(e, message: errorMsg),
        );
      }
    } catch (e) {
      AppLogger.e('Stream generation failed: $e', 'ImgGen');
      yield ImageStreamChunk.failed(GenerationFailure.from(e));
    } finally {
      if (identical(_currentCancelToken, cancelToken)) {
        _currentCancelToken = null;
      }
    }
  }

  InpaintStreamPreviewPlacement? _inpaintPreviewPlacement(
    ImageParams params,
    NAIImageRequestBuildResult requestBuildResult,
  ) {
    if (params.action != ImageGenerationAction.infill ||
        (params.isOutpaint && params.inpaintFocusRegion == null)) {
      return null;
    }

    final compositeMaskBytes =
        requestBuildResult.inpaintMaskArtifacts?.compositeMaskBytes;
    if (compositeMaskBytes == null) {
      return null;
    }

    final normalizedSource =
        requestBuildResult.fullInpaintSourceImageBytes ??
        requestBuildResult.normalizedSourceImageBytes;
    if (normalizedSource == null) {
      return null;
    }
    final (width, height) = params.inpaintCanvasSize;
    final focus = requestBuildResult.inpaintFocusRegion;
    return InpaintStreamPreviewPlacement(
      sourceImage: normalizedSource,
      maskImage: compositeMaskBytes,
      xPercent: (focus?.x ?? 0) / width,
      yPercent: (focus?.y ?? 0) / height,
      widthPercent: (focus?.width ?? width) / width,
      heightPercent: (focus?.height ?? height) / height,
    );
  }

  Future<List<ImageGenerationArtifact>> _compositeInpaintImages(
    List<Uint8List> images,
    ImageParams params,
    NAIImageRequestBuildResult requestBuildResult,
  ) {
    // Future.wait 保持顺序；并发由 ComputeGate 统一背压。
    return Future.wait(
      images.map(
        (imageBytes) =>
            _compositeInpaintImage(imageBytes, params, requestBuildResult),
      ),
    );
  }

  /// 收尾贴回合成。重活（mask 构建 + 整图混合 + PNG 编码）在后台
  /// isolate 完成；闭包只捕获原始字节与数值，避免捕获 Freezed 对象
  /// （Windows 上 Isolate.run 与 Freezed 存在序列化兼容性问题）。
  Future<ImageGenerationArtifact> _compositeInpaintImage(
    Uint8List imageBytes,
    ImageParams params,
    NAIImageRequestBuildResult requestBuildResult,
  ) {
    final maskArtifacts = requestBuildResult.inpaintMaskArtifacts;
    if (params.isOutpaint && requestBuildResult.inpaintFocusRegion == null) {
      return Future.value(
        ImageGenerationArtifact(displayImageBytes: imageBytes),
      );
    }
    final sourceImage =
        requestBuildResult.fullInpaintSourceImageBytes ??
        requestBuildResult.normalizedSourceImageBytes;
    final focusRegion = requestBuildResult.inpaintFocusRegion;
    if (params.action != ImageGenerationAction.infill ||
        sourceImage == null ||
        maskArtifacts == null) {
      return Future.value(
        ImageGenerationArtifact(displayImageBytes: imageBytes),
      );
    }

    return ComputeGate().runIsolate(() {
      return InpaintMaskUtils.composeGeneratedImageArtifact(
        normalizedSourceImage: sourceImage,
        compositeMaskImage: maskArtifacts.compositeMaskBytes,
        generatedImage: imageBytes,
        focusRegion: focusRegion,
      );
    });
  }

  int? _optionalInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }
}

/// A received archive or stream has damaged image slots. Replaying could bill
/// twice, even when none of its image entries were usable.
class GenerationArchiveFailure extends GenerationFailure {
  const GenerationArchiveFailure(super.message);
}

/// 流式响应紧凑字节缓冲区，避免 `List<int>` 的 8 倍内存开销与频繁头部搬移。
class _StreamByteBuffer {
  static final Uint8List _emptyBytes = Uint8List(0);

  final BytesBuilder _pending = BytesBuilder(copy: false);
  Uint8List _head = _emptyBytes;
  int _offset = 0;

  int get length => (_head.length - _offset) + _pending.length;

  bool get isNotEmpty => length > 0;

  void add(List<int> chunk) {
    if (chunk.isEmpty) return;
    _pending.add(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
  }

  void _materializeIfNeeded(int count) {
    final availableInHead = _head.length - _offset;
    if (availableInHead >= count || _pending.isEmpty) return;
    final pendingBytes = _pending.takeBytes();
    if (availableInHead == 0) {
      _head = pendingBytes;
      _offset = 0;
      return;
    }
    final merged = Uint8List(availableInHead + pendingBytes.length);
    merged.setRange(0, availableInHead, _head, _offset);
    merged.setRange(availableInHead, merged.length, pendingBytes);
    _head = merged;
    _offset = 0;
  }

  bool startsWithZipHeader() {
    if (length < 2) return false;
    _materializeIfNeeded(2);
    return _head[_offset] == 0x50 && _head[_offset + 1] == 0x4B;
  }

  Uint8List? takeFramedMessage() {
    if (length < 4) return null;
    _materializeIfNeeded(4);
    final msgLength = ByteData.sublistView(
      _head,
      _offset,
      _offset + 4,
    ).getUint32(0);
    if (length < 4 + msgLength) return null;
    _materializeIfNeeded(4 + msgLength);
    final payload = Uint8List.sublistView(
      _head,
      _offset + 4,
      _offset + 4 + msgLength,
    );
    _offset += 4 + msgLength;
    if (_offset >= _head.length) {
      _head = _emptyBytes;
      _offset = 0;
    }
    return payload;
  }

  Uint8List takeRemainingBytes() {
    if (_pending.isNotEmpty) {
      final pendingBytes = _pending.takeBytes();
      final availableInHead = _head.length - _offset;
      if (availableInHead == 0) {
        _head = _emptyBytes;
        _offset = 0;
        return pendingBytes;
      }
      final merged = Uint8List(availableInHead + pendingBytes.length);
      merged.setRange(0, availableInHead, _head, _offset);
      merged.setRange(availableInHead, merged.length, pendingBytes);
      _head = _emptyBytes;
      _offset = 0;
      return merged;
    }
    final availableInHead = _head.length - _offset;
    if (availableInHead == 0) return _emptyBytes;
    final result = _offset == 0
        ? _head
        : Uint8List.fromList(Uint8List.sublistView(_head, _offset));
    _head = _emptyBytes;
    _offset = 0;
    return result;
  }

  void clear() {
    _pending.clear();
    _head = _emptyBytes;
    _offset = 0;
  }
}

/// NAIImageGenerationApiService Provider
///
/// keepAlive：服务持有进行中请求的 `_currentCancelToken`，
/// cancelGeneration() 必须命中发起请求的同一实例，否则取消落空。
@Riverpod(keepAlive: true)
NAIImageGenerationApiService naiImageGenerationApiService(Ref ref) {
  // 生成请求必须可中断（释放 NAI 并发额度），使用 HTTP/1.1 专用客户端
  final dio = ref.watch(imageGenerationDioClientProvider);
  final enhancementService = ref.watch(naiImageEnhancementApiServiceProvider);
  final endpointService = ref.watch(naiApiEndpointServiceProvider);
  return NAIImageGenerationApiService(dio, enhancementService, endpointService);
}
