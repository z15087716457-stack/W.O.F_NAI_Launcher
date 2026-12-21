import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  late Directory temp, root;
  late WorkLibraryService library;
  late TextStudioStorageService storage;
  const model = TextModelOption(
    modelId: 'local',
    displayName: 'local',
    badge: '',
    subtitle: '',
    isOfficialNai: false,
  );
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('rp-library-');
    root = Directory('${temp.path}/library');
    library = WorkLibraryService(root);
    storage = TextStudioStorageService(rootDirProvider: () async => temp);
  });
  tearDown(() async {
    library.close();
    await storage.flush();
    await temp.delete(recursive: true);
  });
  RpProject script() =>
      RpProject(title: '钟声')..openings.first.lines.first.text = '门外有脚步声。';
  Future<RpSession> open(LibraryWork w) => library.prepareRp(
    library.rpEdition(w),
    storage: storage,
    origin: (work: w.id, edition: w.edition),
    model: model,
  );

  test(
    'a draft is not a game, an edition exists before any model turn and old versions remain playable',
    () async {
      final doc = script()
        ..notes = 'private scratch'
        ..player = '林'
        ..guidance = 'Do not reveal the log.'
        ..lore.add(
          const TextLorebookEntry(
            id: 'clue',
            name: 'note',
            content: 'key',
            keys: ['door'],
          ),
        );
      expect(library.saveRpDraft(doc, 0), 1);
      expect(library.rpListing(doc.id), isNull);
      final first = await library.publishRp(doc, 1);
      expect(first.stageRp, isTrue);
      expect(library.rpEdition(first).notes, isEmpty);
      expect(library.rpDraft(doc.id)!.project.notes, 'private scratch');
      final opening = await open(first);
      expect(opening.story.blocks.single.activeText, '门外有脚步声。');
      expect(opening.story.authorsNote, isEmpty);
      expect(opening.story.rpGuidance, doc.guidance);
      expect(
        opening.story.portableCopy().toJson().toString(),
        isNot(contains(doc.guidance)),
      );
      expect(opening.lore.first.id, opening.story.personaId);
      expect(opening.lore.first.name, '林');
      expect(opening.lore.every((e) => e.storyId == opening.story.id), isTrue);
      expect(
        opening.story.timeline
            .restore(opening.story, opening.story.blocks.first)!
            .lore
            .last
            .content,
        'key',
      );
      library.indexAdventures([opening.story]);
      expect(library.list(WorkKind.adventure), hasLength(1));
      library.setFavorite(first.id, true);
      doc.notes = 'changed privately';
      expect(library.saveRpDraft(doc, 1), 2);
      expect((await library.publishRp(doc, 2)).edition, 1);
      doc.openings.first.lines.first.text = '雨停了。';
      expect(library.saveRpDraft(doc, 2), 3);
      expect(library.saveRpDraft(script()..title = 'Different', 2), isNull);
      final second = await library.publishRp(doc, 3);
      expect(second.id, first.id);
      expect(second.edition, 2);
      expect(second.favorite, isTrue);
      library.close();
      library = WorkLibraryService(root);
      expect((await open(first)).story.blocks.first.activeText, '门外有脚步声。');
      expect((await open(second)).story.blocks.first.activeText, '雨停了。');
      library.setListed(first.id, false);
      expect(library.list(WorkKind.adventure), isEmpty);
      expect(library.rpEdition(first).title, '钟声');
      expect((await library.publishRp(doc, 3)).edition, 2);
      expect(library.list(WorkKind.adventure), hasLength(1));
    },
  );

  test(
    'stale revision, missing or changed asset cannot replace the last playable edition',
    () async {
      final doc = script();
      library.saveRpDraft(doc, 0);
      final old = await library.publishRp(doc, 1);
      final stale = RpProject.decode(doc.encode())..title = 'stale';
      final ref = await library.keepRpMedia(File('assets/works/hall.png'));
      doc.backgrounds.add(
        TextStageBackdropAsset(id: 'hall', name: 'hall', fileName: ref),
      );
      doc.openings.first.lines.first['bg'] = 'hall';
      expect(library.saveRpDraft(doc, 1), 2);
      expect(library.saveRpDraft(stale, 1), isNull);
      await expectLater(library.publishRp(stale, 1), throwsStateError);
      final source = library.rpMedia(ref);
      await source.writeAsString('damaged');
      await expectLater(
        library.publishRp(doc, 2),
        throwsA(isA<FileSystemException>()),
      );
      await source.delete();
      await expectLater(
        library.publishRp(doc, 2),
        throwsA(isA<FileSystemException>()),
      );
      expect(library.rpListing(doc.id)!.edition, 1);
      expect((await open(old)).story.stageBackdrops, isEmpty);
      expect(() => library.rpMedia('../bad.png'), throwsFormatException);
    },
  );

  test(
    'per-line audio, appearance, different starts, cloned artwork and typed relay',
    () async {
      final doc = script();
      final actor = await library.keepRpMedia(File('assets/works/lin.png'));
      final bg = await library.keepRpMedia(File('assets/works/hall.png'));
      doc.backgrounds.add(
        TextStageBackdropAsset(id: 'hall', name: '走廊', fileName: bg),
      );
      doc.actors.add(
        TextStageEntity(
          id: 'watch',
          name: '管理员',
          variants: [
            TextStageSpriteVariant(
              id: 'calm',
              label: 'default',
              fileName: actor,
            ),
          ],
        ),
      );
      doc.openings.first.lines.first.cues.addAll({
        'amb': 'rain',
        'bg': 'hall',
        'sfx': kTextBuiltinSfxSounds.first.id,
      });
      final line = RpBeat(
        text: '你听见了吗？',
        cues: {
          'actor': 'watch',
          'slot': 'rb',
          'expr': 'calm',
          'flip': 'true',
          'style': 'memory',
        },
      );
      doc.openings.first.lines.add(line);
      doc.openings.add(RpOpening(lines: [RpBeat(text: '另一个开场')]));
      expect(doc.visual(doc.script(through: 0)).placements, isEmpty);
      expect(doc.visual(doc.script()).placements.single.flip, isTrue);
      expect(doc.visual(doc.script()).placements.single.slot, TextStageSlot.rb);
      expect(
        doc.visual(doc.script()).placements.single.style,
        TextStageSpriteStyle.memory,
      );
      expect(doc.visual(doc.script(opening: 1)).placements, isEmpty);
      expect(
        TextNarrativeStageParser.parse(doc.script()).hasAudioMarkup,
        isTrue,
      );
      expect(
        TextNarrativeStageParser.stripNarrativeStageMarkup(doc.script()),
        isNot(contains('<cue')),
      );
      final version = await library.publishRp(
        doc,
        library.saveRpDraft(doc, 0)!,
      );
      final a = await open(version), b = await open(version);
      expect(a.story.id, isNot(b.story.id));
      expect(a.story.stageState.ambLayers.single.id, 'rain');
      final path = await storage.resolveStoryStageAssetsDir(a.story.id);
      expect(
        File('${path.path}/$actor').readAsBytesSync(),
        File('assets/works/lin.png').readAsBytesSync(),
      );
      await library.rpMedia(actor).delete();
      expect(File('${path.path}/$actor').existsSync(), true);
      doc.openings.first.lines.removeAt(0);
      expect(doc.script(), isNot(contains('<sfx')));
      expect(doc.script(), contains('expr="calm"'));
    },
  );

  test(
    'only explicitly enabled prebuilt fields update in an active work, snapshots restore original state',
    () async {
      final doc = script()
        ..panels.add(
          TextStoryBoardCard(
            id: 'state',
            title: '状态',
            kind: TextStoryBoardCardKind.meters,
            meters: const [
              TextStoryBoardMeter(label: 'SAN', value: 82, max: 100),
              TextStoryBoardMeter(label: 'HP', value: 12, max: 20),
            ],
            rpFields: const ['SAN'],
            updatedAt: DateTime.now(),
            forgeSessionFile: 'private',
          ),
        );
      final play = await open(
        await library.publishRp(doc, library.saveRpDraft(doc, 0)!),
      );
      var live = play.story;
      var active = true;
      final gm = TextStoryGmTools(
        storyId: live.id,
        panelTurnActive: () => active,
        readStory: (id) => live,
        readLorebooks: () => play.lore,
        upsertBoardCard: (id, card, {position, afterId}) {
          expect(id, live.id);
          live = live.copyWith(boardCards: [card]);
        },
        removeBoardCard: (_, _) => fail('remove'),
        addLorebook:
            ({
              required name,
              required keys,
              required content,
              storyId,
              enabled = true,
            }) => fail('add'),
        updateLorebook: (_) => fail('write'),
        deleteLorebook: (_) => fail('delete'),
      );
      Future<void> edit(
        String field,
        Object value, {
        String id = 'state',
      }) async {
        await gm.execute('story_stage', {
          'panel': {'id': id, 'field': field, 'value': value},
        }, NaiAgentCancellation());
      }

      await edit('SAN', 79);
      expect(live.boardCards.single.meters.first.value, 79);
      expect(live.boardCards.single.forgeSessionFile, isNull);
      expect(
        live.timeline
            .restore(live, live.blocks.first)!
            .story
            .boardCards
            .single
            .meters
            .first
            .value,
        82,
      );
      for (final f in [
        edit('SAN', 101),
        edit('HP', 3),
        edit('html', 'x'),
        edit('SAN', 1, id: 'another'),
        edit('SAN', '50'),
      ]) {
        await expectLater(f, throwsA(isA<NaiAgentToolError>()));
      }
      active = false;
      await expectLater(edit('SAN', 0), throwsA(isA<NaiAgentToolError>()));
      active = true;
      live = live.copyWith(timeline: const TextWorldline());
      await expectLater(edit('SAN', 0), throwsA(isA<NaiAgentToolError>()));
      expect(live.boardCards.single.meters.first.value, 79);
    },
  );

  test(
    'v13 backup precedes migration, first restore leaves the published play untouched',
    () async {
      final doc = script()..notes = 'author only';
      final old = doc.encode();
      expect(library.saveRpDraft(doc, 0), 1);
      final work = await library.publishRp(doc, 1);
      library.close();
      final database = sqlite3.open('${root.path}/library.sqlite');
      database.execute(
        'DROP TABLE rp_history; DROP TABLE rp_award; PRAGMA user_version=13;',
      );
      database.dispose();
      library = WorkLibraryService(root);
      expect(library.rpDraft(doc.id)!.project.encode(), old);
      final before = root.listSync().singleWhere(
        (f) => f.path.contains('library-v13-'),
      );
      final backup = sqlite3.open(before.path);
      try {
        expect(backup.userVersion, 13);
        expect(
          backup.select('SELECT content FROM rp_draft WHERE id=?', [
            doc.id,
          ]).single['content'],
          old,
        );
        expect(
          backup.select(
            "SELECT name FROM sqlite_master WHERE name='rp_history'",
          ),
          isEmpty,
        );
      } finally {
        backup.dispose();
      }
      doc.openings.first.lines.first.text = 'Changed after migration.';
      expect(library.saveRpDraft(doc, 1), 2);
      final prior = library.rpPast(doc.id, 1)!;
      expect(prior.encode(), old);
      expect(library.saveRpDraft(prior, 2), 3);
      expect(library.rpPast(doc.id, 2)!.script(), doc.script());
      final play = await open(work);
      expect(play.story.blocks.first.activeText, prior.script());
      expect(play.story.memory, isNot(contains('author only')));
    },
  );
  test(
    'v12 backup and migration keep unrelated shelf data and protect old version',
    () async {
      library.setPreference('legacy', 17);
      library.close();
      final database = sqlite3.open('${root.path}/library.sqlite');
      database.execute(
        'DROP TABLE rp_edition; DROP TABLE rp_draft; PRAGMA user_version=12;',
      );
      database.dispose();
      library = WorkLibraryService(root);
      expect(library.preference('legacy'), 17);
      final backup = root.listSync().singleWhere(
        (f) => f.path.contains('library-v12-'),
      );
      final original = sqlite3.open(backup.path);
      expect(original.userVersion, 12);
      expect(
        original.select('SELECT value FROM preference WHERE name=?', [
          'legacy',
        ]).single['value'],
        17,
      );
      original.dispose();
      expect(library.saveRpDraft(script(), 0), 1);
    },
  );
}
