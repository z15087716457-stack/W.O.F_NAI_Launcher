import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_generation_binding.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/ui/gen/creator_sequence_controller.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';

import '../../helpers/fake_local_gallery_service.dart';
import '../providers/generation/generate_for_explore_test.dart'
    show MockNAIImageGenerationApiService, TestSubscriptionNotifier;
import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryDraftSettings, MemoryCharacters, EmptyBlocks;
import 'generation_backend_test.dart'
    show MemoryGenerationPlatform, SwitchingAuth;

class _Billing extends TestSubscriptionNotifier {
  bool verified = true;
  Completer<bool>? pending;
  void charge() => state = const SubscriptionState.loaded(
    UserSubscription(
      tier: 0,
      trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 9999),
    ),
  );
  @override
  Future<bool> refreshBalance() => pending?.future ?? Future.value(verified);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late ProviderContainer scope;
  late _Billing billing;
  late MemoryGenerationPlatform platform;
  late SwitchingAuth auth;
  late GenerationBackend backend;
  final requests = <ImageParams>[];
  late MockNAIImageGenerationApiService api;
  setUpAll(() => registerFallbackValue(const ImageParams()));
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('studio_creator_test_');
    Hive.init(dir.path);
    for (final box in [
      StorageKeys.settingsBox,
      StorageKeys.historyBox,
      StorageKeys.statisticsCacheBox,
    ]) {
      await Hive.openBox(box);
    }
    await LocalStorageService().setImageSavePath(dir.path);
    expect(LocalStorageService().getImageSavePath(), dir.path);
    requests.clear();
    platform = MemoryGenerationPlatform();
    api = MockNAIImageGenerationApiService();
    when(() => api.generateImageStream(any())).thenAnswer((call) {
      requests.add(call.positionalArguments.single as ImageParams);
      final pixels = img.Image(width: 512, height: 768);
      return Stream.value(
        ImageStreamChunk.complete(
          Uint8List.fromList(img.encodePng(pixels)),
          sampleIndex: 0,
        ),
      );
    });
    scope = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
        characterPromptRepositoryProvider.overrideWithValue(MemoryCharacters()),
        promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
        naiImageGenerationApiServiceProvider.overrideWithValue(api),
        authNotifierProvider.overrideWith(() => auth = SwitchingAuth()),
        subscriptionNotifierProvider.overrideWith(() => billing = _Billing()),
        generationPlatformProvider.overrideWithValue(platform),
        kritaBridgeNotifierProvider.overrideWith(
          (ref) => KritaBridgeNotifier(persistEnabled: (_) {}),
        ),
        galleryServiceProvider.overrideWith(
          () => FakeGalleryServiceNotifier(FakeLocalGalleryService([])),
        ),
      ],
    );
    await scope.read(promptBlockLibraryNotifierProvider.future);
    await scope
        .read(imageSaveSettingsNotifierProvider.notifier)
        .setAutoSave(false);
    scope
        .read(generationParamsNotifierProvider.notifier)
        .updatePromptImmediately('night, sky');
    backend = scope.read(generationBackendProvider);
  });
  tearDown(() async {
    scope.dispose();
    await Hive.close();
    await dir.delete(recursive: true);
  });
  Future<CreatorSession?> start({bool confirm = true}) async {
    final quote = backend.singleQuote();
    return backend.openSeries(
      plan: const CreatorPlan(count: 2),
      unitCost: quote,
      confirm: (n) async {
        expect(n, 2 * quote);
        return confirm;
      },
      alive: () => true,
    );
  }

  test('Vibe encoding is authorized once for the entire series', () async {
    final params = scope.read(generationParamsNotifierProvider.notifier);
    params.updateSteps(20);
    params.updateSize(832, 1216);
    params.setVibeReferences([
      VibeReference(
        displayName: 'pending',
        vibeEncoding: '',
        rawImageData: Uint8List.fromList(
          img.encodePng(img.Image(width: 64, height: 64)),
        ),
      ),
    ]);
    final quote = backend.singleQuote();
    expect(quote, 2);
    int? approved;
    final session = await backend.openSeries(
      plan: const CreatorPlan(count: 20),
      unitCost: quote,
      alive: () => true,
      confirm: (cost) async {
        approved = cost;
        return false;
      },
    );
    expect(approved, 2);
    expect(session, isNull);
    expect(requests, isEmpty);
  });

  for (final code in [401, 402, 429]) {
    test(
      'terminal $code following a completed frame preserves that image and stops subsequent sends',
      () async {
        var sends = 0;
        final png = Uint8List.fromList(
          img.encodePng(img.Image(width: 512, height: 768)),
        );
        when(() => api.generateImageStream(any())).thenAnswer((_) {
          sends++;
          return Stream.fromIterable([
            ImageStreamChunk.complete(png, sampleIndex: 0),
            ImageStreamChunk.error('API_ERROR_$code'),
          ]);
        });
        final series = (await start())!;
        for (var i = 0; i < 2; i++) {
          await expectLater(
            series.next(() => true),
            throwsA(
              isA<StateError>().having(
                (e) => e.message,
                'status',
                contains('$code'),
              ),
            ),
          );
        }
        final generation = scope.read(imageGenerationNotifierProvider);
        expect(generation.status, GenerationStatus.error);
        expect(generation.history, hasLength(1));
        expect(File(generation.history.single.filePath!).existsSync(), isTrue);
        expect(sends, 1);
        series.close();
      },
    );
  }

  test('Agent cannot claim the gap between creator frames', () async {
    final check = Provider<bool Function()>(
      (ref) =>
          () => naiAgentGenerationBusy(ref),
    );
    final busy = scope.read(check);
    expect(busy(), isFalse);
    final series = (await start())!;
    expect(busy(), isTrue);
    await series.next(() => true);
    expect(scope.read(imageGenerationNotifierProvider).isGenerating, isFalse);
    expect(busy(), isTrue);
    await series.next(() => true);
    series.close();
    expect(busy(), isFalse);
    expect(requests, hasLength(2));
  });

  test(
    'frozen one-at-a-time requests actually save before returning, without changing the draft',
    () async {
      final series = (await start())!;
      expect(platform.backups.length, 1);
      await series.next(() => true);
      final first = scope
          .read(imageGenerationNotifierProvider)
          .currentImages
          .single;
      expect(first.filePath, startsWith(dir.path));
      expect(await File(first.filePath!).exists(), isTrue);
      scope
          .read(generationParamsNotifierProvider.notifier)
          .updatePromptImmediately('new prompt');
      await series.next(() => true);
      expect(requests.length, 2);
      expect(requests.first.nSamples, 1);
      expect(requests.first.seed, greaterThanOrEqualTo(0));
      expect(requests.first.seed, isNot(requests.last.seed));
      expect(requests.first.copyWith(seed: requests.last.seed), requests.last);
      expect(scope.read(generationParamsNotifierProvider).prompt, 'new prompt');
      expect(scope.read(imageSaveSettingsNotifierProvider).autoSave, isFalse);
      // Even a caller bypassing the timer cannot exceed the approved plan.
      await expectLater(series.next(() => true), throwsStateError);
      expect(requests, hasLength(2));
      expect(
        dir
            .listSync(recursive: true)
            .where((e) => e.path.endsWith('.png'))
            .length,
        2,
      );
      series.close();
    },
  );
  test(
    'cancelled confirmation, balance failures and account changes send no requests',
    () async {
      expect(await start(confirm: false), isNull);
      expect(platform.backups, isEmpty);
      final series = (await start())!;
      billing.verified = false;
      await expectLater(series.next(() => true), throwsStateError);
      billing.verified = true;
      auth.changeAccount();
      await expectLater(series.next(() => true), throwsStateError);
      series.close();
      expect(requests, isEmpty);
    },
  );
  test(
    'stop while checking the next price cannot submit a late image',
    () async {
      final series = (await start())!;
      billing.pending = Completer<bool>();
      final pending = series.next(() => true);
      series.close();
      billing.pending!.complete(true);
      await expectLater(pending, throwsStateError);
      expect(requests, isEmpty);
    },
  );
  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 500 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(condition(), isTrue);
  }

  Future<void> blockFolder() async {
    final file = File('${dir.path}/not-a-folder');
    await file.writeAsString('not a directory');
    await LocalStorageService().setImageSavePath(file.path);
  }

  test(
    'two save failures retry the same paid frame without spending a third request',
    () async {
      backend.singleQuote();
      billing.charge();
      expect(backend.singleQuote(), greaterThan(0));
      await blockFolder();
      final c = CreatorSequenceController();
      addTearDown(c.dispose);
      c.start(
        const CreatorPlan(count: 2, delay: 1, spread: 0),
        (await start())!,
      );
      await until(() => c.paused);
      expect(c.retrySave, isTrue);
      expect(c.done, 0);
      final original = scope
          .read(imageGenerationNotifierProvider)
          .currentImages
          .single;
      expect(original.filePath, isNull);
      expect(requests, hasLength(1));
      final frozen = UnifiedMetadataParser.parseFromImageBytes(
        original.bytes,
      ).metadata!;
      expect(frozen.seed, requests.first.seed);
      expect(frozen.prompt, contains('night, sky'));
      scope
          .read(generationParamsNotifierProvider.notifier)
          .updatePromptImmediately('draft changed during retry');
      c.togglePause();
      await until(() => c.paused);
      expect(c.retrySave, isTrue);
      expect(requests, hasLength(1));
      await LocalStorageService().setImageSavePath(dir.path);
      billing.verified = false; // A disk retry must not depend on the network.
      c.togglePause();
      await until(() => c.done == 1 || c.paused);
      expect(c.retrySave, isFalse);
      expect(c.paused, isFalse);
      expect(requests, hasLength(1));
      final saved = scope
          .read(imageGenerationNotifierProvider)
          .currentImages
          .single;
      expect(saved.id, original.id);
      expect(saved.bytes, original.bytes);
      expect(saved.bytes, same(original.bytes));
      expect(await File(saved.filePath!).readAsBytes(), original.bytes);
      expect(
        scope.read(imageGenerationNotifierProvider).failedSaveIds,
        isEmpty,
      );
      expect(saved.filePath, endsWith('-${requests.first.seed}.png'));
      expect(File(saved.filePath!).existsSync(), isTrue);
      billing.verified = true;
      await until(() => !c.running || c.paused);
      expect(c.done, 2);
      expect(c.running, isFalse);
      expect(requests, hasLength(2));
      expect(scope.read(imageGenerationNotifierProvider).history, hasLength(2));
      expect(
        dir.listSync(recursive: true).where((e) => e.path.endsWith('.png')),
        hasLength(2),
      );
    },
  );

  test(
    'manual pause during an in-flight frame still reports a disk error',
    () async {
      await blockFolder();
      final stream = StreamController<ImageStreamChunk>();
      final sent = Completer<void>();
      when(() => api.generateImageStream(any())).thenAnswer((_) {
        sent.complete();
        return stream.stream;
      });
      final c = CreatorSequenceController();
      addTearDown(c.dispose);
      c.start(const CreatorPlan(count: 2), (await start())!);
      await sent.future.timeout(const Duration(seconds: 5));
      c.togglePause();
      stream.add(
        ImageStreamChunk.complete(
          Uint8List.fromList(img.encodePng(img.Image(width: 512, height: 768))),
          sampleIndex: 0,
        ),
      );
      await stream.close();
      await until(() => !c.submitting);
      expect(c.paused, isTrue);
      expect(c.error, isNotEmpty);
      expect(c.retrySave, isTrue);
      expect(c.done, 0);
      verify(() => api.generateImageStream(any())).called(1);
      c.stop();
    },
  );

  test(
    'pause during preflight does not show a spurious error or spend a request',
    () async {
      final series = (await start())!;
      billing.pending = Completer<bool>();
      final c = CreatorSequenceController();
      addTearDown(c.dispose);
      c.start(const CreatorPlan(count: 2), series);
      c.togglePause();
      billing.pending!.complete(true);
      await until(() => !c.submitting);
      expect(c.paused, isTrue);
      expect(c.error, isNull);
      expect(requests, isEmpty);
      c.stop();
    },
  );

  test('closing the panel cancels only its in-flight single frame', () async {
    final stream = StreamController<ImageStreamChunk>();
    final sent = Completer<void>();
    when(() => api.generateImageStream(any())).thenAnswer((_) {
      sent.complete();
      return stream.stream;
    });
    final series = (await start())!;
    final controller = CreatorSequenceController()
      ..start(const CreatorPlan(count: 2), series);
    await sent.future.timeout(const Duration(seconds: 5));
    expect(scope.read(imageGenerationNotifierProvider).isGenerating, isTrue);
    controller.dispose();
    expect(controller.running, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(scope.read(imageGenerationNotifierProvider).isGenerating, isFalse);
    verify(() => api.cancelGeneration()).called(1);
    await stream.close();
    await Future<void>.delayed(Duration.zero);
    verify(() => api.generateImageStream(any())).called(1);
    expect(controller.done, 0);
    expect(dir.listSync().where((e) => e.path.endsWith('.png')), isEmpty);
  });

  test('loss of free quota blocks the next frame before submit', () async {
    expect(backend.singleQuote(), 0);
    final series = (await start())!;
    billing.charge();
    expect(backend.singleQuote(), greaterThan(0));
    await expectLater(series.next(() => true), throwsStateError);
    expect(requests, isEmpty);
    series.close();
  });
}
