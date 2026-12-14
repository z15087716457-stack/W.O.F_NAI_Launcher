part of 'game_project.dart';

enum GameFreedom { scripted, guided, free }

/// An event may read the current local state, but never changes it.
class GameCue {
  const GameCue(
    this.lines, {
    this.scene,
    this.conditions = const [],
    this.witnesses = '',
  });

  final List<String> lines;
  final String? scene;
  final List<GameEffect> conditions;
  final String witnesses;

  bool applies(GameVisit point) {
    if (scene != null && point.scene != scene) return false;
    for (final limit in conditions) {
      final value = point.frame.values[limit.stat];
      if (value == null ||
          limit.minimum != null && value < limit.minimum! ||
          limit.maximum != null && value > limit.maximum!) {
        return false;
      }
    }
    return true;
  }

  bool valid(Set<String> scenes, Set<String> stats) =>
      (scene == null || scenes.contains(scene)) &&
      GameRule(effects: conditions).valid(stats) &&
      conditions.every(
        (e) =>
            (e.minimum != null || e.maximum != null) &&
            e.set == null &&
            e.delta == 0 &&
            e.die == 0,
      );

  // A plain array is the original unscoped format.
  factory GameCue.decode(dynamic value) {
    if (value is List) return GameCue(List<String>.from(value));
    final data = value as ProgramState;
    return GameCue(
      List<String>.from(data['lines']),
      scene: data['scene'],
      conditions: [
        for (final e in data['conditions'] ?? []) GameEffect.fromJson(e),
      ],
      witnesses: data['witnesses'] ?? '',
    );
  }

  Object toJson() => scene == null && conditions.isEmpty && witnesses.isEmpty
      ? lines
      : {
          'lines': lines,
          if (scene != null) 'scene': scene,
          if (conditions.isNotEmpty)
            'conditions': [for (final e in conditions) e.toJson()],
          if (witnesses.isNotEmpty) 'witnesses': witnesses,
        };
}

/// A project may expose a different set of facts to the GM and director.
/// Only an author's listed observation may cross from backstage to the scene.
class GameDirection {
  const GameDirection({
    required this.style,
    this.requireModel = false,
    this.brief = '',
    this.endings = const [],
    this.openEnd = false,
    this.plan = '',
    this.cues = const {},
  });
  final GameFreedom style;
  final bool requireModel;
  final String brief, plan;
  final bool openEnd;
  final List<String> endings;
  final Map<String, GameCue> cues;
  bool accepts(String name) =>
      name.trim().isNotEmpty && (openEnd || endings.contains(name.trim()));

  factory GameDirection.fromJson(ProgramState data) {
    final raw = data['style'];
    final style = GameFreedom.values.where((s) => s.name == raw).firstOrNull;
    if (style == null) throw const FormatException('Unknown story direction');
    final triggers = <String, GameCue>{};
    for (final entry in (data['cues'] as ProgramState? ?? {}).entries) {
      final cue = GameCue.decode(entry.value);
      final lines = cue.lines;
      if (entry.key.trim().isEmpty ||
          lines.isEmpty ||
          lines.any((s) => s.trim().isEmpty)) {
        throw const FormatException('Missing event trigger or observation');
      }
      triggers[entry.key] = cue;
    }
    return GameDirection(
      style: style,
      requireModel: data['requireModel'] ?? false,
      brief: data['brief'] ?? '',
      plan: data['plan'] ?? '',
      cues: triggers,
      endings: List<String>.from(data['endings'] ?? []),
      openEnd: data['openEnd'] ?? false,
    );
  }
  ProgramState toJson() => {
    'style': style.name,
    if (requireModel) 'requireModel': true,
    'brief': brief,
    'endings': endings,
    'openEnd': openEnd,
    if (plan.isNotEmpty) 'plan': plan,
    if (cues.isNotEmpty)
      'cues': cues.map((key, cue) => MapEntry(key, cue.toJson())),
  };

  String prompt(GamePerformance state, {String? current}) => [
    switch (style) {
      GameFreedom.scripted =>
        'Only narrate the current scripted scene. Do not create new events or advance local actions in prose.',
      GameFreedom.guided =>
        'Improvise between established milestones. Drop an event whose prerequisites no longer hold. Never force a withdrawn character back into a scene.',
      GameFreedom.free =>
        'Improvise within established facts and consequences, without forcing a preset route.',
    },
    'Keep player, world and character knowledge distinct. Each character acts only on their own observations. Local state is authoritative.',
    if (brief.isNotEmpty) brief,
    if (state.observations.values.any((v) => v.isNotEmpty)) ...[
      'Stage only new observations this turn. Past observations are continuity, not new events. Only named witnesses know an observation with witnesses until they share it. Never assume a character or player has seen it.',
      jsonEncode([
        for (final e in state.observations.entries)
          if (e.value.isNotEmpty)
            {
              'observation': e.value,
              'new': e.key == current,
              if (cues[e.key]?.witnesses case final who? when who.isNotEmpty)
                'witnesses': who,
            },
      ]),
    ],
    if (state.ending.isNotEmpty)
      'This branch has concluded: ${state.ending}.'
    else if (endings.isNotEmpty || openEnd)
      'Only when earned, call story_stage with ending alone. ${openEnd ? "An unexpected ending is allowed." : "Only the listed endings are allowed."} ${jsonEncode(endings)}. Avoid revealing other endings.'
    else
      'Open-ended play. Do not conclude this branch.',
  ].join('\n');
}

class GamePerformance {
  const GamePerformance({
    this.authorized,
    this.memory = '',
    this.observations = const {},
    this.ending = '',
    this.requests = 0,
    this.tokens = 0,
  });
  final String? authorized;
  final String memory, ending;
  final Map<String, String> observations;
  final int requests, tokens;
  GamePerformance conclude(String label) => GamePerformance(
    authorized: authorized,
    memory: memory,
    observations: observations,
    requests: requests,
    tokens: tokens,
    ending: label.trim(),
  );
  ProgramState toJson() => {
    'authorized': authorized,
    'observations': observations,
    'memory': memory,
    'ending': ending,
    'requests': requests,
    'tokens': tokens,
  };
  factory GamePerformance.decode(String? source) {
    if (source == null) return const GamePerformance();
    final data = jsonDecode(source) as ProgramState;
    return GamePerformance(
      authorized: data['authorized'],
      memory: data['memory'],
      observations: Map<String, String>.from(data['observations']),
      ending: data['ending'],
      requests: data['requests'],
      tokens: data['tokens'],
    );
  }
}
