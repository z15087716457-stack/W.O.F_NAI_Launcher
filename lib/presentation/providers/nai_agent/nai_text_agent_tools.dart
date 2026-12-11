import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/text_tool_catalog.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../text_studio/text_story_gm_tools.dart';
import '../text_studio/text_studio_provider.dart';

/// Text Studio Agent 专用工具执行器（与生图 Agent 工具完全隔离）。
class NaiTextAgentTools {
  NaiTextAgentTools({
    required TextStudioController Function() readController,
    required TextStudioState Function() readState,
    SceneForgeExecutor? forgeScene,
    BoardAgentExecutor? delegateBoard,
    bool Function()? isAlive,
  }) : _readController = readController,
       _readState = readState,
       _forgeScene = forgeScene,
       _delegateBoard = delegateBoard,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;

  final TextStudioController Function() _readController;
  final TextStudioState Function() _readState;
  final SceneForgeExecutor? _forgeScene;
  final BoardAgentExecutor? _delegateBoard;
  final bool Function() _isAlive;
  final _uuid = const Uuid();

  List<String> get domainToolNames => naiTextAgentDomainToolNames;

  /// 计算故事稳定乐观锁版本号（任意设定、引擎/模型、动态面板、挂载组或段落改动均会刷新）。
  static String storyVersionOf(TextStory story) {
    final digest = sha1.convert(
      utf8.encode(
        jsonEncode({
          'id': story.id,
          'engine': story.engine.name,
          'mode': story.mode.name,
          'title': story.title,
          'subtitle': story.subtitle,
          'folder': story.folder,
          'folderId': story.folderId,
          'modelId': story.modelId,
          'providerId': story.providerId,
          'genre': story.genre,
          'tags': story.tags,
          'memory': story.memory,
          'authorsNote': story.authorsNote,
          'initialBoardBlueprint': story.initialBoardBlueprint,
          'adventureNotes': story.adventureNotes.toJson(),
          'attachedLoreGroupIds': story.attachedLoreGroupIds,
          'attachedGroupExclusions': {
            for (final e in story.attachedGroupExclusions.entries)
              e.key: e.value.toJson(),
          },
          'personaId': story.personaId,
          'mountedPersonaIds': story.mountedPersonaIds,
          'useGeneralAssets': story.useGeneralAssets,
          'defaultBackdropId': story.defaultBackdropId,
          'stageEntities': story.stageEntities.map((e) => e.id).toList(),
          'stageBackdrops': story.stageBackdrops.map((b) => b.id).toList(),
          'customAudioEntries':
              story.customAudioEntries.map((a) => a.id).toList(),
          'loreTokenBudget': story.loreTokenBudget,
          'loreScanDepth': story.loreScanDepth,
          'loreRecursiveScanning': story.loreRecursiveScanning,
          'params': story.params.toJson(),
          'suggestions': story.suggestions.map((s) => s.toJson()).toList(),
          'boardCards': story.boardCards
              .map(
                (c) => {
                  'id': c.id,
                  'title': c.title,
                  'kind': c.kind.name,
                  'pinToContext': c.pinToContext,
                  'summary': c.summary,
                  'text': c.text,
                  'items': c.items,
                  'entries': c.entries,
                  'sceneState': c.sceneState,
                },
              )
              .toList(),
          'compactions': story.compactions.map((c) => c.id).toList(),
          'blocks': story.blocks
              .map(
                (b) => {
                  'id': b.id,
                  'source': b.source.name,
                  'branchIndex': b.branchIndex,
                  'branches': b.branches,
                },
              )
              .toList(),
        }),
      ),
    );
    return digest.toString().substring(0, 12);
  }

  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    cancellation.check();
    if (!_isAlive()) {
      throw const NaiAgentToolError('closed', 'Text Agent host is closed');
    }
    final ctrl = _readController();
    await ctrl.ensureLoaded();
    cancellation.check();

    return switch (name) {
      'text_context' => _handleTextContext(params),
      'persona_manage' => _handlePersonaManage(params),
      'lorebook_manage' => _handleLorebookManage(params),
      'lorebook_group_manage' => _handleLorebookGroupManage(params),
      'scenario_manage' => _handleScenarioManage(params),
      'story_setup_update' => _handleStorySetupUpdate(params),
      'story_blocks_manage' => await _handleStoryBlocksManage(params),
      'preset_manage' => _handlePresetManage(params),
      'board_agent' => await _handleBoardAgent(params, cancellation),
      'story_board' => await _handleStoryBoard(params, cancellation),
      _ => throw NaiAgentToolError('unknown_tool', 'Unknown text tool: $name'),
    };
  }

  TextStoryEngine? _parseEngineParam(Object? raw) {
    if (raw == null) return null;
    final value = raw.toString().trim();
    if (value.isEmpty) return null;
    if (value == 'officialNai') return TextStoryEngine.officialNai;
    if (value == 'thirdParty') return TextStoryEngine.thirdParty;
    throw NaiAgentToolError(
      'invalid_args',
      'Invalid engine "$value". Must be "officialNai" or "thirdParty".',
    );
  }

  TextModelOption _resolveRequestedModel(
    TextStudioController ctrl, {
    required TextStoryEngine requiredEngine,
    required String modelId,
    String? providerId,
  }) {
    final targetModel = modelId.trim();
    final targetProvider = providerId?.trim() ?? '';
    final all = ctrl.availableModels;

    TextModelOption? findIn(Iterable<TextModelOption> pool) {
      if (targetProvider.isNotEmpty) {
        final exact = pool
            .where(
              (m) => m.modelId == targetModel && m.providerId == targetProvider,
            )
            .firstOrNull;
        if (exact != null) return exact;
      }
      final byId = pool.where((m) => m.modelId == targetModel).firstOrNull;
      if (byId != null) return byId;
      final byKey = pool
          .where((m) => m.selectionKey == targetModel)
          .firstOrNull;
      if (byKey != null) return byKey;
      final lower = targetModel.toLowerCase();
      return pool
          .where(
            (m) =>
                m.modelId.toLowerCase() == lower ||
                m.displayName.toLowerCase() == lower,
          )
          .firstOrNull;
    }

    final sameEngine = all.where((m) => m.engine == requiredEngine);
    final match = findIn(sameEngine);
    if (match != null) return match;

    final wrongEngine = findIn(all.where((m) => m.engine != requiredEngine));
    if (wrongEngine != null) {
      throw NaiAgentToolError(
        'engine_mismatch',
        'Model "${wrongEngine.modelId}" belongs to engine "${wrongEngine.engine.name}", '
            'but this story is locked to "${requiredEngine.name}". '
            'Story engine is locked at creation—create a new story with engine="${wrongEngine.engine.name}" instead.',
      );
    }

    throw NaiAgentToolError(
      'model_not_found',
      'Model "$targetModel" not found for engine "${requiredEngine.name}". '
          'Call text_context to inspect available_models.',
    );
  }

  void _applyOptionalInitialModel(
    TextStudioController ctrl,
    TextStory story,
    Map<String, dynamic> params,
  ) {
    final modelId = (params['model_id'] as String? ?? '').trim();
    if (modelId.isEmpty) return;
    final option = _resolveRequestedModel(
      ctrl,
      requiredEngine: story.engine,
      modelId: modelId,
      providerId: params['provider_id'] as String?,
    );
    ctrl.selectModelForStory(story.id, option);
  }

  Future<Map<String, dynamic>> _handleBoardAgent(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    final story = _requireStory(params['story_id'] as String?);
    if (!story.isThirdPartyEngine) {
      throw const NaiAgentToolError(
        'unsupported_engine',
        'Dynamic Story Board and board_agent are only available for thirdParty stories. '
            'Official NAI stories use memory, authors_note, and ATTG (genre/tags) via story_setup_update.',
      );
    }
    final message = (params['message'] as String? ?? '').trim();
    if (message.isEmpty) {
      throw const NaiAgentToolError(
        'invalid_args',
        'message is required for board_agent.',
      );
    }
    final delegate = _delegateBoard;
    if (delegate == null) {
      throw const NaiAgentToolError(
        'board_agent_unavailable',
        'Widget Maintenance subagent (board_agent) is unavailable in this environment; use story_board directly instead.',
      );
    }
    final res = await delegate(
      storyId: story.id,
      message: message,
      cancellation: cancellation,
    );
    return naiAgentTextResult(res);
  }

  Future<Map<String, dynamic>> _handleStoryBoard(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) {
    final story = _requireStory(params['story_id'] as String?);
    if (!story.isThirdPartyEngine) {
      throw const NaiAgentToolError(
        'unsupported_engine',
        'Dynamic Story Board is only available for thirdParty stories.',
      );
    }
    final ctrl = _readController();
    final gm = TextStoryGmTools(
      storyId: story.id,
      readStory: (id) =>
          _readState().stories.where((s) => s.id == id).firstOrNull,
      readLorebooks: () => _readState().lorebooks,
      upsertBoardCard: (id, card, {position, afterId}) => ctrl.upsertBoardCard(
        card,
        storyId: id,
        position: position,
        afterId: afterId,
      ),
      removeBoardCard: (id, cardId) =>
          ctrl.removeBoardCard(cardId, storyId: id),
      reorderBoardCards: (id, orderedIds) =>
          ctrl.reorderBoardCards(orderedIds, storyId: id),
      addLorebook: ({
        required name,
        required keys,
        required content,
        storyId,
        enabled = true,
      }) => ctrl.addLorebook(
        name: name,
        keys: keys,
        content: content,
        storyId: storyId,
      ),
      updateLorebook: ctrl.updateLorebook,
      deleteLorebook: ctrl.deleteLorebook,
      forgeScene: _forgeScene,
      delegateBoard: _delegateBoard,
      isAlive: _isAlive,
    );
    return gm.execute('story_board', params, cancellation);
  }

  TextStory? _findStory(String? storyId) {
    final state = _readState();
    if (storyId == null || storyId.trim().isEmpty) return state.activeStory;
    return state.stories.where((s) => s.id == storyId.trim()).firstOrNull;
  }

  TextStory _requireStory(String? storyId) {
    final story = _findStory(storyId);
    if (story == null) {
      throw const NaiAgentToolError(
        'story_not_found',
        'Target story does not exist or no active story is selected.',
      );
    }
    return story;
  }

  void _assertVersion(TextStory story, String? expectedVersion) {
    final expected = (expectedVersion ?? '').trim();
    final actual = storyVersionOf(story);
    if (expected.isEmpty) {
      throw NaiAgentToolError(
        'missing_version',
        'expected_version is required. Call text_context first.',
        {'current_version': actual},
      );
    }
    if (expected != actual) {
      throw NaiAgentToolError(
        'version_conflict',
        'Story changed since last read. Call text_context again before writing.',
        {'expected_version': expected, 'current_version': actual},
      );
    }
  }

  Map<String, dynamic> _serializeBlock(TextStoryBlock b, int index) => {
    'index': index,
    'block_id': b.id,
    'source': b.source.name,
    'branch_index': b.branchIndex,
    'branch_count': b.branches.length,
    'text': b.activeText,
    'has_illustration': b.illustration != null,
  };

  Map<String, dynamic> _serializePersona(TextPersona p) => {
    'id': p.id,
    'name': p.name,
    'kind': p.kind.name,
    'stage_id': p.effectiveStageId,
    'summary': p.summary,
    'description': p.description,
    'pov_hint': p.povHint,
    'is_default': p.isDefault,
    'has_avatar': p.resolvedAvatarSource != TextPersonaAvatarSource.none,
    'has_stage_assets': p.hasStageAssets,
    if (p.sayTone.isNotEmpty) 'say_tone': p.sayTone,
    if (p.subHint.isNotEmpty) 'sub_hint': p.subHint,
    if (p.visualPrompt.isNotEmpty) 'visual_prompt': p.visualPrompt,
    'estimated_tokens': p.estimatedTokens,
  };

  Map<String, dynamic> _serializeLorebook(
    TextLorebookEntry e, {
    bool? triggered,
  }) => {
    'id': e.id,
    'name': e.name,
    'keys': e.keys,
    'content': e.content,
    'enabled': e.enabled,
    'story_id': e.storyId,
    'group_id': e.groupId,
    'category': e.category,
    'trigger_mode': e.triggerMode.name,
    if (e.secondaryKeys.isNotEmpty) 'secondary_keys': e.secondaryKeys,
    if (e.secondaryKeys.isNotEmpty) 'selective_logic': e.selectiveLogic.name,
    if (e.caseSensitive) 'case_sensitive': true,
    if (e.iconName != null && e.iconName!.isNotEmpty) 'icon': e.iconName,
    if (e.matchWholeWords) 'match_whole_words': true,
    if (e.useRegex) 'use_regex': true,
    'priority': e.priority,
    if (e.sticky > 0) 'sticky': e.sticky,
    if (e.cooldown > 0) 'cooldown': e.cooldown,
    if (e.delay > 0) 'delay': e.delay,
    if (e.excludeRecursion) 'exclude_recursion': true,
    if (e.preventRecursion) 'prevent_recursion': true,
    if (e.delayUntilRecursion) 'delay_until_recursion': true,
    if (e.highlightInProse != null) 'highlight_in_prose': e.highlightInProse,
    'estimated_tokens': e.estimatedTokens,
    if (triggered != null) 'triggered': triggered,
  };

  List<String> _parseStringList(Object? raw) => ((raw as List?) ?? const [])
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();

  TextLorebookEntry _applyLoreAdvancedFields(
    TextLorebookEntry base,
    Map<String, dynamic> map,
  ) => base.copyWith(
    category: map.containsKey('category')
        ? LorebookCategories.normalize(map['category'] as String?)
        : null,
    iconName: map.containsKey('icon')
        ? ((map['icon'] as String?)?.trim().isNotEmpty == true
              ? (map['icon'] as String).trim()
              : null)
        : null,
    clearIconName:
        map.containsKey('icon') &&
        ((map['icon'] as String?)?.trim().isEmpty ?? true),
    triggerMode: map.containsKey('trigger_mode')
        ? LorebookTriggerMode.fromName(map['trigger_mode'] as String?)
        : null,
    secondaryKeys: map.containsKey('secondary_keys')
        ? List.unmodifiable(_parseStringList(map['secondary_keys']))
        : null,
    selectiveLogic: map.containsKey('selective_logic')
        ? LorebookSelectiveLogic.fromName(map['selective_logic'])
        : null,
    caseSensitive: map['case_sensitive'] as bool?,
    matchWholeWords: map['match_whole_words'] as bool?,
    useRegex: map['use_regex'] as bool?,
    priority: (map['priority'] as num?)?.toInt(),
    sticky: (map['sticky'] as num?)?.toInt().clamp(0, 99),
    cooldown: (map['cooldown'] as num?)?.toInt().clamp(0, 99),
    delay: (map['delay'] as num?)?.toInt().clamp(0, 999),
    excludeRecursion: map['exclude_recursion'] as bool?,
    preventRecursion: map['prevent_recursion'] as bool?,
    delayUntilRecursion: map['delay_until_recursion'] as bool?,
    highlightInProse: map['highlight_in_prose'] as bool?,
    clearHighlightInProse:
        map.containsKey('highlight_in_prose') &&
        map['highlight_in_prose'] == null,
  );

  Map<String, dynamic> _serializeLoreEvaluation(LorebookEvaluationResult eval) =>
      {
        'total_tokens': eval.totalTokens,
        'total_candidates': eval.totalCandidates,
        'active': [
          for (final item in eval.active)
            {
              'id': item.entry.id,
              'name': item.entry.name,
              'reason': item.reason.name,
              'tokens': item.tokens,
              if (item.matchedKey != null) 'matched_key': item.matchedKey,
              if (item.sourceEntryName != null)
                'source_entry': item.sourceEntryName,
              if (item.stickyRemaining > 0)
                'sticky_remaining': item.stickyRemaining,
            },
        ],
        'skipped': [
          for (final item in eval.skipped)
            {
              'id': item.entry.id,
              'name': item.entry.name,
              'reason': item.reason.name,
              if (item.remainingTurns > 0)
                'remaining_turns': item.remainingTurns,
            },
        ],
      };

  Map<String, dynamic> _serializeLorebookGroup(
    TextLorebookGroup g,
    List<TextLorebookEntry> allEntries,
  ) => {
    'id': g.id,
    'name': g.name,
    'description': g.description,
    'kind': g.kind.name,
    if (g.folderId != null && g.folderId!.isNotEmpty) 'folder_id': g.folderId,
    'order': g.order,
    'entry_count': allEntries.where((e) => e.groupId == g.id).length,
    if (!g.isLightweightLorebook) ...{
      'backdrop_count': g.stageBackdrops.length,
      'audio_count': g.customAudioEntries.length,
      'linked_persona_ids': g.linkedPersonaIds,
      if (g.defaultBackdropId != null && g.defaultBackdropId!.isNotEmpty)
        'default_backdrop_id': g.defaultBackdropId,
    },
    'lorebook_categories': g.lorebookCategories,
    if (g.lorebookCategoryIcons.isNotEmpty)
      'lorebook_category_icons': g.lorebookCategoryIcons,
  };

  Map<String, dynamic> _serializeBoardCardSummary(
    TextStoryBoardCard c,
    int index,
  ) => {
    'index': index,
    'id': c.id,
    'title': c.title,
    'kind': c.kind.name,
    'pinned': c.pinToContext,
    if (c.summary.isNotEmpty) 'summary': c.summary,
    if (c.isScene && c.sceneState.isNotEmpty) 'state': c.sceneState,
    if (c.isScene) 'can_rollback': c.canRollbackScene,
  };

  Map<String, dynamic> _serializeScenario(TextScenarioTemplate s) => {
    'id': s.id,
    'is_custom': s.isCustom,
    'mode': s.mode.name,
    'supported_engines': s.supportedEngines.map((e) => e.name).toList(),
    'title': s.title,
    'description': s.description,
    'folder': s.folder,
    'genre': s.genre,
    'tags': s.tags,
    'memory': s.memory,
    'authors_note': s.authorsNote,
    'opening': s.opening,
    if (s.alternateOpenings.isNotEmpty)
      'alternate_openings': s.alternateOpenings,
    if (s.characterName.isNotEmpty) 'character_name': s.characterName,
    if (s.linkedLoreGroupId != null) 'linked_lore_group_id': s.linkedLoreGroupId,
    if (s.sourceFormat != 'native') 'source_format': s.sourceFormat,
    if (s.boardBlueprint.isNotEmpty) 'board_blueprint': s.boardBlueprint,
    'adventure_notes': s.adventureNotes.toJson(),
    'initial_suggestions': s.initialSuggestions.map((e) => e.toJson()).toList(),
  };

  String? _resolveOptionalFolderId(Object? raw) {
    final trimmed = (raw as String? ?? '').trim();
    if (trimmed.isEmpty) return null;
    final state = _readState();
    if (!state.folders.any((f) => f.id == trimmed)) {
      throw NaiAgentToolError(
        'not_found',
        'Story folder not found: $trimmed',
      );
    }
    return trimmed;
  }

  Map<String, dynamic> _serializeFolder(
    TextStoryFolder folder,
    List<TextStory> stories,
  ) => {
    'id': folder.id,
    'name': folder.name,
    if (folder.iconName != null && folder.iconName!.isNotEmpty)
      'icon': folder.iconName,
    'collapsed': folder.collapsed,
    'order': folder.order,
    'story_count': stories.where((s) => s.folderId == folder.id).length,
  };

  List<TextPromptModule> _parsePromptModulesParam(Object? raw) {
    if (raw is! List) return const [];
    return List.unmodifiable([
      for (final item in raw)
        if (item is Map)
          TextPromptModule.fromJson(Map<String, dynamic>.from(item)),
    ]);
  }

  List<TextAdventureSuggestion> _parseSuggestionsParam(Object? raw) {
    if (raw is! List) return const [];
    final out = <TextAdventureSuggestion>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final modeStr = (map['mode'] as String? ?? 'do').trim().toLowerCase();
      final label = (map['label'] as String? ?? '').trim();
      final text = (map['text'] as String? ?? '').trim();
      if (text.isEmpty) continue;
      out.add(
        TextAdventureSuggestion(
          mode: modeStr == 'say'
              ? TextComposerMode.sayAction
              : TextComposerMode.doAction,
          label: label,
          text: text,
        ),
      );
    }
    return List.unmodifiable(out);
  }

  TextAdventureNotes _applyAdventureNotesPatch(
    TextAdventureNotes current,
    Map<String, dynamic> patch,
  ) {
    final loc = patch.containsKey('location')
        ? (patch['location'] as String? ?? '').trim()
        : current.location;
    final statuses = patch.containsKey('statuses')
        ? ((patch['statuses'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : [...current.statuses];
    final items = patch.containsKey('items')
        ? ((patch['items'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
        : [...current.items];

    if (patch['remove_statuses'] case final List rem) {
      final drop = rem.map((e) => e.toString().trim()).toSet();
      statuses.removeWhere(drop.contains);
    }
    if (patch['add_statuses'] case final List add) {
      for (final s in add.map((e) => e.toString().trim())) {
        if (s.isNotEmpty && !statuses.contains(s)) statuses.add(s);
      }
    }
    if (patch['remove_items'] case final List rem) {
      final drop = rem.map((e) => e.toString().trim()).toSet();
      items.removeWhere(drop.contains);
    }
    if (patch['add_items'] case final List add) {
      for (final s in add.map((e) => e.toString().trim())) {
        if (s.isNotEmpty && !items.contains(s)) items.add(s);
      }
    }
    return TextAdventureNotes(
      location: loc,
      statuses: List.unmodifiable(statuses),
      items: List.unmodifiable(items),
    );
  }

  // ==================== 1. text_context ====================
  Map<String, dynamic> _handleTextContext(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final scope = (params['scope'] as String? ?? 'summary').trim();
    final story = _findStory(params['story_id'] as String?);
    final limit = ((params['block_limit'] as num?)?.toInt() ??
            (scope == 'summary' ? 4 : 12))
        .clamp(1, 50);

    Map<String, dynamic>? activeStoryJson;
    Map<String, dynamic>? budgetJson;
    Map<String, dynamic>? loreEvaluationJson;
    var blocksJson = const <Map<String, dynamic>>[];
    final activePersona = state.resolvePersonaFor(story);

    if (story != null) {
      final model = ctrl.resolveModelOption(story);
      if (story.isThirdPartyEngine) {
        final ctxWindow = state.piContextWindow ?? model.contextLimit;
        final tpStats = ThirdPartyContextStats.compute(
          story: story,
          availableLorebooks: state.lorebooks,
          contextWindow: ctxWindow,
          persona: activePersona,
        );
        loreEvaluationJson = _serializeLoreEvaluation(tpStats.loreEvaluation);
        activeStoryJson = {
          'story_id': story.id,
          'story_version': storyVersionOf(story),
          'engine': story.engine.name,
          'mode': story.mode.name,
          'title': story.title,
          if (story.subtitle.isNotEmpty) 'subtitle': story.subtitle,
          'folder': story.folder,
          'folder_id': story.folderId,
          'model_id': story.modelId,
          'provider_id': story.providerId,
          'is_official_nai_model': false,
          'persona_id': story.personaId,
          'mounted_persona_ids': story.mountedPersonaIds,
          'attached_lore_group_ids': story.attachedLoreGroupIds,
          'use_general_assets': story.useGeneralAssets,
          if (story.defaultBackdropId != null &&
              story.defaultBackdropId!.isNotEmpty)
            'default_backdrop_id': story.defaultBackdropId,
          if (story.initialBoardBlueprint.isNotEmpty)
            'initial_board_blueprint': story.initialBoardBlueprint,
          'lore_token_budget': story.loreTokenBudget,
          'lore_scan_depth': story.loreScanDepth,
          'lore_recursive_scanning': story.loreRecursiveScanning,
          'stage_summary': story.stageState.toContextSummary(),
          'stage_entity_count': story.stageEntities.length,
          'stage_backdrop_count': story.stageBackdrops.length,
          'custom_audio_count': story.customAudioEntries.length,
          if (story.isForked) ...{
            'forked_from_story_id': story.forkedFromStoryId,
            'forked_from_story_title': story.forkedFromStoryTitle,
            'forked_at_block_index': story.forkedAtBlockIndex,
          },
          'memory': story.memory,
          'authors_note': story.authorsNote,
          'lorebook_categories': story.lorebookCategories,
          if (story.lorebookCategoryIcons.isNotEmpty)
            'lorebook_category_icons': story.lorebookCategoryIcons,
          'board_cards': [
            for (var i = 0; i < story.boardCards.length; i++)
              _serializeBoardCardSummary(story.boardCards[i], i),
          ],
          'has_board_agent_session':
              (story.boardAgentSessionFile ?? '').trim().isNotEmpty,
          'compaction_count': story.compactions.length,
          'params': {
            'system_prompt': story.params.systemPrompt,
            'system_prompt_prefix': story.params.systemPromptPrefix,
            if (story.params.promptModules.isNotEmpty)
              'prompt_modules': story.params.promptModules
                  .map((m) => m.toJson())
                  .toList(),
            'reasoning_effort': story.params.reasoningEffort,
            'keep_thinking_history': story.params.keepThinkingHistory,
            'auto_compaction_enabled': story.params.autoCompact,
            'auto_compact_threshold': story.params.autoCompactThreshold,
            'send_third_party_sampling': story.params.sendThirdPartySampling,
            if (story.params.sendThirdPartySampling) ...{
              'temperature': story.params.temperature,
              'top_p': story.params.topP,
            },
            if (story.params.stopSequences.isNotEmpty)
              'stop_sequences': story.params.stopSequences,
          },
          'suggestions': story.suggestions.map((s) => s.toJson()).toList(),
          'total_blocks': story.blocks.length,
          'total_chars': story.totalCharacters,
          'turn_count': story.turnCount,
        };
        budgetJson = {
          'engine': 'thirdParty',
          'context_window': tpStats.contextWindow,
          if (state.piContextTokens != null)
            'pi_context_tokens': state.piContextTokens,
          'estimated_total_tokens': tpStats.estimatedTotalTokens,
          'static_tokens': tpStats.staticTokens,
          'persona_tokens': tpStats.personaTokens,
          'board_tokens': tpStats.boardTokens,
          'lorebook_tokens': tpStats.loreTokens,
          'notes_tokens': tpStats.notesTokens,
          'story_tokens': tpStats.storyTokens,
          'pinned_board_count': tpStats.pinnedBoardSnippets.length,
          'triggered_lorebooks': tpStats.triggeredLorebooks
              .map(
                (e) => {
                  'id': e.id,
                  'name': e.name,
                  'tokens': e.estimatedTokens,
                },
              )
              .toList(),
        };
      } else {
        final assembly = TextContextAssembly.assemble(
          story: story,
          availableLorebooks: state.lorebooks,
          contextBudget: model.contextLimit,
        );
        loreEvaluationJson = _serializeLoreEvaluation(assembly.loreEvaluation);
        activeStoryJson = {
          'story_id': story.id,
          'story_version': storyVersionOf(story),
          'engine': story.engine.name,
          'mode': story.mode.name,
          'title': story.title,
          'folder': story.folder,
          'folder_id': story.folderId,
          'lorebook_categories': story.lorebookCategories,
          if (story.lorebookCategoryIcons.isNotEmpty)
            'lorebook_category_icons': story.lorebookCategoryIcons,
          'model_id': story.modelId,
          'provider_id': story.providerId,
          'is_official_nai_model': true,
          'attached_lore_group_ids': story.attachedLoreGroupIds,
          'lore_token_budget': story.loreTokenBudget,
          'lore_scan_depth': story.loreScanDepth,
          'lore_recursive_scanning': story.loreRecursiveScanning,
          'genre': story.genre,
          'tags': story.tags,
          'memory': story.memory,
          'authors_note': story.authorsNote,
          'params': story.params.toJson(),
          'total_blocks': story.blocks.length,
          'total_chars': story.totalCharacters,
          'turn_count': story.turnCount,
        };
        budgetJson = {
          'engine': 'officialNai',
          'total_tokens': assembly.totalTokens,
          'budget_tokens': assembly.contextBudget,
          'memory_tokens': assembly.memoryTokens,
          'lorebook_tokens': assembly.lorebookTokens,
          'story_tokens': assembly.storyTokens,
          'authors_note_tokens': assembly.authorsNoteTokens,
          'triggered_lorebooks': assembly.triggeredLorebooks
              .map(
                (e) => {
                  'id': e.id,
                  'name': e.name,
                  'tokens': e.estimatedTokens,
                },
              )
              .toList(),
        };
      }

      final rawOffset = (params['block_offset'] as num?)?.toInt();
      final start = rawOffset != null
          ? rawOffset.clamp(0, story.blocks.length)
          : (story.blocks.length - limit).clamp(0, story.blocks.length);
      final end = (start + limit).clamp(start, story.blocks.length);
      blocksJson = [
        for (var i = start; i < end; i++) _serializeBlock(story.blocks[i], i),
      ];
    }

    final result = <String, dynamic>{
      'ok': true,
      'scope': scope,
      'active_story': activeStoryJson,
      'active_persona':
          activePersona == null ? null : _serializePersona(activePersona),
      'personas': state.personas.map(_serializePersona).toList(),
      'context_budget': budgetJson,
      if (loreEvaluationJson != null) 'lorebook_evaluation': loreEvaluationJson,
      'blocks': blocksJson,
      'available_models': ctrl.availableModels
          .map(
            (m) => {
              'engine': m.engine.name,
              'model_id': m.modelId,
              if (m.providerId != null) 'provider_id': m.providerId,
              'display_name': m.displayName,
              'badge': m.badge,
              'context_limit': m.contextLimit,
              'supports_reasoning': m.supportsReasoningEffort,
            },
          )
          .toList(),
      'stories': state.stories
          .map(
            (s) => {
              'story_id': s.id,
              'title': s.title,
              'engine': s.engine.name,
              'mode': s.mode.name,
              'model_id': s.modelId,
              if (s.providerId != null) 'provider_id': s.providerId,
              'folder': s.folder,
              if (s.folderId != null && s.folderId!.isNotEmpty)
                'folder_id': s.folderId,
              'block_count': s.blocks.length,
              if (s.isThirdPartyEngine) 'board_card_count': s.boardCards.length,
              'updated_at': s.updatedAt.toIso8601String(),
              'is_active': s.id == state.activeStory?.id,
            },
          )
          .toList(),
      'folders': state.folders
          .map(
            (f) => {
              'id': f.id,
              'name': f.name,
              if (f.iconName != null) 'icon': f.iconName,
              'story_count': state.stories
                  .where((s) => s.folderId == f.id)
                  .length,
            },
          )
          .toList(),
      'lorebook_groups': state.lorebookGroups
          .map((g) => _serializeLorebookGroup(g, state.lorebooks))
          .toList(),
      'general_assets': {
        'backdrop_count': state.generalAssets.stageBackdrops.length,
        'custom_audio_count': state.generalAssets.customAudioEntries.length,
        'base_audio_count': state.generalAssets.baseAudioEntries.length,
        'lorebook_categories': state.generalAssets.lorebookCategories,
        if (state.generalAssets.lorebookCategoryIcons.isNotEmpty)
          'lorebook_category_icons': state.generalAssets.lorebookCategoryIcons,
      },
      'counts': {
        'stories': state.stories.length,
        'personas': state.personas.length,
        'lorebooks': state.lorebooks.length,
        'folders': state.folders.length,
        'lorebook_groups': state.lorebookGroups.length,
        'custom_presets': state.customPresets.length,
        'scenarios': state.customScenarios.length,
        'custom_scenarios': state.customScenarios.length,
      },
    };
    if (scope == 'full') {
      result['lorebooks'] = state.lorebooks
          .map((e) => _serializeLorebook(e))
          .toList();
      result['custom_presets'] = state.customPresets
          .map((p) => p.toJson())
          .toList();
      result['custom_scenarios'] = state.customScenarios
          .map(_serializeScenario)
          .toList();
    }
    return naiAgentTextResult(result);
  }

  // ==================== 1b. persona_manage ====================
  Map<String, dynamic> _handlePersonaManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final action = (params['action'] as String? ?? '').trim();

    switch (action) {
      case 'list':
        return naiAgentTextResult({
          'ok': true,
          'count': state.personas.length,
          'default_persona_id': state.defaultPersona?.id,
          'personas': state.personas.map(_serializePersona).toList(),
        });

      case 'get':
        final id = (params['id'] as String? ?? '').trim();
        final found = state.personas.where((p) => p.id == id).firstOrNull;
        if (found == null) {
          throw NaiAgentToolError('not_found', 'Persona not found: $id');
        }
        return naiAgentTextResult({
          'ok': true,
          'persona': _serializePersona(found),
        });

      case 'create':
        final name = (params['name'] as String? ?? '').trim();
        if (name.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'name is required for persona_manage create.',
          );
        }
        final created = ctrl.createPersona(
          name: name,
          kind: TextPersonaKind.fromName(params['kind'] as String?),
          summary: (params['summary'] as String? ?? '').trim(),
          description: (params['description'] as String? ?? '').trim(),
          povHint: (params['pov_hint'] as String? ?? '').trim(),
          sayTone: (params['say_tone'] as String? ?? '').trim(),
          subHint: (params['sub_hint'] as String? ?? '').trim(),
          visualPrompt: (params['visual_prompt'] as String? ?? '').trim(),
          isDefault: params['is_default'] == true,
        );
        return naiAgentTextResult({
          'ok': true,
          'persona': _serializePersona(created),
        });

      case 'update':
        final id = (params['id'] as String? ?? '').trim();
        final existing = state.personas.where((p) => p.id == id).firstOrNull;
        if (existing == null) {
          throw NaiAgentToolError('not_found', 'Persona not found: $id');
        }
        final updated = existing.copyWith(
          name: params.containsKey('name')
              ? (params['name'] as String? ?? existing.name).trim()
              : null,
          kind: params.containsKey('kind')
              ? TextPersonaKind.fromName(params['kind'] as String?)
              : null,
          summary: params.containsKey('summary')
              ? (params['summary'] as String? ?? '').trim()
              : null,
          description: params.containsKey('description')
              ? (params['description'] as String? ?? '').trim()
              : null,
          povHint: params.containsKey('pov_hint')
              ? (params['pov_hint'] as String? ?? '').trim()
              : null,
          sayTone: params.containsKey('say_tone')
              ? (params['say_tone'] as String? ?? '').trim()
              : null,
          subHint: params.containsKey('sub_hint')
              ? (params['sub_hint'] as String? ?? '').trim()
              : null,
          visualPrompt: params.containsKey('visual_prompt')
              ? (params['visual_prompt'] as String? ?? '').trim()
              : null,
          isDefault: params['is_default'] as bool?,
        );
        ctrl.updatePersona(updated);
        final persisted =
            _readState().personas.where((p) => p.id == id).firstOrNull ??
            updated;
        return naiAgentTextResult({
          'ok': true,
          'persona': _serializePersona(persisted),
        });

      case 'delete':
        final id = (params['id'] as String? ?? '').trim();
        if (!state.personas.any((p) => p.id == id)) {
          throw NaiAgentToolError('not_found', 'Persona not found: $id');
        }
        ctrl.deletePersona(id);
        return naiAgentTextResult({'ok': true, 'deleted_id': id});

      case 'set_default':
        final id = (params['id'] as String?)?.trim();
        if (id != null &&
            id.isNotEmpty &&
            !state.personas.any((p) => p.id == id)) {
          throw NaiAgentToolError('not_found', 'Persona not found: $id');
        }
        ctrl.setDefaultPersona(id != null && id.isNotEmpty ? id : null);
        return naiAgentTextResult({
          'ok': true,
          'default_persona_id': _readState().defaultPersona?.id,
        });

      case 'bind_story':
        final story = _requireStory(params['story_id'] as String?);
        final rawPid = (params['persona_id'] ?? params['id']) as String?;
        final pid = rawPid?.trim();
        if (pid != null && pid.isNotEmpty) {
          final targetPersona = state.personas
              .where((p) => p.id == pid)
              .firstOrNull;
          if (targetPersona == null) {
            throw NaiAgentToolError('not_found', 'Persona not found: $pid');
          }
          if (targetPersona.isEntity) {
            throw const NaiAgentToolError(
              'invalid_args',
              'Cannot bind an entity as player protagonist {{user}}; use mount_story instead.',
            );
          }
        }
        ctrl.bindStoryPersona(
          story.id,
          pid != null && pid.isNotEmpty ? pid : null,
        );
        final updatedStory = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': updatedStory.id,
          'persona_id': updatedStory.personaId,
          'mounted_persona_ids': updatedStory.mountedPersonaIds,
          'story_version': storyVersionOf(updatedStory),
        });

      case 'mount_story':
      case 'unmount_story':
        final story = _requireStory(params['story_id'] as String?);
        final pid = ((params['persona_id'] ?? params['id']) as String? ?? '')
            .trim();
        if (pid.isEmpty || !state.personas.any((p) => p.id == pid)) {
          throw NaiAgentToolError('not_found', 'Persona not found: $pid');
        }
        final alreadyMounted = story.mountedPersonaIds.contains(pid);
        if ((action == 'mount_story' && !alreadyMounted) ||
            (action == 'unmount_story' && alreadyMounted)) {
          ctrl.toggleStoryMountedPersona(story.id, pid);
        }
        final updatedStory = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': updatedStory.id,
          'mounted_persona_ids': updatedStory.mountedPersonaIds,
          'story_version': storyVersionOf(updatedStory),
        });

      default:
        throw NaiAgentToolError(
          'invalid_action',
          'Unsupported persona_manage action: $action',
        );
    }
  }

  // ==================== 2. lorebook_manage ====================
  Map<String, dynamic> _handleLorebookManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final action = (params['action'] as String? ?? '').trim();

    switch (action) {
      case 'list':
        final q = (params['query'] as String? ?? '').trim().toLowerCase();
        final listScope = (params['scope'] as String? ?? '').trim();
        final filterGroupId = (params['group_id'] as String?)?.trim();
        final filterStoryId = (params['story_id'] as String?)?.trim();
        final scopedStory = filterStoryId != null && filterStoryId.isNotEmpty
            ? _findStory(filterStoryId)
            : (listScope == 'active_story' ? state.activeStory : null);

        final filtered = state.lorebooks.where((e) {
          if (filterGroupId != null && filterGroupId.isNotEmpty) {
            if (e.groupId != filterGroupId) return false;
          } else if (listScope == 'unassigned') {
            if (!e.isUnassigned) return false;
          } else if (scopedStory != null) {
            if (!e.appliesToStory(scopedStory)) return false;
          } else if (filterStoryId != null && filterStoryId.isNotEmpty) {
            if (e.storyId != filterStoryId) return false;
          }
          if (q.isEmpty) return true;
          return e.name.toLowerCase().contains(q) ||
              e.keys.any((k) => k.toLowerCase().contains(q));
        });
        return naiAgentTextResult({
          'ok': true,
          'count': filtered.length,
          if (scopedStory != null)
            'categories': scopedStory.lorebookCategories
          else if (filterGroupId != null && filterGroupId.isNotEmpty)
            'categories':
                state.lorebookGroups
                    .where((g) => g.id == filterGroupId)
                    .firstOrNull
                    ?.lorebookCategories ??
                LorebookCategories.defaultCategories
          else if (listScope == 'unassigned')
            'categories': state.generalAssets.lorebookCategories,
          'entries': filtered.map((e) => _serializeLorebook(e)).toList(),
        });

      case 'read':
        final id = (params['id'] as String? ?? '').trim();
        final found = state.lorebooks.where((e) => e.id == id).firstOrNull;
        if (found == null) {
          throw NaiAgentToolError('not_found', 'Lorebook entry not found: $id');
        }
        return naiAgentTextResult({
          'ok': true,
          'entry': _serializeLorebook(found),
        });

      case 'create':
        final name = (params['name'] as String? ?? '').trim();
        final keys = ((params['keys'] as List?) ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final content = (params['content'] as String? ?? '').trim();
        if (name.isEmpty || content.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'name and content are required for lorebook create.',
          );
        }
        final groupId = (params['group_id'] as String?)?.trim();
        final hasGroup = groupId != null && groupId.isNotEmpty;
        final hasExplicitStory = params.containsKey('story_id');
        final targetStoryId = hasGroup
            ? null
            : (hasExplicitStory
                  ? params['story_id'] as String?
                  : state.activeStory?.id);
        final created = ctrl.addLorebook(
          name: name,
          keys: keys,
          content: content,
          storyId: targetStoryId,
          groupId: hasGroup ? groupId : null,
          enabled: params['enabled'] != false,
          category: LorebookCategories.normalize(params['category'] as String?),
          iconName: params['icon'] as String?,
          triggerMode: LorebookTriggerMode.fromName(
            params['trigger_mode'] as String?,
          ),
          secondaryKeys: _parseStringList(params['secondary_keys']),
          selectiveLogic: LorebookSelectiveLogic.fromName(
            params['selective_logic'],
          ),
          caseSensitive: params['case_sensitive'] == true,
          matchWholeWords: params['match_whole_words'] == true,
          useRegex: params['use_regex'] == true,
          priority: (params['priority'] as num?)?.toInt() ?? 100,
          sticky: ((params['sticky'] as num?)?.toInt() ?? 0).clamp(0, 99),
          cooldown: ((params['cooldown'] as num?)?.toInt() ?? 0).clamp(0, 99),
          delay: ((params['delay'] as num?)?.toInt() ?? 0).clamp(0, 999),
          excludeRecursion: params['exclude_recursion'] == true,
          preventRecursion: params['prevent_recursion'] == true,
          delayUntilRecursion: params['delay_until_recursion'] == true,
          highlightInProse: params['highlight_in_prose'] as bool?,
        );
        return naiAgentTextResult({
          'ok': true,
          'entry': _serializeLorebook(created),
        });

      case 'batch_create':
        final rawEntries = params['entries'];
        if (rawEntries is! List || rawEntries.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'entries array is required for batch_create.',
          );
        }
        final defaultGroupId = (params['group_id'] as String?)?.trim();
        final hasDefaultStory = params.containsKey('story_id');
        final defaultStoryId = hasDefaultStory
            ? params['story_id'] as String?
            : state.activeStory?.id;
        final created = <TextLorebookEntry>[];
        for (final item in rawEntries) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final name = (map['name'] as String? ?? '').trim();
          final content = (map['content'] as String? ?? '').trim();
          final keys = _parseStringList(map['keys']);
          if (name.isEmpty || content.isEmpty) continue;
          final itemGroup = map.containsKey('group_id')
              ? (map['group_id'] as String?)?.trim()
              : defaultGroupId;
          final hasItemGroup = itemGroup != null && itemGroup.isNotEmpty;
          final itemStory = hasItemGroup
              ? null
              : (map.containsKey('story_id')
                    ? map['story_id'] as String?
                    : defaultStoryId);
          created.add(
            ctrl.addLorebook(
              name: name,
              keys: keys,
              content: content,
              enabled: map['enabled'] != false,
              storyId: itemStory,
              groupId: hasItemGroup ? itemGroup : null,
              category: LorebookCategories.normalize(map['category'] as String?),
              iconName: map['icon'] as String?,
              triggerMode: LorebookTriggerMode.fromName(
                map['trigger_mode'] as String?,
              ),
              secondaryKeys: _parseStringList(map['secondary_keys']),
              selectiveLogic: LorebookSelectiveLogic.fromName(
                map['selective_logic'],
              ),
              caseSensitive: map['case_sensitive'] == true,
              matchWholeWords: map['match_whole_words'] == true,
              useRegex: map['use_regex'] == true,
              priority: (map['priority'] as num?)?.toInt() ?? 100,
              sticky: ((map['sticky'] as num?)?.toInt() ?? 0).clamp(0, 99),
              cooldown: ((map['cooldown'] as num?)?.toInt() ?? 0).clamp(0, 99),
              delay: ((map['delay'] as num?)?.toInt() ?? 0).clamp(0, 999),
              excludeRecursion: map['exclude_recursion'] == true,
              preventRecursion: map['prevent_recursion'] == true,
              delayUntilRecursion: map['delay_until_recursion'] == true,
              highlightInProse: map['highlight_in_prose'] as bool?,
            ),
          );
        }
        return naiAgentTextResult({
          'ok': true,
          'created_count': created.length,
          'entries': created.map((e) => _serializeLorebook(e)).toList(),
        });

      case 'update':
        final id = (params['id'] as String? ?? '').trim();
        final existing = state.lorebooks.where((e) => e.id == id).firstOrNull;
        if (existing == null) {
          throw NaiAgentToolError('not_found', 'Lorebook entry not found: $id');
        }
        final nextGroupRaw = params.containsKey('group_id')
            ? (params['group_id'] as String?)?.trim()
            : null;
        final assigningGroup = nextGroupRaw != null && nextGroupRaw.isNotEmpty;
        final nextStoryRaw = params.containsKey('story_id')
            ? (params['story_id'] as String?)?.trim()
            : null;
        final assigningStory = nextStoryRaw != null && nextStoryRaw.isNotEmpty;

        final updated = _applyLoreAdvancedFields(
          existing.copyWith(
            name: params.containsKey('name')
                ? (params['name'] as String? ?? existing.name).trim()
                : null,
            keys: params.containsKey('keys')
                ? List.unmodifiable(_parseStringList(params['keys']))
                : null,
            content: params.containsKey('content')
                ? (params['content'] as String? ?? existing.content).trim()
                : null,
            enabled: params['enabled'] as bool?,
            storyId: assigningGroup
                ? null
                : (assigningStory ? nextStoryRaw : null),
            clearStoryId:
                assigningGroup ||
                (params.containsKey('story_id') && !assigningStory),
            groupId: assigningStory
                ? null
                : (assigningGroup ? nextGroupRaw : null),
            clearGroupId:
                assigningStory ||
                (params.containsKey('group_id') && !assigningGroup),
          ),
          params,
        );
        ctrl.updateLorebook(updated);
        return naiAgentTextResult({
          'ok': true,
          'entry': _serializeLorebook(updated),
        });

      case 'batch_move':
        final rawIds = params['ids'];
        if (rawIds is! List || rawIds.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'ids array is required for batch_move.',
          );
        }
        final ids = rawIds
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (ids.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'At least one entry id is required for batch_move.',
          );
        }
        final targetGroup = (params['group_id'] as String?)?.trim();
        final targetStory = (params['story_id'] as String?)?.trim();
        ctrl.batchMoveLorebooks(
          ids,
          storyId: targetStory,
          groupId: targetGroup,
        );
        return naiAgentTextResult({
          'ok': true,
          'moved_count': ids.length,
          'story_id': (targetGroup != null && targetGroup.isNotEmpty)
              ? null
              : targetStory,
          'group_id': targetGroup,
        });

      case 'toggle':
        final id = (params['id'] as String? ?? '').trim();
        final existing = state.lorebooks.where((e) => e.id == id).firstOrNull;
        if (existing == null) {
          throw NaiAgentToolError('not_found', 'Lorebook entry not found: $id');
        }
        ctrl.toggleLorebook(id);
        return naiAgentTextResult({
          'ok': true,
          'id': id,
          'enabled': !existing.enabled,
        });

      case 'delete':
        final id = (params['id'] as String? ?? '').trim();
        final exists = state.lorebooks.any((e) => e.id == id);
        if (!exists) {
          throw NaiAgentToolError('not_found', 'Lorebook entry not found: $id');
        }
        ctrl.deleteLorebook(id);
        return naiAgentTextResult({'ok': true, 'deleted_id': id});

      case 'set_categories':
        final rawCats = params['categories'];
        if (rawCats is! List) {
          throw const NaiAgentToolError(
            'invalid_args',
            'categories array is required for set_categories.',
          );
        }
        final targetGroupId = (params['group_id'] as String?)?.trim();
        final hasGroup = targetGroupId != null && targetGroupId.isNotEmpty;
        final hasExplicitStory = params.containsKey('story_id');
        final rawStoryId = (params['story_id'] as String?)?.trim();
        final targetStoryId = hasGroup
            ? null
            : (hasExplicitStory
                  ? (rawStoryId != null && rawStoryId.isNotEmpty
                        ? rawStoryId
                        : null)
                  : state.activeStory?.id);
        final nextCats = LorebookCategories.normalizeList(
          rawCats.map((e) => e.toString()),
        );
        final prevCats = hasGroup
            ? (state.lorebookGroups
                      .where((g) => g.id == targetGroupId)
                      .firstOrNull
                      ?.lorebookCategories ??
                  const <String>[])
            : (targetStoryId != null
                  ? (_findStory(targetStoryId)?.lorebookCategories ??
                        const <String>[])
                  : state.generalAssets.lorebookCategories);
        final deleted = prevCats.where((c) => !nextCats.contains(c)).toSet();
        Map<String, String>? categoryIcons;
        if (params['category_icons'] is Map) {
          categoryIcons = {
            for (final entry in (params['category_icons'] as Map).entries)
              entry.key.toString(): entry.value.toString(),
          };
        }
        ctrl.updateLorebookCategories(
          storyId: targetStoryId,
          groupId: hasGroup ? targetGroupId : null,
          categories: nextCats,
          categoryIcons: categoryIcons,
          deleted: deleted,
        );
        return naiAgentTextResult({
          'ok': true,
          if (targetStoryId != null) 'story_id': targetStoryId,
          if (hasGroup) 'group_id': targetGroupId,
          'categories': nextCats,
          if (categoryIcons != null)
            'category_icons': LorebookCategories.normalizeIconMap(categoryIcons),
        });

      case 'analyze':
        final story = _findStory(params['story_id'] as String?);
        final scopedEntries = story != null
            ? state.lorebooks
                  .where((e) => e.appliesToStory(story))
                  .toList(growable: false)
            : state.lorebooks;
        final triggeredIds = <String>{};
        var triggeredTokens = 0;
        if (story != null) {
          final model = ctrl.resolveModelOption(story);
          final triggered = story.isThirdPartyEngine
              ? ThirdPartyContextStats.compute(
                  story: story,
                  availableLorebooks: state.lorebooks,
                  contextWindow: state.piContextWindow ?? model.contextLimit,
                ).triggeredLorebooks
              : TextContextAssembly.assemble(
                  story: story,
                  availableLorebooks: state.lorebooks,
                  contextBudget: model.contextLimit,
                ).triggeredLorebooks;
          for (final e in triggered) {
            triggeredIds.add(e.id);
            triggeredTokens += e.estimatedTokens;
          }
        }
        final warnings = <Map<String, dynamic>>[];
        final keyOwners = <String, List<String>>{};
        for (final e in scopedEntries) {
          if (e.estimatedTokens > 320) {
            warnings.add({
              'type': 'oversized_entry',
              'id': e.id,
              'name': e.name,
              'tokens': e.estimatedTokens,
            });
          }
          for (final k in e.keys) {
            final norm = k.trim().toLowerCase();
            if (norm.length <= 1) {
              warnings.add({
                'type': 'overly_short_key',
                'id': e.id,
                'name': e.name,
                'key': k,
              });
            }
            keyOwners.putIfAbsent(norm, () => []).add(e.name);
          }
        }
        for (final entry in keyOwners.entries) {
          if (entry.value.length > 1) {
            warnings.add({
              'type': 'duplicate_key',
              'key': entry.key,
              'entries': entry.value,
            });
          }
        }
        return naiAgentTextResult({
          'ok': true,
          'story_id': story?.id,
          'engine': story?.engine.name,
          'total_entries': scopedEntries.length,
          'library_total_entries': state.lorebooks.length,
          'triggered_count': triggeredIds.length,
          'triggered_tokens': triggeredTokens,
          'entries': scopedEntries
              .map(
                (e) => _serializeLorebook(
                  e,
                  triggered: triggeredIds.contains(e.id),
                ),
              )
              .toList(),
          'warnings': warnings,
        });

      default:
        throw NaiAgentToolError(
          'invalid_action',
          'Unsupported lorebook_manage action: $action',
        );
    }
  }

  // ==================== 2b. lorebook_group_manage ====================
  Map<String, dynamic> _handleLorebookGroupManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final action = (params['action'] as String? ?? '').trim();

    switch (action) {
      case 'list':
        return naiAgentTextResult({
          'ok': true,
          'count': state.lorebookGroups.length,
          'groups': state.lorebookGroups
              .map((g) => _serializeLorebookGroup(g, state.lorebooks))
              .toList(),
        });

      case 'create':
        final name = (params['name'] as String? ?? '').trim();
        if (name.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'name is required for lorebook_group_manage create.',
          );
        }
        final created = ctrl.addLorebookGroup(
          name: name,
          description: (params['description'] as String? ?? '').trim(),
        );
        return naiAgentTextResult({
          'ok': true,
          'group': _serializeLorebookGroup(created, _readState().lorebooks),
        });

      case 'update':
        final id = (params['id'] as String? ?? '').trim();
        final existing = state.lorebookGroups
            .where((g) => g.id == id)
            .firstOrNull;
        if (existing == null) {
          throw NaiAgentToolError('not_found', 'Lorebook group not found: $id');
        }
        final updated = existing.copyWith(
          name: params.containsKey('name')
              ? (params['name'] as String? ?? existing.name).trim()
              : null,
          description: params.containsKey('description')
              ? (params['description'] as String? ?? '').trim()
              : null,
        );
        ctrl.updateLorebookGroup(updated);
        return naiAgentTextResult({
          'ok': true,
          'group': _serializeLorebookGroup(updated, _readState().lorebooks),
        });

      case 'delete':
        final id = (params['id'] as String? ?? '').trim();
        if (!state.lorebookGroups.any((g) => g.id == id)) {
          throw NaiAgentToolError('not_found', 'Lorebook group not found: $id');
        }
        ctrl.deleteLorebookGroup(id);
        return naiAgentTextResult({'ok': true, 'deleted_id': id});

      case 'attach_story':
      case 'detach_story':
        final id = (params['id'] as String? ?? '').trim();
        if (!state.lorebookGroups.any((g) => g.id == id)) {
          throw NaiAgentToolError('not_found', 'Lorebook group not found: $id');
        }
        final story = _requireStory(params['story_id'] as String?);
        final currentlyAttached = story.attachedLoreGroupIds.contains(id);
        final wantAttached = action == 'attach_story';
        if (currentlyAttached != wantAttached) {
          ctrl.toggleStoryAttachedLoreGroup(story.id, id);
        }
        final updatedStory = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': updatedStory.id,
          'group_id': id,
          'attached': updatedStory.attachedLoreGroupIds.contains(id),
          'attached_lore_group_ids': updatedStory.attachedLoreGroupIds,
        });

      default:
        throw NaiAgentToolError(
          'invalid_action',
          'Unsupported lorebook_group_manage action: $action',
        );
    }
  }

  // ==================== 3. scenario_manage ====================
  Map<String, dynamic> _handleScenarioManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final action = (params['action'] as String? ?? '').trim();
    final all = state.customScenarios;

    switch (action) {
      case 'list':
        return naiAgentTextResult({
          'ok': true,
          'count': all.length,
          'scenarios': all.map(_serializeScenario).toList(),
        });

      case 'read':
        final id = (params['id'] as String? ?? '').trim();
        final found = all.where((s) => s.id == id).firstOrNull;
        if (found == null) {
          throw NaiAgentToolError('not_found', 'Scenario not found: $id');
        }
        return naiAgentTextResult({
          'ok': true,
          'scenario': _serializeScenario(found),
        });

      case 'create':
      case 'update':
        final id = action == 'update'
            ? (params['id'] as String? ?? '').trim()
            : null;
        TextScenarioTemplate? existing;
        if (action == 'update') {
          existing = state.customScenarios.where((s) => s.id == id).firstOrNull;
          if (existing == null) {
            throw NaiAgentToolError(
              'not_found',
              'Scenario not found: $id',
            );
          }
        }
        final mode = params.containsKey('mode')
            ? TextStoryMode.fromName(params['mode'] as String?)
            : (existing?.mode ?? TextStoryMode.adventure);
        final title = params.containsKey('title')
            ? (params['title'] as String? ?? '').trim()
            : (existing?.title ?? '');
        if (title.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'title is required for scenario create/update.',
          );
        }
        final notesPatch = params['adventure_notes'];
        final advNotes = notesPatch is Map
            ? _applyAdventureNotesPatch(
                existing?.adventureNotes ?? const TextAdventureNotes(),
                Map<String, dynamic>.from(notesPatch),
              )
            : (existing?.adventureNotes ?? const TextAdventureNotes());
        final initialSuggestions = params.containsKey('initial_suggestions')
            ? _parseSuggestionsParam(params['initial_suggestions'])
            : (existing?.initialSuggestions ??
                  const <TextAdventureSuggestion>[]);
        final supportedEngines = params.containsKey('supported_engines')
            ? ((params['supported_engines'] as List?) ?? const [])
                .map((e) => _parseEngineParam(e))
                .whereType<TextStoryEngine>()
                .toSet()
                .toList()
            : (existing?.supportedEngines ??
                  const [
                    TextStoryEngine.officialNai,
                    TextStoryEngine.thirdParty,
                  ]);
        final normalizedEngines = supportedEngines.isEmpty
            ? const [TextStoryEngine.officialNai, TextStoryEngine.thirdParty]
            : supportedEngines;

        final saved = ctrl.saveCustomScenario(
          id: existing?.id,
          mode: mode,
          title: title,
          description: params.containsKey('description')
              ? (params['description'] as String? ?? '').trim()
              : (existing?.description ?? title),
          folder: params.containsKey('folder')
              ? (params['folder'] as String? ?? '').trim()
              : (existing?.folder ?? ''),
          genre: params.containsKey('genre')
              ? (params['genre'] as String? ?? '').trim()
              : (existing?.genre ?? ''),
          tags: params.containsKey('tags')
              ? (params['tags'] as String? ?? '').trim()
              : (existing?.tags ?? ''),
          memory: params.containsKey('memory')
              ? (params['memory'] as String? ?? '').trim()
              : (existing?.memory ?? ''),
          authorsNote: params.containsKey('authors_note')
              ? (params['authors_note'] as String? ?? '').trim()
              : (existing?.authorsNote ?? ''),
          opening: params.containsKey('opening')
              ? (params['opening'] as String? ?? '').trim()
              : (existing?.opening ?? ''),
          alternateOpenings: params.containsKey('alternate_openings')
              ? _parseStringList(params['alternate_openings'])
              : (existing?.alternateOpenings ?? const []),
          characterName: params.containsKey('character_name')
              ? (params['character_name'] as String? ?? '').trim()
              : (existing?.characterName ?? ''),
          linkedLoreGroupId: params.containsKey('linked_lore_group_id')
              ? (params['linked_lore_group_id'] as String?)?.trim()
              : existing?.linkedLoreGroupId,
          adventureNotes: advNotes,
          initialSuggestions: initialSuggestions,
          supportedEngines: normalizedEngines,
          boardBlueprint: params.containsKey('board_blueprint')
              ? (params['board_blueprint'] as String? ?? '').trim()
              : (existing?.boardBlueprint ?? ''),
        );
        return naiAgentTextResult({
          'ok': true,
          'scenario': _serializeScenario(saved),
        });

      case 'delete':
        final id = (params['id'] as String? ?? '').trim();
        if (!state.customScenarios.any((s) => s.id == id)) {
          throw NaiAgentToolError(
            'not_found',
            'Scenario not found: $id',
          );
        }
        ctrl.deleteCustomScenario(id);
        return naiAgentTextResult({'ok': true, 'deleted_id': id});

      case 'start_story':
        final id = (params['id'] as String? ?? '').trim();
        final found = all.where((s) => s.id == id).firstOrNull;
        if (found == null) {
          throw NaiAgentToolError('not_found', 'Scenario not found: $id');
        }
        var targetEngine = _parseEngineParam(params['engine']);
        final reqProvider = (params['provider_id'] as String? ?? '').trim();
        final reqModel = (params['model_id'] as String? ?? '').trim();
        if (targetEngine == null && reqProvider.isNotEmpty) {
          targetEngine = TextStoryEngine.thirdParty;
        }
        if (targetEngine != null && reqModel.isNotEmpty) {
          // 预检模型是否与引擎匹配，避免创建后再抛错留下半成品故事
          _resolveRequestedModel(
            ctrl,
            requiredEngine: targetEngine,
            modelId: reqModel,
            providerId: reqProvider,
          );
        }
        final targetFolderId = params.containsKey('folder_id')
            ? _resolveOptionalFolderId(params['folder_id'])
            : null;
        final created = ctrl.createFromScenario(
          found,
          engine: targetEngine,
          personaId: params.containsKey('persona_id')
              ? ((params['persona_id'] as String?) ?? '')
              : null,
          folderId: targetFolderId,
          openingIndex: (params['opening_index'] as num?)?.toInt() ?? 0,
        );
        _applyOptionalInitialModel(ctrl, created, params);
        final latest = _requireStory(created.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': latest.id,
          'story_version': storyVersionOf(latest),
          'title': latest.title,
          'folder_id': latest.folderId,
          'engine': latest.engine.name,
          'mode': latest.mode.name,
          'model_id': latest.modelId,
          if (latest.providerId != null) 'provider_id': latest.providerId,
        });

      default:
        throw NaiAgentToolError(
          'invalid_action',
          'Unsupported scenario_manage action: $action',
        );
    }
  }

  // ==================== 4. story_setup_update ====================
  Map<String, dynamic> _handleStorySetupUpdate(Map<String, dynamic> params) {
    final ctrl = _readController();
    final story = _requireStory(params['story_id'] as String?);
    _assertVersion(story, params['expected_version'] as String?);

    // 校验同引擎切模型（严格拒绝跨引擎修改）
    TextModelOption? nextModel;
    final reqModel = (params['model_id'] as String? ?? '').trim();
    if (reqModel.isNotEmpty) {
      nextModel = _resolveRequestedModel(
        ctrl,
        requiredEngine: story.engine,
        modelId: reqModel,
        providerId: params['provider_id'] as String?,
      );
    }

    final hasFolderId = params.containsKey('folder_id');
    final nextFolderId = hasFolderId
        ? _resolveOptionalFolderId(params['folder_id'])
        : story.folderId;

    final ignoredNaiFields = <String>[];
    final ignoredThirdPartyFields = <String>[];
    final notesPatch = params['adventure_notes'];
    final nextNotes = story.adventureNotes;
    if (story.isThirdPartyEngine) {
      if (params.containsKey('genre')) ignoredNaiFields.add('genre');
      if (params.containsKey('tags')) ignoredNaiFields.add('tags');
      if (notesPatch is Map) ignoredNaiFields.add('adventure_notes');
    } else {
      if (notesPatch is Map) {
        ignoredThirdPartyFields.add('adventure_notes');
      }
      if (params.containsKey('suggestions')) {
        ignoredThirdPartyFields.add('suggestions');
      }
      if (params.containsKey('prompt_modules')) {
        ignoredThirdPartyFields.add('prompt_modules');
      }
      if (params.containsKey('persona_id')) {
        ignoredThirdPartyFields.add('persona_id');
      }
    }

    final nextSuggestions = story.isThirdPartyEngine &&
            params.containsKey('suggestions')
        ? _parseSuggestionsParam(params['suggestions'])
        : story.suggestions;

    final hasParamChange =
        params.containsKey('system_prompt') ||
        params.containsKey('system_prompt_prefix') ||
        (story.isThirdPartyEngine && params.containsKey('prompt_modules')) ||
        params.containsKey('reasoning_effort') ||
        params.containsKey('keep_thinking_history') ||
        params.containsKey('auto_compaction_enabled') ||
        params.containsKey('send_third_party_sampling') ||
        params.containsKey('temperature') ||
        params.containsKey('top_p') ||
        params.containsKey('max_tokens') ||
        params.containsKey('stop_sequences');

    ctrl.updateStoryById(story.id, (s) {
      var nextParams = s.params;
      if (hasParamChange) {
        nextParams = nextParams.copyWith(
          systemPrompt: params.containsKey('system_prompt')
              ? (params['system_prompt'] as String? ?? '')
              : null,
          systemPromptPrefix: params.containsKey('system_prompt_prefix')
              ? (params['system_prompt_prefix'] as String? ?? '')
              : null,
          promptModules:
              s.isThirdPartyEngine && params.containsKey('prompt_modules')
              ? _parsePromptModulesParam(params['prompt_modules'])
              : null,
          reasoningEffort: params.containsKey('reasoning_effort')
              ? (params['reasoning_effort'] as String? ?? 'auto').trim()
              : null,
          keepThinkingHistory: params['keep_thinking_history'] as bool?,
          autoCompact: params['auto_compaction_enabled'] as bool?,
          sendThirdPartySampling: params['send_third_party_sampling'] as bool?,
          temperature: (params['temperature'] as num?)?.toDouble(),
          topP: (params['top_p'] as num?)?.toDouble(),
          maxTokens: (params['max_tokens'] as num?)?.toInt(),
          stopSequences: params.containsKey('stop_sequences')
              ? List.unmodifiable(
                  ((params['stop_sequences'] as List?) ?? const [])
                      .map((e) => e.toString().trim())
                      .where((e) => e.isNotEmpty),
                )
              : null,
        );
      }
      return s.copyWith(
        title: params.containsKey('title')
            ? (params['title'] as String? ?? s.title).trim()
            : null,
        folder: params.containsKey('folder')
            ? (params['folder'] as String? ?? '').trim()
            : null,
        folderId: hasFolderId ? nextFolderId : null,
        clearFolderId: hasFolderId && nextFolderId == null,
        mode: params.containsKey('mode')
            ? TextStoryMode.fromName(params['mode'] as String?)
            : null,
        genre: !s.isThirdPartyEngine && params.containsKey('genre')
            ? (params['genre'] as String? ?? '').trim()
            : null,
        tags: !s.isThirdPartyEngine && params.containsKey('tags')
            ? (params['tags'] as String? ?? '').trim()
            : null,
        memory: params.containsKey('memory')
            ? (params['memory'] as String? ?? '').trim()
            : null,
        authorsNote: params.containsKey('authors_note')
            ? (params['authors_note'] as String? ?? '').trim()
            : null,
        personaId: s.isThirdPartyEngine && params.containsKey('persona_id')
            ? ((params['persona_id'] as String?)?.trim().isNotEmpty == true
                  ? (params['persona_id'] as String).trim()
                  : null)
            : null,
        clearPersonaId:
            s.isThirdPartyEngine &&
            params.containsKey('persona_id') &&
            ((params['persona_id'] as String?)?.trim().isEmpty ?? true),
        loreTokenBudget: (params['lore_token_budget'] as num?)?.toInt().clamp(
          0,
          65536,
        ),
        loreScanDepth: (params['lore_scan_depth'] as num?)?.toInt().clamp(
          1,
          30,
        ),
        loreRecursiveScanning: params['lore_recursive_scanning'] as bool?,
        adventureNotes: nextNotes,
        suggestions: nextSuggestions,
        params: nextParams,
      );
    });

    if (nextModel != null) {
      ctrl.selectModelForStory(story.id, nextModel);
    } else if (hasParamChange) {
      ctrl.syncPiOptionsIfActive(story.id);
    }

    final updated = _requireStory(story.id);
    return naiAgentTextResult({
      'ok': true,
      'story_id': updated.id,
      'story_version': storyVersionOf(updated),
      'engine': updated.engine.name,
      'title': updated.title,
      'folder_id': updated.folderId,
      'mode': updated.mode.name,
      'model_id': updated.modelId,
      if (updated.providerId != null) 'provider_id': updated.providerId,
      if (updated.isThirdPartyEngine)
        'prompt_modules': updated.params.promptModules
            .map((m) => m.toJson())
            .toList(),
      if (ignoredNaiFields.isNotEmpty)
        'ignored_nai_only_fields': ignoredNaiFields,
      if (ignoredThirdPartyFields.isNotEmpty)
        'ignored_third_party_only_fields': ignoredThirdPartyFields,
    });
  }

  // ==================== 5. story_blocks_manage ====================
  Future<Map<String, dynamic>> _handleStoryBlocksManage(
    Map<String, dynamic> params,
  ) async {
    final ctrl = _readController();
    final action = (params['action'] as String? ?? '').trim();

    switch (action) {
      case 'create_story':
        final mode = TextStoryMode.fromName(params['mode'] as String?);
        final title = (params['title'] as String? ?? '').trim();
        final opening = (params['opening'] as String? ?? '').trim();
        var targetEngine = _parseEngineParam(params['engine']);
        final reqProvider = (params['provider_id'] as String? ?? '').trim();
        final reqModel = (params['model_id'] as String? ?? '').trim();
        if (targetEngine == null && reqProvider.isNotEmpty) {
          targetEngine = TextStoryEngine.thirdParty;
        }
        if (targetEngine != null && reqModel.isNotEmpty) {
          _resolveRequestedModel(
            ctrl,
            requiredEngine: targetEngine,
            modelId: reqModel,
            providerId: reqProvider,
          );
        }
        final targetFolderId = params.containsKey('folder_id')
            ? _resolveOptionalFolderId(params['folder_id'])
            : null;
        final created = ctrl.createStory(
          mode: mode,
          title: title,
          engine: targetEngine,
          opening: opening,
          folder: (params['folder'] as String? ?? '').trim(),
          folderId: targetFolderId,
          genre: (params['genre'] as String? ?? '').trim(),
          tags: (params['tags'] as String? ?? '').trim(),
          memory: (params['memory'] as String? ?? '').trim(),
          authorsNote: (params['authors_note'] as String? ?? '').trim(),
          personaId: params.containsKey('persona_id')
              ? ((params['persona_id'] as String?) ?? '')
              : null,
        );
        _applyOptionalInitialModel(ctrl, created, params);
        final latest = _requireStory(created.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': latest.id,
          'story_version': storyVersionOf(latest),
          'title': latest.title,
          'folder_id': latest.folderId,
          'engine': latest.engine.name,
          'mode': latest.mode.name,
          'model_id': latest.modelId,
          if (latest.providerId != null) 'provider_id': latest.providerId,
          'persona_id': latest.personaId,
          'block_count': latest.blocks.length,
        });

      case 'list_folders':
        final st = _readState();
        return naiAgentTextResult({
          'ok': true,
          'folders': [
            for (final f in st.folders) _serializeFolder(f, st.stories),
          ],
        });

      case 'create_folder':
        final name = (params['name'] as String? ?? '').trim();
        if (name.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'name is required for create_folder.',
          );
        }
        final createdFolder = ctrl.createFolder(
          name: name,
          iconName: (params['icon'] as String?)?.trim(),
        );
        return naiAgentTextResult({
          'ok': true,
          'folder': _serializeFolder(createdFolder, _readState().stories),
        });

      case 'update_folder':
        final folderId = (params['folder_id'] as String? ?? '').trim();
        if (folderId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'folder_id is required for update_folder.',
          );
        }
        final stBefore = _readState();
        if (!stBefore.folders.any((f) => f.id == folderId)) {
          throw NaiAgentToolError(
            'not_found',
            'Story folder not found: $folderId',
          );
        }
        final hasIcon = params.containsKey('icon');
        final rawIcon = (params['icon'] as String?)?.trim();
        ctrl.updateFolder(
          folderId,
          name: params.containsKey('name')
              ? (params['name'] as String? ?? '').trim()
              : null,
          iconName: hasIcon && rawIcon != null && rawIcon.isNotEmpty
              ? rawIcon
              : null,
          clearIconName: hasIcon && (rawIcon == null || rawIcon.isEmpty),
          collapsed: params['collapsed'] as bool?,
        );
        final stAfter = _readState();
        final updatedFolder = stAfter.folders.firstWhere(
          (f) => f.id == folderId,
        );
        return naiAgentTextResult({
          'ok': true,
          'folder': _serializeFolder(updatedFolder, stAfter.stories),
        });

      case 'delete_folder':
        final folderId = (params['folder_id'] as String? ?? '').trim();
        if (folderId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'folder_id is required for delete_folder.',
          );
        }
        final stBefore = _readState();
        final targetFolder = stBefore.folders
            .where((f) => f.id == folderId)
            .firstOrNull;
        if (targetFolder == null) {
          throw NaiAgentToolError(
            'not_found',
            'Story folder not found: $folderId',
          );
        }
        final affectedCount = stBefore.stories
            .where((s) => s.folderId == folderId)
            .length;
        ctrl.deleteFolder(folderId);
        return naiAgentTextResult({
          'ok': true,
          'deleted_folder_id': folderId,
          'name': targetFolder.name,
          'unfoldered_stories': affectedCount,
        });

      case 'assign_folder':
        final story = _requireStory(params['story_id'] as String?);
        final targetFolderId = _resolveOptionalFolderId(params['folder_id']);
        ctrl.moveStoryToFolder(story.id, targetFolderId);
        final latest = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': latest.id,
          'story_version': storyVersionOf(latest),
          'folder_id': latest.folderId,
        });

      case 'fork_story':
        final story = _requireStory(params['story_id'] as String?);
        final blockId = (params['block_id'] as String? ?? '').trim();
        if (blockId.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'block_id is required for fork_story.',
          );
        }
        if (!story.blocks.any((b) => b.id == blockId)) {
          throw NaiAgentToolError('not_found', 'Block not found: $blockId');
        }
        final forked = await ctrl.forkStoryFromBlock(
          blockId,
          storyId: story.id,
          title: (params['title'] as String?)?.trim(),
        );
        if (forked == null) {
          throw const NaiAgentToolError('fork_failed', 'Failed to fork story.');
        }
        return naiAgentTextResult({
          'ok': true,
          'story_id': forked.id,
          'story_version': storyVersionOf(forked),
          'title': forked.title,
          'engine': forked.engine.name,
          'forked_from_story_id': forked.forkedFromStoryId,
          'forked_at_block_index': forked.forkedAtBlockIndex,
          'block_count': forked.blocks.length,
        });

      case 'select_story':
        final id = (params['story_id'] as String? ?? '').trim();
        final target = _requireStory(id);
        ctrl.selectStory(target.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': target.id,
          'story_version': storyVersionOf(target),
          'engine': target.engine.name,
          'title': target.title,
        });

      case 'delete_story':
        final id = (params['story_id'] as String? ?? '').trim();
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_id is required for delete_story.',
          );
        }
        final target = _requireStory(id);
        if (params.containsKey('expected_version')) {
          _assertVersion(target, params['expected_version'] as String?);
        }
        ctrl.deleteStory(target.id);
        return naiAgentTextResult({
          'ok': true,
          'deleted_story_id': target.id,
          'title': target.title,
          'remaining_stories': _readState().stories.length,
        });

      case 'read_blocks':
        final story = _requireStory(params['story_id'] as String?);
        final offset = ((params['offset'] as num?)?.toInt() ?? 0).clamp(
          0,
          story.blocks.length,
        );
        final limit = ((params['limit'] as num?)?.toInt() ?? 20).clamp(1, 50);
        final end = (offset + limit).clamp(offset, story.blocks.length);
        return naiAgentTextResult({
          'ok': true,
          'story_id': story.id,
          'story_version': storyVersionOf(story),
          'total_blocks': story.blocks.length,
          'offset': offset,
          'blocks': [
            for (var i = offset; i < end; i++)
              _serializeBlock(story.blocks[i], i),
          ],
        });

      case 'append_block':
        final story = _requireStory(params['story_id'] as String?);
        _assertVersion(story, params['expected_version'] as String?);
        final text = (params['text'] as String? ?? '')
            .replaceFirst(RegExp(r'^[\r\n]+'), '')
            .trim();
        if (text.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'text is required for append_block.',
          );
        }
        final source = params.containsKey('source')
            ? TextBlockSource.fromName(params['source'] as String?)
            : TextBlockSource.ai;
        final blk = TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: source,
          branches: List.unmodifiable([text]),
          createdAt: DateTime.now(),
        );
        ctrl.updateStoryById(
          story.id,
          (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, blk])),
        );
        if (story.isThirdPartyEngine) {
          ctrl.recordPiPendingEdit(story.id, '', text);
        }
        final updated = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': updated.id,
          'story_version': storyVersionOf(updated),
          'block': _serializeBlock(blk, updated.blocks.length - 1),
        });

      case 'edit_block':
      case 'add_branch':
        final story = _requireStory(params['story_id'] as String?);
        _assertVersion(story, params['expected_version'] as String?);
        final blockId = (params['block_id'] as String? ?? '').trim();
        final text = (params['text'] as String? ?? '')
            .replaceFirst(RegExp(r'^[\r\n]+'), '')
            .trim();
        if (blockId.isEmpty || text.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'block_id and text are required.',
          );
        }
        final idx = story.blocks.indexWhere((b) => b.id == blockId);
        if (idx < 0) {
          throw NaiAgentToolError('not_found', 'Block not found: $blockId');
        }
        final previousText = story.blocks[idx].activeText;
        // 默认无损分支写入，保留旧稿以便随时切换对比
        final asBranch = action == 'add_branch' || params['as_branch'] != false;
        if (!asBranch && story.id == _readState().activeStoryId) {
          ctrl.editBlock(blockId, text);
        } else {
          ctrl.updateStoryById(story.id, (s) {
            final nextBlocks = [
              for (final b in s.blocks)
                if (b.id == blockId)
                  asBranch
                      ? b.copyWith(
                          branches: List.unmodifiable([...b.branches, text]),
                          branchIndex: b.branches.length,
                        )
                      : b.copyWith(
                          source: b.source == TextBlockSource.ai
                              ? TextBlockSource.edited
                              : b.source,
                          branches: List.unmodifiable([
                            for (var i = 0; i < b.branches.length; i++)
                              i == b.branchIndex ? text : b.branches[i],
                          ]),
                        )
                else
                  b,
            ];
            return s.copyWith(blocks: List.unmodifiable(nextBlocks));
          });
          ctrl.recordPiPendingEdit(story.id, previousText, text);
        }
        final updated = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': updated.id,
          'story_version': storyVersionOf(updated),
          'as_branch': asBranch,
          'block': _serializeBlock(updated.blocks[idx], idx),
        });

      case 'rewind':
        final story = _requireStory(params['story_id'] as String?);
        _assertVersion(story, params['expected_version'] as String?);
        final blockId = (params['block_id'] as String? ?? '').trim();
        final idx = story.blocks.indexWhere((b) => b.id == blockId);
        if (idx < 0) {
          throw NaiAgentToolError('not_found', 'Block not found: $blockId');
        }
        final dropped = story.blocks.length - (idx + 1);
        final prevActiveId = _readState().activeStoryId;
        if (story.id == prevActiveId) {
          ctrl.rewindToBlock(blockId);
        } else {
          // 若操作非活跃故事，先切过去用原生 rewindToBlock 同步清理 Pi 会话树与压缩检查点，再切回原活跃故事
          ctrl.selectStory(story.id);
          ctrl.rewindToBlock(blockId);
          if (prevActiveId != null && prevActiveId != story.id) {
            ctrl.selectStory(prevActiveId);
          }
        }
        final updated = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': updated.id,
          'story_version': storyVersionOf(updated),
          'dropped_blocks': dropped,
          'remaining_blocks': updated.blocks.length,
        });

      default:
        throw NaiAgentToolError(
          'invalid_action',
          'Unsupported story_blocks_manage action: $action',
        );
    }
  }

  // ==================== 6. preset_manage ====================
  Map<String, dynamic> _handlePresetManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final action = (params['action'] as String? ?? '').trim();

    switch (action) {
      case 'list':
        return naiAgentTextResult({
          'ok': true,
          'built_in': [
            {
              'id': 'default',
              'engine': TextStoryEngine.officialNai.name,
              'params': TextGenerationParams.defaultPreset.toJson(),
            },
            {
              'id': 'strict_gm',
              'engine': TextStoryEngine.officialNai.name,
              'params': TextGenerationParams.strictGm.toJson(),
            },
            {
              'id': 'creative',
              'engine': TextStoryEngine.officialNai.name,
              'params': TextGenerationParams.creative.toJson(),
            },
            {
              'id': 'pi_balanced',
              'engine': TextStoryEngine.thirdParty.name,
              'params': TextGenerationParams.piBalanced.toJson(),
            },
            {
              'id': 'pi_deep_rp',
              'engine': TextStoryEngine.thirdParty.name,
              'params': TextGenerationParams.piDeepRp.toJson(),
            },
          ],
          'custom': state.customPresets.map((p) => p.toJson()).toList(),
        });

      case 'create':
      case 'update':
        final id = action == 'update'
            ? (params['id'] as String? ?? '').trim()
            : null;
        TextSamplingPreset? existing;
        if (action == 'update') {
          existing = state.customPresets.where((p) => p.id == id).firstOrNull;
          if (existing == null) {
            throw NaiAgentToolError(
              'not_found',
              'Custom preset not found: $id',
            );
          }
        }
        final name = params.containsKey('name')
            ? (params['name'] as String? ?? '').trim()
            : (existing?.name ?? '');
        if (name.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'name is required for preset create/update.',
          );
        }
        final targetEngine =
            _parseEngineParam(params['engine']) ??
            existing?.engine ??
            state.activeStory?.engine ??
            TextStoryEngine.officialNai;
        final base =
            existing?.params ??
            (state.activeStory?.engine == targetEngine
                ? state.activeStory!.params
                : (targetEngine == TextStoryEngine.thirdParty
                      ? TextGenerationParams.piBalanced
                      : TextGenerationParams.defaultPreset));
        final rawThreshold = (params['auto_compaction_threshold'] as num?)
            ?.toDouble();
        final nextParams = base.copyWith(
          temperature: (params['temperature'] as num?)?.toDouble(),
          topP: (params['top_p'] as num?)?.toDouble(),
          maxTokens: (params['max_tokens'] as num?)?.toInt(),
          stopSequences: params.containsKey('stop_sequences')
              ? List.unmodifiable(
                  ((params['stop_sequences'] as List?) ?? const [])
                      .map((e) => e.toString().trim())
                      .where((e) => e.isNotEmpty),
                )
              : null,
          systemPrompt: params['system_prompt'] as String?,
          systemPromptPrefix: params['system_prompt_prefix'] as String?,
          reasoningEffort: params['reasoning_effort'] as String?,
          keepThinkingHistory: params['keep_thinking_history'] as bool?,
          autoCompact: params['auto_compaction_enabled'] as bool?,
          autoCompactThreshold: rawThreshold?.clamp(0.5, 0.95),
          sendThirdPartySampling: params['send_third_party_sampling'] as bool?,
          promptModules: params.containsKey('prompt_modules')
              ? List.unmodifiable([
                  for (final raw in (params['prompt_modules'] as List? ?? const []))
                    if (raw is Map)
                      TextPromptModule.fromJson(Map<String, dynamic>.from(raw)),
                ])
              : null,
        );
        final saved = ctrl.saveCustomPreset(
          id: existing?.id,
          name: name,
          description: params.containsKey('description')
              ? (params['description'] as String? ?? '').trim()
              : (existing?.description ?? ''),
          params: nextParams,
          engine: targetEngine,
        );
        return naiAgentTextResult({'ok': true, 'preset': saved.toJson()});

      case 'delete':
        final id = (params['id'] as String? ?? '').trim();
        if (!state.customPresets.any((p) => p.id == id)) {
          throw NaiAgentToolError('not_found', 'Custom preset not found: $id');
        }
        ctrl.deleteCustomPreset(id);
        return naiAgentTextResult({'ok': true, 'deleted_id': id});

      case 'apply':
        final id = (params['id'] as String? ?? '').trim();
        final story = _requireStory(null);
        TextGenerationParams? target;
        TextStoryEngine? presetEngine;
        if (id == 'default' || id == 'balanced') {
          target = TextGenerationParams.defaultPreset;
          presetEngine = TextStoryEngine.officialNai;
        } else if (id == 'strict_gm') {
          target = TextGenerationParams.strictGm;
          presetEngine = TextStoryEngine.officialNai;
        } else if (id == 'creative') {
          target = TextGenerationParams.creative;
          presetEngine = TextStoryEngine.officialNai;
        } else if (id == 'pi_balanced') {
          target = TextGenerationParams.piBalanced;
          presetEngine = TextStoryEngine.thirdParty;
        } else if (id == 'pi_deep_rp') {
          target = TextGenerationParams.piDeepRp;
          presetEngine = TextStoryEngine.thirdParty;
        } else {
          final custom = state.customPresets
              .where((p) => p.id == id)
              .firstOrNull;
          if (custom != null) {
            target = custom.params;
            presetEngine = custom.engine;
          }
        }
        if (target == null || presetEngine == null) {
          throw NaiAgentToolError('not_found', 'Preset not found: $id');
        }
        if (presetEngine != story.engine) {
          throw NaiAgentToolError(
            'unsupported_engine',
            'Preset "$id" belongs to ${presetEngine.name}, but active story '
                '"${story.title}" runs on ${story.engine.name}. '
                'Choose a matching ${story.engine.name} preset or use story_setup_update.',
          );
        }
        ctrl.applyPresetForActiveStory(presetEngine, target);
        final updated = _requireStory(story.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': updated.id,
          'engine': updated.engine.name,
          'applied_preset_id': id,
          'params': updated.params.toJson(),
        });

      default:
        throw NaiAgentToolError(
          'invalid_action',
          'Unsupported preset_manage action: $action',
        );
    }
  }
}
