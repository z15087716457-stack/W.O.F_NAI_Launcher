import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/services/game_designer.dart';
import 'package:nai_launcher/data/services/game_tasks.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';

void main() {
  late Directory root;
  late WorkLibraryService library;
  late GameDesigner agent;
  late GameProject game;
  late GameScene desk, wait, phone, pass, exit;
  late GameTasks players;
  final prompts = <String>[];
  setUp(() async {
    prompts.clear();
    root = await Directory.systemTemp.createTemp('game-trial-');
    library = WorkLibraryService(root);
    game = GameProject.blank('夜班')
      ..startMinute = 12
      ..notes = '藏起来的剧透'
      ..stats.add(
        GameStat(id: 'channel', name: '频道', initial: 1, floor: 1, ceiling: 16),
      )
      ..stats.add(GameStat(id: 'read', name: '暗号白灯', initial: 0, hidden: true))
      ..events.add(const GameEvent(15, '电台响起'));
    desk = game.addScene('门卫室')..body = '桌上有一本值班簿。';
    wait = game.addScene('等待来电')..body = '时间一点点过去。';
    phone = game.addScene('来电')..body = '门前有个陌生人。';
    pass = game.addScene('暗号收到')..body = '晨光照进走廊。';
    exit = game.addScene('另一扇门')..body = '空无一人。';
    desk.choices.addAll([
      SceneChoice(
        label: '读值班簿',
        target: wait.id,
        rule: const GameRule(minutes: 2, effects: [GameEffect('read', set: 1)]),
      ),
      SceneChoice(
        label: '跳过',
        target: wait.id,
        rule: const GameRule(minutes: 2),
      ),
    ]);
    wait.choices.add(
      SceneChoice(
        label: '等一分钟',
        target: phone.id,
        rule: const GameRule(
          minutes: 1,
          effects: [GameEffect('channel', minimum: 7, maximum: 7)],
        ),
      ),
    );
    phone.choices.addAll([
      SceneChoice(
        label: '核对',
        target: pass.id,
        rule: const GameRule(effects: [GameEffect('read', minimum: 1)]),
      ),
      SceneChoice(label: '继续走', target: exit.id),
    ]);
    game.addPanel('电台')
      ..control = 'channel'
      ..visibleIn.add(wait.id);
    library.saveDraft(game);
    players = GameTasks((_, system, question, _) async {
      prompts.add(system + question);
      return (text: '1', tokens: 17);
    });
    agent = GameDesigner(
      library,
      game.id,
      WorkshopBuffer(),
      tasks: players,
      rehearse: (_, _, _) async => fail('Native only'),
    );
  });
  tearDown(() async {
    library.close();
    await root.delete(recursive: true);
  });
  Future<ProgramState> run(ProgramState args) =>
      agent.trial(game, args, NaiAgentCancellation());
  ProgramState dial() => {
    'id': 'dial:${game.panels.single.id}',
    'fields': {'value': '7'},
  };
  const first = {'id': '0'};
  test(
    'A23 stop at 00:14, preserve the feedback, and fork after editing and reordering',
    () async {
      final work = library.publishGame(game);
      final official = library.startGame(work);
      final info = await run({
        'mode': 'start',
        'steps': [first, dial()],
        'pause': true,
        'goal': '来电前停下',
        'seed': 39,
      });
      final String id = info['trial'];
      final t = library.trial(game.id, id)!;
      expect(t.current.frame.minute, 14);
      expect(t.current.frame.events, isEmpty);
      expect(t.owner, TrialOwner.paused);
      await expectLater(
        run({
          'mode': 'continue',
          'trial': id,
          'steps': [first],
        }),
        throwsA(isA<NaiAgentToolError>()),
      );
      t.issues.add(
        TrialIssue(
          t.cursor,
          '旋钮的文字太小',
          target: 'channel',
          bounds: [0.1, 0.6, 0.5, 0.8],
        ),
      );
      library.saveTrial(t);
      expect(library.trial('other', id), isNull);
      expect(
        (await run({'mode': 'read', 'trial': id}))['issues'].single['note'],
        '旋钮的文字太小',
      );
      game.panels.single.name = '我的电台';
      desk.choices.add(desk.choices.removeAt(0));
      library.saveDraft(game);
      library.close();
      library = WorkLibraryService(root);
      final next = GameDesigner(
        library,
        game.id,
        WorkshopBuffer(),
        rehearse: (_, _, _) async => fail('Native only'),
      );
      final copy = await next.trial(game, {
        'mode': 'replay',
        'trial': id,
        'issue': 0,
        'steps': [first, first],
      }, NaiAgentCancellation());
      final changed = library.trial(game.id, copy['trial'])!;
      expect(changed.source, id);
      expect(changed.seed, 39);
      expect(changed.game.panels.single.name, '我的电台');
      expect(changed.scene.id, pass.id);
      expect(changed.run.visits[3].frame.events, ['电台响起']);
      expect(changed.current.frame.minute, 15);
      expect(library.trial(game.id, id)!.game.panels.single.name, '电台');
      expect(library.trial(game.id, id)!.current.frame.minute, 14);
      expect(library.resumeGame(official.id).visits, hasLength(1));
      final unread = await next.trial(game, {
        'steps': [first, dial(), first, first],
      }, NaiAgentCancellation());
      expect(unread['blocked'], 'read');
      expect(library.trials(game.id), hasLength(2));
    },
  );
  test('A23 taking over during a visible turn stops the next action', () async {
    final reached = library.trialChanges.firstWhere((t) => t.cursor == 1);
    final done = run({
      'mode': 'start',
      'steps': [first, dial(), first],
    });
    final step = await reached;
    final manual = library.trial(game.id, step.id)!..owner = TrialOwner.author;
    library.saveTrial(manual);
    expect((await done)['blocked'], 'taken-over');
    expect(library.trial(game.id, step.id)!.cursor, 1);
    expect(manual.current.frame.minute, 14);
    expect(manual.current.frame.values['channel'], 1);
  });
  test(
    'A24 blind play has only current text and numbers, spends from the explicit allowance',
    () async {
      await expectLater(
        run({'mode': 'blind'}),
        throwsA(isA<NaiAgentToolError>()),
      );
      players.authorize((
        model: (provider: 'local', id: 'test', effort: null),
        requests: 2,
        parallel: 1,
      ));
      final report = await run({'mode': 'blind', 'limit': 10});
      expect(players.meter.value.tokens, 34);
      expect(players.meter.value.remaining, 0);
      expect(prompts, hasLength(2));
      expect(prompts.first, contains('桌上有一本值班簿'));
      expect(prompts.first, isNot(contains(wait.name)));
      expect(
        prompts.join(),
        isNot(
          anyOf(
            contains(desk.id),
            contains('暗号白灯'),
            contains(pass.name),
            contains(game.notes),
            contains(exit.name),
          ),
        ),
      );
      expect(report['notTested'], contains('visual'));
      expect(library.trials(game.id), isEmpty);
    },
  );
  test('A25 optional branch and impossible clue stay distinct', () async {
    final plan = {
      'mode': 'batch',
      'runs': 2,
      'steps': [first, dial(), first, first],
    };
    final report = await run(plan);
    expect(report['finished'], 2);
    expect(report['unseen'], [exit.id]);
    expect(GameInspection(game).impossible, isEmpty);
    desk.choices.removeAt(0);
    library.saveDraft(game);
    final inspect = GameInspection(game);
    expect(inspect.unreachable, isEmpty);
    expect(inspect.impossible, {'${phone.id}:0'});
    final changed = await run(plan);
    expect(changed['blocked'], {'read': 2});
    expect(changed['previous']['finished'], 2);
    expect(changed['paths']['!blocked'], hasLength(3));
    expect(changed['visited'], isNot(contains(pass.id)));
    expect(library.trialReports(game.id), hasLength(1));
  });
  test(
    'A25 seeded 100 runs repeat exactly and never create private or public playthroughs',
    () async {
      game.stats.add(GameStat(id: 'stock', name: '存货', initial: 30));
      wait.choices.clear();
      wait.choices.add(
        SceneChoice(
          label: '进货',
          target: phone.id,
          rule: const GameRule(
            effects: [GameEffect('stock', die: 6, delta: -1)],
          ),
        ),
      );
      library.saveDraft(game);
      const config = {
        'mode': 'batch',
        'runs': 100,
        'strategy': 'first',
        'limit': 5,
        'seed': 77,
      };
      final report = await run(config);
      final rerun = await run(config);
      expect(rerun..remove('previous'), report);
      expect(report['finished'], 100);
      expect(report['restored'], 100);
      expect(report['actions'], 300);
      expect(report['finalValues'].keys, isNot(contains('read')));
      expect(report['finalValues']['stock']['min'], inInclusiveRange(30, 35));
      expect(report['paths'][pass.id].first['label'], '读值班簿');
      expect(report['pathSeeds'][pass.id], 77);
      expect(report['notTested'], containsAll(['pointer', 'blind']));
      expect(library.trials(game.id), isEmpty);
      expect(library.trialReports(game.id), hasLength(1));
    },
  );
}
