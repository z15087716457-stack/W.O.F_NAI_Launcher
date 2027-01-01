import 'dart:convert';
import 'dart:ui' show Offset;

import 'package:path/path.dart' as p;

import '../../../core/nai_agent/agent_block_text.dart';
import '../../../core/nai_agent/attachment_manifest.dart';
import '../../providers/nai_agent/nai_agent_workspace_controller.dart';
import '../../ui/agent/agent_contract.dart';
import 'agent_param_diff.dart';
import 'agent_resources.dart';
import 'agent_settings_card.dart';
import 'agent_gallery_card.dart';
import 'agent_tag_hits.dart';
import 'agent_prompt_set_mapper.dart';

Map<String, dynamic> agentMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Map<String, dynamic>> agentMaps(Object? value) =>
    value is List ? value.whereType<Map>().map(agentMap).toList() : [];
int? agentInt(Object? value) => (value is num) ? value.toInt() : null;
Duration? agentDuration(Object? value) =>
    value is num ? Duration(milliseconds: value.toInt()) : null;
String agentToolName(String name) =>
    name.replaceFirst(RegExp(r'^mcp__nai_(?:studio|text)__'), '');
String agentMessageText(Map<String, dynamic> message) =>
    message['content'] is String
    ? message['content'] as String
    : agentMaps(message['content'])
          .where((p) => p['type'] == 'text')
          .map((p) => p['text'] ?? '')
          .join('\n');

/// Pretty, UTF-8 bounded tool detail, with image/binary payloads removed before
/// formatting (including nested MCP envelopes).
String? agentPretty(Object? value) {
  if (value == null) return null;
  Object? redact(Object? item) {
    if (item is Map) {
      return {
        for (final e in item.entries)
          e.key.toString():
              ([
                    'data',
                    'bytes',
                    'base64',
                    'image_base64',
                    'imageBytes',
                    'image',
                    'image_data',
                  ].contains(e.key) ||
                  e.value is List<int>)
              ? '[redacted]'
              : redact(e.value),
      };
    }
    if (item is List) return item.map(redact).toList();
    if (item is String &&
        (item.startsWith('data:image/') || item.length > 8192)) {
      return '[redacted]';
    }
    return item;
  }

  final text = const JsonEncoder.withIndent('  ').convert(redact(value));
  final bytes = utf8.encode(text);
  if (bytes.length <= 4096) return text;
  return '${utf8.decode(bytes.take(4090).toList(), allowMalformed: true)}…';
}

Map<String, dynamic> agentResultDetails(Map<String, dynamic> value) {
  Map<String, dynamic> unwrap(Map<String, dynamic> details) =>
      details['content'] is List && details['structuredContent'] is Map
      ? agentMap(details['structuredContent'])
      : details;
  if (value['structuredContent'] is Map) {
    return unwrap(agentMap(value['structuredContent']));
  }
  if (value['details'] is Map) {
    final details = agentMap(value['details']);
    return details['structuredContent'] is Map
        ? unwrap(agentMap(details['structuredContent']))
        : details;
  }
  // Some MCP transports retain only the text content envelope in history.
  for (final part in agentMaps(value['content'])) {
    if (part['type'] != 'text' || part['text'] is! String) continue;
    try {
      final decoded = jsonDecode(part['text'] as String);
      if (decoded is Map) return agentMap(decoded);
    } on FormatException {
      // Ordinary text is not a structured tool result.
    }
  }
  return {};
}

final _tagDiffCache = <(String, String), List<AgentDiffSegment>>{};

List<AgentDiffSegment> agentTagDiff(String before, String after) {
  final key = (before, after);
  final cached = _tagDiffCache[key];
  if (cached != null) return cached;
  List<String> tags(String value) =>
      value.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
  final old = tags(before), next = tags(after);
  // LCS retains duplicate tags and ordering, unlike a set difference. Bound
  // quadratic work for unusually large fields and fall back to whole text.
  if (old.length * next.length > 250000) {
    return [
      if (before.isNotEmpty) AgentDiffSegment(before, AgentDiffKind.removed),
      if (after.isNotEmpty) AgentDiffSegment(after, AgentDiffKind.added),
    ];
  }
  final table = List.generate(
    old.length + 1,
    (_) => List.filled(next.length + 1, 0),
  );
  for (var i = old.length - 1; i >= 0; i--) {
    for (var j = next.length - 1; j >= 0; j--) {
      table[i][j] = old[i] == next[j]
          ? 1 + table[i + 1][j + 1]
          : (table[i + 1][j] > table[i][j + 1]
                ? table[i + 1][j]
                : table[i][j + 1]);
    }
  }
  final result = <AgentDiffSegment>[];
  var i = 0, j = 0;
  void add(String text, AgentDiffKind kind) =>
      result.add(AgentDiffSegment('${result.isEmpty ? '' : ', '}$text', kind));
  while (i < old.length || j < next.length) {
    if (i < old.length && j < next.length && old[i] == next[j]) {
      add(next[j++], AgentDiffKind.same);
      i++;
    } else if (i < old.length &&
        (j == next.length || table[i + 1][j] >= table[i][j + 1])) {
      add(old[i++], AgentDiffKind.removed);
    } else {
      add(next[j++], AgentDiffKind.added);
    }
  }
  if (before.length + after.length <= 32768) {
    if (_tagDiffCache.length >= 128) {
      _tagDiffCache.remove(_tagDiffCache.keys.first);
    }
    _tagDiffCache[key] = List.unmodifiable(result);
    return _tagDiffCache[key]!;
  }
  return result;
}

/// Kept outside the UI so a stale / fabricated diff cannot write draft data.
class AgentDiffRestore {
  const AgentDiffRestore({
    required this.id,
    required this.version,
    required this.backup,
    required this.field,
    this.characterId,
    this.characterIndex,
    this.params = const [],
  });
  final String id, version, field;
  final Map<String, dynamic> backup;
  final String? characterId;
  final int? characterIndex;

  /// 参数卡（[field] == `params`）要写回的草稿键。
  final List<String> params;
}

class AgentThreadMapping {
  const AgentThreadMapping(
    this.turns,
    this.shelf,
    this.images,
    this.files,
    this.diffs, {
    this.estimatedAnlas,
    this.settings = const {},
    this.gallery = const {},
  });
  final List<AgentTurn> turns;
  final AgentShelfData shelf;
  final Map<String, AgentImage> images;
  final Map<String, String> files;
  final Map<String, AgentDiffRestore> diffs;
  final int? estimatedAnlas;
  final Map<String, AgentSettingsRestore> settings;
  final Map<String, AgentGalleryRestore> gallery;
}

/// Resolve UI image ids against this entry's exact content-part positions.
/// No string parsing: foreign-entry ids, stale ids and duplicates are rejected.
List<int>? agentUserImagePartIndexes(
  AgentChatRuntime runtime,
  String entryId,
  List<String> keepImages,
) {
  final message = runtime.userMessageForEntry(entryId);
  if (message == null || keepImages.toSet().length != keepImages.length) {
    return null;
  }
  final mi =
      runtime.displayHistoryOffset + runtime.displayMessages.indexOf(message);
  final ids = <String, int>{
    for (final (pi, part) in agentMaps(message['content']).indexed)
      if (part['type'] == 'image') '${runtime.chat.id}/turn/$mi/user/$pi': pi,
  };
  if (keepImages.any((id) => !ids.containsKey(id))) return null;
  final keep = keepImages.toSet();
  return [
    for (final e in ids.entries)
      if (keep.contains(e.key)) e.value,
  ];
}

class _CachedTurn {
  _CachedTurn({
    required this.version,
    required this.turnDraftVersion,
    required this.turnUndoneVersion,
    required this.spanMessages,
    required this.userTimestampKey,
    required this.userEntryId,
    required this.referencedResultIds,
    required this.toolResults,
    required this.toolResultStamps,
    required this.referencedToolIds,
    required this.toolEvents,
    required this.compactionKeys,
    required this.autoCompactionFlags,
    required this.isLast,
    required this.responding,
    required this.opening,
    required this.compacting,
    required this.detachedHistory,
    required this.pendingSends,
    required this.hasLiveStep,
    required this.waitingUser,
    required this.usedResources,
    required this.resourcesRevision,
    required this.hasDiff,
    required this.draftVersion,
    required this.hasSettings,
    required this.preferences,
    required this.hasGallery,
    required this.hasPromptSet,
    required this.undoIds,
    required this.undoFlags,
    required this.turn,
    required this.images,
    required this.turnFiles,
    required this.diffs,
    required this.settings,
    required this.gallery,
    required this.turnImages,
    required this.anlas,
  });

  final int version;
  final String? turnDraftVersion;
  final int turnUndoneVersion;
  final List<Map<String, dynamic>> spanMessages;
  final Object? userTimestampKey;
  final String? userEntryId;
  final List<Object?> referencedResultIds;
  final Map<Object?, Map<String, dynamic>?> toolResults;
  final Map<Object?, int> toolResultStamps;
  final List<Object?> referencedToolIds;
  final Map<Object?, Map<String, dynamic>?> toolEvents;
  final List<String> compactionKeys;
  final List<bool> autoCompactionFlags;
  final bool isLast, responding, opening, compacting, detachedHistory;
  final int pendingSends;
  final bool hasLiveStep, waitingUser;
  final bool usedResources;
  final int resourcesRevision;
  final bool hasDiff;
  final String? draftVersion;
  final bool hasSettings;
  final Map<String, Object?>? preferences;
  final bool hasGallery, hasPromptSet;
  final List<String> undoIds;
  final List<bool> undoFlags;
  final AgentTurn turn;
  final Map<String, AgentImage> images;
  final List<(String, String, AgentFile)> turnFiles;
  final Map<String, AgentDiffRestore> diffs;
  final Map<String, AgentSettingsRestore> settings;
  final Map<String, AgentGalleryRestore> gallery;
  final List<AgentImage> turnImages;
  final int anlas;
}

class _LastMapSnapshot {
  _LastMapSnapshot({
    required this.runtime,
    required this.chatId,
    required this.workspacePath,
    required this.offset,
    required this.messages,
    required this.toolResultStamps,
    required this.entryIds,
    required this.toolsSnapshot,
    required this.autoCompactions,
    required this.resourcesRevision,
    required this.responding,
    required this.opening,
    required this.compacting,
    required this.detachedHistory,
    required this.pendingSends,
    required this.draftVersion,
    required this.undoneVersion,
    required this.hasLiveStep,
    required this.waitingUser,
    required this.hasSettings,
    required this.preferences,
    required this.mapping,
  });

  final AgentChatRuntime runtime;
  final String chatId, workspacePath;
  final int offset;
  final List<Map<String, dynamic>> messages;
  final List<int> toolResultStamps;
  final Map<Object, String> entryIds;
  final Map<String, Map<String, dynamic>> toolsSnapshot;
  final Set<String> autoCompactions;
  final int resourcesRevision;
  final bool responding, opening, compacting, detachedHistory;
  final int pendingSends;
  final String? draftVersion;
  final int undoneVersion;
  final bool hasLiveStep, waitingUser;
  final bool hasSettings;
  final Map<String, Object?>? preferences;
  final AgentThreadMapping mapping;
}

class AgentThreadMapper {
  AgentThreadMapper(this.resources);
  final AgentResources resources;
  final undone = <String>{};
  // A single in-memory inverse, valid only for the exact post-write epoch.
  AgentDiffRestore? promptInverse;

  int _turnVersion = 0;
  Set<String> _trackedUndone = const {};
  int _undoneVersion = 0;
  Map<(String, String, int), _CachedTurn> _turnCache = {};
  _LastMapSnapshot? _lastMap;

  int _currentUndoneVersion() {
    if (!_sameStringSet(_trackedUndone, undone)) {
      _trackedUndone = Set<String>.of(undone);
      _undoneVersion++;
    }
    return _undoneVersion;
  }

  static int _toolResultStamp(Map<String, dynamic>? m) {
    if (m == null) return 0;
    var h = identityHashCode(m);
    final details = m['details'];
    if (details is Map) {
      h = Object.hash(h, identityHashCode(details), details.length);
      for (final e in details.entries) {
        h = Object.hash(h, e.key, identityHashCode(e.value));
      }
    } else {
      h = Object.hash(h, identityHashCode(details));
    }
    final content = m['content'];
    h = Object.hash(
      h,
      identityHashCode(content),
      content is List ? content.length : 0,
    );
    return Object.hash(h, identityHashCode(m['nestedCalls']));
  }

  static bool _sameToolResultStamps(
    List<int> stamps,
    List<Map<String, dynamic>> messages,
  ) {
    var k = 0;
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      if (m['role'] == 'toolResult') {
        if (k >= stamps.length || stamps[k++] != _toolResultStamp(m)) {
          return false;
        }
      }
    }
    return k == stamps.length;
  }

  static AgentTurn _turnForContext(
    _CachedTurn entry,
    String? draftVersion,
    int undoneVersion,
  ) {
    if (entry.turnDraftVersion == draftVersion &&
        entry.turnUndoneVersion == undoneVersion) {
      return entry.turn;
    }
    return AgentTurn(
      id: entry.turn.id,
      renderKey: (entry.version, draftVersion, undoneVersion),
      user: entry.turn.user,
      reply: entry.turn.reply,
    );
  }

  static bool _sameMessageList(
    List<Map<String, dynamic>> a,
    List<Map<String, dynamic>> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  static bool _sameTools(
    Map<String, Map<String, dynamic>> a,
    Map<String, Map<String, dynamic>> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!identical(b[entry.key], entry.value)) return false;
    }
    return true;
  }

  static bool _samePreferences(
    Map<String, Object?>? a,
    Map<String, Object?>? b,
  ) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  static bool _sameStringSet(Set<String> a, Set<String> b) {
    if (a.length != b.length) return false;
    for (final value in a) {
      if (!b.contains(value)) return false;
    }
    return true;
  }

  static bool _sameUndoFlags(
    List<String> ids,
    List<bool> flags,
    Set<String> currentUndone,
  ) {
    for (var i = 0; i < ids.length; i++) {
      if (currentUndone.contains(ids[i]) != flags[i]) return false;
    }
    return true;
  }

  bool _canReuseLastMap(
    _LastMapSnapshot snap,
    AgentChatRuntime runtime,
    List<Map<String, dynamic>> messages,
    int offset,
    Map<Object, String> entryIds,
    bool responding,
    bool opening,
    String? draftVersion,
    int undoneVersion,
    bool waitingUser,
    Map<String, Object?>? preferences,
  ) {
    if (!identical(snap.runtime, runtime) ||
        snap.chatId != runtime.chat.id ||
        snap.workspacePath != runtime.workspace.directory.path ||
        snap.offset != offset ||
        snap.resourcesRevision != resources.revision ||
        snap.responding != responding ||
        snap.opening != opening ||
        snap.compacting != runtime.compacting ||
        snap.detachedHistory != runtime.detachedHistory ||
        snap.pendingSends != runtime.pendingSends ||
        snap.draftVersion != draftVersion ||
        snap.undoneVersion != undoneVersion) {
      return false;
    }
    if (snap.hasLiveStep && snap.waitingUser != waitingUser) return false;
    if (snap.hasSettings && !_samePreferences(snap.preferences, preferences)) {
      return false;
    }
    if (!identical(snap.entryIds, entryIds) &&
        (snap.entryIds.length != entryIds.length ||
            !_sameEntryIds(snap.entryIds, entryIds))) {
      return false;
    }
    if (!_sameMessageList(snap.messages, messages)) return false;
    if (!_sameToolResultStamps(snap.toolResultStamps, messages)) return false;
    if (!_sameTools(snap.toolsSnapshot, runtime.tools)) return false;
    if (!_sameStringSet(snap.autoCompactions, runtime.autoCompactions)) {
      return false;
    }
    return true;
  }

  static bool _sameEntryIds(Map<Object, String> a, Map<Object, String> b) {
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  bool _canReuseTurn(
    _CachedTurn cached,
    List<Map<String, dynamic>> messages,
    int start,
    int end,
    Map<Object, String> entryIds,
    Map<Object?, Map<String, dynamic>> results,
    AgentChatRuntime runtime,
    bool isLast,
    bool responding,
    bool opening,
    String? draftVersion,
    bool waitingUser,
    Map<String, Object?>? preferences,
  ) {
    final len = end - start;
    if (cached.spanMessages.length != len) return false;
    if (cached.isLast != isLast) return false;
    if (isLast &&
        (cached.responding != responding ||
            cached.opening != opening ||
            cached.compacting != runtime.compacting ||
            cached.detachedHistory != runtime.detachedHistory ||
            cached.pendingSends != runtime.pendingSends)) {
      return false;
    }
    if (cached.hasLiveStep && cached.waitingUser != waitingUser) return false;
    if (cached.usedResources &&
        cached.resourcesRevision != resources.revision) {
      return false;
    }
    if (cached.hasDiff && cached.draftVersion != draftVersion) return false;
    if (cached.hasSettings &&
        !_samePreferences(cached.preferences, preferences)) {
      return false;
    }
    if (cached.undoIds.isNotEmpty &&
        !_sameUndoFlags(cached.undoIds, cached.undoFlags, undone)) {
      return false;
    }
    if (cached.userTimestampKey != null &&
        entryIds[cached.userTimestampKey!] != cached.userEntryId) {
      return false;
    }
    for (var i = 0; i < len; i++) {
      if (!identical(cached.spanMessages[i], messages[start + i])) return false;
    }
    for (final id in cached.referencedResultIds) {
      final current = results[id];
      if (!identical(cached.toolResults[id], current) ||
          cached.toolResultStamps[id] != _toolResultStamp(current)) {
        return false;
      }
    }
    for (final id in cached.referencedToolIds) {
      if (!identical(cached.toolEvents[id], runtime.tools[id])) return false;
    }
    for (var i = 0; i < cached.compactionKeys.length; i++) {
      if (runtime.autoCompactions.contains(cached.compactionKeys[i]) !=
          cached.autoCompactionFlags[i]) {
        return false;
      }
    }
    return true;
  }

  AgentThreadMapping map(
    AgentChatRuntime runtime, {
    String? draftVersion,
    bool waitingUser = false,
    Map<String, Object?>? preferences,
    AgentPromptSet Function(Map<String, dynamic>, Map<String, AgentImage>)?
    promptSetView,
  }) {
    final messages = runtime.displayMessages;
    final offset = runtime.displayHistoryOffset;
    final entryIds = runtime.userEntryIdsByTimestamp;
    final responding =
        runtime.running && !runtime.compacting && !runtime.detachedHistory;
    final opening =
        runtime.starting && !runtime.compacting && !runtime.detachedHistory;
    final undoneVersion = _currentUndoneVersion();

    final lastSnap = _lastMap;
    if (lastSnap != null &&
        _canReuseLastMap(
          lastSnap,
          runtime,
          messages,
          offset,
          entryIds,
          responding,
          opening,
          draftVersion,
          undoneVersion,
          waitingUser,
          preferences,
        )) {
      return lastSnap.mapping;
    }

    final results = <Object?, Map<String, dynamic>>{
      for (final m in messages)
        if (m['role'] == 'toolResult') m['toolCallId']: m,
    };

    // Partition messages into per-turn spans so historical turns cache cleanly.
    final spans = <(int, int)>[];
    var spanStart = 0;
    var spanHasUserOrAssistant = false;
    for (var i = 0; i < messages.length; i++) {
      final role = messages[i]['role'];
      if (role == 'user') {
        if (spanHasUserOrAssistant) {
          spans.add((spanStart, i));
          spanStart = i;
        }
        spanHasUserOrAssistant = true;
      } else if (role == 'assistant') {
        spanHasUserOrAssistant = true;
      }
    }
    if (spanHasUserOrAssistant) {
      spans.add((spanStart, messages.length));
    }

    final chatId = runtime.chat.id;
    final workspacePath = runtime.workspace.directory.path;
    final nextTurnCache = <(String, String, int), _CachedTurn>{};
    final cachedTurns = <_CachedTurn>[];
    var carriedCompactions = <AgentCompactionBlock>[];
    var anyLiveStep = false;
    var anySettings = false;
    var anyPromptSet = false;

    for (var si = 0; si < spans.length; si++) {
      final (start, end) = spans[si];
      final isLast = si == spans.length - 1;
      final cacheKey = (chatId, workspacePath, offset + start);
      final hadInitialCompactions = carriedCompactions.isNotEmpty;
      final existing = hadInitialCompactions ? null : _turnCache[cacheKey];
      _CachedTurn? resolved;
      if (existing != null &&
          _canReuseTurn(
            existing,
            messages,
            start,
            end,
            entryIds,
            results,
            runtime,
            isLast,
            responding,
            opening,
            draftVersion,
            waitingUser,
            preferences,
          )) {
        resolved = existing;
      } else {
        final mapped = _mapSpan(
          runtime: runtime,
          messages: messages,
          start: start,
          end: end,
          offset: offset,
          entryIds: entryIds,
          results: results,
          isLast: isLast,
          responding: responding,
          opening: opening,
          draftVersion: draftVersion,
          undoneVersion: undoneVersion,
          waitingUser: waitingUser,
          preferences: preferences,
          initialCompactions: carriedCompactions,
        );
        carriedCompactions = mapped.$2;
        resolved = mapped.$1;
      }
      if (resolved != null) {
        if (!hadInitialCompactions) {
          nextTurnCache[cacheKey] = resolved;
        }
        cachedTurns.add(resolved);
        if (resolved.hasLiveStep) anyLiveStep = true;
        if (resolved.hasSettings) anySettings = true;
        if (resolved.hasPromptSet) anyPromptSet = true;
      }
    }
    _turnCache = nextTurnCache;

    final images = <String, AgentImage>{};
    final files = <String, String>{};
    final diffs = <String, AgentDiffRestore>{};
    final settings = <String, AgentSettingsRestore>{};
    final gallery = <String, AgentGalleryRestore>{};
    final shelfFiles = <AgentFile>[];
    var totalAnlas = 0;

    for (final entry in cachedTurns) {
      if (entry.images.isNotEmpty) images.addAll(entry.images);
      if (entry.diffs.isNotEmpty) diffs.addAll(entry.diffs);
      if (entry.settings.isNotEmpty) settings.addAll(entry.settings);
      if (entry.gallery.isNotEmpty) gallery.addAll(entry.gallery);
      totalAnlas += entry.anlas;
      for (final f in entry.turnFiles) {
        if (files.containsKey(f.$1)) continue;
        files[f.$1] = f.$2;
        shelfFiles.add(f.$3);
      }
    }

    late final List<AgentTurn> visibleTurns;
    if (!anyPromptSet) {
      visibleTurns = [
        for (final entry in cachedTurns)
          _turnForContext(entry, draftVersion, undoneVersion),
      ];
    } else {
      // Whole-chat post-pass: highest revision wins; ties keep only the latest call.
      final latest = <String, AgentPromptSetBlock>{};
      for (final entry in cachedTurns) {
        if (!entry.hasPromptSet) continue;
        for (final block in entry.turn.reply?.blocks ?? <AgentBlock>[]) {
          if (block is AgentPromptSetBlock &&
              block.revision >= (latest[block.setId]?.revision ?? 0)) {
            latest[block.setId] = block;
          }
        }
      }
      AgentBlock loadSet(AgentBlock block) {
        if (block is! AgentPromptSetBlock) return block;
        final data = resources.promptSet(
          runtime.workspace,
          block.setId,
          revision: block.revision,
        );
        return AgentPromptSetBlock(
          setId: block.setId,
          revision: block.revision,
          changedItems: block.changedItems,
          data: data == null
              ? null
              : promptSetView?.call(data, images) ??
                    agentPromptSetData(
                      data,
                      runtime.workspace,
                      resources,
                      images,
                    ),
        );
      }

      visibleTurns = [
        for (final entry in cachedTurns)
          if (!entry.hasPromptSet)
            _turnForContext(entry, draftVersion, undoneVersion)
          else
            AgentTurn(
              id: entry.turn.id,
              renderKey: null,
              user: entry.turn.user,
              reply: entry.turn.reply == null
                  ? null
                  : AgentReply(
                      blocks: entry.turn.reply!.blocks
                          .where(
                            (b) =>
                                b is! AgentPromptSetBlock ||
                                identical(latest[b.setId], b),
                          )
                          .map(loadSet)
                          .toList(),
                      summary: entry.turn.reply!.summary,
                      live: entry.turn.reply!.live,
                      canRegenerate: entry.turn.reply!.canRegenerate,
                    ),
            ),
      ];
    }

    final mapping = AgentThreadMapping(
      visibleTurns,
      AgentShelfData(
        groups: [
          for (final entry in cachedTurns.reversed)
            if (entry.turnImages.isNotEmpty)
              AgentShelfGroup(
                id: entry.turn.id,
                title: _short(entry.turn.user.text, 70),
                at: entry.turn.user.at,
                images: entry.turnImages,
              ),
        ],
        files: shelfFiles,
      ),
      images,
      files,
      diffs,
      estimatedAnlas: totalAnlas > 0 ? totalAnlas : null,
      settings: settings,
      gallery: gallery,
    );

    if (!anyPromptSet) {
      final toolResultStamps = <int>[
        for (final m in messages)
          if (m['role'] == 'toolResult') _toolResultStamp(m),
      ];
      _lastMap = _LastMapSnapshot(
        runtime: runtime,
        chatId: chatId,
        workspacePath: workspacePath,
        offset: offset,
        messages: List<Map<String, dynamic>>.of(messages),
        toolResultStamps: toolResultStamps,
        entryIds: entryIds,
        toolsSnapshot: Map<String, Map<String, dynamic>>.of(runtime.tools),
        autoCompactions: Set<String>.of(runtime.autoCompactions),
        resourcesRevision: resources.revision,
        responding: responding,
        opening: opening,
        compacting: runtime.compacting,
        detachedHistory: runtime.detachedHistory,
        pendingSends: runtime.pendingSends,
        draftVersion: draftVersion,
        undoneVersion: undoneVersion,
        hasLiveStep: anyLiveStep,
        waitingUser: waitingUser,
        hasSettings: anySettings,
        preferences: preferences == null
            ? null
            : Map<String, Object?>.of(preferences),
        mapping: mapping,
      );
    } else {
      _lastMap = null;
    }

    return mapping;
  }

  (_CachedTurn?, List<AgentCompactionBlock>) _mapSpan({
    required AgentChatRuntime runtime,
    required List<Map<String, dynamic>> messages,
    required int start,
    required int end,
    required int offset,
    required Map<Object, String> entryIds,
    required Map<Object?, Map<String, dynamic>> results,
    required bool isLast,
    required bool responding,
    required bool opening,
    required String? draftVersion,
    required int undoneVersion,
    required bool waitingUser,
    required Map<String, Object?>? preferences,
    required List<AgentCompactionBlock> initialCompactions,
  }) {
    final images = <String, AgentImage>{};
    final files = <String, String>{};
    final turnFiles = <(String, String, AgentFile)>[];
    final diffs = <String, AgentDiffRestore>{};
    final settings = <String, AgentSettingsRestore>{};
    final gallery = <String, AgentGalleryRestore>{};
    final referencedResultIds = <Object?>[];
    final toolResults = <Object?, Map<String, dynamic>?>{};
    final toolResultStamps = <Object?, int>{};
    final referencedToolIds = <Object?>[];
    final toolEvents = <Object?, Map<String, dynamic>?>{};
    final compactionKeys = <String>[];
    final autoCompactionFlags = <bool>[];
    final undoIds = <String>[];
    final undoFlags = <bool>[];
    var usedResources = false;
    var hasLiveStep = false;
    var hasDiff = false;
    var hasSettings = false;
    var hasGallery = false;
    var hasPromptSet = false;

    void trackResult(Object? id) {
      if (!toolResults.containsKey(id)) {
        referencedResultIds.add(id);
        final res = results[id];
        toolResults[id] = res;
        toolResultStamps[id] = _toolResultStamp(res);
      }
    }

    void trackTool(Object? id) {
      if (id is! String) return;
      if (!toolEvents.containsKey(id)) {
        referencedToolIds.add(id);
        toolEvents[id] = runtime.tools[id];
      }
    }

    void trackUndo(String id) {
      undoIds.add(id);
      undoFlags.add(undone.contains(id));
    }

    AgentUserMessage? user;
    Object? userTimestampKey;
    String? userEntryId;
    String turnId = '';
    var blocks = <AgentBlock>[];
    var steps = <AgentStep>[];
    final leadingCompactions = List<AgentCompactionBlock>.of(
      initialCompactions,
    );
    int? userTimestamp, assistantTimestamp, inputTokens, outputTokens;
    var toolCalls = 0;

    String? diskPath(String? path) {
      if (path == null || path.isEmpty) return null;
      usedResources = true;
      // Reuse resource canonicalization, existence and workspace/symlink guard.
      final info = resources.file(runtime.workspace, path);
      return info == null
          ? null
          : p.normalize(p.absolute(runtime.workspace.directory.path, info.$1));
    }

    AgentImage? inline(
      Map<String, dynamic> part,
      String id,
      AgentImageSource source, {
      String? path,
    }) {
      if (part['data'] is! String) return null;
      usedResources = true;
      final resolvedPath = diskPath(path ?? part['path'] as String?);
      final image = resources.inline(id, part['data'] as String);
      if (image == null) return null;
      return images[id] = AgentImage(
        id: id,
        image: image,
        source: source,
        path: resolvedPath,
      );
    }

    void flushSteps() {
      if (steps.isNotEmpty) blocks.add(AgentStepsBlock(List.of(steps)));
      steps = [];
    }

    List<AgentBlock> consolidateGallery() {
      final output = <AgentBlock?>[];
      final batch = <AgentGalleryRestore>[];
      final ids = <String>{};
      var marker = 0;

      void finishBatch() {
        if (batch.isEmpty) return;
        final restore = AgentGalleryRestore.join(batch);
        gallery[restore.id] = restore;
        trackUndo(restore.id);
        final backups = restore.keyedField('image_backups', 'backup');
        final paths = restore.keyedField('file_paths', 'file_path');
        final previews = <AgentImage>[];
        for (final imageId in restore.imageIds.take(8)) {
          final backup = agentMap(backups[imageId]);
          usedResources = true;
          final provider =
              resources.gallery(imageId) ??
              (backup['file_missing'] != true && backup['path'] is String
                  ? resources.image(runtime.workspace, backup['path'] as String)
                  : null);
          if (provider == null) continue;
          final image = AgentImage(
            id: '${restore.id}/$imageId',
            image: provider,
            label: imageId,
            source: AgentImageSource.tool,
          );
          images[image.id] = image;
          previews.add(image);
        }
        output[marker] = AgentGalleryBlock(
          id: restore.id,
          action: restore.action!,
          images: previews,
          count: restore.imageIds.length,
          target: restore.target,
          items: [
            for (final id in restore.imageIds)
              if (paths[id] case final String path) p.basename(path) else id,
          ],
          failures: restore.failures,
          remaining: restore.remaining,
          undoable: restore.undoable,
          state: undone.contains(restore.id)
              ? AgentDiffState.undone
              : AgentDiffState.applied,
        );
        batch.clear();
        ids.clear();
      }

      for (final block in blocks) {
        if (block is AgentGalleryBlock) {
          final restore = gallery[block.id]!;
          final key = restore.batchKey;
          if (batch.isNotEmpty &&
              (key == null ||
                  key != batch.first.batchKey ||
                  undone.contains(restore.id) ||
                  undone.contains(batch.first.id) ||
                  restore.imageIds.any(ids.contains))) {
            finishBatch();
          }
          marker = output.length;
          output.add(null);
          batch.add(restore);
          ids.addAll(restore.imageIds);
        } else {
          if (block is! AgentStepsBlock &&
              block is! AgentThinkingBlock &&
              block is! AgentTextBlock) {
            finishBatch();
          }
          output.add(block);
        }
      }
      finishBatch();
      final result = <AgentBlock>[];
      final adjacent = <AgentStep>[];
      for (final block in output.nonNulls) {
        if (block is AgentStepsBlock && block.codeMode == null) {
          adjacent.addAll(block.steps);
        } else {
          if (adjacent.isNotEmpty) {
            result.add(AgentStepsBlock(List.of(adjacent)));
            adjacent.clear();
          }
          result.add(block);
        }
      }
      if (adjacent.isNotEmpty) result.add(AgentStepsBlock(adjacent));
      return result;
    }

    String? editedFile(
      String tool,
      Map<String, dynamic> args,
      AgentStepStatus status,
    ) {
      if (status != AgentStepStatus.done ||
          !const {'write', 'edit', 'write_file', 'edit_file'}.contains(tool)) {
        return null;
      }
      final path = args['path'] ?? args['file_path'] ?? args['filePath'];
      if (path is! String || path.trim().isEmpty) return null;
      final absolute = p.normalize(
        p.absolute(runtime.workspace.directory.path, path),
      );
      return p.style == p.Style.windows ? absolute.toLowerCase() : absolute;
    }

    void file(String path, {int? bytes}) {
      usedResources = true;
      final info = resources.file(runtime.workspace, path);
      if (info == null) return;
      path = info.$1;
      final id = '${runtime.chat.id}/file/$path';
      if (files.containsKey(id)) return;
      files[id] = path;
      turnFiles.add((
        id,
        path,
        AgentFile(id: id, name: path, bytes: bytes ?? info.$2),
      ));
    }

    for (var mi = start; mi < end; mi++) {
      final message = messages[mi];
      if (message['role'] == 'compactionSummary') {
        flushSteps();
        final compKey = AgentChatRuntime.compactionKey(message);
        final isAuto = runtime.autoCompactions.contains(compKey);
        compactionKeys.add(compKey);
        autoCompactionFlags.add(isAuto);
        final divider = AgentCompactionBlock(
          summary: message['summary'] as String? ?? '',
          entryId: message['entryId'] as String?,
          tokensBefore: agentInt(message['tokensBefore']),
          at: message['timestamp'] is num
              ? DateTime.fromMillisecondsSinceEpoch(
                  agentInt(message['timestamp'])!,
                ).toLocal()
              : null,
          auto: isAuto,
        );
        if (user != null || blocks.isNotEmpty) {
          blocks.add(divider);
        } else {
          leadingCompactions.add(divider);
        }
      } else if (message['role'] == 'user') {
        userTimestamp = agentInt(message['timestamp']);
        userTimestampKey = message['timestamp'];
        turnId = '${runtime.chat.id}/turn/${offset + mi}';
        userEntryId = userTimestampKey == null
            ? null
            : entryIds[userTimestampKey];
        final attachmentPaths = _attachmentPaths(message);
        final blockPrompt = stripAgentAttachmentManifest(
          agentMessageText(message),
        );
        final visible = AgentBlockText.visibleText(blockPrompt);
        var attachmentIndex = 0;
        user = AgentUserMessage(
          text: visible,
          blockPrompt: visible == blockPrompt ? null : blockPrompt,
          at: message['timestamp'] is num
              ? DateTime.fromMillisecondsSinceEpoch(
                  (message['timestamp'] as num).toInt(),
                ).toLocal()
              : runtime.chat.createdAt.toLocal(),
          entryId: userEntryId,
          images: [
            for (final (pi, part) in agentMaps(message['content']).indexed)
              if (part['type'] == 'image')
                if (inline(
                      part,
                      '$turnId/user/$pi',
                      AgentImageSource.attachment,
                      path: attachmentPaths.elementAtOrNull(attachmentIndex++),
                    )
                    case final image?)
                  image,
          ],
        );
      } else if (message['role'] == 'assistant') {
        assistantTimestamp = agentInt(message['timestamp']);
        final usage = agentMap(message['usage']);
        inputTokens =
            usage.values.any((v) => v is num) &&
                ['input', 'cacheRead', 'cacheWrite'].any((k) => usage[k] is num)
            ? (agentInt(usage['input']) ?? 0) +
                  (agentInt(usage['cacheRead']) ?? 0) +
                  (agentInt(usage['cacheWrite']) ?? 0)
            : null;
        if (usage['output'] is num) {
          outputTokens = (outputTokens ?? 0) + agentInt(usage['output'])!;
        }
        if (turnId.isEmpty) turnId = '${runtime.chat.id}/turn/${offset + mi}';
        final at = message['timestamp'] is num
            ? DateTime.fromMillisecondsSinceEpoch(
                (message['timestamp'] as num).toInt(),
              ).toLocal()
            : null;
        final parts = message['content'] is String
            ? [
                {'type': 'text', 'text': message['content']},
              ]
            : agentMaps(message['content']);
        final streaming = responding && mi == messages.length - 1;
        for (final (pi, part) in parts.indexed) {
          if (part['type'] == 'thinking') {
            final text = (part['thinking'] as String? ?? '').trim();
            if (text.isNotEmpty || part['redacted'] == true) {
              flushSteps();
              blocks.add(
                AgentThinkingBlock(
                  text,
                  live: streaming && pi == parts.length - 1,
                  at: at,
                ),
              );
            }
          } else if (part['type'] == 'text') {
            flushSteps();
            if ((part['text'] as String? ?? '').isNotEmpty) {
              blocks.add(AgentTextBlock(part['text'] as String, at: at));
            }
          } else if (part['type'] == 'image') {
            flushSteps();
            final image = inline(
              part,
              '$turnId/assistant/$pi',
              AgentImageSource.tool,
            );
            if (image != null) blocks.add(AgentImagesBlock(images: [image]));
          } else if (part['type'] == 'toolCall') {
            toolCalls++;
            final id = part['id'] as String? ?? '${offset + mi}/$pi';
            trackResult(id);
            trackTool(id);
            final event = runtime.tools[id] ?? {};
            final value = agentMap(
              results[id] ?? event['result'] ?? event['partialResult'],
            );
            final details = agentResultDetails(value);
            final tool = agentToolName(
              part['name'] as String? ?? event['toolName'] as String? ?? '',
            );
            final args = agentMap(part['arguments'] ?? event['args']);
            final done =
                event['type'] == 'tool_execution_end' || results[id] != null;
            final failed =
                event['isError'] == true ||
                value['isError'] == true ||
                _toolFailed(details);
            if (!done && !failed) hasLiveStep = true;
            final status = failed
                ? AgentStepStatus.failed
                : done
                ? AgentStepStatus.done
                : waitingUser
                ? AgentStepStatus.waitingUser
                : AgentStepStatus.running;
            if (tool == 'ask_user' &&
                done &&
                !failed &&
                details['status'] == 'answered') {
              flushSteps();
              final questions = agentMaps(args['questions']);
              blocks.add(
                AgentAnsweredQuestionsBlock(
                  at: agentInt(results[id]?['timestamp']) != null
                      ? DateTime.fromMillisecondsSinceEpoch(
                          agentInt(results[id]?['timestamp'])!,
                        ).toLocal()
                      : at,
                  questions: [
                    for (final answer in agentMaps(details['answers']))
                      AgentAnsweredQuestion(
                        question: answer['question'] as String,
                        answer: answer['answer'] as String,
                        kind:
                            questions.any(
                              (q) =>
                                  q['id'] == answer['id'] &&
                                  (q['options'] as List? ?? []).contains(
                                    answer['answer'],
                                  ),
                            )
                            ? AgentAnswerKind.option
                            : AgentAnswerKind.free,
                        optionLabel: answer['answer'] as String,
                      ),
                  ],
                ),
              );
              continue;
            }
            final isCodemode =
                tool == 'codemode' ||
                tool == 'code_mode' ||
                tool.endsWith('__codemode');
            if (isCodemode) flushSteps();
            final nestedRecord = agentMap(
              value['nestedCalls'] ??
                  details['nestedCalls'] ??
                  event['nestedCalls'],
            );
            // Pi publishes cumulative calls on the parent. Its provisional ids
            // (parent/?) are not unique, so preserve row order and never append
            // the separate child events as additional rows.
            final nested = agentMaps(nestedRecord['calls'] ?? details['calls']);
            if (isCodemode && nestedRecord['calls'] != null) {
              _restoreCodeCancellations(nested, agentMaps(details['calls']));
            }

            for (final call in nested) {
              trackTool(call['id']);
            }
            // Official Pi stores calls[].args as a possibly truncated JSON
            // preview. Prefer complete live/projected arguments for native undo.
            final projectionById = <String, Map<String, dynamic>>{
              for (final projection in agentMaps(details['studio_results']))
                if (projection['tool_call_id'] is String)
                  projection['tool_call_id'] as String: projection,
            };
            Map<String, dynamic> nestedArgs(Map<String, dynamic> call) {
              final raw =
                  call['arguments'] ??
                  runtime.tools[call['id']]?['args'] ??
                  projectionById[call['id']]?['arguments'] ??
                  call['args'];
              if (raw is String) {
                try {
                  return agentMap(jsonDecode(raw));
                } on FormatException {
                  return {};
                }
              }
              return agentMap(raw);
            }

            Map<String, dynamic> nestedDetails(Map<String, dynamic> call) {
              final value =
                  call['result'] ?? runtime.tools[call['id']]?['result'];
              final native = value == null
                  ? null
                  : agentResultDetails(agentMap(value));
              if (native != null && native.isNotEmpty) return native;
              return projectionById[call['id']] ?? {};
            }

            // A persisted projection and its live event represent one call.
            // Retain stable call ids so undo state survives runtime eviction.
            for (final call in nested) {
              final child = runtime.tools[call['id']];
              if (call['id'] is! String ||
                  child == null ||
                  child['type'] != 'tool_execution_end' ||
                  child['isError'] == true ||
                  projectionById.containsKey(call['id'])) {
                continue;
              }
              projectionById[call['id'] as String] = {
                ...nestedDetails(call),
                'tool': call['name'],
                'arguments': nestedArgs(call),
                'tool_call_id': call['id'],
              };
            }
            final projections = [
              ...projectionById.values,
              // Older sessions may contain projections without a call id.
              ...agentMaps(
                details['studio_results'],
              ).where((projection) => projection['tool_call_id'] is! String),
            ];
            final resultImages = [
              for (final (index, imagePart) in agentMaps(
                value['content'],
              ).indexed)
                if (imagePart['type'] == 'image')
                  if (inline(
                        imagePart,
                        '$id/result/$index',
                        AgentImageSource.tool,
                      )
                      case final image?)
                    image,
            ];
            // CodeMode 脚本里看的图只出现在脚本结果里：按顺序挂到成功的 image_read 子步骤上，
            // 最后一个 image_read 收下剩余的图；没有 image_read 就不挂（和以前一样）。
            final readers = [
              for (final (ni, call) in nested.indexed)
                if (agentToolName(call['name'] as String? ?? '') ==
                        'image_read' &&
                    call['status'] == 'ok')
                  ni,
            ];
            List<AgentImage> nestedImages(int ni) {
              if (!isCodemode || readers.isEmpty) return const [];
              final at = readers.indexOf(ni);
              if (at < 0) return const [];
              return at == readers.length - 1
                  ? resultImages.skip(at).toList()
                  : resultImages.skip(at).take(1).toList();
            }

            if (!isCodemode) {
              final progress = _galleryProgress(tool, args, details, status);
              final rawResult = value.isEmpty ? null : value;
              steps.add(
                AgentStep(
                  id: id,
                  at: at,
                  tool: tool,
                  status: status,
                  failureCode: failed ? _failureCode(details) : null,
                  editedFileKey: editedFile(tool, args, status),
                  subject: agentLookupSubject(tool, args) ?? _subject(args),
                  lookup: agentLookup(
                    tool,
                    args,
                    details,
                    status,
                    error: value['error'],
                  ),
                  galleryRequested: progress.$1,
                  galleryCompleted: progress.$2,
                  duration: agentDuration(
                    value['durationMs'] ?? event['durationMs'],
                  ),
                  argumentsBuilder: () => agentPretty(args),
                  resultBuilder: rawResult == null
                      ? null
                      : () => agentPretty(rawResult),
                  images: resultImages,
                  tags: done && !failed
                      ? agentTagHits(tool, details)
                      : const [],
                ),
              );
            }
            for (final (ni, call) in nested.indexed) {
              final name = agentToolName(call['name'] as String? ?? '');
              final cDetails = nestedDetails(call);
              final childFailed =
                  runtime.tools[call['id']]?['isError'] == true ||
                  _toolFailed(cDetails);
              final nestedStatus = switch (call['status']) {
                'ok' when childFailed => AgentStepStatus.failed,
                'ok' => AgentStepStatus.done,
                'error' || 'cancelled' => AgentStepStatus.failed,
                _ => done ? AgentStepStatus.failed : status,
              };
              if (nestedStatus == AgentStepStatus.running ||
                  nestedStatus == AgentStepStatus.waitingUser) {
                hasLiveStep = true;
              }
              final cArgs = nestedArgs(call);
              final progress = _galleryProgress(
                name,
                cArgs,
                cDetails,
                nestedStatus,
              );
              final rawNestedArgs =
                  call['arguments'] ?? call['args'] ?? call['argumentsBytes'];
              final rawNestedResult =
                  call['result'] ??
                  call['error'] ??
                  (cDetails.isNotEmpty &&
                          (isCodemode || agentLookupTools.contains(name))
                      ? cDetails
                      : null);
              steps.add(
                AgentStep(
                  id: '$id/nested/$ni',
                  at: at,
                  tool: name,
                  status: nestedStatus,
                  failureCode: call['status'] == 'cancelled'
                      ? 'cancelled'
                      : nestedStatus == AgentStepStatus.failed
                      ? _failureCode(cDetails)
                      : null,
                  editedFileKey: editedFile(name, cArgs, nestedStatus),
                  subject: agentLookupSubject(name, cArgs) ?? _subject(cArgs),
                  lookup: agentLookup(
                    name,
                    cArgs,
                    cDetails,
                    nestedStatus,
                    error: call['error'],
                  ),
                  galleryRequested: progress.$1,
                  galleryCompleted: progress.$2,
                  duration: agentDuration(call['durationMs']),
                  argumentsBuilder: rawNestedArgs == null
                      ? null
                      : () => agentPretty(rawNestedArgs),
                  resultBuilder: rawNestedResult == null
                      ? null
                      : () => agentPretty(rawNestedResult),
                  images: nestedImages(ni),
                  tags: nestedStatus == AgentStepStatus.done
                      ? agentTagHits(name, cDetails)
                      : const [],
                ),
              );
            }
            if (isCodemode) {
              final preview = agentMap(
                event['codePreview'] ?? part['codePreview'],
              );
              final source = args['code'] ?? agentMap(event['args'])['code'];
              final aborted =
                  !done && (!responding || message['stopReason'] == 'aborted');
              final failedChild = steps.any(
                (step) =>
                    step.status == AgentStepStatus.failed &&
                    step.failureCode != 'cancelled',
              );
              // Pi also cancels outstanding calls on timeout / script error.
              // The parent failure kind is only present in its error trailer.
              final errorText = failed ? agentMessageText(value).trim() : '';
              const trailer = 'Script error:\n';
              final cause = errorText.lastIndexOf(trailer);
              final stopped = cause >= 0
                  ? errorText.startsWith(
                      'Script aborted:',
                      cause + trailer.length,
                    )
                  : !failedChild &&
                        nested.any((e) => e['status'] == 'cancelled');
              final cancelled =
                  aborted || stopped || _failureCode(details) == 'cancelled';
              final error = failed || cancelled || (done && failedChild);
              // Distinct names while writing; a validated sequence only once parsed.
              final plan = preview['writing'] == true
                  ? preview['tools']
                  : preview['planned'];
              final code = AgentCodeMode(
                id: id,
                source: source is String ? source : '',
                status: error ? AgentStepStatus.failed : status,
                errorText: cancelled ? '' : errorText,
                writing:
                    !error &&
                    !done &&
                    event.isEmpty &&
                    streaming &&
                    preview['writing'] != false,
                identified: agentInt(preview['identified']) ?? 0,
                planned: !done && plan is List
                    ? plan.whereType<String>().map(agentToolName).toList()
                    : const [],
                duration: agentDuration(
                  value['durationMs'] ?? event['durationMs'],
                ),
                incomplete: nestedRecord['complete'] == false,
                cancelled: cancelled,
              );
              blocks.add(AgentStepsBlock(steps, codeMode: code));
              steps = [];
            }
            for (final projection in [
              if (tool == 'prompt_set' && args['action'] != 'read') details,
              ...projections.where(
                (p) =>
                    agentToolName(p['tool'] as String? ?? '') == 'prompt_set',
              ),
            ]) {
              if (!done ||
                  (tool == 'prompt_set' && failed) ||
                  agentMap(projection['arguments'])['action'] == 'read' ||
                  projection['items'] is List ||
                  projection['ok'] == false ||
                  projection['set_id'] is! String ||
                  projection['count'] is! int) {
                continue;
              }
              flushSteps();
              hasPromptSet = true;
              final setId = projection['set_id'] as String;
              final revision = agentInt(projection['revision']) ?? 1;

              blocks.add(
                AgentPromptSetBlock(
                  setId: setId,
                  revision: revision,
                  changedItems: (projection['changed_items'] as List? ?? [])
                      .whereType<int>()
                      .toList(),
                ),
              );
            }
            for (final (projectionIndex, projection) in [
              if (tool == 'prompt_update') details,
              ...projections.where(
                (p) =>
                    agentToolName(p['tool'] as String? ?? '') ==
                    'prompt_update',
              ),
            ].indexed) {
              final applied = projection['applied'];
              if (applied is! List || projection['backup_path'] is! String) {
                continue;
              }
              flushSteps();
              usedResources = true;
              final backup = resources.snapshot(
                runtime.workspace,
                projection['backup_path'] as String,
              );
              final after = agentMap(projection['draft']);
              if (backup != null) {
                hasDiff = true;
                final callId = '${runtime.chat.id}/$id/$projectionIndex';
                AgentDiffState state(AgentDiffRestore r) =>
                    undone.contains(r.id)
                    ? AgentDiffState.undone
                    : draftVersion != r.version || r.version.isEmpty
                    ? AgentDiffState.locked
                    : AgentDiffState.applied;
                final group = <AgentBlock>[];
                final restores = <AgentDiffRestore>[];
                var added = 0, removed = 0;
                for (final change in _diffs(callId, applied, backup, after)) {
                  final inverse = promptInverse;
                  final reversible =
                      inverse != null &&
                      inverse.id == change.$1.id &&
                      inverse.version == draftVersion;
                  final restore = reversible ? inverse : change.$2;
                  diffs[change.$1.id] = restore;
                  trackUndo(restore.id);
                  restores.add(restore);
                  for (final seg in change.$1.segments) {
                    final n = seg.text
                        .split(',')
                        .where((t) => t.trim().isNotEmpty)
                        .length;
                    if (seg.kind == AgentDiffKind.added) added += n;
                    if (seg.kind == AgentDiffKind.removed) removed += n;
                  }
                  group.add(
                    AgentDiffBlock(
                      AgentPromptDiff(
                        id: change.$1.id,
                        field: change.$1.field,
                        label: change.$1.label,
                        characterIndex: change.$1.characterIndex,
                        segments: change.$1.segments,
                        state: state(restore),
                        before: change.$1.before,
                        after: change.$1.after,
                        canRedo: reversible && undone.contains(restore.id),
                      ),
                    ),
                  );
                }
                final params = agentParamChanges(
                  applied,
                  agentMap(backup['fields']),
                  agentMap(after['fields']),
                  beforeDocuments: agentMap(backup['documents']),
                  afterDocuments: agentMap(after['documents']),
                );
                if (params.isNotEmpty) {
                  final restore = AgentDiffRestore(
                    id: '$callId/params',
                    version: after['draft_version'] as String? ?? '',
                    backup: backup,
                    field: 'params',
                    params: agentParamRestoreKeys(params),
                  );
                  diffs[restore.id] = restore;
                  trackUndo(restore.id);
                  restores.add(restore);
                  group.add(
                    AgentParamBlock(
                      id: restore.id,
                      changes: params,
                      state: state(restore),
                    ),
                  );
                }
                // 一次改了两处以上：前面加一行汇总，带「全部撤销」。
                if (restores.length > 1) {
                  final states = restores.map(state).toSet();
                  blocks.add(
                    AgentChangeSummaryBlock(
                      id: '$callId/all',
                      ids: [for (final r in restores) r.id],
                      added: added,
                      removed: removed,
                      state: states.contains(AgentDiffState.locked)
                          ? AgentDiffState.locked
                          : states.contains(AgentDiffState.applied)
                          ? AgentDiffState.applied
                          : AgentDiffState.undone,
                    ),
                  );
                }
                blocks.addAll(group);
                final position = _positions(
                  '${runtime.chat.id}/$id/$projectionIndex/position',
                  applied,
                  backup,
                  after,
                );
                if (position != null) blocks.add(position);
              }
            }
            if (done) {
              for (final (index, projection) in [
                {'tool': tool, 'arguments': args, ...details},
                ...projections,
              ].indexed) {
                final partial = agentMap(projection['completed']);
                final galleryPartial =
                    _galleryManagementTools.contains(
                      agentToolName(projection['tool'] as String? ?? ''),
                    ) &&
                    (agentInt(partial['count']) ?? 0) > 0;
                final settingsPartial =
                    projection['outcome'] == 'partial' &&
                    projection['applied_fields'] is List &&
                    (projection['applied_fields'] as List).isNotEmpty;
                if (((index == 0 && failed) || projection['ok'] == false) &&
                    !galleryPartial &&
                    !settingsPartial) {
                  continue;
                }
                final name = agentToolName(projection['tool'] as String? ?? '');
                final cardId =
                    '${runtime.chat.id}/$id/card/${projection['tool_call_id'] ?? index}';
                if (name == 'settings_update' &&
                    projection['applied_fields'] is List &&
                    projection['before'] is Map &&
                    projection['values'] is Map &&
                    projection['version'] is String) {
                  final restore = AgentSettingsRestore(
                    '$cardId/settings',
                    projection['version'] as String,
                    agentMap(projection['before']),
                    agentMap(projection['values']),
                    (projection['applied_fields'] as List)
                        .whereType<String>()
                        .toSet()
                        .toList(),
                  );
                  final changes = restore.changes;
                  if (changes.isEmpty) continue;
                  hasSettings = true;
                  settings[restore.id] = restore;
                  trackUndo(restore.id);
                  flushSteps();
                  blocks.add(
                    AgentSettingsBlock(
                      id: restore.id,
                      changes: changes,
                      state: undone.contains(restore.id)
                          ? AgentDiffState.undone
                          : preferences != null && restore.matches(preferences)
                          ? AgentDiffState.applied
                          : AgentDiffState.locked,
                    ),
                  );
                } else if (_galleryManagementTools.contains(name) &&
                    (projection['ok'] == true ||
                        projection['outcome'] == 'ok' ||
                        galleryPartial)) {
                  final restore = AgentGalleryRestore(
                    '$cardId/gallery',
                    index == 0
                        ? args
                        : agentMap(
                            projection['arguments'] ??
                                nested
                                    .where(
                                      (c) =>
                                          c['id'] == projection['tool_call_id'],
                                    )
                                    .map(nestedArgs)
                                    .firstOrNull,
                          ),
                    {...projection, ...partial},
                  );
                  if (restore.action == null || restore.imageIds.isEmpty) {
                    continue;
                  }
                  hasGallery = true;
                  gallery[restore.id] = restore;
                  trackUndo(restore.id);
                  flushSteps();
                  blocks.add(
                    AgentGalleryBlock(id: restore.id, action: restore.action!),
                  );
                }
              }
            }
            final artifacts = agentMaps(details['artifacts']);
            final outputImages = <AgentImage>[];
            final projectedImages = [
              for (final p in projections)
                for (final (i, a) in agentMaps(
                  p['artifacts'],
                ).where((a) => a['type'] == 'image').indexed)
                  {
                    ...a,
                    'image_id':
                        a['image_id'] ??
                        (p['image_ids'] is List
                            ? (p['image_ids'] as List).elementAtOrNull(i)
                            : null),
                    'tool': p['tool'],
                  },
            ];
            final historyIds = details['image_ids'] is List
                ? details['image_ids'] as List
                : const [];
            var imageIndex = 0;
            for (final (ai, artifact) in artifacts.indexed) {
              if (artifact['path'] is! String) continue;
              final path = artifact['path'] as String;
              if (artifact['type'] != 'image') {
                file(path, bytes: agentInt(artifact['bytes']));
                continue;
              }
              final projected = projectedImages
                  .where((a) => a['path'] == path)
                  .firstOrNull;
              final historyId =
                  artifact['image_id'] as String? ??
                  projected?['image_id'] as String? ??
                  historyIds.elementAtOrNull(imageIndex) as String?;
              imageIndex++;
              final resolvedPath = diskPath(path);
              usedResources = true;
              final provider = resources.image(runtime.workspace, path);
              if (provider == null) continue;
              final imageId = '${runtime.chat.id}/$id/artifact/$ai';
              final image = AgentImage(
                id: imageId,
                image: provider,
                width: agentInt(artifact['width']),
                height: agentInt(artifact['height']),
                historyId: historyId,
                label: path.split(RegExp(r'[/\\]')).last,
                path: resolvedPath,
                source:
                    [
                      'generation_run',
                      'image_generate',
                      'explore_manage',
                    ].contains(
                      agentToolName(projected?['tool'] as String? ?? tool),
                    )
                    ? AgentImageSource.generated
                    : AgentImageSource.tool,
              );
              images[imageId] = image;
              outputImages.add(image);
            }
            if (outputImages.isNotEmpty) {
              flushSteps();
              blocks.add(
                AgentImagesBlock(
                  images: outputImages,
                  anlasSpent:
                      agentInt(details['estimated_anlas']) ??
                      (projections.any((p) => p['estimated_anlas'] is num)
                          ? projections.fold<int>(
                              0,
                              (sum, p) =>
                                  sum + (agentInt(p['estimated_anlas']) ?? 0),
                            )
                          : null),
                ),
              );
            }
            if (done &&
                !failed &&
                {'write', 'edit', 'write_file', 'edit_file'}.contains(tool)) {
              final path = args['path'] ?? args['file_path'];
              if (path is String) file(path);
            }
          }
        }
      }
    }

    flushSteps();
    if (user == null && blocks.isEmpty) {
      return (null, leadingCompactions);
    }
    if (leadingCompactions.isNotEmpty) {
      blocks.insertAll(0, leadingCompactions);
    }
    if (blocks.any((block) => block is AgentGalleryBlock)) {
      blocks = consolidateGallery();
    }
    final took =
        userTimestamp != null &&
            assistantTimestamp != null &&
            assistantTimestamp > userTimestamp
        ? Duration(milliseconds: assistantTimestamp - userTimestamp)
        : null;
    final anlas = blocks.whereType<AgentImagesBlock>().fold<int>(
      0,
      (n, b) => n + (b.anlasSpent ?? 0),
    );
    final changes = blocks
        .where(
          (b) =>
              b is AgentDiffBlock ||
              b is AgentParamBlock ||
              b is AgentPositionBlock ||
              b is AgentSettingsBlock ||
              b is AgentGalleryBlock,
        )
        .length;
    final summary =
        !(isLast && (responding || opening)) &&
            (took != null || anlas > 0 || changes > 0)
        ? AgentTurnSummary(
            took: took,
            anlas: anlas > 0 ? anlas : null,
            changes: changes,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            toolCalls: toolCalls,
          )
        : null;
    final resolvedUser =
        user ??
        AgentUserMessage(text: '', at: runtime.chat.createdAt.toLocal());
    final resolvedBlocks = List<AgentBlock>.of(blocks);
    final AgentReply? reply = isLast
        ? AgentReply(
            blocks: resolvedBlocks,
            summary: summary,
            live: responding,
            canRegenerate:
                !runtime.detachedHistory &&
                !runtime.compacting &&
                !responding &&
                !opening &&
                runtime.pendingSends == 0 &&
                resolvedUser.entryId != null,
          )
        : resolvedBlocks.isEmpty
        ? null
        : AgentReply(blocks: resolvedBlocks, summary: summary);
    final version = ++_turnVersion;
    final turn = AgentTurn(
      id: turnId,
      renderKey: hasPromptSet ? null : (version, draftVersion, undoneVersion),
      user: resolvedUser,
      reply: reply,
    );
    final cached = _CachedTurn(
      version: version,
      turnDraftVersion: draftVersion,
      turnUndoneVersion: undoneVersion,
      spanMessages: List<Map<String, dynamic>>.of(
        messages.getRange(start, end),
      ),
      userTimestampKey: userTimestampKey,
      userEntryId: userEntryId,
      referencedResultIds: referencedResultIds,
      toolResults: toolResults,
      toolResultStamps: toolResultStamps,
      referencedToolIds: referencedToolIds,
      toolEvents: toolEvents,
      compactionKeys: compactionKeys,
      autoCompactionFlags: autoCompactionFlags,
      isLast: isLast,
      responding: responding,
      opening: opening,
      compacting: runtime.compacting,
      detachedHistory: runtime.detachedHistory,
      pendingSends: runtime.pendingSends,
      hasLiveStep: hasLiveStep,
      waitingUser: waitingUser,
      usedResources: usedResources,
      resourcesRevision: resources.revision,
      hasDiff: hasDiff,
      draftVersion: draftVersion,
      hasSettings: hasSettings,
      preferences: hasSettings && preferences != null
          ? Map<String, Object?>.of(preferences)
          : null,
      hasGallery: hasGallery,
      hasPromptSet: hasPromptSet,
      undoIds: undoIds,
      undoFlags: undoFlags,
      turn: turn,
      images: images,
      turnFiles: turnFiles,
      diffs: diffs,
      settings: settings,
      gallery: gallery,
      turnImages: _turnImages(turn),
      anlas: anlas,
    );
    return (cached, const []);
  }
}

/// The controller preserves original attachment paths in its user-message
/// manifest, even when uploaded visual pixels were optimized. Treat these as
/// untrusted paths; diskPath still resolves them through the resource guard.
List<String> _attachmentPaths(Map<String, dynamic> message) =>
    agentAttachmentManifestPaths(agentMessageText(message));

List<AgentImage> _turnImages(AgentTurn turn) => [
  for (final block in turn.reply?.blocks ?? <AgentBlock>[])
    if (block is AgentImagesBlock)
      ...block.images
    else if (block is AgentGalleryBlock)
      ...block.images
    else if (block is AgentStepsBlock)
      for (final step in block.steps) ...step.images,
  ...turn.user.images,
];
String _short(String value, int length) =>
    value.length <= length ? value : '${value.substring(0, length)}…';
// Pi 1.12 records a stopped child as "error" in nestedCalls, but keeps the
// cancellation in the script's details.calls. Only overlay that status, keeping
// the recorder's real id, full arguments, timing and result for history/undo.
void _restoreCodeCancellations(
  List<Map<String, dynamic>> recorded,
  List<Map<String, dynamic>> script,
) {
  for (final (index, row) in script.indexed) {
    if (row['status'] != 'cancelled') continue;
    final id = row['id'];
    // Multiple concurrent calls can share the provisional id "parent/?".
    final call = id is String && !id.endsWith('/?')
        ? recorded.where((c) => c['id'] == id).firstOrNull
        : recorded.elementAtOrNull(index);
    if (call != null &&
        call['name'] == row['name'] &&
        (call['status'] == 'error' || call['status'] == 'unfinished')) {
      call['status'] = 'cancelled';
    }
  }
}

bool _toolFailed(Map<String, dynamic> details) =>
    details['ok'] == false ||
    const {
      'blocked',
      'failed',
      'unknown',
      'cancelled',
    }.contains(details['outcome']);

String? _failureCode(Map<String, dynamic> details) {
  if (details['outcome'] == 'cancelled') return 'cancelled';
  final code = details['code'];
  // Never surface raw exceptions, paths or provider messages on the collapsed row.
  return code is String && RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(code)
      ? code
      : null;
}

String? _subject(Map<String, dynamic> args) {
  for (final key in [
    'tag',
    'query',
    'path',
    'file_path',
    'name',
    'image_id',
    'action',
    'scope',
  ]) {
    if (args[key] case final String value when value.isNotEmpty) {
      return _short(value, 80);
    }
  }
  return null;
}

const _galleryManagementTools = {
  'gallery_manage',
  'gallery_files',
  'gallery_collections',
};

(int, int) _galleryProgress(
  String tool,
  Map<String, dynamic> args,
  Map<String, dynamic> result,
  AgentStepStatus status,
) {
  if (!_galleryManagementTools.contains(tool) ||
      !{
        'move_file',
        'copy_file',
        'delete',
        'restore',
      }.contains(args['action'])) {
    return (0, 0);
  }
  final requested = args['image_ids'] is List
      ? (args['image_ids'] as List).length
      : args['image_id'] is String
      ? 1
      : 0;
  final completed = result['ok'] == false || status == AgentStepStatus.failed
      ? agentInt(agentMap(result['completed'])['count']) ?? 0
      : status == AgentStepStatus.done
      ? agentInt(result['count']) ?? requested
      : 0;
  return (requested, completed);
}

/// 定位方式或角色位置有变化时给一张位置卡（带全部角色，供迷你定位板画上下文）。
AgentPositionBlock? _positions(
  String id,
  List<dynamic> applied,
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  final touched = applied.any(
    (key) =>
        key == 'use_coords' ||
        key.toString().startsWith('characters') ||
        key == 'clear_characters',
  );
  if (!touched) return null;
  final old = agentMap(before['fields']), next = agentMap(after['fields']);
  bool? flag(Map<String, dynamic> f) =>
      f['use_coords'] is bool ? f['use_coords'] as bool : null;
  Offset? at(Map<String, dynamic>? c) =>
      c != null && c['x'] is num && c['y'] is num
      ? Offset((c['x'] as num).toDouble(), (c['y'] as num).toDouble())
      : null;
  final oldChars = agentMaps(old['characters']);
  final marks = [
    for (final (i, b) in agentMaps(next['characters']).indexed)
      () {
        final a = oldChars.where((c) => c['id'] == b['id']).firstOrNull;
        return AgentPositionMark(
          index: i,
          name: (b['name'] ?? a?['name']) as String?,
          before: at(a),
          after: at(b),
          added: a == null,
        );
      }(),
  ];
  final w = next['width'], h = next['height'];
  final block = AgentPositionBlock(
    id: id,
    customBefore: flag(old),
    customAfter: flag(next),
    marks: marks,
    aspect: w is num && h is num && w > 0 && h > 0 ? w / h : null,
  );
  return block.modeChanged || block.moved.isNotEmpty ? block : null;
}

/// 只留真有增删的栏；「+0 −0」（如角色负面由 null 变成空串）不出卡。
Iterable<(AgentPromptDiff, AgentDiffRestore)> _diffs(
  String callId,
  List<dynamic> applied,
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) => _allDiffs(callId, applied, before, after).where(
  (d) => d.$1.segments.any(
    (x) =>
        x.kind != AgentDiffKind.same &&
        x.text.split(',').any((t) => t.trim().isNotEmpty),
  ),
);

Iterable<(AgentPromptDiff, AgentDiffRestore)> _allDiffs(
  String callId,
  List<dynamic> applied,
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) sync* {
  final old = agentMap(before['fields']), next = agentMap(after['fields']);
  final version = after['draft_version'] as String? ?? '';
  (AgentPromptDiff, AgentDiffRestore) diff(
    String key,
    String a,
    String b,
    AgentPromptField field, {
    String? label,
    String? characterId,
    int? characterIndex,
    int? displayIndex,
  }) {
    final id = '$callId/$key';
    return (
      AgentPromptDiff(
        id: id,
        field: field,
        label: label,
        characterIndex: displayIndex,
        segments: agentTagDiff(a, b),
        before: a,
        after: b,
      ),
      AgentDiffRestore(
        id: id,
        version: version,
        backup: before,
        field: key,
        characterId: characterId,
        characterIndex: characterIndex,
      ),
    );
  }

  for (final key in ['prompt', 'negative_prompt']) {
    if (applied.contains(key)) {
      yield diff(
        key,
        old[key] as String? ?? '',
        next[key] as String? ?? '',
        key == 'prompt' ? AgentPromptField.prompt : AgentPromptField.negative,
      );
    }
  }
  if (applied.any(
    (key) =>
        key.toString().startsWith('characters') || key == 'clear_characters',
  )) {
    final oldChars = agentMaps(old['characters']),
        chars = agentMaps(next['characters']);
    final ids = {...chars.map((c) => c['id']), ...oldChars.map((c) => c['id'])};
    for (final id in ids) {
      final a = oldChars.where((c) => c['id'] == id).firstOrNull ?? {};
      final b = chars.where((c) => c['id'] == id).firstOrNull ?? {};
      for (final key in ['prompt', 'uc']) {
        if (a[key] == b[key]) continue;
        final shown = chars.indexOf(b);
        yield diff(
          'characters/$id/$key',
          a[key] as String? ?? '',
          b[key] as String? ?? '',
          key == 'prompt'
              ? AgentPromptField.character
              : AgentPromptField.characterNegative,
          label: (b['name'] ?? a['name']) as String?,
          characterId: id as String?,
          characterIndex: oldChars.indexOf(a),
          displayIndex: shown >= 0 ? shown : oldChars.indexOf(a),
        );
      }
    }
  }
}
