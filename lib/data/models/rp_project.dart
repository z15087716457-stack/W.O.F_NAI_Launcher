import 'dart:convert';

import 'package:uuid/uuid.dart';
import 'package:crypto/crypto.dart';
import 'text_studio/scene_html_sanitizer.dart';

import 'text_studio/text_narrative_stage_parser.dart';
import 'text_studio/text_studio_models.dart';

part 'rp_component_media.dart';

String rpId() => const Uuid().v4();

typedef RpDraftSnapshot = ({RpProject project, int revision});

typedef RpDraftBinding = ({
  bool Function(String id) flush,
  String? Function(String id) focus,
  RpDraftSnapshot? Function(String id) current,
  void Function(RpProject next, int revision) replace,
});

/// A beat owns its cues. Reordering two identical sentences must also move
/// their audio and character direction, without retargeting the next sentence.
class RpBeat {
  RpBeat({String? id, this.text = '', Map<String, String>? cues})
    : id = id ?? rpId(),
      cues = cues ?? {};

  final String id;
  String text;
  final Map<String, String> cues;
  final extra = <Map<String, String>>[];
  String operator [](String key) => cues[key] ?? '';
  void operator []=(String key, String value) {
    if (value.isEmpty) {
      cues.remove(key);
    } else {
      cues[key] = value;
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'cues': cues,
    if (extra.isNotEmpty) 'extra': extra,
  };
  factory RpBeat.read(Map<String, dynamic> v) =>
      RpBeat(
          id: v['id'] as String,
          text: v['text'] as String,
          cues: Map<String, String>.from(v['cues'] as Map),
        )
        ..extra.addAll(
          rpRows(
            v['extra'],
          ).map((e) => e.map((k, v) => MapEntry(k, v.toString()))),
        );

  String markup(List<TextStageEntity> actors) {
    String attr(String v) => v.replaceAll(RegExp(r'["<>\r\n]'), ' ').trim();
    if (extra.isNotEmpty) {
      final before = StringBuffer(),
          after = StringBuffer(),
          simultaneous = StringBuffer();
      final inline = <int, StringBuffer>{};
      for (final op in extra) {
        final anchor = op['anchor'] ?? '';
        final pos = anchor.isEmpty ? -1 : text.indexOf(anchor);
        if (anchor.isNotEmpty && pos < 0) continue;
        final out = pos >= 0
            ? inline.putIfAbsent(pos, StringBuffer.new)
            : switch (op['when']) {
                'after' => after,
                'before' => before,
                _ => simultaneous,
              };
        final pause = int.tryParse(op['wait'] ?? '') ?? 0;
        if (pause > 0) out.write('<pause ms="${pause.clamp(1, 60000)}"/>');
        out.write(
          RpBeat(id: id, cues: {...op, 'silent': 'true'}).markup(actors),
        );
      }
      var body = text;
      for (final pos in inline.keys.toList()..sort((a, b) => b.compareTo(a))) {
        body = body.replaceRange(pos, pos, inline[pos].toString());
      }
      final base = RpBeat(
        id: id,
        text: '$simultaneous$body',
        cues: cues,
      ).markup(actors);
      return '$before$base$after';
    }
    final out = StringBuffer();
    final bg = this['bg'];
    if (bg.isNotEmpty) {
      out.write(
        '<bg id="${attr(bg)}" transition="${this['transition']}" blur="${this['blur'] == 'true'}"/>',
      );
    }
    for (final track in ['bgm', 'amb', 'sfx']) {
      final sound = this[track];
      if (sound.isNotEmpty) {
        final level =
            double.tryParse(
              this['${track}Vol'].isEmpty ? this['vol'] : this['${track}Vol'],
            ) ??
            1;
        final fade = int.tryParse(this['fade']);
        out.write(
          '<$track id="${attr(sound)}" vol="${level.clamp(0, 1)}"${fade == null ? '' : ' fade="${fade.clamp(0, 10000)}"'}/>',
        );
      }
    }
    final actor = actors.where((e) => e.id == this['actor']).firstOrNull;
    if (actor == null) return '$out$text';
    final name = attr(actor.name);
    if (this['leave'] == 'true') {
      return '$out<cue id="${attr(actor.id)}" leave="true"/>$text';
    }
    final visual = [
      for (final k in [
        'slot',
        'pose',
        'expr',
        'flip',
        'scale',
        'style',
        'kine',
        'fx',
      ])
        if (this[k].isNotEmpty) '$k="${attr(this[k])}"',
    ].join(' ');
    if (this['silent'] == 'true' ||
        text.trim().isEmpty ||
        actor.kind != TextStageEntityKind.person) {
      return '$out<cue id="${attr(actor.id)}" $visual/>$text';
    }
    return '$out<say name="$name" id="${attr(actor.id)}" $visual>$text</say>';
  }
}

/// One clock for markup anchors, explicit pauses, visual reactions and sound.
/// The final reading interval leaves the last cue visible before the next beat.
class RpSequence {
  RpSequence(RpProject doc, RpBeat beat) {
    final parsed = TextNarrativeStageParser.parse(beat.markup(doc.actors));
    final ops = parsed.blocks.expand((b) => b.ops).toList();
    final length = ops.whereType<TextStageTextOp>().fold<int>(
      0,
      (n, v) => n + v.runeLength,
    );
    final reading = (length * 78).clamp(450, 14700);
    var elapsed = 0, chars = 0;
    for (final op in ops) {
      if (op is TextStagePauseOp) {
        elapsed += op.ms;
      } else if (op is TextStageTextOp) {
        chars += op.runeLength;
      } else if (op is TextStageAudioOp || op is TextStageVisualOp) {
        events.add((
          ms: elapsed + (length == 0 ? 0 : chars * reading ~/ length),
          op: op,
        ));
      }
    }
    duration = elapsed + reading + 1300;
  }
  final events = <({int ms, TextStageInlineOp op})>[];
  late final int duration;
  TextStageVisualSnapshot frame(
    RpProject doc,
    TextStageVisualSnapshot prior,
    int elapsed,
    int index,
  ) {
    var snap = prior;
    for (final (i, e) in events.indexed) {
      if (e.ms > elapsed) break;
      final op = e.op;
      if (op is TextStageVisualOp) {
        snap = TextNarrativeStageParser.applyVisualOp(
          snap,
          op,
          entities: doc.actors,
          backdrops: doc.backgrounds,
          fxSeq: (index + 1) * 1000 + i,
        );
      }
    }
    return snap;
  }
}

class RpRevision {
  const RpRevision(this.number, this.time, this.source, this.reason, this.task);
  final int number;
  final DateTime time;
  final String source, reason, task;
}

class RpOpening {
  RpOpening({String? id, List<RpBeat>? lines})
    : id = id ?? rpId(),
      lines = lines ?? [RpBeat()];
  final String id;
  final List<RpBeat> lines;
  final options = <String, dynamic>{};
  Map<String, dynamic> toJson() => {
    'id': id,
    'lines': lines,
    if (options.isNotEmpty) 'options': options,
  };
  factory RpOpening.read(Map<String, dynamic> v) => RpOpening(
    id: v['id'] as String,
    lines: (v['lines'] as List)
        .cast<Map<String, dynamic>>()
        .map(RpBeat.read)
        .toList(),
  )..options.addAll(rpMap(v['options']));
}

/// Pure authoring document. No access tokens, agent sessions, play history,
/// viewport selection or global resource pointers cross this boundary.
class RpProject {
  RpProject({String? id, required this.title}) : id = id ?? rpId();
  final String id;
  String title;
  String description = '',
      player = '',
      world = '',
      guidance = '',
      cover = '',
      notes = '';
  final rules = <String, dynamic>{};
  final scenarios = <String, dynamic>{};
  String atmosphere = 'none';
  final actors = <TextStageEntity>[];
  final profiles = <String, String>{};
  final backgrounds = <TextStageBackdropAsset>[];
  final audio = <TextCustomAudioEntry>[];
  final lore = <TextLorebookEntry>[];
  final panels = <TextStoryBoardCard>[];
  final openings = [RpOpening()];
  TextActionDeck deck = const TextActionDeck();
  int defaultOpening = 0;

  RpMap get compiledRules {
    final r = {...rules};
    if (r.containsKey('endings')) {
      r['endings'] = [
        for (final e in rpRows(r['endings']))
          {
            ...e,
            if (e['lines'] != null)
              'script': rpRows(e['lines'])
                  .map(
                    (v) => RpBeat.read({
                      'id': 'ending',
                      'cues': <String, String>{},
                      'text': '',
                      ...v,
                    }).markup(actors),
                  )
                  .join('\n\n'),
          },
      ];
    }
    return r;
  }

  RpProject resolveOpening(int index) {
    final data = fields
      ..remove('notes')
      ..remove('scenarios');
    final options = openings[index].options;
    final overrides = rpMap(options['overrides']);
    for (final e in overrides.entries) {
      if (const {
        'player',
        'world',
        'guidance',
        'atmosphere',
        'profiles',
        'lore',
        'panels',
        'actors',
        'deck',
      }.contains(e.key)) {
        data[e.key] = e.value;
      }
    }
    data['rules'] = {...rules, ...rpMap(options['rules'])};
    for (final key in ['world', 'guidance']) {
      final append = options[key];
      if (append is String && append.trim().isNotEmpty) {
        data[key] = '${data[key]}\n$append'.trim();
      }
    }
    final allow = rpStrings(options['endings']);
    if (options.containsKey('endings')) {
      (data['rules'] as Map)['endings'] = rpRows(
        (data['rules'] as Map)['endings'],
      ).where((e) => allow.contains(e['id'])).toList();
    }
    final knowledge = options['knowledge'];
    if (knowledge is String && knowledge.isNotEmpty) {
      data['guidance'] =
          '${data['guidance']}\n[Starting knowledge and limits] $knowledge';
    }
    return RpProject.decode(jsonEncode(data));
  }

  /// Apply only an explicitly chosen save's allow-listed facts to a launch copy.
  /// No whole session or checkpoint is imported into the new timeline.
  void inheritFrom(int index, TextStory from, {required String work}) {
    final options = openings[index].options;
    final carry = rpStrings(options['carry']).toSet();
    if (rules['inherit'] != true || carry.isEmpty) return;
    final origin = from.timeline.origin;
    if (origin == null ||
        origin.work != work ||
        work.startsWith('rp_trial_') ||
        from.blocks.isEmpty) {
      throw const FormatException('Invalid inheritance source');
    }
    final active = resolveOpening(index);
    final schema = RpRun.start(
      active.compiledRules,
      active.panels,
      active.deck,
    ).specs;
    final inherited = <String, dynamic>{};
    for (final e in from.rp.values.entries) {
      if (!carry.contains(e.key) || e.key.startsWith('memory:')) continue;
      if (!RpRun.valid(rpMap(schema[e.key]), e.value)) {
        throw FormatException('Incompatible state: ${e.key}');
      }
      inherited[e.key] = e.value;
    }
    options['source'] = {
      'story': from.id,
      'edition': origin.edition,
      'edge': TextWorldline.key(from.blocks.last),
    };
    options['initial'] = {...rpMap(options['initial']), ...inherited};
    final memories = from.rp.memories.where(
      (m) => carry.contains('memory:${m['id']}') && m['past'] != true,
    );
    if (memories.isNotEmpty) {
      options['guidance'] = [
        options['guidance'] ?? '',
        ...memories.map((e) => e['text']),
      ].join('\n');
    }
  }

  bool unlocked(int index, Set<String> awards) {
    final options = openings[index].options;
    final needs = rpStrings(options['requires']);
    final count = options['count'] as int? ?? 0;
    if (awards.where((v) => v.startsWith('ending:')).length < count) {
      return false;
    }
    return needs.isEmpty ||
        (options['any'] == true
            ? needs.any(awards.contains)
            : needs.every(awards.contains));
  }

  String script({int? opening, int? through}) {
    final lines = openings[opening ?? defaultOpening].lines;
    return lines
        .take(through == null ? lines.length : through + 1)
        .map((line) => line.markup(actors))
        .where((s) => s.trim().isNotEmpty)
        .join('\n\n');
  }

  String get memory => [
    if (player.trim().isNotEmpty) '[Player] $player',
    world.trim(),
    for (final a in actors)
      if ((profiles[a.id] ?? '').trim().isNotEmpty)
        '[${a.name}] ${profiles[a.id]}',
  ].where((s) => s.isNotEmpty).join('\n');

  TextStageVisualSnapshot visual(String markup) =>
      TextNarrativeStageParser.extractFinalVisualSnapshot(
        markup,
        entities: actors.where((a) => a.hasAnyAssets).toList(),
        backdrops: backgrounds,
      );

  Set<String> get images => {
    for (final a in actors) ...a.referencedFileNames,
    for (final b in backgrounds) b.fileName,
  };

  Iterable<String> get brokenRefs sync* {
    for (final opening in openings) {
      for (final line in opening.lines.expand(
        (b) => [b, for (final e in b.extra) RpBeat(id: b.id, cues: e)],
      )) {
        final actor = actors.where((e) => e.id == line['actor']).firstOrNull;
        if (line['actor'].isNotEmpty && actor == null) yield line['actor'];
        if (line['expr'].isNotEmpty &&
            actor != null &&
            !actor.variants.any((v) => v.id == line['expr'])) {
          yield line['expr'];
        }
        if (line['pose'].isNotEmpty &&
            actor != null &&
            !actor.poses.any((v) => v.id == line['pose'])) {
          yield line['pose'];
        }
        if (line['bg'].isNotEmpty &&
            line['bg'] != 'off' &&
            !backgrounds.any((b) => b.id == line['bg'])) {
          yield line['bg'];
        }
        for (final key in ['bgm', 'amb', 'sfx']) {
          final sound = line[key];
          if (sound.startsWith('custom:') &&
              !audio.any((a) => a.customRef == sound)) {
            yield sound;
          }
        }
      }
    }
  }

  void removeActor(String id) {
    actors.removeWhere((a) => a.id == id);
    profiles.remove(id);
    for (final o in openings) {
      for (final b in o.lines) {
        for (final e in b.extra.where((e) => e['actor'] == id)) {
          e.removeWhere((k, _) => actorKeys.contains(k));
        }
      }
      for (final line in o.lines.where((b) => b['actor'] == id)) {
        line.cues.removeWhere((k, _) => RpProject.actorKeys.contains(k));
      }
    }
  }

  static const actorKeys = {
    'actor',
    'expr',
    'pose',
    'flip',
    'scale',
    'slot',
    'style',
    'kine',
    'fx',
    'silent',
    'leave',
  };

  Map<String, dynamic> get fields =>
      jsonDecode(encode()) as Map<String, dynamic>;

  List<String> differences(RpProject other) {
    final before = other.fields;
    return [
      for (final e in fields.entries)
        if (e.key != 'id' && jsonEncode(before[e.key]) != jsonEncode(e.value))
          e.key,
      for (final k in before.keys)
        if (!fields.containsKey(k)) k,
    ];
  }

  RpProject restoreFields(RpProject source, Iterable<String> keys) {
    final data = fields, old = source.fields;
    for (final key in keys) {
      if (key == 'id' || key == 'format') continue;
      if (old.containsKey(key)) {
        data[key] = old[key];
      } else {
        data.remove(key);
      }
    }
    return RpProject.decode(jsonEncode(data));
  }

  bool indirectOnly(List<String> paths) =>
      paths.isNotEmpty &&
      paths.every(
        (path) =>
            path.toLowerCase().endsWith('filename') &&
            !path.contains('/panels/'),
      );

  Map<String, List<String>> get mediaUses {
    final refs = <String, List<String>>{};
    void walk(dynamic node, String path) {
      if (node is Map) {
        for (final e in node.entries) {
          walk(e.value, '$path/${e.key}');
        }
      } else if (node is List) {
        for (final (i, v) in node.indexed) {
          walk(v, '$path/$i');
        }
      } else if (node is String &&
          (path.toLowerCase().endsWith('filename') ||
              path.endsWith('/cover') ||
              path.contains('/assets/')) &&
          node.isNotEmpty) {
        (refs[node] ??= []).add(path);
      }
    }

    walk(fields, '');
    for (final group in ['awards', 'endings']) {
      for (final (i, e) in rpRows(rules[group]).indexed) {
        final path = '/rules/$group/$i';
        final ids = {e['person']},
            sounds = {e['track']},
            backgroundIds = <dynamic>{};
        for (final beat in rpRows(e['lines'])) {
          for (final op in [rpMap(beat['cues']), ...rpRows(beat['extra'])]) {
            ids.add(op['actor']);
            sounds.addAll([op['bgm'], op['sfx'], op['amb']]);
            backgroundIds.add(op['bg']);
          }
        }
        for (final actor in actors.where((a) => ids.contains(a.id))) {
          for (final f in actor.referencedFileNames) {
            (refs[f] ??= []).add('$path/actor');
          }
        }
        for (final track in audio.where((a) => sounds.contains(a.customRef))) {
          (refs[track.fileName] ??= []).add('$path/audio');
        }
        for (final bg in backgrounds.where(
          (a) => backgroundIds.contains(a.id),
        )) {
          (refs[bg.fileName] ??= []).add('$path/bg');
        }
      }
    }
    for (final o in openings) {
      for (final b in o.lines.expand(
        (b) => [b, for (final cue in b.extra) RpBeat(id: b.id, cues: cue)],
      )) {
        final bg = backgrounds.where((e) => e.id == b['bg']).firstOrNull;
        if (bg != null) {
          (refs[bg.fileName] ??= []).add('/openings/${o.id}/${b.id}/bg');
        }
        for (final a in actors.where((e) => e.id == b['actor'])) {
          for (final f in a.referencedFileNames) {
            (refs[f] ??= []).add('/openings/${o.id}/${b.id}/actor');
          }
        }
        for (final a in audio.where(
          (e) => b.cues.values.contains(e.customRef),
        )) {
          (refs[a.fileName] ??= []).add('/openings/${o.id}/${b.id}/audio');
        }
      }
    }
    return refs;
  }

  String encode({bool edition = false}) => jsonEncode({
    'format': 1,
    'id': id,
    'title': title,
    'description': description,
    'player': player,
    'world': world,
    'guidance': guidance,
    'cover': cover,
    'atmosphere': atmosphere,
    if (!edition) 'notes': notes,
    'actors': actors,
    'profiles': profiles,
    'backgrounds': backgrounds,
    'audio': audio,
    'lore': lore,
    'deck': deck,
    'panels': [
      for (final c in panels)
        c.copyWith(clearForgeSessionFile: true, previousHtml: '').toJson(),
    ],
    'openings': openings,
    'default': defaultOpening,
    if (rules.isNotEmpty) 'rules': rules,
    if (!edition && scenarios.isNotEmpty) 'scenarios': scenarios,
  });

  /// Shape checks are independent of the completeness checks at publish time.
  /// An unfinished work may reference a future state but must remain editable.
  static void _checkDraftOptions(RpMap data) {
    Never fail(String path) => throw FormatException('Invalid RP field $path');
    RpMap object(Object? x, String path) => x is RpMap ? x : fail(path);
    List<RpMap> rows(RpMap v, String k) {
      if (!v.containsKey(k)) return [];
      final list = v[k];
      if (list is! List) fail(k);
      return [for (final (i, r) in list.indexed) object(r, '$k/$i')];
    }

    void strings(RpMap v, List<String> keys) {
      for (final k in keys) {
        if (v.containsKey(k) && v[k] is! String) fail(k);
      }
    }

    void lists(RpMap v, List<String> keys) {
      for (final k in keys) {
        if (v.containsKey(k) &&
            (v[k] is! List ||
                rpStrings(v[k]).length != (v[k] as List).length)) {
          fail(k);
        }
      }
    }

    void numbers(RpMap v, List<String> keys) {
      for (final k in keys) {
        if (v.containsKey(k) && (v[k] is! int || v[k] < 0 || v[k] > 525600)) {
          fail(k);
        }
      }
    }

    void validateRules(RpMap v) {
      strings(v, ['startMode', 'clock', 'direction']);
      if (v['schedule'] is List) {
        for (final row in rows(v, 'schedule')) {
          if (row['id'] is! String ||
              row['at'] is! int ||
              row['at'] < 0 ||
              row['at'] >= 1440) {
            fail('schedule');
          }
          strings(row, ['actor', 'location', 'prompt']);
          lists(row, ['who']);
        }
      }
      numbers(v, ['start', 'step']);
      if (v.containsKey('clock') &&
          !{
            'off',
            'turn',
            'action',
            'gm',
            'schedule',
            'real',
          }.contains(v['clock'])) {
        fail('clock');
      }
      for (final key in ['inherit', 'allowNewEnding']) {
        if (v.containsKey(key) && v[key] is! bool) fail(key);
      }
      if (v.containsKey('links') &&
          object(v['links'], 'links').values.any((e) => e is! String)) {
        fail('links');
      }
      if (v.containsKey('retention') &&
          object(
            v['retention'],
            'retention',
          ).values.any((e) => e is! num || !e.isFinite)) {
        fail('retention');
      }
      for (final group in [
        'states',
        'events',
        'actions',
        'effects',
        'endings',
        'goals',
        'awards',
      ]) {
        final ids = <String>{};
        for (final (i, row) in rows(v, group).indexed) {
          final path = '$group/$i';
          strings(row, [
            'id',
            'name',
            'type',
            'owner',
            'hint',
            'prompt',
            'visibility',
            'item',
            'cover',
            'after',
            'guidance',
            'atmosphere',
            'tone',
            'composer',
            'chapter',
          ]);
          final id = row['id'];
          if (group != 'effects' &&
              (id is! String || id.trim().isEmpty || !ids.add(id))) {
            fail('$path/id');
          }
          if (id is String) row['name'] ??= id;
          if (group == 'states') {
            if (row['owner'] != null &&
                !{'gm', 'both', 'component'}.contains(row['owner'])) {
              fail('$path/owner');
            }
            for (final k in ['min', 'max']) {
              if (row[k] != null && row[k] is! num) fail('$path/$k');
            }
            lists(row, ['options']);
            if (!RpRun.valid(row, row['value'])) fail('$path/value');
          }
          numbers(row, ['at', 'minutes', 'delay', 'cooldown', 'x', 'y']);
          for (final k in ['add', 'set']) {
            if (row.containsKey(k)) object(row[k], '$path/$k');
          }
          for (final cond in rows(row, 'when')) {
            if (cond['key'] is! String ||
                !cond.containsKey('value') ||
                !{
                  '==',
                  '!=',
                  '<',
                  '>',
                  '<=',
                  '>=',
                  'contains',
                }.contains(cond['op'] ?? '==')) {
              fail('$path/when');
            }
          }
          if (group == 'endings') {
            if (!{
              'end',
              'chapter',
              'free',
              'epilogue',
            }.contains(row['after'] ?? 'end')) {
              fail('$path/after');
            }
            for (final line in rows(row, 'lines')) {
              strings(line, ['text']);
            }
          }
        }
      }
    }

    if (data.containsKey('rules')) {
      validateRules(object(data['rules'], 'rules'));
    }
    for (final o in rows(data, 'openings')) {
      if (!o.containsKey('options')) continue;
      final opts = object(o['options'], 'options');
      if (opts['tags'] case final List tags) {
        if (tags.any((e) => e is! String)) {
          fail('options/tags: expected text or a string list');
        }
        opts['tags'] = tags
            .cast<String>()
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .join(' · ');
        o['options'] = opts;
      }
      strings(opts, [
        'stageChoices',
        'title',
        'description',
        'tags',
        'knowledge',
        'world',
        'guidance',
        'identity',
        'cover',
        'hint',
        'locked',
      ]);
      numbers(opts, ['count']);
      lists(opts, ['carry', 'requires', 'endings']);
      for (final role in rows(opts, 'roles')) {
        if (role['name'] is! String) fail('roles/name');
        strings(role, ['profile']);
      }
      if (opts.containsKey('rules')) {
        validateRules(object(opts['rules'], 'options/rules'));
      }
      if (opts.containsKey('initial')) object(opts['initial'], 'initial');
      if (opts.containsKey('overrides')) {
        strings(object(opts['overrides'], 'overrides'), [
          'world',
          'player',
          'guidance',
          'atmosphere',
        ]);
      }
    }
    if (data.containsKey('scenarios')) {
      for (final e in object(data['scenarios'], 'scenarios').entries) {
        strings(object(e.value, e.key), ['input', 'opening']);
      }
    }
  }

  factory RpProject.decode(String source) {
    final v = jsonDecode(source) as Map<String, dynamic>;
    if (v['format'] != 1) throw const FormatException('RP format');
    Iterable<T> rows<T>(String key, T Function(Map<String, dynamic>) read) =>
        (v[key] as List).cast<Map<String, dynamic>>().map(read);
    _checkDraftOptions(v);
    final result = RpProject(id: v['id'] as String, title: v['title'] as String)
      ..rules.addAll(rpMap(v['rules']))
      ..scenarios.addAll(rpMap(v['scenarios']))
      ..description = v['description'] as String
      ..player = v['player'] as String
      ..world = v['world'] as String
      ..guidance = v['guidance'] as String
      ..notes = v['notes'] as String? ?? ''
      ..cover = v['cover'] as String
      ..atmosphere = v['atmosphere'] as String
      ..actors.addAll(rows('actors', (v) => TextStageEntity.tryFromJson(v)!))
      ..profiles.addAll(Map<String, String>.from(v['profiles'] as Map))
      ..backgrounds.addAll(
        rows('backgrounds', (v) => TextStageBackdropAsset.tryFromJson(v)!),
      )
      ..audio.addAll(rows('audio', TextCustomAudioEntry.fromJson))
      ..lore.addAll(rows('lore', TextLorebookEntry.fromJson))
      ..panels.addAll(rows('panels', TextStoryBoardCard.fromJson))
      ..deck = TextActionDeck.fromJson(v['deck'] as Map<String, dynamic>)
      ..openings.clear()
      ..openings.addAll(rows('openings', RpOpening.read))
      ..defaultOpening = v['default'] as int;
    if (result.openings.isEmpty ||
        result.openings.any((o) => o.lines.isEmpty) ||
        result.defaultOpening < 0 ||
        result.defaultOpening >= result.openings.length) {
      throw const FormatException('RP opening');
    }
    return result;
  }
}
