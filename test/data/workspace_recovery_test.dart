import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/creation_statistics.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:path/path.dart' as p;

Future<Map<String, String>> _manifest(
  Directory from, {
  Directory? copyTo,
}) async {
  final hashes = <String, String>{};
  await for (final item in from.list(recursive: true, followLinks: false)) {
    if (item is! File) continue;
    final name = p.relative(item.path, from: from.path);
    hashes[name] = (await sha256.bind(item.openRead()).first).toString();
    if (copyTo != null) {
      final target = File(p.join(copyTo.path, name));
      await target.parent.create(recursive: true);
      await item.copy(target.path);
    }
  }
  return hashes;
}

Future<void> _seedStories(TextStudioStorageService studio) async {
  final now = DateTime.now();
  final stage = await studio.resolveStoryStageAssetsDir('rp');
  final audio = await studio.resolveStoryAudioDir('rp');
  final sessions = await studio.resolveStorySessionsDir('rp');
  final cast = await studio.resolvePersonaAssetsDir('keeper');
  await File('assets/works/tower.png').copy(p.join(stage.path, 'tower.png'));
  await File(
    'assets/sounds/text_studio/sfx_bell_chime.ogg',
  ).copy(p.join(audio.path, 'bell.ogg'));
  await File('assets/works/lin.png').copy(p.join(cast.path, 'night.png'));
  final history = File(p.join(sessions.path, 'legacy.jsonl'));
  await history.writeAsString(
    ['day', 'dusk', 'recap'].map((id) => jsonEncode({'id': id})).join('\n'),
  );
  await studio.savePersonas([
    TextPersona(
      id: 'keeper',
      name: '守夜人',
      speechStyle: '不提天亮',
      stageEntity: const TextStageEntity(
        id: 'guard',
        name: '守夜人',
        defaultExprId: 'night',
        variants: [TextStageSpriteVariant(id: 'night', fileName: 'night.png')],
      ),
      createdAt: now,
      updatedAt: now,
    ),
  ]);
  await studio.saveLorebookGroups([
    TextLorebookGroup(
      id: 'harbour',
      name: '老港口',
      linkedPersonaIds: const ['keeper'],
      createdAt: now,
    ),
  ]);
  await studio.saveLorebooks(const [
    TextLorebookEntry(
      id: 'rule',
      groupId: 'harbour',
      name: '钟声',
      keys: ['钟'],
      content: '第一声后熄灯',
    ),
  ]);
  TextStoryBlock reply(String id, String text) => TextStoryBlock(
    id: id,
    source: TextBlockSource.ai,
    branches: [text],
    createdAt: now,
  );
  final story = TextStory(
    id: 'rp',
    title: '夜航',
    mode: TextStoryMode.adventure,
    engine: TextStoryEngine.thirdParty,
    memory: '不要熄灯',
    attachedLoreGroupIds: const ['harbour'],
    personaId: 'keeper',
    stageBackdrops: const [
      TextStageBackdropAsset(id: 'tower', name: '塔', fileName: 'tower.png'),
    ],
    customAudioEntries: [
      TextCustomAudioEntry(
        id: 'bell',
        name: '钟',
        fileName: 'bell.ogg',
        createdAt: now,
      ),
    ],
    piSessionFile: history.path,
    blocks: [
      TextStoryBlock(
        id: 'opening',
        source: TextBlockSource.ai,
        branches: const ['白昼', '黄昏'],
        branchIndex: 1,
        branchPiEntryIds: const ['day', 'dusk'],
        illustration: const TextSceneIllustration(
          title: '塔',
          imagePath: 'tower.png',
        ),
        createdAt: now,
      ),
    ],
    compactions: [
      TextStoryCompactionCheckpoint(
        id: 'c',
        upToBlockId: 'opening',
        summary: '灯塔入夜',
        compactedBlockCount: 1,
        piEntryId: 'recap',
        createdAt: now,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
  await studio.cloneStoryMediaForFork(
    sourceStoryId: 'rp',
    targetStoryId: 'fork',
  );
  await studio.saveStories([
    story,
    story.copyWith(
      id: 'fork',
      forkedFromStoryId: 'rp',
      forkedAt: now,
      forkedAtBlockIndex: 0,
      clearPiSessionFile: true,
      blocks: [...story.blocks, reply('choice', '钟响')],
    ),
    TextStory(
      id: 'nai',
      title: '北风',
      mode: TextStoryMode.story,
      engine: TextStoryEngine.officialNai,
      blocks: [reply('old', '海边')],
      createdAt: now,
      updatedAt: now,
    ),
  ], lastActiveStoryId: 'fork');
}

void main() {
  test(
    'A00 A04 A29 recover baseline and reconnect the entire workspace at the original paths',
    () async {
      final temp = await Directory.systemTemp.createTemp('wof-recovery-');
      final root = Directory(await temp.resolveSymbolicLinks());
      addTearDown(() => root.delete(recursive: true));
      Directory folder(String name) => Directory(p.join(root.path, name));
      final live = folder('live'),
          backup = folder('baseline'),
          external = folder('mount');
      final writingRoot = Directory(p.join(live.path, 'writing-studio-data'));
      final libraryRoot = Directory(p.join(writingRoot.path, 'library'));
      WritingStudioService writing() =>
          WritingStudioService(dataRoot: writingRoot);
      TextStudioStorageService studio() =>
          TextStudioStorageService(rootDirProvider: () async => live);
      final original = writing();
      final solo = await original.createProject(name: '岸');
      final series = await original.createProject(
        name: '四季',
        kind: WritingProjectKind.series,
        initialWorldName: '北',
      );
      const snow = '正文/北/01_雪.md';
      await original.writeTextFile(solo, '正文/01_岸.md', '夜航');
      await original.writeTextFile(series, snow, '雪夜');
      await original.writeTextFile(series, '正文/南/01_海.md', '夏日');
      await original.writeTextFile(series, 'note.md', '私人笔记');
      final outside = File(p.join(external.path, '正文', '01_岛.md'));
      await outside.parent.create(recursive: true);
      await outside.writeAsString('海岛');
      final untouched = await _manifest(external);
      final mount = await original.mountExternalFolder(external.path);
      await original.saveRegistry(
        projects: [solo, series, mount],
        activeProjectId: series.id,
      );
      await _seedStories(studio());
      Future<TextStudioSnapshot> readStories() async {
        final snapshot = await studio().loadAll(allowSeedStarterStories: false);
        expect(snapshot.failedStores, isEmpty);
        expect(
          snapshot.stories.map((s) => s.id),
          unorderedEquals(['rp', 'fork', 'nai']),
        );
        expect(snapshot.lorebooks.single.groupId, 'harbour');
        expect(snapshot.lorebookGroups.single.linkedPersonaIds, ['keeper']);
        expect(
          snapshot.personas.single.stageEntity!.variants.single.fileName,
          'night.png',
        );
        final rp = snapshot.stories.singleWhere((s) => s.id == 'rp');
        expect(rp.attachedLoreGroupIds, ['harbour']);
        expect(rp.blocks.first.activeText, '黄昏');
        expect(rp.compactions.single.summary, '灯塔入夜');
        final ids = (await File(
          rp.piSessionFile!,
        ).readAsLines()).map((s) => jsonDecode(s)['id']);
        expect(
          ids,
          containsAll([
            rp.blocks.first.activePiEntryId,
            rp.compactions.single.piEntryId,
          ]),
        );
        expect(
          snapshot.stories.singleWhere((s) => s.id == 'fork').forkedFromStoryId,
          'rp',
        );
        return snapshot;
      }

      Future<CreationReport> stats(
        TextStudioSnapshot data, [
        WorkLibraryService? library,
      ]) async {
        final value = (await writing().loadCreationStatistics()).withStories(
          data.stories,
          gameTurns: library?.gameTurns() ?? [],
        );
        final today = DateTime.now();
        return CreationReport(
          value,
          today.year,
          CreationTab.overview,
          today: today,
        );
      }

      final before = await readStories();
      final oldReport = await stats(before);
      final baseline = await _manifest(live, copyTo: backup);
      expect(await _manifest(backup), baseline);

      final library = WorkLibraryService(libraryRoot);
      library.indexAdventures(before.stories);
      expect(library.list(WorkKind.book), isEmpty);
      final hidden = library
          .list(WorkKind.adventure)
          .singleWhere((e) => e.source.project == 'fork');
      library.setListed(hidden.id, false);
      library.indexAdventures(before.stories);
      expect(library.list(WorkKind.adventure).single.source.project, 'rp');
      Future<LibraryWork> publish(String world) async => library.publishBook(
        original,
        await original.inspectWorkspace(series, world: world),
      );
      final north = await publish('北'), south = await publish('南');
      final workspace = await original.inspectWorkspace(mount);
      expect(workspace.source, isNull);
      expect(workspace.worlds.single, mount.name);
      final island = await library.publishBook(
        original,
        await original.inspectWorkspace(mount, world: workspace.worlds.single),
      );
      final chapter = library.openBook(north).chapters.single.id;
      library.remember(north, (chapter: chapter, offset: 1.0));
      library.bookmark(north, chapter, 1);
      final migrated = await stats(await readStories(), library);
      expect(migrated.words, oldReport.words);
      expect(migrated.turns, hasLength(oldReport.turns.length));
      expect(migrated.forks, hasLength(oldReport.forks.length));
      final justIndexed = await _manifest(live);
      for (final file in baseline.entries) {
        expect(justIndexed[file.key], file.value, reason: file.key);
      }

      await original.writeTextFile(series, '正文/北/02_灯.md', '雪尽，灯亮。');
      final next = await publish('北');
      expect(next.id, north.id);
      final rp = before.stories.singleWhere((s) => s.id == 'rp');
      await studio().saveStories([
        rp.copyWith(
          blocks: [
            ...rp.blocks,
            TextStoryBlock(
              id: 'new',
              source: TextBlockSource.ai,
              branches: const ['潮起'],
              createdAt: DateTime.now(),
            ),
          ],
        ),
        ...before.stories.where((s) => s.id != 'rp'),
      ], lastActiveStoryId: 'rp');
      final draft = GameProject.blank('听钟');
      final start = draft.addScene('入港')..body = '入夜';
      final end = draft.addScene('到岸')..body = '船到岸';
      start.choices.add(SceneChoice(label: '靠岸', target: end.id));
      start.art = await library.storeArtwork(
        await File('assets/works/sea.png').readAsBytes(),
      );
      expect(library.saveDraft(draft), isTrue);
      final work = library.publishGame(draft);
      final run = library.startGame(work);
      final stop = library.advance(run, run.head, 0);
      library.annotate(run.id, stop.head, '灯火');
      final updated = await stats(await readStories(), library);
      expect(updated.words, greaterThan(oldReport.words));
      expect(updated.actions, oldReport.actions + 1);
      expect(updated.replies, oldReport.replies + 1);
      library.close();
      final added = await _manifest(live);

      // The registry contains absolute paths. Keep the active path unchanged
      // and park each closed copy in a different sibling under the test root.
      Future<Directory> park(String name) async {
        final dest = folder(name);
        expect(p.dirname(await live.resolveSymbolicLinks()), root.path);
        expect(p.dirname(dest.path), root.path);
        expect(await dest.exists(), isFalse);
        return live.rename(dest.path);
      }

      final newCopy = await park('after');
      expect(await _manifest(newCopy), added);
      await _manifest(backup, copyTo: live);
      expect(await _manifest(live), baseline);
      expect(await libraryRoot.exists(), isFalse);
      final registry = await writing().loadRegistry();
      expect(registry.activeProjectId, series.id);
      expect(registry.projects.map((e) => e.id), [
        solo.id,
        series.id,
        mount.id,
      ]);
      expect(await writing().readTextFile(registry.projects[1], snow), '雪夜');
      final restored = await readStories();
      expect(restored.lastActiveStoryId, 'fork');
      expect(
        restored.stories.singleWhere((s) => s.id == 'rp').blocks,
        hasLength(1),
      );
      expect((await stats(restored)).words, oldReport.words);
      expect(await _manifest(live), baseline);

      await park('verified-original');
      await _manifest(newCopy, copyTo: live);
      expect(await _manifest(live), added);
      final again = await readStories();
      expect(again.lastActiveStoryId, 'rp');
      expect(
        again.stories.singleWhere((s) => s.id == 'rp').blocks.last.activeText,
        '潮起',
      );
      final rejoined = WorkLibraryService(libraryRoot);
      addTearDown(rejoined.close);
      rejoined.indexAdventures(again.stories);
      rejoined.indexAdventures(again.stories);
      final books = rejoined.list(WorkKind.book);
      expect(
        books.map((e) => e.id),
        unorderedEquals([north.id, south.id, island.id]),
      );
      final reading = rejoined.openBook(
        books.singleWhere((e) => e.id == north.id),
      );
      expect(reading.position, (chapter: chapter, offset: 1.0));
      expect(reading.chapters.first.bookmark, 1);
      expect(
        reading.chapters.map((c) => rejoined.chapterText(reading.work, c.id)),
        ['雪夜', '雪尽，灯亮。'],
      );
      expect(
        rejoined.chapterText(
          south,
          rejoined.openBook(south).chapters.single.id,
        ),
        '夏日',
      );
      expect(await rejoined.linkedProject(writing(), mount.rootPath), mount.id);
      expect(
        rejoined.list(WorkKind.adventure, includeHidden: true),
        hasLength(3),
      );
      expect(
        rejoined.list(WorkKind.adventure).map((e) => e.id),
        isNot(contains(hidden.id)),
      );
      expect(rejoined.plays(work.id).single.id, run.id);
      final playing = rejoined.resumeGame(run.id);
      expect(playing.visit(playing.head).note, '灯火');
      expect(playing.at(playing.head).body, '船到岸');
      rejoined.checkGameArt(playing.project);
      final report = await stats(again, rejoined);
      expect(report.words, updated.words);
      expect(report.actions, updated.actions);
      expect(report.replies, updated.replies);
      expect(await _manifest(external), untouched);
      expect(await _manifest(backup), baseline);
      expect(await _manifest(newCopy), added);
      print(
        'M5 baseline=${baseline.length} reconnected=${added.length} books=${books.length} stories=${again.stories.length} words=${oldReport.words}->${updated.words} actions=${report.actions} replies=${report.replies}',
      );
    },
  );
}
