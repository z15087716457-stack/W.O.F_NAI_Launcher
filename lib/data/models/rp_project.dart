import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'text_studio/text_narrative_stage_parser.dart';
import 'text_studio/text_studio_models.dart';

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
  String operator [](String key) => cues[key] ?? '';
  void operator []=(String key, String value) {
    if (value.isEmpty) {
      cues.remove(key);
    } else {
      cues[key] = value;
    }
  }

  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'cues': cues};
  factory RpBeat.read(Map<String, dynamic> v) => RpBeat(
    id: v['id'] as String,
    text: v['text'] as String,
    cues: Map<String, String>.from(v['cues'] as Map),
  );

  String markup(List<TextStageEntity> actors) {
    String attr(String v) => v.replaceAll(RegExp(r'["<>\r\n]'), ' ').trim();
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
        out.write(
          '<$track id="${attr(sound)}" vol="${this['vol'].isEmpty ? '1' : this['vol']}"/>',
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

class RpRevision {
  const RpRevision(this.number,this.time,this.source,this.reason,this.task);
  final int number;
  final DateTime time;
  final String source,reason,task;
}

class RpOpening {
  RpOpening({String? id, List<RpBeat>? lines})
    : id = id ?? rpId(),
      lines = lines ?? [RpBeat()];
  final String id;
  final List<RpBeat> lines;
  Map<String, dynamic> toJson() => {'id': id, 'lines': lines};
  factory RpOpening.read(Map<String, dynamic> v) => RpOpening(
    id: v['id'] as String,
    lines: (v['lines'] as List)
        .cast<Map<String, dynamic>>()
        .map(RpBeat.read)
        .toList(),
  );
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
      for (final line in opening.lines) {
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

  Map<String,dynamic> get fields => jsonDecode(encode()) as Map<String,dynamic>;

  List<String> differences(RpProject other){
    final before=other.fields;
    return [for(final e in fields.entries) if(e.key!='id' && jsonEncode(before[e.key])!=jsonEncode(e.value))e.key,
      for(final k in before.keys)if(!fields.containsKey(k))k];
  }

  RpProject restoreFields(RpProject source, Iterable<String> keys){
    final data=fields, old=source.fields;
    for(final key in keys){
      if(key=='id'||key=='format')continue;
      if(old.containsKey(key)){data[key]=old[key];}else{data.remove(key);}
    }
    return RpProject.decode(jsonEncode(data));
  }

  Map<String,List<String>> get mediaUses {
    final refs=<String,List<String>>{};
    void walk(dynamic node,String path) {
      if(node is Map){
        for(final e in node.entries){walk(e.value,'$path/${e.key}');}
      }else if(node is List){
        for(final (i,v) in node.indexed){walk(v,'$path/$i');}
      }else if(node is String && (path.endsWith('/fileName')||path.endsWith('/cover')||path.contains('/assets/')) && node.isNotEmpty){
        (refs[node]??=[]).add(path);
      }
    }
    walk(fields,'');
    for(final o in openings){
      for(final b in o.lines){
        final bg=backgrounds.where((e)=>e.id==b['bg']).firstOrNull;
        if(bg!=null)(refs[bg.fileName]??=[]).add('/openings/${o.id}/${b.id}/bg');
        for(final a in actors.where((e)=>e.id==b['actor'])){
          for(final f in a.referencedFileNames){
            (refs[f]??=[]).add('/openings/${o.id}/${b.id}/actor');
          }
        }
        for(final a in audio.where((e)=>b.cues.values.contains(e.customRef))){
          (refs[a.fileName]??=[]).add('/openings/${o.id}/${b.id}/audio');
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
  });

  factory RpProject.decode(String source) {
    final v = jsonDecode(source) as Map<String, dynamic>;
    if (v['format'] != 1) throw const FormatException('RP format');
    Iterable<T> rows<T>(String key, T Function(Map<String, dynamic>) read) =>
        (v[key] as List).cast<Map<String, dynamic>>().map(read);
    final result = RpProject(id: v['id'] as String, title: v['title'] as String)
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
