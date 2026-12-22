import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/scene_html_sanitizer.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/rp_designer.dart';
import 'package:nai_launcher/data/services/rp_manual.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/presentation/wiring/rp_preview.dart';

void main() {
  test('anchor audio, pause and closing cue share the visual replay clock', () {
    final doc = RpProject(title: 'Clock');
    final beat = RpBeat(text: 'One two', cues: {'sfx': 'knock'})
      ..extra.addAll([
        {'anchor': 'two', 'wait': '500', 'sfx': 'tick'},
        {'when': 'after', 'sfx': 'knock'},
      ]);
    final track = RpSequence(doc, beat);
    expect(track.events.map((e) => e.ms).toList(), [0, 812, 1046]);
    expect(track.duration, 2346);
  });
  test(
    'component inventory deduplicates fonts and icons, reports missing references, and rewrites all instances safely',
    () {
      final d = RpProject(title: 'Icon');
      final original = UriData.fromBytes(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg"><circle r="1"/></svg>',
        ),
        mimeType: 'image/svg+xml',
      );
      final font = UriData.fromBytes([
        119,
        79,
        70,
        50,
        1,
        2,
        3,
      ], mimeType: 'font/woff2');
      d.panels.add(
        TextStoryBoardCard(
          id: 'lamp',
          kind: TextStoryBoardCardKind.scene,
          title: 'Lamp',
          html:
              '<style>@font-face{font-family:lamp;src:url("$font")}</style><img src="$original"><img src="$original"><svg><use href="#missing"/></svg>',
          updatedAt: DateTime.now(),
        ),
      );
      final media = RpComponentMedia.scan(d);
      expect(media.singleWhere((m) => m.mime == 'font/woff2').broken, false);
      expect(media.singleWhere((m) => m.mime == 'svg/ref').broken, true);
      final icon = media.singleWhere((m) => m.mime == 'image/svg+xml');
      expect(icon.paths.length, 2);
      expect(() => icon.replace(d, [1]), throwsFormatException);
      final copy = icon.replace(
        d,
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg"><circle r="9"/></svg>',
        ),
      );
      expect(copy.panels.first.html, isNot(contains('$original')));
      expect(copy.panels.first.html, contains('$font'));
      expect(d.panels.first.html, contains('$original'));
      expect(
        rpDiagnostics(
          copy,
        ).any((m) => m['message'].toString().contains('svg/ref')),
        true,
      );
      expect(rpRows(copy.fields['panels']), hasLength(1));
    },
  );

  test(
    'panel permissions survive store re-creation and remain scoped',
    () async {
      final dir = await Directory.systemTemp.createTemp('rp-permissions-');
      addTearDown(() => dir.delete(recursive: true));
      final store = AgentWorkspaceStore(dir);
      await store.panelScope('board', './story').patchSettings({
        'permissionMode': 'bypass',
        'bypassWarned': true,
      });
      expect(
        (await AgentWorkspaceStore(
          dir,
        ).panelScope('board', './story').readSettings()).permissionMode,
        'bypass',
      );
      expect(
        (await store.panelScope('archivist', './story').readSettings())
            .permissionMode,
        'auto',
      );
      expect((await store.readSettings()).permissionMode, 'auto');
    },
  );
  test('range, privilege and optimistic checks reject the entire batch', () {
    final source = RpRun.start(
      {
        'states': [
          {
            'id': 'hp',
            'type': 'number',
            'value': 9,
            'max': 10,
            'owner': 'both',
          },
          {'id': 'secret', 'type': 'bool', 'value': false, 'private': true},
        ],
      },
      [],
      null,
    );
    expect(
      () => source.patch({'hp': 4, 'secret': true}, via: 'component'),
      throwsFormatException,
    );
    expect(source.values['hp'], 9);
    expect(() => source.patch({'hp': 11}), throwsFormatException);
    expect(() => source.patch({'hp': 2}, expected: 3), throwsFormatException);
    expect(() => source.patch({'hp': '2'}), throwsFormatException);
    expect(
      () => RpRun.start(
        {
          'links': {'c/count': 'secret'},
          'states': [
            {'id': 'secret', 'type': 'bool', 'value': true, 'private': true},
          ],
        },
        [],
        null,
      ),
      throwsFormatException,
    );
  });
  test(
    'crossing midnight only triggers once, ending gated and tagged to this route',
    () {
      final run = RpRun.start(
        {
          'start': 1436,
          'clock': 'turn',
          'step': 10,
          'states': [
            {'id': 'risk', 'type': 'number', 'value': 0},
          ],
          'events': [
            {
              'id': 'midnight',
              'daily': true,
              'at': 0,
              'add': {'risk': 1},
              'prompt': 'Knock',
            },
          ],
          'endings': [
            {
              'id': 'truth',
              'name': 'Truth',
              'when': [
                {'key': 'risk', 'op': '>=', 'value': 2},
              ],
            },
          ],
        },
        [],
        null,
      );
      expect(
        () => run.conclude({'ending': 'truth'}, 'a'),
        throwsFormatException,
      );
      expect(
        () => run.conclude({'ending': 'fake'}, 'a'),
        throwsFormatException,
      );
      final first = run.conclude({}, 'a');
      expect(first.minutes, 1446);
      expect(first.values['risk'], 1);
      expect(first.data['notices'], ['Knock']);
      final next = first.conclude({}, 'b');
      expect(next.values['risk'], 1);
      expect(next.data['notices'], isEmpty);
      final end = next.advance(1440).conclude({'ending': 'truth'}, 'c');
      expect(end.closed, true);
      expect(end.ending['id'], 'truth');
      expect(run.ending, isEmpty);
      final custom = RpRun.start(
        {'allowNewEnding': true},
        [],
        null,
      ).conclude({'ending': 'My way'}, 'd');
      expect(custom.ending['custom'], true);
      expect(custom.ending.containsKey('id'), false);
    },
  );
  group('clock consistency', () {
    RpRun start() => RpRun.start(
      {
        'start': 1430,
        'clock': 'action',
        'schedule': [
          {
            'id': 'leave',
            'at': 1435,
            'actor': 'Ada',
            'location': 'station',
            'prompt': 'left',
          },
          {
            'id': 'arrive',
            'at': 5,
            'actor': 'Ada',
            'location': 'harbor',
            'prompt': 'arrived',
          },
        ],
      },
      [],
      null,
    );
    test('one interval across midnight vs split steps', () {
      final once = start().advance(20, tick: false);
      final split = start().advance(10, tick: false).advance(10, tick: false);
      expect(once.minutes, split.minutes);
      expect(split.data['locations']['Ada'], 'harbor');
      expect(once.data['locations'], split.data['locations']);
      expect(once.data['notices'], ['left', 'arrived']);
      expect(once.data['notices'], split.data['notices']);
      expect(once.advance(0).data['notices'], isEmpty);
    });
  });
  test('off-stage schedules honor time, location, witnesses and cooldown', () {
    final run = RpRun.start(
      {
        'clock': 'action',
        'start': 487,
        'states': [
          {'id': 'trust', 'type': 'number', 'value': 0},
        ],
        'schedule': [
          {
            'id': 'leave',
            'at': 500,
            'actor': 'Kay',
            'location': 'dock',
            'who': ['Kay'],
            'prompt': 'Secret departure',
            'add': {'trust': 1},
          },
        ],
        'events': [
          {
            'id': 'delay',
            'at': 500,
            'delay': 4,
            'prompt': 'Door closed',
            'repeat': true,
            'cooldown': 20,
          },
        ],
      },
      [],
      null,
    );
    final after = run.advance(14);
    expect(after.values['trust'], 1);
    expect(after.data['locations']['Kay'], 'dock');
    expect(after.data['notices'].single, contains('knownBy'));
    final next = after.advance(3);
    expect(next.data['notices'], ['Door closed']);
    expect(next.advance(15).data['notices'], isEmpty);
    expect(next.advance(1440).values['trust'], 2);
  });
  test(
    'private entries stay private, old beliefs and source survive subjective forgetting',
    () {
      final r = const RpRun().remember([
        {
          'id': 'fact',
          'kind': 'mistake',
          'text': 'I saw the gardener',
          'who': ['Lin'],
          'feeling': 'worry',
          'tags': ['door'],
        },
        {
          'id': 'plan',
          'text': 'visit',
          'public': true,
          'who': ['Bo'],
        },
      ], 'source:0');
      expect(r.publicMemories.single['id'], 'plan');
      expect(r.forNpc('Lin').single['recall'], 'clear');
      final later = r.advance(144000);
      expect(later.forNpc('Lin').single['recall'], 'forgotten');
      expect(later.forNpc('Lin').single['feeling'], 'worry');
      expect(later.forNpc('Lin').single.containsKey('text'), false);
      expect(later.memories.first['text'], 'I saw the gardener');
      final fixed = later.remember([
        {'id': 'fact', 'text': 'It was the guard'},
      ], 'source2');
      expect(fixed.memories.first['past'], true);
      expect(fixed.recall('door').toString(), isNot(contains('gardener')));
      expect(r.memories.first['past'], isNull);
    },
  );
  test(
    'only active opening, private director guidance and authored state reach the preview',
    () {
      final p = RpProject(title: 'House')
        ..player = 'Alice'
        ..notes = 'private draft'
        ..guidance = 'hidden solution';
      p.openings.first.lines.first.text = 'Rain';
      p.openings.add(
        RpOpening(lines: [RpBeat(text: 'Snow')])
          ..options.addAll({
            'requires': ['ending:sun'],
            'overrides': {'player': 'Bob'},
          }),
      );
      expect(p.unlocked(1, {}), false);
      expect(p.unlocked(1, {'ending:sun'}), true);
      final active = p.resolveOpening(1);
      expect(active.player, 'Bob');
      expect(p.player, 'Alice');
      final gm = rpPreview(p, 1, 'enter', {}, 'gm').values.join('\n');
      expect(gm, contains('Snow'));
      expect(gm, isNot(contains('Rain')));
      expect(gm, isNot(contains('private draft')));
      expect(gm, contains('hidden solution'));
      final player = rpPreview(p, 1, 'enter', {}, 'player').values.join('\n');
      expect(player, isNot(contains('hidden solution')));
      expect(player, contains('Snow'));
      expect(RpProject.decode(p.encode()).openings.last.options['requires'], [
        'ending:sun',
      ]);
    },
  );
  test(
    'inheritance preserves chosen identity, checks source and only brings specified facts',
    () {
      final doc = RpProject(title: 'Loop')..player = 'A';
      doc.openings.first.lines.first.text = 'Begin';
      doc.rules.addAll({
        'states': [
          {'id': 'life', 'type': 'number', 'value': 0},
          {'id': 'code', 'type': 'number', 'value': 0},
        ],
        'endings': [
          {'id': 'end', 'name': 'End'},
        ],
      });
      final play = buildRpSession(
        doc,
        0,
        (work: 'rp_loop', edition: 3),
        'save',
        'stub',
        'text',
      );
      final from = play.story.copyWith(
        rp: play.story.rp.conclude({
          'set': {'life': 8, 'code': 99},
          'memory': [
            {'id': 'letter', 'text': 'Remember snow'},
            {'id': 'secret', 'text': 'secret'},
          ],
        }, 's:0'),
      );
      final opt = doc.openings.first.options;
      opt.addAll({
        'carry': ['life', 'memory:letter'],
        'overrides': {'player': 'B'},
        'endings': [],
      });
      doc.inheritFrom(0, from, work: 'rp_loop');
      expect(opt['initial'], isNull);
      doc.rules['inherit'] = true;
      expect(
        () => doc.inheritFrom(0, from, work: 'rp_other'),
        throwsFormatException,
      );
      doc.inheritFrom(0, from, work: 'rp_loop');
      final view = doc.resolveOpening(0);
      expect(view.player, 'B');
      expect(view.guidance, contains('Remember snow'));
      expect(view.guidance, isNot(contains('secret')));
      expect(view.rules['endings'], isEmpty);
      final story = buildRpSession(
        view,
        0,
        (work: 'rp_loop', edition: 4),
        'new',
        'stub',
        'text',
      ).story;
      expect(story.rp.values, {'life': 8, 'code': 0});
      expect(story.rp.data['source']['edition'], 3);
      expect(
        story.rp.data['source']['edge'],
        TextWorldline.key(from.blocks.last),
      );
    },
  );
  test(
    'bad rule shapes never turn a gated outcome into an unrestricted one',
    () {
      final doc = RpProject(title: 'Test');
      doc.rules['endings'] = [
        {'id': 'skip', 'name': 'Skip', 'when': 'malformed'},
      ];
      expect(() => RpProject.decode(doc.encode()), throwsFormatException);
      expect(const RpRun().allows({'when': 'malformed'}), false);
      final rules = {
        'states': [
          {
            'id': 'n',
            'type': 'number',
            'value': 1,
            'gmVisible': false,
            'owner': 'both',
          },
        ],
        'actions': [
          {'id': 'wait', 'minutes': 10},
        ],
      };
      final r = RpRun.start(rules, [], null);
      expect(() => r.patch({'n': 2}), throwsFormatException);
      expect(r.act('wait', expected: 0).minutes, 0);
      expect(
        RpRun.start(
          {...rules, 'clock': 'action'},
          [],
          null,
        ).act('wait', expected: 0).minutes,
        10,
      );
    },
  );
  test(
    'a long save shares memory pages and restores exactly the chosen branch prefix',
    () {
      final doc = RpProject(title: 'Long');
      doc.openings.first.lines.first.text = 'Start';
      var story = buildRpSession(
        doc,
        0,
        (work: 'rp_long', edition: 3),
        'save',
        'stub',
        'text',
      ).story;
      var rawLength = 0;
      for (var i = 1; i <= 120; i++) {
        final b = TextStoryBlock(
          id: 'b$i',
          source: TextBlockSource.ai,
          branches: ['scene $i'],
          branchPiEntryIds: ['entry$i'],
          createdAt: story.createdAt,
        );
        final run = story.rp.conclude({
          'memory': [
            {
              'text': 'fact #$i ${'x' * 250}',
              'public': i.isEven,
              'who': ['Kat'],
            },
          ],
        }, TextWorldline.key(b));
        rawLength += jsonEncode(run.data).length;
        story = story.copyWith(blocks: [...story.blocks, b], rp: run);
        story = story.copyWith(timeline: story.timeline.capture(story, []));
      }
      final saved = jsonEncode(story.timeline.toJson());
      final timeline = TextWorldline.fromJson(jsonDecode(saved) as RpMap);
      expect(saved.length, lessThan(rawLength ~/ 3));
      final earlier = timeline.restore(story, story.blocks[27])!.story;
      expect(earlier.rp.memories, hasLength(27));
      expect(earlier.rp.chapters(), hasLength(3));
      expect(
        earlier.rp.chapters(publicOnly: true).toString(),
        isNot(contains('fact #1 ')),
      );
      expect(earlier.rp.gmContext('Kat'), isNot(contains('fact #28 ')));
      expect(earlier.rpSearch('scene 28'), isEmpty);
      expect(story.rp.memories.length, 120);
      print(
        '120 turns: checkpoint pool ${saved.length}, raw snapshots $rawLength',
      );
    },
  );
  test(
    'cue timing persists and invalid slot and missing anchor are reported',
    () {
      final doc = RpProject(title: 'Hall');
      final b = doc.openings.first.lines.first
        ..text = 'One two'
        ..extra.add({'wait': '500', 'anchor': 'two'});
      expect(
        RpProject.decode(doc.encode()).script(),
        'One <pause ms="500"/>two',
      );
      b.text = 'Changed';
      b['slot'] = 'farLeft';
      final issues = rpDiagnostics(doc);
      expect(issues.any((e) => e['path'].toString().endsWith('/slot')), true);
      expect(issues.any((e) => e['path'].toString().endsWith('/anchor')), true);
      expect(
        (rpManual(null)['slots'] as List),
        TextStageSlot.values.map((e) => e.name),
      );
    },
  );
  test(
    'read all chapters, apply examples through the actual edit and check path and reopen history',
    () async {
      final dir = await Directory.systemTemp.createTemp('rp-next-');
      var library = WorkLibraryService(dir);
      addTearDown(() async {
        library.close();
        await dir.delete(recursive: true);
      });
      final p = RpProject(title: 'Story');
      p.openings.single.lines.first.text = 'Start here';
      var rev = library.saveRpDraft(p, 0)!;
      final d = RpDesigner(
        library,
        p.id,
        RpWorkshopBuffer(),
        preview: rpPreview,
      );
      for (final chapter in rpManual(null)['chapters'] as List) {
        expect(rpManual(chapter as String)['chapter'], isNotEmpty);
      }
      for (final n in rpExamples(null)['examples'] as List) {
        final spec = rpExamples(n as String);
        final output = Platform.environment['UIUX_FRONTEND_CAPTURE_DIR'];
        if (output != null) {
          final scene = rpRows(spec['panels']).last;
          final html = SceneHtmlSanitizer.buildSandboxedSceneDocument(
            html: scene['html'] as String,
            initialState: rpMap(scene['sceneState']),
            cssVars: {},
            dark: true,
            generating: false,
            paused: false,
          );
          File('$output/$n.html').writeAsStringSync(html);
        }
        final fields = {
          ...spec,
          'deck': spec['deck'] ?? {'tabs': []},
          'lore': spec['lore'] ?? [],
        };
        final r = await d.execute('rp_edit', {
          'revision': rev,
          'reason': n,
          'task': 'task',
          'ops': [
            for (final k in ['rules', 'panels', 'deck', 'lore'])
              {'path': '/$k', 'value': fields[k]},
          ],
        }, NaiAgentCancellation());
        rev = (r['details'] as RpMap)['revision'] as int;
        final check = await d.execute('rp_check', {}, NaiAgentCancellation());
        expect(
          check['details']['readyToPublish'],
          true,
          reason: jsonEncode(check['details']),
        );
        expect(
          jsonEncode(
            (await d.execute('rp_read', {
              'section': 'preview',
            }, NaiAgentCancellation()))['details'],
          ),
          contains('level'),
        );
      }
      library.close();
      library = WorkLibraryService(dir);
      expect(library.rpHistory(p.id).first.reason, 'space');
      expect(library.rpPast(p.id, 1)!.panels, isEmpty);
      final reopened = RpDesigner(library, p.id, RpWorkshopBuffer());
      await reopened.execute('rp_undo', {
        'revision': rev,
      }, NaiAgentCancellation());
      expect(library.rpDraft(p.id)!.project.panels.first.title, 'Day');
      expect(library.saveRpDraft(p, 1), isNull);
      final group = RpDesigner(library, p.id, RpWorkshopBuffer());
      for (final name in ['X', 'Y']) {
        final v = library.rpDraft(p.id)!.revision;
        await group.execute('rp_edit', {
          'revision': v,
          'reason': name,
          'task': 'rename',
          'ops': [
            {'path': '/title', 'value': name},
          ],
        }, NaiAgentCancellation());
      }
      final latest = library.rpDraft(p.id)!.revision;
      expect(library.rpDraft(p.id)!.project.title, 'Y');
      await expectLater(
        group.execute('rp_undo', {
          'revision': latest,
          'task': 'other',
        }, NaiAgentCancellation()),
        throwsA(isA<NaiAgentToolError>()),
      );
      await group.execute('rp_undo', {
        'revision': latest,
        'task': 'rename',
      }, NaiAgentCancellation());
      expect(library.rpDraft(p.id)!.project.title, 'Story');
      library.rememberRp('rp_trial_a', 'ending', 'truth', 's', 'x');
      expect(library.rpAwards('rp_trial_a'), isEmpty);
      library.rememberRp('rp_a', 'ending', 'truth', 's', 'x');
      expect(library.rpAwards('rp_a'), {'ending:truth'});
    },
  );
}
