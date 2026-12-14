part of 'game_project.dart';

enum TrialOwner { author, designer, paused }

/// A trial pins the playable edition. An input can navigate a custom page
/// without changing the game. Keep those steps out of the worldline.
typedef TrialStep = ({
  int parent,
  int visit,
  ProgramState input,
  ProgramState view,
});

class TrialIssue {
  TrialIssue(
    this.step,
    this.note, {
    this.target = '',
    this.image,
    this.bounds = const [],
    this.width = 0,
    this.height = 0,
    this.passed,
  });
  final int step, width, height;
  final String note, target;
  final String? image;
  final List<double> bounds;
  bool? passed;
  ProgramState toJson() => {
    'step': step,
    'note': note,
    'target': target,
    'image': image,
    'bounds': bounds,
    'width': width,
    'height': height,
    'passed': passed,
  };
  factory TrialIssue.fromJson(ProgramState data) => TrialIssue(
    data['step'],
    data['note'],
    target: data['target'],
    image: data['image'],
    bounds: List<double>.from(data['bounds']),
    width: data['width'],
    height: data['height'],
    passed: data['passed'],
  );
}

class GameTrial {
  GameTrial._(
    this.id,
    this.revision,
    this.run,
    this.steps,
    this.cursor,
    this.owner,
    this.goal,
    this.sceneOnly,
    this.issues,
    this.source,
  );

  factory GameTrial.start(
    GameProject draft, {
    int? seed,
    String? scene,
    TrialOwner owner = TrialOwner.author,
    String goal = '',
    String? source,
  }) {
    final run = GameSession.preview(draft, seed: seed, startAt: scene);
    return GameTrial._(
      const Uuid().v4(),
      draft.revision,
      run,
      [
        (
          parent: -1,
          visit: 0,
          input: <String, dynamic>{},
          view: <String, dynamic>{},
        ),
      ],
      0,
      owner,
      goal,
      scene != null,
      [],
      source,
    );
  }
  final String id;
  final int revision;
  final bool sceneOnly;
  final String? source;
  final List<TrialIssue> issues;
  final List<TrialStep> steps;
  GameSession run;
  int cursor;
  TrialOwner owner;
  String goal;

  GameProject get game => run.project;
  GameVisit get current => run.visits[run.head];
  GameScene get scene => run.at(run.head);
  bool get finished => game.isEnding(scene);
  ProgramState get view => steps[cursor].view;
  int get seed => run.visits.first.frame.seed;
  List<TrialStep> path([int? stop]) {
    final reversed = <TrialStep>[];
    for (var i = stop ?? cursor; i > 0; i = steps[i].parent) {
      reversed.add(steps[i]);
    }
    return reversed.reversed.toList();
  }

  void seek(int visit) {
    if (run.head == visit) return;
    cursor = steps.indexWhere((s) => s.visit == visit);
    run = GameSession(
      id: '',
      work: '',
      edition: 0,
      project: game,
      visits: run.visits,
      head: visit,
    );
  }

  void _move(GameSession next, ProgramState input, ProgramState view) {
    steps.add((parent: cursor, visit: next.head, input: input, view: view));
    run = next;
    cursor = steps.length - 1;
  }

  /// Return a concrete reason instead of silently skipping a failed replay.
  /// Match authored options by their label and destination if reordered.
  String? native(ProgramState input) {
    final id = input['id'] as String;
    final from = run.head;
    int append(String _, String __, GameFrame ___) => run.visits.length;
    if (id.startsWith('dial:')) {
      final value = num.tryParse('${input['fields']?['value']}');
      if (value == null) return 'invalid-control';
      final next = run.adjust(from, (
        panel: id.substring(5),
        value: value,
      ), append);
      if (next == run) return 'invalid-control';
      _move(next, input, const {});
      return null;
    }
    final choices = run.options(from);
    var index = int.tryParse(id) ?? -1;
    if (input.containsKey('label')) {
      bool matches(SceneChoice c) =>
          c.label == input['label'] && c.target == input['target'];
      if (index < 0 || index >= choices.length || !matches(choices[index])) {
        index = choices.indexWhere(matches);
      }
    }
    if (index < 0 || index >= choices.length) return 'unknown-choice';
    final option = choices[index];
    final quantity = input['quantity'] ?? 1;
    if (quantity is! int || !option.accepts(quantity)) {
      return 'invalid-quantity';
    }
    final next = run.follow(from, index, append, quantity: quantity);
    if (identical(run, next)) {
      return run.evaluate(from, index, quantity: quantity).blocked!.stat.id;
    }
    _move(next, {
      'id': '$index',
      if (quantity > 1) 'quantity': quantity,
      'label': option.label,
      'target': option.target,
    }, const {});
    return null;
  }

  bool page(ProgramState input, ProgramState view, ProgramChange? change) {
    final next = change == null
        ? run
        : run.perform(run.head, change, (_, _, _) => run.visits.length);
    if (change != null && identical(run, next)) return false;
    _move(next, input, view);
    return true;
  }

  String encode() => jsonEncode({
    'id': id,
    'revision': revision,
    'game': game.encode(),
    'owner': owner.name,
    'goal': goal,
    'cursor': cursor,
    'sceneOnly': sceneOnly,
    'source': source,
    'issues': issues,
    'steps': [
      for (final s in steps)
        {
          'parent': s.parent,
          'visit': s.visit,
          'input': s.input,
          'view': s.view,
        },
    ],
    'visits': [
      for (final v in run.visits)
        {
          'parent': v.parent,
          'scene': v.scene,
          'action': v.action,
          'frame': v.frame.encode(),
        },
    ],
  });

  factory GameTrial.decode(String value) {
    final ProgramState data = jsonDecode(value);
    final steps = <TrialStep>[
      for (final ProgramState s in data['steps'])
        (
          parent: s['parent'],
          visit: s['visit'],
          input: s['input'],
          view: s['view'],
        ),
    ];
    final cursor = data['cursor'] as int;
    final visits = <GameVisit>[];
    for (final ProgramState v in data['visits']) {
      visits.add((
        id: visits.length,
        parent: v['parent'],
        scene: v['scene'],
        action: v['action'],
        note: '',
        route: '',
        frame: GameFrame.decode(v['frame']),
      ));
    }
    return GameTrial._(
      data['id'],
      data['revision'],
      GameSession(
        id: '',
        work: '',
        edition: 0,
        project: GameProject.decode(data['game']),
        head: steps[cursor].visit,
        visits: visits,
      ),
      steps,
      cursor,
      TrialOwner.values.byName(data['owner']),
      data['goal'],
      data['sceneOnly'],
      [for (final issue in data['issues']) TrialIssue.fromJson(issue)],
      data['source'],
    );
  }
}

typedef TrialIndex = ({
  String id,
  int revision,
  int updated,
  TrialOwner owner,
  int issues,
});
