import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/text_tool_catalog.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/services/text_studio_storage_service.dart';
import '../text_studio/text_story_gm_tools.dart';
import '../text_studio/text_studio_provider.dart';

/// Text Studio Agent 专用工具执行器（与生图 Agent 完全隔离）。
class NaiTextAgentTools {
  NaiTextAgentTools({
    required TextStudioController Function() readController,
    required TextStudioState Function() readState,
    SceneForgeExecutor? forgeScene,
    bool Function()? isAlive,
  }) : _readController = readController,
       _readState = readState,
       _forgeScene = forgeScene,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;

  final TextStudioController Function() _readController;
  final TextStudioState Function() _readState;
  final SceneForgeExecutor? _forgeScene;
  final bool Function() _isAlive;
  final _uuid = const Uuid();

  List<String> get domainToolNames => naiTextAgentDomainToolNames;

  /// 计算故事稳定乐观锁版本号（任意设定或段落改动均会刷新）。
  static String storyVersionOf(TextStory story) {
    final digest = sha1.convert(
      utf8.encode(
        jsonEncode({
          'id': story.id,
          'mode': story.mode.name,
          'title': story.title,
          'genre': story.genre,
          'tags': story.tags,
          'memory': story.memory,
          'authorsNote': story.authorsNote,
          'adventureNotes': story.adventureNotes.toJson(),
          'params': story.params.toJson(),
          'suggestions': story.suggestions.map((s) => s.toJson()).toList(),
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
      'lorebook_manage' => _handleLorebookManage(params),
      'scenario_manage' => _handleScenarioManage(params),
      'story_setup_update' => _handleStorySetupUpdate(params),
      'story_blocks_manage' => _handleStoryBlocksManage(params),
      'preset_manage' => _handlePresetManage(params),
      'story_board' => await _handleStoryBoard(params, cancellation),
      _ => throw NaiAgentToolError('unknown_tool', 'Unknown text tool: $name'),
    };
  }

  Future<Map<String, dynamic>> _handleStoryBoard(
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) {
    final story = _requireStory(params['story_id'] as String?);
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
    'estimated_tokens': e.estimatedTokens,
    if (triggered != null) 'triggered': triggered,
  };

  Map<String, dynamic> _serializeScenario(TextScenarioTemplate s) => {
    'id': s.id,
    'is_custom': s.isCustom,
    'mode': s.mode.name,
    'title': s.title,
    'description': s.description,
    'folder': s.folder,
    'genre': s.genre,
    'tags': s.tags,
    'memory': s.memory,
    'authors_note': s.authorsNote,
    'opening': s.opening,
    'adventure_notes': s.adventureNotes.toJson(),
    'initial_suggestions': s.initialSuggestions.map((e) => e.toJson()).toList(),
  };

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
    final state = _readState();
    final scope = (params['scope'] as String? ?? 'summary').trim();
    final story = _findStory(params['story_id'] as String?);
    final limit = ((params['block_limit'] as num?)?.toInt() ??
            (scope == 'summary' ? 4 : 12))
        .clamp(1, 50);

    Map<String, dynamic>? activeStoryJson;
    Map<String, dynamic>? budgetJson;
    var blocksJson = const <Map<String, dynamic>>[];

    if (story != null) {
      final ctrl = _readController();
      final model = ctrl.resolveModelOption(story);
      final assembly = TextContextAssembly.assemble(
        story: story,
        availableLorebooks: state.lorebooks,
        contextBudget: model.contextLimit,
      );
      activeStoryJson = {
        'story_id': story.id,
        'story_version': storyVersionOf(story),
        'mode': story.mode.name,
        'title': story.title,
        'folder': story.folder,
        'model_id': story.modelId,
        'provider_id': story.providerId,
        'is_official_nai_model': model.isOfficialNai,
        'genre': story.genre,
        'tags': story.tags,
        'memory': story.memory,
        'authors_note': story.authorsNote,
        'adventure_notes': story.adventureNotes.toJson(),
        'params': story.params.toJson(),
        'suggestions': story.suggestions.map((s) => s.toJson()).toList(),
        'total_blocks': story.blocks.length,
        'total_chars': story.totalCharacters,
      };
      budgetJson = {
        'total_tokens': assembly.totalTokens,
        'budget_tokens': assembly.contextBudget,
        'memory_tokens': assembly.memoryTokens,
        'lorebook_tokens': assembly.lorebookTokens,
        'story_tokens': assembly.storyTokens,
        'authors_note_tokens': assembly.authorsNoteTokens,
        'triggered_lorebooks': assembly.triggeredLorebooks
            .map((e) => {'id': e.id, 'name': e.name, 'tokens': e.estimatedTokens})
            .toList(),
      };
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
      'context_budget': budgetJson,
      'blocks': blocksJson,
      'stories': state.stories
          .map(
            (s) => {
              'story_id': s.id,
              'title': s.title,
              'mode': s.mode.name,
              'folder': s.folder,
              'block_count': s.blocks.length,
              'updated_at': s.updatedAt.toIso8601String(),
              'is_active': s.id == state.activeStory?.id,
            },
          )
          .toList(),
      'counts': {
        'stories': state.stories.length,
        'lorebooks': state.lorebooks.length,
        'custom_presets': state.customPresets.length,
        'built_in_scenarios': TextStudioStorageService.builtInScenarios.length,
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

  // ==================== 2. lorebook_manage ====================
  Map<String, dynamic> _handleLorebookManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final action = (params['action'] as String? ?? '').trim();

    switch (action) {
      case 'list':
        final q = (params['query'] as String? ?? '').trim().toLowerCase();
        final filtered = state.lorebooks.where((e) {
          if (q.isEmpty) return true;
          return e.name.toLowerCase().contains(q) ||
              e.keys.any((k) => k.toLowerCase().contains(q));
        });
        return naiAgentTextResult({
          'ok': true,
          'count': filtered.length,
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
        final hasExplicitStory = params.containsKey('story_id');
        final targetStoryId = groupId != null && groupId.isNotEmpty
            ? null
            : (hasExplicitStory
                  ? params['story_id'] as String?
                  : state.activeStory?.id);
        final created = ctrl.addLorebook(
          name: name,
          keys: keys,
          content: content,
          storyId: targetStoryId,
          groupId: groupId != null && groupId.isNotEmpty ? groupId : null,
        );
        if (params['enabled'] == false) {
          ctrl.toggleLorebook(created.id);
        }
        return naiAgentTextResult({
          'ok': true,
          'entry': _serializeLorebook(
            created.copyWith(enabled: params['enabled'] != false),
          ),
        });

      case 'batch_create':
        final rawEntries = params['entries'];
        if (rawEntries is! List || rawEntries.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'entries array is required for batch_create.',
          );
        }
        final batch =
            <
              ({
                String name,
                List<String> keys,
                String content,
                bool enabled,
                String? storyId,
              })
            >[];
        for (final item in rawEntries) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final name = (map['name'] as String? ?? '').trim();
          final content = (map['content'] as String? ?? '').trim();
          final keys = ((map['keys'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (name.isEmpty || content.isEmpty) continue;
          batch.add((
            name: name,
            keys: keys,
            content: content,
            enabled: map['enabled'] != false,
            storyId: map.containsKey('story_id')
                ? map['story_id'] as String?
                : state.activeStory?.id,
          ));
        }
        final created = ctrl.batchAddLorebooks(batch);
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
        final updated = existing.copyWith(
          name: params.containsKey('name')
              ? (params['name'] as String? ?? existing.name).trim()
              : null,
          keys: params.containsKey('keys')
              ? List.unmodifiable(
                  ((params['keys'] as List?) ?? const [])
                      .map((e) => e.toString().trim())
                      .where((e) => e.isNotEmpty),
                )
              : null,
          content: params.containsKey('content')
              ? (params['content'] as String? ?? existing.content).trim()
              : null,
          enabled: params['enabled'] as bool?,
          storyId: params.containsKey('story_id')
              ? params['story_id'] as String?
              : null,
          clearStoryId:
              params.containsKey('story_id') && params['story_id'] == null,
          groupId: params.containsKey('group_id')
              ? params['group_id'] as String?
              : null,
          clearGroupId:
              params.containsKey('group_id') && params['group_id'] == null,
        );
        ctrl.updateLorebook(updated);
        return naiAgentTextResult({
          'ok': true,
          'entry': _serializeLorebook(updated),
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

      case 'analyze':
        final story = state.activeStory;
        final triggeredIds = <String>{};
        var triggeredTokens = 0;
        if (story != null) {
          final assembly = TextContextAssembly.assemble(
            story: story,
            availableLorebooks: state.lorebooks,
          );
          for (final e in assembly.triggeredLorebooks) {
            triggeredIds.add(e.id);
            triggeredTokens += e.estimatedTokens;
          }
        }
        final warnings = <Map<String, dynamic>>[];
        final keyOwners = <String, List<String>>{};
        for (final e in state.lorebooks) {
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
          'total_entries': state.lorebooks.length,
          'triggered_count': triggeredIds.length,
          'triggered_tokens': triggeredTokens,
          'entries': state.lorebooks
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

  // ==================== 3. scenario_manage ====================
  Map<String, dynamic> _handleScenarioManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final state = _readState();
    final action = (params['action'] as String? ?? '').trim();
    final all = [
      ...TextStudioStorageService.builtInScenarios,
      ...state.customScenarios,
    ];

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
        final id = action == 'update' ? (params['id'] as String? ?? '').trim() : null;
        TextScenarioTemplate? existing;
        if (action == 'update') {
          existing = state.customScenarios.where((s) => s.id == id).firstOrNull;
          if (existing == null) {
            throw NaiAgentToolError(
              'not_found',
              'Custom scenario not found (built-in scenarios are read-only): $id',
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
            : (existing?.initialSuggestions ?? const <TextAdventureSuggestion>[]);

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
          adventureNotes: advNotes,
          initialSuggestions: initialSuggestions,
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
            'Custom scenario not found (built-in scenarios cannot be deleted): $id',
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
        final created = ctrl.createFromScenario(found);
        return naiAgentTextResult({
          'ok': true,
          'story_id': created.id,
          'story_version': storyVersionOf(created),
          'title': created.title,
          'mode': created.mode.name,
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

    final notesPatch = params['adventure_notes'];
    final nextNotes = notesPatch is Map
        ? _applyAdventureNotesPatch(
            story.adventureNotes,
            Map<String, dynamic>.from(notesPatch),
          )
        : story.adventureNotes;

    final nextSuggestions = params.containsKey('suggestions')
        ? _parseSuggestionsParam(params['suggestions'])
        : story.suggestions;

    ctrl.updateStoryById(story.id, (s) {
      return s.copyWith(
        title: params.containsKey('title')
            ? (params['title'] as String? ?? s.title).trim()
            : null,
        mode: params.containsKey('mode')
            ? TextStoryMode.fromName(params['mode'] as String?)
            : null,
        genre: params.containsKey('genre')
            ? (params['genre'] as String? ?? '').trim()
            : null,
        tags: params.containsKey('tags')
            ? (params['tags'] as String? ?? '').trim()
            : null,
        memory: params.containsKey('memory')
            ? (params['memory'] as String? ?? '').trim()
            : null,
        authorsNote: params.containsKey('authors_note')
            ? (params['authors_note'] as String? ?? '').trim()
            : null,
        adventureNotes: nextNotes,
        suggestions: nextSuggestions,
      );
    });

    final updated = _requireStory(story.id);
    return naiAgentTextResult({
      'ok': true,
      'story_id': updated.id,
      'story_version': storyVersionOf(updated),
      'title': updated.title,
      'mode': updated.mode.name,
      'adventure_notes': updated.adventureNotes.toJson(),
    });
  }

  // ==================== 5. story_blocks_manage ====================
  Map<String, dynamic> _handleStoryBlocksManage(Map<String, dynamic> params) {
    final ctrl = _readController();
    final action = (params['action'] as String? ?? '').trim();

    switch (action) {
      case 'create_story':
        final mode = TextStoryMode.fromName(params['mode'] as String?);
        final title = (params['title'] as String? ?? '').trim();
        final opening = (params['opening'] as String? ?? '').trim();
        final created = ctrl.createStory(
          mode: mode,
          title: title,
          opening: opening,
        );
        return naiAgentTextResult({
          'ok': true,
          'story_id': created.id,
          'story_version': storyVersionOf(created),
          'title': created.title,
          'block_count': created.blocks.length,
        });

      case 'select_story':
        final id = (params['story_id'] as String? ?? '').trim();
        final target = _requireStory(id);
        ctrl.selectStory(target.id);
        return naiAgentTextResult({
          'ok': true,
          'story_id': target.id,
          'story_version': storyVersionOf(target),
          'title': target.title,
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
        // 默认无损分支写入，保留旧稿以便随时切换对比
        final asBranch = action == 'add_branch' || params['as_branch'] != false;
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
        ctrl.updateStoryById(
          story.id,
          (s) => s.copyWith(
            blocks: List.unmodifiable(s.blocks.sublist(0, idx + 1)),
          ),
        );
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
            {'id': 'default', 'params': TextGenerationParams.defaultPreset.toJson()},
            {'id': 'strict_gm', 'params': TextGenerationParams.strictGm.toJson()},
            {'id': 'creative', 'params': TextGenerationParams.creative.toJson()},
          ],
          'custom': state.customPresets.map((p) => p.toJson()).toList(),
        });

      case 'create':
      case 'update':
        final id = action == 'update' ? (params['id'] as String? ?? '').trim() : null;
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
        final base =
            existing?.params ??
            state.activeStory?.params ??
            TextGenerationParams.defaultPreset;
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
          reasoningEffort: params['reasoning_effort'] as String?,
          sendThirdPartySampling: params['send_third_party_sampling'] as bool?,
        );
        final saved = ctrl.saveCustomPreset(
          id: existing?.id,
          name: name,
          description: params.containsKey('description')
              ? (params['description'] as String? ?? '').trim()
              : (existing?.description ?? ''),
          params: nextParams,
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
        if (id == 'default' || id == 'balanced') {
          target = TextGenerationParams.defaultPreset;
        } else if (id == 'strict_gm') {
          target = TextGenerationParams.strictGm;
        } else if (id == 'creative') {
          target = TextGenerationParams.creative;
        } else {
          target = state.customPresets
              .where((p) => p.id == id)
              .firstOrNull
              ?.params;
        }
        if (target == null) {
          throw NaiAgentToolError('not_found', 'Preset not found: $id');
        }
        ctrl.updateParams(target);
        return naiAgentTextResult({
          'ok': true,
          'story_id': story.id,
          'applied_preset_id': id,
          'params': target.toJson(),
        });

      default:
        throw NaiAgentToolError(
          'invalid_action',
          'Unsupported preset_manage action: $action',
        );
    }
  }
}
