import 'dart:convert';
import '../models/rp_project.dart';
import '../models/text_studio/text_studio_models.dart';
import 'work_library_service.dart';

typedef RpSimulation = ({
  RpSession session,
  RpProject project,
  int opening,
  RpMap report,
});
typedef RpGmContext = RpMap Function(RpSession, String);

RpMap simulateRp(RpProject source, RpMap args, {RpGmContext? gm}) =>
    runRpSimulation(source, args, gm: gm).report;

int rpOpeningIndex(RpProject project, Object? raw) {
  final value = raw ?? project.defaultOpening;
  if (value is! int || value < 0 || value >= project.openings.length) {
    throw FormatException(
      'opening: expected index 0..${project.openings.length - 1}, got $value',
    );
  }
  return value;
}

Set<String> rpProgressInput(RpProject doc, Object? raw) {
  if (raw == null) return {};
  final allowed = {
    for (final o in doc.openings) 'opening:${o.id}',
    for (final i in doc.openings.asMap().keys)
      for (final group in ['endings', 'awards'])
        for (final e in rpRows(doc.resolveOpening(i).rules[group]))
          '${group == 'endings' ? 'ending' : 'award'}:${e['id']}',
  };
  if (raw is! List || raw.any((x) => !allowed.contains(x))) {
    throw FormatException(
      'progress: expected a list of known IDs from ${allowed.join(", ")}',
    );
  }
  return raw.cast<String>().toSet();
}

RpMap rpOpeningAccess(RpProject doc, int i, Set<String> progress) {
  final o = doc.openings[i].options;
  final needs = rpStrings(o['requires']);
  final open = doc.unlocked(i, progress);
  final mode = o['locked'] ?? 'show';
  final missingCount =
      (o['count'] as int? ?? 0) -
      progress.where((e) => e.startsWith('ending:')).length;
  return {
    'opening': i,
    'id': doc.openings[i].id,
    'unlocked': open,
    'locked': mode,
    'visible': open || mode != 'hidden',
    'requires': needs,
    'any': o['any'] == true,
    'missing': o['any'] == true && needs.any(progress.contains)
        ? <String>[]
        : needs.where((k) => !progress.contains(k)).toList(),
    'missingEndings': missingCount > 0 ? missingCount : 0,
    if (!open && mode == 'hint') 'hint': o['hint'] ?? '',
  };
}

List<String> rpLocalFields(TextStory story, String id, RpMap patch) {
  final c = story.boardCards.where((c) => c.isScene && c.id == id).firstOrNull;
  if (c == null) return [];
  return patch.keys
      .where(
        (k) => !c.sceneState.containsKey(k) && !c.stateSchema.containsKey(k),
      )
      .toList();
}

void requireRpAccess(RpMap a) {
  if (a['unlocked'] == true) return;
  final missing = rpStrings(a['missing']);
  final count = a['missingEndings'] as int? ?? 0;
  final message = [
    'opening[${a['opening']}] locked.',
    if (missing.isNotEmpty) 'Missing $missing.',
    if (count > 0) '$count more ${count == 1 ? 'ending' : 'endings'} required.',
  ];
  throw FormatException(message.join(' '));
}

/// Each playthrough is reconstructed in memory. No library or agent client.
RpSimulation runRpSimulation(RpProject source, RpMap args, {RpGmContext? gm}) {
  final i = rpOpeningIndex(source, args['opening']);
  final initialProgress = rpProgressInput(source, args['progress']);
  final progress = {...initialProgress};
  final initialAccess = rpOpeningAccess(source, i, progress);
  var access = initialAccess;
  if (args['respectLocks'] == true) requireRpAccess(access);
  if (args['state'] != null && args['state'] is! Map) {
    throw const FormatException(
      'state: expected an object mapping state IDs to values',
    );
  }
  final work = 'simulation_${source.id}';
  RpSession start(RpProject d, int index, int seq, RpMap state) =>
      buildRpSession(
        d,
        index,
        (work: work, edition: 0),
        'simulation-$seq',
        null,
        'local',
        overrides: state,
      );
  final seedDoc = source.resolveOpening(i);
  final seed = start(seedDoc, i, 0, rpMap(args['state']));
  var active = seedDoc;
  var session = seed;
  var index = i;
  final steps = rpRows(args['steps']);
  if (args['steps'] != null &&
      (args['steps'] is! List ||
          steps.length != (args['steps'] as List).length)) {
    throw const FormatException('steps: expected a list of simulation steps');
  }
  final reports = <RpMap>[];
  final awards = <String>{
    for (final k in progress)
      if (k.startsWith('award:')) k.substring(6),
  };
  final startingAwards = {...awards};
  progress.add('opening:${source.openings[i].id}');
  var current = seed.story;
  for (final (n, step) in steps.indexed) {
    final before = current;
    final run = before.rp;
    final result = <String, dynamic>{
      'step': n + 1,
      'kind': step['kind'],
      'version': run.version,
    };
    TextStory next = before;
    var restarted = false;
    try {
      final kind = step['kind'];
      if (kind == 'reset') {
        session = seed;
        next = seed.story;
        active = seedDoc;
        index = i;
        access = initialAccess;
        progress
          ..clear()
          ..addAll(initialProgress)
          ..add('opening:${source.openings[i].id}');
        awards
          ..clear()
          ..addAll(startingAwards);
        restarted = true;
      } else if (kind == 'newGame') {
        final j = rpOpeningIndex(source, step['opening']);
        final a = rpOpeningAccess(source, j, progress);
        result['access'] = a;
        if (step['bypass'] != true) requireRpAccess(a);
        final copy = RpProject.decode(source.encode());
        final carry = rpStrings(copy.openings[j].options['carry']);
        final inherit =
            step['inherit'] == true &&
            copy.rules['inherit'] == true &&
            carry.isNotEmpty;
        if (inherit) copy.inheritFrom(j, before, work: work);
        final doc = copy.resolveOpening(j);
        final fresh = start(doc, j, n + 1, {});
        result['inherited'] = !inherit
            ? <String>[]
            : carry
                  .where(
                    (id) => id.startsWith('memory:')
                        ? run.memories.any(
                            (m) =>
                                m['past'] != true && id == 'memory:${m['id']}',
                          )
                        : run.values.containsKey(id),
                  )
                  .toList();
        index = j;
        access = a;
        active = doc;
        session = fresh;
        next = fresh.story;
        progress.add('opening:${source.openings[j].id}');
        restarted = true;
      } else {
        if (run.closed) throw const FormatException('closed');
        if (step['version'] != null && step['version'] != run.version) {
          throw const FormatException('stale');
        }
        if (step['paused'] == true || step['generating'] == true) {
          throw const FormatException('busy');
        }
        if (kind == 'action' || kind == 'item') {
          final item = kind == 'item';
          final id = step['id'];
          if (id is! String || id.isEmpty) {
            throw const FormatException('missing');
          }
          final a = rpRows(
            run.rules['actions'],
          ).where((e) => e[item ? 'item' : 'id'] == id).firstOrNull;
          if (a != null) {
            result['conditions'] = _conditions(run, a);
            result['any'] = a['any'] == true;
            result['name'] = a['name'] ?? id;
          }
          if (item) {
            final it = before.actionDeck?.tabs
                .expand((t) => t.items)
                .where((it) => it.id == id)
                .firstOrNull;
            if (it == null || !it.enabled) {
              throw const FormatException('unavailable');
            }
            result['item'] = it.name;
          }
          if (a == null && !item) throw const FormatException('missing');
          if (a != null && !run.allows(a)) {
            throw const FormatException('condition');
          }
          if (a == null || a['narrate'] == true) {
            result['pendingGM'] = true;
          } else {
            next = run
                .act(a['id'] as String, expected: run.version)
                .project(before);
          }
        } else if (kind == 'scene') {
          final local = rpLocalFields(
            session.story,
            step['id'] as String,
            rpMap(step['patch']),
          );
          if (local.isNotEmpty) {
            result['localFields'] = local;
            if (args['strictFields'] == true) {
              throw FormatException('patch: undeclared local fields $local');
            }
          }
          next = run.scenePatch(
            before,
            step['id'] as String,
            rpMap(step['patch']),
          );
        } else if (kind == 'turn') {
          if (step['reply'] != null && step['reply'] is! RpMap) {
            throw const FormatException('reply');
          }
          final reply = rpMap(step['reply']);
          if (reply.containsKey('minutes') && run.rules['clock'] != 'gm') {
            result['ignoredMinutes'] = true;
            result['clockMode'] = run.rules['clock'] ?? 'off';
          }
          if (reply.containsKey('memory') &&
              (reply['memory'] is! List ||
                  rpRows(reply['memory']).length !=
                      (reply['memory'] as List).length)) {
            throw const FormatException(
              'reply.memory: expected an array of records',
            );
          }
          next = run.conclude(rpMap(step['reply']), 'sim-$n:0').project(before);
        } else {
          throw const FormatException('unknown');
        }
      }
      result['accepted'] = true;
    } on Object catch (e) {
      next = before;
      result['accepted'] = false;
      result['reason'] = e is FormatException ? e.message : e.toString();
    }
    final after = next.rp;
    final old = run.values, values = after.values;
    final triggers = rpMap(after.data['triggers']),
        prior = rpMap(run.data['triggers']);
    final changed = [
      for (final e in values.entries)
        if (jsonEncode(old[e.key]) != jsonEncode(e.value))
          {
            'id': e.key,
            'name': rpMap(after.specs[e.key])['name'] ?? e.key,
            'from': old[e.key],
            'to': e.value,
          },
    ];
    final events = <RpMap>[];
    for (final e in triggers.entries) {
      if ((rpMap(e.value)['count'] ?? 0) >
          (rpMap(prior[e.key])['count'] ?? 0)) {
        final row = [
          ...rpRows(after.rules['events']),
          for (final s in rpRows(after.rules['schedule']))
            {...s, 'id': '@schedule/${s['id']}'},
        ].where((a) => a['id'] == e.key).firstOrNull;
        events.add({
          'id': e.key,
          'name': row?['name'] ?? e.key,
          'prompt': row?['prompt'],
        });
      }
    }
    final gained = <String>[];
    if (result['accepted'] == true &&
        result['pendingGM'] != true &&
        !restarted) {
      if (after.ending['id'] is String && after.ending['custom'] != true) {
        progress.add('ending:${after.ending['id']}');
      }
      for (final a in after.earnedAwards) {
        progress.add('award:${a['id']}');
        if (awards.add(a['id'] as String)) {
          gained.add(a['name'] as String? ?? a['id'] as String);
        }
      }
    }
    reports.add({
      ...result,
      'changes': changed,
      'events': events,
      'awards': gained,
      'minutes': restarted ? 0 : after.minutes - run.minutes,
      'opening': index,
      if (!restarted && after.memories.length > run.memories.length)
        'recorded': after.memories
            .skip(run.memories.length)
            .map((m) => m['id'])
            .toList(),
      'time': after.clock,
      'turn': after.turn,
      'nextVersion': after.version,
      'goals': rpRows(after.data['goals']),
      'endings': [
        for (final row in rpRows(after.rules['endings']))
          {
            'id': row['id'],
            'name': row['name'],
            'eligible': after.allows(row),
            'conditions': _conditions(after, row),
            'any': row['any'] == true,
            'reached': after.ending['id'] == row['id'],
          },
      ],
      if (after.ending.isNotEmpty) 'ending': after.ending['name'],
    });
    current = next;
  }
  final finalSession = (story: current, lore: session.lore);
  final inspect = args['inspect'];
  final r = current.rp;
  return (
    session: finalSession,
    project: active,
    opening: index,
    report: {
      'opening': index,
      'access': access,
      'progress': progress.toList(),
      'openings': [
        for (final j in source.openings.asMap().keys)
          rpOpeningAccess(source, j, progress),
      ],
      if (inspect == 'all' || inspect == 'memory')
        'memory': {
          'history': r.memories,
          'journal': r.publicMemories.where((m) => m['past'] != true).toList(),
          'npc': {
            for (final name in {
              ...active.actors.map((a) => a.name),
              ...r.memories.expand((m) => rpStrings(m['who'])),
            })
              name: r.forNpc(name),
          },
          'chapters': r.chapters(),
        },
      if (inspect == 'all' || inspect == 'gm')
        'gm':
            gm?.call(finalSession, args['input'] as String? ?? '') ??
            (throw const FormatException(
              'inspect: GM preview requires the workshop context builder',
            )),
      'isolated': true,
      'initial': session.story.rp.values,
      'steps': reports,
      'values': current.rp.values,
      'bindings': current.rp.links,
      'clock': current.rp.clock,
      'version': current.rp.version,
      'awards': awards.toList(),
      'items': [
        for (final tab in current.actionDeck?.tabs ?? const <TextActionTab>[])
          for (final it in tab.items)
            {'id': it.id, 'enabled': it.enabled, 'meta': it.meta},
      ],
      'scenes': {
        for (final c in current.boardCards.where((c) => c.isScene))
          c.id: c.sceneState,
      },
      'ending': current.rp.ending['name'],
      'closed': current.rp.closed,
    },
  );
}

List<RpMap> _conditions(RpRun run, RpMap row) {
  final values = run.conditionValues;
  return [
    for (final c in rpRows(row['when']))
      {...c, 'actual': values[c['key']], 'pass': RpRun.matches(values, c)},
  ];
}
