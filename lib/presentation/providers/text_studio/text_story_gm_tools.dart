import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/models/text_studio/text_studio_models.dart';

/// 第三方 Pi `story_gm` 引擎直连工具执行器（`story_board` + 严格单故事隔离的 `lorebook_manage`）。
///
/// 通过回调解耦状态读写，既可直接对接 `TextStudioController`，也便于单测独立验证。
class TextStoryGmTools {
  TextStoryGmTools({
    required this.storyId,
    required TextStory? Function(String storyId) readStory,
    required List<TextLorebookEntry> Function() readLorebooks,
    required void Function(String storyId, TextStoryBoardCard card)
    upsertBoardCard,
    required bool Function(String storyId, String cardId) removeBoardCard,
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
    bool Function()? isAlive,
  }) : _readStory = readStory,
       _readLorebooks = readLorebooks,
       _upsertBoardCard = upsertBoardCard,
       _removeBoardCard = removeBoardCard,
       _addLorebook = addLorebook,
       _updateLorebook = updateLorebook,
       _deleteLorebook = deleteLorebook,
       _isAlive = isAlive ?? _alwaysAlive;

  static bool _alwaysAlive() => true;

  final String storyId;
  final TextStory? Function(String storyId) _readStory;
  final List<TextLorebookEntry> Function() _readLorebooks;
  final void Function(String storyId, TextStoryBoardCard card) _upsertBoardCard;
  final bool Function(String storyId, String cardId) _removeBoardCard;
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
  final bool Function() _isAlive;

  Future<Map<String, dynamic>> execute(
    String name,
    Map<String, dynamic> params,
    NaiAgentCancellation cancellation,
  ) async {
    cancellation.check();
    if (!_isAlive()) {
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
      'story_board' => _handleStoryBoard(story, params),
      'lorebook_manage' => _handleLorebookManage(story, params),
      _ => throw NaiAgentToolError(
        'unknown_tool',
        'Unknown story_gm tool: $name',
      ),
    };
  }

  Map<String, dynamic> _serializeCard(TextStoryBoardCard card) => {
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

      case 'set_card':
        final rawId = (params['id'] as String? ?? '').trim();
        final rawTitle = (params['title'] as String? ?? '').trim();
        final id = rawId.isNotEmpty
            ? rawId
            : _slugifyCardId(rawTitle);
        if (id.isEmpty) {
          throw const NaiAgentToolError(
            'invalid_args',
            'story_board set_card requires id or title.',
          );
        }
        final existing = story.boardCards
            .where((c) => c.id == id)
            .firstOrNull;
        final title = rawTitle.isNotEmpty
            ? rawTitle
            : (existing?.title ?? id);
        final rawKind = (params['kind'] as String? ?? '').trim();
        final kind = rawKind.isNotEmpty
            ? TextStoryBoardCardKind.fromName(rawKind)
            : _inferCardKind(params, existing?.kind);

        var text = existing?.text ?? '';
        var items = existing?.items ?? const <String>[];
        var entries = existing?.entries ?? const <String, String>{};
        var checked = existing?.checked ?? const <bool>[];

        switch (kind) {
          case TextStoryBoardCardKind.text:
            final nextText = (params['content'] ?? params['text'])?.toString();
            if (nextText != null) text = nextText.trim();
            items = const [];
            entries = const {};
            checked = const [];
          case TextStoryBoardCardKind.tags:
            final rawTags = params['tags'] ?? params['items'];
            if (rawTags is List) {
              items = List.unmodifiable(
                rawTags
                    .map((e) => e is Map ? (e['text'] ?? '').toString() : e.toString())
                    .map((e) => e.trim())
                    .where((e) => e.isNotEmpty),
              );
            }
            text = '';
            entries = const {};
            checked = const [];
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
                    rawChecked != null && i < rawChecked.length && rawChecked[i] == true,
                  );
                }
              }
              items = List.unmodifiable(nextItems);
              checked = List.unmodifiable(nextChecked);
            }
            text = '';
            entries = const {};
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
          collapsed: existing?.collapsed ?? false,
          pinToContext: pinned,
          updatedAt: DateTime.now(),
        );
        _upsertBoardCard(story.id, card);
        return naiAgentTextResult({
          'ok': true,
          'action': 'set_card',
          'card': _serializeCard(card),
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
    'scope': e.storyId != null
        ? 'story'
        : (e.groupId != null ? 'shared_group' : 'unassigned'),
    if (e.storyId != null) 'story_id': e.storyId,
    if (e.groupId != null) 'group_id': e.groupId,
    'estimated_tokens': e.estimatedTokens,
  };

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
          final updated = existing.copyWith(
            name: rawName.isNotEmpty ? rawName : existing.name,
            keys: parsedKeys != null
                ? List.unmodifiable(parsedKeys)
                : existing.keys,
            content: rawContent.isNotEmpty ? rawContent : existing.content,
            enabled: enabled ?? existing.enabled,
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
        return naiAgentTextResult({
          'ok': true,
          'action': 'created',
          'entry': _serializeLorebook(created),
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
