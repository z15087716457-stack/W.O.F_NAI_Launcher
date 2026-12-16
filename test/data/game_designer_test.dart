import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/pi_host_client.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/services/game_designer.dart';
import 'package:nai_launcher/data/services/game_tasks.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';

import '../helpers/agent_test_node.dart';
import '../helpers/fetch_test_server.dart';

void main() {
  late Directory root;
  late WorkLibraryService store;
  late GameDesigner designer;
  late WorkshopBuffer buffer;
  late GameProject first, second;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('game-design-');
    store = WorkLibraryService(root);
    buffer = WorkshopBuffer();
    first = GameProject.blank('夜渡')
      ..delegated = true
      ..spoilerFree = true
      ..notes = '不公开的手稿'
      ..documents.add(GameDocument('doc', '港口/暗号.md', text: '结尾的秘密'));
    second = GameProject.blank('渡口');
    store.saveDraft(first);
    store.saveDraft(second);
    designer = GameDesigner(
      store,
      first.id,
      buffer,
      rehearse: (_, _, _) async => fail('Native only'),
    );
  });
  tearDown(() async {
    store.close();
    await root.delete(recursive: true);
  });

  Future<ProgramState> run(String tool, [ProgramState args = const {}]) async {
    final response = await designer.execute(tool, args, NaiAgentCancellation());
    return response['details'];
  }

  Matcher failure(String code) =>
      throwsA(isA<NaiAgentToolError>().having((e) => e.code, 'code', code));
  Future<ProgramState> edit(List<ProgramState> changes, [int? revision]) =>
      run('game_edit', {
        'revision': revision ?? store.draft(first.id).revision,
        'reason': '设计调整',
        'ops': changes,
      });
  test(
    'A07 the project designer creates an RP world, edits one entry and can undo',
    () async {
      await edit([
        {
          'path': '/world',
          'value': {
            'entries': [
              {
                'id': 'warden',
                'name': '守门人',
                'keys': ['守门人'],
                'category': '角色',
                'content': '一身灰衣。',
              },
            ],
            'player': 'warden',
            'depth': 3,
            'budget': 128,
          },
        },
      ]);
      final draft = store.draft(first.id);
      expect(draft.worldOnly, isTrue);
      expect(draft.world!.entries.single.content, '一身灰衣。');
      await edit([
        {'path': '/world/entries/0/content', 'value': '总是提着一盏灯。'},
      ]);
      final revised = store.draft(first.id);
      expect(revised.world!.entries.single.content, '总是提着一盏灯。');
      expect(revised.world!.player, 'warden');
      await run('game_undo', {'revision': revised.revision});
      expect(store.draft(first.id).world!.entries.single.content, '一身灰衣。');
      expect(store.draft(second.id).world, isNull);
      await expectLater(
        edit([
          {'path': '/world/player', 'value': 'lost'},
        ]),
        failure('invalid_project'),
      );
    },
  );

  test(
    'A13 A16 scene-specific adjustable panel accepts custom steps and endpoints',
    () async {
      await edit([
        {
          'path': '/stats',
          'value': [
            {
              'id': 'dial',
              'name': '收音机',
              'initial': 0,
              'min': 0,
              'max': 1,
              'precision': 2,
              'step': .3,
            },
          ],
        },
        {
          'path': '/panels',
          'value': [
            {
              'id': 'fm',
              'title': '频率',
              'body': '雨声',
              'mark': 'device',
              'control': 'dial',
              'visibleIn': ['start'],
              'choices': [],
            },
          ],
        },
        {
          'path': '/scenes',
          'value': [
            {'id': 'start', 'title': '电台', 'body': '寻找频道', 'choices': []},
          ],
        },
        {'path': '/entry', 'value': 'start'},
      ]);
      final response = await run('game_trial', {
        'steps': [
          for (final v in [.3, .6, .9, 1, .72])
            <String, dynamic>{
              'id': 'dial:fm',
              'fields': {'value': '$v'},
            },
        ],
      });
      expect(response['blocked'], 'invalid-control');
      expect(
        [
          for (final record in response['history'])
            record['state']['values']['dial'],
        ],
        [.3, .6, .9, 1],
      );
      expect(store.draft(first.id).stats.single.initial, 0);
      expect(store.draft(first.id).panels.single.control, 'dial');
      expect(store.draft(first.id).canRemove('start'), isFalse);
    },
  );

  test(
    'A22 designer uses only imported sounds and reports disappeared audio',
    () async {
      first.addScene('出航').body = '拂晓';
      store.saveDraft(first);
      final clip = await store.storeAudio(Uint8List.fromList([1, 2]), 'ogg');
      Future<void> sound(String id) => edit([
        {
          'path': '/scenes/0/sounds',
          'value': {'music': id},
        },
      ]);
      await expectLater(sound('missing.wav'), failure('invalid_project'));
      await sound(clip);
      expect((await run('game_check'))['missingAudio'], isEmpty);
      await store.audioFile(clip).delete();
      expect((await run('game_check'))['missingAudio'], [clip]);
      expect((await run('game_check'))['blockers'], contains('audio'));
    },
  );
  test(
    'A20 candidates, partial delivery, restore, private references and scoped designer',
    () async {
      final night = first.addScene('值班室')..body = '雨';
      final day = first.addScene('早晨')..body = '晴';
      night.choices.add(SceneChoice(label: '等候', target: day.id));
      expect(store.saveDraft(first), true);
      final art = <String, dynamic>{
        'name': '夜班雨衣',
        'role': 'portrait',
        'target': night.id,
        'width': 1000,
        'height': 1500,
        'note': '透明底',
        'revision': first.revision,
      };
      await expectLater(
        run('game_art', {...art, 'target': 'missing'}),
        failure('invalid_brief'),
      );
      await run('game_art', art);
      final job = store.artBriefs().single;
      expect(job.ratio, '2∶3');
      final a = await store.storeArtwork(Uint8List.fromList([4, 2]));
      final b = await store.storeArtwork(Uint8List.fromList([6, 7]));
      store.reviseArt(
        job.id,
        (j) => j
          ..offer(a)
          ..offer(b)
          ..toggleReference(a),
      );
      await run('game_art', {
        ...art,
        'role': 'cover',
        'name': '扉页',
        'references': [a],
      });
      final cover = store.artBriefs().first;
      store.reviseArt(cover.id, (j) => j.offer(a));
      expect(jsonEncode((await run('game_read'))['art']), isNot(contains(b)));
      store.deliverArt({job.id: b});
      expect(store.artBriefs(second.id), isEmpty);
      expect(store.artBriefs().where((j) => j.delivered != null).length, 1);
      expect(store.draft(first.id).scenes.first.portrait, isNull);
      store.close();
      store = WorkLibraryService(root);
      final back = store.artBriefs().last;
      expect(back.candidates, [a, b]);
      expect(back.references, [a]);
      expect(back.delivered, b);
      final set = store.installArt(back, first.revision)!;
      expect(set.scenes.first.portrait, b);
      expect(set.scenes.last.portrait, isNull);
      expect(set.encode(), isNot(contains(a)));
      store.reviseArt(
        job.id,
        (j) => j
          ..retract(b)
          ..offer(a),
      );
      store.deliverArt({job.id: a, cover.id: a});
      final again = store.artBriefs().last;
      expect(again.candidates, [a, b]);
      expect(again.deliveries, [b, a]);
      expect(store.installArt(again, first.revision), isNull);
      final switched = store.installArt(again, set.revision)!;
      expect(switched.scenes.first.portrait, a);
      final restored = store.undoDesign(first.id, switched.revision)!;
      expect(restored.scenes.first.portrait, b);
      final withJacket = store.installArt(
        store.artBriefs().first,
        restored.revision,
      )!;
      final published = store.publishGame(withJacket);
      expect(store.jacket(published.id).cover, [4, 2]);
      store.closeBrief(cover);
      expect(store.artBriefs().length, 1);
      expect(store.publishedGame(published).jacket['cover'], a);
    },
  );
  test(
    'A18 scoped one-shot proposals, grouped budgets and cancellation',
    () async {
      final questions = <String>[];
      final wait = Completer<void>();
      const allowed = (provider: 'test', id: 'approved', effort: 'low');
      final team = GameTasks((model, system, question, stop) async {
        expect(model, allowed);
        questions.add(question);
        if (question.contains('cancel')) {
          await stop.whenCancelled;
          stop.check();
        }
        await wait.future;
        return (text: '提案', tokens: 51);
      });
      designer = GameDesigner(
        store,
        first.id,
        buffer,
        tasks: team,
        rehearse: (_, _, _) async => fail('No trial'),
      );
      Future<ProgramState> ask(int n, [String prompt = '建议']) =>
          run('game_delegate', {
            'revision': first.revision,
            'tasks': [
              for (var i = 0; i < n; i++) {'path': '/title', 'request': prompt},
            ],
          });
      await expectLater(ask(1), throwsA(isA<NaiAgentToolError>()));
      expect(questions, isEmpty);
      team.authorize((model: allowed, requests: 3, parallel: 2));
      final response = ask(3);
      await Future<void>.delayed(Duration.zero);
      expect(team.meter.value.active, 2);
      expect(questions, hasLength(2));
      expect(questions.first, contains(first.title));
      expect(questions.first, isNot(contains('结尾的秘密')));
      expect(questions.first, isNot(contains('不公开的手稿')));
      wait.complete();
      expect((await response)['proposals'], hasLength(3));
      expect(team.meter.value.remaining, 0);
      expect(team.meter.value.tokens, 153);
      await expectLater(ask(1), throwsA(isA<NaiAgentToolError>()));
      team.authorize((model: allowed, requests: 3, parallel: 1));
      final cancelled = ask(3, 'cancel');
      expect(team.meter.value.active, 1);
      team.authorize(null);
      await expectLater(cancelled, throwsA(isA<NaiAgentToolError>()));
      expect(questions, hasLength(4));
      expect(team.meter.value.active, 0);
      expect(store.draft(first.id).revision, first.revision);
    },
  );

  test(
    'A18 the editor flushes before reads, handoff stays on its project, conflicts and undo protect author content',
    () async {
      GameProject? delivered;
      var pending = true;
      var active = first;
      buffer.active = (
        flush: (id) {
          if (active.id != id || !pending) return true;
          pending = false;
          active.title = '手动修改';
          return store.saveDraft(active);
        },
        focus: (id) => id == active.id ? 'cargo' : null,
        replace: (next) => delivered = next,
        navigate: (_) => fail('Background edits must not open the workshop'),
      );
      final overview = await run('game_read');
      expect(overview['focus'], 'cargo');
      expect(overview['revision'], 2);
      expect(overview['title'], '手动修改');
      expect(overview['collaboration'], 'delegated');
      expect(overview['spoilerFree'], true);
      expect(overview.toString(), isNot(contains('结尾的秘密')));
      final input = await run('game_read', {
        'section': 'design',
        'path': '/documents/0/text',
      });
      expect(input['value'], '结尾的秘密');
      active = second..notes = '乙的输入';
      pending = true;
      final op = [
        {'path': '/title', 'find': '修改', 'value': '整理'},
        {'path': '/memory', 'value': '内存'},
      ];
      await expectLater(edit(op, 1), failure('conflict'));
      expect((await edit(op, 2))['revision'], 3);
      expect(delivered!.id, first.id);
      expect(delivered!.title, '手动整理');
      expect(second.notes, '乙的输入');
      expect(pending, true);
      expect(store.draft(second.id).title, '渡口');
      expect((await run('game_read'))['focus'], null);
      store.saveDraft(delivered!..description = '作者的简介');
      final changes = await run('game_read', {'section': 'changes'});
      expect(changes['authorChanges'], ['description']);
      expect((await run('game_undo', {'revision': 4}))['revision'], 5);
      expect(delivered!.title, '手动修改');
      expect(delivered!.description, '作者的简介');
      expect(delivered!.memory, isEmpty);
      expect(store.lastDesign(first.id), isNull);
      await edit(op);
      store.saveDraft(delivered!..title = '作者定稿');
      await expectLater(run('game_undo', {'revision': 7}), failure('conflict'));
      expect(store.draft(first.id).title, '作者定稿');
    },
  );

  test(
    'Game edits validate a single complete draft before committing',
    () async {
      for (final path in [
        '/id',
        '/format',
        '/spoilerFree',
        '/delegated',
        '/documents/20',
        '/x',
      ]) {
        await expectLater(
          edit([
            {'path': '/memory', 'value': 'changed'},
            {'path': path, 'value': 'x'},
          ]),
          failure('invalid_path'),
        );
      }
      for (final patch in [
        {
          'path': '/documents/-',
          'value': {'id': 'doc', 'path': 'xxx'},
        },
        {
          'path': '/scenes/-',
          'value': {'id': 'x'},
        },
        {
          'path': '/program',
          'value': {'initial': {}, 'settings': {}, 'player': []},
        },
        {'path': '/layout', 'value': 'unavailable'},
        {
          'path': '/stats',
          'value': [
            {'id': 'a', 'name': 'A', 'initial': 8, 'max': 4},
          ],
        },
        {'path': '/documents/0/art', 'value': 'missing'},
      ]) {
        await expectLater(edit([patch]), failure('invalid_project'));
      }
      await expectLater(
        edit([
          {'path': '/title', 'find': '?', 'value': 'x'},
        ]),
        failure('not_unique'),
      );
      expect(store.draft(first.id).revision, 1);
      expect(store.draft(first.id).memory, isEmpty);
      expect(store.lastDesign(first.id), isNull);
      expect(
        (await edit([
          {'path': '/title', 'value': '夜渡'},
        ]))['changed'],
        isEmpty,
      );
      expect(store.draft(first.id).revision, 1);
    },
  );

  test(
    'A16 inspection and playtests are distinct and cannot create published progress',
    () async {
      await edit([
        {'path': '/entry', 'value': 'pier'},
        {
          'path': '/stats',
          'value': [
            {'id': 'hp', 'name': '体力', 'initial': 1200, 'min': 0},
            {'id': 'mp', 'name': '魔力', 'initial': 850, 'min': 0},
          ],
        },
        {
          'path': '/scenes',
          'value': [
            {
              'id': 'pier',
              'title': '虚渡',
              'body': '先让一片叶子过河。',
              'choices': [
                {
                  'label': '试渡',
                  'target': 'pier',
                  'rule': {
                    'effects': [
                      {'stat': 'hp', 'delta': -35},
                      {'stat': 'mp', 'delta': -120},
                    ],
                  },
                },
              ],
            },
            {
              'id': 'ash',
              'title': '余烬',
              'body': '火星',
              'choices': [],
              'hidden': true,
            },
          ],
        },
      ]);
      final check = await run('game_check');
      expect(check['simulationPerformed'], false);
      expect(check['unreachable'], ['ash']);
      expect(check['reachable'], ['pier']);
      expect(check['blockers'], isEmpty);
      final result = await run('game_trial', {
        'steps': List.generate(8, (_) => <String, dynamic>{'id': '0'}),
      });
      final steps = result['history'] as List;
      expect(steps.first['state']['values'], {'hp': 1165, 'mp': 730});
      expect(steps, hasLength(7));
      expect(steps.last['state']['values'], {'hp': 955, 'mp': 10});
      expect(result['blocked'], 'mp');
      expect(store.list(WorkKind.adventure), isEmpty);
      expect(store.draft(first.id).revision, 2);
      await edit([
        {'path': '/scenes/0/choices/0/target', 'value': 'absent'},
      ]);
      expect((await run('game_check'))['broken'], ['pier']);
      expect((await run('game_trial', {'steps': []}))['played'], false);
    },
  );

  test(
    'A17 custom editor definitions and private notes stop at the edition boundary',
    () async {
      await edit([
        {'path': '/memory', 'value': '设计备忘'},
        {
          'path': '/program',
          'value': {
            'settings': {
              'a/b': {'~': 42},
            },
            'initial': {'s': 2},
            'player': ['return "public"'],
            'editors': [
              {
                'id': 'layout',
                'title': '布局',
                'code': ['return "private editor"'],
              },
              {
                'id': 'goods',
                'title': '商品',
                'code': ['return "catalogue"'],
                'hidden': true,
              },
            ],
          },
        },
      ]);
      await edit([
        {'path': '/program/settings/a~1b/~0', 'value': 13},
        {'path': '/notes', 'remove': true},
      ]);
      final p = store.draft(first.id);
      expect(p.program!.editors, hasLength(2));
      expect(p.program!.editors.last.hidden, true);
      expect(p.program!.settings['a/b']['~'], 13);
      final release = store.publishGame(p);
      final version = store.publishedGame(release);
      expect(version.program!.editors, isEmpty);
      expect(version.documents, isEmpty);
      expect(version.memory, isEmpty);
      expect(version.delegated, false);
      expect(version.spoilerFree, false);
      expect(version.program!.player, 'return "public"');
      expect(version.encode(), isNot(contains('private editor')));
      expect(version.encode(), isNot(contains('暗号')));
      expect(store.plays(release.id), isEmpty);
      expect(store.draft(first.id).documents.single.text, '结尾的秘密');
    },
  );

  test(
    'A17 actual Pi host and CodeMode edit a bound draft, validate and run without network providers',
    () async {
      const code = '''
const draft = await tools.game_read({});
text(await tools.game_edit({revision:draft.revision,reason:'安排值班',ops:[
  {path:'/entry',value:'night'},
  {path:'/scenes/-',value:{id:'night',title:'守夜',body:'零点。',choices:[{label:'等候',target:'night'}]}},
]}));
text(await tools.game_check({}));
text(await tools.game_trial({steps:[{id:'0'}]}));
''';
      final server = await bindFetchTestServer();
      addTearDown(() => server.close(force: true));
      final calls = <String>[];
      final requests = <Map>[];
      final handler = server.listen((request) async {
        final first = requests.isEmpty;
        requests.add(jsonDecode(await utf8.decoder.bind(request).join()));
        final delta = {
          'role': 'assistant',
          if (first)
            'tool_calls': [
              {
                'index': 0,
                'id': 'design',
                'type': 'function',
                'function': {
                  'name': 'codemode',
                  'arguments': jsonEncode({'code': code}),
                },
              },
            ]
          else
            'content': 'done',
        };
        request.response.headers.set(
          'content-type',
          'text/event-stream; charset=utf-8',
        );
        final message = jsonEncode({
          'id': 'local',
          'model': 'test',
          'object': 'chat.completion.chunk',
          'choices': [
            {
              'index': 0,
              'delta': delta,
              'finish_reason': first ? 'tool_calls' : 'stop',
            },
          ],
        });
        request.response.write('data: $message\n\ndata: [DONE]\n\n');
        await request.response.close();
      });
      addTearDown(handler.cancel);
      final dir = store.designerDirectory(first.id)
        ..createSync(recursive: true);
      final client = await PiHostClient.start(
        nodeExecutable: agentTestNode,
        hostScript: File('tool/nai_agent/host.mjs').absolute.path,
        workspaceId: first.id,
        workspaceDirectory: dir,
        sessionDirectory: Directory('${dir.path}/sessions'),
        agentDirectory: Directory('${dir.path}/agent'),
        systemPrompt: GameDesigner.instruction,
        privateModelConfig: {
          'providerId': 'test',
          'modelId': 'test',
          'protocol': 'openaiChatCompletions',
          'baseUrl': 'http://127.0.0.1:${server.port}',
          'apiKey': 'synthetic',
          'tools': true,
          'vision': false,
          'agentProfile': 'game_designer',
          'nextSuggestion': false,
          'permissionMode': 'auto',
        },
        executeTool: (name, params, token) {
          calls.add(name);
          return designer.execute(name, params, token);
        },
      );
      addTearDown(client.close);
      await client.prompt('请实现并验证').timeout(const Duration(seconds: 20));
      expect(requests, hasLength(2));
      final names = [
        for (final tool in requests.first['tools']) tool['function']['name'],
      ];
      expect(
        names,
        unorderedEquals(['read', 'write', 'edit', 'bash', 'codemode']),
      );
      expect(calls, [
        'game_read',
        'game_edit',
        'game_check',
        'game_trial',
      ], reason: jsonEncode(requests.last['messages'].last));
      final result = jsonEncode(requests.last['messages'].last);
      expect(result, contains('等候'));
      expect(result, isNot(contains('结尾的秘密')));
      expect(store.draft(first.id).playable, true);
      expect(store.draft(second.id).scenes, isEmpty);
      expect(store.list(WorkKind.adventure), isEmpty);
    },
  );
}
