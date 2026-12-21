import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';

void main() {
  group('TextNarrativeStageParser (#8-#11)', () {
    test('fast-path returns plain prose when no whitelist tags exist', () {
      const raw = '普通正文，包含 1 < 2 与 <未知标签> 不受影响。';
      expect(TextNarrativeStageParser.containsStageMarkup(raw), isFalse);
      final doc = TextNarrativeStageParser.parse(raw);
      expect(doc.hasStageMarkup, isFalse);
      expect(doc.blocks.length, 1);
      expect(doc.blocks.first, isA<TextStageProseBlock>());
      expect(TextNarrativeStageParser.stripNarrativeStageMarkup(raw), raw);
    });

    test('parses nested <say>, <pace>, <pause/>, <tx>, and inline markdown', () {
      const markup = '''
黑曜石大厅的穹顶裂开一道赤红缝隙。

<say name="特莉波卡" tone="#DC2626" fx="glow" sub="终末审判" icon="eye" tintSpeech="true">
<pace v="slow">死与恶衔接黑暗之环。</pace><pause ms="50"/>
<pace v="instant"><tx color="#EF4444" size="xl" font="serif" fx="tremor">**不要回头。**</tx></pace>
</say>

<tx color="muted" size="sm" fx="whisper">（镜面雾气散开。）</tx>
''';
      final doc = TextNarrativeStageParser.parse(markup);
      expect(doc.hasStageMarkup, isTrue);
      expect(doc.blocks.length, 3);
      expect(doc.blocks[0], isA<TextStageProseBlock>());
      final say = doc.blocks[1] as TextStageSayBlock;
      expect(say.name, '特莉波卡');
      expect(say.tone, '#DC2626');
      expect(say.fx, TextStageSayFx.glow);
      expect(say.sub, '终末审判');
      expect(say.icon, 'eye');
      expect(say.tintSpeech, isTrue);

      final pauses = say.ops.whereType<TextStagePauseOp>().toList();
      expect(pauses.length, 1);
      expect(pauses.first.ms, 150); // clamped from 50 -> 150

      final texts = say.ops.whereType<TextStageTextOp>().toList();
      expect(texts.any((t) => t.pace == TextStagePace.slow), isTrue);
      final climax = texts.firstWhere((t) => t.text == '不要回头。');
      expect(climax.pace, TextStagePace.instant);
      expect(climax.style.bold, isTrue);
      expect(climax.style.color, '#EF4444');
      expect(climax.style.size, TextStageSize.xl);
      expect(climax.style.font, TextStageFont.serif);
      expect(climax.style.fx, TextStageTextFx.tremor);

      final tailBlock = doc.blocks[2] as TextStageProseBlock;
      final whisper = tailBlock.ops.whereType<TextStageTextOp>().first;
      expect(whisper.style.fx, TextStageTextFx.whisper);
      expect(whisper.style.color, 'muted');
      expect(whisper.style.size, TextStageSize.sm);
    });

    test('clamps extreme <pause/> durations safely to 150..2000ms', () {
      const markup = '前<pause ms="999999"/>后<pause ms="10"/>尾';
      final doc = TextNarrativeStageParser.parse(markup);
      final pauses = doc.blocks.first.ops.whereType<TextStagePauseOp>().toList();
      expect(pauses.map((p) => p.ms).toList(), [2000, 150]);
    });

    test('streaming mode withholds unclosed whitelist tags and opens live unclosed <say>', () {
      const midTag = '灯光暗下去了。<tx color="#DC26';
      final res = TextNarrativeStageParser.stripUnclosedStreamingTail(midTag);
      expect(res.withheldTail, isTrue);
      expect(res.safeText, '灯光暗下去了。');

      // Long rich <cue ... style="..." fx="..." (110+ chars) is cleanly withheld mid-stream
      const richCueTail =
          '阴影退去。<cue id="chenyan" pose="action" expr="smirk" slot="rb" style="silhouette" kine="lean_in" fx="flash_in"';
      final richRes = TextNarrativeStageParser.stripUnclosedStreamingTail(richCueTail);
      expect(richRes.withheldTail, isTrue);
      expect(richRes.safeText, '阴影退去。');

      // Non-whitelist or >224 chars never deadlocks
      final longUnclosed = '前文<tx ${'a' * 240}';
      final longRes = TextNarrativeStageParser.stripUnclosedStreamingTail(longUnclosed);
      expect(longRes.withheldTail, isFalse);
      expect(longRes.safeText, longUnclosed);

      // Unclosed <say> opens immediately mid-stream!
      const liveSay = '<say name="阿柊" tone="#60A5FA" fx="mist">新人，听得到<pace v="fa';
      final doc = TextNarrativeStageParser.parse(liveSay, streaming: true);
      expect(doc.hasUnclosedTail, isTrue);
      expect(doc.blocks.length, 1);
      final say = doc.blocks.first as TextStageSayBlock;
      expect(say.name, '阿柊');
      expect(say.fx, TextStageSayFx.mist);
      final spoken = say.ops.whereType<TextStageTextOp>().map((e) => e.text).join();
      expect(spoken, '新人，听得到');
    });

    test('stripNarrativeStageMarkup produces clean book text and accurate word count', () {
      const markup = '''
门厅一片寂静。

<say name="特莉波卡" tone="#DC2626" fx="glow">
<pace v="slow">死与恶衔接黑暗之环。</pace><pause ms="500"/>
</say>
''';
      final clean = TextNarrativeStageParser.stripNarrativeStageMarkup(markup);
      expect(clean, contains('特莉波卡：'));
      expect(clean, contains('死与恶衔接黑暗之环。'));
      expect(clean, isNot(contains('<say')));
      expect(clean, isNot(contains('<pace')));
      expect(clean, isNot(contains('<pause')));

      final now = DateTime(2026, 12, 10);
      final story = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: 't',
        blocks: [
          TextStoryBlock(
            id: 'b1',
            source: TextBlockSource.ai,
            branches: const [markup],
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      expect(story.totalCharacters, clean.length);
      expect(story.excerpt, isNot(contains('<say')));
      // Official NAI stories never strip literal angle-bracket prose
      final officialStory = story.copyWith(engine: TextStoryEngine.officialNai);
      expect(officialStory.totalCharacters, markup.length);
    });

    test('nextRevealStep honors slow/pause/instant pacing and global speed', () {
      const markup =
          '<pace v="slow">慢</pace><pause ms="500"/><pace v="instant">瞬出！</pace>';
      final doc = TextNarrativeStageParser.parse(markup);
      final consumed = <int>{};

      // Step 1: 1 slow char
      final s1 = TextNarrativeStageParser.nextRevealStep(
        doc,
        revealedRunes: 0,
        consumedPauses: consumed,
        speed: TextRevealSpeed.normal,
      )!;
      expect(s1.nextVisibleRunes, 1);
      expect(s1.delayMs, 92);

      // Step 2: pause at boundary
      final s2 = TextNarrativeStageParser.nextRevealStep(
        doc,
        revealedRunes: 1,
        consumedPauses: consumed,
        speed: TextRevealSpeed.normal,
      )!;
      expect(s2.isPause, isTrue);
      expect(s2.delayMs, 500);
      expect(s2.consumedPauseIndex, isNotNull);
      consumed.add(s2.consumedPauseIndex!);

      // Step 3: instant burst reveals entire "瞬出！" in one jump
      final s3 = TextNarrativeStageParser.nextRevealStep(
        doc,
        revealedRunes: 1,
        consumedPauses: consumed,
        speed: TextRevealSpeed.normal,
      )!;
      expect(s3.nextVisibleRunes, doc.totalVisibleRunes);
      expect(s3.activePace, TextStagePace.instant);

      // Global instant mode finishes immediately from 0
      final instant = TextNarrativeStageParser.nextRevealStep(
        doc,
        revealedRunes: 0,
        consumedPauses: <int>{},
        speed: TextRevealSpeed.instant,
      )!;
      expect(instant.nextVisibleRunes, doc.totalVisibleRunes);
      expect(instant.delayMs, 0);
    });

    test('nextRevealStep coalesces contiguous newlines into a single step without crossing pauses', () {
      final doc = TextNarrativeStageParser.parse('甲\n\n乙');
      final step1 = TextNarrativeStageParser.nextRevealStep(
        doc,
        revealedRunes: 0,
        consumedPauses: <int>{},
        speed: TextRevealSpeed.normal,
      )!;
      expect(step1.nextVisibleRunes, 1); // '甲'
      final step2 = TextNarrativeStageParser.nextRevealStep(
        doc,
        revealedRunes: 1,
        consumedPauses: <int>{},
        speed: TextRevealSpeed.normal,
      )!;
      // Skips "\n\n" and steps straight onto '乙' in one transition
      expect(step2.nextVisibleRunes, doc.totalVisibleRunes);

      // Does not swallow a <pause/> placed after newlines
      final pausedDoc = TextNarrativeStageParser.parse(
        '甲\n\n<pause ms="400"/>乙',
      );
      final p1 = TextNarrativeStageParser.nextRevealStep(
        pausedDoc,
        revealedRunes: 1,
        consumedPauses: <int>{},
        speed: TextRevealSpeed.normal,
      )!;
      expect(p1.nextVisibleRunes, 3); // stops right before <pause/>
      final p2 = TextNarrativeStageParser.nextRevealStep(
        pausedDoc,
        revealedRunes: 3,
        consumedPauses: <int>{},
        speed: TextRevealSpeed.normal,
      )!;
      expect(p2.isPause, isTrue);
    });

    test('TextReadingPrefs roundtrips textRevealSpeed and enableStageFx', () {
      const prefs = TextReadingPrefs(
        textRevealSpeed: TextRevealSpeed.slow,
        enableStageFx: false,
      );
      final roundtrip = TextReadingPrefs.fromJson(prefs.toJson());
      expect(roundtrip.textRevealSpeed, TextRevealSpeed.slow);
      expect(roundtrip.enableStageFx, isFalse);

      // Legacy JSON with old showProvenance key loads cleanly
      final legacy = TextReadingPrefs.fromJson(const {
        'showProvenance': false,
        'fontSize': 16,
      });
      expect(legacy.fontSize, 16);
      expect(legacy.textRevealSpeed, TextRevealSpeed.normal);
      expect(legacy.enableStageFx, isTrue);
    });
  });
}
