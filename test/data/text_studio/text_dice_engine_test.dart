import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';

void main() {
  group('TextDiceEngine unrestricted evaluation & odds', () {
    test('handles standard 1d20, advantage 2d20kh1, disadvantage 2d20kl1', () {
      final checkAdv = TextPendingRollCheck(
        id: 'chk_adv',
        label: '敏捷 · 撬锁',
        expr: '2d20kh1',
        style: TextRollCheckStyle.crest,
        compare: TextRollCompareMode.gte,
        dc: 14,
        modifiers: const [
          TextDiceModifier(label: '万能撬锁器', value: 3),
          TextDiceModifier(label: '潮湿打滑', value: -1),
        ],
        createdAt: DateTime(2026, 12, 9),
      );
      final res = TextDiceEngine.evaluate(
        checkAdv,
        random: math.Random(42),
      );
      expect(res.rolls, isNotNull);
      expect(res.rolls!.length, 2);
      expect(res.kept!.length, 1);
      expect(res.kept!.first, math.max(res.rolls![0], res.rolls![1]));
      expect(res.total, res.kept!.first + 2);
      // 2d20kh1 + 2 >= 14 => raw >= 12 => P = 1 - (11/20)^2 = 0.6975
      expect(checkAdv.estimatedWinProbability, closeTo(0.6975, 1e-4));
    });

    test('handles COC percentile 1d100 with hard & extreme tiers', () {
      final check = TextPendingRollCheck(
        id: 'chk_coc',
        label: '侦查',
        expr: '1d100',
        compare: TextRollCompareMode.lte,
        dc: 65,
        cocTiers: true,
        createdAt: DateTime(2026, 12, 9),
      );
      expect(check.estimatedWinProbability, closeTo(0.65, 1e-4));
      expect(check.horizonThresholdFraction, closeTo(0.65, 1e-4));
      final res = TextDiceEngine.evaluate(check, random: math.Random(7));
      expect(res.rolls!.single, inInclusiveRange(1, 100));
    });

    test('handles 2d6 tiered (fail / partial / full) & dice pool 5d6>=5', () {
      final tiered = TextPendingRollCheck(
        id: 'chk_2d6',
        label: '说服',
        expr: '2d6+1',
        compare: TextRollCompareMode.tiered,
        dc: 10,
        partialDc: 7,
        createdAt: DateTime(2026, 12, 9),
      );
      final resT = TextDiceEngine.evaluate(tiered, random: math.Random(1));
      expect(resT.rolls!.length, 2);
      expect(resT.exprConstant, 1);
      expect(resT.total, resT.rawSum + 1);

      final pool = TextPendingRollCheck(
        id: 'chk_pool',
        label: '暗影骰池',
        expr: '5d6>=5',
        compare: TextRollCompareMode.pool,
        dc: 2,
        createdAt: DateTime(2026, 12, 9),
      );
      final resP = TextDiceEngine.evaluate(pool, random: math.Random(99));
      expect(resP.rolls!.length, 5);
      expect(resP.rawSum, resP.rolls!.where((v) => v >= 5).length);
      expect(resP.total, resP.rawSum);
    });

    test('evaluates extreme O(1) theatrical dice instantly without OOM', () {
      final deterministic = TextPendingRollCheck(
        id: 'chk_99m',
        label: '古神威压',
        expr: '99999999d1',
        style: TextRollCheckStyle.horizon,
        compare: TextRollCompareMode.gte,
        dc: 99999999,
        createdAt: DateTime(2026, 12, 9),
      );
      final resDet = TextDiceEngine.evaluate(
        deterministic,
        random: math.Random(3),
      );
      expect(resDet.deterministicOne, isTrue);
      expect(resDet.rolls, isNull);
      expect(resDet.total, 99999999);
      expect(resDet.verdict, TextRollVerdict.success);

      final massive = TextPendingRollCheck(
        id: 'chk_10k',
        label: '轨道轰炸',
        expr: '10000d6',
        compare: TextRollCompareMode.gte,
        dc: 35000,
        createdAt: DateTime(2026, 12, 9),
      );
      final resMass = TextDiceEngine.evaluate(massive, random: math.Random(5));
      expect(resMass.approxLarge, isTrue);
      expect(resMass.rolls, isNull);
      expect(resMass.total, inInclusiveRange(10000, 60000));

      final impossible = TextPendingRollCheck(
        id: 'chk_imp',
        label: '直视古神',
        expr: '1d20',
        compare: TextRollCompareMode.gte,
        dc: 99999999,
        modifiers: const [TextDiceModifier(label: '凡人理智', value: -10)],
        createdAt: DateTime(2026, 12, 9),
      );
      expect(impossible.isExtreme, isTrue);
      expect(impossible.estimatedWinProbability, 0.0);
      final resImp = TextDiceEngine.evaluate(
        impossible,
        random: math.Random(19),
      );
      expect(resImp.verdict.isPass, isFalse);
    });
  });

  group('TextActionDeck & TextStory serialization round-trip', () {
    test('round-trips deck size, soft overload, roll checks, and snapshots', () {
      final now = DateTime(2026, 12, 9, 23, 20);
      const deck = TextActionDeck(
        title: '破旧的背包',
        icon: 'pouch',
        tone: '#FF6B4A',
        size: TextActionDeckSize.sm,
        tabs: [
          TextActionTab(
            id: 'pack',
            title: '破旧的背包',
            icon: 'pouch',
            capacity: 2,
            items: [
              TextActionItem(
                id: 'm1',
                name: '受潮火柴盒',
                hint: '划亮三秒微光',
                icon: 'match',
                meta: '×3',
                verb: '划燃',
                discardable: true,
              ),
              TextActionItem(
                id: 'm2',
                name: '生锈铁管',
                icon: 'sword',
                meta: '钝器',
                discardable: true,
              ),
              TextActionItem(
                id: 'm3',
                name: '急救绷带',
                icon: 'bandage',
                meta: '×2',
                discardable: true,
              ),
            ],
          ),
        ],
      );

      expect(deck.isVisible, isTrue);
      expect(deck.isSingleTab, isTrue);
      expect(deck.hasOverCapacityTab, isTrue);
      expect(deck.tabs.first.overflowCount, 1);
      expect(deck.effectiveWidth, 324);

      final pending = TextPendingRollCheck(
        id: 'rc_1',
        label: '破庙求签',
        expr: '1d20',
        style: TextRollCheckStyle.lot,
        compare: TextRollCompareMode.gte,
        dc: 12,
        icon: 'talisman',
        tone: 'warn',
        createdAt: now,
      );
      final result = TextDiceEngine.evaluate(pending, random: math.Random(11));

      final story = TextStory(
        id: 'st_dice_1',
        mode: TextStoryMode.adventure,
        title: '山神庙',
        engine: TextStoryEngine.thirdParty,
        actionDeck: deck,
        initialActionDeck: deck,
        pendingRollCheck: pending,
        blocks: [
          TextStoryBlock(
            id: 'b_user',
            source: TextBlockSource.doAction,
            branches: const ['划燃一根火柴'],
            invokedActions: const [
              TextInvokedActionRef(
                tabId: 'pack',
                tabTitle: '破旧的背包',
                itemId: 'm1',
                name: '受潮火柴盒',
                icon: 'match',
                verb: '划燃',
                meta: '×3',
              ),
            ],
            discardedActions: const [
              TextDiscardedActionRef(
                tabId: 'pack',
                tabTitle: '破旧的背包',
                item: TextActionItem(id: 'm2', name: '生锈铁管', icon: 'sword'),
                originalIndex: 1,
              ),
            ],
            deckSnapshotAfter: deck,
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ai',
            source: TextBlockSource.ai,
            branches: const ['幽微火光映出斑驳泥像。'],
            rollChecks: [result],
            deckSnapshotAfter: deck,
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final restored = TextStory.fromJson(story.toJson());
      expect(restored.actionDeck?.title, '破旧的背包');
      expect(restored.actionDeck?.size, TextActionDeckSize.sm);
      expect(restored.actionDeck?.tabs.first.isOverCapacity, isTrue);
      expect(restored.pendingRollCheck?.style, TextRollCheckStyle.lot);
      expect(restored.blocks.first.invokedActions.single.name, '受潮火柴盒');
      expect(restored.blocks.first.discardedActions.single.item.name, '生锈铁管');
      expect(restored.blocks.last.rollChecks.single.total, result.total);
      expect(restored.blocks.last.deckSnapshotAfter?.tabs.first.items.length, 3);
    });
  });
}
