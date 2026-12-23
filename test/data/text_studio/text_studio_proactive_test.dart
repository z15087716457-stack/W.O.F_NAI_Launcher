import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';

class _ProactiveFakePiBridge implements TextStoryPiEngineBridge {
  final List<({
    String storyId,
    String userInputText,
    bool isOocChat,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextScheduledEvent> pendingAtCall,
  })>
  calls = [];
  int _seq = 0;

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
      isOocChat: isOocChat,
      proactiveTrigger: proactiveTrigger,
      pendingAtCall: story.scheduledEvents,
    ));
    final reply = proactiveTrigger != null
        ? 'Proactive beat #$_seq (${proactiveTrigger.kind.name}): ${proactiveTrigger.prompt}'
        : 'Normal reply #$_seq';
    onEvent(TextStoryPiTurnEvent(textDelta: reply));
    return TextStoryPiTurnResult(
      text: reply,
      thinking: '',
      toolSteps: const [],
      sessionFile: '/fake/story_${story.id}.jsonl',
      userEntryId: 'u_$_seq',
      assistantEntryId: 'a_$_seq',
      contextTokens: 4200,
      contextWindow: 1000000,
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

void main() {
  group('Proactive World models & serialization', () {
    test('TextScheduledEvent, TextProactiveBlockMeta & TextStory round-trip cleanly', () {
      final now = DateTime(2026, 12, 9, 20, 30);
      final ev = TextScheduledEvent(
        id: 'quake_1',
        kind: TextProactiveEventKind.deadline,
        delaySeconds: 25,
        remainingSeconds: 17.5,
        prompt: 'The ceiling beam cracks.',
        label: '强震余波正在逼近',
        tag: '强震警报',
        icon: 'quake',
        tone: '#ff2e63',
        fx: TextProactiveFx.tremor,
        cancelOnUserInput: false, // deadline forces true on fromJson
        paused: true,
        createdAt: now,
      );
      final parsedEv = TextScheduledEvent.fromJson(ev.toJson());
      expect(parsedEv.id, 'quake_1');
      expect(parsedEv.kind, TextProactiveEventKind.deadline);
      expect(parsedEv.delaySeconds, 25);
      expect(parsedEv.remainingSeconds, 17.5);
      expect(parsedEv.label, '强震余波正在逼近');
      expect(parsedEv.tag, '强震警报');
      expect(parsedEv.effectiveIcon, 'quake');
      expect(parsedEv.effectiveTone, '#FF2E63');
      expect(parsedEv.fx, TextProactiveFx.tremor);
      expect(parsedEv.cancelOnUserInput, isTrue);
      expect(parsedEv.paused, isTrue);

      final block = TextStoryBlock(
        id: 'b1',
        source: TextBlockSource.ai,
        branches: const ['轰隆一声巨响。'],
        proactive: parsedEv.toBlockMeta(),
        createdAt: now,
      );
      final parsedBlock = TextStoryBlock.fromJson(block.toJson());
      expect(parsedBlock.source, TextBlockSource.ai);
      expect(parsedBlock.proactive, isNotNull);
      expect(parsedBlock.proactive!.tag, '强震警报');
      expect(parsedBlock.proactive!.effectiveIcon, 'quake');
      expect(parsedBlock.proactive!.effectiveTone, '#FF2E63');

      final story = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        title: '汐见町',
        engine: TextStoryEngine.thirdParty,
        modelId: 'gemini-pro',
        providerId: 'custom',
        proactiveEnabled: true,
        idleFallbackEnabled: true,
        idleFallbackSeconds: 180,
        proactiveBurstCount: 3,
        scheduledEvents: [parsedEv],
        blocks: [parsedBlock],
        createdAt: now,
        updatedAt: now,
      );
      final parsedStory = TextStory.fromJson(story.toJson());
      expect(parsedStory.proactiveEnabled, isTrue);
      expect(parsedStory.idleFallbackEnabled, isTrue);
      expect(parsedStory.idleFallbackSeconds, 180);
      expect(parsedStory.proactiveBurstCount, 3);
      expect(parsedStory.scheduledEvents.length, 1);
      expect(parsedStory.activeDeadlineEvent?.id, 'quake_1');

      // Legacy JSON without proactive fields uses exact locked defaults
      final legacy = TextStory.fromJson({
        'id': 'legacy',
        'mode': 'adventure',
        'title': 'Old Story',
        'engine': 'thirdParty',
        'modelId': 'm1',
        'providerId': 'p1',
        'blocks': const [],
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
      });
      expect(legacy.proactiveEnabled, isTrue);
      expect(legacy.idleFallbackEnabled, isFalse);
      expect(legacy.idleFallbackSeconds, 120);
      expect(legacy.proactiveBurstCount, 0);
      expect(legacy.scheduledEvents, isEmpty);
    });
  });

  group('TextStoryGmTools schedule_event + Pi payload', () {
    test('schedule_event set/list/cancel, disabled & 5-turn burst guardrails', () async {
      final now = DateTime(2026, 12, 9, 20, 40);
      var story = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        title: 'Horror Manor',
        engine: TextStoryEngine.thirdParty,
        modelId: 'm1',
        providerId: 'p1',
        createdAt: now,
        updatedAt: now,
      );

      final tools = TextStoryGmTools(
        storyId: story.id,
        readStory: (id) => id == story.id ? story : null,
        readLorebooks: () => const [],
        upsertBoardCard: (_, _, {position, afterId}) {},
        removeBoardCard: (_, _) => false,
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => throw UnimplementedError(),
        updateLorebook: (_) {},
        deleteLorebook: (_) {},
        upsertScheduledEvent: (id, ev) {
          story = story.copyWith(scheduledEvents: [...story.scheduledEvents, ev]);
          return ev;
        },
        cancelScheduledEvent: (id, {eventId}) {
          final before = story.scheduledEvents.length;
          final next = eventId == null
              ? const <TextScheduledEvent>[]
              : story.scheduledEvents.where((e) => e.id != eventId).toList();
          story = story.copyWith(scheduledEvents: next);
          return before - next.length;
        },
      );

      final cancel = NaiAgentCancellation();
      final res1 = await tools.execute('schedule_event', {
        'action': 'set',
        'id': 'wardrobe_stalker',
        'delay_seconds': 5, // clamped to 10
        'kind': 'deadline',
        'label': '脚步声停在衣柜门外',
        'tag': '致命逼近',
        'icon': 'skull',
        'tone': 'danger',
        'fx': 'pulse',
        'prompt': 'The monster opens the wardrobe.',
      }, cancel);
      final parsed1 = jsonDecode(
        ((res1['content'] as List).first as Map)['text'] as String,
      ) as Map<String, dynamic>;
      expect(parsed1['ok'], isTrue);
      expect((parsed1['event'] as Map)['delay_seconds'], 10);
      expect((parsed1['event'] as Map)['icon'], 'skull');
      expect((parsed1['event'] as Map)['fx'], 'pulse');
      expect((parsed1['event'] as Map)['cancel_on_user_input'], isTrue);

      // Build turn payload: pending event appears in <turn_context>
      final normalPayload = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: const [],
        userInputText: 'Hold breath',
        isOpeningSeed: false,
      );
      expect(normalPayload, contains('[Pending World Events'));
      expect(normalPayload, contains('wardrobe_stalker'));

      // Proactive turn payload wraps in <proactive_event> with final-turn stop note
      final proactivePayload = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: const [],
        userInputText: '',
        isOpeningSeed: false,
        proactiveTrigger: const TextProactiveTurnTrigger(
          kind: TextProactiveEventKind.deadline,
          prompt: 'The monster opens the wardrobe.',
          remainingBurstAfterThis: 0,
        ),
      );
      expect(proactivePayload, contains('<proactive_event kind="deadline">'));
      expect(proactivePayload, contains('do NOT call schedule_event again'));

      // Cancel by id
      final resCancel = await tools.execute('schedule_event', {
        'action': 'cancel',
        'id': 'wardrobe_stalker',
      }, cancel);
      final parsedCancel = jsonDecode(
        ((resCancel['content'] as List).first as Map)['text'] as String,
      ) as Map<String, dynamic>;
      expect(parsedCancel['removed_count'], 1);
      expect(story.scheduledEvents, isEmpty);

      // Burst limit blocks further scheduling
      story = story.copyWith(proactiveBurstCount: 5);
      final resBlocked = await tools.execute('schedule_event', {
        'action': 'set',
        'delay_seconds': 20,
        'kind': 'event',
        'prompt': 'Another knock.',
      }, cancel);
      final parsedBlocked = jsonDecode(
        ((resBlocked['content'] as List).first as Map)['text'] as String,
      ) as Map<String, dynamic>;
      expect(parsedBlocked['ok'], isFalse);
      expect(parsedBlocked['reason'], 'burst_limit_reached');

      // Disabled proactive blocks scheduling
      story = story.copyWith(proactiveBurstCount: 0, proactiveEnabled: false);
      final resDisabled = await tools.execute('schedule_event', {
        'action': 'set',
        'delay_seconds': 20,
        'kind': 'event',
        'prompt': 'Another knock.',
      }, cancel);
      final parsedDisabled = jsonDecode(
        ((resDisabled['content'] as List).first as Map)['text'] as String,
      ) as Map<String, dynamic>;
      expect(parsedDisabled['ok'], isFalse);
      expect(parsedDisabled['reason'], 'disabled');
    });
  });

  group('TextStudioController foreground proactive scheduler', () {
    late Directory tempDir;
    late TextStudioStorageService storage;
    late _ProactiveFakePiBridge fakeBridge;
    late DateTime fakeNow;
    late TextStudioController controller;

    setUp(() async {
      final root = await Directory.systemTemp.createTemp(
        'proactive_world_test_',
      );
      tempDir = root;
      storage = TextStudioStorageService(rootDirProvider: () async => root);
      fakeBridge = _ProactiveFakePiBridge();
      fakeNow = DateTime(2026, 12, 9, 21, 0, 0);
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
        now: () => fakeNow,
      );
      await controller.ensureLoaded();
      controller.createStory(
        mode: TextStoryMode.adventure,
        title: '汐见町',
        opening: '海风掠过防波堤。',
        engine: TextStoryEngine.thirdParty,
      );
    });

    tearDown(() async {
      controller.dispose();
      await storage.flush();
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    });

    test(
      'GM choices survive disabling advice, refresh and disk reload',
      () async {
        final id = controller.state.activeStoryId!;
        controller.updateReadingPrefs(
          controller.state.readingPrefs.copyWith(showSuggestions: false),
        );
        controller.updateStoryStage(
          id,
          choices: const [
            TextAdventureSuggestion(
              mode: TextComposerMode.doAction,
              text: '登船',
            ),
          ],
        );
        expect(
          controller.state.activeStory!.visibleChoices(false).single.text,
          '登船',
        );
        await controller.refreshSuggestions(avoidCurrent: true);
        expect(fakeBridge.calls, isEmpty);
        expect(controller.state.refreshingSuggestions, isFalse);
        await storage.flush();
        final disk = await storage.loadAll();
        final saved = disk.stories.singleWhere((s) => s.id == id);
        expect(saved.visibleChoices(false).single.text, '登船');
        expect(saved.visibleChoices(true).single.curated, isTrue);
        expect(disk.readingPrefs.showSuggestions, isFalse);
        controller.updateStoryStage(id, choices: const []);
        expect(controller.state.activeStory!.visibleChoices(false), isEmpty);
      },
    );

    test('only the current mounted stage can defer a pending event', () async {
      final story = controller.state.activeStory!;
      final prefs = controller.state.readingPrefs;
      expect(prefs.plays(story), isFalse);
      controller.updateReadingPrefs(
        prefs.withPlace(story.id, const StagePlace()),
      );
      expect(controller.state.readingPrefs.plays(story), isTrue);
      controller.upsertScheduledEvent(
        story.id,
        TextScheduledEvent(
          id: 'dock',
          kind: TextProactiveEventKind.event,
          delaySeconds: 20,
          remainingSeconds: 20,
          prompt: 'Bell rings.',
          createdAt: fakeNow,
        ),
      );
      controller.setProactiveForegroundActive(true);
      double remaining() =>
          controller.state.activeStory!.scheduledEvents.single.remainingSeconds;
      final a = Object(), b = Object();
      await controller.tickProactiveForTest(2);
      expect(remaining(), 18);
      controller.setStageReading(story.id, a, true);
      controller.setStageReading(story.id, b, true);
      controller.setStageReading(story.id, a, false);
      await controller.tickProactiveForTest(8);
      expect(remaining(), 18);
      controller.setStageReading(story.id, b, false);
      await controller.tickProactiveForTest(2);
      expect(remaining(), 16);
      expect(fakeBridge.calls, isEmpty);
    });

    test('foreground freeze, hidden typing protection, deadline pause/timeout, and 5-turn breaker', () async {
      final storyId = controller.state.activeStory!.id;
      controller.upsertScheduledEvent(
        storyId,
        TextScheduledEvent(
          id: 'hidden_boom',
          kind: TextProactiveEventKind.event,
          delaySeconds: 10,
          remainingSeconds: 10,
          prompt: 'A distant explosion echoes from the dock.',
          tag: '突发巨响',
          icon: 'quake',
          tone: 'warn',
          fx: TextProactiveFx.tremor,
          cancelOnUserInput: false,
          createdAt: fakeNow,
        ),
      );

      // 1. Backgrounded: ticking does nothing
      controller.setProactiveForegroundActive(false);
      await controller.tickProactiveForTest(15);
      expect(fakeBridge.calls, isEmpty);
      expect(controller.state.activeStory!.scheduledEvents.first.remainingSeconds, 10);

      // 2. Foreground active + user typing: hidden event hits 0 but defers!
      controller.setProactiveForegroundActive(true);
      controller.reportComposerActivity(hasDraft: true, typed: true);
      await controller.tickProactiveForTest(10);
      expect(fakeBridge.calls, isEmpty);
      expect(controller.state.activeStory!.scheduledEvents.first.remainingSeconds, 0);

      // 3. Draft cleared + 5 seconds after last keystroke -> fires!
      controller.reportComposerActivity(hasDraft: false, typed: false);
      fakeNow = fakeNow.add(const Duration(seconds: 5));
      await controller.tickProactiveForTest(0.5);
      expect(fakeBridge.calls.length, 1);
      expect(fakeBridge.calls.last.proactiveTrigger?.kind, TextProactiveEventKind.event);
      final firedBlock = controller.state.activeStory!.blocks.last;
      expect(firedBlock.source, TextBlockSource.ai);
      expect(firedBlock.proactive?.tag, '突发巨响');
      expect(firedBlock.proactive?.effectiveIcon, 'quake');
      expect(controller.state.activeStory!.proactiveBurstCount, 1);

      // 4. Deadline pause & resume -> fires 2nd burst
      controller.upsertScheduledEvent(
        storyId,
        TextScheduledEvent(
          id: 'dl',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 12,
          remainingSeconds: 12,
          prompt: 'Boat light sweeps over the pier.',
          label: '汽艇探照灯逼近',
          icon: 'warning',
          tone: 'danger',
          fx: TextProactiveFx.beacon,
          createdAt: fakeNow,
        ),
      );
      controller.toggleDeadlinePaused();
      await controller.tickProactiveForTest(15);
      expect(fakeBridge.calls.length, 1);
      expect(controller.state.activeStory!.activeDeadlineEvent?.paused, isTrue);

      controller.toggleDeadlinePaused();
      await controller.tickProactiveForTest(12);
      expect(fakeBridge.calls.length, 2);
      expect(fakeBridge.calls.last.proactiveTrigger?.kind, TextProactiveEventKind.deadline);
      expect(controller.state.activeStory!.proactiveBurstCount, 2);

      // 5. Burst up to 5 consecutive turns, then 6th is hard-blocked
      for (var n = 3; n <= 5; n++) {
        controller.upsertScheduledEvent(
          storyId,
          TextScheduledEvent(
            id: 'ev_$n',
            kind: TextProactiveEventKind.event,
            delaySeconds: 10,
            remainingSeconds: 10,
            prompt: 'Follow-up #$n',
            createdAt: fakeNow,
          ),
        );
        await controller.tickProactiveForTest(10);
        expect(controller.state.activeStory!.proactiveBurstCount, n);
      }
      expect(controller.state.activeStory!.proactiveBurstLimitReached, isTrue);
      expect(fakeBridge.calls.last.proactiveTrigger?.remainingBurstAfterThis, 0);

      // Even if an event existed, 6th will not fire while burstCount == 5
      controller.upsertScheduledEvent(
        storyId,
        TextScheduledEvent(
          id: 'ev_6',
          kind: TextProactiveEventKind.event,
          delaySeconds: 10,
          remainingSeconds: 10,
          prompt: 'Should be blocked',
          createdAt: fakeNow,
        ),
      );
      await controller.tickProactiveForTest(15);
      expect(fakeBridge.calls.length, 5);

      // 6. Player replies -> resets burstCount to 0 and clears cancelOnUserInput events
      await controller.submitAndGenerate(rawInput: '我躲进礁石后面');
      expect(controller.state.activeStory!.proactiveBurstCount, 0);
      expect(controller.state.activeStory!.scheduledEvents, isEmpty);
    });

    test('optional idle fallback defaults OFF, fires once when ON, and resets on undo/rewind', () async {
      final story = controller.state.activeStory!;
      expect(story.proactiveEnabled, isTrue);
      expect(story.idleFallbackEnabled, isFalse);

      controller.setProactiveForegroundActive(true);
      await controller.tickProactiveForTest(300);
      expect(fakeBridge.calls, isEmpty);

      // Enable idle fallback (60s)
      controller.updateProactiveSettings(
        idleFallbackEnabled: true,
        idleFallbackSeconds: 60,
      );
      await controller.tickProactiveForTest(59);
      expect(fakeBridge.calls, isEmpty);

      await controller.tickProactiveForTest(1.5);
      expect(fakeBridge.calls.length, 1);
      expect(fakeBridge.calls.last.proactiveTrigger?.kind, TextProactiveEventKind.idle);
      expect(controller.state.activeStory!.blocks.last.proactive?.kind, TextProactiveEventKind.idle);

      // Does not loop endlessly on further silence
      await controller.tickProactiveForTest(300);
      expect(fakeBridge.calls.length, 1);

      // Undo clears scheduled events & resets burst count
      controller.upsertScheduledEvent(
        story.id,
        TextScheduledEvent(
          id: 'ghost',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 20,
          remainingSeconds: 20,
          prompt: 'Ghost timer',
          createdAt: fakeNow,
        ),
      );
      controller.undoLastBlock();
      expect(controller.state.activeStory!.scheduledEvents, isEmpty);
      expect(controller.state.activeStory!.proactiveBurstCount, 0);
    });
  });
}
