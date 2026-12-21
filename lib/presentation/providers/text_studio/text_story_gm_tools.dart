import 'dart:math' as math;

import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import 'text_scene_forge_service.dart';

typedef BoardAgentExecutor =
    Future<Map<String, dynamic>> Function({
      required String storyId,
      required String message,
      required NaiAgentCancellation cancellation,
      SceneForgeRequest? scene,
    });

/// 第三方 Pi `story_gm` 引擎直连工具执行器（`board_agent` 极简双代理沟通 + 严格单故事隔离的 `lorebook_manage`），
/// 同时兼容右侧常规文本 Agent 协同的 `story_board` 完整操作（含 `reorder` / `position` / `after_id`）。
class TextStoryGmTools {
  TextStoryGmTools({
    required this.storyId,
    this.panelTurnActive,
    this.semanticRecall,
    this.proposePicture,
    this.proposeEnding,
    this.gameAction,
    this.proposeGame,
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
    TextScheduledEvent Function(String storyId, TextScheduledEvent event)?
    upsertScheduledEvent,
    int Function(String storyId, {String? eventId})? cancelScheduledEvent,
    void Function(String storyId, TextPendingRollCheck check)?
    setPendingRollCheck,
    void Function(String storyId, TextRollCheckResult result)?
    recordAutoRollResult,
    TextActionDeck Function(String storyId, TextActionDeck deck)?
    updateActionDeck,
    TextStoryStageState Function(
      String storyId, {
      String? subtitle,
      TextStoryStageState? stageState,
      TextStagePulseFx? pulseFx,
      String? pulseTone,
      List<TextAdventureSuggestion>? choices,
      List<TextSoundAmbLayer>? ambLayers,
      bool clearAmb,
      TextSoundBgmState? bgm,
      bool clearBgm,
    })?
    updateStage,
    List<TextStageBackdropAsset> Function(TextStory story)? resolveBackdrops,
    math.Random? random,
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
       _upsertScheduledEvent = upsertScheduledEvent,
       _cancelScheduledEvent = cancelScheduledEvent,
       _setPendingRollCheck = setPendingRollCheck,
       _recordAutoRollResult = recordAutoRollResult,
       _updateActionDeck = updateActionDeck,
       _updateStage = updateStage,
       _resolveBackdrops = resolveBackdrops,
       _random = random,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;

  final String storyId;
  final bool Function(String, String)? proposePicture;
  final bool Function(String, String)? proposeEnding;
  final bool Function(String, String)? proposeGame;
  final Map<String, dynamic> Function(String id, String? command, int quantity)?
  gameAction;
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
  final TextScheduledEvent Function(String storyId, TextScheduledEvent event)?
  _upsertScheduledEvent;
  final int Function(String storyId, {String? eventId})? _cancelScheduledEvent;
  final void Function(String storyId, TextPendingRollCheck check)?
  _setPendingRollCheck;
  final void Function(String storyId, TextRollCheckResult result)?
  _recordAutoRollResult;
  final TextActionDeck Function(String storyId, TextActionDeck deck)?
  _updateActionDeck;
  final TextStoryStageState Function(
    String storyId, {
    String? subtitle,
    TextStoryStageState? stageState,
    TextStagePulseFx? pulseFx,
    String? pulseTone,
    List<TextAdventureSuggestion>? choices,
    List<TextSoundAmbLayer>? ambLayers,
    bool clearAmb,
    TextSoundBgmState? bgm,
    bool clearBgm,
  })?
  _updateStage;
  final List<TextStageBackdropAsset> Function(TextStory story)?
  _resolveBackdrops;
  final math.Random? _random;
  final bool Function()? _isAlive;
  final Future<List<int>> Function(String, List<String>, Future<void>)?
  semanticRecall;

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
    if (name == 'story_stage' &&
        params['recall'] is String &&
        params.length == 1 &&
        semanticRecall != null) {
      final query = (params['recall'] as String).trim();
      if (query.length < 2) {
        throw const NaiAgentToolError('invalid_args', 'A phrase is required');
      }
      final exact = story.rpSearch(query);
      final candidates = <RpMap>[];
      if (exact.length < 3) {
        for (final b in story.blocks.reversed) {
          if (b.source.isOoc || b.activeText.trim().isEmpty) continue;
          if (candidates.length >= 96) break;
          candidates.add({
            'edge': TextWorldline.key(b),
            'text': String.fromCharCodes(b.activeText.runes.take(560)),
          });
        }
      }
      final ranked = candidates.isEmpty
          ? <int>[]
          : await semanticRecall!(query, [
              for (final c in candidates) c['text'] as String,
            ], cancellation.whenCancelled);
      cancellation.check();
      if (!identical(_readStory(storyId)?.timeline, story.timeline) ||
          _isAlive?.call() == false) {
        throw const NaiAgentToolError('target_changed', 'Story changed.');
      }
      return naiAgentTextResult({
        'history': exact,
        'related': [for (final i in ranked) candidates[i]],
        'memory': story.rp.recall(query),
      });
    }
    return switch (name) {
      'board_agent' => _handleBoardAgent(story, params, cancellation),
      'story_board' => Future.value(_handleStoryBoard(story, params)),
      'lorebook_manage' => Future.value(_handleLorebookManage(story, params)),
      'schedule_event' => Future.value(_handleScheduleEvent(story, params)),
      'roll_check' => Future.value(_handleRollCheck(story, params)),
      'deck_manage' => Future.value(_handleDeckManage(story, params)),
      'story_stage' => Future.value(_handleStoryStage(story, params)),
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
    final target = params['scene'] as Map<String, dynamic>?;
    final result = await delegate(
      storyId: story.id,
      scene: target == null
          ? null
          : SceneForgeRequest.fromParams(target, story),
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
      if (includeVisualSource) 'svg': card.svg,
    },
    if (card.kind == TextStoryBoardCardKind.scene) ...{
      'summary': card.summary,
      'state': card.sceneState,
      if (card.stateSchema.isNotEmpty) 'state_schema': card.stateSchema,
      if (card.actionsEmitted.isNotEmpty)
        'actions_emitted': card.actionsEmitted,
      if (includeVisualSource) 'html': card.html,
    },
    'pinned': card.pinToContext,
    'updated_at': card.updatedAt.toIso8601String(),
  };

  Map<String, dynamic> _handleStoryBoard(
    TextStory story,
    Map<String, dynamic> params,
  ) {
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
          throw NaiAgentToolError('not_found', 'Board card "$id" not found.');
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
          throw NaiAgentToolError('not_found', 'Board card "$id" not found.');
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
            'use_board_agent',
            'Use board_agent with message and scene {id, action: "create" or "edit"} for interactive scenes.',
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
                      (e) => e is Map
                          ? (e['text'] ?? '').toString()
                          : e.toString(),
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
          items: items,
          entries: entries,
          checked: checked,
          meters: meters,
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
            for (final c
                in refreshed?.boardCards ?? const <TextStoryBoardCard>[])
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

  Map<String, dynamic> _handleScheduleEvent(
    TextStory story,
    Map<String, dynamic> params,
  ) {
    final action = (params['action'] as String? ?? '').trim().toLowerCase();
    Map<String, dynamic> serializeEvent(TextScheduledEvent e) => {
      'id': e.id,
      'kind': e.kind.name,
      'delay_seconds': e.delaySeconds,
      'remaining_seconds': double.parse(e.remainingSeconds.toStringAsFixed(1)),
      if (e.label.isNotEmpty) 'label': e.label,
      if (e.tag.isNotEmpty) 'tag': e.tag,
      'icon': e.effectiveIcon,
      'tone': e.effectiveTone,
      'fx': e.fx.name,
      if (e.sfx.isNotEmpty) 'sfx': e.sfx,
      if (e.sfx.isNotEmpty && e.sfxFilter != TextAudioFilter.none)
        'sfx_filter': e.sfxFilter.name,
      if (e.sfx.isNotEmpty && e.sfxPan.abs() > 0.01) 'sfx_pan': e.sfxPan,
      'cancel_on_user_input': e.cancelOnUserInput,
      if (e.paused) 'paused': true,
      'prompt': e.prompt,
    };

    switch (action) {
      case 'list':
        return naiAgentTextResult({
          'ok': true,
          'proactive_enabled': story.proactiveEnabled,
          'burst_count': story.proactiveBurstCount,
          'max_burst': TextStory.maxProactiveBurstCount,
          'events': story.scheduledEvents.map(serializeEvent).toList(),
        });

      case 'cancel':
        final cancelFn = _cancelScheduledEvent;
        if (cancelFn == null) {
          throw const NaiAgentToolError(
            'unavailable',
            'Proactive event scheduler is not configured in this runtime.',
          );
        }
        final rawId = (params['id'] as String? ?? '').trim();
        final eventId = (rawId.isEmpty || rawId.toLowerCase() == 'all')
            ? null
            : rawId;
        final removed = cancelFn(story.id, eventId: eventId);
        return naiAgentTextResult({
          'ok': true,
          'action': 'cancelled',
          'removed_count': removed,
          if (eventId != null) 'id': eventId,
        });

      case 'set':
        final upsertFn = _upsertScheduledEvent;
        if (upsertFn == null) {
          throw const NaiAgentToolError(
            'unavailable',
            'Proactive event scheduler is not configured in this runtime.',
          );
        }
        if (!story.proactiveEnabled) {
          return naiAgentTextResult({
            'ok': false,
            'reason': 'disabled',
            'message':
                'Proactive world events are disabled by the player for this story.',
          });
        }
        if (story.proactiveBurstLimitReached) {
          return naiAgentTextResult({
            'ok': false,
            'reason': 'burst_limit_reached',
            'burst_count': story.proactiveBurstCount,
            'max_burst': TextStory.maxProactiveBurstCount,
            'message':
                'Reached the consecutive unanswered proactive turn limit (${TextStory.maxProactiveBurstCount}). Wait for the player to respond before scheduling further events.',
          });
        }
        final prompt = (params['prompt'] as String? ?? '').trim();
        if (prompt.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'schedule_event set requires a non-empty prompt.',
          );
        }
        final rawKind = TextProactiveEventKind.fromName(
          params['kind'] as String?,
        );
        final kind = rawKind == TextProactiveEventKind.deadline
            ? TextProactiveEventKind.deadline
            : TextProactiveEventKind.event;
        final delay = ((params['delay_seconds'] as num?)?.toInt() ?? 20).clamp(
          TextScheduledEvent.minDelaySeconds,
          TextScheduledEvent.maxDelaySeconds,
        );
        final rawLabel = (params['label'] as String? ?? '').trim();
        final label = kind == TextProactiveEventKind.deadline
            ? (rawLabel.isNotEmpty
                  ? rawLabel
                  : (prompt.length <= 36
                        ? prompt
                        : '${prompt.substring(0, 35)}…'))
            : rawLabel;
        final rawId = (params['id'] as String? ?? '').trim();
        final id = rawId.isNotEmpty
            ? rawId
            : (kind == TextProactiveEventKind.deadline
                  ? 'deadline'
                  : 'ev_${DateTime.now().millisecondsSinceEpoch}');
        final rawSfx = (params['sfx'] as String? ?? '').trim();
        final resolvedSfx = rawSfx.isEmpty
            ? ''
            : (TextSoundscapeCatalog.resolveSfxId(rawSfx) ?? '');
        final sfxFilter = TextAudioFilter.fromName(
          params['sfx_filter'] as String?,
        );
        final sfxPan = ((params['sfx_pan'] as num?)?.toDouble() ?? 0.0).clamp(
          -1.0,
          1.0,
        );
        final event = TextScheduledEvent(
          id: id,
          kind: kind,
          delaySeconds: delay,
          remainingSeconds: delay.toDouble(),
          prompt: prompt,
          label: label,
          tag: TextProactiveVisuals.normalizeTag(params['tag'] as String?),
          icon: TextProactiveVisuals.normalizeIcon(
            params['icon'] as String?,
            kind: kind,
          ),
          tone: TextProactiveVisuals.normalizeTone(
            params['tone'] as String?,
            kind: kind,
          ),
          fx: TextProactiveFx.fromName(params['fx'] as String?),
          sfx: resolvedSfx,
          sfxFilter: sfxFilter,
          sfxPan: sfxPan,
          cancelOnUserInput: kind == TextProactiveEventKind.deadline
              ? true
              : params['cancel_on_user_input'] != false,
          createdAt: DateTime.now(),
        );
        final saved = upsertFn(story.id, event);
        return naiAgentTextResult({
          'ok': true,
          'action': 'scheduled',
          'event': serializeEvent(saved),
        });

      default:
        throw NaiAgentToolError(
          'invalid_args',
          'Unsupported schedule_event action: $action',
        );
    }
  }

  Map<String, dynamic> _handleRollCheck(
    TextStory story,
    Map<String, dynamic> params,
  ) {
    final expr = (params['expr'] as String? ?? '1d20').trim();
    if (expr.isEmpty) {
      throw const NaiAgentToolError(
        'invalid_args',
        'roll_check requires a non-empty dice expression (expr).',
      );
    }
    final rawLabel = (params['label'] as String? ?? '').trim();
    final label = rawLabel.isNotEmpty ? rawLabel : expr;
    final rawMode = (params['mode'] as String? ?? 'interactive')
        .trim()
        .toLowerCase();
    final isAuto = rawMode == 'auto';
    final parsedExpr = TextDiceEngine.parse(expr);
    final dc = (params['dc'] as num?)?.toInt();
    final partialDc = (params['partial_dc'] as num?)?.toInt();
    final rawCompare = (params['compare'] as String? ?? '').trim();
    final compare = rawCompare.isNotEmpty
        ? TextRollCompareMode.fromName(rawCompare)
        : (parsedExpr.isPool
              ? TextRollCompareMode.pool
              : (dc == null
                    ? TextRollCompareMode.raw
                    : TextRollCompareMode.gte));

    final modifiers = <TextDiceModifier>[];
    final rawMods = params['modifiers'];
    if (rawMods is List) {
      for (final m in rawMods) {
        if (m is! Map) continue;
        final mLabel = (m['label'] ?? '').toString().trim();
        final mVal = (m['value'] as num?)?.toInt() ?? 0;
        if (mLabel.isNotEmpty || mVal != 0) {
          modifiers.add(TextDiceModifier(label: mLabel, value: mVal));
        }
      }
    }

    final check = TextPendingRollCheck(
      id: 'roll_${DateTime.now().microsecondsSinceEpoch}',
      label: label,
      expr: expr,
      style: TextRollCheckStyle.fromName(params['style'] as String?),
      compare: compare,
      dc: dc,
      partialDc: partialDc,
      cocTiers: params['coc_tiers'] == true,
      critSuccess: (params['crit_success'] as num?)?.toInt(),
      critFail: (params['crit_fail'] as num?)?.toInt(),
      modifiers: List.unmodifiable(modifiers),
      icon: resolveTextPixelIconKey(
        params['icon'] as String?,
        fallback: 'dice',
      ),
      tone: _normalizeNarrativeTone(params['tone'] as String?),
      createdAt: DateTime.now(),
    );

    if (isAuto) {
      final hidden = params['hidden'] == true;
      final result = TextDiceEngine.evaluate(
        check,
        isAuto: true,
        hidden: hidden,
        random: _random,
      );
      _recordAutoRollResult?.call(story.id, result);
      return naiAgentTextResult({
        'ok': true,
        'mode': 'auto',
        'hidden': hidden,
        'result': result.toJson(),
        'summary': result.toModelSummary(),
      });
    }

    final setPending = _setPendingRollCheck;
    if (setPending == null) {
      throw const NaiAgentToolError(
        'unavailable',
        'Interactive roll_check is not configured in this runtime.',
      );
    }
    setPending(story.id, check);
    return naiAgentTextResult({
      'ok': true,
      'mode': 'interactive',
      'status': 'pending_player_roll',
      'check': check.toJson(),
      'estimated_win_probability': double.parse(
        check.estimatedWinProbability.toStringAsFixed(4),
      ),
      'instruction':
          'Finish your brief setup prose inviting the player to roll, then stop this turn and wait for <roll_result> before narrating the outcome.',
    });
  }

  Map<String, dynamic> _handleDeckManage(
    TextStory story,
    Map<String, dynamic> params,
  ) {
    final action = (params['action'] as String? ?? '').trim().toLowerCase();
    if (action == 'propose') {
      final brief = params['brief'];
      final accepted =
          brief is String && proposeGame?.call(story.id, brief) == true;
      return naiAgentTextResult({
        'status': accepted ? 'awaiting-player' : 'unavailable',
      });
    }
    if (action == 'commands' || action == 'perform') {
      final command = params['command'];
      final quantity = params['quantity'] ?? 1;
      if (action == 'perform' &&
          (command is! String ||
              command.isEmpty ||
              quantity is! int ||
              quantity <= 0)) {
        throw const NaiAgentToolError(
          'invalid_arguments',
          'Provide a command and a positive whole quantity.',
        );
      }
      return naiAgentTextResult(
        gameAction?.call(
              story.id,
              action == 'commands' ? null : command,
              action == 'commands' ? 1 : quantity,
            ) ??
            {'status': 'unavailable'},
      );
    }
    final current = story.actionDeck ?? const TextActionDeck();

    TextActionDeck saveDeck(TextActionDeck next) {
      final updater = _updateActionDeck;
      if (updater == null) {
        throw const NaiAgentToolError(
          'unavailable',
          'Player Action Deck is not configured in this runtime.',
        );
      }
      return updater(story.id, next);
    }

    switch (action) {
      case 'get':
        return naiAgentTextResult({
          'ok': true,
          'visible': current.isVisible,
          'deck': current.toJson(),
        });

      case 'configure':
        final hasWidth = params.containsKey('width');
        final rawWidth = (params['width'] as num?)?.toDouble();
        final hasMaxHeight = params.containsKey('max_height');
        final rawMaxHeight = (params['max_height'] as num?)?.toDouble();
        final hasCols = params.containsKey('columns');
        final rawCols = (params['columns'] as num?)?.toInt();

        final next = current.copyWith(
          title: params.containsKey('title')
              ? (params['title'] as String? ?? '').trim()
              : null,
          icon: params.containsKey('icon')
              ? resolveTextPixelIconKey(
                  params['icon'] as String?,
                  fallback: 'backpack',
                )
              : null,
          tone: params.containsKey('tone')
              ? _normalizeNarrativeTone(params['tone'] as String?)
              : null,
          size: params.containsKey('size')
              ? TextActionDeckSize.fromName(params['size'] as String?)
              : null,
          width: hasWidth && rawWidth != null && rawWidth > 0
              ? rawWidth
                    .clamp(
                      TextActionDeck.minCustomWidth,
                      TextActionDeck.maxCustomWidth,
                    )
                    .toDouble()
              : null,
          clearWidth: hasWidth && (rawWidth == null || rawWidth <= 0),
          maxHeight: hasMaxHeight && rawMaxHeight != null && rawMaxHeight > 0
              ? rawMaxHeight
                    .clamp(
                      TextActionDeck.minCustomMaxHeight,
                      TextActionDeck.maxCustomMaxHeight,
                    )
                    .toDouble()
              : null,
          clearMaxHeight:
              hasMaxHeight && (rawMaxHeight == null || rawMaxHeight <= 0),
          columns: hasCols && rawCols != null && rawCols > 0
              ? rawCols.clamp(1, 2)
              : null,
          clearColumns: hasCols && (rawCols == null || rawCols <= 0),
        );
        final saved = saveDeck(next);
        return naiAgentTextResult({
          'ok': true,
          'action': 'configured',
          'visible': saved.isVisible,
          'deck': saved.toJson(),
        });

      case 'upsert_tab':
        final rawTabTitle =
            (params['tab_title'] as String? ?? params['title'] as String? ?? '')
                .trim();
        final rawTabId = (params['tab_id'] as String? ?? '').trim();
        final tabId = rawTabId.isNotEmpty
            ? rawTabId
            : _slugifyCardId(rawTabTitle);
        if (tabId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'deck_manage upsert_tab requires tab_id or tab_title.',
          );
        }
        final existingIdx = current.tabs.indexWhere((t) => t.id == tabId);
        final existing = existingIdx >= 0 ? current.tabs[existingIdx] : null;
        final tabTitle = rawTabTitle.isNotEmpty
            ? rawTabTitle
            : (existing?.title ?? tabId);
        final hasCap = params.containsKey('capacity');
        final rawCap = (params['capacity'] as num?)?.toInt();
        final tabIconParam =
            (params['tab_icon'] as String? ?? params['icon'] as String?);
        final tabToneParam =
            (params['tab_tone'] as String? ?? params['tone'] as String?);
        final nextItems = params['items'] is List
            ? _parseActionItemsList(params['items'] as List)
            : (existing?.items ?? const <TextActionItem>[]);
        final updatedTab = TextActionTab(
          id: tabId,
          title: tabTitle,
          icon: tabIconParam != null && tabIconParam.trim().isNotEmpty
              ? resolveTextPixelIconKey(tabIconParam, fallback: 'backpack')
              : (existing?.icon ?? 'backpack'),
          tone: tabToneParam != null
              ? (tabToneParam.trim().isEmpty
                    ? ''
                    : _normalizeNarrativeTone(tabToneParam))
              : (existing?.tone ?? ''),
          capacity: hasCap
              ? (rawCap != null && rawCap > 0 ? rawCap : null)
              : existing?.capacity,
          items: List.unmodifiable(nextItems),
        );
        final tabs = [...current.tabs];
        if (existingIdx >= 0) {
          tabs[existingIdx] = updatedTab;
        } else {
          tabs.add(updatedTab);
        }
        final saved = saveDeck(current.copyWith(tabs: List.unmodifiable(tabs)));
        return naiAgentTextResult({
          'ok': true,
          'action': 'tab_upserted',
          'visible': saved.isVisible,
          'tab': updatedTab.toJson(),
          'used': updatedTab.items.length,
          if (updatedTab.capacity != null) 'capacity': updatedTab.capacity,
          'over_capacity': updatedTab.isOverCapacity,
          if (updatedTab.isOverCapacity) 'excess': updatedTab.overflowCount,
        });

      case 'replace_tab_items':
        final rawTabId = (params['tab_id'] as String? ?? '').trim();
        final tabId = rawTabId.isNotEmpty
            ? rawTabId
            : (current.tabs.length == 1 ? current.tabs.first.id : '');
        if (tabId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'deck_manage replace_tab_items requires tab_id.',
          );
        }
        final existingIdx = current.tabs.indexWhere((t) => t.id == tabId);
        final newItems = params['items'] is List
            ? _parseActionItemsList(params['items'] as List)
            : const <TextActionItem>[];
        final tabs = [...current.tabs];
        final TextActionTab updatedTab;
        if (existingIdx >= 0) {
          final existing = tabs[existingIdx];
          final rawTabTitle = (params['tab_title'] as String? ?? '').trim();
          final rawCap = (params['capacity'] as num?)?.toInt();
          updatedTab = existing.copyWith(
            title: rawTabTitle.isNotEmpty ? rawTabTitle : null,
            capacity:
                params.containsKey('capacity') && rawCap != null && rawCap > 0
                ? rawCap
                : null,
            clearCapacity:
                params.containsKey('capacity') &&
                (rawCap == null || rawCap <= 0),
            items: List.unmodifiable(newItems),
          );
          tabs[existingIdx] = updatedTab;
        } else {
          final rawTabTitle =
              (params['tab_title'] as String? ??
                      params['title'] as String? ??
                      '')
                  .trim();
          final rawCap = (params['capacity'] as num?)?.toInt();
          updatedTab = TextActionTab(
            id: tabId,
            title: rawTabTitle.isNotEmpty ? rawTabTitle : tabId,
            icon: resolveTextPixelIconKey(
              params['tab_icon'] as String?,
              fallback: 'backpack',
            ),
            tone: (params['tab_tone'] as String? ?? '').trim().isEmpty
                ? ''
                : _normalizeNarrativeTone(params['tab_tone'] as String?),
            capacity: rawCap != null && rawCap > 0 ? rawCap : null,
            items: List.unmodifiable(newItems),
          );
          tabs.add(updatedTab);
        }
        saveDeck(current.copyWith(tabs: List.unmodifiable(tabs)));
        return naiAgentTextResult({
          'ok': true,
          'action': 'tab_items_replaced',
          'tab_id': updatedTab.id,
          'count': updatedTab.items.length,
          if (updatedTab.capacity != null) 'capacity': updatedTab.capacity,
          'over_capacity': updatedTab.isOverCapacity,
          if (updatedTab.isOverCapacity) 'excess': updatedTab.overflowCount,
        });

      case 'remove_tab':
        final tabId = (params['tab_id'] as String? ?? '').trim();
        if (tabId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'deck_manage remove_tab requires tab_id.',
          );
        }
        final remaining = current.tabs
            .where((t) => t.id != tabId)
            .toList(growable: false);
        final removed = remaining.length != current.tabs.length;
        final saved = saveDeck(
          current.copyWith(tabs: List.unmodifiable(remaining)),
        );
        return naiAgentTextResult({
          'ok': true,
          'action': 'tab_removed',
          'tab_id': tabId,
          'removed': removed,
          'visible': saved.isVisible,
        });

      case 'upsert_item':
        final rawItem = params['item'] is Map
            ? Map<String, dynamic>.from(params['item'] as Map)
            : params;
        final rawTabId = (params['tab_id'] as String? ?? '').trim();
        final tabId = rawTabId.isNotEmpty
            ? rawTabId
            : (current.tabs.length == 1
                  ? current.tabs.first.id
                  : _slugifyCardId(
                      (params['tab_title'] as String? ?? current.title).trim(),
                    ));
        if (tabId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'deck_manage upsert_item requires tab_id (or an existing single tab).',
          );
        }
        final tabs = [...current.tabs];
        var tabIdx = tabs.indexWhere((t) => t.id == tabId);
        if (tabIdx < 0) {
          final fallbackTitle = (params['tab_title'] as String? ?? '').trim();
          final rawCap = (params['capacity'] as num?)?.toInt();
          tabs.add(
            TextActionTab(
              id: tabId,
              title: fallbackTitle.isNotEmpty
                  ? fallbackTitle
                  : (current.title.isNotEmpty ? current.title : tabId),
              icon: resolveTextPixelIconKey(
                params['tab_icon'] as String?,
                fallback: current.effectiveIcon,
              ),
              capacity: rawCap != null && rawCap > 0 ? rawCap : null,
            ),
          );
          tabIdx = tabs.length - 1;
        }
        final tab = tabs[tabIdx];
        final candidateId =
            (rawItem['id'] as String? ?? params['item_id'] as String? ?? '')
                .trim();
        final existingItemIdx = candidateId.isEmpty
            ? -1
            : tab.items.indexWhere((i) => i.id == candidateId);
        final parsedItem = _parseActionItem(
          rawItem,
          fallbackId: candidateId,
          existing: existingItemIdx >= 0 ? tab.items[existingItemIdx] : null,
        );
        if (parsedItem == null) {
          throw const NaiAgentToolError(
            'invalid_args',
            'deck_manage upsert_item requires item.name (and item.id or name).',
          );
        }
        final nextItems = [...tab.items];
        if (existingItemIdx >= 0) {
          nextItems[existingItemIdx] = parsedItem;
        } else {
          final byId = nextItems.indexWhere((i) => i.id == parsedItem.id);
          if (byId >= 0) {
            nextItems[byId] = parsedItem;
          } else {
            nextItems.add(parsedItem);
          }
        }
        final updatedTab = tab.copyWith(items: List.unmodifiable(nextItems));
        tabs[tabIdx] = updatedTab;
        saveDeck(current.copyWith(tabs: List.unmodifiable(tabs)));
        return naiAgentTextResult({
          'ok': true,
          'action': 'item_upserted',
          'tab_id': updatedTab.id,
          'item': parsedItem.toJson(),
          'used': updatedTab.items.length,
          if (updatedTab.capacity != null) 'capacity': updatedTab.capacity,
          'over_capacity': updatedTab.isOverCapacity,
          if (updatedTab.isOverCapacity) 'excess': updatedTab.overflowCount,
        });

      case 'remove_item':
        final itemId =
            (params['item_id'] as String? ??
                    params['id'] as String? ??
                    (params['item'] is Map
                        ? (params['item'] as Map)['id'] as String?
                        : null) ??
                    '')
                .trim();
        if (itemId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'deck_manage remove_item requires item_id.',
          );
        }
        final rawTabId = (params['tab_id'] as String? ?? '').trim();
        final tabs = [...current.tabs];
        String? foundTabId;
        var removed = false;
        for (var i = 0; i < tabs.length; i++) {
          final t = tabs[i];
          if (rawTabId.isNotEmpty && t.id != rawTabId) continue;
          final kept = t.items.where((it) => it.id != itemId).toList();
          if (kept.length != t.items.length) {
            tabs[i] = t.copyWith(items: List.unmodifiable(kept));
            foundTabId = t.id;
            removed = true;
            if (rawTabId.isNotEmpty) break;
          }
        }
        if (removed) {
          saveDeck(current.copyWith(tabs: List.unmodifiable(tabs)));
        }
        return naiAgentTextResult({
          'ok': true,
          'action': 'item_removed',
          if (foundTabId != null) 'tab_id': foundTabId,
          'item_id': itemId,
          'removed': removed,
        });

      default:
        throw NaiAgentToolError(
          'invalid_args',
          'Unsupported deck_manage action: $action',
        );
    }
  }

  static List<TextActionItem> _parseActionItemsList(List<dynamic> rawList) {
    final result = <TextActionItem>[];
    final seenIds = <String>{};
    for (final entry in rawList) {
      if (entry is! Map) continue;
      final parsed = _parseActionItem(Map<String, dynamic>.from(entry));
      if (parsed == null) continue;
      if (seenIds.add(parsed.id)) {
        result.add(parsed);
      }
    }
    return result;
  }

  static TextActionItem? _parseActionItem(
    Map<String, dynamic> raw, {
    String fallbackId = '',
    TextActionItem? existing,
  }) {
    final name = (raw['name'] as String? ?? existing?.name ?? '').trim();
    if (name.isEmpty) return null;
    final rawId = (raw['id'] as String? ?? fallbackId).trim();
    final id = rawId.isNotEmpty
        ? rawId
        : (existing?.id.isNotEmpty == true
              ? existing!.id
              : _slugifyCardId(name));
    if (id.isEmpty) return null;
    return TextActionItem(
      id: id,
      name: name,
      hint: raw.containsKey('hint')
          ? (raw['hint'] as String? ?? '').trim()
          : (existing?.hint ?? ''),
      icon: raw.containsKey('icon')
          ? resolveTextPixelIconKey(
              raw['icon'] as String?,
              fallback: existing?.icon ?? 'spark',
            )
          : (existing?.icon ?? 'spark'),
      tone: raw.containsKey('tone')
          ? _normalizeNarrativeTone(raw['tone'] as String?)
          : (existing?.tone ?? 'accent'),
      meta: raw.containsKey('meta')
          ? (raw['meta'] as String? ?? '').trim()
          : (existing?.meta ?? ''),
      verb: raw.containsKey('verb')
          ? (raw['verb'] as String? ?? '').trim()
          : (existing?.verb ?? ''),
      enabled: raw.containsKey('enabled')
          ? raw['enabled'] != false
          : (existing?.enabled ?? true),
      discardable: raw.containsKey('discardable')
          ? raw['discardable'] == true
          : (existing?.discardable ?? false),
    );
  }

  final bool Function()? panelTurnActive;

  Map<String, dynamic> _changePanel(
    TextStory story,
    Map<String, dynamic> args,
  ) {
    Never deny() => throw const NaiAgentToolError(
      'invalid_args',
      'Not an approved panel value for the active turn.',
    );
    final edit = args['panel'];
    if (!story.stageRp ||
        panelTurnActive?.call() != true ||
        args.length != 1 ||
        edit is! Map ||
        edit.length != 3) {
      deny();
    }
    final card = story.boardCards.where((v) => v.id == edit['id']).firstOrNull;
    final key = edit['field'], v = edit['value'];
    if (card == null ||
        !card.pinToContext ||
        key is! String ||
        !card.rpFields.contains(key) ||
        !card.editableRpFields.contains(key)) {
      deny();
    }
    String shortText() {
      if (v is! String || v.length > 1200) deny();
      return v;
    }

    var updated = card.copyWith(updatedAt: DateTime.now());
    switch (card.kind) {
      case TextStoryBoardCardKind.text:
        updated = updated.copyWith(text: shortText());
      case TextStoryBoardCardKind.kv:
        updated = updated.copyWith(
          entries: {...card.entries, key: shortText()},
        );
      case TextStoryBoardCardKind.meters:
        final meter = card.meters.where((m) => m.label == key).singleOrNull;
        if (meter == null ||
            v is! num ||
            !v.isFinite ||
            v < 0 ||
            v > meter.max) {
          deny();
        }
        updated = updated.copyWith(
          meters: [
            for (final m in card.meters)
              m == meter ? m.copyWith(value: v.toDouble()) : m,
          ],
        );
      case TextStoryBoardCardKind.list:
      case TextStoryBoardCardKind.tags:
        if (v is! List ||
            v.length > 80 ||
            v.any((e) => e is! String || e.length > 240)) {
          deny();
        }
        final items = v.cast<String>().toSet().toList();
        final done = {
          for (final (i, name) in card.items.indexed)
            if (i < card.checked.length && card.checked[i]) name,
        };
        updated = updated.copyWith(
          items: items,
          checked: items.map(done.contains).toList(),
        );
      case TextStoryBoardCardKind.scene:
        final old = card.sceneState[key];
        if (!(old is bool && v is bool ||
            old is String && v is String && v.length <= 1200 ||
            old is num && v is num && v.isFinite && v.abs() <= 1e9)) {
          deny();
        }
        updated = updated.copyWith(sceneState: {...card.sceneState, key: v});
      case TextStoryBoardCardKind.svg:
        deny();
    }
    _upsertBoardCard(story.id, updated);
    return naiAgentTextResult({'ok': true, 'id': card.id, 'field': key});
  }

  Map<String, dynamic> _handleStoryStage(
    TextStory story,
    Map<String, dynamic> params,
  ) {
    if (params['recall'] case final String query) {
      if (params.length != 1 || query.trim().length < 2) {
        throw const NaiAgentToolError(
          'invalid_args',
          'Use a search phrase alone',
        );
      }
      return naiAgentTextResult({
        'history': story.rpSearch(query),
        'memory': story.rp.recall(query),
      });
    }
    if (params['state'] case final String key) {
      if (params.length != 1) {
        throw const NaiAgentToolError(
          'invalid_args',
          'Request a state id alone',
        );
      }
      final def = rpMap(story.rp.specs[key]);
      if (def['gmVisible'] == false) {
        throw const NaiAgentToolError('forbidden', 'State not in GM view');
      }
      return naiAgentTextResult({'key': key, 'value': story.rp.values[key]});
    }
    if (params.containsKey('panel')) return _changePanel(story, params);
    if (params['picture'] case final String subject) {
      if (params.length != 1) {
        throw const NaiAgentToolError(
          'picture',
          'Submit the composition alone',
        );
      }
      return naiAgentTextResult({
        'recommended': proposePicture?.call(story.id, subject) ?? false,
      });
    }
    if (params['ending'] case final String ending) {
      if (params.length != 1 || proposeEnding?.call(story.id, ending) != true) {
        throw const NaiAgentToolError(
          'ending',
          'Submit an allowed ending alone, on an active directed branch.',
        );
      }
      return naiAgentTextResult({'pending': ending.trim()});
    }
    final updater = _updateStage;
    if (updater == null) {
      throw const NaiAgentToolError(
        'unavailable',
        'story_stage is not configured in this runtime.',
      );
    }
    final hasSubtitle = params.containsKey('subtitle');
    final nextSubtitle = hasSubtitle
        ? (params['subtitle']?.toString() ?? '').trim()
        : null;
    final clearBg = params['clear_bg_fx'] == true;
    final hasBgChange =
        clearBg ||
        params.containsKey('bg_fx') ||
        params.containsKey('bg_tone') ||
        params.containsKey('bg_intensity');
    final clearBgImage = params['clear_bg_image'] == true;
    final hasBgImageChange =
        clearBgImage ||
        params.containsKey('bg_image') ||
        params.containsKey('bg_transition') ||
        params.containsKey('bg_blur');
    final clearComposer = params['clear_composer_fx'] == true;
    final hasComposerChange =
        clearComposer ||
        params.containsKey('composer_fx') ||
        params.containsKey('composer_tone');

    TextStoryStageState? nextStage;
    if (hasBgChange || hasBgImageChange || hasComposerChange) {
      final cur = story.stageState;
      var bgFx = cur.bgFx;
      var bgTone = cur.bgTone;
      var bgIntensity = cur.bgIntensity;
      if (clearBg) {
        bgFx = TextStageBgFx.none;
        bgTone = '';
        bgIntensity = TextStageBgIntensity.mid;
      } else if (hasBgChange) {
        if (params.containsKey('bg_fx')) {
          bgFx = TextStageBgFx.fromName(params['bg_fx']?.toString());
        }
        if (params.containsKey('bg_tone')) {
          final rawTone = (params['bg_tone']?.toString() ?? '').trim();
          bgTone = rawTone.isEmpty ? '' : _normalizeNarrativeTone(rawTone);
        }
        if (params.containsKey('bg_intensity')) {
          bgIntensity = TextStageBgIntensity.fromName(
            params['bg_intensity']?.toString(),
          );
        }
        if (bgFx == TextStageBgFx.none) {
          bgTone = '';
          bgIntensity = TextStageBgIntensity.mid;
        }
      }

      var visualStage = cur.visualStage;
      if (hasBgImageChange) {
        final rawBgId = clearBgImage
            ? 'none'
            : (params.containsKey('bg_image')
                  ? (params['bg_image']?.toString() ?? '').trim()
                  : null);
        final bgTrans = params.containsKey('bg_transition')
            ? TextStageBgTransition.fromName(
                params['bg_transition']?.toString(),
              )
            : null;
        final bgBlur = params.containsKey('bg_blur')
            ? params['bg_blur'] == true
            : null;
        visualStage = TextStageVisualReducer.applyBackdrop(
          visualStage,
          id: rawBgId,
          transition: bgTrans,
          blur: bgBlur,
          backdrops: _resolveBackdrops?.call(story) ?? story.stageBackdrops,
        );
      }

      var composerFx = cur.composerFx;
      var composerTone = cur.composerTone;
      if (clearComposer) {
        composerFx = TextComposerAuraFx.none;
        composerTone = '';
      } else if (hasComposerChange) {
        if (params.containsKey('composer_fx')) {
          composerFx = TextComposerAuraFx.fromName(
            params['composer_fx']?.toString(),
          );
        }
        if (params.containsKey('composer_tone')) {
          final rawTone = (params['composer_tone']?.toString() ?? '').trim();
          composerTone = rawTone.isEmpty
              ? ''
              : _normalizeNarrativeTone(rawTone);
        }
        if (composerFx == TextComposerAuraFx.none) {
          composerTone = '';
        }
      }

      nextStage = TextStoryStageState(
        bgFx: bgFx,
        bgTone: bgTone,
        bgIntensity: bgIntensity,
        composerFx: composerFx,
        composerTone: composerTone,
        ambLayers: cur.ambLayers,
        activeBgm: cur.activeBgm,
        visualStage: visualStage,
      );
    }

    final clearBgm = params['clear_bgm'] == true;
    var bgmRequestedOff = false;
    TextSoundBgmState? parsedBgm;
    if (params.containsKey('bgm') && params['bgm'] != null) {
      final rawBgm = params['bgm'];
      if (rawBgm is String) {
        final resolved = TextSoundscapeCatalog.resolveBgmId(rawBgm);
        if (resolved == 'off') {
          bgmRequestedOff = true;
        } else if (resolved != null) {
          parsedBgm = TextSoundBgmState(id: resolved);
        }
      } else if (rawBgm is Map) {
        final m = Map<String, dynamic>.from(rawBgm);
        final resolved = TextSoundscapeCatalog.resolveBgmId(
          m['id']?.toString() ?? '',
        );
        if (resolved == 'off') {
          bgmRequestedOff = true;
        } else if (resolved != null) {
          parsedBgm = TextSoundBgmState(
            id: resolved,
            vol: ((m['vol'] as num?)?.toDouble() ?? 0.65).clamp(0.05, 1.0),
            fadeMs:
                ((m['fade'] as num?)?.toInt() ??
                        (m['fadeMs'] as num?)?.toInt() ??
                        1200)
                    .clamp(80, 6000),
            loop: m['loop'] != false,
          );
        }
      }
    }
    final effectiveClearBgm = clearBgm || bgmRequestedOff;

    final clearAmb = params['clear_amb'] == true;
    List<TextSoundAmbLayer>? parsedAmbLayers;
    if (params.containsKey('amb_layers') && params['amb_layers'] is List) {
      final rawAmb = params['amb_layers'] as List;
      final out = <TextSoundAmbLayer>[];
      for (final item in rawAmb) {
        if (out.length >= 6) break;
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final rawId = (m['id']?.toString() ?? '').trim();
        final resolvedId = TextSoundscapeCatalog.resolveAmbId(rawId);
        if (resolvedId == null) continue;
        out.add(
          TextSoundAmbLayer(
            id: resolvedId,
            vol: ((m['vol'] as num?)?.toDouble() ?? 0.60).clamp(0.05, 1.0),
            fadeMs:
                ((m['fade'] as num?)?.toInt() ??
                        (m['fadeMs'] as num?)?.toInt() ??
                        900)
                    .clamp(60, 6000),
            filter: TextAudioFilter.fromName(m['filter']?.toString()),
            pan: ((m['pan'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
            pitch: ((m['pitch'] as num?)?.toDouble() ?? 1.0).clamp(0.75, 1.30),
          ),
        );
      }
      parsedAmbLayers = List.unmodifiable(out);
    }

    List<TextAdventureSuggestion>? parsedChoices;
    if (params.containsKey('choices') && params['choices'] is List) {
      final rawList = params['choices'] as List;
      final out = <TextAdventureSuggestion>[];
      var fxUsed = 0;
      for (final item in rawList) {
        if (out.length >= 4) break;
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final label = (m['label']?.toString() ?? '').trim();
        final text = (m['text']?.toString() ?? '').trim();
        if (label.isEmpty && text.isEmpty) continue;
        final modeRaw = (m['mode']?.toString() ?? 'do').trim().toLowerCase();
        final mode =
            modeRaw == 'say' ||
                modeRaw == 'sayaction' ||
                modeRaw.contains('dialog')
            ? TextComposerMode.sayAction
            : TextComposerMode.doAction;
        final rawIcon = (m['icon']?.toString() ?? '').trim();
        final icon = rawIcon.isEmpty
            ? ''
            : resolveTextPixelIconKey(rawIcon, fallback: 'spark');
        final rawTone = (m['tone']?.toString() ?? '').trim();
        final tone = rawTone.isEmpty ? '' : _normalizeNarrativeTone(rawTone);
        final shape = TextChoiceShape.fromName(m['shape']?.toString());
        var fx = TextChoiceFx.fromName(m['fx']?.toString());
        if (fx != TextChoiceFx.none) {
          if (fxUsed >= 2) {
            fx = TextChoiceFx.none;
          } else {
            fxUsed++;
          }
        }
        final hint = (m['hint']?.toString() ?? '').trim();
        out.add(
          TextAdventureSuggestion(
            mode: mode,
            label: label.isEmpty ? text : label,
            text: text.isEmpty ? label : text,
            icon: icon,
            tone: tone,
            shape: shape,
            fx: fx,
            hint: hint,
          ),
        );
      }
      parsedChoices = List.unmodifiable(out);
    }

    final pulse = TextStagePulseFx.tryParse(params['pulse_fx']?.toString());
    final pulseTone = params.containsKey('bg_tone')
        ? _normalizeNarrativeTone(params['bg_tone']?.toString())
        : (nextStage?.bgTone.isNotEmpty == true
              ? nextStage!.bgTone
              : story.stageState.bgTone);

    final applied = updater(
      story.id,
      subtitle: nextSubtitle,
      stageState: nextStage,
      pulseFx: pulse,
      pulseTone: pulseTone,
      choices: parsedChoices,
      ambLayers: parsedAmbLayers,
      clearAmb: clearAmb,
      bgm: parsedBgm,
      clearBgm: effectiveClearBgm,
    );
    return naiAgentTextResult({
      'ok': true,
      if (hasSubtitle) 'subtitle': nextSubtitle,
      'stage': applied.toContextSummary(),
      if (pulse != null) 'pulse_fx': pulse.name,
      if (parsedChoices != null) 'choices_count': parsedChoices.length,
      if (clearAmb) 'clear_amb': true,
      if (parsedAmbLayers != null) 'amb_layers_count': parsedAmbLayers.length,
      if (effectiveClearBgm) 'clear_bgm': true,
      if (parsedBgm != null) 'bgm': parsedBgm.id,
    });
  }

  static String _normalizeNarrativeTone(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return 'accent';
    final lower = s.toLowerCase();
    const valid = {'accent', 'warn', 'danger', 'mystic', 'emerald', 'muted'};
    if (valid.contains(lower)) return lower;
    if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return s.toUpperCase();
    if (RegExp(r'^#[0-9A-Fa-f]{3}$').hasMatch(s)) {
      return '#${s[1]}${s[1]}${s[2]}${s[2]}${s[3]}${s[3]}'.toUpperCase();
    }
    return 'accent';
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
