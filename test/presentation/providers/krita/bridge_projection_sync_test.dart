import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/krita/krita_bridge_models.dart';
import 'package:nai_launcher/core/services/prompt_token_counter_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_writer.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_service.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_token_counter_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/wiring/generation_settings.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'agent_bridge_draft_test.dart'
    show
        EmptyBlocks,
        IdleGeneration,
        MemoryCharacters,
        MemoryDraftSettings,
        OfflineAuth;

Uint8List _solidPng(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(120, 140, 180));
  return Uint8List.fromList(img.encodePng(image));
}

class _IsolatedPathProvider extends PathProviderPlatform {
  _IsolatedPathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async =>
      p.join(root, 'user-data');

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(root, 'documents');

  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'temp');
}

class _StubSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.loaded(
    UserSubscription(
      tier: 0,
      active: false,
      trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 500),
    ),
  );
}

final _refReaderProvider = Provider<Ref>((ref) => ref);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late ProviderContainer container;
  late List<Map<String, dynamic>> sent;
  late KritaBridgeService service;

  setUp(() async {
    originalPathProvider = PathProviderPlatform.instance;
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('bridge_projection_sync_');
    PathProviderPlatform.instance = _IsolatedPathProvider(tempDir.path);
    Hive.init(tempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox<String>(PillWorkspaceStorage.boxName);
    sent = [];

    final repo = MemoryCharacters()
      ..value = const CharacterPromptConfig(
        characters: [
          CharacterPrompt(
            id: 'char-stable-id-1',
            name: 'Heroine',
            nameIsCustom: true,
            prompt: '1girl, red scarf',
            negativePrompt: 'lowres',
          ),
        ],
      );

    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
        characterPromptRepositoryProvider.overrideWithValue(repo),
        promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
        imageGenerationNotifierProvider.overrideWith(IdleGeneration.new),
        authNotifierProvider.overrideWith(OfflineAuth.new),
        subscriptionNotifierProvider.overrideWith(_StubSubscription.new),
        for (final target in PromptTokenCountTarget.values)
          promptTokenUsageProvider(target).overrideWith(
            (ref) async => const PromptTokenUsage(usedTokens: 0, limit: 512),
          ),
      ],
    );
    await container.read(promptBlockLibraryNotifierProvider.future);
    container.read(subscriptionNotifierProvider);

    final ref = container.read(_refReaderProvider);
    service = KritaBridgeService(
      isAgentRequest: () => true,
      readDraft: () => readBridgeDraft(ref),
      backupDraft: (draft) async => backupBridgeDraft(tempDir, draft),
      readBilling: (params) => readBridgeBilling(ref, params),
      readBaseParams: () {
        final params = ref.read(generationRequestParamsProvider);
        final config = ref.read(characterPromptNotifierProvider);
        return params.copyWith(useCoords: !config.globalAiChoice);
      },
      readCharacters: () {
        final config = ref.read(characterPromptNotifierProvider);
        return [
          for (final c in config.characters)
            {
              'id': c.id,
              'name': c.name,
              'name_is_custom': c.nameIsCustom,
              'prompt': c.prompt,
              'uc': c.negativePrompt,
              'enabled': c.enabled,
              if (c.customPosition != null) ...{
                'x': c.customPosition!.column,
                'y': c.customPosition!.row,
              },
            },
        ];
      },
      writeParams: ref.read(bridgeDraftWriterProvider),
      send: sent.add,
      isUiGenerating: () => false,
    );
  });

  tearDown(() async {
    container.dispose();
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    try {
      await tempDir.delete(recursive: true);
    } on PathAccessException {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });

  test(
    'B22: custom character position keeps top-level, draft, and request use_coords aligned without mutating draft',
    () async {
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      paramsNotifier.updatePromptImmediately('draft positive');
      paramsNotifier.updateNegativePromptImmediately('draft negative');
      paramsNotifier.updateSteps(27);
      final mainLane = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      mainLane.syncFromPlainText('draft positive');
      final negLane = container.read(
        pillWorkspaceProvider(PillScopes.negative).notifier,
      );
      negLane.syncFromPlainText('draft negative');

      final settings = container.read(generationSettingsProvider);
      await settings.characterPosition(
        'char-stable-id-1',
        const Offset(0.3, 0.7),
      );
      final paramsBeforeRead = container.read(generationParamsNotifierProvider);
      final charsBeforeRead = container.read(characterPromptNotifierProvider);
      final customPosBefore = charsBeforeRead.characters.single.customPosition;
      expect(customPosBefore, isNotNull);

      await service.handle(const KritaGetParamsMessage(id: 'pos-custom'));
      final customReply = sent.last;
      final customDraft = (customReply['_draft'] as Map)['fields'] as Map;
      expect(customReply['use_coords'], isTrue);
      expect(customDraft['use_coords'], isTrue);
      expect(
        container.read(characterPromptNotifierProvider).globalAiChoice,
        isFalse,
      );
      // Read-only projection must never mutate stored draft or character state.
      expect(
        container.read(generationParamsNotifierProvider),
        paramsBeforeRead,
      );
      expect(
        container.read(characterPromptNotifierProvider).characters,
        charsBeforeRead.characters,
      );

      // Coexistence with B09 writePromptLane: writing plain prompts updates
      // mounted lanes and snapshot without overwriting custom character coords.
      final draftBeforeWrite = readBridgeDraft(
        container.read(_refReaderProvider),
      );
      await service.handle(
        KritaSetParamsMessage(
          id: 'write-prompt-b09',
          payload: {
            '_expected': draftBeforeWrite.fieldVersions,
            'prompt': 'updated positive',
            'negative_prompt': 'updated negative',
          },
        ),
      );
      expect(sent.last['type'], 'params_set');
      expect(
        container.read(pillWorkspaceProvider(PillScopes.main)).projection,
        'updated positive',
      );
      expect(
        container.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        'updated negative',
      );
      expect(
        container.read(bridgeDraftBaseSnapshotProvider).fields['use_coords'],
        isTrue,
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .single
            .customPosition,
        customPosBefore,
      );

      await settings.aiPosition(true);
      await service.handle(const KritaGetParamsMessage(id: 'pos-ai'));
      final aiReply = sent.last;
      final aiDraft = (aiReply['_draft'] as Map)['fields'] as Map;
      expect(aiReply['use_coords'], isFalse);
      expect(aiDraft['use_coords'], isFalse);
      expect(
        container.read(characterPromptNotifierProvider).globalAiChoice,
        isTrue,
      );
      // Toggling AI choice preserves saved custom coordinates for switching back.
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .single
            .customPosition,
        customPosBefore,
      );
    },
  );

  test(
    'B23: bridge width/height syncs workflow target dimensions without mutating source pixel dimensions',
    () async {
      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      workflow.replaceSourceImage(
        _solidPng(832, 1216),
        sourceWidth: 832,
        sourceHeight: 1216,
        autoAdapt: false,
      );
      final before = readBridgeDraft(container.read(_refReaderProvider));

      await service.handle(
        KritaSetParamsMessage(
          id: 'set-size',
          payload: {
            '_expected': before.fieldVersions,
            'width': 1024,
            'height': 1024,
          },
        ),
      );
      expect(sent.last['type'], 'params_set');

      final wfAfterSet = container.read(imageWorkflowControllerProvider);
      expect((wfAfterSet.sourceWidth, wfAfterSet.sourceHeight), (1024, 1024));
      expect((wfAfterSet.baseWidth, wfAfterSet.baseHeight), (1024, 1024));
      expect(
        (wfAfterSet.sourceImageWidth, wfAfterSet.sourceImageHeight),
        (832, 1216),
      );

      workflow.enterInpaintMode();
      final afterInpaint = container.read(generationParamsNotifierProvider);
      expect((afterInpaint.width, afterInpaint.height), (1024, 1024));

      workflow.enterBaseMode(clearMask: true);
      final afterBase = container.read(generationParamsNotifierProvider);
      expect((afterBase.width, afterBase.height), (1024, 1024));

      workflow.enterEnhanceMode();
      workflow.exitEnhanceMode();
      final afterEnhanceExit = container.read(generationParamsNotifierProvider);
      expect((afterEnhanceExit.width, afterEnhanceExit.height), (1024, 1024));

      workflow.enterUpscaleMode();
      workflow.exitUpscaleMode();
      final afterUpscaleExit = container.read(generationParamsNotifierProvider);
      expect((afterUpscaleExit.width, afterUpscaleExit.height), (1024, 1024));

      workflow.clearSourceImage();
      final afterClear = container.read(generationParamsNotifierProvider);
      expect((afterClear.width, afterClear.height), (1024, 1024));
      final wfAfterClear = container.read(imageWorkflowControllerProvider);
      expect(wfAfterClear.sourceWidth, isNull);
      expect(wfAfterClear.sourceHeight, isNull);
      expect(wfAfterClear.baseWidth, isNull);
      expect(wfAfterClear.baseHeight, isNull);
    },
  );

  test(
    'B23: bridge width/height written while in enhance or upscale mode restores new size on exit and clearSourceImage',
    () async {
      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      workflow.replaceSourceImage(
        _solidPng(832, 1216),
        sourceWidth: 832,
        sourceHeight: 1216,
        autoAdapt: false,
      );

      // Inside enhance mode (with non-1.0 scale) bridge writes 1024x1024.
      workflow.enterEnhanceMode();
      final beforeEnhanceWrite = readBridgeDraft(
        container.read(_refReaderProvider),
      );
      await service.handle(
        KritaSetParamsMessage(
          id: 'set-size-enhance',
          payload: {
            '_expected': beforeEnhanceWrite.fieldVersions,
            'width': 1024,
            'height': 1024,
          },
        ),
      );
      expect(sent.last['type'], 'params_set');
      expect(
        (
          container.read(generationParamsNotifierProvider).width,
          container.read(generationParamsNotifierProvider).height,
        ),
        (1024, 1024),
      );
      workflow.exitEnhanceMode();
      expect(
        (
          container.read(generationParamsNotifierProvider).width,
          container.read(generationParamsNotifierProvider).height,
        ),
        (1024, 1024),
      );

      // Inside upscale mode bridge writes 1152x896.
      workflow.enterUpscaleMode();
      final beforeUpscaleWrite = readBridgeDraft(
        container.read(_refReaderProvider),
      );
      await service.handle(
        KritaSetParamsMessage(
          id: 'set-size-upscale',
          payload: {
            '_expected': beforeUpscaleWrite.fieldVersions,
            'width': 1152,
            'height': 896,
          },
        ),
      );
      expect(sent.last['type'], 'params_set');
      workflow.exitUpscaleMode();
      expect(
        (
          container.read(generationParamsNotifierProvider).width,
          container.read(generationParamsNotifierProvider).height,
        ),
        (1152, 896),
      );
      workflow.clearSourceImage();
      expect(
        (
          container.read(generationParamsNotifierProvider).width,
          container.read(generationParamsNotifierProvider).height,
        ),
        (1152, 896),
      );
    },
  );

  test(
    'B23: bridge size edits without source image keep workflow source dimensions null',
    () async {
      final before = readBridgeDraft(container.read(_refReaderProvider));
      await service.handle(
        KritaSetParamsMessage(
          id: 'set-size-txt2img',
          payload: {
            '_expected': before.fieldVersions,
            'width': 768,
            'height': 1152,
          },
        ),
      );
      expect(sent.last['type'], 'params_set');
      final wf = container.read(imageWorkflowControllerProvider);
      expect(wf.sourceWidth, isNull);
      expect(wf.sourceHeight, isNull);
      expect(container.read(generationParamsNotifierProvider).width, 768);
      expect(container.read(generationParamsNotifierProvider).height, 1152);
    },
  );

  test(
    'B24: bridge readback and billing follow generationRequestParamsProvider and preserve character identity',
    () async {
      final ref = container.read(_refReaderProvider);
      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      workflow.replaceSourceImage(_solidPng(832, 1216), autoAdapt: false);
      paramsNotifier.updateStrength(0.4);
      paramsNotifier.updateSteps(28);

      container.read(generationImg2ImgEnabledProvider.notifier).set(true);
      await service.handle(const KritaGetParamsMessage(id: 'wf-on'));
      final replyOn = sent.last;
      final reqOn = container.read(generationRequestParamsProvider);
      final billingOn = readBridgeBilling(ref, reqOn.copyWith(nSamples: 1));
      expect(replyOn['img2img'], isTrue);
      expect(
        replyOn['billing']['estimated_anlas'],
        billingOn['estimated_anlas'],
      );

      container.read(generationImg2ImgEnabledProvider.notifier).set(false);
      await service.handle(const KritaGetParamsMessage(id: 'wf-off'));
      final replyOff = sent.last;
      final reqOff = container.read(generationRequestParamsProvider);
      final billingOff = readBridgeBilling(ref, reqOff.copyWith(nSamples: 1));
      expect(replyOff['img2img'], isFalse);
      expect(
        replyOff['billing']['estimated_anlas'],
        billingOff['estimated_anlas'],
      );
      expect(
        replyOff['billing']['estimated_anlas'],
        isNot(replyOn['billing']['estimated_anlas']),
      );

      final topChars = (replyOff['characters'] as List)
          .cast<Map<String, dynamic>>();
      expect(topChars.single['id'], 'char-stable-id-1');
      expect(topChars.single['name_is_custom'], isTrue);
      final draftVersions =
          ((replyOff['_draft'] as Map)['field_versions'] as Map);

      await service.handle(
        KritaSetParamsMessage(
          id: 'roundtrip-chars',
          payload: {'_expected': draftVersions, 'characters': topChars},
        ),
      );
      expect(sent.last['type'], 'params_set');
      final roundTripped = container
          .read(characterPromptNotifierProvider)
          .characters
          .single;
      expect(roundTripped.id, 'char-stable-id-1');
      expect(roundTripped.nameIsCustom, isTrue);
    },
  );
}
