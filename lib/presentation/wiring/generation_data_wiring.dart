import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/api_constants.dart';
import '../../core/enums/quality_tag_preset.dart';
import '../../core/network/nai_api_endpoint_service.dart';
import '../../core/constants/model_display.dart';
import '../../core/constants/model_spec.dart';
import '../../core/shortcuts/default_shortcuts.dart';
import '../providers/shortcuts_provider.dart';
import '../../data/models/character/character_prompt.dart';
import '../../data/models/prompt_block/pill_document.dart';
import '../../core/services/anlas_calculator.dart';
import '../../core/utils/nai_resolution_adapter.dart';
import '../../core/services/prompt_token_counter_service.dart';
import '../../data/models/image/image_params.dart'
    show ImageParams, ImageParamsExtension;
import '../../data/models/user/user_subscription.dart' show UserSubscription;
import '../providers/alias_resolver_service.dart';
import '../../l10n/app_localizations.dart';
import '../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../data/providers/auth_provider.dart';
import '../providers/prompt_translation_mode_provider.dart';
import '../providers/pill_workspace_provider.dart';
import '../providers/canvas_settings_provider.dart';
import '../providers/canvas_channel_provider.dart';
import '../providers/canvas_channel_feed_provider.dart';
import '../providers/character_position_canvas_provider.dart';
import '../providers/character_prompt_provider.dart';
import '../providers/cost_estimate_provider.dart';
import '../providers/generation/cloud_upscale_provider.dart';
import '../providers/generation/image_action_providers.dart';
import '../providers/generation/image_workflow_controller.dart';
import '../providers/generation/local_upscale_provider.dart';
import '../providers/generation/preview_selection_provider.dart';
import '../providers/image_generation_provider.dart';
import '../providers/history_click_behavior_provider.dart';
import '../providers/simple_viewer_group_batches_provider.dart';
import '../providers/image_save_settings_provider.dart';
import '../providers/krita/bridge_agent_feedback.dart';
import '../providers/krita/bridge_draft_snapshot.dart';
import '../providers/krita/krita_bridge_notifier.dart';
import '../providers/layout_state_provider.dart';
import '../providers/local_gallery_provider.dart';
import '../providers/prompt_block_library_provider.dart';
import '../providers/prompt_token_counter_provider.dart';
import '../providers/prompt_translation_provider.dart';
import '../providers/quality_preset_provider.dart';
import '../providers/opus_battery_provider.dart';
import '../providers/share_image_settings_provider.dart';
import '../providers/subscription_provider.dart';
import '../providers/uc_preset_provider.dart';
import '../screens/generation/widgets/generation_controls/generate_button_copy.dart';
import '../ui/gen/gen_contract.dart';
import '../widgets/bridge/agent_bridge_indicator.dart';
import '../utils/official_image_variations.dart';
import '../utils/generation_error_presentation.dart';
import '../widgets/common/local_upscale_labels.dart';
import 'generation_backend.dart';
import 'generation_drop_wiring.dart';
import 'generation_reference_identity.dart';
import 'generation_references.dart';
import 'generation_settings.dart';
import 'generation_view_mapping.dart';
import 'opus_battery_mapping.dart';
import 'tools_generation_wiring.dart';
import 'resource_window_wiring.dart';

final generationTranslationRouteLabelProvider = Provider<String?>((ref) {
  final route = ref.watch(promptAssistantConfigProvider).promptTranslationRoute;
  return route == null ? null : '${route.provider.name} · ${route.model.name}';
});
final generationClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
final generationCopySeedProvider = NotifierProvider<GenerationCopySeed, int>(
  GenerationCopySeed.new,
);

class GenerationCopySeed extends Notifier<int> {
  @override
  int build() {
    ref.listen(imagesPerRequestProvider, (_, _) => state++);
    ref.listen(
      generationParamsNotifierProvider.select((value) => value.nSamples),
      (_, _) => state++,
    );
    ref.listen(
      imageGenerationNotifierProvider.select((value) => value.status),
      (previous, next) {
        if (previous == GenerationStatus.generating &&
            next != GenerationStatus.generating) {
          state++;
        }
      },
    );
    return 1;
  }
}

// Keep image-derived work out of prompt/token/progress notifications. List
// identity is preserved by ImageGenerationState.copyWith on these paths.
final generationPanelImagesProvider = Provider<List<GeneratedImage>>((ref) {
  ref.watch(
    imageGenerationNotifierProvider.select(
      (state) => (state.currentImages, state.history),
    ),
  );
  return ref.read(imageGenerationNotifierProvider).mergedPanelImages;
});

final generationImageCatalogProvider = Provider<Map<String, GeneratedImage>>((
  ref,
) {
  final panel = ref.watch(generationPanelImagesProvider);
  final display = ref.watch(
    imageGenerationNotifierProvider.select((s) => s.displayImages),
  );
  ref.watch(canvasPinnedNotifierProvider);
  final pins = ref.read(canvasPinnedNotifierProvider.notifier).images;
  return {
    for (final image in [...pins, ...display, ...panel]) image.id: image,
  };
});

class _SavedImagePaths {
  const _SavedImagePaths(this.paths);
  final Map<String, String> paths;
  static const _equality = MapEquality<String, String>();
  @override
  bool operator ==(Object other) =>
      other is _SavedImagePaths && _equality.equals(paths, other.paths);
  @override
  int get hashCode => _equality.hash(paths);
}

final _generationSavedPathsProvider = Provider<_SavedImagePaths>(
  (ref) => _SavedImagePaths({
    for (final image in ref.watch(generationPanelImagesProvider))
      if (image.filePath?.isNotEmpty == true) image.id: image.filePath!,
  }),
);

final generationFocusViewProvider = Provider<GenGroup?>((ref) {
  ref.watch(
    imageGenerationNotifierProvider.select(
      (g) => (
        g.isGenerating,
        g.generationRunId,
        g.currentImages,
        g.history,
        g.displayImages,
        g.isGenerating ? g.currentImage : 0,
        g.isGenerating ? g.totalImages : 0,
        g.isGenerating ? g.progress : 0.0,
        g.isGenerating ? g.streamPreview : null,
        g.isGenerating ? g.streamPreviewSlots : const <StreamPreviewSlot>[],
        g.isGenerating ? g.batchWidth : null,
        g.isGenerating ? g.batchHeight : null,
        g.displayWidth,
        g.displayHeight,
      ),
    ),
  );
  final generation = ref.read(imageGenerationNotifierProvider);
  ref.watch(canvasPinnedNotifierProvider);
  return generationFocusView(
    generation,
    focus: ref.watch(generationCanvasGroupSelectionProvider),
    selectedImage: ref.watch(generationPreviewSelectionProvider),
    pinned: ref.read(canvasPinnedNotifierProvider.notifier).images,
    singleImages: ref.watch(simpleViewerSingleImagesProvider),
  );
});

final generationHistoryBatchesProvider = Provider<List<GenBatch>>((ref) {
  final panel = ref.watch(generationPanelImagesProvider);
  final active = ref.watch(
    imageGenerationNotifierProvider.select(
      (state) => (
        generating: state.isGenerating,
        runId: state.generationRunId,
        count: state.totalImages,
        width: state.batchWidth ?? state.displayWidth,
        height: state.batchHeight ?? state.displayHeight,
      ),
    ),
  );
  return generationHistoryView(
    ImageGenerationState(
      history: panel,
      status: active.generating
          ? GenerationStatus.generating
          : GenerationStatus.idle,
      generationRunId: active.runId,
      totalImages: active.count,
      batchWidth: active.width,
      batchHeight: active.height,
    ),
    favorites:
        ref.watch(generationFavoriteImagesProvider).valueOrNull ?? const {},
    now: ref.read(generationClockProvider)(),
    singleImages: ref.watch(simpleViewerSingleImagesProvider),
  ).batches;
});

final generationRefsViewProvider = Provider<GenRefsData>((ref) {
  ref.watch(
    generationParamsNotifierProvider.select(
      (p) => (
        p.model,
        p.action,
        p.sourceImage,
        p.strength,
        p.noise,
        p.maskImage,
        p.inpaintStrength,
        p.normalizeVibeStrength,
        p.vibeReferencesV4,
        p.preciseReferences,
      ),
    ),
  );
  return generationRefsView(
    ref.read(generationParamsNotifierProvider),
    ref.watch(draftImageWorkflowProvider),
    ref.read(generationReferenceIdentityProvider),
    enabled: ref.watch(generationImg2ImgEnabledProvider),
    encoding: ref.watch(generationEncodingReferencesProvider),
    dropHover: ref.watch(generationDropHoverProvider),
  );
});

final generationFavoriteImagesProvider = FutureProvider<Set<String>>((
  ref,
) async {
  final saved = ref
      .watch(_generationSavedPathsProvider.select((value) => value))
      .paths;
  if (saved.isEmpty) return {};
  ref.watch(
    localGalleryNotifierProvider.select((value) => value.contentRevision),
  );
  final notifier = ref.read(localGalleryNotifierProvider.notifier);
  final paths = saved.values.toSet().toList(growable: false);
  final statuses = await Future.wait(paths.map(notifier.isFavorite));
  final favoritePaths = {
    for (var i = 0; i < paths.length; i++)
      if (statuses[i]) paths[i],
  };
  return {
    for (final entry in saved.entries)
      if (favoritePaths.contains(entry.value)) entry.key,
  };
});

// Progress and camera updates reuse the draft; actual edits advance the base snapshot.
final _generationDraftViewProvider = Provider((ref) {
  return ref.watch(bridgeDraftBaseSnapshotProvider);
});

GenTokens _genTokens(PromptTokenUsage? value, String model) => GenTokens(
  value?.usedTokens ?? 0,
  value?.limit ?? PromptTokenCounterService.tokenLimitForModel(model) ?? 512,
);

final _generationModelsViewProvider = Provider.autoDispose
    .family<List<GenModel>, AppLocalizations>((ref, l) {
      final model = ref.watch(
        generationParamsNotifierProvider.select((p) => p.model),
      );
      return List<GenModel>.unmodifiable([
        for (final id in {
          ...ImageModels.allModels.where((id) => !ImageModels.isTurboModel(id)),
          ImageModels.baseModelForTurboModel(model) ?? model,
        })
          GenModel(
            id: id,
            name: ModelDisplay.shortNameOf(id),
            description: ModelDisplay.descriptionOf(l, id),
            legacy: ModelDisplay.groupOf(id) == ModelListGroup.legacy,
          ),
      ]);
    });

final generationQuotaProvider = Provider.autoDispose.family<GenQuota, bool>((
  ref,
  opusUsageLimit,
) {
  final sub = ref.watch(
    subscriptionNotifierProvider.select(
      (s) => (balance: s.balance, subscription: s.subscription),
    ),
  );
  final subscription = sub.subscription;
  final style = ref.watch(
    shareImageSettingsProvider.select((s) => s.opusCapsuleStyle),
  );
  return GenQuota(
    anlas: sub.balance,
    subscriptionAnlas: subscription?.trainingStepsLeft?.fixedTrainingStepsLeft,
    purchasedAnlas: subscription?.trainingStepsLeft?.purchasedTrainingSteps,
    anlasResetsAt: subscriptionRenewsAt(subscription),
    // 常规优先，备用启用后展示备用余量；数字不裁剪到 100%。
    battery: uiBatteryOf(subscription),
    batteryApplies: opusUsageLimit,
    batteryStyle: switch (style) {
      OpusCapsuleStyle.cell => GenBatteryStyle.cell,
      OpusCapsuleStyle.percent => GenBatteryStyle.percent,
      OpusCapsuleStyle.hidden => GenBatteryStyle.hidden,
    },
    updatedAt: ref.watch(subscriptionUpdatedAtProvider),
    lowNotice: opusUsageLimit ? ref.watch(opusLowBatteryNoticeProvider) : null,
  );
});

final _generationProjectedCharactersProvider =
    Provider.autoDispose<List<CharacterPrompt>>((ref) {
      final characters = ref.watch(
        characterPromptNotifierProvider.select((c) => c.characters),
      );
      final draft = ref.watch(_generationDraftViewProvider);
      return List<CharacterPrompt>.unmodifiable([
        for (var index = 0; index < characters.length; index++)
          characters[index].copyWith(
            prompt: draft.fields['characters'][index]['prompt'] as String,
            negativePrompt: draft.fields['characters'][index]['uc'] as String,
          ),
      ]);
    });

final _generationPromptViewProvider = Provider.autoDispose
    .family<GenPromptData, AppLocalizations>((ref, l) {
      final paramSlice = ref.watch(
        generationParamsNotifierProvider.select(
          (p) =>
              (model: p.model, transparentBackground: p.transparentBackground),
        ),
      );
      final spec = ModelSpecs.of(paramSlice.model);
      final quality = ref.watch(qualityPresetNotifierProvider);
      final uc = ref.watch(ucPresetNotifierProvider);
      final library = ref.watch(
        promptBlockLibraryNotifierProvider.select((v) => v.valueOrNull),
      );
      final negative = ref.watch(generationNegativeTabProvider);
      final draft = ref.watch(_generationDraftViewProvider);
      final projectedCharacters = ref.watch(
        _generationProjectedCharactersProvider,
      );
      final resolver = ref.read(aliasResolverServiceProvider.notifier);
      final positive = spec.v4Prompts
          ? ref.watch(
              debouncedPromptTokenUsageProvider(
                PromptTokenCountTarget.positive,
              ).select((v) => v.valueOrNull),
            )
          : null;
      final negativeUsage = spec.v4Prompts
          ? ref.watch(
              debouncedPromptTokenUsageProvider(
                PromptTokenCountTarget.negative,
              ).select((v) => v.valueOrNull),
            )
          : null;

      PromptTokenCountPayload payload(PromptTokenCountTarget target) =>
          buildPromptTokenCountPayload(
            target: target,
            prompt: draft.fields['prompt'] as String,
            negativePrompt: draft.fields['negative_prompt'] as String,
            model: paramSlice.model,
            qualityToggle: quality.usesNativePreset,
            qualityTagPreset: quality.nativePreset,
            ucPreset: UcPresets.toApiValue(uc.presetType),
            transparentBackground: paramSlice.transparentBackground,
            qualityMode: quality.mode,
            qualityContent: ref.read(currentQualityEntryProvider)?.content,
            ucPresetType: uc.presetType,
            ucPresetContent: ref.read(currentUcEntryProvider)?.content,
            useCustomUcPreset: uc.isCustom,
            characters: spec.characterPrompts ? projectedCharacters : const [],
            resolveAliases: resolver.resolveAliases,
          );
      final positivePayload = payload(PromptTokenCountTarget.positive);
      final negativePayload = payload(PromptTokenCountTarget.negative);
      final showUc = spec.customNegativePrompt && negative;
      final presetText = (showUc ? negativePayload : positivePayload)
          .breakdown[1]
          .texts
          .join(', ')
          .trim();
      final nativePrefix =
          quality.usesNativePreset &&
          QualityTags.prependsToPrompt(paramSlice.model);
      List<GenPreviewSection> sections(PromptTokenCountTarget target) {
        final content = target == PromptTokenCountTarget.positive
            ? positivePayload
            : negativePayload;
        return [
          GenPreviewSection(
            label: target == PromptTokenCountTarget.positive
                ? l.prompt_mainPositive
                : l.gen_negative,
            text: content.breakdown[0].texts.join(', '),
          ),
          if (content.breakdown[1].texts.any((text) => text.trim().isNotEmpty))
            GenPreviewSection(
              label: target == PromptTokenCountTarget.positive
                  ? l.qualityTags_positive
                  : l.promptToken_negativePreset,
              text: content.breakdown[1].texts.join(', '),
            ),
          for (var index = 0; index < projectedCharacters.length; index++)
            if (spec.characterPrompts &&
                projectedCharacters[index].enabled &&
                (target == PromptTokenCountTarget.positive
                        ? projectedCharacters[index].prompt
                        : projectedCharacters[index].negativePrompt)
                    .trim()
                    .isNotEmpty)
              GenPreviewSection(
                label: projectedCharacters[index].customName.isNotEmpty
                    ? projectedCharacters[index].customName
                    : l.gen_characterN(index + 1),
                text: resolver.resolveAliases(
                  target == PromptTokenCountTarget.positive
                      ? projectedCharacters[index].prompt
                      : projectedCharacters[index].negativePrompt,
                ),
              ),
        ];
      }

      PillDocument laneDocument(String scope, Map<dynamic, dynamic> fallback) {
        final direct = draft.laneDocuments[scope];
        if (direct is PillDocument) return direct;
        return PillDocument.fromJson(Map<String, dynamic>.from(fallback));
      }

      final translationDocuments = [
        laneDocument(
          negative ? PillScopes.negative : PillScopes.main,
          draft.documents[negative ? 'negative_prompt' : 'prompt'] as Map,
        ),
        for (final role in projectedCharacters)
          laneDocument(
            negative
                ? PillScopes.charNeg(role.id)
                : PillScopes.charPos(role.id),
            draft.documents['characters']['lanes'][role.id][negative
                    ? 'negative'
                    : 'positive']
                as Map,
          ),
      ];
      final translations = [
        for (final document in translationDocuments)
          for (final instance in document.instances.values)
            if (instance.translation != null) instance.translation!,
      ];
      final inlineReadings = translationDocuments.expand((doc) => doc.readings);
      final translationMode =
          ref.watch(promptTranslationModeProvider) ??
          (inlineReadings.isNotEmpty
              ? PromptTranslationMode.inline
              : translations.isNotEmpty
              ? PromptTranslationMode.blocks
              : PromptTranslationMode.inline);
      final bridgeEnabled = ref.watch(
        kritaBridgeNotifierProvider.select((b) => b.agentEnabled),
      );
      final bridge = bridgeEnabled
          ? ref.watch(kritaBridgeNotifierProvider)
          : null;
      final feedback = bridgeEnabled
          ? ref.watch(bridgeAgentFeedbackProvider)
          : null;
      final toolPins = ref.watch(
        layoutStateNotifierProvider.select(
          (l) => (
            palette: l.blockPaletteToolPinned,
            resourceWindows: l.resourceWindowsPinned,
            dock: l.blockLibraryPanelToolPinned,
            translate: l.translationToolPinned,
            agent: l.naiAgentToolPinned,
          ),
        ),
      );
      return GenPromptData(
        negative: showUc,
        presetHint: presetText.isEmpty
            ? null
            : GenPreviewSection(
                label: showUc
                    ? l.ucPreset_addToNegative
                    : nativePrefix
                    ? l.qualityTags_addToStart
                    : l.qualityTags_addToEnd,
                text: presetText,
              ),
        negativeSupported: spec.customNegativePrompt,
        positiveTokens: _genTokens(positive, paramSlice.model),
        negativeTokens: _genTokens(negativeUsage, paramSlice.model),
        qualityPresets: [
          GenOption(id: 'standard', label: l.qualityTags_standard),
          if (spec.isV5) GenOption(id: 'light', label: l.qualityTags_light),
          GenOption(id: 'none', label: l.qualityTags_none),
          for (final id in quality.customEntryIds)
            if (library?.blockById(id) case final block?)
              GenOption(id: 'block:$id', label: block.title),
        ],
        qualityPreset: quality.isCustom
            ? 'block:${quality.customEntryId}'
            : !spec.isV5 && quality.nativePreset == QualityTagPreset.light
            ? QualityTagPreset.standard.name
            : quality.nativePreset.name,
        ucPresets: [
          for (final type in UcPresets.getPresetsForModel(
            paramSlice.model,
          ).keys)
            GenOption(id: type.name, label: generationUcLabel(l, type)),
          for (final id in uc.customEntryIds)
            if (library?.blockById(id) case final block?)
              GenOption(id: 'block:$id', label: block.title),
        ],
        ucPreset: uc.isCustom
            ? 'block:${uc.customEntryId}'
            : UcPresets.effectiveTypeForModel(
                paramSlice.model,
                uc.presetType,
              ).name,
        transparent: spec.transparency
            ? paramSlice.transparentBackground
            : null,
        positivePreview: sections(PromptTokenCountTarget.positive),
        negativePreview: sections(PromptTokenCountTarget.negative),
        tools: GenPromptTools(
          palettePinned: toolPins.palette,
          resourceWindowsPinned: toolPins.resourceWindows,
          resourceWindowVisibility: ref.watch(resourceWindowVisibilityProvider),
          dockPinned: toolPins.dock,
          translatePinned: toolPins.translate,
          agentPinned: toolPins.agent,
          autoFormat: ref.watch(autoFormatPromptSettingsProvider),
          highlight: ref.watch(highlightEmphasisSettingsProvider),
          sdConvert: ref.watch(sdSyntaxAutoConvertSettingsProvider),
          related: ref.watch(cooccurrenceSettingsProvider),
        ),
        translate: GenTranslate(
          mode: translationMode,
          busy:
              translationMode == PromptTranslationMode.blocks &&
              ref.watch(promptTranslationBusyProvider),
          showing: translationMode == PromptTranslationMode.inline
              ? ref.watch(promptLocalReadingsEnabledProvider)
              : translations.any((pill) => !pill.showOriginal),
          hasTranslations:
              translationMode == PromptTranslationMode.blocks &&
              translations.isNotEmpty,
          canAdjust:
              translationMode == PromptTranslationMode.blocks &&
              ref.watch(
                promptTranslationContextsProvider.select(
                  (m) => m[negative] != null,
                ),
              ),
          route: translationMode == PromptTranslationMode.blocks
              ? ref.watch(generationTranslationRouteLabelProvider)
              : null,
        ),
        bridge: feedback == null || bridge == null
            ? GenBridge(
                phase: GenBridgePhase.idle,
                label: '${l.bridge_agent} · ${l.set_brOff}',
              )
            : GenBridge(
                phase: switch (feedback.phase) {
                  BridgeAgentPhase.working => GenBridgePhase.working,
                  BridgeAgentPhase.synced => GenBridgePhase.synced,
                  BridgeAgentPhase.failed => GenBridgePhase.failed,
                  _ => GenBridgePhase.idle,
                },
                label: bridgeAgentStatus(l, bridge, feedback),
              ),
      );
    });

final _generationCharactersViewProvider =
    Provider.autoDispose<GenCharactersData?>((ref) {
      final model = ref.watch(
        generationParamsNotifierProvider.select((p) => p.model),
      );
      final spec = ModelSpecs.of(model);
      if (!spec.characterPrompts) return null;
      final globalAiChoice = ref.watch(
        characterPromptNotifierProvider.select((c) => c.globalAiChoice),
      );
      final projectedCharacters = ref.watch(
        _generationProjectedCharactersProvider,
      );
      final overLimitCount = projectedCharacters.length > spec.maxCharacters
          ? projectedCharacters.length - spec.maxCharacters
          : 0;
      return GenCharactersData(
        aiPosition: globalAiChoice,
        max: spec.maxCharacters,
        freeform: spec.freeformCharacterPosition,
        overLimitCount: overLimitCount,
        list: [
          for (final role in projectedCharacters)
            GenCharacter(
              id: role.id,
              name: role.customName.isEmpty ? null : role.customName,
              gender: GenGender.values.byName(role.gender.name),
              enabled: role.enabled,
              positiveTokens: _genTokens(
                ref.watch(
                  characterPromptTokenUsageProvider((
                    characterId: role.id,
                    negative: false,
                  )).select((v) => v.valueOrNull),
                ),
                model,
              ),
              negativeTokens: _genTokens(
                ref.watch(
                  characterPromptTokenUsageProvider((
                    characterId: role.id,
                    negative: true,
                  )).select((v) => v.valueOrNull),
                ),
                model,
              ),
              position:
                  role.customPosition == null ||
                      role.positionMode == CharacterPositionMode.aiChoice
                  ? null
                  : Offset(
                      role.customPosition!.column,
                      role.customPosition!.row,
                    ),
            ),
        ],
      );
    });

final generationFocusedImageProvider = Provider.autoDispose<GeneratedImage?>((
  ref,
) {
  final focus = ref.watch(generationFocusViewProvider);
  final images = ref.watch(generationImageCatalogProvider);
  final groupSelection = ref.watch(generationCanvasGroupSelectionProvider);
  final preview = ref.watch(generationPreviewSelectionProvider);
  final focusTile =
      focus?.tiles.where((tile) => tile.id == preview).firstOrNull ??
      (groupSelection?.subimage != null &&
              focus != null &&
              groupSelection!.subimage! >= 0 &&
              groupSelection.subimage! < focus.tiles.length
          ? focus.tiles[groupSelection.subimage!]
          : focus?.tiles
                .where((tile) => images.containsKey(tile.id))
                .firstOrNull);
  return images[focusTile?.id];
});

// 与生成条共用 generationRequestCost。仅计费条件变化时更换报价快照，
// 不为提示词输入、流式刷新或尺寸微调重建整张弧线表。
final _sizePricingProvider = Provider.autoDispose<GenSizePricing?>((ref) {
  final fixed = ref.watch(
    imageWorkflowControllerProvider.select(
      (w) => w.isUpscale || w.isEnhance && !w.enhanceUsesGenerationSize,
    ),
  );
  if (fixed) return null;
  ref.watch(
    generationRequestParamsProvider.select(
      (p) => (
        p.withCompatiblePreciseReferenceModel.model,
        p.effectiveSteps,
        p.action,
        p.strength,
        p.inpaintStrength,
        p.sampler,
        p.smea,
        p.smeaDyn,
        p.smeaAuto,
        p.effectiveInpaintFocusRegion != null,
        p.upscaledEnhance,
        AnlasCalculator.resolvePreciseReferenceExtraCost(p),
        AnlasCalculator.resolveVibeReferenceExtraCost(p),
        AnlasCalculator.resolveVibeEncodingCost(p),
      ),
    ),
  );
  final params = ref.read(generationRequestParamsProvider);
  if (params.effectiveInpaintFocusRegion != null || params.upscaledEnhance) {
    return null;
  }
  ref.watch(
    subscriptionNotifierProvider.select(
      (s) => (s.subscription?.isOpus, s.subscription?.isOpusUsageExhausted),
    ),
  );
  final sub = ref.read(subscriptionNotifierProvider).subscription;
  final workflow = ref.read(imageWorkflowControllerProvider);
  return generationSizePricing(params, workflow, sub);
});

GenSizePricing generationSizePricing(
  ImageParams params,
  ImageWorkflowState workflow,
  UserSubscription? sub,
) {
  final model = params.withCompatiblePreciseReferenceModel.model;
  return GenSizePricing(
    model: ModelDisplay.shortNameOf(ImageModels.resolveBaseModel(model)),
    steps: params.effectiveSteps,
    opus:
        sub?.isOpus == true &&
        !(sub!.isOpusUsageExhausted && ModelSpecs.of(model).opusUsageLimit),
    maxPixels: NaiResolutionAdapter.officialMaxPixels,
    quote: (width, height, count) {
      if (!NaiResolutionAdapter.isOfficialImportCompatible(width, height) ||
          count > AnlasCalculator.maxImagesPerRequest(width, height)) {
        return AnlasCalculator.invalidCost;
      }
      return generationRequestCost(
        params.copyWith(width: width, height: height),
        workflow,
        sub,
        count,
      );
    },
  );
}

final _generationImageViewProvider = Provider.autoDispose<GenImageData>((ref) {
  ref.watch(
    generationParamsNotifierProvider.select(
      (p) => (p.width, p.height, p.nSamples),
    ),
  );
  final count = ref.watch(imagesPerRequestProvider);
  return generationImageView(
    ref.read(generationParamsNotifierProvider),
    imagesPerRequest: count,
    pricing: ref.watch(_sizePricingProvider),
    requestLimit: ref.watch(
      generationRequestParamsProvider.select(AnlasCalculator.maxImagesFor),
    ),
  );
});

// Prefer the per-file seed over the request's seed (shared by multi-sample
// requests). The request seed is a fallback only for a known single frame.
int? _validSeed(int? seed) =>
    seed != null && seed >= 0 && seed <= 0xffffffff ? seed : null;

final generationFocusedSeedProvider = Provider.autoDispose<int?>((ref) {
  final image = ref.watch(generationFocusedImageProvider);
  if (image == null) return null;
  final metadata = ref.watch(generatedImageMetadataProvider(image)).valueOrNull;
  return _validSeed(metadata?.seed) ??
      _validSeed(image.metadata?.seed) ??
      _validSeed(image.seed);
});

Future<int?> resolveFocusedSeed(WidgetRef ref, BuildContext context) async {
  final image = ref.read(generationFocusedImageProvider);
  if (image == null) return null;
  final metadata = await ref.read(generatedImageMetadataProvider(image).future);
  if (!context.mounted) return null;
  final selected = ref.read(generationFocusedImageProvider);
  if (selected?.id != image.id || !identical(selected?.bytes, image.bytes)) {
    throw StateError(AppLocalizations.of(context)!.bridge_conflict);
  }
  final seed =
      _validSeed(metadata?.seed) ??
      _validSeed(image.metadata?.seed) ??
      _validSeed(image.seed);
  if (seed == null) {
    throw StateError(AppLocalizations.of(context)!.metadataImport_noDataFound);
  }
  return seed;
}

final _generationParamsViewProvider = Provider.autoDispose<GenParamsData>((
  ref,
) {
  ref.watch(
    generationParamsNotifierProvider.select(
      (p) => (
        p.model,
        p.steps,
        p.scale,
        p.cfgRescale,
        p.seed,
        p.sampler,
        p.noiseSchedule,
        p.varietyPlus,
        p.decrisp,
        p.smeaAuto,
        p.smea,
        p.smeaDyn,
      ),
    ),
  );
  final lastSeed = ref.watch(generationFocusedSeedProvider);
  return generationParamsView(
    ref.read(generationParamsNotifierProvider),
    lastSeed: lastSeed,
  );
});

final _generationBusyProvider = Provider.autoDispose<bool>((ref) {
  return ref.watch(
        generationEncodingReferencesProvider.select((s) => s.isNotEmpty),
      ) ||
      ref.watch(
        imageGenerationNotifierProvider.select((g) => g.isGenerating),
      ) ||
      ref.watch(
        imageWorkflowControllerProvider.select((w) => w.isToolRunning),
      ) ||
      ref.watch(localUpscaleTaskProvider.select((t) => t.running)) ||
      ref.watch(cloudUpscaleTaskProvider.select((t) => t.running)) ||
      ref.watch(
        kritaBridgeNotifierProvider.select((b) => b.isBridgeGenerating),
      );
});

final _generationGenerateViewProvider = Provider.autoDispose
    .family<GenGenerateData, AppLocalizations>((ref, l) {
      final gen = ref.watch(
        imageGenerationNotifierProvider.select(
          (g) => (
            isGenerating: g.isGenerating,
            isSaving: g.isSaving,
            progress: g.progress,
            totalImages: g.totalImages,
            done: g.streamPreviewSlots.isNotEmpty
                ? g.streamPreviewSlots
                      .where((slot) => slot.progress == 1)
                      .length
                : g.currentImages
                      .where(
                        (image) => !image.isVariationOriginal && image.canSave,
                      )
                      .length,
          ),
        ),
      );
      final busy =
          ref.watch(_generationBusyProvider) ||
          ref.watch(styleGenerationProvider.select((g) => g.isGenerating));
      final isAuthenticated = ref.watch(
        authNotifierProvider.select((a) => a.isAuthenticated),
      );
      final promptEmpty = ref.watch(
        generationRequestParamsProvider.select((r) => r.prompt.trim().isEmpty),
      );
      final limit = ref.watch(
        generationRequestParamsProvider.select(AnlasCalculator.maxImagesFor),
      );
      final count = ref.watch(imagesPerRequestProvider).clamp(1, limit);
      final cost = ref.watch(estimatedCostProvider);
      final isThirdParty = ref.watch(
        naiApiEndpointServiceProvider.select((s) => s.current.isThirdParty),
      );
      final insufficient =
          !isThirdParty && ref.watch(isBalanceInsufficientProvider);
      final enhance = ref.watch(
        imageWorkflowControllerProvider.select(
          (w) => (isEnhance: w.isEnhance, localUpscale: w.enhance.localUpscale),
        ),
      );
      final remaining = gen.totalImages < 1 ? 1 : gen.totalImages;
      final now = ref.watch(generationClockProvider)();
      final generatedLabel = enhance.isEnhance
          ? (enhance.localUpscale
                ? l.enhance_localAction
                : l.img2img_enhanceAction)
          : GenerateButtonCopy.pick(
              l10n: l,
              seed: ref.watch(generationCopySeedProvider),
              count: count,
              now: now,
            );
      final runState = gen.isSaving
          ? GenRunState.blocked
          : gen.isGenerating
          ? GenRunState.generating
          : busy || !isAuthenticated || promptEmpty
          ? GenRunState.blocked
          : GenRunState.ready;
      return GenGenerateData(
        state: runState,
        label: gen.isSaving
            ? l.mp_saving
            : gen.isGenerating
            ? l.generation_generating
            : generatedLabel,
        cost: cost,
        officialEstimate: isThirdParty,
        insufficient: insufficient,
        done: gen.done,
        total: gen.isGenerating ? remaining : count,
        progress: gen.isGenerating ? gen.progress.clamp(0.0, 1.0) : null,
        blocked: runState == GenRunState.blocked
            ? gen.isSaving
                  ? l.mp_saving
                  : busy
                  ? l.kritaBridge_busyGenerating
                  : !isAuthenticated
                  ? l.onlineGallery_pleaseLogin
                  : l.generation_pleaseInputPrompt
            : null,
      );
    });

final _generationFocusInfoProvider = Provider.autoDispose<GenFocusInfo?>((ref) {
  final image = ref.watch(generationFocusedImageProvider);
  if (image == null) return null;
  final pinned = ref.watch(
    canvasPinnedNotifierProvider.select((pins) => pins.contains(image.id)),
  );
  final variationCost = ref.watch(imageVariationCostProvider(image));
  final variationCostLoading =
      variationCost == null &&
      image.canUseAsGenerationInput &&
      OfficialImageVariations.supportsSize(image.width, image.height) &&
      ref.watch(
        generatedImageMetadataProvider(image).select((v) => v.isLoading),
      );
  return GenFocusInfo(
    tileId: image.id,
    width: image.width,
    height: image.height,
    seed: ref.watch(generationFocusedSeedProvider),
    pinned: pinned,
    canUseAsInput: image.canUseAsGenerationInput,
    canCompareOriginal: image.canCompareOriginal,
    variationsCost: variationCost,
    variationsCostLoading: variationCostLoading,
    enhanceCost: ref.watch(toolsEnhanceCostProvider(image)),
  );
});

final _generationUpscaleViewProvider = Provider.autoDispose
    .family<GenUpscale, AppLocalizations>((ref, l) {
      final upscale = ref.watch(
        imageWorkflowControllerProvider.select((w) => w.upscale),
      );
      final local = ref.watch(localUpscaleTaskProvider);
      final cloud = ref.watch(cloudUpscaleTaskProvider);
      final size = ref.watch(
        generationFocusedImageProvider.select(
          (img) => img == null ? null : (img.width, img.height),
        ),
      );
      final cloudCost = size == null
          ? null
          : AnlasCalculator.calculateNovelAiUpscaleCost(
              inputWidth: size.$1,
              inputHeight: size.$2,
            );
      final localModels = upscale.backend == UpscaleBackend.novelai
          ? null
          : ref.watch(localUpscaleModelsProvider.select((v) => v.valueOrNull));
      return GenUpscale(
        running: local.running || cloud.running,
        progress: local.progress?.fraction,
        status: toolsUpscaleStatus(local.progress),
        cost:
            upscale.backend == UpscaleBackend.novelai &&
                cloudCost != null &&
                cloudCost >= 0
            ? cloudCost
            : null,
        available: upscale.backend == UpscaleBackend.novelai
            ? cloudCost != null && cloudCost >= 0
            : ref.watch(toolsWindowsProvider) &&
                  localModels?.any(
                        (model) =>
                            model.installed && model.id == upscale.localModel,
                      ) ==
                      true,
        selected: upscale.backend == UpscaleBackend.novelai
            ? 'novelai'
            : 'local:${upscale.localModel}',
        options: [
          GenOption(id: 'novelai', label: l.img2img_novelAiCloudUpscaleTitle),
          for (final model in localModels ?? const [])
            if (model.installed)
              GenOption(id: 'local:${model.id}', label: model.name),
        ],
      );
    });

final _generationErrorViewProvider = Provider.autoDispose
    .family<GenError?, AppLocalizations>((ref, l) {
      final upscale = ref.watch(upscaleFailureProvider);
      if (upscale != null) {
        final reason = upscale.local != null
            ? localUpscaleErrorLabel(l, upscale.local!)
            : upscale.cloud!;
        return GenError(
          title: l.enhance_upscaleFailed(reason.split('\n').first),
          hint: l.tools_upscale,
          detail: reason,
          retry: false,
        );
      }
      final err = ref.watch(
        imageGenerationNotifierProvider.select(
          (g) => (
            isError: g.status == GenerationStatus.error,
            message: g.errorMessage,
            failedSaves: g.failedSaveIds,
          ),
        ),
      );
      if (!err.isError) {
        if (err.failedSaves.isEmpty) return null;
        return GenError(
          title: '${l.imageViewer_unsaved} · ${err.failedSaves.length}',
          hint: l.creatorSaveFailed,
          retry: false,
          saveIds: err.failedSaves.toList(growable: false),
        );
      }
      final (title, hint) = generationErrorPresentation(err.message, l);
      final retry = ref
          .read(imageGenerationNotifierProvider.notifier)
          .lastRequest;
      final auth = ref.watch(
        authNotifierProvider.select(
          (a) => (isAuthenticated: a.isAuthenticated, accountId: a.accountId),
        ),
      );
      return GenError(
        title: title,
        hint: hint,
        detail: err.message,
        retry:
            retry != null &&
            auth.isAuthenticated &&
            retry.accountId == auth.accountId,
      );
    });

final _generationHistoryViewProvider = Provider.autoDispose<GenHistoryData>((
  ref,
) {
  return GenHistoryData(
    batches: ref.watch(generationHistoryBatchesProvider),
    selected: ref.watch(generationFocusViewProvider.select((f) => f?.id)),
    autoSave: ref.watch(
      imageSaveSettingsNotifierProvider.select((s) => s.autoSave),
    ),
    pinned: ref.watch(canvasPinnedNotifierProvider.select((p) => p.length)),
    openDetailOnClick:
        ref.watch(historyClickBehaviorNotifierProvider) ==
        HistoryClickBehavior.openDetail,
  );
});

final generationViewDataProvider = Provider.autoDispose
    .family<GenViewData, AppLocalizations>((ref, l) {
      final headerSlice = ref.watch(
        generationParamsNotifierProvider.select(
          (p) => (
            model: p.model,
            hasEffectivePreciseReferences: p.hasEffectivePreciseReferences,
            furryMode: p.furryMode,
          ),
        ),
      );
      final spec = ModelSpecs.of(headerSlice.model);
      final layout = ref.watch(
        layoutStateNotifierProvider.select(generationLayoutView),
      );
      final focus = ref.watch(generationFocusViewProvider);
      final focusedId = ref.watch(
        generationFocusedImageProvider.select((img) => img?.id),
      );
      final toolSheet = ref.watch(toolsSheetProvider);
      final now = ref.watch(generationClockProvider)();
      return GenViewData(
        model: headerSlice.model,
        displayModel: ImageModels.baseModelForTurboModel(headerSlice.model),
        turboVisible: spec.isV5,
        turbo: spec.supportsTurbo ? spec.isTurbo : null,
        turboBlockedByPrecise:
            spec.supportsTurbo && headerSlice.hasEffectivePreciseReferences,
        models: ref.watch(_generationModelsViewProvider(l)),
        furry: spec.v4Prompts ? headerSlice.furryMode : null,
        quota: ref.watch(generationQuotaProvider(spec.opusUsageLimit)),
        layout: layout,
        prompt: ref.watch(_generationPromptViewProvider(l)),
        characters: ref.watch(_generationCharactersViewProvider),
        refs: ref.watch(generationRefsViewProvider),
        image: ref.watch(_generationImageViewProvider),
        params: ref.watch(_generationParamsViewProvider),
        generate: ref.watch(_generationGenerateViewProvider(l)),
        canvas: GenCanvasData(
          channel: ref.watch(canvasChannelNotifierProvider),
          channelTop: ref.watch(canvasChannelFeedProvider.select((f) => f.top)),
          focus: focus,
          info: ref.watch(_generationFocusInfoProvider),
          upscale: ref.watch(_generationUpscaleViewProvider(l)),
          backdrop: spec.transparency
              ? ref.watch(canvasImageBackgroundNotifierProvider)
              : null,
          zoomToFill: ref.watch(canvasZoomToFillNotifierProvider),
          positioning: ref.watch(characterPositionCanvasProvider),
          locked: ref.watch(_generationBusyProvider),
          generateShortcut:
              ref.watch(effectiveShortcutProvider(ShortcutIds.generateImage)) ??
              '',
          error: ref.watch(_generationErrorViewProvider(l)),
          sheet: toolSheet?.image.id == focusedId ? toolSheet?.sheet : null,
        ),
        history: ref.watch(_generationHistoryViewProvider),
        now: now,
      );
    });

String generationUcLabel(AppLocalizations l, UcPresetType value) =>
    switch (value) {
      UcPresetType.heavy => l.ucPreset_heavy,
      UcPresetType.light => l.ucPreset_light,
      UcPresetType.furryFocus => l.ucPreset_furryFocus,
      UcPresetType.humanFocus => l.ucPreset_humanFocus,
      UcPresetType.none => l.ucPreset_none,
      UcPresetType.lowQuality => l.ucPreset_lowQuality,
      UcPresetType.badAnatomy => l.ucPreset_badAnatomy,
    };
