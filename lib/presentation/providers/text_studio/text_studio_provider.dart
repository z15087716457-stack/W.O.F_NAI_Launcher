import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemEvent, Platform;
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/datasources/remote/nai_text_generation_api_service.dart';
import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/services/sillytavern_interop_service.dart';
import '../../../data/services/text_studio_soundscape_engine.dart';
import '../../../data/services/text_studio_storage_service.dart';
import '../../prompt_assistant/models/prompt_assistant_models.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../prompt_assistant/services/opencode_routing.dart';
import '../nai_agent/nai_agent_model_provider.dart';
import 'text_story_pi_bridge.dart';

/// 顶层双工作区模式：图像工作区 vs 文本工作区。
enum StudioWorkspaceMode { image, text }

/// 文本工作区子页面（首位为写作工坊，第二位为互动冒险，彻底分治）。
enum TextStudioSubPage { writing, stories, lorebook, presets }

/// 当前激活的顶层工作区（默认图像工作区，保持既有启动体验）。
final studioWorkspaceModeProvider = StateProvider<StudioWorkspaceMode>(
  (ref) => StudioWorkspaceMode.image,
);

/// 文本工作区当前子页。
final textStudioSubPageProvider = StateProvider<TextStudioSubPage>(
  (ref) => TextStudioSubPage.writing,
);

/// 文本工作区聚合状态。
@immutable
class TextStudioState {
  const TextStudioState({
    this.loaded = false,
    this.loading = false,
    this.stories = const [],
    this.folders = const [],
    this.codexFolders = const [],
    this.lorebooks = const [],
    this.lorebookGroups = const [],
    this.generalAssets = TextGeneralAssetPool.empty,
    this.personas = const [],
    this.regexRules = const [],
    this.directorMacros = TextDirectorMacro.defaults,
    this.customPresets = const [],
    this.customScenarios = const [],
    this.activeStoryId,
    this.readingPrefs = const TextReadingPrefs(),
    this.composerMode = TextComposerMode.doAction,
    this.generating = false,
    this.compacting = false,
    this.refreshingSuggestions = false,
    this.tokensPerSecond = 0,
    this.thinkingText = '',
    this.thinkingCompleted = false,
    this.activeToolSteps = const [],
    this.stagedDeckActionsByStory = const {},
    this.pendingDeckDiscardsByStory = const {},
    this.lastStagePulse,
    this.visualStageLive = TextStageVisualSnapshot.empty,
    this.visualStageRewinding = false,
    this.storageRootPath,
    this.mediaRevision = 0,
    this.lastEvictedImagePaths = const [],
    this.piContextTokens,
    this.piContextWindow,
    this.generationError,
    this.errorMessage,
    this.noticeMessage,
  });

  final bool loaded;
  final bool loading;
  final List<TextStory> stories;
  final List<TextStoryFolder> folders;
  final List<TextCodexFolder> codexFolders;
  final List<TextLorebookEntry> lorebooks;
  final List<TextLorebookGroup> lorebookGroups;
  final TextGeneralAssetPool generalAssets;
  final List<TextPersona> personas;
  final List<TextRegexRule> regexRules;
  final List<TextDirectorMacro> directorMacros;
  final List<TextSamplingPreset> customPresets;
  final List<TextScenarioTemplate> customScenarios;
  final String? activeStoryId;
  final TextReadingPrefs readingPrefs;
  final TextComposerMode composerMode;
  final bool generating;
  final bool compacting;
  final bool refreshingSuggestions;
  final double tokensPerSecond;
  final String thinkingText;
  final bool thinkingCompleted;
  final List<TextStoryToolStep> activeToolSteps;
  final Map<String, List<TextInvokedActionRef>> stagedDeckActionsByStory;
  final Map<String, List<TextDiscardedActionRef>> pendingDeckDiscardsByStory;
  final TextStoryStagePulseEvent? lastStagePulse;
  final TextStageVisualSnapshot visualStageLive;
  final bool visualStageRewinding;
  final String? storageRootPath;
  final int mediaRevision;
  final List<String> lastEvictedImagePaths;
  final int? piContextTokens;
  final int? piContextWindow;
  final String? generationError;
  final String? errorMessage;
  final String? noticeMessage;

  TextStory? get activeStory {
    if (stories.isEmpty) return null;
    if (activeStoryId != null) {
      for (final s in stories) {
        if (s.id == activeStoryId) return s;
      }
    }
    return stories.first;
  }

  TextPersona? get defaultPersona {
    for (final p in personas) {
      if (p.isDefault) return p;
    }
    return null;
  }

  TextPersona? resolvePersonaFor(TextStory? story) {
    if (story == null || story.isOfficialEngine) return null;
    final pid = story.personaId;
    if (pid == null || pid.isEmpty) return null;
    for (final p in personas) {
      if (p.id == pid) return p;
    }
    return null;
  }

  TextPersona? get activePersona => resolvePersonaFor(activeStory);

  List<TextPersona> resolveMountedCastFor(TextStory? story) =>
      story == null || story.isOfficialEngine
      ? const []
      : story.resolveMountedCast(personas, lorebookGroups: lorebookGroups);

  List<TextPersona> get activeMountedCast => resolveMountedCastFor(activeStory);

  List<TextStageEntity> resolveStageEntitiesFor(TextStory? story) =>
      story == null || story.isOfficialEngine
      ? const []
      : story.resolveEffectiveStageEntities(
          personas,
          lorebookGroups: lorebookGroups,
        );

  List<TextStageEntity> get activeStageEntities =>
      resolveStageEntitiesFor(activeStory);

  List<TextStageBackdropAsset> resolveBackdropsFor(TextStory? story) =>
      story == null || story.isOfficialEngine
      ? const []
      : story.resolveEffectiveBackdrops(
          lorebookGroups: lorebookGroups,
          generalAssets: generalAssets,
        );

  List<TextStageBackdropAsset> get activeStageBackdrops =>
      resolveBackdropsFor(activeStory);

  List<TextCustomAudioEntry> resolveAudioEntriesFor(TextStory? story) =>
      story == null || story.isOfficialEngine
      ? const []
      : story.resolveEffectiveAudioEntries(
          lorebookGroups: lorebookGroups,
          generalAssets: generalAssets,
        );

  List<TextCustomAudioEntry> get activeAudioEntries =>
      resolveAudioEntriesFor(activeStory);

  bool hasVisualStageAssetsFor(TextStory? story) =>
      story != null &&
      story.isThirdPartyEngine &&
      story.hasAnyVisualStageAssets(
        personas,
        lorebookGroups: lorebookGroups,
        generalAssets: generalAssets,
      );

  List<TextInvokedActionRef> get activeStagedDeckActions {
    final id = activeStory?.id;
    if (id == null) return const [];
    return stagedDeckActionsByStory[id] ?? const [];
  }

  List<TextDiscardedActionRef> get activePendingDeckDiscards {
    final id = activeStory?.id;
    if (id == null) return const [];
    return pendingDeckDiscardsByStory[id] ?? const [];
  }

  TextStudioState copyWith({
    bool? loaded,
    bool? loading,
    List<TextStory>? stories,
    List<TextStoryFolder>? folders,
    List<TextCodexFolder>? codexFolders,
    List<TextLorebookEntry>? lorebooks,
    List<TextLorebookGroup>? lorebookGroups,
    TextGeneralAssetPool? generalAssets,
    List<TextPersona>? personas,
    List<TextRegexRule>? regexRules,
    List<TextDirectorMacro>? directorMacros,
    List<TextSamplingPreset>? customPresets,
    List<TextScenarioTemplate>? customScenarios,
    String? activeStoryId,
    bool clearActiveStoryId = false,
    TextReadingPrefs? readingPrefs,
    TextComposerMode? composerMode,
    bool? generating,
    bool? compacting,
    bool? refreshingSuggestions,
    double? tokensPerSecond,
    String? thinkingText,
    bool? thinkingCompleted,
    List<TextStoryToolStep>? activeToolSteps,
    Map<String, List<TextInvokedActionRef>>? stagedDeckActionsByStory,
    Map<String, List<TextDiscardedActionRef>>? pendingDeckDiscardsByStory,
    TextStoryStagePulseEvent? lastStagePulse,
    bool clearLastStagePulse = false,
    TextStageVisualSnapshot? visualStageLive,
    bool? visualStageRewinding,
    String? storageRootPath,
    int? mediaRevision,
    List<String>? lastEvictedImagePaths,
    int? piContextTokens,
    int? piContextWindow,
    bool clearPiContextUsage = false,
    String? generationError,
    bool clearGenerationError = false,
    String? errorMessage,
    bool clearError = false,
    String? noticeMessage,
    bool clearNotice = false,
  }) => TextStudioState(
    loaded: loaded ?? this.loaded,
    loading: loading ?? this.loading,
    stories: stories ?? this.stories,
    folders: folders ?? this.folders,
    codexFolders: codexFolders ?? this.codexFolders,
    lorebooks: lorebooks ?? this.lorebooks,
    lorebookGroups: lorebookGroups ?? this.lorebookGroups,
    generalAssets: generalAssets ?? this.generalAssets,
    personas: personas ?? this.personas,
    regexRules: regexRules ?? this.regexRules,
    directorMacros: directorMacros ?? this.directorMacros,
    customPresets: customPresets ?? this.customPresets,
    customScenarios: customScenarios ?? this.customScenarios,
    activeStoryId: clearActiveStoryId
        ? null
        : (activeStoryId ?? this.activeStoryId),
    readingPrefs: readingPrefs ?? this.readingPrefs,
    composerMode: composerMode ?? this.composerMode,
    generating: generating ?? this.generating,
    compacting: compacting ?? this.compacting,
    refreshingSuggestions:
        refreshingSuggestions ?? this.refreshingSuggestions,
    tokensPerSecond: tokensPerSecond ?? this.tokensPerSecond,
    thinkingText: thinkingText ?? this.thinkingText,
    thinkingCompleted: thinkingCompleted ?? this.thinkingCompleted,
    activeToolSteps: activeToolSteps ?? this.activeToolSteps,
    stagedDeckActionsByStory:
        stagedDeckActionsByStory ?? this.stagedDeckActionsByStory,
    pendingDeckDiscardsByStory:
        pendingDeckDiscardsByStory ?? this.pendingDeckDiscardsByStory,
    lastStagePulse: clearLastStagePulse
        ? null
        : (lastStagePulse ?? this.lastStagePulse),
    visualStageLive: visualStageLive ?? this.visualStageLive,
    visualStageRewinding: visualStageRewinding ?? this.visualStageRewinding,
    storageRootPath: storageRootPath ?? this.storageRootPath,
    mediaRevision: mediaRevision ?? this.mediaRevision,
    lastEvictedImagePaths: lastEvictedImagePaths ?? this.lastEvictedImagePaths,
    piContextTokens: clearPiContextUsage
        ? null
        : (piContextTokens ?? this.piContextTokens),
    piContextWindow: clearPiContextUsage
        ? null
        : (piContextWindow ?? this.piContextWindow),
    generationError: clearGenerationError
        ? null
        : (generationError ?? this.generationError),
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
  );
}

/// 文本工作区状态控制器（首次进入文本工作区时惰性初始化）。
class TextStudioController extends StateNotifier<TextStudioState> {
  TextStudioController({
    required TextStudioStorageService storage,
    required NaiTextGenerationApiService api,
    required Future<String?> Function(String providerId) readExternalApiKey,
    required List<TextModelOption> Function() readAvailableModels,
    Future<Map<String, String>> Function(String providerId)?
    readExternalHeaders,
    Future<({Map<String, String> headers, Map<String, dynamic> body})> Function(
      String providerId,
      String modelId,
    )?
    readModelRequestOverrides,
    TextStoryPiEngineBridge? piBridge,
    TextSoundscapeController? soundscape,
    DateTime Function()? now,
    bool? enableExternalWatch,
    Duration externalWatchDebounce = const Duration(milliseconds: 350),
  }) : _storage = storage,
       _api = api,
       _readExternalApiKey = readExternalApiKey,
       _readAvailableModels = readAvailableModels,
       _readExternalHeaders = readExternalHeaders,
       _readModelRequestOverrides = readModelRequestOverrides,
       _piBridge = piBridge,
       _soundscape = soundscape,
       _now = now ?? DateTime.now,
       _enableExternalWatch =
           enableExternalWatch ?? !Platform.environment.containsKey('FLUTTER_TEST'),
       _externalWatchDebounceDuration = externalWatchDebounce,
       super(const TextStudioState());

  final TextStudioStorageService _storage;
  final NaiTextGenerationApiService _api;
  final Future<String?> Function(String providerId) _readExternalApiKey;
  final List<TextModelOption> Function() _readAvailableModels;
  final Future<Map<String, String>> Function(String providerId)?
  _readExternalHeaders;
  final Future<({Map<String, String> headers, Map<String, dynamic> body})>
  Function(String providerId, String modelId)?
  _readModelRequestOverrides;
  final TextStoryPiEngineBridge? _piBridge;
  final TextSoundscapeController? _soundscape;
  final DateTime Function() _now;
  final bool _enableExternalWatch;
  final Duration _externalWatchDebounceDuration;
  final _uuid = const Uuid();

  StreamSubscription<FileSystemEvent>? _externalWatchSub;
  Timer? _externalWatchDebounce;
  bool _pendingExternalJsonCheck = false;
  bool _pendingExternalAudioRefresh = false;
  final Set<String> _pendingChangedImagePaths = <String>{};
  final Set<String> _pendingChangedAudioPaths = <String>{};
  bool _deferredExternalReload = false;
  Future<bool>? _inFlightReload;

  @override
  set state(TextStudioState value) {
    final wasBusy = super.state.generating || super.state.compacting;
    super.state = value;
    final nowBusy = value.generating || value.compacting;
    if (wasBusy && !nowBusy && _deferredExternalReload) {
      _deferredExternalReload = false;
      unawaited(_processExternalWatchChanges());
    }
  }

  CancelToken? _activeCancelToken;
  StreamSubscription<TextStreamChunk>? _activeSubscription;
  CancelToken? _suggestionsCancelToken;
  Timer? _proactiveTickTimer;
  bool _proactiveForegroundActive = false;
  bool _proactiveTriggerInFlight = false;
  bool _composerHasDraft = false;
  DateTime? _lastComposerTypedAt;
  double _idleElapsedSeconds = 0;
  bool _idleFiredSinceLastInput = false;
  bool _proactiveDirtyRemaining = false;
  final Map<String, int> _lastDeadlineTickSecond = {};
  String? _activeTargetBlockId;
  int? _activeTargetBranchIndex;
  bool _activeHasWrittenContent = false;
  String? _activePiStoryId;
  bool _activePiCancelled = false;
  final Map<String, List<String>> _pendingBlockEdits = {};
  final Map<String, List<TextRollCheckResult>> _turnAutoRolls = {};
  final Set<String> _turnCuratedChoicesStories = <String>{};
  final Set<String> _turnBackdropUpdatedByToolStories = <String>{};
  final Set<String> _turnBgmClearedByToolStories = <String>{};
  int _visualFxSeq = 0;
  ({
    String storyId,
    String? steeringInstruction,
    bool hadPartialContent,
    String userInputText,
    String? playerBlockId,
    bool isOocChat,
    TextComposerMode? inputMode,
    List<TextInvokedActionRef> invokedActions,
    List<TextDiscardedActionRef> discardedActions,
    TextRollCheckResult? rollResultTrigger,
  })?
  _lastFailedRequest;

  Future<void> ensureLoaded() async {
    if (state.loaded || state.loading) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final snap = await _storage.loadAll();
      final rootPath = await _storage.resolveRootDirPath();
      final activeId =
          snap.stories.any((s) => s.id == snap.lastActiveStoryId)
          ? snap.lastActiveStoryId
          : (snap.stories.isNotEmpty ? snap.stories.first.id : null);
      final active = snap.stories
          .where((s) => s.id == activeId)
          .firstOrNull;
      state = state.copyWith(
        loaded: true,
        loading: false,
        stories: snap.stories,
        folders: snap.folders,
        codexFolders: snap.codexFolders,
        lorebooks: snap.lorebooks,
        lorebookGroups: snap.lorebookGroups,
        generalAssets: snap.generalAssets,
        personas: snap.personas,
        regexRules: snap.regexRules,
        directorMacros: snap.directorMacros,
        customPresets: snap.customPresets,
        customScenarios: snap.customScenarios,
        activeStoryId: activeId,
        readingPrefs: snap.readingPrefs,
        composerMode: active?.mode == TextStoryMode.story
            ? TextComposerMode.story
            : TextComposerMode.doAction,
        visualStageRewinding: false,
        storageRootPath: rootPath,
      );
      _syncVisualStageForActiveStory();
      _soundscape?.syncGlobalSoundLibrary(snap.generalAssets);
      _soundscape?.applyPreferences(
        muted: snap.readingPrefs.soundscapeMuted,
        bgmVolume: snap.readingPrefs.bgmVolume,
        ambVolume: snap.readingPrefs.ambVolume,
        sfxVolume: snap.readingPrefs.sfxVolume,
        voiceVolume: snap.readingPrefs.voiceVolume,
      );
      _syncSoundscapeForActiveStory(forceRestore: true);
      _syncProactiveTicker();
      if (_enableExternalWatch) {
        unawaited(_startExternalWatcher());
      }
    } catch (e, s) {
      AppLogger.e('TextStudio load failed', e, s);
      state = state.copyWith(
        loaded: true,
        loading: false,
        errorMessage: e.toString(),
      );
    }
  }

  static const Set<String> _watchedImageExts = {'.png', '.jpg', '.jpeg', '.webp'};
  static const Set<String> _watchedAudioExts = {'.mp3', '.ogg', '.wav', '.flac', '.m4a'};

  Future<void> _startExternalWatcher() async {
    if (!mounted || _externalWatchSub != null) return;
    try {
      final stream = await _storage.watchRootDirectory();
      if (!mounted) return;
      _externalWatchSub = stream.listen(
        _handleExternalFsEvent,
        onError: (Object e) {
          AppLogger.w('TextStudio external watcher error: $e', 'TEXT_STUDIO');
        },
        cancelOnError: false,
      );
    } catch (e) {
      AppLogger.w('TextStudio external watcher unavailable: $e', 'TEXT_STUDIO');
    }
  }

  void _handleExternalFsEvent(FileSystemEvent event) {
    if (!mounted) return;
    final rawPath = event.path;
    if (rawPath.isEmpty) return;
    final lower = rawPath.toLowerCase();
    if (lower.endsWith('.tmp') || lower.endsWith('.jsonl')) return;
    final norm = rawPath.replaceAll('\\', '/');
    if (norm.contains('/workspace/') || norm.contains('/sessions/')) return;

    final baseName = p.basename(rawPath).toLowerCase();
    final ext = p.extension(rawPath).toLowerCase();
    var relevant = false;
    if (TextStudioStorageService.watchedJsonFiles.contains(baseName)) {
      _pendingExternalJsonCheck = true;
      relevant = true;
    } else if (_watchedImageExts.contains(ext)) {
      _pendingChangedImagePaths.add(rawPath);
      relevant = true;
    } else if (_watchedAudioExts.contains(ext)) {
      _pendingChangedAudioPaths.add(rawPath);
      _pendingExternalAudioRefresh = true;
      relevant = true;
    }
    if (!relevant) return;

    _externalWatchDebounce?.cancel();
    _externalWatchDebounce = Timer(_externalWatchDebounceDuration, () {
      if (!mounted) return;
      unawaited(_processExternalWatchChanges());
    });
  }

  Future<void> _processExternalWatchChanges() async {
    if (!mounted || !state.loaded) return;
    if (state.generating || state.compacting) {
      _deferredExternalReload = true;
      return;
    }
    final checkJson = _pendingExternalJsonCheck;
    final refreshAudio = _pendingExternalAudioRefresh;
    final changedImages = _pendingChangedImagePaths.toList(growable: false);
    final changedAudio = _pendingChangedAudioPaths.toList(growable: false);
    _pendingExternalJsonCheck = false;
    _pendingExternalAudioRefresh = false;
    _pendingChangedImagePaths.clear();
    _pendingChangedAudioPaths.clear();

    for (final audioPath in changedAudio) {
      _soundscape?.evictCachedFile(audioPath);
    }

    var jsonReloaded = false;
    if (checkJson) {
      jsonReloaded = await reloadFromDisk();
    }
    if (!mounted) return;
    if (changedImages.isNotEmpty) {
      state = state.copyWith(
        mediaRevision: state.mediaRevision + 1,
        lastEvictedImagePaths: List.unmodifiable(changedImages),
      );
    }
    if (!jsonReloaded && (refreshAudio || changedAudio.isNotEmpty)) {
      _syncSoundscapeForActiveStory(forceRestore: changedAudio.isNotEmpty);
    }
  }

  /// 检查磁盘是否被外部进程（外部 Agent / 脚本 / 跨设备同步）修改，并在安全时机无感热重载。
  /// 返回 `true` 表示确实发生了外部数据重载；Studio 自身落盘或无变化时返回 `false` 零抖动。
  Future<bool> reloadFromDisk({bool force = false}) async {
    if (!mounted || !state.loaded) return false;
    if (state.generating || state.compacting) {
      _pendingExternalJsonCheck = true;
      _deferredExternalReload = true;
      return false;
    }
    final existing = _inFlightReload;
    if (existing != null) {
      final prevResult = await existing;
      if (!mounted || !state.loaded) return prevResult;
      if (!force && !await _storage.hasExternalJsonChanges()) {
        return prevResult;
      }
    }
    final future = _runReloadFromDisk(force: force);
    _inFlightReload = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightReload, future)) {
        _inFlightReload = null;
      }
      if (_pendingExternalJsonCheck &&
          mounted &&
          !state.generating &&
          !state.compacting) {
        unawaited(Future.microtask(_processExternalWatchChanges));
      }
    }
  }

  Future<bool> _runReloadFromDisk({required bool force}) async {
    try {
      if (!force) {
        final changed = await _storage.hasExternalJsonChanges();
        if (!changed || !mounted) return false;
      } else {
        await _storage.flush();
        _soundscape?.evictAllCachedFiles();
      }
      final snap = await _storage.loadAll(allowSeedStarterStories: false);
      if (!mounted) return false;
      if (state.generating || state.compacting) {
        _pendingExternalJsonCheck = true;
        _deferredExternalReload = true;
        return false;
      }
      final failed = snap.failedStores;
      final nextStories = failed.contains('stories')
          ? state.stories
          : snap.stories;
      final nextFolders = failed.contains('folders')
          ? state.folders
          : snap.folders;
      final nextCodexFolders = failed.contains('codex_folders')
          ? state.codexFolders
          : snap.codexFolders;
      final nextLorebooks = failed.contains('lorebooks')
          ? state.lorebooks
          : snap.lorebooks;
      final nextLorebookGroups = failed.contains('lorebook_groups')
          ? state.lorebookGroups
          : snap.lorebookGroups;
      final nextGeneralAssets = failed.contains('general_assets')
          ? state.generalAssets
          : snap.generalAssets;
      final nextPersonas = failed.contains('personas')
          ? state.personas
          : snap.personas;
      final nextRegexRules = failed.contains('regex_rules')
          ? state.regexRules
          : snap.regexRules;
      final nextMacros = failed.contains('macros')
          ? state.directorMacros
          : snap.directorMacros;
      final nextPresets = failed.contains('presets')
          ? state.customPresets
          : snap.customPresets;
      final nextScenarios = failed.contains('scenarios')
          ? state.customScenarios
          : snap.customScenarios;
      final nextPrefs = failed.contains('prefs')
          ? state.readingPrefs
          : snap.readingPrefs;

      final currentActiveId = state.activeStoryId;
      final prevActive = state.activeStory;
      final nextActiveId =
          currentActiveId != null &&
              nextStories.any((s) => s.id == currentActiveId)
          ? currentActiveId
          : (nextStories.any((s) => s.id == snap.lastActiveStoryId)
                ? snap.lastActiveStoryId
                : (nextStories.isNotEmpty ? nextStories.first.id : null));
      final nextActive = nextStories
          .where((s) => s.id == nextActiveId)
          .firstOrNull;
      final activeStoryChanged =
          nextActiveId != currentActiveId ||
          (prevActive != null &&
              nextActive != null &&
              prevActive.blocks.length != nextActive.blocks.length);
      if (activeStoryChanged && nextActiveId != null) {
        _pendingBlockEdits.remove(nextActiveId);
      }
      final composerAllowed = nextActive != null
          ? TextComposerMode.forStoryMode(
              nextActive.mode,
              isThirdParty: nextActive.isThirdPartyEngine,
            )
          : const [TextComposerMode.doAction];
      final nextComposer = composerAllowed.contains(state.composerMode)
          ? state.composerMode
          : composerAllowed.first;

      state = state.copyWith(
        stories: nextStories,
        folders: nextFolders,
        codexFolders: nextCodexFolders,
        lorebooks: nextLorebooks,
        lorebookGroups: nextLorebookGroups,
        generalAssets: nextGeneralAssets,
        personas: nextPersonas,
        regexRules: nextRegexRules,
        directorMacros: nextMacros,
        customPresets: nextPresets,
        customScenarios: nextScenarios,
        activeStoryId: nextActiveId,
        clearActiveStoryId: nextActiveId == null,
        readingPrefs: nextPrefs,
        composerMode: nextComposer,
        clearPiContextUsage: activeStoryChanged,
        mediaRevision: state.mediaRevision + 1,
      );
      _syncVisualStageForActiveStory();
      _soundscape?.syncGlobalSoundLibrary(nextGeneralAssets);
      _soundscape?.applyPreferences(
        muted: nextPrefs.soundscapeMuted,
        bgmVolume: nextPrefs.bgmVolume,
        ambVolume: nextPrefs.ambVolume,
        sfxVolume: nextPrefs.sfxVolume,
        voiceVolume: nextPrefs.voiceVolume,
      );
      _syncSoundscapeForActiveStory(forceRestore: true);
      _syncProactiveTicker();
      return true;
    } catch (e, s) {
      AppLogger.w('TextStudio external reload skipped: $e', 'TEXT_STUDIO');
      AppLogger.d('$s');
      return false;
    }
  }

  List<TextModelOption> get availableModels => _readAvailableModels();

  TextModelOption resolveModelOption(TextStory story) {
    final models = _readAvailableModels();
    for (final m in models) {
      if (story.isOfficialEngine && m.isOfficialNai && m.modelId == story.modelId) {
        return m;
      }
      if (story.isThirdPartyEngine &&
          !m.isOfficialNai &&
          m.providerId == story.providerId &&
          m.modelId == story.modelId) {
        return m;
      }
    }
    // 同引擎兜底：官方故事只回退官方模型，第三方故事只回退第三方模型
    final sameEngine = models.where((m) => m.engine == story.engine).firstOrNull;
    if (sameEngine != null) return sameEngine;
    if (story.isThirdPartyEngine) {
      return TextModelOption(
        modelId: story.modelId,
        displayName: story.modelId,
        badge: 'Third-Party',
        subtitle: '',
        providerId: story.providerId,
        isOfficialNai: false,
      );
    }
    return models.first;
  }

  /// 解析全局行动建议应使用的模型（空或已移除时安全回退当前故事模型）。
  TextModelOption resolveSuggestionsModelOption(TextStory story) {
    final key = state.readingPrefs.suggestionsModelKey.trim();
    if (key.isNotEmpty) {
      final models = _readAvailableModels();
      final matched = models.where((m) => m.selectionKey == key).firstOrNull;
      if (matched != null) return matched;
    }
    return resolveModelOption(story);
  }

  /// 解析组件工匠子代理（Scene Forge）应使用的第三方模型（空或已移除时安全回退当前故事或首个第三方模型）。
  TextModelOption resolveSceneForgeModelOption(TextStory story) {
    final models = _readAvailableModels();
    final key = state.readingPrefs.sceneForgeModelKey.trim();
    if (key.isNotEmpty) {
      final matched = models
          .where((m) => !m.isOfficialNai && m.selectionKey == key)
          .firstOrNull;
      if (matched != null) return matched;
    }
    final current = resolveModelOption(story);
    if (!current.isOfficialNai) return current;
    return models.where((m) => !m.isOfficialNai).firstOrNull ?? current;
  }

  TextContextAssembly? buildActiveContext({String? steeringInstruction}) {
    final story = state.activeStory;
    if (story == null) return null;
    final model = resolveModelOption(story);
    return TextContextAssembly.assemble(
      story: story,
      availableLorebooks: state.lorebooks,
      contextBudget: model.contextLimit,
      steeringInstruction: steeringInstruction,
      persona: state.resolvePersonaFor(story),
    );
  }

  void clearError() => state = state.copyWith(clearError: true);
  void clearGenerationError() {
    _lastFailedRequest = null;
    state = state.copyWith(clearGenerationError: true);
  }
  void clearNotice() => state = state.copyWith(clearNotice: true);

  void _updateActiveStory(
    TextStory Function(TextStory current) transform, {
    bool touchUpdatedAt = true,
  }) {
    final current = state.activeStory;
    if (current == null) return;
    final updated = transform(current).copyWith(
      updatedAt: touchUpdatedAt ? DateTime.now() : current.updatedAt,
    );
    final nextStories = [
      for (final s in state.stories) s.id == current.id ? updated : s,
    ];
    state = state.copyWith(stories: List.unmodifiable(nextStories));
    unawaited(
      _storage.saveStories(nextStories, lastActiveStoryId: state.activeStoryId),
    );
  }

  void selectStory(String storyId) {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    _flushProactiveRemainingToDisk();
    final target = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null) return;
    final allowed = TextComposerMode.forStoryMode(
      target.mode,
      isThirdParty: target.isThirdPartyEngine,
    );
    final nextMode = allowed.contains(state.composerMode)
        ? state.composerMode
        : allowed.first;
    _lastFailedRequest = null;
    _idleElapsedSeconds = 0;
    _idleFiredSinceLastInput = false;
    _lastDeadlineTickSecond.clear();
    state = state.copyWith(
      activeStoryId: target.id,
      composerMode: nextMode,
      activeToolSteps: const [],
      visualStageLive: resolveStoryVisualSnapshot(target),
      visualStageRewinding: false,
      clearPiContextUsage: true,
      clearError: true,
      clearGenerationError: true,
    );
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncProactiveTicker();
    unawaited(
      _storage.saveStories(state.stories, lastActiveStoryId: target.id),
    );
  }

  void setComposerMode(TextComposerMode mode) {
    state = state.copyWith(composerMode: mode);
  }

  void cycleComposerMode() {
    final story = state.activeStory;
    if (story == null) return;
    final modes = TextComposerMode.forStoryMode(
      story.mode,
      isThirdParty: story.isThirdPartyEngine,
    );
    final idx = modes.indexOf(state.composerMode);
    final next = modes[(idx + 1) % modes.length];
    state = state.copyWith(composerMode: next);
  }

  TextStory createStory({
    required TextStoryMode mode,
    required String title,
    String subtitle = '',
    TextStoryEngine? engine,
    String opening = '',
    String folder = '',
    String? folderId,
    String genre = '',
    String tags = '',
    String memory = '',
    String authorsNote = '',
    String initialBoardBlueprint = '',
    TextAdventureNotes adventureNotes = const TextAdventureNotes(),
    List<TextAdventureSuggestion> suggestions = const [],
    String? personaId,
    bool bindDefaultPersona = true,
    String characterName = '',
    List<String> attachedLoreGroupIds = const [],
    TextActionDeck? initialActionDeck,
    List<TextStageEntity> stageEntities = const [],
    List<TextStageBackdropAsset> stageBackdrops = const [],
  }) {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    final now = DateTime.now();
    final id = 'story_${_uuid.v4()}';
    final targetEngine =
        engine ?? state.activeStory?.engine ?? TextStoryEngine.officialNai;
    final available = _readAvailableModels();
    final sameEngineModels = available
        .where((m) => m.engine == targetEngine)
        .toList();
    String initialModelId;
    String? initialProviderId;
    if (state.activeStory != null && state.activeStory!.engine == targetEngine) {
      initialModelId = state.activeStory!.modelId;
      initialProviderId = state.activeStory!.providerId;
    } else if (sameEngineModels.isNotEmpty) {
      initialModelId = sameEngineModels.first.modelId;
      initialProviderId = sameEngineModels.first.isOfficialNai
          ? null
          : sameEngineModels.first.providerId;
    } else {
      initialModelId = TextModels.xialongV1;
      initialProviderId = null;
    }
    String? resolvedPersonaId;
    if (targetEngine == TextStoryEngine.thirdParty) {
      if (personaId != null) {
        final trimmedPid = personaId.trim();
        resolvedPersonaId =
            trimmedPid.isNotEmpty &&
                state.personas.any((p) => p.id == trimmedPid)
            ? trimmedPid
            : null;
      } else if (bindDefaultPersona) {
        resolvedPersonaId = state.defaultPersona?.id;
      }
    }
    final resolvedPersona = resolvedPersonaId == null
        ? null
        : state.personas.where((p) => p.id == resolvedPersonaId).firstOrNull;
    final resolvedTitle = title.trim().isEmpty ? 'Untitled' : title.trim();
    final resolvedCharName = characterName.trim();
    final expandedOpening = targetEngine == TextStoryEngine.thirdParty
        ? TextStudioMacroExpander(
            userName: (resolvedPersona?.name.trim().isNotEmpty == true)
                ? resolvedPersona!.name.trim()
                : '你',
            charName:
                resolvedCharName.isNotEmpty ? resolvedCharName : resolvedTitle,
          ).expand(opening.trim())
        : opening.trim();
    final isThirdParty = targetEngine == TextStoryEngine.thirdParty;
    final validGroupIds = {for (final g in state.lorebookGroups) g.id};
    final effectiveGroupIds = [
      for (final gid in attachedLoreGroupIds)
        if (validGroupIds.contains(gid)) gid,
    ];
    final effectiveInitialDeck =
        isThirdParty && initialActionDeck != null && initialActionDeck.isVisible
        ? initialActionDeck
        : null;
    final effectiveStageEntities = isThirdParty
        ? List<TextStageEntity>.unmodifiable(stageEntities)
        : const <TextStageEntity>[];
    final effectiveStageBackdrops = isThirdParty
        ? List<TextStageBackdropAsset>.unmodifiable(stageBackdrops)
        : const <TextStageBackdropAsset>[];
    final effectiveSuggestions = isThirdParty
        ? List<TextAdventureSuggestion>.unmodifiable(suggestions)
        : const <TextAdventureSuggestion>[];

    final openingVisual = (() {
      if (!isThirdParty || expandedOpening.isEmpty) return null;
      final previewStory = TextStory(
        id: id,
        mode: mode,
        title: resolvedTitle,
        engine: targetEngine,
        attachedLoreGroupIds: List.unmodifiable(effectiveGroupIds),
        personaId: resolvedPersonaId,
        stageEntities: effectiveStageEntities,
        stageBackdrops: effectiveStageBackdrops,
        createdAt: now,
        updatedAt: now,
      );
      final entities = state.resolveStageEntitiesFor(previewStory);
      final backdrops = state.resolveBackdropsFor(previewStory);
      if (entities.isEmpty && backdrops.isEmpty) return null;
      return TextNarrativeStageParser.extractFinalVisualSnapshot(
        expandedOpening,
        entities: entities,
        backdrops: backdrops,
      );
    })();
    final blocks = <TextStoryBlock>[
      if (expandedOpening.isNotEmpty)
        TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: TextBlockSource.prompt,
          branches: [expandedOpening],
          deckSnapshotAfter: effectiveInitialDeck,
          stageVisualSnapshotAfter:
              (openingVisual != null && openingVisual.isNotEmpty)
              ? openingVisual
              : null,
          createdAt: now,
        ),
    ];
    // 第三方故事不残留旧 NAI 隐藏 adventureNotes；若有剧本初始便签则折叠入可见背景备忘；
    // 官方 NAI 故事严格对齐 NAI 官方能力，不携带第三方专属便签、建议或视觉舞台。
    var effectiveMemory = memory;
    const effectiveNotes = TextAdventureNotes();
    if (!adventureNotes.isEmpty) {
      final line = adventureNotes.toContextLine().trim();
      if (line.isNotEmpty) {
        effectiveMemory = effectiveMemory.trim().isEmpty
            ? line
            : '${effectiveMemory.trim()}\n$line';
      }
    }
    final validFolderIds = {for (final f in state.folders) f.id};
    final effectiveFolderId =
        folderId != null && validFolderIds.contains(folderId.trim())
        ? folderId.trim()
        : null;
    final story = TextStory(
      id: id,
      mode: mode,
      title: resolvedTitle,
      subtitle: subtitle.trim(),
      engine: targetEngine,
      folder: folder,
      folderId: effectiveFolderId,
      modelId: initialModelId,
      providerId: initialProviderId,
      genre: genre,
      tags: tags,
      memory: effectiveMemory,
      authorsNote: authorsNote,
      initialBoardBlueprint: isThirdParty ? initialBoardBlueprint.trim() : '',
      adventureNotes: effectiveNotes,
      attachedLoreGroupIds: List.unmodifiable(effectiveGroupIds),
      personaId: isThirdParty ? resolvedPersonaId : null,
      characterName: resolvedCharName,
      blocks: List.unmodifiable(blocks),
      suggestions: effectiveSuggestions,
      actionDeck: effectiveInitialDeck,
      initialActionDeck: effectiveInitialDeck,
      stageState:
          (isThirdParty && openingVisual != null && openingVisual.isNotEmpty)
          ? TextStoryStageState(visualStage: openingVisual)
          : const TextStoryStageState(),
      stageEntities: effectiveStageEntities,
      stageBackdrops: effectiveStageBackdrops,
      createdAt: now,
      updatedAt: now,
    );
    final next = [story, ...state.stories];
    _lastFailedRequest = null;
    state = state.copyWith(
      stories: List.unmodifiable(next),
      activeStoryId: id,
      composerMode: mode == TextStoryMode.adventure
          ? TextComposerMode.doAction
          : TextComposerMode.story,
      visualStageLive: resolveStoryVisualSnapshot(story),
      visualStageRewinding: false,
      clearError: true,
      clearGenerationError: true,
    );
    unawaited(_storage.saveStories(next, lastActiveStoryId: id));
    _syncSoundscapeForActiveStory(forceRestore: true);
    return story;
  }

  TextStory createFromScenario(
    TextScenarioTemplate template, {
    TextStoryEngine? engine,
    String? personaId,
    String? folderId,
    int openingIndex = 0,
    bool bindDefaultPersona = true,
  }) {
    final targetEngine =
        engine ??
        (template.supportedEngines.length == 1
            ? template.supportedEngines.first
            : null);
    final effectiveAuthorsNote = template.authorsNote.trim();
    final initialBlueprint = template.boardBlueprint.trim();
    final allOpenings = template.allOpenings;
    final chosenOpening = allOpenings.isEmpty
        ? template.opening
        : allOpenings[openingIndex.clamp(0, allOpenings.length - 1)];
    final attachedGroups = <String>[
      if (template.linkedLoreGroupId != null &&
          template.linkedLoreGroupId!.trim().isNotEmpty)
        template.linkedLoreGroupId!.trim(),
    ];
    final created = createStory(
      mode: template.mode,
      title: template.title,
      subtitle: template.subtitle,
      engine: targetEngine,
      opening: chosenOpening,
      folder: template.folder,
      folderId: folderId,
      genre: template.genre,
      tags: template.tags,
      memory: template.memory,
      authorsNote: effectiveAuthorsNote,
      initialBoardBlueprint: initialBlueprint,
      adventureNotes: template.adventureNotes,
      suggestions: template.initialSuggestions,
      personaId: personaId,
      bindDefaultPersona: bindDefaultPersona,
      characterName: template.characterName,
      attachedLoreGroupIds: attachedGroups,
      initialActionDeck: template.initialActionDeck,
      stageEntities: template.stageEntities,
      stageBackdrops: template.stageBackdrops,
    );
    if (created.isThirdPartyEngine &&
        (template.stageEntities.isNotEmpty ||
            template.stageBackdrops.isNotEmpty)) {
      unawaited(
        _storage.copyScenarioStageAssetsToStory(
          scenarioId: template.id,
          storyId: created.id,
        ),
      );
    }
    return created;
  }

  void deleteStory(String storyId) {
    if (state.generating && state.activeStoryId == storyId) {
      stopGeneration();
    }
    final wasActive = state.activeStoryId == storyId;
    if (wasActive) {
      _cancelSuggestionsRefresh();
      _lastFailedRequest = null;
    }
    final next = state.stories.where((s) => s.id != storyId).toList();
    final nextActive = wasActive
        ? (next.isNotEmpty ? next.first.id : null)
        : state.activeStoryId;
    final nextActiveStory = nextActive == null
        ? null
        : next.where((s) => s.id == nextActive).firstOrNull;
    // 删除故事同步清理该故事专属词条与故事专属正则规则，避免遗留孤儿设定
    final nextLore = state.lorebooks
        .where((e) => e.storyId != storyId)
        .toList();
    final loreChanged = nextLore.length != state.lorebooks.length;
    final nextRegex = state.regexRules
        .where((r) => r.storyId != storyId)
        .toList();
    final regexChanged = nextRegex.length != state.regexRules.length;
    _turnAutoRolls.remove(storyId);
    _turnCuratedChoicesStories.remove(storyId);
    _turnBackdropUpdatedByToolStories.remove(storyId);
    _turnBgmClearedByToolStories.remove(storyId);
    _pendingBlockEdits.remove(storyId);
    final nextStaged =
        Map<String, List<TextInvokedActionRef>>.from(
          state.stagedDeckActionsByStory,
        )..remove(storyId);
    final nextDiscards =
        Map<String, List<TextDiscardedActionRef>>.from(
          state.pendingDeckDiscardsByStory,
        )..remove(storyId);
    TextComposerMode nextComposer = state.composerMode;
    if (wasActive) {
      final allowed = nextActiveStory != null
          ? TextComposerMode.forStoryMode(
              nextActiveStory.mode,
              isThirdParty: nextActiveStory.isThirdPartyEngine,
            )
          : const [TextComposerMode.doAction];
      if (!allowed.contains(nextComposer)) {
        nextComposer = allowed.first;
      }
    }
    state = state.copyWith(
      stories: List.unmodifiable(next),
      lorebooks: loreChanged ? List.unmodifiable(nextLore) : state.lorebooks,
      regexRules: regexChanged
          ? List.unmodifiable(nextRegex)
          : state.regexRules,
      activeStoryId: nextActive,
      clearActiveStoryId: nextActive == null,
      composerMode: nextComposer,
      stagedDeckActionsByStory: Map.unmodifiable(nextStaged),
      pendingDeckDiscardsByStory: Map.unmodifiable(nextDiscards),
      activeToolSteps: wasActive ? const [] : state.activeToolSteps,
      visualStageRewinding: wasActive ? false : state.visualStageRewinding,
      clearPiContextUsage: wasActive,
      clearGenerationError: wasActive,
    );
    if (wasActive) {
      _lastDeadlineTickSecond.clear();
      unawaited(_soundscape?.stopPreview());
      _syncSoundscapeForActiveStory(forceRestore: true);
      _syncVisualStageForActiveStory();
      _syncProactiveTicker();
    }
    unawaited(_storage.saveStories(next, lastActiveStoryId: nextActive));
    unawaited(_storage.deleteStoryLocalDir(storyId));
    if (loreChanged) {
      unawaited(_storage.saveLorebooks(nextLore));
    }
    if (regexChanged) {
      unawaited(_storage.saveRegexRules(nextRegex));
    }
    if (_piBridge != null) {
      unawaited(_piBridge.closeStorySession(storyId));
    }
  }

  void renameActiveStory(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    _updateActiveStory((s) => s.copyWith(title: trimmed));
  }

  void updateActiveStorySubtitle(String subtitle) {
    _updateActiveStory((s) => s.copyWith(subtitle: subtitle.trim()));
  }

  void setStorySubtitle(String storyId, String subtitle) {
    updateStoryById(storyId, (s) => s.copyWith(subtitle: subtitle.trim()));
  }

  int _stagePulseSeq = 0;

  /// `#6` + `#12` + 悬浮输入框气息、关键选项与三路联动持续声场：
  /// 统一更新故事副标题、画布/输入框氛围、瞬发信号、GM 精选选项及 `amb_layers`/`clear_amb`。
  TextStoryStageState updateStoryStage(
    String storyId, {
    String? subtitle,
    TextStoryStageState? stageState,
    TextStagePulseFx? pulseFx,
    String? pulseTone,
    List<TextAdventureSuggestion>? choices,
    List<TextSoundAmbLayer>? ambLayers,
    bool clearAmb = false,
    TextSoundBgmState? bgm,
    bool clearBgm = false,
  }) {
    List<TextSoundAmbLayer>? resolvedAmb;
    TextSoundBgmState? resolvedBgm;
    var bgmChanged = false;
    TextStageVisualSnapshot? updatedVisualSnap;
    if (subtitle != null ||
        stageState != null ||
        choices != null ||
        ambLayers != null ||
        clearAmb ||
        bgm != null ||
        clearBgm) {
      updateStoryById(storyId, (s) {
        var nextStage = stageState ?? s.stageState;
        if (stageState != null &&
            stageState.visualStage != s.stageState.visualStage) {
          updatedVisualSnap = stageState.visualStage;
          _turnBackdropUpdatedByToolStories.add(storyId);
        }
        if (clearAmb || ambLayers != null) {
          final merged = <TextSoundAmbLayer>[
            if (!clearAmb) ...nextStage.ambLayers,
          ];
          if (ambLayers != null) {
            for (final layer in ambLayers) {
              if (layer.id == 'off') {
                merged.clear();
                continue;
              }
              final idx = merged.indexWhere((e) => e.id == layer.id);
              if (idx >= 0) {
                merged[idx] = layer;
              } else {
                while (merged.length >=
                    TextSoundscapeController.maxConcurrentAmbLayers) {
                  merged.removeAt(0);
                }
                merged.add(layer);
              }
            }
          }
          resolvedAmb = List.unmodifiable(merged);
          nextStage = nextStage.copyWith(ambLayers: resolvedAmb);
        }
        if (clearBgm) {
          bgmChanged = true;
          resolvedBgm = null;
          _turnBgmClearedByToolStories.add(storyId);
          nextStage = nextStage.copyWith(clearActiveBgm: true);
        } else if (bgm != null) {
          bgmChanged = true;
          resolvedBgm = bgm;
          _turnBgmClearedByToolStories.remove(storyId);
          nextStage = nextStage.copyWith(activeBgm: bgm);
        }
        return s.copyWith(
          subtitle: subtitle ?? s.subtitle,
          stageState: nextStage,
          suggestions: choices != null ? List.unmodifiable(choices) : s.suggestions,
        );
      });
    }
    if (updatedVisualSnap != null && storyId == state.activeStoryId) {
      state = state.copyWith(
        visualStageLive: updatedVisualSnap,
        visualStageRewinding: false,
      );
    }
    if (resolvedAmb != null && storyId == state.activeStoryId) {
      final sc = _soundscape;
      if (sc != null) {
        if (resolvedAmb!.isEmpty) {
          unawaited(sc.stopAllAmb(fadeMs: 900));
        } else {
          unawaited(sc.applyAmbSnapshot(resolvedAmb!, fadeMs: 900));
        }
      }
    }
    if (bgmChanged && storyId == state.activeStoryId) {
      final sc = _soundscape;
      if (sc != null) {
        unawaited(sc.applyBgmSnapshot(resolvedBgm, fadeMs: 1000));
      }
    }
    if (choices != null) {
      _turnCuratedChoicesStories.add(storyId);
    }
    if (pulseFx != null) {
      final story = state.stories.where((s) => s.id == storyId).firstOrNull;
      state = state.copyWith(
        lastStagePulse: TextStoryStagePulseEvent(
          storyId: storyId,
          kind: pulseFx,
          sequence: ++_stagePulseSeq,
          tone: (pulseTone ?? story?.stageState.bgTone ?? '').trim(),
        ),
      );
    }
    final latest = state.stories.where((s) => s.id == storyId).firstOrNull;
    return latest?.stageState ?? stageState ?? const TextStoryStageState();
  }

  void toggleActiveStoryMode() {
    final current = state.activeStory;
    if (current == null) return;
    final nextMode = current.mode == TextStoryMode.adventure
        ? TextStoryMode.story
        : TextStoryMode.adventure;
    _updateActiveStory((s) => s.copyWith(mode: nextMode));
    state = state.copyWith(
      composerMode: nextMode == TextStoryMode.adventure
          ? TextComposerMode.doAction
          : TextComposerMode.story,
    );
  }

  void selectModelForActiveStory(TextModelOption option) {
    final activeId = state.activeStoryId;
    if (activeId == null) return;
    selectModelForStory(activeId, option);
  }

  /// 同引擎切换指定故事的模型（严格禁止跨引擎互换），若为当前活跃第三方故事则同步 Pi 选项。
  bool selectModelForStory(String storyId, TextModelOption option) {
    final current = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (current == null || option.engine != current.engine) return false;
    updateStoryById(storyId, (s) {
      final nextParams = option.acceptsReasoningEffort(s.params.reasoningEffort)
          ? s.params
          : s.params.copyWith(reasoningEffort: 'auto');
      return s.copyWith(
        modelId: option.modelId,
        providerId: option.isOfficialNai ? null : option.providerId,
        clearProviderId: option.isOfficialNai,
        params: nextParams,
      );
    });
    if (storyId == state.activeStoryId) {
      _syncPiOptionsForActiveStory();
    }
    return true;
  }

  /// 对外暴露当前活跃故事的 Pi 选项热同步（供 Text Agent 更新第三方参数后调用）。
  void syncPiOptionsIfActive(String storyId) {
    if (storyId == state.activeStoryId) {
      _syncPiOptionsForActiveStory();
    }
  }

  /// 登记一次第三方故事段落修订记录，确保下一轮 `<turn_context>` 通知 Pi 主引擎。
  void recordPiPendingEdit(
    String storyId,
    String previousText,
    String nextText,
  ) {
    final story = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || !story.isThirdPartyEngine) return;
    final prev = previousText.trim();
    final next = nextText.trim();
    if (prev == next) return;
    String clip(String s) => s.length > 220 ? '${s.substring(0, 220)}…' : s;
    final list = _pendingBlockEdits.putIfAbsent(storyId, () => <String>[]);
    list.add('- Replaced: "${clip(prev)}" -> "${clip(next)}"');
    if (list.length > 12) list.removeAt(0);
  }

  void updateMemory(String memory) {
    _updateActiveStory((s) => s.copyWith(memory: memory));
  }

  void updateAuthorsNote(String note) =>
      _updateActiveStory((s) => s.copyWith(authorsNote: note));

  void updateGenreAndTags({String? genre, String? tags}) => _updateActiveStory(
    (s) => s.copyWith(genre: genre ?? s.genre, tags: tags ?? s.tags),
  );

  void updateAdventureNotes(TextAdventureNotes notes) =>
      _updateActiveStory((s) => s.copyWith(adventureNotes: notes));

  void updateParams(TextGenerationParams params) {
    _updateActiveStory((s) => s.copyWith(params: params));
    _syncPiOptionsForActiveStory();
  }

  void _syncPiOptionsForActiveStory() {
    final story = state.activeStory;
    if (story == null || !story.isThirdPartyEngine || _piBridge == null) return;
    final model = resolveModelOption(story);
    unawaited(
      _piBridge.syncOptions(
        story: story,
        model: model,
        persona: state.resolvePersonaFor(story),
      ),
    );
  }

  // ==================== DYNAMIC STORY BOARD (THIRD-PARTY) ====================
  void setBoardAgentSessionFile(String storyId, String sessionFile) {
    final cleaned = sessionFile.trim();
    if (cleaned.isEmpty) return;
    updateStoryById(
      storyId,
      (s) => s.copyWith(boardAgentSessionFile: cleaned),
      touchUpdatedAt: false,
    );
  }

  void upsertBoardCard(
    TextStoryBoardCard card, {
    String? storyId,
    String? position,
    String? afterId,
  }) {
    final targetId = storyId ?? state.activeStory?.id;
    if (targetId == null) return;
    updateStoryById(targetId, (s) {
      final list = List<TextStoryBoardCard>.of(s.boardCards);
      final existingIdx = list.indexWhere((c) => c.id == card.id);
      final pos = position?.trim().toLowerCase();
      final anchor = afterId?.trim() ?? '';
      final hasExplicitPlacement =
          pos == 'top' || pos == 'bottom' || anchor.isNotEmpty;

      if (existingIdx >= 0 && !hasExplicitPlacement) {
        // 默认原地更新，严格尊重用户手动排好的顺序
        list[existingIdx] = card;
      } else {
        if (existingIdx >= 0) {
          list.removeAt(existingIdx);
        }
        if (anchor.isNotEmpty) {
          final anchorIdx = list.indexWhere((c) => c.id == anchor);
          if (anchorIdx >= 0) {
            list.insert(anchorIdx + 1, card);
          } else {
            list.add(card);
          }
        } else if (pos == 'top') {
          list.insert(0, card);
        } else {
          list.add(card);
        }
      }
      return s.copyWith(boardCards: List.unmodifiable(list));
    });
  }

  /// 按指定 ID 顺序重排动态面板卡片（未列出的卡片保持原有相对顺序顺延其后）。
  void reorderBoardCards(List<String> orderedIds, {String? storyId}) {
    if (orderedIds.isEmpty) return;
    final targetId = storyId ?? state.activeStory?.id;
    if (targetId == null) return;
    updateStoryById(targetId, (s) {
      if (s.boardCards.length <= 1) return s;
      final byId = {for (final c in s.boardCards) c.id: c};
      final next = <TextStoryBoardCard>[];
      final seen = <String>{};
      for (final id in orderedIds) {
        final card = byId[id];
        if (card != null && seen.add(id)) {
          next.add(card);
        }
      }
      for (final card in s.boardCards) {
        if (seen.add(card.id)) {
          next.add(card);
        }
      }
      return s.copyWith(boardCards: List.unmodifiable(next));
    });
  }

  bool removeBoardCard(String cardId, {String? storyId}) {
    final targetId = storyId ?? state.activeStory?.id;
    if (targetId == null) return false;
    final story = state.stories.where((s) => s.id == targetId).firstOrNull;
    if (story == null) return false;
    final existed = story.boardCards.any((c) => c.id == cardId);
    if (!existed) return false;
    updateStoryById(targetId, (s) {
      final next = s.boardCards.where((c) => c.id != cardId).toList();
      return s.copyWith(boardCards: List.unmodifiable(next));
    });
    return true;
  }

  void toggleBoardCardCollapsed(String cardId) {
    _updateActiveStory((s) {
      final next = [
        for (final c in s.boardCards)
          c.id == cardId ? c.copyWith(collapsed: !c.collapsed) : c,
      ];
      return s.copyWith(boardCards: List.unmodifiable(next));
    }, touchUpdatedAt: false);
  }

  void toggleBoardCardPinned(String cardId) {
    _updateActiveStory((s) {
      final next = [
        for (final c in s.boardCards)
          c.id == cardId ? c.copyWith(pinToContext: !c.pinToContext) : c,
      ];
      return s.copyWith(boardCards: List.unmodifiable(next));
    }, touchUpdatedAt: false);
  }

  void toggleBoardListItemChecked(String cardId, int itemIndex) {
    _updateActiveStory((s) {
      final next = [
        for (final c in s.boardCards)
          if (c.id == cardId &&
              c.kind == TextStoryBoardCardKind.list &&
              itemIndex >= 0 &&
              itemIndex < c.items.length)
            c.copyWith(
              checked: List.unmodifiable([
                for (var i = 0; i < c.items.length; i++)
                  i == itemIndex
                      ? !(i < c.checked.length && c.checked[i])
                      : (i < c.checked.length && c.checked[i]),
              ]),
              updatedAt: DateTime.now(),
            )
          else
            c,
      ];
      return s.copyWith(boardCards: List.unmodifiable(next));
    });
  }

  void patchBoardCardState(
    String cardId,
    Map<String, dynamic> patch, {
    String? storyId,
  }) {
    if (patch.isEmpty) return;
    final targetId = storyId ?? state.activeStory?.id;
    if (targetId == null) return;
    updateStoryById(targetId, (s) {
      final next = [
        for (final c in s.boardCards)
          if (c.id == cardId && c.isScene)
            c.copyWith(
              sceneState: Map.unmodifiable({
                ...c.sceneState,
                ...patch,
              }),
              updatedAt: DateTime.now(),
            )
          else
            c,
      ];
      return s.copyWith(boardCards: List.unmodifiable(next));
    }, touchUpdatedAt: false);
  }

  bool rollbackBoardSceneHtml(String cardId, {String? storyId}) {
    final targetId = storyId ?? state.activeStory?.id;
    if (targetId == null) return false;
    final story = state.stories.where((s) => s.id == targetId).firstOrNull;
    final card = story?.boardCards.where((c) => c.id == cardId).firstOrNull;
    if (card == null || !card.canRollbackScene) return false;
    updateStoryById(targetId, (s) {
      final next = [
        for (final c in s.boardCards)
          if (c.id == cardId && c.canRollbackScene)
            c.copyWith(
              html: c.previousHtml,
              previousHtml: c.html,
              updatedAt: DateTime.now(),
            )
          else
            c,
      ];
      return s.copyWith(boardCards: List.unmodifiable(next));
    });
    return true;
  }

  /// 画布内互动按钮直接发送行动（生成中严格防重入，绝不误触停止生成）。
  Future<void> submitActionFromScene(
    String rawInput, {
    TextComposerMode mode = TextComposerMode.doAction,
  }) async {
    if (state.generating) return;
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return;
    setComposerMode(mode);
    await submitAndGenerate(rawInput: trimmed);
  }

  void updateReadingPrefs(TextReadingPrefs prefs) {
    state = state.copyWith(readingPrefs: prefs);
    _soundscape?.applyPreferences(
      muted: prefs.soundscapeMuted,
      bgmVolume: prefs.bgmVolume,
      ambVolume: prefs.ambVolume,
      sfxVolume: prefs.sfxVolume,
      voiceVolume: prefs.voiceVolume,
    );
    unawaited(_storage.saveReadingPrefs(prefs));
  }

  /// 提交用户输入并流式调用文本模型生成下一段。
  Future<void> submitAndGenerate({String rawInput = ''}) async {
    if (state.generating) {
      stopGeneration();
      return;
    }
    final story = state.activeStory;
    if (story == null) return;

    final trimmed = rawInput.trim();
    final mode = state.composerMode;
    final isThirdPartyOoc =
        story.isThirdPartyEngine && mode == TextComposerMode.ooc;

    // 第三方「幕后」为纯戏外双边沟通频道：空输入不发请求
    if (isThirdPartyOoc && trimmed.isEmpty) return;

    // 若玩家正处于点击历史台词后的回看状态，发新消息前自动恢复最新舞台以免新演出叠在旧画面上
    if (!isThirdPartyOoc && state.visualStageRewinding) {
      _syncVisualStageForActiveStory();
    }

    final stagedActions = isThirdPartyOoc
        ? const <TextInvokedActionRef>[]
        : List<TextInvokedActionRef>.unmodifiable(state.activeStagedDeckActions);
    final discardedActions = isThirdPartyOoc
        ? const <TextDiscardedActionRef>[]
        : List<TextDiscardedActionRef>.unmodifiable(
            state.activePendingDeckDiscards,
          );
    final hasDeckActions =
        stagedActions.isNotEmpty || discardedActions.isNotEmpty;

    // 任意戏内新发言都会解除未回复连发计数、重置冷场计时、清理随输入作废的预约事件与未投掷检定
    if (!isThirdPartyOoc) {
      if (story.isThirdPartyEngine) {
        _idleElapsedSeconds = 0;
        _idleFiredSinceLastInput = false;
        final keptEvents = story.scheduledEvents
            .where((e) => !e.cancelOnUserInput)
            .toList(growable: false);
        if (story.proactiveBurstCount != 0 ||
            keptEvents.length != story.scheduledEvents.length ||
            story.pendingRollCheck != null) {
          _updateActiveStory(
            (s) => s.copyWith(
              proactiveBurstCount: 0,
              scheduledEvents: List.unmodifiable(keptEvents),
              clearPendingRollCheck: true,
            ),
          );
        }
        _syncProactiveTicker();
      } else if (story.pendingRollCheck != null) {
        _updateActiveStory((s) => s.copyWith(clearPendingRollCheck: true));
      }
      if (hasDeckActions) {
        _clearComposerDeckTransient(story.id);
      }
    }

    String? steering;
    String userInputText = '';
    String? playerBlockId;
    TextComposerMode? inputMode;
    final latestBeforePlayer = state.activeStory ?? story;
    final playerDeckSnapshot = _snapshotDeckForBlock(latestBeforePlayer);

    if (trimmed.isNotEmpty) {
      if (isThirdPartyOoc) {
        userInputText = trimmed;
        inputMode = TextComposerMode.ooc;
        final oocUserBlock = TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: TextBlockSource.oocUser,
          branches: [trimmed],
          createdAt: DateTime.now(),
        );
        playerBlockId = oocUserBlock.id;
        _updateActiveStory(
          (s) => s.copyWith(
            blocks: List.unmodifiable([...s.blocks, oocUserBlock]),
          ),
        );
      } else if (mode == TextComposerMode.ooc ||
          mode == TextComposerMode.instruct) {
        steering = trimmed;
      } else {
        inputMode = mode;
        final formatted = formatAdventurePlayerInput(
          mode,
          trimmed,
          isThirdParty: story.isThirdPartyEngine,
        );
        userInputText = formatted;
        final source = switch (mode) {
          TextComposerMode.doAction => TextBlockSource.doAction,
          TextComposerMode.sayAction => TextBlockSource.sayAction,
          _ => TextBlockSource.user,
        };
        final playerBlock = TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: source,
          branches: [formatted],
          invokedActions: stagedActions,
          discardedActions: discardedActions,
          deckSnapshotAfter: playerDeckSnapshot,
          createdAt: DateTime.now(),
        );
        playerBlockId = playerBlock.id;
        _updateActiveStory(
          (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, playerBlock])),
        );
      }
    } else if (!isThirdPartyOoc && hasDeckActions) {
      // 挂载了交互盒出牌或 2A 丢弃胶囊时，允许玩家不打字直接发送本轮行动
      inputMode = mode == TextComposerMode.ooc || mode == TextComposerMode.instruct
          ? TextComposerMode.doAction
          : mode;
      final source = story.mode == TextStoryMode.adventure
          ? TextBlockSource.doAction
          : TextBlockSource.user;
      final playerBlock = TextStoryBlock(
        id: 'blk_${_uuid.v4()}',
        source: source,
        branches: const [''],
        invokedActions: stagedActions,
        discardedActions: discardedActions,
        deckSnapshotAfter: playerDeckSnapshot,
        createdAt: DateTime.now(),
      );
      playerBlockId = playerBlock.id;
      _updateActiveStory(
        (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, playerBlock])),
      );
    }

    _lastFailedRequest = null;
    final targetSource = isThirdPartyOoc
        ? TextBlockSource.oocAi
        : TextBlockSource.ai;
    // 防卫性清理末尾残留的空白 AI 占位块，避免叠加多个空蓝框
    final latestBeforeAi = state.activeStory;
    if (latestBeforeAi != null &&
        latestBeforeAi.blocks.isNotEmpty &&
        latestBeforeAi.blocks.last.source == targetSource &&
        latestBeforeAi.blocks.last.activeText.trim().isEmpty) {
      final reusable = latestBeforeAi.blocks.last;
      await _runStreamingIntoBlock(
        targetBlockId: reusable.id,
        branchIndex: reusable.branchIndex,
        steeringInstruction: steering,
        userInputText: userInputText,
        playerBlockId: playerBlockId,
        isOocChat: isThirdPartyOoc,
        inputMode: inputMode,
        invokedActions: stagedActions,
        discardedActions: discardedActions,
      );
      return;
    }

    final aiBlock = TextStoryBlock(
      id: 'blk_${_uuid.v4()}',
      source: targetSource,
      branches: const [''],
      createdAt: DateTime.now(),
    );
    _updateActiveStory(
      (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, aiBlock])),
    );

    await _runStreamingIntoBlock(
      targetBlockId: aiBlock.id,
      branchIndex: 0,
      steeringInstruction: steering,
      userInputText: userInputText,
      playerBlockId: playerBlockId,
      isOocChat: isThirdPartyOoc,
      inputMode: inputMode,
      invokedActions: stagedActions,
      discardedActions: discardedActions,
    );
  }

  /// 对最后一段 AI 续写或最近一次失败请求发起重试，保留旧分支且不重复插入玩家消息。
  Future<void> retryLastBlock() async {
    if (state.generating) return;
    final story = state.activeStory;
    if (story == null) return;

    final failed = _lastFailedRequest;
    if (failed != null && failed.storyId == story.id) {
      _lastFailedRequest = null;
      state = state.copyWith(clearGenerationError: true);
      if (!failed.hadPartialContent) {
        await _startFreshAiContinuation(
          steeringInstruction: failed.steeringInstruction,
          userInputText: failed.userInputText,
          playerBlockId: failed.playerBlockId,
          isOocChat: failed.isOocChat,
          inputMode: failed.inputMode,
          invokedActions: failed.invokedActions,
          discardedActions: failed.discardedActions,
          rollResultTrigger: failed.rollResultTrigger,
        );
        return;
      }
      if (story.blocks.isNotEmpty &&
          (story.blocks.last.source == TextBlockSource.ai ||
              story.blocks.last.source == TextBlockSource.oocAi)) {
        final last = story.blocks.last;
        final nextBranchIdx = last.branches.length;
        final updatedLast = last.copyWith(
          branches: List.unmodifiable([...last.branches, '']),
          branchIndex: nextBranchIdx,
        );
        final nextBlocks = [
          ...story.blocks.sublist(0, story.blocks.length - 1),
          updatedLast,
        ];
        _updateActiveStory(
          (s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)),
        );
        if (!failed.isOocChat && state.hasVisualStageAssetsFor(story)) {
          _turnBackdropUpdatedByToolStories.remove(story.id);
          _turnBgmClearedByToolStories.remove(story.id);
          final beforeSnap = story.blocks.length >= 2
              ? resolveStoryVisualSnapshot(
                  story,
                  upToBlockIndex: story.blocks.length - 2,
                )
              : TextStageVisualSnapshot.empty;
          state = state.copyWith(
            visualStageLive: beforeSnap,
            visualStageRewinding: false,
          );
        }
        await _runStreamingIntoBlock(
          targetBlockId: updatedLast.id,
          branchIndex: nextBranchIdx,
          steeringInstruction: failed.steeringInstruction,
          excludeBlockId: updatedLast.id,
          isRetry: true,
          userInputText: failed.userInputText,
          playerBlockId: failed.playerBlockId,
          isOocChat: failed.isOocChat,
          inputMode: failed.inputMode,
          invokedActions: failed.invokedActions,
          discardedActions: failed.discardedActions,
          rollResultTrigger: failed.rollResultTrigger,
        );
        return;
      }
    }

    state = state.copyWith(clearGenerationError: true);
    if (story.blocks.isEmpty ||
        (story.blocks.last.source != TextBlockSource.ai &&
            story.blocks.last.source != TextBlockSource.oocAi)) {
      await _startFreshAiContinuation();
      return;
    }
    final last = story.blocks.last;
    final retryIsOoc = last.source == TextBlockSource.oocAi;
    // 若最后一块本身为空占位块，直接复用而不追加第二条空分支
    if (last.activeText.trim().isEmpty) {
      await _runStreamingIntoBlock(
        targetBlockId: last.id,
        branchIndex: last.branchIndex,
        excludeBlockId: last.id,
        isRetry: true,
        isOocChat: retryIsOoc,
      );
      return;
    }
    final nextBranchIdx = last.branches.length;
    final updatedLast = last.copyWith(
      branches: List.unmodifiable([...last.branches, '']),
      branchIndex: nextBranchIdx,
    );
    final nextBlocks = [
      ...story.blocks.sublist(0, story.blocks.length - 1),
      updatedLast,
    ];
    _updateActiveStory((s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)));
    if (!retryIsOoc && state.hasVisualStageAssetsFor(story)) {
      _turnBackdropUpdatedByToolStories.remove(story.id);
      _turnBgmClearedByToolStories.remove(story.id);
      final beforeSnap = story.blocks.length >= 2
          ? resolveStoryVisualSnapshot(
              story,
              upToBlockIndex: story.blocks.length - 2,
            )
          : TextStageVisualSnapshot.empty;
      state = state.copyWith(
        visualStageLive: beforeSnap,
        visualStageRewinding: false,
      );
    }
    await _runStreamingIntoBlock(
      targetBlockId: updatedLast.id,
      branchIndex: nextBranchIdx,
      excludeBlockId: updatedLast.id,
      isRetry: true,
      isOocChat: retryIsOoc,
    );
  }

  Future<void> _startFreshAiContinuation({
    String? steeringInstruction,
    String userInputText = '',
    String? playerBlockId,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
  }) async {
    final story = state.activeStory;
    if (story == null) return;
    final targetSource = isOocChat
        ? TextBlockSource.oocAi
        : TextBlockSource.ai;
    if (story.blocks.isNotEmpty &&
        story.blocks.last.source == targetSource &&
        story.blocks.last.activeText.trim().isEmpty) {
      final reusable = story.blocks.last;
      await _runStreamingIntoBlock(
        targetBlockId: reusable.id,
        branchIndex: reusable.branchIndex,
        steeringInstruction: steeringInstruction,
        userInputText: userInputText,
        playerBlockId: playerBlockId,
        isOocChat: isOocChat,
        inputMode: inputMode,
        invokedActions: invokedActions,
        discardedActions: discardedActions,
        rollResultTrigger: rollResultTrigger,
      );
      return;
    }
    final aiBlock = TextStoryBlock(
      id: 'blk_${_uuid.v4()}',
      source: targetSource,
      branches: const [''],
      rollChecks: rollResultTrigger != null
          ? List.unmodifiable([rollResultTrigger])
          : const [],
      createdAt: DateTime.now(),
    );
    _updateActiveStory(
      (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, aiBlock])),
    );
    await _runStreamingIntoBlock(
      targetBlockId: aiBlock.id,
      branchIndex: 0,
      steeringInstruction: steeringInstruction,
      userInputText: userInputText,
      playerBlockId: playerBlockId,
      isOocChat: isOocChat,
      inputMode: inputMode,
      invokedActions: invokedActions,
      discardedActions: discardedActions,
      rollResultTrigger: rollResultTrigger,
    );
  }

  Future<void> _runStreamingIntoBlock({
    required String targetBlockId,
    required int branchIndex,
    String? steeringInstruction,
    String? excludeBlockId,
    bool isRetry = false,
    String userInputText = '',
    String? playerBlockId,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
  }) async {
    final story = state.activeStory;
    if (story == null) return;

    if (story.isThirdPartyEngine && _piBridge != null) {
      await _runPiTurnIntoBlock(
        story: story,
        targetBlockId: targetBlockId,
        branchIndex: branchIndex,
        steeringInstruction: steeringInstruction,
        isRetry: isRetry,
        userInputText: userInputText,
        playerBlockId: playerBlockId,
        isOocChat: isOocChat,
        inputMode: inputMode,
        invokedActions: invokedActions,
        discardedActions: discardedActions,
        rollResultTrigger: rollResultTrigger,
      );
      return;
    }

    final model = resolveModelOption(story);
    final contextStory = story.copyWith(
      blocks: story.blocks
          .where((b) => b.id != targetBlockId && b.id != excludeBlockId)
          .toList(growable: false),
    );
    final assembly = TextContextAssembly.assemble(
      story: contextStory,
      availableLorebooks: state.lorebooks,
      contextBudget: model.contextLimit,
      steeringInstruction: steeringInstruction,
      persona: state.resolvePersonaFor(story),
    );

    Future<
      ({
        String? apiKey,
        Map<String, String> headers,
        Map<String, dynamic> bodyOverrides,
      })
    >
    loadExternalConfig(TextModelOption target) async {
      if (target.isOfficialNai || target.providerId == null) {
        return (
          apiKey: null,
          headers: const <String, String>{},
          bodyOverrides: const <String, dynamic>{},
        );
      }
      final pid = target.providerId!;
      final apiKey = await _readExternalApiKey(pid);
      final providerHeaders =
          await _readExternalHeaders?.call(pid) ?? const <String, String>{};
      final overrides = await _readModelRequestOverrides?.call(
        pid,
        target.modelId,
      );
      final mergedHeaders = <String, String>{...providerHeaders};
      if (overrides != null && overrides.headers.isNotEmpty) {
        for (final entry in overrides.headers.entries) {
          mergedHeaders.removeWhere(
            (existing, _) => existing.toLowerCase() == entry.key.toLowerCase(),
          );
          mergedHeaders[entry.key] = entry.value;
        }
      }
      return (
        apiKey: apiKey,
        headers: mergedHeaders,
        bodyOverrides: overrides?.body ?? const <String, dynamic>{},
      );
    }

    final externalConfig = await loadExternalConfig(model);

    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;
    _activeTargetBlockId = targetBlockId;
    _activeTargetBranchIndex = branchIndex;
    _activeHasWrittenContent = false;
    _cancelSuggestionsRefresh();
    state = state.copyWith(
      generating: true,
      tokensPerSecond: 0,
      thinkingText: '',
      thinkingCompleted: false,
      clearGenerationError: true,
      clearError: true,
    );

    final buffer = StringBuffer();
    final thinkingBuffer = StringBuffer();
    final completer = Completer<void>();

    void finish({String? error}) {
      if (!completer.isCompleted) completer.complete();
      _activeSubscription = null;
      _activeCancelToken = null;
      _activeTargetBlockId = null;
      _activeTargetBranchIndex = null;
      _activeHasWrittenContent = false;
      final rawGenerated = buffer.toString().trim();
      final cleanedGenerated = story.isThirdPartyEngine
          ? TextRegexApplier.apply(
              rawGenerated,
              state.regexRules,
              stage: TextRegexStage.onCommit,
              storyId: story.id,
            ).trim()
          : rawGenerated;
      final generatedText =
          cleanedGenerated.isNotEmpty ? cleanedGenerated : rawGenerated;
      // 如果未生成任何内容就报错或取消，清理空白占位分支
      if (generatedText.isEmpty) {
        _cleanupEmptyBranch(targetBlockId, branchIndex);
      } else {
        final finalThinking = thinkingBuffer.toString().trim();
        if (finalThinking.isNotEmpty) {
          _writeBlockBranchOutcome(
            storyId: story.id,
            blockId: targetBlockId,
            branchIndex: branchIndex,
            text: generatedText,
            thinking: finalThinking,
            toolSteps: const [],
          );
        } else {
          _writeBlockBranchText(
            targetBlockId,
            branchIndex,
            generatedText,
            persist: true,
          );
        }
      }
      if (error != null) {
        _lastFailedRequest = (
          storyId: story.id,
          steeringInstruction: steeringInstruction,
          hadPartialContent: generatedText.isNotEmpty,
          userInputText: userInputText,
          playerBlockId: playerBlockId,
          isOocChat: false,
          inputMode: inputMode,
          invokedActions: invokedActions,
          discardedActions: discardedActions,
          rollResultTrigger: rollResultTrigger,
        );
      } else {
        _lastFailedRequest = null;
      }
      if (mounted) {
        state = state.copyWith(
          generating: false,
          tokensPerSecond: 0,
          thinkingText: '',
          thinkingCompleted: false,
          generationError: error,
          clearGenerationError: error == null,
        );
        final latest = state.activeStory;
        if (error == null &&
            generatedText.trim().isNotEmpty &&
            latest != null &&
            latest.isThirdPartyEngine &&
            latest.mode == TextStoryMode.adventure &&
            state.readingPrefs.showSuggestions) {
          unawaited(refreshSuggestions());
        }
      }
    }

    try {
      final stream = _api.generateStream(
        TextGenerationRequest(
          model: model,
          assembly: assembly,
          params: story.params,
          externalApiKey: externalConfig.apiKey,
          sessionId: 'text-studio-${story.id}',
          externalHeaders: externalConfig.headers,
          externalBodyOverrides: externalConfig.bodyOverrides,
        ),
        cancelToken: cancelToken,
      );
      _activeSubscription = stream.listen(
        (chunk) {
          if (chunk.reasoningDelta.isNotEmpty) {
            thinkingBuffer.write(chunk.reasoningDelta);
          }
          if (chunk.delta.isNotEmpty) {
            buffer.write(chunk.delta);
            final display = buffer.toString().replaceFirst(
              RegExp(r'^[\r\n]+'),
              '',
            );
            if (display.trim().isNotEmpty) {
              _activeHasWrittenContent = true;
            }
            _writeBlockBranchText(
              targetBlockId,
              branchIndex,
              display,
              persist: false,
            );
          }
          if (mounted) {
            state = state.copyWith(
              tokensPerSecond: chunk.tokensPerSecond,
              thinkingText: chunk.reasoningDelta.isNotEmpty
                  ? thinkingBuffer.toString()
                  : state.thinkingText,
              thinkingCompleted:
                  state.thinkingCompleted || _activeHasWrittenContent,
            );
          }
        },
        onError: (Object err, StackTrace st) {
          if (err is DioException && CancelToken.isCancel(err)) {
            finish();
            return;
          }
          AppLogger.e('TextStudio stream failed', err, st);
          finish(error: _formatError(err));
        },
        onDone: () => finish(),
        cancelOnError: true,
      );
    } catch (e, s) {
      AppLogger.e('TextStudio start stream failed', e, s);
      finish(error: _formatError(e));
    }

    return completer.future;
  }

  Future<void> _runPiTurnIntoBlock({
    required TextStory story,
    required String targetBlockId,
    required int branchIndex,
    String? steeringInstruction,
    required bool isRetry,
    required String userInputText,
    String? playerBlockId,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
  }) async {
    final bridge = _piBridge!;

    // 可选高水位自动压缩（仅第三方引擎，开启 autoCompact 后发新回合前自动沿用当前前缀压缩）
    if (story.params.autoCompact &&
        !isRetry &&
        !isOocChat &&
        !state.compacting &&
        state.piContextTokens != null &&
        state.piContextWindow != null &&
        state.piContextWindow! > 0 &&
        (state.piContextTokens! / state.piContextWindow!) >=
            story.params.autoCompactThreshold &&
        story.blocks.length >= 4) {
      try {
        await compactActiveStory(silentIfSmall: true);
      } catch (e) {
        AppLogger.w('Auto-compact skipped: $e', 'TEXT_STORY_PI');
      }
    }

    final latestStory = state.activeStory;
    if (latestStory == null || latestStory.id != story.id) return;
    final model = resolveModelOption(latestStory);

    // 解析重试分支的父节点与实际用户输入
    var effectiveInput = userInputText;
    var effectivePlayerBlockId = playerBlockId;
    var effectiveInputMode = inputMode;
    var branchBeforeRun = false;
    String? branchParentEntryId;

    final targetIdx = latestStory.blocks.indexWhere(
      (b) => b.id == targetBlockId,
    );
    if (isRetry && targetIdx >= 0) {
      var searchEnd = targetIdx - 1;
      if (searchEnd >= 0) {
        final prev = latestStory.blocks[searchEnd];
        if (prev.source == TextBlockSource.doAction ||
            prev.source == TextBlockSource.sayAction ||
            prev.source == TextBlockSource.user ||
            prev.source == TextBlockSource.oocUser) {
          if (effectiveInput.trim().isEmpty) {
            effectiveInput = prev.activeText;
          }
          effectiveInputMode ??= switch (prev.source) {
            TextBlockSource.doAction => TextComposerMode.doAction,
            TextBlockSource.sayAction => TextComposerMode.sayAction,
            TextBlockSource.oocUser => TextComposerMode.ooc,
            _ => null,
          };
          effectivePlayerBlockId ??= prev.id;
          // Pi 单轮由 [user -> assistant] 组成；重试时退到该 user 之前的父节点以派生干净兄弟分支
          if (prev.piUserEntryId != null && prev.piUserEntryId!.isNotEmpty) {
            searchEnd -= 1;
          }
        }
      }
      for (var i = searchEnd; i >= 0; i--) {
        final b = latestStory.blocks[i];
        final candidate = b.activePiEntryId ?? b.piUserEntryId;
        if (candidate != null && candidate.isNotEmpty) {
          branchParentEntryId = candidate;
          break;
        }
      }
      if (latestStory.piSessionFile != null &&
          latestStory.piSessionFile!.isNotEmpty) {
        branchBeforeRun = true;
      }
    }

    final isOpeningSeed =
        latestStory.piSessionFile == null ||
        latestStory.piSessionFile!.trim().isEmpty;

    final pendingEdits = List<String>.unmodifiable(
      _pendingBlockEdits[latestStory.id] ?? const <String>[],
    );

    final contextStory = latestStory.copyWith(
      blocks: List.unmodifiable(
        latestStory.blocks.where((b) => b.id != targetBlockId),
      ),
      piSentContextDigests: branchBeforeRun
          ? const {}
          : latestStory.piSentContextDigests,
    );

    _activeTargetBlockId = targetBlockId;
    _activeTargetBranchIndex = branchIndex;
    _activeHasWrittenContent = false;
    _activePiStoryId = latestStory.id;
    _activePiCancelled = false;
    _turnAutoRolls.remove(latestStory.id);
    _turnCuratedChoicesStories.remove(latestStory.id);
    _cancelSuggestionsRefresh();

    state = state.copyWith(
      generating: true,
      tokensPerSecond: 0,
      thinkingText: '',
      thinkingCompleted: false,
      activeToolSteps: const [],
      clearGenerationError: true,
      clearError: true,
    );

    final textBuffer = StringBuffer();
    final thinkingBuffer = StringBuffer();
    var latestToolSteps = const <TextStoryToolStep>[];

    try {
      final result = await bridge.runTurn(
        story: contextStory,
        model: model,
        availableLorebooks: state.lorebooks,
        userInputText: effectiveInput,
        isOpeningSeed: isOpeningSeed,
        persona: state.resolvePersonaFor(contextStory),
        mountedCast: state.resolveMountedCastFor(contextStory),
        steeringInstruction: steeringInstruction,
        isOocChat: isOocChat,
        inputMode: effectiveInputMode,
        proactiveTrigger: proactiveTrigger,
        invokedActions: invokedActions,
        discardedActions: discardedActions,
        rollResultTrigger: rollResultTrigger,
        pendingEdits: pendingEdits,
        branchBeforeRun: branchBeforeRun,
        branchParentEntryId: branchParentEntryId,
        onEvent: (ev) {
          if (_activePiCancelled || !mounted) return;
          if (ev.thinkingDelta.isNotEmpty) {
            thinkingBuffer.write(ev.thinkingDelta);
          }
          if (ev.textDelta.isNotEmpty) {
            textBuffer.write(ev.textDelta);
            final display = textBuffer.toString().replaceFirst(
              RegExp(r'^[\r\n]+'),
              '',
            );
            if (display.trim().isNotEmpty) {
              _activeHasWrittenContent = true;
            }
            _writeBlockBranchText(
              targetBlockId,
              branchIndex,
              display,
              persist: false,
            );
          }
          if (ev.toolSteps != null) {
            latestToolSteps = ev.toolSteps!;
          }
          if (mounted) {
            state = state.copyWith(
              tokensPerSecond: ev.tokensPerSecond ?? state.tokensPerSecond,
              thinkingText: ev.thinkingDelta.isNotEmpty
                  ? thinkingBuffer.toString()
                  : state.thinkingText,
              thinkingCompleted:
                  state.thinkingCompleted || _activeHasWrittenContent,
              activeToolSteps: ev.toolSteps ?? state.activeToolSteps,
              piContextTokens: ev.contextTokens ?? state.piContextTokens,
              piContextWindow: ev.contextWindow ?? state.piContextWindow,
            );
          }
        },
      );

      final wasCancelled = _activePiCancelled;
      _activeTargetBlockId = null;
      _activeTargetBranchIndex = null;
      _activeHasWrittenContent = false;
      _activePiStoryId = null;
      _activePiCancelled = false;

      final rawFinalText = result.text.trim().isNotEmpty
          ? result.text.trim()
          : textBuffer.toString().trim();
      final cleanedFinalText = isOocChat
          ? rawFinalText
          : TextRegexApplier.apply(
              rawFinalText,
              state.regexRules,
              stage: TextRegexStage.onCommit,
              storyId: latestStory.id,
            ).trim();
      final finalText =
          cleanedFinalText.isNotEmpty ? cleanedFinalText : rawFinalText;
      final finalThinking = result.thinking.trim().isNotEmpty
          ? result.thinking.trim()
          : thinkingBuffer.toString().trim();
      final finalTools = result.toolSteps.isNotEmpty
          ? result.toolSteps
          : latestToolSteps;

      final collectedRolls = <TextRollCheckResult>[
        if (rollResultTrigger != null) rollResultTrigger,
        ...?_turnAutoRolls.remove(latestStory.id),
      ];

      if (finalText.isEmpty) {
        _cleanupEmptyBranch(targetBlockId, branchIndex);
        if (proactiveTrigger != null) {
          _rollbackProactiveBurst(latestStory.id);
        }
        if (!wasCancelled) {
          _lastFailedRequest = (
            storyId: latestStory.id,
            steeringInstruction: steeringInstruction,
            hadPartialContent: false,
            userInputText: effectiveInput,
            playerBlockId: effectivePlayerBlockId,
            isOocChat: isOocChat,
            inputMode: effectiveInputMode,
            invokedActions: invokedActions,
            discardedActions: discardedActions,
            rollResultTrigger: rollResultTrigger,
          );
        }
        if (mounted) {
          state = state.copyWith(
            generating: false,
            tokensPerSecond: 0,
            thinkingText: '',
            thinkingCompleted: false,
            activeToolSteps: const [],
            generationError: wasCancelled
                ? null
                : 'Model returned an empty response.',
            clearGenerationError: wasCancelled,
          );
        }
        return;
      }

      _writeBlockBranchOutcome(
        storyId: latestStory.id,
        blockId: targetBlockId,
        branchIndex: branchIndex,
        text: finalText,
        thinking: finalThinking,
        toolSteps: finalTools,
        rollChecks: collectedRolls,
        assistantPiEntryId: result.assistantEntryId,
        playerBlockId: effectivePlayerBlockId,
        userPiEntryId: result.userEntryId,
        sessionFile: result.sessionFile,
      );
      if (result.nextContextDigests != null ||
          (!isOocChat && latestStory.initialBoardBlueprint.isNotEmpty)) {
        updateStoryById(
          latestStory.id,
          (s) => s.copyWith(
            piSentContextDigests: result.nextContextDigests ??
                s.piSentContextDigests,
            initialBoardBlueprint:
                (!isOocChat || s.boardCards.isNotEmpty)
                ? ''
                : s.initialBoardBlueprint,
          ),
          touchUpdatedAt: false,
        );
      }
      _lastFailedRequest = null;
      if (pendingEdits.isNotEmpty) {
        _pendingBlockEdits.remove(latestStory.id);
      }

      if (mounted) {
        state = state.copyWith(
          generating: false,
          tokensPerSecond: 0,
          thinkingText: '',
          thinkingCompleted: false,
          activeToolSteps: const [],
          piContextTokens: result.contextTokens ?? state.piContextTokens,
          piContextWindow: result.contextWindow ?? state.piContextWindow,
          clearGenerationError: true,
        );
        final active = state.activeStory;
        final gmCuratedChoices = _turnCuratedChoicesStories.remove(
          latestStory.id,
        );
        if (!wasCancelled &&
            !isOocChat &&
            !gmCuratedChoices &&
            active != null &&
            active.mode == TextStoryMode.adventure &&
            state.readingPrefs.showSuggestions) {
          unawaited(refreshSuggestions());
        }
        _syncProactiveTicker();
      }
    } catch (e, s) {
      final wasCancelled = _activePiCancelled;
      _activeTargetBlockId = null;
      _activeTargetBranchIndex = null;
      _activeHasWrittenContent = false;
      _activePiStoryId = null;
      _activePiCancelled = false;
      _turnAutoRolls.remove(latestStory.id);
      _turnCuratedChoicesStories.remove(latestStory.id);

      final partial = textBuffer.toString().trim();
      if (partial.isEmpty) {
        _cleanupEmptyBranch(targetBlockId, branchIndex);
        if (proactiveTrigger != null) {
          _rollbackProactiveBurst(latestStory.id);
        }
      } else {
        _writeBlockBranchText(
          targetBlockId,
          branchIndex,
          partial,
          persist: true,
        );
      }
      if (!wasCancelled) {
        AppLogger.e('TextStudio Pi turn failed', e, s);
        _lastFailedRequest = (
          storyId: latestStory.id,
          steeringInstruction: steeringInstruction,
          hadPartialContent: partial.isNotEmpty,
          userInputText: effectiveInput,
          playerBlockId: effectivePlayerBlockId,
          isOocChat: isOocChat,
          inputMode: effectiveInputMode,
          invokedActions: invokedActions,
          discardedActions: discardedActions,
          rollResultTrigger: rollResultTrigger,
        );
      }
      if (mounted) {
        state = state.copyWith(
          generating: false,
          tokensPerSecond: 0,
          thinkingText: '',
          thinkingCompleted: false,
          activeToolSteps: const [],
          generationError: wasCancelled ? null : _formatError(e),
          clearGenerationError: wasCancelled,
        );
      }
    }
  }

  void _writeBlockBranchOutcome({
    required String storyId,
    required String blockId,
    required int branchIndex,
    required String text,
    required String thinking,
    required List<TextStoryToolStep> toolSteps,
    List<TextRollCheckResult> rollChecks = const [],
    String? assistantPiEntryId,
    String? playerBlockId,
    String? userPiEntryId,
    String? sessionFile,
  }) {
    List<TextSoundAmbLayer>? committedAmbLayers;
    TextSoundBgmState? committedBgm;
    var committedBgmPresent = false;
    TextStageVisualSnapshot? committedVisualSnap;
    final toolUpdatedBackdrop = _turnBackdropUpdatedByToolStories.remove(
      storyId,
    );
    final toolClearedBgm = _turnBgmClearedByToolStories.remove(storyId);
    updateStoryById(storyId, (current) {
      final deckSnap = _snapshotDeckForBlock(current);
      final targetIdx = current.blocks.indexWhere((b) => b.id == blockId);
      final targetBlock = targetIdx >= 0 ? current.blocks[targetIdx] : null;
      final isNarrativeAi =
          targetBlock != null &&
          targetBlock.source == TextBlockSource.ai &&
          !targetBlock.source.isOoc;
      final nextAmb = isNarrativeAi
          ? List<TextSoundAmbLayer>.unmodifiable(
              TextNarrativeStageParser.extractFinalAmbSnapshot(
                text,
                baseLayers: current.stageState.ambLayers,
              ),
            )
          : null;
      committedAmbLayers = nextAmb;

      TextSoundBgmState? nextBgm;
      if (isNarrativeAi) {
        final doc = TextNarrativeStageParser.parse(text);
        final hasBgmOp = doc.hasBgmMarkup;
        nextBgm = TextNarrativeStageParser.extractFinalBgm(
          text,
          baseBgm: current.stageState.activeBgm,
        );
        if (hasBgmOp || toolClearedBgm || current.stageState.activeBgm != null) {
          committedBgmPresent = true;
          committedBgm = nextBgm;
        }
      }

      TextStageVisualSnapshot? nextVisual;
      if (isNarrativeAi && state.hasVisualStageAssetsFor(current)) {
        var baseVisual = targetIdx > 0
            ? resolveStoryVisualSnapshot(
                current,
                upToBlockIndex: targetIdx - 1,
              )
            : TextStageVisualSnapshot.empty;
        if (toolUpdatedBackdrop) {
          baseVisual = baseVisual.copyWith(
            bgId: current.stageState.visualStage.bgId,
            bgBlur: current.stageState.visualStage.bgBlur,
            bgTransition: current.stageState.visualStage.bgTransition,
          );
        }
        nextVisual = TextNarrativeStageParser.extractFinalVisualSnapshot(
          text,
          baseSnapshot: baseVisual,
          entities: state.resolveStageEntitiesFor(current),
          backdrops: state.resolveBackdropsFor(current),
        );
        committedVisualSnap = nextVisual;
      }

      final nextBlocks = [
        for (final b in current.blocks)
          if (b.id == blockId && branchIndex < b.branches.length)
            b.copyWith(
              branches: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex ? text : b.branches[i],
              ]),
              branchIndex: branchIndex,
              branchThinkings: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex
                      ? thinking
                      : (i < b.branchThinkings.length
                            ? b.branchThinkings[i]
                            : ''),
              ]),
              branchToolSteps: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex
                      ? List<TextStoryToolStep>.unmodifiable(toolSteps)
                      : (i < b.branchToolSteps.length
                            ? b.branchToolSteps[i]
                            : const <TextStoryToolStep>[]),
              ]),
              branchPiEntryIds: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex
                      ? assistantPiEntryId
                      : (i < b.branchPiEntryIds.length
                            ? b.branchPiEntryIds[i]
                            : null),
              ]),
              rollChecks: rollChecks.isNotEmpty
                  ? List.unmodifiable(rollChecks)
                  : b.rollChecks,
              deckSnapshotAfter: deckSnap,
              soundscapeSnapshotAfter: nextAmb ?? b.soundscapeSnapshotAfter,
              bgmSnapshotAfter: committedBgmPresent
                  ? nextBgm
                  : b.bgmSnapshotAfter,
              clearBgmSnapshotAfter: committedBgmPresent && nextBgm == null,
              bgmCleared: committedBgmPresent ? (nextBgm == null) : b.bgmCleared,
              stageVisualSnapshotAfter:
                  nextVisual ?? b.stageVisualSnapshotAfter,
            )
          else if (playerBlockId != null &&
              b.id == playerBlockId &&
              userPiEntryId != null &&
              userPiEntryId.isNotEmpty)
            b.copyWith(piUserEntryId: userPiEntryId)
          else
            b,
      ];
      var nextStageState = current.stageState;
      if (nextAmb != null) {
        nextStageState = nextStageState.copyWith(ambLayers: nextAmb);
      }
      if (committedBgmPresent) {
        nextStageState = nextStageState.copyWith(
          activeBgm: nextBgm,
          clearActiveBgm: nextBgm == null,
        );
      }
      if (nextVisual != null) {
        nextStageState = nextStageState.copyWith(visualStage: nextVisual);
      }
      return current.copyWith(
        blocks: List.unmodifiable(nextBlocks),
        stageState: nextStageState,
        piSessionFile: (sessionFile != null && sessionFile.isNotEmpty)
            ? sessionFile
            : current.piSessionFile,
      );
    });
    if (storyId == state.activeStoryId && _soundscape != null) {
      if (committedAmbLayers != null) {
        unawaited(
          _soundscape.applyAmbSnapshot(committedAmbLayers!, fadeMs: 650),
        );
      }
      if (committedBgmPresent) {
        unawaited(_soundscape.applyBgmSnapshot(committedBgm, fadeMs: 900));
      }
    }
    if (committedVisualSnap != null && storyId == state.activeStoryId) {
      state = state.copyWith(
        visualStageLive: committedVisualSnap,
        visualStageRewinding: false,
      );
    }
  }

  void _writeBlockBranchText(
    String blockId,
    int branchIndex,
    String text, {
    required bool persist,
  }) {
    final current = state.activeStory;
    if (current == null) return;
    final nextBlocks = [
      for (final b in current.blocks)
        if (b.id == blockId && branchIndex < b.branches.length)
          b.copyWith(
            branches: List.unmodifiable([
              for (var i = 0; i < b.branches.length; i++)
                i == branchIndex ? text : b.branches[i],
            ]),
            branchIndex: branchIndex,
          )
        else
          b,
    ];
    final updated = current.copyWith(
      blocks: List.unmodifiable(nextBlocks),
      updatedAt: persist ? DateTime.now() : current.updatedAt,
    );
    final nextStories = [
      for (final s in state.stories) s.id == current.id ? updated : s,
    ];
    if (mounted) {
      state = state.copyWith(stories: List.unmodifiable(nextStories));
    }
    if (persist) {
      unawaited(
        _storage.saveStories(nextStories, lastActiveStoryId: state.activeStoryId),
      );
    }
  }

  void _cleanupEmptyBranch(String blockId, int branchIndex) {
    final current = state.activeStory;
    if (current == null) return;
    final nextBlocks = <TextStoryBlock>[];
    for (final b in current.blocks) {
      if (b.id != blockId) {
        nextBlocks.add(b);
        continue;
      }
      if (b.branches.length <= 1) {
        // 移除空块
        continue;
      }
      final kept = [
        for (var i = 0; i < b.branches.length; i++)
          if (i != branchIndex) b.branches[i],
      ];
      final keptThinkings = [
        for (var i = 0; i < b.branchThinkings.length; i++)
          if (i != branchIndex) b.branchThinkings[i],
      ];
      final keptToolSteps = [
        for (var i = 0; i < b.branchToolSteps.length; i++)
          if (i != branchIndex) b.branchToolSteps[i],
      ];
      final keptPiIds = [
        for (var i = 0; i < b.branchPiEntryIds.length; i++)
          if (i != branchIndex) b.branchPiEntryIds[i],
      ];
      nextBlocks.add(
        b.copyWith(
          branches: List.unmodifiable(kept),
          branchThinkings: List.unmodifiable(keptThinkings),
          branchToolSteps: List.unmodifiable(keptToolSteps),
          branchPiEntryIds: List.unmodifiable(keptPiIds),
          branchIndex: (kept.length - 1).clamp(0, kept.length - 1),
        ),
      );
    }
    _updateActiveStory((s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)));
    _syncVisualStageForActiveStory();
  }

  String _formatError(Object err) {
    if (err is TextGenerationApiException) return err.message;
    if (err is StateError) return err.message;
    if (err is DioException) {
      final code = err.response?.statusCode;
      if (code != null) return 'HTTP $code: ${err.message ?? 'Request failed'}';
      return err.message ?? err.toString();
    }
    return err.toString();
  }

  // ==================== 左侧故事文件夹 CRUD & 拖拽归类 ====================

  TextStoryFolder createFolder({required String name, String? iconName}) {
    final trimmed = name.trim().isEmpty ? '未命名文件夹' : name.trim();
    final trimmedIcon = iconName?.trim();
    final nextOrder = state.folders.isEmpty
        ? 0
        : state.folders.map((f) => f.order).reduce(math.max) + 1;
    final created = TextStoryFolder(
      id: 'fld_${_uuid.v4()}',
      name: trimmed,
      iconName: (trimmedIcon != null && trimmedIcon.isNotEmpty)
          ? trimmedIcon
          : null,
      order: nextOrder,
      createdAt: DateTime.now(),
    );
    final next = List<TextStoryFolder>.unmodifiable([...state.folders, created]);
    state = state.copyWith(folders: next);
    unawaited(_storage.saveFolders(next));
    return created;
  }

  void updateFolder(
    String folderId, {
    String? name,
    String? iconName,
    bool clearIconName = false,
    bool? collapsed,
  }) {
    var changed = false;
    final next = [
      for (final f in state.folders)
        if (f.id == folderId)
          () {
            changed = true;
            final nextName = name?.trim();
            final nextIcon = iconName?.trim();
            return f.copyWith(
              name: (nextName != null && nextName.isNotEmpty) ? nextName : null,
              iconName: (nextIcon != null && nextIcon.isNotEmpty)
                  ? nextIcon
                  : null,
              clearIconName:
                  clearIconName || (iconName != null && iconName.trim().isEmpty),
              collapsed: collapsed,
            );
          }()
        else
          f,
    ];
    if (!changed) return;
    final frozen = List<TextStoryFolder>.unmodifiable(next);
    state = state.copyWith(folders: frozen);
    unawaited(_storage.saveFolders(frozen));
  }

  /// 删除文件夹时安全保留全部故事，仅将夹内故事退回根目录（`folderId = null`）。
  void deleteFolder(String folderId) {
    final nextFolders = List<TextStoryFolder>.unmodifiable(
      state.folders.where((f) => f.id != folderId),
    );
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        if (s.folderId == folderId)
          () {
            storiesChanged = true;
            return s.copyWith(clearFolderId: true);
          }()
        else
          s,
    ];
    state = state.copyWith(
      folders: nextFolders,
      stories: storiesChanged ? List.unmodifiable(nextStories) : state.stories,
    );
    unawaited(_storage.saveFolders(nextFolders));
    if (storiesChanged) {
      unawaited(
        _storage.saveStories(nextStories, lastActiveStoryId: state.activeStoryId),
      );
    }
  }

  /// 将故事移入目标文件夹（`folderId == null` 或空串表示移回根目录散篇）。
  void moveStoryToFolder(String storyId, String? folderId) {
    final targetId = folderId?.trim();
    final effective =
        (targetId != null &&
            targetId.isNotEmpty &&
            state.folders.any((f) => f.id == targetId))
        ? targetId
        : null;
    updateStoryById(
      storyId,
      (s) => effective == null
          ? s.copyWith(clearFolderId: true)
          : s.copyWith(folderId: effective),
      touchUpdatedAt: false,
    );
  }

  void _cancelSuggestionsRefresh() {
    _suggestionsCancelToken?.cancel('superseded');
    _suggestionsCancelToken = null;
    if (mounted && state.refreshingSuggestions) {
      state = state.copyWith(refreshingSuggestions: false);
    }
  }

  /// 调用当前模型根据最新剧情刷新冒险快捷建议。
  ///
  /// - [avoidCurrent] 为 true 时表示用户手动点“换一批”，会提示模型避开现有建议并在失败时反馈错误。
  /// - [targetMode] 指定时（`doAction` / `sayAction`）只定向刷新该模式并保留另一模式缓存；为 `null` 时一次产出双池。
  /// - 续写完成后的自动刷新走静默模式，失败不打断阅读与创作流。
  Future<void> refreshSuggestions({
    bool avoidCurrent = false,
    TextComposerMode? targetMode,
  }) async {
    if (state.generating) return;
    final story = state.activeStory;
    if (story == null ||
        !story.isThirdPartyEngine ||
        story.mode != TextStoryMode.adventure) {
      return;
    }
    final scopedMode =
        (targetMode == TextComposerMode.doAction ||
            targetMode == TextComposerMode.sayAction)
        ? targetMode
        : null;

    _cancelSuggestionsRefresh();
    final token = CancelToken();
    _suggestionsCancelToken = token;
    final targetStoryId = story.id;
    final model = resolveSuggestionsModelOption(story);
    final effortSetting = state.readingPrefs.suggestionsReasoningEffort;

    if (mounted) {
      state = state.copyWith(refreshingSuggestions: true);
    }

    try {
      String? externalKey;
      final mergedHeaders = <String, String>{};
      var bodyOverrides = const <String, dynamic>{};
      if (!model.isOfficialNai && model.providerId != null) {
        final pid = model.providerId!;
        externalKey = await _readExternalApiKey(pid);
        final providerHeaders =
            await _readExternalHeaders?.call(pid) ?? const <String, String>{};
        mergedHeaders.addAll(providerHeaders);
        final overrides = await _readModelRequestOverrides?.call(
          pid,
          model.modelId,
        );
        if (overrides != null) {
          for (final entry in overrides.headers.entries) {
            mergedHeaders.removeWhere(
              (existing, _) => existing.toLowerCase() == entry.key.toLowerCase(),
            );
            mergedHeaders[entry.key] = entry.value;
          }
          bodyOverrides = overrides.body;
        }
      }
      final avoidList = !avoidCurrent
          ? const <TextAdventureSuggestion>[]
          : (scopedMode == null
                ? story.suggestions
                : story.suggestions.where((s) => s.mode == scopedMode).toList());
      final next = await _api.generateSuggestions(
        model: model,
        story: story,
        externalApiKey: externalKey,
        sessionId: 'text-studio-${story.id}',
        externalHeaders: mergedHeaders,
        externalBodyOverrides: bodyOverrides,
        avoidSuggestions: avoidList,
        reasoningEffort: effortSetting,
        targetMode: scopedMode,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      if (next.isNotEmpty) {
        final nextStories = [
          for (final s in state.stories)
            s.id == targetStoryId
                ? s.copyWith(
                    suggestions: List.unmodifiable(
                      scopedMode == null
                          ? next
                          : [
                              ...s.suggestions.where(
                                (old) => old.mode != scopedMode,
                              ),
                              ...next,
                            ],
                    ),
                  )
                : s,
        ];
        state = state.copyWith(
          stories: List.unmodifiable(nextStories),
          refreshingSuggestions: false,
        );
        unawaited(
          _storage.saveStories(
            nextStories,
            lastActiveStoryId: state.activeStoryId,
          ),
        );
      } else {
        state = state.copyWith(
          refreshingSuggestions: false,
          errorMessage: avoidCurrent
              ? currentL10n.textStudio_suggestionsEmpty
              : state.errorMessage,
        );
      }
    } catch (e, s) {
      if (e is DioException && CancelToken.isCancel(e)) {
        return;
      }
      AppLogger.w('TextStudio refreshSuggestions failed: $e', 'TEXT_STUDIO');
      if (avoidCurrent) {
        AppLogger.e('Manual refreshSuggestions failed', e, s);
      }
      if (mounted && identical(_suggestionsCancelToken, token)) {
        state = state.copyWith(
          refreshingSuggestions: false,
          errorMessage: avoidCurrent ? _formatError(e) : state.errorMessage,
        );
      }
    } finally {
      if (identical(_suggestionsCancelToken, token)) {
        _suggestionsCancelToken = null;
      }
    }
  }

  void stopGeneration() {
    final targetBlockId = _activeTargetBlockId;
    final targetBranchIndex = _activeTargetBranchIndex;
    final hasContent = _activeHasWrittenContent;
    final piStoryId = _activePiStoryId;
    _activeTargetBlockId = null;
    _activeTargetBranchIndex = null;
    _activeHasWrittenContent = false;
    _activePiStoryId = null;
    if (piStoryId != null) {
      _activePiCancelled = true;
      if (_piBridge != null) {
        unawaited(_piBridge.abort(piStoryId));
      }
    }
    _activeCancelToken?.cancel('user_stopped');
    _activeSubscription?.cancel();
    _activeCancelToken = null;
    _activeSubscription = null;
    if (!hasContent && targetBlockId != null && targetBranchIndex != null) {
      _cleanupEmptyBranch(targetBlockId, targetBranchIndex);
    }
    if (mounted && state.generating) {
      state = state.copyWith(
        generating: false,
        tokensPerSecond: 0,
        thinkingText: '',
        thinkingCompleted: false,
        activeToolSteps: const [],
      );
    }
  }

  void undoLastBlock() {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    _lastFailedRequest = null;
    state = state.copyWith(clearGenerationError: true);
    final story = state.activeStory;
    if (story == null || story.blocks.length <= 1) return;
    final remaining = story.blocks.sublist(0, story.blocks.length - 1);
    final remainingIds = {for (final b in remaining) b.id};
    final keptCompactions = story.compactions
        .where((c) => remainingIds.contains(c.upToBlockId))
        .toList();
    _idleElapsedSeconds = 0;
    _idleFiredSinceLastInput = false;
    final restoredDeck = _restoreDeckSnapshot(
      remaining,
      story.initialActionDeck,
    );
    final restoredAmb = resolveStorySoundscapeLayers(
      story,
      upToBlockIndex: remaining.length - 1,
    );
    final restoredBgm = resolveStoryBgmState(
      story,
      upToBlockIndex: remaining.length - 1,
    );
    final restoredVisual = resolveStoryVisualSnapshot(
      story,
      upToBlockIndex: remaining.length - 1,
    );
    _lastDeadlineTickSecond.clear();
    _clearComposerDeckTransient(story.id);
    _updateActiveStory(
      (s) => s.copyWith(
        blocks: List.unmodifiable(remaining),
        compactions: List.unmodifiable(keptCompactions),
        piSentContextDigests: const {},
        scheduledEvents: const [],
        proactiveBurstCount: 0,
        stageState: s.stageState.copyWith(
          ambLayers: List.unmodifiable(restoredAmb),
          activeBgm: restoredBgm,
          clearActiveBgm: restoredBgm == null,
          visualStage: restoredVisual,
        ),
        actionDeck: restoredDeck,
        clearActionDeck: restoredDeck == null,
        clearPendingRollCheck: true,
      ),
    );
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
    _syncProactiveTicker();
    _syncPiLeafAfterRewind();
  }

  void rewindToBlock(String blockId) {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    _lastFailedRequest = null;
    state = state.copyWith(clearGenerationError: true);
    final story = state.activeStory;
    if (story == null) return;
    final idx = story.blocks.indexWhere((b) => b.id == blockId);
    if (idx < 0 || idx >= story.blocks.length - 1) return;
    final remaining = story.blocks.sublist(0, idx + 1);
    final remainingIds = {for (final b in remaining) b.id};
    final keptCompactions = story.compactions
        .where((c) => remainingIds.contains(c.upToBlockId))
        .toList();
    _idleElapsedSeconds = 0;
    _idleFiredSinceLastInput = false;
    final restoredDeck = _restoreDeckSnapshot(
      remaining,
      story.initialActionDeck,
    );
    final restoredAmb = resolveStorySoundscapeLayers(
      story,
      upToBlockIndex: idx,
    );
    final restoredBgm = resolveStoryBgmState(story, upToBlockIndex: idx);
    final restoredVisual = resolveStoryVisualSnapshot(
      story,
      upToBlockIndex: idx,
    );
    _lastDeadlineTickSecond.clear();
    _clearComposerDeckTransient(story.id);
    _updateActiveStory(
      (s) => s.copyWith(
        blocks: List.unmodifiable(remaining),
        compactions: List.unmodifiable(keptCompactions),
        piSentContextDigests: const {},
        scheduledEvents: const [],
        proactiveBurstCount: 0,
        stageState: s.stageState.copyWith(
          ambLayers: List.unmodifiable(restoredAmb),
          activeBgm: restoredBgm,
          clearActiveBgm: restoredBgm == null,
          visualStage: restoredVisual,
        ),
        actionDeck: restoredDeck,
        clearActionDeck: restoredDeck == null,
        clearPendingRollCheck: true,
      ),
    );
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
    _syncProactiveTicker();
    _syncPiLeafAfterRewind();
  }

  void _syncPiLeafAfterRewind() {
    final story = state.activeStory;
    if (story == null ||
        !story.isThirdPartyEngine ||
        _piBridge == null ||
        story.piSessionFile == null ||
        story.piSessionFile!.isEmpty) {
      return;
    }
    String? targetEntryId;
    if (story.blocks.isNotEmpty) {
      final lastBlock = story.blocks.last;
      final trailingCmp = story.compactions
          .where((c) => c.upToBlockId == lastBlock.id && c.piEntryId != null)
          .lastOrNull;
      if (trailingCmp != null) {
        targetEntryId = trailingCmp.piEntryId;
      } else {
        for (var i = story.blocks.length - 1; i >= 0; i--) {
          final b = story.blocks[i];
          final candidate = b.activePiEntryId ?? b.piUserEntryId;
          if (candidate != null && candidate.isNotEmpty) {
            targetEntryId = candidate;
            break;
          }
        }
      }
    }
    final model = resolveModelOption(story);
    unawaited(
      _piBridge
          .branchTo(story: story, model: model, entryId: targetEntryId)
          .catchError((Object e) {
            AppLogger.w('Story Pi rewind sync skipped: $e', 'TEXT_STORY_PI');
          }),
    );
  }

  void cycleBlockBranch(String blockId, int delta) {
    _updateActiveStory((s) {
      final targetIdx = s.blocks.indexWhere((b) => b.id == blockId);
      final baseBefore = targetIdx > 0
          ? resolveStorySoundscapeLayers(s, upToBlockIndex: targetIdx - 1)
          : const <TextSoundAmbLayer>[];
      final baseBgmBefore = targetIdx > 0
          ? resolveStoryBgmState(s, upToBlockIndex: targetIdx - 1)
          : null;
      final baseVisualBefore = targetIdx > 0
          ? resolveStoryVisualSnapshot(s, upToBlockIndex: targetIdx - 1)
          : TextStageVisualSnapshot.empty;
      List<TextSoundAmbLayer>? updatedStageAmb;
      TextSoundBgmState? updatedStageBgm;
      var updatedStageBgmSet = false;
      TextStageVisualSnapshot? updatedStageVisual;
      final next = [
        for (var i = 0; i < s.blocks.length; i++)
          if (i == targetIdx && s.blocks[i].branches.length > 1)
            (() {
              final b = s.blocks[i];
              final nextBranchIdx = (b.branchIndex + delta) % b.branches.length;
              final nextText = b.branches[nextBranchIdx];
              final nextSnap =
                  b.source == TextBlockSource.ai && !b.source.isOoc
                  ? List<TextSoundAmbLayer>.unmodifiable(
                      TextNarrativeStageParser.extractFinalAmbSnapshot(
                        nextText,
                        baseLayers: baseBefore,
                      ),
                    )
                  : b.soundscapeSnapshotAfter;
              final nextBgmSnap =
                  b.source == TextBlockSource.ai && !b.source.isOoc
                  ? TextNarrativeStageParser.extractFinalBgm(
                      nextText,
                      baseBgm: baseBgmBefore,
                    )
                  : b.bgmSnapshotAfter;
              final nextBgmCleared =
                  b.source == TextBlockSource.ai && !b.source.isOoc
                  ? (nextBgmSnap == null &&
                        (baseBgmBefore != null ||
                            TextNarrativeStageParser.parse(
                              nextText,
                            ).hasBgmMarkup))
                  : b.bgmCleared;
              final nextVisualSnap =
                  (b.source == TextBlockSource.ai ||
                          b.source == TextBlockSource.edited) &&
                      !b.source.isOoc &&
                      state.hasVisualStageAssetsFor(s)
                  ? TextNarrativeStageParser.extractFinalVisualSnapshot(
                      nextText,
                      baseSnapshot: baseVisualBefore,
                      entities: state.resolveStageEntitiesFor(s),
                      backdrops: state.resolveBackdropsFor(s),
                    )
                  : b.stageVisualSnapshotAfter;
              if (i == s.blocks.length - 1 && nextSnap != null) {
                updatedStageAmb = nextSnap;
              }
              if (i == s.blocks.length - 1 &&
                  b.source == TextBlockSource.ai &&
                  !b.source.isOoc) {
                updatedStageBgmSet = true;
                updatedStageBgm = nextBgmSnap;
              }
              if (i == s.blocks.length - 1 && nextVisualSnap != null) {
                updatedStageVisual = nextVisualSnap;
              }
              return b.copyWith(
                branchIndex: nextBranchIdx,
                soundscapeSnapshotAfter: nextSnap,
                bgmSnapshotAfter: nextBgmSnap,
                clearBgmSnapshotAfter:
                    b.source == TextBlockSource.ai &&
                    !b.source.isOoc &&
                    nextBgmSnap == null,
                bgmCleared: nextBgmCleared,
                stageVisualSnapshotAfter: nextVisualSnap,
              );
            })()
          else
            s.blocks[i],
      ];
      return s.copyWith(
        blocks: List.unmodifiable(next),
        piSentContextDigests: const {},
        stageState: s.stageState.copyWith(
          ambLayers: updatedStageAmb ?? s.stageState.ambLayers,
          activeBgm: updatedStageBgmSet
              ? updatedStageBgm
              : s.stageState.activeBgm,
          clearActiveBgm: updatedStageBgmSet && updatedStageBgm == null,
          visualStage: updatedStageVisual ?? s.stageState.visualStage,
        ),
      );
    }, touchUpdatedAt: false);
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();

    final updated = state.activeStory;
    if (updated == null ||
        !updated.isThirdPartyEngine ||
        _piBridge == null ||
        updated.piSessionFile == null ||
        updated.piSessionFile!.isEmpty) {
      return;
    }
    final target = updated.blocks.where((b) => b.id == blockId).firstOrNull;
    final entryId = target?.activePiEntryId;
    if (entryId != null && entryId.isNotEmpty) {
      final model = resolveModelOption(updated);
      unawaited(
        _piBridge
            .branchTo(story: updated, model: model, entryId: entryId)
            .catchError((Object e) {
              AppLogger.w('Story Pi branch sync skipped: $e', 'TEXT_STORY_PI');
            }),
      );
    }
  }

  // ==================== LOSSLESS COMPACTION (THIRD-PARTY) ====================
  Future<void> compactActiveStory({
    String? instructions,
    bool silentIfSmall = false,
  }) async {
    if (state.generating || state.compacting) return;
    final story = state.activeStory;
    if (story == null || !story.isThirdPartyEngine || _piBridge == null) return;
    final anchorIdx = story.blocks.lastIndexWhere(
      (b) => b.activeText.trim().isNotEmpty,
    );
    if (anchorIdx < 0) return;
    final anchorBlock = story.blocks[anchorIdx];

    state = state.copyWith(compacting: true, clearError: true);
    try {
      final model = resolveModelOption(story);
      final result = await _piBridge.compact(
        story: story,
        model: model,
        instructions: instructions,
      );
      if (!mounted) return;
      final prevAnchorId = story.latestCompaction?.upToBlockId;
      final prevIdx = prevAnchorId == null
          ? -1
          : story.blocks.indexWhere((b) => b.id == prevAnchorId);
      final compactedCount = (anchorIdx - prevIdx).clamp(1, story.blocks.length);

      final checkpoint = TextStoryCompactionCheckpoint(
        id: 'cmp_${_uuid.v4()}',
        upToBlockId: anchorBlock.id,
        summary: result.summary.trim(),
        compactedBlockCount: compactedCount,
        tokensBefore: result.tokensBefore,
        piEntryId: result.entryId.isNotEmpty ? result.entryId : null,
        piParentEntryId: result.parentEntryId,
        createdAt: DateTime.now(),
      );
      updateStoryById(story.id, (s) {
        final filtered = s.compactions
            .where((c) => c.upToBlockId != anchorBlock.id)
            .toList();
        return s.copyWith(
          compactions: List.unmodifiable([...filtered, checkpoint]),
          piSentContextDigests: const {},
          piSessionFile:
              (result.sessionFile != null && result.sessionFile!.isNotEmpty)
              ? result.sessionFile
              : s.piSessionFile,
        );
      });
      state = state.copyWith(compacting: false, clearPiContextUsage: true);
    } catch (e, s) {
      if (!mounted) return;
      final msg = _formatError(e);
      if (!silentIfSmall) {
        AppLogger.e('TextStudio compaction failed', e, s);
      }
      state = state.copyWith(
        compacting: false,
        errorMessage: silentIfSmall ? state.errorMessage : msg,
      );
    }
  }

  Future<void> updateCompactionSummary(
    String checkpointId,
    String newSummary,
  ) async {
    final trimmed = newSummary.trim();
    if (trimmed.isEmpty || state.generating || state.compacting) return;
    final story = state.activeStory;
    if (story == null || !story.isThirdPartyEngine) return;
    final cp = story.compactions
        .where((c) => c.id == checkpointId)
        .firstOrNull;
    if (cp == null) return;

    try {
      String? nextPiEntryId = cp.piEntryId;
      String? nextParentEntryId = cp.piParentEntryId;
      if (_piBridge != null &&
          cp.piEntryId != null &&
          cp.piEntryId!.isNotEmpty) {
        final model = resolveModelOption(story);
        final updated = await _piBridge.updateCompaction(
          story: story,
          model: model,
          compactionEntryId: cp.piEntryId!,
          summary: trimmed,
        );
        nextPiEntryId = updated.entryId;
        nextParentEntryId = updated.parentEntryId ?? nextParentEntryId;
      }
      updateStoryById(story.id, (s) {
        final next = [
          for (final item in s.compactions)
            item.id == checkpointId
                ? item.copyWith(
                    summary: trimmed,
                    piEntryId: nextPiEntryId,
                    piParentEntryId: nextParentEntryId,
                  )
                : item,
        ];
        return s.copyWith(
          compactions: List.unmodifiable(next),
          piSentContextDigests: const {},
        );
      });
    } catch (e, s) {
      AppLogger.e('TextStudio updateCompactionSummary failed', e, s);
      if (mounted) {
        state = state.copyWith(errorMessage: _formatError(e));
      }
    }
  }

  Future<void> undoCompaction(String checkpointId) async {
    if (state.generating || state.compacting) return;
    final story = state.activeStory;
    if (story == null || !story.isThirdPartyEngine) return;
    final idx = story.compactions.indexWhere((c) => c.id == checkpointId);
    if (idx < 0) return;
    final cp = story.compactions[idx];

    try {
      if (_piBridge != null &&
          story.piSessionFile != null &&
          story.piSessionFile!.isNotEmpty) {
        String? restoreEntryId = cp.piParentEntryId;
        if (restoreEntryId == null || restoreEntryId.isEmpty) {
          final anchor = story.blocks
              .where((b) => b.id == cp.upToBlockId)
              .firstOrNull;
          restoreEntryId = anchor?.activePiEntryId ?? anchor?.piUserEntryId;
        }
        final model = resolveModelOption(story);
        await _piBridge.branchTo(
          story: story,
          model: model,
          entryId: restoreEntryId,
        );
      }
      updateStoryById(story.id, (s) {
        final kept = s.compactions.sublist(0, idx);
        return s.copyWith(
          compactions: List.unmodifiable(kept),
          piSentContextDigests: const {},
        );
      });
      if (mounted) {
        state = state.copyWith(clearPiContextUsage: true);
      }
    } catch (e, s) {
      AppLogger.e('TextStudio undoCompaction failed', e, s);
      if (mounted) {
        state = state.copyWith(errorMessage: _formatError(e));
      }
    }
  }

  void editBlock(String blockId, String newText) {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) return;
    final active = state.activeStory;
    String? previousText;
    if (active != null && active.isThirdPartyEngine) {
      final existing = active.blocks.where((b) => b.id == blockId).firstOrNull;
      if (existing != null &&
          !existing.source.isOoc &&
          existing.activeText.trim() != trimmed) {
        previousText = existing.activeText.trim();
      }
    }
    _updateActiveStory((s) {
      final targetIdx = s.blocks.indexWhere((b) => b.id == blockId);
      final baseVisualBefore = targetIdx > 0 && state.hasVisualStageAssetsFor(s)
          ? resolveStoryVisualSnapshot(s, upToBlockIndex: targetIdx - 1)
          : TextStageVisualSnapshot.empty;
      TextStageVisualSnapshot? updatedTailVisual;
      final next = [
        for (var i = 0; i < s.blocks.length; i++)
          if (i == targetIdx)
            (() {
              final b = s.blocks[i];
              final recalcVisual =
                  !b.source.isOoc &&
                      !b.source.isUserMessage &&
                      state.hasVisualStageAssetsFor(s)
                  ? TextNarrativeStageParser.extractFinalVisualSnapshot(
                      trimmed,
                      baseSnapshot: baseVisualBefore,
                      entities: state.resolveStageEntitiesFor(s),
                      backdrops: state.resolveBackdropsFor(s),
                    )
                  : b.stageVisualSnapshotAfter;
              if (i == s.blocks.length - 1 && recalcVisual != null) {
                updatedTailVisual = recalcVisual;
              }
              return b.copyWith(
                source: b.source == TextBlockSource.ai
                    ? TextBlockSource.edited
                    : b.source,
                branches: List.unmodifiable([
                  for (var j = 0; j < b.branches.length; j++)
                    j == b.branchIndex ? trimmed : b.branches[j],
                ]),
                stageVisualSnapshotAfter: recalcVisual,
              );
            })()
          else
            s.blocks[i],
      ];
      return s.copyWith(
        blocks: List.unmodifiable(next),
        stageState: updatedTailVisual != null
            ? s.stageState.copyWith(visualStage: updatedTailVisual)
            : s.stageState,
      );
    });
    _syncVisualStageForActiveStory();
    if (active != null && previousText != null) {
      String clip(String s) => s.length > 220 ? '${s.substring(0, 220)}…' : s;
      final list = _pendingBlockEdits.putIfAbsent(active.id, () => []);
      list.add('- Replaced: "${clip(previousText)}" -> "${clip(trimmed)}"');
      if (list.length > 8) list.removeAt(0);
    }
  }

  /// 编辑用户消息并从此节点回拨重发（双引擎通用）：
  /// 1. 保留该用户块之前的所有段落与有效压缩检查点，截断其后的旧回复；
  /// 2. 第三方 Pi 引擎先 `await branchTo` 回拨会话树至该用户块之前的最后健康节点；
  /// 3. 用修订后文本覆盖该用户块并按其原输入模式（行动/对话/幕后/正文）立即发起新一轮生成。
  Future<void> editAndResendUserBlock(String blockId, String newText) async {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) return;
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    _lastFailedRequest = null;
    state = state.copyWith(clearGenerationError: true);

    final story = state.activeStory;
    if (story == null) return;
    final idx = story.blocks.indexWhere((b) => b.id == blockId);
    if (idx < 0) return;
    final target = story.blocks[idx];
    if (!target.source.isUserMessage) {
      editBlock(blockId, trimmed);
      return;
    }

    final prefix = story.blocks.sublist(0, idx);
    final prefixIds = {for (final b in prefix) b.id};
    final keptCompactions = story.compactions
        .where((c) => prefixIds.contains(c.upToBlockId))
        .toList();

    // 第三方 Pi 引擎须在发新消息前同步把会话树回拨到该用户消息之前的叶子节点，避免残留旧消息
    if (story.isThirdPartyEngine &&
        _piBridge != null &&
        (story.piSessionFile ?? '').isNotEmpty) {
      String? targetEntryId;
      if (prefix.isNotEmpty) {
        final lastPrefix = prefix.last;
        final trailingCmp = keptCompactions
            .where((c) => c.upToBlockId == lastPrefix.id && c.piEntryId != null)
            .lastOrNull;
        if (trailingCmp != null) {
          targetEntryId = trailingCmp.piEntryId;
        } else {
          for (var i = prefix.length - 1; i >= 0; i--) {
            final b = prefix[i];
            final candidate = b.activePiEntryId ?? b.piUserEntryId;
            if (candidate != null && candidate.isNotEmpty) {
              targetEntryId = candidate;
              break;
            }
          }
        }
      }
      try {
        await _piBridge.branchTo(
          story: story,
          model: resolveModelOption(story),
          entryId: targetEntryId,
        );
      } catch (err) {
        AppLogger.w(
          'TextStudio Pi branchTo before resend failed: $err',
          'TextStudio',
        );
      }
    }

    final updatedUserBlock = target.copyWith(
      branches: List.unmodifiable([
        for (var i = 0; i < target.branches.length; i++)
          i == target.branchIndex ? trimmed : target.branches[i],
      ]),
      clearPiUserEntryId: true,
    );
    final isThirdPartyOoc =
        story.isThirdPartyEngine && target.source == TextBlockSource.oocUser;
    final inputMode = switch (target.source) {
      TextBlockSource.oocUser => TextComposerMode.ooc,
      TextBlockSource.doAction => TextComposerMode.doAction,
      TextBlockSource.sayAction => TextComposerMode.sayAction,
      _ => TextComposerMode.story,
    };
    final aiBlock = TextStoryBlock(
      id: 'blk_${_uuid.v4()}',
      source: isThirdPartyOoc ? TextBlockSource.oocAi : TextBlockSource.ai,
      branches: const [''],
      createdAt: DateTime.now(),
    );

    _idleElapsedSeconds = 0;
    _idleFiredSinceLastInput = false;
    final restoredDeck = _restoreDeckSnapshot(
      [...prefix, updatedUserBlock],
      story.initialActionDeck,
    );
    final restoredAmb = resolveStorySoundscapeLayers(
      story,
      upToBlockIndex: prefix.length - 1,
    );
    final restoredBgm = prefix.isEmpty
        ? null
        : resolveStoryBgmState(story, upToBlockIndex: prefix.length - 1);
    final restoredVisual = prefix.isEmpty
        ? TextStageVisualSnapshot.empty
        : resolveStoryVisualSnapshot(
            story,
            upToBlockIndex: prefix.length - 1,
          );
    _lastDeadlineTickSecond.clear();
    _clearComposerDeckTransient(story.id);
    _turnBackdropUpdatedByToolStories.remove(story.id);
    _turnBgmClearedByToolStories.remove(story.id);
    _updateActiveStory(
      (s) => s.copyWith(
        blocks: List.unmodifiable([...prefix, updatedUserBlock, aiBlock]),
        compactions: List.unmodifiable(keptCompactions),
        piSentContextDigests: const {},
        scheduledEvents: const [],
        proactiveBurstCount: 0,
        stageState: s.stageState.copyWith(
          ambLayers: List.unmodifiable(restoredAmb),
          activeBgm: restoredBgm,
          clearActiveBgm: restoredBgm == null,
          visualStage: restoredVisual,
        ),
        actionDeck: restoredDeck,
        clearActionDeck: restoredDeck == null,
        clearPendingRollCheck: true,
      ),
    );
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
    _syncProactiveTicker();

    await _runStreamingIntoBlock(
      targetBlockId: aiBlock.id,
      branchIndex: 0,
      userInputText: trimmed,
      playerBlockId: updatedUserBlock.id,
      isOocChat: isThirdPartyOoc,
      inputMode: inputMode,
      invokedActions: updatedUserBlock.invokedActions,
      discardedActions: updatedUserBlock.discardedActions,
    );
  }

  void attachIllustration(String blockId, TextSceneIllustration illustration) {
    _updateActiveStory((s) {
      final next = [
        for (final b in s.blocks)
          if (b.id == blockId) b.copyWith(illustration: illustration) else b,
      ];
      return s.copyWith(blocks: List.unmodifiable(next));
    });
  }

  void toggleIllustrationCollapsed(String blockId) {
    _updateActiveStory((s) {
      final next = [
        for (final b in s.blocks)
          if (b.id == blockId && b.illustration != null)
            b.copyWith(
              illustration: b.illustration!.copyWith(
                collapsed: !b.illustration!.collapsed,
              ),
            )
          else
            b,
      ];
      return s.copyWith(blocks: List.unmodifiable(next));
    }, touchUpdatedAt: false);
  }

  void removeIllustration(String blockId) {
    _updateActiveStory((s) {
      final next = [
        for (final b in s.blocks)
          if (b.id == blockId) b.copyWith(clearIllustration: true) else b,
      ];
      return s.copyWith(blocks: List.unmodifiable(next));
    });
  }

  // ==================== LOREBOOK & SHARED GROUPS ====================
  void updateStoryLoreSettings({
    String? storyId,
    int? tokenBudget,
    int? scanDepth,
    bool? recursiveScanning,
  }) {
    final targetId = storyId ?? state.activeStory?.id;
    if (targetId == null) return;
    updateStoryById(
      targetId,
      (s) => s.copyWith(
        loreTokenBudget: tokenBudget?.clamp(0, 65536),
        loreScanDepth: scanDepth?.clamp(1, 30),
        loreRecursiveScanning: recursiveScanning,
      ),
      touchUpdatedAt: false,
    );
  }

  TextLorebookEntry addLorebook({
    required String name,
    required List<String> keys,
    required String content,
    String? storyId,
    String? groupId,
    bool enabled = true,
    String category = LorebookCategories.uncategorized,
    String? iconName,
    LorebookTriggerMode triggerMode = LorebookTriggerMode.keyword,
    List<String> secondaryKeys = const [],
    LorebookSelectiveLogic selectiveLogic = LorebookSelectiveLogic.andAny,
    bool caseSensitive = false,
    bool matchWholeWords = false,
    bool useRegex = false,
    int priority = 100,
    int sticky = 0,
    int cooldown = 0,
    int delay = 0,
    bool excludeRecursion = false,
    bool preventRecursion = false,
    bool delayUntilRecursion = false,
    bool? highlightInProse,
  }) {
    final normalizedGroup = groupId?.trim().isNotEmpty == true ? groupId : null;
    final normalizedStory =
        normalizedGroup == null && storyId?.trim().isNotEmpty == true
        ? storyId
        : null;
    final entry = TextLorebookEntry(
      id: 'lore_${_uuid.v4()}',
      name: name.trim().isEmpty ? 'Untitled' : name.trim(),
      keys: List.unmodifiable(
        keys.map((k) => k.trim()).where((k) => k.isNotEmpty),
      ),
      content: content.trim(),
      enabled: enabled,
      storyId: normalizedStory,
      groupId: normalizedGroup,
      category: LorebookCategories.normalize(category),
      iconName: (iconName != null && iconName.trim().isNotEmpty)
          ? iconName.trim()
          : null,
      triggerMode: triggerMode,
      secondaryKeys: List.unmodifiable(
        secondaryKeys.map((k) => k.trim()).where((k) => k.isNotEmpty),
      ),
      selectiveLogic: selectiveLogic,
      caseSensitive: caseSensitive,
      matchWholeWords: matchWholeWords,
      useRegex: useRegex,
      priority: priority,
      sticky: sticky.clamp(0, 99),
      cooldown: cooldown.clamp(0, 99),
      delay: delay.clamp(0, 999),
      excludeRecursion: excludeRecursion,
      preventRecursion: preventRecursion,
      delayUntilRecursion: delayUntilRecursion,
      highlightInProse: highlightInProse,
    );
    final next = [entry, ...state.lorebooks];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    _ensureCategoryRegistered(
      storyId: normalizedStory,
      groupId: normalizedGroup,
      category: entry.category,
    );
    return entry;
  }

  void _ensureCategoryRegistered({
    String? storyId,
    String? groupId,
    required String category,
  }) {
    final norm = LorebookCategories.normalize(category);
    if (norm.isEmpty) return;
    if (groupId != null && groupId.isNotEmpty) {
      final group = state.lorebookGroups
          .where((g) => g.id == groupId)
          .firstOrNull;
      if (group != null && !group.lorebookCategories.contains(norm)) {
        updateLorebookGroup(
          group.copyWith(
            lorebookCategories: List.unmodifiable([
              ...group.lorebookCategories,
              norm,
            ]),
          ),
        );
      }
      return;
    }
    if (storyId != null && storyId.isNotEmpty) {
      final story = state.stories.where((s) => s.id == storyId).firstOrNull;
      if (story != null && !story.lorebookCategories.contains(norm)) {
        updateStoryById(
          storyId,
          (s) => s.copyWith(
            lorebookCategories: List.unmodifiable([
              ...s.lorebookCategories,
              norm,
            ]),
          ),
          touchUpdatedAt: false,
        );
      }
      return;
    }
    // 通用素材库（无 storyId 且无 groupId）
    if (!state.generalAssets.lorebookCategories.contains(norm)) {
      _updateGeneralAssets(
        state.generalAssets.copyWith(
          lorebookCategories: List.unmodifiable([
            ...state.generalAssets.lorebookCategories,
            norm,
          ]),
        ),
      );
    }
  }

  /// 更新指定故事或共享世界观组的自由分类清单与分类图标，并同步应用重命名（更新词条分类）与删除（词条平滑回落未分类）。
  void updateLorebookCategories({
    String? storyId,
    String? groupId,
    required List<String> categories,
    Map<String, String>? categoryIcons,
    Map<String, String> renames = const {},
    Set<String> deleted = const {},
  }) {
    final normalizedCats = LorebookCategories.normalizeList(categories);
    final hasGroup = groupId != null && groupId.trim().isNotEmpty;
    final hasStory = !hasGroup && storyId != null && storyId.trim().isNotEmpty;

    Map<String, String> mergeIcons(Map<String, String> existing) {
      if (categoryIcons != null) {
        return LorebookCategories.normalizeIconMap(categoryIcons);
      }
      if (existing.isEmpty || (renames.isEmpty && deleted.isEmpty)) {
        return existing;
      }
      final next = <String, String>{};
      for (final entry in existing.entries) {
        if (deleted.contains(entry.key)) continue;
        final targetKey = renames[entry.key] ?? entry.key;
        final normKey = LorebookCategories.normalize(targetKey);
        if (normKey.isNotEmpty && entry.value.trim().isNotEmpty) {
          next[normKey] = entry.value.trim();
        }
      }
      return Map.unmodifiable(next);
    }

    if (hasGroup) {
      final group = state.lorebookGroups
          .where((g) => g.id == groupId)
          .firstOrNull;
      if (group != null) {
        updateLorebookGroup(
          group.copyWith(
            lorebookCategories: normalizedCats,
            lorebookCategoryIcons: mergeIcons(group.lorebookCategoryIcons),
          ),
        );
      }
    } else if (hasStory) {
      updateStoryById(
        storyId,
        (s) => s.copyWith(
          lorebookCategories: normalizedCats,
          lorebookCategoryIcons: mergeIcons(s.lorebookCategoryIcons),
        ),
        touchUpdatedAt: false,
      );
    } else {
      _updateGeneralAssets(
        state.generalAssets.copyWith(
          lorebookCategories: normalizedCats,
          lorebookCategoryIcons: mergeIcons(
            state.generalAssets.lorebookCategoryIcons,
          ),
        ),
      );
    }

    if (renames.isEmpty && deleted.isEmpty) return;
    var changed = false;
    final nextLore = [
      for (final e in state.lorebooks)
        () {
          final inScope = hasGroup
              ? e.groupId == groupId
              : (hasStory ? e.storyId == storyId : e.isUnassigned);
          if (!inScope || e.category.isEmpty) return e;
          if (renames.containsKey(e.category)) {
            final target = LorebookCategories.normalize(renames[e.category]);
            if (target != e.category) {
              changed = true;
              return e.copyWith(category: target);
            }
          } else if (deleted.contains(e.category)) {
            changed = true;
            return e.copyWith(category: LorebookCategories.uncategorized);
          }
          return e;
        }(),
    ];
    if (changed) {
      state = state.copyWith(lorebooks: List.unmodifiable(nextLore));
      unawaited(_storage.saveLorebooks(nextLore));
    }
  }

  void moveLorebook(
    String entryId, {
    String? storyId,
    String? groupId,
  }) => batchMoveLorebooks([entryId], storyId: storyId, groupId: groupId);

  void batchMoveLorebooks(
    Iterable<String> entryIds, {
    String? storyId,
    String? groupId,
  }) {
    final targets = entryIds.toSet();
    if (targets.isEmpty) return;
    final normalizedGroup = groupId?.trim().isNotEmpty == true ? groupId : null;
    final normalizedStory =
        normalizedGroup == null && storyId?.trim().isNotEmpty == true
        ? storyId
        : null;
    final next = [
      for (final e in state.lorebooks)
        if (targets.contains(e.id))
          e.copyWith(
            storyId: normalizedStory,
            clearStoryId: normalizedStory == null,
            groupId: normalizedGroup,
            clearGroupId: normalizedGroup == null,
          )
        else
          e,
    ];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
  }

  TextLorebookGroup addLorebookGroup({
    required String name,
    String description = '',
    TextCodexPackKind kind = TextCodexPackKind.project,
    String? folderId,
  }) {
    final maxOrder = state.lorebookGroups.fold<int>(
      -1,
      (m, g) => g.order > m ? g.order : m,
    );
    final group = TextLorebookGroup(
      id: 'lgrp_${_uuid.v4()}',
      name: name.trim().isEmpty ? 'Untitled Group' : name.trim(),
      description: description.trim(),
      kind: kind,
      folderId: (folderId != null && folderId.trim().isNotEmpty)
          ? folderId.trim()
          : null,
      order: maxOrder + 1,
      createdAt: DateTime.now(),
    );
    final next = [...state.lorebookGroups, group];
    state = state.copyWith(lorebookGroups: List.unmodifiable(next));
    unawaited(_storage.saveLorebookGroups(next));
    return group;
  }

  /// 将「轻量世界书」无损升级为「完整设定项目」（解锁场景背景/音频/关联角色模块）。
  void upgradeLorebookGroupToProject(String groupId) {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null || group.isFullProject) return;
    updateLorebookGroup(group.copyWith(kind: TextCodexPackKind.project));
  }

  void setWorldGroupDefaultBackdrop(String groupId, String? backdropId) {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    final clean = backdropId?.trim();
    updateLorebookGroup(
      group.copyWith(
        defaultBackdropId: clean,
        clearDefaultBackdropId: clean == null || clean.isEmpty,
      ),
    );
    if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncVisualStageForActiveStory();
    }
  }

  // ==================== CODEX FOLDERS & PACK ORDERING (#11) ====================

  TextCodexFolder createCodexFolder(String name) {
    final maxOrder = state.codexFolders.fold<int>(
      -1,
      (m, f) => f.order > m ? f.order : m,
    );
    final folder = TextCodexFolder(
      id: 'cfld_${_uuid.v4()}',
      name: name.trim().isEmpty ? '新文件夹' : name.trim(),
      order: maxOrder + 1,
      createdAt: DateTime.now(),
    );
    final next = [...state.codexFolders, folder];
    state = state.copyWith(codexFolders: List.unmodifiable(next));
    unawaited(_storage.saveCodexFolders(next));
    return folder;
  }

  void updateCodexFolder(
    String folderId, {
    String? name,
    bool? collapsed,
  }) {
    final next = [
      for (final f in state.codexFolders)
        if (f.id == folderId)
          f.copyWith(
            name: (name != null && name.trim().isNotEmpty)
                ? name.trim()
                : f.name,
            collapsed: collapsed ?? f.collapsed,
          )
        else
          f,
    ];
    state = state.copyWith(codexFolders: List.unmodifiable(next));
    unawaited(_storage.saveCodexFolders(next));
  }

  void deleteCodexFolder(String folderId) {
    final nextFolders = state.codexFolders
        .where((f) => f.id != folderId)
        .toList();
    var groupsChanged = false;
    final nextGroups = [
      for (final g in state.lorebookGroups)
        if (g.folderId == folderId)
          (() {
            groupsChanged = true;
            return g.copyWith(clearFolderId: true);
          })()
        else
          g,
    ];
    state = state.copyWith(
      codexFolders: List.unmodifiable(nextFolders),
      lorebookGroups: groupsChanged
          ? List.unmodifiable(nextGroups)
          : state.lorebookGroups,
    );
    unawaited(_storage.saveCodexFolders(nextFolders));
    if (groupsChanged) {
      unawaited(_storage.saveLorebookGroups(nextGroups));
    }
  }

  void moveLorebookGroupToFolder(String groupId, String? folderId) {
    final cleanFolder =
        (folderId != null &&
            folderId.trim().isNotEmpty &&
            state.codexFolders.any((f) => f.id == folderId.trim()))
        ? folderId.trim()
        : null;
    final next = [
      for (final g in state.lorebookGroups)
        if (g.id == groupId)
          g.copyWith(
            folderId: cleanFolder,
            clearFolderId: cleanFolder == null,
          )
        else
          g,
    ];
    state = state.copyWith(lorebookGroups: List.unmodifiable(next));
    unawaited(_storage.saveLorebookGroups(next));
  }

  /// 按指定 ID 顺序重排设定包（可选同步设置拖放后的目标文件夹）。
  void reorderLorebookGroups(
    List<String> orderedGroupIds, {
    String? movedGroupId,
    String? targetFolderId,
    bool updateMovedFolder = false,
  }) {
    final byId = {for (final g in state.lorebookGroups) g.id: g};
    final result = <TextLorebookGroup>[];
    final seen = <String>{};
    for (final id in orderedGroupIds) {
      final g = byId[id];
      if (g == null || !seen.add(id)) continue;
      final adjusted = (updateMovedFolder && id == movedGroupId)
          ? g.copyWith(
              folderId: targetFolderId,
              clearFolderId: targetFolderId == null || targetFolderId.isEmpty,
            )
          : g;
      result.add(adjusted.copyWith(order: result.length));
    }
    for (final g in state.lorebookGroups) {
      if (seen.add(g.id)) {
        result.add(g.copyWith(order: result.length));
      }
    }
    state = state.copyWith(lorebookGroups: List.unmodifiable(result));
    unawaited(_storage.saveLorebookGroups(result));
  }

  void reorderCodexFolders(List<String> orderedFolderIds) {
    final byId = {for (final f in state.codexFolders) f.id: f};
    final result = <TextCodexFolder>[];
    final seen = <String>{};
    for (final id in orderedFolderIds) {
      final f = byId[id];
      if (f == null || !seen.add(id)) continue;
      result.add(f.copyWith(order: result.length));
    }
    for (final f in state.codexFolders) {
      if (seen.add(f.id)) {
        result.add(f.copyWith(order: result.length));
      }
    }
    state = state.copyWith(codexFolders: List.unmodifiable(result));
    unawaited(_storage.saveCodexFolders(result));
  }

  /// 本会话局部排除/恢复某个已挂载设定包中的单项素材（#8：不污染设定库母包）。
  void toggleStoryGroupExclusion(
    String storyId,
    String groupId, {
    String? backdropId,
    String? audioId,
    String? personaId,
    String? lorebookId,
  }) {
    updateStoryById(storyId, (s) {
      final cur = s.exclusionsForGroup(groupId);
      Set<String> toggle(Set<String> base, String? id) {
        if (id == null || id.isEmpty) return base;
        final copy = {...base};
        if (!copy.remove(id)) copy.add(id);
        return Set.unmodifiable(copy);
      }

      final nextExcl = cur.copyWith(
        backdropIds: toggle(cur.backdropIds, backdropId),
        audioIds: toggle(cur.audioIds, audioId),
        personaIds: toggle(cur.personaIds, personaId),
        lorebookIds: toggle(cur.lorebookIds, lorebookId),
      );
      final map = Map<String, TextStoryPackExclusions>.from(
        s.attachedGroupExclusions,
      );
      if (nextExcl.isEmpty) {
        map.remove(groupId);
      } else {
        map[groupId] = nextExcl;
      }
      return s.copyWith(attachedGroupExclusions: Map.unmodifiable(map));
    });
    if (storyId == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  void resetStoryGroupExclusions(String storyId, String groupId) {
    updateStoryById(storyId, (s) {
      if (!s.attachedGroupExclusions.containsKey(groupId)) return s;
      final map = Map<String, TextStoryPackExclusions>.from(
        s.attachedGroupExclusions,
      )..remove(groupId);
      return s.copyWith(attachedGroupExclusions: Map.unmodifiable(map));
    });
    if (storyId == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  void updateLorebookGroup(TextLorebookGroup updated) {
    final next = [
      for (final g in state.lorebookGroups) g.id == updated.id ? updated : g,
    ];
    state = state.copyWith(lorebookGroups: List.unmodifiable(next));
    unawaited(_storage.saveLorebookGroups(next));
  }

  void deleteLorebookGroup(String groupId) {
    final removedGroup = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    final nextGroups = state.lorebookGroups
        .where((g) => g.id != groupId)
        .toList();
    final removedAudioIds = <String>{
      if (removedGroup != null)
        for (final a in removedGroup.customAudioEntries) ...[a.id, a.customRef],
    };
    // 解除故事挂载、排除项与引用资产并将该组词条退回未归类池，防止遗留悬空引用
    final nextStories = [
      for (final s in state.stories)
        if (s.attachedLoreGroupIds.contains(groupId) ||
            s.attachedGroupExclusions.containsKey(groupId)) ...[
          () {
            final nextAttached = s.attachedLoreGroupIds
                .where((id) => id != groupId)
                .toList(growable: false);
            final nextExclusions = Map<String, TextStoryPackExclusions>.from(
              s.attachedGroupExclusions,
            )..remove(groupId);
            final stripped = s.copyWith(
              attachedLoreGroupIds: List.unmodifiable(nextAttached),
              attachedGroupExclusions: Map.unmodifiable(nextExclusions),
            );
            final remainingBackdrops = stripped.resolveEffectiveBackdrops(
              lorebookGroups: nextGroups,
              generalAssets: state.generalAssets,
            );
            final remainingEntities = stripped.resolveEffectiveStageEntities(
              state.personas,
              lorebookGroups: nextGroups,
            );
            final remainingAudio = {
              for (final a in stripped.resolveEffectiveAudioEntries(
                lorebookGroups: nextGroups,
                generalAssets: state.generalAssets,
              )) ...[a.id, a.customRef],
            };
            final staleAudio = removedAudioIds.difference(remainingAudio);
            final clearDefBg =
                stripped.defaultBackdropId != null &&
                !remainingBackdrops.any(
                  (b) => b.id == stripped.defaultBackdropId,
                );
            final nextAmb = staleAudio.isEmpty
                ? stripped.stageState.ambLayers
                : stripped.stageState.ambLayers
                      .where((l) => !staleAudio.contains(l.id))
                      .toList(growable: false);
            final clearBgm =
                stripped.stageState.activeBgm != null &&
                staleAudio.contains(stripped.stageState.activeBgm!.id);
            return stripped.copyWith(
              clearDefaultBackdropId: clearDefBg,
              stageState: stripped.stageState.copyWith(
                ambLayers: List.unmodifiable(nextAmb),
                clearActiveBgm: clearBgm,
                visualStage: stripped.stageState.visualStage.pruneMissingAssets(
                  entities: remainingEntities,
                  backdrops: remainingBackdrops,
                ),
              ),
            );
          }(),
        ] else
          s,
    ];
    final nextLore = [
      for (final e in state.lorebooks)
        e.groupId == groupId ? e.copyWith(clearGroupId: true) : e,
    ];
    var scenariosChanged = false;
    final nextScenarios = [
      for (final scn in state.customScenarios)
        if (scn.linkedLoreGroupId == groupId) ...[
          () {
            scenariosChanged = true;
            return scn.copyWith(clearLinkedLoreGroupId: true);
          }(),
        ] else
          scn,
    ];
    state = state.copyWith(
      lorebookGroups: List.unmodifiable(nextGroups),
      stories: List.unmodifiable(nextStories),
      lorebooks: List.unmodifiable(nextLore),
      customScenarios: scenariosChanged
          ? List.unmodifiable(nextScenarios)
          : state.customScenarios,
    );
    unawaited(_storage.saveLorebookGroups(nextGroups));
    unawaited(
      _storage.saveStories(nextStories, lastActiveStoryId: state.activeStoryId),
    );
    unawaited(_storage.saveLorebooks(nextLore));
    if (scenariosChanged) {
      unawaited(_storage.saveCustomScenarios(nextScenarios));
    }
    unawaited(_storage.deleteWorldGroupAssetsDir(groupId));
    unawaited(_soundscape?.stopPreview());
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
  }

  void toggleStoryAttachedLoreGroup(String storyId, String groupId) {
    updateStoryById(storyId, (s) {
      final attached = s.attachedLoreGroupIds.contains(groupId);
      final next = attached
          ? s.attachedLoreGroupIds.where((id) => id != groupId).toList()
          : [...s.attachedLoreGroupIds, groupId];
      return s.copyWith(attachedLoreGroupIds: List.unmodifiable(next));
    });
    if (storyId == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  /// 按故事显式勾选/取消启用全局「通用素材库」（场景背景 + 音乐音频；默认关闭避免跨题材串味）。
  void toggleStoryUseGeneralAssets(String storyId) {
    final target = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null || target.isOfficialEngine) return;
    updateStoryById(
      storyId,
      (s) => s.copyWith(useGeneralAssets: !s.useGeneralAssets),
      touchUpdatedAt: false,
    );
    if (storyId == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  /// 设置或清除故事默认开场背景图 ID。
  void setStoryDefaultBackdrop(String storyId, String? backdropId) {
    final target = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null || target.isOfficialEngine) return;
    final clean = backdropId?.trim();
    final clear = clean == null || clean.isEmpty || target.defaultBackdropId == clean;
    updateStoryById(
      storyId,
      (s) => s.copyWith(
        defaultBackdropId: clear ? null : clean,
        clearDefaultBackdropId: clear,
      ),
      touchUpdatedAt: false,
    );
    if (storyId == state.activeStoryId) {
      _syncVisualStageForActiveStory();
    }
  }

  /// 切换共享世界观组的常驻角色 / 实体关联（挂载该世界观组的故事会自动带入这些角色）。
  void toggleWorldGroupPersona(String groupId, String personaId) {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    final linked = group.linkedPersonaIds.contains(personaId);
    final nextIds = linked
        ? group.linkedPersonaIds.where((id) => id != personaId).toList()
        : [...group.linkedPersonaIds, personaId];
    updateLorebookGroup(
      group.copyWith(linkedPersonaIds: List.unmodifiable(nextIds)),
    );
    if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncVisualStageForActiveStory();
    }
  }

  void updateLorebook(TextLorebookEntry updated) {
    final normalized = updated.copyWith(
      category: LorebookCategories.normalize(updated.category),
    );
    final next = [
      for (final e in state.lorebooks) e.id == normalized.id ? normalized : e,
    ];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    _ensureCategoryRegistered(
      storyId: normalized.storyId,
      groupId: normalized.groupId,
      category: normalized.category,
    );
  }

  void toggleLorebook(String id) {
    final next = [
      for (final e in state.lorebooks)
        e.id == id ? e.copyWith(enabled: !e.enabled) : e,
    ];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
  }

  /// 为 Text Agent / 协作工具提供：按故事 ID 替换并落盘。
  void updateStoryById(
    String storyId,
    TextStory Function(TextStory current) transform, {
    bool touchUpdatedAt = true,
  }) {
    final target = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null) return;
    final updated = transform(target).copyWith(
      updatedAt: touchUpdatedAt ? DateTime.now() : target.updatedAt,
    );
    final nextStories = [
      for (final s in state.stories) s.id == storyId ? updated : s,
    ];
    state = state.copyWith(stories: List.unmodifiable(nextStories));
    unawaited(
      _storage.saveStories(nextStories, lastActiveStoryId: state.activeStoryId),
    );
  }

  /// 批量新增世界书词条（一次原子写盘，供 Text Agent 模组构筑使用）。
  List<TextLorebookEntry> batchAddLorebooks(
    List<
      ({
        String name,
        List<String> keys,
        String content,
        bool enabled,
        String? storyId,
        String? groupId,
      })
    >
    items,
  ) {
    final created = <TextLorebookEntry>[];
    for (final item in items) {
      final gid = item.groupId?.trim().isNotEmpty == true
          ? item.groupId!.trim()
          : null;
      final sid = gid == null && item.storyId?.trim().isNotEmpty == true
          ? item.storyId!.trim()
          : null;
      created.add(
        TextLorebookEntry(
          id: 'lore_${_uuid.v4()}',
          name: item.name.trim().isEmpty ? 'Untitled' : item.name.trim(),
          keys: List.unmodifiable(
            item.keys.map((k) => k.trim()).where((k) => k.isNotEmpty),
          ),
          content: item.content.trim(),
          enabled: item.enabled,
          storyId: sid,
          groupId: gid,
        ),
      );
    }
    if (created.isEmpty) return const [];
    final next = [...created, ...state.lorebooks];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    return List.unmodifiable(created);
  }

  void deleteLorebook(String id) {
    final next = state.lorebooks.where((e) => e.id != id).toList();
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
  }

  // ==================== CUSTOM PRESETS & SCENARIOS ====================
  /// 按同引擎规则将指定预设安全应用到当前活跃故事；跨引擎调用直接拒绝返回 false。
  bool applyPresetForActiveStory(
    TextStoryEngine presetEngine,
    TextGenerationParams presetParams,
  ) {
    final active = state.activeStory;
    if (active == null || active.engine != presetEngine) return false;
    updateParams(active.params.applyPresetForEngine(presetEngine, presetParams));
    return true;
  }

  TextSamplingPreset saveCustomPreset({
    String? id,
    required String name,
    String description = '',
    required TextGenerationParams params,
    TextStoryEngine engine = TextStoryEngine.officialNai,
  }) {
    final presetId =
        (id != null && id.trim().isNotEmpty) ? id.trim() : 'preset_${_uuid.v4()}';
    final entry = TextSamplingPreset(
      id: presetId,
      name: name.trim().isEmpty ? 'Untitled Preset' : name.trim(),
      description: description.trim(),
      engine: engine,
      params: params.copyWith(presetId: presetId),
    );
    final exists = state.customPresets.any((p) => p.id == presetId);
    final next = exists
        ? [
            for (final p in state.customPresets) p.id == presetId ? entry : p,
          ]
        : [...state.customPresets, entry];
    state = state.copyWith(customPresets: List.unmodifiable(next));
    unawaited(_storage.saveCustomPresets(next));
    // 如果当前故事引擎一致且正在使用该预设，同步刷新其参数
    if (state.activeStory?.engine == engine &&
        state.activeStory?.params.presetId == presetId) {
      applyPresetForActiveStory(engine, entry.params);
    }
    return entry;
  }

  void deleteCustomPreset(String id) {
    final next = state.customPresets.where((p) => p.id != id).toList();
    state = state.copyWith(customPresets: List.unmodifiable(next));
    unawaited(_storage.saveCustomPresets(next));
    if (state.activeStory?.params.presetId == id) {
      _updateActiveStory(
        (s) => s.copyWith(params: s.params.copyWith(presetId: 'custom')),
        touchUpdatedAt: false,
      );
    }
  }

  TextScenarioTemplate saveCustomScenario({
    String? id,
    required TextStoryMode mode,
    required String title,
    String description = '',
    String folder = '',
    String genre = '',
    String tags = '',
    String memory = '',
    String authorsNote = '',
    String opening = '',
    List<String> alternateOpenings = const [],
    String? coverPath,
    String characterName = '',
    String creator = '',
    String creatorNotes = '',
    String sourceFormat = 'native',
    String? linkedLoreGroupId,
    bool hasLegacyStatusBar = false,
    TextAdventureNotes adventureNotes = const TextAdventureNotes(),
    List<TextAdventureSuggestion> initialSuggestions = const [],
    List<TextStoryEngine> supportedEngines = const [
      TextStoryEngine.officialNai,
      TextStoryEngine.thirdParty,
    ],
    String boardBlueprint = '',
  }) {
    final scenarioId = (id != null && id.trim().isNotEmpty)
        ? id.trim()
        : 'scenario_${_uuid.v4()}';
    final existing = state.customScenarios
        .where((s) => s.id == scenarioId)
        .firstOrNull;
    final normalizedEngines = supportedEngines.isEmpty
        ? const [TextStoryEngine.officialNai, TextStoryEngine.thirdParty]
        : List<TextStoryEngine>.unmodifiable(supportedEngines.toSet());
    final resolvedAltOpenings = alternateOpenings.isNotEmpty
        ? List<String>.unmodifiable(
            alternateOpenings.map((o) => o.trim()).where((o) => o.isNotEmpty),
          )
        : (existing?.alternateOpenings ?? const <String>[]);
    final resolvedCoverPath = coverPath?.trim().isNotEmpty == true
        ? coverPath!.trim()
        : existing?.coverPath;
    final resolvedLinkedGroup = linkedLoreGroupId?.trim().isNotEmpty == true
        ? linkedLoreGroupId!.trim()
        : existing?.linkedLoreGroupId;
    final resolvedInitialSuggestions = initialSuggestions.isNotEmpty
        ? List<TextAdventureSuggestion>.unmodifiable(initialSuggestions)
        : (existing?.initialSuggestions ?? const <TextAdventureSuggestion>[]);
    final entry = TextScenarioTemplate(
      id: scenarioId,
      mode: mode,
      title: title.trim().isEmpty ? 'Untitled Scenario' : title.trim(),
      subtitle: existing?.subtitle ?? '',
      description: description.trim(),
      folder: folder.trim().isNotEmpty ? folder.trim() : (existing?.folder ?? ''),
      genre: genre.trim(),
      tags: tags.trim(),
      memory: memory.trim(),
      authorsNote: authorsNote.trim(),
      opening: opening.trim(),
      alternateOpenings: resolvedAltOpenings,
      coverPath: resolvedCoverPath,
      characterName: characterName.trim().isNotEmpty
          ? characterName.trim()
          : (existing?.characterName ?? ''),
      creator: creator.trim().isNotEmpty
          ? creator.trim()
          : (existing?.creator ?? ''),
      creatorNotes: creatorNotes.trim().isNotEmpty
          ? creatorNotes.trim()
          : (existing?.creatorNotes ?? ''),
      sourceFormat: sourceFormat != 'native'
          ? sourceFormat.trim()
          : (existing?.sourceFormat ?? 'native'),
      linkedLoreGroupId: resolvedLinkedGroup,
      hasLegacyStatusBar:
          hasLegacyStatusBar || (existing?.hasLegacyStatusBar ?? false),
      adventureNotes: adventureNotes,
      initialSuggestions: resolvedInitialSuggestions,
      initialActionDeck: existing?.initialActionDeck,
      stageEntities: existing?.stageEntities ?? const [],
      stageBackdrops: existing?.stageBackdrops ?? const [],
      supportedEngines: normalizedEngines,
      boardBlueprint: boardBlueprint.trim(),
      isCustom: true,
    );
    final exists = existing != null;
    final next = exists
        ? [
            for (final s in state.customScenarios)
              s.id == scenarioId ? entry : s,
          ]
        : [...state.customScenarios, entry];
    state = state.copyWith(customScenarios: List.unmodifiable(next));
    unawaited(_storage.saveCustomScenarios(next));
    return entry;
  }

  void deleteCustomScenario(String id) {
    final removed = state.customScenarios.where((s) => s.id == id).firstOrNull;
    final next = state.customScenarios.where((s) => s.id != id).toList();
    state = state.copyWith(customScenarios: List.unmodifiable(next));
    unawaited(_storage.saveCustomScenarios(next));
    if (removed?.coverPath != null) {
      unawaited(_storage.deleteCoverFile(removed!.coverPath));
    }
    if (removed != null &&
        (removed.stageEntities.isNotEmpty ||
            removed.stageBackdrops.isNotEmpty)) {
      unawaited(_storage.deleteScenarioStageAssetsDir(removed.id));
    }
  }

  /// 恢复默认示例开局剧本（仅补回当前列表中缺失的默认示例，不覆盖已有同 ID 或自建剧本）。
  void restoreDefaultScenarios() {
    final existingIds = {for (final s in state.customScenarios) s.id};
    final missing = TextStudioStorageService.builtInScenarios
        .where((s) => !existingIds.contains(s.id))
        .toList();
    if (missing.isEmpty) return;
    final next = [...state.customScenarios, ...missing];
    state = state.copyWith(customScenarios: List.unmodifiable(next));
    unawaited(_storage.saveCustomScenarios(next));
  }

  // ==================== CHARACTER & ENTITY LIBRARY ====================
  TextPersona createPersona({
    required String name,
    TextPersonaKind kind = TextPersonaKind.character,
    String summary = '',
    String description = '',
    String povHint = '',
    String? avatarPath,
    TextPersonaAvatarSource avatarSource = TextPersonaAvatarSource.none,
    String sayTone = '',
    String subHint = '',
    String visualPrompt = '',
    TextStageEntity? stageEntity,
    bool isDefault = false,
  }) {
    final now = DateTime.now();
    final effectiveDefault = kind == TextPersonaKind.character && isDefault;
    final persona = TextPersona(
      id: 'persona_${_uuid.v4()}',
      name: name.trim().isEmpty ? 'Unnamed Persona' : name.trim(),
      kind: kind,
      summary: summary.trim(),
      description: description.trim(),
      povHint: kind == TextPersonaKind.entity ? '' : povHint.trim(),
      avatarPath: avatarPath,
      avatarSource: avatarSource,
      sayTone: sayTone.trim(),
      subHint: subHint.trim(),
      visualPrompt: visualPrompt.trim(),
      stageEntity: stageEntity,
      isDefault: effectiveDefault,
      createdAt: now,
      updatedAt: now,
    );
    final next = [
      persona,
      for (final p in state.personas)
        effectiveDefault && p.isDefault ? p.copyWith(isDefault: false) : p,
    ];
    state = state.copyWith(personas: List.unmodifiable(next));
    unawaited(_storage.savePersonas(next));
    return persona;
  }

  void updatePersona(TextPersona updated) {
    final existing = state.personas
        .where((p) => p.id == updated.id)
        .firstOrNull;
    final sanitized = updated.isEntity
        ? updated.copyWith(isDefault: false, povHint: '')
        : updated;
    final stamped = sanitized.copyWith(updatedAt: DateTime.now());
    final removedFiles = existing == null
        ? const <String>{}
        : existing.referencedAssetFileNames.difference(
            stamped.referencedAssetFileNames,
          );
    final next = [
      for (final p in state.personas)
        if (p.id == stamped.id)
          stamped
        else if (stamped.isDefault && p.isDefault)
          p.copyWith(isDefault: false)
        else
          p,
    ];
    // 若角色被切换为「实体」，从已绑定主角的故事中解除主角绑定并转为挂载参演
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        if (stamped.isEntity && s.personaId == stamped.id) ...[
          () {
            storiesChanged = true;
            final nextMounted = s.mountedPersonaIds.contains(stamped.id)
                ? s.mountedPersonaIds
                : [...s.mountedPersonaIds, stamped.id];
            return s.copyWith(
              clearPersonaId: true,
              mountedPersonaIds: List.unmodifiable(nextMounted),
            );
          }(),
        ] else
          s,
    ];
    state = state.copyWith(
      personas: List.unmodifiable(next),
      stories: storiesChanged ? List.unmodifiable(nextStories) : state.stories,
    );
    unawaited(_storage.savePersonas(next));
    if (storiesChanged) {
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: state.activeStoryId,
        ),
      );
    }
    for (final file in removedFiles) {
      unawaited(_storage.deletePersonaAssetFile(stamped.id, file));
    }
    final active = state.activeStory;
    if (active != null &&
        (active.personaId == stamped.id ||
            active.mountedPersonaIds.contains(stamped.id))) {
      _syncPiOptionsForActiveStory();
      _syncVisualStageForActiveStory();
    }
  }

  void deletePersona(String personaId) {
    final removed = state.personas.where((p) => p.id == personaId).firstOrNull;
    final nextPersonas = state.personas
        .where((p) => p.id != personaId)
        .toList();
    final affectedGroupIds = <String>{};
    var groupsChanged = false;
    final nextGroups = [
      for (final g in state.lorebookGroups)
        if (g.linkedPersonaIds.contains(personaId)) ...[
          () {
            groupsChanged = true;
            affectedGroupIds.add(g.id);
            return g.copyWith(
              linkedPersonaIds: List.unmodifiable(
                g.linkedPersonaIds.where((id) => id != personaId),
              ),
            );
          }(),
        ] else
          g,
    ];
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        if (s.personaId == personaId ||
            s.mountedPersonaIds.contains(personaId) ||
            s.attachedLoreGroupIds.any(affectedGroupIds.contains) ||
            s.attachedGroupExclusions.values.any(
              (ex) => ex.personaIds.contains(personaId),
            )) ...[
          () {
            storiesChanged = true;
            final nextMounted = s.mountedPersonaIds
                .where((id) => id != personaId)
                .toList(growable: false);
            final nextExclusions = <String, TextStoryPackExclusions>{};
            for (final entry in s.attachedGroupExclusions.entries) {
              final cleaned = entry.value.copyWith(
                personaIds: entry.value.personaIds
                    .where((id) => id != personaId)
                    .toSet(),
              );
              if (!cleaned.isEmpty) {
                nextExclusions[entry.key] = cleaned;
              }
            }
            final updatedStory = s.copyWith(
              clearPersonaId: s.personaId == personaId,
              mountedPersonaIds: List.unmodifiable(nextMounted),
              attachedGroupExclusions: Map.unmodifiable(nextExclusions),
            );
            final effectiveEntities = updatedStory
                .resolveEffectiveStageEntities(
                  nextPersonas,
                  lorebookGroups: nextGroups,
                );
            final effectiveBackdrops = updatedStory.resolveEffectiveBackdrops(
              lorebookGroups: nextGroups,
              generalAssets: state.generalAssets,
            );
            return updatedStory.copyWith(
              stageState: updatedStory.stageState.copyWith(
                visualStage: updatedStory.stageState.visualStage
                    .pruneMissingAssets(
                      entities: effectiveEntities,
                      backdrops: effectiveBackdrops,
                    ),
              ),
            );
          }(),
        ] else
          s,
    ];
    state = state.copyWith(
      personas: List.unmodifiable(nextPersonas),
      lorebookGroups: groupsChanged
          ? List.unmodifiable(nextGroups)
          : state.lorebookGroups,
      stories: storiesChanged ? List.unmodifiable(nextStories) : state.stories,
    );
    unawaited(_storage.savePersonas(nextPersonas));
    if (groupsChanged) {
      unawaited(_storage.saveLorebookGroups(nextGroups));
    }
    if (storiesChanged) {
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: state.activeStoryId,
        ),
      );
      _syncPiOptionsForActiveStory();
      _syncVisualStageForActiveStory();
    }
    unawaited(_storage.deletePersonaAssetsDir(personaId));
    final legacyAvatar = removed?.avatarPath?.trim() ?? '';
    if (legacyAvatar.isNotEmpty &&
        (legacyAvatar.contains('/') ||
            legacyAvatar.contains('\\') ||
            legacyAvatar.contains(':'))) {
      unawaited(_storage.deleteCoverFile(legacyAvatar));
    }
  }

  void setDefaultPersona(String? personaId) {
    final next = [
      for (final p in state.personas)
        p.copyWith(
          isDefault:
              personaId != null && p.id == personaId && !p.isEntity,
        ),
    ];
    state = state.copyWith(personas: List.unmodifiable(next));
    unawaited(_storage.savePersonas(next));
  }

  void bindStoryPersona(String storyId, String? personaId) {
    final target = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null || target.isOfficialEngine) return;
    final trimmed = personaId?.trim();
    final matched = (trimmed != null && trimmed.isNotEmpty)
        ? state.personas.where((p) => p.id == trimmed).firstOrNull
        : null;
    final valid = matched != null && !matched.isEntity;
    updateStoryById(
      storyId,
      (s) => s.copyWith(
        personaId: valid ? trimmed : null,
        clearPersonaId: !valid,
        mountedPersonaIds: valid && s.mountedPersonaIds.contains(trimmed)
            ? List.unmodifiable(
                s.mountedPersonaIds.where((id) => id != trimmed),
              )
            : s.mountedPersonaIds,
      ),
      touchUpdatedAt: false,
    );
    if (storyId == state.activeStoryId) {
      _syncPiOptionsForActiveStory();
      _syncVisualStageForActiveStory();
    }
  }

  /// 切换将全局角色或常驻实体挂载/移出指定故事（零拷贝共享档案、立绘差分与 GM 标注）。
  void toggleStoryMountedPersona(String storyId, String personaId) {
    final target = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null || target.isOfficialEngine) return;
    final trimmed = personaId.trim();
    if (trimmed.isEmpty || trimmed == target.personaId) return;
    if (!state.personas.any((p) => p.id == trimmed)) return;
    final alreadyMounted = target.mountedPersonaIds.contains(trimmed);
    final nextMounted = alreadyMounted
        ? target.mountedPersonaIds
              .where((id) => id != trimmed)
              .toList(growable: false)
        : [...target.mountedPersonaIds, trimmed];
    updateStoryById(
      storyId,
      (s) {
        final nextStory = s.copyWith(
          mountedPersonaIds: List.unmodifiable(nextMounted),
        );
        if (!alreadyMounted) return nextStory;
        return nextStory.copyWith(
          stageState: nextStory.stageState.copyWith(
            visualStage: nextStory.stageState.visualStage.pruneMissingAssets(
              entities: state.resolveStageEntitiesFor(nextStory),
              backdrops: state.resolveBackdropsFor(nextStory),
            ),
          ),
        );
      },
      touchUpdatedAt: false,
    );
    if (storyId == state.activeStoryId) {
      _syncPiOptionsForActiveStory();
      _syncVisualStageForActiveStory();
    }
  }

  /// 导入自定义 PNG 头像至指定全局角色/实体目录，返回相对文件名。
  Future<String?> importPersonaAvatar({
    required String personaId,
    required String sourcePath,
  }) async {
    final suffix = _uuid.v4().substring(0, 6);
    return _storage.importPersonaAvatar(
      personaId,
      sourcePath,
      slugId: 'avatar_$suffix',
    );
  }

  /// 导入全局角色/实体的演出立绘差分或头身分离图层至 `personas/<safeId>/`，返回相对文件名。
  Future<String?> importPersonaStageImage({
    required String personaId,
    required String sourcePath,
    required String suggestedSlug,
    required bool layered,
  }) async {
    final suffix = _uuid.v4().substring(0, 6);
    final slug = '${suggestedSlug}_$suffix';
    return _storage.importPersonaStageImage(
      personaId,
      sourcePath,
      slugId: slug,
      trimTransparent: !layered,
      maxEdgePx: 2048,
    );
  }

  /// 清理装配台取消保存或中途替换留下的孤立 PNG 文件，避免 `personas/<safeId>/` 磁盘泄漏。
  void deletePersonaAssetFiles(String personaId, Set<String> fileNames) {
    if (fileNames.isEmpty) return;
    final current = state.personas
        .where((p) => p.id == personaId)
        .firstOrNull;
    final stillReferenced = current?.referencedAssetFileNames ?? const <String>{};
    for (final file in fileNames) {
      if (stillReferenced.contains(file)) continue;
      unawaited(_storage.deletePersonaAssetFile(personaId, file));
    }
  }

  /// 导出单个角色/实体（含 PNG 头像与差分立绘）为便携 `.charpack` JSON。
  Future<String?> exportPersonaBundleJson(String personaId) async {
    final target = state.personas.where((p) => p.id == personaId).firstOrNull;
    if (target == null) return null;
    return _storage.exportPersonaBundleJson(target);
  }

  /// 导入便携 `.charpack` JSON（自动解包 PNG 至新角色目录并加入角色与实体库）。
  Future<TextPersona?> importPersonaBundleJson(String rawJson) async {
    final newId = 'persona_${_uuid.v4()}';
    final imported = await _storage.importPersonaBundleJson(
      rawJson,
      newId: newId,
    );
    if (imported == null) return null;
    final next = [imported, ...state.personas];
    state = state.copyWith(personas: List.unmodifiable(next));
    await _storage.savePersonas(next);
    return imported;
  }

  /// 一键将单条世界书词条转换为玩家人设（可选绑定到当前故事）。
  TextPersona? convertLoreToPersona(
    String loreId, {
    bool bindToActiveStory = true,
  }) {
    final lore = state.lorebooks.where((e) => e.id == loreId).firstOrNull;
    if (lore == null) return null;
    final firstSentence = lore.content
        .split(RegExp(r'[\n。！？!?]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    final summary = firstSentence == null
        ? ''
        : (firstSentence.length > 48
              ? '${firstSentence.substring(0, 48)}…'
              : firstSentence);
    final created = createPersona(
      name: lore.name,
      summary: summary,
      description: lore.content,
      povHint: '第二人称「你」= ${lore.name}',
    );
    if (bindToActiveStory && state.activeStory != null) {
      bindStoryPersona(state.activeStory!.id, created.id);
    }
    return created;
  }

  // ==================== PARALLEL STORY FORK ====================
  /// 从指定段落节点派生平行世界线新故事：不修改原故事，独立克隆专属世界书、面板与 Pi 会话树。
  Future<TextStory?> forkStoryFromBlock(
    String blockId, {
    String? storyId,
    String? title,
  }) async {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    final targetStoryId = storyId ?? state.activeStory?.id;
    if (targetStoryId == null) return null;
    final source = state.stories
        .where((s) => s.id == targetStoryId)
        .firstOrNull;
    if (source == null) return null;
    final blockIdx = source.blocks.indexWhere((b) => b.id == blockId);
    if (blockIdx < 0) return null;

    final now = DateTime.now();
    final newStoryId = 'story_${_uuid.v4()}';
    final forkBlocks = List<TextStoryBlock>.unmodifiable(
      source.blocks.sublist(0, blockIdx + 1),
    );
    final forkBlockIds = {for (final b in forkBlocks) b.id};
    final keptCompactions = List<TextStoryCompactionCheckpoint>.unmodifiable(
      source.compactions.where((c) => forkBlockIds.contains(c.upToBlockId)),
    );

    String? clonedPiSession;
    String? clonedBoardSession;
    if (source.isThirdPartyEngine) {
      final cloned = await _storage.cloneStorySessionsForFork(
        targetStoryId: newStoryId,
        sourcePiSessionFile: source.piSessionFile,
        sourceBoardSessionFile: source.boardAgentSessionFile,
      );
      clonedPiSession = cloned.piSessionFile;
      clonedBoardSession = cloned.boardAgentSessionFile;
    }

    // 克隆原故事专属世界书到新故事
    final clonedLore = <TextLorebookEntry>[
      for (final e in state.lorebooks)
        if (e.storyId == source.id)
          e.copyWith(id: 'lore_${_uuid.v4()}', storyId: newStoryId),
    ];

    final resolvedTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : '${source.title} · 分支 #${blockIdx + 1}';

    final forkedDeck = _restoreDeckSnapshot(
      forkBlocks,
      source.initialActionDeck,
    );
    final forkedAmb = resolveStorySoundscapeLayers(
      source,
      upToBlockIndex: blockIdx,
    );
    final forkedBgm = resolveStoryBgmState(
      source,
      upToBlockIndex: blockIdx,
    );
    final forkedVisual = resolveStoryVisualSnapshot(
      source,
      upToBlockIndex: blockIdx,
    );
    if (source.hasVisualStageAssets || source.customAudioEntries.isNotEmpty) {
      await _storage.cloneStoryMediaForFork(
        sourceStoryId: source.id,
        targetStoryId: newStoryId,
      );
    }
    final forkedStory = TextStory(
      id: newStoryId,
      mode: source.mode,
      title: resolvedTitle,
      subtitle: source.subtitle,
      engine: source.engine,
      folder: source.folder,
      folderId: source.folderId,
      modelId: source.modelId,
      providerId: source.providerId,
      genre: source.genre,
      tags: source.tags,
      memory: source.memory,
      authorsNote: source.authorsNote,
      initialBoardBlueprint: source.initialBoardBlueprint,
      adventureNotes: source.adventureNotes,
      attachedLoreGroupIds: List.unmodifiable(source.attachedLoreGroupIds),
      attachedGroupExclusions: Map.unmodifiable(source.attachedGroupExclusions),
      useGeneralAssets: source.useGeneralAssets,
      defaultBackdropId: source.defaultBackdropId,
      lorebookCategories: List.unmodifiable(source.lorebookCategories),
      lorebookCategoryIcons: Map.unmodifiable(source.lorebookCategoryIcons),
      personaId: source.personaId,
      mountedPersonaIds: List.unmodifiable(source.mountedPersonaIds),
      characterName: source.characterName,
      loreTokenBudget: source.loreTokenBudget,
      loreScanDepth: source.loreScanDepth,
      loreRecursiveScanning: source.loreRecursiveScanning,
      forkedFromStoryId: source.id,
      forkedFromStoryTitle: source.title,
      forkedAtBlockIndex: blockIdx,
      forkedAt: now,
      proactiveEnabled: source.proactiveEnabled,
      idleFallbackEnabled: source.idleFallbackEnabled,
      idleFallbackSeconds: source.idleFallbackSeconds,
      stageState: source.stageState.copyWith(
        ambLayers: List.unmodifiable(forkedAmb),
        activeBgm: forkedBgm,
        clearActiveBgm: forkedBgm == null,
        visualStage: forkedVisual,
      ),
      customAudioEntries: List.unmodifiable(source.customAudioEntries),
      stageEntities: List.unmodifiable(source.stageEntities),
      stageBackdrops: List.unmodifiable(source.stageBackdrops),
      actionDeck: forkedDeck,
      initialActionDeck: source.initialActionDeck,
      params: source.params,
      blocks: forkBlocks,
      suggestions: const [],
      boardCards: List.unmodifiable(
        source.boardCards.map((c) => c.copyWith(clearForgeSessionFile: true)),
      ),
      compactions: keptCompactions,
      piSessionFile: clonedPiSession,
      boardAgentSessionFile: clonedBoardSession,
      createdAt: now,
      updatedAt: now,
    );

    final nextStories = [forkedStory, ...state.stories];
    final nextLore = clonedLore.isEmpty
        ? state.lorebooks
        : List<TextLorebookEntry>.unmodifiable([
            ...clonedLore,
            ...state.lorebooks,
          ]);
    _lastFailedRequest = null;
    _idleElapsedSeconds = 0;
    _idleFiredSinceLastInput = false;
    _lastDeadlineTickSecond.clear();
    state = state.copyWith(
      stories: List.unmodifiable(nextStories),
      lorebooks: nextLore,
      activeStoryId: forkedStory.id,
      composerMode: forkedStory.mode == TextStoryMode.adventure
          ? TextComposerMode.doAction
          : TextComposerMode.story,
      activeToolSteps: const [],
      clearPiContextUsage: true,
      clearError: true,
      clearGenerationError: true,
    );
    unawaited(_storage.saveStories(nextStories, lastActiveStoryId: forkedStory.id));
    if (clonedLore.isNotEmpty) {
      unawaited(_storage.saveLorebooks(nextLore));
    }
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
    _syncProactiveTicker();
    if (forkedStory.isThirdPartyEngine &&
        clonedPiSession != null &&
        _piBridge != null) {
      String? targetEntryId;
      final lastBlock = forkBlocks.last;
      final trailingCmp = keptCompactions
          .where((c) => c.upToBlockId == lastBlock.id && c.piEntryId != null)
          .lastOrNull;
      if (trailingCmp != null) {
        targetEntryId = trailingCmp.piEntryId;
      } else {
        for (var i = forkBlocks.length - 1; i >= 0; i--) {
          final candidate =
              forkBlocks[i].activePiEntryId ?? forkBlocks[i].piUserEntryId;
          if (candidate != null && candidate.isNotEmpty) {
            targetEntryId = candidate;
            break;
          }
        }
      }
      final model = resolveModelOption(forkedStory);
      unawaited(
        _piBridge
            .branchTo(
              story: forkedStory,
              model: model,
              entryId: targetEntryId,
            )
            .catchError((Object e) {
              AppLogger.w(
                'Forked Pi session branch alignment skipped: $e',
                'TEXT_STORY_PI',
              );
            }),
      );
    }
    return forkedStory;
  }

  // ==================== REGEX RULES & DIRECTOR MACROS ====================
  TextRegexRule upsertRegexRule(TextRegexRule rule) {
    final id = rule.id.trim().isNotEmpty ? rule.id.trim() : 'rx_${_uuid.v4()}';
    final normalized = rule.copyWith(id: id);
    final exists = state.regexRules.any((r) => r.id == id);
    final next = exists
        ? [for (final r in state.regexRules) r.id == id ? normalized : r]
        : [normalized, ...state.regexRules];
    state = state.copyWith(regexRules: List.unmodifiable(next));
    unawaited(_storage.saveRegexRules(next));
    return normalized;
  }

  void toggleRegexRule(String ruleId) {
    final next = [
      for (final r in state.regexRules)
        r.id == ruleId ? r.copyWith(enabled: !r.enabled) : r,
    ];
    state = state.copyWith(regexRules: List.unmodifiable(next));
    unawaited(_storage.saveRegexRules(next));
  }

  void deleteRegexRule(String ruleId) {
    final next = state.regexRules.where((r) => r.id != ruleId).toList();
    state = state.copyWith(regexRules: List.unmodifiable(next));
    unawaited(_storage.saveRegexRules(next));
  }

  TextDirectorMacro upsertDirectorMacro(TextDirectorMacro macro) {
    final id = macro.id.trim().isNotEmpty
        ? macro.id.trim()
        : 'macro_${_uuid.v4()}';
    final normalized = macro.copyWith(id: id);
    final exists = state.directorMacros.any((m) => m.id == id);
    final next = exists
        ? [for (final m in state.directorMacros) m.id == id ? normalized : m]
        : [...state.directorMacros, normalized];
    state = state.copyWith(directorMacros: List.unmodifiable(next));
    unawaited(_storage.saveDirectorMacros(next));
    return normalized;
  }

  void deleteDirectorMacro(String macroId) {
    final next = state.directorMacros.where((m) => m.id != macroId).toList();
    state = state.copyWith(directorMacros: List.unmodifiable(next));
    unawaited(_storage.saveDirectorMacros(next));
  }

  void resetDirectorMacrosToDefault() {
    final next = List<TextDirectorMacro>.unmodifiable(
      TextDirectorMacro.defaults,
    );
    state = state.copyWith(directorMacros: next);
    unawaited(_storage.saveDirectorMacros(next));
  }

  // ==================== SILLYTAVERN INTEROP ====================
  Future<SillyTavernCardImportResult> importSillyTavernCardBytes(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final parsed = SillyTavernInteropService.parseCharacterCardBytes(
      bytes,
      fileName: fileName,
      idGenerator: _uuid.v4,
    );
    var scenario = parsed.scenario;
    if (parsed.coverBytes != null && parsed.coverBytes!.isNotEmpty) {
      final savedCover = await _storage.saveCoverBytes(
        'card_${scenario.id}.${parsed.coverExtension}',
        parsed.coverBytes!,
      );
      scenario = scenario.copyWith(coverPath: savedCover);
    }

    final nextScenarios = [...state.customScenarios, scenario];
    final nextGroupOrder = state.lorebookGroups.isEmpty
        ? 0
        : state.lorebookGroups.map((g) => g.order).reduce(math.max) + 1;
    final orderedLoreGroup = parsed.loreGroup?.copyWith(order: nextGroupOrder);
    final nextGroups = orderedLoreGroup != null
        ? [...state.lorebookGroups, orderedLoreGroup]
        : state.lorebookGroups;
    final nextLore = parsed.loreEntries.isNotEmpty
        ? [...parsed.loreEntries, ...state.lorebooks]
        : state.lorebooks;
    final nextRegex = parsed.regexRules.isNotEmpty
        ? [...parsed.regexRules, ...state.regexRules]
        : state.regexRules;

    state = state.copyWith(
      customScenarios: List.unmodifiable(nextScenarios),
      lorebookGroups: List.unmodifiable(nextGroups),
      lorebooks: List.unmodifiable(nextLore),
      regexRules: List.unmodifiable(nextRegex),
    );
    unawaited(_storage.saveCustomScenarios(nextScenarios));
    if (orderedLoreGroup != null) {
      unawaited(_storage.saveLorebookGroups(nextGroups));
    }
    if (parsed.loreEntries.isNotEmpty) {
      unawaited(_storage.saveLorebooks(nextLore));
    }
    if (parsed.regexRules.isNotEmpty) {
      unawaited(_storage.saveRegexRules(nextRegex));
    }
    return SillyTavernCardImportResult(
      scenario: scenario,
      loreGroup: orderedLoreGroup,
      loreEntries: parsed.loreEntries,
      regexRules: parsed.regexRules,
      coverBytes: parsed.coverBytes,
      coverExtension: parsed.coverExtension,
      warnings: parsed.warnings,
    );
  }

  SillyTavernPresetImportResult importSillyTavernPresetJson(
    String rawJson, {
    required String fallbackName,
  }) {
    final parsed = SillyTavernInteropService.parseChatCompletionPresetJson(
      rawJson,
      fallbackName: fallbackName,
      idGenerator: _uuid.v4,
    );
    final nextPresets = [...state.customPresets, parsed.preset];
    state = state.copyWith(customPresets: List.unmodifiable(nextPresets));
    unawaited(_storage.saveCustomPresets(nextPresets));
    return parsed;
  }

  // ==================== IMPORT / EXPORT ====================
  TextStory? importStoryJson(String rawJson) {
    final imported = parseImportedStoryJson(
      rawJson,
      newId: 'story_${_uuid.v4()}',
    );
    if (imported == null) return null;
    final next = [imported, ...state.stories];
    state = state.copyWith(
      stories: List.unmodifiable(next),
      activeStoryId: imported.id,
      composerMode: imported.mode == TextStoryMode.adventure
          ? TextComposerMode.doAction
          : TextComposerMode.story,
    );
    unawaited(_storage.saveStories(next, lastActiveStoryId: imported.id));
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
    return imported;
  }

  /// 异步导入 `.story` JSON（先解包内嵌视觉/音频/角色资产再切入活跃故事，确保图片与音轨立即可用）。
  Future<TextStory?> importStoryBundleJson(String rawJson) async {
    final imported = parseImportedStoryJson(
      rawJson,
      newId: 'story_${_uuid.v4()}',
    );
    if (imported == null) return null;
    var restoredMedia = false;
    var nextPersonas = state.personas;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map<String, dynamic>) {
        if (decoded['embeddedStageAssets'] is Map) {
          final count = await _storage.restoreEmbeddedStageAssets(
            imported.id,
            decoded,
          );
          if (count > 0) restoredMedia = true;
        }
        if (decoded['embeddedAudioAssets'] is Map) {
          final count = await _storage.restoreEmbeddedAudioAssets(
            imported.id,
            decoded,
          );
          if (count > 0) restoredMedia = true;
        }
        if (decoded['embeddedPersonas'] is List) {
          final restoredPersonas = await _storage.restoreEmbeddedPersonas(
            decoded,
            existingPersonaIds: {for (final p in state.personas) p.id},
          );
          if (restoredPersonas.isNotEmpty) {
            restoredMedia = true;
            nextPersonas = List<TextPersona>.unmodifiable([
              ...state.personas,
              ...restoredPersonas,
            ]);
            await _storage.savePersonas(nextPersonas);
          }
        }
      }
    } catch (_) {}
    if (!mounted) return imported;
    final nextStories = [imported, ...state.stories];
    state = state.copyWith(
      stories: List.unmodifiable(nextStories),
      personas: nextPersonas,
      activeStoryId: imported.id,
      composerMode: imported.mode == TextStoryMode.adventure
          ? TextComposerMode.doAction
          : TextComposerMode.story,
      mediaRevision: restoredMedia ? state.mediaRevision + 1 : state.mediaRevision,
    );
    unawaited(_storage.saveStories(nextStories, lastActiveStoryId: imported.id));
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
    return imported;
  }

  String? exportActiveStoryJson() {
    final story = state.activeStory;
    if (story == null) return null;
    return _storage.exportStoryJson(story);
  }

  Future<String?> exportActiveStoryBundleJson() async {
    final story = state.activeStory;
    if (story == null) return null;
    return _storage.exportStoryBundleJson(story, personas: state.personas);
  }

  int importLorebookJson(
    String rawJson, {
    String? storyId,
    String? groupId,
  }) {
    final normalizedGroup = groupId?.trim().isNotEmpty == true ? groupId : null;
    final normalizedStory =
        normalizedGroup == null && storyId?.trim().isNotEmpty == true
        ? storyId
        : null;
    List<TextLorebookEntry> entries = const [];
    try {
      entries = SillyTavernInteropService.parseWorldInfoJson(
        rawJson,
        idGenerator: () => 'lore_${_uuid.v4()}',
        storyId: normalizedStory,
        groupId: normalizedGroup,
      );
    } catch (_) {
      entries = parseImportedLorebookJson(
        rawJson,
        idGenerator: () => 'lore_${_uuid.v4()}',
      );
    }
    if (entries.isEmpty) return 0;
    final scoped = [
      for (final e in entries)
        e.copyWith(
          storyId: normalizedStory,
          clearStoryId: normalizedStory == null,
          groupId: normalizedGroup,
          clearGroupId: normalizedGroup == null,
        ),
    ];
    final next = [...scoped, ...state.lorebooks];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    return scoped.length;
  }

  /// 先解析再建包：确保导入 `.lorebook / .json` 失败或无有效词条时绝不产生空壳孤儿设定包。
  ({TextLorebookGroup group, int count})? importLorebookAsNewPack(
    String rawJson, {
    required String fallbackName,
    String description = '',
  }) {
    List<TextLorebookEntry> entries = const [];
    try {
      entries = SillyTavernInteropService.parseWorldInfoJson(
        rawJson,
        idGenerator: () => 'lore_${_uuid.v4()}',
      );
    } catch (_) {
      entries = parseImportedLorebookJson(
        rawJson,
        idGenerator: () => 'lore_${_uuid.v4()}',
      );
    }
    if (entries.isEmpty) return null;

    var resolvedName = fallbackName.trim();
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map<String, dynamic>) {
        final topName = (decoded['name'] as String?)?.trim() ?? '';
        if (topName.isNotEmpty) {
          resolvedName = topName;
        }
      }
    } catch (_) {}
    if (resolvedName.isEmpty) {
      resolvedName = '导入世界书';
    }

    final pack = addLorebookGroup(
      name: resolvedName,
      description: description,
      kind: TextCodexPackKind.lorebook,
    );
    final scoped = [
      for (final e in entries)
        e.copyWith(clearStoryId: true, groupId: pack.id),
    ];
    final next = [...scoped, ...state.lorebooks];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    return (group: pack, count: scoped.length);
  }

  String exportLorebookJson({List<TextLorebookEntry>? entries}) =>
      _storage.exportLorebookJson(entries ?? state.lorebooks);

  String exportWorldInfoJson({
    List<TextLorebookEntry>? entries,
    String name = 'W.O.F Lorebook',
  }) => _storage.exportWorldInfoJson(entries ?? state.lorebooks, name: name);

  // ── 主动世界系统（仅第三方 Pi 前台活跃故事计时，切走自动冻结，支持防打字保护与 5 次连发熔断） ──

  /// 由界面生命周期接线同步当前是否处于「文本工作区故事页 + 窗口前台可见」。
  void setProactiveForegroundActive(bool active) {
    if (_proactiveForegroundActive == active) return;
    _proactiveForegroundActive = active;
    if (!active) {
      _proactiveTickTimer?.cancel();
      _proactiveTickTimer = null;
      _flushProactiveRemainingToDisk();
    } else {
      _syncProactiveTicker();
    }
  }

  /// 上报输入框草稿非空与最近击键时间，用于暗线突发与冷场兜底防打断保护。
  void reportComposerActivity({required bool hasDraft, bool typed = false}) {
    _composerHasDraft = hasDraft;
    if (typed) {
      _lastComposerTypedAt = _now();
      _idleElapsedSeconds = 0;
    }
  }

  /// 更新当前故事的主动世界开关与空闲冷场兜底时长。
  void updateProactiveSettings({
    bool? proactiveEnabled,
    bool? idleFallbackEnabled,
    int? idleFallbackSeconds,
  }) {
    final story = state.activeStory;
    if (story == null || !story.isThirdPartyEngine) return;
    final nextEnabled = proactiveEnabled ?? story.proactiveEnabled;
    final nextIdle = idleFallbackEnabled ?? story.idleFallbackEnabled;
    final nextIdleSec = (idleFallbackSeconds ?? story.idleFallbackSeconds)
        .clamp(30, 600);
    _idleElapsedSeconds = 0;
    _idleFiredSinceLastInput = false;
    _updateActiveStory(
      (s) => s.copyWith(
        proactiveEnabled: nextEnabled,
        idleFallbackEnabled: nextIdle,
        idleFallbackSeconds: nextIdleSec,
        scheduledEvents: nextEnabled ? s.scheduledEvents : const [],
      ),
    );
    _syncProactiveTicker();
  }

  /// 由 `story_gm` 工具 `schedule_event(action="set")` 写入或更新预约事件。
  TextScheduledEvent upsertScheduledEvent(
    String storyId,
    TextScheduledEvent event,
  ) {
    final normalized = event.copyWith(
      delaySeconds: event.delaySeconds.clamp(
        TextScheduledEvent.minDelaySeconds,
        TextScheduledEvent.maxDelaySeconds,
      ),
      remainingSeconds: event.remainingSeconds.clamp(
        0.0,
        event.delaySeconds
            .clamp(
              TextScheduledEvent.minDelaySeconds,
              TextScheduledEvent.maxDelaySeconds,
            )
            .toDouble(),
      ),
      cancelOnUserInput: event.isDeadline ? true : event.cancelOnUserInput,
    );
    updateStoryById(storyId, (s) {
      final next = [...s.scheduledEvents];
      final existingIdx = next.indexWhere((e) => e.id == normalized.id);
      if (existingIdx >= 0) {
        next[existingIdx] = normalized;
      } else if (normalized.isDeadline) {
        final deadlineIdx = next.indexWhere((e) => e.isDeadline);
        if (deadlineIdx >= 0) {
          next[deadlineIdx] = normalized;
        } else {
          next.add(normalized);
        }
      } else {
        next.add(normalized);
      }
      while (next.length > TextStory.maxScheduledEvents) {
        final dropIdx = next.indexWhere((e) => e.id != normalized.id && !e.isDeadline);
        if (dropIdx >= 0) {
          next.removeAt(dropIdx);
        } else {
          final fallbackIdx = next.indexWhere((e) => e.id != normalized.id);
          next.removeAt(fallbackIdx >= 0 ? fallbackIdx : 0);
        }
      }
      return s.copyWith(scheduledEvents: List.unmodifiable(next));
    });
    _syncProactiveTicker();
    return normalized;
  }

  /// 取消指定或全部预约事件，返回移除条数。
  int cancelScheduledEvent(String storyId, {String? eventId}) {
    var removed = 0;
    updateStoryById(storyId, (s) {
      if (s.scheduledEvents.isEmpty) return s;
      final next = eventId == null
          ? const <TextScheduledEvent>[]
          : s.scheduledEvents.where((e) => e.id != eventId).toList();
      removed = s.scheduledEvents.length - next.length;
      if (removed == 0) return s;
      return s.copyWith(scheduledEvents: List.unmodifiable(next));
    });
    if (removed > 0) _syncProactiveTicker();
    return removed;
  }

  /// 切换当前故事明牌限时条的暂停 / 继续状态。
  void toggleDeadlinePaused([String? eventId]) {
    final story = state.activeStory;
    if (story == null) return;
    final targetId = eventId ?? story.activeDeadlineEvent?.id;
    if (targetId == null) return;
    _updateActiveStory((s) {
      final next = [
        for (final e in s.scheduledEvents)
          e.id == targetId ? e.copyWith(paused: !e.paused) : e,
      ];
      return s.copyWith(scheduledEvents: List.unmodifiable(next));
    });
    _proactiveDirtyRemaining = false;
    _syncProactiveTicker();
  }

  /// 玩家手动取消当前故事的明牌限时事件。
  void dismissDeadlineEvent([String? eventId]) {
    final story = state.activeStory;
    if (story == null) return;
    final targetId = eventId ?? story.activeDeadlineEvent?.id;
    if (targetId == null) return;
    cancelScheduledEvent(story.id, eventId: targetId);
  }

  bool _shouldRunProactiveTicker() {
    if (!mounted || !_proactiveForegroundActive) return false;
    final story = state.activeStory;
    if (story == null || !story.isThirdPartyEngine) return false;
    if (story.proactiveBurstLimitReached) return false;
    final hasTickingScheduled =
        story.proactiveEnabled &&
        story.scheduledEvents.any((e) => !e.paused);
    final hasTickingIdle =
        story.idleFallbackEnabled &&
        !_idleFiredSinceLastInput &&
        story.blocks.isNotEmpty;
    return hasTickingScheduled || hasTickingIdle;
  }

  void _syncProactiveTicker() {
    if (!_shouldRunProactiveTicker()) {
      _proactiveTickTimer?.cancel();
      _proactiveTickTimer = null;
      return;
    }
    if (_proactiveTickTimer != null) return;
    _proactiveTickTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_onProactiveTick(0.5)),
    );
  }

  void _flushProactiveRemainingToDisk() {
    if (!_proactiveDirtyRemaining || !mounted) return;
    _proactiveDirtyRemaining = false;
    unawaited(
      _storage.saveStories(state.stories, lastActiveStoryId: state.activeStoryId),
    );
  }

  void _rollbackProactiveBurst(String storyId) {
    updateStoryById(storyId, (s) {
      if (s.proactiveBurstCount <= 0) return s;
      return s.copyWith(proactiveBurstCount: s.proactiveBurstCount - 1);
    });
  }

  @visibleForTesting
  Future<void> tickProactiveForTest(double deltaSeconds) =>
      _onProactiveTick(deltaSeconds);

  Future<void> _onProactiveTick(double dt) async {
    if (!mounted ||
        !_proactiveForegroundActive ||
        state.generating ||
        state.compacting ||
        _proactiveTriggerInFlight) {
      return;
    }
    final story = state.activeStory;
    if (story == null || !story.isThirdPartyEngine) {
      _syncProactiveTicker();
      return;
    }
    if (story.proactiveBurstLimitReached) {
      _syncProactiveTicker();
      return;
    }

    final isOocMode = state.composerMode == TextComposerMode.ooc;
    final recentlyTyped =
        _lastComposerTypedAt != null &&
        _now().difference(_lastComposerTypedAt!) < const Duration(seconds: 4);
    final isTypingProtected = _composerHasDraft || recentlyTyped;

    // 1. 推进 GM 预约事件
    if (story.proactiveEnabled && story.scheduledEvents.isNotEmpty) {
      final updated = <TextScheduledEvent>[];
      TextScheduledEvent? readyToFire;
      var changed = false;

      for (final ev in story.scheduledEvents) {
        if (ev.paused) {
          updated.add(ev);
          continue;
        }
        final nextRem = (ev.remainingSeconds - dt).clamp(
          0.0,
          ev.delaySeconds.toDouble(),
        );
        if ((nextRem - ev.remainingSeconds).abs() > 0.0001) {
          changed = true;
        }
        // 明牌限时事件最后 5 秒心跳/秒表渐强滴答提示
        if (ev.isDeadline && !isOocMode && nextRem > 0.001) {
          final prevSec = ev.remainingSeconds.ceil();
          final nextSec = nextRem.ceil();
          if (nextSec >= 1 &&
              nextSec <= 5 &&
              nextSec < prevSec &&
              _lastDeadlineTickSecond[ev.id] != nextSec) {
            _lastDeadlineTickSecond[ev.id] = nextSec;
            final step = 5 - nextSec;
            unawaited(
              _soundscape?.playSfx(
                'tick',
                vol: (0.48 + step * 0.08).clamp(0.45, 0.85),
                pitch: (0.94 + step * 0.045).clamp(0.90, 1.15),
              ),
            );
          }
        }
        final ticked = ev.copyWith(remainingSeconds: nextRem);
        final canFireNow =
            readyToFire == null &&
            nextRem <= 0.001 &&
            !isOocMode &&
            (ev.isDeadline || !isTypingProtected);
        if (canFireNow) {
          readyToFire = ticked;
        } else {
          updated.add(ticked);
        }
      }

      if (readyToFire != null) {
        _lastDeadlineTickSecond.remove(readyToFire.id);
        if (readyToFire.sfx.trim().isNotEmpty) {
          unawaited(
            _soundscape?.playSfx(
              readyToFire.sfx,
              vol: 0.88,
              filter: readyToFire.sfxFilter,
              pan: readyToFire.sfxPan,
            ),
          );
        }
        _proactiveDirtyRemaining = false;
        _updateActiveStory(
          (s) => s.copyWith(scheduledEvents: List.unmodifiable(updated)),
        );
        await _triggerProactiveTurn(storyId: story.id, event: readyToFire);
        return;
      }

      if (changed) {
        _proactiveDirtyRemaining = true;
        final nextStories = [
          for (final s in state.stories)
            s.id == story.id
                ? s.copyWith(scheduledEvents: List.unmodifiable(updated))
                : s,
        ];
        state = state.copyWith(stories: List.unmodifiable(nextStories));
      }
    }

    // 2. 推进可选空闲冷场兜底（默认关；已有明牌倒计时、正在打字或幕后模式时绝不插队）
    if (story.idleFallbackEnabled &&
        !_idleFiredSinceLastInput &&
        story.blocks.isNotEmpty) {
      if (isTypingProtected) {
        _idleElapsedSeconds = 0;
        return;
      }
      if (isOocMode || story.activeDeadlineEvent != null) {
        return;
      }
      _idleElapsedSeconds += dt;
      if (_idleElapsedSeconds >= story.idleFallbackSeconds) {
        _idleElapsedSeconds = 0;
        _idleFiredSinceLastInput = true;
        await _triggerProactiveTurn(
          storyId: story.id,
          idlePrompt:
              'The player remained silent for ${story.idleFallbackSeconds} seconds. Gently advance the ambient world once (a subtle sensory shift or brief NPC reaction) without speaking or acting for the player.',
        );
      }
    }
  }

  Future<void> _triggerProactiveTurn({
    required String storyId,
    TextScheduledEvent? event,
    String? idlePrompt,
  }) async {
    if (_proactiveTriggerInFlight ||
        state.generating ||
        state.compacting ||
        !mounted) {
      return;
    }
    final story = state.activeStory;
    if (story == null ||
        story.id != storyId ||
        !story.isThirdPartyEngine ||
        story.proactiveBurstLimitReached) {
      return;
    }
    if (_piBridge == null) return;

    final promptText = (event?.prompt ?? idlePrompt ?? '').trim();
    if (promptText.isEmpty) return;

    _proactiveTriggerInFlight = true;
    try {
      final nextBurst = (story.proactiveBurstCount + 1).clamp(
        1,
        TextStory.maxProactiveBurstCount,
      );
      final remainingAfter = TextStory.maxProactiveBurstCount - nextBurst;
      final meta = event != null
          ? event.toBlockMeta()
          : const TextProactiveBlockMeta(
              kind: TextProactiveEventKind.idle,
              icon: 'weather',
              tone: 'muted',
            );
      final aiBlock = TextStoryBlock(
        id: 'blk_${_uuid.v4()}',
        source: TextBlockSource.ai,
        branches: const [''],
        proactive: meta,
        createdAt: _now(),
      );
      _updateActiveStory(
        (s) => s.copyWith(
          blocks: List.unmodifiable([...s.blocks, aiBlock]),
          proactiveBurstCount: nextBurst,
        ),
      );
      final refreshed = state.activeStory;
      if (refreshed == null || refreshed.id != storyId) return;

      await _runPiTurnIntoBlock(
        story: refreshed,
        targetBlockId: aiBlock.id,
        branchIndex: 0,
        isRetry: false,
        userInputText: '',
        isOocChat: false,
        proactiveTrigger: TextProactiveTurnTrigger(
          kind: meta.kind,
          prompt: promptText,
          label: event?.label ?? '',
          tag: meta.tag,
          remainingBurstAfterThis: remainingAfter,
        ),
      );
    } finally {
      _proactiveTriggerInFlight = false;
      _syncProactiveTicker();
    }
  }

  // ==================== TRUE-RNG DICE & ACTION DECK ====================

  static const int maxStagedDeckActions = 3;

  TextActionDeck? _snapshotDeckForBlock(TextStory story) {
    if (story.actionDeck != null && story.actionDeck!.isVisible) {
      return story.actionDeck;
    }
    final everHadDeck =
        story.initialActionDeck != null ||
        story.blocks.any((b) => b.deckSnapshotAfter != null);
    return everHadDeck ? const TextActionDeck() : null;
  }

  TextActionDeck? _restoreDeckSnapshot(
    List<TextStoryBlock> blocks,
    TextActionDeck? initialDeck,
  ) {
    for (var i = blocks.length - 1; i >= 0; i--) {
      final snap = blocks[i].deckSnapshotAfter;
      if (snap != null) {
        return snap.isVisible ? snap : null;
      }
    }
    return (initialDeck != null && initialDeck.isVisible) ? initialDeck : null;
  }

  void _clearComposerDeckTransient(String storyId) {
    final hasStaged =
        state.stagedDeckActionsByStory[storyId]?.isNotEmpty == true;
    final hasDiscards =
        state.pendingDeckDiscardsByStory[storyId]?.isNotEmpty == true;
    if (!hasStaged && !hasDiscards) return;
    final nextStaged =
        Map<String, List<TextInvokedActionRef>>.from(
          state.stagedDeckActionsByStory,
        )..remove(storyId);
    final nextDiscards =
        Map<String, List<TextDiscardedActionRef>>.from(
          state.pendingDeckDiscardsByStory,
        )..remove(storyId);
    state = state.copyWith(
      stagedDeckActionsByStory: Map.unmodifiable(nextStaged),
      pendingDeckDiscardsByStory: Map.unmodifiable(nextDiscards),
    );
  }

  /// 由 `story_gm` 工具 `roll_check(mode="interactive")` 写入当前待掷检定。
  void setPendingRollCheck(String storyId, TextPendingRollCheck check) {
    updateStoryById(
      storyId,
      (s) => s.copyWith(pendingRollCheck: check),
    );
  }

  /// 玩家跳过或取消当前待掷检定卡。
  void dismissPendingRollCheck([String? storyId]) {
    final targetId = storyId ?? state.activeStory?.id;
    if (targetId == null) return;
    updateStoryById(
      targetId,
      (s) => s.pendingRollCheck == null
          ? s
          : s.copyWith(clearPendingRollCheck: true),
    );
  }

  /// 由 `story_gm` 工具 `roll_check(mode="auto")` 记录本轮后台瞬时检定，回合结束自动附挂至 AI 段落块。
  void recordAutoRollResult(String storyId, TextRollCheckResult result) {
    _turnAutoRolls.putIfAbsent(storyId, () => []).add(result);
  }

  /// 玩家点击待掷检定卡完成真随机掷骰：清卡并立即将不可篡改结果通过 `<roll_result>` 送回 GM 续写。
  Future<TextRollCheckResult?> executePendingRollCheck({
    TextRollCheckResult? precomputedResult,
    math.Random? random,
  }) async {
    if (state.generating) return null;
    final story = state.activeStory;
    final pending = story?.pendingRollCheck;
    if (story == null || pending == null) return null;

    final result =
        precomputedResult ??
        TextDiceEngine.evaluate(
          pending,
          isAuto: false,
          hidden: false,
          random: random,
          now: _now(),
        );

    _idleElapsedSeconds = 0;
    _idleFiredSinceLastInput = false;
    final keptEvents = story.scheduledEvents
        .where((e) => !e.cancelOnUserInput)
        .toList(growable: false);
    _updateActiveStory(
      (s) => s.copyWith(
        clearPendingRollCheck: true,
        proactiveBurstCount: 0,
        scheduledEvents: List.unmodifiable(keptEvents),
      ),
    );
    _syncProactiveTicker();

    _lastFailedRequest = null;
    await _startFreshAiContinuation(
      steeringInstruction: story.isThirdPartyEngine && _piBridge != null
          ? null
          : '[Dice Check Result: ${result.toModelSummary()}]',
      rollResultTrigger: result,
    );
    return result;
  }

  /// 由 `story_gm` 工具 `deck_manage` 写入或清空自定义「玩家交互盒」。
  TextActionDeck updateActionDeck(String storyId, TextActionDeck deck) {
    final isCompletelyEmpty =
        !deck.isVisible &&
        deck.title.trim().isEmpty &&
        deck.size == TextActionDeckSize.md &&
        deck.width == null &&
        deck.maxHeight == null &&
        deck.columns == null;
    updateStoryById(
      storyId,
      (s) => s.copyWith(
        actionDeck: isCompletelyEmpty ? null : deck,
        clearActionDeck: isCompletelyEmpty,
      ),
    );
    // 清理已移除或被锁定的挂起出牌胶囊
    final currentStaged = state.stagedDeckActionsByStory[storyId];
    if (currentStaged != null && currentStaged.isNotEmpty) {
      final filtered = <TextInvokedActionRef>[];
      for (final ref in currentStaged) {
        final tab = deck.tabs.where((t) => t.id == ref.tabId).firstOrNull;
        final item = tab?.items.where((i) => i.id == ref.itemId).firstOrNull;
        if (item != null && item.enabled) {
          filtered.add(
            TextInvokedActionRef(
              tabId: tab!.id,
              tabTitle: tab.title,
              itemId: item.id,
              name: item.name,
              icon: item.effectiveIcon,
              tone: item.tone,
              verb: item.verb,
              meta: item.meta,
            ),
          );
        }
      }
      final nextStaged = Map<String, List<TextInvokedActionRef>>.from(
        state.stagedDeckActionsByStory,
      );
      if (filtered.isEmpty) {
        nextStaged.remove(storyId);
      } else {
        nextStaged[storyId] = List.unmodifiable(filtered);
      }
      state = state.copyWith(
        stagedDeckActionsByStory: Map.unmodifiable(nextStaged),
      );
    }
    return deck;
  }

  /// 点击交互盒条目：切换挂载/卸载到本轮输入栏出牌区（单轮最多 3 枚）。
  void toggleStageDeckItem({required String tabId, required String itemId}) {
    final story = state.activeStory;
    final deck = story?.actionDeck;
    if (story == null || deck == null) return;
    final tab = deck.tabs.where((t) => t.id == tabId).firstOrNull;
    final item = tab?.items.where((i) => i.id == itemId).firstOrNull;
    if (tab == null || item == null || !item.enabled) return;

    final current = [
      ...(state.stagedDeckActionsByStory[story.id] ??
          const <TextInvokedActionRef>[]),
    ];
    final existingIdx = current.indexWhere(
      (r) => r.tabId == tabId && r.itemId == itemId,
    );
    if (existingIdx >= 0) {
      current.removeAt(existingIdx);
    } else {
      if (current.length >= maxStagedDeckActions) return;
      current.add(
        TextInvokedActionRef(
          tabId: tab.id,
          tabTitle: tab.title,
          itemId: item.id,
          name: item.name,
          icon: item.effectiveIcon,
          tone: item.tone,
          verb: item.verb,
          meta: item.meta,
        ),
      );
    }
    final nextMap = Map<String, List<TextInvokedActionRef>>.from(
      state.stagedDeckActionsByStory,
    );
    if (current.isEmpty) {
      nextMap.remove(story.id);
    } else {
      nextMap[story.id] = List.unmodifiable(current);
    }
    state = state.copyWith(stagedDeckActionsByStory: Map.unmodifiable(nextMap));
  }

  void unstageDeckItem({required String tabId, required String itemId}) {
    final story = state.activeStory;
    if (story == null) return;
    final current = state.stagedDeckActionsByStory[story.id];
    if (current == null || current.isEmpty) return;
    final kept = current
        .where((r) => !(r.tabId == tabId && r.itemId == itemId))
        .toList(growable: false);
    if (kept.length == current.length) return;
    final nextMap = Map<String, List<TextInvokedActionRef>>.from(
      state.stagedDeckActionsByStory,
    );
    if (kept.isEmpty) {
      nextMap.remove(story.id);
    } else {
      nextMap[story.id] = List.unmodifiable(kept);
    }
    state = state.copyWith(stagedDeckActionsByStory: Map.unmodifiable(nextMap));
  }

  /// 2A 延后同步丢弃：原地立刻移除腾格，并在输入栏上方挂载可撤销 `↺` 胶囊。
  void discardDeckItem({required String tabId, required String itemId}) {
    final story = state.activeStory;
    final deck = story?.actionDeck;
    if (story == null || deck == null) return;
    final tabIdx = deck.tabs.indexWhere((t) => t.id == tabId);
    if (tabIdx < 0) return;
    final tab = deck.tabs[tabIdx];
    final itemIdx = tab.items.indexWhere((i) => i.id == itemId);
    if (itemIdx < 0) return;
    final item = tab.items[itemIdx];
    if (!item.discardable) return;

    final nextItems = [...tab.items]..removeAt(itemIdx);
    final nextTabs = [...deck.tabs];
    nextTabs[tabIdx] = tab.copyWith(items: List.unmodifiable(nextItems));
    final nextDeck = deck.copyWith(tabs: List.unmodifiable(nextTabs));

    updateStoryById(story.id, (s) => s.copyWith(actionDeck: nextDeck));

    // 同时移除若已挂载的同条目出牌胶囊，并登记到本轮待同步丢弃队列
    final staged = (state.stagedDeckActionsByStory[story.id] ??
            const <TextInvokedActionRef>[])
        .where((r) => !(r.tabId == tabId && r.itemId == itemId))
        .toList(growable: false);
    final nextStagedMap = Map<String, List<TextInvokedActionRef>>.from(
      state.stagedDeckActionsByStory,
    );
    if (staged.isEmpty) {
      nextStagedMap.remove(story.id);
    } else {
      nextStagedMap[story.id] = List.unmodifiable(staged);
    }

    final discards = [
      ...(state.pendingDeckDiscardsByStory[story.id] ??
          const <TextDiscardedActionRef>[]),
      TextDiscardedActionRef(
        tabId: tab.id,
        tabTitle: tab.title,
        item: item,
        originalIndex: itemIdx,
      ),
    ];
    final nextDiscardsMap = Map<String, List<TextDiscardedActionRef>>.from(
      state.pendingDeckDiscardsByStory,
    )..[story.id] = List.unmodifiable(discards);

    state = state.copyWith(
      stagedDeckActionsByStory: Map.unmodifiable(nextStagedMap),
      pendingDeckDiscardsByStory: Map.unmodifiable(nextDiscardsMap),
    );
  }

  /// 撤销 2A 待同步丢弃胶囊：将物品放回原栏目原位置。
  void undoDiscardDeckItem({required String tabId, required String itemId}) {
    final story = state.activeStory;
    final deck = story?.actionDeck;
    if (story == null || deck == null) return;
    final currentDiscards = [
      ...(state.pendingDeckDiscardsByStory[story.id] ??
          const <TextDiscardedActionRef>[]),
    ];
    final idx = currentDiscards.indexWhere(
      (d) => d.tabId == tabId && d.item.id == itemId,
    );
    if (idx < 0) return;
    final entry = currentDiscards.removeAt(idx);

    final tabIdx = deck.tabs.indexWhere((t) => t.id == entry.tabId);
    if (tabIdx >= 0) {
      final tab = deck.tabs[tabIdx];
      if (!tab.items.any((i) => i.id == entry.item.id)) {
        final nextItems = [...tab.items];
        final insertAt = entry.originalIndex.clamp(0, nextItems.length);
        nextItems.insert(insertAt, entry.item);
        final nextTabs = [...deck.tabs];
        nextTabs[tabIdx] = tab.copyWith(items: List.unmodifiable(nextItems));
        updateStoryById(
          story.id,
          (s) => s.copyWith(
            actionDeck: deck.copyWith(tabs: List.unmodifiable(nextTabs)),
          ),
        );
      }
    }

    final nextDiscardsMap = Map<String, List<TextDiscardedActionRef>>.from(
      state.pendingDeckDiscardsByStory,
    );
    if (currentDiscards.isEmpty) {
      nextDiscardsMap.remove(story.id);
    } else {
      nextDiscardsMap[story.id] = List.unmodifiable(currentDiscards);
    }
    state = state.copyWith(
      pendingDeckDiscardsByStory: Map.unmodifiable(nextDiscardsMap),
    );
  }

  // ==================== SOUNDSCAPE & CUSTOM AUDIO ====================

  /// 解析故事在指定段落位置（默认末尾）的持续声场快照；优先取段落快照，否则静态提取含 `<amb/>` 段落。
  List<TextSoundAmbLayer> resolveStorySoundscapeLayers(
    TextStory story, {
    int? upToBlockIndex,
  }) {
    final maxIdx = upToBlockIndex == null
        ? story.blocks.length - 1
        : upToBlockIndex.clamp(-1, story.blocks.length - 1);
    for (var i = maxIdx; i >= 0; i--) {
      final snap = story.blocks[i].soundscapeSnapshotAfter;
      if (snap != null) return snap;
    }
    if (maxIdx >= 0) {
      var layers = <TextSoundAmbLayer>[];
      var touched = false;
      for (var i = 0; i <= maxIdx; i++) {
        final b = story.blocks[i];
        if ((b.source == TextBlockSource.ai ||
                b.source == TextBlockSource.prompt ||
                b.source == TextBlockSource.edited) &&
            !b.source.isOoc) {
          final doc = TextNarrativeStageParser.parse(b.activeText);
          if (doc.hasAudioMarkup) {
            layers = TextNarrativeStageParser.extractFinalAmbSnapshot(
              b.activeText,
              baseLayers: layers,
            );
            touched = true;
          }
        }
      }
      if (touched) return List.unmodifiable(layers);
    }
    return story.stageState.ambLayers;
  }

  /// 解析故事截至指定段落位置（默认末尾）的活跃单轨 BGM 配乐快照。
  TextSoundBgmState? resolveStoryBgmState(
    TextStory story, {
    int? upToBlockIndex,
  }) {
    if (story.isOfficialEngine) return null;
    final maxIdx = upToBlockIndex == null
        ? story.blocks.length - 1
        : upToBlockIndex.clamp(-1, story.blocks.length - 1);
    if (maxIdx >= 0) {
      TextSoundBgmState? acc;
      var touched = false;
      for (var i = 0; i <= maxIdx; i++) {
        final b = story.blocks[i];
        if (b.bgmSnapshotAfter != null) {
          acc = b.bgmSnapshotAfter;
          touched = true;
          continue;
        }
        if (b.bgmCleared) {
          acc = null;
          touched = true;
          continue;
        }
        if ((b.source == TextBlockSource.ai ||
                b.source == TextBlockSource.prompt ||
                b.source == TextBlockSource.edited) &&
            !b.source.isOoc) {
          final doc = TextNarrativeStageParser.parse(b.activeText);
          if (doc.hasBgmMarkup) {
            acc = TextNarrativeStageParser.extractFinalBgm(
              b.activeText,
              baseBgm: acc,
            );
            touched = true;
          }
        }
      }
      if (touched) return acc;
    }
    return story.stageState.activeBgm;
  }

  void _syncSoundscapeForActiveStory({bool forceRestore = false}) {
    final sc = _soundscape;
    if (sc == null) return;
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) {
      unawaited(
        sc.syncStoryContext(
          storyId: null,
          customEntries: const [],
          restoreLayers: const [],
          restoreBgm: null,
          forceRestore: forceRestore,
        ),
      );
      return;
    }
    final layers = resolveStorySoundscapeLayers(story);
    final bgm = resolveStoryBgmState(story);
    unawaited(
      sc.syncStoryContext(
        storyId: story.id,
        customEntries: state.resolveAudioEntriesFor(story),
        restoreLayers: layers,
        restoreBgm: bgm,
        forceRestore: forceRestore,
      ),
    );
  }

  void _persistActiveAmbLayers(List<TextSoundAmbLayer> layers) {
    final frozen = List<TextSoundAmbLayer>.unmodifiable(layers);
    _updateActiveStory(
      (s) {
        final blocks = s.blocks.isEmpty
            ? s.blocks
            : List<TextStoryBlock>.unmodifiable([
                ...s.blocks.sublist(0, s.blocks.length - 1),
                s.blocks.last.copyWith(soundscapeSnapshotAfter: frozen),
              ]);
        return s.copyWith(
          blocks: blocks,
          stageState: s.stageState.copyWith(ambLayers: frozen),
        );
      },
      touchUpdatedAt: false,
    );
  }

  void _persistActiveBgm(TextSoundBgmState? bgm) {
    _updateActiveStory(
      (s) {
        final blocks = s.blocks.isEmpty
            ? s.blocks
            : List<TextStoryBlock>.unmodifiable([
                ...s.blocks.sublist(0, s.blocks.length - 1),
                s.blocks.last.copyWith(
                  bgmSnapshotAfter: bgm,
                  clearBgmSnapshotAfter: bgm == null,
                  bgmCleared: bgm == null,
                ),
              ]);
        return s.copyWith(
          blocks: blocks,
          stageState: s.stageState.copyWith(
            activeBgm: bgm,
            clearActiveBgm: bgm == null,
          ),
        );
      },
      touchUpdatedAt: false,
    );
  }

  void setSoundscapeMuted(bool muted) {
    updateReadingPrefs(state.readingPrefs.copyWith(soundscapeMuted: muted));
  }

  void setSoundscapeBgmVolume(double volume) {
    updateReadingPrefs(
      state.readingPrefs.copyWith(bgmVolume: volume.clamp(0.0, 1.0)),
    );
  }

  void setSoundscapeAmbVolume(double volume) {
    updateReadingPrefs(
      state.readingPrefs.copyWith(ambVolume: volume.clamp(0.0, 1.0)),
    );
  }

  void setSoundscapeSfxVolume(double volume) {
    updateReadingPrefs(
      state.readingPrefs.copyWith(sfxVolume: volume.clamp(0.0, 1.0)),
    );
  }

  Future<void> playStoryBgm(
    String id, {
    double vol = 0.65,
    int fadeMs = 1000,
  }) async {
    final sc = _soundscape;
    if (sc == null) return;
    final resolved = TextSoundscapeCatalog.resolveBgmId(id);
    if (resolved == null) return;
    if (resolved == 'off' || sc.state.activeBgm?.id == resolved) {
      await sc.stopBgm(fadeMs: 650);
      _persistActiveBgm(null);
      return;
    }
    await sc.playBgm(resolved, vol: vol, fadeMs: fadeMs);
    _persistActiveBgm(sc.state.activeBgm);
  }

  Future<void> stopStoryBgm({int fadeMs = 700}) async {
    final sc = _soundscape;
    if (sc == null) return;
    await sc.stopBgm(fadeMs: fadeMs);
    _persistActiveBgm(null);
  }

  Future<void> auditionCustomAudio(
    TextCustomAudioEntry entry, {
    String? storyId,
  }) async {
    await _soundscape?.auditionCustomEntry(entry, storyId: storyId);
  }

  Future<void> toggleSoundscapeAmbLayer(
    String id, {
    double vol = 0.60,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {
    final sc = _soundscape;
    if (sc == null) return;
    final resolved = TextSoundscapeCatalog.resolveAmbId(id);
    if (resolved == null) return;
    final exists = sc.state.activeLayers.any((l) => l.id == resolved);
    if (exists) {
      await sc.stopAmbLayer(resolved, fadeMs: 500);
    } else {
      await sc.setAmbLayer(
        resolved,
        vol: vol,
        fadeMs: 650,
        filter: filter,
        pan: pan,
        pitch: pitch,
      );
    }
    _persistActiveAmbLayers(sc.state.activeLayers);
  }

  Future<void> setSoundscapeLayerVolume(String id, double vol) async {
    final sc = _soundscape;
    if (sc == null) return;
    await sc.setAmbLayerVolume(id, vol);
    _persistActiveAmbLayers(sc.state.activeLayers);
  }

  Future<void> stopSoundscapeLayer(String id) async {
    final sc = _soundscape;
    if (sc == null) return;
    await sc.stopAmbLayer(id, fadeMs: 450);
    _persistActiveAmbLayers(sc.state.activeLayers);
  }

  Future<void> fadeAllSoundscape() async {
    final sc = _soundscape;
    if (sc == null) return;
    await sc.stopAllAmb(fadeMs: 700);
    await sc.stopBgm(fadeMs: 700);
    _persistActiveAmbLayers(const []);
    _persistActiveBgm(null);
  }

  Future<void> playSoundscapeSfx(
    String id, {
    double vol = 0.85,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {
    await _soundscape?.playSfx(
      id,
      vol: vol,
      filter: filter,
      pan: pan,
      pitch: pitch,
    );
  }

  void handleStageAudioCue(
    String blockId,
    TextStageAudioOp op, {
    required bool isReplay,
  }) {
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) return;
    final sc = _soundscape;
    if (sc == null) return;
    if (op is TextStageBgmOp) {
      unawaited(
        sc.playBgm(
          op.id,
          vol: op.vol,
          fadeMs: op.fadeMs,
          off: op.off,
        ),
      );
    } else if (op is TextStageAmbOp) {
      unawaited(
        sc.setAmbLayer(
          op.id,
          vol: op.vol,
          fadeMs: op.fadeMs,
          filter: op.filter,
          pan: op.pan,
          pitch: op.pitch,
          off: op.off,
        ),
      );
    } else if (op is TextStageSfxOp) {
      unawaited(
        sc.playSfx(
          op.id,
          vol: op.vol,
          filter: op.filter,
          pan: op.pan,
          pitch: op.pitch,
          fromAutoStream: !isReplay,
          turnKey: isReplay ? 'replay_$blockId' : 'stream_$blockId',
        ),
      );
    }
  }

  void beginBlockReplay(String blockId) {
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) return;
    final idx = story.blocks.indexWhere((b) => b.id == blockId);
    if (idx < 0) return;

    final sc = _soundscape;
    if (sc != null) {
      final beforeLayers = resolveStorySoundscapeLayers(
        story,
        upToBlockIndex: idx - 1,
      );
      final beforeBgm = resolveStoryBgmState(story, upToBlockIndex: idx - 1);
      sc.beginTurnAudioGuard(
        'replay_${blockId}_${_now().millisecondsSinceEpoch}',
      );
      unawaited(sc.applyAmbSnapshot(beforeLayers, fadeMs: 280));
      unawaited(sc.applyBgmSnapshot(beforeBgm, fadeMs: 360));
    }

    if (state.hasVisualStageAssetsFor(story)) {
      final beforeVisual = idx > 0
          ? resolveStoryVisualSnapshot(story, upToBlockIndex: idx - 1)
          : TextStageVisualSnapshot.empty;
      state = state.copyWith(
        visualStageLive: beforeVisual,
        visualStageRewinding: false,
      );
    }
  }

  String _buildAudioSlug(String displayName) {
    final asciiSlug = displayName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final suffix = _uuid.v4().substring(0, 6);
    return asciiSlug.isNotEmpty
        ? '${asciiSlug.substring(0, math.min(20, asciiSlug.length))}_$suffix'
        : 'track_$suffix';
  }

  String _buildBackdropSlug(String displayName) {
    final asciiSlug = displayName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final suffix = _uuid.v4().substring(0, 6);
    return asciiSlug.isNotEmpty
        ? 'bg_${asciiSlug.substring(0, math.min(20, asciiSlug.length))}_$suffix'
        : 'bg_$suffix';
  }

  Future<TextCustomAudioEntry?> importStoryCustomAudio({
    required String sourcePath,
    String? storyId,
    String? name,
    String note = '',
    String kindHint = 'auto',
  }) async {
    final story = storyId == null
        ? state.activeStory
        : state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || story.isOfficialEngine) return null;
    final baseName = (name ?? p.basenameWithoutExtension(sourcePath)).trim();
    final displayName = baseName.isEmpty ? '自定义音频' : baseName;
    final slugId = _buildAudioSlug(displayName);
    final fileName = await _storage.copyStoryCustomAudioFile(
      story.id,
      sourcePath,
      slugId: slugId,
    );
    final entry = TextCustomAudioEntry(
      id: slugId,
      name: displayName,
      fileName: fileName,
      note: note.trim(),
      kindHint: kindHint,
      createdAt: _now(),
    );
    updateStoryById(
      story.id,
      (s) => s.copyWith(
        customAudioEntries: List.unmodifiable([
          ...s.customAudioEntries,
          entry,
        ]),
      ),
      touchUpdatedAt: false,
    );
    if (story.id == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
    }
    return entry;
  }

  bool _audioIdMatchesEntry(String? activeId, TextCustomAudioEntry target) =>
      activeId != null && (activeId == target.customRef || activeId == target.id);

  TextStory _pruneDeletedAudioFromStory(
    TextStory story,
    TextCustomAudioEntry target,
  ) {
    final nextAmb = story.stageState.ambLayers
        .where((l) => !_audioIdMatchesEntry(l.id, target))
        .toList(growable: false);
    final bgmHit = _audioIdMatchesEntry(story.stageState.activeBgm?.id, target);
    var blocks = story.blocks;
    if (blocks.isNotEmpty) {
      final last = blocks.last;
      final lastBgmHit = _audioIdMatchesEntry(last.bgmSnapshotAfter?.id, target);
      final lastAmb = last.soundscapeSnapshotAfter;
      final lastAmbHit =
          lastAmb != null &&
          lastAmb.any((l) => _audioIdMatchesEntry(l.id, target));
      if (lastBgmHit || lastAmbHit) {
        blocks = List<TextStoryBlock>.unmodifiable([
          ...blocks.sublist(0, blocks.length - 1),
          last.copyWith(
            clearBgmSnapshotAfter: lastBgmHit,
            bgmCleared: lastBgmHit ? true : last.bgmCleared,
            soundscapeSnapshotAfter: lastAmbHit
                ? List<TextSoundAmbLayer>.unmodifiable(
                    lastAmb.where((l) => !_audioIdMatchesEntry(l.id, target)),
                  )
                : lastAmb,
          ),
        ]);
      }
    }
    if (nextAmb.length == story.stageState.ambLayers.length &&
        !bgmHit &&
        identical(blocks, story.blocks)) {
      return story;
    }
    return story.copyWith(
      blocks: blocks,
      stageState: story.stageState.copyWith(
        ambLayers: List.unmodifiable(nextAmb),
        clearActiveBgm: bgmHit,
      ),
    );
  }

  void updateStoryCustomAudioNote(
    String audioId,
    String note, {
    String? storyId,
    String? name,
    String? kindHint,
    double? gainDb,
    bool? autoNormalize,
  }) {
    final story = storyId == null
        ? state.activeStory
        : state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || story.isOfficialEngine) return;
    updateStoryById(
      story.id,
      (s) => s.copyWith(
        customAudioEntries: List.unmodifiable([
          for (final e in s.customAudioEntries)
            e.id == audioId
                ? e.copyWith(
                    name: name != null && name.trim().isNotEmpty
                        ? name.trim()
                        : e.name,
                    note: note.trim(),
                    kindHint: kindHint ?? e.kindHint,
                    gainDb: gainDb ?? e.gainDb,
                    autoNormalize: autoNormalize ?? e.autoNormalize,
                  )
                : e,
        ]),
      ),
      touchUpdatedAt: false,
    );
    if (story.id == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
    }
  }

  Future<void> deleteStoryCustomAudio(
    String audioId, {
    String? storyId,
  }) async {
    final story = storyId == null
        ? state.activeStory
        : state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || story.isOfficialEngine) return;
    final target = story.customAudioEntries
        .where((e) => e.id == audioId)
        .firstOrNull;
    if (target == null) return;
    await _soundscape?.stopPreview();
    await _soundscape?.stopAmbLayer(target.customRef, fadeMs: 250);
    await _soundscape?.stopAmbLayer(target.id, fadeMs: 250);
    if (_audioIdMatchesEntry(_soundscape?.state.activeBgm?.id, target)) {
      await _soundscape?.stopBgm(fadeMs: 250);
    }
    updateStoryById(
      story.id,
      (s) => _pruneDeletedAudioFromStory(
        s.copyWith(
          customAudioEntries: List.unmodifiable(
            s.customAudioEntries.where((e) => e.id != audioId).toList(),
          ),
        ),
        target,
      ),
      touchUpdatedAt: false,
    );
    final dir = await _storage.resolveStoryAudioDir(story.id);
    _soundscape?.evictCachedFile(p.join(dir.path, p.basename(target.fileName)));
    await _storage.deleteStoryCustomAudioFile(story.id, target.fileName);
    if (story.id == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: true);
    }
  }

  // ==================== WORLD GROUP & GENERAL POOL ASSETS ====================

  Future<TextStageBackdropAsset?> importWorldBackdrop(
    String groupId, {
    required String sourcePath,
    String? name,
    String note = '',
  }) async {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return null;
    final baseName = (name ?? p.basenameWithoutExtension(sourcePath)).trim();
    final displayName = baseName.isEmpty ? '场景背景' : baseName;
    final slugId = _buildBackdropSlug(displayName);
    final rawFile = await _storage.importWorldBackdrop(
      groupId,
      sourcePath,
      slugId: slugId,
    );
    final asset = TextStageBackdropAsset(
      id: slugId,
      name: displayName,
      note: note.trim(),
      fileName: TextWorldAssetRef.worldRef(groupId, rawFile),
    );
    updateLorebookGroup(
      group.copyWith(
        stageBackdrops: List.unmodifiable([...group.stageBackdrops, asset]),
      ),
    );
    if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncVisualStageForActiveStory();
    }
    return asset;
  }

  void updateWorldBackdrop(String groupId, TextStageBackdropAsset backdrop) {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    updateLorebookGroup(
      group.copyWith(
        stageBackdrops: List.unmodifiable([
          for (final b in group.stageBackdrops)
            b.id == backdrop.id ? backdrop : b,
        ]),
      ),
    );
  }

  Future<void> deleteWorldBackdrop(String groupId, String backdropId) async {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    final target = group.stageBackdrops
        .where((b) => b.id == backdropId)
        .firstOrNull;
    if (target == null) return;
    updateLorebookGroup(
      group.copyWith(
        clearDefaultBackdropId: group.defaultBackdropId == backdropId,
        stageBackdrops: List.unmodifiable(
          group.stageBackdrops.where((b) => b.id != backdropId).toList(),
        ),
      ),
    );
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        if (s.attachedLoreGroupIds.contains(groupId)) ...[
          () {
            final effBackdrops = state.resolveBackdropsFor(s);
            final effEntities = state.resolveStageEntitiesFor(s);
            final prunedVisual = s.stageState.visualStage.pruneMissingAssets(
              entities: effEntities,
              backdrops: effBackdrops,
            );
            final clearDef =
                s.defaultBackdropId == backdropId &&
                !effBackdrops.any((b) => b.id == backdropId);
            if (!clearDef && prunedVisual == s.stageState.visualStage) {
              return s;
            }
            storiesChanged = true;
            return s.copyWith(
              clearDefaultBackdropId: clearDef,
              stageState: s.stageState.copyWith(visualStage: prunedVisual),
            );
          }(),
        ] else
          s,
    ];
    if (storiesChanged) {
      state = state.copyWith(stories: List.unmodifiable(nextStories));
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: state.activeStoryId,
        ),
      );
    }
    final parsed = TextWorldAssetRef.parseWorldRef(target.fileName);
    await _storage.deleteWorldBackdropFile(
      groupId,
      parsed?.fileName ?? target.fileName,
    );
    if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncVisualStageForActiveStory();
    }
  }

  Future<TextCustomAudioEntry?> importWorldAudio(
    String groupId, {
    required String sourcePath,
    String? name,
    String note = '',
    String kindHint = 'bgm',
  }) async {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return null;
    final baseName = (name ?? p.basenameWithoutExtension(sourcePath)).trim();
    final displayName = baseName.isEmpty ? '世界观音频' : baseName;
    final slugId = _buildAudioSlug(displayName);
    final rawFile = await _storage.copyWorldCustomAudioFile(
      groupId,
      sourcePath,
      slugId: slugId,
    );
    final entry = TextCustomAudioEntry(
      id: slugId,
      name: displayName,
      fileName: TextWorldAssetRef.worldRef(groupId, rawFile),
      note: note.trim(),
      kindHint: kindHint,
      createdAt: _now(),
    );
    updateLorebookGroup(
      group.copyWith(
        customAudioEntries: List.unmodifiable([
          ...group.customAudioEntries,
          entry,
        ]),
      ),
    );
    if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncSoundscapeForActiveStory(forceRestore: false);
    }
    return entry;
  }

  void updateWorldAudio(String groupId, TextCustomAudioEntry entry) {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    updateLorebookGroup(
      group.copyWith(
        customAudioEntries: List.unmodifiable([
          for (final e in group.customAudioEntries)
            e.id == entry.id ? entry : e,
        ]),
      ),
    );
    if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncSoundscapeForActiveStory(forceRestore: false);
    }
  }

  Future<void> deleteWorldAudio(String groupId, String audioId) async {
    final group = state.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    final target = group.customAudioEntries
        .where((e) => e.id == audioId)
        .firstOrNull;
    if (target == null) return;
    await _soundscape?.stopPreview();
    await _soundscape?.stopAmbLayer(target.customRef, fadeMs: 250);
    await _soundscape?.stopAmbLayer(target.id, fadeMs: 250);
    if (_audioIdMatchesEntry(_soundscape?.state.activeBgm?.id, target)) {
      await _soundscape?.stopBgm(fadeMs: 250);
    }
    updateLorebookGroup(
      group.copyWith(
        customAudioEntries: List.unmodifiable(
          group.customAudioEntries.where((e) => e.id != audioId).toList(),
        ),
      ),
    );
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        if (s.attachedLoreGroupIds.contains(groupId)) ...[
          () {
            final pruned = _pruneDeletedAudioFromStory(s, target);
            if (!identical(pruned, s)) storiesChanged = true;
            return pruned;
          }(),
        ] else
          s,
    ];
    if (storiesChanged) {
      state = state.copyWith(stories: List.unmodifiable(nextStories));
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: state.activeStoryId,
        ),
      );
    }
    final parsed = TextWorldAssetRef.parseWorldRef(target.fileName);
    final cleanFile = parsed?.fileName ?? target.fileName;
    final dir = await _storage.resolveWorldAudioDir(groupId);
    _soundscape?.evictCachedFile(p.join(dir.path, p.basename(cleanFile)));
    await _storage.deleteWorldCustomAudioFile(groupId, cleanFile);
    if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncSoundscapeForActiveStory(forceRestore: true);
    }
  }

  void _updateGeneralAssets(TextGeneralAssetPool next) {
    state = state.copyWith(generalAssets: next);
    _soundscape?.syncGlobalSoundLibrary(next);
    unawaited(_storage.saveGeneralAssets(next));
  }

  Future<void> auditionBuiltinSound(String builtinId) async {
    await _soundscape?.auditionBuiltinSound(builtinId);
  }

  Future<void> stopSoundscapePreview() async {
    await _soundscape?.stopPreview();
  }

  /// 更新内置 72 轨基础声库单条的覆写记录（改名 / GM 标注 / 单轨增益 / 隐藏移除）。
  void updateBuiltinSoundOverride(
    String builtinId,
    TextBaseSoundOverride Function(TextBaseSoundOverride current) updater,
  ) {
    final cur =
        state.generalAssets.builtinSoundOverrides[builtinId] ??
        TextBaseSoundOverride(id: builtinId);
    final updated = updater(cur);
    final map = Map<String, TextBaseSoundOverride>.from(
      state.generalAssets.builtinSoundOverrides,
    );
    if (updated.hasAnyCustomization) {
      map[builtinId] = updated;
    } else {
      map.remove(builtinId);
    }
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        builtinSoundOverrides: Map.unmodifiable(map),
      ),
    );
  }

  /// 替换内置基础声库某条目的本地音频文件（保留同 ID，随时可还原内置默认）。
  Future<void> replaceBuiltinSoundFile(
    String builtinId, {
    required String sourcePath,
  }) async {
    await _soundscape?.stopPreview();
    final prev = state.generalAssets.builtinSoundOverrides[builtinId];
    final prevFile = prev?.hasReplacedFile == true
        ? TextWorldAssetRef.parseGeneralRef(prev!.customFileName!)
        : null;
    final slugId = 'builtin_${TextStudioStorageService.sanitizeId(builtinId)}';
    final rawFile = await _storage.copyGeneralCustomAudioFile(
      sourcePath,
      slugId: slugId,
    );
    final dir = await _storage.resolveGeneralAudioDir();
    _soundscape?.evictCachedFile(p.join(dir.path, rawFile));
    if (prevFile != null && prevFile != rawFile) {
      _soundscape?.evictCachedFile(p.join(dir.path, prevFile));
      await _storage.deleteGeneralCustomAudioFile(prevFile);
    }
    updateBuiltinSoundOverride(
      builtinId,
      (cur) => cur.copyWith(
        customFileName: TextWorldAssetRef.generalRef(rawFile),
        hidden: false,
      ),
    );
    _syncSoundscapeForActiveStory(forceRestore: true);
  }

  Future<void> restoreBuiltinSoundDefault(String builtinId) async {
    final prev = state.generalAssets.builtinSoundOverrides[builtinId];
    if (prev == null) return;
    final map = Map<String, TextBaseSoundOverride>.from(
      state.generalAssets.builtinSoundOverrides,
    )..remove(builtinId);
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        builtinSoundOverrides: Map.unmodifiable(map),
      ),
    );
    if (prev.hasReplacedFile) {
      final parsed = TextWorldAssetRef.parseGeneralRef(prev.customFileName!);
      if (parsed != null) {
        final dir = await _storage.resolveGeneralAudioDir();
        _soundscape?.evictCachedFile(p.join(dir.path, parsed));
        await _storage.deleteGeneralCustomAudioFile(parsed);
      }
    }
  }

  void restoreAllRemovedBuiltinSounds() {
    final map = Map<String, TextBaseSoundOverride>.from(
      state.generalAssets.builtinSoundOverrides,
    );
    var changed = false;
    for (final key in map.keys.toList()) {
      final ov = map[key]!;
      if (ov.hidden) {
        changed = true;
        final next = ov.copyWith(hidden: false);
        if (next.hasAnyCustomization) {
          map[key] = next;
        } else {
          map.remove(key);
        }
      }
    }
    if (!changed) return;
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        builtinSoundOverrides: Map.unmodifiable(map),
      ),
    );
  }

  /// 在「基础声库（默认暴露）」中新增一条用户自定义音频。
  Future<TextCustomAudioEntry?> importGeneralBaseAudio({
    required String sourcePath,
    String? name,
    String note = '',
    String kindHint = 'sfx',
  }) async {
    final baseName = (name ?? p.basenameWithoutExtension(sourcePath)).trim();
    final displayName = baseName.isEmpty ? '基础音效' : baseName;
    final slugId = _buildAudioSlug(displayName);
    final rawFile = await _storage.copyGeneralCustomAudioFile(
      sourcePath,
      slugId: slugId,
    );
    final entry = TextCustomAudioEntry(
      id: slugId,
      name: displayName,
      fileName: TextWorldAssetRef.generalRef(rawFile),
      note: note.trim(),
      kindHint: kindHint,
      createdAt: _now(),
    );
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        baseAudioEntries: List.unmodifiable([
          ...state.generalAssets.baseAudioEntries,
          entry,
        ]),
      ),
    );
    _syncSoundscapeForActiveStory(forceRestore: false);
    return entry;
  }

  void updateGeneralBaseAudio(TextCustomAudioEntry entry) {
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        baseAudioEntries: List.unmodifiable([
          for (final e in state.generalAssets.baseAudioEntries)
            e.id == entry.id ? entry : e,
        ]),
      ),
    );
    _syncSoundscapeForActiveStory(forceRestore: false);
  }

  Future<void> replaceGeneralBaseAudioFile(
    String audioId, {
    required String sourcePath,
  }) async {
    final target = state.generalAssets.baseAudioEntries
        .where((e) => e.id == audioId)
        .firstOrNull;
    if (target == null) return;
    await _soundscape?.stopPreview();
    final prevFile =
        TextWorldAssetRef.parseGeneralRef(target.fileName) ?? target.fileName;
    final rawFile = await _storage.copyGeneralCustomAudioFile(
      sourcePath,
      slugId: target.id,
    );
    final dir = await _storage.resolveGeneralAudioDir();
    _soundscape?.evictCachedFile(p.join(dir.path, rawFile));
    if (prevFile.isNotEmpty && prevFile != rawFile) {
      _soundscape?.evictCachedFile(p.join(dir.path, prevFile));
      await _storage.deleteGeneralCustomAudioFile(prevFile);
    }
    updateGeneralBaseAudio(
      target.copyWith(fileName: TextWorldAssetRef.generalRef(rawFile)),
    );
    _syncSoundscapeForActiveStory(forceRestore: true);
  }

  Future<void> deleteGeneralBaseAudio(String audioId) async {
    final target = state.generalAssets.baseAudioEntries
        .where((e) => e.id == audioId)
        .firstOrNull;
    if (target == null) return;
    await _soundscape?.stopPreview();
    await _soundscape?.stopAmbLayer(target.customRef, fadeMs: 250);
    await _soundscape?.stopAmbLayer(target.id, fadeMs: 250);
    if (_audioIdMatchesEntry(_soundscape?.state.activeBgm?.id, target)) {
      await _soundscape?.stopBgm(fadeMs: 250);
    }
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        baseAudioEntries: List.unmodifiable(
          state.generalAssets.baseAudioEntries
              .where((e) => e.id != audioId)
              .toList(),
        ),
      ),
    );
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        () {
          final pruned = _pruneDeletedAudioFromStory(s, target);
          if (!identical(pruned, s)) storiesChanged = true;
          return pruned;
        }(),
    ];
    if (storiesChanged) {
      state = state.copyWith(stories: List.unmodifiable(nextStories));
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: state.activeStoryId,
        ),
      );
    }
    final parsed = TextWorldAssetRef.parseGeneralRef(target.fileName);
    final cleanFile = parsed ?? target.fileName;
    final dir = await _storage.resolveGeneralAudioDir();
    _soundscape?.evictCachedFile(p.join(dir.path, p.basename(cleanFile)));
    await _storage.deleteGeneralCustomAudioFile(cleanFile);
    _syncSoundscapeForActiveStory(forceRestore: true);
  }

  /// 替换世界设定包、通用素材库或故事专属音频的本地源文件（保留 ID、备注与增益）。
  Future<void> replaceScopedAudioFile({
    required String audioId,
    String? storyId,
    String? groupId,
    bool isGeneral = false,
    required String sourcePath,
  }) async {
    await _soundscape?.stopPreview();
    if (isGeneral) {
      final target = state.generalAssets.customAudioEntries
          .where((e) => e.id == audioId)
          .firstOrNull;
      if (target == null) return;
      final prevFile =
          TextWorldAssetRef.parseGeneralRef(target.fileName) ?? target.fileName;
      final rawFile = await _storage.copyGeneralCustomAudioFile(
        sourcePath,
        slugId: target.id,
      );
      final dir = await _storage.resolveGeneralAudioDir();
      _soundscape?.evictCachedFile(p.join(dir.path, rawFile));
      if (prevFile.isNotEmpty && prevFile != rawFile) {
        _soundscape?.evictCachedFile(p.join(dir.path, prevFile));
        await _storage.deleteGeneralCustomAudioFile(prevFile);
      }
      updateGeneralAudio(
        target.copyWith(fileName: TextWorldAssetRef.generalRef(rawFile)),
      );
      if (state.activeStory?.useGeneralAssets == true) {
        _syncSoundscapeForActiveStory(forceRestore: true);
      }
      return;
    }
    if (groupId != null && groupId.isNotEmpty) {
      final group = state.lorebookGroups
          .where((g) => g.id == groupId)
          .firstOrNull;
      final target = group?.customAudioEntries
          .where((e) => e.id == audioId)
          .firstOrNull;
      if (group == null || target == null) return;
      final prevFile =
          TextWorldAssetRef.parseWorldRef(target.fileName)?.fileName ??
          target.fileName;
      final rawFile = await _storage.copyWorldCustomAudioFile(
        groupId,
        sourcePath,
        slugId: target.id,
      );
      final dir = await _storage.resolveWorldAudioDir(groupId);
      _soundscape?.evictCachedFile(p.join(dir.path, rawFile));
      if (prevFile.isNotEmpty && prevFile != rawFile) {
        _soundscape?.evictCachedFile(p.join(dir.path, prevFile));
        await _storage.deleteWorldCustomAudioFile(groupId, prevFile);
      }
      updateWorldAudio(
        groupId,
        target.copyWith(fileName: TextWorldAssetRef.worldRef(groupId, rawFile)),
      );
      if (state.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
        _syncSoundscapeForActiveStory(forceRestore: true);
      }
      return;
    }
    final story = storyId == null
        ? state.activeStory
        : state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || story.isOfficialEngine) return;
    final target = story.customAudioEntries
        .where((e) => e.id == audioId)
        .firstOrNull;
    if (target == null) return;
    final prevFile = target.fileName;
    final rawFile = await _storage.copyStoryCustomAudioFile(
      story.id,
      sourcePath,
      slugId: target.id,
    );
    final dir = await _storage.resolveStoryAudioDir(story.id);
    _soundscape?.evictCachedFile(p.join(dir.path, rawFile));
    if (prevFile.isNotEmpty && prevFile != rawFile) {
      _soundscape?.evictCachedFile(p.join(dir.path, prevFile));
      await _storage.deleteStoryCustomAudioFile(story.id, prevFile);
    }
    updateStoryById(
      story.id,
      (s) => s.copyWith(
        customAudioEntries: List.unmodifiable([
          for (final e in s.customAudioEntries)
            e.id == target.id ? e.copyWith(fileName: rawFile) : e,
        ]),
      ),
      touchUpdatedAt: false,
    );
    if (story.id == state.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: true);
    }
  }

  /// 对单条音频执行一键响度对齐（写入无损 `gainDb`，不破坏原音频文件），返回计算后的推荐 dB 值。
  Future<double> normalizeAudioTrackGain({
    String? builtinId,
    String? audioId,
    String? groupId,
    bool isGeneral = false,
    bool isBaseCustom = false,
  }) async {
    if (builtinId != null && builtinId.isNotEmpty) {
      final spec =
          TextSoundscapeCatalog.findAmb(builtinId) ??
          TextSoundscapeCatalog.findSfx(builtinId);
      final ov = state.generalAssets.builtinSoundOverrides[builtinId];
      double gain = 0.0;
      if (ov != null && ov.hasReplacedFile) {
        final parsed = TextWorldAssetRef.parseGeneralRef(ov.customFileName!);
        if (parsed != null) {
          final dir = await _storage.resolveGeneralAudioDir();
          gain = await _storage.estimateNormalizeGainDb(
            p.join(dir.path, parsed),
            isAmb: spec?.isAmbience ?? false,
          );
        }
      }
      updateBuiltinSoundOverride(builtinId, (c) => c.copyWith(gainDb: gain));
      return gain;
    }
    if (audioId == null || audioId.isEmpty) return 0.0;
    if (isBaseCustom) {
      final entry = state.generalAssets.baseAudioEntries
          .where((e) => e.id == audioId)
          .firstOrNull;
      if (entry == null) return 0.0;
      final parsed = TextWorldAssetRef.parseGeneralRef(entry.fileName);
      final dir = await _storage.resolveGeneralAudioDir();
      final gain = await _storage.estimateNormalizeGainDb(
        p.join(dir.path, parsed ?? entry.fileName),
        isAmb: entry.isAmb,
      );
      updateGeneralBaseAudio(entry.copyWith(gainDb: gain));
      return gain;
    }
    if (isGeneral) {
      final entry = state.generalAssets.customAudioEntries
          .where((e) => e.id == audioId)
          .firstOrNull;
      if (entry == null) return 0.0;
      final parsed = TextWorldAssetRef.parseGeneralRef(entry.fileName);
      final dir = await _storage.resolveGeneralAudioDir();
      final gain = await _storage.estimateNormalizeGainDb(
        p.join(dir.path, parsed ?? entry.fileName),
        isAmb: entry.isAmb,
      );
      updateGeneralAudio(entry.copyWith(gainDb: gain));
      return gain;
    }
    if (groupId != null && groupId.isNotEmpty) {
      final group = state.lorebookGroups
          .where((g) => g.id == groupId)
          .firstOrNull;
      final entry = group?.customAudioEntries
          .where((e) => e.id == audioId)
          .firstOrNull;
      if (entry == null) return 0.0;
      final parsed = TextWorldAssetRef.parseWorldRef(entry.fileName);
      final dir = await _storage.resolveWorldAudioDir(groupId);
      final gain = await _storage.estimateNormalizeGainDb(
        p.join(dir.path, parsed?.fileName ?? entry.fileName),
        isAmb: entry.isAmb,
      );
      updateWorldAudio(groupId, entry.copyWith(gainDb: gain));
      return gain;
    }
    return 0.0;
  }

  Future<TextStageBackdropAsset?> importGeneralBackdrop({
    required String sourcePath,
    String? name,
    String note = '',
  }) async {
    final baseName = (name ?? p.basenameWithoutExtension(sourcePath)).trim();
    final displayName = baseName.isEmpty ? '通用背景' : baseName;
    final slugId = _buildBackdropSlug(displayName);
    final rawFile = await _storage.importGeneralBackdrop(
      sourcePath,
      slugId: slugId,
    );
    final asset = TextStageBackdropAsset(
      id: slugId,
      name: displayName,
      note: note.trim(),
      fileName: TextWorldAssetRef.generalRef(rawFile),
    );
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        stageBackdrops: List.unmodifiable([
          ...state.generalAssets.stageBackdrops,
          asset,
        ]),
      ),
    );
    if (state.activeStory?.useGeneralAssets == true) {
      _syncVisualStageForActiveStory();
    }
    return asset;
  }

  void updateGeneralBackdrop(TextStageBackdropAsset backdrop) {
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        stageBackdrops: List.unmodifiable([
          for (final b in state.generalAssets.stageBackdrops)
            b.id == backdrop.id ? backdrop : b,
        ]),
      ),
    );
  }

  Future<void> deleteGeneralBackdrop(String backdropId) async {
    final target = state.generalAssets.stageBackdrops
        .where((b) => b.id == backdropId)
        .firstOrNull;
    if (target == null) return;
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        stageBackdrops: List.unmodifiable(
          state.generalAssets.stageBackdrops
              .where((b) => b.id != backdropId)
              .toList(),
        ),
      ),
    );
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        if (s.useGeneralAssets) ...[
          () {
            final effBackdrops = state.resolveBackdropsFor(s);
            final effEntities = state.resolveStageEntitiesFor(s);
            final prunedVisual = s.stageState.visualStage.pruneMissingAssets(
              entities: effEntities,
              backdrops: effBackdrops,
            );
            final clearDef =
                s.defaultBackdropId == backdropId &&
                !effBackdrops.any((b) => b.id == backdropId);
            if (!clearDef && prunedVisual == s.stageState.visualStage) {
              return s;
            }
            storiesChanged = true;
            return s.copyWith(
              clearDefaultBackdropId: clearDef,
              stageState: s.stageState.copyWith(visualStage: prunedVisual),
            );
          }(),
        ] else
          s,
    ];
    if (storiesChanged) {
      state = state.copyWith(stories: List.unmodifiable(nextStories));
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: state.activeStoryId,
        ),
      );
    }
    final parsed = TextWorldAssetRef.parseGeneralRef(target.fileName);
    await _storage.deleteGeneralBackdropFile(parsed ?? target.fileName);
    if (state.activeStory?.useGeneralAssets == true) {
      _syncVisualStageForActiveStory();
    }
  }

  Future<TextCustomAudioEntry?> importGeneralAudio({
    required String sourcePath,
    String? name,
    String note = '',
    String kindHint = 'bgm',
  }) async {
    final baseName = (name ?? p.basenameWithoutExtension(sourcePath)).trim();
    final displayName = baseName.isEmpty ? '通用音频' : baseName;
    final slugId = _buildAudioSlug(displayName);
    final rawFile = await _storage.copyGeneralCustomAudioFile(
      sourcePath,
      slugId: slugId,
    );
    final entry = TextCustomAudioEntry(
      id: slugId,
      name: displayName,
      fileName: TextWorldAssetRef.generalRef(rawFile),
      note: note.trim(),
      kindHint: kindHint,
      createdAt: _now(),
    );
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        customAudioEntries: List.unmodifiable([
          ...state.generalAssets.customAudioEntries,
          entry,
        ]),
      ),
    );
    if (state.activeStory?.useGeneralAssets == true) {
      _syncSoundscapeForActiveStory(forceRestore: false);
    }
    return entry;
  }

  void updateGeneralAudio(TextCustomAudioEntry entry) {
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        customAudioEntries: List.unmodifiable([
          for (final e in state.generalAssets.customAudioEntries)
            e.id == entry.id ? entry : e,
        ]),
      ),
    );
    if (state.activeStory?.useGeneralAssets == true) {
      _syncSoundscapeForActiveStory(forceRestore: false);
    }
  }

  Future<void> deleteGeneralAudio(String audioId) async {
    final target = state.generalAssets.customAudioEntries
        .where((e) => e.id == audioId)
        .firstOrNull;
    if (target == null) return;
    await _soundscape?.stopPreview();
    await _soundscape?.stopAmbLayer(target.customRef, fadeMs: 250);
    await _soundscape?.stopAmbLayer(target.id, fadeMs: 250);
    if (_audioIdMatchesEntry(_soundscape?.state.activeBgm?.id, target)) {
      await _soundscape?.stopBgm(fadeMs: 250);
    }
    _updateGeneralAssets(
      state.generalAssets.copyWith(
        customAudioEntries: List.unmodifiable(
          state.generalAssets.customAudioEntries
              .where((e) => e.id != audioId)
              .toList(),
        ),
      ),
    );
    var storiesChanged = false;
    final nextStories = [
      for (final s in state.stories)
        if (s.useGeneralAssets) ...[
          () {
            final pruned = _pruneDeletedAudioFromStory(s, target);
            if (!identical(pruned, s)) storiesChanged = true;
            return pruned;
          }(),
        ] else
          s,
    ];
    if (storiesChanged) {
      state = state.copyWith(stories: List.unmodifiable(nextStories));
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: state.activeStoryId,
        ),
      );
    }
    final parsed = TextWorldAssetRef.parseGeneralRef(target.fileName);
    final cleanFile = parsed ?? target.fileName;
    final dir = await _storage.resolveGeneralAudioDir();
    _soundscape?.evictCachedFile(p.join(dir.path, p.basename(cleanFile)));
    await _storage.deleteGeneralCustomAudioFile(cleanFile);
    if (state.activeStory?.useGeneralAssets == true) {
      _syncSoundscapeForActiveStory(forceRestore: true);
    }
  }

  // ==================== VISUAL STAGE ENGINE (05) ====================

  /// 解析故事截至指定段落（默认末尾）的视觉舞台快照：
  /// 优先取段落持久化快照，否则按时间轴确定性折叠所有含视觉标签的段落，并剔除已删除资产引用。
  TextStageVisualSnapshot resolveStoryVisualSnapshot(
    TextStory story, {
    int? upToBlockIndex,
  }) {
    if (story.isOfficialEngine) {
      return TextStageVisualSnapshot.empty;
    }
    final effectiveEntities = state.resolveStageEntitiesFor(story);
    final effectiveBackdrops = state.resolveBackdropsFor(story);
    if (effectiveEntities.isEmpty && effectiveBackdrops.isEmpty) {
      return TextStageVisualSnapshot.empty;
    }

    TextStageVisualSnapshot withDefaultBackdrop(TextStageVisualSnapshot snap) {
      if (snap.bgId.isNotEmpty) return snap;
      final defId =
          story.resolveEffectiveDefaultBackdropId(
            lorebookGroups: state.lorebookGroups,
            generalAssets: state.generalAssets,
          )?.trim() ??
          '';
      if (defId.isEmpty) return snap;
      final exists = effectiveBackdrops.any((b) => b.id == defId);
      return exists ? snap.copyWith(bgId: defId) : snap;
    }

    final maxIdx = upToBlockIndex == null
        ? story.blocks.length - 1
        : upToBlockIndex.clamp(-1, story.blocks.length - 1);
    for (var i = maxIdx; i >= 0; i--) {
      final snap = story.blocks[i].stageVisualSnapshotAfter;
      if (snap != null) {
        return withDefaultBackdrop(
          snap.pruneMissingAssets(
            entities: effectiveEntities,
            backdrops: effectiveBackdrops,
          ),
        );
      }
    }
    if (maxIdx >= 0) {
      var acc = TextStageVisualSnapshot.empty;
      var touched = false;
      for (var i = 0; i <= maxIdx; i++) {
        final b = story.blocks[i];
        if ((b.source == TextBlockSource.ai ||
                b.source == TextBlockSource.prompt ||
                b.source == TextBlockSource.edited) &&
            !b.source.isOoc) {
          final doc = TextNarrativeStageParser.parse(b.activeText);
          if (doc.hasVisualMarkup) {
            acc = TextNarrativeStageParser.extractFinalVisualSnapshot(
              b.activeText,
              baseSnapshot: acc,
              entities: effectiveEntities,
              backdrops: effectiveBackdrops,
            );
            touched = true;
          }
        }
      }
      if (touched) {
        return withDefaultBackdrop(
          acc.pruneMissingAssets(
            entities: effectiveEntities,
            backdrops: effectiveBackdrops,
          ),
        );
      }
    }
    return withDefaultBackdrop(
      story.stageState.visualStage.pruneMissingAssets(
        entities: effectiveEntities,
        backdrops: effectiveBackdrops,
      ),
    );
  }

  void _syncVisualStageForActiveStory() {
    final story = state.activeStory;
    final nextSnap = story == null
        ? TextStageVisualSnapshot.empty
        : resolveStoryVisualSnapshot(story);
    state = state.copyWith(
      visualStageLive: nextSnap,
      visualStageRewinding: false,
    );
  }

  /// 流式吐字或重演推进到某条视觉指令时，实时更新当前活跃舞台状态。
  void handleStageVisualCue(
    String blockId,
    TextStageVisualOp op, {
    required bool isReplay,
  }) {
    final story = state.activeStory;
    if (story == null ||
        story.isOfficialEngine ||
        !state.hasVisualStageAssetsFor(story)) {
      return;
    }
    if (state.readingPrefs.visualStageMode == TextStageVisualDisplayMode.off) {
      return;
    }
    final nextSnap = TextNarrativeStageParser.applyVisualOp(
      state.visualStageLive,
      op,
      entities: state.resolveStageEntitiesFor(story),
      backdrops: state.resolveBackdropsFor(story),
      fxSeq: ++_visualFxSeq,
    );
    if (nextSnap != state.visualStageLive || state.visualStageRewinding) {
      state = state.copyWith(
        visualStageLive: nextSnap,
        visualStageRewinding: false,
      );
    }
  }

  /// 点击任意历史台词或分镜节点，从该段起点快照确定性折叠至目标指令，100% 精确还原当时的背景与在台角色。
  void inspectVisualTimeline(String blockId, int opIndex) {
    final story = state.activeStory;
    if (story == null ||
        story.isOfficialEngine ||
        !state.hasVisualStageAssetsFor(story)) {
      return;
    }
    final idx = story.blocks.indexWhere((b) => b.id == blockId);
    if (idx < 0) return;
    final block = story.blocks[idx];
    final beforeSnap = idx > 0
        ? resolveStoryVisualSnapshot(story, upToBlockIndex: idx - 1)
        : TextStageVisualSnapshot.empty;
    final inspected = TextNarrativeStageParser.extractVisualSnapshotAtOp(
      block.activeText,
      targetOpIndex: opIndex,
      baseSnapshot: beforeSnap,
      entities: state.resolveStageEntitiesFor(story),
      backdrops: state.resolveBackdropsFor(story),
    );
    state = state.copyWith(
      visualStageLive: inspected,
      visualStageRewinding: true,
    );
  }

  /// 退出历史舞台回看状态，立即恢复至故事最新一帧视觉舞台。
  void resumeLiveVisualStage() {
    _syncVisualStageForActiveStory();
  }

  /// 在右侧参数面板实时试演某个实体/动作或背景图，并同步写入故事舞台基态。
  void previewStageVisualOp(TextStageVisualOp op) {
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) return;
    final nextSnap = TextNarrativeStageParser.applyVisualOp(
      state.visualStageLive,
      op,
      entities: state.resolveStageEntitiesFor(story),
      backdrops: state.resolveBackdropsFor(story),
      fxSeq: ++_visualFxSeq,
    );
    state = state.copyWith(
      visualStageLive: nextSnap,
      visualStageRewinding: false,
    );
    final persisted = nextSnap.withoutTransientFx();
    _updateActiveStory(
      (s) {
        final blocks = s.blocks.isEmpty
            ? s.blocks
            : List<TextStoryBlock>.unmodifiable([
                ...s.blocks.sublist(0, s.blocks.length - 1),
                s.blocks.last.copyWith(stageVisualSnapshotAfter: persisted),
              ]);
        return s.copyWith(
          blocks: blocks,
          stageState: s.stageState.copyWith(visualStage: persisted),
        );
      },
      touchUpdatedAt: false,
    );
  }

  /// 一键清空当前视觉舞台（背景 + 全部实体退场）。
  void clearStageVisual() {
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) return;
    state = state.copyWith(
      visualStageLive: TextStageVisualSnapshot.empty,
      visualStageRewinding: false,
    );
    _updateActiveStory(
      (s) {
        final blocks = s.blocks.isEmpty
            ? s.blocks
            : List<TextStoryBlock>.unmodifiable([
                ...s.blocks.sublist(0, s.blocks.length - 1),
                s.blocks.last.copyWith(
                  stageVisualSnapshotAfter: TextStageVisualSnapshot.empty,
                ),
              ]);
        return s.copyWith(
          blocks: blocks,
          stageState: s.stageState.copyWith(
            visualStage: TextStageVisualSnapshot.empty,
          ),
        );
      },
      touchUpdatedAt: false,
    );
  }

  void upsertStageEntity(TextStageEntity entity) {
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) return;
    final existing = story.stageEntities
        .where((e) => e.id == entity.id)
        .firstOrNull;
    final removedFiles = existing == null
        ? const <String>{}
        : existing.referencedFileNames.difference(entity.referencedFileNames);
    final nextEntities = existing == null
        ? [...story.stageEntities, entity]
        : [
            for (final e in story.stageEntities)
              e.id == entity.id ? entity : e,
          ];
    _updateActiveStory(
      (s) => s.copyWith(stageEntities: List.unmodifiable(nextEntities)),
      touchUpdatedAt: false,
    );
    for (final file in removedFiles) {
      unawaited(_storage.deleteStoryStageAssetFile(story.id, file));
    }
  }

  Future<void> deleteStageEntity(String entityId) async {
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) return;
    final target = story.stageEntities
        .where((e) => e.id == entityId)
        .firstOrNull;
    if (target == null) return;
    final nextEntities = story.stageEntities
        .where((e) => e.id != entityId)
        .toList(growable: false);
    final updatedPreviewStory = story.copyWith(
      stageEntities: List.unmodifiable(nextEntities),
    );
    final nextEffective = state.resolveStageEntitiesFor(updatedPreviewStory);
    final nextLive = state.visualStageLive.pruneMissingAssets(
      entities: nextEffective,
      backdrops: state.resolveBackdropsFor(story),
    );
    _updateActiveStory(
      (s) => s.copyWith(
        stageEntities: List.unmodifiable(nextEntities),
        stageState: s.stageState.copyWith(
          visualStage: s.stageState.visualStage.pruneMissingAssets(
            entities: nextEffective,
            backdrops: state.resolveBackdropsFor(s),
          ),
        ),
      ),
      touchUpdatedAt: false,
    );
    state = state.copyWith(visualStageLive: nextLive);
    for (final file in target.referencedFileNames) {
      await _storage.deleteStoryStageAssetFile(story.id, file);
    }
  }

  Future<String?> importStageEntityImage({
    required String sourcePath,
    required String suggestedSlug,
    required bool layered,
  }) async {
    final story = state.activeStory;
    if (story == null || story.isOfficialEngine) return null;
    final suffix = _uuid.v4().substring(0, 6);
    final slug = '${suggestedSlug}_$suffix';
    return _storage.importStoryStageImage(
      story.id,
      sourcePath,
      slugId: slug,
      trimTransparent: !layered,
      maxEdgePx: 2048,
      isBackdrop: false,
    );
  }

  Future<TextStageBackdropAsset?> importStageBackdrop({
    required String sourcePath,
    String? storyId,
    String? overrideId,
    String? name,
    String note = '',
  }) async {
    final story = storyId == null
        ? state.activeStory
        : state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || story.isOfficialEngine) return null;
    final baseName = (name ?? p.basenameWithoutExtension(sourcePath)).trim();
    final displayName = baseName.isEmpty ? '场景背景' : baseName;
    final slugId = (overrideId != null && overrideId.trim().isNotEmpty)
        ? overrideId.trim()
        : _buildBackdropSlug(displayName);
    final fileName = await _storage.importStoryStageImage(
      story.id,
      sourcePath,
      slugId: slugId,
      trimTransparent: false,
      maxEdgePx: 2560,
      isBackdrop: true,
    );
    final asset = TextStageBackdropAsset(
      id: slugId,
      name: displayName,
      note: note.trim(),
      fileName: fileName,
    );
    updateStoryById(
      story.id,
      (s) {
        final exists = s.stageBackdrops.any((b) => b.id == slugId);
        return s.copyWith(
          stageBackdrops: List.unmodifiable(
            exists
                ? [for (final b in s.stageBackdrops) b.id == slugId ? asset : b]
                : [...s.stageBackdrops, asset],
          ),
        );
      },
      touchUpdatedAt: false,
    );
    final dir = await _storage.resolveStoryStageAssetsDir(story.id);
    final writtenPath = p.join(dir.path, fileName);
    state = state.copyWith(
      mediaRevision: state.mediaRevision + 1,
      lastEvictedImagePaths: List.unmodifiable([writtenPath]),
    );
    if (story.id == state.activeStoryId) {
      _syncVisualStageForActiveStory();
    }
    return asset;
  }

  void updateStageBackdrop(
    TextStageBackdropAsset backdrop, {
    String? storyId,
  }) {
    final story = storyId == null
        ? state.activeStory
        : state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || story.isOfficialEngine) return;
    updateStoryById(
      story.id,
      (s) => s.copyWith(
        stageBackdrops: List.unmodifiable([
          for (final b in s.stageBackdrops)
            b.id == backdrop.id ? backdrop : b,
        ]),
      ),
      touchUpdatedAt: false,
    );
  }

  Future<void> deleteStageBackdrop(
    String backdropId, {
    String? storyId,
  }) async {
    final story = storyId == null
        ? state.activeStory
        : state.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || story.isOfficialEngine) return;
    final target = story.stageBackdrops
        .where((b) => b.id == backdropId)
        .firstOrNull;
    if (target == null) return;
    final nextBackdrops = story.stageBackdrops
        .where((b) => b.id != backdropId)
        .toList(growable: false);
    final updatedPreview = story.copyWith(
      stageBackdrops: List.unmodifiable(nextBackdrops),
    );
    final effectiveBackdrops = state.resolveBackdropsFor(updatedPreview);
    final effectiveEntities = state.resolveStageEntitiesFor(story);
    final nextLive = state.visualStageLive.pruneMissingAssets(
      entities: effectiveEntities,
      backdrops: effectiveBackdrops,
    );
    updateStoryById(
      story.id,
      (s) => s.copyWith(
        stageBackdrops: List.unmodifiable(nextBackdrops),
        clearDefaultBackdropId: s.defaultBackdropId == backdropId &&
            !effectiveBackdrops.any((b) => b.id == backdropId),
        stageState: s.stageState.copyWith(
          visualStage: s.stageState.visualStage.pruneMissingAssets(
            entities: state.resolveStageEntitiesFor(s),
            backdrops: effectiveBackdrops,
          ),
        ),
      ),
      touchUpdatedAt: false,
    );
    if (story.id == state.activeStoryId) {
      state = state.copyWith(visualStageLive: nextLive);
    }
    await _storage.deleteStoryStageAssetFile(story.id, target.fileName);
  }

  @override
  void dispose() {
    _externalWatchDebounce?.cancel();
    _externalWatchDebounce = null;
    unawaited(_externalWatchSub?.cancel());
    _externalWatchSub = null;
    _proactiveTickTimer?.cancel();
    _proactiveTickTimer = null;
    stopGeneration();
    _cancelSuggestionsRefresh();
    super.dispose();
  }
}

/// 可供文本工作区使用的完整模型列表（NovelAI 官方新一代 + Studio 已配置的外部 OpenAI 兼容模型）。
final textStudioAvailableModelsProvider = Provider<List<TextModelOption>>((
  ref,
) {
  final options = <TextModelOption>[
    const TextModelOption(
      modelId: TextModels.xialongV1,
      displayName: 'Xialong v1',
      badge: 'Opus',
      subtitle: '355B MoE · 28k+8k',
      isOfficialNai: true,
      availableReasoningEfforts: ['off', 'on'],
      logoAsset: 'novelai',
      contextLimit: 28672,
      rolloverLimit: 8192,
      maxOutputTokensLimit: 6144,
    ),
    TextModelOption(
      modelId: TextModels.glm46,
      displayName: 'GLM-4.6',
      badge: currentL10n.textStudio_modelAllTiers,
      subtitle: '355B MoE · 12k–28k',
      isOfficialNai: true,
      availableReasoningEfforts: const ['off', 'on'],
      logoAsset: 'novelai',
      contextLimit: 28672,
      rolloverLimit: 8192,
      maxOutputTokensLimit: 4096,
    ),
  ];

  final paConfig = ref.watch(promptAssistantConfigProvider);
  const supportedProtocols = {
    ProviderProtocol.openaiChatCompletions,
    ProviderProtocol.openaiResponses,
    ProviderProtocol.anthropicMessages,
    ProviderProtocol.geminiGenerateContent,
    ProviderProtocol.ollamaChatCompletions,
  };
  final providersById = {
    for (final p in paConfig.providers)
      if (p.enabled &&
          supportedProtocols.contains(p.protocol) &&
          (p.baseUrl.trim().isNotEmpty ||
              p.type == ProviderType.pollinations ||
              p.preset == ProviderPreset.pollinations))
        p.id: p,
  };
  for (final model in paConfig.models) {
    final provider = providersById[model.providerId];
    if (provider == null || model.isPlaceholder) continue;
    final routed = resolveOpenCodeRoute(provider, model.name);
    final effectiveProvider = routed.provider;
    final effectiveBaseUrl =
        effectiveProvider.type == ProviderType.pollinations ||
            effectiveProvider.preset == ProviderPreset.pollinations
        ? 'https://gen.pollinations.ai/v1'
        : effectiveProvider.baseUrl;
    final logoAsset = _resolveModelLogoAsset(effectiveProvider, model.name);
    final providerMark = logoAsset == null
        ? effectiveProvider.name.trim().isEmpty
              ? 'AI'
              : effectiveProvider.name
                    .trim()
                    .substring(0, effectiveProvider.name.trim().length.clamp(1, 2))
                    .toUpperCase()
        : null;
    options.add(
      TextModelOption(
        modelId: model.name,
        displayName: model.displayName.trim().isNotEmpty
            ? model.displayName.trim()
            : model.name,
        badge: effectiveProvider.name,
        subtitle: effectiveBaseUrl,
        providerId: effectiveProvider.id,
        isOfficialNai: false,
        baseUrl: effectiveBaseUrl,
        protocol: routed.protocol.name,
        availableReasoningEfforts: naiAgentReasoningEfforts(provider, model),
        logoAsset: logoAsset,
        providerMark: providerMark,
        contextLimit:
            (model.contextWindow ?? model.catalogEntry?.contextLimit ?? 32768)
                .clamp(4096, 10000000),
        rolloverLimit: 0,
        configuredMaxOutputTokens: model.maxOutputTokens,
        catalogMaxOutputTokens: model.catalogEntry?.outputLimit,
        reasoningProtocol: model.reasoningProtocol.name,
        reasoningFormat: model.reasoningFormat,
        vendor: effectiveProvider.preset?.vendor.name,
        providerPreset: effectiveProvider.preset?.name,
        timeoutSeconds: effectiveProvider.timeoutSeconds,
        isOfficialOpenCode: isOfficialOpenCodeUrl(effectiveBaseUrl),
        budgetMin: model.catalogEntry?.budgetMin,
        budgetMax: model.catalogEntry?.budgetMax,
      ),
    );
  }
  return List.unmodifiable(options);
});

/// 优先取模型家族对应品牌图标（中转站/聚合端点下也能精准区分各家模型，含 Muse 与主流国模），
/// 再回退到供应商预设图标（自动升级彩色版）与协议图标。
String? _resolveModelLogoAsset(ProviderConfig provider, String modelName) {
  final lower = modelName.toLowerCase();
  if (lower.contains('claude')) return 'claude-color';
  if (lower.contains('muse')) return 'muse-color';
  if (lower.contains('gemini') || lower.contains('gemma')) {
    return 'gemini-color';
  }
  if (lower.contains('deepseek')) return 'deepseek-color';
  if (RegExp(r'(^|[/:\-_])(gpt|o1|o3|o4|chatgpt)').hasMatch(lower)) {
    return 'openai';
  }
  if (lower.contains('grok')) return 'grok';
  if (lower.contains('llama')) return 'meta-color';
  if (lower.contains('qwen') || lower.contains('qwq') || lower.contains('tongyi')) {
    return 'qwen-color';
  }
  if (lower.contains('glm') || lower.contains('chatglm') || lower.contains('zhipu')) {
    return 'zhipu-color';
  }
  if (lower.contains('kimi') || lower.contains('moonshot')) return 'kimi-color';
  if (lower.contains('minimax') || lower.contains('abab')) {
    return 'minimax-color';
  }
  if (lower.contains('doubao') ||
      lower.contains('seed-') ||
      lower.contains('skylark')) {
    return 'doubao-color';
  }
  if (lower.contains('hunyuan')) return 'hunyuan-color';
  if (lower.contains('ernie') || lower.contains('wenxin')) {
    return 'wenxin-color';
  }
  if (lower.contains('step-') || lower.contains('stepfun')) {
    return 'stepfun-color';
  }
  if (lower.contains('spark') || lower.contains('iflytek')) {
    return 'spark-color';
  }
  if (RegExp(r'(^|[/:\-_])yi[\-_]').hasMatch(lower) || lower == 'yi') {
    return 'yi-color';
  }
  if (lower.contains('baichuan')) return 'baichuan-color';
  if (lower.contains('sensenova') || lower.contains('sensechat')) {
    return 'sensenova-color';
  }
  if (lower.contains('internlm')) return 'internlm-color';
  if (lower.contains('skywork')) return 'skywork-color';
  if (RegExp(r'(^|[/:\-_])(ling|ring)[\-_]').hasMatch(lower) ||
      lower.contains('bailing')) {
    return 'ling-color';
  }
  if (lower.contains('longcat')) return 'longcat-color';
  if (lower.contains('mimo')) return 'xiaomimimo';
  if (lower.contains('mistral') ||
      lower.contains('mixtral') ||
      lower.contains('codestral') ||
      lower.contains('pixtral')) {
    return 'mistral-color';
  }
  if (lower.contains('command-') || lower.contains('cohere')) {
    return 'cohere-color';
  }
  if (lower.contains('sonar') || lower.contains('perplexity')) {
    return 'perplexity-color';
  }
  if (lower.contains('nova-')) return 'nova-color';

  final presetLogo = provider.preset?.logoAsset;
  if (presetLogo != null && presetLogo.isNotEmpty) {
    return switch (presetLogo) {
      'anthropic' => 'claude-color',
      'qwen' => 'qwen-color',
      'zhipu' => 'zhipu-color',
      'kimi' => 'kimi-color',
      'minimax' => 'minimax-color',
      'doubao' => 'doubao-color',
      'hunyuan' => 'hunyuan-color',
      'wenxin' => 'wenxin-color',
      'stepfun' => 'stepfun-color',
      'mistral' => 'mistral-color',
      'xai' => 'grok',
      'antgroup' => 'ling-color',
      _ => presetLogo,
    };
  }
  return switch (provider.protocol) {
    ProviderProtocol.anthropicMessages => 'claude-color',
    ProviderProtocol.geminiGenerateContent => 'gemini-color',
    ProviderProtocol.ollamaChatCompletions => 'ollama',
    _ => null,
  };
}

final StateNotifierProvider<TextStudioController, TextStudioState>
textStudioControllerProvider =
    StateNotifierProvider<TextStudioController, TextStudioState>((ref) {
      final storage = ref.read(textStudioStorageServiceProvider);
      final api = ref.watch(naiTextGenerationApiServiceProvider);
      final paNotifier = ref.read(promptAssistantConfigProvider.notifier);
      return TextStudioController(
        storage: storage,
        api: api,
        readExternalApiKey: paNotifier.getProviderApiKey,
        readExternalHeaders: paNotifier.getProviderHeaders,
        readModelRequestOverrides: (providerId, modelId) async {
          final current = ref.read(promptAssistantConfigProvider);
          final target = current.models
              .where((m) => m.providerId == providerId && m.name == modelId)
              .firstOrNull;
          if (target == null) {
            return (
              headers: const <String, String>{},
              body: const <String, dynamic>{},
            );
          }
          final loaded = await paNotifier.loadModelRequestOverrides(target);
          final overrides = loaded.requestOverrides;
          return (
            headers: overrides?.headers ?? const <String, String>{},
            body: overrides?.body ?? const <String, dynamic>{},
          );
        },
        readAvailableModels: () => ref.read(textStudioAvailableModelsProvider),
        piBridge: ref.read(textStoryPiBridgeProvider),
        soundscape: ref.read(textSoundscapeControllerProvider.notifier),
      );
    });
