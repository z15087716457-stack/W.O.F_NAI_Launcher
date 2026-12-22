part of 'text_studio_models.dart';

typedef RpMap = Map<String, dynamic>;
RpMap rpMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : {};
List<RpMap> rpRows(Object? v) =>
    v is List ? v.whereType<Map>().map(rpMap).toList() : [];
List<String> rpStrings(Object? v) =>
    v is List ? v.whereType<String>().toList() : [];
String rpCell(String id, String key) =>
    '${Uri.encodeComponent(id)}/${Uri.encodeComponent(key)}';

/// Serialized in the story itself, hence also in every worldline checkpoint.
/// A binding maps a stable card/field or deck item to a variable id. A
/// projected card contains only the values the player is allowed to see.
class RpRun {
  const RpRun([this.data = const {}]);
  final RpMap data;
  RpMap get rules => rpMap(data['rules']);
  RpMap get values => rpMap(data['values']);
  RpMap get specs => rpMap(data['specs']);
  RpMap get links => rpMap(data['links']);
  int get minutes => (data['minutes'] as int?) ?? 0;
  int get turn => (data['turn'] as int?) ?? 0;
  int get version => (data['version'] as int?) ?? 0;
  RpMap get ending => rpMap(data['ending']);
  bool get closed => ending.isNotEmpty && (ending['after'] ?? 'end') == 'end';
  String get clock =>
      'D${minutes ~/ 1440 + 1} ${((minutes ~/ 60) % 24).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
  RpRun withData(RpMap next) => RpRun({...data, ...next});
  static const types = {'number', 'text', 'bool', 'enum', 'list', 'item'};
  static String typeOf(dynamic v) => v is num
      ? 'number'
      : v is bool
      ? 'bool'
      : v is List
      ? 'list'
      : 'text';
  static bool valid(RpMap d, dynamic v) {
    switch (d['type']) {
      case 'item':
      case 'number':
        return v is num &&
            v.isFinite &&
            v.abs() <= 1e9 &&
            (d['type'] != 'item' || v is int && v >= 0) &&
            (d['min'] == null || v >= d['min']) &&
            (d['max'] == null || v <= d['max']);
      case 'text':
        return v is String && v.length <= 4000;
      case 'enum':
        return v is String && rpStrings(d['options']).contains(v);
      case 'list':
        return v is List &&
            v.length <= 200 &&
            v.every((e) => e is String && e.length <= 400);
      case 'bool':
        return v is bool;
      default:
        return false;
    }
  }

  static Map<String, dynamic> fields(TextStoryBoardCard c) => switch (c.kind) {
    TextStoryBoardCardKind.text => {'text': c.text},
    TextStoryBoardCardKind.kv => {...c.entries},
    TextStoryBoardCardKind.meters => {
      for (final m in c.meters) m.label: m.value,
    },
    TextStoryBoardCardKind.list ||
    TextStoryBoardCardKind.tags => {'items': c.items},
    TextStoryBoardCardKind.scene => {
      for (final k in c.editableRpFields) k: c.sceneState[k],
    },
    _ => {},
  };

  factory RpRun.start(
    RpMap rules,
    List<TextStoryBoardCard> cards,
    TextActionDeck? deck, {
    String opening = '',
    RpMap initial = const {},
  }) {
    if (rules['start'] != null &&
        (rules['start'] is! int || rules['start'] < 0)) {
      throw const FormatException('Invalid start time');
    }
    final sources = <String>{};
    final specs = <String, dynamic>{},
        values = <String, dynamic>{},
        links = rpMap(rules['links']);
    void declare(String key, RpMap d, dynamic v) {
      if (key.isEmpty || specs.containsKey(key) || !valid(d, v)) {
        throw FormatException('Invalid initial state: $key');
      }
      specs[key] = d;
      values[key] = v;
    }

    for (final d in rpRows(rules['states'])) {
      declare(d['id'] as String, d, d['value']);
    }
    void bind(String source, RpMap d, dynamic v) {
      if (!sources.add(source)) {
        throw FormatException('Duplicate source $source');
      }
      final key = links.putIfAbsent(source, () => source) as String;
      if (!specs.containsKey(key)) {
        if (key != source) return; // forward reference, verified below
        declare(key, d, v);
      }
    }

    for (final c in cards) {
      for (final e in fields(c).entries) {
        final meter = c.meters.where((m) => m.label == e.key).firstOrNull;
        bind(rpCell(c.id, e.key), {
          'name': '${c.title} · ${e.key}',
          'type': typeOf(e.value),
          if (meter != null) ...{'max': meter.max, 'min': 0},
          'owner': c.pinToContext && c.rpFields.contains(e.key)
              ? 'both'
              : 'component',
          'gmVisible': c.pinToContext,
          'board': true,
        }, e.value);
      }
    }
    for (final tab in deck?.tabs ?? const <TextActionTab>[]) {
      for (final it in tab.items) {
        bind('deck/${it.id}', {
          'name': it.name,
          'type': 'item',
          'owner': 'both',
          'deck': true,
        }, 1);
      }
    }
    for (final e in links.entries) {
      final spec = rpMap(specs[e.value]);
      if (!sources.contains(e.key) || spec.isEmpty || spec['private'] == true) {
        throw FormatException('Invalid binding ${e.key}');
      }
      if (e.key.startsWith('deck/') && spec['type'] != 'item') {
        throw FormatException('Item required ${e.key}');
      }
    }
    for (final e in initial.entries) {
      if (!valid(rpMap(specs[e.key]), e.value)) {
        final spec = rpMap(specs[e.key]);
        final hint = spec.isEmpty
            ? 'use one of ${specs.keys.join(", ")}'
            : jsonEncode({
                for (final key in ['type', 'min', 'max', 'options'])
                  if (spec.containsKey(key)) key: spec[key],
              });
        throw FormatException(
          'Invalid override ${e.key} at state.${e.key}, expected $hint',
        );
      }
      values[e.key] = e.value;
    }
    return RpRun({
      if (rules['clock'] == 'real')
        'wall': DateTime.now().millisecondsSinceEpoch,
      'rules': rules,
      'specs': specs,
      'links': links,
      'values': values,
      'opening': opening,
      'minutes': rules['start'] ?? 0,
      'goals': rpRows(rules['goals']),
    });
  }

  /// Shared by the live WebView, the isolated render harness and simulation.
  /// A component can only write its own fields, never an arbitrary variable ID.
  TextStory scenePatch(
    TextStory story,
    String cardId,
    RpMap patch, {
    bool generating = false,
    bool paused = false,
  }) {
    if (closed || generating || paused) {
      throw const FormatException('Scene input is locked');
    }
    final card = story.boardCards
        .where((c) => c.id == cardId && c.isScene)
        .singleOrNull;
    if (card == null || patch.isEmpty) {
      throw const FormatException('Invalid scene patch');
    }
    final edits = <String, dynamic>{};
    final mapping = links;
    for (final field in patch.entries) {
      final key = mapping[rpCell(cardId, field.key)];
      if (key is! String) continue;
      if (edits.containsKey(key) &&
          jsonEncode(edits[key]) != jsonEncode(field.value)) {
        throw FormatException('Conflicting component values for $key');
      }
      edits[key] = field.value;
    }
    final updated = story.copyWith(
      boardCards: List.unmodifiable([
        for (final c in story.boardCards)
          if (c.id == cardId)
            c.copyWith(
              sceneState: Map.unmodifiable({...c.sceneState, ...patch}),
              updatedAt: DateTime.now(),
            )
          else
            c,
      ]),
    );
    if (edits.isEmpty) return updated;
    return this.patch(edits, via: 'component').localOutcome().project(updated);
  }

  /// Validate the entire change before publishing any part of it.
  RpRun patch(RpMap edits, {String via = 'gm', int? expected}) {
    if (expected != null && version != expected) {
      throw const FormatException('Stale state');
    }
    final d = specs, v = values;
    for (final e in edits.entries) {
      final spec = rpMap(d[e.key]);
      final owner = spec['owner'] ?? 'gm';
      if (!valid(spec, e.value) ||
          via != 'engine' &&
              (via == 'gm' && spec['gmVisible'] == false ||
                  via != owner && owner != 'both' ||
                  via == 'component' && spec['private'] == true)) {
        throw FormatException('Rejected $via change: ${e.key}');
      }
      v[e.key] = e.value;
    }
    return edits.isEmpty
        ? this
        : withData({
            'values': v,
            'version': version + 1,
            'changed': edits.keys.toList(),
          });
  }

  static const timeKeys = {'@turn', '@day', '@minutes', '@time'};
  RpMap get conditionValues => {
    ...values,
    '@minutes': minutes,
    '@turn': turn,
    '@day': minutes ~/ 1440 + 1,
    '@time': minutes % 1440,
  };
  static bool matches(RpMap v, RpMap c) {
    final k = c['key'], value = v[k], target = c['value'];
    if (!v.containsKey(k)) return false;
    return switch (c['op'] ?? '==') {
      '==' => value == target,
      '!=' => value != target,
      '>=' => value is num && target is num && value >= target,
      '<=' => value is num && target is num && value <= target,
      '>' => value is num && target is num && value > target,
      '<' => value is num && target is num && value < target,
      'contains' =>
        value is List && value.contains(target) ||
            value is String && target is String && value.contains(target),
      _ => false,
    };
  }

  bool allows(RpMap row) {
    final values = conditionValues;
    bool test(RpMap c) => matches(values, c);
    final conditions = rpRows(row['when']);
    if (row.containsKey('when') &&
        (row['when'] is! List ||
            conditions.length != (row['when'] as List).length)) {
      return false;
    }
    return conditions.isEmpty ||
        (row['any'] == true ? conditions.any(test) : conditions.every(test));
  }

  RpRun effect(RpMap row) {
    final out = rpMap(row['set']), old = values;
    for (final e in rpMap(row['add']).entries) {
      if (old[e.key] is! num || e.value is! num || out.containsKey(e.key)) {
        throw FormatException('Invalid change ${e.key}');
      }
      out[e.key] = (old[e.key] as num) + (e.value as num);
    }
    return patch(out, via: 'engine');
  }

  RpRun act(String id, {required int expected}) {
    final a = rpRows(rules['actions']).where((a) => a['id'] == id).singleOrNull;
    if (closed || a == null || version != expected || !allows(a)) {
      throw const FormatException('Unavailable action');
    }
    final out = effect(a);
    return out
        .withData({'lastAction': a['name'] ?? id, 'version': version + 1})
        .advance(
          rules['clock'] == 'action' ? (a['minutes'] as int? ?? 0) : 0,
          tick: false,
        )
        .localOutcome();
  }

  RpRun syncClock(DateTime now) {
    if (rules['clock'] != 'real' || closed) return this;
    final wall = data['wall'] as int? ?? now.millisecondsSinceEpoch;
    final elapsed = ((now.millisecondsSinceEpoch - wall) ~/ 60000).clamp(
      0,
      525600,
    );
    if (elapsed == 0) return this;
    return advance(
      elapsed,
      tick: false,
    ).withData({'wall': wall + elapsed * 60000}).localOutcome();
  }

  Iterable<RpMap> get earnedAwards => rpRows(
    rules['awards'],
  ).where((a) => allows(a) && rpRows(a['when']).isNotEmpty);

  RpRun localOutcome() {
    final list = rpRows(data['goals']);
    for (final g in list) {
      if (rpRows(g['when']).isNotEmpty && allows(g)) g['status'] = 'completed';
    }
    final forced = rpRows(rules['endings'])
        .where(
          (e) =>
              e['forced'] == true && rpRows(e['when']).isNotEmpty && allows(e),
        )
        .firstOrNull;
    return withData({
      'goals': list,
      if (forced != null && ending.isEmpty) 'ending': forced,
    });
  }

  RpRun advance(int delta, {bool tick = true}) {
    if (delta < 0 || delta > 525600) {
      throw const FormatException('Time jump outside range');
    }
    final history = rpMap(data['triggers']);
    final notices = <String>[if (!tick) ...rpStrings(data['notices'])];
    var next = withData({
      'minutes': minutes + delta,
      'turn': turn + (tick ? 1 : 0),
    });
    // Sort daily rows by the actual occurrence, not the minute of day.
    int dueAt(RpMap event) {
      final at = event['at'] as int? ?? 0;
      return event['daily'] == true
          ? next.minutes - ((next.minutes - at) % 1440)
          : at;
    }

    final events =
        [
            ...rpRows(rules['events']),
            for (final row in rpRows(rules['schedule']))
              {...row, 'daily': true, 'id': '@schedule/${row['id']}'},
          ].indexed.map((row) => (dueAt(row.$2), row.$1, row.$2)).toList()
          ..sort((a, b) {
            final time = a.$1.compareTo(b.$1);
            return time == 0 ? a.$2.compareTo(b.$2) : time;
          });
    for (final (due, _, e) in events) {
      final id = e['id'] as String;
      final previous = rpMap(history[id]);
      if (e['disabled'] == true || !next.allows(e)) {
        if (previous.containsKey('since')) {
          previous.remove('since');
          history[id] = previous;
        }
        continue;
      }
      final daily = e['daily'] == true;
      if (next.minutes < due || due < 0) continue;
      if (daily && previous.isEmpty && minutes > due) continue;
      final last = previous['last'] as int?;
      if (last != null &&
          (daily
              ? last >= due
              : e['repeat'] != true ||
                    next.minutes - last < (e['cooldown'] as int? ?? 1))) {
        continue;
      }
      final since =
          previous['since'] as int? ??
          (rpRows(e['when']).isEmpty && last == null ? due : next.minutes);
      final delay = e['delay'] as int? ?? 0;
      if (next.minutes - since < delay) {
        history[id] = {...previous, 'since': since};
        continue;
      }
      next = next.effect(e);
      history[id] = {
        'last': next.minutes,
        'count': (previous['count'] as int? ?? 0) + 1,
      };
      if (e['actor'] is String && e['location'] is String) {
        next = next.withData({
          'locations': {
            ...rpMap(next.data['locations']),
            e['actor'] as String: e['location'],
          },
        });
      }
      if (e['prompt'] is String) {
        final witnesses = rpStrings(e['who']);
        notices.add(
          witnesses.isEmpty
              ? e['prompt'] as String
              : jsonEncode({'event': e['prompt'], 'knownBy': witnesses}),
        );
      }
    }
    return next.withData({
      'triggers': history,
      'notices': notices,
      'version': next.version + 1,
    });
  }

  TextStoryStageState overlay(TextStoryStageState base) {
    var result = base;
    for (final layer in rpRows(rules['effects']).where(allows)) {
      result = result.copyWith(
        bgFx: layer['atmosphere'] is String
            ? TextStageBgFx.fromName(layer['atmosphere'] as String)
            : null,
        bgTone: layer['tone'] as String?,
        composerFx: layer['composer'] is String
            ? TextComposerAuraFx.fromName(layer['composer'] as String)
            : null,
      );
    }
    return result;
  }

  /// Runtime additions own their new fields. Reusing an ID must not
  /// replace the permissions or defaults authored for a registered field.
  RpRun registerCard(TextStoryBoardCard card) {
    final existing = links, definitions = specs, snapshot = values;
    final original = existing.length;
    for (final e in fields(card).entries) {
      final key = rpCell(card.id, e.key);
      if (existing.containsKey(key) || definitions.containsKey(key)) continue;
      final meter = card.meters.where((m) => m.label == e.key).firstOrNull;
      final spec = <String, dynamic>{
        'name': '${card.title} · ${e.key}',
        'type': typeOf(e.value),
        if (meter != null) ...{'min': 0, 'max': meter.max},
        'owner': card.pinToContext && card.rpFields.contains(e.key)
            ? 'both'
            : 'component',
        'board': true,
        'gmVisible': card.pinToContext,
      };
      if (!valid(spec, e.value)) continue;
      existing[key] = key;
      definitions[key] = spec;
      snapshot[key] = e.value;
    }
    if (original == existing.length) return this;
    return withData({
      'links': existing,
      'specs': definitions,
      'values': snapshot,
      'version': version + 1,
    });
  }

  /// State changes from the live deck keep any linked cards in sync.
  TextStory deckChanged(TextStory story, TextActionDeck deck, String via) {
    final before =
        story.actionDeck?.tabs
            .expand((t) => t.items)
            .map((e) => e.id)
            .toSet() ??
        <String>{};
    final now = deck.tabs.expand((t) => t.items).map((e) => e.id).toSet();
    var run = this;
    final bound = links;
    if (story.stageRp) {
      final definitions = specs, snapshot = values;
      final original = bound.length;
      for (final it in deck.tabs.expand((tab) => tab.items)) {
        final key = 'deck/${it.id}';
        if (bound.containsKey(key) || definitions.containsKey(key)) continue;
        bound[key] = key;
        definitions[key] = {
          'deck': true,
          'type': 'item',
          'name': it.name,
          'owner': 'both',
        };
        snapshot[key] = 1;
      }
      if (original != bound.length) {
        run = withData({
          'links': bound,
          'specs': definitions,
          'values': snapshot,
        });
      }
    }
    final changes = <String, dynamic>{};
    for (final id in before.difference(now)) {
      final k = bound['deck/$id'];
      if (k is String) changes[k] = 0;
    }
    for (final id in now.difference(before)) {
      final k = bound['deck/$id'];
      if (k is String) changes[k] = 1;
    }
    final next = story.copyWith(actionDeck: deck);
    final counts = rpMap(data['removed']);
    for (final id in before.difference(now)) {
      final k = bound['deck/$id'];
      if (k is String) counts[k] = values[k];
    }
    for (final id in now.difference(before)) {
      final k = bound['deck/$id'];
      if (k is String && via == 'engine' && counts.containsKey(k)) {
        changes[k] = counts.remove(k);
      }
    }
    return changes.isEmpty
        ? next
        : run
              .patch(changes, via: via)
              .withData({'removed': counts})
              .project(next);
  }

  TextStory project(TextStory story) {
    final v = values, bindings = links;
    final cards = <TextStoryBoardCard>[];
    for (final c in story.boardCards) {
      var card = c;
      final prefix = '${Uri.encodeComponent(c.id)}/';
      for (final b in bindings.entries.where((b) => b.key.startsWith(prefix))) {
        final key = Uri.decodeComponent(b.key.substring(prefix.length)),
            value = v[b.value];
        if (value == null) continue;
        switch (c.kind) {
          case TextStoryBoardCardKind.text:
            card = card.copyWith(text: '$value');
          case TextStoryBoardCardKind.kv:
            card = card.copyWith(entries: {...card.entries, key: '$value'});
          case TextStoryBoardCardKind.scene:
            card = card.copyWith(sceneState: {...card.sceneState, key: value});
          case TextStoryBoardCardKind.meters:
            if (value is! num ||
                card.meters.any(
                  (m) => m.label == key && (value < 0 || value > m.max),
                )) {
              throw FormatException('Invalid meter $key');
            }
            card = card.copyWith(
              meters: [
                for (final m in card.meters)
                  m.label == key ? m.copyWith(value: value.toDouble()) : m,
              ],
            );
          case TextStoryBoardCardKind.list:
          case TextStoryBoardCardKind.tags:
            if (value is! List) throw FormatException('List required $key');
            final items = rpStrings(value);
            final done = {
              for (final (i, s) in c.items.indexed)
                if (i < c.checked.length && c.checked[i]) s,
            };
            card = card.copyWith(
              items: items,
              checked: items.map(done.contains).toList(),
            );
          case TextStoryBoardCardKind.svg:
            break;
        }
      }
      cards.add(card);
    }
    final deck = story.actionDeck;
    final tabs = <TextActionTab>[];
    if (deck != null) {
      final definitions = specs;
      final registered = rpMap(rules['links']);
      for (final tab in deck.tabs) {
        final items = <TextActionItem>[];
        for (final it in tab.items) {
          final key = bindings['deck/${it.id}'], qty = v[key];
          if (qty is! num ||
              rpMap(definitions[key])['deck'] == true &&
                  !registered.containsValue(key)) {
            items.add(it);
            continue;
          }
          final base =
              story.initialActionDeck?.tabs
                  .expand((t) => t.items)
                  .where((e) => e.id == it.id)
                  .firstOrNull ??
              it;
          items.add(
            it.copyWith(
              enabled: qty > 0 && base.enabled,
              meta: '${base.meta} ×$qty'.trim(),
            ),
          );
        }
        tabs.add(tab.copyWith(items: items));
      }
    }
    return story.copyWith(
      rp: this,
      boardCards: cards,
      actionDeck: deck?.copyWith(tabs: tabs),
    );
  }
}
