import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/nai_agent/pi_host_client.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_skills_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_contract.dart' as view;
import '../../providers/krita/agent_bridge_draft_test.dart' show EmptyBlocks;
import 'agent_wiring_harness.dart';

class _Client extends Mock implements PiHostClient {}

void main() {
  late AgentWiringHarness h;
  late AgentTestController c;
  setUp(() async {
    h = AgentWiringHarness();
    await h.init(
      overrides: [
        promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
      ],
      skills: const NaiAgentSkillInventory(
        [
          NaiAgentSkill(
            key: 'global/test',
            name: 'test',
            source: 'global',
            state: 'active',
            description: 'Test skill',
          ),
        ],
        0,
        {},
      ),
    );
    c = h.c;
  });
  tearDown(() async => h.dispose());

  testWidgets('draft card and mentions update without rebuilding the sidebar', (
    tester,
  ) async {
    final hiveDirectory = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'agent-draft-ui-',
      );
      Hive.init(directory.path);
      await Hive.openBox(StorageKeys.settingsBox);
      return directory;
    });
    addTearDown(() async {
      await Hive.close();
      await hiveDirectory!.delete(recursive: true);
    });
    final params = h.container.read(generationParamsNotifierProvider.notifier);
    params.updatePromptImmediately('first');
    await h.pump(tester);
    final panel = h.panel(tester);
    expect(find.text('first'), findsOneWidget);

    params.updatePromptImmediately('first, second');
    await tester.pump();
    expect(h.panel(tester), same(panel));
    expect(find.text('first, second'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('agent-input')), '@');
    await tester.pump();
    final mention = find.byKey(const Key('agent-mention-draft/prompt'));
    expect(mention, findsOneWidget);
    final openPanel = h.panel(tester);
    final previous = tester
        .widgetList<Text>(
          find.descendant(of: mention, matching: find.byType(Text)),
        )
        .map((text) => text.data)
        .toList();
    params.updatePromptImmediately('first, second, third');
    await tester.pump();
    expect(h.panel(tester), same(openPanel));
    expect(
      tester
          .widgetList<Text>(
            find.descendant(of: mention, matching: find.byType(Text)),
          )
          .map((text) => text.data),
      isNot(previous),
    );
  });

  testWidgets('/compact clears the input and shows its own busy state', (
    tester,
  ) async {
    const instructions = '保留角色设定';
    final client = _Client();
    late Completer<void> started;
    late Completer<Map<String, dynamic>> result;
    await tester.runAsync(() async {
      await c.updateSettings({'panelExpanded': true});
      started = Completer<void>();
      result = Completer<Map<String, dynamic>>();
      when(() => client.isClosed).thenReturn(false);
      when(() => client.initialState).thenReturn({});
      when(client.cancelSuggestion).thenAnswer((_) async => {});
      when(client.close).thenAnswer((_) async {});
      when(() => client.compact(instructions)).thenAnswer((_) {
        started.complete();
        return result.future;
      });
      c.selected!
        ..client = client
        ..providerId = c.settings.providerId
        ..modelId = c.settings.modelId
        ..reasoningEffort = c.settings.reasoningEffort
        ..modelRevision = c.readModelRevision()
        ..maxRequestsPerRun = c.settings.maxRequestsPerRun
        ..extensionSignature = c.settings.extensionSignature
        ..messages = [
          {'role': 'user', 'content': '之前的问题', 'timestamp': 1000},
          {'role': 'assistant', 'content': '已经完成的回复', 'timestamp': 1100},
        ];
      await c.saveComposer('/compact $instructions');
    });
    await h.pump(tester, width: 320);

    await tester.tap(find.byKey(const Key('agent-send')));
    await tester.runAsync(
      () => started.future.timeout(const Duration(seconds: 3)),
    );
    await tester.pump();
    final input = find.byKey(const Key('agent-input'));
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(h.panel(tester).data.status, view.AgentRunStatus.compacting);
    expect(h.panel(tester).data.thread.last.reply!.live, isFalse);
    expect(find.text('压缩中…'), findsOneWidget);
    expect(find.byKey(const Key('agent-stop')), findsNothing);
    expect(find.byKey(const Key('agent-send-queue')), findsNothing);
    expect(c.calls, isEmpty, reason: 'a builtin is never sent as a prompt');

    await tester.enterText(input, '下一条消息');
    await tester.pump();
    expect(h.panel(tester).data.composer.canSend, isFalse);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      result.complete({'messages': c.selected!.messages});
      await result.future;
    });
    await tester.pumpAndSettle();
    expect(h.panel(tester).data.status, view.AgentRunStatus.idle);
    expect(find.text('压缩中…'), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, '下一条消息');
    expect(find.byKey(const Key('agent-send')), findsOneWidget);
    verify(() => client.compact(instructions)).called(1);
  });

  testWidgets(
    '/new creates a draft and clears only the original command draft',
    (tester) async {
      // Persist one chat so the existing createChat operation must make another.
      final runtime = c.selected!;
      runtime.chat = (await tester.runAsync(
        () => c.store.saveDraftChat(runtime.chat),
      ))!;
      c.chats = [runtime.chat];
      await tester.runAsync(() => c.saveComposer('/new'));
      await h.pump(tester);
      expect(
        await tester.runAsync(
          () => h.panel(tester).actions.onSend(steer: false),
        ),
        true,
      );
      expect(c.selected!.chat.id, isNot(runtime.chat.id));
      expect(c.selected!.chat.isDraft, true);
      expect(runtime.composer.text, isEmpty);
      expect(c.calls, isEmpty);
    },
  );

  testWidgets(
    'slash contracts cover three groups, selection inserts or executes; panels get a minimal hook',
    (tester) async {
      c.selected!.client = null;
      await h.pump(tester);
      var panel = h.panel(tester);
      final skill = panel.data.slashCommands.firstWhere(
        (s) => s.kind == view.AgentSlashCommandKind.skill,
      );
      expect(skill.insertion, '/skill:test ');
      await tester.runAsync(() => panel.actions.onSelectSlashCommand!(skill));
      expect(c.selected!.composer.text, '/skill:test ');
      const template = view.AgentSlashCommand(
        kind: view.AgentSlashCommandKind.template,
        name: 'review',
        description: 'Review',
        argumentHint: '[focus]',
      );
      expect(template.executesOnSelect, false);
      await tester.runAsync(
        () => panel.actions.onSelectSlashCommand!(template),
      );
      expect(c.selected!.composer.text, '/review ');
      final compact = panel.data.slashCommands.firstWhere(
        (s) => s.name == 'compact',
      );
      await tester.runAsync(() => panel.actions.onSelectSlashCommand!(compact));
      expect(c.selected!.composer.text, '/compact ');
      final model = panel.data.slashCommands.firstWhere(
        (s) => s.name == 'model',
      );
      expect(
        await tester.runAsync(() => panel.actions.onSelectSlashCommand!(model)),
        true,
      );
      await tester.pumpAndSettle();
      panel = h.panel(tester);
      expect(panel.data.localAction, view.AgentLocalAction.model);
      expect(panel.data.localActionRevision, 1);
      expect(c.selected!.composer.text, isEmpty);
      expect(c.calls, isEmpty);
      expect(await c.executeSlashCommand('ordinary /new'), isNull);
      expect(await c.executeSlashCommand('/skill:test'), isNull);
      expect(await c.executeSlashCommand('/new invalid'), false);
    },
  );

  testWidgets(
    'suggestion projection is empty-input only; acceptance fills and editing clears',
    (tester) async {
      c.selected!.suggestion = '请继续';
      await h.pump(tester);
      expect(h.panel(tester).data.composer.suggestion, '请继续');
      await tester.runAsync(
        () => h.panel(tester).actions.onAcceptSuggestion!(),
      );
      await tester.pumpAndSettle();
      expect(c.selected!.composer.text, '请继续');
      expect(c.selected!.suggestion, isNull);
      expect(h.panel(tester).data.composer.suggestion, isNull);
      c.selected!.suggestion = 'stale';
      await tester.runAsync(() => c.saveComposer('user typing'));
      expect(c.selected!.suggestion, isNull);
      c.selected!.suggestion = 'disabled';
      await tester.runAsync(() => c.updateSettings({'nextSuggestion': false}));
      expect(c.selected!.suggestion, isNull);
    },
  );

  testWidgets(
    'cache warming status maps decision and time without inventing economics',
    (tester) async {
      c.selected!.cacheWarming = {
        'mode': 'idle',
        'state': 'scheduled',
        'nextWarmAt': 1000,
        'lastWarmAt': 700,
        'warmCount': 3,
        'ttlSeconds': 300,
        'decision': {'expectedSavings': 0.1, 'action': 'warm'},
      };
      await h.pump(tester);
      final data = h.panel(tester).data.usage.cacheWarming!;
      expect(data.mode, 'idle');
      expect(data.state, 'scheduled');
      expect(data.expectedSavings, .1);
      expect(data.action, 'warm');
      expect(data.nextWarmAt!.millisecondsSinceEpoch, 1000);
      expect(data.lastWarmAt!.millisecondsSinceEpoch, 700);
      expect(data.warmCount, 3);
      expect(data.ttlSeconds, 300);
      final defaults = view.AgentCacheWarmingData.fromJson(const {});
      expect(defaults.lastWarmAt, isNull);
      expect(defaults.warmCount, 0);
      expect(defaults.ttlSeconds, isNull);
      expect(
        view.AgentCacheWarmingData.fromJson(const {}).expectedSavings,
        isNull,
      );
    },
  );

  testWidgets(
    'B5·9.1: clicking queue-send clears active IME composing and sends, while Enter preserves IME composing',
    (tester) async {
      await tester.runAsync(() async {
        await c.updateSettings({'panelExpanded': true});
      });
      await h.pump(tester, width: 380);
      c.selected!.running = true;
      c.notifyListeners();
      await tester.pump();

      final inputFinder = find.byKey(const Key('agent-input'));
      await tester.tap(inputFinder);
      await tester.pump();

      final controller = tester.widget<TextField>(inputFinder).controller!;
      // Simulate real Windows Chinese IME active composing text via platform TextInput channel
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '不过你搞错了，改成第三方模型引擎',
          selection: TextSelection.collapsed(offset: 16),
          composing: TextRange(start: 10, end: 16),
        ),
      );
      await tester.pump();
      expect(h.panel(tester).data.composer.canSend, isTrue);

      // Keyboard Enter must NOT send while IME composing is active
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(c.calls, isEmpty);

      // Mouse tap on Queue Send button (Key('agent-send')) clears composing and sends!
      await tester.tap(find.byKey(const Key('agent-send')));
      await tester.pump();
      expect(controller.value.composing, TextRange.empty);
      expect(c.calls, ['send']);
      expect(c.selected!.composer.text, '不过你搞错了，改成第三方模型引擎');

      // AgentSettings.reasoningEffortFor reads target model key cleanly
      const settings = AgentSettings(
        reasoningEfforts: {
          '["prov_opencode","deepseek-v4.1"]': 'max',
        },
      );
      expect(
        settings.reasoningEffortFor('prov_opencode', 'deepseek-v4.1'),
        'max',
      );
      expect(settings.reasoningEffort, isNull);
    },
  );
}
