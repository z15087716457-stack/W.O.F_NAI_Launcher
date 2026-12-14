import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_story_history.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';

import '../../fixtures/ash_sea.dart';

void main() {
  test('A12 branch names survive reloading and removing a bookmark', () {
    final story = ashSea(30);
    final block = story.blocks[15];
    final marked = story.timeline
        .mark(block, '登船', route: true)
        .mark(block, '码头');
    final cleared = TextWorldline.fromJson(
      jsonDecode(jsonEncode(marked.toJson())),
    ).mark(block, '');
    expect(cleared.notes, isEmpty);
    expect(cleared.routes[block.id], '登船');
    expect(cleared.mark(block, '', route: true).routes, isEmpty);
  });

  test(
    'A21 gallery tracks historical costume, prose versions, branch and late deliveries',
    () {
      final full = ashSea(80);
      final scene = full.blocks[23].copyWith(
        branches: ['旧雨衣', '新围巾'],
        branchPiEntryIds: ['leaf12', 'alt12'],
      );
      final old = full.copyWith(blocks: [...full.blocks.take(23), scene]);
      final first = old.artPoint(scene);
      final alt = scene.copyWith(branchIndex: 1);
      final retried = old.copyWith(blocks: [...old.blocks.take(23), alt]);
      final second = retried.artPoint(alt);
      const a = StoryArtPage(
        candidates: ['alpha', 'unused'],
        adopted: ['alpha'],
        prompt: '旧雨衣',
      );
      const b = StoryArtPage(
        candidates: ['blue', 'green'],
        adopted: ['green', 'blue'],
      );
      final late = const StoryAlbum()
          .write(second, b)
          .write(first, a)
          .suggest(false);
      final timeline = full.timeline.withAlbum(late);
      final alpha = full.copyWith(
        timeline: timeline,
        blocks: [...full.blocks.take(23), scene, ...full.blocks.skip(24)],
        memory: '后来他已经换了新围巾',
      );
      expect(alpha.cameraBrief(scene), '旧雨衣');
      expect(alpha.illustratedBlocks[23].illustration!.paths, ['alpha']);
      expect(
        retried
            .copyWith(timeline: timeline)
            .illustratedBlocks
            .last
            .illustration!
            .paths,
        ['green', 'blue'],
      );
      expect(alpha.toJson().toString(), isNot(contains('unused')));
      expect(timeline.forGm(alpha.blocks).album.empty, true);
      final before = timeline.restore(alpha, alpha.blocks[21])!.story;
      expect(
        before.illustratedBlocks.any((e) => e.illustration != null),
        false,
      );
      final branch = timeline.restore(alpha, scene)!.story;
      final beta = branch.copyWith(blocks: [...branch.blocks, seaBlock(90)]);
      final changed = beta.timeline
          .withAlbum(beta.timeline.album.write(beta.artPoint(scene), b))
          .mark(scene, 'save')
          .capture(beta, []);
      final loaded = TextWorldline.fromJson(
        jsonDecode(jsonEncode(changed.toJson())),
      );
      final side = beta.copyWith(timeline: loaded);
      expect(side.illustratedBlocks[23].illustration!.paths, ['green', 'blue']);
      expect(loaded.album.suggestions, false);
      final restored = loaded.restore(side, alpha.blocks.last)!.story;
      expect(restored.illustratedBlocks[23].illustration!.imagePath, 'alpha');
      expect(restored.timeline.album.at(restored, scene).candidates, [
        'alpha',
        'unused',
      ]);
      expect(
        restored.timeline.album
            .at(restored, scene.copyWith(branches: ['rewrite']))
            .adopted,
        isEmpty,
      );
      expect(restored.blocks.last.id, 'a80');
    },
  );

  test(
    'A10 the 200th turn survives a new decision at 50 without revealing turn 120',
    () {
      final full = ashSea(200);
      final before = full.blocks[99], last = full.blocks.last;
      final timeline = full.timeline.mark(before, '邀请之前');
      final back = timeline.restore(full, before)!.story;
      expect(back.blocks, hasLength(100));
      expect(back.memory, '尚未抵达');
      expect(jsonEncode(back.toJson()), isNot(contains('船长的秘密')));
      expect(back.timeline.parked, hasLength(300));
      final fork = back.copyWith(
        blocks: [...back.blocks, seaBlock(201, player: true), seaBlock(201)],
      );
      final next = fork.timeline.capture(fork, []);
      final prior = next.restore(fork, last)!.story;
      expect(prior.blocks, hasLength(400));
      expect(prior.blocks.last.id, 'a200');
      expect(prior.memory, '船长的秘密');
      expect(prior.timeline.parked.keys, unorderedEquals(['p201', 'a201']));
      expect(prior.timeline.edges(prior), hasLength(402));
      expect(prior.timeline.notes[TextWorldline.key(before)], '邀请之前');
    },
  );

  test(
    'A11 a pending player turn cannot hide the restored compaction leaf',
    () {
      final s = ashSea(2).copyWith(
        compactions: [
          TextStoryCompactionCheckpoint(
            id: 'cp',
            upToBlockId: 'a2',
            summary: '第二晚',
            compactedBlockCount: 4,
            createdAt: departure,
            piEntryId: 'compacted-2',
          ),
        ],
      );
      final story = s.copyWith(
        blocks: [...s.blocks, seaBlock(3, player: true)],
      );
      expect(TextStoryHistory.take(story, 5).piLeaf, 'compacted-2');
      expect(TextStoryHistory.take(story, 2).piLeaf, 'leaf1');
    },
  );

  test(
    'A12 thousand-turn archive contains each block once and restores multiple branches',
    () {
      final watch = Stopwatch()..start();
      var s = ashSea(1000);
      final end = s.blocks.last;
      final plain = utf8.encode(jsonEncode(s.toJson())).length;
      for (final i in [880, 650, 380, 150]) {
        s = s.timeline
            .mark(s.blocks[i * 2 - 1], '灯塔 $i')
            .restore(s, s.blocks[i * 2 - 1])!
            .story;
        s = s.copyWith(
          blocks: [
            ...s.blocks,
            seaBlock(1000 + i, player: true),
            seaBlock(1000 + i),
          ],
        );
        s = s.copyWith(timeline: s.timeline.capture(s, []));
      }
      final built = watch.elapsedMilliseconds;
      final data = jsonEncode({
        ...s.toJson(),
        'worldline': s.timeline.toJson(),
      });
      final bytes = utf8.encode(data).length;
      final encoded = watch.elapsedMilliseconds;
      final map = jsonDecode(data) as Map<String, dynamic>;
      final loaded = TextStory.fromJson(map).copyWith(
        timeline: TextWorldline.fromJson(
          map['worldline'] as Map<String, dynamic>,
        ),
      );
      final read = watch.elapsedMicroseconds;
      final graph = loaded.timeline.edges(loaded);
      final note = loaded.timeline.notes.entries.singleWhere(
        (entry) => entry.value == '灯塔 650',
      );
      final lookup = watch.elapsedMicroseconds;
      final old = loaded.timeline.restore(loaded, end)!.story;
      final rebuilt = watch.elapsedMicroseconds;
      expect(old.blocks, hasLength(2000));
      expect(old.timeline.parked, hasLength(8));
      expect(graph.length, 2008);
      expect(note.key, 'a650:0');
      expect(old.timeline.frames, hasLength(1004));
      expect((map['worldline']['values'] as List).length, lessThan(100));
      expect(bytes, lessThan(plain * 2));
      for (final i in [880, 650, 380, 150]) {
        final fork = old.timeline
            .restore(old, graph['a${1000 + i}']!.block)!
            .story;
        expect(fork.blocks.length, i * 2 + 2);
        expect(fork.blocks[fork.blocks.length - 3].id, 'a$i');
      }
      // ignore: avoid_print
      print(
        'A12 bytes=$bytes active_only=$plain setup_ms=$built encode_ms=${encoded - built} decode_ms=${read ~/ 1000 - encoded} index_and_note_us=${lookup - read} restore_us=${rebuilt - lookup} process_max_rss=${ProcessInfo.maxRss}',
      );
    },
  );
}
