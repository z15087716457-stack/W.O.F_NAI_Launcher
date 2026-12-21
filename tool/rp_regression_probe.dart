part of 'rp_windows_probe.dart';

/// Optional local regression input. Only use a separate sandbox copy.
Future<void> ferry(BuildContext context) async {
  final file = File('$root/ferry.rp.json');
  final original = file.readAsStringSync();
  final project = RpProject.decode(original);
  final dir = Directory('$root/ferry-library');
  check(!dir.existsSync(), 'fresh ferry library');
  final library = WorkLibraryService(dir);
  final storage = TextStudioStorageService(
    rootDirProvider: () async => Directory('$root/ferry-player'),
  );
  final errors = <String>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (d) {
    errors.add(d.exceptionAsString());
    previous?.call(d);
  };
  try {
    final rev = library.saveRpDraft(project, 0)!;
    final d = library.rpDraft(project.id)!.project;
    final agent = RpDesigner(
      library,
      d.id,
      RpWorkshopBuffer(),
      preview: rpPreview,
      gm: rpNextGm,
    );
    Future<RpMap> read(RpMap args) async => rpMap(
      (await agent.execute('rp_read', args, NaiAgentCancellation()))['details'],
    );
    final lint = rpMap(
      (await agent.execute('rp_check', {}, NaiAgentCancellation()))['details'],
    );
    check(lint['readyToPublish'] == true, 'check');
    for (final role in ['player', 'gm', d.actors.first.id]) {
      final p = await read({'section': 'preview', 'role': role});
      check(
        rpMap(p['preview']).isNotEmpty &&
            (d.notes.isEmpty || !jsonEncode(p).contains(d.notes)),
        'preview $role',
      );
    }
    final locked = await read({
      'section': 'preview',
      'opening': 1,
      'role': 'player',
    });
    check(locked['access']['unlocked'] == false, 'lock');
    final fill = {'kind': 'item', 'id': 'can'};
    final finish = {
      'kind': 'turn',
      'reply': {'ending': 'full'},
    };
    final route = [fill, fill, finish];
    final sim = rpMap(
      (await read({
        'section': 'simulate',
        'steps': [
          ...route,
          {'kind': 'newGame', 'opening': 1},
        ],
      }))['simulation'],
    );
    final steps = rpRows(sim['steps']);
    check(
      steps.every((s) => s['accepted'] == true) &&
          steps[0]['events'].length == 2 &&
          steps[0]['events'][0]['id'] == 'ferry_horn' &&
          steps[0]['events'][1]['id'] == 'last_call' &&
          steps[1]['time'] == 'D1 22:30' &&
          steps[2]['endings'][0]['reached'] == true &&
          sim['opening'] == 1 &&
          sim['values']['oil_lamp'] == 2,
      'cross-run',
    );
    final blocked = simulateRp(d, {
      'state': {'oil_can': 0},
      'steps': [
        fill,
        {'kind': 'newGame', 'opening': 1},
        {
          'kind': 'scene',
          'id': 'cabinet',
          'patch': {'tries': 99},
        },
        {
          'kind': 'turn',
          'reply': {
            'set': {'warmth': 6, 'cabinet_open': true},
          },
        },
      ],
    });
    check(
      rpRows(
            blocked['steps'],
          ).every((s) => s['accepted'] == false && s['minutes'] == 0) &&
          blocked['values']['warmth'] == 3,
      'negative',
    );
    check(
      simulateRp(d, {
            'state': {'oil_lamp': 0},
            'steps': [
              {'kind': 'turn'},
            ],
          })['closed'] ==
          true,
      'forced ending',
    );
    final work = await library.publishRp(d, rev);
    final prepared = await library.prepareRp(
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
    var actual = prepared.story;
    for (var j = 0; j < 2; j++) {
      actual = actual.rp
          .act('fill_lamp', expected: actual.rp.version)
          .project(actual);
      library.rpProgress(actual);
    }
    actual = actual.rp
        .conclude({'ending': 'full'}, 'offline:0')
        .project(actual);
    library.rpProgress(actual);
    await storage.saveStories([actual], lastActiveStoryId: actual.id);
    await storage.flush();
    final loaded = (await storage.loadAll(
      allowSeedStarterStories: false,
    )).stories.single;
    check(
      loaded.rp.ending['id'] == 'full' &&
          !loaded.rp.closed &&
          loaded.rp.minutes == 1350 &&
          loaded.rp.values['weather'] == 'fog' &&
          d.unlocked(1, library.rpAwards(work.id)),
      'play and reload',
    );
    Future<RpMap> capture(String name, RpProject doc, RpMap args) async {
      if (!context.mounted) throw StateError('lost window');
      final data = await renderRpDraft(
        context,
        doc,
        args,
        NaiAgentCancellation(),
        (a, b, c, d) => throw StateError('expected surface'),
        (key) => FileImage(library.rpMedia(key)),
      );
      final png = data.remove('png') as String;
      check(png.length > 600, '$name png');
      File('$root/$name.png').writeAsBytesSync(base64Decode(png));
      save(name, {
        'width': data['width'],
        'height': data['height'],
        'kind': data['panelKind'],
        'diagnostics': data['diagnostics'],
        'truncated': data['truncated'],
        'ok': data['ok'],
      });
      return data;
    }

    final reversed = RpProject.decode(d.encode());
    final i = reversed.panels.indexWhere((c) => c.id == 'cabinet');
    reversed.panels[i] = reversed.panels[i].copyWith(
      sceneState: {'tries': 0, 'opened': false},
    );
    for (final w in [360, 1024]) {
      final lock = await capture('lock-$w', reversed, {
        'width': w,
        'height': 360,
        'panel': 'cabinet',
        'steps': [
          for (final phase in ['generating', 'paused'])
            {'phase': phase, 'selector': '#try'},
          {'selector': '#pin', 'value': '0417'},
          {'selector': '#try'},
        ],
      });
      check(
        lock['ok'] == true &&
            lock['values']['lock_tries'] == 1 &&
            lock['values']['cabinet_open'] == true,
        'password $w',
      );
      for (final card in d.panels.where((c) => !c.isScene)) {
        await capture('${card.id}-$w', d, {
          'panel': card.id,
          'width': w,
          'height': 360,
          'simulate': [fill],
        });
      }
      for (final view in [
        'openings',
        'deck',
        'goals',
        'ending',
        'collection',
        'player',
      ]) {
        await capture('$view-$w', d, {
          'surface': view,
          'width': w,
          'height': 720,
          'simulate': view == 'openings' ? [] : route,
        });
      }
    }
    final repeat = RpProject.decode(d.encode());
    repeat.panels[i] = repeat.panels[i].copyWith(
      html:
          '''<button id="go">step</button><script>document.querySelector('#go').onclick=()=>{storyHost.sendAction('go')};</script>''',
    );
    final many = await capture('long', repeat, {
      'panel': 'cabinet',
      'steps': List.generate(65, (_) => {'selector': '#go'}),
    });
    check(many['ok'] == true && many['messages'].length == 65, '65 steps');
    check(
      file.readAsStringSync() == original &&
          library.rpDraft(d.id)!.revision == rev,
      'source changed',
    );
    check(errors.isEmpty, 'Flutter: ${errors.take(3)}');
    save('ferry', {
      'passed': true,
      'opening': sim['opening'],
      'edition': work.edition,
      'unlocked': true,
      'clock': loaded.rp.clock,
      'ending': loaded.rp.ending['id'],
      'sceneSteps': many['steps'].length,
      'frameworkErrors': errors.length,
    });
  } finally {
    FlutterError.onError = previous;
    library.close();
  }
}
