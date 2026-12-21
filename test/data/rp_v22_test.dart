import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/rp_designer.dart';
import 'package:nai_launcher/data/services/rp_simulation.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/presentation/wiring/rp_preview.dart';
import '../../tool/rp_station_fixture.dart';

void main() {
  test(
    'history preserves revisions but the player journal shows only current public entries',
    () {
      final p = stationFixture();
      final r = simulateRp(p, {
        'inspect': 'memory',
        'steps': [
          for (final visible in [true, true, false])
            {
              'kind': 'turn',
              'reply': {
                'memory': [
                  {
                    'id': 'clue',
                    'text': visible ? 'public' : 'now private',
                    'public': visible,
                  },
                ],
              },
            },
        ],
      });
      expect(r['memory']['history'], hasLength(3));
      expect(r['memory']['journal'], isEmpty);
    },
  );
  RpProject project() {
    final d = stationFixture();
    final entry = RpOpening()
      ..options.addAll({
        'requires': ['ending:depart'],
        'locked': 'hint',
        'hint': 'midnight',
        'carry': ['keys', 'memory:rumor'],
      });
    entry.lines.first.text = 'Next day.';
    d.openings.add(entry);
    return d;
  }

  const unlock = {'kind': 'item', 'id': 'key'};
  const end = {
    'kind': 'turn',
    'reply': {'ending': 'depart'},
  };
  const next = {'kind': 'newGame', 'opening': 1, 'inherit': true};
  const events = {
    'kind': 'turn',
    'reply': {
      'memory': [
        {
          'id': 'rumor',
          'kind': 'rumor',
          'text': 'Rumor-A',
          'who': ['Aria'],
          'tags': ['gate'],
        },
        {
          'id': 'hidden',
          'kind': 'secret',
          'text': 'Hidden-B',
          'who': ['Bo'],
        },
        {'id': 'public', 'text': 'Ticket-C', 'public': true},
      ],
    },
  };
  test('locked openings report only unmet requirements', () {
    final d = project();
    String reason(List<String> progress) {
      final result = simulateRp(d, {
        'progress': progress,
        'steps': [next],
      });
      return result['steps'].single['reason'] as String;
    }

    expect(reason([]), 'opening[1] locked. Missing [ending:depart].');
    d.openings[1].options['count'] = 2;
    expect(
      reason([]),
      'opening[1] locked. Missing [ending:depart]. 2 more endings required.',
    );
    expect(
      reason(['ending:depart']),
      'opening[1] locked. 1 more ending required.',
    );
  });

  test('opening locks, seeded collection, author preview, count and reset', () {
    final d = project();
    final first = simulateRp(d, {'opening': 1});
    expect(first['access']['unlocked'], false);
    expect(first['access']['missing'], ['ending:depart']);
    expect(
      () => simulateRp(d, {'opening': 1, 'respectLocks': true}),
      throwsFormatException,
    );
    final b = simulateRp(d, {
      'steps': [
        next,
        unlock,
        end,
        next,
        {'kind': 'reset'},
      ],
    });
    expect(rpRows(b['steps']).map((v) => v['accepted']), [
      false,
      true,
      true,
      true,
      true,
    ]);
    expect(b['opening'], 0);
    expect(b['progress'], ['opening:${d.openings.first.id}']);
    expect(
      simulateRp(d, {
        'opening': 1,
        'progress': ['ending:depart'],
        'respectLocks': true,
      })['access']['unlocked'],
      true,
    );
    d.openings[1].options['count'] = 2;
    expect(
      simulateRp(d, {
        'opening': 1,
        'progress': ['ending:depart'],
      })['access']['missingEndings'],
      1,
    );
    expect(
      () => simulateRp(d, {
        'progress': ['ending:fake'],
      }),
      throwsFormatException,
    );
  });
  test(
    'fresh playthrough requires both author whitelist and explicit selection',
    () {
      for (final enabled in [true, false]) {
        for (final choose in [true, false]) {
          final d = project();
          d.rules['inherit'] = enabled;
          final original = d.encode();
          final r = runRpSimulation(d, {
            'steps': [
              events,
              unlock,
              end,
              {...next, 'inherit': choose},
            ],
            'inspect': 'all',
          }, gm: rpNextGm);
          expect(r.opening, 1);
          expect(r.report['access']['opening'], 1);
          expect(r.report['access']['requires'], ['ending:depart']);
          expect(r.report['initial']['keys'], enabled && choose ? 0 : 1);
          expect(
            r.report['progress'],
            containsAll(['ending:depart', 'award:ticket']),
          );
          expect(r.session.story.rp.values['keys'], enabled && choose ? 0 : 1);
          expect(
            r.session.story.rpGuidance.contains('Rumor-A'),
            enabled && choose,
          );
          expect(r.session.story.rpGuidance, isNot(contains('Hidden-B')));
          expect(r.report['memory']['history'], isEmpty);
          expect(jsonEncode(r.report['gm']), isNot(contains('Hidden-B')));
          expect(d.encode(), original);
        }
      }
    },
  );
  test(
    'long simulations, private memory revision, natural forgetting, full next GM input and reset',
    () {
      final d = project()..notes = 'NEVER-IN-PAYLOAD';
      d.rules['retention'] = {'Bo': .1};
      final steps = [
        events,
        {
          'kind': 'turn',
          'reply': {
            'memory': [
              {
                'id': 'rumor',
                'text': 'New record',
                'who': ['Aria'],
                'pin': true,
              },
            ],
          },
        },
        for (int i = 0; i < 90; i++) {'kind': 'turn'},
      ];
      final r = simulateRp(d, {
        'steps': steps,
        'inspect': 'all',
        'input': 'Aria gate',
      }, gm: rpNextGm);
      expect(r['steps'], hasLength(92));
      final mem = r['memory'];
      expect(mem['history'], hasLength(4));
      expect(mem['history'][0]['past'], true);
      expect(mem['history'][1]['text'], 'Hidden-B');
      expect(mem['journal'].single['text'], 'Ticket-C');
      expect(mem['npc']['Bo'].single['recall'], 'forgotten');
      expect(mem['npc']['Bo'].single.containsKey('text'), false);
      expect(mem['npc']['Aria'].single['text'], 'New record');
      expect(r['gm']['payload'], contains('New record'));
      expect(jsonEncode(r['gm']), isNot(contains(d.notes)));
      final reset = simulateRp(d, {
        'steps': [
          events,
          {'kind': 'reset'},
        ],
        'inspect': 'memory',
      });
      expect(reset['memory']['history'], isEmpty);
    },
  );
  test(
    'unknown scene fields stay local or reject atomically; clock modes explain ignored GM times',
    () {
      final d = project();
      const scene = {
        'kind': 'scene',
        'id': 'gate',
        'patch': {'localX': 1},
      };
      const tick = {
        'kind': 'turn',
        'reply': {'minutes': 20},
      };
      final r = simulateRp(d, {
        'steps': [scene, tick],
      });
      expect(r['steps'][0]['localFields'], ['localX']);
      expect(r['scenes']['gate']['localX'], 1);
      expect(r['values'], isNot(contains('localX')));
      expect(r['steps'][1]['ignoredMinutes'], true);
      expect(r['steps'][1]['minutes'], 0);
      d.rules['clock'] = 'gm';
      final strict = simulateRp(d, {
        'strictFields': true,
        'steps': [scene, tick],
      });
      expect(strict['steps'][0]['accepted'], false);
      expect(strict['scenes']['gate'], isNot(contains('localX')));
      expect(strict['steps'][1]['minutes'], 20);
    },
  );
  test(
    'tags normalize and actual tool errors name the offending field',
    () async {
      final d = project();
      d.openings[1].options['tags'] = [' harbor ', 'rain'];
      final p = RpProject.decode(d.encode());
      expect(p.openings[1].options['tags'], 'harbor · rain');
      d.openings[1].options['tags'] = ['a', true];
      expect(() => RpProject.decode(d.encode()), throwsFormatException);
      final folder = await Directory.systemTemp.createTemp('rp-v22');
      final library = WorkLibraryService(folder);
      addTearDown(() async {
        library.close();
        await folder.delete(recursive: true);
      });
      expect(library.saveRpDraft(p, 0), 1);
      final agent = RpDesigner(
        library,
        p.id,
        RpWorkshopBuffer(),
        preview: rpPreview,
        gm: rpNextGm,
      );
      for (final (input, key) in [
        ({'section': 'simulate', 'opening': 9}, 'opening'),
        (
          {
            'section': 'simulate',
            'state': {'bad': 1},
          },
          'state.bad',
        ),
        ({'section': 'preview', 'role': 'ghost'}, 'role'),
        (
          {
            'section': 'simulate',
            'progress': ['ending:oops'],
          },
          'progress',
        ),
        ({'section': 'preview', 'opening': 1, 'respectLocks': true}, 'locked'),
      ]) {
        await expectLater(
          agent.execute('rp_read', input, NaiAgentCancellation()),
          throwsA(
            isA<NaiAgentToolError>()
                .having((e) => e.code, 'code', 'invalid_args')
                .having((e) => e.message, 'message', contains(key)),
          ),
        );
      }
      expect(library.rpDraft(p.id)!.revision, 1);
    },
  );
}
