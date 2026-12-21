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

/// 委托给组件工匠子代理（Scene Forge / Board Subagent）的单卡锻造请求（供右侧常规文本 Agent 复用）。
class SceneForgeRequest {
  const SceneForgeRequest._(
    this.cardId,
    this.title,
    this.isEdit,
    this.initialState,
    this.pinned,
  );

  factory SceneForgeRequest.fromParams(
    Map<String, dynamic> params,
    TextStory story,
  ) {
    final id = (params['id'] as String).trim();
    if (id.isEmpty) {
      throw const NaiAgentToolError('invalid_args', 'Scene id is required.');
    }
    final edit = params['action'] == 'edit';
    final existing = story.boardCards
        .where((card) => card.id == id)
        .firstOrNull;
    if (edit && existing?.isScene != true) {
      throw NaiAgentToolError(
        'not_found',
        'No interactive scene "$id" to edit.',
      );
    }
    if (!edit && existing != null) {
      throw NaiAgentToolError(
        'already_exists',
        'Board card "$id" already exists.',
      );
    }
    final name = (params['title'] as String? ?? '').trim();
    return SceneForgeRequest._(
      id,
      name.isEmpty ? existing?.title ?? id : name,
      edit,
      (params['initial_state'] as Map?)?.cast<String, dynamic>() ??
          existing?.sceneState ??
          const {},
      params['pinned'] as bool? ?? existing?.pinToContext ?? true,
    );
  }

  final String cardId;
  final String title;
  final bool isEdit;
  final Map<String, dynamic> initialState;
  final bool pinned;

  String prompt(String message) =>
      '${isEdit ? "Edit" : "Create"} interactive offline scene "$title" (id="$cardId").\n'
      '$message\nState: ${jsonEncode(initialState)}\n'
      'Use board_get_card if needed. Wire window.storyHost and publish via board_commit_scene for "$cardId".';

  Map<String, dynamic> receipt(TextStoryBoardCard? committed) {
    if (committed == null || committed.id != cardId) {
      throw NaiAgentToolError(
        'forge_not_committed',
        'No scene was committed for "$cardId".',
      );
    }
    return {..._sceneReceipt(committed), 'action': isEdit ? 'edit' : 'create'};
  }
}

Map<String, dynamic> _sceneReceipt(TextStoryBoardCard card) => {
  'ok': true,
  'id': card.id,
  'title': card.title,
  'summary': card.summary,
  'state': card.sceneState,
  'state_schema': card.stateSchema,
  'actions_emitted': card.actionsEmitted,
};

/// 故事专属「面板与组件子代理（Board & Scene Craft Subagent）」服务：
/// - 每部第三方故事持久化 1 个独立隔离的 Pi `board_agent` 会话（`<story>/sessions/board_agent*.jsonl`，开启自动压缩），
///   彻底独立于主线叙事历史与常规文本 Agent 历史；
/// - 主代理（`story_gm`）只通过极简 `board_agent(message)` 沟通，本服务全权执行卡片增删改、排序、SVG 消毒与离线沙盒微场景锻造，
///   仅向主代理返回精炼回执（零原始 HTML/SVG/繁琐字段污染主线）；
/// - 右侧文本 Agent 侧栏点手绘定制「工匠」图标时，直接挂载**同一个故事专属会话**进行 1 对 1 人工精修，
///   用户调完的画风、组件与顺序天然保留到后续主代理沟通中。
class TextSceneForgeService {
  TextSceneForgeService({
    required TextStudioStorageService storage,
    required AgentWorkspaceStore textAgentStore,
    required NaiAgentRuntimePaths runtimePaths,
    required NaiAgentSessionStarter sessionStarter,
    required TextStory? Function(String storyId) readStory,
    required TextModelOption Function(TextStory story) resolveForgeModel,
    required void Function(
      String storyId,
      TextStoryBoardCard card, {
      String? position,
      String? afterId,
    })
    upsertBoardCard,
    required bool Function(String storyId, String cardId) removeBoardCard,
    required void Function(String storyId, List<String> orderedIds)
    reorderBoardCards,
    required void Function(String storyId, String sessionFile)
    setBoardAgentSessionFile,
    bool Function()? isAlive,
  }) : _storage = storage,
       _textAgentStore = textAgentStore,
       _runtimePaths = runtimePaths,
       _sessionStarter = sessionStarter,
       _readStory = readStory,
       _resolveForgeModel = resolveForgeModel,
       _upsertBoardCard = upsertBoardCard,
       _removeBoardCard = removeBoardCard,
       _reorderBoardCards = reorderBoardCards,
       _setBoardAgentSessionFile = setBoardAgentSessionFile,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;

  final TextStudioStorageService _storage;
  final AgentWorkspaceStore _textAgentStore;
  final NaiAgentRuntimePaths _runtimePaths;
  final NaiAgentSessionStarter _sessionStarter;
  final TextStory? Function(String storyId) _readStory;
  final TextModelOption Function(TextStory story) _resolveForgeModel;
  final void Function(
    String storyId,
    TextStoryBoardCard card, {
    String? position,
    String? afterId,
  })
  _upsertBoardCard;
  final bool Function(String storyId, String cardId) _removeBoardCard;
  final void Function(String storyId, List<String> orderedIds)
  _reorderBoardCards;
  final void Function(String storyId, String sessionFile)
  _setBoardAgentSessionFile;
  final bool Function() _isAlive;

  final StreamController<String> _sessionUpdates =
      StreamController<String>.broadcast();
  final Map<String, Future<void>> _storyLocks = {};

  /// 主代理或后台写完本故事 `board_agent` 会话 `.jsonl` 后发出的广播（载荷为 `storyId`），
  /// 供右侧工匠侧栏即时热重载历史记录与真实上下文占用。
  Stream<String> get sessionUpdates => _sessionUpdates.stream;

  /// 按 `storyId` 串行化对该故事唯一 `board_agent` `.jsonl` 的读写，防止主代理与侧栏并发写入冲突。
  Future<T> runExclusive<T>(String storyId, Future<T> Function() action) {
    final prev = _storyLocks[storyId] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = prev.catchError((Object _) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    _storyLocks[storyId] = next.whenComplete(() {
      if (identical(_storyLocks[storyId], next)) {
        _storyLocks.remove(storyId);
      }
    });
    return completer.future;
  }

  void dispose() {
    if (!_sessionUpdates.isClosed) {
      unawaited(_sessionUpdates.close());
    }
  }

  /// 构建故事专属组件子代理（`board_agent`）的系统提示词。
  static String buildBoardAgentSystemPrompt({
    required TextStory story,
    String? focusedCardId,
    String? focusedCardTitle,
  }) {
    final memorySnippet = story.memory.trim().length > 800
        ? '${story.memory.trim().substring(0, 800)}…'
        : story.memory.trim();
    return '''
You design and maintain the Dynamic Story Board for "${story.title}". Keep the GM focused on narration. Use the story’s language for titles and the user's language in chat. Respect requested styling.

Story Context:
- Mode: ${story.mode == TextStoryMode.adventure ? 'Interactive Text Adventure' : 'Fiction Story'}
${memorySnippet.isNotEmpty ? '- Background Notes:\n$memorySnippet\n' : ''}${focusedCardId != null ? '- Current UI Focus Card: id="$focusedCardId"${focusedCardTitle != null ? ' ("$focusedCardTitle")' : ''}\n' : ''}
Use only cards that serve this story. Inspect unfamiliar boards with board_list and fetch source with board_get_card before revising. Preserve manual ordering and existing IDs. Place new status cards above secondary references. Use readable titles, optional pixel icons, tone, title_border and title_fill.
Use native cards for data, SVG with summary for custom art, and board_commit_scene for interactive scenes. Prefer board_patch_state for live changes. Fix validation errors before reporting success. Use board tools for cards, read/write/edit/bash for workspace files and codemode for batches.

Scenes must be self-contained and offline. No external resources, network calls, frames, browser storage or popups. Fit both 310×215 docked and 740×460 popout viewports at 100% width and height without scrolling. Resize canvas with ResizeObserver and devicePixelRatio.
Use theme variables in scenes and SVG such as var(--ink). Available variables include --bg, --panel, --raised, --control, --hover, --border, --strong, --ink, --muted, --faint, --accent, --ok, --warn, --err, --evo and --dark.
window.storyHost provides getState(), onState(fn) for patches, setState(patch) for local UI, sendAction(text, mode) for a story turn and fillInput(text, mode) for drafts. Modes are 'do' and 'say'. Honor isGenerating, onGenerating(fn), isPaused, onPause(fn) and onTheme(({dark, vars}) => ...).
For the GM, briefly report confirmed changes, available actions and relevant state keys. In direct chat, collaborate with the user.
''';
  }

  /// 兼容旧接口名称。
  static String buildSystemPrompt({
    required TextStory story,
    required String cardId,
    required String cardTitle,
  }) => buildBoardAgentSystemPrompt(
    story: story,
    focusedCardId: cardId,
    focusedCardTitle: cardTitle,
  );

  static Map<String, dynamic> _serializeCardCompact(
    TextStoryBoardCard card, {
    bool includeSource = false,
  }) => {
    'id': card.id,
    'title': card.title,
    'kind': card.kind.name,
    if (card.icon.isNotEmpty) 'icon': card.icon,
    if (card.tone.isNotEmpty) 'tone': card.tone,
    if (card.titleBorder) 'title_border': true,
    if (card.titleFill) 'title_fill': true,
    if (card.kind == TextStoryBoardCardKind.text) 'content': card.text,
    if (card.kind == TextStoryBoardCardKind.tags) 'tags': card.items,
    if (card.kind == TextStoryBoardCardKind.kv)
      'entries': [
        for (final e in card.entries.entries) {'key': e.key, 'value': e.value},
      ],
    if (card.kind == TextStoryBoardCardKind.list)
      'items': [
        for (var i = 0; i < card.items.length; i++)
          {
            'text': card.items[i],
            'done': i < card.checked.length && card.checked[i],
          },
      ],
    if (card.kind == TextStoryBoardCardKind.meters)
      'meters': [for (final m in card.meters) m.toJson()],
    if (card.kind == TextStoryBoardCardKind.svg) ...{
      'summary': card.summary,
      if (includeSource) 'svg': card.svg,
    },
    if (card.kind == TextStoryBoardCardKind.scene) ...{
      'summary': card.summary,
      'state': card.sceneState,
      if (card.stateSchema.isNotEmpty) 'state_schema': card.stateSchema,
      if (card.actionsEmitted.isNotEmpty)
        'actions_emitted': card.actionsEmitted,
      'rollback_available': card.canRollbackScene,
      if (includeSource) 'html': card.html,
    },
    'pinned': card.pinToContext,
  };

  /// 执行 `board_agent` 的全部 7 项直连工具（同步委托与右侧侧栏一对一工匠模式完全共用）。
  static Map<String, dynamic> executeBoardAgentTool({
    required String toolName,
    required Map<String, dynamic> params,
    required String storyId,
    required TextStory? Function(String storyId) readStory,
    required void Function(
      String storyId,
      TextStoryBoardCard card, {
      String? position,
      String? afterId,
    })
    upsertBoardCard,
    required bool Function(String storyId, String cardId) removeBoardCard,
    required void Function(String storyId, List<String> orderedIds)
    reorderBoardCards,
    String? boardSessionFile,
    SceneForgeRequest? scene,
  }) {
    final story = readStory(storyId);
    if (story == null) {
      throw const NaiAgentToolError(
        'story_not_found',
        'Target story no longer exists.',
      );
    }

    switch (toolName) {
      case 'board_list':
        final proseBlocks = story.blocks
            .where((b) => !b.source.isOoc && b.activeText.trim().isNotEmpty)
            .toList();
        final recent = proseBlocks.length > 4
            ? proseBlocks.sublist(proseBlocks.length - 4)
            : proseBlocks;
        return naiAgentTextResult({
          'ok': true,
          'story_id': story.id,
          'story_title': story.title,
          'count': story.boardCards.length,
          'cards': [
            for (var i = 0; i < story.boardCards.length; i++)
              {'index': i, ..._serializeCardCompact(story.boardCards[i])},
          ],
          'recent_story_excerpt': recent
              .map((b) => b.activeText.trim())
              .join('\n\n'),
        });

      case 'board_get_card':
        final id = (params['id'] as String? ?? '').trim();
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'board_get_card requires id.',
          );
        }
        final found = story.boardCards.where((c) => c.id == id).firstOrNull;
        if (found == null) {
          throw NaiAgentToolError('not_found', 'Board card "$id" not found.');
        }
        return naiAgentTextResult({
          'ok': true,
          'card': _serializeCardCompact(found, includeSource: true),
        });

      case 'board_set_card':
        final id = (params['id'] as String? ?? '').trim();
        final title = (params['title'] as String? ?? '').trim();
        if (id.isEmpty || title.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'board_set_card requires non-empty id and title.',
          );
        }
        final existing = story.boardCards.where((c) => c.id == id).firstOrNull;
        final kind = TextStoryBoardCardKind.fromName(
          (params['kind'] as String? ?? '').trim(),
        );
        if (kind == TextStoryBoardCardKind.scene) {
          throw const NaiAgentToolError(
            'use_commit_scene',
            'Use board_commit_scene to create or update interactive scene cards.',
          );
        }

        var text = existing?.text ?? '';
        var items = existing?.items ?? const <String>[];
        var entries = existing?.entries ?? const <String, String>{};
        var checked = existing?.checked ?? const <bool>[];
        var meters = existing?.meters ?? const <TextStoryBoardMeter>[];
        var svg = existing?.svg ?? '';
        var summary = existing?.summary ?? '';

        switch (kind) {
          case TextStoryBoardCardKind.text:
            final nextText = (params['content'] ?? params['text'])?.toString();
            if (nextText != null) text = nextText.trim();
            items = const [];
            entries = const {};
            checked = const [];
            meters = const [];
            svg = '';
          case TextStoryBoardCardKind.tags:
            final rawTags = params['tags'];
            if (rawTags is List) {
              items = rawTags
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
            }
            text = '';
            entries = const {};
            checked = const [];
            meters = const [];
            svg = '';
          case TextStoryBoardCardKind.kv:
            final rawEntries = params['entries'];
            if (rawEntries is List) {
              final nextMap = <String, String>{};
              for (final row in rawEntries) {
                if (row is Map) {
                  final k = (row['key'] ?? '').toString().trim();
                  final v = (row['value'] ?? '').toString().trim();
                  if (k.isNotEmpty) nextMap[k] = v;
                }
              }
              entries = nextMap;
            }
            text = '';
            items = const [];
            checked = const [];
            meters = const [];
            svg = '';
          case TextStoryBoardCardKind.list:
            final rawItems = params['items'];
            if (rawItems is List) {
              final nextItems = <String>[];
              final nextChecked = <bool>[];
              for (final row in rawItems) {
                if (row is Map) {
                  final t = (row['text'] ?? '').toString().trim();
                  if (t.isEmpty) continue;
                  nextItems.add(t);
                  nextChecked.add(row['done'] == true);
                } else if (row != null) {
                  final t = row.toString().trim();
                  if (t.isEmpty) continue;
                  nextItems.add(t);
                  nextChecked.add(false);
                }
              }
              items = nextItems;
              checked = nextChecked;
            }
            text = '';
            entries = const {};
            meters = const [];
            svg = '';
          case TextStoryBoardCardKind.meters:
            final rawMeters = params['meters'];
            if (rawMeters is List) {
              final nextMeters = <TextStoryBoardMeter>[];
              for (final row in rawMeters) {
                if (row is Map) {
                  final m = TextStoryBoardMeter.fromJson(
                    Map<String, dynamic>.from(row),
                  );
                  if (m.label.isNotEmpty) nextMeters.add(m);
                }
              }
              meters = nextMeters;
            }
            text = '';
            items = const [];
            entries = const {};
            checked = const [];
            svg = '';
          case TextStoryBoardCardKind.svg:
            final rawSvg = (params['svg'] as String? ?? '').trim();
            if (rawSvg.isNotEmpty) {
              final sanitized = SceneHtmlSanitizer.sanitizeBoardSvg(rawSvg);
              if (sanitized == null) {
                throw const NaiAgentToolError(
                  'invalid_svg',
                  'SVG markup failed sanitization (must be valid <= 32KB <svg> without script/foreignObject).',
                );
              }
              svg = sanitized;
            } else if (svg.isEmpty) {
              throw const NaiAgentToolError(
                'invalid_args',
                'board_set_card(kind="svg") requires non-empty svg.',
              );
            }
            final rawSummary = (params['summary'] as String?)?.trim();
            if (rawSummary != null && rawSummary.isNotEmpty) {
              summary = rawSummary;
            } else if (summary.isEmpty) {
              summary = title;
            }
            text = '';
            items = const [];
            entries = const {};
            checked = const [];
            meters = const [];
          case TextStoryBoardCardKind.scene:
            break;
        }

        final pinned = params.containsKey('pinned')
            ? params['pinned'] != false
            : (existing?.pinToContext ?? true);
        final nextIcon = params.containsKey('icon')
            ? (params['icon']?.toString() ?? '').trim()
            : (existing?.icon ?? '');
        final nextTone = params.containsKey('tone')
            ? (params['tone']?.toString() ?? '').trim()
            : (existing?.tone ?? '');
        final nextBorder =
            params.containsKey('title_border') ||
                params.containsKey('titleBorder')
            ? (params['title_border'] == true || params['titleBorder'] == true)
            : (existing?.titleBorder ?? false);
        final nextFill =
            params.containsKey('title_fill') || params.containsKey('titleFill')
            ? (params['title_fill'] == true || params['titleFill'] == true)
            : (existing?.titleFill ?? false);
        final card = TextStoryBoardCard(
          id: id,
          title: title,
          kind: kind,
          text: text,
          items: List.unmodifiable(items),
          entries: Map.unmodifiable(entries),
          checked: List.unmodifiable(checked),
          meters: List.unmodifiable(meters),
          svg: svg,
          summary: summary,
          icon: nextIcon,
          tone: nextTone,
          titleBorder: nextBorder,
          titleFill: nextFill,
          collapsed: existing?.collapsed ?? false,
          pinToContext: pinned,
          updatedAt: DateTime.now(),
        );
        upsertBoardCard(
          story.id,
          card,
          position: (params['position'] as String?)?.trim(),
          afterId: (params['after_id'] as String?)?.trim(),
        );
        return naiAgentTextResult({
          'ok': true,
          'card': _serializeCardCompact(card),
        });

      case 'board_patch_state':
        final id = (params['id'] as String? ?? '').trim();
        final rawPatch = params['state'];
        if (id.isEmpty || rawPatch is! Map || rawPatch.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'board_patch_state requires id and non-empty state object.',
          );
        }
        final existing = story.boardCards.where((c) => c.id == id).firstOrNull;
        if (existing == null || !existing.isScene) {
          throw NaiAgentToolError(
            'not_found',
            'Interactive scene card "$id" not found.',
          );
        }
        final merged = Map<String, dynamic>.from(existing.sceneState)
          ..addAll(Map<String, dynamic>.from(rawPatch));
        final nextSummary = (params['summary'] as String?)?.trim();
        final updated = existing.copyWith(
          sceneState: Map.unmodifiable(merged),
          summary: (nextSummary != null && nextSummary.isNotEmpty)
              ? nextSummary
              : existing.summary,
          updatedAt: DateTime.now(),
        );
        upsertBoardCard(story.id, updated);
        return naiAgentTextResult({
          'ok': true,
          'id': updated.id,
          'state': updated.sceneState,
        });

      case 'board_commit_scene':
        final id = (params['id'] as String? ?? '').trim();
        final rawTitle = (params['title'] as String? ?? '').trim();
        final rawHtml = (params['html'] as String? ?? '').trim();
        final rawSummary = (params['summary'] as String? ?? '').trim();
        if (id.isEmpty || rawTitle.isEmpty || rawSummary.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'board_commit_scene requires non-empty id, title, and summary.',
          );
        }
        if (scene != null && scene.cardId != id) {
          throw NaiAgentToolError(
            'invalid_args',
            'Commit only the requested scene "${scene.cardId}".',
          );
        }
        final validation = SceneHtmlSanitizer.validateSceneHtml(rawHtml);
        if (!validation.ok) {
          throw NaiAgentToolError(
            'scene_validation_failed',
            'Scene HTML failed static security/syntax validation. Fix all issues and call board_commit_scene again:\n- ${validation.errors.join('\n- ')}',
            {'errors': validation.errors},
          );
        }
        final existing = story.boardCards.where((c) => c.id == id).firstOrNull;
        final rawState = params['state'] ?? scene?.initialState;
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
        final prevHtml =
            (existing != null &&
                existing.html.trim().isNotEmpty &&
                existing.html.trim() != validation.sanitizedHtml)
            ? existing.html
            : (existing?.previousHtml ?? '');
        final pinned =
            scene?.pinned ??
            params['pinned'] as bool? ??
            existing?.pinToContext ??
            true;
        final nextIcon = params.containsKey('icon')
            ? (params['icon']?.toString() ?? '').trim()
            : (existing?.icon ?? '');
        final nextTone = params.containsKey('tone')
            ? (params['tone']?.toString() ?? '').trim()
            : (existing?.tone ?? '');
        final nextBorder =
            params.containsKey('title_border') ||
                params.containsKey('titleBorder')
            ? (params['title_border'] == true || params['titleBorder'] == true)
            : (existing?.titleBorder ?? false);
        final nextFill =
            params.containsKey('title_fill') || params.containsKey('titleFill')
            ? (params['title_fill'] == true || params['titleFill'] == true)
            : (existing?.titleFill ?? false);
        final committed = TextStoryBoardCard(
          id: id,
          title: rawTitle,
          kind: TextStoryBoardCardKind.scene,
          html: validation.sanitizedHtml,
          previousHtml: prevHtml,
          summary: rawSummary,
          sceneState: Map.unmodifiable(nextState),
          stateSchema: Map.unmodifiable(nextSchema),
          actionsEmitted: List.unmodifiable(nextActions),
          forgeSessionFile:
              (boardSessionFile != null && boardSessionFile.trim().isNotEmpty)
              ? boardSessionFile.trim()
              : existing?.forgeSessionFile,
          icon: nextIcon,
          tone: nextTone,
          titleBorder: nextBorder,
          titleFill: nextFill,
          collapsed: existing?.collapsed ?? false,
          pinToContext: pinned,
          updatedAt: DateTime.now(),
        );
        upsertBoardCard(
          story.id,
          committed,
          position: (params['position'] as String?)?.trim(),
          afterId: (params['after_id'] as String?)?.trim(),
        );
        return naiAgentTextResult({
          ..._sceneReceipt(committed),
          'card': _serializeCardCompact(committed),
          'html_bytes': utf8.encode(committed.html).length,
        });

      case 'board_reorder':
        final rawIds = params['card_ids'];
        if (rawIds is! List || rawIds.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'board_reorder requires a non-empty card_ids list.',
          );
        }
        final orderedIds = rawIds
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        reorderBoardCards(story.id, orderedIds);
        final updatedStory = readStory(storyId);
        return naiAgentTextResult({
          'ok': true,
          'order': [
            for (final c
                in updatedStory?.boardCards ?? const <TextStoryBoardCard>[])
              c.id,
          ],
        });

      case 'board_remove_card':
        final id = (params['id'] as String? ?? '').trim();
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'board_remove_card requires id.',
          );
        }
        final removed = removeBoardCard(story.id, id);
        return naiAgentTextResult({'ok': true, 'id': id, 'removed': removed});

      default:
        throw NaiAgentToolError(
          'unknown_tool',
          'Unknown board_agent tool: $toolName',
        );
    }
  }

  /// 主代理 `story_gm` 通过 `board_agent(message)` 与本故事专属组件子代理双向沟通：
  /// 续传/新建 `<story>/sessions/` 下的独立持久化 `board_agent` 会话，执行全部面板与组件操作，
  /// 仅向主代理返回精炼回复与最新面板摘要（零 HTML/SVG 源码污染主线）。
  Future<Map<String, dynamic>> delegateBoardMessage({
    required String storyId,
    required String message,
    required NaiAgentCancellation cancellation,
    SceneForgeRequest? scene,
  }) => runExclusive(storyId, () async {
    cancellation.check();
    if (!_isAlive()) {
      throw const NaiAgentToolError('closed', 'Board Agent service is closed.');
    }
    final story = _readStory(storyId);
    if (story == null) {
      throw const NaiAgentToolError(
        'story_not_found',
        'Target story no longer exists.',
      );
    }
    final model = _resolveForgeModel(story);
    final providerId = model.providerId;
    if (model.isOfficialNai || providerId == null || providerId.isEmpty) {
      throw const NaiAgentToolError(
        'missing_model',
        'Board & Scene Craft subagent requires a configured third-party model.',
      );
    }

    await _runtimePaths.check();
    final workspaceDir = await _storage.resolveStoryWorkspaceDir(story.id);
    final sessionsDir = await _storage.resolveStorySessionsDir(story.id);
    File? resumeFile;
    final prevPath = story.boardAgentSessionFile?.trim() ?? '';
    if (prevPath.isNotEmpty) {
      final candidate = File(prevPath);
      if (await candidate.exists()) {
        resumeFile = candidate;
      }
    }

    final textSettings = await _textAgentStore.readSettings();
    final systemPrompt = buildBoardAgentSystemPrompt(
      story: story,
      focusedCardId: scene?.cardId,
      focusedCardTitle: scene?.title,
    );

    String? resolvedSessionFile = resumeFile?.path;
    TextStoryBoardCard? committed;
    final changedIds = <String>{};
    final workspaceId = 'board_agent_${story.id}';

    final client = await _sessionStarter(
      providerId: providerId,
      modelId: model.modelId,
      workspaceId: workspaceId,
      chatId: 'board_${story.id}',
      workspace: workspaceDir,
      data: _textAgentStore.root,
      sessionDirectory: sessionsDir,
      sessionFile: resumeFile,
      sessionName: 'Board: ${story.title}',
      maxRequestsPerRun: 8,
      reasoningEffort: model.supportsReasoningEffort ? 'medium' : null,
      permissionMode: textSettings.permissionMode,
      cacheWarming: textSettings.cacheWarming,
      nextSuggestion: false,
      autoCompactionEnabled: true,
      agentProfile: 'board_agent',
      executeDomainTool: (name, params, toolCancel) async {
        cancellation.check();
        return executeBoardAgentTool(
          toolName: name,
          params: params,
          storyId: story.id,
          readStory: _readStory,
          upsertBoardCard: (sid, card, {position, afterId}) {
            _upsertBoardCard(sid, card, position: position, afterId: afterId);
            if (name == 'board_commit_scene') committed = card;
            changedIds.add(card.id);
          },
          removeBoardCard: (sid, cid) {
            final ok = _removeBoardCard(sid, cid);
            if (ok) changedIds.add(cid);
            return ok;
          },
          reorderBoardCards: (sid, ids) {
            changedIds.addAll(ids);
            _reorderBoardCards(sid, ids);
          },
          boardSessionFile: resolvedSessionFile,
          scene: scene,
        );
      },
      domainToolNames: const [],
      extraToolNames: const [],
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
      if (story.boardAgentSessionFile != initSession) {
        _setBoardAgentSessionFile(story.id, initSession);
      }
    }

    final cancelSub = Stream.periodic(const Duration(milliseconds: 250)).listen(
      (_) {
          if (cancellation.isCancelled) {
            unawaited(client.abort().catchError((Object _) {}));
          }
      },
    );

    var wroteSession = false;
    try {
      final response = await client.prompt(scene?.prompt(message) ?? message);
      wroteSession = true;
      final finalSession =
          (response['sessionFile'] as String?)?.trim() ?? resolvedSessionFile;
      if (finalSession != null &&
          finalSession.isNotEmpty &&
          _readStory(story.id)?.boardAgentSessionFile != finalSession) {
        _setBoardAgentSessionFile(story.id, finalSession);
      }

      final assistantErr = response['lastAssistantError'];
      if (assistantErr is Map && assistantErr['errorMessage'] is String) {
        final errMsg = (assistantErr['errorMessage'] as String).trim();
        if (errMsg.isNotEmpty) {
          throw NaiAgentToolError('board_agent_error', errMsg);
        }
      }

      if (scene != null) return scene.receipt(committed);
      final reply = _extractLastAssistantText(response);
      final updatedStory = _readStory(story.id);
      // 8.7 精简回执：只返回子代理回复、变更卡片 ID 与面板总数，避免每轮全量重复快照膨胀主线上下文
      return {
        'ok': true,
        'reply': reply.isEmpty ? 'Board updated.' : reply,
        if (changedIds.isNotEmpty) 'changed_ids': changedIds.toList(),
        'board_count': updatedStory?.boardCards.length ?? 0,
      };
    } finally {
      await cancelSub.cancel();
      await client.close();
      if (wroteSession && !_sessionUpdates.isClosed) {
        _sessionUpdates.add(story.id);
      }
    }
  });

  static String _extractLastAssistantText(Map<String, dynamic> response) {
    final candidates = <dynamic>[
      ...(response['messages'] as List? ?? const []),
      ...(response['historyMessages'] as List? ?? const []),
    ];
    for (var i = candidates.length - 1; i >= 0; i--) {
      final msg = candidates[i];
      if (msg is! Map || msg['role'] != 'assistant') continue;
      final content = msg['content'];
      if (content is String && content.trim().isNotEmpty) {
        return content.trim();
      }
      if (content is List) {
        final buf = StringBuffer();
        for (final part in content) {
          if (part is Map && part['type'] == 'text' && part['text'] is String) {
            buf.write(part['text']);
          }
        }
        final text = buf.toString().trim();
        if (text.isNotEmpty) return text;
      }
    }
    return '';
  }
}

/// 全局故事专属面板与组件子代理服务 Provider。
final textSceneForgeServiceProvider = Provider<TextSceneForgeService>(
  createSceneForgeService,
);

TextSceneForgeService createSceneForgeService(Ref ref) {
  var alive = true;
  final service = TextSceneForgeService(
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
    upsertBoardCard: (storyId, card, {position, afterId}) => ref
        .read(textStudioControllerProvider.notifier)
        .upsertBoardCard(
          card,
          storyId: storyId,
          position: position,
          afterId: afterId,
        ),
    removeBoardCard: (storyId, cardId) => ref
        .read(textStudioControllerProvider.notifier)
        .removeBoardCard(cardId, storyId: storyId),
    reorderBoardCards: (storyId, orderedIds) => ref
        .read(textStudioControllerProvider.notifier)
        .reorderBoardCards(orderedIds, storyId: storyId),
    setBoardAgentSessionFile: (storyId, sessionFile) => ref
        .read(textStudioControllerProvider.notifier)
        .setBoardAgentSessionFile(storyId, sessionFile),
    isAlive: () => alive,
  );
  ref.onDispose(() {
    alive = false;
    service.dispose();
  });
  return service;
}
