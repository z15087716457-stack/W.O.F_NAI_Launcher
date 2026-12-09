import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';

void main() {
  TextStory makeStory(
    List<String> proseTexts, {
    int loreTokenBudget = 0,
    int loreScanDepth = 6,
    bool loreRecursiveScanning = true,
    String characterName = '雨宫澄',
  }) {
    final now = DateTime(2026, 12, 9);
    return TextStory(
      id: 'story_1',
      mode: TextStoryMode.adventure,
      title: '汐见町的夏天',
      engine: TextStoryEngine.thirdParty,
      characterName: characterName,
      loreTokenBudget: loreTokenBudget,
      loreScanDepth: loreScanDepth,
      loreRecursiveScanning: loreRecursiveScanning,
      blocks: [
        for (var i = 0; i < proseTexts.length; i++)
          TextStoryBlock(
            id: 'blk_$i',
            source: i.isEven ? TextBlockSource.ai : TextBlockSource.doAction,
            branches: [proseTexts[i]],
            createdAt: now.add(Duration(minutes: i)),
          ),
      ],
      createdAt: now,
      updatedAt: now,
    );
  }

  TextLorebookEntry makeLore({
    required String id,
    required String name,
    List<String> keys = const [],
    List<String> secondaryKeys = const [],
    LorebookSelectiveLogic selectiveLogic = LorebookSelectiveLogic.andAny,
    String category = LorebookCategories.uncategorized,
    LorebookTriggerMode triggerMode = LorebookTriggerMode.keyword,
    String content = 'detail',
    bool enabled = true,
    bool caseSensitive = false,
    bool matchWholeWords = false,
    bool useRegex = false,
    int priority = 100,
    int sticky = 0,
    int cooldown = 0,
    int delay = 0,
    bool excludeRecursion = false,
    bool preventRecursion = false,
    bool delayUntilRecursion = false,
    bool? highlightInProse,
  }) => TextLorebookEntry(
    id: id,
    name: name,
    keys: keys,
    secondaryKeys: secondaryKeys,
    selectiveLogic: selectiveLogic,
    category: category,
    triggerMode: triggerMode,
    content: content,
    enabled: enabled,
    storyId: 'story_1',
    caseSensitive: caseSensitive,
    matchWholeWords: matchWholeWords,
    useRegex: useRegex,
    priority: priority,
    sticky: sticky,
    cooldown: cooldown,
    delay: delay,
    excludeRecursion: excludeRecursion,
    preventRecursion: preventRecursion,
    delayUntilRecursion: delayUntilRecursion,
    highlightInProse: highlightInProse,
  );

  group('TextLorebookEvaluator', () {
    test('constant and manual trigger modes behave deterministically', () {
      final story = makeStory(['海风吹过防波堤。']);
      final lore = [
        makeLore(
          id: 'const_rule',
          name: '潮声规则',
          triggerMode: LorebookTriggerMode.constant,
          category: '规则',
          content: '世界存在听不见的潮声。',
        ),
        makeLore(
          id: 'manual_only',
          name: '隐藏真相',
          keys: ['海风'],
          triggerMode: LorebookTriggerMode.manual,
          content: '绝不自动触发。',
        ),
      ];
      final result = TextLorebookEvaluator.evaluate(
        story: story,
        availableLorebooks: lore,
      );
      expect(result.active.map((e) => e.entry.id), ['const_rule']);
      expect(result.active.first.reason, LorebookHitReason.constant);
      expect(lore.first.shouldHighlightInProse, isFalse);
    });

    test('supports all 4 selectiveLogic modes with secondaryKeys', () {
      final story = makeStory(['夜里你在旧书店门口遇见黑猫。']);
      final entries = [
        makeLore(
          id: 'and_any',
          name: 'andAny',
          keys: ['旧书店'],
          secondaryKeys: ['黑猫', '灯塔'],
          selectiveLogic: LorebookSelectiveLogic.andAny,
        ),
        makeLore(
          id: 'and_all_fail',
          name: 'andAllFail',
          keys: ['旧书店'],
          secondaryKeys: ['黑猫', '灯塔'],
          selectiveLogic: LorebookSelectiveLogic.andAll,
        ),
        makeLore(
          id: 'and_all_ok',
          name: 'andAllOk',
          keys: ['旧书店'],
          secondaryKeys: ['黑猫', '夜里'],
          selectiveLogic: LorebookSelectiveLogic.andAll,
        ),
        makeLore(
          id: 'not_any_ok',
          name: 'notAnyOk',
          keys: ['旧书店'],
          secondaryKeys: ['暴雨', '灯塔'],
          selectiveLogic: LorebookSelectiveLogic.notAny,
        ),
        makeLore(
          id: 'not_any_fail',
          name: 'notAnyFail',
          keys: ['旧书店'],
          secondaryKeys: ['黑猫', '灯塔'],
          selectiveLogic: LorebookSelectiveLogic.notAny,
        ),
        makeLore(
          id: 'not_all_ok',
          name: 'notAllOk',
          keys: ['旧书店'],
          secondaryKeys: ['黑猫', '灯塔'],
          selectiveLogic: LorebookSelectiveLogic.notAll,
        ),
        makeLore(
          id: 'not_all_fail',
          name: 'notAllFail',
          keys: ['旧书店'],
          secondaryKeys: ['黑猫', '夜里'],
          selectiveLogic: LorebookSelectiveLogic.notAll,
        ),
      ];

      final res = TextLorebookEvaluator.evaluate(
        story: story,
        availableLorebooks: entries,
      );
      expect(
        res.active.map((a) => a.entry.id).toSet(),
        {'and_any', 'and_all_ok', 'not_any_ok', 'not_all_ok'},
      );
    });

    test('supports regex, whole-word, caseSensitive and malformed regex safety', () {
      final story = makeStory(['The Hero found a cat near 17:47.']);
      final entries = [
        makeLore(
          id: 'rx_ok',
          name: 'clock',
          keys: [r'/\b17:\d{2}\b/'],
          useRegex: true,
        ),
        makeLore(
          id: 'rx_bad',
          name: 'broken',
          keys: [r'/[unclosed/'],
          useRegex: true,
        ),
        makeLore(
          id: 'whole_fail',
          name: 'wholeFail',
          keys: ['her'],
          matchWholeWords: true,
        ),
        makeLore(
          id: 'whole_ok',
          name: 'wholeOk',
          keys: ['cat'],
          matchWholeWords: true,
        ),
        makeLore(
          id: 'case_fail',
          name: 'caseFail',
          keys: ['hero'],
          caseSensitive: true,
        ),
        makeLore(
          id: 'case_ok',
          name: 'caseOk',
          keys: ['Hero'],
          caseSensitive: true,
        ),
      ];

      final res = TextLorebookEvaluator.evaluate(
        story: story,
        availableLorebooks: entries,
      );
      expect(
        res.active.map((a) => a.entry.id).toSet(),
        {'rx_ok', 'whole_ok', 'case_ok'},
      );
    });

    test('2-level recursion honors exclude/prevent/delayUntilRecursion flags', () {
      final story = makeStory(['坡道上有一家旧书店。']);
      final entries = [
        makeLore(
          id: 'l0_store',
          name: '旧书店',
          keys: ['旧书店'],
          content: '店主是雨宫澄。',
        ),
        makeLore(
          id: 'l1_sumi',
          name: '雨宫澄',
          keys: ['雨宫澄'],
          content: '她曾保管银钥匙。',
        ),
        makeLore(
          id: 'l2_key',
          name: '银钥匙',
          keys: ['银钥匙'],
          delayUntilRecursion: true,
          content: '能打开钟楼配重井。',
        ),
        makeLore(
          id: 'l3_too_deep',
          name: '配重井',
          keys: ['配重井'],
          content: '超出 2 层递归上限，不应激活。',
        ),
        makeLore(
          id: 'l1_excluded',
          name: '被排除递归',
          keys: ['雨宫澄'],
          excludeRecursion: true,
          content: '禁止递归拉出。',
        ),
        makeLore(
          id: 'l0_blocker',
          name: '阻断卡',
          keys: ['坡道'],
          preventRecursion: true,
          content: '提及隐藏暗号X99。',
        ),
        makeLore(
          id: 'l1_blocked',
          name: '暗号目标',
          keys: ['隐藏暗号X99'],
          content: '不应被 preventRecursion 词条拉出。',
        ),
      ];

      final res = TextLorebookEvaluator.evaluate(
        story: story,
        availableLorebooks: entries,
      );
      expect(
        res.active.map((a) => a.entry.id).toSet(),
        {'l0_store', 'l0_blocker', 'l1_sumi', 'l2_key'},
      );
      final keyHit = res.activeFor('l2_key')!;
      expect(keyHit.reason, LorebookHitReason.recursion);
      expect(keyHit.recursionDepth, 2);
      expect(keyHit.sourceEntryName, '雨宫澄');
    });

    test('deterministic sticky -> cooldown -> rewind history replay', () {
      final entry = makeLore(
        id: 'storm',
        name: '雷暴预警',
        keys: ['雷声'],
        sticky: 2,
        cooldown: 2,
        content: '暴雨将至。',
      );
      // Turn 0 triggers keyword ("雷声") via current user action; Turns 1..2 stay sticky;
      // Turns 3..4 enter cooldown; Turn 5 ready again.
      final sTurn0 = makeStory([], loreScanDepth: 1);
      final r0 = TextLorebookEvaluator.evaluate(
        story: sTurn0,
        availableLorebooks: [entry],
        extraScanText: '远方传来雷声。',
      );
      expect(r0.activeFor('storm')?.reason, LorebookHitReason.keyword);

      // Next turn after "远方传来雷声。" was committed (block 0): sticky remaining 2 -> active via sticky!
      final sTurn1 = makeStory(['远方传来雷声。'], loreScanDepth: 1);
      final r1 = TextLorebookEvaluator.evaluate(
        story: sTurn1,
        availableLorebooks: [entry],
      );
      expect(r1.activeFor('storm')?.reason, LorebookHitReason.sticky);
      expect(r1.activeFor('storm')?.stickyRemaining, 2);

      // Turn 2 with unrelated text: sticky remaining 1 -> still active via sticky!
      final sTurn2 = makeStory(['远方传来雷声。', '街道安静无风。'], loreScanDepth: 1);
      final r2 = TextLorebookEvaluator.evaluate(
        story: sTurn2,
        availableLorebooks: [entry],
      );
      expect(r2.activeFor('storm')?.reason, LorebookHitReason.sticky);
      expect(r2.activeFor('storm')?.stickyRemaining, 1);

      // Turn 3 (after 2 sticky turns expired): enters cooldown even if keyword appears!
      final sCooldown = makeStory(
        ['远方传来雷声。', '无风1', '无风2', '又听见雷声。'],
        loreScanDepth: 1,
      );
      final rCool = TextLorebookEvaluator.evaluate(
        story: sCooldown,
        availableLorebooks: [entry],
      );
      expect(rCool.activeFor('storm'), isNull);
      expect(rCool.skippedFor('storm')?.reason, LorebookSkipReason.cooldown);

      // Rewind back to turn 2 -> sticky is cleanly restored with zero dirty persisted state!
      final rRewound = TextLorebookEvaluator.evaluate(
        story: sTurn2,
        availableLorebooks: [entry],
      );
      expect(rRewound.activeFor('storm')?.reason, LorebookHitReason.sticky);
    });

    test('delay and loreTokenBudget trim lower priority entries cleanly', () {
      final story = makeStory(['海边 钟楼 灯塔'], loreTokenBudget: 15);
      final entries = [
        makeLore(
          id: 'delayed',
          name: '延迟伏笔',
          keys: ['海边'],
          delay: 3,
          content: '开局前3段不触发',
        ),
        makeLore(
          id: 'high_prio',
          name: '高优先级',
          keys: ['钟楼'],
          priority: 200,
          content: '短内容A',
        ),
        makeLore(
          id: 'low_prio',
          name: '低优先级',
          keys: ['灯塔'],
          priority: 10,
          content: List.filled(40, '长设定内容').join('，'),
        ),
      ];
      final res = TextLorebookEvaluator.evaluate(
        story: story,
        availableLorebooks: entries,
      );
      expect(res.active.map((a) => a.entry.id), ['high_prio']);
      expect(res.skippedFor('delayed')?.reason, LorebookSkipReason.delayed);
      expect(
        res.skippedFor('low_prio')?.reason,
        LorebookSkipReason.budget,
      );
    });
  });

  group('TextStudioMacroExpander & TextRegexApplier', () {
    test('expands {{user}} and {{char}} case-insensitively', () {
      final now = DateTime(2026, 12, 9);
      final persona = TextPersona(
        id: 'p1',
        name: '苍羽澪',
        createdAt: now,
        updatedAt: now,
      );
      final story = makeStory(['hi'], characterName: '雨宫澄');
      final exp = TextStudioMacroExpander.forStory(story, persona: persona);
      expect(
        exp.expand('{{USER}} 向 {{Char}} 点了点头。'),
        '苍羽澪 向 雨宫澄 点了点头。',
      );
    });

    test('applies displayOnly vs onCommit regex rules safely', () {
      const rules = [
        TextRegexRule(
          id: 'r1',
          name: 'hide status',
          pattern: r'<status>[\s\S]*?</status>',
          stage: TextRegexStage.displayOnly,
        ),
        TextRegexRule(
          id: 'r2',
          name: 'broken regex',
          pattern: r'[unclosed',
          stage: TextRegexStage.displayOnly,
        ),
        TextRegexRule(
          id: 'r3',
          name: 'strip ooc',
          pattern: r'\[OOC:[^\]]*\]',
          stage: TextRegexStage.onCommit,
        ),
      ];
      const raw = '正文开始。<status>HP 100</status>[OOC: note]正文结束。';
      expect(
        TextRegexApplier.apply(raw, rules, stage: TextRegexStage.displayOnly),
        '正文开始。[OOC: note]正文结束。',
      );
      expect(
        TextRegexApplier.apply(raw, rules, stage: TextRegexStage.onCommit),
        '正文开始。<status>HP 100</status>正文结束。',
      );
    });
  });

  group('B10-3 LorebookCategories 3-tier icon resolution', () {
    test('resolves entry icon > custom category icon > default icon > book', () {
      const customIcons = {'PTQ特殊异常': 'anomaly', '地点': 'torii'};
      expect(
        LorebookCategories.resolveCategoryIcon('角色', customIcons: customIcons),
        'person',
      );
      expect(
        LorebookCategories.resolveCategoryIcon('地点', customIcons: customIcons),
        'torii',
      );
      expect(
        LorebookCategories.resolveCategoryIcon(
          'PTQ特殊异常',
          customIcons: customIcons,
        ),
        'anomaly',
      );
      expect(
        LorebookCategories.resolveCategoryIcon('未知自定义分类'),
        'tag',
      );

      final customEntry = makeLore(
        id: 'e1',
        name: '苍羽澪',
        category: '角色',
      ).copyWith(iconName: 'feather');
      expect(
        LorebookCategories.resolveEntryIcon(
          customEntry,
          categoryIcons: customIcons,
        ),
        'feather',
      );

      final inheritedEntry = makeLore(
        id: 'e2',
        name: 'PTQ-017',
        category: 'PTQ特殊异常',
      );
      expect(
        LorebookCategories.resolveEntryIcon(
          inheritedEntry,
          categoryIcons: customIcons,
        ),
        'anomaly',
      );

      final uncategorized = makeLore(
        id: 'e3',
        name: '随记',
        category: '',
      );
      expect(
        LorebookCategories.resolveEntryIcon(
          uncategorized,
          categoryIcons: customIcons,
        ),
        'book',
      );

      expect(
        LorebookCategories.normalizeIconMap({
          ' 角色 ': ' person ',
          '': 'book',
          '地点': '   ',
        }),
        {'角色': 'person'},
      );
    });
  });
}
