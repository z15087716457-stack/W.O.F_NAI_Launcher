import 'package:nai_launcher/presentation/providers/prompt_translation_mode_provider.dart';
import 'dart:async';
import 'dart:io';
import 'package:nai_launcher/presentation/providers/layout_state_provider.dart';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart'
    show ImageParams;
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/core/services/prompt_token_counter_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/l10n/app_localizations_zh.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/image_action_providers.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/preview_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/quality_preset_provider.dart';
import 'package:nai_launcher/presentation/providers/uc_preset_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_token_counter_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/wiring/generation_data_wiring.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart'
    show generationNegativeTabProvider;
import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings, EmptyBlocks, OfflineAuth;

class _ImageApi extends Mock implements NAIImageGenerationApiService {}

class DataGeneration extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
  void publish(ImageGenerationState value) => state = value;
}

class DataSubscription extends SubscriptionNotifier {
  void publish(SubscriptionState value) => state = value;

  @override
  SubscriptionState build() => const SubscriptionState.loaded(
    UserSubscription(
      tier: 3,
      active: true,
      trainingStepsLeft: TrainingStepsInfo(
        fixedTrainingStepsLeft: 70,
        purchasedTrainingSteps: 20,
      ),
      usage: OpusUsage(percent: 27.5),
    ),
  );
}

class DataShortcuts extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}

class DataRecents extends ReferencePanelNotifier {
  @override
  ReferencePanelState build() => const ReferencePanelState();
}

class _DraftStorage extends PillWorkspaceStorage {
  int reads = 0;
  @override
  PillDocument? tryLoadSync(String scope) {
    reads++;
    return super.tryLoadSync(scope);
  }
}

class _Blocks extends EmptyBlocks {
  void publish(PromptBlock block) =>
      state = AsyncData(PromptBlockLibraryState(blocks: [block], folders: []));
}

final _variationQuotes = StateProvider<Map<String, int?>>((ref) => {});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(const ImageParams()));
  late _ImageApi api;
  late Directory directory;
  late ProviderContainer container;
  final l = AppLocalizationsZh();
  final provider = generationViewDataProvider(l);
  late ProviderSubscription<GenViewData> subscription;
  late Completer<NaiImageMetadata?> pendingMetadata;
  late _DraftStorage draftStorage;
  setUp(() async {
    draftStorage = _DraftStorage();
    pendingMetadata = Completer<NaiImageMetadata?>();
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('generation-data-');
    Hive.init(directory.path);
    await Hive.openBox(StorageKeys.settingsBox);
    api = _ImageApi();
    container = ProviderContainer(
      overrides: [
        naiImageGenerationApiServiceProvider.overrideWithValue(api),
        localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
        pillWorkspaceStorageProvider.overrideWithValue(draftStorage),
        characterPromptRepositoryProvider.overrideWithValue(MemoryCharacters()),
        promptBlockLibraryNotifierProvider.overrideWith(_Blocks.new),
        authNotifierProvider.overrideWith(OfflineAuth.new),
        imageGenerationNotifierProvider.overrideWith(DataGeneration.new),
        subscriptionNotifierProvider.overrideWith(DataSubscription.new),
        shortcutConfigNotifierProvider.overrideWith(DataShortcuts.new),
        referencePanelNotifierProvider.overrideWith(DataRecents.new),
        localUpscaleModelsProvider.overrideWith((ref) async => []),
        generationFavoriteImagesProvider.overrideWith((ref) async => {}),
        generationTranslationRouteLabelProvider.overrideWithValue(
          'Local · test-model',
        ),
        promptTokenUsageProvider.overrideWith(
          (ref, target) async =>
              const PromptTokenUsage(usedTokens: 12, limit: 1471),
        ),
        characterPromptTokenUsageProvider.overrideWith(
          (ref, target) async =>
              const PromptTokenUsage(usedTokens: 5, limit: 1471),
        ),
        generationClockProvider.overrideWithValue(
          () => DateTime(2026, 10, 12, 12),
        ),
        estimatedCostProvider.overrideWithValue(12),
        imageVariationCostProvider.overrideWith(
          (ref, image) => ref.watch(_variationQuotes)[image.id],
        ),
        generatedImageMetadataProvider.overrideWith(
          (ref, image) => image.id == 'quote-loading'
              ? pendingMetadata.future
              : image.metadata,
        ),
      ],
    );
    await container.read(promptBlockLibraryNotifierProvider.future);
    container
        .read(generationParamsNotifierProvider.notifier)
        .updatePromptImmediately('user prompt');
    subscription = container.listen(provider, (_, _) {});
  });
  tearDown(() async {
    subscription.close();
    container.dispose();
    await Hive.close();
    await directory.delete(recursive: true);
  });
  test(
    'progress reuses the UI draft, while real input changes refresh it',
    () async {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.setSourceImage(Uint8List(1024 * 1024));
      params.setMaskImage(Uint8List(1024 * 1024));
      final generation =
          container.read(imageGenerationNotifierProvider.notifier)
              as DataGeneration;
      const state = ImageGenerationState(
        status: GenerationStatus.generating,
        generationRunId: 900,
        totalImages: 1,
        currentImage: 1,
        batchWidth: 832,
        batchHeight: 1216,
      );
      generation.publish(state);
      container.read(provider);
      await container.pump();
      container.read(provider);
      final reads = draftStorage.reads;
      final version = container.read(bridgeDraftVersionProvider);
      final original = container.read(generationParamsNotifierProvider);
      for (var i = 1; i <= 20; i++) {
        generation.publish(state.copyWith(progress: i / 20));
        expect(
          container.read(provider).prompt.positivePreview.first.text,
          contains('user prompt'),
        );
      }
      expect(draftStorage.reads, reads);
      expect(container.read(bridgeDraftVersionProvider), version);
      expect(
        identical(container.read(generationParamsNotifierProvider), original),
        isTrue,
      );

      params.updatePromptImmediately('edited after progress');
      expect(
        container.read(provider).prompt.positivePreview.first.text,
        contains('edited after progress'),
      );
      expect(draftStorage.reads, greaterThan(reads));
      expect(container.read(bridgeDraftVersionProvider), isNot(version));
    },
  );

  test('cached UI follows late-opened lanes, translation edits and undo', () {
    expect(
      container.exists(pillWorkspaceProvider(PillScopes.negative)),
      isFalse,
    );
    expect(
      container.read(provider).prompt.positivePreview.first.text,
      contains('user prompt'),
    );
    final main = container.read(
      pillWorkspaceProvider(PillScopes.main).notifier,
    );
    main.replaceWithPlainText('live main');
    expect(
      container.read(provider).prompt.positivePreview.first.text,
      contains('live main'),
    );
    main.insertTranslationAt(
      offset: 0,
      source: 'translated source, ',
      zh: '译文',
    );
    final view = container.read(provider);
    expect(view.prompt.translate.mode, PromptTranslationMode.blocks);
    expect(view.prompt.translate.route, 'Local · test-model');
    expect(
      view.prompt.positivePreview.first.text,
      contains('translated source'),
    );
    final document = container
        .read(pillWorkspaceProvider(PillScopes.main))
        .document;
    final marker = document.instances.keys.single;
    main.updateTranslation(
      marker,
      document.instances[marker]!.translation!.copyWith(source: 'revised, '),
    );
    expect(
      container.read(provider).prompt.positivePreview.first.text,
      contains('revised'),
    );
    main.undo();
    expect(
      container.read(provider).prompt.positivePreview.first.text,
      contains('translated source'),
    );
    main.redo();
    expect(
      container.read(provider).prompt.positivePreview.first.text,
      contains('revised'),
    );

    final characters = container.read(characterPromptNotifierProvider.notifier);
    final role = container
        .read(characterPromptNotifierProvider)
        .characters
        .single;
    characters.updateCharacter(role.copyWith(enabled: true));
    final lane = container.read(
      pillWorkspaceProvider(PillScopes.charPos(role.id)).notifier,
    );
    lane.replaceWithPlainText('live character');
    expect(
      container.read(provider).prompt.positivePreview.map((s) => s.text),
      contains(contains('live character')),
    );
    final negative = container.read(
      pillWorkspaceProvider(PillScopes.negative).notifier,
    );
    negative.replaceWithPlainText('live negative');
    expect(
      container.read(provider).prompt.negativePreview.first.text,
      contains('live negative'),
    );
  });

  test(
    'UI draft cache invalidates for model, presets, image import and pause',
    () {
      final params = container.read(generationParamsNotifierProvider.notifier);
      void changed(void Function() edit) {
        container.read(provider);
        final before = container.read(bridgeDraftVersionProvider);
        final reads = draftStorage.reads;
        edit();
        container.read(provider);
        expect(container.read(bridgeDraftVersionProvider), isNot(before));
        expect(draftStorage.reads, greaterThan(reads));
      }

      changed(() => params.updateModel(ImageModels.animeDiffusionV5Full));
      changed(
        () => container.read(qualityPresetNotifierProvider.notifier).setNone(),
      );
      changed(
        () => container
            .read(ucPresetNotifierProvider.notifier)
            .setPresetType(UcPresetType.none),
      );
      changed(() => params.setSourceImage(Uint8List.fromList([1, 2, 3])));
      changed(() => params.setMaskImage(Uint8List.fromList([4, 5, 6])));
      changed(
        () => container.read(generationImg2ImgEnabledProvider.notifier).state =
            false,
      );
      changed(
        () => container.read(generationImg2ImgEnabledProvider.notifier).state =
            true,
      );
    },
  );
  test('preset hint follows model, direction, active tab and effective UC', () {
    final params = container.read(generationParamsNotifierProvider.notifier);
    final quality = container.read(qualityPresetNotifierProvider.notifier);
    final uc = container.read(ucPresetNotifierProvider.notifier);
    GenPromptData prompt() => container.read(provider).prompt;
    params.updateModel(ImageModels.animeDiffusionV5Full, persist: false);
    quality.setNaiLight();
    expect(
      prompt().presetHint,
      GenPreviewSection(
        label: l.qualityTags_addToEnd,
        text: QualityTags.v5Light,
      ),
    );
    params.updateModel(ImageModels.furryDiffusion, persist: false);
    expect(prompt().qualityPreset, 'standard');
    expect(
      prompt().presetHint,
      GenPreviewSection(
        label: l.qualityTags_addToStart,
        text: 'masterpiece, best quality',
      ),
    );
    quality.setNone();
    expect(prompt().presetHint, isNull);
    params.updateModel(ImageModels.animeDiffusionV45Full, persist: false);
    container.read(generationNegativeTabProvider.notifier).state = true;
    uc.setPresetType(UcPresetType.light);
    expect(
      prompt().presetHint,
      GenPreviewSection(
        label: l.ucPreset_addToNegative,
        text: UcPresets.v45FullPresets[UcPresetType.light]!,
      ),
    );
    uc.setPresetType(UcPresetType.none);
    expect(prompt().presetHint, isNull);
    final block = PromptBlock(
      id: 'custom-uc',
      title: 'Custom',
      content: 'nsfw, lowres',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final blocks =
        container.read(promptBlockLibraryNotifierProvider.notifier) as _Blocks;
    blocks.publish(block);
    uc.setCustomEntry(block.id);
    expect(prompt().presetHint?.text, 'nsfw, lowres');
    params.updatePromptImmediately('nsfw, blue sky');
    expect(prompt().presetHint?.text, 'lowres');
    blocks.publish(block.copyWith(content: ''));
    expect(prompt().presetHint, isNull);
  });

  test('cached UI follows edits to a referenced library block', () {
    final block = PromptBlock(
      id: 'quality',
      title: 'Quality',
      content: 'first custom quality',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final library =
        container.read(promptBlockLibraryNotifierProvider.notifier) as _Blocks;
    library.publish(block);
    container
        .read(qualityPresetNotifierProvider.notifier)
        .setCustomEntry(block.id);
    expect(
      container.read(provider).prompt.positivePreview.map((s) => s.text),
      contains(contains('first custom quality')),
    );
    expect(
      container.read(provider).prompt.presetHint?.text,
      'first custom quality',
    );
    library.publish(block.copyWith(content: 'revised custom quality'));
    expect(
      container.read(provider).prompt.presetHint?.text,
      'revised custom quality',
    );
    expect(
      container.read(provider).prompt.positivePreview.map((s) => s.text),
      contains(contains('revised custom quality')),
    );
    expect(
      container.read(provider).prompt.positivePreview.map((s) => s.text),
      isNot(contains(contains('first custom quality'))),
    );
  });

  test(
    'save failures stay distinct from network retry and track remaining images',
    () {
      final notifier =
          container.read(imageGenerationNotifierProvider.notifier)
              as DataGeneration;
      final images = [
        for (final id in ['saved', 'a', 'b'])
          GeneratedImage(id: id, bytes: Uint8List(0), width: 16, height: 16),
      ];
      notifier.publish(
        ImageGenerationState(
          status: GenerationStatus.completed,
          history: images,
          failedSaveIds: const {'a', 'b'},
        ),
      );
      final notice = container.read(provider).canvas.error!;
      expect(notice.saveIds, ['a', 'b']);
      expect(notice.retry, isFalse);
      expect(notice.hint, l.creatorSaveFailed);
      notifier.updateImageFilePath('b', 'b.png');
      expect(container.read(provider).canvas.error!.saveIds, ['a']);
      notifier.removeImages({'a'});
      expect(container.read(provider).canvas.error, isNull);
    },
  );

  test('generation error card exposes HTTP status and server reason', () {
    const detail =
        'API_ERROR_400|image field references unknown form part "missing"';
    (container.read(imageGenerationNotifierProvider.notifier) as DataGeneration)
        .publish(
          const ImageGenerationState(
            status: GenerationStatus.error,
            errorMessage: detail,
          ),
        );
    final error = container.read(provider).canvas.error!;
    expect(error.title, contains('400'));
    expect(error.hint, contains('image field references unknown form part'));
    expect(error.detail, detail);
  });
  test(
    'generation error card bounds an echoed image while keeping copy details',
    () {
      final detail =
          'API_ERROR_400|image field references unknown form part "${List.filled(600000, 'AAAA').join()}"';
      (container.read(imageGenerationNotifierProvider.notifier)
              as DataGeneration)
          .publish(
            ImageGenerationState(
              status: GenerationStatus.error,
              errorMessage: detail,
            ),
          );
      final error = container.read(provider).canvas.error!;
      expect(error.title, contains('400'));
      expect(
        error.hint,
        startsWith('image field references unknown form part'),
      );
      expect(error.hint!.length, lessThan(300));
      expect(error.hint, isNot(contains('AAAA')));
      expect(error.detail, detail);
    },
  );
  test('resource pin is projected into the prompt tools contract', () async {
    expect(container.read(provider).prompt.tools.resourceWindowsPinned, false);
    await container
        .read(layoutStateNotifierProvider.notifier)
        .setResourceWindowsPinned(true);
    expect(container.read(provider).prompt.tools.resourceWindowsPinned, true);
  });
  test('中转费用标为官网预估，余额缺失和真实零余额分别显示', () {
    final endpoint = container.read(naiApiEndpointServiceProvider);
    final notifier =
        container.read(subscriptionNotifierProvider.notifier)
            as DataSubscription;
    notifier.publish(
      const SubscriptionState.loaded(
        UserSubscription(trainingStepsLeft: TrainingStepsInfo()),
      ),
    );
    final official = container.read(provider);
    expect(official.quota.anlas, 0);
    expect(official.generate.insufficient, isTrue);
    expect(official.generate.officialEstimate, isFalse);

    endpoint.setCurrent(
      NaiApiEndpointConfig.fromInput(mainBaseUrl: 'https://relay.example/v1'),
    );
    notifier.publish(const SubscriptionState.loaded(UserSubscription()));
    final unknown = container.read(provider);
    expect(unknown.quota.anlas, isNull);
    expect(unknown.generate.officialEstimate, isTrue);
    expect(unknown.generate.insufficient, isFalse);

    notifier.publish(
      const SubscriptionState.loaded(
        UserSubscription(trainingStepsLeft: TrainingStepsInfo()),
      ),
    );
    final zero = container.read(provider);
    expect(zero.quota.anlas, 0);
    expect(zero.generate.insufficient, isFalse);
    expect(zero.generate.cost, 12);
  });

  test(
    'size arcs follow effective model, billing options and Opus status without writing the draft',
    () {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateModel(ImageModels.animeDiffusionV5Full);
      params.updateSteps(28);
      params.updateSize(1216, 832);
      GenSizePricing pricing() => container.read(provider).image.pricing!;
      final initial = pricing();
      expect(initial.quote(1216, 832, 1), 0);
      expect(initial.quote(2688, 1152, 1), 90);
      expect(initial.quote(2688, 1152, 2), isNegative);
      expect(initial.quote(4096, 1024, 1), isNegative);
      expect(initial.quote(1024, 1024, 2), 30);
      expect(container.read(generationParamsNotifierProvider).width, 1216);
      params.updateSize(2688, 1152);
      expect(identical(pricing(), initial), isTrue);
      params.updateSteps(30);
      expect(pricing().quote(1216, 832, 1), isPositive);
      params.updateModel(ImageModels.animeDiffusionV5FullMedium);
      expect(pricing().steps, 14);
      expect(pricing().quote(1216, 832, 1), 0);
      (container.read(subscriptionNotifierProvider.notifier)
              as DataSubscription)
          .publish(
            const SubscriptionState.loaded(
              UserSubscription(
                tier: 3,
                active: true,
                usage: OpusUsage(isNegative: true),
              ),
            ),
          );
      expect(pricing().opus, isFalse);
      expect(pricing().quote(1216, 832, 1), isPositive);
      params.updateModel(ImageModels.animeDiffusionV45Full);
      params.updateSteps(28);
      expect(pricing().quote(1216, 832, 1), 0);
    },
  );

  test(
    'Max enhancement constrains both the picker and the generate button',
    () {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateModel(ImageModels.animeDiffusionV5Full);
      params.updateSize(1024, 1024);
      container.read(imagesPerRequestProvider.notifier).set(4);
      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      workflow.openTemporaryTool(
        img.encodePng(img.Image(width: 1024, height: 1024)),
        ImageWorkflowMode.enhance,
      );
      workflow.setEnhanceMaxUpscale(true);
      final max = container.read(provider);
      expect(max.image.pricing, isNull);
      expect(max.image.count, 1);
      expect(max.image.maxCount, 1);
      expect(max.generate.total, 1);
      workflow.setEnhanceMaxUpscale(false);
      final normal = container.read(provider);
      expect(normal.image.count, 4);
      expect(normal.image.maxCount, 4);
      expect(normal.generate.total, 4);
    },
  );

  test(
    'local display is on by default and switches without touching document versions',
    () async {
      final version = container.read(bridgeDraftVersionProvider);
      final mode = container.read(promptTranslationModeProvider.notifier);
      final display = container.read(
        promptLocalReadingsEnabledProvider.notifier,
      );
      expect(container.read(provider).prompt.translate.showing, isTrue);
      await display.setEnabled(false);
      expect(container.read(provider).prompt.translate.showing, isFalse);
      await mode.select(PromptTranslationMode.blocks);
      expect(
        container.read(provider).prompt.translate.route,
        'Local · test-model',
      );
      await mode.select(PromptTranslationMode.inline);
      expect(container.read(provider).prompt.translate.showing, isFalse);
      expect(container.read(provider).prompt.translate.route, isNull);
      await display.setEnabled(true);
      expect(container.read(provider).prompt.translate.showing, isTrue);
      expect(container.read(bridgeDraftVersionProvider), version);
    },
  );

  test('整页绑定真实 provider 值而非假数据默认值', () {
    final params = container.read(generationParamsNotifierProvider.notifier);
    params.updateModel(ImageModels.animeDiffusionV5Full);
    params.updateNSamples(7);
    container.read(imagesPerRequestProvider.notifier).set(3);
    final data = container.read(provider);
    expect(data.model, ImageModels.animeDiffusionV5Full);
    expect(data.quota.anlas, 90);
    expect(data.quota.subscriptionAnlas, 70);
    expect(data.quota.purchasedAnlas, 20);
    expect(data.quota.battery?.active, 27.5);
    expect(data.quota.batteryApplies, isTrue);
    expect(data.quota.showsBattery, isTrue);
    expect(data.image.count, 3);
    // A saved repeat value from an older version must not start extra rounds.
    expect(data.image.repeat, 1);
    expect(data.generate.total, 3);
    expect(data.generate.cost, 12);
    expect(data.characters!.max, 32);
    expect(data.characters!.freeform, isTrue);
    expect(data.prompt.transparent, isFalse);
    expect(data.refs.vibes, isNull);
    expect(data.refs.precise, isNotNull);
    expect(data.refs.precise!.supportsOutfit, isTrue);
    expect(data.refs.precise!.showFidelity, isFalse);
    expect(data.refs.precise!.strengthMax, 5.0);
    expect(data.turboBlockedByPrecise, isFalse);
    expect(data.prompt.translate.mode, PromptTranslationMode.inline);
    expect(data.prompt.translate.showing, isTrue);
    expect(data.prompt.translate.route, isNull);

    final account = container.read(subscriptionNotifierProvider).subscription!;
    for (final (usage, expected) in <(OpusUsage?, double?)>[
      (const OpusUsage(percent: 141), 141),
      (const OpusUsage(percent: 275.5), 275.5),
      (const OpusUsage(percent: 12345), 12345),
      (const OpusUsage(percent: 0), 0),
      (const OpusUsage(percent: 141, isNegative: true), 0),
      (const OpusUsage(percent: -4), 0),
      (const OpusUsage(percent: 2, purchasedPercent: 200), 2),
      (const OpusUsage(purchasedPercent: 200.5), 200.5),
      (const OpusUsage(purchasedPercent: .25), .25),
      (const OpusUsage(purchasedPercent: 100, isNegative: true), 0),
      (null, null),
    ]) {
      (container.read(subscriptionNotifierProvider.notifier)
              as DataSubscription)
          .publish(SubscriptionState.loaded(account.copyWith(usage: usage)));
      final quota = container.read(provider).quota;
      expect(quota.battery?.active, expected, reason: '$usage');
      expect(
        quota.battery?.usingReserve ?? false,
        usage?.isUsingReserve ?? false,
      );
      expect(quota.battery?.exhausted ?? false, usage?.isNegative ?? false);
      expect(quota.anlas, 90);
      if (usage != null) {
        expect(usage.displayPercent, expected!.clamp(0, 100));
      }
    }
  });
  test(
    'Turbo projects its real identity and fixed controls under the Full family entry',
    () {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateModel(ImageModels.animeDiffusionV5FullMedium);
      params.updateSteps(37);
      final view = container.read(provider);
      expect(view.model, ImageModels.animeDiffusionV5FullMedium);
      expect(view.currentModel.id, ImageModels.animeDiffusionV5Full);
      expect(view.turbo, isTrue);
      expect(
        view.models.where((m) => m.id == ImageModels.animeDiffusionV5Full),
        hasLength(1),
      );
      expect(view.models.any((m) => ImageModels.isTurboModel(m.id)), isFalse);
      expect(view.params.steps, 14);
      expect(view.params.fixedSampling, isTrue);
      expect(view.params.cfgRescaleSupported, isFalse);
      expect(view.prompt.negativeSupported, isFalse);
      expect(view.prompt.negative, isFalse);
      expect(container.read(generationParamsNotifierProvider).steps, 37);
    },
  );
  test('only V5 projects the Turbo capsule and compact mode labels', () {
    final params = container.read(generationParamsNotifierProvider.notifier);
    for (final (model, visible, turbo) in <(String, bool, bool?)>[
      (ImageModels.animeDiffusionV5Full, true, false),
      (ImageModels.animeDiffusionV5FullMedium, true, true),
      (ImageModels.animeDiffusionV5Curated, true, null),
      (ImageModels.animeDiffusionV45Full, false, null),
      (ImageModels.animeDiffusionV45Curated, false, null),
      (ImageModels.animeDiffusionV4Full, false, null),
      (ImageModels.animeDiffusionV4Curated, false, null),
      (ImageModels.animeDiffusionV3, false, null),
    ]) {
      params.updateModel(model);
      final view = container.read(provider);
      expect(view.turboVisible, visible, reason: model);
      expect(view.turbo, turbo, reason: model);
    }
  });
  test('V4.5 有参考、网格与六角色，V3 隐藏角色且 Opus 格不误显示', () {
    final params = container.read(generationParamsNotifierProvider.notifier);
    params.updateModel(ImageModels.animeDiffusionV45Full);
    var data = container.read(provider);
    expect(data.characters!.max, 6);
    expect(data.characters!.freeform, isFalse);
    expect(data.refs.vibes, isNotNull);
    expect(data.refs.precise, isNotNull);
    expect(data.prompt.transparent, isNull);
    expect(data.quota.batteryApplies, isFalse);
    expect(data.quota.showsBattery, isFalse);
    params.updateModel(ImageModels.animeDiffusionV3);
    data = container.read(provider);
    expect(data.characters, isNull);
    expect(data.refs.precise, isNull);
    expect(data.params.smea, isNotNull);
  });
  test('读整页与最终提示词预览不初始化未打开负面 lane', () {
    expect(
      container.exists(pillWorkspaceProvider(PillScopes.negative)),
      isFalse,
    );
    final data = container.read(provider);
    expect(data.prompt.positivePreview.first.text, contains('user prompt'));
    expect(data.prompt.negativePreview, isNotEmpty);
    expect(
      container.exists(pillWorkspaceProvider(PillScopes.negative)),
      isFalse,
    );
  });
  test('焦点组切换保持历史图，历史计数和来源不拿当前请求覆盖', () {
    final image = GeneratedImage(
      id: 'history',
      bytes: Uint8List.fromList([1]),
      width: 64,
      height: 128,
      generationRunId: 3,
    );
    (container.read(imageGenerationNotifierProvider.notifier) as DataGeneration)
        .publish(
          ImageGenerationState(
            status: GenerationStatus.generating,
            generationRunId: 4,
            totalImages: 2,
            currentImage: 1,
            history: [image],
            batchWidth: 512,
            batchHeight: 512,
          ),
        );
    container
        .read(generationCanvasGroupSelectionProvider.notifier)
        .selectGroup('run:3');
    final data = container.read(provider);
    expect(data.canvas.focus!.id, 'run:3');
    expect(data.canvas.info!.tileId, 'history');
    expect(data.canvas.info!.width, 64);
    expect(data.canvas.locked, isTrue);
    expect(data.generate.state, GenRunState.generating);
    expect(data.generate.total, 2);
    expect(data.history.batches.first.pending, 2);
  });
  test('save-in-progress keeps the button blocked until indexing finishes', () {
    final generation =
        container.read(imageGenerationNotifierProvider.notifier)
            as DataGeneration;
    generation.publish(
      const ImageGenerationState(
        status: GenerationStatus.completed,
        isSaving: true,
      ),
    );
    final saving = container.read(provider).generate;
    expect(saving.state, GenRunState.blocked);
    expect(saving.label, l.mp_saving);
    expect(saving.blocked, l.mp_saving);
  });

  test(
    'focused seed follows selected PNG, overrides request fallback, ignores late response',
    () async {
      container.read(generationParamsNotifierProvider.notifier).randomizeSeed();
      final generation =
          container.read(imageGenerationNotifierProvider.notifier)
              as DataGeneration;
      void focus(String id, int run, int? fallback) {
        final image = GeneratedImage(
          id: id,
          bytes: Uint8List(0),
          width: 512,
          height: 768,
          generationRunId: run,
          seed: fallback,
        );
        generation.publish(
          ImageGenerationState(history: [image], displayImages: [image]),
        );
        container
            .read(generationCanvasGroupSelectionProvider.notifier)
            .selectGroup('run:$run');
      }

      focus('raw', 1, 123);
      expect(container.read(provider).canvas.info!.seed, 123);
      focus('quote-loading', 2, 99);
      final image = container.read(generationFocusedImageProvider)!;
      expect(image.id, 'quote-loading');
      final ready = container.read(
        generatedImageMetadataProvider(image).future,
      );
      pendingMetadata.complete(const NaiImageMetadata(seed: 2112));
      expect((await ready)?.seed, 2112);
      await container.pump();
      expect(container.read(provider).params.seed, 2112);
      expect(container.read(provider).canvas.info!.seed, 2112);
      focus('next', 3, 321);
      await container.pump();
      expect(container.read(provider).params.seed, 321);
      expect(container.read(provider).canvas.info!.seed, 321);
    },
  );

  test('变体报价跟随当前图片和异步报价更新，0 保留，草稿不变', () async {
    final before = container.read(generationParamsNotifierProvider);
    GeneratedImage source(String id, int run) => GeneratedImage(
      id: id,
      bytes: Uint8List(0),
      width: 832,
      height: 1216,
      generationRunId: run,
    );
    void focus(GeneratedImage image) {
      (container.read(imageGenerationNotifierProvider.notifier)
              as DataGeneration)
          .publish(
            ImageGenerationState(history: [image], displayImages: [image]),
          );
      container
          .read(generationCanvasGroupSelectionProvider.notifier)
          .selectGroup('run:${image.generationRunId}');
    }

    container.read(_variationQuotes.notifier).state = {
      'quote-a': 0,
      'quote-b': 12,
    };
    focus(source('quote-a', 30));
    expect(container.read(provider).canvas.info!.variationsCost, 0);
    expect(
      container.read(provider).canvas.info!.variationsCostLoading,
      isFalse,
    );
    container.read(_variationQuotes.notifier).state = {
      'quote-a': 9,
      'quote-b': 12,
    };
    await container.pump();
    expect(container.read(provider).canvas.info!.variationsCost, 9);
    focus(source('quote-b', 31));
    expect(container.read(provider).canvas.info!.tileId, 'quote-b');
    expect(container.read(provider).canvas.info!.variationsCost, 12);
    container.read(_variationQuotes.notifier).state = {};
    await container.pump();
    expect(container.read(provider).canvas.info!.variationsCost, isNull);
    expect(container.read(generationParamsNotifierProvider), before);
  });

  test('报价加载与解析结束但无参数分开，换图不沿用旧价', () async {
    final image = GeneratedImage(
      id: 'quote-loading',
      bytes: Uint8List(0),
      width: 1024,
      height: 1024,
      generationRunId: 32,
    );
    (container.read(imageGenerationNotifierProvider.notifier) as DataGeneration)
        .publish(
          ImageGenerationState(history: [image], displayImages: [image]),
        );
    container
        .read(generationCanvasGroupSelectionProvider.notifier)
        .selectGroup('run:32');
    expect(container.read(provider).canvas.info!.variationsCost, isNull);
    expect(container.read(provider).canvas.info!.variationsCostLoading, isTrue);
    pendingMetadata.complete(null);
    await container.read(generatedImageMetadataProvider(image).future);
    await container.pump();
    expect(container.read(provider).canvas.info!.variationsCost, isNull);
    expect(
      container.read(provider).canvas.info!.variationsCostLoading,
      isFalse,
    );
  });
  test('图生图停用不隐去草稿图和蒙版；数据开关与请求一致', () {
    final params = container.read(generationParamsNotifierProvider.notifier);
    params.setSourceImage(Uint8List.fromList([1]));
    params.setMaskImage(Uint8List.fromList([2]));
    container.read(generationImg2ImgEnabledProvider.notifier).set(false);
    final data = container.read(provider);
    expect(data.refs.img2img.hasImage, isTrue);
    expect(data.refs.img2img.enabled, isFalse);
    expect(data.refs.img2img.mask, GenMask.ready);
    expect(container.read(generationRequestParamsProvider).sourceImage, isNull);
  });
  test('图生图启用状态属于草稿确认世代，改回旧值也不能恢复旧确认', () {
    final before = container.read(bridgeDraftVersionProvider);
    final flag = container.read(generationImg2ImgEnabledProvider.notifier);
    flag.set(false);
    final disabled = container.read(bridgeDraftVersionProvider);
    flag.set(true);
    expect(disabled, isNot(before));
    expect(container.read(bridgeDraftVersionProvider), isNot(before));
  });
  test('四张图共用固定种子，交错预览与乱序成图按位置累计进度', () async {
    await Hive.openBox(StorageKeys.historyBox);
    await Hive.openBox(StorageKeys.statisticsCacheBox);
    await container
        .read(notificationSettingsNotifierProvider.notifier)
        .setSoundEnabled(false);
    await container
        .read(imageSaveSettingsNotifierProvider.notifier)
        .setAutoSave(false);
    final stream = StreamController<ImageStreamChunk>();
    addTearDown(() async {
      if (!stream.isClosed) await stream.close();
    });
    final started = Completer<ImageParams>();
    when(() => api.generateImageStream(any())).thenAnswer((call) {
      started.complete(call.positionalArguments.single as ImageParams);
      return stream.stream;
    });
    container.read(generationParamsNotifierProvider.notifier)
      ..updateSize(832, 1216)
      ..updateSeed(12345);
    container.read(imagesPerRequestProvider.notifier).set(4);
    expect(container.read(provider).params.seedPinned, isTrue);
    final run = container
        .read(imageGenerationNotifierProvider.notifier)
        .generate(container.read(generationRequestParamsProvider));
    final request = await started.future.timeout(const Duration(seconds: 3));
    expect(request.seed, 12345);
    expect(request.nSamples, 4);
    final bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 32, height: 48)),
    );
    Future<void> emit(ImageStreamChunk chunk, int done, double fraction) async {
      stream.add(chunk);
      await Future<void>.delayed(Duration.zero);
      final bar = container.read(provider).generate;
      expect(bar.total, 4);
      expect(bar.done, done);
      expect(bar.progress, closeTo(fraction, 1e-6));
    }

    await emit(
      ImageStreamChunk.progress(
        progress: .5,
        sampleIndex: 2,
        previewImage: bytes,
      ),
      0,
      .125,
    );
    await emit(
      ImageStreamChunk.progress(
        progress: .5,
        sampleIndex: 0,
        previewImage: bytes,
      ),
      0,
      .25,
    );
    await emit(ImageStreamChunk.complete(bytes, sampleIndex: 2), 1, .375);
    await emit(ImageStreamChunk.complete(bytes, sampleIndex: 0), 2, .5);
    await emit(ImageStreamChunk.complete(bytes, sampleIndex: 3), 3, .75);
    await emit(ImageStreamChunk.complete(bytes, sampleIndex: 1), 4, 1);
    await stream.close();
    await run;
    verify(() => api.generateImageStream(any())).called(1);
  });

  test('流式进度与预览更新只重算生成条与画布焦点，复用提示词/参数/预设/历史实例', () {
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final gen =
        container.read(imageGenerationNotifierProvider.notifier)
            as DataGeneration;
    final initial = ImageGenerationState(
      generationRunId: 50,
      status: GenerationStatus.generating,
      currentImage: 1,
      totalImages: 2,
      progress: 0.1,
      batchWidth: 832,
      batchHeight: 1216,
      streamPreview: Uint8List.fromList([1, 2, 3]),
    );
    gen.publish(initial);
    final first = container.read(provider);
    gen.publish(
      initial.copyWith(
        progress: 0.7,
        streamPreview: Uint8List.fromList([4, 5, 6]),
      ),
    );
    final next = container.read(provider);
    expect(next.generate.progress, closeTo(0.7, 1e-6));
    expect(next.canvas.focus, isNotNull);
    expect(identical(next.models, first.models), isTrue);
    expect(identical(next.quota, first.quota), isTrue);
    expect(identical(next.prompt, first.prompt), isTrue);
    expect(identical(next.characters, first.characters), isTrue);
    expect(identical(next.refs, first.refs), isTrue);
    expect(identical(next.image, first.image), isTrue);
    expect(identical(next.params, first.params), isTrue);
    expect(identical(next.canvas.upscale, first.canvas.upscale), isTrue);
    expect(identical(next.history, first.history), isTrue);
  });
}
