import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/datasources/remote/nai_text_generation_api_service.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/services/text_studio_storage_service.dart';
import '../../prompt_assistant/models/prompt_assistant_models.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../prompt_assistant/services/opencode_routing.dart';
import '../nai_agent/nai_agent_model_provider.dart';

/// 顶层双工作区模式：图像工作区 vs 文本工作区。
enum StudioWorkspaceMode { image, text }

/// 文本工作区子页面。
enum TextStudioSubPage { stories, lorebook, presets }

/// 当前激活的顶层工作区（默认图像工作区，保持既有启动体验）。
final studioWorkspaceModeProvider = StateProvider<StudioWorkspaceMode>(
  (ref) => StudioWorkspaceMode.image,
);

/// 文本工作区当前子页。
final textStudioSubPageProvider = StateProvider<TextStudioSubPage>(
  (ref) => TextStudioSubPage.stories,
);

/// 文本工作区聚合状态。
@immutable
class TextStudioState {
  const TextStudioState({
    this.loaded = false,
    this.loading = false,
    this.stories = const [],
    this.lorebooks = const [],
    this.customPresets = const [],
    this.customScenarios = const [],
    this.activeStoryId,
    this.readingPrefs = const TextReadingPrefs(),
    this.composerMode = TextComposerMode.doAction,
    this.generating = false,
    this.refreshingSuggestions = false,
    this.tokensPerSecond = 0,
    this.thinkingText = '',
    this.errorMessage,
    this.noticeMessage,
  });

  final bool loaded;
  final bool loading;
  final List<TextStory> stories;
  final List<TextLorebookEntry> lorebooks;
  final List<TextSamplingPreset> customPresets;
  final List<TextScenarioTemplate> customScenarios;
  final String? activeStoryId;
  final TextReadingPrefs readingPrefs;
  final TextComposerMode composerMode;
  final bool generating;
  final bool refreshingSuggestions;
  final double tokensPerSecond;
  final String thinkingText;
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

  TextStudioState copyWith({
    bool? loaded,
    bool? loading,
    List<TextStory>? stories,
    List<TextLorebookEntry>? lorebooks,
    List<TextSamplingPreset>? customPresets,
    List<TextScenarioTemplate>? customScenarios,
    String? activeStoryId,
    bool clearActiveStoryId = false,
    TextReadingPrefs? readingPrefs,
    TextComposerMode? composerMode,
    bool? generating,
    bool? refreshingSuggestions,
    double? tokensPerSecond,
    String? thinkingText,
    String? errorMessage,
    bool clearError = false,
    String? noticeMessage,
    bool clearNotice = false,
  }) => TextStudioState(
    loaded: loaded ?? this.loaded,
    loading: loading ?? this.loading,
    stories: stories ?? this.stories,
    lorebooks: lorebooks ?? this.lorebooks,
    customPresets: customPresets ?? this.customPresets,
    customScenarios: customScenarios ?? this.customScenarios,
    activeStoryId: clearActiveStoryId
        ? null
        : (activeStoryId ?? this.activeStoryId),
    readingPrefs: readingPrefs ?? this.readingPrefs,
    composerMode: composerMode ?? this.composerMode,
    generating: generating ?? this.generating,
    refreshingSuggestions:
        refreshingSuggestions ?? this.refreshingSuggestions,
    tokensPerSecond: tokensPerSecond ?? this.tokensPerSecond,
    thinkingText: thinkingText ?? this.thinkingText,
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
  }) : _storage = storage,
       _api = api,
       _readExternalApiKey = readExternalApiKey,
       _readAvailableModels = readAvailableModels,
       _readExternalHeaders = readExternalHeaders,
       _readModelRequestOverrides = readModelRequestOverrides,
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
  final _uuid = const Uuid();

  CancelToken? _activeCancelToken;
  StreamSubscription<TextStreamChunk>? _activeSubscription;
  CancelToken? _suggestionsCancelToken;

  Future<void> ensureLoaded() async {
    if (state.loaded || state.loading) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final snap = await _storage.loadAll();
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
        lorebooks: snap.lorebooks,
        customPresets: snap.customPresets,
        customScenarios: snap.customScenarios,
        activeStoryId: activeId,
        readingPrefs: snap.readingPrefs,
        composerMode: active?.mode == TextStoryMode.story
            ? TextComposerMode.story
            : TextComposerMode.doAction,
      );
    } catch (e, s) {
      AppLogger.e('TextStudio load failed', e, s);
      state = state.copyWith(
        loaded: true,
        loading: false,
        errorMessage: e.toString(),
      );
    }
  }

  TextModelOption resolveModelOption(TextStory story) {
    final models = _readAvailableModels();
    for (final m in models) {
      if (story.providerId == null &&
          m.isOfficialNai &&
          m.modelId == story.modelId) {
        return m;
      }
      if (story.providerId != null &&
          !m.isOfficialNai &&
          m.providerId == story.providerId &&
          m.modelId == story.modelId) {
        return m;
      }
    }
    return models.first;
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
    );
  }

  void clearError() => state = state.copyWith(clearError: true);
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
    final target = state.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null) return;
    final allowed = TextComposerMode.forStoryMode(target.mode);
    final nextMode = allowed.contains(state.composerMode)
        ? state.composerMode
        : allowed.first;
    state = state.copyWith(
      activeStoryId: target.id,
      composerMode: nextMode,
      clearError: true,
    );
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
    final modes = TextComposerMode.forStoryMode(story.mode);
    final idx = modes.indexOf(state.composerMode);
    final next = modes[(idx + 1) % modes.length];
    state = state.copyWith(composerMode: next);
  }

  TextStory createStory({
    required TextStoryMode mode,
    required String title,
    String opening = '',
    String folder = '',
    String genre = '',
    String tags = '',
    String memory = '',
    String authorsNote = '',
    TextAdventureNotes adventureNotes = const TextAdventureNotes(),
    List<TextAdventureSuggestion> suggestions = const [],
  }) {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    final now = DateTime.now();
    final id = 'story_${_uuid.v4()}';
    final blocks = <TextStoryBlock>[
      if (opening.trim().isNotEmpty)
        TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: TextBlockSource.prompt,
          branches: [opening.trim()],
          createdAt: now,
        ),
    ];
    final story = TextStory(
      id: id,
      mode: mode,
      title: title.trim().isEmpty ? 'Untitled' : title.trim(),
      folder: folder,
      modelId: state.activeStory?.modelId ?? TextModels.xialongV1,
      providerId: state.activeStory?.providerId,
      genre: genre,
      tags: tags,
      memory: memory,
      authorsNote: authorsNote,
      adventureNotes: adventureNotes,
      blocks: List.unmodifiable(blocks),
      suggestions: List.unmodifiable(suggestions),
      createdAt: now,
      updatedAt: now,
    );
    final next = [story, ...state.stories];
    state = state.copyWith(
      stories: List.unmodifiable(next),
      activeStoryId: id,
      composerMode: mode == TextStoryMode.adventure
          ? TextComposerMode.doAction
          : TextComposerMode.story,
      clearError: true,
    );
    unawaited(_storage.saveStories(next, lastActiveStoryId: id));
    return story;
  }

  TextStory createFromScenario(TextScenarioTemplate template) => createStory(
    mode: template.mode,
    title: template.title,
    opening: template.opening,
    folder: template.folder,
    genre: template.genre,
    tags: template.tags,
    memory: template.memory,
    authorsNote: template.authorsNote,
    adventureNotes: template.adventureNotes,
    suggestions: template.initialSuggestions,
  );

  void deleteStory(String storyId) {
    if (state.generating && state.activeStoryId == storyId) {
      stopGeneration();
    }
    if (state.activeStoryId == storyId) {
      _cancelSuggestionsRefresh();
    }
    final next = state.stories.where((s) => s.id != storyId).toList();
    final nextActive = state.activeStoryId == storyId
        ? (next.isNotEmpty ? next.first.id : null)
        : state.activeStoryId;
    state = state.copyWith(
      stories: List.unmodifiable(next),
      activeStoryId: nextActive,
      clearActiveStoryId: nextActive == null,
    );
    unawaited(_storage.saveStories(next, lastActiveStoryId: nextActive));
  }

  void renameActiveStory(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    _updateActiveStory((s) => s.copyWith(title: trimmed));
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
    _updateActiveStory((s) {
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
  }

  void updateMemory(String memory) =>
      _updateActiveStory((s) => s.copyWith(memory: memory));

  void updateAuthorsNote(String note) =>
      _updateActiveStory((s) => s.copyWith(authorsNote: note));

  void updateGenreAndTags({String? genre, String? tags}) => _updateActiveStory(
    (s) => s.copyWith(genre: genre ?? s.genre, tags: tags ?? s.tags),
  );

  void updateAdventureNotes(TextAdventureNotes notes) =>
      _updateActiveStory((s) => s.copyWith(adventureNotes: notes));

  void updateParams(TextGenerationParams params) =>
      _updateActiveStory((s) => s.copyWith(params: params));

  void updateReadingPrefs(TextReadingPrefs prefs) {
    state = state.copyWith(readingPrefs: prefs);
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
    String? steering;

    if (trimmed.isNotEmpty) {
      final mode = state.composerMode;
      if (mode == TextComposerMode.ooc || mode == TextComposerMode.instruct) {
        steering = trimmed;
      } else {
        final formatted = formatAdventurePlayerInput(mode, trimmed);
        final source = switch (mode) {
          TextComposerMode.doAction => TextBlockSource.doAction,
          TextComposerMode.sayAction => TextBlockSource.sayAction,
          _ => TextBlockSource.user,
        };
        final playerBlock = TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: source,
          branches: [formatted],
          createdAt: DateTime.now(),
        );
        _updateActiveStory(
          (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, playerBlock])),
        );
      }
    }

    final aiBlock = TextStoryBlock(
      id: 'blk_${_uuid.v4()}',
      source: TextBlockSource.ai,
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
    );
  }

  /// 对最后一段 AI 续写发起重试，保留旧分支以便随时切换。
  Future<void> retryLastBlock() async {
    if (state.generating) return;
    final story = state.activeStory;
    if (story == null) return;
    if (story.blocks.isEmpty || story.blocks.last.source != TextBlockSource.ai) {
      await submitAndGenerate();
      return;
    }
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
    _updateActiveStory((s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)));
    await _runStreamingIntoBlock(
      targetBlockId: updatedLast.id,
      branchIndex: nextBranchIdx,
      excludeBlockId: updatedLast.id,
    );
  }

  Future<void> _runStreamingIntoBlock({
    required String targetBlockId,
    required int branchIndex,
    String? steeringInstruction,
    String? excludeBlockId,
  }) async {
    final story = state.activeStory;
    if (story == null) return;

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
    _cancelSuggestionsRefresh();
    state = state.copyWith(
      generating: true,
      tokensPerSecond: 0,
      thinkingText: '',
      clearError: true,
    );

    final buffer = StringBuffer();
    final thinkingBuffer = StringBuffer();
    final completer = Completer<void>();

    void finish({String? error}) {
      if (!completer.isCompleted) completer.complete();
      _activeSubscription = null;
      _activeCancelToken = null;
      final generatedText = buffer.toString().trim();
      // 如果未生成任何内容就报错或取消，清理空白占位分支
      if (generatedText.isEmpty) {
        _cleanupEmptyBranch(targetBlockId, branchIndex);
      } else {
        _writeBlockBranchText(
          targetBlockId,
          branchIndex,
          generatedText,
          persist: true,
        );
      }
      if (mounted) {
        state = state.copyWith(
          generating: false,
          tokensPerSecond: 0,
          thinkingText: '',
          errorMessage: error,
          clearError: error == null,
        );
        final latest = state.activeStory;
        if (error == null &&
            generatedText.trim().isNotEmpty &&
            latest != null &&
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
      nextBlocks.add(
        b.copyWith(
          branches: List.unmodifiable(kept),
          branchIndex: (kept.length - 1).clamp(0, kept.length - 1),
        ),
      );
    }
    _updateActiveStory((s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)));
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
  /// - 续写完成后的自动刷新走静默模式，失败不打断阅读与创作流。
  Future<void> refreshSuggestions({bool avoidCurrent = false}) async {
    if (state.generating) return;
    final story = state.activeStory;
    if (story == null || story.mode != TextStoryMode.adventure) return;

    _cancelSuggestionsRefresh();
    final token = CancelToken();
    _suggestionsCancelToken = token;
    final targetStoryId = story.id;
    final model = resolveModelOption(story);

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
      final next = await _api.generateSuggestions(
        model: model,
        story: story,
        externalApiKey: externalKey,
        sessionId: 'text-studio-${story.id}',
        externalHeaders: mergedHeaders,
        externalBodyOverrides: bodyOverrides,
        avoidSuggestions: avoidCurrent ? story.suggestions : const [],
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      if (next.isNotEmpty) {
        final nextStories = [
          for (final s in state.stories)
            s.id == targetStoryId
                ? s.copyWith(suggestions: List.unmodifiable(next))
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
    _activeCancelToken?.cancel('user_stopped');
    _activeSubscription?.cancel();
    _activeCancelToken = null;
    _activeSubscription = null;
    if (mounted && state.generating) {
      state = state.copyWith(
        generating: false,
        tokensPerSecond: 0,
        thinkingText: '',
      );
    }
  }

  void undoLastBlock() {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    final story = state.activeStory;
    if (story == null || story.blocks.length <= 1) return;
    _updateActiveStory(
      (s) => s.copyWith(
        blocks: List.unmodifiable(s.blocks.sublist(0, s.blocks.length - 1)),
      ),
    );
  }

  void rewindToBlock(String blockId) {
    if (state.generating) stopGeneration();
    _cancelSuggestionsRefresh();
    final story = state.activeStory;
    if (story == null) return;
    final idx = story.blocks.indexWhere((b) => b.id == blockId);
    if (idx < 0 || idx >= story.blocks.length - 1) return;
    _updateActiveStory(
      (s) => s.copyWith(blocks: List.unmodifiable(s.blocks.sublist(0, idx + 1))),
    );
  }

  void cycleBlockBranch(String blockId, int delta) {
    _updateActiveStory((s) {
      final next = [
        for (final b in s.blocks)
          if (b.id == blockId && b.branches.length > 1)
            b.copyWith(
              branchIndex: (b.branchIndex + delta) % b.branches.length,
            )
          else
            b,
      ];
      return s.copyWith(blocks: List.unmodifiable(next));
    }, touchUpdatedAt: false);
  }

  void editBlock(String blockId, String newText) {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) return;
    _updateActiveStory((s) {
      final next = [
        for (final b in s.blocks)
          if (b.id == blockId)
            b.copyWith(
              source: b.source == TextBlockSource.ai
                  ? TextBlockSource.edited
                  : b.source,
              branches: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == b.branchIndex ? trimmed : b.branches[i],
              ]),
            )
          else
            b,
      ];
      return s.copyWith(blocks: List.unmodifiable(next));
    });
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

  // ==================== LOREBOOK ====================
  TextLorebookEntry addLorebook({
    required String name,
    required List<String> keys,
    required String content,
    String? storyId,
  }) {
    final entry = TextLorebookEntry(
      id: 'lore_${_uuid.v4()}',
      name: name.trim().isEmpty ? 'Untitled' : name.trim(),
      keys: List.unmodifiable(
        keys.map((k) => k.trim()).where((k) => k.isNotEmpty),
      ),
      content: content.trim(),
      storyId: storyId,
    );
    final next = [entry, ...state.lorebooks];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    return entry;
  }

  void updateLorebook(TextLorebookEntry updated) {
    final next = [
      for (final e in state.lorebooks) e.id == updated.id ? updated : e,
    ];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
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
      })
    >
    items,
  ) {
    final created = <TextLorebookEntry>[];
    for (final item in items) {
      created.add(
        TextLorebookEntry(
          id: 'lore_${_uuid.v4()}',
          name: item.name.trim().isEmpty ? 'Untitled' : item.name.trim(),
          keys: List.unmodifiable(
            item.keys.map((k) => k.trim()).where((k) => k.isNotEmpty),
          ),
          content: item.content.trim(),
          enabled: item.enabled,
          storyId: item.storyId,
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
  TextSamplingPreset saveCustomPreset({
    String? id,
    required String name,
    String description = '',
    required TextGenerationParams params,
  }) {
    final presetId =
        (id != null && id.trim().isNotEmpty) ? id.trim() : 'preset_${_uuid.v4()}';
    final entry = TextSamplingPreset(
      id: presetId,
      name: name.trim().isEmpty ? 'Untitled Preset' : name.trim(),
      description: description.trim(),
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
    // 如果当前故事正在使用该预设，同步刷新其参数
    if (state.activeStory?.params.presetId == presetId) {
      updateParams(entry.params);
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
    TextAdventureNotes adventureNotes = const TextAdventureNotes(),
    List<TextAdventureSuggestion> initialSuggestions = const [],
  }) {
    final scenarioId = (id != null && id.trim().isNotEmpty)
        ? id.trim()
        : 'scenario_${_uuid.v4()}';
    final entry = TextScenarioTemplate(
      id: scenarioId,
      mode: mode,
      title: title.trim().isEmpty ? 'Untitled Scenario' : title.trim(),
      description: description.trim(),
      folder: folder.trim(),
      genre: genre.trim(),
      tags: tags.trim(),
      memory: memory.trim(),
      authorsNote: authorsNote.trim(),
      opening: opening.trim(),
      adventureNotes: adventureNotes,
      initialSuggestions: List.unmodifiable(initialSuggestions),
      isCustom: true,
    );
    final exists = state.customScenarios.any((s) => s.id == scenarioId);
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
    final next = state.customScenarios.where((s) => s.id != id).toList();
    state = state.copyWith(customScenarios: List.unmodifiable(next));
    unawaited(_storage.saveCustomScenarios(next));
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
    return imported;
  }

  String? exportActiveStoryJson() {
    final story = state.activeStory;
    if (story == null) return null;
    return _storage.exportStoryJson(story);
  }

  int importLorebookJson(String rawJson) {
    final entries = parseImportedLorebookJson(
      rawJson,
      idGenerator: () => 'lore_${_uuid.v4()}',
    );
    if (entries.isEmpty) return 0;
    final next = [...entries, ...state.lorebooks];
    state = state.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    return entries.length;
  }

  String exportLorebookJson() => _storage.exportLorebookJson(state.lorebooks);

  @override
  void dispose() {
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
        contextLimit: (model.contextWindow ?? 32768).clamp(4096, 131072),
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

final textStudioControllerProvider =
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
      );
    });
