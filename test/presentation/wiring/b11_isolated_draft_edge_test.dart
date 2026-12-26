import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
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
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_diff_undo.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_prompt_set_actions.dart';

import '../../core/nai_agent/prompt_set_tools_test.dart' show promptSetInput;
import '../../helpers/empty_tag_expansion.dart';
import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings;
import '../providers/nai_agent/generation_binding_test.dart'
    show GenerationTestAuth, GenerationTestLibrary, GenerationTestVibes;
import 'nai_agent/agent_wiring_harness.dart';

Uint8List _png(int width, int height, [int shade = 120]) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(shade, 150, 200, 255));
  return Uint8List.fromList(img.encodePng(image));
}

class _TestSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.loaded(
    UserSubscription(
      tier: 1,
      active: true,
      trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 2000),
    ),
  );

  @override
  Future<bool> refreshBalance() async => true;

  @override
  void schedulePostBillingRefresh({Duration delay = Duration.zero}) {}
}

class _RecordingAgentGeneration extends ImageGenerationNotifier {
  final List<ImageParams> requests = <ImageParams>[];
  final List<ImageWorkflowState> workflows = <ImageWorkflowState>[];
  GenerationRetryRequest? capturedLastRequest;
  int _nextRunId = 1;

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
    final runId = _nextRunId++;
    final ImageWorkflowState workflow =
        workflowOverride ??
        ref.read<ImageWorkflowState>(imageWorkflowControllerProvider);
    requests.add(params);
    workflows.add(workflow);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Uint8List userSrc;
  late Uint8List tempEnhanceSrc;
  late Uint8List upscale1024;
  late Directory root;
  late AgentWiringHarness harness;
  late ProviderContainer container;
  late AgentWorkspace workspace;
  late NaiAgentPromptSets sets;
  late String setId;

  setUpAll(() {
    userSrc = _png(832, 1216, 100);
    tempEnhanceSrc = _png(512, 512, 160);
    upscale1024 = _png(1024, 1024, 210);
  });

  setUp(() async {
    root = await Directory.systemTemp.createTemp('b11-edge-');
    Hive.init(root.path);
    await Hive.openBox(StorageKeys.settingsBox);
    final storage = PromptBlockStorage(hivePath: root.path);
    await storage.init();
    harness = AgentWiringHarness();
    await harness.init(
      overrides: [
        emptyTagExpansionOverride,
        localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
        characterPromptRepositoryProvider.overrideWithValue(MemoryCharacters()),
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
        subscriptionNotifierProvider.overrideWith(_TestSubscription.new),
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
    final params = container.read(generationParamsNotifierProvider.notifier);
    params.updatePromptImmediately('base draft');
    params.updateSize(832, 1216);
  });

  tearDown(() async {
    await harness.dispose();
    await Future<void>.delayed(Duration.zero);
    await Hive.close();
    await root.delete(recursive: true);
  });

  test(
    'persistent cloud enhance overlaid with temporary local upscale stays pure cloud enhance',
    () async {
      final key = (workspace.directory.path, workspace.id, 'b11-cloud-over');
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

      wf.replaceSourceImage(userSrc, autoAdapt: false);
      wf.enterEnhanceMode();
      wf.updateEnhanceUpscaleFactor(1.5);
      final persistentParams = container.read(generationParamsNotifierProvider);
      expect(persistentParams.enhanceWorkflow, isTrue);
      final expectedEstimate = service.estimateCard(const {});

      // Open temporary enhance and toggle localUpscale inside it.
      wf.openTemporaryTool(tempEnhanceSrc, ImageWorkflowMode.enhance);
      wf.setEnhanceLocalUpscale();
      expect(
        container.read(imageWorkflowControllerProvider).enhance.localUpscale,
        isTrue,
      );

      expect(service.estimateCard(const {}), expectedEstimate);
      final read = tools.readInput({'requests': 1, 'images_per_request': 1});
      expect(read.estimate, expectedEstimate);
      expect(read.raw.sourceImage, same(userSrc));
      expect(read.raw.enhanceWorkflow, isTrue);
      expect(read.localEnhance, isNull);

      await tools.requestUserGeneration(
        NaiAgentCancellation(),
        expected: (
          estimate: expectedEstimate,
          accountId: container.read(authNotifierProvider).accountId,
          endpoint: jsonEncode(
            container.read(naiApiEndpointServiceProvider).current.toJson(),
          ),
          draftVersion: container.read(bridgeDraftVersionProvider),
        ),
      );
      expect(gen.requests.single.sourceImage, same(userSrc));
      expect(gen.requests.single.enhanceWorkflow, isTrue);
      expect(gen.workflows.single.isEnhance, isTrue);
      expect(gen.workflows.single.enhance.localUpscale, isFalse);
      // Temporary tool settings remain untouched.
      expect(
        container.read(imageWorkflowControllerProvider).temporaryEnhanceSource,
        same(tempEnhanceSrc),
      );
      expect(
        container.read(imageWorkflowControllerProvider).enhance.localUpscale,
        isTrue,
      );
    },
  );

  test(
    'persistent local enhance overlaid with temporary cloud enhance stays pure local enhance',
    () async {
      final key = (workspace.directory.path, workspace.id, 'b11-local-over');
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

      wf.replaceSourceImage(userSrc, autoAdapt: false);
      wf.enterEnhanceMode();
      wf.setEnhanceLocalUpscale();
      final savedUpscale = container
          .read(imageWorkflowControllerProvider)
          .upscale;
      final expectedEstimate = service.estimateCard(const {});

      // Open temporary enhance and switch it back to cloud 1.5x.
      wf.openTemporaryTool(tempEnhanceSrc, ImageWorkflowMode.enhance);
      wf.updateEnhanceUpscaleFactor(1.5);
      wf.updateLocalUpscaleScale(3.0);
      expect(
        container.read(imageWorkflowControllerProvider).enhance.localUpscale,
        isFalse,
      );

      expect(service.estimateCard(const {}), expectedEstimate);
      final read = tools.readInput({'requests': 1, 'images_per_request': 1});
      expect(read.estimate, expectedEstimate);
      expect(read.raw.sourceImage, same(userSrc));
      expect(read.raw.enhanceWorkflow, isFalse);
      expect(read.raw.upscaledEnhance, isFalse);
      expect(read.localEnhance, {
        'model': savedUpscale.localModel,
        'scale': savedUpscale.localScale,
      });

      await tools.requestUserGeneration(
        NaiAgentCancellation(),
        expected: (
          estimate: expectedEstimate,
          accountId: container.read(authNotifierProvider).accountId,
          endpoint: jsonEncode(
            container.read(naiApiEndpointServiceProvider).current.toJson(),
          ),
          draftVersion: container.read(bridgeDraftVersionProvider),
        ),
      );
      expect(gen.requests.single.sourceImage, same(userSrc));
      expect(gen.requests.single.enhanceWorkflow, isFalse);
      expect(gen.requests.single.upscaledEnhance, isFalse);
      expect(gen.workflows.single.isEnhance, isTrue);
      expect(gen.workflows.single.enhance.localUpscale, isTrue);
      expect(gen.workflows.single.upscale.localScale, savedUpscale.localScale);
    },
  );

  test(
    'same-size prompt-set card under temporary upscale imports and generates without quote_changed',
    () async {
      final key = (workspace.directory.path, workspace.id, 'b11-upscale-same');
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

      // Original draft is 832x1216 txt2img; temporary upscale loads 1024x1024.
      wf.openTemporaryTool(upscale1024, ImageWorkflowMode.upscale);
      expect(
        container.read(imageWorkflowControllerProvider).mode,
        ImageWorkflowMode.upscale,
      );

      // Control: card without explicit size uses the original draft 832x1216.
      final unsizedRead = tools.readInput({
        'requests': 1,
        'images_per_request': 1,
      });
      expect((unsizedRead.raw.width, unsizedRead.raw.height), (832, 1216));
      expect(unsizedRead.raw.sourceImage, isNull);
      expect(unsizedRead.raw.action, ImageGenerationAction.generate);

      // Same-size card (1024x1024) matches the upscale image dimensions.
      final settings = <String, dynamic>{
        'width': 1024,
        'height': 1024,
        'steps': 28,
      };
      final cardSet = <String, dynamic>{
        'set_id': setId,
        'title': 'Square Cards',
        'items': [
          {
            'card_id': 'sq-1',
            'title': 'Square',
            'main': '1girl, studio portrait',
            'negative': 'lowres',
            'generation': settings,
          },
        ],
      };
      final estimate = service.estimateCard(settings);
      final accountId = container.read(authNotifierProvider).accountId;
      final endpoint = jsonEncode(
        container.read(naiApiEndpointServiceProvider).current.toJson(),
      );
      final beforeVersion = container.read(bridgeDraftVersionProvider);
      await service.preflightGenerate(
        settings: settings,
        expectedEstimate: estimate,
        expectedAccountId: accountId,
        expectedEndpoint: endpoint,
        expectedDraftVersion: beforeVersion,
        check: () {},
      );
      final imported = await service.importItem(
        workspace,
        cardSet,
        0,
        (_) {},
        includeSettings: true,
        expectedDraftVersion: beforeVersion,
      );
      expect(imported, isNotNull);

      final readAfter = tools.readInput({
        'requests': 1,
        'images_per_request': 1,
      });
      expect((readAfter.raw.width, readAfter.raw.height), (1024, 1024));
      expect(readAfter.raw.sourceImage, isNull);
      expect(readAfter.estimate, estimate);

      await tools.requestUserGeneration(
        NaiAgentCancellation(),
        expected: (
          estimate: estimate,
          accountId: accountId,
          endpoint: endpoint,
          draftVersion: imported!.version,
        ),
      );
      expect(gen.requests.single.action, ImageGenerationAction.generate);
      expect(gen.requests.single.sourceImage, isNull);
      expect(
        (gen.requests.single.width, gen.requests.single.height),
        (1024, 1024),
      );
      expect(gen.workflows.single.mode, ImageWorkflowMode.base);

      // Undo restores the draft cleanly.
      final undone = await container
          .read(agentDiffUndoProvider)
          .restoreAll(imported.restores, workspace.agentDirectory);
      expect(undone, isTrue);
      final readUndone = tools.readInput({
        'requests': 1,
        'images_per_request': 1,
      });
      expect((readUndone.raw.width, readUndone.raw.height), (832, 1216));
    },
  );

  test(
    'width-only card under temporary upscale keeps overridden width and original draft height',
    () async {
      final key = (workspace.directory.path, workspace.id, 'b11-upscale-wonly');
      final sub = container.listen(
        agentPromptSetGenerationProvider(key),
        (_, __) {},
      );
      addTearDown(sub.close);
      final tools = container.read(agentPromptSetGenerationProvider(key));
      final service = container.read(agentPromptSetActionsProvider);
      final wf = container.read(imageWorkflowControllerProvider.notifier);

      wf.openTemporaryTool(upscale1024, ImageWorkflowMode.upscale);
      final settings = <String, dynamic>{'width': 1024};
      final cardSet = <String, dynamic>{
        'set_id': setId,
        'title': 'Width Only',
        'items': [
          {
            'card_id': 'w-1',
            'title': 'Width',
            'main': '1boy, landscape',
            'negative': '',
            'generation': settings,
          },
        ],
      };
      final estimate = service.estimateCard(settings);
      final imported = await service.importItem(
        workspace,
        cardSet,
        0,
        (_) {},
        includeSettings: true,
      );
      expect(imported, isNotNull);

      final readAfter = tools.readInput({
        'requests': 1,
        'images_per_request': 1,
      });
      expect((readAfter.raw.width, readAfter.raw.height), (1024, 1216));
      expect(readAfter.estimate, estimate);
      expect(readAfter.raw.sourceImage, isNull);
      wf.closeTemporaryTool();
      final closed = container.read(generationParamsNotifierProvider);
      expect((closed.width, closed.height), (1024, 1216));
      expect(closed.sourceImage, isNull);
    },
  );
}
