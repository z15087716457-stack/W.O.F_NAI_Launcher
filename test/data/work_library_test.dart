import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory root, index;
  late WorkLibraryService library;
  late WritingStudioService writing;
  late WritingProjectEntry project;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('wof-library-');
    index = Directory('${root.path}/library');
    library = WorkLibraryService(index);
    writing = WritingStudioService(dataRoot: Directory('${root.path}/writing'));
    project = await writing.createProject(
      name: '海',
      kind: WritingProjectKind.series,
      initialWorldName: '北',
    );
    await writing.writeTextFile(project, '正文/北/01_雪.md', '雪夜');
    await writing.writeTextFile(project, '正文/南/01_海.md', '夏日');
    await writing.writeTextFile(project, 'note.md', '私人笔记');
  });
  tearDown(() async {
    library.close();
    await root.delete(recursive: true);
  });

  Future<LibraryWork> publish(String book) async => library.publishBook(
    writing,
    await writing.inspectWorkspace(project, world: book),
  );

  test(
    'A00 old stories keep branches, compaction, media, Pi and original storage',
    () async {
      final old = TextStudioStorageService(rootDirProvider: () async => root);
      final now = DateTime.utc(2026, 12, 1);
      final story = TextStory(
        id: 'a',
        mode: TextStoryMode.adventure,
        title: '夜航',
        stageBackdrops: const [
          TextStageBackdropAsset(id: 'fog', name: '雾', fileName: 'fog.png'),
        ],
        customAudioEntries: [
          TextCustomAudioEntry(
            id: 'bell',
            name: '铃',
            fileName: 'bell.ogg',
            createdAt: now,
          ),
        ],
        engine: TextStoryEngine.thirdParty,
        piSessionFile: 's.jsonl',
        attachedLoreGroupIds: const ['fog'],
        blocks: [
          TextStoryBlock(
            id: 'b',
            source: TextBlockSource.ai,
            branches: const ['夜', '雾'],
            branchIndex: 1,
            branchPiEntryIds: const ['e0', 'e1'],
            illustration: const TextSceneIllustration(
              title: '港口',
              imagePath: 'fog.png',
            ),
            createdAt: now,
          ),
        ],
        compactions: [
          TextStoryCompactionCheckpoint(
            id: 'c',
            upToBlockId: 'b',
            summary: '船入港',
            compactedBlockCount: 1,
            piEntryId: 'compact',
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      final stage = await old.resolveStoryStageAssetsDir(story.id);
      final sound = await old.resolveStoryAudioDir(story.id);
      const picture = [137, 80, 78, 71, 13, 10, 26, 10];
      const audio = [79, 103, 103, 83, 4, 1];
      await File('${stage.path}/fog.png').writeAsBytes(picture);
      await File('${sound.path}/bell.ogg').writeAsBytes(audio);
      await old.saveStories([
        story,
        story.copyWith(
          id: 'fork',
          forkedFromStoryId: 'a',
          forkedAtBlockIndex: 0,
        ),
        story.copyWith(id: 'draft', blocks: []),
        story.copyWith(
          id: 'nai',
          engine: TextStoryEngine.officialNai,
          mode: TextStoryMode.story,
        ),
      ], lastActiveStoryId: 'fork');
      final file = File('${await old.resolveRootDirPath()}/stories.json');
      final original = await file.readAsBytes();
      final snapshot = await old.loadAll(allowSeedStarterStories: false);
      library.indexAdventures(snapshot.stories);
      final first = library.list(WorkKind.adventure);
      expect(
        first.map((w) => w.source.project),
        unorderedEquals(['a', 'fork']),
      );
      library.setListed(first.first.id, false);
      library.close();
      library = WorkLibraryService(index);
      library.indexAdventures(snapshot.stories);
      expect(library.list(WorkKind.adventure).single.id, first.last.id);
      expect(
        library.list(WorkKind.adventure, includeHidden: true),
        hasLength(2),
      );
      final after = await old.loadAll(allowSeedStarterStories: false);
      expect(after.lastActiveStoryId, 'fork');
      expect(after.stories.first.blocks.single.branchPiEntryIds.last, 'e1');
      expect(after.stories.first.blocks.single.branchIndex, 1);
      expect(after.stories.first.compactions.single.piEntryId, 'compact');
      expect(
        after.stories.first.blocks.single.illustration?.imagePath,
        'fog.png',
      );
      expect(after.stories[1].forkedFromStoryId, 'a');
      expect(await file.readAsBytes(), original);
      expect(
        jsonEncode(after.stories.map((s) => s.toJson()).toList()),
        jsonEncode(snapshot.stories.map((s) => s.toJson()).toList()),
      );

      // Explicit imports, unlike re-indexing, create independent copies.
      final bundle = await old.exportStoryBundleJson(after.stories.first);
      final assets = jsonDecode(bundle) as Map<String, dynamic>;
      final copies = <TextStory>[];
      for (final id in ['copy1', 'copy2']) {
        final copy = parseImportedStoryJson(bundle, newId: id)!;
        expect(copy.title, story.title);
        expect(copy.blocks.single.activeText, '雾');
        expect(copy.blocks.single.activePiEntryId, isNull);
        expect(copy.compactions.single.piEntryId, isNull);
        expect(copy.piSessionFile, isNull);
        expect(copy.timeline.isEmpty, isTrue);
        expect(await old.restoreEmbeddedStageAssets(id, assets), 1);
        expect(await old.restoreEmbeddedAudioAssets(id, assets), 1);
        final art = await old.resolveStoryStageAssetsDir(id);
        final music = await old.resolveStoryAudioDir(id);
        expect(await File('${art.path}/fog.png').readAsBytes(), picture);
        expect(await File('${music.path}/bell.ogg').readAsBytes(), audio);
        copies.add(copy);
      }
      await old.saveStories([...after.stories, ...copies]);
      final restored = await old.loadAll(allowSeedStarterStories: false);
      library.indexAdventures(restored.stories);
      library.indexAdventures(restored.stories);
      expect(
        library
            .list(WorkKind.adventure, includeHidden: true)
            .map((w) => w.source.project),
        unorderedEquals(['a', 'fork', 'copy1', 'copy2']),
      );
      expect(restored.stories.first.blocks.single.activePiEntryId, 'e1');
      expect(
        restored.stories.first.blocks.single
            .copyWith(branchIndex: 1, branchPiEntryIds: ['old'])
            .activePiEntryId,
        isNull,
      );
    },
  );

  test('A05 decoration is local to a work and survives publication', () async {
    final first = await publish('北');
    final other = await publish('南');
    for (final slot in LibraryArt.values) {
      library.setArt(first.id, slot, Uint8List.fromList([slot.index]));
    }
    library.setOverlay(first.id, false);
    await writing.writeTextFile(project, '正文/北/01_雪.md', '风雪夜');
    await publish('北');
    library.close();
    library = WorkLibraryService(index);
    final art = library.jacket(first.id);
    expect(art.overlay, isFalse);
    expect(art.cover, [0]);
    expect(art.logo, [2]);
    expect(library.banner(first.id), [1]);
    expect(library.jacket(other.id).overlay, isTrue);
    expect(library.jacket(other.id).logo, isNull);
    library.setArt(first.id, LibraryArt.logo, null);
    expect(library.jacket(first.id).logo, isNull);
    expect(library.jacket(first.id).cover, [0]);
  });

  test(
    'A02 reattach needs manuscript content and progress follows the paragraph',
    () async {
      await writing.writeTextFile(project, '正文/北/01_雪.md', '清晨\n天色暗了\n酒馆亮起了灯');
      final a = await publish('北');
      expect(
        await library.linkedProject(writing, project.rootPath),
        project.id,
      );
      final chapter = library.openBook(a).chapters.single.id;
      library.remember(a, (chapter: chapter, offset: 5));
      library.bookmark(a, chapter, 10);
      await writing.writeTextFile(
        project,
        '正文/北/01_雪.md',
        '风雪。\n清晨\n天色暗了\n酒馆亮起了灯',
      );
      expect(await library.linkedProject(writing, project.rootPath), isNull);
      final b = await publish('北');
      expect(library.openBook(b).position?.offset, 9);
      expect(library.openBook(b).chapters.single.bookmark, 14);
      await writing.writeTextFile(project, '正文/北/02_晨.md', '新一天');
      await File(
        '${project.rootPath}/正文/北/01_雪.md',
      ).rename('${root.path}/saved.md');
      final moved = await publish('北');
      expect(library.openBook(moved).needsLocation, isTrue);
      expect(library.openBook(b).chapters.single.bookmark, 14);
    },
  );

  test(
    'A02 series identities survive rename, draft edits and restart',
    () async {
      final a = await publish('北');
      final b = await publish('南');
      expect(a.id, isNot(b.id));
      final chapter = library.openBook(a).chapters.single.id;
      library.remember(a, (chapter: chapter, offset: 2.0));
      library.bookmark(a, chapter, 1);
      library.setFavorite(a.id, true);
      library.setGroup(a.id, '夜读');
      await writing.renameFreeNode(project, a.source.node, '新名字');
      await writing.writeTextFile(project, '正文/北/01_雪.md', '新正文');
      final updated = await publish('北');
      expect(updated.id, a.id);
      expect(updated.title, '新名字');
      expect(updated.edition, 2);
      library.close();
      library = WorkLibraryService(index);
      expect(library.chapterText(a, chapter), '雪夜');
      expect(library.chapterText(updated, chapter), '新正文');
      expect(library.openBook(a).position?.offset, 2);
      expect(library.openBook(a).chapters.single.bookmark, 1);
      expect(library.openBook(updated).position?.offset, 0);
      expect(updated.favorite, true);
      expect(updated.group, '夜读');
      expect(
        library.chapterText(b, library.openBook(b).chapters.single.id),
        '夏日',
      );
      expect(library.openBook(b).position, isNull);
      final bytes = await File('${index.path}/library.sqlite').readAsBytes();
      expect(utf8.decode(bytes, allowMalformed: true), isNot(contains('私人笔记')));
    },
  );

  test(
    'A03 hidden work, moved chapter and independent bookmarks survive republication',
    () async {
      final a = await publish('北');
      final c = library.openBook(a).chapters.single.id;
      library.remember(a, (chapter: c, offset: 1.0));
      library.bookmark(a, c, 0);
      library.setListed(a.id, false);
      expect(library.list(WorkKind.book), isEmpty);
      expect((await publish('北')).edition, 1);
      await File(
        '${project.rootPath}/正文/北/01_雪.md',
      ).rename('${project.rootPath}/正文/北/02_雪夜.md');
      final moved = await publish('北');
      expect(library.openBook(moved).position, (chapter: c, offset: 1.0));
      expect(library.openBook(moved).chapters.single.bookmark, 0);
      await writing.writeTextFile(project, '正文/北/03_归.md', '归途');
      await File('${project.rootPath}/正文/北/02_雪夜.md').delete();
      final replaced = await publish('北');
      expect(library.openBook(replaced).needsLocation, isTrue);
      expect(library.openBook(replaced).position, isNull);
      expect(library.list(WorkKind.book), hasLength(1));
    },
  );

  test(
    'A04 interrupted publication rolls back the listing and chapter content',
    () async {
      final a = await publish('北');
      await writing.writeTextFile(project, '正文/北/01_雪.md', '更新');
      final db = sqlite3.open('${index.path}/library.sqlite');
      db.execute(
        "CREATE TRIGGER fail BEFORE INSERT ON chapter BEGIN SELECT RAISE(ABORT,'stop'); END;",
      );
      await expectLater(publish('北'), throwsA(isA<SqliteException>()));
      expect(library.list(WorkKind.book).single.edition, a.edition);
      expect(db.select('SELECT count(*) FROM body').single.values.single, 1);
      db.execute('DROP TRIGGER fail');
      db.dispose();
      expect((await publish('北')).edition, 2);
    },
  );
}
