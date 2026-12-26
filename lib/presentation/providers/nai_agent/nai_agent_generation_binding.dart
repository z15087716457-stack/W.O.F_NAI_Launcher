import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/services/anlas_calculator.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/block_tools.dart';
import '../../../core/utils/alias_parser.dart';
import '../../../core/nai_agent/generation_tools.dart';
import '../../../core/nai_agent/generation_snapshot.dart';
import '../../../core/nai_agent/generation_validation.dart';
import '../../../core/network/nai_api_endpoint_service.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/services/nai_agent/agent_snapshot_files.dart';
import '../../../data/providers/auth_provider.dart';
import '../../wiring/generation_backend.dart';
import '../subscription_provider.dart';
import '../image_generation_provider.dart';
import '../generation/image_workflow_controller.dart';
import '../generation/image_workflow_snapshot.dart';
import '../prompt_block_library_provider.dart';
import '../krita/bridge_draft_snapshot.dart';
import 'nai_agent_generation_approvals.dart';
import 'nai_agent_cost_policy.dart';
import '../style_explore/explore_run_runner.dart';
import '../generation/local_upscale_provider.dart';
import '../generation/cloud_upscale_provider.dart';
import '../director_tools_notifier.dart';
import '../krita/krita_bridge_notifier.dart';

/// In-flight prompt-set card actions, keyed by `workspaceId/chatId/setId -> cardId`.
/// Kept in Riverpod state so sidebar collapse or route changes never lose
/// running card indicators or cancel an active generation, and so concurrent
/// prompt-set cards and Pi tools cannot interleave on the shared workbench.
final agentPromptSetBusyProvider = StateProvider<Map<String, String>>(
  (ref) => const {},
);

/// Same native busy boundary for model calls and idle prompt-set buttons.
bool naiAgentGenerationBusy(
  Ref ref, {
  String? excludePromptSetKey,
  bool includePromptSetBusy = true,
}) =>
    ref.read(imageGenerationNotifierProvider).isGenerating ||
    (ref.exists(generationBackendProvider) &&
        ref.read(generationBackendProvider).hasActiveSeries) ||
    (includePromptSetBusy &&
        ref.exists(agentPromptSetBusyProvider) &&
        ref
            .read(agentPromptSetBusyProvider)
            .keys
            .any((key) => key != excludePromptSetKey)) ||
    (ref.exists(styleGenerationProvider) &&
        ref.read(styleGenerationProvider).isGenerating) ||
    (ref.exists(exploreRunRunnerProvider) &&
        ref.read(exploreRunRunnerProvider).isRunning) ||
    (ref.exists(imageWorkflowControllerProvider) &&
        ref.read(imageWorkflowControllerProvider).isToolRunning) ||
    (ref.exists(localUpscaleTaskProvider) &&
        ref.read(localUpscaleTaskProvider).running) ||
    (ref.exists(cloudUpscaleTaskProvider) &&
        ref.read(cloudUpscaleTaskProvider).running) ||
    (ref.exists(directorToolsNotifierProvider) &&
        ref.read(directorToolsNotifierProvider).isRunning) ||
    (ref.exists(kritaBridgeNotifierProvider) &&
        ref.read(kritaBridgeNotifierProvider).isBridgeGenerating);

NaiAgentGenerationTools bindNaiAgentGeneration(
  Ref ref,
  Directory workspace,
  NaiAgentConversationOwner owner,
  bool Function() busy,
  bool Function() alive, {
  Future<Map<String, dynamic>> Function(
    Map<String, dynamic>,
    List<GeneratedImage>,
  )?
  completed,
  bool isolateTemporaryTool = false,
}) {
  NaiAgentGenerationInput read(Map<String, dynamic> params) {
    final hasWorkflow = ref.exists(imageWorkflowControllerProvider);
    final workflowController = hasWorkflow
        ? ref.read(imageWorkflowControllerProvider.notifier)
        : null;
    final workflow = isolateTemporaryTool
        ? workflowController?.isolatedDraftWorkflow
        : (hasWorkflow ? ref.read(imageWorkflowControllerProvider) : null);
    final current =
        isolateTemporaryTool && workflowController != null && workflow != null
        ? projectGenerationRequest(
            workflowController.draftParamsForGeneration(
              workflowController.isolatedDraftParams,
            ),
            workflow,
            enabled: ref.read(generationImg2ImgEnabledProvider),
          )
        : ref.read(generationRequestParamsProvider);
    final requestedRuns = params['requests'] as int?;
    if (requestedRuns != null && requestedRuns > 1) {
      throw const NaiAgentToolError(
        'single_request_only',
        'Only a single generation request per user confirmation is allowed',
      );
    }
    const requests = 1;
    final maxSize = AnlasCalculator.maxImagesFor(current);
    if (params['images_per_request'] is int &&
        (params['images_per_request'] as int) > maxSize) {
      throw NaiAgentToolError(
        'image_count_limit',
        'At this size, request at most $maxSize images.',
        {'max_images_per_request': maxSize},
      );
    }
    final size =
        (params['images_per_request'] as int? ??
                ref.read(imagesPerRequestProvider) ??
                1)
            .clamp(1, maxSize);
    final raw = current.copyWith(nSamples: requests);
    validateAgentRequest(raw);
    if (raw.action != ImageGenerationAction.generate &&
            raw.sourceImage == null ||
        raw.action == ImageGenerationAction.infill && raw.maskImage == null) {
      throw const NaiAgentToolError(
        'source_missing',
        'This image action requires a source image and, for infill, a mask',
      );
    }
    final effective = ref
        .read(imageGenerationNotifierProvider.notifier)
        .preparePromptParams(raw);
    final billing = readBridgeBilling(
      ref,
      effective,
      batchCount: requests,
      batchSize: size,
    );
    final auth = ref.read(authNotifierProvider);
    final local = workflow?.isEnhance == true && workflow!.enhance.localUpscale
        ? workflow.upscale
        : null;
    String? blocked;
    if (!auth.isAuthenticated || auth.accountId == null) {
      blocked = 'account_unavailable';
    } else if (billing['balance_anlas'] == null) {
      blocked = 'balance_unavailable';
    } else if ((billing['estimated_anlas'] as int) < 0) {
      blocked = 'invalid_price';
    } else if ((billing['balance_anlas'] as int) <
        (billing['estimated_anlas'] as int)) {
      blocked = 'insufficient_balance';
    } else if (busy()) {
      blocked = 'busy';
    }
    final draft = readBridgeDraft(ref);
    final aliasNames = <String>{
      for (final text in [
        raw.prompt,
        raw.negativePrompt,
        for (final character in draft.fields['characters'] as List) ...[
          character['prompt'] as String,
          character['uc'] as String,
        ],
      ])
        for (final alias in AliasParser.parse(text))
          for (final name in alias.entryNames) name.toLowerCase(),
    };
    final definitions = ref
        .read(promptBlockLibraryNotifierProvider)
        .valueOrNull
        ?.blocks;
    return NaiAgentGenerationInput(
      raw: raw,
      effective: effective,
      draftVersion: draft.acknowledgementVersion,
      promptContextVersion: jsonEncode([
        for (final block in definitions ?? [])
          if (aliasNames.contains(block.title.toLowerCase()))
            naiAgentBlockVersion(block),
      ]),
      batchSize: size,
      billing: billing,
      accountId: auth.accountId,
      accountName: auth.displayName ?? '',
      endpoint: jsonEncode(
        ref.read(naiApiEndpointServiceProvider).current.toJson(),
      ),
      workflowGuard: local,
      localEnhance: local == null
          ? null
          : {'model': local.localModel, 'scale': local.localScale},
      blockedReason: blocked,
    );
  }

  return NaiAgentGenerationTools(
    autoApprove: (cost) => naiAgentCanAutoApproveCost(ref, cost),
    readInput: read,
    isAlive: alive,
    refreshBalance: () => refreshBalanceBeforeBlocking(ref),
    approve: (quote, token, check) => ref
        .read(naiAgentGenerationApprovalsProvider)
        .request(owner, quote, token, check),
    backup: (_) async {
      final controller = ref.read(imageWorkflowControllerProvider.notifier);
      final image = controller.snapshotDraftParams;
      final saved = await AgentSnapshotFiles(workspace)
          .save('Before Agent generation', {
            'kind': 'generation_before_run',
            'draft': readBridgeDraft(ref, imageOverride: image).toJson(),
            'image': encodeAgentImageParams(image),
            'image_workflow': encodeImageWorkflowConfiguration(
              controller.snapshotDraftWorkflow,
              image,
            ),
          }, backup: true);
      return saved['path'] as String;
    },
    start: (input) => startNaiAgentNativeGeneration(
      ref,
      input,
      alive,
      launch:
          isolateTemporaryTool && ref.exists(imageWorkflowControllerProvider)
          ? (generation, onBatch) => generation.generate(
              input.raw,
              imagesPerRequestOverride: input.batchSize,
              onBatchEvent: onBatch,
              workflowOverride: ref
                  .read(imageWorkflowControllerProvider.notifier)
                  .isolatedDraftWorkflow,
            )
          : null,
      completed: completed,
    ),
  );
}

/// All Agent generation modes share native admission, run identity, account
/// cancellation and result collection; source actions only supply the launch.
NaiAgentGenerationRun? startNaiAgentNativeGeneration(
  Ref ref,
  NaiAgentGenerationInput input,
  bool Function() alive, {
  Future<void> Function(ImageGenerationNotifier, GenerationBatchCallback)?
  launch,
  Future<Map<String, dynamic>> Function(
    Map<String, dynamic>,
    List<GeneratedImage>,
  )?
  completed,
}) {
  final generation = ref.read(imageGenerationNotifierProvider.notifier);
  final before = ref.read(imageGenerationNotifierProvider).generationRunId;
  final collected = <String, GeneratedImage>{};
  Future<void> onBatch(GenerationBatchEvent event) async {
    for (final image in event.images) {
      if (image.canSave && !image.isVariationOriginal) {
        collected[image.id] = image;
      }
    }
  }

  final future =
      launch?.call(generation, onBatch) ??
      generation.generate(
        input.raw,
        imagesPerRequestOverride: input.batchSize,
        onBatchEvent: onBatch,
      );
  final admitted = ref.read(imageGenerationNotifierProvider);
  if (admitted.generationRunId == before) {
    // Rejected starts must still observe a possible native failure.
    future.catchError((Object _) {});
    return null;
  }
  final nativeId = admitted.generationRunId;
  bool cancel() {
    if (!alive()) return false;
    final state = ref.read(imageGenerationNotifierProvider);
    if (state.generationRunId != nativeId || !state.isGenerating) {
      return false;
    }
    generation.cancel();
    return true;
  }

  String? stopReason;
  final accountGuard = ref.listen(authNotifierProvider, (_, next) {
    if (!next.generationRequestRejected &&
        (!next.isAuthenticated || next.accountId != input.accountId) &&
        cancel()) {
      stopReason = 'account_changed';
    }
  });
  List<Map<String, dynamic>> imageResults() => [
    for (final image in collected.values)
      {
        'image_id': image.id,
        'path': image.filePath,
        'width': image.width,
        'height': image.height,
        'seed': image.metadata?.seed,
      },
  ];

  return NaiAgentGenerationRun(
    id: const Uuid().v4(),
    cancel: cancel,
    completion: future.whenComplete(accountGuard.close).then((_) async {
      if (!alive()) {
        return {
          'status': 'interrupted',
          'native_generation_id': nativeId,
          'images': imageResults(),
          'balance_after_anlas': null,
          'balance_source': 'owner_closed',
        };
      }
      final state = ref.read(imageGenerationNotifierProvider);
      for (final image in state.mergedPanelImages) {
        if (image.generationRunId == nativeId &&
            image.canSave &&
            !image.isVariationOriginal) {
          collected[image.id] = image;
        }
      }
      final sameAccount =
          ref.read(authNotifierProvider).accountId == input.accountId;
      final result = <String, dynamic>{
        'status': state.generationRunId == nativeId
            ? state.status.name
            : 'interrupted',
        'native_generation_id': nativeId,
        'error': state.generationRunId == nativeId ? state.errorMessage : null,
        'images': imageResults(),
        if (stopReason != null) 'stop_reason': stopReason,
        'balance_after_anlas': sameAccount
            ? readBridgeBilling(ref, input.effective)['balance_anlas']
            : null,
        'balance_source': sameAccount ? 'cached_account' : 'account_changed',
      };
      return completed == null
          ? result
          : await completed(result, List.unmodifiable(collected.values));
    }),
  );
}
