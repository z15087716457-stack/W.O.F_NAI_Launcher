import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _DiceDeckFakePiBridge implements TextStoryPiEngineBridge {
  final List<
    ({
      String storyId,
      String userInputText,
      List<TextInvokedActionRef> invokedActions,
      List<TextDiscardedActionRef> discardedActions,
      TextRollCheckResult? rollResultTrigger,
      TextActionDeck? deckAtCall,
    })
  >
  calls = [];
  int _seq = 0;

  void Function(TextStory story)? onBeforeReturn;

  @override
  Future<TextStoryPiTurnResult> runTurn({
    required TextStory story,
    required TextModelOption model,
    required List<TextLorebookEntry> availableLorebooks,
    required String userInputText,
    required bool isOpeningSeed,
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
    List<String> pendingEdits = const [],
    bool branchBeforeRun = false,
    String? branchParentEntryId,
    required void Function(TextStoryPiTurnEvent event) onEvent,
  }) async {
    _seq++;
    calls.add((
      storyId: story.id,
      userInputText: userInputText,
      invokedActions: List.unmodifiable(invokedActions),
      discardedActions: List.unmodifiable(discardedActions),
      rollResultTrigger: rollResultTrigger,
      deckAtCall: story.actionDeck,
    ));
    onBeforeReturn?.call(story);
    final reply = rollResultTrigger != null
        ? 'Resolved check #$_seq: ${rollResultTrigger.verdict.name}'
        : 'Narrative reply #$_seq';
    onEvent(TextStoryPiTurnEvent(textDelta: reply));
    return TextStoryPiTurnResult(
      text: reply,
      thinking: '',
      toolSteps: const [],
      sessionFile: '/fake/story_${story.id}.jsonl',
      userEntryId: 'u_$_seq',
      assistantEntryId: 'a_$_seq',
      contextTokens: 2048,
      contextWindow: 128000,
    );
  }

  @override
  Future<void> abort(String storyId) async {}

  @override
  Future<void> retryNow(String storyId, int retryId) async {}

  @override
  Future<void> branchTo({
    required TextStory story,
    required TextModelOption model,
    required String? entryId,
  }) async {}

  @override
  Future<TextStoryPiCompactionResult> compact({
    required TextStory story,
    required TextModelOption model,
    String? instructions,
  }) async => const TextStoryPiCompactionResult(entryId: 'c1', summary: 'ok');

  @override
  Future<({String entryId, String? parentEntryId})> updateCompaction({
    required TextStory story,
    required TextModelOption model,
    required String compactionEntryId,
    required String summary,
  }) async => (entryId: compactionEntryId, parentEntryId: null);

  @override
  Future<void> syncOptions({
    required TextStory story,
    required TextModelOption model,
    TextPersona? persona,
  }) async {}

  @override
  Future<void> closeStorySession(String storyId) async {}

  @override
  Future<void> dispose() async {}
}

Map<String, dynamic> _decodeToolResult(Map<String, dynamic> raw) {
  final content = raw['content'] as List;
  final text = (content.first as Map)['text'] as String;
  return jsonDecode(text) as Map<String, dynamic>;
}

void main() {
  group('TextStoryGmTools roll_check & deck_manage', () {
    test('roll_check handles interactive, auto visible/hidden, and extreme dice', () async {
      final now = DateTime(2026, 12, 9, 22, 0);
      var story = TextStory(
        id: 'story_dice',
        mode: TextStoryMode.adventure,
        title: '雾港夜行',
        engine: TextStoryEngine.thirdParty,
        createdAt: now,
        updatedAt: now,
      );
      final autoRolls = <TextRollCheckResult>[];
      final tools = TextStoryGmTools(
        storyId: story.id,
        readStory: (id) => id == story.id ? story : null,
        readLorebooks: () => const [],
        upsertBoardCard: (_, __, {position, afterId}) {},
        removeBoardCard: (_, __) => false,
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => throw UnimplementedError(),
        updateLorebook: (_) {},
        deleteLorebook: (_) {},
        setPendingRollCheck: (_, check) =>
            story = story.copyWith(pendingRollCheck: check),
        recordAutoRollResult: (_, res) => autoRolls.add(res),
        updateActionDeck: (_, deck) {
          story = story.copyWith(actionDeck: deck);
          return deck;
        },
        random: math.Random(42),
      );
      final cancel = NaiAgentCancellation();

      // 1. Interactive roll_check
      final interactiveRes = _decodeToolResult(
        await tools.execute('roll_check', {
          'mode': 'interactive',
          'style': 'crest',
          'expr': '2d20kh1',
          'modifiers': [
            {'label': '万能撬锁器', 'value': 3},
            {'label': '潮湿打滑', 'value': -1},
          ],
          'compare': 'gte',
          'dc': 14,
          'label': '敏捷 · 强行扭开生锈铁门',
          'icon': 'lockpick',
          'tone': 'accent',
        }, cancel),
      );
      expect(interactiveRes['ok'], isTrue);
      expect(interactiveRes['status'], 'pending_player_roll');
      expect(story.pendingRollCheck, isNotNull);
      expect(story.pendingRollCheck!.style, TextRollCheckStyle.crest);
      expect(story.pendingRollCheck!.modifierSum, 2);
      expect(story.pendingRollCheck!.effectiveIcon, 'key'); // alias resolution

      // 2. Auto visible roll_check
      final autoVisible = _decodeToolResult(
        await tools.execute('roll_check', {
          'mode': 'auto',
          'expr': '1d20+2',
          'compare': 'gte',
          'dc': 14,
          'label': '守卫察觉',
          'icon': 'eye',
          'hidden': false,
        }, cancel),
      );
      expect(autoVisible['ok'], isTrue);
      expect(autoVisible['hidden'], isFalse);
      expect(autoRolls.length, 1);
      expect(autoRolls.first.isAuto, isTrue);
      expect(autoRolls.first.hidden, isFalse);

      // 3. Auto hidden + extreme 99999999d1
      final autoHidden = _decodeToolResult(
        await tools.execute('roll_check', {
          'mode': 'auto',
          'expr': '99999999d1',
          'compare': 'gte',
          'dc': 99999999,
          'label': '古神压迫',
          'hidden': true,
        }, cancel),
      );
      expect(autoHidden['ok'], isTrue);
      expect(autoHidden['hidden'], isTrue);
      expect(autoRolls.length, 2);
      expect(autoRolls.last.total, 99999999);
      expect(autoRolls.last.verdict, TextRollVerdict.success);
      expect(autoRolls.last.hidden, isTrue);
    });

    test('deck_manage supports configure, custom size, soft-overload, replace_tab_items & 1A hiding', () async {
      final now = DateTime(2026, 12, 9, 22, 10);
      var story = TextStory(
        id: 'story_deck',
        mode: TextStoryMode.adventure,
        title: '雨夜病院',
        engine: TextStoryEngine.thirdParty,
        createdAt: now,
        updatedAt: now,
      );
      final tools = TextStoryGmTools(
        storyId: story.id,
        readStory: (id) => id == story.id ? story : null,
        readLorebooks: () => const [],
        upsertBoardCard: (_, __, {position, afterId}) {},
        removeBoardCard: (_, __) => false,
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => throw UnimplementedError(),
        updateLorebook: (_) {},
        deleteLorebook: (_) {},
        updateActionDeck: (_, deck) {
          story = story.copyWith(actionDeck: deck);
          return deck;
        },
      );
      final cancel = NaiAgentCancellation();

      // Initially hidden
      final initialGet = _decodeToolResult(
        await tools.execute('deck_manage', {'action': 'get'}, cancel),
      );
      expect(initialGet['visible'], isFalse);

      // Configure title, icon, tone & xl size
      await tools.execute('deck_manage', {
        'action': 'configure',
        'title': '破旧的背包',
        'icon': 'pouch',
        'tone': '#ff6b4a',
        'size': 'xl',
      }, cancel);

      // Upsert tab with capacity 2 + 2 initial items (2/2 calm, not overloaded)
      final tabRes = _decodeToolResult(
        await tools.execute('deck_manage', {
          'action': 'upsert_tab',
          'tab_id': 'pack',
          'tab_title': '背包',
          'tab_icon': 'pouch',
          'capacity': 2,
          'items': [
            {
              'id': 'match',
              'name': '受潮火柴盒',
              'meta': '×3',
              'icon': 'match',
              'discardable': true,
            },
            {
              'id': 'pipe',
              'name': '生锈铁管',
              'meta': '钝器',
              'icon': 'pipe',
              'discardable': true,
            },
          ],
        }, cancel),
      );
      expect(tabRes['ok'], isTrue);
      expect(tabRes['used'], 2);
      expect(tabRes['capacity'], 2);
      expect(tabRes['over_capacity'], isFalse);
      expect(story.actionDeck!.effectiveWidth, 564);
      expect(story.actionDeck!.effectiveColumns, 2);

      // Soft-overload: inserting a 3rd item succeeds and flags over_capacity (3/2)
      final overRes = _decodeToolResult(
        await tools.execute('deck_manage', {
          'action': 'upsert_item',
          'tab_id': 'pack',
          'item': {
            'id': 'tape',
            'name': '残缺录音带',
            'meta': '线索',
            'icon': 'tape',
            'discardable': true,
          },
        }, cancel),
      );
      expect(overRes['ok'], isTrue);
      expect(overRes['used'], 3);
      expect(overRes['capacity'], 2);
      expect(overRes['over_capacity'], isTrue);
      expect(overRes['excess'], 1);
      expect(story.actionDeck!.hasOverCapacityTab, isTrue);

      // replace_tab_items atomically replaces shop stock
      final replaceRes = _decodeToolResult(
        await tools.execute('deck_manage', {
          'action': 'replace_tab_items',
          'tab_id': 'pack',
          'items': [
            {'id': 'key_304', 'name': '304 铜钥匙', 'icon': 'key'},
          ],
        }, cancel),
      );
      expect(replaceRes['count'], 1);
      expect(replaceRes['over_capacity'], isFalse);

      // remove_tab last tab hides deck (1A: isVisible == false while preserving config)
      final rmRes = _decodeToolResult(
        await tools.execute('deck_manage', {
          'action': 'remove_tab',
          'tab_id': 'pack',
        }, cancel),
      );
      expect(rmRes['removed'], isTrue);
      expect(rmRes['visible'], isFalse);
      expect(story.actionDeck?.isVisible ?? false, isFalse);
    });
  });

  group('TextStoryPiBridge payload injection', () {
    test('injects Player Action Deck, Invoked Actions, Discarded Items and <roll_result>', () {
      final now = DateTime(2026, 12, 9, 22, 20);
      const deck = TextActionDeck(
        title: '经营总账',
        icon: 'ledger',
        tabs: [
          TextActionTab(
            id: 'shop',
            title: '设备采购',
            items: [
              TextActionItem(
                id: 'roaster',
                name: '商用咖啡烘焙机',
                meta: '¥1,200',
                verb: '采购',
              ),
            ],
          ),
        ],
      );
      final story = TextStory(
        id: 'story_payload',
        mode: TextStoryMode.adventure,
        title: '深夜咖啡馆',
        engine: TextStoryEngine.thirdParty,
        actionDeck: deck,
        createdAt: now,
        updatedAt: now,
      );

      // Send-without-typing payload with invoked + discarded actions
      final actionPayload = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: const [],
        userInputText: '',
        isOpeningSeed: false,
        invokedActions: const [
          TextInvokedActionRef(
            tabId: 'shop',
            tabTitle: '设备采购',
            itemId: 'roaster',
            name: '商用咖啡烘焙机',
            verb: '采购',
            meta: '¥1,200',
          ),
        ],
        discardedActions: const [
          TextDiscardedActionRef(
            tabId: 'pack',
            tabTitle: '仓库',
            item: TextActionItem(id: 'old_mug', name: '缺口陶杯'),
          ),
        ],
      );
      expect(actionPayload, contains('[Player Action Deck'));
      expect(actionPayload, contains('商用咖啡烘焙机'));
      expect(actionPayload, contains('[Player Invoked Actions This Turn]'));
      expect(actionPayload, contains('采购 商用咖啡烘焙机'));
      expect(actionPayload, contains('[Player Discarded Items This Turn'));
      expect(actionPayload, contains('Discarded "缺口陶杯"'));
      expect(actionPayload, contains('[Player Action]'));

      // <roll_result> return channel payload
      final rollResult = TextDiceEngine.evaluate(
        TextPendingRollCheck(
          id: 'r1',
          label: '敏捷 · 撬锁',
          expr: '1d20',
          dc: 14,
          createdAt: now,
        ),
        random: math.Random(7),
      );
      final rollPayload = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: const [],
        userInputText: '',
        isOpeningSeed: false,
        rollResultTrigger: rollResult,
      );
      expect(rollPayload, contains('<roll_result>'));
      expect(rollPayload, contains('敏捷 · 撬锁'));
      expect(rollPayload, contains('</roll_result>'));
    });
  });

  group('TextStudioController Dice, 2A Discard & Deck Snapshot Orchestration', () {
    late Directory tempDir;
    late _DiceDeckFakePiBridge fakeBridge;
    late TextStudioController controller;
    late TextStudioStorageService storage;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('dice_deck_ctrl_test_');
      fakeBridge = _DiceDeckFakePiBridge();
      storage = TextStudioStorageService(rootDirProvider: () async => tempDir);
      controller = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [
          TextModelOption(
            modelId: 'gemini-pro',
            displayName: 'Gemini Pro',
            badge: 'Pi',
            subtitle: '1M',
            isOfficialNai: false,
            providerId: 'custom',
            contextLimit: 1000000,
          ),
        ],
        piBridge: fakeBridge,
      );
      await controller.ensureLoaded();
    });

    tearDown(() async {
      controller.dispose();
      await storage.flush();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('executePendingRollCheck attaches result, clears deadline, and auto rolls attach to AI block', () async {
      final story = controller.createStory(
        mode: TextStoryMode.adventure,
        title: '潜行测试',
        opening: '探照灯光柱正在回扫。',
        engine: TextStoryEngine.thirdParty,
      );
      controller.upsertScheduledEvent(
        story.id,
        TextScheduledEvent(
          id: 'beam',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 18,
          remainingSeconds: 12,
          prompt: 'Searchlight hits you.',
          label: '探照灯逼近',
          createdAt: DateTime.now(),
        ),
      );
      final pending = TextPendingRollCheck(
        id: 'chk_1',
        label: '敏捷 · 撬开铁门',
        expr: '2d20kh1',
        dc: 14,
        style: TextRollCheckStyle.crest,
        modifiers: const [TextDiceModifier(label: '撬锁器', value: 3)],
        createdAt: DateTime.now(),
      );
      controller.setPendingRollCheck(story.id, pending);
      expect(controller.state.activeStory!.pendingRollCheck?.id, 'chk_1');

      // Simulate GM also calling an auto roll during the continuation turn
      fakeBridge.onBeforeReturn = (s) {
        controller.recordAutoRollResult(
          s.id,
          TextDiceEngine.evaluate(
            TextPendingRollCheck(
              id: 'auto_1',
              label: '守卫察觉',
              expr: '1d20',
              dc: 15,
              createdAt: DateTime.now(),
            ),
            isAuto: true,
            random: math.Random(1),
          ),
        );
      };

      final res = await controller.executePendingRollCheck(
        random: math.Random(99),
      );
      expect(res, isNotNull);
      final updated = controller.state.activeStory!;
      expect(updated.pendingRollCheck, isNull);
      expect(updated.scheduledEvents, isEmpty); // deadline cancelled on player roll
      expect(fakeBridge.calls.length, 1);
      expect(fakeBridge.calls.first.rollResultTrigger?.id, 'chk_1');
      // Resulting AI block has both interactive roll result AND turn auto roll
      final aiBlock = updated.blocks.last;
      expect(aiBlock.rollChecks.length, 2);
      expect(aiBlock.rollChecks.first.id, 'chk_1');
      expect(aiBlock.rollChecks.last.id, 'auto_1');
    });

    test('2A discard + undo + send-without-typing + scenario initialActionDeck + snapshot restore', () async {
      const initialDeck = TextActionDeck(
        title: '破旧的背包',
        icon: 'pouch',
        tabs: [
          TextActionTab(
            id: 'pack',
            title: '背包',
            capacity: 2,
            items: [
              TextActionItem(
                id: 'match',
                name: '受潮火柴盒',
                meta: '×3',
                verb: '划燃',
                discardable: true,
              ),
              TextActionItem(
                id: 'pipe',
                name: '生锈铁管',
                meta: '钝器',
                discardable: true,
              ),
              TextActionItem(
                id: 'locked_box',
                name: '封印铁盒',
                enabled: false,
                discardable: false,
              ),
            ],
          ),
        ],
      );
      const template = TextScenarioTemplate(
        id: 'scn_pack',
        title: '病院夜行',
        description: '测试预设交互盒',
        folder: 'test',
        genre: 'Horror',
        tags: 'hospital',
        memory: '',
        authorsNote: '',
        mode: TextStoryMode.adventure,
        opening: '走廊的日光灯滋滋作响。',
        initialActionDeck: initialDeck,
      );
      final story = controller.createFromScenario(
        template,
        engine: TextStoryEngine.thirdParty,
      );
      expect(story.actionDeck?.effectiveTitle, '破旧的背包');
      expect(story.initialActionDeck?.tabs.first.items.length, 3);

      // Locked item cannot be staged
      controller.toggleStageDeckItem(tabId: 'pack', itemId: 'locked_box');
      expect(controller.state.activeStagedDeckActions, isEmpty);

      // Stage match, discard pipe, undo pipe -> back at index 1, then discard pipe again
      controller.toggleStageDeckItem(tabId: 'pack', itemId: 'match');
      expect(controller.state.activeStagedDeckActions.length, 1);

      controller.discardDeckItem(tabId: 'pack', itemId: 'pipe');
      expect(controller.state.activeStory!.actionDeck!.tabs.first.items.length, 2);
      expect(controller.state.activePendingDeckDiscards.length, 1);

      controller.undoDiscardDeckItem(tabId: 'pack', itemId: 'pipe');
      expect(
        controller.state.activeStory!.actionDeck!.tabs.first.items[1].id,
        'pipe',
      );
      expect(controller.state.activePendingDeckDiscards, isEmpty);

      // Discard pipe and send WITHOUT typing any text
      controller.discardDeckItem(tabId: 'pack', itemId: 'pipe');
      fakeBridge.onBeforeReturn = (s) {
        // GM upgrades deck during turn 1 to 2 tabs
        controller.updateActionDeck(
          s.id,
          const TextActionDeck(
            title: '行军背包',
            icon: 'backpack',
            tabs: [
              TextActionTab(
                id: 'pack',
                title: '背包',
                capacity: 4,
                items: [TextActionItem(id: 'match', name: '受潮火柴盒', meta: '×2')],
              ),
              TextActionTab(
                id: 'clues',
                title: '线索',
                items: [TextActionItem(id: 'note', name: '304 病历')],
              ),
            ],
          ),
        );
      };
      await controller.submitAndGenerate(rawInput: '');
      expect(controller.state.activeStagedDeckActions, isEmpty);
      expect(controller.state.activePendingDeckDiscards, isEmpty);
      expect(fakeBridge.calls.length, 1);
      expect(fakeBridge.calls.first.invokedActions.first.itemId, 'match');
      expect(fakeBridge.calls.first.discardedActions.first.item.id, 'pipe');

      final afterTurn1 = controller.state.activeStory!;
      expect(afterTurn1.blocks.length, 3); // opening, user action-only block, ai block
      expect(afterTurn1.blocks[1].invokedActions.first.itemId, 'match');
      expect(afterTurn1.blocks[1].discardedActions.first.item.id, 'pipe');
      expect(afterTurn1.actionDeck!.effectiveTitle, '行军背包');
      expect(afterTurn1.actionDeck!.tabs.length, 2);

      // Turn 2: GM clears all tabs -> deck becomes null (1A hidden)
      fakeBridge.onBeforeReturn = (s) {
        controller.updateActionDeck(s.id, const TextActionDeck());
      };
      await controller.submitAndGenerate(rawInput: '交出所有装备');
      expect(controller.state.activeStory!.actionDeck, isNull);

      // Fork at end of Turn 1 (block index 2) inherits Turn 1's 2-tab '行军背包'
      final turn1AiBlockId = controller.state.activeStory!.blocks[2].id;
      final forked = await controller.forkStoryFromBlock(turn1AiBlockId);
      expect(forked, isNotNull);
      expect(forked!.actionDeck?.effectiveTitle, '行军背包');
      expect(forked.actionDeck?.tabs.length, 2);

      // Switch back to original story and rewind to opening block -> restores initial 3-item '破旧的背包'
      controller.selectStory(story.id);
      final openingBlockId = controller.state.activeStory!.blocks.first.id;
      controller.rewindToBlock(openingBlockId);
      final rewound = controller.state.activeStory!;
      expect(rewound.actionDeck?.effectiveTitle, '破旧的背包');
      expect(rewound.actionDeck?.tabs.first.items.length, 3);
    });
  });
}
