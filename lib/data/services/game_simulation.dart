part of 'game_designer.dart';

/// A model playing blind gets a new tool-free task with visible text and
/// numbered captions only. Internal action IDs never enter its prompt.
extension _GameSimulation on GameDesigner {
  Future<int?> _player(
    String body,
    List<String> options,
    NaiAgentCancellation stop,
  ) async {
    if (tasks == null || tasks!.meter.value.remaining == 0) return null;
    final answer = await tasks!.request(
      'You are a first-time player. Choose the next action using only this screen. Return just the 1-based option number, or 0 if none makes sense.',
      [
        {
          'screen': body,
          'options': [
            for (final (i, label) in options.indexed) '${i + 1}. $label',
          ],
        },
      ],
      stop,
    );
    final i = int.tryParse(answer.single.trim());
    return i != null && i > 0 && i <= options.length ? i - 1 : null;
  }

  Future<ProgramState> _measure(
    GameProject draft,
    ProgramState args,
    NaiAgentCancellation stop,
  ) async {
    final p = GameProject.decode(draft.encode(), revision: draft.revision);
    final blind = args['mode'] == 'blind';
    if (blind && (tasks?.meter.value.remaining ?? 0) == 0) {
      throw const NaiAgentToolError(
        'budget',
        'Blind play requires a separate approved request.',
      );
    }
    final int count = blind ? 1 : args['runs'] ?? 100;
    final int limit = args['limit'] ?? 30, base = args['seed'] ?? 1;
    final plan = (args['steps'] as List? ?? const []).cast<ProgramState>();
    final String policy = blind
        ? 'blind'
        : plan.isNotEmpty
        ? 'plan'
        : args['strategy'] ?? 'explore';
    final previous = library
        .trialReports(id)
        .where(
          (r) =>
              r['strategy'] == policy &&
              r['seed'] == base &&
              r['limit'] == limit &&
              r['requested'] == count &&
              jsonEncode(r['plan']) == jsonEncode(plan),
        )
        .firstOrNull;
    final seen = <String>{},
        usage = <String, int>{},
        blocked = <String, int>{},
        reached = <String, int>{};
    final paths = <String, List<ProgramState>>{};
    final pathSeeds = <String, int>{};
    final totals = <String, num>{};
    final bands = <String, ProgramState>{};
    int actions = 0;
    final series = <ProgramState>[];
    int ended = 0, stalled = 0, unfinished = 0, resumed = 0, total = 0;
    for (var n = 0; n < count; n++) {
      if (stop.isCancelled) break;
      final trial = GameTrial.start(p, seed: base + n);
      final rng = Random(base + n);
      final prefix = <ProgramState>[];
      String? failure;
      void track() {
        if (trial.current.scene.isNotEmpty) seen.add(trial.current.scene);
        final key = trial.current.scene;
        if (key.isNotEmpty &&
            (!paths.containsKey(key) || paths[key]!.length > prefix.length)) {
          paths[key] = List.of(prefix);
          pathSeeds[key] = trial.seed;
        }
      }

      track();
      if (p.program case final program?) {
        if (blind) {
          for (var i = 0; i < limit; i++) {
            final page = await rehearse(
              program.resume(trial.current.frame.custom!, trial.view),
              [],
              stop,
            );
            final choices = (page['choices'] as List? ?? const [])
                .cast<ProgramState>();
            if (page['blocked'] != null) {
              failure = page['blocked'];
              break;
            }
            if (choices.isEmpty) break;
            final pick = await _player(page['visible'] ?? '', [
              for (final c in choices) c['label'] as String,
            ], stop);
            if (pick == null) {
              failure = 'no-answer';
              break;
            }
            final result = await rehearse(
              program.resume(trial.current.frame.custom!, trial.view),
              [
                {'id': choices[pick]['id']},
              ],
              stop,
            );
            if (result['blocked'] != null) {
              failure = result['blocked'];
              break;
            }
            final h = (result['trace'] as List).single;
            trial.page(h['action'], h['view'], _change(h));
          }
        } else {
          final result = await rehearse(
            program,
            plan.isNotEmpty
                ? plan.take(limit).toList()
                : [
                    for (var i = 0; i < limit; i++)
                      {'pick': policy == 'first' ? 0 : rng.nextInt(1 << 30)},
                  ],
            stop,
          );
          failure = result['blocked'];
          for (final h
              in (result['trace'] as List? ?? const []).cast<ProgramState>()) {
            trial.page(h['action'], h['view'], _change(h));
          }
        }
        for (final step in trial.path()) {
          prefix.add(step.input);
          final String action = step.input['id'];
          usage[action] = (usage[action] ?? 0) + 1;
        }
      } else {
        for (var i = 0; i < limit; i++) {
          final run = trial.run, from = run.head;
          if (trial.finished || (policy == 'plan' && i == plan.length)) break;
          final choices = run.options(from);
          final buttons = <({ProgramState input, String label})>[
            for (final (k, c) in choices.indexed)
              if (run.evaluate(from, k).blocked == null)
                (input: {'id': '$k'}, label: c.label),
            for (final panel in run.panelsAt(from))
              if (panel.control case final control?)
                ..._adjustments(run, panel, control),
          ];
          if (buttons.isEmpty) {
            failure = 'no-action';
            break;
          }
          ProgramState input;
          if (policy == 'plan') {
            input = plan[i];
          } else if (blind) {
            final index = await _player(
              [
                trial.scene.name,
                trial.scene.body,
                run.receipt,
                ...trial.current.frame.events,
                for (final page in run.panelsAt(from)) ...[
                  page.name,
                  page.body,
                ],
              ].join('\n'),
              [for (final c in buttons) c.label],
              stop,
            );
            if (index == null) {
              failure = 'no-answer';
              break;
            }
            input = buttons[index].input;
          } else {
            String tag(ProgramState b) =>
                '${trial.current.scene}/${b['id']}/${b['fields']?['value'] ?? ''}';
            if (policy == 'explore') {
              buttons.shuffle(rng);
              buttons.sort(
                (a, b) => (usage[tag(a.input)] ?? 0).compareTo(
                  usage[tag(b.input)] ?? 0,
                ),
              );
            }
            input =
                buttons[policy == 'random' ? rng.nextInt(buttons.length) : 0]
                    .input;
          }
          final key =
              '${trial.current.scene}/${input['id']}/${input['fields']?['value'] ?? ''}';
          failure = trial.native(input);
          if (failure != null) break;
          usage[key] = (usage[key] ?? 0) + 1;
          prefix.add(trial.steps.last.input);
          track();
          for (final entry in trial.current.frame.values.entries) {
            totals[entry.key] = (totals[entry.key] ?? 0) + entry.value;
          }
          if (n == 0) {
            series.add({
              'step': i + 1,
              'values': trial.current.frame.values,
              'minute': trial.current.frame.minute,
            });
          }
        }
      }
      if (failure != null) {
        stalled++;
        blocked[failure] = (blocked[failure] ?? 0) + 1;
        if (paths['!blocked'] == null ||
            paths['!blocked']!.length > prefix.length) {
          paths['!blocked'] = prefix;
          pathSeeds['!blocked'] = trial.seed;
        }
      } else if (trial.finished) {
        ended++;
        reached[trial.current.scene] = (reached[trial.current.scene] ?? 0) + 1;
      } else {
        unfinished++;
      }
      actions += prefix.length;
      for (final stat in p.stats.where((s) => !s.hidden)) {
        final value = trial.current.frame.values[stat.id]!;
        final values = bands.putIfAbsent(
          stat.id,
          () => {'min': value, 'max': value, 'sum': 0},
        );
        if (value < values['min']) values['min'] = value;
        if (value > values['max']) values['max'] = value;
        values['sum'] += value;
      }
      final saved = GameTrial.decode(trial.encode());
      if (saved.current.frame.encode() == trial.current.frame.encode() &&
          saved.current.scene == trial.current.scene &&
          jsonEncode(saved.view) == jsonEncode(trial.view)) {
        resumed++;
      }
      total++;
      if (n % 4 == 0) await Future<void>.delayed(Duration.zero);
    }
    stop.check();
    final report = <String, dynamic>{
      'revision': p.revision,
      'strategy': policy,
      'seed': base,
      'runs': total,
      'requested': count,
      'limit': limit,
      'plan': plan,
      'finished': ended,
      'stalled': stalled,
      'unfinished': unfinished,
      'restored': resumed,
      'reached': reached,
      'blocked': blocked,
      'visited': seen.toList(),
      'unseen': [
        for (final s in p.scenes)
          if (!seen.contains(s.id)) s.id,
      ],
      'usage': usage,
      'paths': paths,
      'pathSeeds': pathSeeds,
      'actions': actions,
      'finalValues': bands,
      'firstRun': series,
      'sumAfterActions': totals,
      'notTested': ['visual', 'audio', 'pointer', if (!blind) 'blind'],
      if (previous != null)
        'previous': {
          for (final key in [
            'revision',
            'finished',
            'stalled',
            'unfinished',
            'restored',
          ])
            key: previous[key],
        },
    };
    library.saveTrialReport(id, report);
    return report;
  }
}

ProgramChange? _change(ProgramState event) => event['state'] == null
    ? null
    : (label: event['label'] as String, state: event['state'] as ProgramState);

Iterable<({ProgramState input, String label})> _adjustments(
  GameSession run,
  GameScene panel,
  String control,
) sync* {
  final stat = run.project.stat(control),
      index = stat.indexOf(run.visits.last.frame.values[control]!);
  for (final i in [index - 1, index + 1]) {
    if (i < 0 || i > stat.divisions) continue;
    final value = stat.at(i);
    yield (
      input: {
        'id': 'dial:${panel.id}',
        'fields': {'value': '$value'},
      },
      label: '${stat.name} · ${stat.show(value)}',
    );
  }
}
