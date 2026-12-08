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
    String? steeringInstruction,
    bool branchBeforeRun = false,
    String? branchParentEntryId,
    required void Function(TextStoryPiTurnEvent event) onEvent,
  }) async {
    turnCalls.add((
      storyId: story.id,
      userInputText: userInputText,
      isOpeningSeed: isOpeningSeed,
      steeringInstruction: steeringInstruction,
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
        upsertBoardCard: (id, card) =>
            controller.upsertBoardCard(card, storyId: id),
        removeBoardCard: (id, cardId) =>
            controller.removeBoardCard(cardId, storyId: id),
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
        upsertBoardCard: (id, card) =>
            controller.upsertBoardCard(card, storyId: id),
        removeBoardCard: (id, cardId) =>
            controller.removeBoardCard(cardId, storyId: id),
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
      final idxMem = sys.indexOf('主角丢失了一半记忆。');

      expect(sys, isNot(contains('GLOBAL_PREFIX')));
      expect(idxPrefix, greaterThanOrEqualTo(0));
      expect(idxGm, greaterThan(idxPrefix));
      expect(idxGlobalExtra, greaterThan(idxGm));
      expect(idxStorySys, greaterThan(idxGlobalExtra));
      expect(idxMem, greaterThan(idxStorySys));

      // Empty story prefix inherits global prefix
      final inherited = TextStoryPiBridge.buildSystemPrompt(
        story: baseStory.copyWith(
          params: const TextGenerationParams(systemPromptPrefix: ''),
        ),
        textAgentSettings: settings,
      );
      expect(inherited.startsWith('GLOBAL_PREFIX'), isTrue);
    });

    test('dynamic turn payload attaches pinned cards, triggered isolated lore, and opening seed at user edge', () {
      final story = TextStory(
        id: 's_dyn',
        mode: TextStoryMode.adventure,
        title: '钟楼夜行',
        engine: TextStoryEngine.thirdParty,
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
        userInputText: '> 推开钟楼铁门',
        isOpeningSeed: true,
        steeringInstruction: '安排守夜人突然出现',
      );
      expect(turn1, contains('[Story So Far]'));
      expect(turn1, contains('午夜钟声在潮汐钟楼上空回荡'));
      expect(turn1, contains('[Dynamic Story Board]'));
      expect(turn1, contains('铁钥匙'));
      expect(turn1, isNot(contains('不应进入上下文')));
      expect(turn1, contains('每逢大潮钟摆会倒转'));
      expect(turn1, isNot(contains('绝对不能串台')));
      expect(turn1, contains('保持冷峻压抑的克苏鲁氛围'));
      expect(turn1, contains('安排守夜人突然出现'));
      expect(turn1, endsWith('> 推开钟楼铁门'));

      final turn2 = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: lore,
        userInputText: '> 点燃提灯',
        isOpeningSeed: false,
      );
      expect(turn2, isNot(contains('[Story So Far]')));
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
  });
}
