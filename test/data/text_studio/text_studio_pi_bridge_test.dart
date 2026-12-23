import 'dart:async';
import '../../fixtures/branch_game.dart';
import '../../../tool/rp_station_fixture.dart';
import 'package:nai_launcher/data/services/rp_simulation.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _FakeTextStoryPiBridge implements TextStoryPiEngineBridge {
  final List<
    ({
      String storyId,
      String userInputText,
      bool isOpeningSeed,
      String? steeringInstruction,
      bool isOocChat,
      TextComposerMode? inputMode,
      List<String> pendingEdits,
      bool branchBeforeRun,
      String? branchParentEntryId,
    })
  >
  turnCalls = [];
  String? lastBranchStoryId;
  final List<String?> branchToCalls = [];
  bool rejectLeaf = false;
  TextStory? lastContext;
  final List<String?> compactCalls = [];
  final List<({String entryId, String summary})> updateCompactionCalls = [];
  int syncOptionsCount = 0;
  int abortCount = 0;
  final List<(String storyId, int retryId)> retryNowCalls = [];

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
    lastContext = story;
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
  Future<void> retryNow(String storyId, int retryId) async {
    retryNowCalls.add((storyId, retryId));
  }

  @override
  Future<void> branchTo({
    required TextStory story,
    required TextModelOption model,
    required String? entryId,
  }) async {
    lastBranchStoryId = story.id;
    branchToCalls.add(entryId);
    if (rejectLeaf) throw StateError('Missing leaf');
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
        addLorebook:
            ({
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
        addLorebook:
            ({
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
    test(
      'system prompt obeys exact prefix -> storyGm -> extra order & story prefix overrides global',
      () {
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
      },
    );

    test(
      'dynamic turn payload attaches memory, pinned cards, triggered isolated lore, author edits, semantic labels, and OOC wrapper',
      () {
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
          pendingEdits: const ['Block b0 revised: 熄灭的煤油灯'],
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
      },
    );
  });

  group('TextStudioController with Pi Story Engine bridge', () {
    late Directory tmpDir;
    late TextStudioStorageService storage;
    late _FakeTextStoryPiBridge fakeBridge;
    late TextStudioController controller;
    final directed = <String>[];

    setUp(() async {
      directed.clear();
      tmpDir = await Directory.systemTemp.createTemp('text_studio_pi_ctrl_');
      storage = TextStudioStorageService(rootDirProvider: () async => tmpDir);
      fakeBridge = _FakeTextStoryPiBridge();
      controller = TextStudioController(
        storage: storage,
        gameTask: (_) => (model, system, question, stop) async {
          directed.add(question);
          return (text: '{"memory":"经理在找替班","reveal":1}', tokens: 81);
        },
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

    TextStory startRp(String title) {
      controller.updateReadingPrefs(
        controller.state.readingPrefs.copyWith(showSuggestions: false),
      );
      return controller.createStory(
        title: title,
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
      );
    }

    Future<Map<String, dynamic>> sideTool(
      String name,
      TextStory target,
      Map<String, dynamic> args,
    ) async {
      final agent = NaiTextAgentTools(
        readController: () => controller,
        readState: () => controller.state,
      );
      final result = await agent.execute(name, {
        'story_id': target.id,
        'expected_version': NaiTextAgentTools.storyVersionOf(target),
        ...args,
      }, NaiAgentCancellation());
      return result['details'] as Map<String, dynamic>;
    }

    for (final mode in [TextStoryMode.adventure, TextStoryMode.story]) {
      test(
        'stopping a later Pi turn in $mode preserves its commit boundary',
        () async {
          final story = controller.createStory(
            title: 'Later',
            mode: mode,
            engine: TextStoryEngine.thirdParty,
          );
          await controller.submitAndGenerate(rawInput: 'first');
          final before = controller.state.activeStory!;
          final provisional = mode == TextStoryMode.adventure;
          if (provisional) expect(before.rp.data, isNotEmpty);
          final gate = Completer<TextStoryPiTurnResult>();
          fakeBridge.onRunTurn = (emit) {
            emit(const TextStoryPiTurnEvent(textDelta: 'Partial'));
            return gate.future;
          };
          final run = controller.submitAndGenerate(rawInput: 'next');
          expect(controller.provisionalStoryId, provisional ? story.id : null);
          expect(
            controller.state.activeStory!.blocks.last.activeText,
            'Partial',
          );
          controller.stopGeneration();
          gate.complete(const TextStoryPiTurnResult(text: 'Late'));
          await run;
          final saved = (await storage.loadAll()).stories.singleWhere(
            (s) => s.id == story.id,
          );
          final expected = [
            for (final block in before.blocks) block.activeText,
            if (!provisional) ...['next', 'Partial'],
          ];
          expect(saved.blocks.map((b) => b.activeText), expected);
          expect(
            controller.state.activeStory!.blocks.map((b) => b.activeText),
            expected,
          );
        },
      );
    }

    for (final outcome in ['stop', 'error', 'commit']) {
      test(
        'independent setup survives provisional RP $outcome without leaking the draft',
        () async {
          final story = startRp('Before');
          final gate = Completer<TextStoryPiTurnResult>();
          fakeBridge.onRunTurn = (emit) {
            emit(const TextStoryPiTurnEvent(textDelta: 'Draft'));
            return gate.future;
          };
          final run = controller.submitAndGenerate(rawInput: 'go');
          final active = controller.state.activeStory!;
          expect(controller.state.generating, isTrue);
          expect(active.blocks.last.activeText, 'Draft');
          final patch = await sideTool('story_setup_update', active, {
            'title': 'After',
            'memory': 'Keep',
          });
          expect(patch['ok'], isTrue);
          Future<TextStory> fromDisk() async => (await storage.loadAll())
              .stories
              .singleWhere((s) => s.id == story.id);
          final pending = await fromDisk();
          expect(pending.title, 'After');
          expect(pending.blocks, isEmpty);
          if (outcome == 'stop') controller.stopGeneration();
          if (outcome == 'error') {
            gate.completeError(StateError('offline'));
          } else {
            gate.complete(const TextStoryPiTurnResult(text: 'Done'));
          }
          await run;
          final saved = await fromDisk();
          expect(saved.title, 'After');
          expect(saved.memory, 'Keep');
          expect(
            saved.blocks.map((b) => b.activeText),
            outcome == 'commit' ? ['go', 'Done'] : isEmpty,
          );
          expect(controller.state.activeStory!.title, 'After');
        },
      );
    }

    test(
      'provisional content rejects conflicting side edits before a batch writes',
      () async {
        startRp('RP');
        final gate = Completer<TextStoryPiTurnResult>();
        fakeBridge.onRunTurn = (_) => gate.future;
        final run = controller.submitAndGenerate(rawInput: 'play');
        final active = controller.state.activeStory!;
        final busy = throwsA(
          isA<NaiAgentToolError>().having((e) => e.code, 'code', 'busy'),
        );
        await expectLater(
          sideTool('story_blocks_manage', active, {
            'action': 'append_block',
            'text': 'Conflict',
          }),
          busy,
        );
        final before = controller.state.lorebooks.length;
        await expectLater(
          sideTool('lorebook_manage', active, {
            'action': 'batch_create',
            'entries': [
              {'name': 'Shared', 'content': 'one', 'story_id': null},
              {'name': 'Local', 'content': 'two'},
            ],
          }),
          busy,
        );
        expect(controller.state.lorebooks, hasLength(before));
        final read = await sideTool('story_blocks_manage', active, {
          'action': 'read_blocks',
        });
        expect(read['total_blocks'], active.blocks.length);
        controller.stopGeneration();
        gate.complete(const TextStoryPiTurnResult(text: 'late'));
        await run;
        final result = await sideTool(
          'story_blocks_manage',
          controller.state.activeStory!,
          {'action': 'append_block', 'text': 'Safe'},
        );
        expect(result['ok'], true);
        expect(controller.state.activeStory!.blocks.single.activeText, 'Safe');
      },
    );

    for (final mode in [TextComposerMode.sayAction, TextComposerMode.ooc]) {
      test(
        'retry after rollback keeps $mode, not the new composer selection',
        () async {
          startRp('RP');
          controller.setComposerMode(mode);
          fakeBridge.onRunTurn = (_) async => throw StateError('offline');
          await controller.submitAndGenerate(
            rawInput: 'line',
            attachmentId: 'file',
          );
          expect(controller.state.activeStory!.blocks, isEmpty);
          expect(controller.state.generationError, isNotNull);
          final draftMode = mode == TextComposerMode.ooc
              ? TextComposerMode.doAction
              : TextComposerMode.ooc;
          controller.setComposerMode(draftMode);
          fakeBridge.onRunTurn = null;
          await controller.retryLastBlock();
          final last = fakeBridge.turnCalls.last;
          expect(last.inputMode, mode);
          expect(last.isOocChat, mode == TextComposerMode.ooc);
          expect(last.userInputText, 'line');
          final player = controller.state.activeStory!.blocks.first;
          expect(player.attachmentId, 'file');
          expect(
            player.source,
            mode == TextComposerMode.ooc
                ? TextBlockSource.oocUser
                : TextBlockSource.sayAction,
          );
          expect(controller.state.composerMode, draftMode);
        },
      );
    }

    test(
      'sidebar rewind only moves the other worldline and its Pi cursor',
      () async {
        startRp('B');
        await controller.submitAndGenerate(rawInput: 'first');
        final target = controller.state.activeStory!.blocks.last;
        await controller.submitAndGenerate(rawInput: 'second');
        final b = controller.state.activeStory!;
        expect(b.timeline.frames, isNotEmpty);
        final a = startRp('A');
        final gate = Completer<TextStoryPiTurnResult>();
        fakeBridge.onRunTurn = (emit) {
          emit(const TextStoryPiTurnEvent(thinkingDelta: 'Still running'));
          return gate.future;
        };
        final run = controller.submitAndGenerate(rawInput: 'go');
        final result = await sideTool('story_blocks_manage', b, {
          'action': 'rewind',
          'block_id': target.id,
        });
        expect(result['dropped_blocks'], 2);
        expect(controller.state.activeStoryId, a.id);
        expect(controller.state.generating, isTrue);
        expect(controller.state.thinkingText, 'Still running');
        expect(fakeBridge.abortCount, 0);
        expect(fakeBridge.lastBranchStoryId, b.id);
        expect(fakeBridge.branchToCalls.last, target.activePiEntryId);
        gate.complete(const TextStoryPiTurnResult(text: 'Done'));
        await run;
        expect(controller.state.activeStory!.blocks.last.activeText, 'Done');
        final shelf = await storage.loadAll();
        expect(
          shelf.stories.singleWhere((s) => s.id == b.id).blocks.last.id,
          target.id,
        );
      },
    );

    test(
      'sidebar edits own no neighbour thinking, tool steps or Pi leaf after reload',
      () async {
        startRp('Branches');
        await controller.submitAndGenerate(rawInput: 'hello');
        final story = controller.state.activeStory!;
        final original = story.blocks.last;
        expect(original.activeThinking, isNotEmpty);
        expect(original.activeToolSteps, isNotEmpty);
        await sideTool('story_blocks_manage', story, {
          'action': 'edit_block',
          'block_id': original.id,
          'text': 'Edited',
        });
        final saved = (await storage.loadAll()).stories.singleWhere(
          (s) => s.id == story.id,
        );
        final changed = saved.blocks.last;
        expect(changed.activeText, 'Edited');
        expect(changed.activeThinking, isEmpty);
        expect(changed.activeToolSteps, isEmpty);
        expect(changed.activePiEntryId, isNull);
        final first = changed.copyWith(branchIndex: 0);
        expect(first.activeText, original.activeText);
        expect(first.activeThinking, original.activeThinking);
        expect(
          first.activeToolSteps.single.id,
          original.activeToolSteps.single.id,
        );
        expect(first.activePiEntryId, original.activePiEntryId);
      },
    );

    test(
      'station simulation matches controller item consumption and GM-selected ending across reload',
      () async {
        final doc = stationFixture();
        final session = buildRpSession(
          doc,
          0,
          (work: 'rp_station', edition: 1),
          'station',
          thirdPartyModel.providerId,
          thirdPartyModel.modelId,
        );
        await controller.installRpSession(session.story, session.lore);
        TextStory live() => controller.state.activeStory!;
        final plan = simulateRp(doc, {
          'steps': [
            {'kind': 'item', 'id': 'key'},
            {'kind': 'item', 'id': 'key'},
            {
              'kind': 'turn',
              'reply': {'ending': 'depart'},
            },
          ],
        });
        controller.patchBoardCardState('gate', {'count': 0});
        expect(live().rp.values['keys'], 1);
        for (var i = 0; i < 2; i++) {
          controller.toggleStageDeckItem(tabId: 'bag', itemId: 'key');
        }
        expect(fakeBridge.turnCalls, isEmpty);
        expect(live().rp.minutes, 1440);
        expect(live().rp.ending, isEmpty);
        expect(live().rp.data['notices'], ['末班车即将出发。']);
        fakeBridge.onRunTurn = (emit) async {
          emit(const TextStoryPiTurnEvent(textDelta: '发车。<rp-up'));
          expect(live().blocks.last.activeText, '发车。');
          controller.patchBoardCardState('gate', {'draft': 'must not queue'});
          return const TextStoryPiTurnResult(
            text: '发车。<rp-update>{"ending":"depart"}</rp-update>',
            sessionFile: 'preview',
            userEntryId: 'u',
            assistantEntryId: 'a',
          );
        };
        await controller.submitAndGenerate(rawInput: '登车');
        expect(fakeBridge.turnCalls, hasLength(1));
        expect(live().rp.closed, true);
        expect(live().rp.ending['name'], plan['ending']);
        expect(live().rp.values, plan['values']);
        expect(live().boardCards.single.sceneState, plan['scenes']['gate']);
        expect(live().rp.data['triggers']['call']['count'], 1);
        expect(live().blocks.last.activeText, isNot(contains('rp-update')));
        await storage.saveStories([live()], lastActiveStoryId: live().id);
        final restored = (await storage.loadAll(
          allowSeedStarterStories: false,
        )).stories.single;
        expect(restored.rp.closed, true);
        expect(restored.rp.values, plan['values']);
        expect(
          restored.rpAt(restored.blocks.take(1).toList()).rp.ending,
          isEmpty,
        );
      },
    );
    test(
      'A bound key changes once across deck, meter, scene and saved turn. Hidden metadata never streams.',
      () async {
        final doc = RpProject(title: 'Trial');
        doc.openings.first.lines.first.text = 'A key.';
        doc.rules.addAll({
          'clock': 'action',
          'states': [
            {
              'id': 'keys',
              'type': 'item',
              'name': 'Keys',
              'owner': 'both',
              'value': 1,
            },
          ],
          'links': {
            'deck/key': 'keys',
            'card/count': 'keys',
            'lock/count': 'keys',
          },
          'actions': [
            {
              'id': 'open',
              'item': 'key',
              'name': 'Open',
              'add': {'keys': -1},
              'minutes': 10,
            },
          ],
        });
        doc.deck = const TextActionDeck(
          tabs: [
            TextActionTab(
              id: 'bag',
              title: 'Bag',
              items: [TextActionItem(id: 'key', name: 'Key')],
            ),
          ],
        );
        doc.panels.addAll([
          TextStoryBoardCard(
            id: 'card',
            title: 'Keys',
            kind: TextStoryBoardCardKind.meters,
            meters: const [
              TextStoryBoardMeter(label: 'count', value: 99, max: 100),
            ],
            rpFields: const ['count'],
            updatedAt: DateTime.now(),
          ),
          TextStoryBoardCard(
            id: 'lock',
            title: 'Lock',
            kind: TextStoryBoardCardKind.scene,
            sceneState: const {'count': 0},
            updatedAt: DateTime.now(),
          ),
        ]);
        final session = buildRpSession(
          doc,
          0,
          (work: 'rp_game', edition: 2),
          'game',
          thirdPartyModel.providerId,
          thirdPartyModel.modelId,
        );
        await controller.installRpSession(session.story, session.lore);
        TextStory current() => controller.state.activeStory!;
        expect(current().boardCards.first.meters.single.value, 1);
        controller.toggleStageDeckItem(tabId: 'bag', itemId: 'key');
        expect(current().rp.values['keys'], 0);
        expect(current().rp.minutes, 10);
        expect(current().boardCards.first.meters.single.value, 0);
        expect(current().boardCards.last.sceneState['count'], 0);
        expect(current().actionDeck!.tabs.first.items.first.enabled, false);
        expect(controller.applyRpAction('game', 'open', 0), false);
        fakeBridge.onRunTurn = (emit) async {
          emit(const TextStoryPiTurnEvent(textDelta: 'Unlocked.<rp-up'));
          expect(current().blocks.last.activeText, 'Unlocked.');
          return const TextStoryPiTurnResult(
            text:
                'Unlocked.<rp-update>{"memory":[{"text":"I promised to return","kind":"promise","public":true}]}</rp-update>',
            sessionFile: 'preview',
            userEntryId: 'u',
            assistantEntryId: 'a',
          );
        };
        await controller.submitAndGenerate(rawInput: 'Enter');
        expect(current().blocks.last.activeText, 'Unlocked.');
        expect(
          current().rp.publicMemories.single['text'],
          'I promised to return',
        );
        expect(fakeBridge.turnCalls, hasLength(1));
        controller.patchBoardCardState('lock', {'count': 3});
        expect(current().rp.values['keys'], 3);
        expect(current().actionDeck!.tabs.first.items.first.enabled, true);
        expect(current().boardCards.first.meters.single.value, 3);
        controller.patchBoardCardState('lock', {'count': -1});
        expect(current().rp.values['keys'], 3);
        final restored = TextStory.fromJson(
          jsonDecode(jsonEncode(current())) as Map<String, dynamic>,
        );
        expect(restored.rp.values['keys'], 3);
        expect(restored.rp.memories.single['kind'], 'promise');
        expect(restored.portableCopy().rp.data, isEmpty);
        controller.upsertBoardCard(
          current().boardCards.last.copyWith(sceneState: {'count': 4}),
          position: 'top',
        );
        expect(current().boardCards.first.id, 'lock');
        expect(current().boardCards.last.meters.single.value, 4);
        expect(current().rp.values['keys'], 4);
        controller.upsertBoardCard(
          TextStoryBoardCard(
            id: 'added',
            title: 'A',
            kind: TextStoryBoardCardKind.text,
            text: 'A new clue',
            updatedAt: DateTime.now(),
          ),
        );
        expect(current().rp.values['added/text'], 'A new clue');
        final expanded = current().rp.deckChanged(
          current(),
          const TextActionDeck(
            tabs: [
              TextActionTab(
                id: 'bag',
                title: 'Bag',
                items: [
                  TextActionItem(id: 'key', name: 'Key'),
                  TextActionItem(id: 'note', name: 'Note'),
                ],
              ),
            ],
          ),
          'gm',
        );
        expect(expanded.rp.values['deck/note'], 1);
        expect(expanded.rp.values['keys'], 4);
      },
    );

    test(
      'RP opening and independent routes survive interruption and reload',
      () async {
        final library = WorkLibraryService(Directory('${tmpDir.path}/library'));
        addTearDown(library.close);
        final doc = RpProject(title: '夜班')
          ..guidance = '主持人秘密'
          ..panels.add(
            TextStoryBoardCard(
              id: 'keys',
              title: '线索簿',
              kind: TextStoryBoardCardKind.list,
              rpFields: const ['items'],
              updatedAt: DateTime.now(),
            ),
          );
        doc.openings.first.lines.first.text = '门锁了。';
        final work = await library.publishRp(doc, library.saveRpDraft(doc, 0)!);
        final prepared = await library.prepareRp(
          library.rpEdition(work),
          storage: storage,
          origin: (work: work.id, edition: 1),
          model: thirdPartyModel,
        );
        await controller.installRpSession(prepared.story, prepared.lore);
        final first = prepared.story.blocks.first, id = prepared.story.id;
        TextStory current() => controller.state.activeStory!;
        expect(controller.takeRpOpening(first.id), isTrue);
        expect(controller.takeRpOpening(first.id), isFalse);
        expect(fakeBridge.turnCalls, isEmpty);
        final pending = Completer<TextStoryPiTurnResult>();
        final started = Completer<void>();
        fakeBridge.onRunTurn = (_) async {
          expect(controller.acceptsPanelChange(id), isTrue);
          expect(controller.acceptsPanelChange('other'), isFalse);
          controller.upsertBoardCard(
            current().boardCards.first.copyWith(items: ['钥匙']),
          );
          started.complete();
          return pending.future;
        };
        final sending = controller.submitAndGenerate(rawInput: '拿起钥匙');
        await started.future.timeout(const Duration(seconds: 3));
        final gmStory = fakeBridge.lastContext!;
        final payload = TextStoryPiBridge.buildTurnUserPayload(
          story: gmStory,
          availableLorebooks: controller.state.lorebooks,
          userInputText: fakeBridge.turnCalls.last.userInputText,
          inputMode: TextComposerMode.doAction,
          isOpeningSeed: true,
        );
        expect(gmStory.timeline.frames, isEmpty);
        expect(gmStory.timeline.parked, isEmpty);
        expect(payload, contains(doc.guidance));
        expect(payload, contains('[Prepared panels]'));
        expect(payload, contains('"keys":["items"]'));
        expect(payload, isNot(contains(work.id)));
        expect(current().boardCards.first.items, ['钥匙']);
        final disk = (await storage.loadAll()).stories.firstWhere(
          (v) => v.id == id,
        );
        expect(disk.boardCards.first.items, isEmpty);
        controller.stopGeneration();
        pending.complete(
          const TextStoryPiTurnResult(
            text: 'late',
            assistantEntryId: 'late',
            userEntryId: 'u0',
          ),
        );
        await sending;
        expect(controller.acceptsPanelChange(id), isFalse);
        expect(current().boardCards.first.items, isEmpty);
        expect(current().blocks.single.id, first.id);
        fakeBridge.onRunTurn = (_) async {
          controller.upsertBoardCard(
            current().boardCards.first.copyWith(items: ['钥匙']),
          );
          return const TextStoryPiTurnResult(
            text: '你拿到了钥匙。',
            assistantEntryId: 'a-key',
            userEntryId: 'u-key',
            sessionFile: '/fake/keys.jsonl',
          );
        };
        await controller.submitAndGenerate(rawInput: '拿起钥匙');
        final keyPoint = current().blocks.last;
        expect(keyPoint.activePiEntryId, 'a-key');
        expect(await controller.continueWorldline(id, first), isTrue);
        expect(current().boardCards.first.items, isEmpty);
        expect(current().rpGuidance, doc.guidance);
        fakeBridge.onRunTurn = null;
        await controller.submitAndGenerate(rawInput: '反锁房门，翻窗离开。');
        expect(fakeBridge.turnCalls.last.userInputText, contains('翻窗'));
        final alternate = current().blocks.last;
        expect(alternate.id, isNot(keyPoint.id));
        final saved = (await storage.loadAll()).stories.firstWhere(
          (v) => v.id == id,
        );
        expect(
          saved.timeline
              .restore(saved, keyPoint)!
              .story
              .boardCards
              .single
              .items,
          ['钥匙'],
        );
        expect(
          saved.timeline
              .restore(saved, alternate)!
              .story
              .boardCards
              .single
              .items,
          isEmpty,
        );
        expect(await controller.continueWorldline(id, keyPoint), isTrue);
        expect(current().boardCards.first.items, ['钥匙']);
        expect(current().timeline.origin, (work: work.id, edition: 1));
      },
    );

    test(
      'A09 user files survive retry but leave neither portable nor later inputs',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '车站',
          engine: TextStoryEngine.thirdParty,
        );
        final key = await storage.saveTurnFiles(start.id, [
          const WritingAttachment.document('route.txt', '终点渡口'),
          WritingAttachment.image(
            'trip.png',
            Uint8List.fromList([1, 2, 3]),
            'image/png',
          ),
        ]);
        fakeBridge.onRunTurn = (_) async => const TextStoryPiTurnResult(
          text: '',
          assistantEntryId: 'none',
          userEntryId: 'u',
        );
        await controller.submitAndGenerate(rawInput: '出发', attachmentId: key);
        expect(controller.state.activeStory!.blocks, isEmpty);
        fakeBridge.onRunTurn = null;
        await controller.retryLastBlock();
        Future<void> checkInput() async {
          final story = fakeBridge.lastContext!;
          final prompt = await storage.turnPrompt(story, 'next');
          expect(prompt.text, contains('终点渡口'));
          expect(prompt.text, endsWith('next'));
          expect(prompt.images!.single['data'], 'AQID');
          expect(
            story.portableCopy().toJson().toString(),
            isNot(contains(key)),
          );
        }

        await checkInput();
        await controller.retryLastBlock();
        await checkInput();
        final withFiles = fakeBridge.lastContext!;
        await controller.submitAndGenerate(rawInput: '回去');
        expect(await storage.turnPrompt(fakeBridge.lastContext!, 'plain'), (
          text: 'plain',
          images: null,
        ));
        final fork = await controller.forkStoryFromBlock(
          withFiles.blocks.last.id,
        );
        expect(fork!.id, isNot(start.id));
        expect((await storage.turnPrompt(fork, 'fork')).text, contains('终点渡口'));
      },
    );

    test(
      'A18 only eligible scenes consult the director, with knowledge kept on the chosen branch',
      () async {
        controller.updateReadingPrefs(
          controller.state.readingPrefs.copyWith(showSuggestions: false),
        );
        controller.createStory(
          mode: TextStoryMode.adventure,
          title: '换班之前',
          engine: TextStoryEngine.thirdParty,
        );
        TextStory read() => controller.state.activeStory!;
        await controller.submitAndGenerate(rawInput: '到岗');
        final p = GameProject.blank('十三楼');
        p.stats.add(
          GameStat(id: 'present', name: '老周仍在楼里', initial: 1, hidden: true),
        );
        final platform = p.addScene('车站')..body = '末班车就要开了。';
        final lift = p.addScene('电梯')..body = '门合上了。';
        platform.choices.addAll([
          SceneChoice(
            label: '目送他上车',
            target: lift.id,
            rule: const GameRule(effects: [GameEffect('present', set: 0)]),
          ),
          SceneChoice(label: '留下值班', target: lift.id),
        ]);
        const trigger = '听录音';
        const sound = '录音里传来第二个人的声音';
        p.direction = GameDirection(
          style: GameFreedom.guided,
          plan: '藏起磁带',
          cues: {
            trigger: GameCue(
              [sound, '一阵忙音'],
              scene: lift.id,
              conditions: const [GameEffect('present', minimum: 1, maximum: 1)],
              witnesses: '林夜',
            ),
          },
        );
        expect(p.playable, isTrue);
        expect(p.removeScene(lift.id), isFalse);
        final start = GameSession.preview(p);
        final base = controller.playOnBranch(
          read(),
          '到站',
          start,
          director: true,
        )!;
        await controller.submitAndGenerate(rawInput: trigger);
        expect(directed, isEmpty);
        void enter(int choice) {
          final run = start.follow(0, choice, (_, _, _) => 1);
          controller.playOnBranch(read(), run.receipt, run);
        }

        enter(0);
        await controller.submitAndGenerate(rawInput: trigger);
        expect(directed, isEmpty);
        final empty = read();
        expect(empty.timeline.performance(empty).observations, isEmpty);
        expect(
          fakeBridge.turnCalls.last.steeringInstruction,
          isNot(contains(sound)),
        );
        expect(
          await controller.continueWorldline(base.id, base.blocks.last),
          isTrue,
        );
        enter(1);
        await controller.submitAndGenerate(rawInput: trigger);
        expect(directed.single, contains('藏起磁带'));
        final gm = fakeBridge.turnCalls.last.steeringInstruction!;
        expect(gm, contains(sound));
        expect(gm, contains('"witnesses":"林夜"'));
        expect(gm, contains('"new":true'));
        for (final secret in ['藏起磁带', '经理在找替班', '一阵忙音', '老周仍在楼里']) {
          expect(gm, isNot(contains(secret)));
          expect(
            jsonEncode(fakeBridge.lastContext!.timeline),
            isNot(contains(secret)),
          );
        }
        await controller.submitAndGenerate(rawInput: trigger);
        expect(directed, hasLength(1));
        expect(
          fakeBridge.turnCalls.last.steeringInstruction,
          contains('"new":false'),
        );
        await storage.flush();
        final latest = (await storage.loadAll()).stories.singleWhere(
          (s) => s.id == base.id,
        );
        final prior = latest.timeline.restore(latest, empty.blocks.last)!.story;
        expect(prior.timeline.game(prior)!.visit(0).frame.values['present'], 0);
        expect(prior.timeline.performance(prior).requests, 0);
        expect(
          latest.timeline.game(latest)!.visit(0).frame.values['present'],
          1,
        );
        expect(latest.timeline.performance(latest).observations, {
          trigger: sound,
        });
      },
    );

    test(
      'A18 approval, limited knowledge and conditional endings stay on one line',
      () async {
        controller.updateReadingPrefs(
          controller.state.readingPrefs.copyWith(showSuggestions: false),
        );
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '夜班',
          engine: TextStoryEngine.thirdParty,
        );
        TextStory read() => controller.state.activeStory!;
        final project =
            GameProgram.fromSource(
                await File('test/data/fixtures/cloud.wof.json').readAsString(),
              )
              ..direction = const GameDirection(
                style: GameFreedom.guided,
                brief: '值班室只剩一盏灯',
                plan: '经理和老周有约',
                endings: ['交班'],
                cues: {
                  '送走老周': GameCue(['门缝里有一张新留言']),
                },
              );
        await controller.submitAndGenerate(rawInput: '等人');
        final point = read().blocks.last;
        controller.playOnBranch(read(), '本地开局', GameSession.preview(project));
        await controller.submitAndGenerate(rawInput: '送走老周');
        expect(directed, isEmpty);
        expect(
          fakeBridge.turnCalls.last.steeringInstruction,
          contains('只剩一盏灯'),
        );
        expect(await controller.continueWorldline(start.id, point), isTrue);
        final activated = controller.playOnBranch(
          read(),
          '开张',
          GameSession.preview(project),
          director: true,
        )!;
        await controller.submitAndGenerate(rawInput: '看看柜子');
        expect(directed, isEmpty);
        await controller.submitAndGenerate(rawInput: '送走老周');
        expect(directed.single, contains('经理和老周有约'));
        final public = fakeBridge.turnCalls.last.steeringInstruction!;
        expect(public, contains('门缝里有一张新留言'));
        expect(public, isNot(contains('经理')));
        expect(public, isNot(contains('送走老周')));
        expect(read().timeline.performance(read()).tokens, 81);
        await controller.submitAndGenerate(rawInput: '再送走老周');
        expect(directed, hasLength(1));
        fakeBridge.onRunTurn = (emit) async {
          expect(controller.proposeEnding(start.id, '今夜无人值班'), isFalse);
          expect(controller.proposeEnding('other', '交班'), isFalse);
          expect(controller.proposeEnding(start.id, '交班'), isTrue);
          expect(controller.proposePicture(start.id, '窗台边的灯'), isTrue);
          expect(read().timeline.performance(read()).ending, isEmpty);
          emit(const TextStoryPiTurnEvent(textDelta: '交接完成。'));
          return const TextStoryPiTurnResult(
            text: '交接完成。',
            assistantEntryId: 'end',
          );
        };
        await controller.submitAndGenerate(rawInput: '交班');
        final strict = read();
        expect(strict.timeline.performance(strict).ending, '交班');
        expect(
          strict.recommendedPictures,
          contains(TextWorldline.key(strict.blocks.last)),
        );
        expect(
          strict.timeline.album.at(strict, strict.blocks.last).prompt,
          '窗台边的灯',
        );
        controller.suggestArt(start.id, false);
        expect(read().recommendedPictures, isEmpty);
        expect(
          await controller.continueWorldline(start.id, activated.blocks.last),
          isTrue,
        );
        expect(read().timeline.performance(read()).memory, isEmpty);
        expect(read().timeline.performance(read()).ending, isEmpty);
        project.direction = const GameDirection(
          style: GameFreedom.free,
          openEnd: true,
        );
        controller.playOnBranch(read(), '换班', GameSession.preview(project));
        fakeBridge.onRunTurn = (emit) async {
          expect(controller.proposeEnding(start.id, '今夜无人值班'), isTrue);
          emit(const TextStoryPiTurnEvent(textDelta: '灯灭了。'));
          return const TextStoryPiTurnResult(
            text: '灯灭了。',
            assistantEntryId: 'end2',
          );
        };
        await controller.submitAndGenerate(rawInput: '离开');
        await storage.flush();
        final stored = (await storage.loadAll()).stories.singleWhere(
          (s) => s.id == start.id,
        );
        expect(stored.timeline.performance(stored).ending, '今夜无人值班');
        final prior = stored.timeline
            .restore(stored, strict.blocks.last)!
            .story;
        expect(prior.timeline.performance(prior).ending, '交班');
        expect(prior.timeline.performance(prior).memory, '经理在找替班');
      },
    );

    test(
      'A14 GM can stage one game action, cancel or retry the line without spending twice',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '末日咖啡馆',
          engine: TextStoryEngine.thirdParty,
        );
        TextStory read() => controller.state.activeStory!;
        await controller.submitAndGenerate(rawInput: '进店');
        final p = GameProject.blank('末日咖啡馆');
        p.stats.addAll([
          GameStat(id: 'money', name: '余额', initial: 30, floor: 0),
          GameStat(id: 'bag', name: '背包', initial: 0),
          GameStat(id: 'secret', name: '幕后进度', initial: 4, hidden: true),
        ]);
        p
            .addPanel('豆子')
            .choices
            .add(
              SceneChoice(
                label: '咖啡豆',
                command: '给我来一袋',
                batch: true,
                target: '',
                rule: const GameRule(
                  effects: [
                    GameEffect('money', delta: -20),
                    GameEffect('bag', delta: 1),
                    GameEffect('secret', delta: 1),
                  ],
                ),
              ),
            );
        controller.playOnBranch(read(), '货架', GameSession.preview(p));
        GameFrame current() => read().timeline.game(read())!.visit(0).frame;
        final tools = TextStoryGmTools(
          storyId: start.id,
          readStory: (_) => read(),
          readLorebooks: () => const [],
          gameAction: controller.gameAction,
          upsertBoardCard: (_, _, {position, afterId}) {},
          removeBoardCard: (_, _) => false,
          addLorebook:
              ({
                required name,
                required keys,
                required content,
                storyId,
                enabled = true,
              }) => throw UnimplementedError(),
          updateLorebook: (_) {},
          deleteLorebook: (_) {},
        );
        Future<Map<String, dynamic>> perform(int q) async {
          final response = await tools.execute('deck_manage', {
            'action': 'perform',
            'command': '给我来一袋',
            'quantity': q,
          }, NaiAgentCancellation());
          return jsonDecode(response['content'].first['text']);
        }

        expect((await perform(1))['status'], 'unavailable');
        final staged = Completer<void>(),
            pending = Completer<TextStoryPiTurnResult>();
        fakeBridge.onRunTurn = (_) async {
          expect((await perform(1))['status'], 'staged');
          staged.complete();
          return pending.future;
        };
        final canceled = controller.submitAndGenerate(rawInput: '先来一袋');
        await staged.future;
        expect(current().values['money'], 30);
        controller.stopGeneration();
        pending.complete(
          const TextStoryPiTurnResult(text: '迟到的回复', assistantEntryId: 'old'),
        );
        await canceled;
        expect(current().values['money'], 30);
        var reply = 0;
        fakeBridge.onRunTurn = (_) async {
          expect(
            controller
                .gameAction(start.id, null, 1)['actions']
                .single['command'],
            '给我来一袋',
          );
          expect(
            controller.gameAction('other', '给我来一袋', 1)['status'],
            'unavailable',
          );
          expect((await perform(2))['status'], 'blocked');
          final receipt = await perform(1);
          expect(receipt['status'], 'staged');
          expect(receipt['receipt'], contains('余额 10'));
          expect(receipt['receipt'], isNot(contains('幕后进度')));
          expect(await perform(1), receipt);
          expect((await perform(2))['status'], 'already-staged');
          return TextStoryPiTurnResult(
            text: '拿好。',
            assistantEntryId: 'reply${++reply}',
          );
        };
        await controller.submitAndGenerate(rawInput: '给我来一袋');
        expect(current().values, {'money': 10, 'bag': 1, 'secret': 5});
        expect(read().timeline.receipt(read()), contains('背包 1'));
        await controller.retryLastBlock();
        expect(reply, 2);
        expect(current().values, {'money': 10, 'bag': 1, 'secret': 5});
        expect((await perform(1))['status'], 'unavailable');
      },
    );

    test(
      'A09 hosted game can return to a pre-Pi start and resume the first leaf',
      () async {
        final draft = GameProject.blank('海边')
          ..description = '从灯塔出发。'
          ..direction = const GameDirection(style: GameFreedom.free);
        expect(draft.playable, isTrue);
        expect(draft.requiresHost, isTrue);
        final story = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '海边',
          origin: (work: 'test', edition: 1),
          opening: draft.description,
          engine: TextStoryEngine.thirdParty,
        );
        final initial = controller.playOnBranch(
          story,
          '启用',
          GameSession.preview(draft),
        )!;
        await controller.submitAndGenerate(rawInput: '登船');
        final target = controller.state.activeStory!.blocks.last;
        expect(
          await controller.continueWorldline(story.id, initial.blocks.last),
          isTrue,
        );
        expect(controller.state.activeStory!.piSessionFile, isNull);
        expect(await controller.continueWorldline(story.id, target), isTrue);
        expect(fakeBridge.branchToCalls.last, 'a_1');
        expect(
          controller.state.activeStory!.timeline.origin,
          story.timeline.origin,
        );
      },
    );

    test(
      'A19 only a completed GM turn can present an offer for the player to accept or decline',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '云外药庐',
          engine: TextStoryEngine.thirdParty,
        );
        TextStory read() => controller.state.activeStory!;
        String? brief() => read().timeline.brief(read());
        final tools = TextStoryGmTools(
          storyId: start.id,
          readStory: (_) => read(),
          readLorebooks: () => const [],
          proposeGame: controller.proposeGame,
          upsertBoardCard: (_, _, {position, afterId}) {},
          removeBoardCard: (_, _) => false,
          addLorebook:
              ({
                required name,
                required keys,
                required content,
                storyId,
                enabled = true,
              }) => throw UnimplementedError(),
          updateLorebook: (_) {},
          deleteLorebook: (_) {},
        );
        Future<String> propose() async {
          final r = await tools.execute('deck_manage', {
            'action': 'propose',
            'brief': '开一家炼丹铺',
          }, NaiAgentCancellation());
          return jsonDecode(r['content'].first['text'])['status'];
        }

        expect(await propose(), 'unavailable');
        await controller.submitAndGenerate(rawInput: '上山');
        final arrived = read();
        final pending = Completer<TextStoryPiTurnResult>();
        final offered = Completer<void>();
        fakeBridge.onRunTurn = (_) async {
          expect(await propose(), 'awaiting-player');
          offered.complete();
          return pending.future;
        };
        final canceled = controller.submitAndGenerate(rawInput: '开新铺');
        await offered.future;
        expect(brief(), isNull);
        controller.stopGeneration();
        pending.complete(
          const TextStoryPiTurnResult(text: '迟到', assistantEntryId: 'late'),
        );
        await canceled;
        expect(brief(), isNull);
        var n = 0;
        fakeBridge.onRunTurn = (_) async {
          expect(controller.proposeGame('wrong', '开店'), isFalse);
          expect(await propose(), 'awaiting-player');
          return TextStoryPiTurnResult(
            text: '可在山脚选址。',
            assistantEntryId: 'reply${++n}',
          );
        };
        await controller.submitAndGenerate(rawInput: '我要开炼丹铺');
        expect(brief(), '开一家炼丹铺');
        expect(read().timeline.game(read()), isNull);
        final point = read();
        expect(point.timeline.forGm(point.blocks).brief(point), isNull);
        final length = point.blocks.length;
        controller.declineGame(point);
        expect(brief(), isNull);
        expect(read().blocks, hasLength(length));
        await controller.retryLastBlock();
        expect(brief(), '开一家炼丹铺');
        controller.declineGame(point);
        expect(brief(), '开一家炼丹铺');
        await controller.continueWorldline(start.id, arrived.blocks.last);
        expect(brief(), isNull);
        expect(
          controller.playOnBranch(
            point,
            '过时',
            GameSession.preview(apothecary()),
          ),
          isNull,
        );
      },
    );

    test(
      'A19 line-local activation, one sale and return across a fork',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '山上有人',
          engine: TextStoryEngine.thirdParty,
        );
        TextStory read() => controller.state.activeStory!;
        await controller.submitAndGenerate(rawInput: '走到药庐');
        final before = read();
        final shop =
            GameProgram.fromSource(
                await File('test/data/fixtures/cloud.wof.json').readAsString(),
              )
              ..notes = '幕后事件'
              ..memory = '仅限制作';
        final version = shop.encode(draft: true);
        expect(
          controller.playOnBranch(
            before,
            '不完整',
            GameSession.preview(GameProject.blank('缺页')),
          ),
          isNull,
        );
        final game = GameSession.preview(shop);
        final opened = controller.playOnBranch(before, '开张 · 云外药庐', game)!;
        expect(opened.timeline.game(opened)!.project.program!.editors, isEmpty);
        expect(
          opened.timeline.game(opened)!.project.program!.settings['stock'],
          3,
        );
        final sold = game.perform(0, (
          label: '售出一枚落云丸',
          state: {
            'sold': 1,
            'coins': 27,
            'summary': '库存 2 枚，柜上 27 文',
            'secret': '未见客人',
          },
        ), (_, _, _) => 1);
        final paid = controller.playOnBranch(opened, sold.receipt, sold)!;
        expect(controller.playOnBranch(opened, sold.receipt, sold), isNull);
        expect(read().blocks, hasLength(before.blocks.length + 2));
        expect(fakeBridge.turnCalls, hasLength(1));
        expect(shop.encode(draft: true), version);
        shop.program!.settings['price'] = 99;
        final payload = TextStoryPiBridge.buildTurnUserPayload(
          story: paid,
          availableLorebooks: [],
          userInputText: '继续',
          isOpeningSeed: false,
        );
        expect(payload, contains('库存 2 枚，柜上 27 文'));
        for (final hidden in ['未见客人', '仅限制作', '幕后事件', 'data-action', '重订价牌']) {
          expect(payload, isNot(contains(hidden)));
        }
        expect(
          await controller.continueWorldline(start.id, before.blocks.last),
          isTrue,
        );
        expect(fakeBridge.branchToCalls, isEmpty);
        expect(read().timeline.game(read()), isNull);
        await controller.submitAndGenerate(rawInput: '沿溪而下');
        final other = read();
        expect(other.timeline.game(other), isNull);
        expect(
          await controller.continueWorldline(start.id, paid.blocks.last),
          isTrue,
        );
        expect(fakeBridge.branchToCalls.last, 'a_1');
        await controller.submitAndGenerate(rawInput: '送客');
        final context = fakeBridge.lastContext!;
        expect(context.timeline.receipt(context), contains('柜上 27 文'));
        expect(context.timeline.game(context), isNull);
        expect(context.timeline.parked, isEmpty);
        expect(context.timeline.frames.values.single.keys, ['gameReceipt']);
        await storage.flush();
        final saved = (await storage.loadAll()).stories.singleWhere(
          (s) => s.id == start.id,
        );
        final later = saved.timeline.game(saved)!;
        expect(later.project.program!.settings['price'], 27);
        expect(later.visit(0).frame.custom, {
          'sold': 1,
          'coins': 27,
          'summary': '库存 2 枚，柜上 27 文',
          'secret': '未见客人',
        });
        TextStory at(TextStory stamp) =>
            saved.timeline.restore(saved, stamp.blocks.last)!.story;
        for (final story in [at(other), at(before)]) {
          expect(story.timeline.game(story), isNull);
          expect(story.timeline.receipt(story), isNull);
        }
        final first = at(opened);
        expect(first.timeline.game(first)!.visit(0).frame.custom!['sold'], 0);
        expect(
          controller.playOnBranch(read(), '打烊', null)!.timeline.game(read()),
          isNull,
        );
        await controller.submitAndGenerate(rawInput: '回家');
        expect(read().timeline.game(read()), isNull);
        expect(
          (await storage.exportStoryBundleJson(read())),
          isNot(contains('data-action')),
        );
      },
    );

    test(
      'A10 one shelf story, two continuations, saved leaf, no future knowledge',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '灰烬',
          engine: TextStoryEngine.thirdParty,
        );
        await controller.submitAndGenerate(rawInput: '等船');
        final point = controller.state.activeStory!.blocks.last;
        controller.updateMemory('渡口起雾');
        controller.addLorebook(
          name: '雾号',
          keys: ['汽笛'],
          content: '旧渡口',
          storyId: start.id,
        );
        controller.markWorldline(start.id, point, '  岔路前  ');
        await controller.submitAndGenerate(rawInput: '登船');
        final end = controller.state.activeStory!.blocks.last;
        controller.updateMemory('船长的秘密');
        controller.addLorebook(
          name: '船长',
          keys: ['船长'],
          content: '另一个身份',
          storyId: start.id,
        );
        final prior = fakeBridge.turnCalls.length;
        expect(await controller.continueWorldline(start.id, point), isTrue);
        expect(fakeBridge.branchToCalls.last, 'a_1');
        expect(fakeBridge.turnCalls, hasLength(prior));
        final held = controller.state.activeStory!;
        expect(held.memory, '渡口起雾');
        expect(held.blocks.last.id, point.id);
        expect(held.timeline.notes[TextWorldline.key(point)], '岔路前');
        expect(
          controller.state.lorebooks
              .where((e) => e.storyId == start.id)
              .map((e) => e.name),
          ['雾号'],
        );
        expect(held.timeline.edges(held), hasLength(4));
        await controller.submitAndGenerate(rawInput: '回家');
        expect(fakeBridge.turnCalls.last.branchParentEntryId, 'a_1');
        expect(fakeBridge.lastContext!.timeline.isEmpty, isTrue);
        final fork = controller.state.activeStory!;
        expect(fork.id, start.id);
        expect(fork.blocks.map((b) => b.activeText), isNot(contains('登船')));
        expect(fork.timeline.edges(fork), hasLength(6));
        expect(fork.timeline.parked, hasLength(2));
        expect(
          fork.timeline.parked[end.id]!.block.activeText,
          'Generated prose #2.',
        );
        await storage.flush();
        final stored = (await storage.loadAll()).stories.singleWhere(
          (s) => s.id == start.id,
        );
        expect(stored.timeline.edges(stored), hasLength(6));
        expect(stored.timeline.restore(stored, end)!.story.memory, '船长的秘密');
        expect(
          stored.timeline
              .restore(stored, end)!
              .story
              .blocks
              .last
              .activePiEntryId,
          'a_2',
        );
        expect(
          (await storage.exportStoryBundleJson(stored)),
          isNot(contains('船长的秘密')),
        );
        expect(await controller.continueWorldline(start.id, end), isTrue);
        expect(controller.state.activeStory!.blocks.last.id, end.id);
        expect(
          controller.state.activeStory!.timeline.edges(
            controller.state.activeStory!,
          ),
          hasLength(6),
        );
        expect(
          controller.state.lorebooks
              .where((e) => e.storyId == start.id)
              .map((e) => e.name),
          ['船长', '雾号'],
        );
        controller.markWorldline(start.id, point, '');
        expect(controller.state.activeStory!.timeline.notes, isEmpty);
      },
    );

    test(
      'A11 retries have separate state, compacted leaf is restored, unavailable positions never overwrite live progress',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '钟楼',
          opening: '起雾',
          engine: TextStoryEngine.thirdParty,
        );
        await controller.submitAndGenerate(rawInput: '点灯');
        final first = controller.state.activeStory!.blocks.last;
        controller.updateMemory('白灯');
        await controller.retryLastBlock();
        controller.updateMemory('蓝灯');
        controller.cycleBlockBranch(first.id, -1);
        expect(controller.state.activeStory!.memory, '白灯');
        controller.cycleBlockBranch(first.id, 1);
        expect(controller.state.activeStory!.memory, '蓝灯');
        expect(controller.state.activeStory!.timeline.parked, isEmpty);
        await controller.compactActiveStory();
        final second = controller.state.activeStory!.blocks.last;
        await controller.submitAndGenerate(rawInput: '等船');
        final live = controller.state.activeStory!;
        expect(
          await controller.continueWorldline(start.id, live.blocks.first),
          isFalse,
        );
        fakeBridge.rejectLeaf = true;
        expect(await controller.continueWorldline(start.id, second), isFalse);
        expect(controller.state.activeStory, same(live));
        fakeBridge.rejectLeaf = false;
        expect(await controller.continueWorldline(start.id, second), isTrue);
        expect(fakeBridge.branchToCalls.last, 'cmp_entry_1');
        expect(controller.state.activeStory!.blocks.last.branchIndex, 1);
        expect(await controller.continueWorldline(start.id, first), isTrue);
        expect(fakeBridge.branchToCalls.last, 'a_1');
        expect(controller.state.activeStory!.compactions, isEmpty);
        expect(controller.state.activeStory!.memory, '白灯');
        final count = controller.state.activeStory!.timeline
            .edges(controller.state.activeStory!)
            .length;
        fakeBridge.onRunTurn = (emit) async =>
            const TextStoryPiTurnResult(text: '');
        await controller.submitAndGenerate(rawInput: '未完成的选择');
        expect(
          controller.state.activeStory!.timeline.edges(
            controller.state.activeStory!,
          ),
          hasLength(count),
        );
        expect(
          controller.state.activeStory!.blocks.last.activePiEntryId,
          'a_1',
        );
        expect(
          controller.state.activeStory!.copyWith(id: 'other').timeline.isEmpty,
          isTrue,
        );
      },
    );

    test(
      'A12 a manual save freezes eight seconds while preview pauses time and the active turn can advance',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '候车室',
          engine: TextStoryEngine.thirdParty,
        );
        await controller.submitAndGenerate(rawInput: '看时钟');
        final point = controller.state.activeStory!.blocks.last;
        controller.upsertScheduledEvent(
          start.id,
          TextScheduledEvent(
            id: 'train',
            kind: TextProactiveEventKind.deadline,
            delaySeconds: 30,
            remainingSeconds: 8,
            prompt: '车门即将关闭',
            createdAt: DateTime.now(),
          ),
        );
        double remaining() => controller
            .state
            .activeStory!
            .scheduledEvents
            .single
            .remainingSeconds;
        controller.setProactiveForegroundActive(true);
        controller.viewWorldline(true);
        await controller.tickProactiveForTest(60);
        expect(remaining(), 8);
        controller.markWorldline(start.id, point, '末班车');
        controller.viewWorldline(false);
        await controller.tickProactiveForTest(5);
        expect(remaining(), 3);
        controller.viewWorldline(true);
        expect(await controller.continueWorldline(start.id, point), isTrue);
        expect(remaining(), 8);
        await controller.tickProactiveForTest(60);
        expect(remaining(), 8);
        controller.viewWorldline(false);
        await controller.tickProactiveForTest(5);
        await controller.submitAndGenerate(rawInput: '上车');
        expect(controller.state.activeStory!.scheduledEvents, isEmpty);
        expect(await controller.continueWorldline(start.id, point), isTrue);
        expect(remaining(), 8);
        controller.setProactiveForegroundActive(false);
        controller.markWorldline(start.id, point, '');
        expect(controller.state.activeStory!.timeline.notes, isEmpty);
        expect(controller.state.activeStory!.timeline.parked, hasLength(2));
      },
    );

    test(
      'A09 first turn is provisional until Pi commits, and late text cannot resurrect cancellation',
      () async {
        final start = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '海边',
          engine: TextStoryEngine.thirdParty,
        );
        final result = Completer<TextStoryPiTurnResult>();
        fakeBridge.onRunTurn = (emit) {
          emit(const TextStoryPiTurnEvent(textDelta: '没有完成'));
          return result.future;
        };
        final task = controller.submitAndGenerate(rawInput: '未提交');
        expect(controller.state.generating, isTrue);
        expect(
          (await storage.loadAll()).stories
              .singleWhere((s) => s.id == start.id)
              .blocks,
          isEmpty,
        );
        controller.stopGeneration();
        expect(controller.state.activeStory!.blocks, isEmpty);
        fakeBridge.onRunTurn = null;
        await controller.submitAndGenerate(rawInput: '重新开局');
        result.complete(
          const TextStoryPiTurnResult(
            text: '过期',
            assistantEntryId: 'old',
            userEntryId: 'old-u',
          ),
        );
        await task;
        final one = controller.state.activeStory!;
        expect(one.blocks.map((b) => b.activeText), [
          '重新开局',
          'Generated prose #1.',
        ]);
        expect(one.timeline.frames, hasLength(1));
      },
    );

    test(
      'switching an earlier reply cannot move Pi behind visible turns',
      () async {
        controller.createStory(
          mode: TextStoryMode.adventure,
          title: 'branches',
          engine: TextStoryEngine.thirdParty,
          opening: 'start',
        );
        await controller.submitAndGenerate(rawInput: 'first');
        await controller.retryLastBlock();
        final earlier = controller.state.activeStory!.blocks.last;
        await controller.submitAndGenerate(rawInput: 'second');
        final before = controller.state.activeStory!;
        controller.cycleBlockBranch(earlier.id, -1);
        expect(controller.state.activeStory, same(before));
        expect(fakeBridge.branchToCalls, isEmpty);
        controller.rewindToBlock(earlier.id);
        expect(fakeBridge.branchToCalls.last, 'a_2');
        controller.cycleBlockBranch(earlier.id, -1);
        expect(fakeBridge.branchToCalls.last, 'a_1');
      },
    );

    test(
      'streams Pi turn, retries sibling branch, switches branch, compacts/edits/undoes, and syncs keepThinkingHistory',
      () async {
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
        expect(
          story.compactions.single.summary,
          'Player edited canon summary.',
        );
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
      },
    );

    test(
      'B3 third-party de-NAI: 3-mode composer, verbatim player input, bilateral OOC, edit flush, and independent context/suggestions',
      () async {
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
          TextComposerMode.forStoryMode(
            TextStoryMode.story,
            isThirdParty: true,
          ),
          [TextComposerMode.story, TextComposerMode.ooc],
        );
        expect(
          TextComposerMode.forStoryMode(
            TextStoryMode.story,
            isThirdParty: false,
          ),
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
        final doBlock =
            currentStory.blocks[3]; // doAction after oocAi(blocks[2])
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
        expect(
          afterOocResend.blocks.length,
          3,
        ); // opening + edited oocUser + fresh oocAi
        expect(afterOocResend.blocks[1].source, TextBlockSource.oocUser);
        expect(afterOocResend.blocks[1].activeText, '幕后调整：先描写雨声');
        expect(afterOocResend.blocks[2].source, TextBlockSource.oocAi);
      },
    );

    test(
      'Delta context injection deduplicates slow-changing blocks while keeping Board & Director Guidance per-turn, and keeps scenario boardBlueprint out of authorsNote',
      () {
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
      },
    );
  });
}
