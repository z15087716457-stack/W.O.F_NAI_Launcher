part of 'game_project.dart';

/// One named quantity. Display and rule precision belong to the project.
class GameStat {
  GameStat({
    required this.id,
    required this.name,
    required this.initial,
    this.floor,
    this.ceiling,
    this.precision = 0,
    this.step = 1,
    this.hidden = false,
    this.allowBranch = false,
  });
  final String id;
  final String name;
  final num initial, step;
  final num? floor, ceiling;
  final int precision;
  final bool hidden;
  final bool allowBranch;

  GameStat withInitial(num value) => GameStat(
    id: id,
    name: name,
    initial: value,
    floor: floor,
    ceiling: ceiling,
    precision: precision,
    step: step,
    hidden: hidden,
    allowBranch: allowBranch,
  );

  num round(num n) =>
      precision == 0 ? n.round() : num.parse(n.toStringAsFixed(precision));
  String show(num value) => value.toStringAsFixed(precision);
  bool accepts(num n) =>
      n.isFinite &&
      (floor == null || n >= floor!) &&
      (ceiling == null || n <= ceiling!);
  int get divisions {
    if (hidden ||
        floor == null ||
        ceiling == null ||
        ceiling! <= floor! ||
        step <= 0) {
      return 0;
    }
    final count = (ceiling! - floor!) / step;
    return count.isFinite
        ? (count - count.round()).abs() < 1e-9
              ? count.round()
              : count.ceil()
        : 0;
  }

  num at(int index) => round(min(ceiling!, floor! + index * step));
  int indexOf(num n) => n == ceiling
      ? divisions
      : ((n - floor!) / step).round().clamp(0, divisions);
  num snap(num n) => at(indexOf(n));

  bool get valid =>
      step.isFinite &&
      step > 0 &&
      precision >= 0 &&
      precision <= 20 &&
      step == round(step) &&
      name.trim().isNotEmpty &&
      accepts(initial) &&
      initial == round(initial);
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'initial': initial,
    if (step != 1) 'step': step,
    if (floor != null) 'min': floor,
    if (ceiling != null) 'max': ceiling,
    'precision': precision,
    if (hidden) 'hidden': true,
    if (allowBranch) 'allowBranch': true,
  };
  factory GameStat.fromJson(Map<String, dynamic> json) => GameStat(
    id: json['id'],
    name: json['name'],
    initial: json['initial'],
    step: json['step'] ?? 1,
    floor: json['min'],
    ceiling: json['max'],
    precision: json['precision'] ?? 0,
    hidden: json['hidden'] ?? false,
    allowBranch: json['allowBranch'] ?? false,
  );
}

/// Conditions read the pre-action state. A bounded change never silently clips.
class GameEffect {
  const GameEffect(
    this.stat, {
    this.minimum,
    this.maximum,
    this.set,
    this.delta = 0,
    this.die = 0,
  });
  final String stat;
  final num? minimum, maximum, set;
  final num delta;
  final int die;
  bool get valid =>
      die >= 0 && (minimum == null || maximum == null || minimum! <= maximum!);
  Map<String, dynamic> toJson() => {
    'stat': stat,
    if (minimum != null) 'min': minimum,
    if (maximum != null) 'max': maximum,
    if (set != null) 'set': set,
    if (delta != 0) 'delta': delta,
    if (die > 0) 'die': die,
  };
  factory GameEffect.fromJson(Map<String, dynamic> json) => GameEffect(
    json['stat'],
    minimum: json['min'],
    maximum: json['max'],
    set: json['set'],
    delta: json['delta'] ?? 0,
    die: json['die'] ?? 0,
  );
}

class GameRule {
  const GameRule({this.minutes = 0, this.effects = const []});
  final int minutes;
  final List<GameEffect> effects;
  bool get empty => minutes == 0 && effects.isEmpty;
  bool get canBatch =>
      effects.any((e) => e.delta != 0) &&
      effects.every((e) => e.set == null && e.die == 0);
  bool valid(Set<String> ids) =>
      minutes >= 0 &&
      effects.every((e) => ids.contains(e.stat) && e.valid) &&
      effects.map((e) => e.stat).toSet().length == effects.length;
  Map<String, dynamic> toJson() => {'minutes': minutes, 'effects': effects};
  factory GameRule.fromJson(Map<String, dynamic> json) => GameRule(
    minutes: json['minutes'] ?? 0,
    effects: [for (final e in json['effects']) GameEffect.fromJson(e)],
  );
}

/// Absolute game minutes. A conditional event is consumed on crossing its time.
class GameEvent {
  const GameEvent(
    this.minute,
    this.message, {
    this.priority = 0,
    this.rule = const GameRule(),
  });
  final int minute, priority;
  final String message;
  final GameRule rule;
  Map<String, dynamic> toJson() => {
    'minute': minute,
    'priority': priority,
    'message': message,
    'rule': rule,
  };
  factory GameEvent.fromJson(Map<String, dynamic> json) => GameEvent(
    json['minute'],
    json['message'],
    priority: json['priority'],
    rule: GameRule.fromJson(json['rule']),
  );
}

String gameClock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

class GameFrame {
  const GameFrame({
    this.minute = 0,
    this.values = const {},
    this.seed = 1,
    this.request,
    this.custom,
    this.events = const [],
    this.rolls = const [],
  });
  final int minute, seed;
  // Stored with the effect and random outcome, never on a separate write.
  final String? request;
  final ProgramState? custom;
  final Map<String, num> values;
  final List<String> events;
  final List<int> rolls;

  factory GameFrame.start(GameProject project, {int? seed}) => GameFrame(
    custom: project.program?.initial,
    minute: project.startMinute ?? 0,
    seed: seed ?? Random().nextInt(1 << 31),
    values: {for (final stat in project.stats) stat.id: stat.initial},
  );

  String encode() => jsonEncode({
    'minute': minute,
    'values': values,
    if (custom != null) 'custom': custom,
    'seed': seed,
    if (request != null) 'request': request,
    'events': events,
    'rolls': rolls,
  });
  factory GameFrame.decode(String? source) {
    if (source == null) return const GameFrame();
    final data = jsonDecode(source);
    return GameFrame(
      minute: data['minute'],
      values: Map<String, num>.from(data['values']),
      custom: data['custom'],
      seed: data['seed'],
      request: data['request'],
      events: List<String>.from(data['events']),
      rolls: List<int>.from(data['rolls']),
    );
  }
}

typedef GameBlock = ({GameStat stat, num limit, bool below});
typedef GameDecision = ({GameFrame frame, GameBlock? blocked});

int compareEvents((int, GameEvent) a, (int, GameEvent) b) {
  final time = a.$2.minute.compareTo(b.$2.minute);
  if (time != 0) return time;
  final rank = b.$2.priority.compareTo(a.$2.priority);
  return rank != 0 ? rank : a.$1.compareTo(b.$1);
}

extension GameSettlement on GameProject {
  GameStat stat(String id) => stats.firstWhere((s) => s.id == id);

  bool get rulesValid {
    final ids = stats.map((s) => s.id).toSet();
    return ids.length == stats.length &&
        stats.every((s) => s.valid) &&
        (startMinute ?? 0) >= 0 &&
        events.every(
          (e) =>
              e.minute > (startMinute ?? 0) &&
              e.message.trim().isNotEmpty &&
              e.rule.minutes == 0 &&
              e.rule.valid(ids),
        ) &&
        panels.every(
          (s) =>
              s.fields.every(ids.contains) &&
              (s.control == null ||
                  ids.contains(s.control) && stat(s.control!).divisions > 0) &&
              s.visibleIn.every((id) => scenes.any((page) => page.id == id)),
        ) &&
        pages.every(
          (page) => page.choices.every(
            (c) =>
                c.rule.valid(ids) &&
                (!c.batch || c.rule.canBatch) &&
                (c.autoAt == null ||
                    c.autoAt! > (startMinute ?? 0) &&
                        c.rule.minutes == 0 &&
                        c.rule.effects.isNotEmpty &&
                        (c.target.isEmpty || c.target == page.id)),
          ),
        );
  }

  bool get usesTime =>
      startMinute != null ||
      events.isNotEmpty ||
      pages.any(
        (s) => s.choices.any((c) => c.rule.minutes > 0 || c.autoAt != null),
      );

  /// Same pure evaluation for a button hint, an offline simulation and a committed visit.
  GameDecision settle(
    GameFrame prior,
    GameRule action, {
    String? scene,
    int quantity = 1,
    String? request,
  }) {
    final values = Map.of(prior.values);
    final rolls = <int>[], messages = <String>[];
    var seed = prior.seed;
    GameBlock? apply(GameRule rule, {int count = 1}) {
      var next = seed;
      final change = <String, num>{}, dice = <int>[];
      for (final e in rule.effects) {
        final s = stat(e.stat);
        final value = values[e.stat]!;
        // Every unit must meet the condition, including the last one.
        final delta = count == 1 ? e.delta : e.delta.toDouble() * count;
        final span = delta - e.delta;
        if (e.minimum case final floor?) {
          final limit = floor - min(0, span);
          if (value < limit) return (stat: s, limit: limit, below: true);
        }
        if (e.maximum case final ceiling?) {
          final limit = ceiling - max(0, span);
          if (value > limit) return (stat: s, limit: limit, below: false);
        }
        var roll = 0;
        if (e.die > 0) {
          next = (1664525 * next + 1013904223) & 0xffffffff;
          roll = 1 + ((next / 0x100000000) * e.die).floor();
          dice.add(roll);
        }
        final result = s.round((e.set ?? value) + delta + roll);
        if (!s.accepts(result)) {
          final below = s.floor != null && result < s.floor!;
          return (
            stat: s,
            limit: (below ? s.floor! : s.ceiling!) - delta - roll,
            below: below,
          );
        }
        change[e.stat] = result;
      }
      values.addAll(change);
      rolls.addAll(dice);
      seed = next;
      return null;
    }

    final blocked = apply(action, count: quantity);
    if (blocked != null) return (frame: prior, blocked: blocked);
    final end = prior.minute + action.minutes * quantity;
    final scheduled = [
      ...events,
      if (scene != null && end > prior.minute)
        for (final page in [
          if (scene.isNotEmpty) this.scene(scene)!,
          ...panelsAt(scene),
        ])
          for (final choice in page.choices)
            if (choice.enabled && choice.autoAt != null)
              GameEvent(choice.autoAt!, choice.label, rule: choice.rule),
    ];
    final due =
        scheduled.indexed
            .where(
              (pair) => pair.$2.minute > prior.minute && pair.$2.minute <= end,
            )
            .toList()
          ..sort(compareEvents);
    for (final (_, event) in due) {
      if (apply(event.rule) == null) messages.add(event.message);
    }
    return (
      frame: GameFrame(
        minute: end,
        request: request,
        values: Map.unmodifiable(values),
        seed: seed,
        events: messages,
        rolls: rolls,
      ),
      blocked: null,
    );
  }
}
