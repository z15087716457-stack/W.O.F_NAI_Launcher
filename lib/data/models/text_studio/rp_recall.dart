part of 'text_studio_models.dart';

/// The player's prose never contains the optional machine-readable postscript.
/// Buffer the marker itself so even a split streaming token stays invisible.
class RpReply {
  static const marker = '<rp-update>';
  static const end = '</rp-update>';
  static String visible(String raw) {
    final pos = raw.indexOf(marker);
    if (pos >= 0) return raw.substring(0, pos).trimRight();
    for (var n = marker.length - 1; n > 0; n--) {
      if (raw.endsWith(marker.substring(0, n))) {
        return raw.substring(0, raw.length - n);
      }
    }
    return raw;
  }

  static RpMap read(String raw) {
    final pos = raw.indexOf(marker);
    if (pos < 0) return {};
    final tail = raw.substring(pos + marker.length).trim();
    if (!tail.endsWith(end) || tail.length > 16384) {
      throw const FormatException('Incomplete RP update');
    }
    final update = jsonDecode(tail.substring(0, tail.length - end.length));
    if (update is! RpMap) throw const FormatException('Invalid RP update');
    return update;
  }
}

extension RpStoryRecall on RpRun {
  static const kinds = {
    'event',
    'relationship',
    'promise',
    'secret',
    'rumor',
    'mistake',
    'belief',
    'witness',
    'clue',
    'chapter',
    'note',
    'quote',
    'thread',
    'fact',
    'emotion',
  };
  List<RpMap> get memories => rpRows(data['memory']);
  RpRun withoutSource(String blockId) {
    bool refers(dynamic e) => e is String && e.startsWith('$blockId:');
    if (data.isEmpty) return this;
    final rows = memories.where((m) => !refers(m['source'])).toList();
    final ids = <String>{};
    for (final e in rows.reversed) {
      if (ids.add(e['id'] as String)) e.remove('past');
    }
    return withData({
      'memory': rows,
      if (refers(ending['source'])) 'ending': <String, dynamic>{},
    });
  }

  List<RpMap> get publicMemories =>
      memories.where((m) => m['public'] == true).toList();

  RpRun remember(List<RpMap> incoming, String source, {bool player = false}) {
    final entries = memories;
    if (incoming.length > 12) throw const FormatException('Too many entries');
    for (final row in incoming) {
      final kind = player
          ? (row['kind'] == 'quote' ? 'quote' : 'note')
          : (row['kind'] ?? 'event');
      final text = row['text'];
      if (!kinds.contains(kind) ||
          text is! String ||
          text.trim().isEmpty ||
          text.length > 1600) {
        throw const FormatException('Invalid memory');
      }
      final id = row['id'] as String? ?? '$source-${entries.length}';
      final last = entries.lastIndexWhere((e) => e['id'] == id);
      if (last >= 0) {
        if (entries[last]['user'] == true && !player) continue;
        if (entries[last]['user'] != true && player) continue;
        entries[last] = {...entries[last], 'past': true};
      }
      entries.add({
        'id': id,
        'kind': kind,
        'text': text.trim(),
        'source': source,
        'turn': turn,
        'minutes': minutes,
        'who': rpStrings(row['who']),
        'tags': rpStrings(row['tags']),
        'public': player || row['public'] == true,
        'user': player,
        'pin': row['pin'] == true,
        'done': row['done'] == true,
        if (row['feeling'] is String) 'feeling': row['feeling'],
        if (row['weight'] is num) 'weight': (row['weight'] as num).clamp(0, 1),
      });
    }
    return withData({'memory': entries});
  }

  List<RpMap> forNpc(String actor) {
    final retention = (rpMap(rules['retention'])[actor] as num? ?? 1).clamp(
      .1,
      10,
    );
    return [
      for (final m in memories.where(
        (m) => rpStrings(m['who']).contains(actor) && m['past'] != true,
      ))
        _impression(m, retention),
    ];
  }

  RpMap _impression(RpMap m, num retention) {
    final days = (minutes - (m['minutes'] as int? ?? 0)) / 1440;
    final age = (turn - (m['turn'] as int? ?? 0)) / 80 + days / 7;
    final w = m['weight'] as num? ?? .5;
    final fade = (m['pin'] == true || m['kind'] == 'promise' || w >= 1)
        ? 0
        : age * (1 - w) / retention;
    if (fade < 1) return {...m, 'recall': 'clear'};
    return {
      'id': m['id'],
      'kind': m['kind'],
      'recall': fade < 3 ? 'faint' : 'forgotten',
      if (fade < 3) 'tags': m['tags'],
      if (m['feeling'] != null) 'feeling': m['feeling'],
    };
  }

  List<RpMap> recall(String input, {int budget = 2800}) {
    final query = input.toLowerCase();
    final list = <({int score, RpMap row})>[];
    for (final m in memories) {
      if (m['past'] == true) continue;
      final related = [
        ...rpStrings(m['tags']),
        ...rpStrings(m['who']),
      ].any((t) => t.isNotEmpty && query.contains(t.toLowerCase()));
      final score =
          (m['pin'] == true ? 100 : 0) +
          (related ? 50 : 0) +
          (m['kind'] == 'promise' || m['kind'] == 'thread'
              ? m['done'] == true
                    ? 0
                    : 20
              : 0) +
          (m['kind'] == 'chapter' ? 15 : 0) +
          ((m['turn'] as int? ?? 0) - turn).clamp(-10, 0).toInt();
      list.add((score: score, row: m));
    }
    list.sort(
      (a, b) => b.score.compareTo(a.score) != 0
          ? b.score.compareTo(a.score)
          : (b.row['turn'] as int).compareTo(a.row['turn'] as int),
    );
    final out = <RpMap>[];
    for (final e in list) {
      final cost = jsonEncode(e.row).length;
      if (cost > budget) continue;
      out.add(e.row);
      budget -= cost;
    }
    return out;
  }

  RpRun conclude(RpMap change, String source) {
    var next = patch(rpMap(change['set']));
    final time = rules['clock'];
    final step = switch (time) {
      'gm' => (change['minutes'] as int? ?? 0).clamp(0, 1440).toInt(),
      'turn' || 'schedule' => rules['step'] as int? ?? 1,
      _ => 0,
    };
    next = next.advance(step);
    next = next.remember(rpRows(change['memory']), source);
    final goals = rpRows(data['goals']);
    for (final update in rpRows(change['goals'])) {
      final index = goals.indexWhere((g) => g['id'] == update['id']);
      if (!{
        'active',
        'completed',
        'failed',
        'abandoned',
        'hidden',
      }.contains(update['status'])) {
        continue;
      }
      if (index >= 0) {
        if (goals[index]['when'] != null && !next.allows(goals[index])) {
          continue;
        }
        goals[index] = {...goals[index], 'status': update['status']};
      } else if (update['name'] is String && update['id'] is String) {
        goals.add({
          'id': update['id'],
          'name': update['name'],
          'status': update['status'],
          'kind': 'dynamic',
          'visibility': update['visibility'] ?? 'private',
        });
      }
    }
    for (final g in goals) {
      if (rpRows(g['when']).isNotEmpty && next.allows(g)) {
        g['status'] = 'completed';
      }
    }
    next = next.withData({'goals': goals, 'lastAction': ''});
    if (ending.isNotEmpty) return next;
    final endings = rpRows(rules['endings']);
    RpMap? resolved = endings
        .where(
          (e) =>
              e['forced'] == true &&
              rpRows(e['when']).isNotEmpty &&
              next.allows(e),
        )
        .firstOrNull;
    final choice = change['ending'];
    if (resolved == null && choice != null) {
      resolved = endings.where((e) => e['id'] == choice).singleOrNull;
      if (resolved == null &&
          rules['allowNewEnding'] == true &&
          choice is String &&
          choice.isNotEmpty &&
          choice.length <= 100) {
        resolved = {'name': choice, 'custom': true, 'after': 'end'};
      }
      if (resolved == null || !next.allows(resolved)) {
        throw const FormatException('Ending requirements not satisfied');
      }
    }
    if (resolved != null) {
      next = next.withData({
        'ending': {
          ...resolved,
          'source': source,
          'summary': change['summary'] as String? ?? '',
        },
      });
    }
    return next;
  }

  /// Derive the archive from the active route. No independently mutable
  /// summaries that could remain after an edit, retry or branch change.
  List<RpMap> chapters({bool publicOnly = false}) {
    final groups = <int, List<RpMap>>{};
    for (final m in memories) {
      if (m['past'] == true || publicOnly && m['public'] != true) continue;
      final number = (((m['turn'] as int? ?? 0) - 1).clamp(0, turn) ~/ 12) + 1;
      (groups[number] ??= []).add(m);
    }
    return [
      for (final group in groups.entries) _chapter(group.key, group.value),
    ];
  }

  RpMap _chapter(int number, List<RpMap> rows) {
    final manual = rows.where((m) => m['kind'] == 'chapter').lastOrNull;
    final highlights = rows.where(
      (m) =>
          m['pin'] == true ||
          m['kind'] == 'promise' ||
          m['kind'] == 'thread' ||
          m['kind'] == 'fact',
    );
    final chosen = manual == null
        ? <RpMap>{rows.first, ...highlights.take(3), rows.last}
        : <RpMap>{manual};
    String brief(List<RpMap> entries, int max) => String.fromCharCodes(
      entries.map((e) => e['text']).join(' · ').runes.take(max),
    );
    return {
      'number': number,
      'start': rows.first['source'],
      'end': rows.last['source'],
      'summary': brief(chosen.toList(), 180),
      'details': brief(rows, 1600),
    };
  }

  String gmContext(String input, {Iterable<String> present = const []}) {
    final spec = specs;
    final snapshot = values;
    final state = <String, dynamic>{};
    for (final e in spec.entries) {
      final d = rpMap(e.value);
      if (d['board'] == true || d['deck'] == true || d['gmVisible'] == false) {
        continue;
      }
      if (d['core'] == false &&
          !rpStrings(data['changed']).contains(e.key) &&
          !input.contains(d['name'] as String? ?? e.key)) {
        continue;
      }
      state[e.key] = {...d, 'value': snapshot[e.key]};
    }
    final cast = memories.expand((m) => rpStrings(m['who'])).toSet();
    final related = recall(input);
    final known = {
      for (final a
          in cast
              .where((a) => input.contains(a) || present.contains(a))
              .take(8))
        a: forNpc(a).reversed.take(5).toList(),
    };
    final archive = chapters().where((c) => c['number'] * 12 < turn).toList();
    final payload = {
      if (state.isNotEmpty) 'state': state,
      if (archive.isNotEmpty)
        'chapters': [
          for (final c in archive.reversed.take(4))
            {
              'chapter': c['number'],
              'summary': c['summary'],
              'from': c['start'],
              'to': c['end'],
            },
        ],
      if (rules['knowledge'] != null) 'initialKnowledge': rules['knowledge'],
      if (rules['presets'] != null) 'presets': rules['presets'],
      if (rules['factions'] != null) 'factions': rules['factions'],
      if (rules['relations'] != null) 'relationships': rules['relations'],
      if (rules['schedule'] != null) 'npcSchedule': rules['schedule'],
      if (data['locations'] != null) 'currentLocations': data['locations'],
      if (rules['clock'] == 'real') 'wallClock': true,
      if (rules['clock'] != null && rules['clock'] != 'off') 'time': clock,
      if (rules['clock'] == 'gm') 'advanceMinutes': true,
      if (data['lastAction']?.toString().isNotEmpty == true)
        'localActionAlreadyApplied': data['lastAction'],
      if (rpStrings(data['notices']).isNotEmpty) 'events': data['notices'],
      if (rpRows(data['goals']).isNotEmpty) 'goals': data['goals'],
      if (related.isNotEmpty) 'memory': related,
      if (known.isNotEmpty) 'subjectiveRecall': known,
      if (ending.isNotEmpty)
        'reached': {
          'name': ending['name'],
          'after': ending['after'],
          'chapter': ending['chapter'],
        }
      else ...{
        'eligibleEndings': rpRows(rules['endings'])
            .where(allows)
            .map(
              (e) => {
                'id': e['id'],
                'name': e['name'],
                'guidance': e['guidance'],
              },
            )
            .toList(),
        'allowNewEnding': rules['allowNewEnding'] == true,
      },
    };
    return '''[Private continuity — never quote this section]
${jsonEncode(payload)}
Direct the story in this reply with existing inline stage/audio tags only as appropriate. Intensity: ${rules['direction'] ?? 'natural'}. Preserve authored cues. Respect witnesses, uncertainty and fading recollections. Hidden facts are not player or NPC knowledge.
For meaningful changes only, append exactly one <rp-update> JSON object </rp-update> at the very end. No tool call for direction or memory. Optional fields: set (absolute named state, only gm/both), minutes (only when advanceMinutes), goals (array of {id,name,status:active|completed|failed|abandoned,visibility:public|private}), memory (short array of {id,kind:event|relationship|promise|secret|rumor|mistake|belief|witness|clue|chapter|thread|fact|emotion,text,who:[names who know],tags:[keywords],weight:0..1,public:boolean,done:boolean,feeling}). Reuse id for changed facts. Summarize completed chapters. public only if player knows. Never invent a formal ending unless allowed. Only after a final decision give ending (eligible id or permitted custom title) and summary.''';
  }
}

extension RpStorySearch on TextStory {
  TextStory rpAt(List<TextStoryBlock> prefix) {
    if (rp.data.isEmpty || prefix.length == blocks.length) return this;
    for (final b in prefix.reversed) {
      if (!timeline.frames.containsKey(TextWorldline.key(b))) continue;
      final match = timeline.restore(this, b);
      if (match != null) return match.story;
    }
    final kept = prefix.map(TextWorldline.key).toSet();
    return copyWith(
      rp: RpRun({
        'memory': rp.memories.where((m) => kept.contains(m['source'])).toList(),
      }),
    );
  }

  /// Never enumerate timeline.parked, other stories, tools or system messages.
  List<RpMap> rpSearch(String q, {int limit = 6}) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return [];
    final hits = <RpMap>[];
    for (final b in blocks.reversed) {
      if (b.source.isOoc) continue;
      final text = b.activeText;
      final at = text.toLowerCase().indexOf(query);
      if (at < 0) continue;
      hits.add({
        'edge': TextWorldline.key(b),
        'text': text.substring(
          (at - 120).clamp(0, text.length),
          (at + query.length + 200).clamp(0, text.length),
        ),
      });
      if (hits.length >= limit) break;
    }
    return hits;
  }
}
