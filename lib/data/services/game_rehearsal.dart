part of 'game_designer.dart';

/// Author and designer use exactly the same session and the same rule engine.
/// Omit mode for the original one-off, non-persisting CodeMode rehearsal.
extension GameTesting on GameDesigner {
  Future<ProgramState> trial(
    GameProject p,
    ProgramState args,
    NaiAgentCancellation stop,
  ) async {
    final String mode = args['mode'] ?? 'dry';
    final String? key = args['trial'];
    final prior = key == null ? null : library.trial(id, key);
    if (key != null && prior == null) {
      throw const NaiAgentToolError('trial', 'Unknown trial for this project.');
    }
    if (mode == 'read') {
      if (prior == null) {
        return {
          'trials': [
            for (final t in library.trials(id))
              {
                'id': t.id,
                'revision': t.revision,
                'owner': t.owner.name,
                'issues': t.issues,
              },
          ],
          'reports': library.trialReports(id),
        };
      }
      return _position(prior, includeIssues: true);
    }
    final steps = (args['steps'] as List? ?? const []).cast<ProgramState>();
    if (mode == 'continue' || mode == 'pause') {
      if (prior == null || prior.owner != TrialOwner.designer) {
        throw const NaiAgentToolError(
          'trial',
          'Only the author can hand over control. Use read to observe.',
        );
      }
      if (mode == 'pause') {
        prior.owner = TrialOwner.paused;
        library.saveTrial(prior);
        return _position(prior);
      }
      return _walk(
        prior,
        steps,
        stop,
        persist: true,
        pause: args['pause'] == true,
      );
    }
    if (!p.playable) return {'played': false, ...inspect(p)};
    if (mode == 'batch' || mode == 'blind') return _measure(p, args, stop);
    if (mode == 'replay') {
      if (prior == null) {
        throw const NaiAgentToolError('trial', 'Missing source trial.');
      }
      final int? issue = args['issue'];
      if (issue != null && (issue < 0 || issue >= prior.issues.length)) {
        throw const NaiAgentToolError('trial', 'Missing source feedback.');
      }
      final at = issue == null ? prior.cursor : prior.issues[issue].step;
      final scene = prior.sceneOnly ? prior.run.visits.first.scene : null;
      if (scene != null && p.scene(scene) == null) {
        return {'played': false, 'blocked': 'missing-origin'};
      }
      final replay = GameTrial.start(
        p,
        seed: prior.seed,
        scene: scene,
        source: prior.id,
        goal: prior.goal,
        owner: TrialOwner.designer,
      );
      return _walk(
        replay,
        [for (final s in prior.path(at)) s.input, ...steps],
        stop,
        persist: true,
        pause: true,
      );
    }
    if (mode != 'start' && mode != 'dry') {
      throw const NaiAgentToolError('trial', 'Unknown trial mode.');
    }
    if (mode == 'dry' && p.program != null) {
      final program = p.program!;
      final data = await rehearse(program, steps, stop);
      return {...data}..remove('trace');
    }
    final game = GameTrial.start(
      p,
      seed: args['seed'] ?? 1,
      goal: args['goal'] ?? '',
      owner: TrialOwner.designer,
    );
    return _walk(
      game,
      steps,
      stop,
      persist: mode == 'start',
      pause: args['pause'] == true,
    );
  }

  ProgramState _position(GameTrial t, {bool includeIssues = false}) => {
    'trial': t.id,
    'owner': t.owner.name,
    'pinned': t.revision,
    'goal': t.goal,
    'sceneOnly': t.sceneOnly,
    'scene': t.scene.name,
    'node': t.current.scene,
    'cursor': t.cursor,
    'receipt': t.run.receipt,
    'state': jsonDecode(t.current.frame.encode()),
    'choices': [for (final choice in t.run.options(t.run.head)) choice.label],
    'controls': {
      for (final page in t.run.panelsAt(t.run.head))
        if (page.control case final control?) page.id: control,
    },
    if (includeIssues) ...{
      'issues': t.issues.map((i) => i.toJson()).toList(),
      'steps': [for (final s in t.path()) s.input],
    },
  };

  Future<ProgramState> _walk(
    GameTrial t,
    List<ProgramState> steps,
    NaiAgentCancellation stop, {
    required bool persist,
    required bool pause,
  }) async {
    final history = <ProgramState>[];
    String? blocked;
    ProgramState? custom;
    bool played = true;
    if (persist) library.saveTrial(t);
    void remember() {
      final v = t.current;
      history.add({
        'scene': v.scene,
        'action': v.action,
        'state': jsonDecode(v.frame.encode()),
      });
      if (persist) library.saveTrial(t);
    }

    bool inControl() =>
        !persist || library.trial(id, t.id)?.owner == TrialOwner.designer;
    if (t.game.program case final program?) {
      final result = await rehearse(
        program.resume(t.current.frame.custom!, t.view),
        steps,
        stop,
      );
      stop.check();
      if (!inControl()) return {'played': false, 'blocked': 'taken-over'};
      for (final step
          in (result['trace'] as List? ?? const []).cast<ProgramState>()) {
        t.page(step['action'], step['view'], _change(step));
        remember();
      }
      custom = {'visible': result['visible'], 'choices': result['choices']};
      blocked = result['blocked'];
      played = result['played'] == true;
      if (!played) blocked ??= 'page';
    } else {
      for (final step in steps) {
        stop.check();
        if (!inControl()) {
          return {'played': false, 'blocked': 'taken-over', 'history': history};
        }
        blocked = t.native(step);
        if (blocked != null) break;
        remember();
        // Yield after a visible turn so the author can pause before the next one.
        if (persist && history.length < steps.length) {
          await Future<void>.delayed(const Duration(milliseconds: 170));
        }
      }
    }
    if (persist && (pause || blocked != null || t.finished) && inControl()) {
      t.owner = TrialOwner.paused;
      library.saveTrial(t);
    }
    return {
      'played': played,
      'history': history,
      if (blocked != null) 'blocked': blocked,
      ..._position(t),
      ...?custom,
    };
  }
}
