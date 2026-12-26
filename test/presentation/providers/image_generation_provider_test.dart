import 'package:nai_launcher/core/storage/local_storage_service.dart';
import '../../helpers/grouped_canvas_batches.dart';
import 'package:nai_launcher/core/utils/inpaint_focus_region.dart';
import 'package:nai_launcher/core/network/request_builders/nai_image_request_builder.dart'
    show VibeEncodingFailure;
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/utils/image_save_utils.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/enums/quality_tag_preset.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/presentation/screens/generation/services/generation_save_service.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/image_detail_data.dart';
import 'package:nai_launcher/data/models/image/image_operation.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_roll_coordinator.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart'
    as role;
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/canvas_feed_layout.dart';

class MockNAIImageGenerationApiService extends Mock
    implements NAIImageGenerationApiService {}

class FakeNAIImageEnhancementApiService extends Mock
    implements NAIImageEnhancementApiService {}

class _RecordingRollCoordinator extends Mock implements PillRollCoordinator {}

class _SourceImportGeneration extends ImageGenerationNotifier {
  _SourceImportGeneration(this.initial);
  final ImageGenerationState initial;

  @override
  ImageGenerationState build() => initial;
}

class _PendingVibeParams extends GenerationParamsNotifier {
  _PendingVibeParams(this.prepared);
  final Completer<List<VibeReference>> prepared;

  @override
  Future<List<VibeReference>> ensureVibeReferencesEncoded(
    List<VibeReference> vibes, {
    String? model,
    ImageParams? requestParams,
    bool syncCurrentState = true,
    bool Function()? isCurrent,
  }) => prepared.future;
}

class TestSubscriptionNotifier extends SubscriptionNotifier {
  int refreshBalanceCallCount = 0;

  @override
  SubscriptionState build() {
    ref.keepAlive();
    return const SubscriptionState.loaded(
      UserSubscription(
        tier: 3,
        active: true,
        trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 10000),
      ),
    );
  }

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) {
    refreshBalanceCallCount += 1;
  }
}

class TestLocalGalleryNotifier extends LocalGalleryNotifier {
  @override
  LocalGalleryState build() => const LocalGalleryState(isInitialized: true);

  @override
  Future<int> addNewlySavedImages(List<String> filePaths) async =>
      filePaths.length;
}

class _IndexBarrier extends TestLocalGalleryNotifier {
  final started = Completer<void>();
  final release = Completer<void>();
  @override
  Future<int> addNewlySavedImages(List<String> paths) async {
    if (!started.isCompleted) started.complete();
    await release.future;
    return paths.length;
  }
}

void main() {
  late Directory hiveTempDir;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    registerFallbackValue(const ImageParams());
    registerFallbackValue(Uint8List(0));
    hiveTempDir = await Directory.systemTemp.createTemp('nai_launcher_hive_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => hiveTempDir.path,
        );
    Hive.init(hiveTempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox(StorageKeys.historyBox);
    await Hive.openBox(StorageKeys.statisticsCacheBox);
  });

  tearDownAll(() async {
    await Hive.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    if (!await hiveTempDir.exists()) return;

    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        await hiveTempDir.delete(recursive: true);
        return;
      } on FileSystemException {
        if (attempt == 4) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  group('ImageGenerationNotifier', () {
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      container = ProviderContainer(
        overrides: [
          groupedCanvasBatchesOverride,
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );
      // Individual saving tests explicitly opt in and use temporary output.
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(false);
    });

    tearDown(() async {
      container.dispose();
      await Hive.box(StorageKeys.settingsBox).clear();
    });

    test(
      'second write denied keeps the first file and offers only the missing slot',
      () async {
        final api = MockNAIImageGenerationApiService();
        final raw = _validImageBytes(width: 64, height: 64);
        when(() => api.generateImageStream(any())).thenAnswer(
          (_) => Stream.fromIterable([
            ImageStreamChunk.complete(raw, sampleIndex: 0),
            ImageStreamChunk.complete(raw, sampleIndex: 1),
          ]),
        );
        container.dispose();
        container = ProviderContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            localGalleryNotifierProvider.overrideWith(
              TestLocalGalleryNotifier.new,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        final output = await hiveTempDir.createTemp('partial-save-');
        final settings = container.read(
          imageSaveSettingsNotifierProvider.notifier,
        );
        await settings.setCustomPath(output.path);
        await settings.setAutoSave(true);
        final generation = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        var attempted = 0;
        final originalZone = Zone.current;
        await IOOverrides.runZoned(
          () => generation.generate(
            container
                .read(generationParamsNotifierProvider)
                .copyWith(
                  prompt: 'two outputs',
                  seed: 2345,
                  width: 64,
                  height: 64,
                ),
            imagesPerRequestOverride: 2,
          ),
          createFile: (path) {
            if (path.startsWith(output.path) &&
                path.endsWith('.png') &&
                !originalZone.run(() => File(path).existsSync()) &&
                ++attempted >= 2) {
              throw FileSystemException(
                'injected write denial',
                path,
                const OSError('denied', 5),
              );
            }
            return originalZone.run(() => File(path));
          },
        );
        final result = container.read(imageGenerationNotifierProvider);
        expect(result.currentImages, hasLength(2));
        final first = result.currentImages.first;
        final second = result.currentImages.last;
        expect(result.status, GenerationStatus.completed);
        expect(attempted, greaterThanOrEqualTo(2));
        expect(result.failedSaveIds, {second.id});
        expect(second.filePath, isNull);
        expect(second.retrySaveBytes, isNotNull);
        expect(await File(first.filePath!).readAsBytes(), first.bytesForSave);
        expect(
          output.listSync(recursive: true).whereType<File>(),
          hasLength(1),
        );
        verify(() => api.generateImageStream(any())).called(1);
      },
    );

    for (final count in [1, 2]) {
      test(
        'failed auto-save retains $count original images and metadata for disk-only retry',
        () async {
          final api = MockNAIImageGenerationApiService();
          final raw = _validImageBytes(width: 64, height: 64);
          when(() => api.generateImageStream(any())).thenAnswer(
            (_) => Stream.fromIterable([
              for (var i = 0; i < count; i++)
                ImageStreamChunk.complete(raw, sampleIndex: i),
            ]),
          );
          container.dispose();
          container = ProviderContainer(
            overrides: [
              naiImageGenerationApiServiceProvider.overrideWithValue(api),
              localGalleryNotifierProvider.overrideWith(
                TestLocalGalleryNotifier.new,
              ),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
            ],
          );
          final output = await hiveTempDir.createTemp('blocked-save-');
          final obstruction = File('${output.path}/file');
          await obstruction.writeAsString('keep');
          final settings = container.read(
            imageSaveSettingsNotifierProvider.notifier,
          );
          await settings.setCustomPath(obstruction.path);
          await settings.setAutoSave(true);
          final gen = container.read(imageGenerationNotifierProvider.notifier);
          await gen.generate(
            container
                .read(generationParamsNotifierProvider)
                .copyWith(
                  prompt: 'original',
                  seed: 1234,
                  width: 64,
                  height: 64,
                ),
            imagesPerRequestOverride: count,
          );
          final state = container.read(imageGenerationNotifierProvider);
          expect(state.status, GenerationStatus.completed);
          expect(state.currentImages, hasLength(count));
          expect(
            state.failedSaveIds,
            state.currentImages.map((e) => e.id).toSet(),
          );
          expect(gen.lastRequest, isNull);
          expect(await obstruction.readAsString(), 'keep');
          container
              .read(generationParamsNotifierProvider.notifier)
              .updatePromptImmediately('edited later');
          final item = state.currentImages.first;
          expect(item.bytes, raw);
          expect(item.filePath, isNull);
          final path = await GenerationSaveService.saveToDirectory(
            GeneratedImageDetailData(
              id: item.id,
              imageBytes: item.bytesForSave,
            ),
            rootPath: output.path,
          );
          gen.updateImageFilePath(item.id, path);
          final meta = UnifiedMetadataParser.parseFromImageBytes(
            await File(path).readAsBytes(),
          ).metadata!;
          expect(meta.prompt, contains('original'));
          expect(meta.prompt, isNot(contains('edited later')));
          expect(meta.seed, 1234);
          final after = container.read(imageGenerationNotifierProvider);
          expect(
            after.failedSaveIds,
            state.currentImages.skip(1).map((e) => e.id).toSet(),
          );
          expect(after.findImageById(item.id)!.retrySaveBytes, isNull);
          expect(
            after.findImageById(item.id)!.bytes,
            await File(path).readAsBytes(),
          );
          verify(() => api.generateImageStream(any())).called(1);
        },
      );
    }

    for (final (mode, expected, quote) in [
      ('regular', 6, 60),
      ('focus', 4, 90),
      ('max', 1, 45),
    ]) {
      test(
        '$mode uses the quoted batch size for generation and retry',
        () async {
          final api = MockNAIImageGenerationApiService();
          final captured = <ImageParams>[];
          final progress = <int>[];
          when(() => api.cancelGeneration()).thenReturn(null);
          when(() => api.generateImageStream(any())).thenAnswer((invocation) {
            captured.add(invocation.positionalArguments.single as ImageParams);
            progress.add(
              container.read(imageGenerationNotifierProvider).totalImages,
            );
            return const Stream<ImageStreamChunk>.empty();
          });
          final rolls = _RecordingRollCoordinator();
          when(() => rolls.rollAllLanesAndSync()).thenAnswer((_) => {});
          container.dispose();
          container = ProviderContainer(
            overrides: [
              groupedCanvasBatchesOverride,
              naiImageGenerationApiServiceProvider.overrideWithValue(api),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
              pillRollCoordinatorProvider.overrideWithValue(rolls),
            ],
          );
          await container
              .read(imageSaveSettingsNotifierProvider.notifier)
              .setAutoSave(false);
          await container
              .read(notificationSettingsNotifierProvider.notifier)
              .setSoundEnabled(false);
          final editor = container.read(
            generationParamsNotifierProvider.notifier,
          );
          editor.updateModel(ImageModels.animeDiffusionV5Full);
          editor.updatePromptImmediately('synthetic-test');
          final wf = container.read(imageWorkflowControllerProvider.notifier);
          final size = (mode == 'max' ? 1024 : 640);
          editor.updateSize(size, size);
          final png = Uint8List.fromList(
            img.encodePng(img.Image(width: size, height: size)),
          );
          if (mode == 'focus') {
            wf.applyInpaintEditorResult(
              sourceImage: png,
              sourceWidth: size,
              sourceHeight: size,
              sourceIsOutpaint: false,
              maskImage: png,
              focusRegion: const InpaintFocusRegion(
                x: 0,
                y: 0,
                width: 512,
                height: 512,
                context: 32,
              ),
            );
          }
          if (mode == 'max') {
            wf.openTemporaryTool(png, ImageWorkflowMode.enhance);
            wf.setEnhanceMaxUpscale(true);
          }
          final gen = container.read(imageGenerationNotifierProvider.notifier);
          final requested = mode == 'max' ? 4 : 6;
          container.read(imagesPerRequestProvider.notifier).set(requested);
          final params = container.read(generationRequestParamsProvider);
          expect(container.read(estimatedCostProvider), quote);
          await gen.generate(params, imagesPerRequestOverride: requested);
          expect(captured.single.nSamples, expected);
          expect(gen.lastRequest?.count, expected);
          expect(progress.single, expected);
          container.read(imagesPerRequestProvider.notifier).set(2);
          await gen.retry(gen.lastRequest!);
          expect(captured.map((p) => p.nSamples), [expected, expected]);
          expect(progress, [expected, expected]);
        },
      );
    }

    test(
      'late Vibe encoding belongs to the submitted reference, not its replacement',
      () async {
        final api = MockNAIImageGenerationApiService();
        final stream = StreamController<ImageStreamChunk>();
        final started = Completer<void>();
        when(() => api.generateImageStream(any())).thenAnswer((_) {
          started.complete();
          return stream.stream;
        });
        container.dispose();
        container = ProviderContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            localGalleryNotifierProvider.overrideWith(
              TestLocalGalleryNotifier.new,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        final out = await hiveTempDir.createTemp('vibe-metadata-');
        final save = container.read(imageSaveSettingsNotifierProvider.notifier);
        await save.setCustomPath(out.path);
        await save.setAutoSave(true);
        final editor = container.read(
          generationParamsNotifierProvider.notifier,
        );
        editor.addVibeReference(
          const VibeReference(displayName: 'A', vibeEncoding: 'YQ=='),
        );
        final pending = container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(
              container
                  .read(generationParamsNotifierProvider)
                  .copyWith(prompt: 'fixture'),
            );
        await started.future;
        final before = container.read(tipJournalProvider).images;
        editor.removeVibeReference(0);
        editor.addVibeReference(
          const VibeReference(displayName: 'B', vibeEncoding: 'Yg=='),
        );
        stream.add(
          ImageStreamChunk.complete(
            _validImageBytes(width: 64, height: 64),
            vibeEncodings: const {0: 'YQ=='},
          ),
        );
        await stream.close();
        await pending;
        final current = container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .single;
        expect(container.read(tipJournalProvider).images, before + 1);
        expect((current.displayName, current.vibeEncoding), ('B', 'Yg=='));
        final saved = container
            .read(imageGenerationNotifierProvider)
            .history
            .single
            .filePath!;
        final metadata = UnifiedMetadataParser.parseFromPng(
          await File(saved).readAsBytes(),
        ).metadata!;
        expect(metadata.vibeReferences.single.vibeEncoding, 'YQ==');
      },
    );

    test(
      'auto-save retains submitted single request images with exact metadata',
      () async {
        final api = MockNAIImageGenerationApiService();
        final requests = <ImageParams>[];
        final png = _validImageBytes(width: 64, height: 64);
        final rolls = _RecordingRollCoordinator();
        when(
          () => rolls.rollAllLanesAndSync(),
        ).thenReturn({PillScopes.main: 'second roll'});
        when(api.cancelGeneration).thenReturn(null);
        when(() => api.generateImageStream(any())).thenAnswer((call) {
          requests.add(call.positionalArguments.single as ImageParams);
          return Stream.fromIterable([
            ImageStreamChunk.complete(png, sampleIndex: 0),
            ImageStreamChunk.complete(png, sampleIndex: 1),
          ]);
        });
        container.dispose();
        container = ProviderContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            localGalleryNotifierProvider.overrideWith(
              TestLocalGalleryNotifier.new,
            ),
            pillRollCoordinatorProvider.overrideWithValue(rolls),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        final out = await hiveTempDir.createTemp('batch-metadata-');
        final save = container.read(imageSaveSettingsNotifierProvider.notifier);
        await save.setCustomPath(out.path);
        await save.setAutoSave(true);
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        await notifier.generate(
          const ImageParams(prompt: 'first roll', nSamples: 2),
          imagesPerRequestOverride: 2,
        );
        final images = container
            .read(imageGenerationNotifierProvider)
            .currentImages;
        expect(requests, hasLength(1));
        expect(requests.single.nSamples, 2);
        expect(images, hasLength(2));
        for (final image in images) {
          expect(
            image.filePath,
            isNotNull,
            reason: 'finished images should already be on disk',
          );
          final metadata = UnifiedMetadataParser.parseFromPng(
            await File(image.filePath!).readAsBytes(),
          ).metadata!;
          expect(metadata.prompt, requests.single.prompt);
        }
      },
    );

    for (final edit in ['base', 'negative', 'character', 'pill', 'settings']) {
      test(
        'editing $edit during a batch run preserves submitted prompts and the next draft',
        () async {
          final api = MockNAIImageGenerationApiService();
          final first = StreamController<ImageStreamChunk>();
          final started = Completer<void>();
          final requests = <ImageParams>[];
          final rolls = _RecordingRollCoordinator();
          var rollCalls = 0;
          when(() => rolls.rollAllLanesAndSync()).thenAnswer((_) {
            rollCalls++;
            // A nonempty roll must not cause unrelated draft fields to be reread.
            return {PillScopes.main: 'automatic roll'};
          });
          when(() => api.cancelGeneration()).thenReturn(null);
          when(() => api.generateImageStream(any())).thenAnswer((invocation) {
            requests.add(invocation.positionalArguments.first as ImageParams);
            if (requests.length == 1) {
              started.complete();
              return first.stream;
            }
            return Stream.value(
              ImageStreamChunk.complete(
                _validImageBytes(width: 512, height: 768),
              ),
            );
          });
          container.dispose();
          container = ProviderContainer(
            overrides: [
              groupedCanvasBatchesOverride,
              naiImageGenerationApiServiceProvider.overrideWithValue(api),
              pillRollCoordinatorProvider.overrideWithValue(rolls),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
            ],
          );
          await container
              .read(imageSaveSettingsNotifierProvider.notifier)
              .setAutoSave(false);
          await container
              .read(notificationSettingsNotifierProvider.notifier)
              .setSoundEnabled(false);
          final params = container.read(
            generationParamsNotifierProvider.notifier,
          );
          params.updateQualityPreset(QualityTagPreset.standard);
          params.updateUcPreset(UcPresets.heavyApiValue);
          params.updatePromptImmediately('submitted positive');
          params.updateNegativePromptImmediately('submitted negative');
          final characters = container.read(
            characterPromptNotifierProvider.notifier,
          );
          characters.replaceAll(const [
            role.CharacterPrompt(
              id: 'submitted-character',
              name: 'character',
              prompt: 'submitted character',
              negativePrompt: 'submitted character uc',
            ),
          ]);
          final lane = container.read(
            pillWorkspaceProvider(PillScopes.main).notifier,
          );
          lane.syncFromPlainText('submitted positive');
          final generation = container.read(
            imageGenerationNotifierProvider.notifier,
          );
          final pending = generation.generate(
            container
                .read(generationParamsNotifierProvider)
                .copyWith(nSamples: 2),
            imagesPerRequestOverride: 1,
          );
          await started.future;
          switch (edit) {
            case 'base':
              params.updatePromptImmediately('next positive');
            case 'negative':
              params.updateNegativePromptImmediately('next negative');
            case 'character':
              characters.updateCharacter(
                container
                    .read(characterPromptNotifierProvider)
                    .characters
                    .single
                    .copyWith(prompt: 'next character'),
              );
            case 'pill':
              lane.setText('next pill document');
            case 'settings':
              params.updateSize(640, 960);
              params.updateSteps(13);
              params.updateSeed(9921);
              params.updateNSamples(7);
              params.updateQualityPreset(QualityTagPreset.none);
              params.updateUcPreset(UcPresets.noneApiValue);
              container.read(imagesPerRequestProvider.notifier).set(3);
          }
          final nextParams = container.read(generationParamsNotifierProvider);
          final nextCharacters = container.read(
            characterPromptNotifierProvider,
          );
          final nextDocument = container.read(
            pillWorkspaceProvider(PillScopes.main),
          );
          // A second click cannot replace the in-flight request with the new draft.
          await generation.generate(nextParams, imagesPerRequestOverride: 1);
          expect(requests, hasLength(1));
          first.add(
            ImageStreamChunk.complete(
              _validImageBytes(width: 512, height: 768),
            ),
          );
          await first.close();
          await pending;
          expect(requests, hasLength(1));
          expect(requests.single.nSamples, 1);
          if (edit == 'settings') {
            final upcoming = generation.preparePromptParams(nextParams);
            expect(
              (upcoming.width, upcoming.height, upcoming.steps, upcoming.seed),
              (640, 960, 13, 9921),
            );
            expect(upcoming.qualityTagPreset, QualityTagPreset.none);
            expect(upcoming.ucPreset, UcPresets.noneApiValue);
            expect(upcoming.nSamples, 1);
            expect(container.read(imagesPerRequestProvider), 3);
          }
          expect(rollCalls, 1);
          expect(container.read(generationParamsNotifierProvider), nextParams);
          expect(
            container.read(characterPromptNotifierProvider),
            nextCharacters,
          );
          expect(
            container.read(pillWorkspaceProvider(PillScopes.main)),
            nextDocument,
          );
          expect(
            container.read(imageGenerationNotifierProvider).status,
            GenerationStatus.completed,
          );
        },
      );
    }

    test(
      'saved metadata keeps the submitted character prompts and positions after draft edits',
      () async {
        final api = MockNAIImageGenerationApiService();
        final stream = StreamController<ImageStreamChunk>();
        final started = Completer<void>();
        when(() => api.generateImageStream(any())).thenAnswer((_) {
          started.complete();
          return stream.stream;
        });
        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            localGalleryNotifierProvider.overrideWith(
              TestLocalGalleryNotifier.new,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        final output = await Directory.systemTemp.createTemp(
          'prompt-snapshot-output-',
        );
        addTearDown(() => output.delete(recursive: true));
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setCustomPath(output.path);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(true);
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updatePromptImmediately('submitted positive');
        final characters = container.read(
          characterPromptNotifierProvider.notifier,
        );
        characters.replaceAll(const [
          role.CharacterPrompt(
            id: 'character',
            name: 'character',
            prompt: 'submitted character',
            negativePrompt: 'submitted character uc',
            positionMode: role.CharacterPositionMode.custom,
            customPosition: role.CharacterPosition(
              mode: role.CharacterPositionMode.custom,
              column: .2,
              row: .7,
            ),
          ),
        ]);
        characters.setGlobalAiChoice(false);
        final pending = container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(
              container.read(generationParamsNotifierProvider),
              imagesPerRequestOverride: 1,
            );
        await started.future;
        params.updatePromptImmediately('next positive');
        characters.updateCharacter(
          container
              .read(characterPromptNotifierProvider)
              .characters
              .single
              .copyWith(prompt: 'next character'),
        );
        characters.setGlobalAiChoice(true);
        stream.add(
          ImageStreamChunk.complete(_validImageBytes(width: 512, height: 768)),
        );
        await stream.close();
        await pending;
        final saved = container
            .read(imageGenerationNotifierProvider)
            .history
            .single
            .filePath!;
        final metadata = UnifiedMetadataParser.parseFromPng(
          await File(saved).readAsBytes(),
        ).metadata!;
        expect(metadata.prompt, 'submitted positive');
        final comment = jsonDecode(metadata.rawJson!) as Map<String, dynamic>;
        final positive = comment['v4_prompt'] as Map<String, dynamic>;
        expect(positive['use_coords'], isTrue);
        final captions = (positive['caption'] as Map)['char_captions'] as List;
        expect(captions.single['char_caption'], 'submitted character');
        expect(captions.single['centers'], [
          {'x': .2, 'y': .7},
        ]);
        expect(
          container.read(generationParamsNotifierProvider).prompt,
          'next positive',
        );
        expect(
          container.read(characterPromptNotifierProvider).globalAiChoice,
          isTrue,
        );
      },
    );

    for (final outcome in ['failure', 'cancel', 'late failure after new run']) {
      test(
        'canvas placeholder starts before preparation and handles $outcome',
        () async {
          final prepared = Completer<List<VibeReference>>();
          final api = MockNAIImageGenerationApiService();
          final stream = StreamController<ImageStreamChunk>();
          when(() => api.cancelGeneration()).thenReturn(null);
          when(
            () => api.generateImageStream(any()),
          ).thenAnswer((_) => stream.stream);
          container.dispose();
          container = ProviderContainer(
            overrides: [
              groupedCanvasBatchesOverride,
              generationParamsNotifierProvider.overrideWith(
                () => _PendingVibeParams(prepared),
              ),
              naiImageGenerationApiServiceProvider.overrideWithValue(api),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
            ],
          );
          await container
              .read(imageSaveSettingsNotifierProvider.notifier)
              .setAutoSave(false);
          await container
              .read(notificationSettingsNotifierProvider.notifier)
              .setSoundEnabled(false);
          final params = container
              .read(generationParamsNotifierProvider)
              .copyWith(
                width: 512,
                height: 768,
                nSamples: 2,
                vibeReferencesV4: [
                  const VibeReference(
                    displayName: 'Pending',
                    vibeEncoding: 'pending',
                  ),
                ],
              );
          final notifier = container.read(
            imageGenerationNotifierProvider.notifier,
          );
          final pending = notifier.generate(
            params,
            imagesPerRequestOverride: 2,
          );
          // No await: the preparation service has not completed yet.
          final loading = container.read(imageGenerationNotifierProvider);
          expect(loading.isGenerating, true);
          expect(loading.generationRunId, isNotNull);
          expect(loading.totalImages, 2);
          expect(loading.currentImage, 1);
          expect(loading.batchWidth, 512);
          expect(loading.batchHeight, 768);
          expect(loading.hasStreamPreview, false);
          final group = container.read(canvasFeedLayoutProvider).groups.single;
          expect(group.key, 'run:${loading.generationRunId}');
          expect(group.tiles.length, 2);
          expect(group.tiles.every((tile) => tile.isInFlight), true);

          if (outcome == 'late failure after new run') {
            notifier.cancel();
            final next = notifier.generate(
              params.copyWith(nSamples: 1, vibeReferencesV4: []),
              imagesPerRequestOverride: 1,
            );
            final newRun = container
                .read(imageGenerationNotifierProvider)
                .generationRunId;
            expect(newRun, isNot(loading.generationRunId));
            prepared.completeError(StateError('old preparation failed'));
            await pending;
            expect(
              container.read(imageGenerationNotifierProvider).isGenerating,
              true,
            );
            expect(
              container.read(imageGenerationNotifierProvider).generationRunId,
              newRun,
            );
            expect(
              container.read(canvasFeedLayoutProvider).groups.single.key,
              'run:$newRun',
            );
            stream.add(
              ImageStreamChunk.complete(
                _validImageBytes(width: 512, height: 768),
              ),
            );
            await stream.close();
            await next;
            expect(
              container.read(imageGenerationNotifierProvider).status,
              GenerationStatus.completed,
            );
            expect(
              container
                  .read(imageGenerationNotifierProvider)
                  .currentImages
                  .single
                  .generationRunId,
              newRun,
            );
          } else {
            if (outcome == 'cancel') {
              notifier.cancel();
              prepared.complete([]);
            } else {
              prepared.completeError(StateError('preparation failed'));
            }
            await pending;
            final terminal = container.read(imageGenerationNotifierProvider);
            expect(
              terminal.status,
              outcome == 'cancel'
                  ? GenerationStatus.cancelled
                  : GenerationStatus.error,
            );
            expect(terminal.streamPreviewSlots, isEmpty);
            expect(container.read(canvasFeedLayoutProvider).groups, isEmpty);
            verifyNever(() => api.generateImageStream(any()));
            // No listener was installed for this unused controller.
            unawaited(stream.close());
          }
        },
      );
    }

    test(
      'GeneratedImage should prefer encoded dimensions over request hints',
      () {
        final image = GeneratedImage.create(
          _validImageBytes(width: 640, height: 960),
          width: 1792,
          height: 896,
        );

        expect(image.width, equals(640));
        expect(image.height, equals(960));
      },
    );

    test(
      'source import preserves bytes, metadata and draft without API calls',
      () async {
        final api = MockNAIImageGenerationApiService();
        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        final draft = container.read(generationParamsNotifierProvider);
        final source = await _buildImageWithEmbeddedMetadata(
          imageWidth: 64,
          imageHeight: 96,
          metadataWidth: 64,
          metadataHeight: 96,
          prompt: 'original source prompt',
          negativePrompt: 'original negative',
          seed: 123456,
        );
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final image = notifier.registerSourceImage(source)!;
        final state = container.read(imageGenerationNotifierProvider);
        expect(image.bytes, orderedEquals(source));
        expect(image.bytes, isNot(same(source)));
        expect((image.width, image.height), (64, 96));
        expect(image.operation, isNull);
        expect(image.canUseAsGenerationInput, isTrue);
        final parsed = UnifiedMetadataParser.parseFromPng(image.bytes);
        expect(parsed.metadata?.prompt, 'original source prompt');
        expect(parsed.metadata?.seed, 123456);
        expect(state.displayImages.single.id, image.id);
        expect(state.history.single.id, image.id);
        expect(container.read(generationParamsNotifierProvider), same(draft));
        verifyZeroInteractions(api);
        expect(
          (container.read(subscriptionNotifierProvider.notifier)
                  as TestSubscriptionNotifier)
              .refreshBalanceCallCount,
          0,
        );
        final again = notifier.registerSourceImage(Uint8List.fromList(source));
        expect(again, same(image));
        expect(container.read(canvasFeedLayoutProvider).groups, hasLength(1));
        expect(
          container.read(imageGenerationNotifierProvider).history,
          hasLength(1),
        );
        source[0] = 0;
        expect(
          image.bytes.first,
          137,
        ); // Stored PNG is independent of caller bytes.
      },
    );

    test(
      'source import reuses display-only images and preserves older results',
      () {
        final source = _validImageBytes(width: 64, height: 96);
        final existing = GeneratedImage.create(source, width: 64, height: 96);
        final older = GeneratedImage.create(
          _validImageBytes(width: 32, height: 48),
          width: 32,
          height: 48,
        );
        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            imageGenerationNotifierProvider.overrideWith(
              () => _SourceImportGeneration(
                ImageGenerationState(
                  currentImages: [older],
                  history: [older],
                  displayImages: [existing, older],
                ),
              ),
            ),
          ],
        );
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        expect(notifier.registerSourceImage(source), same(existing));
        final state = container.read(imageGenerationNotifierProvider);
        expect(state.currentImages.map((image) => image.id), [
          existing.id,
          older.id,
        ]);
        expect(state.history.map((image) => image.id), [existing.id, older.id]);
        expect(state.displayImages.map((image) => image.id), [
          existing.id,
          older.id,
        ]);
      },
    );

    test('busy or invalid source import leaves generation state unchanged', () {
      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      final idle = container.read(imageGenerationNotifierProvider);
      expect(notifier.registerSourceImage(Uint8List(0)), isNull);
      expect(
        notifier.registerSourceImage(Uint8List.fromList([1, 2, 3])),
        isNull,
      );
      expect(container.read(imageGenerationNotifierProvider), same(idle));
      container.dispose();
      const busy = ImageGenerationState(status: GenerationStatus.generating);
      container = ProviderContainer(
        overrides: [
          groupedCanvasBatchesOverride,
          imageGenerationNotifierProvider.overrideWith(
            () => _SourceImportGeneration(busy),
          ),
        ],
      );
      expect(
        container
            .read(imageGenerationNotifierProvider.notifier)
            .registerSourceImage(_validImageBytes(width: 8, height: 8)),
        isNull,
      );
      expect(container.read(imageGenerationNotifierProvider), same(busy));
    });

    test('history keeps every image past the old 50-image cap', () {
      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      final bytes = _validImageBytes(width: 8, height: 8);
      final first = notifier.registerToolResults(
        [bytes],
        operation: ImageOperation.upscale,
        originalBytes: bytes,
      );
      for (var i = 1; i < 60; i++) {
        notifier.registerToolResults(
          [bytes],
          operation: ImageOperation.upscale,
          originalBytes: bytes,
        );
      }

      final history = container.read(imageGenerationNotifierProvider).history;
      expect(history, hasLength(60));
      expect(history.last.id, first.single.id);
    });

    test('failed stream snapshot images should be read-only', () {
      const metadata = NaiImageMetadata(
        prompt: '1girl',
        negativePrompt: 'bad anatomy',
        width: 512,
        height: 768,
      );
      final image = GeneratedImage.create(
        _validImageBytes(width: 512, height: 768),
        width: 512,
        height: 768,
        kind: GeneratedImageKind.failedStreamSnapshot,
        metadata: metadata,
      );

      expect(image.kind, GeneratedImageKind.failedStreamSnapshot);
      expect(image.metadata, same(metadata));
      expect(image.isFailedStreamSnapshot, isTrue);
      expect(image.canSave, isFalse);
      expect(image.canFavorite, isFalse);
      expect(image.canUseAsGenerationInput, isFalse);
      expect(image.canBulkSelect, isFalse);
      expect(image.canDrag, isFalse);

      final savedCopy = image.copyWithFilePath('C:/tmp/should-not-happen.png');
      expect(savedCopy.kind, GeneratedImageKind.failedStreamSnapshot);
      expect(savedCopy.metadata, same(metadata));
      expect(savedCopy.canSave, isFalse);
    });

    test(
      'generate sends prompts unchanged without hidden composition',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        ImageParams? capturedParams;

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((invocation) async {
          capturedParams = invocation.positionalArguments.first as ImageParams;
          return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
        });
        when(() => mockApiService.generateImageStream(any())).thenAnswer(
          (_) => Stream.value(ImageStreamChunk.error('Streaming not allowed')),
        );

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        container.read(subscriptionNotifierProvider);

        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(prompt: '1girl', negativePrompt: 'bad hands');
        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);

        expect(capturedParams, isNotNull);
        expect(capturedParams!.prompt, equals('1girl'));
        expect(capturedParams!.negativePrompt, equals('bad hands'));
        final subscriptionNotifier =
            container.read(subscriptionNotifierProvider.notifier)
                as TestSubscriptionNotifier;
        expect(subscriptionNotifier.refreshBalanceCallCount, 1);
      },
    );

    test(
      'imagesPerRequest sends one multi-sample request per repeat',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final firstImage = _validImageBytes(width: 512, height: 768);
        final secondImage = _validImageBytes(width: 512, height: 768);
        final thirdImage = _validImageBytes(width: 512, height: 768);
        final requestSampleCounts = <int>[];

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => fail('non-stream fallback was not expected'));
        when(
          () => mockApiService.generateImageCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer(
          (_) async => fail('cancellable fallback was not expected'),
        );
        when(() => mockApiService.generateImageStream(any())).thenAnswer((
          invocation,
        ) {
          final params = invocation.positionalArguments.first as ImageParams;
          requestSampleCounts.add(params.nSamples);
          return Stream<ImageStreamChunk>.fromIterable([
            ImageStreamChunk.complete(firstImage, sampleIndex: 0),
            ImageStreamChunk.complete(secondImage, sampleIndex: 1),
            ImageStreamChunk.complete(thirdImage, sampleIndex: 2),
          ]);
        });

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);
        container.read(imagesPerRequestProvider.notifier).set(3);
        container.read(subscriptionNotifierProvider);

        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(
              prompt: 'multi sample',
              width: 512,
              height: 768,
              nSamples: 2,
            );

        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);

        final state = container.read(imageGenerationNotifierProvider);
        expect(requestSampleCounts, equals([3]));
        expect(state.status, GenerationStatus.completed);
        expect(state.currentImages, hasLength(3));
        expect(state.displayImages, hasLength(3));
        final subscriptionNotifier =
            container.read(subscriptionNotifierProvider.notifier)
                as TestSubscriptionNotifier;
        expect(subscriptionNotifier.refreshBalanceCallCount, 1);
      },
    );

    test(
      'an encoding failure mentioning streaming must never switch transports',
      () async {
        final api = MockNAIImageGenerationApiService();
        when(() => api.generateImageStream(any())).thenAnswer(
          (_) => Stream.value(
            ImageStreamChunk.failed(
              const VibeEncodingFailure('streaming not allowed', vibeIndex: 0),
            ),
          ),
        );
        container.dispose();
        container = ProviderContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        final gen = container.read(imageGenerationNotifierProvider.notifier);
        await gen.generate(const ImageParams(prompt: 'one'));
        final result = container.read(imageGenerationNotifierProvider);
        expect(result.status, GenerationStatus.error);
        expect(result.errorMessage, 'streaming not allowed');
        expect(gen.lastRequest, isNull);
        verify(() => api.generateImageStream(any())).called(1);
        verifyNever(
          () => api.generateImage(any(), onProgress: any(named: 'onProgress')),
        );
      },
    );

    for (final count in [1, 2]) {
      test(
        'damaged ZIP keeps extra results without covering missing slot ($count)',
        () async {
          final api = MockNAIImageGenerationApiService();
          final first = _validImageBytes(width: 64, height: 64);
          final third = _validImageBytes(width: 80, height: 64);
          when(() => api.generateImageStream(any())).thenAnswer(
            (_) => Stream.fromIterable([
              ImageStreamChunk.complete(first, sampleIndex: 0),
              ImageStreamChunk.complete(third, sampleIndex: 2),
              ImageStreamChunk.failed(
                const GenerationArchiveFailure('damaged entry'),
              ),
            ]),
          );
          container.dispose();
          container = ProviderContainer(
            overrides: [
              naiImageGenerationApiServiceProvider.overrideWithValue(api),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
            ],
          );
          await container
              .read(imageSaveSettingsNotifierProvider.notifier)
              .setAutoSave(false);
          final gen = container.read(imageGenerationNotifierProvider.notifier);
          await gen.generate(
            const ImageParams(prompt: 'three'),
            imagesPerRequestOverride: count,
          );
          final result = container.read(imageGenerationNotifierProvider);
          expect(result.status, GenerationStatus.error);
          expect(result.errorMessage, 'damaged entry');
          expect(result.currentImages.map((e) => e.batchIndex), [0, 2]);
          expect(result.currentImages.map((e) => e.bytes), [first, third]);
          expect(gen.lastRequest, isNull);
          verify(() => api.generateImageStream(any())).called(1);
        },
      );
    }

    test(
      'gallery indexing retains admission lock and already visible output',
      () async {
        final api = MockNAIImageGenerationApiService();
        final gallery = _IndexBarrier();
        final raw = _validImageBytes(width: 512, height: 768);
        when(() => api.generateImageStream(any())).thenAnswer(
          (_) => Stream.value(ImageStreamChunk.complete(raw, sampleIndex: 0)),
        );
        container.dispose();
        container = ProviderContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            localGalleryNotifierProvider.overrideWith(() => gallery),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await LocalStorageService().setImageSavePath(hiveTempDir.path);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(true);
        final gen = container.read(imageGenerationNotifierProvider.notifier);
        const params = ImageParams(
          prompt: 'index lock',
          width: 512,
          height: 768,
        );
        final work = gen.generate(params);
        try {
          await gallery.started.future.timeout(const Duration(seconds: 5));
          expect(
            container.read(imageGenerationNotifierProvider).isSaving,
            isTrue,
          );
          expect(
            container.read(imageGenerationNotifierProvider).displayImages,
            hasLength(1),
          );
          gen.cancel();
          await gen.generate(params);
          verify(() => api.generateImageStream(any())).called(1);
        } finally {
          gallery.release.complete();
          await work;
        }
        expect(
          container.read(imageGenerationNotifierProvider).isGenerating,
          isFalse,
        );
        expect(
          container.read(imageGenerationNotifierProvider).status,
          GenerationStatus.completed,
        );
        await gen.generate(params);
        verify(() => api.generateImageStream(any())).called(1);
      },
    );

    for (final viaAgent in [false, true]) {
      test(
        'partial variations retain original and completed slot on cancel, agent=$viaAgent',
        () async {
          final api = MockNAIImageGenerationApiService();
          final stream = StreamController<ImageStreamChunk>();
          when(api.cancelGeneration).thenAnswer((_) {
            unawaited(stream.close());
          });
          when(
            () => api.generateImageStream(any()),
          ).thenAnswer((_) => stream.stream);
          container.dispose();
          container = ProviderContainer(
            overrides: [
              naiImageGenerationApiServiceProvider.overrideWithValue(api),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
            ],
          );
          await container
              .read(imageSaveSettingsNotifierProvider.notifier)
              .setAutoSave(false);
          final gen = container.read(imageGenerationNotifierProvider.notifier);
          final raw = _validImageBytes(width: 832, height: 1216);
          final original = GeneratedImage.create(
            raw,
            width: 832,
            height: 1216,
            isVariationOriginal: true,
          );
          final params = ImageParams(
            prompt: 'variations',
            width: 832,
            height: 1216,
            sourceImage: raw,
            action: ImageGenerationAction.img2img,
          );
          final done = Completer<void>();
          container.listen(imageGenerationNotifierProvider, (_, s) {
            if (!done.isCompleted &&
                s.streamPreviewSlots.any((slot) => slot.progress == 1)) {
              done.complete();
            }
          });
          final work = viaAgent
              ? gen.generateSourceImage(
                  params,
                  operation: ImageOperation.variations,
                  original: original,
                )
              : gen.generateOfficialVariations(params, original: original);
          stream.add(ImageStreamChunk.complete(raw, sampleIndex: 0));
          await done.future.timeout(const Duration(seconds: 5));
          gen.cancel();
          await work;
          final result = container.read(imageGenerationNotifierProvider);
          expect(result.status, GenerationStatus.cancelled);
          expect(result.currentImages, hasLength(2));
          expect(
            result.history.map((i) => i.id),
            unorderedEquals(result.currentImages.map((i) => i.id)),
          );
          expect(
            result.history.singleWhere((i) => i.isVariationOriginal).id,
            original.id,
          );
          expect(result.history.map((i) => i.generationRunId).toSet(), {
            result.generationRunId,
          });
        },
      );
    }

    for (final viaAgent in [false, true]) {
      test(
        'variation retry ignores the open upscale tool (agent=$viaAgent)',
        () async {
          final api = MockNAIImageGenerationApiService();
          final sent = <ImageParams>[];
          when(() => api.generateImageStream(any())).thenAnswer((call) {
            sent.add(call.positionalArguments.single as ImageParams);
            return const Stream<ImageStreamChunk>.empty();
          });
          container.dispose();
          container = ProviderContainer(
            overrides: [
              naiImageGenerationApiServiceProvider.overrideWithValue(api),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
            ],
          );
          final gen = container.read(imageGenerationNotifierProvider.notifier);
          final wf = container.read(imageWorkflowControllerProvider.notifier);
          wf.openTemporaryTool(
            _validImageBytes(width: 512, height: 512),
            ImageWorkflowMode.upscale,
          );
          expect(
            container.read(imageWorkflowControllerProvider).isUpscale,
            isTrue,
          );
          final source = _validImageBytes(width: 832, height: 1216);
          final original = GeneratedImage.create(
            source,
            width: 832,
            height: 1216,
            isVariationOriginal: true,
          );
          final params = ImageParams(
            model: ImageModels.animeDiffusionV5Full,
            prompt: 'selected source',
            width: 832,
            height: 1216,
            action: ImageGenerationAction.img2img,
            sourceImage: source,
            strength: .8,
            noise: .1,
            steps: 28,
          );
          if (viaAgent) {
            await gen.generateSourceImage(
              params,
              operation: ImageOperation.variations,
              original: original,
            );
          } else {
            await gen.generateOfficialVariations(params, original: original);
          }
          expect(sent, hasLength(1));
          expect(
            container.read(imageGenerationNotifierProvider).status,
            GenerationStatus.error,
          );
          final failed = gen.lastRequest!;
          expect(failed.operation, ImageOperation.variations);
          expect(failed.workflow.mode, ImageWorkflowMode.base);
          expect(failed.count, 3);
          expect(
            generationRequestCost(
              failed.params,
              failed.workflow,
              null,
              failed.count,
            ),
            generationRequestCost(params, const ImageWorkflowState(), null, 3),
          );
          expect(
            container.read(imageWorkflowControllerProvider).isUpscale,
            isTrue,
          );
          wf.closeTemporaryTool();
          await gen.retry(failed);
          expect(sent, hasLength(2));
          expect(sent.last.sourceImage, source);
          expect(sent.last.nSamples, 3);
          expect(sent.last.seed, sent.first.seed);
          expect(sent.last.extraNoiseSeed, sent.first.extraNoiseSeed);
          expect(gen.lastRequest!.workflow.mode, ImageWorkflowMode.base);
        },
      );
    }

    test(
      'official variations preserve draft and retain the original before three slots',
      () async {
        final api = MockNAIImageGenerationApiService();
        final finish = Completer<void>();
        final requests = <ImageParams>[];
        final png = _validImageBytes(width: 512, height: 768);
        when(() => api.generateImageStream(any())).thenAnswer((
          invocation,
        ) async* {
          requests.add(invocation.positionalArguments.first as ImageParams);
          await finish.future;
          for (var index = 0; index < 3; index++) {
            yield ImageStreamChunk.complete(png, sampleIndex: index);
          }
        });
        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);
        container.read(imagesPerRequestProvider.notifier).set(1);
        final draft = container.read(generationParamsNotifierProvider);
        final workflow = container.read(imageWorkflowControllerProvider);
        final original = GeneratedImage.create(
          png,
          width: 512,
          height: 768,
          isVariationOriginal: true,
        );
        final params = draft.copyWith(
          prompt: 'selected source',
          negativePrompt: 'source negative',
          width: 512,
          height: 768,
          sourceImage: png,
          action: ImageGenerationAction.img2img,
          strength: .8,
          noise: .1,
          qualityToggle: false,
          ucPreset: 3,
          nSamples: 9,
          characters: [const CharacterPrompt(prompt: 'source character')],
        );
        final observedGroupSizes = <int>[];
        final layoutSubscription = container.listen(canvasFeedLayoutProvider, (
          _,
          layout,
        ) {
          final group = layout.groups.where((g) => g.runId != null).firstOrNull;
          if (group != null) observedGroupSizes.add(group.tiles.length);
        });
        addTearDown(layoutSubscription.close);
        final running = container
            .read(imageGenerationNotifierProvider.notifier)
            .generateOfficialVariations(params, original: original);
        for (var attempts = 0; requests.isEmpty && attempts < 100; attempts++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(requests, hasLength(1));
        final active = container.read(imageGenerationNotifierProvider);
        expect(active.totalImages, 3);
        expect(active.currentImages.single.isVariationOriginal, isTrue);
        final request = requests.single;
        expect(request.nSamples, 3);
        expect(request.prompt, 'selected source');
        expect(request.negativePrompt, 'source negative');
        expect(request.characters.single.prompt, 'source character');
        expect(request.qualityToggle, isFalse);
        expect(request.ucPreset, 3);
        expect(request.strength, .8);
        expect(request.noise, .1);
        expect(request.seed, request.extraNoiseSeed! + 1);
        finish.complete();
        await running;
        final result = container.read(imageGenerationNotifierProvider);
        expect(observedGroupSizes, isNotEmpty);
        expect(observedGroupSizes.every((count) => count == 4), isTrue);
        expect(result.status, GenerationStatus.completed);
        expect(result.displayImages, hasLength(4));
        expect(result.history, hasLength(4));
        expect(
          result.history.where((i) => i.isVariationOriginal),
          hasLength(1),
        );
        expect(result.displayImages.first.bytes, same(png));
        final group = groupCanvasImages(result.displayImages).single;
        expect(group.images.first.isVariationOriginal, isTrue);
        expect(group.images.skip(1).map((i) => i.batchIndex), [0, 1, 2]);
        expect(container.read(generationParamsNotifierProvider), same(draft));
        expect(container.read(imageWorkflowControllerProvider), same(workflow));
      },
    );

    test(
      'generate emits awaitable per-batch events at actual request boundaries',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final events =
            <({GenerationBatchEventKind kind, int runId, int slot})>[];
        final requestSampleCounts = <int>[];
        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => fail('non-stream fallback was not expected'));
        when(
          () => mockApiService.generateImageCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer(
          (_) async => fail('cancellable fallback was not expected'),
        );
        when(() => mockApiService.generateImageStream(any())).thenAnswer((
          invocation,
        ) {
          final requestParams =
              invocation.positionalArguments.first as ImageParams;
          requestSampleCounts.add(requestParams.nSamples);
          return Stream<ImageStreamChunk>.value(
            ImageStreamChunk.complete(
              _validImageBytes(width: 512, height: 768),
            ),
          );
        });

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(prompt: 'batch events', nSamples: 2);
        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(
              params,
              imagesPerRequestOverride: 1,
              onBatchEvent: (event) async {
                events.add((
                  kind: event.kind,
                  runId: event.generationRunId,
                  slot: event.slotStart,
                ));
                throw StateError('callback failed');
              },
            );

        expect(requestSampleCounts, [1]);
        expect(events.map((event) => (event.kind, event.slot)), [
          (GenerationBatchEventKind.start, 1),
          (GenerationBatchEventKind.complete, 1),
        ]);
        expect(events.every((event) => event.runId > 0), isTrue);
        expect(events.map((event) => event.runId).toSet(), hasLength(1));
        expect(
          container.read(imageGenerationNotifierProvider).currentImages,
          hasLength(1),
        );
      },
    );

    test(
      'cancellation emits terminal events for active and unstarted slots',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final stream = StreamController<ImageStreamChunk>();
        final events = <GenerationBatchEvent>[];
        var requestStarted = false;
        addTearDown(() async {
          if (!stream.isClosed) await stream.close();
        });

        when(() => mockApiService.generateImageStream(any())).thenAnswer((_) {
          requestStarted = true;
          return stream.stream;
        });
        when(() => mockApiService.cancelGeneration()).thenReturn(null);

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final generation = notifier.generate(
          container
              .read(generationParamsNotifierProvider)
              .copyWith(prompt: 'cancel event', nSamples: 2),
          imagesPerRequestOverride: 1,
          onBatchEvent: (event) {
            events.add(event);
          },
        );
        for (var i = 0; i < 100 && !requestStarted; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(requestStarted, isTrue);

        notifier.cancel();
        await stream.close();
        await generation;

        expect(events.map((event) => event.kind), [
          GenerationBatchEventKind.start,
          GenerationBatchEventKind.complete,
        ]);
        expect(events.map((event) => event.slotStart), [1, 1]);
        expect(
          events.map((event) => event.generationRunId).toSet(),
          hasLength(1),
        );
        expect(events[1].error, 'cancelled');
      },
    );

    test('cancellation completes active single request slot once', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final events = <GenerationBatchEvent>[];
      var requestCount = 0;
      late ImageGenerationNotifier notifier;

      when(() => mockApiService.generateImageStream(any())).thenAnswer((_) {
        requestCount++;
        notifier.cancel();
        return const Stream<ImageStreamChunk>.empty();
      });
      when(() => mockApiService.cancelGeneration()).thenReturn(null);

      container.dispose();
      container = ProviderContainer(
        overrides: [
          groupedCanvasBatchesOverride,
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(false);

      notifier = container.read(imageGenerationNotifierProvider.notifier);
      await notifier.generate(
        container
            .read(generationParamsNotifierProvider)
            .copyWith(prompt: 'cancel single request', nSamples: 3),
        imagesPerRequestOverride: 1,
        onBatchEvent: events.add,
      );

      expect(requestCount, 1);
      expect(events.map((event) => event.kind), [
        GenerationBatchEventKind.start,
        GenerationBatchEventKind.complete,
      ]);
      expect(events.map((event) => event.slotStart), [1, 1]);
      expect(events.map((event) => event.slotCount), [1, 1]);
      expect(events.map((event) => event.totalSlots), [1, 1]);
      expect(events[1].images, isEmpty);
      expect(events[1].error, 'cancelled');
      expect(
        events.map((event) => event.generationRunId).toSet(),
        hasLength(1),
      );
      expect(events.first.generationRunId, greaterThan(0));

      final state = container.read(imageGenerationNotifierProvider);
      expect(state.status, GenerationStatus.cancelled);
    });

    for (final count in [1, 2]) {
      test(
        '429 emits one error and preserves all $count samples for explicit retry',
        () async {
          final mockApiService = MockNAIImageGenerationApiService();
          final events = <GenerationBatchEvent>[];
          final requests = <ImageParams>[];
          when(() => mockApiService.generateImageStream(any())).thenAnswer((
            call,
          ) {
            requests.add(call.positionalArguments.first as ImageParams);
            return Stream<ImageStreamChunk>.value(
              ImageStreamChunk.error('API_ERROR_429'),
            );
          });

          container.dispose();
          container = ProviderContainer(
            overrides: [
              groupedCanvasBatchesOverride,
              naiImageGenerationApiServiceProvider.overrideWithValue(
                mockApiService,
              ),
              subscriptionNotifierProvider.overrideWith(
                TestSubscriptionNotifier.new,
              ),
            ],
          );
          await container
              .read(notificationSettingsNotifierProvider.notifier)
              .setSoundEnabled(false);
          await container
              .read(imageSaveSettingsNotifierProvider.notifier)
              .setAutoSave(false);

          await container
              .read(imageGenerationNotifierProvider.notifier)
              .generate(
                container
                    .read(generationParamsNotifierProvider)
                    .copyWith(prompt: 'retry event'),
                imagesPerRequestOverride: count,
                onBatchEvent: (event) => events.add(event),
              );

          expect(requests.single.nSamples, count);
          expect(
            container.read(imageGenerationNotifierProvider).status,
            GenerationStatus.error,
          );
          expect(events.map((event) => event.kind), [
            GenerationBatchEventKind.start,
            GenerationBatchEventKind.complete,
          ]);
          expect(events.last.error, isNotNull);
          expect(
            events.map((event) => event.generationRunId).toSet(),
            hasLength(1),
          );
          final notifier = container.read(
            imageGenerationNotifierProvider.notifier,
          );
          final request = notifier.lastRequest!;
          expect(request.count, count);
          await notifier.retry(request);
          expect(requests, hasLength(2));
          expect(requests.last.nSamples, count);
          expect(requests.last.seed, requests.first.seed);
          expect(requests.last.prompt, requests.first.prompt);
        },
      );
    }

    test(
      'registerExternalImage should prepend external result to history',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);

        await notifier.registerExternalImage(
          _validImageBytes(width: 640, height: 960),
          params: params,
        );

        final state = container.read(imageGenerationNotifierProvider);

        expect(state.history, hasLength(1));
        expect(state.history.first.width, equals(640));
        expect(state.history.first.height, equals(960));
        expect(state.currentImages, isEmpty);
        expect(state.displayImages, isEmpty);
      },
    );

    test(
      'registerExternalImage should save image locally when requested',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final tempDir = await Directory.systemTemp.createTemp(
          'nai_launcher_director_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        await notifier.registerExternalImage(
          _validImageBytes(width: 512, height: 768),
          params: params,
          saveToLocal: true,
          saveDirectoryPath: tempDir.path,
          syncToGalleryIndex: false,
        );

        final savedImage = container
            .read(imageGenerationNotifierProvider)
            .history
            .first;
        expect(savedImage.filePath, isNotNull);
        expect(File(savedImage.filePath!).existsSync(), isTrue);
      },
    );

    test(
      'registerExternalImage should prepend external result to current display',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final existing = GeneratedImage.create(
          _validImageBytes(width: 640, height: 960),
          width: 640,
          height: 960,
        );

        notifier.state = notifier.state.copyWith(
          currentImages: [existing],
          history: [existing],
          displayImages: [existing],
        );

        await notifier.registerExternalImage(
          _validImageBytes(width: 1280, height: 1920),
          params: params,
          width: 1280,
          height: 1920,
          addToDisplay: true,
        );

        final state = container.read(imageGenerationNotifierProvider);

        expect(state.currentImages, hasLength(2));
        expect(state.currentImages.first.width, equals(1280));
        expect(state.currentImages.first.height, equals(1920));
        expect(state.currentImages[1].id, equals(existing.id));
        expect(state.history.first.id, equals(state.currentImages.first.id));
        expect(
          state.displayImages.first.id,
          equals(state.currentImages.first.id),
        );
        expect(state.displayWidth, equals(1280));
        expect(state.displayHeight, equals(1920));
      },
    );

    test(
      'registerExternalImage should replace current display for upscale results',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final existing = GeneratedImage.create(
          _validImageBytes(width: 640, height: 960),
          width: 640,
          height: 960,
        );

        notifier.state = notifier.state.copyWith(
          currentImages: [existing],
          history: [existing],
          displayImages: [existing],
        );

        await notifier.registerExternalImage(
          _validImageBytes(width: 1280, height: 1920),
          params: params,
          width: 1280,
          height: 1920,
          replaceCurrentDisplay: true,
        );

        final state = container.read(imageGenerationNotifierProvider);

        expect(state.currentImages, hasLength(1));
        expect(state.displayImages, hasLength(1));
        expect(state.currentImages.single.width, equals(1280));
        expect(state.currentImages.single.height, equals(1920));
        expect(
          state.displayImages.single.id,
          equals(state.currentImages.single.id),
        );
        expect(state.history, hasLength(2));
        expect(state.history.first.id, equals(state.currentImages.single.id));
        expect(state.history.last.id, equals(existing.id));
        expect(state.displayWidth, equals(1280));
        expect(state.displayHeight, equals(1920));
      },
    );

    test(
      'registerExternalImage should rewrite embedded metadata resolution',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(
              prompt: 'source prompt',
              negativePrompt: 'source negative',
              width: 640,
              height: 960,
              seed: 123456,
              qualityToggle: false,
              ucPreset: 3,
            );
        final upscaledBytes = await _buildImageWithEmbeddedMetadata(
          imageWidth: 1280,
          imageHeight: 1920,
          metadataWidth: 640,
          metadataHeight: 960,
          prompt: 'source prompt',
          negativePrompt: 'source negative',
          seed: 123456,
          qualityToggle: false,
          ucPreset: 3,
        );

        await notifier.registerExternalImage(
          upscaledBytes,
          params: params,
          width: 1280,
          height: 1920,
        );

        final storedBytes = container
            .read(imageGenerationNotifierProvider)
            .history
            .first
            .bytes;
        final parsed = UnifiedMetadataParser.parseFromPng(storedBytes);

        expect(parsed.success, isTrue);
        expect(parsed.metadata?.width, equals(1280));
        expect(parsed.metadata?.height, equals(1920));
        expect(parsed.metadata?.prompt, equals('source prompt'));
      },
    );

    for (final saveToLocal in [false, true]) {
      test(
        'registerExternalImage keeps original NovelAI characters (save=$saveToLocal)',
        () async {
          final comment = {
            'prompt': 'scene, quality tags from actual request',
            'uc': 'actual negative',
            'seed': 456789,
            'width': 16,
            'height': 24,
            'model': 'nai-diffusion-4-5-full',
            'v4_prompt': {
              'caption': {
                'base_caption': 'scene, quality tags from actual request',
                'char_captions': [
                  {
                    'char_caption': 'first character',
                    'centers': [
                      {'x': 0.2, 'y': 0.7},
                    ],
                  },
                  {
                    'char_caption': 'second character',
                    'centers': [
                      {'x': 0.8, 'y': 0.3},
                    ],
                  },
                ],
              },
              'use_coords': true,
              'use_order': true,
            },
            'v4_negative_prompt': {
              'caption': {
                'base_caption': 'actual negative',
                'char_captions': [
                  {'char_caption': 'first negative'},
                  {'char_caption': 'second negative'},
                ],
              },
            },
            'unknown_upstream_field': {
              'keep': [1, 2, 3],
            },
          };
          final source = await ImageSaveUtils.buildPrebuiltMetadataBytes(
            imageBytes: _validImageBytes(width: 16, height: 24),
            metadata: {
              'Description': 'scene, quality tags from actual request',
              'Software': 'NovelAI',
              'Source': 'NovelAI Diffusion V4.5',
              'Comment': jsonEncode(comment),
            },
          );
          final temp = await Directory.systemTemp.createTemp('external_roles_');
          addTearDown(() => temp.delete(recursive: true));
          final before = container.read(generationParamsNotifierProvider);
          final notifier = container.read(
            imageGenerationNotifierProvider.notifier,
          );
          await notifier.registerExternalImage(
            source,
            params: before.copyWith(
              prompt: 'unrelated draft',
              negativePrompt: 'unrelated negative',
              model: 'nai-diffusion-4-5-full',
              seed: -1,
            ),
            saveToLocal: saveToLocal,
            saveDirectoryPath: temp.path,
            syncToGalleryIndex: false,
            addToDisplay: true,
          );
          final stored = container
              .read(imageGenerationNotifierProvider)
              .history
              .single;
          final metadata = UnifiedMetadataParser.parseFromImageBytes(
            stored.bytes,
          ).metadata!;
          expect(metadata.characterPrompts, [
            'first character',
            'second character',
          ]);
          expect(metadata.characterNegativePrompts, [
            'first negative',
            'second negative',
          ]);
          expect(stored.bytes, source);
          expect(jsonDecode(metadata.rawJson!), comment);
          expect(metadata.prompt, comment['prompt']);
          expect(metadata.seed, 456789);
          expect(container.read(generationParamsNotifierProvider), before);
          if (saveToLocal) {
            expect(await File(stored.filePath!).readAsBytes(), source);
          }
        },
      );
    }

    for (final useCoords in [false, true]) {
      test(
        'registerExternalImage fills missing metadata with request characters (coords=$useCoords)',
        () async {
          final params = ImageParams(
            prompt: 'request scene',
            negativePrompt: 'request negative',
            model: 'nai-diffusion-4-5-full',
            seed: 123,
            qualityToggle: false,
            useCoords: useCoords,
            characters: const [
              CharacterPrompt(
                prompt: 'first character',
                negativePrompt: 'first negative',
                positionX: 0.2,
                positionY: 0.7,
              ),
              CharacterPrompt(
                prompt: 'second character',
                negativePrompt: 'second negative',
                positionX: 0.8,
                positionY: 0.3,
              ),
            ],
          );
          final before = container.read(generationParamsNotifierProvider);
          await container
              .read(imageGenerationNotifierProvider.notifier)
              .registerExternalImage(
                _validImageBytes(width: 16, height: 24),
                params: params,
              );
          final stored = container
              .read(imageGenerationNotifierProvider)
              .history
              .single;
          final metadata = UnifiedMetadataParser.parseFromImageBytes(
            stored.bytes,
          ).metadata!;
          expect(metadata.characterPrompts, [
            'first character',
            'second character',
          ]);
          expect(metadata.characterNegativePrompts, [
            'first negative',
            'second negative',
          ]);
          final comment = jsonDecode(metadata.rawJson!) as Map<String, dynamic>;
          final positive = comment['v4_prompt'] as Map<String, dynamic>;
          expect(positive['use_coords'], useCoords);
          final captions =
              (positive['caption'] as Map)['char_captions'] as List;
          expect(captions[0]['centers'], [
            {'x': useCoords ? 0.2 : 0.5, 'y': useCoords ? 0.7 : 0.5},
          ]);
          expect(captions[1]['centers'], [
            {'x': useCoords ? 0.8 : 0.5, 'y': useCoords ? 0.3 : 0.5},
          ]);
          expect(metadata.width, 16);
          expect(metadata.height, 24);
          expect(container.read(generationParamsNotifierProvider), before);
        },
      );
    }

    test('generate should保留重绘会话状态并使用流式 inpaint', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final originalSource = _validImageBytes(width: 640, height: 960);
      final originalMask = _validMaskBytes(width: 640, height: 960);
      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => fail('inpaint should use stream'));
      when(() => mockApiService.generateImageStream(any())).thenAnswer(
        (_) => Stream<ImageStreamChunk>.fromIterable([
          ImageStreamChunk.complete(_validImageBytes(width: 640, height: 960)),
        ]),
      );

      container.dispose();
      container = ProviderContainer(
        overrides: [
          groupedCanvasBatchesOverride,
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          localGalleryNotifierProvider.overrideWith(
            TestLocalGalleryNotifier.new,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );

      final workflowNotifier = container.read(
        imageWorkflowControllerProvider.notifier,
      );
      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);
      final tempDir = await Directory.systemTemp.createTemp(
        'nai_launcher_focus_output_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setCustomPath(tempDir.path);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(true);

      workflowNotifier.replaceSourceImage(originalSource);
      workflowNotifier.enterInpaintMode();
      workflowNotifier.onMaskChanged(originalMask);

      final params = container
          .read(generationParamsNotifierProvider)
          .copyWith(width: 1792, height: 896);
      await notifier.generate(params);

      final updatedParams = container.read(generationParamsNotifierProvider);
      final workflow = container.read(imageWorkflowControllerProvider);
      final generationState = container.read(imageGenerationNotifierProvider);

      expect(updatedParams.maskImage, equals(originalMask));
      expect(updatedParams.sourceImage, equals(originalSource));
      expect(workflow.mode, ImageWorkflowMode.inpaint);
      expect(generationState.history.single.width, equals(640));
      expect(generationState.history.single.height, equals(960));
      expect(generationState.displayWidth, equals(640));
      expect(generationState.displayHeight, equals(960));
      expect(generationState.history.single.filePath, isNotNull);
      final savedResult = UnifiedMetadataParser.parseFromPng(
        await File(generationState.history.single.filePath!).readAsBytes(),
      );
      expect(savedResult.success, isTrue);
      expect(savedResult.metadata?.width, equals(640));
      expect(savedResult.metadata?.height, equals(960));

      verify(() => mockApiService.generateImageStream(any())).called(1);
      verifyNever(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      );
    });

    test(
      'inpaint batch should use stream instead of direct fallback',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final originalSource = _validImageBytes(width: 640, height: 960);
        final originalMask = _validMaskBytes(width: 640, height: 960);
        final requestSampleCounts = <int>[];

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => fail('inpaint batch should use stream'));
        when(
          () => mockApiService.generateImageCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer(
          (_) async => fail('inpaint batch should not use fallback'),
        );
        when(() => mockApiService.generateImageStream(any())).thenAnswer((
          invocation,
        ) {
          final params = invocation.positionalArguments.first as ImageParams;
          requestSampleCounts.add(params.nSamples);
          return Stream<ImageStreamChunk>.fromIterable([
            ImageStreamChunk.complete(
              _validImageBytes(width: 640, height: 960),
              sampleIndex: 0,
            ),
            ImageStreamChunk.complete(
              _validImageBytes(width: 640, height: 960),
              sampleIndex: 1,
            ),
          ]);
        });

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );

        final workflowNotifier = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);
        container.read(imagesPerRequestProvider.notifier).set(2);

        workflowNotifier.replaceSourceImage(originalSource);
        workflowNotifier.enterInpaintMode();
        workflowNotifier.onMaskChanged(originalMask);

        final params = container.read(generationParamsNotifierProvider);
        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params.copyWith(nSamples: 1));

        final state = container.read(imageGenerationNotifierProvider);
        expect(requestSampleCounts, equals([2]));
        expect(state.status, GenerationStatus.completed);
        expect(state.currentImages, hasLength(2));

        verify(() => mockApiService.generateImageStream(any())).called(1);
        verifyNever(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        );
        verifyNever(
          () => mockApiService.generateImageCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        );
      },
    );

    test(
      'inpaint stream preview placement should clear after final image',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final controller = StreamController<ImageStreamChunk>();
        addTearDown(() async {
          if (!controller.isClosed) {
            await controller.close();
          }
        });

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => fail('inpaint preview should use stream'));
        when(
          () => mockApiService.generateImageStream(any()),
        ).thenAnswer((_) => controller.stream);

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);

        final source = _validImageBytes(width: 640, height: 960);
        final preview = _validImageBytes(width: 320, height: 320);
        final finalImage = _validImageBytes(width: 640, height: 960);
        final placement = InpaintStreamPreviewPlacement(
          sourceImage: source,
          xPercent: 0.25,
          yPercent: 0.125,
          widthPercent: 0.5,
          heightPercent: 0.375,
        );
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(width: 640, height: 960, nSamples: 1);

        final generationFuture = container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);
        final loadingState = container.read(imageGenerationNotifierProvider);
        final runId = loadingState.generationRunId;
        expect(runId, isNotNull);
        expect(loadingState.totalImages, 1);
        expect(loadingState.batchWidth, 640);
        expect(loadingState.batchHeight, 960);
        final placeholder = container
            .read(canvasFeedLayoutProvider)
            .items
            .single;
        expect(placeholder.group.key, 'run:$runId');
        expect(placeholder.isInFlight, true);
        await Future<void>.delayed(Duration.zero);
        controller.add(
          ImageStreamChunk.progress(
            progress: 0.4,
            previewImage: preview,
            inpaintPreviewPlacement: placement,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final streamingState = container.read(imageGenerationNotifierProvider);
        expect(streamingState.streamPreview, orderedEquals(preview));
        expect(streamingState.inpaintPreviewPlacement, same(placement));
        expect(streamingState.generationRunId, runId);
        expect(
          streamingState.streamPreviewSlots.single.previewBytes,
          orderedEquals(preview),
        );
        expect(
          streamingState.streamPreviewSlots.single.inpaintPreviewPlacement,
          same(placement),
        );
        expect(
          container.read(canvasFeedLayoutProvider).items.single.worldRect,
          placeholder.worldRect,
        );

        controller.add(ImageStreamChunk.complete(finalImage));
        await controller.close();
        await generationFuture;

        final completedState = container.read(imageGenerationNotifierProvider);
        expect(completedState.status, GenerationStatus.completed);
        expect(completedState.inpaintPreviewPlacement, isNull);
        expect(completedState.streamPreviewSlots, isEmpty);
        expect(completedState.currentImages.single.generationRunId, runId);
        expect(
          container.read(canvasFeedLayoutProvider).groups.single.key,
          'run:$runId',
        );
        expect(
          container.read(canvasFeedLayoutProvider).items.single.worldRect,
          placeholder.worldRect,
        );
      },
    );

    test(
      'V5 and infill skip the real pre-encoding entry and retain draft Vibes',
      () async {
        final api = MockNAIImageGenerationApiService();
        final enhancement = FakeNAIImageEnhancementApiService();
        final captured = <ImageParams>[];
        when(
          () => api.generateImage(any(), onProgress: any(named: 'onProgress')),
        ).thenAnswer((invocation) async {
          captured.add(invocation.positionalArguments.first as ImageParams);
          return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
        });
        when(() => api.generateImageStream(any())).thenAnswer(
          (_) => Stream.value(ImageStreamChunk.error('Streaming not allowed')),
        );
        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            naiImageEnhancementApiServiceProvider.overrideWithValue(
              enhancement,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        final paramsNotifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.addVibeReference(
          VibeReference(
            displayName: 'draft',
            vibeEncoding: '',
            rawImageData: _validImageBytes(width: 256, height: 256),
          ),
        );
        final draft = container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4;
        for (final model in [
          'nai-diffusion-5-full',
          'nai-diffusion-5-curated',
          'nai-diffusion-5-full-medium',
          'nai-diffusion-4-5-full',
        ]) {
          await container
              .read(imageGenerationNotifierProvider.notifier)
              .generate(
                container
                    .read(generationParamsNotifierProvider)
                    .copyWith(
                      model: model,
                      action: model.contains('4-5')
                          ? ImageGenerationAction.infill
                          : ImageGenerationAction.generate,
                    ),
              );
        }
        expect(captured, hasLength(4));
        expect(
          container.read(generationParamsNotifierProvider).vibeReferencesV4,
          draft,
        );
        expect(draft.single.enabled, isTrue);
        verifyNever(
          () => enhancement.encodeVibe(
            any(),
            model: any(named: 'model'),
            informationExtracted: any(named: 'informationExtracted'),
          ),
        );
      },
    );

    for (final edit in [
      'cancel',
      'strength',
      'extraction',
      'disable',
      'replace',
      'model',
    ]) {
      test('delayed Vibe encoding preserves draft changes: $edit', () async {
        final api = MockNAIImageGenerationApiService();
        final enhancement = FakeNAIImageEnhancementApiService();
        final started = Completer<void>();
        final release = Completer<String>();
        var calls = 0;
        when(() => api.cancelGeneration()).thenReturn(null);
        when(
          () => enhancement.encodeVibe(
            any(),
            model: any(named: 'model'),
            informationExtracted: any(named: 'informationExtracted'),
          ),
        ).thenAnswer((_) {
          calls++;
          if (!started.isCompleted) started.complete();
          return release.future;
        });
        when(() => api.generateImageStream(any())).thenAnswer(
          (_) => Stream.value(
            ImageStreamChunk.complete(_validImageBytes(width: 64, height: 64)),
          ),
        );
        container.dispose();
        container = ProviderContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            naiImageEnhancementApiServiceProvider.overrideWithValue(
              enhancement,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        final gen = container.read(imageGenerationNotifierProvider.notifier);
        final original = VibeReference(
          displayName: 'source',
          vibeEncoding: '',
          infoExtracted: 0.3,
          rawImageData: _validImageBytes(width: 64, height: 64),
          sourceType: VibeSourceType.rawImage,
        );
        notifier.updateModel('nai-diffusion-4-5-full');
        notifier.setVibeReferences([
          original,
          if (edit == 'cancel')
            original.copyWith(
              displayName: 'other',
              rawImageData: _validImageBytes(width: 65, height: 64),
            ),
        ]);
        final work = gen.generate(
          container.read(generationParamsNotifierProvider),
        );
        await started.future.timeout(const Duration(seconds: 5));
        switch (edit) {
          case 'cancel':
            gen.cancel();
            notifier.updateVibeReference(
              0,
              strength: 0.92,
              infoExtracted: 0.83,
            );
          case 'strength':
            notifier.updateVibeReference(0, strength: 0.92);
          case 'extraction':
            notifier.updateVibeReference(0, infoExtracted: 0.83);
          case 'disable':
            notifier.updateVibeReference(0, enabled: false);
          case 'replace':
            notifier.setVibeReferences([
              original.copyWith(
                rawImageData: _validImageBytes(width: 66, height: 64),
              ),
            ]);
          case 'model':
            notifier.updateModel('nai-diffusion-4-full');
        }
        final changed = container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .first;
        release.complete('encoded');
        await work;
        final after = container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .first;
        expect(calls, 1);
        if (edit == 'cancel') {
          verifyNever(() => api.generateImageStream(any()));
          expect(
            container.read(imageGenerationNotifierProvider).status,
            GenerationStatus.cancelled,
          );
        }
        if (edit == 'strength') {
          expect(after.strength, 0.92);
          expect(after.vibeEncoding, 'encoded');
        } else {
          expect(after, changed);
        }
        await notifier.flushPendingGenerationState();
      });
    }

    test('generate 会在请求前自动编码待编码 Vibe 并回写当前状态', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final mockEnhancementApiService = FakeNAIImageEnhancementApiService();
      ImageParams? capturedParams;

      when(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: any(named: 'model'),
          informationExtracted: any(named: 'informationExtracted'),
        ),
      ).thenAnswer((invocation) async {
        final model = invocation.namedArguments[#model] as String;
        final info = invocation.namedArguments[#informationExtracted] as double;
        return '$model|$info|encoded';
      });

      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((invocation) async {
        capturedParams = invocation.positionalArguments.first as ImageParams;
        return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
      });
      when(() => mockApiService.generateImageStream(any())).thenAnswer(
        (_) => Stream.value(ImageStreamChunk.error('Streaming not allowed')),
      );

      container.dispose();
      container = ProviderContainer(
        overrides: [
          groupedCanvasBatchesOverride,
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          naiImageEnhancementApiServiceProvider.overrideWithValue(
            mockEnhancementApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );

      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);

      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      final rawImage = _validImageBytes(width: 256, height: 256);
      paramsNotifier.addVibeReference(
        VibeReference(
          displayName: 'Pending Vibe',
          vibeEncoding: '',
          rawImageData: rawImage,
          thumbnail: rawImage,
          strength: 0.6,
          infoExtracted: 0.3,
          sourceType: VibeSourceType.rawImage,
        ),
      );

      final params = container.read(generationParamsNotifierProvider);
      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params);

      expect(capturedParams, isNotNull);
      expect(
        capturedParams!.vibeReferencesV4.single.vibeEncoding,
        '${params.model}|0.3|encoded',
      );
      expect(
        container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .single
            .vibeEncoding,
        '${params.model}|0.3|encoded',
      );
      verify(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: params.model,
          informationExtracted: 0.3,
        ),
      ).called(1);
    });

    test('已编码 Vibe 修改信息提取后，generate 会按新值自动重新编码', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final mockEnhancementApiService = FakeNAIImageEnhancementApiService();
      ImageParams? capturedParams;

      when(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: any(named: 'model'),
          informationExtracted: any(named: 'informationExtracted'),
        ),
      ).thenAnswer((invocation) async {
        final model = invocation.namedArguments[#model] as String;
        final info = invocation.namedArguments[#informationExtracted] as double;
        return '$model|$info|reencoded';
      });

      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((invocation) async {
        capturedParams = invocation.positionalArguments.first as ImageParams;
        return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
      });
      when(() => mockApiService.generateImageStream(any())).thenAnswer(
        (_) => Stream.value(ImageStreamChunk.error('Streaming not allowed')),
      );

      container.dispose();
      container = ProviderContainer(
        overrides: [
          groupedCanvasBatchesOverride,
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          naiImageEnhancementApiServiceProvider.overrideWithValue(
            mockEnhancementApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );

      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);

      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      final rawImage = _validImageBytes(width: 256, height: 256);
      paramsNotifier.addVibeReference(
        VibeReference(
          displayName: 'Imported Encoded Vibe',
          vibeEncoding: 'original-encoding',
          rawImageData: rawImage,
          thumbnail: rawImage,
          strength: 0.6,
          infoExtracted: 0.3,
          sourceType: VibeSourceType.naiv4vibe,
        ),
      );
      paramsNotifier.updateVibeReference(0, infoExtracted: 0.8);

      final params = container.read(generationParamsNotifierProvider);
      expect(params.vibeReferencesV4.single.vibeEncoding, isEmpty);

      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params);

      expect(capturedParams, isNotNull);
      expect(
        capturedParams!.vibeReferencesV4.single.vibeEncoding,
        '${params.model}|0.8|reencoded',
      );
      expect(
        container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .single
            .vibeEncoding,
        '${params.model}|0.8|reencoded',
      );
      verify(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: params.model,
          informationExtracted: 0.8,
        ),
      ).called(1);
    });

    test(
      'reentrant generate is rejected and keeps the active run identity',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final stream = StreamController<ImageStreamChunk>();
        var streamCalls = 0;
        addTearDown(() async {
          if (!stream.isClosed) await stream.close();
        });
        when(() => mockApiService.generateImageStream(any())).thenAnswer((_) {
          streamCalls++;
          return stream.stream;
        });
        when(() => mockApiService.cancelGeneration()).thenReturn(null);

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(prompt: 'first run', width: 512, height: 768);

        final first = notifier.generate(params);
        for (var i = 0; i < 200 && streamCalls == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(streamCalls, 1);
        final activeRun = container.read(imageGenerationNotifierProvider);
        final runId = activeRun.generationRunId;
        expect(runId, isNotNull);
        expect(activeRun.isGenerating, isTrue);

        // 在途期间第二个 generate 必须同步丢弃：
        // 不重复请求、不顶替 run、不向新调用方发出批次事件。
        final secondEvents = <GenerationBatchEvent>[];
        await notifier.generate(
          params.copyWith(prompt: 'second run'),
          onBatchEvent: secondEvents.add,
        );
        expect(secondEvents, isEmpty);
        expect(streamCalls, 1);
        final afterSecond = container.read(imageGenerationNotifierProvider);
        expect(afterSecond.generationRunId, runId);
        expect(afterSecond.isGenerating, isTrue);
        verifyNever(() => mockApiService.cancelGeneration());

        stream.add(
          ImageStreamChunk.complete(_validImageBytes(width: 512, height: 768)),
        );
        await stream.close();
        await first;
        expect(
          container.read(imageGenerationNotifierProvider).status,
          GenerationStatus.completed,
        );
      },
    );

    test(
      'generateForExplore returns null while another run is active',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final stream = StreamController<ImageStreamChunk>();
        var streamCalls = 0;
        addTearDown(() async {
          if (!stream.isClosed) await stream.close();
        });
        when(() => mockApiService.generateImageStream(any())).thenAnswer((_) {
          streamCalls++;
          return stream.stream;
        });
        when(() => mockApiService.cancelGeneration()).thenReturn(null);

        container.dispose();
        container = ProviderContainer(
          overrides: [
            groupedCanvasBatchesOverride,
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(prompt: 'main run', width: 512, height: 768);

        final first = notifier.generate(params);
        for (var i = 0; i < 200 && streamCalls == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(streamCalls, 1);
        final runId = container
            .read(imageGenerationNotifierProvider)
            .generationRunId;

        // 探索生成与主生成共用同一在途门禁。
        final exploreResult = await notifier.generateForExplore(
          params.copyWith(prompt: 'explore candidate'),
        );
        expect(exploreResult, isNull);
        expect(streamCalls, 1);
        expect(
          container.read(imageGenerationNotifierProvider).generationRunId,
          runId,
        );

        stream.add(
          ImageStreamChunk.complete(_validImageBytes(width: 512, height: 768)),
        );
        await stream.close();
        await first;
        expect(
          container.read(imageGenerationNotifierProvider).status,
          GenerationStatus.completed,
        );
      },
    );
  });
}

Uint8List _validImageBytes({required int width, required int height}) {
  return Uint8List.fromList(
    img.encodePng(img.Image(width: width, height: height)),
  );
}

Uint8List _validMaskBytes({required int width, required int height}) {
  final mask = img.Image(width: width, height: height);
  img.fill(mask, color: img.ColorRgb8(0, 0, 0));
  for (var y = 100; y < 180; y++) {
    for (var x = 200; x < 280; x++) {
      mask.setPixelRgb(x, y, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(mask));
}

Future<Uint8List> _buildImageWithEmbeddedMetadata({
  required int imageWidth,
  required int imageHeight,
  required int metadataWidth,
  required int metadataHeight,
  required String prompt,
  required String negativePrompt,
  required int seed,
  bool qualityToggle = false,
  int ucPreset = 3,
}) async {
  final params = ImageParams(
    prompt: prompt,
    negativePrompt: negativePrompt,
    width: metadataWidth,
    height: metadataHeight,
    seed: seed,
    qualityToggle: qualityToggle,
    ucPreset: ucPreset,
  );

  return ImageSaveUtils.rebuildImageBytesWithMetadata(
    imageBytes: _validImageBytes(width: imageWidth, height: imageHeight),
    params: params,
    actualSeed: seed,
  );
}
