import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/rp_manual.dart';
import 'package:nai_launcher/data/services/rp_designer.dart';
import 'package:nai_launcher/data/services/rp_simulation.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import '../../tool/rp_station_fixture.dart';

void main() {
  RpProject base() =>
      RpProject(title: 'Empty station')
        ..openings.first.lines.first.text = 'Rain.';
  RpProject conditions(List<RpMap> rows, {bool any = false}) {
    final doc = base();
    doc.rules['states'] = [
      {'id': 'trust', 'type': 'number', 'value': 2, 'min': 0, 'max': 100},
      {'id': 'key', 'type': 'item', 'value': 1, 'max': 5},
      {'id': 'rain', 'type': 'bool', 'value': true},
      {
        'id': 'sky',
        'type': 'enum',
        'value': 'A',
        'options': ['A', 'B'],
      },
    ];
    doc.rules['endings'] = [
      {'id': 'home', 'when': rows, 'any': any},
    ];
    return doc;
  }

  RpMap c(String k, String op, dynamic x) => {'key': k, 'op': op, 'value': x};
  List<RpMap> errors(RpProject doc) =>
      rpDiagnostics(doc).where((d) => d['severity'] == 'error').toList();

  test(
    'a viable OR survives the designer and actual publish gates; dead AND is blocked',
    () async {
      final dir = await Directory.systemTemp.createTemp('rp-v21-or-');
      final library = WorkLibraryService(dir);
      addTearDown(() async {
        library.close();
        await dir.delete(recursive: true);
      });
      final doc = conditions([
        c('trust', '>', 100),
        c('key', '==', 1),
      ], any: true);
      expect(errors(doc), isEmpty);
      expect(
        rpDiagnostics(doc).any(
          (e) => e['severity'] == 'warning' && e['path'].endsWith('/when/0'),
        ),
        true,
      );
      expect(library.saveRpDraft(doc, 0), 1);
      final designer = RpDesigner(library, doc.id, RpWorkshopBuffer());
      Future<dynamic> check() async => (await designer.execute(
        'rp_check',
        {},
        NaiAgentCancellation(),
      ))['details'];
      expect((await check())['readyToPublish'], true);
      expect((await library.publishRp(doc, 1)).edition, 1);
      expect(
        simulateRp(doc, {
          'steps': [
            {
              'kind': 'turn',
              'reply': {'ending': 'home'},
            },
          ],
        })['closed'],
        true,
      );
      doc.rules['endings'][0]['any'] = false;
      expect(library.saveRpDraft(doc, 1), 2);
      expect((await check())['readyToPublish'], false);
      await expectLater(library.publishRp(doc, 2), throwsFormatException);
      expect(library.rpListing(doc.id)!.edition, 1);
    },
  );
  test(
    'bounds, enum, integer gaps, time, booleans, unreachable alternative sets and same-key constraints',
    () {
      for (final row in [
        [c('trust', '>', 40), c('trust', '<=', 40)],
        [c('key', '>', 2), c('key', '<', 3)],
        [c('key', '==', 2.5)],
        [c('sky', '!=', 'B'), c('sky', '!=', 'A')],
        [c('rain', '==', 0)],
        [c('@time', '>=', 1440)],
        [c('@day', '==', 0)],
        [c('trust', '>=', 101)],
        [c('trust', '==', 42), c('trust', '!=', 42)],
        [c('unbound', '==', 1)],
      ]) {
        expect(errors(conditions(row)), isNotEmpty, reason: jsonEncode(row));
      }
      expect(
        errors(
          conditions([c('trust', '>', 100), c('rain', '==', 0)], any: true),
        ),
        isNotEmpty,
      );
      expect(
        errors(conditions([c('trust', '>', 2), c('trust', '<', 3)])),
        isEmpty,
      );
      expect(errors(conditions([c('trust', '>=', 100)])), isEmpty);
      expect(
        errors(conditions([c('key', '>=', 5), c('key', '<=', 5)])),
        isEmpty,
      );
      expect(errors(base()), isEmpty);
    },
  );
  test(
    'automatic key and explicit binding differ, GM writes need no panel and private constants are flagged cautiously',
    () {
      final doc = stationFixture();
      final before = doc.encode();
      final state = simulateRp(doc, {
        'steps': [
          {
            'kind': 'turn',
            'reply': {
              'set': {'keys': 0},
            },
          },
        ],
      });
      expect(state['values']['keys'], 0);
      expect(doc.encode(), before);
      expect(state['bindings']['deck/key'], 'keys');
      doc.rules['events'] = [
        {
          'id': 'orphan',
          'when': [c('deck/key', '==', 0)],
        },
      ];
      expect(
        errors(
          doc,
        ).any((e) => e['message'].toString().contains('Use bound state keys')),
        true,
      );
      doc.rules['events'] = [
        {
          'id': 'orphan',
          'when': [c('keys', '>', 1)],
        },
      ];
      expect(errors(doc).any((e) => e['path'].contains('/events/')), true);
      final plain = base();
      plain.rules['states'] = [
        {'id': 'mood', 'type': 'text', 'value': 'good', 'owner': 'gm'},
        {
          'id': 'lost',
          'type': 'text',
          'value': '',
          'private': true,
          'owner': 'component',
        },
      ];
      final diag = rpDiagnostics(plain);
      expect(diag.where((d) => d['severity'] == 'error'), isEmpty);
      expect(
        diag.any(
          (d) => d['severity'] == 'warning' && d['path'].endsWith('states/0'),
        ),
        false,
      );
      expect(
        diag.any(
          (d) => d['severity'] == 'warning' && d['path'].endsWith('states/1'),
        ),
        true,
      );
      expect(
        diag.any((d) => d['message'].toString().contains('objective')),
        false,
      );
      expect(
        simulateRp(plain, {
          'steps': [
            {
              'kind': 'turn',
              'reply': {
                'set': {'mood': 'sad'},
              },
            },
          ],
        })['values']['mood'],
        'sad',
      );
    },
  );
  test(
    'successful item, failed replay, achieved vs eligible, prior state and seed isolation',
    () {
      final doc = stationFixture(), before = stationFixture();
      final original = doc.encode();
      final result = simulateRp(doc, {
        'steps': [
          {
            'kind': 'scene',
            'id': 'gate',
            'patch': {'count': 0},
          },
          {'kind': 'item', 'id': 'key', 'generating': true},
          {'kind': 'item', 'id': 'key'},
          {'kind': 'action', 'id': 'unlock', 'version': 0},
          {'kind': 'item', 'id': 'key'},
          {
            'kind': 'turn',
            'reply': {
              'set': {'keys': 5},
            },
          },
          {
            'kind': 'turn',
            'reply': {'ending': 'depart'},
          },
          {'kind': 'turn'},
        ],
      });
      final trace = rpRows(result['steps']);
      expect(trace.map((e) => e['accepted']), [
        false,
        false,
        true,
        false,
        false,
        false,
        true,
        false,
      ]);
      expect(trace[2]['events'].single['id'], 'call');
      expect(trace[2]['awards'], ['午夜车票']);
      expect(trace[2]['goals'].single['status'], 'completed');
      expect(trace[2]['endings'].single['eligible'], true);
      expect(trace[2]['endings'].single['reached'], false);
      expect(trace[2]['minutes'], 10);
      expect(trace[5]['nextVersion'], trace[2]['nextVersion']);
      expect(trace[6]['endings'].single['reached'], true);
      expect(result['values']['keys'], 0);
      expect(result['scenes']['gate']['count'], 0);
      expect(result['items'].single['enabled'], false);
      expect(doc.encode(), original);
      final fresh = simulateRp(doc, {
        'steps': [
          {'kind': 'item', 'id': 'key'},
          {'kind': 'reset'},
        ],
      });
      expect(fresh['values']['keys'], 1);
      expect(fresh['awards'], isEmpty);
      expect(
        simulateRp(doc, {
          'state': {'keys': 0},
          'steps': [
            {'kind': 'item', 'id': 'key'},
          ],
        })['steps'].single['accepted'],
        false,
      );
      before.rules['actions'][0]['narrate'] = true;
      final pending = simulateRp(before, {
        'steps': [
          {'kind': 'item', 'id': 'key'},
        ],
      });
      expect(pending['steps'].single['pendingGM'], true);
      expect(pending['values']['keys'], 1);
    },
  );
  test(
    'component lint understands aliases and separates suggestions from publication errors',
    () {
      final doc = stationFixture();
      doc.panels[0] = doc.panels.first.copyWith(
        html:
            '<script>const host = window.storyHost; host.unknown();window.storyHost.typo();host.setState({count:0});</script>',
      );
      final text = jsonEncode(rpDiagnostics(doc));
      expect(text, contains('storyHost.unknown'));
      expect(text, contains('storyHost.typo'));
      expect(text, contains('onPause'));
      expect(text, contains('onGenerating'));
      expect(errors(doc), isEmpty);
      final manual = rpManual('state');
      expect(manual['version'], '2.2');
      expect(manual['cueFields']['transition'], ['fade', 'black']);
      expect(RpRun.valid(rpMap(manual['enumExample']), 'clear'), true);
      expect(RpRun.valid(rpMap(manual['enumExample']), 'fog'), false);
      expect(rpManual('html')['hostMembers'], contains('onPause'));
      expect(rpManual(null)['quickstart'], isNotEmpty);
    },
  );
}
