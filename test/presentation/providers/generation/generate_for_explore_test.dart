import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/style_book_store.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/share_image_settings_provider.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_header.dart';
import 'package:nai_launcher/presentation/ui/style_lab/style_lab_page.dart';
import 'package:nai_launcher/presentation/wiring/style_lab_wiring.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_roll_coordinator.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';

import '../../../helpers/generation_drop_platform.dart';
import '../../../helpers/prompt_normalization_fixture.dart';
import '../krita/agent_bridge_draft_test.dart' show EmptyBlocks;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';

import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/prompt_block_storage.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

class MockNAIImageGenerationApiService extends Mock
    implements NAIImageGenerationApiService {}

class _MockPillRollCoordinator extends Mock implements PillRollCoordinator {}

class _Auth extends AuthNotifier {
  @override
  AuthState build() =>
      const AuthState(status: AuthStatus.authenticated, accountId: 'a');
  void useSecondAccount() => state = state.copyWith(accountId: 'b');
}

class _QuotaSettings extends ShareImageSettingsNotifier {
  @override
  ShareImageSettings build() => const ShareImageSettings();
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
        usage: OpusUsage(percent: 97),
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

void main() {
  late Directory hiveTempDir;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    registerFallbackValue(const ImageParams());
    hiveTempDir = await Directory.systemTemp.createTemp(
      'generate_for_explore_test_',
    );
    Hive.init(hiveTempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox(StorageKeys.historyBox);
    await Hive.openBox(StorageKeys.statisticsCacheBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (await hiveTempDir.exists()) {
      await hiveTempDir.delete(recursive: true);
    }
  });

  group('generateForExplore', () {
    late ProviderContainer container;
    late MockNAIImageGenerationApiService mockApiService;
    late TestSubscriptionNotifier subscriptionNotifier;

    ImageParams? capturedParams;
    final capturedRequests = <ImageParams>[];
    ImageParams? fallbackParams;
    var streamError = false;
    var streamUnsupported = false;
    var rollCalls = 0;
    void Function()? onStream;
    Map<int, String>? returnedEncodings;
    var storeNumber = 0;

    Future<StyleLabSession> openLab() async {
      final session = container.read(styleLabProvider);
      if (session.loading) {
        final ready = Completer<void>();
        void check() {
          if (!session.loading && !ready.isCompleted) ready.complete();
        }

        session.addListener(check);
        await ready.future.timeout(const Duration(seconds: 5));
        session.removeListener(check);
      }
      session.book!.active.add(StyleBlock('1', 'Ink', true, ['sample']));
      return session;
    }

    setUp(() async {
      capturedParams = null;
      capturedRequests.clear();
      fallbackParams = null;
      streamError = false;
      streamUnsupported = false;
      rollCalls = 0;
      onStream = null;
      returnedEncodings = null;
      mockApiService = MockNAIImageGenerationApiService();
      final rollCoordinator = _MockPillRollCoordinator();
      when(rollCoordinator.rollAllLanesAndSync).thenAnswer((_) {
        rollCalls++;
        return {};
      });

      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((invocation) async {
        if (!streamUnsupported) fail('non-stream fallback was not expected');
        fallbackParams = invocation.positionalArguments.first as ImageParams;
        return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
      });
      when(() => mockApiService.generateImageStream(any())).thenAnswer((
        invocation,
      ) {
        capturedParams = invocation.positionalArguments.first as ImageParams;
        capturedRequests.add(capturedParams!);
        onStream?.call();
        if (streamError || streamUnsupported) {
          return Stream<ImageStreamChunk>.fromIterable([
            ImageStreamChunk.error(
              streamUnsupported ? 'streaming is not allowed' : 'boom',
            ),
          ]);
        }
        return Stream<ImageStreamChunk>.fromIterable([
          for (var i = 0; i < capturedParams!.nSamples; i++)
            ImageStreamChunk.complete(
              _validImageBytes(width: 512, height: 768),
              sampleIndex: i,
              vibeEncodings: returnedEncodings,
            ),
        ]);
      });

      final directory = Directory('${hiveTempDir.path}/style-${++storeNumber}');
      container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith(_Auth.new),
          styleBookStoreProvider.overrideWith(
            (ref) async => StyleBookStore(directory),
          ),
          promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
          shareImageSettingsProvider.overrideWith(_QuotaSettings.new),
          kritaBridgeNotifierProvider.overrideWith(
            (ref) => KritaBridgeNotifier(persistEnabled: (_) {}),
          ),
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
          pillRollCoordinatorProvider.overrideWithValue(rollCoordinator),
        ],
      );
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(false);
      container.read(subscriptionNotifierProvider);
      subscriptionNotifier =
          container.read(subscriptionNotifierProvider.notifier)
              as TestSubscriptionNotifier;
    });

    tearDown(() async {
      container.dispose();
      await Hive.box(StorageKeys.settingsBox).clear();
      if (Hive.isBoxOpen(PromptBlockStorage.boxName)) {
        await Hive.box<String>(PromptBlockStorage.boxName).clear();
      }
    });

    test(
      'launch cleanup and page entry share one operation and planning replays all votes',
      () async {
        final store = await container.read(styleBookStoreProvider.future);
        final previous = StyleLibrary('restored', seed: 32700001);
        previous.add(
          StyleBlock('1', 'Ink', true, [
            for (var i = 0; i < 20; i++) 'artist$i',
          ]),
        );
        final old = StyleBook([previous], previous);
        StyleProposal propose(StyleLibrary lib) => StylePlanner.propose(
          lib.blocks,
          lib.history.map((f) => f.signal).toList(),
          lib.mode,
          lib.randomState,
          librarySeed: lib.seed,
        );
        for (var i = 0; i < 12; i++) {
          previous.present(
            propose(previous),
            old.scene,
            StyleImage.memory(_validImageBytes(width: 8, height: 8)),
            i,
            'test',
          );
          if (i.isEven) {
            previous.rate(
              previous.current!,
              i % 4 == 0 ? StyleVote.like : StyleVote.down,
            );
          }
        }
        final next = propose(previous);
        final expected = old.scene.request(next.signal).prompt;
        final withoutMemory = StylePlanner.propose(
          previous.blocks,
          [],
          previous.mode,
          previous.randomState,
          librarySeed: previous.seed,
        );
        expect(expected, isNot(old.scene.request(withoutMemory.signal).prompt));
        await StyleBookStore(store.directory).save(old);
        final starting = store.beginSession();
        final session = await openLab();
        await starting;
        final lib = session.book!.active;
        expect(lib.history, isEmpty);
        expect(lib.current, isNull);
        expect(lib.favoritesOnly, isFalse);
        expect(lib.liked, hasLength(3));
        expect(lib.learningHistory, hasLength(12));
        expect(capturedRequests, isEmpty);
        expect(await session.generate((_, _) async => true), isNull);
        expect(capturedRequests.single.prompt, expected);
        next.signal.shown = previous.clock + 1;
        expect(lib.current!.signal.toJson(), next.signal.toJson());
        expect(lib.cursor, next.randomState);
        await session.flush();
        await store.beginSession();
        await session.load();
        expect(session.book!.active, same(lib));
        expect((await store.load('test')).active.history, hasLength(1));
        final second = StyleBookStore(store.directory);
        await second.beginSession();
        final reopened = (await second.load('test')).active;
        expect(reopened.history, isEmpty);
        expect(reopened.learningHistory, hasLength(13));
        expect(reopened.liked, hasLength(3));
      },
    );

    test(
      'weighted trial survives request preparation, cancellation and reopening',
      () async {
        final session = await openLab();
        final book = session.book!;
        final lib = StyleLibrary('lab', seed: 32700001);
        book.libraries.add(lib);
        book.active = lib;
        for (final (start, n, artist) in [
          (0, 12, true),
          (8, 18, true),
          (26, 6, false),
          (32, 6, false),
          (38, 6, false),
        ]) {
          lib.add(
            StyleBlock('$start', 'group', artist, [
              for (var i = start; i < start + n; i++) 'item$i',
            ]),
          );
        }
        StyleProposal next(StyleLibrary library) => StylePlanner.propose(
          library.blocks,
          [for (final f in library.history) f.signal],
          library.mode,
          library.randomState,
          librarySeed: library.seed,
        );
        final sample = _validImageBytes(width: 8, height: 8);
        var proposal = next(lib);
        final group = RegExp(r'(?:1[0-9]|20)\.\d::item\d+, item\d+[^:]*::');
        while (lib.history.length < 100 &&
            !group.hasMatch(book.scene.recipe(proposal.signal))) {
          lib.present(
            proposal,
            book.scene,
            StyleImage.memory(sample),
            123,
            book.scene.recipe(proposal.signal),
          );
          proposal = next(lib);
        }
        final text = group
            .firstMatch(book.scene.recipe(proposal.signal))
            ?.group(0);
        expect(text, isNotNull);
        // Closing a numeric suffix directly would turn it into a prefix.
        expect(text, endsWith(' ::'));
        final count = lib.history.length;
        final before = container.read(generationParamsNotifierProvider);
        await session.generate((_, _) async => false);
        expect(lib.history, hasLength(count));
        expect(capturedRequests, isEmpty);
        expect(await session.generate((_, _) async => true), isNull);
        expect(capturedRequests.single.prompt, contains(text!));
        expect(capturedRequests.single.nSamples, 1);
        expect(lib.history, hasLength(count + 1));
        expect(lib.current!.signal.isTrial, isTrue);
        expect(
          lib.current!.signal.tokens(false),
          proposal.signal.tokens(false),
        );
        lib.rate(lib.current!, StyleVote.like);
        await session.save();
        final stored = await container.read(styleBookStoreProvider.future);
        final reopened = (await stored.load('fallback')).active;
        expect(reopened.current!.signal.toJson(), lib.current!.signal.toJson());
        expect(next(reopened).signal.toJson(), next(lib).signal.toJson());
        expect(capturedRequests, hasLength(1));
        expect(container.read(generationParamsNotifierProvider), same(before));
      },
    );

    test(
      'one manual draw commits once, votes and refused costs never submit',
      () async {
        final session = await openLab();
        final book = session.book!;
        final lib = book.active;
        final before = container.read(imageGenerationNotifierProvider);
        final cursor = lib.randomState;
        await session.generate((_, _) async => false);
        expect(capturedRequests, isEmpty);
        expect(lib.randomState, cursor);
        final pending = session.generate((cost, model) async {
          expect(model, book.scene.params.model);
          expect(cost, greaterThanOrEqualTo(0));
          return true;
        });
        expect(session.busy, isTrue);
        await session.generate((_, _) async => fail('duplicate confirmation'));
        expect(await pending, isNull);
        expect(lib.history, hasLength(1));
        expect(capturedRequests.single.prompt, contains('artist:sample'));
        expect(capturedRequests.single.nSamples, 1);
        expect(lib.current!.seed, capturedRequests.single.seed);
        lib.rate(lib.current!, StyleVote.like);
        await session.save();
        expect(capturedRequests, hasLength(1));
        expect(container.read(imageGenerationNotifierProvider), same(before));
        final stored = await container.read(styleBookStoreProvider.future);
        expect((await stored.load('unused')).active.liked, hasLength(1));
        expect(rollCalls, 0);
      },
    );

    test(
      'cancel, failure and account switch do not commit a style proposal',
      () async {
        final session = await openLab();
        final library = session.book!.active;
        final cursor = library.randomState;
        final before = container.read(imageGenerationNotifierProvider);
        onStream = session.cancel;
        await session.generate((_, _) async => true);
        expect(
          container.read(styleGenerationProvider).status,
          GenerationStatus.cancelled,
        );
        onStream = null;
        streamError = true;
        expect(await session.generate((_, _) async => true), isNotEmpty);
        streamError = false;
        onStream = (container.read(authNotifierProvider.notifier) as _Auth)
            .useSecondAccount;
        await session.generate((_, _) async => true);
        expect(
          container.read(styleGenerationProvider).status,
          GenerationStatus.cancelled,
        );
        expect(capturedRequests, hasLength(3));
        expect(session.busy, isFalse);
        expect(library.history, isEmpty);
        expect(library.randomState, cursor);
        expect(container.read(imageGenerationNotifierProvider), same(before));
        expect(await session.generate((_, _) async => true), isNull);
        expect(library.history, hasLength(1));
        expect(capturedRequests.map((p) => p.prompt).toSet(), hasLength(1));
        await session.save();
      },
    );

    testWidgets(
      'live style route uses the scene model and steps for quota only',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1440, 900);
        addTearDown(t.view.reset);
        prepareGenerationDropTestPlatform();
        final session = (await t.runAsync(openLab))!;
        final book = session.book!;
        final draft = container.read(generationParamsNotifierProvider);
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: StyleLabWiring()),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(StyleLabPage), findsOneWidget);
        GenQuotaCapsule quota() => t.widget(find.byType(GenQuotaCapsule));
        expect(quota().quota.showsBattery, isTrue);
        expect(quota().quota.battery?.active, 97);
        expect(quota().quota.anlas, 10000);
        book.scene = book.scene.withParams(
          book.scene.params.copyWith(
            model: ImageModels.animeDiffusionV45Full,
            steps: 38,
          ),
        );
        await t.runAsync(session.save);
        await t.pumpAndSettle();
        expect(quota().quota.showsBattery, isFalse);
        expect(quota().steps, 38);
        expect(quota().cost, greaterThan(0));
        expect(container.read(generationParamsNotifierProvider), same(draft));
        expect(capturedRequests, isEmpty);
        await t.pumpWidget(const SizedBox());
        await t.pumpAndSettle();
      },
    );

    test(
      'Vibe encodings in the response only update the style scene',
      () async {
        final session = await openLab();
        final book = session.book!;
        final main = container.read(generationParamsNotifierProvider);
        book.scene = const StyleScene(
          ImageParams(
            model: ImageModels.animeDiffusionV45Full,
            vibeReferencesV4: [
              VibeReference(
                displayName: 'ink',
                vibeEncoding: 'old',
                encodingModel: ImageModels.animeDiffusionV45Full,
              ),
            ],
          ),
        );
        returnedEncodings = {0: 'cached'};
        expect(await session.generate((_, _) async => true), isNull);
        expect(
          capturedRequests.single.vibeReferencesV4.single.vibeEncoding,
          'old',
        );
        expect(
          book.scene.params.vibeReferencesV4.single.vibeEncoding,
          'cached',
        );
        expect(container.read(generationParamsNotifierProvider), same(main));
        await session.save();
      },
    );

    test(
      'style snapshot owns its result, characters, presets and in-flight gate',
      () async {
        final main = container.read(imageGenerationNotifierProvider.notifier);
        final lab = container.read(styleGenerationProvider.notifier);
        final original = main.registerSourceImage(
          _validImageBytes(width: 64, height: 64),
        );
        final before = container.read(imageGenerationNotifierProvider);
        final draft = container.read(generationParamsNotifierProvider);
        const params = ImageParams(
          prompt: 'sky, artist:sample',
          negativePrompt: 'rain',
          seed: 123,
          nSamples: 4,
          qualityToggle: false,
          ucPreset: 3,
          characters: [
            CharacterPrompt(prompt: 'red coat', negativePrompt: 'gloves'),
          ],
        );
        final pending = lab.generateStyleSnapshot(params, onPrepared: (_) {});
        expect(container.read(styleGenerationProvider).isGenerating, isTrue);
        expect(await main.generateForExplore(params), isNull);
        final result = await pending;
        expect(result?.seed, 123);
        final request = capturedRequests.single;
        expect(request.nSamples, 1);
        expect(request.characters.single.prompt, contains('red coat'));
        expect(request.negativePrompt, contains('rain'));
        expect(request.qualityToggle, isFalse);
        expect(request.ucPreset, 3);
        expect(container.read(imageGenerationNotifierProvider), same(before));
        expect(before.currentImages.single, same(original));
        expect(container.read(generationParamsNotifierProvider), same(draft));
        expect(rollCalls, 0);
        expect(subscriptionNotifier.refreshBalanceCallCount, greaterThan(0));
      },
    );

    test(
      'main generation blocks exploration and exploration errors stay local',
      () async {
        final main = container.read(imageGenerationNotifierProvider.notifier);
        final lab = container.read(styleGenerationProvider.notifier);
        const params = ImageParams(prompt: 'sea', seed: 87);
        final pending = main.generateForExplore(params);
        expect(
          await lab.generateStyleSnapshot(params, onPrepared: (_) {}),
          isNull,
        );
        expect(await pending, isNotNull);
        expect(capturedRequests, hasLength(1));
        final before = container.read(imageGenerationNotifierProvider);
        streamError = true;
        expect(
          await lab.generateStyleSnapshot(params, onPrepared: (_) {}),
          isNull,
        );
        expect(container.read(imageGenerationNotifierProvider), same(before));
        expect(
          container.read(styleGenerationProvider).errorMessage,
          isNotEmpty,
        );
      },
    );

    for (final autoFormat in [false, true]) {
      for (final sdAutoConvert in [false, true]) {
        for (final entry in ['explore', 'single', 'batch']) {
          test(
            '$entry freezes gated prompts: format=$autoFormat SD=$sdAutoConvert',
            () async {
              final params = await configurePromptNormalization(
                container,
                autoFormat: autoFormat,
                sdAutoConvert: sdAutoConvert,
              );
              final charactersBefore = container.read(
                characterPromptNotifierProvider,
              );
              final lane = container.read(
                pillWorkspaceProvider(PillScopes.main).notifier,
              );
              lane.syncFromPlainText(params.prompt);
              final documentBefore = container
                  .read(pillWorkspaceProvider(PillScopes.main))
                  .document;
              final notifier = container.read(
                imageGenerationNotifierProvider.notifier,
              );
              if (entry == 'explore') {
                expect(await notifier.generateForExplore(params), isNotNull);
              } else {
                await notifier.generate(
                  params,
                  imagesPerRequestOverride: entry == 'batch' ? 3 : 1,
                );
              }
              expectNormalizedPromptParams(
                capturedRequests.single,
                samples: entry == 'batch' ? 3 : 1,
                autoFormat: autoFormat,
                sdAutoConvert: sdAutoConvert,
              );
              expect(
                container.read(generationParamsNotifierProvider).prompt,
                normalizationPrompt,
              );
              expect(
                container.read(generationParamsNotifierProvider).negativePrompt,
                normalizationNegative,
              );
              expect(
                container.read(characterPromptNotifierProvider),
                charactersBefore,
              );
              expect(
                container.read(pillWorkspaceProvider(PillScopes.main)).document,
                documentBefore,
              );
              expect(rollCalls, entry == 'single' ? 1 : 0);
              expect(
                container.read(imageGenerationNotifierProvider).status,
                GenerationStatus.completed,
              );
            },
          );
        }
      }
    }

    for (final entry in ['explore', 'single', 'batch']) {
      test(
        '$entry preserves alias, fixed-tag and custom-preset composition',
        () async {
          final params = await configurePromptComposition(container);
          final notifier = container.read(
            imageGenerationNotifierProvider.notifier,
          );
          if (entry == 'explore') {
            expect(await notifier.generateForExplore(params), isNotNull);
          } else {
            await notifier.generate(
              params,
              imagesPerRequestOverride: entry == 'batch' ? 2 : 1,
            );
          }
          expect(capturedRequests.single.nSamples, entry == 'batch' ? 2 : 1);
          expectComposedPromptParams(capturedRequests.single);
          expect(
            container.read(generationParamsNotifierProvider).prompt,
            '<lighting>，blue eyes',
          );
        },
      );
    }

    test(
      'one multi-image request shares a normalized prompt and covers all slots',
      () async {
        final params = await configurePromptNormalization(
          container,
          autoFormat: true,
          sdAutoConvert: true,
        );
        final events = <GenerationBatchEvent>[];
        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(
              params,
              imagesPerRequestOverride: 3,
              onBatchEvent: events.add,
            );
        final request = capturedRequests.single;
        expectNormalizedPromptParams(
          request,
          samples: 3,
          autoFormat: true,
          sdAutoConvert: true,
        );
        expect(rollCalls, 0);
        expect(events.map((e) => (e.kind, e.slotStart, e.slotCount)), [
          (GenerationBatchEventKind.start, 1, 3),
          (GenerationBatchEventKind.complete, 1, 3),
        ]);
        expect(events.last.images.map((image) => image.batchIndex), [0, 1, 2]);
      },
    );

    test(
      'stream fallback reuses frozen prompts after UI and settings change',
      () async {
        final params = await configurePromptNormalization(
          container,
          autoFormat: true,
          sdAutoConvert: true,
        );
        streamUnsupported = true;
        onStream = () {
          container.read(autoFormatPromptSettingsProvider.notifier).set(false);
          container
              .read(sdSyntaxAutoConvertSettingsProvider.notifier)
              .set(false);
          container
              .read(generationParamsNotifierProvider.notifier)
              .updatePrompt('later，draft');
          final chars = container.read(characterPromptNotifierProvider);
          container
              .read(characterPromptNotifierProvider.notifier)
              .updateCharacter(
                chars.characters.first.copyWith(prompt: 'later character'),
              );
        };
        final result = await container
            .read(imageGenerationNotifierProvider.notifier)
            .generateForExplore(params);
        expect(result, isNotNull);
        expect(fallbackParams, same(capturedRequests.single));
        expectNormalizedPromptParams(
          fallbackParams!,
          autoFormat: true,
          sdAutoConvert: true,
        );
        expect(rollCalls, 0);
      },
    );

    test(
      'returns materialized seed and image, bypasses batch branch',
      () async {
        // 即使 imagesPerRequest>1，探索入口也必须走单张路径。
        container.read(imagesPerRequestProvider.notifier).set(3);
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(prompt: '1girl', width: 512, height: 768, nSamples: 5);

        final result = await container
            .read(imageGenerationNotifierProvider.notifier)
            .generateForExplore(params);

        expect(result, isNotNull);
        // nSamples 强制 1（批次分支会共享提示词，探索不能走）。
        expect(capturedParams!.nSamples, 1);
        // 随机种子已实体化：结果 seed = 实际请求 seed，且非 -1。
        expect(capturedParams!.seed, isNot(-1));
        expect(result!.seed, capturedParams!.seed);
        expect(result.imageBytes, isNotEmpty);
        expect(result.imageWidth, 512);
        expect(result.imageHeight, 768);
        expect(result.elapsedMs, greaterThanOrEqualTo(0));
        // 自动保存关闭时 filePath 为 null（runner 用字节直写兜底）。
        expect(result.filePath, isNull);

        final state = container.read(imageGenerationNotifierProvider);
        expect(state.status, GenerationStatus.completed);
        expect(state.currentImages, hasLength(1));
        expect(subscriptionNotifier.refreshBalanceCallCount, 1);
      },
    );

    test('failure returns null and leaves error in state', () async {
      streamError = true;
      final params = container
          .read(generationParamsNotifierProvider)
          .copyWith(prompt: 'fail me');

      final result = await container
          .read(imageGenerationNotifierProvider.notifier)
          .generateForExplore(params);

      expect(result, isNull);
      final state = container.read(imageGenerationNotifierProvider);
      expect(state.status, GenerationStatus.error);
      expect(state.errorMessage, contains('boom'));
      // 失败不记账但照常计划余额刷新。
      expect(subscriptionNotifier.refreshBalanceCallCount, 1);
    });
  });
}

Uint8List _validImageBytes({required int width, required int height}) {
  return Uint8List.fromList(
    img.encodePng(img.Image(width: width, height: height)),
  );
}
