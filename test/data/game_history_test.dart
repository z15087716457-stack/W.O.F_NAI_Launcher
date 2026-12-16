import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/creation_statistics.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory root, index;
  late WorkLibraryService library;
  late WritingStudioService writing;
  late GameProject game;
  late DateTime now;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('wof-history-');
    index = Directory('${root.path}/library');
    writing = WritingStudioService(dataRoot: Directory('${root.path}/writing'));
    library = WorkLibraryService(index);
    game = GameProject.blank('钟楼')..notes = '私人笔记';
    final start = game.addScene('开场')..body = '钟声。';
    final end = game.addScene('月夜')..body = '天亮了。';
    start.choices.addAll([
      SceneChoice(label: '敲钟', target: end.id),
      SceneChoice(label: '唱歌', target: end.id),
    ]);
    expect(library.saveDraft(game), isTrue);
    now = DateTime.now();
  });
  tearDown(() async {
    library.close();
    await root.delete(recursive: true);
  });
  CreationReport report(
    CreationStatistics source, {
    String? id,
    CreationTab tab = CreationTab.overview,
  }) => CreationReport(source, now.year, tab, today: DateTime.now(), id: id);

  TextStoryBlock reply(String key, String text) => TextStoryBlock(
    id: key,
    source: TextBlockSource.ai,
    branches: [text, '换一个版本'],
    branchPiEntryIds: ['leaf$key', 'new$key'],
    createdAt: now,
  );
  TextStory story(String id) => TextStory(
    id: id,
    title: '海风',
    mode: TextStoryMode.adventure,
    engine: TextStoryEngine.thirdParty,
    createdAt: now,
    updatedAt: now,
    blocks: [reply('a', '海风')],
  );

  test(
    'A03 RP publication keeps a single listing and the private manuscript',
    () {
      final rp = story(game.id);
      library.indexAdventures([rp]);
      final card = library.list(WorkKind.adventure).single;
      expect(library.isGameListed(game.id), isTrue);
      library.setFavorite(card.id, true);
      library.setGroup(card.id, '星光');
      library.setImprint(card.id, (
        print: 3,
        author: '',
        subtitle: '旧港',
        synopsis: '',
      ));
      final open = library.publishGame(game);
      expect(open.id, card.id);
      expect(open.favorite, isTrue);
      expect(open.imprint.subtitle, '旧港');
      expect(open.group, '星光');
      expect(open.source.node, 'game');
      expect(library.publishedGame(open).notes, isEmpty);
      final play = library.startGame(open);
      library.setListed(card.id, false);
      expect(library.isGameListed(game.id), isFalse);
      library.indexAdventures([rp]);
      expect(library.list(WorkKind.adventure), isEmpty);
      game.title = '灯塔';
      library.saveDraft(game);
      final latest = library.publishGame(game);
      expect(library.isGameListed(game.id), isTrue);
      expect(latest.edition, 2);
      library.indexAdventures([rp]);
      library.indexAdventures([rp.copyWith(title: '原对话')]);
      expect(
        library.list(WorkKind.adventure, includeHidden: true).single.title,
        '灯塔',
      );
      expect(library.resumeGame(play.id).project.title, '钟楼');
      expect(library.draft(game.id).notes, '私人笔记');
    },
  );

  test('A03 looking at an older save does not promote it until entering', () {
    final work = library.publishGame(game);
    final first = library.startGame(work);
    final second = library.startGame(work);
    final older = library.resumeGame(first.id);
    List<LibrarySave> list() => library.plays(work.id);
    expect(list().first.id, second.id);
    expect(list().map((s) => s.number), [2, 1]);
    library.visitGame(older);
    expect(list().first.id, first.id);
    expect(list().map((s) => s.number), [1, 2]);
    expect(library.resumeGame(first.id).visits, hasLength(1));
    library.advance(second, second.head, 0);
    expect(list().first.id, second.id);
    expect(list().map((s) => s.number), [2, 1]);
  });

  test('A04 damaged draft leaves other projects readable and editable', () {
    final bad = GameProject.blank('未完成');
    expect(library.saveDraft(bad), isTrue);
    final handle = sqlite3.open('${index.path}/library.sqlite');
    addTearDown(handle.dispose);
    final payload =
        jsonDecode(game.encode(draft: true)) as Map<String, dynamic>;
    for (final source in [
      '{',
      jsonEncode(payload),
      jsonEncode({...payload, 'id': bad.id, 'layout': 'absent'}),
      jsonEncode({...payload, 'id': bad.id, 'title': 13}),
      jsonEncode({...payload, 'id': bad.id, 'scenes': null}),
    ]) {
      handle.execute('UPDATE game_draft SET content=? WHERE id=?', [
        source,
        bad.id,
      ]);
      final failed = <String>[];
      final projects = library.drafts(onUnreadable: failed.add);
      expect(projects.map((p) => p.id), [game.id]);
      expect(failed, [bad.id]);
      expect(() => library.draft(bad.id), throwsFormatException);
      expect(library.artSubject(bad.id), isNull);
      expect(
        handle.select('SELECT content FROM game_draft WHERE id=?', [
          bad.id,
        ]).single['content'],
        source,
      );
    }
    game.title = '新的钟楼';
    expect(library.saveDraft(game), isTrue);
    expect(library.draft(game.id).title, game.title);
  });

  test(
    'A28 writing and RP baselines, real game forks, rehearsal and display-only actions',
    () async {
      final project = await writing.createProject(name: '海');
      await writing.saveRegistry(
        projects: [project],
        activeProjectId: project.id,
      );
      await writing.writeTextFile(project, '正文/01_岸.md', '夜风吹拂');
      final rp = story('rp');
      final continuation = TextStory(
        id: 'legacy',
        title: '北风',
        mode: TextStoryMode.story,
        engine: TextStoryEngine.officialNai,
        createdAt: now,
        updatedAt: now,
        blocks: [reply('c', '晨曦')],
      );
      final fork = rp.copyWith(
        id: 'copy',
        forkedFromStoryId: 'rp',
        forkedAtBlockIndex: 0,
        forkedAt: now,
        blocks: [...rp.blocks, reply('b', '天亮')],
      );
      final stories = [rp, fork, continuation];
      final before = report(
        (await writing.loadCreationStatistics()).withStories(stories),
      );
      expect(before.words, 6);
      expect(before.turns, hasLength(2));
      final book = await library.publishBook(
        writing,
        await writing.inspectWorkspace(project),
      );
      final chapter = library.openBook(book).chapters.single.id;
      library.remember(book, (chapter: chapter, offset: 12.0));
      await library.publishBook(
        writing,
        await writing.inspectWorkspace(project),
      );
      final trial = GameTrial.start(game)..native({'id': '0'});
      library.saveTrial(trial);
      final work = library.publishGame(game);
      final start = library.startGame(work);
      expect(library.gameTurns(), isEmpty);
      final first = library.advance(start, start.head, 0);
      library.annotate(first.id, first.head, '难忘的一天');
      library.resumeGame(first.id);
      library.advance(start, start.head, 0); // stale tap
      expect(library.gameTurns(), hasLength(1));
      final other = library.advance(first, start.head, 1);
      library.annotate(other.id, other.head, '静夜', route: true);
      final updated = library.publishGame(game);
      expect(updated.edition, 1);
      library.startGame(updated);
      final source = (await writing.loadCreationStatistics()).withStories(
        stories,
        gameTurns: library.gameTurns(),
      );
      final after = report(source);
      expect(after.words, before.words);
      expect(after.chapterWords, 4);
      expect(after.forks, hasLength(2));
      expect(after.actions, 2);
      expect(after.replies, 2);
      expect(after.replyWords, 4);
      expect(after.days.last.words, 0);
      expect(after.csv().trim().split('\n').last.endsWith(',2,2'), isTrue);
      final local = report(source, id: work.id, tab: CreationTab.adventure);
      expect(local.forks.single.name, '静夜');
      expect(local.replyWords, 0);
      expect(local.actions, 2);
      expect(report(source, tab: CreationTab.writing).turns, isEmpty);
    },
  );

  test(
    'A28 an RP with parked paths, alternate versions and a hybrid game is counted once',
    () async {
      final work = library.publishGame(game);
      var rp = story(
        'rp',
      ).copyWith(timeline: TextWorldline(origin: (work: work.id, edition: 1)));
      rp = rp.copyWith(timeline: rp.timeline.capture(rp, []));
      final opening = rp.blocks.first;
      rp = rp.copyWith(blocks: [opening, reply('b', '左岸')]);
      final saved = rp.timeline.capture(rp, []);
      rp = saved.restore(rp, opening)!.story;
      rp = rp.copyWith(
        blocks: [opening, reply('c', '右岸').copyWith(branchIndex: 1)],
      );
      final run = GameSession.preview(game);
      rp = rp.timeline.play(rp, [], 'start', '开始', run);
      final next = run.follow(0, 0, (_, _, _) => 1);
      rp = rp.timeline.play(rp, [], 'step', '敲钟', next);
      rp = rp.copyWith(timeline: rp.timeline.capture(rp, []));
      rp = rp.timeline.play(rp, [], 'stop', '结束', null);
      final storage = TextStudioStorageService(
        rootDirProvider: () async => root,
      );
      await storage.saveStories([rp], lastActiveStoryId: rp.id);
      final all = await storage.loadAll(allowSeedStarterStories: false);
      final persisted = all.stories.single;
      expect(persisted.timeline.origin, (work: work.id, edition: 1));
      library.indexAdventures(all.stories);
      expect(library.list(WorkKind.adventure).single.id, work.id);
      final local = library.startGame(work);
      library.advance(local, local.head, 1);
      for (final role in [
        Creator.host,
        Creator.host,
        Creator.task,
        Creator.designer,
      ]) {
        final meter = writing.history.meter(
          role,
          role == Creator.designer ? game.id : rp.id,
        );
        meter({
          'type': 'event',
          'event': {
            'type': 'message_end',
            'message': {
              'role': 'assistant',
              'model': '测试模型',
              'content': '不存正文',
              'usage': {'input': 9, 'output': 7, 'cacheRead': 2},
            },
          },
        });
      }
      final history = (await writing.loadCreationStatistics()).withStories([
        persisted,
      ], gameTurns: library.gameTurns());
      final r = report(history, tab: CreationTab.adventure, id: work.id);
      expect(history.adventures.single.id, work.id);
      expect(r.replies, 3);
      expect(r.actions, 2);
      expect(r.replyWords, 9);
      expect(r.forks, hasLength(1));
      expect(TokenTotals(r.usage).total, 72);
      expect(r.usage, hasLength(4));
      expect(report(history, tab: CreationTab.writing).usage, isEmpty);
    },
  );

  test(
    'A29 migrate an old index, recover a copy, keep later play separate',
    () async {
      final original = library.publishGame(game);
      final opening = library.startGame(original);
      final save = library.advance(opening, opening.head, 0);
      library.annotate(save.id, save.head, '灯塔里的钟声');
      library.close();
      final path = '${index.path}/library.sqlite';
      final old = sqlite3.open(path);
      old.execute(
        'ALTER TABLE visit DROP COLUMN recorded; PRAGMA user_version=10;',
      );
      old.dispose();

      library = WorkLibraryService(index);
      final backup = index.listSync().whereType<File>().singleWhere(
        (file) => file.path.contains('library-v10-'),
      );
      final db = sqlite3.open(backup.path, mode: OpenMode.readOnly);
      expect(db.userVersion, 10);
      expect(db.select('PRAGMA integrity_check').single.values.single, 'ok');
      expect(
        db
            .select('SELECT note FROM visit WHERE parent IS NOT NULL')
            .single['note'],
        '灯塔里的钟声',
      );
      db.dispose();
      final resumed = library.resumeGame(save.id);
      expect(resumed.visit(save.head).note, '灯塔里的钟声');
      expect(library.gameTurns().single.at, isNull);
      library.advance(resumed, opening.head, 1);
      final stats = report(
        (await writing.loadCreationStatistics()).withStories(
          [],
          gameTurns: library.gameTurns(),
        ),
      );
      expect(stats.undated, 1);
      expect(stats.actions, 1);
      expect(stats.forks, hasLength(1));
      library.close();
      library = WorkLibraryService(index);
      expect(
        index.listSync().where((item) => item.path.contains('library-v10-')),
        hasLength(1),
      );
      final recovery = Directory('${root.path}/restored')..createSync();
      await backup.copy('${recovery.path}/library.sqlite');
      final restored = WorkLibraryService(recovery);
      expect(restored.drafts().single.notes, '私人笔记');
      final point = restored.resumeGame(save.id);
      expect(point.visits, hasLength(2));
      expect(point.visit(point.head).note, '灯塔里的钟声');
      expect(restored.list(WorkKind.adventure).single.id, original.id);
      restored.close();
      expect(library.resumeGame(save.id).visits, hasLength(3));
    },
  );
}
