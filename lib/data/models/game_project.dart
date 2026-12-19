import 'dart:convert';
import 'dart:math';

import 'package:uuid/uuid.dart';

import 'game_node_engine.dart';
import 'game_node_runtime.dart';
import 'game_world.dart';

export 'game_node_engine.dart';
export 'game_node_runtime.dart';
export 'game_world.dart';

part 'game_rules.dart';
part 'game_branch.dart';
part 'game_program.dart';
part 'game_design.dart';
part 'game_trial.dart';
part 'game_direction.dart';
part 'game_art.dart';
part 'game_audio.dart';
part 'game_panel_template.dart';

enum PanelMark { panel, device, journal, box, clock, map, actor }

typedef PanelValue = ({String panel, num value});

enum PanelLayout { inline, dock, floating, hidden }

/// Built-in scene template. A new project has no scenes. Author notes never
/// enter an edition or playthrough.
class GameProject {
  GameProject({
    required this.id,
    required this.title,
    this.description = '',
    this.credit = '',
    this.notes = '',
    this.memory = '',
    this.delegated = false,
    this.spoilerFree = false,
    Map<String, String>? jacket,
    List<GameDocument>? documents,
    this.revision = 0,
    this.entry = '',
    List<GameScene>? scenes,
    List<GameScene>? panels,
    List<GameStat>? stats,
    List<GameEvent>? events,
    this.startMinute,
    this.program,
    this.direction,
    this.world,
    this.nodeEngine,
    this.layout = PanelLayout.inline,
  }) : jacket = jacket ?? {},
       documents = documents ?? [],
       scenes = scenes ?? [],
       panels = panels ?? [],
       stats = stats ?? [],
       events = events ?? [];

  factory GameProject.blank(String title) =>
      GameProject(id: const Uuid().v4(), title: title);

  final String id;
  int revision;
  String title, description, credit, notes, entry, memory;
  bool delegated, spoilerFree;
  final Map<String, String> jacket;
  final List<GameDocument> documents;
  final List<GameScene> scenes, panels;
  Iterable<GameScene> get pages => [...scenes, ...panels];
  GameScene addPanel(String name) {
    final panel = GameScene(id: const Uuid().v4(), name: name);
    panels.add(panel);
    return panel;
  }

  final List<GameStat> stats;
  int? startMinute;
  GameProgram? program;
  GameDirection? direction;
  GameWorld? world;
  GameNodeEngine? nodeEngine;
  PanelLayout layout;
  final List<GameEvent> events;
  Iterable<String> get artworkIds sync* {
    yield* jacket.values;
    if (world case final book?) {
      for (final e in book.entries) {
        if (e.illustration case final id?) yield id;
      }
    }
    if (program case final custom?) {
      yield* GameProgram.pictures(custom.settings);
      yield* GameProgram.pictures(custom.initial);
    }
    if (nodeEngine case final ne?) {
      yield* ne.referencedArtworks;
    }
    for (final scene in pages) {
      if (scene.art case final art?) yield art;
      if (scene.portrait case final portrait?) yield portrait;
      if (scene.expression case final expression?) yield expression;
      for (final choice in scene.choices) {
        if (choice.enabled && choice.art != null) yield choice.art!;
      }
    }
  }

  Iterable<String> get soundIds => pages.expand((page) => page.sounds.values);
  GameScene? scene(String key) =>
      key.isEmpty &&
          scenes.isEmpty &&
          (panels.isNotEmpty ||
              program != null ||
              direction != null ||
              nodeEngine != null ||
              worldOnly)
      ? GameScene(id: '', name: title, body: description)
      : scenes.where((s) => s.id == key).firstOrNull;

  GameScene addScene(String name) {
    final page = GameScene(id: const Uuid().v4(), name: name);
    if (scenes.isEmpty) entry = page.id;
    scenes.add(page);
    return page;
  }

  Iterable<GameScene> panelsAt(String scene) => panels.where(
    (page) => page.visibleIn.isEmpty || page.visibleIn.contains(scene),
  );

  bool isEnding(GameScene scene) =>
      scene.id.isNotEmpty &&
      !scene.choices.any((c) => c.enabled) &&
      !panelsAt(scene.id).any((p) => p.choices.any((c) => c.enabled));

  bool canRemove(String key) =>
      direction?.cues.values.any((cue) => cue.scene == key) != true &&
      !panels.any((p) => p.visibleIn.contains(key)) &&
      !pages.any((s) => s.id != key && s.choices.any((c) => c.target == key));
  bool removeScene(String key) {
    if (!canRemove(key)) return false;
    panels.removeWhere((s) => s.id == key);
    scenes.removeWhere((s) => s.id == key);
    if (entry == key) entry = scenes.firstOrNull?.id ?? '';
    return true;
  }

  bool get hasWorld => world?.entries.isNotEmpty == true;
  bool get worldOnly => hasWorld && program == null && pages.isEmpty;

  bool get requiresHost =>
      worldOnly ||
      (direction != null &&
          (direction!.requireModel || (program == null && pages.isEmpty)));

  bool get playable {
    if (nodeEngine case final ne?) {
      return title.trim().isNotEmpty && ne.graph.nodes.isNotEmpty;
    }
    final ids = scenes.map((s) => s.id).toSet();
    if (direction case final guide? when guide.cues.isNotEmpty) {
      final fields = stats.map((s) => s.id).toSet();
      if (!guide.cues.values.every((c) => c.valid(ids, fields))) return false;
    }
    if (program != null) return title.trim().isNotEmpty && pages.isEmpty;

    bool valid(GameScene s) =>
        s.name.trim().isNotEmpty &&
        s.choices
            .where((c) => c.enabled)
            .every(
              (c) =>
                  c.label.trim().isNotEmpty &&
                  (ids.contains(c.target) ||
                      panels.contains(s) && c.target.isEmpty),
            );
    return title.trim().isNotEmpty &&
        rulesValid &&
        (scenes.isEmpty
            ? entry.isEmpty &&
                  (worldOnly ||
                      (direction != null &&
                          panels.isEmpty &&
                          description.trim().isNotEmpty) ||
                      panels.any(
                        (p) => p.choices.any((c) => c.enabled && !c.rule.empty),
                      ))
            : ids.contains(entry)) &&
        pages.map((s) => s.id).toSet().length == pages.length &&
        scenes.every((s) => valid(s) && s.body.trim().isNotEmpty) &&
        panels.every(valid);
  }

  String encode({bool draft = false}) => jsonEncode({
    'format': 1,
    'id': id,
    'title': title,
    'description': description,
    if (credit.isNotEmpty) 'credit': credit,
    'entry': entry,
    if (jacket.isNotEmpty) 'jacket': jacket,
    if (panels.isNotEmpty) 'layout': layout.name,
    if (draft) ...{
      'notes': notes,
      if (memory.isNotEmpty) 'memory': memory,
      if (documents.isNotEmpty) 'documents': documents,
      if (delegated) 'delegated': true,
      if (spoilerFree) 'spoilerFree': true,
    },
    if (direction != null) 'direction': direction,
    if (world != null && (draft || hasWorld))
      'world': world!.encode(draft: draft),
    if (nodeEngine != null) 'nodeEngine': nodeEngine!.toJson(),
    if (program != null) 'program': program!._encode(draft),
    if (startMinute != null) 'startMinute': startMinute,
    if (stats.isNotEmpty) 'stats': stats,
    if (events.isNotEmpty) 'events': events,
    'scenes': [for (final s in scenes) s.encode(draft)],
    if (panels.isNotEmpty)
      'panels': [for (final panel in panels) panel.encode(draft)],
  });

  factory GameProject.decode(String source, {int revision = 0}) =>
      GameProject.fromJson(jsonDecode(source), revision: revision);

  factory GameProject.fromJson(Map<String, dynamic> data, {int revision = 0}) {
    if (data['format'] != 1) throw const FormatException('Game project format');
    return GameProject(
      id: data['id'] as String,
      title: data['title'] as String,
      description: data['description'] as String,
      credit: data['credit'] ?? '',
      jacket: Map<String, String>.from(data['jacket'] ?? {}),
      notes: data['notes'] as String? ?? '',
      memory: data['memory'] ?? '',
      documents: [
        for (final doc in data['documents'] ?? []) GameDocument.fromJson(doc),
      ],
      delegated: data['delegated'] ?? false,
      spoilerFree: data['spoilerFree'] ?? false,
      revision: revision,
      world: data['world'] == null ? null : GameWorld.decode(data['world']),
      nodeEngine: data['nodeEngine'] is Map<String, dynamic>
          ? GameNodeEngine.fromJson(data['nodeEngine'] as Map<String, dynamic>)
          : null,
      direction: data['direction'] == null
          ? null
          : GameDirection.fromJson(data['direction']),
      program: data['program'] == null
          ? null
          : GameProgram._read(
              data['program'],
              draft: data.containsKey('notes'),
            ),
      entry: data['entry'] as String,
      startMinute: data['startMinute'],
      layout: PanelLayout.values.byName(data['layout'] ?? 'inline'),
      stats: [for (final stat in data['stats'] ?? []) GameStat.fromJson(stat)],
      events: [for (final e in data['events'] ?? []) GameEvent.fromJson(e)],
      scenes: [for (final s in data['scenes']) GameScene.decode(s)],
      panels: [for (final s in data['panels'] ?? []) GameScene.decode(s)],
    );
  }
}

class GameScene implements WorkshopPage {
  GameScene({
    required this.id,
    required this.name,
    this.body = '',
    this.hidden = false,
    this.secretEnding = false,
    this.art,
    this.portrait,
    this.expression,
    this.narrate = false,
    Map<GameTrack, String>? sounds,
    Map<String, String>? clipNames,
    this.control,
    this.mark = PanelMark.panel,
    List<String>? visibleIn,
    List<String>? fields,
    List<SceneChoice>? choices,
  }) : sounds = sounds ?? {},
       clipNames = clipNames ?? {},
       choices = choices ?? [],
       visibleIn = visibleIn ?? [],
       fields = fields ?? [];
  final List<String> fields, visibleIn;
  String? control;
  PanelMark mark;
  Map<String, dynamic> encode(bool draft) => {
    'id': id,
    'title': name,
    'body': body,
    if (draft && hidden) 'hidden': true,
    if (secretEnding) 'secretEnding': true,
    if (art != null) 'art': art,
    if (portrait != null) 'portrait': portrait,
    if (expression != null) 'expression': expression,
    if (sounds.isNotEmpty)
      'sounds': {for (final e in sounds.entries) e.key.name: e.value},
    if (draft && clipNames.isNotEmpty)
      'clipNames': {
        for (final asset in sounds.values)
          if (clipNames[asset] case final name?) asset: name,
      },
    if (narrate) 'narrate': true,
    if (fields.isNotEmpty) 'fields': fields,
    if (visibleIn.isNotEmpty) 'visibleIn': visibleIn,
    if (control != null) 'control': control,
    if (mark != PanelMark.panel) 'mark': mark.name,
    'choices': [
      for (final c in choices)
        if (draft || c.enabled)
          {
            if (!c.enabled) 'enabled': false,
            'label': c.label,
            'target': c.target,
            if (c.art != null) 'art': c.art,
            if (!c.rule.empty) 'rule': c.rule,
            if (c.batch) 'batch': true,
            if (c.quick) 'quick': true,
            if (c.command.isNotEmpty) 'command': c.command,
            if (c.autoAt != null) 'autoAt': c.autoAt,
          },
    ],
  };
  factory GameScene.decode(Map<String, dynamic> s) => GameScene(
    id: s['id'] as String,
    name: s['title'] as String,
    body: s['body'] as String,
    hidden: s['hidden'] ?? false,
    secretEnding: s['secretEnding'] ?? false,
    art: s['art'] as String?,
    portrait: s['portrait'],
    expression: s['expression'],
    narrate: s['narrate'] ?? false,
    clipNames: Map<String, String>.from(s['clipNames'] ?? {}),
    sounds: {
      for (final e in ((s['sounds'] ?? {}) as Map).entries)
        GameTrack.values.byName(e.key): e.value,
    },
    fields: List<String>.from(s['fields'] ?? []),
    visibleIn: List<String>.from(s['visibleIn'] ?? []),
    control: s['control'],
    mark: PanelMark.values.byName(s['mark'] ?? 'panel'),
    choices: [
      for (final c in s['choices'] as List)
        SceneChoice(
          label: c['label'] as String,
          target: c['target'] as String,
          enabled: c['enabled'] ?? true,
          batch: c['batch'] ?? false,
          quick: c['quick'] ?? false,
          command: c['command'] ?? '',
          autoAt: c['autoAt'],
          art: c['art'],
          rule: c['rule'] == null
              ? const GameRule()
              : GameRule.fromJson(c['rule']),
        ),
    ],
  );

  @override
  final String id;
  @override
  String name;
  String body;
  @override
  bool hidden;
  bool secretEnding;
  String? art, portrait, expression;
  final Map<GameTrack, String> sounds;
  final Map<String, String> clipNames;
  bool narrate;
  bool get hasAudio => sounds.isNotEmpty || narrate;
  bool get illustrated => art != null || portrait != null || expression != null;
  final List<SceneChoice> choices;
}

class SceneChoice {
  SceneChoice({
    required this.label,
    required this.target,
    this.rule = const GameRule(),
    this.art,
    this.enabled = true,
    this.batch = false,
    this.quick = false,
    this.command = '',
    this.autoAt,
  });
  bool enabled, batch, quick;
  String command;
  int? autoAt;
  bool accepts(int quantity) => quantity == 1 || batch && quantity > 1;
  String title(int quantity) => quantity == 1 ? label : '$label × $quantity';
  GameRule rule;
  String? art;
  String label, target;
}

typedef GameVisit = ({
  int id,
  int? parent,
  String scene,
  String action,
  String note,
  String route,
  GameFrame frame,
});

typedef AdvanceChoice =
    GameSession Function(
      GameSession run,
      int from,
      int index, {
      int quantity,
      String? request,
    });
typedef AppendVisit = int Function(String, String, GameFrame);

class GameSession {
  const GameSession({
    required this.id,
    required this.work,
    required this.edition,
    required this.project,
    required this.visits,
    required this.head,
    this.entering = false,
  });
  final String id, work;
  final int edition, head;
  final bool entering;
  final GameProject project;
  final List<GameVisit> visits;

  GameVisit visit(int key) => visits.lastWhere((v) => v.id == key);
  GameScene at(int key) => project.scene(visit(key).scene)!;
  Iterable<GameScene> panelsAt(int from) => project.panelsAt(visit(from).scene);
  List<SceneChoice> options(int from) => [
    ...at(from).choices,
    for (final panel in panelsAt(from)) ...panel.choices,
  ];
  GameScene next(int from, int action) {
    final key = options(from)[action].target;
    return key.isEmpty ? at(from) : project.scene(key)!;
  }

  // Both preview and the persisted player follow the same edge.
  GameDecision evaluate(
    int from,
    int index, {
    int quantity = 1,
    String? request,
  }) {
    final prior = visit(from);
    return project.settle(
      prior.frame,
      options(from)[index].rule,
      scene: prior.scene,
      quantity: quantity,
      request: request,
    );
  }

  // Deliberately exact. Ambiguous dialogue must never spend anything.
  int? commandAt(int from, String line) {
    final phrase = line.trim().toLowerCase();
    if (phrase.isEmpty) return null;
    return options(from).indexed
        .where((e) => e.$2.command.toLowerCase() == phrase)
        .singleOrNull
        ?.$1;
  }

  GameVisit? resultOf(String request) =>
      visits.reversed.where((v) => v.frame.request == request).firstOrNull;

  /// Only information the player can see may be relayed to the GM.
  String get receipt {
    final step = visit(head);
    return [
      project.title,
      if (step.action.isNotEmpty) step.action,
      if (step.scene.isNotEmpty) at(head).name,
      for (final stat in project.stats)
        if (!stat.hidden)
          '${stat.name} ${stat.show(step.frame.values[stat.id]!)}',
      if (step.frame.custom?['summary'] case final String summary
          when summary.trim().isNotEmpty)
        summary.trim(),
    ].join(' · ');
  }

  GameSession follow(
    int from,
    int index,
    AppendVisit append, {
    int quantity = 1,
    String? request,
  }) {
    if (request != null && resultOf(request) != null) return this;
    final option = options(from)[index];
    if (!option.accepts(quantity)) return this;
    final result = evaluate(from, index, quantity: quantity, request: request);
    if (result.blocked != null) return this;
    final target = option.target.isEmpty ? visit(from).scene : option.target;
    return _commit(from, target, option.title(quantity), result.frame, append);
  }

  /// A release commits one detent, never all intermediate drag positions.
  GameSession adjust(int from, PanelValue input, AppendVisit append) {
    final control = panelsAt(
      from,
    ).where((p) => p.id == input.panel).firstOrNull?.control;
    if (control == null) return this;
    final stat = project.stat(control), prior = visit(from);
    final n = input.value;
    if (!stat.accepts(n) ||
        stat.snap(n) != n ||
        prior.frame.values[control] == n) {
      return this;
    }
    final frame = project
        .settle(prior.frame, GameRule(effects: [GameEffect(control, set: n)]))
        .frame;
    return _commit(
      from,
      prior.scene,
      '${stat.name}  ${stat.show(n)}',
      frame,
      append,
    );
  }

  GameSession perform(int from, ProgramChange change, AppendVisit append) {
    final previous = visit(from).frame;
    if (project.program == null ||
        change.label.trim().isEmpty ||
        jsonEncode(change.state) == jsonEncode(previous.custom)) {
      return this;
    }
    return _commit(
      from,
      '',
      change.label,
      GameFrame(seed: previous.seed, custom: change.state),
      append,
    );
  }

  GameSession _commit(
    int from,
    String target,
    String label,
    GameFrame frame,
    AppendVisit append, {
    GameProject? extension,
  }) {
    final key = append(target, label, frame);
    return GameSession(
      id: id,
      work: work,
      edition: edition,
      project: extension ?? project,
      head: key,
      visits: [
        ...visits,
        (
          id: key,
          // Installing new controls starts a ruleset. Its prior snapshot
          // belongs to the RP timeline and is not a player action.
          parent: extension == null ? from : null,
          scene: target,
          action: label,
          note: '',
          route: '',
          frame: frame,
        ),
      ],
    );
  }

  factory GameSession.preview(GameProject draft, {int? seed, String? startAt}) {
    final project = GameProject.decode(draft.encode());
    return GameSession(
      id: '',
      work: '',
      entering: true,
      edition: 0,
      project: project,
      visits: [
        (
          id: 0,
          parent: null,
          scene: startAt ?? project.entry,
          action: '',
          note: '',
          route: '',
          frame: GameFrame.start(project, seed: seed),
        ),
      ],
      head: 0,
    );
  }
}
