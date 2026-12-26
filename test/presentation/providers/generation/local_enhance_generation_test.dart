import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/services/desktop_app_shutdown_service.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart'
    as ui_char;
import 'package:nai_launcher/data/models/image/image_operation.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/upscale/local_upscale_models.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/services/image_metadata_service.dart';
import 'package:nai_launcher/data/services/local_upscale_service.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

class _Api extends Mock implements NAIImageGenerationApiService {}

class _Upscale extends Mock implements LocalUpscaleService {}

class _Params extends GenerationParamsNotifier {
  @override
  ImageParams build() => const ImageParams(
    prompt: 'user draft',
    seed: 789,
    width: 832,
    height: 1216,
  );
}

class _Save extends ImageSaveSettingsNotifier {
  @override
  ImageSaveSettings build() => const ImageSaveSettings(autoSave: false);
}

class _FailingIndex extends LocalGalleryNotifier {
  @override
  LocalGalleryState build() => const LocalGalleryState(isInitialized: true);

  @override
  Future<int> addNewlySavedImages(List<String> filePaths) async {
    throw StateError('Injected index failure after disk writes');
  }
}

class _Subscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() =>
      const SubscriptionState.loaded(UserSubscription(tier: 3));
  @override
  void schedulePostBillingRefresh({Duration delay = Duration.zero}) {}
}

class _V4MultiCharNotifier extends CharacterPromptNotifier {
  @override
  ui_char.CharacterPromptConfig build() => const ui_char.CharacterPromptConfig(
    globalAiChoice: false,
    characters: [
      ui_char.CharacterPrompt(
        id: 'char-1',
        name: 'Hero',
        prompt: '1girl, red hair',
        negativePrompt: 'blue hair',
        enabled: true,
        positionMode: ui_char.CharacterPositionMode.custom,
        customPosition: ui_char.CharacterPosition(
          mode: ui_char.CharacterPositionMode.custom,
          row: 0.5,
          column: 0.25,
        ),
      ),
    ],
  );
}

Uint8List _png(int w, int h) =>
    Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

Future<void> _until(bool Function() ready) async {
  for (var i = 0; i < 500; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Generation did not reach native post-processing');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUpAll(() async {
    registerFallbackValue(const ImageParams());
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(LocalUpscaleCancellation());
    registerFallbackValue(const Seedvr2Options());
    temp = await Directory.systemTemp.createTemp('studio_local_enhance_test_');
    SharedPreferences.setMockInitialValues({});
    Hive.init(temp.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox(StorageKeys.historyBox);
    await Hive.openBox(StorageKeys.statisticsCacheBox);
  });
  setUp(() async => Hive.box(StorageKeys.settingsBox).clear());
  tearDownAll(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });

  for (final scenario in [
    'stream',
    'empty-stream',
    'stream-denied',
    'stale-sample-count',
    'multiple-samples',
    'failure',
    'cancel',
    'cancel-multiple',
    'cancel-after-first',
    'frozen-settings',
    'seedvr2-frozen',
    'missing-model',
    'closed',
    'variations',
    'explore',
  ]) {
    test('automatic local enhancement: $scenario', () async {
      final cancelScenario = scenario.startsWith('cancel');
      final seedvr2 = scenario == 'seedvr2-frozen';
      final options = <Seedvr2Options>[];
      final api = _Api();
      final service = _Upscale();
      final raw = _png(48, 32);
      final pending = Completer<LocalUpscaleResult>();
      final requests = <ImageParams>[];
      final inferred = <(String, double)>[];
      LocalUpscaleCancellation? activeCancellation;
      when(() => api.cancelGeneration()).thenReturn(null);
      when(() => api.generateImageStream(any())).thenAnswer((call) {
        final params = call.positionalArguments.single as ImageParams;
        requests.add(params);
        if (scenario == 'empty-stream') return const Stream.empty();
        if (scenario == 'stream-denied') {
          return Stream.fromIterable([
            ImageStreamChunk.error('Streaming not allowed'),
          ]);
        }
        return Stream.fromIterable([
          for (var i = 0; i < params.nSamples; i++)
            ImageStreamChunk.complete(raw, sampleIndex: i),
        ]);
      });
      when(
        () => api.generateImage(any(), onProgress: any(named: 'onProgress')),
      ).thenAnswer((_) async => ([raw], <int, String>{}));
      when(
        () => service.upscale(
          any(),
          modelId: any(named: 'modelId'),
          scale: any(named: 'scale'),
          seedvr2Options: any(named: 'seedvr2Options'),
          cancellation: any(named: 'cancellation'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((call) async {
        inferred.add((
          call.namedArguments[#modelId] as String,
          call.namedArguments[#scale] as double,
        ));
        options.add(call.namedArguments[#seedvr2Options] as Seedvr2Options);
        activeCancellation =
            call.namedArguments[#cancellation] as LocalUpscaleCancellation;
        if ((cancelScenario &&
                (scenario != 'cancel-after-first' || inferred.length == 2)) ||
            (scenario == 'frozen-settings' || seedvr2)) {
          return pending.future;
        }
        if (scenario == 'failure') {
          throw const LocalUpscaleException(LocalUpscaleError.processFailed);
        }
        // Native inference emits pixels only. Metadata must be inherited by
        // the production pipeline, never supplied by this test double.
        return LocalUpscaleResult(_png(72, 48), 72, 48);
      });
      final container = ProviderContainer(
        overrides: [
          generationParamsNotifierProvider.overrideWith(_Params.new),
          imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
          localGalleryNotifierProvider.overrideWith(_FailingIndex.new),
          subscriptionNotifierProvider.overrideWith(_Subscription.new),
          naiImageGenerationApiServiceProvider.overrideWithValue(api),
          localUpscaleServiceProvider.overrideWithValue(service),
          localUpscaleModelsProvider.overrideWith(
            (ref) async => [
              (seedvr2
                      ? advancedUpscaleCatalog.firstWhere(
                          (model) => model.id == 'seedvr2-7b',
                        )
                      : localUpscaleCatalog.first)
                  .withInstalled(scenario != 'missing-model'),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      final draft = container.read(generationParamsNotifierProvider);
      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      workflow.openTemporaryTool(_png(1248, 1824), ImageWorkflowMode.enhance);
      workflow.setEnhanceLocalUpscale();
      if (seedvr2) {
        workflow.updateLocalUpscaleModel('seedvr2-7b');
        workflow.updateLocalSeedvr2Options(
          const Seedvr2Options(
            seed: 99,
            blocksToSwap: 36,
            colorCorrection: 'wavelet',
          ),
        );
      }
      if (scenario == 'closed') workflow.closeTemporaryTool();
      final params = container
          .read(generationRequestParamsProvider)
          .copyWith(nSamples: scenario == 'stale-sample-count' ? 2 : 1);
      expect(params.sourceImage, isNull);
      expect(params.width, draft.width);
      expect(params.height, draft.height);
      expect(params.enhanceWorkflow, isFalse);
      expect(params.upscaledEnhance, isFalse);
      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      final work = scenario == 'explore'
          ? notifier.generateForExplore(params).then<void>((_) {})
          : notifier.generate(
              params,
              imagesPerRequestOverride: seedvr2
                  ? 2
                  : [
                      'multiple-samples',
                      'cancel-multiple',
                      'cancel-after-first',
                    ].contains(scenario)
                  ? 2
                  : 1,
              operation: scenario == 'variations'
                  ? ImageOperation.variations
                  : null,
            );
      if (cancelScenario || (scenario == 'frozen-settings' || seedvr2)) {
        await _until(
          () =>
              container.read(localUpscaleTaskProvider).running &&
              (scenario != 'cancel-after-first' || inferred.length == 2),
        );
        expect(
          container.read(imageGenerationNotifierProvider).isGenerating,
          isTrue,
        );
        expect(
          container.read(imageGenerationNotifierProvider).history,
          hasLength(scenario == 'cancel-after-first' ? 1 : 0),
        );
        expect(
          container.read(imageGenerationNotifierProvider).currentImages,
          hasLength(scenario == 'cancel-after-first' ? 1 : 0),
        );
        if (cancelScenario) {
          final output = await temp.createTemp('cancelled-');
          await LocalStorageService().setImageSavePath(output.path);
          await container
              .read(imageSaveSettingsNotifierProvider.notifier)
              .setAutoSave(true);
          notifier.cancel();
          // Exit must wait for completed raw and enhanced slots to reach disk.
          final shutdown =
              DesktopAppShutdownService.prepareBackgroundShutdown();
          // The native upscaler also participates in shutdown. Simulate the
          // cancelled worker finishing so that cleanup can join it.
          pending.complete(LocalUpscaleResult(_png(72, 48), 72, 48));
          await shutdown;
          final retained = container.read(imageGenerationNotifierProvider);
          expect(retained.failedSaveIds, isEmpty);
          final files = output
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.png'));
          expect(
            files.map((f) => f.path),
            unorderedEquals(retained.history.map((e) => e.filePath)),
          );
          for (final image in retained.history) {
            final bytes = await File(image.filePath!).readAsBytes();
            expect(img.decodePng(bytes)!.width, image.width);
            expect(bytes, image.bytesForSave);
          }
          expect(activeCancellation!.isCancelled, isTrue);
        } else {
          if (seedvr2) {
            workflow.updateLocalSeedvr2Options(
              const Seedvr2Options(seed: 1000),
            );
          }
          workflow.updateLocalUpscaleScale(3);
          workflow.updateLocalUpscaleModel('rtx');
          pending.complete(LocalUpscaleResult(_png(72, 48), 72, 48));
        }
      }
      await work;
      final state = container.read(imageGenerationNotifierProvider);
      if (scenario == 'missing-model') {
        expect(requests, isEmpty);
        expect(inferred, isEmpty);
        expect(state.status, GenerationStatus.error);
      } else if (scenario == 'empty-stream') {
        expect(state.status, GenerationStatus.error);
        expect(requests, hasLength(1));
        expect(inferred, isEmpty);
        expect(state.history, isEmpty);
        verifyNever(
          () => api.generateImage(any(), onProgress: any(named: 'onProgress')),
        );
      } else if (cancelScenario) {
        expect(state.status, GenerationStatus.cancelled);
        expect(state.history, hasLength(scenario == 'cancel' ? 1 : 2));
        expect(
          state.history.where((image) => image.width == 48),
          hasLength(scenario == 'cancel-multiple' ? 2 : 1),
        );
        expect(
          state.history.where((image) => image.width == 72),
          hasLength(scenario == 'cancel-after-first' ? 1 : 0),
        );
      } else {
        expect(state.status, GenerationStatus.completed);
        final excluded = ['closed', 'variations', 'explore'].contains(scenario);
        if (scenario == 'stale-sample-count') {
          expect(requests.single.nSamples, 1);
        }
        final count = scenario == 'multiple-samples' || seedvr2 ? 2 : 1;
        expect(inferred.length, excluded ? 0 : count);
        expect(state.currentImages, hasLength(count));
        final success = !excluded && scenario != 'failure';
        expect(state.currentImages.first.width, success ? 72 : 48);
        expect(state.currentImages.first.height, success ? 48 : 32);
        if (success) {
          expect(
            state.currentImages.every(
              (image) => image.operation == ImageOperation.upscale,
            ),
            isTrue,
          );
          expect(
            state.currentImages.every((image) => image.originalBytes == null),
            isTrue,
          );
          expect(state.history, hasLength(count));
          expect(state.history.where((image) => image.width == 48), isEmpty);
          expect(
            state.history.map((image) => image.id).toSet(),
            state.currentImages.map((image) => image.id).toSet(),
          );
          expect(
            state.currentImages.map((image) => image.batchIndex).toList(),
            List.generate(count, (i) => i),
          );
          for (final image in state.currentImages) {
            final metadata = await ImageMetadataService().getMetadataFromBytes(
              image.bytes,
            );
            expect(metadata!.prompt, contains('user draft'));
            expect(
              (metadata.width, metadata.height),
              (image.width, image.height),
            );
          }
        }
        if (scenario == 'failure') {
          expect(requests, hasLength(1));
          expect(state.history, hasLength(1));
          expect(
            container.read(localUpscaleTaskProvider).error,
            LocalUpscaleError.processFailed,
          );
        }
        if ((scenario == 'frozen-settings' || seedvr2)) {
          expect(
            inferred,
            List.filled(seedvr2 ? 2 : 1, (
              seedvr2 ? 'seedvr2-7b' : 'anime',
              1.5,
            )),
          );
          if (seedvr2) {
            expect(
              options.map(
                (value) =>
                    (value.seed, value.blocksToSwap, value.colorCorrection),
              ),
              [(99, 36, 'wavelet'), (99, 36, 'wavelet')],
            );
          }
        }
      }
      expect(container.read(generationParamsNotifierProvider), same(draft));
      if (requests.isNotEmpty) {
        expect(
          requests.every(
            (request) =>
                request.width == draft.width && request.height == draft.height,
          ),
          isTrue,
        );
      }
    });
  }

  test(
    'B25: automatic local enhancement preserves V4 character captions, coords, and seed on pure-pixel reply',
    () async {
      final api = _Api();
      final service = _Upscale();
      final raw = _png(48, 32);
      final outputDir = await temp.createTemp('b25-');
      await LocalStorageService().setImageSavePath(outputDir.path);
      when(() => api.cancelGeneration()).thenReturn(null);
      when(() => api.generateImageStream(any())).thenAnswer(
        (_) => Stream.fromIterable([
          ImageStreamChunk.complete(raw, sampleIndex: 0),
        ]),
      );
      when(
        () => service.upscale(
          any(),
          modelId: any(named: 'modelId'),
          scale: any(named: 'scale'),
          seedvr2Options: any(named: 'seedvr2Options'),
          cancellation: any(named: 'cancellation'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => LocalUpscaleResult(_png(72, 48), 72, 48));

      final container = ProviderContainer(
        overrides: [
          generationParamsNotifierProvider.overrideWith(_Params.new),
          characterPromptNotifierProvider.overrideWith(
            _V4MultiCharNotifier.new,
          ),
          imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
          localGalleryNotifierProvider.overrideWith(_FailingIndex.new),
          subscriptionNotifierProvider.overrideWith(_Subscription.new),
          naiImageGenerationApiServiceProvider.overrideWithValue(api),
          localUpscaleServiceProvider.overrideWithValue(service),
          localUpscaleModelsProvider.overrideWith(
            (ref) async => [localUpscaleCatalog.first.withInstalled(true)],
          ),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(true);

      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      workflow.openTemporaryTool(_png(1248, 1824), ImageWorkflowMode.enhance);
      workflow.setEnhanceLocalUpscale();

      const params = ImageParams(
        model: 'nai-diffusion-4-full',
        prompt: 'base scene',
        negativePrompt: 'lowres',
        seed: 12345,
        width: 832,
        height: 1216,
        useCoords: true,
        characters: [
          CharacterPrompt(
            prompt: '1girl, red hair',
            negativePrompt: 'blue hair',
            positionX: 0.25,
            positionY: 0.5,
          ),
        ],
      );
      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params, imagesPerRequestOverride: 1);

      final state = container.read(imageGenerationNotifierProvider);
      expect(state.status, GenerationStatus.completed);
      final enhanced = state.currentImages.single;
      expect((enhanced.width, enhanced.height), (72, 48));
      expect(enhanced.filePath, isNotNull);

      for (final bytes in [
        enhanced.bytes,
        await File(enhanced.filePath!).readAsBytes(),
      ]) {
        final parsed = UnifiedMetadataParser.parseFromImageBytes(bytes);
        expect(parsed.success, isTrue, reason: parsed.errorMessage);
        final m = parsed.metadata!;
        expect(m.prompt, contains('base scene'));
        expect(m.negativePrompt, contains('lowres'));
        expect(m.seed, 12345);
        expect(m.width, 72);
        expect(m.height, 48);
        expect(m.characterUseCoords, isTrue);
        expect(m.characterPrompts, ['1girl, red hair']);
        expect(m.characterNegativePrompts, ['blue hair']);
        expect(m.characterInfos.single.centerX, 0.25);
        expect(m.characterInfos.single.centerY, 0.5);
      }
    },
  );

  test(
    'cancel on the last enhanced image publication hands off both completed files once',
    () async {
      final api = _Api();
      final service = _Upscale();
      final raw = _png(48, 32);

      final outputDir = await temp.createTemp('ur3-');
      await LocalStorageService().setImageSavePath(outputDir.path);
      var upscaleCalls = 0;

      when(() => api.cancelGeneration()).thenReturn(null);
      when(() => api.generateImageStream(any())).thenAnswer(
        (_) => Stream.fromIterable([
          ImageStreamChunk.complete(raw, sampleIndex: 0),
          ImageStreamChunk.complete(raw, sampleIndex: 1),
        ]),
      );
      when(
        () => service.upscale(
          any(),
          modelId: any(named: 'modelId'),
          scale: any(named: 'scale'),
          seedvr2Options: any(named: 'seedvr2Options'),
          cancellation: any(named: 'cancellation'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((call) {
        upscaleCalls++;
        return Future.value(LocalUpscaleResult(_png(72, 48), 72, 48));
      });

      final container = ProviderContainer(
        overrides: [
          generationParamsNotifierProvider.overrideWith(_Params.new),
          characterPromptNotifierProvider.overrideWith(
            _V4MultiCharNotifier.new,
          ),
          imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
          localGalleryNotifierProvider.overrideWith(_FailingIndex.new),
          subscriptionNotifierProvider.overrideWith(_Subscription.new),
          naiImageGenerationApiServiceProvider.overrideWithValue(api),
          localUpscaleServiceProvider.overrideWithValue(service),
          localUpscaleModelsProvider.overrideWith(
            (ref) async => [localUpscaleCatalog.first.withInstalled(true)],
          ),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(true);

      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      workflow.openTemporaryTool(_png(1248, 1824), ImageWorkflowMode.enhance);
      workflow.setEnhanceLocalUpscale();

      final params = container.read(generationRequestParamsProvider);
      var cancelled = false;
      container.listen(imageGenerationNotifierProvider, (_, state) {
        if (!cancelled &&
            state.isGenerating &&
            state.currentImages.length == 2) {
          cancelled = true;
          container.read(imageGenerationNotifierProvider.notifier).cancel();
        }
      });
      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params, imagesPerRequestOverride: 2);
      await DesktopAppShutdownService.prepareBackgroundShutdown();

      final state = container.read(imageGenerationNotifierProvider);
      expect(cancelled, isTrue);
      expect(upscaleCalls, 2);
      expect(state.status, GenerationStatus.cancelled);
      expect(state.history, hasLength(2));
      expect(state.history.every((image) => image.width == 72), isTrue);
      final savedFiles = outputDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.png'));
      expect(savedFiles, hasLength(2));
    },
  );
  test(
    'B26: cancelling localUpscaleTaskProvider during slot 1 cancels full auto-enhance batch and retains both raw images',
    () async {
      final api = _Api();
      final service = _Upscale();
      final raw = _png(48, 32);
      final pending = Completer<LocalUpscaleResult>();
      final outputDir = await temp.createTemp('b26-');
      await LocalStorageService().setImageSavePath(outputDir.path);
      var upscaleCalls = 0;
      LocalUpscaleCancellation? cancellation;
      when(() => api.cancelGeneration()).thenReturn(null);
      when(() => api.generateImageStream(any())).thenAnswer(
        (_) => Stream.fromIterable([
          ImageStreamChunk.complete(raw, sampleIndex: 0),
          ImageStreamChunk.complete(raw, sampleIndex: 1),
        ]),
      );
      when(
        () => service.upscale(
          any(),
          modelId: any(named: 'modelId'),
          scale: any(named: 'scale'),
          seedvr2Options: any(named: 'seedvr2Options'),
          cancellation: any(named: 'cancellation'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((call) {
        upscaleCalls++;
        cancellation =
            call.namedArguments[#cancellation] as LocalUpscaleCancellation;
        return pending.future;
      });

      final container = ProviderContainer(
        overrides: [
          generationParamsNotifierProvider.overrideWith(_Params.new),
          characterPromptNotifierProvider.overrideWith(
            _V4MultiCharNotifier.new,
          ),
          imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
          localGalleryNotifierProvider.overrideWith(_FailingIndex.new),
          subscriptionNotifierProvider.overrideWith(_Subscription.new),
          naiImageGenerationApiServiceProvider.overrideWithValue(api),
          localUpscaleServiceProvider.overrideWithValue(service),
          localUpscaleModelsProvider.overrideWith(
            (ref) async => [localUpscaleCatalog.first.withInstalled(true)],
          ),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(true);

      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      workflow.openTemporaryTool(_png(1248, 1824), ImageWorkflowMode.enhance);
      workflow.setEnhanceLocalUpscale();

      final params = container.read(generationRequestParamsProvider);
      final work = container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params, imagesPerRequestOverride: 2);

      await _until(() => container.read(localUpscaleTaskProvider).running);
      expect(upscaleCalls, 1);

      // Cancel via the navigation task entry (not imageGenerationNotifier.cancel).
      container.read(localUpscaleTaskProvider.notifier).cancel();
      pending.complete(LocalUpscaleResult(_png(72, 48), 72, 48));
      await work;
      await DesktopAppShutdownService.prepareBackgroundShutdown();

      final state = container.read(imageGenerationNotifierProvider);
      expect(cancellation?.isCancelled, isTrue);
      expect(upscaleCalls, 1);
      expect(state.status, GenerationStatus.cancelled);
      expect(state.history, hasLength(2));
      expect(state.history.every((image) => image.width == 48), isTrue);
      final savedFiles = outputDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.png'));
      expect(savedFiles, hasLength(2));
    },
  );
}
