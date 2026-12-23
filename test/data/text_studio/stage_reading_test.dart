import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';

void main() {
  TextStoryBlock block(String value, {int branch = 0}) => TextStoryBlock(
    id: 'text',
    source: TextBlockSource.ai,
    branches: [value, value],
    branchIndex: branch,
    createdAt: DateTime(2026),
  );
  test(
    'player speech is quoted once, and player text cannot run stage cues',
    () {
      final speech = block('听见了吗？').copyWith(source: TextBlockSource.sayAction);
      expect(StageScore(speech, playerName: '林深').lines.single.text, '「听见了吗？」');
      final quoted = speech.copyWith(branches: const ['「听见了吗？」']);
      expect(StageScore(quoted).lines.single.text, '「听见了吗？」');
      final input = block(
        '<bgm id="alarm"/><cue id="a"/>走向船头',
      ).copyWith(source: TextBlockSource.doAction);
      final script = StageScore(input, playerName: '林深');
      expect(script.lines.single.name, '林深');
      expect(script.lines.single.text, input.activeText);
      expect(script.through(0, 1000), isEmpty);
      expect(script.lines.single.visibleText(4), '<bgm');
      final short = StageScore(block('嗯。')).lines.single;
      final long = StageScore(block('在港口等我，记得带上船票。')).lines.single;
      expect(
        long.autoDelay(instant: false),
        greaterThan(short.autoDelay(instant: false)),
      );
      expect(
        long.autoDelay(instant: true),
        greaterThan(long.autoDelay(instant: false)),
      );
    },
  );
  test(
    'an inline quoted name stays with its sentence, even across style changes',
    () {
      const words = '她从我手里借走刻着「小」的那把勺子。';
      const line = '「老师说“慢一点”，你忘了？」';
      final source = block('她从我手里借走刻着「<tx size="xl">小</tx>」的那把勺子。$line灯亮了。');
      final story = StageScore(source);
      expect(story.lines.map((e) => e.text), [words, line, '灯亮了。']);
      expect(story.locate(words.indexOf('的那把')), 0);
      expect(story.locate(words.length), 1);
      expect(StageScore(block('「等我」「好」')).lines.map((e) => e.text), [
        '「等我」',
        '「好」',
      ]);
      expect(StageScore(block('“别松手！”她喊。')).lines.map((e) => e.text), [
        '“别松手！”',
        '她喊。',
      ]);
      expect(
        StageScore(
          block('把「小」的那把递给她。').copyWith(source: TextBlockSource.doAction),
        ).lines.single.text,
        '把「小」的那把递给她。',
      );
    },
  );
  test(
    'stage needs an opt-in and a global change keeps each existing place',
    () {
      final story = TextStory(
        id: 'plain',
        title: '雾港',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      for (final prefs in [
        const TextReadingPrefs(),
        TextReadingPrefs.fromJson(const {}),
        TextReadingPrefs.fromJson(const {'stageForNew': false}),
        TextReadingPrefs.fromJson(const {'stageForNew': 'true'}),
      ]) {
        expect(prefs.newSession(story).plays(story), isFalse);
        expect(prefs.enableStageFx, isTrue);
        expect(prefs.stagePlaces, isEmpty);
      }
      const mark = StagePlace(block: 'b', offset: 9, world: 'afterTheEbb');
      final legacy = TextReadingPrefs.fromJson({
        'stagePlaces': {'plain': mark.toJson()},
      });
      final next = story.copyWith(id: 'another');
      expect(legacy.plays(story), isTrue);
      expect(legacy.newSession(next).plays(next), isFalse);
      final enabled = TextReadingPrefs.fromJson(
        legacy.copyWith(stageForNew: true).toJson(),
      );
      expect(enabled.newSession(next).plays(next), isTrue);
      final disabled = TextReadingPrefs.fromJson(
        enabled.copyWith(stageForNew: false).toJson(),
      );
      expect(disabled.newSession(next).plays(next), isFalse);
      expect(disabled.place(story.id).toJson(), mark.toJson());
    },
  );

  test(
    'opening choices and built-in cameras survive project, session, and portable JSON',
    () {
      final p = RpProject(title: 'Aurelia');
      p.openings.single.options['stageChoices'] = '登船\n「你是谁？」';
      p.backgrounds.add(
        const TextStageBackdropAsset(
          id: 'salon',
          name: 'Interior',
          world: 'afterTheEbb/alt',
          fileName: 'fallback.png',
        ),
      );
      p.openings.single.lines.single
        ..text = 'One.\nTwo.'
        ..cues['bg'] = 'salon';
      final copy = RpProject.decode(p.encode());
      final s = buildRpSession(
        copy,
        0,
        (work: 'rp_ebb', edition: 2),
        'id',
        null,
        'local',
      ).story;
      expect(s.suggestions.map((v) => v.mode), [
        TextComposerMode.doAction,
        TextComposerMode.sayAction,
      ]);
      expect(s.suggestions.last.text, '「你是谁？」');
      final restored = TextStory.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(restored.stageBackdrops.single.world, 'afterTheEbb/alt');
      expect(restored.visibleChoices(false).map((e) => e.text), [
        '登船',
        '「你是谁？」',
      ]);
      final cg = restored.stageBackdrops.single.copyWith(world: '', cg: true);
      expect(TextStageBackdropAsset.tryFromJson(cg.toJson()), cg);
      expect(
        TextStageBackdropAsset.tryFromJson({...cg.toJson()}..remove('cg'))!.cg,
        isFalse,
      );
      expect(restored.stageState.visualStage.bgId, 'salon');
      final old = TextReadingPrefs.fromJson(const {});
      expect(old.plays(restored), isFalse);
      // Even a game with artwork, a camera and choices starts in chat.
      expect(old.newSession(restored).plays(restored), isFalse);
      final now = old.copyWith(stageForNew: true).newSession(restored);
      expect(now.plays(restored), isTrue);
      expect(
        now.plays(restored.copyWith(engine: TextStoryEngine.officialNai)),
        isFalse,
      );
      expect(now.plays(restored.copyWith(mode: TextStoryMode.story)), isFalse);
      final newDefault = now.copyWith(stageForNew: false);
      expect(newDefault.plays(restored), isTrue);
      expect(
        newDefault
            .newSession(restored.copyWith(id: 'next'))
            .plays(restored.copyWith(id: 'next')),
        isFalse,
      );
    },
  );
  test(
    'unread backgrounds, effects and music cannot leak across a zero-width break',
    () {
      const scenes = [
        TextStageBackdropAsset(id: 'sea', name: 'Sea', fileName: 'a'),
        TextStageBackdropAsset(id: 'cabin', name: 'Cabin', fileName: 'b'),
      ];
      final s = StageScore(
        block(
          '<bg id="sea"/><amb id="wind"/><say name="A">海。真的？</say>\n<bg id="cabin"/><bgm id="keys"/><say name="B"><sfx id="tick"/>你好。</say>',
        ),
      );
      expect(s.lines.map((p) => p.text), ['海。', '真的？', '你好。']);
      expect(s.lines.map((p) => p.name), ['A', 'A', 'B']);
      StageFrame at(int i) {
        final frame = StageFrame(TextStageVisualSnapshot.empty, [], null);
        for (final op in s.through(i, s.lines[i].length)) {
          frame.apply(op, [], scenes);
        }
        return frame;
      }

      expect(at(1).visual.bgId, 'sea');
      expect(at(1).bgm, isNull);
      expect(at(1).amb.single.id, 'wind');
      expect(s.through(1, 999).whereType<TextStageSfxOp>(), isEmpty);
      expect(at(2).bgm!.id, 'keys');
      expect(at(2).visual.bgId, 'cabin');
      expect(s.through(2, 0).whereType<TextStageSfxOp>().single.id, 'tick');
    },
  );
  test('hold open markup, preserve readable prefixes, styles and unicode', () {
    final s = StageScore(
      block('<say name="A">first</say><say name="A">unfinished<cu'),
      streaming: true,
    );
    expect(s.lines.map((e) => e.text), ['first']);
    final source = block('「海🌊。」<tx size="xl">NaN</tx>');
    final script = StageScore(source, columns: 9);
    expect(script.lines.first.text, '「海🌊。」');
    expect(script.lines.map((e) => e.text).join(), '「海🌊。」NaN');
    expect(
      script.lines.last.ops.whereType<TextStageTextOp>().last.style.size,
      TextStageSize.xl,
    );
    for (final (i, line) in script.lines.indexed) {
      expect(script.locate(line.start), i);
    }
  });
  test(
    'bookmarks are branch and content bound, no transcript goes in preferences',
    () {
      final b = block('draft text 你好。');
      final pos = StagePlace(
        block: b.id,
        signature: StagePlace.stamp(b),
        offset: 4,
        revealed: 2,
        world: 'afterTheEbb',
      );
      final s = jsonEncode(
        const TextReadingPrefs().withPlace('s', pos).toJson(),
      );
      expect(s, isNot(contains('draft text')));
      final read = TextReadingPrefs.fromJson(
        jsonDecode(s) as Map<String, dynamic>,
      ).place('s');
      expect(read.matches(b), isTrue);
      expect(read.matches(block('edited')), isFalse);
      expect(read.matches(block(b.activeText, branch: 1)), isFalse);
      expect(read.offset, 4);
      expect(read.revealed, 2);
      expect(read.world, 'afterTheEbb');
    },
  );
}
