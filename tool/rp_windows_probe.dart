import 'dart:async';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/data/services/rp_simulation.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/rp_designer.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/wiring/rp_preview.dart';
import 'rp_station_fixture.dart';
import 'dart:convert';
import 'dart:io';
import 'package:window_manager/window_manager.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:nai_launcher/core/utils/studio_sandbox.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/rp_manual.dart';
import 'package:nai_launcher/data/services/text_studio_soundscape_engine.dart';
import 'package:nai_launcher/presentation/wiring/rp_render.dart';

part 'rp_regression_probe.dart';

final root = studioSandboxRoot()!;
final report = <String, dynamic>{};
void save(String name, dynamic data) {
  report[name] = data;
  File('$root/probe.json').writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert(report),
    flush: true,
  );
}

void check(bool ok, String text) {
  if (!ok) throw StateError(text);
}

Future<void> audio() async {
  final engine = SoLoudTextSoundscapeBackend();
  check(await engine.ensureInitialized(), 'backend');
  final s = SoLoud.instance;
  s.setVisualizationEnabled(true);
  final v = <String, dynamic>{};
  Future<void> sample(String name, int ms) async {
    var peak = 0.0;
    for (var i = 0; i < ms; i += 15) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      peak = math.max(peak, s.getApproximateVolume(0));
    }
    v[name] = {
      'voices': s.getActiveVoiceCount(),
      'voiceSlots': s.getVoiceCount(),
      'peak': peak,
    };
    save('mixer', v);
  }

  await sample('base', 60);
  await engine.playBgm(
    bgm: const TextSoundBgmState(id: 'one', fadeMs: 160, vol: .12),
    sourcePath: '$root/one.wav',
    isFilePath: true,
  );
  await sample('bgm', 300);
  await engine.setAmbLayer(
    layer: const TextSoundAmbLayer(id: 'two', fadeMs: 160, vol: .12),
    sourcePath: '$root/two.wav',
    isFilePath: true,
  );
  await sample('ambient', 230);
  await engine.playBgm(
    bgm: const TextSoundBgmState(id: 'three', fadeMs: 600, vol: .12),
    sourcePath: '$root/three.wav',
    isFilePath: true,
  );
  await sample('overlap', 160);
  await sample('crossfaded', 720);
  await engine.playSfx(
    sourcePath: '$root/four.wav',
    isFilePath: true,
    volume: .12,
  );
  await sample('hit', 90);
  await engine.stopBgm(fadeMs: 160);
  await engine.stopAllAmb(fadeMs: 160);
  await sample('tail', 600);
  await sample('quiet', 180);
  await engine.dispose();
  check(
    v['bgm']['peak'] > 0 &&
        v['ambient']['voices'] > v['bgm']['voices'] &&
        v['overlap']['voices'] > v['crossfaded']['voices'] &&
        v['hit']['voices'] > v['crossfaded']['voices'] &&
        v['quiet']['peak'] < .0001,
    'mixer routing',
  );
}

Future<void> station(BuildContext context) async {
  final directory = Directory('$root/isolated-library');
  check(!directory.existsSync(), 'New sandbox required');
  final library = WorkLibraryService(directory);
  final storage = TextStudioStorageService(
    rootDirProvider: () async => Directory('$root/isolated-player'),
  );
  try {
    final doc = stationFixture();
    check(
      library.rpDrafts().isEmpty && library.saveRpDraft(doc, 0) == 1,
      'seed',
    );
    final agent = RpDesigner(
      library,
      doc.id,
      RpWorkshopBuffer(),
      preview: rpPreview,
    );
    Future<RpMap> call(String tool, RpMap args) async => rpMap(
      (await agent.execute(tool, args, NaiAgentCancellation()))['details'],
    );
    await call('rp_edit', {
      'revision': 1,
      'reason': 'Set isolated blurb',
      'ops': [
        {'path': '/description', 'value': '一把钥匙，十分钟。'},
      ],
    });
    final draft = library.rpDraft(doc.id)!;
    final checked = await call('rp_check', {});
    check(checked['readyToPublish'] == true, 'rules $checked');
    final preview = await call('rp_read', {'section': 'preview', 'role': 'gm'});
    check(jsonEncode(preview).contains('铜钥匙'), 'gm');
    final plan = await call('rp_read', {
      'section': 'simulate',
      'steps': [
        {'kind': 'item', 'id': 'key'},
        {'kind': 'item', 'id': 'key'},
        {
          'kind': 'turn',
          'reply': {'ending': 'depart'},
        },
      ],
    });
    final sim = rpMap(plan['simulation']);
    final logs = rpRows(sim['steps']);
    check(
      logs.first['minutes'] == 10 &&
          logs[1]['accepted'] == false &&
          sim['closed'] == true,
      'simulation',
    );
    check(
      library.rpDraft(doc.id)!.revision == 2 &&
          library.rpListing(doc.id) == null,
      'preview isolation',
    );
    File('$root/station.rp.json').writeAsStringSync(draft.project.encode());
    final work = await library.publishRp(draft.project, 2);
    final session = await library.prepareRp(
      library.rpEdition(work),
      storage: storage,
      origin: (work: work.id, edition: work.edition),
      model: const TextModelOption(
        modelId: 'offline',
        displayName: 'local',
        badge: '',
        subtitle: '',
        isOfficialNai: false,
      ),
    );
    final opened = session.story;
    check(library.rpAwards(work.id).isEmpty, 'preview affected awards');
    final used = opened.rp
        .act('unlock', expected: opened.rp.version)
        .project(opened);
    library.rpProgress(used);
    check(
      used.rp.minutes == 1440 &&
          used.rp.values['keys'] == 0 &&
          !used.actionDeck!.tabs.first.items.first.enabled &&
          used.boardCards.first.sceneState['count'] == 0,
      'binding',
    );
    final committed = used.rp
        .conclude({'ending': 'depart'}, 'offline:0')
        .project(used);
    library.rpProgress(committed);
    await storage.saveStories([committed], lastActiveStoryId: committed.id);
    await storage.flush();
    final reloaded = (await storage.loadAll(
      allowSeedStarterStories: false,
    )).stories.single;
    check(
      reloaded.rp.closed &&
          reloaded.rp.values['keys'] == 0 &&
          library.rpAwards(work.id).contains('ending:depart'),
      'reload',
    );
    save('stationRun', {
      'title': doc.title,
      'revision': draft.revision,
      'work': work.id,
      'edition': work.edition,
      'simulation': sim,
      'ending': reloaded.rp.ending['id'],
      'collection': library.rpAwards(work.id).toList(),
    });
    Future<RpMap> render(
      String name,
      RpProject p,
      List<RpMap> steps, {
      int w = 420,
      RpMap values = const {},
    }) async {
      if (!context.mounted) throw StateError('window');
      final data = await renderRpDraft(
        context,
        p,
        {
          'width': w,
          'height': 340,
          'panel': 'gate',
          'state': values,
          'steps': steps,
        },
        NaiAgentCancellation(),
        (a, b, c, d) => throw StateError('not stage'),
        (_) => throw StateError('no image'),
      );
      final png = data.remove('png') as String;
      File('$root/$name.png').writeAsBytesSync(base64Decode(png));
      save(name, data);
      return data;
    }

    final phases = [
      for (final phase in ['generating', 'paused', 'ready'])
        {'selector': '#check', 'phase': phase},
    ];
    final initial = await render('station', draft.project, phases);
    final finalView = await render(
      'after',
      draft.project,
      phases,
      w: 340,
      values: reloaded.rp.values,
    );
    for (final view in [initial, finalView]) {
      final rows = rpRows(view['steps']);
      check(
        view['ok'] == true &&
            view['overflow'] == false &&
            rows[0]['disabled'] == true &&
            rows[1]['disabled'] == true &&
            rows[2]['messages'] == 1 &&
            rpRows(view['messages']).length == 1,
        'lock behavior',
      );
    }
    check(
      rpRows(finalView['messages']).first['text'] == '站台灯亮了。',
      'after state',
    );
    final invalid = stationFixture();
    invalid.panels[0] = invalid.panels.first.copyWith(
      html:
          '''<img src="data:image/png;base64,AAAA"><button id="double">x</button><button id="empty">y</button><button id="denied">z</button>
<script>
const h=window.storyHost;
document.querySelector('#double').onclick=()=>{h.sendAction("duplicate");h.sendAction("duplicate")};
document.querySelector('#denied').onclick=()=>h.setState({count:0});
Promise.reject(Error("test rejection"));throw Error("test error");
</script>''',
    );
    final bad = await render('faults', invalid, [
      {'selector': '#double'},
      {'selector': '#empty'},
      {'selector': '#denied'},
      {'selector': '#missing'},
    ]);
    final kinds = rpRows(bad['diagnostics']).map((e) => e['kind']).toSet();
    check(
      bad['ok'] == false &&
          bad['state']['count'] == 1 &&
          kinds.containsAll([
            'script',
            'promise',
            'duplicate',
            'noResponse',
            'resource',
            'missing',
            'rejected',
          ]),
      'negative control $kinds',
    );
  } finally {
    library.close();
  }
}

Future<void> probe(BuildContext context) async {
  final mode = Platform.environment['RP_PROBE_CASE'] ?? 'all';
  if (mode != 'web' && mode != 'base') {
    try {
      await audio();
      save('audio', true);
    } catch (e, st) {
      save('audioError', '$e $st');
    }
  }
  if (mode == 'all' || mode == 'web') {
    if (context.mounted) {
      try {
        await station(context);
      } catch (e, st) {
        save('stationError', '$e $st');
      }
    }
    if (context.mounted && File('$root/ferry.rp.json').existsSync()) {
      try {
        await ferry(context);
      } catch (e, st) {
        save('ferryError', '$e $st');
      }
    }
    for (final n in rpExamples(null)['examples'] as List) {
      if (!context.mounted) throw StateError('window');
      try {
        final sample = rpExamples(n as String);
        final p = RpProject(title: n);
        p.openings[0].lines[0].text = 'Intro';
        p.rules.addAll(rpMap(sample['rules']));
        p.panels.addAll(
          rpRows(sample['panels']).map(TextStoryBoardCard.fromJson),
        );
        if (sample.containsKey('deck')) {
          p.deck = TextActionDeck.fromJson(rpMap(sample['deck']));
        }
        final data = await renderRpDraft(
          context,
          p,
          {
            'width': 420,
            'height': 320,
            'panel': 'instrument',
            'steps': sample['steps'],
          },
          NaiAgentCancellation(),
          (a, b, c, d) => throw StateError('not a stage'),
          (_) => throw StateError('no image'),
        );
        final png = data.remove('png');
        if (png is String) {
          File('$root/$n.png').writeAsBytesSync(base64Decode(png));
        }
        save(n, data);
        check(
          png is String &&
              png.length > 600 &&
              data['ok'] == true &&
              data['overflow'] == false &&
              data['viewport']['w'] == 420 &&
              data['viewport']['h'] == 320 &&
              rpRows(data['steps']).length == rpRows(sample['steps']).length &&
              rpRows(data['messages']).isNotEmpty,
          '$n report',
        );
        if (n == 'horror') check(data['state']['level'] == 24, 'slider');
        if (n == 'lock') {
          check(data['messages'].last['text'] == 'Correct code', 'lock');
        }
        if (n == 'phone') {
          check(data['messages'].last['text'] == 'Who is there?', 'phone');
        }
      } catch (e, st) {
        save('${n}Error', '$e $st');
        break;
      }
    }
  }
  final good = report.keys.where((k) => k.endsWith('Error')).isEmpty;
  save('passed', good);
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await windowManager.close();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initializeSandboxStorage(root: root);
  await windowManager.ensureInitialized();
  var started = false;
  runApp(
    MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData.dark(),
      home: Builder(
        builder: (ctx) {
          if (!started) {
            started = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => probe(ctx));
          }
          return const Scaffold(
            body: Center(child: Text('RP · Windows sandbox')),
          );
        },
      ),
    ),
  );
}
