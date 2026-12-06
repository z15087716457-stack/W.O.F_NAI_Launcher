import 'dart:async';
import 'dart:typed_data';

import '../../../core/krita/krita_bridge_models.dart';
import '../../../core/models/image_generation_artifact.dart';
import '../../../core/utils/app_logger.dart';
import '../../../data/models/image/image_params.dart';
import '../../../core/krita/bridge_draft_guard.dart';
import '../../../data/models/image/image_stream_chunk.dart';

typedef KritaBridgeBaseParamsReader = ImageParams Function();
typedef KritaBridgeParamsPreparer =
    ImageParams Function(ImageParams params, Map<String, dynamic> overrides);
typedef KritaBridgePromptSnapshot = ({String prompt, String negativePrompt});
typedef KritaBridgePromptSnapshotReader =
    KritaBridgePromptSnapshot Function(ImageParams params);
typedef KritaBridgeBusyReader = bool Function();
typedef KritaBridgeSender = void Function(Map<String, dynamic> message);
typedef KritaBridgeStreamGenerator =
    Stream<ImageStreamChunk> Function(KritaBridgeGenerateRequest request);
typedef KritaBridgeFallbackGenerator =
    Future<List<ImageGenerationArtifact>> Function(
      KritaBridgeGenerateRequest request,
    );
typedef KritaBridgeExternalImageRegistrar =
    Future<String?> Function(
      Uint8List image, {
      required ImageParams params,
      bool? addToDisplay,
    });
typedef KritaBridgeCancelGeneration = void Function();
typedef KritaBridgeClock = DateTime Function();

typedef KritaBridgeActiveRequestReporter = void Function(String? requestId);

/// AI 接管扩展：将 set_params 载荷写入 UI 参数状态，返回已应用的键列表。
typedef KritaBridgeParamsWriter =
    FutureOr<List<String>> Function(Map<String, dynamic> payload);

/// AI 接管扩展：读取种子锁状态（锁在 storage 而非 ImageParams）。
typedef KritaBridgeSeedLockReader = bool Function();

/// AI 接管扩展：读取 UI 角色框系统全量状态（get_params 回读用）。
typedef KritaBridgeCharactersReader = List<Map<String, dynamic>> Function();

/// AI 接管扩展：读取提示词 token 用量（与 UI 计数器同源，异步）。
typedef KritaBridgeTokensReader = Future<Map<String, dynamic>> Function();

abstract class KritaBridgeMessageService {
  Future<void> handle(KritaBridgeMessage message);

  void handleClientDisconnected();

  void setActiveRequestReporter(KritaBridgeActiveRequestReporter reporter) {}
}

class KritaBridgeGenerateRequest {
  const KritaBridgeGenerateRequest({required this.id, required this.params});

  final String id;
  final ImageParams params;
}

class KritaBridgeService implements KritaBridgeMessageService {
  KritaBridgeService({
    required KritaBridgeBaseParamsReader readBaseParams,
    required KritaBridgeSender send,
    required KritaBridgeBusyReader isUiGenerating,
    required KritaBridgeStreamGenerator generateStream,
    required KritaBridgeFallbackGenerator generateFallback,
    required KritaBridgeExternalImageRegistrar registerExternalImage,
    required KritaBridgeCancelGeneration cancelGeneration,
    void Function()? onGenerationEnqueued,
    KritaBridgeParamsPreparer? prepareParams,
    KritaBridgeParamsWriter? writeParams,
    KritaBridgeSeedLockReader? readSeedLock,
    KritaBridgeCharactersReader? readCharacters,
    KritaBridgeTokensReader? readTokens,
    KritaBridgePromptSnapshotReader? readPromptSnapshot,
    bool Function()? isAgentRequest,
    BridgeDraftSnapshot Function()? readDraft,
    Future<String> Function(BridgeDraftSnapshot)? backupDraft,
    Map<String, dynamic> Function(ImageParams)? readBilling,
    String Function()? requesterName,
    String? Function()? readAccountIdentity,
    bool Function()? isRequestAlive,
    void Function(String version)? acknowledgeDraft,
    KritaBridgeClock? clock,
    Duration failureCooldown = const Duration(seconds: 2),
  }) : _readBaseParams = readBaseParams,
       _readPromptSnapshot =
           readPromptSnapshot ??
           ((params) =>
               (prompt: params.prompt, negativePrompt: params.negativePrompt)),
       _send = send,
       _isUiGenerating = isUiGenerating,
       _cancelGeneration = cancelGeneration,
       _writeParams = writeParams,
       _readSeedLock = readSeedLock,
       _readCharacters = readCharacters,
       _readTokens = readTokens,
       _isAgentRequest = isAgentRequest ?? (() => false),
       _readDraft = readDraft,
       _backupDraft = backupDraft,
       _readBilling = readBilling,
       _isRequestAlive = isRequestAlive ?? (() => true),
       _acknowledgeDraft = acknowledgeDraft;

  final KritaBridgeBaseParamsReader _readBaseParams;
  final KritaBridgePromptSnapshotReader _readPromptSnapshot;
  final KritaBridgeSender _send;
  final KritaBridgeBusyReader _isUiGenerating;
  final KritaBridgeCancelGeneration _cancelGeneration;
  final KritaBridgeParamsWriter? _writeParams;
  final KritaBridgeSeedLockReader? _readSeedLock;
  final KritaBridgeCharactersReader? _readCharacters;
  final KritaBridgeTokensReader? _readTokens;
  final bool Function() _isAgentRequest;
  final BridgeDraftSnapshot Function()? _readDraft;
  final Future<String> Function(BridgeDraftSnapshot)? _backupDraft;
  final Map<String, dynamic> Function(ImageParams)? _readBilling;
  final bool Function() _isRequestAlive;
  final void Function(String version)? _acknowledgeDraft;

  final bool _isBridgeGenerating = false;
  String? _activeRequestId;
  static const String _logTag = 'KritaBridge';

  bool get isBridgeGenerating => _isBridgeGenerating;

  @override
  void setActiveRequestReporter(KritaBridgeActiveRequestReporter reporter) {}

  @override
  void handleClientDisconnected() {
    if (!_isBridgeGenerating) {
      return;
    }

    _cancelGeneration();
    AppLogger.w(
      'Krita client disconnected during request $_activeRequestId; cancelled',
      _logTag,
    );
  }

  @override
  Future<void> handle(KritaBridgeMessage message) async {
    switch (message) {
      case KritaGetParamsMessage():
        await _sendParams(message);
      case KritaCancelMessage():
        _cancel(message);
      case KritaImg2ImgMessage():
        _sendError(
          message.id,
          KritaBridgeErrorCode.invalidRequest,
          'Automated external generation is disabled; update the draft via set_params and generate manually in Studio.',
        );
      case KritaInpaintMessage():
        _sendError(
          message.id,
          KritaBridgeErrorCode.invalidRequest,
          'Automated external generation is disabled; update the draft via set_params and generate manually in Studio.',
        );
      case KritaSetParamsMessage():
        await _setParams(message);
      case KritaGenerateMessage():
        _sendError(
          message.id,
          KritaBridgeErrorCode.invalidRequest,
          'Automated external generation is disabled; update the draft via set_params and generate manually in Studio.',
        );
      case KritaPingMessage():
        break;
      case KritaQuoteMessage():
        _sendError(
          message.id,
          KritaBridgeErrorCode.invalidRequest,
          'Automated external generation is disabled; update the draft via set_params and generate manually in Studio.',
        );
    }
  }

  Future<void> _setParams(KritaSetParamsMessage message) async {
    if (_isUiGenerating() || _isBridgeGenerating) {
      _sendError(
        message.id,
        KritaBridgeErrorCode.busy,
        'Launcher is already generating.',
      );
      return;
    }
    final writer = _writeParams;
    if (writer == null) {
      _sendError(
        message.id,
        KritaBridgeErrorCode.unsupportedMessage,
        'set_params is not supported by this build.',
      );
      return;
    }
    try {
      final patch = Map<String, dynamic>.from(message.payload)
        ..remove('_expected');
      validateBridgePatch(patch);
      String? backupPath;
      final expected = message.payload['_expected'];
      if (_isAgentRequest()) {
        final snapshot = _readDraft?.call();
        if (snapshot == null ||
            _backupDraft == null ||
            expected is! Map<String, dynamic>) {
          _sendError(
            message.id,
            KritaBridgeErrorCode.invalidRequest,
            'Read a draft snapshot and provide its field_versions before writing.',
          );
          return;
        }
        if (!snapshot.matches(patch, expected)) {
          _sendError(
            message.id,
            KritaBridgeErrorCode.conflict,
            'The edited fields have changed. Read the current draft again.',
          );
          return;
        }
        backupPath = await _backupDraft(snapshot);
        if (!_isRequestAlive()) return;
        if (!_readDraft!().matches(patch, expected)) {
          _sendError(
            message.id,
            KritaBridgeErrorCode.conflict,
            'The draft changed during backup. No fields were written.',
          );
          return;
        }
        if (_isUiGenerating()) {
          _sendError(
            message.id,
            KritaBridgeErrorCode.busy,
            'Launcher started generating. No fields were written.',
          );
          return;
        }
      }
      final result = writer(patch);
      // The production writer commits synchronously. Freeze its version before
      // awaiting, so a user edit in the next microtask is never acknowledged.
      // Async third-party writers have no reliable commit boundary here.
      final committedVersion = result is Future<List<String>>
          ? null
          : _readDraft?.call().acknowledgementVersion;
      final applied = await result;
      _acknowledge(committedVersion);
      _send({
        'type': 'params_set',
        'id': message.id,
        'applied': applied,
        if (backupPath != null) 'backup_path': backupPath,
      });
      AppLogger.i(
        'Applied set_params (${applied.length} keys): ${message.id}',
        _logTag,
      );
    } catch (error) {
      _sendError(
        message.id,
        KritaBridgeErrorCode.invalidRequest,
        'set_params failed: $error',
      );
    }
  }

  Future<void> _sendParams(KritaGetParamsMessage message) async {
    final tokens = _readTokens == null ? null : await _readTokens.call();
    final params = _readBaseParams().constrainedForModel;
    final promptSnapshot = _readPromptSnapshot(params);
    // 用局部变量 + collection-if 表达「值为 null 则整条省略」。
    // 等价写法 `'k': ?expr` 是 Dart 3.9 的 null-aware element，
    // build_runner 捆的 analyzer 尚不支持，会让四个 builder 全部报语法错。
    final seedLock = _readSeedLock?.call();
    final characters = _readCharacters?.call();
    final draft = _isAgentRequest() ? _readDraft?.call() : null;
    _acknowledge(draft?.acknowledgementVersion);
    _send({
      'type': 'params',
      'id': message.id,
      'prompt': promptSnapshot.prompt,
      'negative_prompt': promptSnapshot.negativePrompt,
      'model': params.model,
      'model_constraints': params.modelSpec.requestConstraints,
      'sampler': params.sampler,
      'steps': params.steps,
      'cfg_scale': params.scale,
      'seed': params.seed,
      'width': params.width,
      'height': params.height,
      'strength': params.strength,
      'noise': params.noise,
      'inpaint_strength': params.inpaintStrength,
      // AI 接管扩展：全量状态回读（键名与 set_params 对称，可 get→set 往返）
      'n_samples': params.nSamples,
      'noise_schedule': params.noiseSchedule,
      'cfg_rescale': params.cfgRescale,
      'uc_preset': params.ucPreset,
      'quality_toggle': params.effectiveQualityToggle,
      'quality_preset': params.effectiveQualityTagPreset.bridgeValue,
      'transparent_background': params.transparentBackground,
      'variety_plus': params.varietyPlus,
      'smea_auto': params.smeaAuto,
      'smea': params.smea,
      'smea_dyn': params.smeaDyn,
      'use_coords': params.useCoords,
      if (seedLock != null) 'seed_lock': seedLock,
      if (characters != null)
        'characters': params.modelSpec.customNegativePrompt
            ? characters
            : [
                for (final character in characters) {...character, 'uc': ''},
              ],
      // AI 接管扩展：UI 盲区三件套只读回读（桥接不可写，仅消除 get 盲区）
      'precise_references': [
        for (final r in params.preciseReferences)
          {
            'type': r.type.name,
            'strength': r.strength,
            'fidelity': r.fidelity,
            'enabled': r.enabled,
          },
      ],
      'vibe_references': [
        for (final v in params.vibeReferencesV4)
          {
            'name': v.displayName,
            'strength': v.strength,
            'info_extracted': v.infoExtracted,
            'enabled': v.enabled,
          },
      ],
      'img2img': params.sourceImage != null,
      if (tokens != null) ...tokens,
      if (draft != null) '_draft': draft.toJson(),
      if (_readBilling != null)
        'billing': _readBilling(params.copyWith(nSamples: 1)),
    });
    AppLogger.d('Sent params snapshot to Krita: ${message.id}', _logTag);
  }

  void _cancel(KritaCancelMessage message) {
    if (!_isBridgeGenerating || _activeRequestId != message.id) {
      _sendError(
        message.id,
        KritaBridgeErrorCode.invalidRequest,
        'No active Krita request matches this id.',
      );
      return;
    }

    _cancelGeneration();
    _send({'type': 'cancelled', 'id': message.id});
    AppLogger.i('Cancelled Krita request: ${message.id}', _logTag);
  }

  void _acknowledge(String? version) {
    if (_isAgentRequest() && _isRequestAlive() && version != null) {
      _acknowledgeDraft?.call(version);
    }
  }

  void _sendError(String id, KritaBridgeErrorCode code, String message) {
    _send(KritaBridgeError(id: id, code: code, message: message).toJson());
  }
}
