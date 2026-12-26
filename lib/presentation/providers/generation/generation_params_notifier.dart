import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import '../../../core/utils/inpaint_focus_region.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/model_spec.dart';
import '../../../core/network/request_builders/nai_image_request_builder.dart';
import '../../../core/services/desktop_app_shutdown_service.dart';
import '../../../core/services/effective_vibe_references.dart';
import '../../../core/enums/precise_ref_type.dart';
import '../../../core/enums/quality_tag_preset.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/nai_api_utils.dart';
import '../../../core/utils/pill_document_editor.dart';
import '../../../core/utils/vibe_performance_diagnostics.dart';
import '../../../data/datasources/remote/nai_image_enhancement_api_service.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/models/vibe/vibe_library_entry.dart';
import '../../../data/models/vibe/vibe_reference.dart';
import '../../../data/services/vibe_library_storage_service.dart';
import '../pill_workspace_provider.dart';
import '../prompt_block_library_provider.dart';
import '../quality_preset_provider.dart';
import '../subscription_provider.dart';
import '../uc_preset_provider.dart';

part 'generation_params_notifier.g.dart';

/// 最近一次参考图生成状态恢复的异常或冲突摘要。
///
/// 供日志、测试以及上层界面接线展示告警（例如存档损坏已隔离副本，或异步恢复与
/// 当前会话新增冲突导致部分旧存档未能载入）。
class GenerationStateRestoreReport {
  const GenerationStateRestoreReport({
    this.corruptBackupPath,
    this.overflowBackupPath,
    this.corruptReason,
    this.omittedVibeNames = const [],
    this.omittedPreciseReferenceCount = 0,
  });

  /// 损坏存档被隔离后的同目录副本路径（底层存储不支持文件时可能为空）。
  final String? corruptBackupPath;
  final String? overflowBackupPath;

  /// 存档损坏时的简要原因说明。
  final String? corruptReason;

  /// 因与当前编辑合并后超出上限而未能载入的旧 Vibe 名称列表。
  final List<String> omittedVibeNames;

  /// 因与当前编辑合并后超出上限而未能载入的旧精准参考数量。
  final int omittedPreciseReferenceCount;

  bool get hadCorruption => corruptReason != null || corruptBackupPath != null;

  bool get hadCapacityConflict =>
      omittedVibeNames.isNotEmpty || omittedPreciseReferenceCount > 0;

  bool get hasIssues => hadCorruption || hadCapacityConflict;
}

/// 图像生成参数 Notifier
@Riverpod(keepAlive: true)
class GenerationParamsNotifier extends _$GenerationParamsNotifier {
  static const int maxVibeReferences = 16;

  late LocalStorageService _storage;
  late VibeLibraryStorageService _vibeStorage;

  /// Vibe 编码缓存 - 内存缓存，避免重复 API 调用
  /// Key: 图片数据的 SHA256 哈希值
  /// Value: 编码后的 vibe 字符串
  final Map<String, String> _vibeEncodingCache = {};

  /// 最近使用的 Vibes (最多 20 个)
  List<VibeLibraryEntry> _recentVibes = [];

  static const Duration _promptPersistDebounce = Duration(milliseconds: 300);
  Timer? _promptPersistTimer;
  String? _pendingLastPrompt;
  String? _pendingLastNegativePrompt;
  Future<void>? _promptPersistInFlight;
  int _pendingPromptMicrotasks = 0;
  int _lastPromptWriteGen = 0;
  int _lastNegativePromptWriteGen = 0;

  Timer? _generationStateSaveDebounceTimer;
  Future<void>? _generationStateSaveInFlight;
  Future<void>? _generationStateRestoreInFlight;
  Future<void>? _disposeFlushFuture;
  bool _hasQueuedGenerationStateSave = false;
  bool _isRestoringGenerationState = false;
  bool _hasRestoredGenerationState = false;
  bool _isDisposed = false;
  bool _restoreSavedVibes = true;
  bool _restoreSavedPreciseRefs = true;
  bool _restoreSavedNormalize = true;

  int _generationStateDirtyRevision = 0;
  int _generationStatePersistedRevision = 0;
  List<VibeReference> _latestVibeReferences = const [];
  List<PreciseReference> _latestPreciseReferences = const [];
  bool _latestNormalizeVibeStrength = true;
  GenerationStateRestoreReport? _lastGenerationStateRestoreReport;
  final referenceStorageFailed = ValueNotifier<bool>(false);

  /// 最近一次生成状态恢复的异常或容量冲突摘要（正常无冲突时为 null）。
  GenerationStateRestoreReport? get lastGenerationStateRestoreReport =>
      _lastGenerationStateRestoreReport;

  /// 清除最近一次恢复告警摘要（供 UI 展示后调用）。
  void clearGenerationStateRestoreReport() {
    _lastGenerationStateRestoreReport = null;
  }

  /// 获取最近使用的 Vibes (最多 5 个用于显示)
  List<VibeLibraryEntry> get recentVibes => _recentVibes.take(5).toList();

  void _recordGenerationStateSnapshot({required bool dirty}) {
    _latestVibeReferences = List<VibeReference>.unmodifiable(
      state.vibeReferencesV4.take(maxVibeReferences),
    );
    _latestPreciseReferences = List<PreciseReference>.unmodifiable(
      state.preciseReferences.take(ModelSpec.maxPreciseReferences),
    );
    _latestNormalizeVibeStrength = state.normalizeVibeStrength;
    if (dirty) {
      _generationStateDirtyRevision++;
    }
  }

  void _scheduleGenerationStateSave({bool immediate = false}) {
    _recordGenerationStateSnapshot(dirty: true);
    if (_isRestoringGenerationState) {
      _hasQueuedGenerationStateSave = true;
      return;
    }

    if (immediate) {
      _generationStateSaveDebounceTimer?.cancel();
      _generationStateSaveDebounceTimer = null;
      unawaited(saveGenerationState());
      return;
    }

    _generationStateSaveDebounceTimer?.cancel();
    _generationStateSaveDebounceTimer = Timer(
      const Duration(milliseconds: 300),
      () {
        _generationStateSaveDebounceTimer = null;
        unawaited(saveGenerationState());
      },
    );
  }

  /// 加载最近使用的 Vibes
  Future<void> loadRecentVibes() async {
    final span = VibePerformanceDiagnostics.start('generation.loadRecentVibes');
    var entryCount = 0;
    try {
      final storageService = ref.read(vibeLibraryStorageServiceProvider);
      final entries = await storageService.getRecentDisplayEntries(limit: 20);
      entryCount = entries.length;
      _recentVibes = entries;
      // 通知监听器更新
      state = state.copyWith();
    } catch (e, stackTrace) {
      AppLogger.e('Failed to load recent vibes', e, stackTrace);
    } finally {
      span.finish(details: {'entries': entryCount});
    }
  }

  /// 记录 Vibe 使用并更新最近列表
  Future<void> _recordVibeUsage(VibeReference vibe) async {
    final span = VibePerformanceDiagnostics.start(
      'generation.recordVibeUsage',
      details: {
        'hasEncoding': vibe.vibeEncoding.isNotEmpty,
        'hasThumbnail': vibe.thumbnail?.isNotEmpty == true,
        'hasRawImage': vibe.rawImageData?.isNotEmpty == true,
      },
    );
    var matchedExisting = false;
    var createdEntry = false;
    try {
      final storageService = ref.read(vibeLibraryStorageServiceProvider);
      final existingEntry = await storageService.findMatchingEntry(vibe);

      if (existingEntry != null) {
        matchedExisting = true;
        // 更新现有条目的使用时间
        await storageService.incrementUsedCount(existingEntry.id);
      } else if (vibe.vibeEncoding.isNotEmpty) {
        // 只有预编码的 vibe 才创建新条目
        final newEntry = VibeLibraryEntry.fromVibeReference(
          name: vibe.displayName,
          vibeData: vibe,
        );
        await storageService.saveEntry(newEntry);
        await storageService.incrementUsedCount(newEntry.id);
        createdEntry = true;
      }

      // 重新加载最近列表
      await loadRecentVibes();
    } catch (e, stackTrace) {
      AppLogger.e('Failed to record vibe usage', e, stackTrace);
    } finally {
      span.finish(
        details: {
          'matchedExisting': matchedExisting,
          'createdEntry': createdEntry,
        },
      );
    }
  }

  void _schedulePromptPersist({String? prompt, String? negativePrompt}) {
    if (prompt != null) _pendingLastPrompt = prompt;
    if (negativePrompt != null) _pendingLastNegativePrompt = negativePrompt;
    _promptPersistTimer?.cancel();
    _promptPersistTimer = Timer(_promptPersistDebounce, flushPromptPersist);
  }

  /// Serializes prompt/negativePrompt writes and coalesces superseded values so
  /// an older slow write can never overwrite a newer edit.
  Future<void> _enqueuePromptWrite({String? prompt, String? negativePrompt}) {
    final promptGen = prompt != null ? ++_lastPromptWriteGen : null;
    final negativeGen = negativePrompt != null
        ? ++_lastNegativePromptWriteGen
        : null;
    final previous = _promptPersistInFlight;
    Future<void> run() async {
      final writes = <Future<void>>[];
      if (prompt != null && _lastPromptWriteGen == promptGen) {
        writes.add(_storage.setLastPrompt(prompt));
      }
      if (negativePrompt != null &&
          _lastNegativePromptWriteGen == negativeGen) {
        writes.add(_storage.setLastNegativePrompt(negativePrompt));
      }
      if (writes.isNotEmpty) {
        await Future.wait(writes);
      }
    }

    final next =
        (previous == null
                ? run()
                : previous.catchError((Object _) {}).then((_) => run()))
            .catchError((Object error, StackTrace stack) {
              AppLogger.w(
                'Failed to persist prompt draft: $error',
                'GenerationParams',
              );
            });
    _promptPersistInFlight = next;
    next.whenComplete(() {
      if (identical(_promptPersistInFlight, next)) {
        _promptPersistInFlight = null;
      }
    });
    return next;
  }

  /// Immediately persists any debounced prompt/negativePrompt edits.
  void flushPromptPersist() {
    unawaited(_flushPromptPersistAsync());
  }

  Future<void> _flushPromptPersistAsync() async {
    while (true) {
      if (!_isDisposed && _pendingPromptMicrotasks > 0) {
        await Future<void>.microtask(() {});
        continue;
      }
      _promptPersistTimer?.cancel();
      _promptPersistTimer = null;
      final prompt = _pendingLastPrompt;
      final negativePrompt = _pendingLastNegativePrompt;
      _pendingLastPrompt = null;
      _pendingLastNegativePrompt = null;
      if (prompt != null || negativePrompt != null) {
        await _enqueuePromptWrite(
          prompt: prompt,
          negativePrompt: negativePrompt,
        );
        continue;
      }
      final inFlight = _promptPersistInFlight;
      if (inFlight != null) {
        await inFlight;
        continue;
      }
      if (!_isDisposed && ref.exists(pillWorkspaceStorageProvider)) {
        await ref.read(pillWorkspaceStorageProvider).flush();
        if (_pendingPromptMicrotasks > 0 ||
            _pendingLastPrompt != null ||
            _pendingLastNegativePrompt != null ||
            _promptPersistInFlight != null) {
          continue;
        }
      }
      return;
    }
  }

  /// 立即刷盘所有待写的提示词与参考图生成状态（供应用退出或窗口关闭前收尾）。
  Future<void> flushPendingGenerationState() async {
    await _flushPromptPersistAsync();
    if (_isDisposed) {
      await _disposeFlushFuture;
      return;
    }

    final hadTimer = _generationStateSaveDebounceTimer != null;
    _generationStateSaveDebounceTimer?.cancel();
    _generationStateSaveDebounceTimer = null;

    final pendingRestore = _generationStateRestoreInFlight;
    if (pendingRestore != null) {
      await pendingRestore;
    }

    final needsSave =
        hadTimer ||
        _hasQueuedGenerationStateSave ||
        _generationStateSaveInFlight != null ||
        _generationStateDirtyRevision > _generationStatePersistedRevision;
    if (!needsSave || _isDisposed) {
      return;
    }

    await saveGenerationState();
  }

  void _flushGenerationStateOnDispose() {
    final hadDebounceTimer = _generationStateSaveDebounceTimer != null;
    _generationStateSaveDebounceTimer?.cancel();
    _generationStateSaveDebounceTimer = null;

    final hasUnsavedEdits =
        hadDebounceTimer ||
        _hasQueuedGenerationStateSave ||
        _generationStateDirtyRevision > _generationStatePersistedRevision;
    if (!hasUnsavedEdits) {
      return;
    }

    final canPersistWithoutRestore =
        _hasRestoredGenerationState ||
        (!_restoreSavedVibes &&
            !_restoreSavedPreciseRefs &&
            !_restoreSavedNormalize);
    if (!canPersistWithoutRestore) {
      return;
    }

    final targetRevision = _generationStateDirtyRevision;
    final saveInput = _buildGenerationStateSaveInput(
      vibeReferences: _latestVibeReferences,
      preciseReferences: _latestPreciseReferences,
      normalizeVibeStrength: _latestNormalizeVibeStrength,
    );
    final stateJson = _encodeGenerationStateJson(saveInput);

    if (_generationStateSaveInFlight == null &&
        _vibeStorage.trySaveGenerationStateJsonSync(stateJson)) {
      _hasQueuedGenerationStateSave = false;
      _generationStatePersistedRevision = targetRevision;
      return;
    }

    final previousSave = _generationStateSaveInFlight;
    _hasQueuedGenerationStateSave = false;
    _disposeFlushFuture = Future<void>(() async {
      try {
        if (previousSave != null) {
          await previousSave.catchError((Object _) {});
        }
        if (targetRevision <= _generationStatePersistedRevision) {
          return;
        }
        await _vibeStorage.saveGenerationStateJson(stateJson);
        if (targetRevision > _generationStatePersistedRevision) {
          _generationStatePersistedRevision = targetRevision;
        }
      } catch (e, stackTrace) {
        AppLogger.e(
          'Failed to flush generation state on dispose',
          e,
          stackTrace,
        );
      }
    });
    unawaited(_disposeFlushFuture);
  }

  @override
  ImageParams build() {
    _isDisposed = false;
    // Capture storages once during build so onDispose flushing never calls ref.read.
    final storage = ref.read(localStorageServiceProvider);
    _storage = storage;
    final vibeStorage = ref.read(vibeLibraryStorageServiceProvider);
    _vibeStorage = vibeStorage;
    final unregisterShutdown = DesktopAppShutdownService.registerCleanup(
      flushPendingGenerationState,
      name: 'Generation state',
    );
    ref.onDispose(() {
      _isDisposed = true;
      unregisterShutdown();
      flushPromptPersist();
      _flushGenerationStateOnDispose();
      referenceStorageFailed.dispose();
    });

    // 从本地存储加载默认参数和上次使用的参数
    final qualityPresetState = ref.read(qualityPresetNotifierProvider);
    final storedModel = storage.getDefaultModel();
    final storedSampler = storage.getDefaultSampler();

    return ImageParams(
      prompt: storage.getLastPrompt(),
      negativePrompt: storage.getLastNegativePrompt(),
      model: storedModel,
      // 存储的采样器可能不被当前模型族支持（如 V5 下残留的 DDIM），
      // 归位到推荐采样器
      sampler:
          Samplers.samplersForModel(
            ImageModels.baseModelForTurboModel(storedModel) ?? storedModel,
          ).contains(storedSampler)
          ? storedSampler
          : Samplers.kEulerAncestral,
      steps: storage.getDefaultSteps(),
      scale: storage.getDefaultScale(),
      width: storage.getDefaultWidth(),
      height: storage.getDefaultHeight(),
      smea: storage.getLastSmea(),
      smeaDyn: storage.getLastSmeaDyn(),
      cfgRescale: storage.getLastCfgRescale(),
      noiseSchedule: storage.getLastNoiseSchedule(),
      varietyPlus: storage.getLastVarietyPlus(),
      transparentBackground: storage.getLastTransparentBackground(),
      qualityToggle: qualityPresetState.usesNativePreset,
      qualityTagPreset: qualityPresetState.nativePreset,
      furryMode: storage.getDefaultModelMode(),
      // 种子恒为会话态：-1 随机，有值即固定（无独立锁标志）
      seed: -1,
    );
  }

  /// 更新提示词
  void updatePrompt(String prompt) {
    _pendingPromptMicrotasks++;
    // 使用 Future.microtask 延迟更新，避免在 widget tree 构建期间修改 provider
    Future.microtask(() {
      try {
        if (!_isDisposed) updatePromptImmediately(prompt);
      } finally {
        _pendingPromptMicrotasks--;
      }
    });
  }

  /// Returns the current projected text for [scope] when the lane is already
  /// live or persisted on disk and all referenced library blocks are resolved.
  /// Returns null when no document exists yet or the block library is loading.
  String? _laneProjection(String scope) {
    final provider = pillWorkspaceProvider(scope);
    if (ref.exists(provider)) {
      if (ref.read(provider.notifier).hasUnresolvedLibraryBlocks) return null;
      return ref.read(provider).projection;
    }
    final stored = ref.read(pillWorkspaceStorageProvider).tryLoadSync(scope);
    if (stored == null) return null;
    final library = stored.instances.isEmpty
        ? null
        : ref.read(promptBlockLibraryNotifierProvider).valueOrNull;
    if (stored.instances.values.any(
          (instance) =>
              instance.enabled &&
              !instance.temporary &&
              instance.translation == null &&
              !(instance.settings.hasRoll && instance.currentRoll != null),
        ) &&
        library == null) {
      return null;
    }
    return PillDocumentEditor.project(stored, (instance) {
      if (instance.temporary) return instance.tempProjection;
      if (instance.translation case final translation?) {
        return translation.source;
      }
      if (instance.settings.hasRoll) return instance.currentRoll;
      final block = library?.blockById(instance.blockId);
      return instance.useNegativeContent
          ? block?.negativeContent
          : block?.content;
    });
  }

  /// Commit outside widget build (e.g. a guarded bridge transaction), so its
  /// reply and acknowledgement refer to the same committed document.
  void updatePromptImmediately(String prompt) {
    if (state.prompt == prompt) {
      if (_pendingLastPrompt != null) {
        _pendingLastPrompt = null;
        if (_pendingLastNegativePrompt == null) {
          _promptPersistTimer?.cancel();
          _promptPersistTimer = null;
        }
        unawaited(_enqueuePromptWrite(prompt: prompt));
      }
      // Only return early when both the cached prompt and the lane document
      // projection agree (prevents stale cache writes from leaving updated
      // unmounted block projections intact).
      final laneProjection = _laneProjection(PillScopes.main);
      if (laneProjection == null || laneProjection == prompt) return;
      ref
          .read(pillWorkspaceNotifierProvider.notifier)
          .syncFromPlainText(prompt);
      return;
    }
    _pendingLastPrompt = null;
    if (_pendingLastNegativePrompt == null) {
      _promptPersistTimer?.cancel();
      _promptPersistTimer = null;
    }
    state = state.copyWith(prompt: prompt);
    unawaited(_enqueuePromptWrite(prompt: prompt));
    // 外部写入与药丸工作区文档保持一致：
    // 所有外部路径（Krita/元数据导入/画廊复用/反推/随机/快捷键）都以本方法为
    // 唯一汇点，在这里完成一次文档事务；投影等价时保留药丸结构。
    ref.read(pillWorkspaceNotifierProvider.notifier).syncFromPlainText(prompt);
  }

  /// 更新负向提示词
  void updateNegativePrompt(String negativePrompt) {
    _pendingPromptMicrotasks++;
    // 使用 Future.microtask 延迟更新，避免在 widget tree 构建期间修改 provider
    Future.microtask(() {
      try {
        if (!_isDisposed) updateNegativePromptImmediately(negativePrompt);
      } finally {
        _pendingPromptMicrotasks--;
      }
    });
  }

  /// Synchronous counterpart for transactions outside widget build.
  void updateNegativePromptImmediately(String negativePrompt) {
    if (state.negativePrompt == negativePrompt) {
      if (_pendingLastNegativePrompt != null) {
        _pendingLastNegativePrompt = null;
        if (_pendingLastPrompt == null) {
          _promptPersistTimer?.cancel();
          _promptPersistTimer = null;
        }
        unawaited(_enqueuePromptWrite(negativePrompt: negativePrompt));
      }
      final laneProjection = _laneProjection(PillScopes.negative);
      if (laneProjection == null || laneProjection == negativePrompt) return;
      ref
          .read(pillWorkspaceProvider(PillScopes.negative).notifier)
          .syncFromPlainText(negativePrompt);
      return;
    }
    _pendingLastNegativePrompt = null;
    if (_pendingLastPrompt == null) {
      _promptPersistTimer?.cancel();
      _promptPersistTimer = null;
    }
    state = state.copyWith(negativePrompt: negativePrompt);
    unawaited(_enqueuePromptWrite(negativePrompt: negativePrompt));
    // 药丸工作区负向 lane 对称同步（P3，与正向 updatePrompt 同规）。
    ref
        .read(pillWorkspaceProvider(PillScopes.negative).notifier)
        .syncFromPlainText(negativePrompt);
  }

  /// 药丸工作区投影写回。异步提交前再次核对当前投影，避免删除实例后
  /// 先前排队的旧文本把已删除的 UC 块重新写成纯文本。
  void updatePromptFromPill(String prompt) {
    _pendingPromptMicrotasks++;
    Future.microtask(() {
      try {
        if (_isDisposed ||
            ref.read(pillWorkspaceNotifierProvider).projection != prompt ||
            state.prompt == prompt) {
          return;
        }
        state = state.copyWith(prompt: prompt);
        _schedulePromptPersist(prompt: prompt);
      } finally {
        _pendingPromptMicrotasks--;
      }
    });
  }

  void updateNegativePromptFromPill(String negativePrompt) {
    _pendingPromptMicrotasks++;
    Future.microtask(() {
      try {
        if (_isDisposed ||
            ref.read(pillWorkspaceProvider(PillScopes.negative)).projection !=
                negativePrompt ||
            state.negativePrompt == negativePrompt) {
          return;
        }
        state = state.copyWith(negativePrompt: negativePrompt);
        _schedulePromptPersist(negativePrompt: negativePrompt);
      } finally {
        _pendingPromptMicrotasks--;
      }
    });
  }

  /// 切换模型模式（官网 modelMode：false=Anime, true=Furry）
  void updateModelMode(bool furryMode) {
    state = state.copyWith(furryMode: furryMode);
    _storage.setDefaultModelMode(furryMode);
  }

  /// 更新模型
  void updateModel(String model, {bool persist = true}) {
    final compatible = state
        .copyWith(model: model)
        .withCompatiblePreciseReferenceModel;
    // 当前采样器不被新模型族支持时归位到推荐采样器
    // （如切到 V5 时残留的 DDIM/DPM++ SDE）
    final sampler =
        Samplers.samplersForModel(
          ImageModels.baseModelForTurboModel(compatible.model) ??
              compatible.model,
        ).contains(state.sampler)
        ? state.sampler
        : Samplers.kEulerAncestral;
    state = compatible.copyWith(sampler: sampler);
    if (persist) {
      _storage.setDefaultModel(compatible.model);
      _storage.setDefaultSampler(sampler);
    }
  }

  /// 更新尺寸
  void updateSize(int width, int height, {bool persist = true}) {
    state = state.copyWith(width: width, height: height);
    if (persist) {
      _storage.setDefaultWidth(width);
      _storage.setDefaultHeight(height);
    }
  }

  /// 更新步数
  void updateSteps(int steps) {
    state = state.copyWith(steps: steps);
    _storage.setDefaultSteps(steps);
  }

  /// 更新 Scale
  void updateScale(double scale) {
    state = state.copyWith(scale: scale);
    _storage.setDefaultScale(scale);
  }

  /// 更新采样器
  void updateSampler(String sampler) {
    state = state.copyWith(sampler: sampler);
    _storage.setDefaultSampler(sampler);
  }

  /// 更新种子
  void updateSeed(int seed) {
    state = state.copyWith(seed: seed);
  }

  /// 随机种子
  void randomizeSeed() {
    state = state.copyWith(seed: -1);
  }

  /// 钉住一个新随机种子（有值即固定，无独立锁标志）
  void pinRandomSeed() {
    state = state.copyWith(seed: Random().nextInt(4294967295));
  }

  /// 更新 SMEA Auto (V3 模型)
  void updateSmeaAuto(bool smeaAuto) {
    state = state.copyWith(smeaAuto: smeaAuto);
  }

  /// 更新 SMEA (V3 模型)
  void updateSmea(bool smea) {
    state = state.copyWith(smea: smea);
    _storage.setLastSmea(smea);
  }

  /// 更新 SMEA DYN (V3 模型)
  void updateSmeaDyn(bool smeaDyn) {
    state = state.copyWith(smeaDyn: smeaDyn);
    _storage.setLastSmeaDyn(smeaDyn);
  }

  /// 更新 CFG Rescale
  void updateCfgRescale(double cfgRescale) {
    state = state.copyWith(cfgRescale: cfgRescale);
    _storage.setLastCfgRescale(cfgRescale);
  }

  /// 更新噪声计划
  void updateNoiseSchedule(String noiseSchedule) {
    state = state.copyWith(noiseSchedule: noiseSchedule);
    _storage.setLastNoiseSchedule(noiseSchedule);
  }

  /// 重置为默认值
  void reset() {
    _restoreSavedVibes = false;
    _restoreSavedPreciseRefs = false;
    _restoreSavedNormalize = false;
    _promptPersistTimer?.cancel();
    _promptPersistTimer = null;
    _pendingLastPrompt = null;
    _pendingLastNegativePrompt = null;
    final storage = ref.read(localStorageServiceProvider);

    state = ImageParams(
      model: storage.getDefaultModel(),
      sampler: storage.getDefaultSampler(),
      steps: storage.getDefaultSteps(),
      scale: storage.getDefaultScale(),
      width: storage.getDefaultWidth(),
      height: storage.getDefaultHeight(),
    );
    unawaited(
      _enqueuePromptWrite(
        prompt: state.prompt,
        negativePrompt: state.negativePrompt,
      ),
    );
    if (ref.exists(pillWorkspaceNotifierProvider)) {
      ref
          .read(pillWorkspaceNotifierProvider.notifier)
          .syncFromPlainText(state.prompt);
    }
    final negativeLane = pillWorkspaceProvider(PillScopes.negative);
    if (ref.exists(negativeLane)) {
      ref.read(negativeLane.notifier).syncFromPlainText(state.negativePrompt);
    }
    _scheduleGenerationStateSave(immediate: true);
  }

  // ==================== 生成动作 ====================

  /// Explicit, already-validated Agent configuration restore. The owner must
  /// back up and compare the complete draft immediately before this call.
  /// Native presets and pill/character documents are restored by that owner.
  void restoreAgentSnapshot(ImageParams snapshot) {
    _restoreSavedVibes = false;
    _restoreSavedPreciseRefs = false;
    _restoreSavedNormalize = false;
    _promptPersistTimer?.cancel();
    _promptPersistTimer = null;
    _pendingLastPrompt = null;
    _pendingLastNegativePrompt = null;
    final clampedSnapshot = snapshot.copyWith(
      vibeReferencesV4: snapshot.vibeReferencesV4
          .take(maxVibeReferences)
          .toList(),
      preciseReferences: snapshot.preciseReferences
          .take(ModelSpec.maxPreciseReferences)
          .toList(),
    );
    state = clampedSnapshot.withCompatiblePreciseReferenceModel.copyWith(
      advancedOptionsExpanded: state.advancedOptionsExpanded,
    );
    _storage.setDefaultModel(state.model);
    unawaited(
      _enqueuePromptWrite(
        prompt: state.prompt,
        negativePrompt: state.negativePrompt,
      ),
    );
    _storage.setDefaultWidth(state.width);
    _storage.setDefaultHeight(state.height);
    _storage.setDefaultSteps(state.steps);
    _storage.setDefaultScale(state.scale);
    _storage.setDefaultSampler(state.sampler);
    _storage.setLastCfgRescale(state.cfgRescale);
    _storage.setLastNoiseSchedule(state.noiseSchedule);
    _storage.setLastVarietyPlus(state.varietyPlus);
    _storage.setLastTransparentBackground(state.transparentBackground);
    for (final vibe in state.vibeReferencesV4) {
      _primeVibeEncodingCache(vibe);
    }
    _scheduleGenerationStateSave(immediate: true);
  }

  /// 更新生成动作
  void updateAction(ImageGenerationAction action) {
    _applyPreciseCompatibleState(state.copyWith(action: action));
  }

  void _applyPreciseCompatibleState(ImageParams next) {
    final compatible = next.withCompatiblePreciseReferenceModel;
    state = compatible;
    if (compatible.model != next.model) {
      _storage.setDefaultModel(compatible.model);
    }
  }

  // ==================== img2img 参数 ====================

  /// 设置源图像
  void setSourceImage(Uint8List? image) {
    state = state.copyWith(
      sourceImage: image,
      inpaintFocusRegion: identical(image, state.sourceImage)
          ? state.inpaintFocusRegion
          : null,
    );
  }

  /// Restore only fields temporarily owned by an image tool. Prompt, seed,
  /// sampler and reference edits made while the panel was open stay current.
  void restoreImageToolFields(ImageParams snapshot) {
    _applyPreciseCompatibleState(
      state.copyWith(
        sourceImage: snapshot.sourceImage,
        maskImage: snapshot.maskImage,
        inpaintFocusRegion: snapshot.inpaintFocusRegion,
        width: snapshot.width,
        height: snapshot.height,
        action: snapshot.action,
        strength: snapshot.strength,
        noise: snapshot.noise,
        inpaintStrength: snapshot.inpaintStrength,
        isOutpaint: snapshot.isOutpaint,
        enhanceWorkflow: snapshot.enhanceWorkflow,
        upscaledEnhance: snapshot.upscaledEnhance,
      ),
    );
  }

  /// 更新强度 (img2img)
  void updateStrength(double strength) {
    state = state.copyWith(strength: strength);
  }

  /// 更新噪声 (img2img)
  void updateNoise(double noise) {
    state = state.copyWith(noise: noise);
  }

  /// 更新局部重绘强度
  void updateInpaintStrength(double strength) {
    state = state.copyWith(inpaintStrength: strength);
  }

  /// 更新当前 infill 请求是否为扩图请求。
  void updateIsOutpaint(bool isOutpaint) {
    if (state.isOutpaint == isOutpaint) {
      return;
    }
    state = state.copyWith(isOutpaint: isOutpaint);
  }

  /// 清除 img2img 设置
  void clearImg2Img() {
    _applyPreciseCompatibleState(
      state.copyWith(
        action: ImageGenerationAction.generate,
        sourceImage: null,
        inpaintFocusRegion: null,
        strength: 0.7,
        noise: 0.0,
        inpaintStrength: 1.0,
        isOutpaint: false,
      ),
    );
  }

  // ==================== Inpainting 参数 ====================

  /// 设置蒙版图像
  void setMaskImage(Uint8List? mask, {InpaintFocusRegion? focusRegion}) {
    state = state.copyWith(maskImage: mask, inpaintFocusRegion: focusRegion);
  }

  /// 清除 Inpainting 设置
  void clearInpainting() {
    _applyPreciseCompatibleState(
      state.copyWith(
        action: ImageGenerationAction.generate,
        sourceImage: null,
        maskImage: null,
        inpaintFocusRegion: null,
        inpaintStrength: 1.0,
        isOutpaint: false,
      ),
    );
  }

  // ==================== V4 Vibe Transfer 参数 ====================

  /// 添加 V4 Vibe 参考
  /// 支持预编码 (.naiv4vibe, PNG 带元数据)
  /// 对于原始图片，会自动检查编码缓存避免重复 API 调用
  void addVibeReference(VibeReference vibe) {
    if (state.vibeReferencesV4.length >= 16) return; // V4 支持最多 16 张

    var vibeToAdd = vibe;

    // 检查是否是原始图片且需要编码
    if (vibe.canReencodeFromRawSource && vibe.vibeEncoding.isEmpty) {
      final cacheKey = _buildVibeEncodingCacheKey(
        vibe.rawImageData!,
        model: state.model,
        informationExtracted: vibe.infoExtracted,
      );

      // 检查缓存
      if (_vibeEncodingCache.containsKey(cacheKey)) {
        // 缓存命中 - 使用缓存的编码
        final cachedEncoding = _vibeEncodingCache[cacheKey]!;
        AppLogger.i('Vibe 编码缓存命中: ${vibe.displayName}', 'VibeCache');

        // 更新 vibe 使用缓存的编码
        vibeToAdd = vibe.withEncodedVibe(cachedEncoding, model: state.model);

        // 显示缓存命中通知
        _showCacheHitNotification(vibe.displayName);
      }
    }

    _primeVibeEncodingCache(vibeToAdd);

    state = state.copyWith(
      vibeReferencesV4: [...state.vibeReferencesV4, vibeToAdd],
    );
    _scheduleGenerationStateSave(immediate: true);
  }

  /// 计算图片数据的 SHA256 哈希值（用于缓存键）
  String _calculateImageHash(Uint8List imageData) {
    final bytes = sha256.convert(imageData).bytes;
    return base64Encode(bytes);
  }

  String _buildVibeEncodingCacheKey(
    Uint8List imageData, {
    required String model,
    required double informationExtracted,
  }) {
    final imageHash = _calculateImageHash(imageData);
    final sanitizedInfoExtracted = VibeReference.sanitizeInfoExtracted(
      informationExtracted,
    );
    return '$imageHash|$model|$sanitizedInfoExtracted';
  }

  String? getCachedVibeEncoding(
    Uint8List imageData, {
    String? model,
    required double informationExtracted,
  }) {
    final cacheKey = _buildVibeEncodingCacheKey(
      imageData,
      model: model ?? state.model,
      informationExtracted: informationExtracted,
    );
    return _vibeEncodingCache[cacheKey];
  }

  void _primeVibeEncodingCache(VibeReference vibe, {String? model}) {
    final rawImageData = vibe.rawImageData;
    if (rawImageData == null ||
        rawImageData.isEmpty ||
        vibe.vibeEncoding.isEmpty) {
      return;
    }

    final cacheKey = _buildVibeEncodingCacheKey(
      rawImageData,
      model: model ?? vibe.encodingModel ?? state.model,
      informationExtracted: vibe.infoExtracted,
    );
    _vibeEncodingCache.putIfAbsent(cacheKey, () => vibe.vibeEncoding);
  }

  /// 显示缓存命中通知
  void _showCacheHitNotification(String vibeName) {
    // 使用 AppLogger 记录，UI 层可以监听并显示 Toast
    AppLogger.i('Vibe 编码已从缓存加载: $vibeName', 'VibeCache');
  }

  /// 编码 Vibe 参考图（带缓存）
  ///
  /// [imageData] 原始图片数据
  /// [model] 模型名称
  /// [informationExtracted] 信息提取量
  /// [vibeName] Vibe 名称（用于日志）
  ///
  /// 返回编码后的 vibe 字符串，如果出错返回 null
  Future<String?> _encodeVibeWithCacheOrThrow(
    Uint8List imageData, {
    required String model,
    double informationExtracted = 1.0,
    String? vibeName,
    bool Function()? isCurrent,
  }) async {
    final cacheKey = _buildVibeEncodingCacheKey(
      imageData,
      model: model,
      informationExtracted: informationExtracted,
    );

    // 检查缓存
    final cached = _vibeEncodingCache[cacheKey];
    if (cached != null && cached.isNotEmpty) {
      AppLogger.i('Vibe 编码缓存命中: ${vibeName ?? 'unknown'}', 'VibeCache');
      _showCacheHitNotification(vibeName ?? 'unknown');
      return cached;
    }

    // 缓存未命中，调用 API
    final apiService = ref.read(naiImageEnhancementApiServiceProvider);
    final String encoding;
    try {
      encoding = await apiService.encodeVibe(
        imageData,
        model: model,
        informationExtracted: informationExtracted,
      );
    } finally {
      if (!_isDisposed &&
          isCurrent?.call() != false &&
          ref.exists(subscriptionNotifierProvider)) {
        ref
            .read(subscriptionNotifierProvider.notifier)
            .schedulePostBillingRefresh();
      }
    }
    if (_isDisposed || isCurrent?.call() == false) return null;
    if (encoding.trim().isEmpty) {
      AppLogger.w('Vibe 编码返回空结果: ${vibeName ?? 'unknown'}', 'VibeCache');
      return null;
    }

    // 存入缓存
    _vibeEncodingCache[cacheKey] = encoding;
    AppLogger.i('Vibe 编码已缓存: ${vibeName ?? 'unknown'}', 'VibeCache');

    return encoding;
  }

  Future<String?> encodeVibeWithCache(
    Uint8List imageData, {
    required String model,
    double informationExtracted = 1.0,
    String? vibeName,
    bool Function()? isCurrent,
  }) async {
    try {
      return await _encodeVibeWithCacheOrThrow(
        imageData,
        model: model,
        informationExtracted: informationExtracted,
        vibeName: vibeName,
        isCurrent: isCurrent,
      );
    } catch (e, stack) {
      AppLogger.e('Vibe 编码失败: ${vibeName ?? 'unknown'}', e, stack, 'VibeCache');
      return null;
    }
  }

  /// 将编码存入缓存（供外部调用）
  ///
  /// [imageData] 原始图片数据
  /// [encoding] 编码后的 vibe 字符串
  void storeVibeEncodingInCache(
    Uint8List imageData,
    String encoding, {
    String? model,
    double informationExtracted = 0.7,
  }) {
    final cacheKey = _buildVibeEncodingCacheKey(
      imageData,
      model: model ?? state.model,
      informationExtracted: informationExtracted,
    );
    _vibeEncodingCache[cacheKey] = encoding;
    AppLogger.d(
      'Vibe 编码已手动存入缓存，当前缓存大小: ${_vibeEncodingCache.length}',
      'VibeCache',
    );
  }

  /// 获取缓存大小
  int get vibeEncodingCacheSize => _vibeEncodingCache.length;

  /// Syncs newly completed encodings back to the live draft without replacing
  /// the draft with a submitted snapshot. Strength may change without
  /// invalidating the encoding; other edits invalidate that slot.
  void _syncEncodedVibesToDraft({
    required List<VibeReference> originalVibes,
    required List<VibeReference> encodedVibes,
    required String resolvedModel,
  }) {
    if (_isDisposed || state.model != resolvedModel) return;
    final current = state.vibeReferencesV4;
    List<VibeReference>? updated;
    for (
      var i = 0;
      i < current.length && i < originalVibes.length && i < encodedVibes.length;
      i++
    ) {
      final original = originalVibes[i];
      final encoded = encodedVibes[i];
      if (identical(original, encoded)) continue;
      final live = current[i];
      if (!live.enabled ||
          live.copyWith(strength: original.strength) != original) {
        continue;
      }
      updated ??= [...current];
      updated[i] = live.withEncodedVibe(
        encoded.vibeEncoding,
        model: resolvedModel,
      );
    }
    if (updated != null) {
      state = state.copyWith(vibeReferencesV4: updated);
      _scheduleGenerationStateSave(immediate: true);
    }
  }

  Future<List<VibeReference>> ensureVibeReferencesEncoded(
    List<VibeReference> vibes, {
    String? model,
    ImageParams? requestParams,
    bool syncCurrentState = true,
    bool Function()? isCurrent,
  }) async {
    if (vibes.isEmpty) {
      return vibes;
    }

    final resolvedModel = model ?? requestParams?.model ?? state.model;
    final spec = ModelSpecs.of(resolvedModel);
    final effective = effectiveVibeReferences(
      (requestParams ?? state).copyWith(
        model: resolvedModel,
        vibeReferencesV4: vibes,
      ),
      spec,
    );
    if (!spec.encodedVibes || effective.isEmpty) return vibes;
    var changed = false;
    final encodedVibes = <VibeReference>[];
    final completedEncodings = <int, String>{};

    for (var i = 0; i < vibes.length; i++) {
      final vibe = vibes[i];
      if (_isDisposed || isCurrent?.call() == false) return vibes;
      if (!vibe.enabled || !vibe.needsEncodingForModel(resolvedModel)) {
        if (vibe.enabled && vibe.vibeEncoding.isNotEmpty) {
          completedEncodings[i] = vibe.vibeEncoding;
        }
        encodedVibes.add(vibe);
        continue;
      }

      final rawImageData = vibe.rawImageData;
      if (rawImageData == null || rawImageData.isEmpty) {
        encodedVibes.add(vibe);
        continue;
      }

      final cachedEncoding = getCachedVibeEncoding(
        rawImageData,
        model: resolvedModel,
        informationExtracted: vibe.infoExtracted,
      );
      if (cachedEncoding != null && cachedEncoding.isNotEmpty) {
        encodedVibes.add(
          vibe.withEncodedVibe(cachedEncoding, model: resolvedModel),
        );
        completedEncodings[i] = cachedEncoding;
        changed = true;
        continue;
      }

      final String? encoding;
      try {
        encoding = await _encodeVibeWithCacheOrThrow(
          rawImageData,
          model: resolvedModel,
          informationExtracted: vibe.infoExtracted,
          vibeName: vibe.displayName,
          isCurrent: isCurrent,
        );
      } catch (error, stackTrace) {
        if (_isDisposed || isCurrent?.call() == false) return vibes;
        AppLogger.e(
          'Vibe 编码失败: ${vibe.displayName}',
          error,
          stackTrace,
          'VibeCache',
        );
        if (changed && syncCurrentState) {
          _syncEncodedVibesToDraft(
            originalVibes: vibes,
            encodedVibes: encodedVibes,
            resolvedModel: resolvedModel,
          );
        }
        throw VibeEncodingFailure.from(
          error,
          vibeIndex: i,
          vibeName: vibe.displayName,
          vibeEncodingMap: completedEncodings,
        );
      }
      if (_isDisposed || isCurrent?.call() == false) return vibes;
      if (encoding != null && encoding.trim().isNotEmpty) {
        encodedVibes.add(vibe.withEncodedVibe(encoding, model: resolvedModel));
        completedEncodings[i] = encoding;
        changed = true;
      } else {
        if (changed && syncCurrentState) {
          _syncEncodedVibesToDraft(
            originalVibes: vibes,
            encodedVibes: encodedVibes,
            resolvedModel: resolvedModel,
          );
        }
        throw VibeEncodingFailure.emptyResult(
          vibeIndex: i,
          vibeName: vibe.displayName,
          vibeEncodingMap: completedEncodings,
        );
      }
    }

    if (changed && syncCurrentState) {
      _syncEncodedVibesToDraft(
        originalVibes: vibes,
        encodedVibes: encodedVibes,
        resolvedModel: resolvedModel,
      );
    }

    return changed ? encodedVibes : vibes;
  }

  /// 为库内“显式保存参数”准备持久化后的 Vibe 数据。
  ///
  /// 只有用户明确点击保存时才应调用这条链。若当前条目可重新编码，且：
  /// 1. 还没有编码，或
  /// 2. 信息提取发生变化
  /// 则会先生成新编码，再返回用于落文件的完整 Vibe 数据。
  Future<VibeReference?> prepareVibeForLibraryParamSave(
    VibeReference vibe, {
    required double strength,
    required double infoExtracted,
    String? model,
  }) async {
    final resolvedModel = model ?? state.model;
    final nextStrength = VibeReference.sanitizeStrength(strength);
    final nextInfoExtracted = VibeReference.sanitizeInfoExtracted(
      infoExtracted,
    );
    final nextVibe = vibe.copyWith(
      strength: nextStrength,
      infoExtracted: nextInfoExtracted,
    );

    final shouldEncode =
        nextVibe.needsEncodingForModel(resolvedModel) ||
        (nextVibe.canReencodeFromRawSource &&
            nextInfoExtracted != vibe.infoExtracted);
    if (!shouldEncode) {
      return nextVibe.normalizedForLibraryStorage();
    }

    final rawImageData = nextVibe.rawImageData;
    if (rawImageData == null || rawImageData.isEmpty) {
      return nextVibe;
    }

    final cachedEncoding = getCachedVibeEncoding(
      rawImageData,
      model: resolvedModel,
      informationExtracted: nextInfoExtracted,
    );
    final encoding =
        cachedEncoding ??
        await encodeVibeWithCache(
          rawImageData,
          model: resolvedModel,
          informationExtracted: nextInfoExtracted,
          vibeName: nextVibe.displayName,
        );
    if (encoding == null || encoding.isEmpty) {
      return null;
    }

    return nextVibe.withEncodedVibe(encoding, model: resolvedModel);
  }

  /// 清空编码缓存
  void clearVibeEncodingCache() {
    _vibeEncodingCache.clear();
    AppLogger.i('Vibe 编码缓存已清空', 'VibeCache');
  }

  /// 批量添加 V4 Vibe 参考
  /// 如果 vibe 已存在，会移除旧的并添加新的（调整顺序）
  void addVibeReferences(List<VibeReference> vibes, {bool recordUsage = true}) {
    final span = VibePerformanceDiagnostics.start(
      'generation.addVibeReferences',
      details: {
        'inputVibes': vibes.length,
        'recordUsage': recordUsage,
        'existingVibes': state.vibeReferencesV4.length,
      },
    );
    var toAddCount = 0;
    var toReorderCount = 0;
    var addedCount = 0;
    var finalCount = state.vibeReferencesV4.length;
    try {
      // 分批处理：先找出已存在的和新的
      final toReorder = <VibeReference>[];
      final toAdd = <VibeReference>[];

      for (final vibe in vibes) {
        final existingIndex = _findVibeIndex(state.vibeReferencesV4, vibe);
        if (existingIndex >= 0) {
          toReorder.add(vibe);
        } else {
          toAdd.add(vibe);
        }
      }
      toAddCount = toAdd.length;
      toReorderCount = toReorder.length;

      // 如果没有需要处理的，直接返回
      if (toReorder.isEmpty && toAdd.isEmpty) return;

      // 构建新列表：移除已存在的，添加所有新的（调整顺序）
      var newVibes = [...state.vibeReferencesV4];

      // 先移除需要调整顺序的
      for (final vibe in toReorder) {
        final index = _findVibeIndex(newVibes, vibe);
        if (index >= 0) {
          newVibes = [
            ...newVibes.sublist(0, index),
            ...newVibes.sublist(index + 1),
          ];
        }
      }

      // 添加所有新的（先添加 toAdd，再添加 toReorder 到末尾）
      final availableSlots = max(0, maxVibeReferences - newVibes.length);
      final canAdd = toAdd.take(availableSlots).toList();
      addedCount = canAdd.length + toReorder.length;
      newVibes = [...newVibes, ...canAdd, ...toReorder];

      // 限制最多 16 个（如果超过，保留后 16 个）
      if (newVibes.length > maxVibeReferences) {
        newVibes = newVibes.sublist(newVibes.length - maxVibeReferences);
      }

      for (final vibe in newVibes) {
        _primeVibeEncodingCache(vibe);
      }

      // 更新状态
      state = state.copyWith(vibeReferencesV4: newVibes);
      finalCount = newVibes.length;
      _scheduleGenerationStateSave(immediate: true);

      if (recordUsage) {
        // 记录使用
        for (final vibe in [...canAdd, ...toReorder]) {
          _recordVibeUsage(vibe);
        }
      }
    } finally {
      span.finish(
        details: {
          'toAdd': toAddCount,
          'toReorder': toReorderCount,
          'added': addedCount,
          'finalVibes': finalCount,
        },
      );
    }
  }

  /// 在列表中查找相同的 vibe 的索引
  /// 返回索引，如果没有找到返回 -1
  int _findVibeIndex(List<VibeReference> vibes, VibeReference target) {
    for (var i = 0; i < vibes.length; i++) {
      final vibe = vibes[i];
      // 如果 vibeEncoding 不为空，比较编码
      if (target.vibeEncoding.isNotEmpty && vibe.vibeEncoding.isNotEmpty) {
        if (vibe.vibeEncoding == target.vibeEncoding) {
          return i;
        }
      }
      // 对于原始图片，比较图片哈希
      else if (target.rawImageData != null && vibe.rawImageData != null) {
        if (_calculateImageHash(vibe.rawImageData!) ==
            _calculateImageHash(target.rawImageData!)) {
          return i;
        }
      }
      // 其他情况比较 displayName
      else if (vibe.displayName == target.displayName) {
        return i;
      }
    }
    return -1;
  }

  /// 移除 V4 Vibe 参考
  void removeVibeReference(int index) {
    if (index < 0 || index >= state.vibeReferencesV4.length) return;
    final newList = [...state.vibeReferencesV4];
    newList.removeAt(index);
    state = state.copyWith(vibeReferencesV4: newList);
    _scheduleGenerationStateSave(immediate: true);
  }

  /// 更新 V4 Vibe 参考配置
  void updateVibeReference(
    int index, {
    double? strength,
    double? infoExtracted,
    String? vibeEncoding, // 新增：编码哈希
    bool? enabled,
  }) {
    if (index < 0 || index >= state.vibeReferencesV4.length) return;
    final newList = [...state.vibeReferencesV4];
    final current = newList[index];
    final nextStrength = strength != null
        ? VibeReference.sanitizeStrength(strength)
        : current.strength;
    final nextInfoExtracted = infoExtracted != null
        ? VibeReference.sanitizeInfoExtracted(infoExtracted)
        : current.infoExtracted;
    final infoChanged = nextInfoExtracted != current.infoExtracted;
    String nextEncoding;
    String? nextEncodingModel = current.encodingModel;
    if (vibeEncoding != null) {
      nextEncoding = vibeEncoding;
      nextEncodingModel = vibeEncoding.isEmpty ? null : state.model;
    } else if (infoChanged && current.canReencodeFromRawSource) {
      final rawImageData = current.rawImageData;
      final cachedEncoding = rawImageData == null
          ? null
          : getCachedVibeEncoding(
              rawImageData,
              informationExtracted: nextInfoExtracted,
            );
      nextEncoding = cachedEncoding ?? '';
      nextEncodingModel = cachedEncoding == null ? null : state.model;
    } else {
      nextEncoding = current.vibeEncoding;
    }
    var nextVibe = current.copyWith(
      strength: nextStrength,
      infoExtracted: nextInfoExtracted,
      vibeEncoding: nextEncoding,
      encodingModel: nextEncodingModel,
      enabled: enabled ?? current.enabled,
    );
    if (nextEncoding.isNotEmpty) {
      nextVibe = nextVibe.normalizedForLibraryStorage();
    }
    newList[index] = nextVibe;
    state = state.copyWith(vibeReferencesV4: newList);
    _scheduleGenerationStateSave();
  }

  /// 清除所有 V4 Vibe 参考
  void clearVibeReferences() {
    _restoreSavedVibes = false;
    state = state.copyWith(vibeReferencesV4: []);
    _scheduleGenerationStateSave(immediate: true);
  }

  /// 设置 vibe references（替换现有）
  void setVibeReferences(List<VibeReference> vibes) {
    _restoreSavedVibes = false;
    VibePerformanceDiagnostics.measureSync(
      'generation.setVibeReferences',
      () {
        // 限制最多 16 个
        final limitedVibes = vibes.take(16).toList();
        for (final vibe in limitedVibes) {
          _primeVibeEncodingCache(vibe);
        }
        state = state.copyWith(vibeReferencesV4: limitedVibes);
        _scheduleGenerationStateSave(immediate: true);
      },
      details: {
        'inputVibes': vibes.length,
        'existingVibes': state.vibeReferencesV4.length,
      },
    );
  }

  /// 设置 Vibe 强度标准化开关
  void setNormalizeVibeStrength(bool value) {
    _restoreSavedNormalize = false;
    state = state.copyWith(normalizeVibeStrength: value);
    _scheduleGenerationStateSave(immediate: true);
  }

  // ==================== Vibe Library 操作 ====================

  /// 保存所有当前 Vibes 到库
  ///
  /// [name] 库条目名称
  /// 返回创建的库条目 ID，失败返回 null
  Future<String?> saveCurrentVibesToLibrary(String name) async {
    if (state.vibeReferencesV4.isEmpty) return null;

    try {
      final storageService = ref.read(vibeLibraryStorageServiceProvider);

      // 取第一个 vibe 作为代表（库条目对应单个 vibe）
      // 如果要保存多个 vibes，为每个 vibe 创建单独的条目
      final savedIds = <String>[];

      for (final vibe in state.vibeReferencesV4) {
        final preparedVibe = await prepareVibeForLibraryParamSave(
          vibe,
          strength: vibe.strength,
          infoExtracted: vibe.infoExtracted,
          model: state.model,
        );
        if (preparedVibe == null) {
          return null;
        }

        final entry = VibeLibraryEntry.fromVibeReference(
          name: state.vibeReferencesV4.length == 1
              ? name
              : '$name (${vibe.displayName})',
          vibeData: preparedVibe.normalizedForLibraryStorage(),
        );
        await storageService.saveEntry(entry);
        savedIds.add(entry.id);
      }

      AppLogger.i(
        'Saved ${savedIds.length} vibes to library: $name',
        'VibeLibrary',
      );

      // 重新加载最近使用的 vibes
      await loadRecentVibes();

      // 返回第一个条目的 ID
      return savedIds.isNotEmpty ? savedIds.first : null;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to save vibes to library', e, stackTrace);
      return null;
    }
  }

  /// 从库中添加 Vibe
  ///
  /// [entryId] 库条目 ID
  /// 返回是否成功添加
  Future<bool> addVibeFromLibrary(String entryId) async {
    try {
      final storageService = ref.read(vibeLibraryStorageServiceProvider);
      final entry = await storageService.getEntry(entryId);

      if (entry == null) {
        AppLogger.w('Vibe library entry not found: $entryId', 'VibeLibrary');
        return false;
      }

      // 检查是否已达到最大数量限制
      if (state.vibeReferencesV4.length >= 16) {
        AppLogger.w('Maximum vibe references reached (16)', 'VibeLibrary');
        return false;
      }

      // 转换为 VibeReference 并添加
      final vibe = entry.toVibeReference();
      addVibeReference(vibe);

      // 记录使用
      await storageService.incrementUsedCount(entryId);
      await loadRecentVibes();

      AppLogger.i(
        'Added vibe from library: ${entry.displayName}',
        'VibeLibrary',
      );
      return true;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to add vibe from library', e, stackTrace);
      return false;
    }
  }

  /// 使用库中的 Vibe 更新指定位置的 Vibe
  ///
  /// [index] 当前 vibes 列表中的索引
  /// [entryId] 库条目 ID
  /// 返回是否成功更新
  Future<bool> updateVibeFromLibrary(int index, String entryId) async {
    try {
      if (index < 0 || index >= state.vibeReferencesV4.length) {
        AppLogger.w('Invalid vibe index: $index', 'VibeLibrary');
        return false;
      }

      final storageService = ref.read(vibeLibraryStorageServiceProvider);
      final entry = await storageService.getEntry(entryId);

      if (entry == null) {
        AppLogger.w('Vibe library entry not found: $entryId', 'VibeLibrary');
        return false;
      }

      // 转换为 VibeReference
      final vibe = entry.toVibeReference();

      // 更新指定位置的 vibe
      final newList = [...state.vibeReferencesV4];
      newList[index] = vibe;
      state = state.copyWith(vibeReferencesV4: newList);
      _scheduleGenerationStateSave(immediate: true);

      // 记录使用
      await storageService.incrementUsedCount(entryId);
      await loadRecentVibes();

      AppLogger.i(
        'Updated vibe at index $index from library: ${entry.displayName}',
        'VibeLibrary',
      );
      return true;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to update vibe from library', e, stackTrace);
      return false;
    }
  }

  // ==================== Precise Reference 参数 (V4+ 模型) ====================

  /// 添加 Precise Reference
  void addPreciseReference(
    Uint8List image, {
    required PreciseRefType type,
    double strength = 1.0,
    double fidelity = 1.0,
    bool? preferSameOutfit,
    bool isNormalizedPng = false,
  }) {
    if (state.preciseReferences.length >= ModelSpec.maxPreciseReferences) {
      return;
    }
    if (isNormalizedPng) {
      NAIApiUtils.markNormalizedPreciseReferencePng(image);
    }
    _applyPreciseCompatibleState(
      state.copyWith(
        preciseReferences: [
          ...state.preciseReferences,
          PreciseReference(
            image: image,
            type: type,
            strength: strength,
            fidelity: fidelity,
            preferSameOutfit: preferSameOutfit,
          ),
        ],
      ),
    );
    _scheduleGenerationStateSave(immediate: true);
  }

  /// 添加原始图片形式的 Precise Reference，并在后台完成 Director PNG 规范化。
  ///
  /// 原图留在草稿，可按切换后的模型重新处理。预热与请求共享规范化缓存。
  Future<void> addPreciseReferenceFromImage(
    Uint8List image, {
    required PreciseRefType type,
    double strength = 1.0,
    double fidelity = 1.0,
    bool? preferSameOutfit,
    Future<Uint8List> Function(Uint8List)? normalize,
    void Function(PreciseReference before, PreciseReference after)?
    onNormalized,
  }) async {
    if (state.preciseReferences.length >= ModelSpec.maxPreciseReferences) {
      return;
    }
    // A separate byte identity per entry also distinguishes repeated imports of
    // the same source object, without copying its pixels.
    final staged = Uint8List.sublistView(image);
    if (NAIApiUtils.isKnownNormalizedPreciseReferencePng(image)) {
      NAIApiUtils.markNormalizedPreciseReferencePng(staged);
    }
    addPreciseReference(
      staged,
      type: type,
      strength: strength,
      fidelity: fidelity,
      preferSameOutfit: preferSameOutfit,
    );

    final Uint8List normalizedImage;
    try {
      if (normalize == null) {
        await NAIApiUtils.normalizePreciseReferenceForModel(
          staged,
          state.modelSpec,
        );
        return;
      }
      normalizedImage = await NAIApiUtils.normalizePreciseReference(
        staged,
        normalize: normalize,
      );
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to normalize precise reference image',
        e,
        stackTrace,
        'GenerationParams',
      );
      return;
    }
    if (_isDisposed) return;
    final index = state.preciseReferences.indexWhere(
      (r) => identical(r.image, staged),
    );
    if (index < 0) return;
    final current = state.preciseReferences[index];

    final newList = [...state.preciseReferences];
    NAIApiUtils.markNormalizedPreciseReferencePng(normalizedImage);
    NAIApiUtils.retainPreciseReferenceIdentity(staged, normalizedImage);
    final replacement = current.copyWith(image: normalizedImage);
    newList[index] = replacement;
    onNormalized?.call(current, replacement);
    state = state.copyWith(preciseReferences: newList);
    _scheduleGenerationStateSave(immediate: true);
  }

  /// 移除 Precise Reference
  void removePreciseReference(int index) {
    if (index < 0 || index >= state.preciseReferences.length) return;
    final newList = [...state.preciseReferences];
    newList.removeAt(index);
    state = state.copyWith(preciseReferences: newList);
    _scheduleGenerationStateSave(immediate: true);
  }

  /// 更新 Precise Reference 配置
  void updatePreciseReference(
    int index, {
    PreciseRefType? type,
    double? strength,
    double? fidelity,
    bool? enabled,
    bool? preferSameOutfit,
    bool resetPreferSameOutfit = false,
  }) {
    if (index < 0 || index >= state.preciseReferences.length) return;
    final newList = [...state.preciseReferences];
    final current = newList[index];
    newList[index] = current.copyWith(
      type: type ?? current.type,
      strength: strength ?? current.strength,
      fidelity: fidelity ?? current.fidelity,
      enabled: enabled ?? current.enabled,
      preferSameOutfit:
          preferSameOutfit ??
          (resetPreferSameOutfit || (type != null && type != current.type)
              ? null
              : current.preferSameOutfit),
    );
    _applyPreciseCompatibleState(state.copyWith(preciseReferences: newList));
    _scheduleGenerationStateSave();
  }

  /// 更新 Precise Reference 类型
  void updatePreciseReferenceType(int index, PreciseRefType type) {
    updatePreciseReference(index, type: type);
  }

  /// 清除所有 Precise Reference
  void clearPreciseReferences() {
    _restoreSavedPreciseRefs = false;
    state = state.copyWith(preciseReferences: []);
    _scheduleGenerationStateSave(immediate: true);
  }

  // ==================== 状态持久化 ====================

  bool _isSamePreciseReference(PreciseReference left, PreciseReference right) {
    return left.type == right.type &&
        _bytesEqualForGenerationState(left.image, right.image);
  }

  ({List<VibeReference> items, List<String> omittedNames}) _mergeRestoredVibes({
    required List<VibeReference> restored,
    required List<VibeReference> current,
  }) {
    final keptCurrent = current.take(maxVibeReferences).toList();
    final uniqueRestored = <VibeReference>[];
    for (final vibe in restored) {
      if (_findVibeIndex(keptCurrent, vibe) >= 0 ||
          _findVibeIndex(uniqueRestored, vibe) >= 0) {
        continue;
      }
      uniqueRestored.add(vibe);
    }

    final availableForRestored = max(0, maxVibeReferences - keptCurrent.length);
    final keptRestored = uniqueRestored.take(availableForRestored).toList();
    final omittedNames = uniqueRestored
        .skip(availableForRestored)
        .map((vibe) => vibe.displayName)
        .toList();

    return (
      items: [...keptRestored, ...keptCurrent],
      omittedNames: omittedNames,
    );
  }

  ({List<PreciseReference> items, int omittedCount})
  _mergeRestoredPreciseReferences({
    required List<PreciseReference> restored,
    required List<PreciseReference> current,
  }) {
    const limit = ModelSpec.maxPreciseReferences;
    final keptCurrent = current.take(limit).toList();
    final candidateRestored = <PreciseReference>[];
    for (final reference in restored) {
      final matchesCurrent = keptCurrent.any(
        (existing) => _isSamePreciseReference(existing, reference),
      );
      if (matchesCurrent) {
        continue;
      }
      candidateRestored.add(reference);
    }

    final availableForRestored = max(0, limit - keptCurrent.length);
    final keptRestored = candidateRestored.take(availableForRestored).toList();
    final omittedCount = max(0, candidateRestored.length - keptRestored.length);

    return (
      items: [...keptRestored, ...keptCurrent],
      omittedCount: omittedCount,
    );
  }

  /// 保存当前 Vibe 和精准参考状态
  Future<void> saveGenerationState() async {
    flushPromptPersist();
    _generationStateSaveDebounceTimer?.cancel();
    _generationStateSaveDebounceTimer = null;
    await restoreGenerationState();
    if (_isDisposed || !_hasRestoredGenerationState) {
      return;
    }

    while (!_isDisposed) {
      final activeSave = _generationStateSaveInFlight;
      if (activeSave != null) {
        _hasQueuedGenerationStateSave = true;
        await VibePerformanceDiagnostics.measure(
          'generation.awaitActiveStateSave',
          () async => activeSave,
          details: {
            'vibes': state.vibeReferencesV4.length,
            'preciseRefs': state.preciseReferences.length,
          },
        );
        if (!_hasQueuedGenerationStateSave) {
          return;
        }
        continue;
      }

      final saveOperation = _runGenerationStateSaveLoop();
      _generationStateSaveInFlight = saveOperation;
      try {
        await saveOperation;
      } finally {
        if (identical(_generationStateSaveInFlight, saveOperation)) {
          _generationStateSaveInFlight = null;
        }
      }
      if (!_hasQueuedGenerationStateSave) {
        return;
      }
    }
  }

  Future<void> _runGenerationStateSaveLoop() async {
    final span = VibePerformanceDiagnostics.start(
      'generation.runStateSaveLoop',
      details: {
        'vibes': state.vibeReferencesV4.length,
        'preciseRefs': state.preciseReferences.length,
      },
    );
    var iterations = 0;
    try {
      do {
        iterations++;
        await Future<void>.delayed(Duration.zero);
        _hasQueuedGenerationStateSave = false;
        if (_isRestoringGenerationState || _isDisposed) {
          return;
        }

        final attemptRevision = _generationStateDirtyRevision;
        await _saveGenerationStateSnapshot(attemptRevision);
        if (!_isDisposed && _generationStateDirtyRevision > attemptRevision) {
          _hasQueuedGenerationStateSave = true;
        }
      } while (!_isDisposed && _hasQueuedGenerationStateSave);
    } finally {
      span.finish(
        details: {
          'iterations': iterations,
          'queuedAgain': _hasQueuedGenerationStateSave,
        },
      );
    }
  }

  Future<void> _saveGenerationStateSnapshot(int snapshotRevision) async {
    if (_isDisposed) {
      return;
    }

    final span = VibePerformanceDiagnostics.start(
      'generation.saveStateSnapshot',
      details: {
        'vibes': state.vibeReferencesV4.length,
        'preciseRefs': state.preciseReferences.length,
      },
    );
    var jsonChars = 0;
    try {
      final saveInput = _buildGenerationStateSaveInput(
        vibeReferences: state.vibeReferencesV4,
        preciseReferences: state.preciseReferences,
        normalizeVibeStrength: state.normalizeVibeStrength,
      );
      final stateJson = await Isolate.run(
        () => _encodeGenerationStateJson(saveInput),
      );
      jsonChars = stateJson.length;

      // 编码期间若已销毁或产生了更新的编辑，放弃写入过时快照，交由下一轮或销毁刷盘落盘最新状态。
      if (_isDisposed || _generationStateDirtyRevision != snapshotRevision) {
        if (!_isDisposed) {
          _hasQueuedGenerationStateSave = true;
        }
        return;
      }

      await _vibeStorage.saveGenerationStateJson(stateJson);
      if (!_isDisposed) referenceStorageFailed.value = false;
      if (snapshotRevision > _generationStatePersistedRevision) {
        _generationStatePersistedRevision = snapshotRevision;
      }

      AppLogger.d('Generation state saved', 'GenerationParams');
    } catch (e, stackTrace) {
      if (!_isDisposed) referenceStorageFailed.value = true;
      AppLogger.e('Failed to save generation state', e, stackTrace);
    } finally {
      span.finish(details: {'jsonChars': jsonChars});
    }
  }

  Future<void> _handleCorruptGenerationState({
    required String? rawContent,
    required Object error,
    required StackTrace stackTrace,
  }) async {
    AppLogger.e('Corrupt generation state detected', error, stackTrace);
    final backupPath = await _vibeStorage.quarantineCorruptGenerationState(
      rawContent: rawContent,
    );
    if (_isDisposed) return;

    if (backupPath == null) {
      // Never unblock writes until the unreadable original is safe.
      referenceStorageFailed.value = true;
      return;
    }
    _lastGenerationStateRestoreReport = GenerationStateRestoreReport(
      corruptBackupPath: backupPath,
      corruptReason: error.toString(),
    );
    _hasRestoredGenerationState = true;
    _recordGenerationStateSnapshot(dirty: false);
    AppLogger.w(
      'Corrupt generation state quarantined to $backupPath',
      'GenerationParams',
    );
  }

  /// 恢复保存的 Vibe 和精准参考状态
  Future<void> restoreGenerationState() {
    if (_hasRestoredGenerationState || _isDisposed) {
      return Future<void>.value();
    }
    return _generationStateRestoreInFlight ??= _restoreGenerationState()
        .whenComplete(() {
          _generationStateRestoreInFlight = null;
        });
  }

  Future<void> _restoreGenerationState() async {
    final span = VibePerformanceDiagnostics.start('generation.restoreState');
    _isRestoringGenerationState = true;
    var shouldRewriteGenerationState = false;
    var jsonChars = 0;
    var restoredVibeCount = 0;
    var restoredPreciseRefCount = 0;
    String? loadedStateJson;

    try {
      final quarantineBefore = _vibeStorage.quarantinedGenerationStateCount;
      final stateJson = await _vibeStorage.loadGenerationStateJson();
      if (_isDisposed) return;

      if (_vibeStorage.quarantinedGenerationStateCount != quarantineBefore) {
        _lastGenerationStateRestoreReport = GenerationStateRestoreReport(
          corruptBackupPath: _vibeStorage.lastQuarantinedGenerationStatePath,
          corruptReason: 'Generation state file could not be decoded as UTF-8',
        );
        _hasRestoredGenerationState = true;
        _recordGenerationStateSnapshot(dirty: false);
        AppLogger.w(
          'Corrupt generation state quarantined during load: '
              '${_vibeStorage.lastQuarantinedGenerationStatePath}',
          'GenerationParams',
        );
        return;
      }

      if (stateJson == null) {
        _hasRestoredGenerationState = true;
        _recordGenerationStateSnapshot(dirty: false);
        AppLogger.d('No saved generation state found', 'GenerationParams');
        return;
      }
      loadedStateJson = stateJson;
      jsonChars = stateJson.length;

      final stateData = await Isolate.run(
        () => _decodeGenerationStateJson(stateJson),
      );
      if (_isDisposed) return;

      final restoredVibes = <VibeReference>[];
      final vibeRefsData = stateData['vibeReferences'] as List? ?? const [];
      for (var i = 0; i < vibeRefsData.length; i++) {
        final raw = vibeRefsData[i];
        if (raw is! Map) {
          continue;
        }

        final refData = Map<String, dynamic>.from(raw);
        final sourceTypeName = refData['sourceType'] as String?;
        final sourceType = VibeSourceType.values.firstWhere(
          (item) => item.name == sourceTypeName,
          orElse: () => VibeSourceType.rawImage,
        );
        final thumbnailBytes = refData['thumbnail'] as Uint8List?;
        final rawImageBytes = refData['rawImageData'] as Uint8List?;

        restoredVibes.add(
          VibeReference(
            displayName: refData['displayName'] as String? ?? 'Vibe ${i + 1}',
            vibeEncoding: refData['vibeEncoding'] as String? ?? '',
            thumbnail: thumbnailBytes ?? rawImageBytes,
            rawImageData: rawImageBytes,
            strength: (refData['strength'] as num?)?.toDouble() ?? 0.6,
            infoExtracted:
                (refData['infoExtracted'] as num?)?.toDouble() ?? 0.7,
            encodingModel: refData['encodingModel'] as String?,
            sourceType: sourceType,
            enabled: refData['enabled'] as bool? ?? true,
            bundleSource: refData['bundleSource'] as String?,
          ),
        );
      }

      final preciseRefs = <PreciseReference>[];
      final preciseRefsData =
          stateData['preciseReferences'] as List? ?? const [];
      for (final raw in preciseRefsData) {
        if (raw is! Map) {
          continue;
        }

        final refData = Map<String, dynamic>.from(raw);
        final imageBytes = refData['image'] as Uint8List?;
        if (imageBytes == null || imageBytes.isEmpty) {
          continue;
        }

        final parsed = PreciseRefTypeExtension.parseApiCaption(
          refData['type'] as String?,
        );

        final isNormalizedPng = refData['isNormalizedPng'] as bool? ?? false;
        final referenceImage = isNormalizedPng
            ? NAIApiUtils.markNormalizedPreciseReferencePng(imageBytes)
            : imageBytes;

        preciseRefs.add(
          PreciseReference(
            image: referenceImage,
            type: parsed.type,
            preferSameOutfit: refData.containsKey('preferSameOutfit')
                ? refData['preferSameOutfit'] as bool?
                : parsed.preferSameOutfit,
            strength: (refData['strength'] as num?)?.toDouble() ?? 1.0,
            fidelity: (refData['fidelity'] as num?)?.toDouble() ?? 1.0,
            enabled: refData['enabled'] as bool? ?? true,
          ),
        );
      }

      // 合并加载期间的新增项：优先保留当前会话新增/编辑内容，去重并严格遵守上限；
      // 显式替换、清空与开关修改以用户操作为准，避免旧存档覆盖或清空复活。
      final mergedVibesResult = _restoreSavedVibes
          ? _mergeRestoredVibes(
              restored: restoredVibes,
              current: state.vibeReferencesV4,
            )
          : (
              items: state.vibeReferencesV4.take(maxVibeReferences).toList(),
              omittedNames: const <String>[],
            );

      final mergedPreciseResult = _restoreSavedPreciseRefs
          ? _mergeRestoredPreciseReferences(
              restored: preciseRefs,
              current: state.preciseReferences,
            )
          : (
              items: state.preciseReferences
                  .take(ModelSpec.maxPreciseReferences)
                  .toList(),
              omittedCount: 0,
            );

      for (final vibe in mergedVibesResult.items) {
        _primeVibeEncodingCache(vibe);
      }

      _applyPreciseCompatibleState(
        state.copyWith(
          vibeReferencesV4: mergedVibesResult.items,
          preciseReferences: mergedPreciseResult.items,
          normalizeVibeStrength: _restoreSavedNormalize
              ? stateData['normalizeVibeStrength'] as bool? ?? true
              : state.normalizeVibeStrength,
        ),
      );
      _recordGenerationStateSnapshot(dirty: false);
      restoredVibeCount = restoredVibes.length;
      restoredPreciseRefCount = preciseRefs.length;

      final damaged = stateData['damaged'] == true;
      if (damaged ||
          mergedVibesResult.omittedNames.isNotEmpty ||
          mergedPreciseResult.omittedCount > 0) {
        final backup = await _vibeStorage.backupGenerationStateBeforeRewrite(
          stateJson,
          damaged: damaged,
        );
        if (_isDisposed) return;
        _lastGenerationStateRestoreReport = GenerationStateRestoreReport(
          overflowBackupPath: damaged ? null : backup,
          corruptBackupPath: damaged ? backup : null,
          omittedVibeNames: List<String>.unmodifiable(
            mergedVibesResult.omittedNames,
          ),
          omittedPreciseReferenceCount: mergedPreciseResult.omittedCount,
        );
        AppLogger.w(
          'Generation state restore omitted '
              '${mergedVibesResult.omittedNames.length} vibe(s) '
              '(${mergedVibesResult.omittedNames.join(', ')}) and '
              '${mergedPreciseResult.omittedCount} precise reference(s) '
              'to preserve in-flight edits within capacity limits',
          'GenerationParams',
        );
      } else {
        _lastGenerationStateRestoreReport = null;
      }

      _hasRestoredGenerationState = true;
      // Do not rewrite an unchanged, healthy draft just because it was opened.
      shouldRewriteGenerationState =
          _lastGenerationStateRestoreReport != null ||
          stateData['legacy'] == true ||
          _generationStateDirtyRevision > 0;

      AppLogger.d(
        'Generation state restored: ${mergedVibesResult.items.length} vibes, '
            '${mergedPreciseResult.items.length} precise refs',
        'GenerationParams',
      );
    } on FormatException catch (e, stackTrace) {
      await _handleCorruptGenerationState(
        rawContent: loadedStateJson,
        error: e,
        stackTrace: stackTrace,
      );
    } on TypeError catch (e, stackTrace) {
      await _handleCorruptGenerationState(
        rawContent: loadedStateJson,
        error: e,
        stackTrace: stackTrace,
      );
    } catch (e, stackTrace) {
      if (!_isDisposed) referenceStorageFailed.value = true;
      AppLogger.e('Failed to restore generation state', e, stackTrace);
    } finally {
      _isRestoringGenerationState = false;
      if ((shouldRewriteGenerationState || _hasQueuedGenerationStateSave) &&
          _hasRestoredGenerationState &&
          !_isDisposed) {
        unawaited(saveGenerationState());
      }
      span.finish(
        details: {
          'jsonChars': jsonChars,
          'restoredVibes': restoredVibeCount,
          'restoredPreciseRefs': restoredPreciseRefCount,
          'rewriteQueued': shouldRewriteGenerationState,
        },
      );
    }
  }

  // ==================== 多角色参数 (V4 模型) ====================

  /// 添加角色
  void addCharacter(CharacterPrompt character) {
    state = state.copyWith(characters: [...state.characters, character]);
  }

  /// 移除角色
  void removeCharacter(int index) {
    if (index < 0 || index >= state.characters.length) return;
    final newList = [...state.characters];
    newList.removeAt(index);
    state = state.copyWith(characters: newList);
  }

  /// 更新角色
  void updateCharacter(int index, CharacterPrompt character) {
    if (index < 0 || index >= state.characters.length) return;
    final newList = [...state.characters];
    newList[index] = character;
    state = state.copyWith(characters: newList);
  }

  /// 清除所有角色
  void clearCharacters() {
    state = state.copyWith(characters: []);
  }

  /// 更新生成数量
  void updateNSamples(int nSamples) {
    // 严格遵守单次人工点击 = 单次请求，不再允许重复请求循环。
    state = state.copyWith(nSamples: 1);
  }

  // ==================== 高级参数 ====================

  /// 更新 UC 预设
  void updateUcPreset(int ucPreset) {
    final presetType = UcPresets.getPresetTypeFromInt(ucPreset);
    state = state.copyWith(ucPreset: UcPresets.toApiValue(presetType));
    ref.read(ucPresetNotifierProvider.notifier).setPresetType(presetType);
  }

  /// 更新原生质量词档位，并同步 UI 预设状态。
  void updateQualityPreset(QualityTagPreset preset) {
    state = state.copyWith(
      qualityToggle: preset != QualityTagPreset.none,
      qualityTagPreset: preset,
    );
    final qualityPreset = ref.read(qualityPresetNotifierProvider.notifier);
    switch (preset) {
      case QualityTagPreset.standard:
        qualityPreset.setNaiDefault();
      case QualityTagPreset.light:
        qualityPreset.setNaiLight();
      case QualityTagPreset.none:
        qualityPreset.setNone();
    }
  }

  /// 选择自定义质量词；内容显式拼入 prompt，原生质量预设关闭。
  void updateCustomQualityPreset(String entryId) {
    state = state.copyWith(
      qualityToggle: false,
      qualityTagPreset: QualityTagPreset.none,
    );
    ref.read(qualityPresetNotifierProvider.notifier).setCustomEntry(entryId);
  }

  /// 旧布尔兼容入口：true/false 固定映射为 Standard/None。
  void updateQualityToggle(bool qualityToggle) {
    updateQualityPreset(
      qualityToggle ? QualityTagPreset.standard : QualityTagPreset.none,
    );
  }

  /// 更新多样性增强 (V4+)
  void updateVarietyPlus(bool varietyPlus) {
    state = state.copyWith(varietyPlus: varietyPlus);
    _storage.setLastVarietyPlus(varietyPlus);
  }

  /// 更新透明背景开关（V5 专属）
  void updateTransparentBackground(bool transparentBackground) {
    state = state.copyWith(transparentBackground: transparentBackground);
    _storage.setLastTransparentBackground(transparentBackground);
  }

  /// 更新增强工作流标记（请求层用，非 Max 增强注入防糊词）
  void updateEnhanceWorkflow(bool enhanceWorkflow) {
    state = state.copyWith(enhanceWorkflow: enhanceWorkflow);
  }

  /// 更新增强 Max✨ 档标记（请求携带 upscaled_enhance）
  void updateUpscaledEnhance(bool upscaledEnhance) {
    state = state.copyWith(upscaledEnhance: upscaledEnhance);
  }

  /// 更新 Decrisp (V3 模型)
  void updateDecrisp(bool decrisp) {
    state = state.copyWith(decrisp: decrisp);
  }

  /// 更新使用坐标模式 (V4+ 多角色)
  void updateUseCoords(bool useCoords) {
    state = state.copyWith(useCoords: useCoords);
  }

  /// 更新添加原始图像
  void updateAddOriginalImage(bool addOriginalImage) {
    state = state.copyWith(addOriginalImage: addOriginalImage);
  }

  // ==================== 面板展开状态管理 ====================

  /// 加载面板展开状态
  Future<void> loadPanelStates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final advancedExpanded = prefs.getBool(
        'generation_advanced_options_expanded',
      );
      if (advancedExpanded != null) {
        state = state.copyWith(advancedOptionsExpanded: advancedExpanded);
      }
    } catch (e) {
      AppLogger.e('Failed to load panel states', e);
    }
  }

  /// 保存面板展开状态
  Future<void> savePanelStates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(
        'generation_advanced_options_expanded',
        state.advancedOptionsExpanded,
      );
    } catch (e) {
      AppLogger.e('Failed to save panel states', e);
    }
  }

  /// 切换高级选项面板展开状态
  Future<void> toggleAdvancedOptionsExpanded() async {
    final newState = !state.advancedOptionsExpanded;
    state = state.copyWith(advancedOptionsExpanded: newState);
    await savePanelStates();
  }

  /// 设置高级选项面板展开状态
  Future<void> setAdvancedOptionsExpanded(bool expanded) async {
    state = state.copyWith(advancedOptionsExpanded: expanded);
    await savePanelStates();
  }
}

Map<String, Object?> _buildGenerationStateSaveInput({
  required List<VibeReference> vibeReferences,
  required List<PreciseReference> preciseReferences,
  required bool normalizeVibeStrength,
}) {
  return {
    'vibeReferences': vibeReferences
        .take(GenerationParamsNotifier.maxVibeReferences)
        .map((vibe) {
          return <String, Object?>{
            'displayName': vibe.displayName,
            'vibeEncoding': vibe.vibeEncoding,
            'strength': vibe.strength,
            'infoExtracted': vibe.infoExtracted,
            'encodingModel': vibe.encodingModel,
            'sourceType': vibe.sourceType.name,
            'enabled': vibe.enabled,
            'bundleSource': vibe.bundleSource,
            'thumbnail': vibe.thumbnail,
            'rawImageData': vibe.rawImageData,
          };
        })
        .toList(growable: false),
    'preciseReferences': preciseReferences
        .take(ModelSpec.maxPreciseReferences)
        .map((reference) {
          return <String, Object?>{
            'type': reference.type.toApiString(
              preferSameOutfit: reference.preferSameOutfit,
            ),
            'preferSameOutfit': reference.preferSameOutfit,
            'strength': reference.strength,
            'fidelity': reference.fidelity,
            'enabled': reference.enabled,
            'image': reference.image,
            'isNormalizedPng': NAIApiUtils.isKnownNormalizedPreciseReferencePng(
              reference.image,
            ),
          };
        })
        .toList(growable: false),
    'normalizeVibeStrength': normalizeVibeStrength,
    'savedAt': DateTime.now().toIso8601String(),
  };
}

String _encodeGenerationStateJson(Map<String, Object?> input) {
  final rawVibes = input['vibeReferences'] as List? ?? const [];
  final vibeReferences = rawVibes
      .whereType<Map>()
      .map((raw) {
        final thumbnail = raw['thumbnail'] as Uint8List?;
        final rawImageData = raw['rawImageData'] as Uint8List?;
        final previewBytes = thumbnail ?? rawImageData;
        final previewDuplicatesRaw =
            previewBytes != null &&
            rawImageData != null &&
            _bytesEqualForGenerationState(previewBytes, rawImageData);

        return <String, Object?>{
          'displayName': raw['displayName'],
          'vibeEncoding': raw['vibeEncoding'],
          'strength': raw['strength'],
          'infoExtracted': raw['infoExtracted'],
          'encodingModel': raw['encodingModel'],
          'sourceType': raw['sourceType'],
          'enabled': raw['enabled'] as bool? ?? true,
          'bundleSource': raw['bundleSource'],
          'thumbnailBase64': previewBytes != null && !previewDuplicatesRaw
              ? base64Encode(previewBytes)
              : null,
          'rawImageDataBase64': rawImageData != null
              ? base64Encode(rawImageData)
              : null,
        };
      })
      .toList(growable: false);

  final rawPreciseRefs = input['preciseReferences'] as List? ?? const [];
  final preciseReferences = rawPreciseRefs
      .whereType<Map>()
      .map((raw) {
        final image = raw['image'] as Uint8List?;
        return <String, Object?>{
          'type': raw['type'],
          'preferSameOutfit': raw['preferSameOutfit'],
          'strength': raw['strength'],
          'fidelity': raw['fidelity'],
          'enabled': raw['enabled'] as bool? ?? true,
          'imageBase64': image != null ? base64Encode(image) : null,
          'isNormalizedPng': raw['isNormalizedPng'] as bool? ?? false,
        };
      })
      .toList(growable: false);

  return jsonEncode({
    'vibeReferences': vibeReferences,
    'preciseReferences': preciseReferences,
    'normalizeVibeStrength': input['normalizeVibeStrength'] as bool? ?? true,
    'savedAt': input['savedAt'],
  });
}

Map<String, Object?> _decodeGenerationStateJson(String jsonString) {
  try {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map) {
      throw const FormatException(
        'Generation state root must be a JSON object',
      );
    }
    final rawStateData = Map<String, dynamic>.from(decoded);
    final rawVibesField = rawStateData['vibeReferences'];
    if (rawVibesField != null && rawVibesField is! List) {
      throw const FormatException('vibeReferences must be a JSON array');
    }
    final rawPreciseField = rawStateData['preciseReferences'];
    if (rawPreciseField != null && rawPreciseField is! List) {
      throw const FormatException('preciseReferences must be a JSON array');
    }
    final rawNormalizeField = rawStateData['normalizeVibeStrength'];
    if (rawNormalizeField != null && rawNormalizeField is! bool) {
      throw const FormatException('normalizeVibeStrength must be a boolean');
    }

    var damaged = false;
    Uint8List? decodeBytes(String? value) {
      if (value == null || value.isEmpty) return null;
      try {
        return base64Decode(value);
      } on FormatException {
        damaged = true;
        return null;
      }
    }

    final restoredVibes = <Map<String, Object?>>[];
    final vibeRefsData = rawVibesField as List?;
    if (vibeRefsData != null) {
      for (var i = 0; i < vibeRefsData.length; i++) {
        final raw = vibeRefsData[i];
        if (raw is! Map) {
          damaged = true;
          continue;
        }

        final refData = Map<String, dynamic>.from(raw);
        final thumbnailBytes = decodeBytes(
          refData['thumbnailBase64'] as String?,
        );
        final rawImageBytes = decodeBytes(
          refData['rawImageDataBase64'] as String?,
        );

        restoredVibes.add(<String, Object?>{
          'displayName': refData['displayName'] as String? ?? 'Vibe ${i + 1}',
          'vibeEncoding': refData['vibeEncoding'] as String? ?? '',
          'thumbnail': thumbnailBytes ?? rawImageBytes,
          'rawImageData': rawImageBytes,
          'strength': (refData['strength'] as num?)?.toDouble() ?? 0.6,
          'infoExtracted':
              (refData['infoExtracted'] as num?)?.toDouble() ?? 0.7,
          'encodingModel': refData['encodingModel'] as String?,
          'sourceType': refData['sourceType'] as String?,
          'enabled': refData['enabled'] as bool? ?? true,
          'bundleSource': refData['bundleSource'] as String?,
        });
      }
    } else {
      final legacyVibeEncodings =
          (rawStateData['vibeEntryIds'] as List?)
              ?.whereType<String>()
              .toList() ??
          const <String>[];

      for (var i = 0; i < legacyVibeEncodings.length; i++) {
        final encoding = legacyVibeEncodings[i];
        if (encoding.isEmpty) {
          continue;
        }

        restoredVibes.add(<String, Object?>{
          'displayName': 'Vibe ${i + 1}',
          'vibeEncoding': encoding,
          'sourceType': VibeSourceType.naiv4vibe.name,
          'enabled': true,
        });
      }
    }

    final restoredPreciseRefs = <Map<String, Object?>>[];
    final preciseRefsData = rawPreciseField as List?;
    if (preciseRefsData != null) {
      for (final raw in preciseRefsData) {
        if (raw is! Map) {
          damaged = true;
          continue;
        }

        final refData = Map<String, dynamic>.from(raw);
        final imageBytes = decodeBytes(refData['imageBase64'] as String?);
        if (imageBytes == null || imageBytes.isEmpty) {
          damaged = true;
          continue;
        }

        restoredPreciseRefs.add(<String, Object?>{
          'type': refData['type'] as String?,
          if (refData.containsKey('preferSameOutfit'))
            'preferSameOutfit': refData['preferSameOutfit'] as bool?,
          'strength': (refData['strength'] as num?)?.toDouble() ?? 1.0,
          'fidelity': (refData['fidelity'] as num?)?.toDouble() ?? 1.0,
          'enabled': refData['enabled'] as bool? ?? true,
          'image': (refData['isNormalizedPng'] as bool? ?? false)
              ? NAIApiUtils.markNormalizedPreciseReferencePng(imageBytes)
              : imageBytes,
          'isNormalizedPng': refData['isNormalizedPng'] as bool? ?? false,
        });
      }
    }

    return {
      'damaged': damaged,
      'legacy':
          rawStateData.containsKey('vibeEntryIds') && rawVibesField == null,
      'vibeReferences': restoredVibes,
      'preciseReferences': restoredPreciseRefs,
      'normalizeVibeStrength': rawNormalizeField as bool? ?? true,
    };
  } on FormatException {
    rethrow;
  } on TypeError catch (e) {
    throw FormatException('Invalid generation state field type: $e');
  }
}

bool _bytesEqualForGenerationState(Uint8List left, Uint8List right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;

  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}
