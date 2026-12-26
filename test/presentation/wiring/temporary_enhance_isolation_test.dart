import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/generation_tools.dart';
import 'package:nai_launcher/core/nai_agent/prompt_set_tools.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/data/models/image/image_operation.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/repositories/prompt_block_repository.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_generation_approvals.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_generation_binding.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';
import 'package:nai_launcher/presentation/wiring/generation_operations.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_diff_undo.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_pending_mapper.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_prompt_set_actions.dart';
import 'package:nai_launcher/presentation/wiring/tools_generation_wiring.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/nai_agent/prompt_set_tools_test.dart' show promptSetInput;
import '../../helpers/empty_tag_expansion.dart';
import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings;
import '../providers/nai_agent/generation_binding_test.dart'
    show GenerationTestAuth, GenerationTestLibrary, GenerationTestVibes;
import 'blocks_wiring_test.dart' show MemoryBlockStorage;
import 'generation_backend_test.dart' show MemoryGenerationPlatform;
import 'nai_agent/agent_wiring_harness.dart';

Uint8List _png(int width, int height, [int shade = 120]) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(shade, 140, 180, 255));
  return Uint8List.fromList(img.encodePng(image));
}

class _TestSubscription extends SubscriptionNotifier {
  _TestSubscription([UserSubscription? initial])
    : _initial =
          initial ??
          const UserSubscription(
            tier: 1,
            active: true,
            trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 500),
          );

  final UserSubscription _initial;

  @override
  SubscriptionState build() => SubscriptionState.loaded(_initial);

  @override
  Future<bool> refreshBalance() async => true;

  @override
  void schedulePostBillingRefresh({Duration delay = Duration.zero}) {}

  void setBalance(int balance) {
    state = SubscriptionState.loaded(
      _initial.copyWith(
        trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: balance),
      ),
    );
  }
}

class _RecordingWorkbenchGeneration extends ImageGenerationNotifier {
  final List<ImageParams> requests = <ImageParams>[];
  final List<ImageWorkflowState> workflowsReadAtStart = <ImageWorkflowState>[];
  final List<bool> sheetWasClearedAtStart = <bool>[];
  GenerationStatus nextStatus = GenerationStatus.completed;
  Object? nextError;
  Completer<void>? gate;
  int nextRunId = 1;
  int cancels = 0;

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
    final runId = nextRunId++;
    final ImageWorkflowState workflow =
        workflowOverride ??
        ref.read<ImageWorkflowState>(imageWorkflowControllerProvider);
    requests.add(params);
    workflowsReadAtStart.add(workflow);
    sheetWasClearedAtStart.add(
      !ref.exists(toolsSheetProvider) || ref.read(toolsSheetProvider) == null,
    );
    state = state.copyWith(
      generationRunId: runId,
      status: GenerationStatus.generating,
    );
    final pending = gate;
    gate = null;
    if (pending != null) {
      await pending.future;
    }
    if (nextError case final error?) {
      nextError = null;
      state = state.copyWith(
        generationRunId: runId,
        status: GenerationStatus.error,
        errorMessage: error.toString(),
      );
      throw error;
    }
    state = state.copyWith(
      generationRunId: runId,
      status: nextStatus,
      errorMessage: nextStatus == GenerationStatus.error
          ? 'synthetic error'
          : null,
    );
  }

  @override
  void cancel() {
    cancels++;
    state = state.copyWith(status: GenerationStatus.cancelled);
  }
}

class _RecordingAgentGeneration extends ImageGenerationNotifier {
  final List<ImageParams> requests = <ImageParams>[];
  final List<ImageWorkflowState> workflowsReadAtStart = <ImageWorkflowState>[];
  GenerationRetryRequest? capturedLastRequest;
  int nextRunId = 1;

  @override
  ImageGenerationState build() => const ImageGenerationState();

  @override
  GenerationRetryRequest? get lastRequest =>
      capturedLastRequest ?? super.lastRequest;

  @override
  Future<void> generate(
    ImageParams params, {
    GenerationBatchCallback? onBatchEvent,
    int? imagesPerRequestOverride,
    ImageOperation? operation,
    ImageWorkflowState? workflowOverride,
  }) async {
    final runId = nextRunId++;
    final ImageWorkflowState workflow =
        workflowOverride ??
        ref.read<ImageWorkflowState>(imageWorkflowControllerProvider);
    requests.add(params);
    workflowsReadAtStart.add(workflow);
    capturedLastRequest = GenerationRetryRequest(
      params: params,
      count: imagesPerRequestOverride ?? 1,
      workflow: workflow,
      accountId: ref.read(authNotifierProvider).accountId,
      operation: operation,
    );
    state = state.copyWith(
      generationRunId: runId,
      status: GenerationStatus.completed,
    );
  }
}

class _ConfirmingOperations extends GenerationOperations {
  _ConfirmingOperations(
    super.ref,
    super.context,
    super.alive, {
    required this.onConfirm,
  });

  final Future<bool> Function(int cost) onConfirm;

  @override
  Future<bool> confirm(int cost, {String? model}) => onConfirm(cost);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Uint8List png512;
  late Uint8List png832x1216;
  late Uint8List pngMask;

  setUpAll(() {
    png512 = _png(512, 512, 80);
    png832x1216 = _png(832, 1216, 160);
    pngMask = _png(832, 1216, 220);
  });

  group('B11/#8: temporary enhance session ownership & release', () {
    late Directory hiveDir;
    late ProviderContainer container;
    late MemoryGenerationPlatform platform;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      hiveDir = await Directory.systemTemp.createTemp('b11-enhance-');
      Hive.init(hiveDir.path);
      await Hive.openBox(StorageKeys.settingsBox);
      platform = MemoryGenerationPlatform();
      container = ProviderContainer(
        overrides: [
          emptyTagExpansionOverride,
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          promptBlockStorageProvider.overrideWithValue(MemoryBlockStorage()),
          characterPromptRepositoryProvider.overrideWithValue(
            MemoryCharacters(),
          ),
          promptBlockLibraryNotifierProvider.overrideWith(
            GenerationTestLibrary.new,
          ),
          vibeLibraryStorageServiceProvider.overrideWithValue(
            GenerationTestVibes(),
          ),
          authNotifierProvider.overrideWith(GenerationTestAuth.new),
          subscriptionNotifierProvider.overrideWith(_TestSubscription.new),
          imageGenerationNotifierProvider.overrideWith(
            _RecordingWorkbenchGeneration.new,
          ),
          generationPlatformProvider.overrideWithValue(platform),
        ],
      );
      container
          .read(generationParamsNotifierProvider.notifier)
          .updatePromptImmediately('initial topic');
      container
          .read(generationParamsNotifierProvider.notifier)
          .updateSize(832, 1216);
    });

    tearDown(() async {
      container.dispose();
      await Future<void>.delayed(Duration.zero);
      await Hive.close();
      for (var attempt = 0; await hiveDir.exists(); attempt++) {
        try {
          await hiveDir.delete(recursive: true);
        } on PathAccessException {
          if (attempt >= 5) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    });

    test(
      'ownership token protects reopened sessions, persistent enhance, and active tool runs',
      () {
        final controller = container.read(
          imageWorkflowControllerProvider.notifier,
        );

        // Persistent sidebar enhance never produces a temporary enhance token.
        controller.replaceSourceImage(png832x1216, autoAdapt: false);
        controller.enterEnhanceMode();
        expect(controller.captureTemporaryEnhanceToken(), isNull);
        expect(controller.releaseTemporaryEnhance(0), isFalse);
        expect(
          container.read(imageWorkflowControllerProvider).mode,
          ImageWorkflowMode.enhance,
        );

        // Temporary enhance opened over persistent inpaint restores inpaint.
        controller.enterInpaintMode();
        controller.onMaskChanged(pngMask);
        controller.openTemporaryTool(png512, ImageWorkflowMode.enhance);
        final token1 = controller.captureTemporaryEnhanceToken()!;
        expect(token1, isNotNull);

        // Simulate local enhance toggling isToolRunning on and off.
        controller.setToolRunning(true);
        expect(controller.releaseTemporaryEnhance(token1), isFalse);
        controller.setToolRunning(false);
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          same(png512),
        );

        // Reopening with the exact same bytes invalidates the old token.
        controller.closeTemporaryTool();
        controller.openTemporaryTool(png512, ImageWorkflowMode.enhance);
        final token2 = controller.captureTemporaryEnhanceToken()!;
        expect(token2, isNot(token1));
        expect(controller.releaseTemporaryEnhance(token1), isFalse);
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          same(png512),
        );

        // Matching token releases and restores persistent inpaint state.
        expect(controller.releaseTemporaryEnhance(token2), isTrue);
        final restored = container.read(imageWorkflowControllerProvider);
        expect(restored.temporaryEnhanceSource, isNull);
        expect(restored.mode, ImageWorkflowMode.inpaint);
        expect(
          container.read(generationParamsNotifierProvider).sourceImage,
          same(png832x1216),
        );
        expect(
          container.read(generationParamsNotifierProvider).maskImage,
          same(pngMask),
        );

        // restoreConfiguration invalidates any previously captured token.
        controller.openTemporaryTool(png512, ImageWorkflowMode.enhance);
        final token3 = controller.captureTemporaryEnhanceToken()!;
        controller.restoreConfiguration(
          container.read(generationParamsNotifierProvider),
          const ImageWorkflowState(mode: ImageWorkflowMode.base),
        );
        expect(controller.releaseTemporaryEnhance(token3), isFalse);
      },
    );

    testWidgets(
      'runWorkbenchGeneration releases temporary enhance on success, failure, thrown error, cancel, and main-button path; preserves confirm-cancel & persistent enhance',
      (tester) async {
        late WidgetRef capturedRef;
        late BuildContext capturedContext;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        final gen =
            container.read(imageGenerationNotifierProvider.notifier)
                as _RecordingWorkbenchGeneration;
        final workflow = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        final image = GeneratedImage.create(png512, width: 512, height: 512);
        var confirmResult = true;
        final ops = _ConfirmingOperations(
          capturedRef,
          capturedContext,
          () => capturedContext.mounted,
          onConfirm: (_) async => confirmResult,
        );

        void openEnhanceSheet({bool local = false}) {
          workflow.openTemporaryTool(png512, ImageWorkflowMode.enhance);
          if (local) {
            workflow.setEnhanceLocalUpscale();
          } else {
            workflow.updateEnhanceUpscaleFactor(1.5);
          }
          container.read(toolsSheetProvider.notifier).state = ToolsSheetSession(
            GenToolSheet.enhance,
            image,
          );
        }

        // 1) Confirm rejected keeps sheet & temporary enhance active.
        openEnhanceSheet();
        confirmResult = false;
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.requests, isEmpty);
        expect(container.read(toolsSheetProvider), isNotNull);
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          same(png512),
        );

        // 2) Success releases temporary enhance; next normal request is clean.
        confirmResult = true;
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.requests, hasLength(1));
        expect(gen.requests.last.action, ImageGenerationAction.img2img);
        expect(gen.requests.last.enhanceWorkflow, isTrue);
        expect(gen.requests.last.sourceImage, same(png512));
        expect((gen.requests.last.width, gen.requests.last.height), (768, 768));
        expect(gen.sheetWasClearedAtStart.last, isTrue);
        expect(container.read(toolsSheetProvider), isNull);
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          isNull,
        );
        params.updatePromptImmediately('new topic');
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.requests, hasLength(2));
        expect(gen.requests.last.action, ImageGenerationAction.generate);
        expect(gen.requests.last.enhanceWorkflow, isFalse);
        expect(gen.requests.last.sourceImage, isNull);
        expect(gen.requests.last.prompt, 'new topic');

        // 3) Error status releases temporary enhance.
        openEnhanceSheet();
        gen.nextStatus = GenerationStatus.error;
        await runWorkbenchGeneration(capturedRef, ops);
        gen.nextStatus = GenerationStatus.completed;
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          isNull,
        );
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.requests.last.sourceImage, isNull);
        expect(gen.requests.last.enhanceWorkflow, isFalse);

        // 4) Thrown exception releases temporary enhance.
        openEnhanceSheet();
        gen.nextError = StateError('boom');
        await expectLater(
          runWorkbenchGeneration(capturedRef, ops),
          throwsStateError,
        );
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          isNull,
        );
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.requests.last.sourceImage, isNull);

        // 5) Cancelled run already released temporary enhance upon freezing
        //    the request while keeping the frozen enhance workflow for generate().
        openEnhanceSheet();
        final cancelGate = Completer<void>();
        gen.gate = cancelGate;
        final running = runWorkbenchGeneration(capturedRef, ops);
        await tester.pump();
        expect(gen.workflowsReadAtStart.last.isEnhance, isTrue);
        expect(container.read(toolsSheetProvider), isNull);
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          isNull,
        );
        gen.cancel();
        cancelGate.complete();
        await running;
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          isNull,
        );
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.requests.last.sourceImage, isNull);

        // 6) Local enhance stays visible to generate() at start, then releases
        //    the temporary session while keeping the localUpscale preference.
        openEnhanceSheet(local: true);
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.workflowsReadAtStart.last.isEnhance, isTrue);
        expect(gen.workflowsReadAtStart.last.enhance.localUpscale, isTrue);
        expect(gen.requests.last.sourceImage, isNull);
        final afterLocal = container.read(imageWorkflowControllerProvider);
        expect(afterLocal.temporaryEnhanceSource, isNull);
        expect(afterLocal.mode, ImageWorkflowMode.base);
        expect(afterLocal.enhance.localUpscale, isTrue);
        await runWorkbenchGeneration(capturedRef, ops);
        expect(gen.workflowsReadAtStart.last.isEnhance, isFalse);

        // 7) Persistent sidebar enhance is NOT closed after generation.
        workflow.replaceSourceImage(png832x1216, autoAdapt: false);
        workflow.enterEnhanceMode();
        await runWorkbenchGeneration(capturedRef, ops);
        expect(
          container.read(imageWorkflowControllerProvider).mode,
          ImageWorkflowMode.enhance,
        );
        expect(
          container.read(generationParamsNotifierProvider).sourceImage,
          same(png832x1216),
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('B11/#68: prompt-set card isolates temporary enhance workflow', () {
    late Directory root;
    late AgentWiringHarness harness;
    late ProviderContainer container;
    late AgentWorkspace workspace;
    late NaiAgentPromptSets sets;
    late String setId;
    late _TestSubscription subscription;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('b11-prompt-set-');
      Hive.init(root.path);
      await Hive.openBox(StorageKeys.settingsBox);
      final storage = PromptBlockStorage(hivePath: root.path);
      await storage.init();
      subscription = _TestSubscription();
      harness = AgentWiringHarness();
      await harness.init(
        overrides: [
          emptyTagExpansionOverride,
          localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
          characterPromptRepositoryProvider.overrideWithValue(
            MemoryCharacters(),
          ),
          promptBlockRepositoryProvider.overrideWithValue(
            PromptBlockRepository(storage),
          ),
          promptBlockLibraryNotifierProvider.overrideWith(
            GenerationTestLibrary.new,
          ),
          vibeLibraryStorageServiceProvider.overrideWithValue(
            GenerationTestVibes(),
          ),
          imageGenerationNotifierProvider.overrideWith(
            _RecordingAgentGeneration.new,
          ),
          authNotifierProvider.overrideWith(GenerationTestAuth.new),
          subscriptionNotifierProvider.overrideWith(() => subscription),
        ],
      );
      container = harness.container;
      await container.read(promptBlockLibraryNotifierProvider.future);
      workspace = harness.c.selected!.workspace;
      sets = NaiAgentPromptSets(workspace.agentDirectory);
      setId =
          (await sets.execute(
                promptSetInput(),
                NaiAgentCancellation(),
              ))['details']['set_id']
              as String;
    });

    tearDown(() async {
      await harness.dispose();
      await Future<void>.delayed(Duration.zero);
      await Hive.close();
      await root.delete(recursive: true);
    });

    test(
      'pure-text prompt-set card ignores temporary cloud & local enhance, keeps clean quote/workflow/undo',
      () async {
        final key = (workspace.directory.path, workspace.id, 'chat-b11');
        final sub = container.listen(
          agentPromptSetGenerationProvider(key),
          (_, __) {},
        );
        addTearDown(sub.close);
        final tools = container.read(agentPromptSetGenerationProvider(key));
        final service = container.read(agentPromptSetActionsProvider);
        final gen =
            container.read(imageGenerationNotifierProvider.notifier)
                as _RecordingAgentGeneration;
        final wf = container.read(imageWorkflowControllerProvider.notifier);

        final cardSettings = <String, dynamic>{
          'width': 832,
          'height': 1216,
          'steps': 28,
        };
        final cardSet = <String, dynamic>{
          'set_id': setId,
          'title': 'Portrait Cards',
          'items': [
            {
              'card_id': 'card-1',
              'title': 'Forest Girl',
              'main': '2girls, forest, sunlight',
              'negative': 'lowres',
              'generation': cardSettings,
            },
          ],
        };

        final cleanEstimate = service.estimateCard(cardSettings);
        wf.openTemporaryTool(png512, ImageWorkflowMode.enhance);
        wf.updateEnhanceUpscaleFactor(1.5);
        container.read(toolsSheetProvider.notifier).state = ToolsSheetSession(
          GenToolSheet.enhance,
          GeneratedImage.create(png512, width: 512, height: 512),
        );

        // Card quote & readInput stay clean while temporary enhance is open.
        expect(service.estimateCard(cardSettings), cleanEstimate);
        await service.preflightGenerate(
          settings: cardSettings,
          expectedEstimate: cleanEstimate,
          expectedAccountId: container.read(authNotifierProvider).accountId,
          expectedEndpoint: jsonEncode(
            container.read(naiApiEndpointServiceProvider).current.toJson(),
          ),
          expectedDraftVersion: container.read(bridgeDraftVersionProvider),
          check: () {},
        );

        final imported = await service.importItem(
          workspace,
          cardSet,
          0,
          (_) {},
          includeSettings: true,
        );
        expect(imported, isNotNull);
        final read = tools.readInput({'requests': 1, 'images_per_request': 1});
        expect(read.raw.action, ImageGenerationAction.generate);
        expect(read.raw.sourceImage, isNull);
        expect(read.raw.enhanceWorkflow, isFalse);
        expect((read.raw.width, read.raw.height), (832, 1216));
        expect(read.localEnhance, isNull);

        await tools.requestUserGeneration(NaiAgentCancellation());
        final sent = gen.requests.single;
        expect(sent.action, ImageGenerationAction.generate);
        expect(sent.enhanceWorkflow, isFalse);
        expect(sent.sourceImage, isNull);
        expect((sent.width, sent.height), (832, 1216));
        expect(gen.workflowsReadAtStart.single.isEnhance, isFalse);
        expect(gen.lastRequest?.workflow.isEnhance, isFalse);
        // Temporary enhance stays intact for the user's open tool sheet.
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          same(png512),
        );
        expect(container.read(toolsSheetProvider), isNotNull);

        // Undo still restores the pre-import prompt/size cleanly while
        // leaving the open temporary enhance tool untouched.
        final undone = await container
            .read(agentDiffUndoProvider)
            .restoreAll(imported!.restores, workspace.agentDirectory);
        expect(undone, isTrue);
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          same(png512),
        );

        // Local temporary enhance is also isolated from card generation.
        wf.setEnhanceLocalUpscale();
        final localRead = tools.readInput({
          'requests': 1,
          'images_per_request': 1,
        });
        expect(localRead.localEnhance, isNull);
        await tools.requestUserGeneration(NaiAgentCancellation());
        expect(gen.workflowsReadAtStart.last.isEnhance, isFalse);
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          same(png512),
        );
        expect(
          container.read(imageWorkflowControllerProvider).enhance.localUpscale,
          isTrue,
        );
      },
    );

    test(
      'insufficient balance blocks before import and preserves temporary enhance state',
      () async {
        final service = container.read(agentPromptSetActionsProvider);
        final wf = container.read(imageWorkflowControllerProvider.notifier);
        final beforePrompt = container
            .read(generationParamsNotifierProvider)
            .prompt;
        wf.openTemporaryTool(png512, ImageWorkflowMode.enhance);
        wf.updateEnhanceUpscaleFactor(1.5);
        container.listen(subscriptionNotifierProvider, (_, _) {});
        subscription.setBalance(0);
        final settings = <String, dynamic>{
          'width': 1024,
          'height': 1536,
          'steps': 36,
        };
        final estimate = service.estimateCard(settings);
        expect(estimate, greaterThan(0));
        await expectLater(
          service.preflightGenerate(
            settings: settings,
            expectedEstimate: estimate,
            expectedAccountId: container.read(authNotifierProvider).accountId,
            expectedEndpoint: jsonEncode(
              container.read(naiApiEndpointServiceProvider).current.toJson(),
            ),
            expectedDraftVersion: container.read(bridgeDraftVersionProvider),
            check: () {},
          ),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'insufficient_balance',
            ),
          ),
        );
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          beforePrompt,
        );
        expect(
          container
              .read(imageWorkflowControllerProvider)
              .temporaryEnhanceSource,
          same(png512),
        );
      },
    );

    test(
      'temporary enhance over persistent img2img uses persistent source (or strips when paused)',
      () async {
        final key = (workspace.directory.path, workspace.id, 'chat-persist');
        final sub = container.listen(
          agentPromptSetGenerationProvider(key),
          (_, __) {},
        );
        addTearDown(sub.close);
        final tools = container.read(agentPromptSetGenerationProvider(key));
        final gen =
            container.read(imageGenerationNotifierProvider.notifier)
                as _RecordingAgentGeneration;
        final wf = container.read(imageWorkflowControllerProvider.notifier);
        container
            .read(generationParamsNotifierProvider.notifier)
            .updatePromptImmediately('persistent draft');

        wf.replaceSourceImage(png832x1216, autoAdapt: false);
        wf.openTemporaryTool(png512, ImageWorkflowMode.enhance);
        final enabledRead = tools.readInput({
          'requests': 1,
          'images_per_request': 1,
        });
        expect(enabledRead.raw.sourceImage, same(png832x1216));
        expect(enabledRead.raw.enhanceWorkflow, isFalse);

        container.read(generationImg2ImgEnabledProvider.notifier).set(false);
        await tools.requestUserGeneration(NaiAgentCancellation());
        expect(gen.requests.single.action, ImageGenerationAction.generate);
        expect(gen.requests.single.sourceImage, isNull);
        expect(gen.requests.single.enhanceWorkflow, isFalse);
      },
    );

    test(
      'regular Pi Agent binding still invalidates pending quote when temporary enhance opens',
      () async {
        final approvals = container.read(naiAgentGenerationApprovalsProvider);
        final agentTools = container.read(
          Provider(
            (ref) => bindNaiAgentGeneration(
              ref,
              workspace.directory,
              const NaiAgentConversationOwner('ws-1', 'chat-approval'),
              () => naiAgentGenerationBusy(ref),
              () => true,
            ),
          ),
        );
        container
            .read(generationParamsNotifierProvider.notifier)
            .updatePromptImmediately('approval draft');
        final token = NaiAgentCancellation();
        final prepared = await agentTools.prepare({'requests': 1}, token);
        final quoteId =
            (prepared['details'] as Map)['quote']['quote_id'] as String;
        final runFuture = agentTools.run({'quote_id': quoteId}, token);
        await Future<void>.delayed(Duration.zero);

        final pending = approvals.forChat('chat-approval');
        expect(pending, hasLength(1));
        container
            .read(imageWorkflowControllerProvider.notifier)
            .openTemporaryTool(png512, ImageWorkflowMode.enhance);
        final gate = agentGenerationGate(
          pending.single,
          lookupAppLocalizations(const Locale('zh')),
        );
        expect(gate.changed, isTrue);
        approvals.decide(pending.single.id, generate: true);
        await expectLater(
          runFuture,
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'quote_changed',
            ),
          ),
        );
      },
    );
  });
}
