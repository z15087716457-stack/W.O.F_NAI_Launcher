// Formal offline regressions for A03 (#50) and A03b (#72):
// - Real AgentWiring + AgentPromptSetCard + NaiAgentGenerationHost
// - Pre-flight admission preserves original draft on insufficient balance /
//   Opus repricing without bypassing confirmation
// - Post-import pre-admission failure rolls back only when draft version is
//   unchanged and never overwrites newer user edits
// - Container-scoped undo survives unmount/remount while subsequent edits
//   invalidate undo via monotonic bridge draft epoch
// - Two prompt-set cards sharing one workbench serialize balance waits and
//   support reversible LIFO undo without clobbering intervening edits

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/generation_tools.dart';
import 'package:nai_launcher/core/nai_agent/prompt_set_tools.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/data/models/image/image_operation.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/repositories/prompt_block_repository.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_generation_binding.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_window_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_contract.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_parts.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_prompt_set_card.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_prompt_set_actions.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_thread_mapper.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_wiring.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent_generation_host.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings;
import '../../providers/nai_agent/generation_binding_test.dart'
    show
        ControlledAgentGeneration,
        GenerationTestAuth,
        GenerationTestLibrary,
        GenerationTestVibes;
import 'agent_wiring_harness.dart' show AgentWiringHarness, agentTestConfig;

class _OfflineBlockingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw StateError('Offline test blocked network request: ${options.uri}');
  }

  @override
  void close({bool force = false}) {}
}

Dio _createOfflineDio() => Dio()..httpClientAdapter = _OfflineBlockingAdapter();

class _AgentProbeStorage extends MemoryDraftSettings {
  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    if (key == StorageKeys.promptAssistantConfigJson) {
      return agentTestConfig.encode() as T;
    }
    return super.getSetting<T>(key, defaultValue: defaultValue);
  }
}

class _GatedSubscription extends SubscriptionNotifier {
  _GatedSubscription({required this.initial, this.onRefresh});

  final UserSubscription initial;
  Future<UserSubscription?> Function()? onRefresh;
  int refreshCalls = 0;

  @override
  SubscriptionState build() {
    ref.keepAlive();
    return SubscriptionState.loaded(initial);
  }

  void setSubscription(UserSubscription next) {
    state = SubscriptionState.loaded(next);
  }

  @override
  Future<bool> refreshBalance() async {
    refreshCalls++;
    final next = await onRefresh?.call();
    if (next != null) {
      state = SubscriptionState.loaded(next);
    }
    return true;
  }

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) {}
}

class _RejectingGeneration extends ImageGenerationNotifier {
  int attempts = 0;

  @override
  ImageGenerationState build() => const ImageGenerationState();

  @override
  Future<void> generate(
    ImageParams params, {
    GenerationBatchCallback? onBatchEvent,
    int? imagesPerRequestOverride,
    ImageOperation? operation,
    ImageWorkflowState? workflowOverride,
  }) async {
    attempts++;
    // Intentionally leave generationRunId unchanged to simulate rejected start.
  }
}

Uint8List _png(int size) =>
    Uint8List.fromList(img.encodePng(img.Image(width: size, height: size)));

Map<String, dynamic> _independentSetInput({
  required String title,
  required String cardId,
  required String main,
  Map<String, dynamic>? generation,
}) => {
  'action': 'create',
  'kind': '分镜卡',
  'kind_icon': 'film',
  'title': title,
  'unit': '幕',
  'ordered': false,
  'items': [
    {
      'card_id': cardId,
      'icon': 'rain',
      'title': title,
      'main': main,
      if (generation != null) 'generation': generation,
    },
  ],
};

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() ready, {
  int maxSteps = 100,
}) async {
  for (var i = 0; i < maxSteps && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(ready(), isTrue);
}

Future<bool> _action(WidgetTester tester, Future<bool> Function() start) async {
  var done = false;
  final future = start().whenComplete(() => done = true);
  await _pumpUntil(tester, () => done, maxSteps: 300);
  return future;
}

// Hive writes started by button callbacks can complete on the widget test
// clock. Advance both clocks until all handles are safely closed.
Future<void> _closeHive(WidgetTester tester) async {
  var closed = false;
  final closing = Hive.close().whenComplete(() => closed = true);
  await _pumpUntil(tester, () => closed, maxSteps: 300);
  await closing;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadStudioCaptureFonts);

  group('A03 (#50): Prompt-set admission safety & rollback', () {
    testWidgets(
      'insufficient balance and Opus repricing preserve original draft without bypassing confirmation',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final root = Directory.systemTemp.createTempSync('a03-preflight-');
        final blockStorage = PromptBlockStorage(hivePath: root.path);
        await tester.runAsync(() async {
          Hive.init(root.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorage.init();
        });

        final subscription = _GatedSubscription(
          initial: const UserSubscription(
            tier: 3,
            active: true,
            trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 2),
          ),
        );
        final harness = AgentWiringHarness();
        addTearDown(() async {
          await harness.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await root.exists()) await root.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harness.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              naiAgentWindowHostProvider.overrideWithValue(null),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorage),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                ControlledAgentGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
              subscriptionNotifierProvider.overrideWith(() => subscription),
            ],
          ),
        );

        final container = harness.container;
        container.read(subscriptionNotifierProvider);
        await container.read(promptBlockLibraryNotifierProvider.future);
        final workspace = harness.c.selected!.workspace;
        final sets = NaiAgentPromptSets(workspace.agentDirectory);
        final created = (await tester.runAsync(
          () => sets.execute({
            'action': 'create',
            'kind': '分镜卡',
            'kind_icon': 'film',
            'title': 'Paid Deck',
            'unit': '幕',
            'ordered': false,
            'items': [
              {
                'card_id': 'paid-1',
                'icon': 'rain',
                'title': 'Paid Scene',
                'main': 'card ocean scene',
                'generation': {'steps': 36, 'width': 1024, 'height': 1536},
              },
              {
                'card_id': 'opus-1',
                'icon': 'rain',
                'title': 'Opus Scene',
                'main': 'card repriced scene',
              },
            ],
          }, NaiAgentCancellation()),
        ))!;
        final setId = created['details']['set_id'] as String;
        harness.c.selected!.messages = [
          {'role': 'user', 'content': 'Make cards'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-a03',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-a03',
            'details': created['details'],
          },
        ];
        harness.c.selected!.uiRevision++;

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel(ImageModels.animeDiffusionV5Full);
        params.updatePromptImmediately('original user draft');
        params.updateSize(1024, 1024);

        await harness.pump(
          tester,
          width: 1250,
          height: 760,
          settle: false,
          child: const UiScale(
            scale: 1,
            child: NaiAgentIntegrationScope(
              child: NaiAgentGenerationHost(child: SizedBox.expand()),
            ),
          ),
        );

        final windowCtrl = container.read(naiAgentWindowControllerProvider);
        await tester.runAsync(windowCtrl.open);
        container
            .read(naiAgentUiPreferencesProvider)
            .replace(harness.c.settings);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await _pumpUntil(
          tester,
          () =>
              find.byType(AgentPromptSetCard).evaluate().isNotEmpty &&
              tester
                      .widget<AgentPromptSetCard>(
                        find.byType(AgentPromptSetCard).first,
                      )
                      .data !=
                  null,
        );

        final cardFinder = find.byKey(ValueKey('prompt-set-$setId'));
        final genBtn = find.descendant(
          of: cardFinder,
          matching: find.byKey(const Key('agent-ps-generate')),
        );
        final native =
            container.read(imageGenerationNotifierProvider.notifier)
                as ControlledAgentGeneration;

        // 1) Insufficient balance -> 0 requests and original draft untouched.
        await tester.ensureVisible(genBtn);
        await tester.tap(genBtn);
        await _pumpUntil(
          tester,
          () =>
              subscription.refreshCalls == 1 &&
              container.read(agentPromptSetBusyProvider).isEmpty,
        );
        expect(native.requests, isEmpty);
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'original user draft',
        );

        // 2) Opus free + 1 precise ref: initial quote 5, balance 2 triggers
        //    refresh -> server returns balance 500 with Opus exhausted so price
        //    jumps -> quote_changed, 0 requests, draft untouched.
        params.addPreciseReference(_png(64), type: PreciseRefType.character);
        subscription.setSubscription(
          const UserSubscription(
            tier: 3,
            active: true,
            trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 2),
            usage: OpusUsage(percent: 10, isNegative: false),
          ),
        );
        subscription.onRefresh = () async => const UserSubscription(
          tier: 3,
          active: true,
          trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 500),
          usage: OpusUsage(percent: 0, isNegative: true),
        );
        await tester.pump();

        final nextBtn = find.descendant(
          of: cardFinder,
          matching: find.byKey(const Key('agent-ps-next')),
        );
        await tester.ensureVisible(nextBtn);
        await tester.tap(nextBtn);
        await tester.pump();

        await tester.ensureVisible(genBtn);
        await tester.tap(genBtn);
        await _pumpUntil(
          tester,
          () =>
              subscription.refreshCalls == 2 &&
              container.read(agentPromptSetBusyProvider).isEmpty,
        );
        expect(native.requests, isEmpty);
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'original user draft',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'post-import admission rejection rolls back unchanged draft, and never overwrites newer user edits',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final root = Directory.systemTemp.createTempSync('a03-rollback-');
        final blockStorage = PromptBlockStorage(hivePath: root.path);
        await tester.runAsync(() async {
          Hive.init(root.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorage.init();
        });

        final backupEntered = Completer<void>();
        final backupRelease = Completer<void>();
        var holdBackup = false;

        final harness = AgentWiringHarness();
        addTearDown(() async {
          if (!backupRelease.isCompleted) backupRelease.complete();
          await harness.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await root.exists()) await root.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harness.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorage),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                _RejectingGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
              subscriptionNotifierProvider.overrideWith(
                () => _GatedSubscription(
                  initial: const UserSubscription(
                    tier: 3,
                    active: true,
                    trainingStepsLeft: TrainingStepsInfo(
                      fixedTrainingStepsLeft: 500,
                    ),
                  ),
                ),
              ),
              agentPromptSetGenerationProvider.overrideWith((ref, key) {
                var alive = true;
                ref.onDispose(() => alive = false);
                final bound = bindNaiAgentGeneration(
                  ref,
                  Directory(key.$1),
                  NaiAgentConversationOwner(key.$2, key.$3),
                  () =>
                      naiAgentGenerationBusy(ref, includePromptSetBusy: false),
                  () => alive,
                );
                return NaiAgentGenerationTools(
                  readInput: bound.readInput,
                  approve: bound.approve,
                  isAlive: bound.isAlive,
                  start: bound.start,
                  refreshBalance: bound.refreshBalance,
                  autoApprove: bound.autoApprove,
                  backup: (input) async {
                    final path = await bound.backup(input);
                    if (holdBackup) {
                      if (!backupEntered.isCompleted) backupEntered.complete();
                      await backupRelease.future;
                    }
                    return path;
                  },
                );
              }),
            ],
          ),
        );

        final container = harness.container;
        container.read(subscriptionNotifierProvider);
        await container.read(promptBlockLibraryNotifierProvider.future);
        final workspace = harness.c.selected!.workspace;
        final sets = NaiAgentPromptSets(workspace.agentDirectory);
        final created = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Rollback Card',
              cardId: 'rb-1',
              main: 'card replaced prompt',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final setId = created['details']['set_id'] as String;
        harness.c.selected!.messages = [
          {'role': 'user', 'content': 'Card'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-rb',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-rb',
            'details': created['details'],
          },
        ];
        harness.c.selected!.uiRevision++;

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel(ImageModels.animeDiffusionV5Full);
        params.updatePromptImmediately('original draft before reject');
        params.updateSize(1024, 1024);

        await harness.pump(tester, width: 520, height: 760, settle: false);
        await _pumpUntil(
          tester,
          () =>
              find.byType(AgentPromptSetCard).evaluate().isNotEmpty &&
              tester
                      .widget<AgentPromptSetCard>(
                        find.byType(AgentPromptSetCard).first,
                      )
                      .data !=
                  null,
        );

        final action = harness.panel(tester).actions.onPromptSetAction!;

        // 3a) Unchanged draft when start() rejects -> rolls back to original.
        await _action(
          tester,
          () => action(setId, 0, AgentPromptSetAction.generate, 'rb-1'),
        );
        await tester.pump();
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'original draft before reject',
        );
        expect(
          Directory(
            '${workspace.agentDirectory.path}/draft-backups',
          ).listSync(),
          isNotEmpty,
        );

        // 3b) User edits draft during backup -> rollback MUST NOT clobber edit.
        holdBackup = true;
        final pending = _action(
          tester,
          () => action(setId, 0, AgentPromptSetAction.generate, 'rb-1'),
        );
        Future<void> editDuringBackup() async {
          await backupEntered.future;
          params.updatePromptImmediately('user newer edit during backup');
          backupRelease.complete();
        }

        unawaited(editDuringBackup());
        await pending;
        expect(backupEntered.isCompleted, isTrue);
        await tester.pump();
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'user newer edit during backup',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'remounting AgentWiring preserves prompt-set undo while manual edit invalidates undo',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final root = Directory.systemTemp.createTempSync('a03-remount-');
        final blockStorage = PromptBlockStorage(hivePath: root.path);
        await tester.runAsync(() async {
          Hive.init(root.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorage.init();
        });

        final harness = AgentWiringHarness();
        addTearDown(() async {
          await harness.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await root.exists()) await root.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harness.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorage),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                ControlledAgentGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
            ],
          ),
        );

        final container = harness.container;
        await container.read(promptBlockLibraryNotifierProvider.future);
        final workspace = harness.c.selected!.workspace;
        final sets = NaiAgentPromptSets(workspace.agentDirectory);
        final created = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Remount Card',
              cardId: 'rm-1',
              main: 'imported prompt',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final setId = created['details']['set_id'] as String;
        harness.c.selected!.messages = [
          {'role': 'user', 'content': 'Card'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-rm',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-rm',
            'details': created['details'],
          },
        ];
        harness.c.selected!.uiRevision++;

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updatePromptImmediately('before import');

        await harness.pump(tester, width: 520, height: 760, settle: false);
        await _pumpUntil(
          tester,
          () =>
              find.byType(AgentPromptSetCard).evaluate().isNotEmpty &&
              tester
                      .widget<AgentPromptSetCard>(
                        find.byType(AgentPromptSetCard).first,
                      )
                      .data !=
                  null,
        );

        final action = harness.panel(tester).actions.onPromptSetAction!;
        expect(
          await _action(
            tester,
            () => action(setId, 0, AgentPromptSetAction.import, 'rm-1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'imported prompt',
        );

        // Full unmount & remount with a fresh key (StyleLabWiring route switch).
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: AppTheme.getTheme(AppStyle.geist, Brightness.light),
              home: const Scaffold(body: SizedBox.shrink()),
            ),
          ),
        );
        await tester.pump();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: AppTheme.getTheme(AppStyle.geist, Brightness.light),
              home: Scaffold(body: AgentWiring(key: UniqueKey())),
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () =>
              find.byType(AgentPromptSetCard).evaluate().isNotEmpty &&
              tester
                      .widget<AgentPromptSetCard>(
                        find.byType(AgentPromptSetCard).first,
                      )
                      .data !=
                  null,
        );

        final remountedCard = tester
            .widget<AgentPromptSetCard>(find.byType(AgentPromptSetCard).first)
            .data!;
        expect(remountedCard.canUndoImport, isTrue);
        expect(
          await _action(
            tester,
            () => harness.panel(tester).actions.onPromptSetAction!(
              setId,
              0,
              AgentPromptSetAction.undo,
              'rm-1',
            ),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'before import',
        );

        // Control: subsequent edit + revert still invalidates undo via epoch.
        expect(
          await _action(
            tester,
            () => harness.panel(tester).actions.onPromptSetAction!(
              setId,
              0,
              AgentPromptSetAction.import,
              'rm-1',
            ),
          ),
          isTrue,
        );
        await tester.pump();
        final importedVersion = container
            .read(agentPromptSetImportsProvider)
            .chain
            .last
            .entry
            .version;
        params.updatePromptImmediately('imported prompt ');
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester
              .widget<AgentPromptSetCard>(find.byType(AgentPromptSetCard).first)
              .data!
              .canUndoImport,
          isFalse,
        );
        params.updatePromptImmediately('imported prompt');
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          container.read(bridgeDraftVersionProvider),
          isNot(importedVersion),
        );
        await tester.pump();
        expect(
          tester
              .widget<AgentPromptSetCard>(find.byType(AgentPromptSetCard).first)
              .data!
              .canUndoImport,
          isFalse,
        );
        expect(
          await _action(
            tester,
            () => harness.panel(tester).actions.onPromptSetAction!(
              setId,
              0,
              AgentPromptSetAction.undo,
              'rm-1',
            ),
          ),
          isFalse,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('A03b (#72): Two prompt-set cards sharing one workbench', () {
    testWidgets(
      'set-A waiting on refreshBalance blocks set-B UI and callback interleaving, keeps draft intact until admission, then completes cleanly',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final root = Directory.systemTemp.createTempSync('a03b-interleave-');
        final blockStorage = PromptBlockStorage(hivePath: root.path);
        await tester.runAsync(() async {
          Hive.init(root.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorage.init();
        });

        final refreshEntered = Completer<void>();
        final refreshRelease = Completer<UserSubscription?>();
        final subscription = _GatedSubscription(
          initial: const UserSubscription(
            tier: 3,
            active: true,
            trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 2),
          ),
          onRefresh: () {
            if (!refreshEntered.isCompleted) refreshEntered.complete();
            return refreshRelease.future;
          },
        );

        final harness = AgentWiringHarness();
        addTearDown(() async {
          if (!refreshRelease.isCompleted) refreshRelease.complete(null);
          await harness.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await root.exists()) await root.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harness.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorage),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                ControlledAgentGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
              subscriptionNotifierProvider.overrideWith(() => subscription),
            ],
          ),
        );

        final container = harness.container;
        container.read(subscriptionNotifierProvider);
        await container.read(promptBlockLibraryNotifierProvider.future);
        final workspace = harness.c.selected!.workspace;
        final sets = NaiAgentPromptSets(workspace.agentDirectory);
        final createdA = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Set A',
              cardId: 'card-a1',
              main: '1girl, red dress',
              generation: {'steps': 36, 'width': 1024, 'height': 1536},
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final createdB = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Set B',
              cardId: 'card-b1',
              main: '1boy, blue armor',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final setIdA = createdA['details']['set_id'] as String;
        final setIdB = createdB['details']['set_id'] as String;

        harness.c.selected!.messages = [
          {'role': 'user', 'content': 'Two sets'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-a',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
              {
                'type': 'toolCall',
                'id': 'ps-b',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-a',
            'details': createdA['details'],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-b',
            'details': createdB['details'],
          },
        ];
        harness.c.selected!.uiRevision++;

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel(ImageModels.animeDiffusionV5Full);
        params.updatePromptImmediately('original user draft');
        params.updateSize(1024, 1024);

        final native =
            container.read(imageGenerationNotifierProvider.notifier)
                as ControlledAgentGeneration;

        await harness.pump(tester, width: 520, height: 1350, settle: false);
        await _pumpUntil(tester, () {
          final cards = find.byType(AgentPromptSetCard);
          return cards.evaluate().length == 2 &&
              tester
                  .widgetList<AgentPromptSetCard>(cards)
                  .every((w) => w.data != null);
        });

        final cardAFinder = find.byKey(ValueKey('prompt-set-$setIdA'));
        final cardBFinder = find.byKey(ValueKey('prompt-set-$setIdB'));
        final setAGenBtn = find.descendant(
          of: cardAFinder,
          matching: find.byKey(const Key('agent-ps-generate')),
        );
        final setBImportBtn = find.descendant(
          of: cardBFinder,
          matching: find.byKey(const Key('agent-ps-import')),
        );
        final setBGenBtn = find.descendant(
          of: cardBFinder,
          matching: find.byKey(const Key('agent-ps-generate')),
        );

        await tester.ensureVisible(setAGenBtn);
        await tester.tap(setAGenBtn);
        await _pumpUntil(tester, () => refreshEntered.isCompleted);
        await tester.pump();

        // While Set A awaits balance refresh:
        // 1. Original draft has NOT been overwritten yet.
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'original user draft',
        );
        // 2. Both Set A and Set B action buttons are disabled (no interleaving).
        expect(tester.widget<AgentButton>(setAGenBtn).onPressed, isNull);
        expect(tester.widget<AgentButton>(setBImportBtn).onPressed, isNull);
        expect(tester.widget<AgentButton>(setBGenBtn).onPressed, isNull);
        // 3. Set B shows NO false generating placeholder.
        expect(
          tester.widget<AgentPromptSetCard>(cardBFinder).data!.busyIndex,
          isNull,
        );
        expect(
          tester.widget<AgentPromptSetCard>(cardBFinder).data!.draftBusy,
          isTrue,
        );
        // 4. Direct callback to Set B is rejected.
        expect(
          await _action(
            tester,
            () => harness.panel(tester).actions.onPromptSetAction!(
              setIdB,
              0,
              AgentPromptSetAction.import,
              'card-b1',
            ),
          ),
          isFalse,
        );
        // 5. Global Agent busy boundary also sees Set A busy (blocks Pi writes).
        final refProvider = Provider<Ref>((ref) => ref);
        expect(naiAgentGenerationBusy(container.read(refProvider)), isTrue);

        // Release balance refresh with sufficient balance -> Set A imports & starts.
        refreshRelease.complete(
          const UserSubscription(
            tier: 3,
            active: true,
            trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 500),
          ),
        );
        await _pumpUntil(tester, () => native.requests.isNotEmpty);
        expect(native.requests, hasLength(1));
        expect(native.requests.single.prompt, '1girl, red dress');
        await tester.runAsync(() async => native.finish());
        await _pumpUntil(
          tester,
          () => container.read(agentPromptSetBusyProvider).isEmpty,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'sequential Set A -> Set B imports undo back to original draft in LIFO order, while intervening edit blocks older card undo',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final root = Directory.systemTemp.createTempSync('a03b-undo-chain-');
        final blockStorage = PromptBlockStorage(hivePath: root.path);
        await tester.runAsync(() async {
          Hive.init(root.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorage.init();
        });

        final harness = AgentWiringHarness();
        addTearDown(() async {
          await harness.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await root.exists()) await root.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harness.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorage),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                ControlledAgentGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
            ],
          ),
        );

        final container = harness.container;
        await container.read(promptBlockLibraryNotifierProvider.future);
        final workspace = harness.c.selected!.workspace;
        final sets = NaiAgentPromptSets(workspace.agentDirectory);
        final createdA = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Set A',
              cardId: 'card-a1',
              main: '1girl, red dress',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final createdB = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Set B',
              cardId: 'card-b1',
              main: '1boy, blue armor',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final setIdA = createdA['details']['set_id'] as String;
        final setIdB = createdB['details']['set_id'] as String;

        harness.c.selected!.messages = [
          {'role': 'user', 'content': 'Two sets'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-a',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
              {
                'type': 'toolCall',
                'id': 'ps-b',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-a',
            'details': createdA['details'],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-b',
            'details': createdB['details'],
          },
        ];
        harness.c.selected!.uiRevision++;

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updatePromptImmediately('original user draft');

        await harness.pump(tester, width: 520, height: 1350, settle: false);
        await _pumpUntil(tester, () {
          final cards = find.byType(AgentPromptSetCard);
          return cards.evaluate().length == 2 &&
              tester
                  .widgetList<AgentPromptSetCard>(cards)
                  .every((w) => w.data != null);
        });

        final cardAFinder = find.byKey(ValueKey('prompt-set-$setIdA'));
        final cardBFinder = find.byKey(ValueKey('prompt-set-$setIdB'));
        final action = harness.panel(tester).actions.onPromptSetAction!;

        // 1) Import A -> Import B -> Undo B -> Undo A restores original draft.
        expect(
          await _action(
            tester,
            () => action(setIdA, 0, AgentPromptSetAction.import, 'card-a1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          await _action(
            tester,
            () => action(setIdB, 0, AgentPromptSetAction.import, 'card-b1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          tester.widget<AgentPromptSetCard>(cardAFinder).data!.canUndoImport,
          isFalse,
        );
        expect(
          tester.widget<AgentPromptSetCard>(cardBFinder).data!.canUndoImport,
          isTrue,
        );

        expect(
          await _action(
            tester,
            () => action(setIdB, 0, AgentPromptSetAction.undo, 'card-b1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          '1girl, red dress',
        );
        expect(
          tester.widget<AgentPromptSetCard>(cardAFinder).data!.canUndoImport,
          isTrue,
        );

        expect(
          await _action(
            tester,
            () => action(setIdA, 0, AgentPromptSetAction.undo, 'card-a1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'original user draft',
        );

        // 2) Intervening manual edit between A and B breaks chain so Undo A
        //    cannot overwrite the user's manual edit after Undo B.
        expect(
          await _action(
            tester,
            () => action(setIdA, 0, AgentPromptSetAction.import, 'card-a1'),
          ),
          isTrue,
        );
        await tester.pump();
        params.updatePromptImmediately('user manual tweak');
        await tester.pump();
        expect(
          await _action(
            tester,
            () => action(setIdB, 0, AgentPromptSetAction.import, 'card-b1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          await _action(
            tester,
            () => action(setIdB, 0, AgentPromptSetAction.undo, 'card-b1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'user manual tweak',
        );
        expect(
          tester.widget<AgentPromptSetCard>(cardAFinder).data!.canUndoImport,
          isFalse,
        );
        expect(
          await _action(
            tester,
            () => action(setIdA, 0, AgentPromptSetAction.undo, 'card-a1'),
          ),
          isFalse,
        );
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'user manual tweak',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'post-admission export failure does not roll back admitted draft, while pre-admission failure after unmount still rolls back via service.ref',
      (tester) async {
        // Part A: post-admission failure in `completed` must NOT roll back.
        SharedPreferences.setMockInitialValues({});
        final rootA = Directory.systemTemp.createTempSync('a03-post-admit-');
        final blockStorageA = PromptBlockStorage(hivePath: rootA.path);
        await tester.runAsync(() async {
          Hive.init(rootA.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorageA.init();
        });

        var completedThrown = false;
        final harnessA = AgentWiringHarness();
        addTearDown(() async {
          await harnessA.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await rootA.exists()) await rootA.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harnessA.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorageA),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                ControlledAgentGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
              subscriptionNotifierProvider.overrideWith(
                () => _GatedSubscription(
                  initial: const UserSubscription(
                    tier: 3,
                    active: true,
                    trainingStepsLeft: TrainingStepsInfo(
                      fixedTrainingStepsLeft: 500,
                    ),
                  ),
                ),
              ),
              agentPromptSetGenerationProvider.overrideWith((ref, key) {
                var alive = true;
                ref.onDispose(() => alive = false);
                return bindNaiAgentGeneration(
                  ref,
                  Directory(key.$1),
                  NaiAgentConversationOwner(key.$2, key.$3),
                  () =>
                      naiAgentGenerationBusy(ref, includePromptSetBusy: false),
                  () => alive,
                  completed: (_, __) async {
                    completedThrown = true;
                    throw const NaiAgentToolError(
                      'closed',
                      'Conversation closed',
                    );
                  },
                );
              }),
            ],
          ),
        );

        final containerA = harnessA.container;
        containerA.read(subscriptionNotifierProvider);
        await containerA.read(promptBlockLibraryNotifierProvider.future);
        final workspaceA = harnessA.c.selected!.workspace;
        final setsA = NaiAgentPromptSets(workspaceA.agentDirectory);
        final createdA = (await tester.runAsync(
          () => setsA.execute(
            _independentSetInput(
              title: 'Admitted Card',
              cardId: 'admit-1',
              main: 'card admitted prompt',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final setIdA = createdA['details']['set_id'] as String;
        harnessA.c.selected!.messages = [
          {'role': 'user', 'content': 'Card'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-admit',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-admit',
            'details': createdA['details'],
          },
        ];
        harnessA.c.selected!.uiRevision++;

        final paramsA = containerA.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsA.updateModel(ImageModels.animeDiffusionV5Full);
        paramsA.updatePromptImmediately('original before post-admit');
        paramsA.updateSize(1024, 1024);

        await harnessA.pump(tester, width: 520, height: 760, settle: false);
        await _pumpUntil(
          tester,
          () =>
              find.byType(AgentPromptSetCard).evaluate().isNotEmpty &&
              tester
                      .widget<AgentPromptSetCard>(
                        find.byType(AgentPromptSetCard).first,
                      )
                      .data !=
                  null,
        );

        final nativeA =
            containerA.read(imageGenerationNotifierProvider.notifier)
                as ControlledAgentGeneration;
        var doneA = false;
        final futureA = harnessA
            .panel(tester)
            .actions
            .onPromptSetAction!(
              setIdA,
              0,
              AgentPromptSetAction.generate,
              'admit-1',
            )
            .whenComplete(() => doneA = true);
        await _pumpUntil(
          tester,
          () => nativeA.requests.isNotEmpty,
          maxSteps: 300,
        );
        await tester.runAsync(() async => nativeA.finish());
        await _pumpUntil(tester, () => doneA, maxSteps: 300);
        await futureA;
        await tester.pump();

        expect(completedThrown, isTrue);
        expect(nativeA.requests, hasLength(1));
        expect(
          containerA.read(generationParamsNotifierProvider).prompt,
          'card admitted prompt',
        );
        expect(containerA.read(agentPromptSetBusyProvider), isEmpty);
        expect(
          containerA
              .read(agentPromptSetImportsProvider)
              .canUndo(
                '${workspaceA.id}/${harnessA.c.selected!.chat.id}/$setIdA',
                containerA.read(bridgeDraftVersionProvider),
              ),
          isTrue,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'pre-admission rejection after AgentWiring unmounts still rolls back cleanly via service.ref',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final root = Directory.systemTemp.createTempSync('a03-unmount-rb-');
        final blockStorage = PromptBlockStorage(hivePath: root.path);
        await tester.runAsync(() async {
          Hive.init(root.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorage.init();
        });

        final backupEntered = Completer<void>();
        final backupRelease = Completer<void>();
        final harness = AgentWiringHarness();
        addTearDown(() async {
          if (!backupRelease.isCompleted) backupRelease.complete();
          await harness.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await root.exists()) await root.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harness.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorage),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                _RejectingGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
              subscriptionNotifierProvider.overrideWith(
                () => _GatedSubscription(
                  initial: const UserSubscription(
                    tier: 3,
                    active: true,
                    trainingStepsLeft: TrainingStepsInfo(
                      fixedTrainingStepsLeft: 500,
                    ),
                  ),
                ),
              ),
              agentPromptSetGenerationProvider.overrideWith((ref, key) {
                var alive = true;
                ref.onDispose(() => alive = false);
                final bound = bindNaiAgentGeneration(
                  ref,
                  Directory(key.$1),
                  NaiAgentConversationOwner(key.$2, key.$3),
                  () =>
                      naiAgentGenerationBusy(ref, includePromptSetBusy: false),
                  () => alive,
                );
                return NaiAgentGenerationTools(
                  readInput: bound.readInput,
                  approve: bound.approve,
                  isAlive: bound.isAlive,
                  start: bound.start,
                  refreshBalance: bound.refreshBalance,
                  autoApprove: bound.autoApprove,
                  backup: (input) async {
                    final path = await bound.backup(input);
                    if (!backupEntered.isCompleted) backupEntered.complete();
                    await backupRelease.future;
                    return path;
                  },
                );
              }),
            ],
          ),
        );

        final container = harness.container;
        container.read(subscriptionNotifierProvider);
        await container.read(promptBlockLibraryNotifierProvider.future);
        final workspace = harness.c.selected!.workspace;
        final sets = NaiAgentPromptSets(workspace.agentDirectory);
        final created = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Unmount Rollback Card',
              cardId: 'rb-unmount',
              main: 'card replaced before unmount',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final setId = created['details']['set_id'] as String;
        harness.c.selected!.messages = [
          {'role': 'user', 'content': 'Card'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-unmount',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-unmount',
            'details': created['details'],
          },
        ];
        harness.c.selected!.uiRevision++;

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel(ImageModels.animeDiffusionV5Full);
        params.updatePromptImmediately('original before unmount reject');
        params.updateSize(1024, 1024);

        await harness.pump(tester, width: 520, height: 760, settle: false);
        await _pumpUntil(
          tester,
          () =>
              find.byType(AgentPromptSetCard).evaluate().isNotEmpty &&
              tester
                      .widget<AgentPromptSetCard>(
                        find.byType(AgentPromptSetCard).first,
                      )
                      .data !=
                  null,
        );

        var done = false;
        final pending = harness
            .panel(tester)
            .actions
            .onPromptSetAction!(
              setId,
              0,
              AgentPromptSetAction.generate,
              'rb-unmount',
            )
            .whenComplete(() => done = true);
        await _pumpUntil(
          tester,
          () => backupEntered.isCompleted,
          maxSteps: 300,
        );
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'card replaced before unmount',
        );

        // Unmount AgentWiring before start() rejects -> rollback must still run.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        backupRelease.complete();
        await _pumpUntil(tester, () => done, maxSteps: 300);
        await pending;

        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'original before unmount reject',
        );
        expect(container.read(agentPromptSetImportsProvider).chain, isEmpty);
        expect(container.read(agentPromptSetBusyProvider), isEmpty);
      },
    );

    testWidgets(
      'editing draft during set.read does not overwrite, and busyIndex is only set for generate with non-empty cardId',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final root = Directory.systemTemp.createTempSync('a03b-busy-snapshot-');
        final blockStorage = PromptBlockStorage(hivePath: root.path);
        await tester.runAsync(() async {
          Hive.init(root.path);
          await Hive.openBox(StorageKeys.settingsBox);
          await Hive.openBox<String>(PillWorkspaceStorage.boxName);
          await blockStorage.init();
        });

        final harness = AgentWiringHarness();
        addTearDown(() async {
          await harness.dispose();
          await Future<void>.delayed(Duration.zero);
          await _closeHive(tester);
          if (await root.exists()) await root.delete(recursive: true);
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final offlineDio = _createOfflineDio();
        await tester.runAsync(
          () => harness.init(
            overrides: [
              dioClientProvider.overrideWithValue(offlineDio),
              imageGenerationDioClientProvider.overrideWithValue(offlineDio),
              localStorageServiceProvider.overrideWithValue(
                _AgentProbeStorage(),
              ),
              characterPromptRepositoryProvider.overrideWithValue(
                MemoryCharacters(),
              ),
              promptBlockRepositoryProvider.overrideWithValue(
                PromptBlockRepository(blockStorage),
              ),
              promptBlockLibraryNotifierProvider.overrideWith(
                GenerationTestLibrary.new,
              ),
              vibeLibraryStorageServiceProvider.overrideWithValue(
                GenerationTestVibes(),
              ),
              imageGenerationNotifierProvider.overrideWith(
                ControlledAgentGeneration.new,
              ),
              authNotifierProvider.overrideWith(GenerationTestAuth.new),
              subscriptionNotifierProvider.overrideWith(
                () => _GatedSubscription(
                  initial: const UserSubscription(
                    tier: 3,
                    active: true,
                    trainingStepsLeft: TrainingStepsInfo(
                      fixedTrainingStepsLeft: 500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        final container = harness.container;
        container.read(subscriptionNotifierProvider);
        await container.read(promptBlockLibraryNotifierProvider.future);
        final workspace = harness.c.selected!.workspace;
        final sets = NaiAgentPromptSets(workspace.agentDirectory);
        final created = (await tester.runAsync(
          () => sets.execute(
            _independentSetInput(
              title: 'Busy & Snapshot Card',
              cardId: 'busy-1',
              main: 'card prompt text',
            ),
            NaiAgentCancellation(),
          ),
        ))!;
        final setId = created['details']['set_id'] as String;
        final key = '${workspace.id}/${harness.c.selected!.chat.id}/$setId';
        harness.c.selected!.messages = [
          {'role': 'user', 'content': 'Card'},
          {
            'role': 'assistant',
            'content': [
              {
                'type': 'toolCall',
                'id': 'ps-busy',
                'name': 'prompt_set',
                'arguments': {'action': 'create'},
              },
            ],
          },
          {
            'role': 'toolResult',
            'toolCallId': 'ps-busy',
            'details': created['details'],
          },
        ];
        harness.c.selected!.uiRevision++;

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel(ImageModels.animeDiffusionV5Full);
        params.updatePromptImmediately('initial draft');
        params.updateSize(1024, 1024);

        await harness.pump(tester, width: 520, height: 760, settle: false);
        await _pumpUntil(
          tester,
          () =>
              find.byType(AgentPromptSetCard).evaluate().isNotEmpty &&
              tester
                      .widget<AgentPromptSetCard>(
                        find.byType(AgentPromptSetCard).first,
                      )
                      .data !=
                  null,
        );

        final cardFinder = find.byKey(ValueKey('prompt-set-$setId'));
        final action = harness.panel(tester).actions.onPromptSetAction!;
        final native =
            container.read(imageGenerationNotifierProvider.notifier)
                as ControlledAgentGeneration;

        // Track every busy-provider transition so assertions never race fast disk IO.
        final observedBusy = <Map<String, String>>[];
        final busySub = container.listen(
          agentPromptSetBusyProvider,
          (_, next) => observedBusy.add(Map<String, String>.of(next)),
        );
        addTearDown(busySub.close);

        // 1) Import: draft edited synchronously while set.read is pending MUST
        //    NOT be overwritten, and import only sets draftBusy (empty cardId).
        observedBusy.clear();
        var importRaceDone = false;
        final importRace = action(
          setId,
          0,
          AgentPromptSetAction.import,
          'busy-1',
        ).whenComplete(() => importRaceDone = true);
        expect(container.read(agentPromptSetBusyProvider)[key], '');
        params.updatePromptImmediately('edited while reading set for import');
        await _pumpUntil(tester, () => importRaceDone, maxSteps: 300);
        expect(await importRace, isFalse);
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'edited while reading set for import',
        );
        expect(
          observedBusy.where((m) => m.isNotEmpty).every((m) => m[key] == ''),
          isTrue,
        );
        expect(container.read(agentPromptSetBusyProvider), isEmpty);

        // 2) Generate: draft edited synchronously while set.read is pending
        //    MUST NOT overwrite draft or start a generation.
        observedBusy.clear();
        var genRaceDone = false;
        final genRace = action(
          setId,
          0,
          AgentPromptSetAction.generate,
          'busy-1',
        ).whenComplete(() => genRaceDone = true);
        expect(container.read(agentPromptSetBusyProvider)[key], 'busy-1');
        params.updatePromptImmediately('edited while reading set for generate');
        await _pumpUntil(tester, () => genRaceDone, maxSteps: 300);
        await genRace;
        expect(native.requests, isEmpty);
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'edited while reading set for generate',
        );
        expect(container.read(agentPromptSetBusyProvider), isEmpty);

        // 3) Full import, importWithParams & undo: NEVER set a non-empty cardId
        //    in busy state (only draftBusy, never busyIndex).
        observedBusy.clear();
        expect(
          await _action(
            tester,
            () => action(setId, 0, AgentPromptSetAction.import, 'busy-1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(observedBusy.where((m) => m.isNotEmpty), isNotEmpty);
        expect(
          observedBusy.where((m) => m.isNotEmpty).every((m) => m[key] == ''),
          isTrue,
        );

        observedBusy.clear();
        expect(
          await _action(
            tester,
            () => action(setId, 0, AgentPromptSetAction.undo, 'busy-1'),
          ),
          isTrue,
        );
        await tester.pump();
        expect(observedBusy.where((m) => m.isNotEmpty), isNotEmpty);
        expect(
          observedBusy.where((m) => m.isNotEmpty).every((m) => m[key] == ''),
          isTrue,
        );
        expect(container.read(agentPromptSetBusyProvider), isEmpty);

        // 4) Empty cardId in busy state (used by import/undo/missing card_id)
        //    sets draftBusy == true and busyIndex == null (NEVER index 0).
        container.read(agentPromptSetBusyProvider.notifier).state = {key: ''};
        await tester.pump();
        final emptyCardBusyData = tester
            .widget<AgentPromptSetCard>(cardFinder)
            .data!;
        expect(emptyCardBusyData.draftBusy, isTrue);
        expect(emptyCardBusyData.busyIndex, isNull);
        container.read(agentPromptSetBusyProvider.notifier).state = const {};
        await tester.pump();

        // 5) Actual generate with non-empty card_id sets BOTH draftBusy == true
        //    and busyIndex == 0 while in flight.
        var genDone = false;
        final genFuture = action(
          setId,
          0,
          AgentPromptSetAction.generate,
          'busy-1',
        ).whenComplete(() => genDone = true);
        await _pumpUntil(
          tester,
          () => native.requests.isNotEmpty,
          maxSteps: 300,
        );
        await tester.pump();
        final activeGenData = tester
            .widget<AgentPromptSetCard>(cardFinder)
            .data!;
        expect(activeGenData.draftBusy, isTrue);
        expect(activeGenData.busyIndex, 0);
        await tester.runAsync(() async => native.finish());
        await _pumpUntil(tester, () => genDone, maxSteps: 300);
        expect(await genFuture, isTrue);
        expect(container.read(agentPromptSetBusyProvider), isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('AgentPromptSetImportsNotifier history cap', () {
    AgentPromptSetImport fakeImport(
      int n, {
      String beforeVersion = '',
      String contentVersion = '',
    }) => AgentPromptSetImport(
      0,
      [
        AgentDiffRestore(
          id: 'r-$n',
          version: 'v-$n',
          backup: const {'fields': {}, 'documents': {}},
          field: 'prompt',
        ),
      ],
      cardId: 'card-$n',
      beforeVersion: beforeVersion,
      contentVersion: contentVersion.isEmpty ? 'cv-$n' : contentVersion,
    );

    test(
      'caps latestByKey to 32 entries with LRU eviction while preserving active indicators',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(agentPromptSetImportsProvider.notifier);

        for (var i = 0; i < 40; i++) {
          notifier.recordImport('set-$i', fakeImport(i));
        }

        final state = container.read(agentPromptSetImportsProvider);
        expect(state.latestByKey, hasLength(32));
        expect(state.latestFor('set-0'), isNull);
        expect(state.latestFor('set-7'), isNull);
        expect(state.latestFor('set-8'), isNotNull);
        expect(state.latestFor('set-39'), isNotNull);
        expect(state.canUndo('set-39', 'v-39'), isTrue);

        // Re-importing set-8 refreshes its recency so set-9 is evicted next.
        notifier.recordImport('set-8', fakeImport(40));
        notifier.recordImport('set-41', fakeImport(41));
        final refreshed = container.read(agentPromptSetImportsProvider);
        expect(refreshed.latestByKey, hasLength(32));
        expect(refreshed.latestFor('set-8')?.version, 'v-40');
        expect(refreshed.latestFor('set-9'), isNull);
        expect(refreshed.latestFor('set-41'), isNotNull);
      },
    );

    test(
      'caps chained LIFO undo and latestByKey to 32 entries and preserves LIFO rebind',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(agentPromptSetImportsProvider.notifier);

        for (var i = 0; i < 35; i++) {
          notifier.recordImport(
            'chain-$i',
            fakeImport(i, beforeVersion: i == 0 ? 'v-orig' : 'v-${i - 1}'),
          );
        }

        final state = container.read(agentPromptSetImportsProvider);
        expect(state.chain, hasLength(32));
        expect(state.latestByKey, hasLength(32));
        expect(state.latestFor('chain-0'), isNull);
        expect(state.latestFor('chain-2'), isNull);
        expect(state.latestFor('chain-3'), isNotNull);
        expect(state.canUndo('chain-34', 'v-34'), isTrue);

        notifier.undoComplete(
          'chain-34',
          newDraftVersion: 'v-rebound-33',
          newContentVersion: 'cv-33',
        );
        final afterUndo = container.read(agentPromptSetImportsProvider);
        expect(afterUndo.chain, hasLength(31));
        expect(afterUndo.latestByKey, hasLength(31));
        expect(afterUndo.latestFor('chain-34'), isNull);
        expect(afterUndo.canUndo('chain-33', 'v-rebound-33'), isTrue);
        expect(afterUndo.latestFor('chain-33')?.version, 'v-rebound-33');
      },
    );
  });
}
