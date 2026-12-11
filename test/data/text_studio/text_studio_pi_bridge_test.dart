import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _FakeTextStoryPiBridge implements TextStoryPiEngineBridge {
  final List<({
    String storyId,
    String userInputText,
    bool isOpeningSeed,
    String? steeringInstruction,
    bool isOocChat,
    TextComposerMode? inputMode,
    List<String> pendingEdits,
    bool branchBeforeRun,
    String? branchParentEntryId,
  })>
  turnCalls = [];
  final List<String?> branchToCalls = [];
  final List<String?> compactCalls = [];
  final List<({String entryId, String summary})> updateCompactionCalls = [];
  int syncOptionsCount = 0;
  int abortCount = 0;

  int _turnSeq = 0;
  Future<TextStoryPiTurnResult> Function(
    void Function(TextStoryPiTurnEvent) onEvent,
  )?
  onRunTurn;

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
    turnCalls.add((
      storyId: story.id,
      userInputText: userInputText,
      isOpeningSeed: isOpeningSeed,
      steeringInstruction: steeringInstruction,
      isOocChat: isOocChat,
      inputMode: inputMode,
      pendingEdits: pendingEdits,
      branchBeforeRun: branchBeforeRun,
      branchParentEntryId: branchParentEntryId,
    ));
    if (onRunTurn != null) {
      return onRunTurn!(onEvent);
    }
    final n = ++_turnSeq;
    const step = TextStoryToolStep(
      id: 'tc_1',
      name: 'story_board',
      summary: 'set_card · Clues',
      status: 'done',
      resultSummary: '{"ok":true}',
    );
    onEvent(TextStoryPiTurnEvent(thinkingDelta: 'Reasoning turn $n'));
    onEvent(const TextStoryPiTurnEvent(toolSteps: [step]));
    onEvent(
      TextStoryPiTurnEvent(
        textDelta: 'Generated prose #$n.',
        tokensPerSecond: 42,
        contextTokens: 1200 * n,
        contextWindow: 128000,
      ),
    );
    return TextStoryPiTurnResult(
      text: 'Generated prose #$n.',
      thinking: 'Reasoning turn $n',
      toolSteps: const [step],
      sessionFile: '/fake/sessions/story.jsonl',
      userEntryId: 'u_$n',
      assistantEntryId: 'a_$n',
      contextTokens: 1200 * n,
      contextWindow: 128000,
    );
  }

  @override
  Future<void> abort(String storyId) async {
    abortCount++;
  }

  @override
  Future<void> branchTo({
    required TextStory story,
    required TextModelOption model,
    required String? entryId,
  }) async {
    branchToCalls.add(entryId);
  }

  @override
  Future<TextStoryPiCompactionResult> compact({
    required TextStory story,
    required TextModelOption model,
    String? instructions,
  }) async {
    compactCalls.add(instructions);
    return const TextStoryPiCompactionResult(
      entryId: 'cmp_entry_1',
      parentEntryId: 'a_2',
      summary: 'Compacted summary of chapters 1-2.',
      tokensBefore: 2400,
      sessionFile: '/fake/sessions/story.jsonl',
    );
  }

  @override
  Future<({String entryId, String? parentEntryId})> updateCompaction({
    required TextStory story,
    required TextModelOption model,
    required String compactionEntryId,
    required String summary,
  }) async {
    updateCompactionCalls.add((entryId: compactionEntryId, summary: summary));
    return (entryId: 'cmp_entry_2', parentEntryId: 'a_2');
  }

  @override
  Future<void> syncOptions({
    required TextStory story,
    required TextModelOption model,
    TextPersona? persona,
  }) async {
    syncOptionsCount++;
  }

  @override
  Future<void> closeStorySession(String storyId) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  const thirdPartyModel = TextModelOption(
    modelId: 'claude-sonnet-4-6',
    displayName: 'Claude Sonnet 4.6',
    badge: 'Anthropic',
    subtitle: 'https://api.anthropic.com',
    providerId: 'prov_anthropic',
    isOfficialNai: false,
    protocol: 'anthropicMessages',
    availableReasoningEfforts: ['off', 'low', 'medium', 'high'],
    contextLimit: 128000,
  );

  group('TextStoryGmTools', () {
    late Directory tmpDir;
    late TextStudioStorageService storage;
    late TextStudioController controller;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('text_story_gm_tools_');
      storage = TextStudioStorageService(rootDirProvider: () async => tmpDir);
      controller = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [thirdPartyModel],
      );
      await controller.ensureLoaded();
    });

    tearDown(() async {
      controller.dispose();
      await storage.flush();
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('story_board manages all 4 card kinds and persists cleanly', () async {
      final story = controller.createStory(
        mode: TextStoryMode.adventure,
        title: '雾都怪谈',
        engine: TextStoryEngine.thirdParty,
      );
      expect(story.boardCards, isEmpty);

      final tools = TextStoryGmTools(
        storyId: story.id,
        readStory: (id) =>
            controller.state.stories.where((s) => s.id == id).firstOrNull,
        readLorebooks: () => controller.state.lorebooks,
        upsertBoardCard: (id, card, {position, afterId}) =>
            controller.upsertBoardCard(
              card,
              storyId: id,
              position: position,
              afterId: afterId,
            ),
        removeBoardCard: (id, cardId) =>
            controller.removeBoardCard(cardId, storyId: id),
        reorderBoardCards: (id, ids) =>
            controller.reorderBoardCards(ids, storyId: id),
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => controller.addLorebook(
          name: name,
          keys: keys,
          content: content,
          storyId: storyId,
        ),
        updateLorebook: controller.updateLorebook,
        deleteLorebook: controller.deleteLorebook,
      );

      final cancel = NaiAgentCancellation();

      // 1. KV card
      await tools.execute('story_board', {
        'action': 'set_card',
        'id': 'status',
        'title': '状态',
        'kind': 'kv',
        'entries': [
          {'key': '理智', 'value': '72/100'},
          {'key': '时间', 'value': '23:45'},
        ],
      }, cancel);

      // 2. Tags card
      await tools.execute('story_board', {
        'action': 'set_card',
        'id': 'bag',
        'title': '背包',
        'kind': 'tags',
        'tags': ['铜钥匙', '油灯'],
      }, cancel);

      // 3. List card
      await tools.execute('story_board', {
        'action': 'set_card',
        'id': 'clues',
        'title': '线索',
        'kind': 'list',
        'items': [
          {'text': '检查钟楼地下室', 'done': true},
          {'text': '询问守夜人', 'done': false},
        ],
      }, cancel);

      // 4. Text card (unpinned)
      await tools.execute('story_board', {
        'action': 'set_card',
        'id': 'notes',
        'title': '氛围备忘',
        'kind': 'text',
        'content': '浓雾正在吞没码头。',
        'pinned': false,
      }, cancel);

      final updated = controller.state.activeStory!;
      expect(updated.boardCards.length, 4);
      final kvCard = updated.boardCards.firstWhere((c) => c.id == 'status');
      expect(kvCard.entries['理智'], '72/100');
      final listCard = updated.boardCards.firstWhere((c) => c.id == 'clues');
      expect(listCard.items, ['检查钟楼地下室', '询问守夜人']);
      expect(listCard.checked, [true, false]);
      final textCard = updated.boardCards.firstWhere((c) => c.id == 'notes');
      expect(textCard.pinToContext, isFalse);

      // Remove one card
      await tools.execute('story_board', {
        'action': 'remove_card',
        'id': 'notes',
      }, cancel);
      expect(controller.state.activeStory!.boardCards.length, 3);
    });

    test('lorebook_manage enforces strict single-story isolation', () async {
      final storyA = controller.createStory(
        mode: TextStoryMode.story,
        title: 'Story A',
        engine: TextStoryEngine.thirdParty,
      );
      final storyB = controller.createStory(
        mode: TextStoryMode.story,
        title: 'Story B',
        engine: TextStoryEngine.thirdParty,
      );
      final sharedGrp = controller.addLorebookGroup(name: 'Shared World');
      controller.toggleStoryAttachedLoreGroup(storyA.id, sharedGrp.id);

      final sharedEntry = controller.addLorebook(
        name: 'Shared Canon',
        keys: const ['canon'],
        content: 'Shared rule',
        groupId: sharedGrp.id,
      );
      final bEntry = controller.addLorebook(
        name: 'Secret of B',
        keys: const ['secretB'],
        content: 'Belongs only to B',
        storyId: storyB.id,
      );

      final toolsA = TextStoryGmTools(
        storyId: storyA.id,
        readStory: (id) =>
            controller.state.stories.where((s) => s.id == id).firstOrNull,
        readLorebooks: () => controller.state.lorebooks,
        upsertBoardCard: (id, card, {position, afterId}) =>
            controller.upsertBoardCard(
              card,
              storyId: id,
              position: position,
              afterId: afterId,
            ),
        removeBoardCard: (id, cardId) =>
            controller.removeBoardCard(cardId, storyId: id),
        reorderBoardCards: (id, ids) =>
            controller.reorderBoardCards(ids, storyId: id),
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => controller.addLorebook(
          name: name,
          keys: keys,
          content: content,
          storyId: storyId,
        ),
        updateLorebook: controller.updateLorebook,
        deleteLorebook: controller.deleteLorebook,
      );
      final cancel = NaiAgentCancellation();

      // Create entry via story A GM -> strictly bound to story A
      await toolsA.execute('lorebook_manage', {
        'action': 'upsert',
        'name': 'Hero A',
        'keys': ['HeroA'],
        'content': 'Protagonist of A',
      }, cancel);

      final created = controller.state.lorebooks.firstWhere(
        (e) => e.name == 'Hero A',
      );
      expect(created.storyId, storyA.id);
      expect(created.groupId, isNull);

      // List from story A never leaks story B's exclusive entry
      final listRes = await toolsA.execute('lorebook_manage', {
        'action': 'list',
      }, cancel);
      final listText = (listRes['content'] as List).first['text'] as String;
      expect(listText, contains('Hero A'));
      expect(listText, contains('Shared Canon'));
      expect(listText, isNot(contains('Secret of B')));

      // Attempting to delete or overwrite shared/B entry fails with forbidden_scope
      await expectLater(
        () => toolsA.execute('lorebook_manage', {
          'action': 'delete',
          'id': sharedEntry.id,
        }, cancel),
        throwsA(isA<NaiAgentToolError>()),
      );
      await expectLater(
        () => toolsA.execute('lorebook_manage', {
          'action': 'upsert',
          'id': bEntry.id,
          'content': 'hijack',
        }, cancel),
        throwsA(isA<NaiAgentToolError>()),
      );
    });
  });

  group('TextStoryPiBridge prompt & dynamic context assembly', () {
    test('system prompt obeys exact prefix -> storyGm -> extra order & story prefix overrides global', () {
      final baseStory = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        title: '潮汐钟楼',
        engine: TextStoryEngine.thirdParty,
        memory: '主角丢失了一半记忆。',
        params: const TextGenerationParams(
          systemPromptPrefix: 'STORY_PREFIX_TOP',
          systemPrompt: 'STORY_EXTRA_STYLE',
        ),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      const settings = AgentSettings(
        systemPromptPrefix: 'GLOBAL_PREFIX',
        customStoryGmPrompt: 'CUSTOM_STORY_GM_PROMPT',
        globalInstructions: 'GLOBAL_EXTRA_INSTRUCTIONS',
      );

      final sys = TextStoryPiBridge.buildSystemPrompt(
        story: baseStory,
        textAgentSettings: settings,
      );
      final idxPrefix = sys.indexOf('STORY_PREFIX_TOP');
      final idxGm = sys.indexOf('CUSTOM_STORY_GM_PROMPT');
      final idxGlobalExtra = sys.indexOf('GLOBAL_EXTRA_INSTRUCTIONS');
      final idxStorySys = sys.indexOf('STORY_EXTRA_STYLE');

      expect(sys, isNot(contains('GLOBAL_PREFIX')));
      // B3·7.5: story.memory stays out of static SystemPrompt to preserve KV prefix cache
      expect(sys, isNot(contains('主角丢失了一半记忆。')));
      expect(idxPrefix, greaterThanOrEqualTo(0));
      expect(idxGm, greaterThan(idxPrefix));
      expect(idxGlobalExtra, greaterThan(idxGm));
      expect(idxStorySys, greaterThan(idxGlobalExtra));

      // Empty story prefix inherits global prefix
      final inherited = TextStoryPiBridge.buildSystemPrompt(
        story: baseStory.copyWith(
          params: const TextGenerationParams(systemPromptPrefix: ''),
        ),
        textAgentSettings: settings,
      );
      expect(inherited.startsWith('GLOBAL_PREFIX'), isTrue);
    });

    test('dynamic turn payload attaches memory, pinned cards, triggered isolated lore, author edits, semantic labels, and OOC wrapper', () {
      final story = TextStory(
        id: 's_dyn',
        mode: TextStoryMode.adventure,
        title: '钟楼夜行',
        engine: TextStoryEngine.thirdParty,
        memory: '主角丢失了一半记忆。',
        authorsNote: '保持冷峻压抑的克苏鲁氛围。',
        blocks: [
          TextStoryBlock(
            id: 'b0',
            source: TextBlockSource.prompt,
            branches: const ['午夜钟声在潮汐钟楼上空回荡。'],
            createdAt: DateTime(2026),
          ),
        ],
        boardCards: [
          TextStoryBoardCard(
            id: 'c1',
            title: '背包',
            kind: TextStoryBoardCardKind.tags,
            items: const ['铁钥匙'],
            pinToContext: true,
            updatedAt: DateTime(2026),
          ),
          TextStoryBoardCard(
            id: 'c2',
            title: '未置顶草稿',
            kind: TextStoryBoardCardKind.text,
            text: '不应进入上下文',
            pinToContext: false,
            updatedAt: DateTime(2026),
          ),
        ],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final lore = [
        const TextLorebookEntry(
          id: 'l1',
          name: '潮汐钟楼',
          keys: ['钟楼'],
          content: '每逢大潮钟摆会倒转。',
          storyId: 's_dyn',
        ),
        const TextLorebookEntry(
          id: 'l2',
          name: '其他故事设定',
          keys: ['钟楼'],
          content: '绝对不能串台。',
          storyId: 'other_story',
        ),
      ];

      final turn1 = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: lore,
        userInputText: '我推开钟楼铁门',
        inputMode: TextComposerMode.doAction,
        isOpeningSeed: true,
        steeringInstruction: '安排守夜人突然出现',
        pendingEdits: const [
          'Block b0 revised: 熄灭的煤油灯',
        ],
      );
      expect(turn1, contains('[Story So Far]'));
      expect(turn1, contains('主角丢失了一半记忆。'));
      expect(turn1, contains('午夜钟声在潮汐钟楼上空回荡'));
      expect(turn1, contains('[Dynamic Story Board]'));
      expect(turn1, contains('铁钥匙'));
      expect(turn1, isNot(contains('不应进入上下文')));
      expect(turn1, contains('每逢大潮钟摆会倒转'));
      expect(turn1, isNot(contains('绝对不能串台')));
      expect(turn1, contains('保持冷峻压抑的克苏鲁氛围'));
      expect(turn1, contains('[Author Revisions Since Last Turn'));
      expect(turn1, contains('熄灭的煤油灯'));
      expect(turn1, contains('安排守夜人突然出现'));
      expect(turn1, endsWith('[Player Action]\n我推开钟楼铁门'));

      final turn2 = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: lore,
        userInputText: '谁在楼上？',
        inputMode: TextComposerMode.sayAction,
        isOpeningSeed: false,
      );
      expect(turn2, isNot(contains('[Story So Far]')));
      expect(turn2, endsWith('[Player Dialogue]\n谁在楼上？'));

      final oocTurn = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: lore,
        userInputText: '下一幕节奏放慢一点，先别让怪物现身',
        isOpeningSeed: false,
        isOocChat: true,
      );
      expect(oocTurn, contains('<ooc_chat>'));
      expect(oocTurn, contains('下一幕节奏放慢一点，先别让怪物现身'));
      expect(oocTurn, contains('</ooc_chat>'));
    });
  });

  group('TextStudioController with Pi Story Engine bridge', () {
    late Directory tmpDir;
    late TextStudioStorageService storage;
    late _FakeTextStoryPiBridge fakeBridge;
    late TextStudioController controller;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('text_studio_pi_ctrl_');
      storage = TextStudioStorageService(rootDirProvider: () async => tmpDir);
      fakeBridge = _FakeTextStoryPiBridge();
      controller = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [thirdPartyModel],
        piBridge: fakeBridge,
      );
      await controller.ensureLoaded();
    });

    tearDown(() async {
      controller.dispose();
      await storage.flush();
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('streams Pi turn, retries sibling branch, switches branch, compacts/edits/undoes, and syncs keepThinkingHistory', () async {
      controller.createStory(
        mode: TextStoryMode.adventure,
        title: 'Pi 跑团测试',
        engine: TextStoryEngine.thirdParty,
        opening: '雨夜钟楼大门紧闭。',
      );
      // Turn 1
      await controller.submitAndGenerate(rawInput: '推门进入');
      var story = controller.state.activeStory!;
      expect(story.piSessionFile, '/fake/sessions/story.jsonl');
      expect(story.blocks.length, 3); // opening + player + ai
      expect(story.blocks[1].piUserEntryId, 'u_1');
      expect(story.blocks[2].activeText, 'Generated prose #1.');
      expect(story.blocks[2].activeThinking, 'Reasoning turn 1');
      expect(story.blocks[2].activeToolSteps.length, 1);
      expect(story.blocks[2].activePiEntryId, 'a_1');
      expect(fakeBridge.turnCalls.single.isOpeningSeed, isTrue);
      expect(controller.state.piContextTokens, 1200);

      // Retry Turn 1 -> branches to root (parent before u_1) and creates sibling branch #2
      await controller.retryLastBlock();
      story = controller.state.activeStory!;
      expect(fakeBridge.turnCalls.last.branchBeforeRun, isTrue);
      expect(fakeBridge.turnCalls.last.branchParentEntryId, isNull);
      expect(story.blocks[2].branches.length, 2);
      expect(story.blocks[2].branchIndex, 1);
      expect(story.blocks[2].activeText, 'Generated prose #2.');
      expect(story.blocks[2].activePiEntryId, 'a_2');

      // Cycle back to branch 0 -> notifies Pi branch_to('a_1')
      controller.cycleBlockBranch(story.blocks[2].id, -1);
      expect(controller.state.activeStory!.blocks[2].branchIndex, 0);
      expect(fakeBridge.branchToCalls.last, 'a_1');

      // Toggle keepThinkingHistory -> syncOptions called
      controller.updateParams(
        controller.state.activeStory!.params.copyWith(
          keepThinkingHistory: true,
        ),
      );
      expect(fakeBridge.syncOptionsCount, greaterThan(0));

      // Compact -> creates lossless checkpoint without deleting story blocks
      await controller.compactActiveStory();
      story = controller.state.activeStory!;
      expect(story.blocks.length, 3);
      expect(story.compactions.length, 1);
      final cp = story.compactions.single;
      expect(cp.upToBlockId, story.blocks.last.id);
      expect(cp.compactedBlockCount, 3);
      expect(cp.piEntryId, 'cmp_entry_1');
      expect(cp.piParentEntryId, 'a_2');

      // Edit compaction summary -> lossless update_compaction
      await controller.updateCompactionSummary(
        cp.id,
        'Player edited canon summary.',
      );
      story = controller.state.activeStory!;
      expect(story.compactions.single.summary, 'Player edited canon summary.');
      expect(story.compactions.single.piEntryId, 'cmp_entry_2');
      expect(fakeBridge.updateCompactionCalls.single.entryId, 'cmp_entry_1');

      // Undo compaction -> restores parent leaf and removes checkpoint
      await controller.undoCompaction(cp.id);
      story = controller.state.activeStory!;
      expect(story.compactions, isEmpty);
      expect(fakeBridge.branchToCalls.last, 'a_2');

      // Compact again, then rewind before checkpoint -> invalid checkpoint pruned
      await controller.compactActiveStory();
      expect(controller.state.activeStory!.compactions.length, 1);
      controller.rewindToBlock(controller.state.activeStory!.blocks.first.id);
      expect(controller.state.activeStory!.blocks.length, 1);
      expect(controller.state.activeStory!.compactions, isEmpty);
    });

    test('B3 third-party de-NAI: 3-mode composer, verbatim player input, bilateral OOC, edit flush, and independent context/suggestions', () async {
      // 1. Composer modes: third-party adventure has 3 modes (no Story);
      // B9-4 official NAI adventure aligns strictly with official Do/Say/Story (no OOC/Steer).
      expect(
        TextComposerMode.forStoryMode(
          TextStoryMode.adventure,
          isThirdParty: true,
        ),
        [
          TextComposerMode.doAction,
          TextComposerMode.sayAction,
          TextComposerMode.ooc,
        ],
      );
      expect(
        TextComposerMode.forStoryMode(
          TextStoryMode.adventure,
          isThirdParty: false,
        ),
        [
          TextComposerMode.doAction,
          TextComposerMode.sayAction,
          TextComposerMode.story,
        ],
      );
      expect(
        TextComposerMode.forStoryMode(TextStoryMode.story, isThirdParty: true),
        [TextComposerMode.story, TextComposerMode.ooc],
      );
      expect(
        TextComposerMode.forStoryMode(TextStoryMode.story, isThirdParty: false),
        [TextComposerMode.story],
      );

      // 2. Verbatim player input (no "你我..." mutation on third-party!)
      expect(
        formatAdventurePlayerInput(
          TextComposerMode.doAction,
          '我推开售票亭铁门',
          isThirdParty: true,
        ),
        '我推开售票亭铁门',
      );
      expect(
        formatAdventurePlayerInput(
          TextComposerMode.doAction,
          '推开铁门',
          isThirdParty: false,
        ),
        '你推开铁门',
      );

      // 3. Creating third-party story from scenario folds adventureNotes into memory
      controller.createStory(
        mode: TextStoryMode.adventure,
        title: '雾港调查',
        engine: TextStoryEngine.thirdParty,
        opening: '潮湿的海风吹过码头的锈铁灯柱。',
        adventureNotes: const TextAdventureNotes(
          location: '废弃雾港码头',
          statuses: ['微冷'],
          items: ['铜怀表'],
        ),
      );
      var story = controller.state.activeStory!;
      expect(story.adventureNotes.isEmpty, isTrue);
      expect(story.memory, contains('废弃雾港码头'));
      expect(story.memory, contains('铜怀表'));

      // 4. Bilateral OOC chat creates visible oocUser + oocAi blocks and sets isOocChat: true
      controller.setComposerMode(TextComposerMode.ooc);
      // Empty OOC is ignored without calling Pi
      await controller.submitAndGenerate(rawInput: '   ');
      expect(fakeBridge.turnCalls, isEmpty);

      await controller.submitAndGenerate(rawInput: '接下来我想多一点解谜氛围');
      story = controller.state.activeStory!;
      expect(fakeBridge.turnCalls.length, 1);
      expect(fakeBridge.turnCalls.last.isOocChat, isTrue);
      expect(story.blocks.length, 3); // opening + oocUser + oocAi
      expect(story.blocks[1].source, TextBlockSource.oocUser);
      expect(story.blocks[1].activeText, '接下来我想多一点解谜氛围');
      expect(story.blocks[2].source, TextBlockSource.oocAi);
      expect(story.blocks[2].activeText, 'Generated prose #1.');
      // Pure prose stats exclude OOC blocks (opening prompt counts as 1; OOC must NOT increment turnCount)
      expect(story.turnCount, 1);
      expect(story.excerpt, isNot(contains('解谜氛围')));

      // 5. Editing opening block records author revision and flushes it on next Pi turn
      controller.editBlock(story.blocks.first.id, '暴雨中的海风拍打着码头的锈铁灯柱。');
      controller.setComposerMode(TextComposerMode.doAction);
      await controller.submitAndGenerate(rawInput: '我蹲下检查灯柱底座');
      story = controller.state.activeStory!;
      expect(fakeBridge.turnCalls.last.isOocChat, isFalse);
      expect(fakeBridge.turnCalls.last.inputMode, TextComposerMode.doAction);
      expect(fakeBridge.turnCalls.last.userInputText, '我蹲下检查灯柱底座');
      expect(fakeBridge.turnCalls.last.pendingEdits.length, 1);
      expect(
        fakeBridge.turnCalls.last.pendingEdits.first,
        contains('暴雨中的海风拍打着码头的锈铁灯柱。'),
      );
      // Player block preserves verbatim text without "你我..."
      expect(story.blocks[3].source, TextBlockSource.doAction);
      expect(story.blocks[3].activeText, '我蹲下检查灯柱底座');

      // 6. ThirdPartyContextStats ignores adventureNotes and scans board cards + prose
      controller.upsertBoardCard(
        TextStoryBoardCard(
          id: 'status',
          title: '状态',
          kind: TextStoryBoardCardKind.kv,
          entries: const {'地点': '雾港灯塔'},
          updatedAt: DateTime(2026),
        ),
      );
      final stats = ThirdPartyContextStats.compute(
        story: controller.state.activeStory!,
        availableLorebooks: [
          TextLorebookEntry(
            id: 'lore_lh',
            name: '雾港灯塔',
            keys: const ['灯塔'],
            content: '每到涨潮就会熄灭。',
            storyId: story.id,
          ),
        ],
        contextWindow: 128000,
      );
      expect(stats.contextWindow, 128000);
      expect(stats.triggeredLorebooks.map((e) => e.id), ['lore_lh']);
      expect(stats.pinnedBoardSnippets.single, contains('雾港灯塔'));

      // 7. Suggestions API body for third-party reads boardCards and excludes OOC blocks
      final sugBody = NaiTextGenerationApiService.buildSuggestionsRequestBody(
        story: controller.state.activeStory!,
        model: thirdPartyModel,
        reasoningEffort: 'min',
      );
      final userMsg =
          ((sugBody['messages'] as List).last as Map)['content'] as String;
      expect(userMsg, contains('雾港灯塔'));
      expect(userMsg, isNot(contains('接下来我想多一点解谜氛围')));

      // 8. B11: editAndResendUserBlock rewinds Pi leaf before target user block and regenerates in original mode
      final currentStory = controller.state.activeStory!;
      final doBlock = currentStory.blocks[3]; // doAction after oocAi(blocks[2])
      final prevAiLeaf = currentStory.blocks[2].activePiEntryId;
      expect(doBlock.source, TextBlockSource.doAction);
      expect(prevAiLeaf, isNotNull);

      await controller.editAndResendUserBlock(doBlock.id, '我举起煤油灯照向潮湿台阶');
      final afterDoResend = controller.state.activeStory!;
      expect(fakeBridge.branchToCalls.last, prevAiLeaf);
      expect(fakeBridge.turnCalls.last.isOocChat, isFalse);
      expect(fakeBridge.turnCalls.last.inputMode, TextComposerMode.doAction);
      expect(fakeBridge.turnCalls.last.userInputText, '我举起煤油灯照向潮湿台阶');
      expect(afterDoResend.blocks.length, 5);
      expect(afterDoResend.blocks[3].activeText, '我举起煤油灯照向潮湿台阶');
      expect(afterDoResend.blocks[4].source, TextBlockSource.ai);

      // Now edit earlier OOC user block (blocks[1]): truncates blocks[2..4], branches Pi to null (pre-first-user leaf), and resends as OOC
      final oocUserBlock = afterDoResend.blocks[1];
      await controller.editAndResendUserBlock(oocUserBlock.id, '幕后调整：先描写雨声');
      final afterOocResend = controller.state.activeStory!;
      expect(fakeBridge.branchToCalls.last, isNull);
      expect(fakeBridge.turnCalls.last.isOocChat, isTrue);
      expect(fakeBridge.turnCalls.last.userInputText, '幕后调整：先描写雨声');
      expect(afterOocResend.blocks.length, 3); // opening + edited oocUser + fresh oocAi
      expect(afterOocResend.blocks[1].source, TextBlockSource.oocUser);
      expect(afterOocResend.blocks[1].activeText, '幕后调整：先描写雨声');
      expect(afterOocResend.blocks[2].source, TextBlockSource.oocAi);
    });

    test('Delta context injection deduplicates slow-changing blocks while keeping Board & Director Guidance per-turn, and keeps scenario boardBlueprint out of authorsNote', () {
      final now = DateTime(2026, 12, 11);
      const scenario = TextScenarioTemplate(
        id: 'scen_delta',
        mode: TextStoryMode.adventure,
        title: '雾隐公寓',
        description: '测试剧本',
        folder: '悬疑',
        genre: '悬疑',
        tags: '都市',
        opening: '电梯停在了十三层。',
        memory: '【世界】雾港错层设定。',
        authorsNote: '每回合结尾交代当前时间与雾势。',
        boardBlueprint: '【状态】体力 100 | 理智 86',
        supportedEngines: [TextStoryEngine.thirdParty],
      );
      final story0 = controller.createFromScenario(
        scenario,
        engine: TextStoryEngine.thirdParty,
      );
      // Blueprint is stored separately and NEVER pollutes authorsNote
      expect(story0.authorsNote, '每回合结尾交代当前时间与雾势。');
      expect(story0.authorsNote, isNot(contains('初始动态面板蓝图')));
      expect(story0.initialBoardBlueprint, '【状态】体力 100 | 理智 86');

      final persona = TextPersona(
        id: 'p_mc',
        name: '苍羽澪',
        summary: '夜班新人调查员',
        createdAt: now,
        updatedAt: now,
      );
      final npc = TextPersona(
        id: 'p_npc',
        name: '林夜',
        summary: '夜班保安',
        createdAt: now,
        updatedAt: now,
      );
      final storyWithAssets = story0.copyWith(
        boardCards: [
          TextStoryBoardCard(
            id: 'hp',
            title: '状态',
            kind: TextStoryBoardCardKind.kv,
            entries: const {'体力': '100/100'},
            updatedAt: now,
          ),
        ],
        customAudioEntries: [
          TextCustomAudioEntry(
            id: 'bgm_night',
            name: '深夜钢琴',
            fileName: 'bgm_night.ogg',
            kindHint: 'bgm',
            createdAt: now,
          ),
        ],
        stageBackdrops: const [
          TextStageBackdropAsset(
            id: 'bg_13f',
            name: '十三楼走廊',
            fileName: 'bg_13f.png',
          ),
        ],
      );

      // Turn 1 (opening seed, empty prior digests): emits all reference blocks + blueprint (when board empty)
      final turn1EmptyBoard = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
        story: story0,
        availableLorebooks: const [],
        userInputText: '按下开门键',
        isOpeningSeed: true,
        persona: persona,
        mountedCast: [npc],
        previousContextDigests: const {},
      );
      expect(turn1EmptyBoard.payload, contains('[Story Background]'));
      expect(turn1EmptyBoard.payload, contains('[Director Guidance]'));
      expect(turn1EmptyBoard.payload, contains('[Player Persona]'));
      expect(turn1EmptyBoard.payload, contains('[Mounted Cast & Entities'));
      expect(
        turn1EmptyBoard.payload,
        contains('[Initial Dynamic Story Board Blueprint'),
      );

      // Turn 1 with assets & board cards -> establishes full digests
      final t1 = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
        story: storyWithAssets,
        availableLorebooks: const [],
        userInputText: '检查走廊',
        isOpeningSeed: false,
        persona: persona,
        mountedCast: [npc],
        previousContextDigests: const {},
      );
      expect(t1.payload, contains('[Story Background]'));
      expect(t1.payload, contains('[Dynamic Story Board]'));
      expect(t1.payload, contains('[Director Guidance]'));
      expect(t1.payload, contains('[Story Music BGM'));
      expect(t1.payload, contains('[Story Visual Stage Assets'));

      // Turn 2 (unchanged): deduplicates background/persona/cast/audio/visual, STILL sends Board & Director Guidance!
      final t2 = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
        story: storyWithAssets,
        availableLorebooks: const [],
        userInputText: '往前走两步',
        isOpeningSeed: false,
        persona: persona,
        mountedCast: [npc],
        previousContextDigests: t1.nextDigests,
      );
      expect(t2.payload, isNot(contains('[Story Background]')));
      expect(t2.payload, isNot(contains('[Player Persona]')));
      expect(t2.payload, isNot(contains('[Mounted Cast & Entities')));
      expect(t2.payload, isNot(contains('[Story Music BGM')));
      expect(t2.payload, isNot(contains('[Story Visual Stage Assets')));
      expect(t2.payload, contains('[Dynamic Story Board]'));
      expect(t2.payload, contains('[Director Guidance]'));

      // OOC turn preserves audio/visual digests so next in-character turn does NOT falsely resend them
      final tOoc = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
        story: storyWithAssets,
        availableLorebooks: const [],
        userInputText: '幕后问个节奏问题',
        isOpeningSeed: false,
        isOocChat: true,
        persona: persona,
        mountedCast: [npc],
        previousContextDigests: t2.nextDigests,
      );
      expect(tOoc.nextDigests['audio'], t2.nextDigests['audio']);
      expect(tOoc.nextDigests['visual'], t2.nextDigests['visual']);

      // Turn 3 (author edits memory): ONLY [Story Background] re-emits, others remain deduplicated
      final editedMemoryStory = storyWithAssets.copyWith(
        memory: '【世界】雾港错层设定（已更新：13层出现双生电梯）。',
      );
      final t3 = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
        story: editedMemoryStory,
        availableLorebooks: const [],
        userInputText: '查看电梯铭牌',
        isOpeningSeed: false,
        persona: persona,
        mountedCast: [npc],
        previousContextDigests: tOoc.nextDigests,
      );
      expect(t3.payload, contains('[Story Background]'));
      expect(t3.payload, contains('13层出现双生电梯'));
      expect(t3.payload, isNot(contains('[Player Persona]')));
      expect(t3.payload, isNot(contains('[Story Music BGM')));
      expect(t3.payload, isNot(contains('[Story Visual Stage Assets')));
      expect(t3.payload, contains('[Dynamic Story Board]'));
      expect(t3.payload, contains('[Director Guidance]'));

      // Turn 4 (author clears memory): emits cleared notice ONCE, then Turn 5 stays silent
      final clearedStory = editedMemoryStory.copyWith(memory: '');
      final t4 = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
        story: clearedStory,
        availableLorebooks: const [],
        userInputText: '继续前进',
        isOpeningSeed: false,
        persona: persona,
        mountedCast: [npc],
        previousContextDigests: t3.nextDigests,
      );
      expect(t4.payload, contains('[Story Background]'));
      expect(t4.payload, contains('Cleared by author'));

      final t5 = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
        story: clearedStory,
        availableLorebooks: const [],
        userInputText: '打开走廊尽头的门',
        isOpeningSeed: false,
        persona: persona,
        mountedCast: [npc],
        previousContextDigests: t4.nextDigests,
      );
      expect(t5.payload, isNot(contains('[Story Background]')));
    });
  });
}
