import 'dart:io';
import 'dart:async';
import 'dart:typed_data';
import 'package:nai_launcher/data/services/game_narration.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/orbit_style.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late WorkLibraryService library;
  late Directory root;
  late GameProject project;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('wof-plays-');
    library = WorkLibraryService(root);
    project = GameProject.blank('潮汐')
      ..notes = '私人结局'
      ..description = '一段海边的故事';
    final opening = project.addScene('灯塔')..body = '涨潮了。';
    final a = project.addScene('来信')..body = '灯塔亮起。';
    final b = project.addScene('返航')..body = '转身回到船上。';
    opening.choices
      ..add(SceneChoice(label: '登塔', target: a.id))
      ..add(SceneChoice(label: '离开', target: b.id));
    expect(library.saveDraft(project), isTrue);
  });
  tearDown(() async {
    library.close();
    await root.delete(recursive: true);
  });
  test('RC5 manual order survives new files, folder moves and reopening', () {
    final root = library.projectFiles(project);
    final a = File('${root.path}/a.md')..writeAsStringSync('keep');
    final z = File('${root.path}/z.md')..createSync();
    final dir = Directory('${root.path}/files')..createSync();
    final order = ProjectFileOrder(root);
    order.place(a, root, 'a.md', anchor: 'files');
    File('${root.path}/0.md').createSync();
    List<String> names(Directory dir) => ProjectFileOrder(root)
        .children(dir)
        .map((x) => x.uri.pathSegments.where((s) => s.isNotEmpty).last)
        .toList();
    expect(names(root), ['a.md', 'files', 'z.md', '0.md']);
    order.place(a, dir, 'a.md');
    order.place(z, dir, 'z.md', anchor: 'a.md');
    final newDir = order.place(dir, root, 'renamed') as Directory;
    expect(names(newDir), ['z.md', 'a.md']);
    final inside = File('${newDir.path}/a.md');
    expect(
      () => order.place(inside, newDir, 'z.md'),
      throwsA(isA<FileSystemException>()),
    );
    expect(
      () => order.place(newDir, newDir, 'sub'),
      throwsA(isA<FileSystemException>()),
    );
    order.place(inside, root, 'a.md', anchor: '0.md', after: true);
    expect(names(root), ['renamed', '0.md', 'a.md']);
    expect(a.readAsStringSync(), 'keep');
  });
  test(
    'RC5 recoverable removal keeps published game, saves and private files',
    () async {
      final work = library.publishGame(project);
      final stale = library.draft(project.id);
      final dir = library.projectFiles(project);
      final notes = File('${dir.path}/idea.md')..writeAsStringSync('A');
      library.requestArt(
        GameArtBrief(
          project: project.id,
          name: '潮',
          role: ArtRole.cover,
          width: 800,
          height: 1200,
        ),
      );
      project.title = 'two';
      expect(library.saveDraft(project), isTrue);
      expect(library.recycleDraft(stale), isFalse);
      expect(library.recycleDraft(project), isTrue);
      expect(library.findDraft(project.id), isNull);
      expect(library.drafts(), isEmpty);
      expect(library.recycledDrafts().single.title, 'two');
      expect(library.artBriefs(), isEmpty);
      expect(library.saveDraft(project), isFalse);
      expect(library.publishedGame(work).title, '潮汐');
      expect(library.isGameListed(project.id), isTrue);
      final again = library.restoreDraft(project.id)!;
      expect(again.revision, project.revision);
      expect(library.artBriefs().single.name, '潮');
      expect(notes.readAsStringSync(), 'A');
      expect(library.recycledDrafts(), isEmpty);
      expect(library.saveDraft(again), isTrue);
    },
  );
  test(
    'RC5 attachments seed private files once, leave manual edits intact',
    () async {
      final art = await library.storeArtwork(Uint8List.fromList([12, 13]));
      final dir = library.projectFiles(project);
      final file = File('${dir.path}/ref.md')..writeAsStringSync('new');
      project.documents.addAll([
        GameDocument('note', 'ref.md', text: 'original'),
        GameDocument('pic', 'pic.png', art: art, text: 'scene'),
      ]);
      library.projectFiles(project);
      expect(file.readAsStringSync(), 'new');
      final copy = File('${dir.path}/ref (2).md');
      expect(copy.readAsStringSync(), 'original');
      copy.renameSync('${dir.path}/moved.md');
      expect(File('${dir.path}/pic.png.md').readAsStringSync(), 'scene');
      expect(File('${dir.path}/pic.png').readAsBytesSync(), [12, 13]);
      Directory('${dir.path}/.trash').createSync();
      expect(projectChildren(library.projectFiles(project)), hasLength(4));
      expect(copy.existsSync(), isFalse);
      expect(project.encode(), isNot(contains('original')));
      expect(validProjectName('..'), isFalse);
      expect(validProjectName(r'..oo.md'), isFalse);
      expect(validProjectName('灯塔'), isTrue);
    },
  );
  test(
    'A18 plain cues round trip, scoped ones only read existing scenes and values',
    () {
      final raw = {
        'style': 'guided',
        'cues': {
          '登塔': ['远处传来一声钟响'],
        },
      };
      final plain = GameDirection.fromJson(raw);
      expect(plain.toJson()['cues'], raw['cues']);
      final point = project.addScene('值班室')..body = '地上有水。';
      project.stats.add(GameStat(id: 'water', name: '积水', initial: 2));
      void setGate(String scene, GameEffect condition) {
        project.direction = GameDirection(
          style: GameFreedom.guided,
          cues: {
            '推门': GameCue(
              ['看见积水'],
              scene: scene,
              conditions: [condition],
              witnesses: '林夜',
            ),
          },
        );
      }

      setGate('missing', const GameEffect('water', minimum: 1));
      expect(project.playable, isFalse);
      setGate(point.id, const GameEffect('missing', minimum: 1));
      expect(project.playable, isFalse);
      setGate(point.id, const GameEffect('water', minimum: 1, delta: 10));
      expect(project.playable, isFalse);
      setGate(point.id, const GameEffect('water', minimum: 1, maximum: 2));
      expect(project.playable, isTrue);
      expect(project.removeScene(point.id), isFalse);
      final restored = GameProject.decode(project.encode());
      final cue = restored.direction!.cues['推门']!;
      final run = GameSession.preview(restored, startAt: point.id);
      expect(cue.applies(run.visit(0)), isTrue);
      expect(run.visit(0).frame.values, {'water': 2});
      expect(cue.witnesses, '林夜');
      restored.direction = plain;
      expect(restored.removeScene(point.id), isTrue);
    },
  );
  test(
    'A22 local narration reuses a complete recording and downgrades a failed voice',
    () async {
      int requests = 0;
      final narrator = GameNarration(
        library,
        record: (text, path) async {
          requests++;
          await File(path).writeAsBytes(List.filled(54, 0));
          return text == 'hello';
        },
      );
      final pair = await Future.wait([
        narrator.render('hello'),
        narrator.render('hello'),
      ]);
      expect(pair.first!.path, pair.last!.path);
      expect(requests, 1);
      expect(await narrator.render('unsupported'), isNull);
      expect(library.speechCache('unsupported').existsSync(), false);
    },
  );
  test(
    'A22 audio cannot settle choices, replay cached dialogue, or resume an entrance cue',
    () async {
      final log = <String>[];
      final pending = Completer<StartTrack?>();
      final engine = GamePerformanceAudio((track, file, line) async {
        final id = file ?? line;
        if (id == 'wait') return pending.future;
        if (id == 'broken') return null;
        return () {
          log.add('play $id');
          return () => log.add('stop $id');
        };
      });
      final page = project.scenes.first..narrate = true;
      page.sounds.addAll({
        GameTrack.atmosphere: 'rain',
        GameTrack.music: 'harbor',
        GameTrack.effect: 'bell',
        GameTrack.voice: 'hello',
      });
      await engine.play(page);
      expect(log, ['play harbor', 'play rain', 'play bell', 'play hello']);
      log.clear();
      await engine.play(page, solo: GameTrack.voice);
      expect(log, [
        'stop harbor',
        'stop rain',
        'stop bell',
        'stop hello',
        'play hello',
      ]);
      await engine.play(page);
      engine.skip();
      log.clear();
      await engine.play(page, enter: false);
      expect(log, isEmpty);
      page.sounds.remove(GameTrack.voice);
      page.body = 'wait';
      final flight = engine.play(page);
      engine.skip();
      pending.complete(() {
        fail('skipped narration must not start');
      });
      await flight;
      expect(log, isEmpty);
      page.body = 'broken';
      expect(await engine.play(page), false);
      engine.muted = true;
      await engine.play(page);
      expect(log, containsAll(['stop harbor', 'stop rain']));
      expect(library.list(WorkKind.adventure), isEmpty);
      engine.dispose();
    },
  );
  test(
    'A22 pinned edition retains original audio and old visits skip cues',
    () async {
      final one = await library.storeAudio(
        Uint8List.fromList([1, 2, 3]),
        'wav',
      );
      final two = await library.storeAudio(
        Uint8List.fromList([1, 2, 4]),
        'mp3',
      );
      project.scenes.first.sounds[GameTrack.voice] = one;
      project.scenes.first.clipNames[one] = '作者录音.wav';
      expect(project.encode(draft: true), contains('作者录音.wav'));
      expect(project.encode(), isNot(contains('作者录音.wav')));
      library.saveDraft(project);
      final first = library.startGame(library.publishGame(project));
      expect(first.entering, true);
      project.scenes.first.sounds[GameTrack.voice] = two;
      library.saveDraft(project);
      final next = library.startGame(library.publishGame(project));
      expect(next.project.soundIds.single, two);
      final resumed = library.resumeGame(first.id);
      expect(resumed.project.soundIds.single, one);
      expect(resumed.entering, false);
      await library.audioFile(two).delete();
      expect(
        () => library.publishGame(project),
        throwsA(isA<FileSystemException>()),
      );
      expect(() => library.audioFile('../a.wav'), throwsFormatException);
    },
  );

  test(
    'A15 templates rebind one control, actions and local visibility in another project',
    () {
      project.stats.addAll([
        GameStat(id: 'hz', name: '频道', initial: 2, floor: 1, ceiling: 16),
        GameStat(id: 'energy', name: '电量', initial: 9813),
      ]);
      final p = project.addPanel('接收机')
        ..mark = PanelMark.device
        ..control = 'hz'
        ..fields.add('energy')
        ..visibleIn.add(project.entry);
      p.choices.add(
        SceneChoice(
          label: '启动',
          target: project.scenes[1].id,
          rule: const GameRule(
            effects: [GameEffect('energy', delta: -5, minimum: 5)],
          ),
        ),
      );
      final snapshot = GamePanelTemplate.capture(project, p);
      library.saveTemplate(snapshot);
      p.choices.single.label = '新改动';
      library.close();
      library = WorkLibraryService(root);
      final template = library.panelTemplates().single;
      expect(template.panel.choices.single.label, '启动');
      for (final secret in [
        '9813',
        project.notes,
        '新改动',
        project.scenes.first.body,
      ]) {
        expect(template.encode(), isNot(contains(secret)));
      }
      final target = GameProject.blank('另一条线');
      final start = target.addScene('屋檐')..body = '雨声渐近。';
      final end = target.addScene('抵达')..body = '那边有回音。';
      target.stats.addAll([
        GameStat(
          id: 'frequency',
          name: '刻度',
          initial: 10,
          floor: 0,
          ceiling: 100,
          step: 5,
        ),
        GameStat(id: 'coins', name: '硬币', initial: 11),
      ]);
      final map = {project.entry: start.id, project.scenes[1].id: end.id};
      final bindings = {'hz': 'frequency', 'energy': 'coins'};
      expect(template.bind(target, bindings, {}), isNull);
      expect(
        template.bind(target, {'hz': 'coins', 'energy': 'frequency'}, map),
        isNull,
      );
      expect(
        template.bind(target, {'hz': 'frequency', 'energy': 'frequency'}, map),
        isNull,
      );
      final bound = template.bind(target, bindings, map)!;
      target.panels.add(bound);
      expect(bound.mark, PanelMark.device);
      expect(bound.id, isNot(p.id));
      expect(bound.id, isNot(template.bind(target, bindings, map)!.id));
      expect(bound.fields, ['coins']);
      expect(bound.control, 'frequency');
      expect(target.isEnding(start), isFalse);
      expect(target.isEnding(end), isTrue);
      expect(GameInspection(target).endings, {end.id});
      expect(target.playable, isTrue);
      expect(target.canRemove(start.id), isFalse);
      final played = GameSession.preview(target).follow(0, 0, (_, _, _) => 1);
      expect(played.visit(1).frame.values, {'frequency': 10, 'coins': 6});
      expect(played.panelsAt(1), isEmpty);
      library.removeTemplate(template.id);
      expect(library.panelTemplates(), isEmpty);
      expect(target.panels.single.choices.single.label, '启动');
    },
  );

  test('P4 designer file round trip, author privacy, edition and branches', () {
    final source = File(
      'tool/game_workshop/examples/quay.wof.json',
    ).readAsStringSync();
    final draft = GameProgram.fromSource(source)..notes = 'private!';
    expect(draft.playable, isTrue);
    expect(library.saveDraft(draft), isTrue);
    final saved = library.drafts().firstWhere((d) => d.id == draft.id);
    expect(saved.program!.author, contains('船货清单'));
    final handback = GameProgram.source(saved);
    expect(handback, isNot(contains('private!')));
    expect(handback, isNot(contains(saved.id)));
    expect(GameProgram.fromSource(handback).id, isNot(saved.id));
    expect(GameSession.preview(saved).project.program!.author, isEmpty);
    final work = library.publishGame(saved);
    final start = library.startGame(work);
    expect(start.project.encode(), isNot(contains('船货清单')));
    expect(start.project.notes, isEmpty);
    ProgramChange buy(int cost) => (
      state: {
        'spent': cost,
        'bag': {'0': 1},
      },
      label: 'buy',
    );
    final next = library.advanceProgram(start, start.head, buy(32));
    expect(library.advanceProgram(next, next.head, buy(32)).head, next.head);
    expect(library.advanceProgram(start, start.head, buy(48)).head, next.head);
    expect(next.visit(start.head).frame.custom!['spent'], 0);
    saved.program!.settings['coins'] = 150;
    expect(library.saveDraft(saved), isTrue);
    final latest = library.publishGame(saved);
    expect(latest.edition, 2);
    library.close();
    library = WorkLibraryService(root);
    expect(library.startGame(latest).project.program!.settings['coins'], 150);
    final old = library.resumeGame(next.id);
    expect(old.project.program!.settings['coins'], 90);
    expect(old.visit(old.head).frame.custom, buy(32).state);
    final fork = library.advanceProgram(old, start.head, buy(8));
    expect(fork.visits, hasLength(3));
    expect(fork.visit(fork.head).parent, start.head);
    expect(fork.visit(old.head).frame.custom, buy(32).state);
    expect(fork.visit(fork.head).frame.custom, buy(8).state);
  });

  test('P4 player-only source, malformed scripts and settings', () {
    const source =
        '{"format":"wof-game/1","title":"Test","description":"","player":"return 1","initial":{},"settings":{}}';
    final draft = GameProgram.fromSource(source);
    expect(draft.program!.author, isEmpty);
    expect(GameProject.decode(draft.encode(draft: true)).playable, isTrue);
    for (final invalid in [
      '{}',
      source.replaceFirst('wof-game/1', 'other'),
      source.replaceFirst('"return 1"', '["ok",1]'),
      source.replaceFirst('{}', '[]'),
    ]) {
      expect(() => GameProgram.fromSource(invalid), throwsFormatException);
    }
  });

  test(
    'P1 scene art survives replacement, failed publish and restart',
    () async {
      expect(() => library.artwork('../cover'), throwsFormatException);
      final bytes = img.encodeJpg(img.Image(width: 2, height: 1));
      final original = await library.storeArtwork(bytes);
      expect(await library.storeArtwork(bytes), original);
      project.scenes.first.art = original;
      expect(library.saveDraft(project), isTrue);
      final first = library.publishGame(project);
      final play = library.startGame(first);

      final changed = await library.storeArtwork(
        img.encodeJpg(img.Image(width: 3, height: 2)),
      );
      expect(changed, isNot(original));
      project.scenes.first.art = changed;
      expect(library.saveDraft(project), isTrue);
      final second = library.publishGame(project);
      expect(second.edition, 2);
      expect(library.startGame(second).project.scenes.first.art, changed);

      final missing = await library.storeArtwork(
        img.encodeJpg(img.Image(width: 5, height: 2)),
      );
      project.scenes.first.art = missing;
      project.title = '不可上架';
      expect(library.saveDraft(project), isTrue);
      await library.artwork(missing).delete();
      expect(
        () => library.publishGame(project),
        throwsA(isA<FileSystemException>()),
      );
      library.close();
      library = WorkLibraryService(root);
      final listed = library.list(WorkKind.adventure).single;
      expect(listed.edition, 2);
      expect(listed.title, '潮汐');
      expect(library.startGame(listed).project.scenes.first.art, changed);
      expect(library.resumeGame(play.id).project.scenes.first.art, original);
      expect(await library.artwork(original).readAsBytes(), bytes);
    },
  );
  test('RC5 v11 upgrade backs up a draft and keeps its saved game', () {
    final play = library.startGame(library.publishGame(project));
    library.close();
    final db = sqlite3.open('${root.path}/library.sqlite');
    db.execute('DROP TABLE game_trash; PRAGMA user_version=11;');
    db.dispose();
    library = WorkLibraryService(root);
    expect(library.recycleDraft(project), isTrue);
    final backup = root.listSync().whereType<File>().singleWhere(
      (file) => file.path.contains('library-v11-'),
    );
    final copy = sqlite3.open(backup.path, mode: OpenMode.readOnly);
    expect(copy.userVersion, 11);
    expect(copy.select('SELECT id FROM game_draft').single['id'], project.id);
    copy.dispose();
    library.close();
    library = WorkLibraryService(root);
    expect(library.resumeGame(play.id).head, play.head);
    expect(library.recycledDrafts().single.id, project.id);
    expect(library.restoreDraft(project.id)!.title, project.title);
  });
  test('v3 saves and notes remain playable after the frame migration', () {
    final work = library.publishGame(project);
    final start = library.startGame(work);
    final older = library.advance(start, start.head, 0);
    library.annotate(older.id, older.head, '原版备注');
    library.close();
    final db = sqlite3.open('${root.path}/library.sqlite');
    db.execute(
      'ALTER TABLE visit DROP COLUMN recorded; ALTER TABLE visit DROP COLUMN route; ALTER TABLE visit DROP COLUMN frame; PRAGMA user_version=3;',
    );
    db.dispose();
    library = WorkLibraryService(root);
    final saved = library.resumeGame(older.id);
    expect(saved.visit(older.head).note, '原版备注');
    expect(library.advance(saved, start.head, 1).visits, hasLength(3));
  });

  test(
    'A16 panel-only games, no scene or ending, hidden actions stay in draft',
    () {
      final p = GameProject.blank('明火');
      p.stats.addAll([
        GameStat(id: 'a', name: '体力', initial: 1200, floor: 0),
        GameStat(id: 'b', name: '魔力', initial: 850, floor: 0),
        GameStat(id: 'c', name: '火候', initial: 3.14, precision: 2),
      ]);
      final panel = p.addPanel('风箱')..fields.addAll(['a', 'b', 'c']);
      panel.choices.addAll([
        SceneChoice(label: '尚未开放', target: '', enabled: false, art: 'missing'),
        SceneChoice(
          label: '鼓风',
          target: '',
          rule: const GameRule(
            effects: [
              GameEffect('a', delta: -35),
              GameEffect('b', delta: -120),
              GameEffect('c', delta: .05),
            ],
          ),
        ),
      ]);
      expect(p.playable, isTrue);
      library.saveDraft(p);
      final work = library.publishGame(p);
      expect(library.drafts().first.panels.single.choices, hasLength(2));
      final copy = library.publishedGame(work);
      expect(copy.panels.single.choices.single.label, '鼓风');
      expect(copy.scenes, isEmpty);
      final start = library.startGame(work);
      var run = library.advance(start, start.head, 0);
      expect(run.visit(run.head).frame.values, {
        'a': 1165,
        'b': 730,
        'c': 3.19,
      });
      for (var i = 0; i < 6; i++) {
        run = library.advance(run, run.head, 0);
      }
      expect(library.advance(run, run.head, 0), same(run));
      expect(library.resumeGame(run.id).visit(run.head).frame.values, {
        'a': 955,
        'b': 10,
        'c': 3.49,
      });
    },
  );

  test('A12 skin round trips without game, visit, or note data', () {
    for (final d in OrbitDirection.values) {
      final style = OrbitStyle(direction: d, rgb: 0x5577ff);
      final saved = OrbitStyle.saved(style.preference);
      expect(OrbitStyle.decode(saved.encode()).preference, style.preference);
      expect(
        saved.encode(),
        '{"format":"wof-orbit-1","direction":"${d.name}","rgb":5601279}',
      );
    }
    expect(() => OrbitStyle.decode(project.encode()), throwsFormatException);
    expect(
      () => OrbitStyle.decode(
        '{"format":"wof-orbit-1","direction":"left","rgb":-1}',
      ),
      throwsFormatException,
    );
  });

  test('A13 clock events fire once across resume, replay and branching', () {
    final p = GameProject.blank('十三楼怪谈')..startMinute = 12;
    p.stats.addAll([
      GameStat(id: '频道', name: '接听频道', initial: 1, floor: 1, ceiling: 16),
      for (final key in ['簿', '来电']) GameStat(id: key, name: key, initial: 0),
    ]);
    final desk = p.addScene('值班室')..body = '午夜';
    final wait = p.addScene('等待')..body = '电波声';
    final radio = p.addPanel('对讲机')
      ..mark = PanelMark.device
      ..control = '频道'
      ..visibleIn.add(wait.id);
    final answer = p.addScene('接听')..body = '是谁？';
    final white = p.addScene('白灯')..body = '雨停了';
    final lift = p.addScene('电梯')..body = '门开了';
    desk.choices.addAll([
      for (final read in [true, false])
        SceneChoice(
          label: read ? '翻簿' : '等待',
          target: wait.id,
          rule: GameRule(
            minutes: 2,
            effects: [if (read) const GameEffect('簿', set: 1)],
          ),
        ),
    ]);
    wait.choices.add(
      SceneChoice(
        label: '推进',
        target: answer.id,
        rule: const GameRule(minutes: 1),
      ),
    );
    answer.choices.addAll([
      SceneChoice(
        label: '暗号',
        target: white.id,
        rule: const GameRule(
          minutes: 1,
          effects: [GameEffect('簿', minimum: 1), GameEffect('来电', minimum: 1)],
        ),
      ),
      SceneChoice(
        label: '开门',
        target: lift.id,
        rule: const GameRule(minutes: 1),
      ),
    ]);
    p.events.addAll(const [
      GameEvent(
        15,
        '铃响',
        rule: GameRule(
          effects: [GameEffect('来电', delta: 1), GameEffect('频道', minimum: 7)],
        ),
      ),
      GameEvent(15, '电流声', priority: 3),
      GameEvent(15, '脚步'),
    ]);
    expect(library.saveDraft(p), isTrue);
    var run = library.startGame(library.publishGame(p));
    final start = run.head;
    for (final choice in [0, 1]) {
      final setting = (panel: radio.id, value: 7);
      expect(library.adjustPanel(run, start, setting), same(run));
      run = library.advance(run, start, choice);
      expect(run.panelsAt(run.head).single.mark, PanelMark.device);
      for (final invalid in [-1, 1, 17, 6.5]) {
        expect(
          library.adjustPanel(run, run.head, (panel: radio.id, value: invalid)),
          same(run),
        );
      }
      run = library.adjustPanel(run, run.head, setting);
      expect(library.adjustPanel(run, run.head, setting), same(run));
      final before = run.head;
      library.close();
      library = WorkLibraryService(root);
      run = library.resumeGame(run.id);
      expect(run.visit(before).frame.minute, 14);
      expect(run.visit(before).frame.values['频道'], 7);
      run = library.advance(run, before, 0);
      final frame = run.visit(run.head).frame;
      expect(frame.minute, 15);
      expect(frame.events, ['电流声', '铃响', '脚步']);
      if (choice == 1) expect(library.advance(run, run.head, 0), same(run));
      run = library.advance(run, run.head, choice);
      expect(run.at(run.head).name, choice == 0 ? '白灯' : '电梯');
      expect(run.visit(run.head).frame.events, isEmpty);
      expect(run.visit(run.head).frame.values['来电'], 1);
    }
    expect(run.visits.length, 9);
  });

  test(
    'A14 one transaction per purchase, no partial spend on a blocked or stale choice',
    () {
      final p = GameProject.blank('末日咖啡馆');
      final s = p.addScene('北岸')..body = '最后的豆子';
      p.stats.addAll([
        GameStat(id: 'wallet', name: '余额', initial: 30, floor: 0, precision: 2),
        GameStat(id: 'bag', name: '背包', initial: 0),
        GameStat(id: 'stock', name: '库存', initial: 10000, floor: 0),
        GameStat(id: 'luck', name: '折扣', initial: 0),
      ]);
      for (final q in [1, 2]) {
        s.choices.add(
          SceneChoice(
            label: '购买$q',
            target: s.id,
            rule: GameRule(
              effects: [
                GameEffect('bag', delta: q),
                GameEffect('stock', delta: -q),
                GameEffect('wallet', delta: -20 * q),
                const GameEffect('luck', die: 6),
              ],
            ),
          ),
        );
      }
      library.saveDraft(p);
      final first = library.startGame(library.publishGame(p));
      expect(library.advance(first, first.head, 1), same(first));
      final after = library.advance(first, first.head, 0);
      final result = after.visit(after.head).frame;
      expect(result.values, {
        'wallet': 10,
        'bag': 1,
        'stock': 9999,
        'luck': inInclusiveRange(1, 6),
      });
      expect(result.rolls.single, result.values['luck']);
      final duplicate = library.advance(first, first.head, 0);
      expect(duplicate.head, after.head);
      expect(duplicate.visits, hasLength(2));
      expect(library.advance(duplicate, duplicate.head, 0), same(duplicate));
      library.close();
      library = WorkLibraryService(root);
      final reopened = library.resumeGame(after.id);
      expect(reopened.visit(after.head).frame.encode(), result.encode());
      final sim = GameSession.preview(
        p,
        seed: first.visit(first.head).frame.seed,
      );
      expect(
        sim.follow(0, 0, (_, _, _) => 1).visit(1).frame.encode(),
        result.encode(),
      );
      final fork = library.advance(reopened, first.head, 0);
      expect(fork.visit(fork.head).frame.encode(), result.encode());
      expect(fork.visit(first.head).frame.values['wallet'], 30);
    },
  );

  test(
    'A14 four routes, atomic quantities, redelivery after a later visit and restart',
    () {
      final p = GameProject.blank('末日咖啡馆')..startMinute = 12;
      p.stats.addAll([
        GameStat(id: 'wallet', name: '余额', initial: 30, floor: 0, precision: 2),
        GameStat(id: 'bag', name: '背包', initial: 0),
        GameStat(id: 'stock', name: '库存', initial: 3, floor: 0),
      ]);
      final s = p.addScene('北岸')..body = '今晨只剩三袋豆子。';
      final panel = p.addPanel('补给');
      panel.choices.add(
        SceneChoice(
          label: '取咖啡豆',
          target: '',
          command: '给我来一袋',
          quick: true,
          batch: true,
          autoAt: 15,
          rule: const GameRule(
            effects: [
              GameEffect('bag', delta: 1),
              GameEffect('stock', delta: -1),
              GameEffect('wallet', minimum: 20, delta: -20),
            ],
          ),
        ),
      );
      s.choices.add(
        SceneChoice(
          label: '等到开店',
          target: s.id,
          rule: const GameRule(minutes: 3),
        ),
      );
      library.saveDraft(p);
      final work = library.publishGame(p);
      final expected = {'wallet': 10, 'bag': 1, 'stock': 2};
      for (final path in ['button', 'box', 'dialogue', 'auto']) {
        final run = library.startGame(work), node = run.head;
        final choices = run.options(node);
        final i = switch (path) {
          'box' => choices.indexWhere((c) => c.quick),
          'dialogue' => run.commandAt(node, ' 给我来一袋 ')!,
          'auto' => 0,
          _ => 1,
        };
        expect(run.commandAt(node, '我没说给我来一袋'), isNull);
        expect(
          library.advance(run, node, 1, quantity: 2, request: 'two'),
          same(run),
        );
        expect(library.advance(run, node, 1, quantity: -2), same(run));
        expect(library.advance(run, node, 0, quantity: 2), same(run));
        expect(library.resumeGame(run.id).visits, hasLength(1));
        final done = library.advance(run, node, i, request: 'one');
        final result = done.resultOf('one')!;
        expect(result.frame.values, expected);
        expect(result.frame.events, path == 'auto' ? ['取咖啡豆'] : isEmpty);
        final other = WorkLibraryService(root);
        final concurrent = other.advance(run, node, i, request: 'second');
        other.close();
        expect(concurrent.head, done.head);
        expect(concurrent.resultOf('second'), isNull);
        final later = library.advance(done, done.head, 0, request: 'wait');
        expect(later.visit(later.head).frame.events, isEmpty);
        expect(later.visit(later.head).frame.values, expected);
        library.close();
        library = WorkLibraryService(root);
        final restored = library.resumeGame(run.id);
        final replay = library.advance(
          restored,
          restored.head,
          i,
          request: 'one',
        );
        expect(replay.head, later.head);
        expect(replay.visits, hasLength(3));
        expect(replay.resultOf('one')!.id, result.id);
        expect(replay.resultOf('one')!.frame.encode(), result.frame.encode());
      }
      final initial = GameSession.preview(p);
      final trial = initial.follow(0, 1, (_, _, _) => 1);
      expect(trial.visit(1).frame.values, expected);
      expect(initial.visits, hasLength(1));
    },
  );

  test(
    'A14 trial can buy several, rejects ambiguous phrases and once-only actions',
    () {
      final p = GameProject.blank('换票');
      final s = p.addScene('售票处')..body = '每份票两枚代币。';
      p.stats.add(GameStat(id: 'token', name: '代币', initial: 10));
      s.choices.addAll([
        SceneChoice(
          label: '门票',
          target: s.id,
          command: '换票',
          batch: true,
          rule: const GameRule(
            minutes: 2,
            effects: [GameEffect('token', minimum: 2, delta: -2)],
          ),
        ),
        SceneChoice(label: '车票', target: s.id, command: '换票'),
      ]);
      final trial = GameTrial.start(p);
      expect(trial.run.commandAt(0, '换票'), isNull);
      expect(trial.native({'id': '0', 'quantity': 6}), 'token');
      expect(trial.native({'id': '1', 'quantity': 2}), 'invalid-quantity');
      expect(trial.native({'id': '0', 'quantity': 2.5}), 'invalid-quantity');
      expect(trial.run.visits, hasLength(1));
      expect(trial.native({'id': '0', 'quantity': 4}), isNull);
      expect(trial.steps.last.input['quantity'], 4);
      expect(trial.current.frame.minute, 8);
      expect(trial.current.frame.values['token'], 2);
    },
  );

  test('A12 thousand visits survive restart and an early fork', () {
    project.scenes[1].choices.add(
      SceneChoice(label: '回到灯塔', target: project.entry),
    );
    expect(library.saveDraft(project), isTrue);
    final work = library.publishGame(project);
    var run = library.startGame(work);
    final timer = Stopwatch()..start();
    for (var i = 0; i < 1000; i++) {
      run = library.advance(run, run.head, 0);
    }
    timer.stop();
    final head = run.head;
    final mark = run.visits[50].id;
    library.annotate(run.id, mark, '这里转向');
    library.close();
    library = WorkLibraryService(root);
    final reopen = Stopwatch()..start();
    run = library.resumeGame(run.id);
    reopen.stop();
    expect(run.visits, hasLength(1001));
    expect(run.head, head);
    expect(run.visit(mark).note, '这里转向');
    final fork = library.advance(run, mark, 1);
    expect(fork.visits, hasLength(1002));
    expect(fork.visit(fork.head).parent, mark);
    expect(fork.at(fork.head).name, '返航');
    expect(fork.at(head).name, '灯塔');
    final size = File('${root.path}/library.sqlite').lengthSync();
    stdout.writeln(
      'A12 advance: ${timer.elapsedMilliseconds}ms, reload: ${reopen.elapsedMilliseconds}ms, database: $size',
    );
  });
  test(
    'P1 detached preview, version pin, continued path, historical fork and note',
    () {
      final preview = GameSession.preview(project);
      expect(preview.next(0, 1).name, '返航');
      expect(library.list(WorkKind.adventure), isEmpty);
      final work = library.publishGame(project);
      expect(library.plays(work.id), isEmpty);
      final first = library.startGame(work);
      final left = library.advance(first, first.head, 0);
      expect(library.advance(first, first.head, 0).visits, hasLength(2));
      expect(left.at(left.head).name, '来信');
      library.annotate(first.id, first.head, '出发前');
      library.annotate(first.id, left.head, '航海', route: true);
      library.annotate(first.id, left.head, '一封信');
      library.annotate(first.id, left.head, '');
      project.scenes[1].body = '换版以后';
      expect(library.saveDraft(project), isTrue);
      final updated = library.publishGame(project);
      expect(updated.id, work.id);
      expect(updated.edition, 2);
      library.close();
      library = WorkLibraryService(root);
      final old = library.resumeGame(first.id);
      expect(old.at(left.head).body, '灯塔亮起。');
      expect(old.project.notes, isEmpty);
      expect(old.visit(first.head).note, '出发前');
      expect(old.visit(left.head).note, isEmpty);
      expect(old.visit(left.head).route, '航海');
      final right = library.advance(old, first.head, 1);
      expect(right.visits, hasLength(3));
      expect(right.at(right.head).name, '返航');
      expect(right.at(left.head).body, '灯塔亮起。');
      expect(right.visit(right.head).parent, first.head);
      expect(library.drafts().single.notes, '私人结局');
      final second = library.startGame(updated);
      expect(second.next(second.head, 0).body, '换版以后');
      expect(library.plays(work.id).map((v) => v.edition), [2, 1]);
      library.setListed(work.id, false);
      expect(library.list(WorkKind.adventure), isEmpty);
      expect(library.publishGame(project).edition, 2);
      expect(library.resumeGame(first.id).visits, hasLength(3));
    },
  );
  test(
    'P1 incomplete target, concurrent edits and failed game release keep previous edition',
    () {
      final work = library.publishGame(project);
      final other = library.drafts().single;
      expect(project.removeScene(project.scenes.last.id), isFalse);
      project.scenes.first.choices.first.target = 'missing';
      expect(library.saveDraft(project), isTrue);
      expect(library.saveDraft(other), isFalse);
      expect(() => library.publishGame(project), throwsStateError);
      project.scenes.first.choices.first.target = project.scenes[1].id;
      project.title = '新名字';
      library.saveDraft(project);
      final db = sqlite3.open('${root.path}/library.sqlite');
      db.execute(
        "CREATE TRIGGER deny BEFORE INSERT ON game_edition BEGIN SELECT RAISE(ABORT,'stop'); END;",
      );
      db.dispose();
      expect(
        () => library.publishGame(project),
        throwsA(isA<SqliteException>()),
      );
      expect(library.list(WorkKind.adventure).single.title, work.title);
      expect(library.publishedGame(work).title, '潮汐');
    },
  );
}
