import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import 'text_scene_forge_service.dart';

typedef SceneForgeExecutor =
    Future<Map<String, dynamic>> Function(
      SceneForgeRequest request,
      NaiAgentCancellation cancellation,
    );

typedef BoardAgentExecutor =
    Future<Map<String, dynamic>> Function({
      required String storyId,
      required String message,
      required NaiAgentCancellation cancellation,
    });

/// 第三方 Pi `story_gm` 引擎直连工具执行器（`board_agent` 极简双代理沟通 + 严格单故事隔离的 `lorebook_manage`），
/// 同时兼容右侧常规文本 Agent 协同的 `story_board` 完整操作（含 `reorder` / `position` / `after_id`）。
class TextStoryGmTools {
  TextStoryGmTools({
    required this.storyId,
    required TextStory? Function(String storyId) readStory,
    required List<TextLorebookEntry> Function() readLorebooks,
    required void Function(
      String storyId,
      TextStoryBoardCard card, {
      String? position,
      String? afterId,
    })
    upsertBoardCard,
    required bool Function(String storyId, String cardId) removeBoardCard,
    void Function(String storyId, List<String> orderedIds)? reorderBoardCards,
    required TextLorebookEntry Function({
      required String name,
      required List<String> keys,
      required String content,
      String? storyId,
      bool enabled,
    })
    addLorebook,
    required void Function(TextLorebookEntry updated) updateLorebook,
    required void Function(String id) deleteLorebook,
    BoardAgentExecutor? delegateBoard,
    SceneForgeExecutor? forgeScene,
    bool Function()? isAlive,
  }) : _readStory = readStory,
       _readLorebooks = readLorebooks,
       _upsertBoardCard = upsertBoardCard,
       _removeBoardCard = removeBoardCard,
       _reorderBoardCards = reorderBoardCards,
       _addLorebook = addLorebook,
       _updateLorebook = updateLorebook,
       _deleteLorebook = deleteLorebook,
       _delegateBoard = delegateBoard,
       _forgeScene = forgeScene,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;

  final String storyId;
  final TextStory? Function(String storyId) _readStory;
  final List<TextLorebookEntry> Function() _readLorebooks;
  final void Function(
    String storyId,
    TextStoryBoardCard card, {
    String? position,
    String? afterId,
  })
  _upsertBoardCard;
  final bool Function(String storyId, String cardId) _removeBoardCard;
  final void Function(String storyId, List<String> orderedIds)?
  _reorderBoardCards;
  final TextLorebookEntry Function({
    required String name,
    required List<String> keys,
    required String content,
    String? storyId,
    bool enabled,
  })
  _addLorebook;
  final void Function(TextLorebookEntry updated) _updateLorebook;
  final void Function(String id) _deleteLorebook;
  final BoardAgentExecutor? _delegateBoard;
  final SceneForgeExecutor? _forgeScene;
  final bool Function()? _isAlive;

  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    cancellation.check();
    if (_isAlive != null && !_isAlive()) {
      throw const NaiAgentToolError('closed', 'Story GM host is closed');
    }
    final story = _readStory(storyId);
    if (story == null) {
      throw const NaiAgentToolError(
        'story_not_found',
        'Active story no longer exists.',
      );
    }
    return switch (name) {
      'board_agent' => _handleBoardAgent(story, params, cancellation),
      'story_board' => _handleStoryBoard(story, params, cancellation),
      'lorebook_manage' => Future.value(_handleLorebookManage(story, params)),
      _ => throw NaiAgentToolError(
        'unknown_tool',
        'Unknown story_gm tool: $name',
      ),
    };
  }

  Future<Map<String, dynamic>> _handleBoardAgent(
    TextStory story,
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    final delegate = _delegateBoard;
    if (delegate == null) {
      throw const NaiAgentToolError(
        'unavailable',
        'Board & Scene Craft subagent is not configured in this runtime.',
      );
    }
    final msg = (params['message'] as String? ?? '').trim();
    if (msg.isEmpty) {
      throw const NaiAgentToolError(
        'invalid_args',
        'board_agent requires a non-empty message.',
      );
    }
    final result = await delegate(
      storyId: story.id,
      message: msg,
      cancellation: cancellation,
    );
    return naiAgentTextResult(result);
  }

  /// 紧凑序列化卡片：列表与常规写入回执绝不回吐原始 HTML/SVG 源码，防止污染主线上下文。
  Map<String, dynamic> _serializeCard(
    TextStoryBoardCard card, {
    bool includeVisualSource = false,
  }) => {
    'id': card.id,
    'title': card.title,
    'kind': card.kind.name,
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
      if (includeVisualSource) 'svg': card.svg,
    },
    if (card.kind == TextStoryBoardCardKind.scene) ...{
      'summary': card.summary,
      'state': card.sceneState,
      if (card.stateSchema.isNotEmpty) 'state_schema': card.stateSchema,
      if (card.actionsEmitted.isNotEmpty) 'actions_emitted': card.actionsEmitted,
      if (includeVisualSource) 'html': card.html,
    },
    'pinned': card.pinToContext,
    'updated_at': card.updatedAt.toIso8601String(),
  };

  Future<Map<String, dynamic>> _handleStoryBoard(
    TextStory story,
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    final action = (params['action'] as String? ?? '').trim();
    switch (action) {
      case 'list':
        return naiAgentTextResult({
          'ok': true,
          'story_id': story.id,
          'count': story.boardCards.length,
          'cards': story.boardCards.map(_serializeCard).toList(),
        });

      case 'get':
        final id = (params['id'] as String? ?? '').trim();
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_board get requires id.',
          );
        }
        final found = story.boardCards.where((c) => c.id == id).firstOrNull;
        if (found == null) {
          throw NaiAgentToolError(
            'not_found',
            'Board card "$id" not found.',
          );
        }
        return naiAgentTextResult({
          'ok': true,
          'action': 'get',
          'card': _serializeCard(found, includeVisualSource: true),
        });

      case 'patch_state':
        final id = (params['id'] as String? ?? '').trim();
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_board patch_state requires id.',
          );
        }
        final existing = story.boardCards.where((c) => c.id == id).firstOrNull;
        if (existing == null) {
          throw NaiAgentToolError(
            'not_found',
            'Board card "$id" not found.',
          );
        }
        if (!existing.isScene) {
          throw NaiAgentToolError(
            'invalid_args',
            'Board card "$id" is kind="${existing.kind.name}", not "scene". Use set_card instead.',
          );
        }
        final rawPatch = params['state'];
        if (rawPatch is! Map || rawPatch.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_board patch_state requires a non-empty state object.',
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
        _upsertBoardCard(story.id, updated);
        return naiAgentTextResult({
          'ok': true,
          'action': 'patch_state',
          'id': updated.id,
          'state': updated.sceneState,
        });

      case 'build_scene':
      case 'edit_scene':
        final isEdit = action == 'edit_scene';
        final forge = _forgeScene;
        if (forge == null) {
          throw const NaiAgentToolError(
            'unavailable',
            'Scene Forge subagent is not configured in this runtime.',
          );
        }
        final rawId = (params['id'] as String? ?? '').trim();
        final rawTitle = (params['title'] as String? ?? '').trim();
        final id = rawId.isNotEmpty ? rawId : _slugifyCardId(rawTitle);
        if (id.isEmpty) {
          throw NaiAgentToolError(
            'invalid_args',
            'story_board $action requires id or title.',
          );
        }
        final existing = story.boardCards.where((c) => c.id == id).firstOrNull;
        final title = rawTitle.isNotEmpty ? rawTitle : (existing?.title ?? id);
        final briefOrInstr =
            ((isEdit ? params['instruction'] : params['brief']) ??
                    params['brief'] ??
                    params['instruction'] ??
                    params['content'] ??
                    '')
                .toString()
                .trim();
        if (briefOrInstr.isEmpty) {
          throw NaiAgentToolError(
            'invalid_args',
            'story_board $action requires ${isEdit ? "instruction" : "brief"}.',
          );
        }
        final rawInit = params['initial_state'] ?? params['state'];
        final initialState = rawInit is Map
            ? Map<String, dynamic>.from(rawInit)
            : const <String, dynamic>{};
        final pinned = params.containsKey('pinned')
            ? params['pinned'] != false
            : (existing?.pinToContext ?? true);

        final contract = await forge(
          SceneForgeRequest(
            storyId: story.id,
            cardId: id,
            title: title,
            isEdit: isEdit,
            briefOrInstruction: briefOrInstr,
            initialState: initialState,
            pinned: pinned,
          ),
          cancellation,
        );
        return naiAgentTextResult(contract);

      case 'set_card':
        final rawId = (params['id'] as String? ?? '').trim();
        final rawTitle = (params['title'] as String? ?? '').trim();
        final id = rawId.isNotEmpty ? rawId : _slugifyCardId(rawTitle);
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_board set_card requires id or title.',
          );
        }
        final existing = story.boardCards.where((c) => c.id == id).firstOrNull;
        final title = rawTitle.isNotEmpty ? rawTitle : (existing?.title ?? id);
        final rawKind = (params['kind'] as String? ?? '').trim();
        final kind = rawKind.isNotEmpty
            ? TextStoryBoardCardKind.fromName(rawKind)
            : _inferCardKind(params, existing?.kind);

        if (kind == TextStoryBoardCardKind.scene) {
          throw const NaiAgentToolError(
            'use_build_scene',
            'Do not pass raw scene HTML via set_card. Delegate interactive scenes to story_board(action="build_scene" or "edit_scene") to keep main story context clean.',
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
            final rawTags = params['tags'] ?? params['items'];
            if (rawTags is List) {
              items = List.unmodifiable(
                rawTags
                    .map(
                      (e) =>
                          e is Map ? (e['text'] ?? '').toString() : e.toString(),
                    )
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty),
              );
            }
            text = '';
            entries = const {};
            checked = const [];
            meters = const [];
            svg = '';
          case TextStoryBoardCardKind.kv:
            final rawEntries = params['entries'];
            if (rawEntries is List) {
              final next = <String, String>{};
              for (final item in rawEntries) {
                if (item is Map) {
                  final k = (item['key'] ?? '').toString().trim();
                  final v = (item['value'] ?? '').toString().trim();
                  if (k.isNotEmpty) next[k] = v;
                }
              }
              entries = Map.unmodifiable(next);
            } else if (rawEntries is Map) {
              final next = <String, String>{};
              rawEntries.forEach((k, v) {
                final key = k.toString().trim();
                if (key.isNotEmpty) next[key] = (v ?? '').toString().trim();
              });
              entries = Map.unmodifiable(next);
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
              final rawChecked = params['checked'] is List
                  ? params['checked'] as List
                  : null;
              for (var i = 0; i < rawItems.length; i++) {
                final item = rawItems[i];
                if (item is Map) {
                  final label = (item['text'] ?? '').toString().trim();
                  if (label.isEmpty) continue;
                  nextItems.add(label);
                  nextChecked.add(item['done'] == true);
                } else {
                  final label = item.toString().trim();
                  if (label.isEmpty) continue;
                  nextItems.add(label);
                  nextChecked.add(
                    rawChecked != null &&
                        i < rawChecked.length &&
                        rawChecked[i] == true,
                  );
                }
              }
              items = List.unmodifiable(nextItems);
              checked = List.unmodifiable(nextChecked);
            }
            text = '';
            entries = const {};
            meters = const [];
            svg = '';
          case TextStoryBoardCardKind.meters:
            final rawMeters = params['meters'];
            if (rawMeters is List) {
              final nextMeters = <TextStoryBoardMeter>[];
              for (final item in rawMeters.whereType<Map>()) {
                final m = TextStoryBoardMeter.fromJson(
                  Map<String, dynamic>.from(item),
                );
                if (m.label.isNotEmpty && m.max > 0) {
                  nextMeters.add(m);
                }
              }
              meters = List.unmodifiable(nextMeters);
            }
            text = '';
            items = const [];
            entries = const {};
            checked = const [];
            svg = '';
          case TextStoryBoardCardKind.svg:
            final rawSvg = (params['svg'] ?? params['content'])?.toString();
            if (rawSvg != null) {
              final sanitized = SceneHtmlSanitizer.sanitizeBoardSvg(rawSvg);
              if (sanitized == null) {
                throw const NaiAgentToolError(
                  'invalid_svg',
                  'Invalid or oversized SVG markup (must contain <svg>...</svg> and be <= 32KB).',
                );
              }
              svg = sanitized;
            }
            final nextSummary = (params['summary'] as String?)?.trim();
            if (nextSummary != null && nextSummary.isNotEmpty) {
              summary = nextSummary;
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
            : (params.containsKey('pin_to_context')
                  ? params['pin_to_context'] != false
                  : (existing?.pinToContext ?? true));

        final card = TextStoryBoardCard(
          id: id,
          title: title,
          kind: kind,
          text: text,
          items: items,
          entries: entries,
          checked: checked,
          meters: meters,
          svg: svg,
          summary: summary,
          collapsed: existing?.collapsed ?? false,
          pinToContext: pinned,
          updatedAt: DateTime.now(),
        );
        _upsertBoardCard(
          story.id,
          card,
          position: (params['position'] as String?)?.trim(),
          afterId: (params['after_id'] as String?)?.trim(),
        );
        return naiAgentTextResult({
          'ok': true,
          'action': 'set_card',
          'card': _serializeCard(card),
        });

      case 'reorder':
        final rawIds = params['card_ids'];
        if (rawIds is! List || rawIds.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_board reorder requires non-empty card_ids.',
          );
        }
        final ordered = rawIds
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        _reorderBoardCards?.call(story.id, ordered);
        final refreshed = _readStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'action': 'reorder',
          'order': [
            for (final c in refreshed?.boardCards ?? const <TextStoryBoardCard>[])
              c.id,
          ],
        });

      case 'remove_card':
        final id = (params['id'] as String? ?? '').trim();
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_board remove_card requires id.',
          );
        }
        final removed = _removeBoardCard(story.id, id);
        return naiAgentTextResult({
          'ok': true,
          'action': 'remove_card',
          'id': id,
          'removed': removed,
        });

      default:
        throw NaiAgentToolError(
          'invalid_args',
          'Unsupported story_board action: $action',
        );
    }
  }

  Map<String, dynamic> _serializeLorebook(TextLorebookEntry e) => {
    'id': e.id,
    'name': e.name,
    'keys': e.keys,
    'content': e.content,
    'enabled': e.enabled,
    'category': e.category,
    'trigger_mode': e.triggerMode.name,
    if (e.secondaryKeys.isNotEmpty) 'secondary_keys': e.secondaryKeys,
    if (e.secondaryKeys.isNotEmpty) 'selective_logic': e.selectiveLogic.name,
    if (e.caseSensitive) 'case_sensitive': true,
    if (e.matchWholeWords) 'match_whole_words': true,
    if (e.useRegex) 'use_regex': true,
    if (e.iconName != null && e.iconName!.isNotEmpty) 'icon': e.iconName,
    'priority': e.priority,
    if (e.sticky > 0) 'sticky': e.sticky,
    if (e.cooldown > 0) 'cooldown': e.cooldown,
    if (e.delay > 0) 'delay': e.delay,
    if (e.excludeRecursion) 'exclude_recursion': true,
    if (e.preventRecursion) 'prevent_recursion': true,
    if (e.delayUntilRecursion) 'delay_until_recursion': true,
    if (e.highlightInProse != null) 'highlight_in_prose': e.highlightInProse,
    'scope': e.storyId != null
        ? 'story'
        : (e.groupId != null ? 'shared_group' : 'unassigned'),
    if (e.storyId != null) 'story_id': e.storyId,
    if (e.groupId != null) 'group_id': e.groupId,
    'estimated_tokens': e.estimatedTokens,
  };

  TextLorebookEntry _applyAdvancedLoreParams(
    TextLorebookEntry base,
    Map<String, dynamic> params,
  ) => base.copyWith(
    category: params.containsKey('category')
        ? LorebookCategories.normalize(params['category'] as String?)
        : null,
    iconName: params.containsKey('icon')
        ? ((params['icon'] as String?)?.trim().isNotEmpty == true
              ? (params['icon'] as String).trim()
              : null)
        : null,
    clearIconName:
        params.containsKey('icon') &&
        ((params['icon'] as String?)?.trim().isEmpty ?? true),
    triggerMode: params.containsKey('trigger_mode')
        ? LorebookTriggerMode.fromName(params['trigger_mode'] as String?)
        : null,
    secondaryKeys: params.containsKey('secondary_keys')
        ? List.unmodifiable(
            ((params['secondary_keys'] as List?) ?? const [])
                .map((e) => e.toString().trim())
                .where((e) => e.isNotEmpty),
          )
        : null,
    selectiveLogic: params.containsKey('selective_logic')
        ? LorebookSelectiveLogic.fromName(params['selective_logic'])
        : null,
    caseSensitive: params['case_sensitive'] as bool?,
    matchWholeWords: params['match_whole_words'] as bool?,
    useRegex: params['use_regex'] as bool?,
    priority: (params['priority'] as num?)?.toInt(),
    sticky: (params['sticky'] as num?)?.toInt().clamp(0, 99),
    cooldown: (params['cooldown'] as num?)?.toInt().clamp(0, 99),
    delay: (params['delay'] as num?)?.toInt().clamp(0, 999),
    excludeRecursion: params['exclude_recursion'] as bool?,
    preventRecursion: params['prevent_recursion'] as bool?,
    delayUntilRecursion: params['delay_until_recursion'] as bool?,
    highlightInProse: params['highlight_in_prose'] as bool?,
    clearHighlightInProse:
        params.containsKey('highlight_in_prose') &&
        params['highlight_in_prose'] == null,
  );

  Map<String, dynamic> _handleLorebookManage(
    TextStory story,
    Map<String, dynamic> params,
  ) {
    final action = (params['action'] as String? ?? '').trim();
    final visible = _readLorebooks()
        .where((e) => e.appliesToStory(story))
        .toList();

    switch (action) {
      case 'list':
        final q = (params['query'] as String? ?? '').trim().toLowerCase();
        final filtered = q.isEmpty
            ? visible
            : visible.where((e) {
                return e.name.toLowerCase().contains(q) ||
                    e.keys.any((k) => k.toLowerCase().contains(q)) ||
                    e.content.toLowerCase().contains(q);
              }).toList();
        return naiAgentTextResult({
          'ok': true,
          'story_id': story.id,
          'categories': story.lorebookCategories,
          'count': filtered.length,
          'entries': filtered.map(_serializeLorebook).toList(),
        });

      case 'get':
        final id = (params['id'] as String? ?? '').trim();
        final found = visible.where((e) => e.id == id).firstOrNull;
        if (found == null) {
          throw const NaiAgentToolError(
            'not_found',
            'Lorebook entry not found in this story scope.',
          );
        }
        return naiAgentTextResult({
          'ok': true,
          'entry': _serializeLorebook(found),
        });

      case 'upsert':
        final rawId = (params['id'] as String? ?? '').trim();
        final existing = rawId.isNotEmpty
            ? _readLorebooks().where((e) => e.id == rawId).firstOrNull
            : null;
        if (existing != null && existing.storyId != story.id) {
          throw const NaiAgentToolError(
            'forbidden_scope',
            'story_gm may only modify lorebook entries exclusive to the active story.',
          );
        }
        final rawName = (params['name'] as String? ?? '').trim();
        final rawContent = (params['content'] as String? ?? '').trim();
        final rawKeys = params['keys'];
        final parsedKeys = rawKeys is List
            ? rawKeys
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList()
            : null;
        final enabled = params['enabled'] as bool?;

        if (existing != null) {
          final updated = _applyAdvancedLoreParams(
            existing.copyWith(
              name: rawName.isNotEmpty ? rawName : existing.name,
              keys: parsedKeys != null
                  ? List.unmodifiable(parsedKeys)
                  : existing.keys,
              content: rawContent.isNotEmpty ? rawContent : existing.content,
              enabled: enabled ?? existing.enabled,
            ),
            params,
          );
          _updateLorebook(updated);
          return naiAgentTextResult({
            'ok': true,
            'action': 'updated',
            'entry': _serializeLorebook(updated),
          });
        }

        if (rawName.isEmpty || rawContent.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'lorebook_manage upsert requires name and content when creating an entry.',
          );
        }
        final created = _addLorebook(
          name: rawName,
          keys: parsedKeys ?? [rawName],
          content: rawContent,
          storyId: story.id,
          enabled: enabled ?? true,
        );
        final patched = _applyAdvancedLoreParams(created, params);
        if (patched != created) {
          _updateLorebook(patched);
        }
        return naiAgentTextResult({
          'ok': true,
          'action': 'created',
          'entry': _serializeLorebook(patched),
        });

      case 'delete':
        final id = (params['id'] as String? ?? '').trim();
        final existing = _readLorebooks().where((e) => e.id == id).firstOrNull;
        if (existing == null) {
          throw const NaiAgentToolError(
            'not_found',
            'Lorebook entry not found.',
          );
        }
        if (existing.storyId != story.id) {
          throw const NaiAgentToolError(
            'forbidden_scope',
            'story_gm may only delete lorebook entries exclusive to the active story.',
          );
        }
        _deleteLorebook(existing.id);
        return naiAgentTextResult({
          'ok': true,
          'action': 'deleted',
          'id': existing.id,
        });

      default:
        throw NaiAgentToolError(
          'invalid_args',
          'Unsupported lorebook_manage action: $action',
        );
    }
  }

  static TextStoryBoardCardKind _inferCardKind(
    Map<String, dynamic> params,
    TextStoryBoardCardKind? fallback,
  ) {
    if (params.containsKey('meters')) return TextStoryBoardCardKind.meters;
    if (params.containsKey('svg')) return TextStoryBoardCardKind.svg;
    if (params.containsKey('entries')) return TextStoryBoardCardKind.kv;
    if (params.containsKey('tags')) return TextStoryBoardCardKind.tags;
    if (params.containsKey('items')) return TextStoryBoardCardKind.list;
    if (params.containsKey('content') || params.containsKey('text')) {
      return TextStoryBoardCardKind.text;
    }
    return fallback ?? TextStoryBoardCardKind.text;
  }

  static String _slugifyCardId(String title) {
    final cleaned = title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^a-z0-9_\-\u4e00-\u9fff]'), '');
    if (cleaned.length > 48) return cleaned.substring(0, 48);
    return cleaned;
  }
}
