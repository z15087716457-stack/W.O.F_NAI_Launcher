import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../../data/services/text_studio_storage_service.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';
import '../nai_agent/nai_text_agent_provider.dart';
import 'text_studio_provider.dart';

/// 委托给组件工匠子代理（Scene Forge Subagent）的同步请求参数。
class SceneForgeRequest {
  const SceneForgeRequest({
    required this.storyId,
    required this.cardId,
    required this.title,
    required this.isEdit,
    required this.briefOrInstruction,
    this.initialState = const {},
    this.pinned = true,
  });

  final String storyId;
  final String cardId;
  final String title;
  final bool isEdit;
  final String briefOrInstruction;
  final Map<String, dynamic> initialState;
  final bool pinned;
}

/// 专属组件工匠子代理服务：
/// - 负责主线 `story_gm` / 文本 Agent 调 `story_board(build_scene / edit_scene)` 时的同步隔离锻造；
/// - 复用同一套 `forge_read_scene` / `forge_commit_scene` 工具与提示词契约供右侧文本 Agent 侧栏「工匠模式」一对一精修；
/// - 为每张 `scene` 卡片在故事 `sessions/` 目录持久化独立隔离的 `.jsonl` 会话，彻底隔离于主线叙事历史与常规 Agent 历史。
class TextSceneForgeService {
  TextSceneForgeService({
    required TextStudioStorageService storage,
    required AgentWorkspaceStore textAgentStore,
    required NaiAgentRuntimePaths runtimePaths,
    required NaiAgentSessionStarter sessionStarter,
    required TextStory? Function(String storyId) readStory,
    required TextModelOption Function(TextStory story) resolveForgeModel,
    required void Function(String storyId, TextStoryBoardCard card)
    upsertBoardCard,
    bool Function()? isAlive,
  }) : _storage = storage,
       _textAgentStore = textAgentStore,
       _runtimePaths = runtimePaths,
       _sessionStarter = sessionStarter,
       _readStory = readStory,
       _resolveForgeModel = resolveForgeModel,
       _upsertBoardCard = upsertBoardCard,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;

  final TextStudioStorageService _storage;
  final AgentWorkspaceStore _textAgentStore;
  final NaiAgentRuntimePaths _runtimePaths;
  final NaiAgentSessionStarter _sessionStarter;
  final TextStory? Function(String storyId) _readStory;
  final TextModelOption Function(TextStory story) _resolveForgeModel;
  final void Function(String storyId, TextStoryBoardCard card) _upsertBoardCard;
  final bool Function() _isAlive;

  /// 构建组件工匠子代理的系统提示词（详细约定 `window.storyHost`、Geist 主题变量与离线 CSP 规范）。
  static String buildSystemPrompt({
    required TextStory story,
    required String cardId,
    required String cardTitle,
  }) {
    final memorySnippet = story.memory.trim().length > 800
        ? '${story.memory.trim().substring(0, 800)}…'
        : story.memory.trim();
    return '''
You are the dedicated Scene Forge UI Craft Subagent for W.O.F NAI Studio's Dynamic Story Board.
Your sole job is crafting and refining a single self-contained, offline interactive micro-scene HTML/CSS/SVG/Canvas/JS card (`id="$cardId"`, title "$cardTitle") for the story "${story.title}".

Story Context:
- Mode: ${story.mode == TextStoryMode.adventure ? 'Interactive Text Adventure' : 'Fiction Story'}
${memorySnippet.isNotEmpty ? '- Memory Summary:\n$memorySnippet\n' : ''}
Strict Sandbox & Visual Engineering Rules:
1. Completely offline CSP sandbox: NO external CDNs, NO `<script src=...>`, NO external `<link>`, NO `fetch()`, NO `XMLHttpRequest`, NO `WebSocket`, NO `<iframe>`, NO `localStorage`/`sessionStorage`, NO `window.open()`.
2. Responsive dual-layout: the scene runs seamlessly in BOTH a compact 310×215 docked side panel AND a spacious 760×440 floating window. Always fill `100%` width/height (`overflow: hidden`) and resize `<canvas>` cleanly via `ResizeObserver` / `window.resize` with `devicePixelRatio`.
3. Native Geist Studio styling: automatically adapt to both dark & light themes using injected CSS variables:
   `--bg`, `--panel`, `--raised`, `--control`, `--hover`, `--border`, `--strong`, `--ink`, `--muted`, `--faint`, `--accent`, `--ok`, `--warn`, `--err`, `--evo`, `--dark` (1 or 0).
   Listen to `storyHost.onTheme(({ dark, vars }) => ...)` when drawing on `<canvas>`.
4. Complete `window.storyHost` SDK (pre-injected):
   - `storyHost.getState()` / `storyHost.onState(state => ...)`: read & react smoothly to ~20-token live `patch_state` updates from the main story GM without page reload!
   - `storyHost.setState(patch)`: persist pure local UI interactions (switching floors, tabs, zoom, toggles) immediately at zero token cost.
   - `storyHost.sendAction(text, mode?)`: when the player clicks a diegetic action button (e.g. travel to a location on a map, submit a keypad code), directly fire the story turn (`mode`: `'do'` or `'say'`). Respect `storyHost.isGenerating` & `storyHost.onGenerating(flag => ...)` to disable buttons while generating.
   - `storyHost.fillInput(text, mode?)`: optional helper to pre-fill the composer without sending.
   - `storyHost.isPaused` / `storyHost.onPause(flag => ...)`: freeze `requestAnimationFrame` work when paused or hidden.
5. Workflow:
   - When refining an existing card, call `forge_read_scene` first if you need to inspect its latest HTML/state.
   - Call `forge_commit_scene` to validate and publish your complete scene with:
     - `summary`: concise 1-sentence description for the main story GM (~30 tokens)
     - `html`: self-contained HTML/CSS/SVG/Canvas/JS fragment or document (<= 96KB)
     - `state`: clean JSON initial/current state object
     - `state_schema`: concise map of every patchable state field -> allowed type/values (e.g. `{"location": "ticket_booth|carousel|ferris_wheel", "floor": "1|2", "time": "HH:MM"}`)
     - `actions_emitted`: short examples of player actions emitted via `storyHost.sendAction(...)`
   - If `forge_commit_scene` returns validation errors, immediately fix them and call `forge_commit_scene` again.
   - After committing successfully, reply with a concise 1–2 sentence confirmation in the user's language.
''';
  }

  /// 执行 `forge_read_scene` / `forge_commit_scene` 工具（同步子代理与侧栏一对一工匠模式共用）。
  static Map<String, dynamic> executeForgeTool({
    required String toolName,
    required Map<String, dynamic> params,
    required String storyId,
    required String cardId,
    required String defaultTitle,
    required bool defaultPinned,
    required TextStory? Function(String storyId) readStory,
    required void Function(String storyId, TextStoryBoardCard card)
    upsertBoardCard,
    String? forgeSessionFile,
    void Function(TextStoryBoardCard committed)? onCommitted,
  }) {
    final story = readStory(storyId);
    if (story == null) {
      throw const NaiAgentToolError(
        'story_not_found',
        'Target story no longer exists.',
      );
    }
    final existing = story.boardCards
        .where((c) => c.id == cardId)
        .firstOrNull;

    switch (toolName) {
      case 'forge_read_scene':
        return naiAgentTextResult({
          'ok': true,
          'story_id': story.id,
          'story_title': story.title,
          'card_id': cardId,
          'exists': existing != null,
          'title': existing?.title ?? defaultTitle,
          'summary': existing?.summary ?? '',
          'html': existing?.html ?? '',
          'has_previous_snapshot': existing?.canRollbackScene ?? false,
          'state': existing?.sceneState ?? const <String, dynamic>{},
          'state_schema': existing?.stateSchema ?? const <String, String>{},
          'actions_emitted': existing?.actionsEmitted ?? const <String>[],
          'recent_story_excerpt': story.blocks
              .skip(story.blocks.length > 4 ? story.blocks.length - 4 : 0)
              .map((b) => b.activeText.trim())
              .where((t) => t.isNotEmpty)
              .join('\n\n'),
        });

      case 'forge_commit_scene':
        final rawHtml = (params['html'] as String? ?? '').trim();
        final validation = SceneHtmlSanitizer.validateSceneHtml(rawHtml);
        if (!validation.ok) {
          throw NaiAgentToolError(
            'scene_validation_failed',
            'Scene HTML failed static security/syntax validation. Fix all issues and call forge_commit_scene again:\n- ${validation.errors.join('\n- ')}',
            {'errors': validation.errors},
          );
        }

        final rawSummary = (params['summary'] as String? ?? '').trim();
        if (rawSummary.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'forge_commit_scene requires a concise non-empty summary.',
          );
        }
        final rawTitle = (params['title'] as String? ?? '').trim();
        final nextTitle = rawTitle.isNotEmpty
            ? rawTitle
            : (existing?.title ?? defaultTitle);

        final rawState = params['state'];
        final nextState = rawState is Map
            ? Map<String, dynamic>.from(rawState)
            : (existing?.sceneState ?? const <String, dynamic>{});

        final rawSchema = params['state_schema'];
        final nextSchema = <String, String>{};
        if (rawSchema is Map) {
          rawSchema.forEach((k, v) {
            final key = k.toString().trim();
            final val = (v ?? '').toString().trim();
            if (key.isNotEmpty && val.isNotEmpty) nextSchema[key] = val;
          });
        } else if (existing != null) {
          nextSchema.addAll(existing.stateSchema);
        }

        final rawActions = params['actions_emitted'];
        final nextActions = rawActions is List
            ? rawActions
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList()
            : (existing?.actionsEmitted ?? const <String>[]);

        // 保留上一版源码快照，支持工匠模式一键撤销回退
        final prevHtml =
            (existing != null &&
                existing.html.trim().isNotEmpty &&
                existing.html.trim() != validation.sanitizedHtml)
            ? existing.html
            : (existing?.previousHtml ?? '');

        final committed = TextStoryBoardCard(
          id: cardId,
          title: nextTitle,
          kind: TextStoryBoardCardKind.scene,
          html: validation.sanitizedHtml,
          previousHtml: prevHtml,
          summary: rawSummary,
          sceneState: Map.unmodifiable(nextState),
          stateSchema: Map.unmodifiable(nextSchema),
          actionsEmitted: List.unmodifiable(nextActions),
          forgeSessionFile:
              (forgeSessionFile != null && forgeSessionFile.trim().isNotEmpty)
                  ? forgeSessionFile.trim()
                  : existing?.forgeSessionFile,
          collapsed: existing?.collapsed ?? false,
          pinToContext: existing?.pinToContext ?? defaultPinned,
          updatedAt: DateTime.now(),
        );
        upsertBoardCard(story.id, committed);
        onCommitted?.call(committed);

        return naiAgentTextResult({
          'ok': true,
          'id': committed.id,
          'title': committed.title,
          'summary': committed.summary,
          'state': committed.sceneState,
          'state_schema': committed.stateSchema,
          'actions_emitted': committed.actionsEmitted,
          'html_bytes': utf8.encode(committed.html).length,
          'rollback_available': committed.canRollbackScene,
        });

      default:
        throw NaiAgentToolError(
          'unknown_tool',
          'Unknown scene_forge tool: $toolName',
        );
    }
  }

  /// 主线 `story_gm` / 文本 Agent 同步委托锻造或改建 `scene` 卡片：
  /// 在独立隔离的 Pi `scene_forge` 会话中完成编写与预检，落盘后即关闭子进程，
  /// 仅返回 ~80 token 结构化契约回执，确保主线对话历史零 HTML 代码残留。
  Future<Map<String, dynamic>> forgeScene(
    SceneForgeRequest req,
    NaiAgentCancellation cancellation,
  ) async {
    cancellation.check();
    if (!_isAlive()) {
      throw const NaiAgentToolError('closed', 'Scene Forge service is closed.');
    }
    final story = _readStory(req.storyId);
    if (story == null) {
      throw const NaiAgentToolError(
        'story_not_found',
        'Target story no longer exists.',
      );
    }
    final existing = story.boardCards
        .where((c) => c.id == req.cardId)
        .firstOrNull;
    if (req.isEdit && (existing == null || !existing.isScene)) {
      throw NaiAgentToolError(
        'not_found',
        'Scene card "${req.cardId}" does not exist. Use build_scene to create it first.',
      );
    }

    final model = _resolveForgeModel(story);
    final providerId = model.providerId;
    if (model.isOfficialNai || providerId == null || providerId.isEmpty) {
      throw const NaiAgentToolError(
        'missing_model',
        'Scene Forge requires a configured third-party model.',
      );
    }

    await _runtimePaths.check();
    final workspaceDir = await _storage.resolveStoryWorkspaceDir(story.id);
    final sessionsDir = await _storage.resolveStorySessionsDir(story.id);
    File? resumeFile;
    final prevSessionPath = existing?.forgeSessionFile;
    if (prevSessionPath != null && prevSessionPath.trim().isNotEmpty) {
      final candidate = File(prevSessionPath);
      if (await candidate.exists()) {
        resumeFile = candidate;
      }
    }

    final textSettings = await _textAgentStore.readSettings();
    final systemPrompt = buildSystemPrompt(
      story: story,
      cardId: req.cardId,
      cardTitle: req.title,
    );

    TextStoryBoardCard? committedCard;
    String? resolvedSessionFile = resumeFile?.path;
    final workspaceId = 'scene_forge_${story.id}_${req.cardId}';

    final client = await _sessionStarter(
      providerId: providerId,
      modelId: model.modelId,
      workspaceId: workspaceId,
      chatId: 'forge_${req.cardId}',
      workspace: workspaceDir,
      data: _textAgentStore.root,
      sessionDirectory: sessionsDir,
      sessionFile: resumeFile,
      sessionName: 'Forge: ${req.title}',
      maxRequestsPerRun: 6,
      reasoningEffort: model.supportsReasoningEffort ? 'medium' : null,
      permissionMode: textSettings.permissionMode,
      cacheWarming: textSettings.cacheWarming,
      nextSuggestion: false,
      agentProfile: 'scene_forge',
      executeDomainTool: (name, params, toolCancel) async {
        cancellation.check();
        return executeForgeTool(
          toolName: name,
          params: params,
          storyId: story.id,
          cardId: req.cardId,
          defaultTitle: req.title,
          defaultPinned: req.pinned,
          readStory: _readStory,
          upsertBoardCard: _upsertBoardCard,
          forgeSessionFile: resolvedSessionFile,
          onCommitted: (card) => committedCard = card,
        );
      },
      domainToolNames: const [],
      extraToolNames: const [],
      executeExtraTool: (_, _, _) async => const {'ok': false},
      nodeExecutable: _runtimePaths.node,
      hostScript: _runtimePaths.host,
      systemPrompt: systemPrompt,
      extensionPaths: const [],
      packages: const {},
      prompts: const {},
      skills: const {},
      mcp: const {'mcpServers': {}, 'builtinEnabled': false},
    );

    final initSession = (client.initialState['sessionFile'] as String?)?.trim();
    if (initSession != null && initSession.isNotEmpty) {
      resolvedSessionFile = initSession;
    }

    final cancelSub = Stream.periodic(const Duration(milliseconds: 250))
        .listen((_) {
          if (cancellation.isCancelled) {
            unawaited(client.abort().catchError((Object _) {}));
          }
        });

    try {
      final promptBuf = StringBuffer();
      if (req.isEdit && existing != null) {
        promptBuf
          ..writeln(
            'Refine the existing interactive scene card "${existing.title}" (id="${existing.id}").',
          )
          ..writeln('Requested changes:\n${req.briefOrInstruction}')
          ..writeln()
          ..writeln('Current state JSON: ${jsonEncode(existing.sceneState)}')
          ..writeln(
            'First call forge_read_scene if needed, then publish the updated scene via forge_commit_scene.',
          );
      } else {
        promptBuf
          ..writeln(
            'Build a new interactive offline HTML/Canvas/SVG scene card titled "${req.title}" (id="${req.cardId}").',
          )
          ..writeln('Creative brief:\n${req.briefOrInstruction}')
          ..writeln();
        if (req.initialState.isNotEmpty) {
          promptBuf.writeln(
            'Initial state JSON to support and render: ${jsonEncode(req.initialState)}',
          );
        }
        promptBuf.writeln(
          'Implement clean visual craftsmanship, wire window.storyHost (onState, setState, sendAction, onTheme, onGenerating, onPause), and publish via forge_commit_scene.',
        );
      }

      final response = await client.prompt(promptBuf.toString());
      final finalSession =
          (response['sessionFile'] as String?)?.trim() ?? resolvedSessionFile;
      if (finalSession != null &&
          finalSession.isNotEmpty &&
          committedCard != null &&
          committedCard!.forgeSessionFile != finalSession) {
        committedCard = committedCard!.copyWith(forgeSessionFile: finalSession);
        _upsertBoardCard(story.id, committedCard!);
      }

      final result = committedCard;
      if (result == null) {
        throw const NaiAgentToolError(
          'forge_not_committed',
          'Scene Forge subagent finished without calling forge_commit_scene.',
        );
      }

      return {
        'ok': true,
        'action': req.isEdit ? 'edit_scene' : 'build_scene',
        'id': result.id,
        'title': result.title,
        'summary': result.summary,
        'state': result.sceneState,
        'state_schema': result.stateSchema,
        'actions_emitted': result.actionsEmitted,
        'hint':
            'Use story_board(action="patch_state", id="${result.id}", state={...}) on future turns to update live state in ~20 tokens.',
      };
    } finally {
      await cancelSub.cancel();
      await client.close();
    }
  }
}

/// 全局组件工匠子代理服务 Provider。
final textSceneForgeServiceProvider = Provider<TextSceneForgeService>((ref) {
  var alive = true;
  ref.onDispose(() => alive = false);
  return TextSceneForgeService(
    storage: ref.read(textStudioStorageServiceProvider),
    textAgentStore: ref.read(textAgentWorkspaceStoreProvider),
    runtimePaths: ref.read(naiAgentRuntimePathsProvider),
    sessionStarter: ref.read(naiAgentSessionStarterProvider),
    readStory: (id) => ref
        .read(textStudioControllerProvider)
        .stories
        .where((s) => s.id == id)
        .firstOrNull,
    resolveForgeModel: (story) => ref
        .read(textStudioControllerProvider.notifier)
        .resolveSceneForgeModelOption(story),
    upsertBoardCard: (storyId, card) => ref
        .read(textStudioControllerProvider.notifier)
        .upsertBoardCard(card, storyId: storyId),
    isAlive: () => alive,
  );
});
