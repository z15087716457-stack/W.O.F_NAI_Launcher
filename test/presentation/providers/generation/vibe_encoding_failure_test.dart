import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:msgpack_dart/msgpack_dart.dart' as msgpack;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/generation_failure.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/network/request_builders/nai_image_request_builder.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  final pngBytes = Uint8List.fromList(
    img.encodePng(img.Image(width: 64, height: 64)),
  );
  final pngBytesAlt = Uint8List.fromList(
    img.encodePng(img.Image(width: 65, height: 64)),
  );
  final pngBytesThird = Uint8List.fromList(
    img.encodePng(img.Image(width: 66, height: 64)),
  );

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('vibe_encoding_failure_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tempDir.path,
        );
    Hive.init(tempDir.path);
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
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Hive.box(StorageKeys.settingsBox).clear();
    await Hive.box(StorageKeys.historyBox).clear();
    await Hive.box(StorageKeys.statisticsCacheBox).clear();
  });

  VibeReference rawVibe(
    String name,
    Uint8List bytes, {
    double strength = 0.6,
    double infoExtracted = 0.3,
    bool enabled = true,
  }) => VibeReference(
    displayName: name,
    vibeEncoding: '',
    rawImageData: bytes,
    thumbnail: bytes,
    strength: strength,
    infoExtracted: infoExtracted,
    enabled: enabled,
    sourceType: VibeSourceType.rawImage,
  );

  ({
    ProviderContainer container,
    _RecordingAdapter adapter,
    _ScriptedEnhancementService enhancement,
    _CountingSubscriptionNotifier subscription,
  })
  createWiredContainer({
    required Future<String> Function(
      Uint8List image, {
      required String model,
      required double informationExtracted,
      required int callNumber,
    })
    onEncode,
  }) {
    final adapter = _RecordingAdapter(pngBytes);
    final dio = Dio()..httpClientAdapter = adapter;
    final enhancement = _ScriptedEnhancementService(onEncode);
    final apiService = NAIImageGenerationApiService(
      dio,
      enhancement,
      NaiApiEndpointService(),
    );
    final storage = _MemoryVibeStorage();
    final subscription = _CountingSubscriptionNotifier();

    final container = ProviderContainer(
      overrides: [
        naiImageGenerationApiServiceProvider.overrideWithValue(apiService),
        naiImageEnhancementApiServiceProvider.overrideWithValue(enhancement),
        vibeLibraryStorageServiceProvider.overrideWithValue(storage),
        localGalleryNotifierProvider.overrideWith(_NoopGalleryNotifier.new),
        subscriptionNotifierProvider.overrideWith(() => subscription),
      ],
    );

    // The desktop app has a mounted subscription. Without it the generator
    // intentionally avoids initializing account services just to refresh.
    container.read(subscriptionNotifierProvider);
    return (
      container: container,
      adapter: adapter,
      enhancement: enhancement,
      subscription: subscription,
    );
  }

  group('B14 generation wiring (preprocessing + real API service)', () {
    test(
      'timeout on enabled vibe aborts generation with one encode attempt and zero image requests',
      () async {
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async {
                throw TimeoutException('offline injected timeout');
              },
        );
        addTearDown(wired.container.dispose);

        await wired.container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await wired.container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);
        paramsNotifier.setVibeReferences([rawVibe('pending', pngBytes)]);

        final gen = wired.container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final events = <GenerationBatchEvent>[];
        await gen.generate(
          wired.container.read(generationParamsNotifierProvider),
          onBatchEvent: events.add,
        );
        expect(events.single.kind, GenerationBatchEventKind.complete);
        expect(
          events.single.error.toString(),
          contains('offline injected timeout'),
        );
        expect(events.single.images, isEmpty);

        final state = wired.container.read(imageGenerationNotifierProvider);
        expect(wired.enhancement.callCount, 1);
        expect(wired.adapter.requests, isEmpty);
        expect(state.status, GenerationStatus.error);
        expect(state.errorMessage, isNotNull);
        expect(state.errorMessage, contains('offline injected timeout'));
        expect(paramsNotifier.vibeEncodingCacheSize, 0);
        // Encoding and generation each schedule a debounced balance refresh.
        expect(wired.subscription.refreshCount, 2);
        expect(gen.lastRequest, isNull);
      },
    );

    test(
      'positive control: successful vibe encode sends one request carrying the encoded reference',
      () async {
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async => 'encoded-ok',
        );
        addTearDown(wired.container.dispose);

        await wired.container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await wired.container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);
        paramsNotifier.setVibeReferences([rawVibe('ok', pngBytes)]);

        final gen = wired.container.read(
          imageGenerationNotifierProvider.notifier,
        );
        await gen.generate(
          wired.container.read(generationParamsNotifierProvider),
        );

        final state = wired.container.read(imageGenerationNotifierProvider);
        expect(wired.enhancement.callCount, 1);
        expect(wired.adapter.requests, hasLength(1));
        final params =
            wired.adapter.requests.single['parameters'] as Map<String, dynamic>;
        expect(params['reference_image_multiple'], ['encoded-ok']);
        expect(state.status, GenerationStatus.completed);
        expect(
          wired.container
              .read(generationParamsNotifierProvider)
              .vibeReferencesV4
              .single
              .vibeEncoding,
          'encoded-ok',
        );
      },
    );

    test(
      'partial failure preserves completed encoding, skips later vibes, and reuses cached encoding after removing failed item',
      () async {
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async {
                if (callNumber == 1) return 'enc-0';
                throw TimeoutException('second vibe timed out');
              },
        );
        addTearDown(wired.container.dispose);

        await wired.container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await wired.container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);
        paramsNotifier.setVibeReferences([
          rawVibe('first', pngBytes),
          rawVibe('second', pngBytesAlt),
          rawVibe('third', pngBytesThird),
        ]);

        final gen = wired.container.read(
          imageGenerationNotifierProvider.notifier,
        );
        await gen.generate(
          wired.container.read(generationParamsNotifierProvider),
        );

        expect(wired.enhancement.callCount, 2);
        expect(wired.adapter.requests, isEmpty);
        expect(
          wired.container.read(imageGenerationNotifierProvider).status,
          GenerationStatus.error,
        );

        final afterFail = wired.container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4;
        expect(afterFail[0].vibeEncoding, 'enc-0');
        expect(afterFail[0].encodingModel, ImageModels.animeDiffusionV45Full);
        expect(afterFail[1].vibeEncoding, isEmpty);
        expect(afterFail[2].vibeEncoding, isEmpty);
        expect(paramsNotifier.vibeEncodingCacheSize, 1);

        // User explicitly removes the failed & pending items and generates again.
        paramsNotifier.removeVibeReference(2);
        paramsNotifier.removeVibeReference(1);
        await gen.generate(
          wired.container.read(generationParamsNotifierProvider),
        );

        expect(wired.enhancement.callCount, 2);
        expect(wired.adapter.requests, hasLength(1));
        final bodyParams =
            wired.adapter.requests.single['parameters'] as Map<String, dynamic>;
        expect(bodyParams['reference_image_multiple'], ['enc-0']);
        expect(
          wired.container.read(imageGenerationNotifierProvider).status,
          GenerationStatus.completed,
        );
      },
    );

    test(
      'model switch re-encoding failure does not fall back to stale encoding or ship without reference',
      () async {
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async {
                throw TimeoutException('re-encode failed');
              },
        );
        addTearDown(wired.container.dispose);

        await wired.container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await wired.container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);
        paramsNotifier.setVibeReferences([
          VibeReference(
            displayName: 'stale-v4',
            vibeEncoding: 'old-v4-encoding',
            encodingModel: ImageModels.animeDiffusionV4Full,
            rawImageData: pngBytes,
            thumbnail: pngBytes,
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ]);

        final gen = wired.container.read(
          imageGenerationNotifierProvider.notifier,
        );
        await gen.generate(
          wired.container.read(generationParamsNotifierProvider),
        );

        expect(wired.enhancement.callCount, 1);
        expect(wired.adapter.requests, isEmpty);
        expect(
          wired.container.read(imageGenerationNotifierProvider).status,
          GenerationStatus.error,
        );
        expect(
          wired.container
              .read(generationParamsNotifierProvider)
              .vibeReferencesV4
              .single
              .vibeEncoding,
          'old-v4-encoding',
        );
      },
    );

    test(
      'cancel while second vibe is pending does not throw error or overwrite edited draft',
      () async {
        final secondStarted = Completer<void>();
        final releaseSecond = Completer<String>();
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async {
                if (callNumber == 1) return 'enc-0';
                if (!secondStarted.isCompleted) secondStarted.complete();
                return releaseSecond.future;
              },
        );
        addTearDown(wired.container.dispose);

        await wired.container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await wired.container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);
        paramsNotifier.setVibeReferences([
          rawVibe('first', pngBytes),
          rawVibe('second', pngBytesAlt, strength: 0.6, infoExtracted: 0.3),
        ]);

        final gen = wired.container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final work = gen.generate(
          wired.container.read(generationParamsNotifierProvider),
        );

        await secondStarted.future.timeout(const Duration(seconds: 5));
        gen.cancel();
        paramsNotifier.updateVibeReference(
          1,
          strength: 0.92,
          infoExtracted: 0.83,
        );
        releaseSecond.completeError(TimeoutException('late timeout'));
        await work;

        expect(wired.enhancement.callCount, 2);
        expect(wired.adapter.requests, isEmpty);
        expect(
          wired.container.read(imageGenerationNotifierProvider).status,
          GenerationStatus.cancelled,
        );
        final edited = wired.container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4[1];
        expect(edited.strength, 0.92);
        expect(edited.infoExtracted, 0.83);
        expect(edited.vibeEncoding, isEmpty);
        // First vibe finished before cancellation, so it stays reusable in cache.
        expect(paramsNotifier.vibeEncodingCacheSize, 1);
      },
    );
  });

  group('ensureVibeReferencesEncoded isolation and edge cases', () {
    for (final edit in [
      'strength',
      'extraction',
      'disable',
      'remove',
      'model',
    ]) {
      test('partial failure isolates concurrent draft change: $edit', () async {
        final secondStarted = Completer<void>();
        final releaseSecond = Completer<String>();
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async {
                if (callNumber == 1) return 'enc-0';
                if (!secondStarted.isCompleted) secondStarted.complete();
                return releaseSecond.future;
              },
        );
        addTearDown(wired.container.dispose);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);
        final initial = [
          rawVibe('first', pngBytes, strength: 0.6, infoExtracted: 0.3),
          rawVibe('second', pngBytesAlt, strength: 0.5, infoExtracted: 0.4),
        ];
        paramsNotifier.setVibeReferences(initial);

        final future = paramsNotifier.ensureVibeReferencesEncoded(
          initial,
          model: ImageModels.animeDiffusionV45Full,
        );

        await secondStarted.future.timeout(const Duration(seconds: 5));
        switch (edit) {
          case 'strength':
            paramsNotifier.updateVibeReference(0, strength: 0.91);
          case 'extraction':
            paramsNotifier.updateVibeReference(0, infoExtracted: 0.77);
          case 'disable':
            paramsNotifier.updateVibeReference(0, enabled: false);
          case 'remove':
            paramsNotifier.removeVibeReference(0);
          case 'model':
            paramsNotifier.updateModel(ImageModels.animeDiffusionV4Full);
        }

        releaseSecond.completeError(TimeoutException('second failed'));
        await expectLater(
          future,
          throwsA(
            isA<VibeEncodingFailure>()
                .having((e) => e.vibeIndex, 'vibeIndex', 1)
                .having((e) => e.canRetry, 'canRetry', isFalse)
                .having((e) => e.isTransient, 'isTransient', isFalse)
                .having((e) => e.vibeEncodingMap, 'vibeEncodingMap', {
                  0: 'enc-0',
                }),
          ),
        );

        final live = wired.container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4;
        switch (edit) {
          case 'strength':
            expect(live[0].strength, 0.91);
            expect(live[0].vibeEncoding, 'enc-0');
          case 'extraction':
            expect(live[0].infoExtracted, 0.77);
            expect(live[0].vibeEncoding, isEmpty);
          case 'disable':
            expect(live[0].enabled, isFalse);
            expect(live[0].vibeEncoding, isEmpty);
          case 'remove':
            expect(live, hasLength(1));
            expect(live[0].displayName, 'second');
            expect(live[0].vibeEncoding, isEmpty);
          case 'model':
            expect(live[0].vibeEncoding, isEmpty);
        }
      });
    }

    test('empty or whitespace encoding is not cached and throws', () async {
      for (final emptyValue in ['', '   ']) {
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async => emptyValue,
        );
        try {
          final paramsNotifier = wired.container.read(
            generationParamsNotifierProvider.notifier,
          );
          paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);

          final cachedResult = await paramsNotifier.encodeVibeWithCache(
            pngBytes,
            model: ImageModels.animeDiffusionV45Full,
            informationExtracted: 0.3,
            vibeName: 'empty',
          );
          expect(cachedResult, isNull);
          expect(paramsNotifier.vibeEncodingCacheSize, 0);

          await expectLater(
            paramsNotifier.ensureVibeReferencesEncoded([
              rawVibe('empty', pngBytes),
            ], model: ImageModels.animeDiffusionV45Full),
            throwsA(
              isA<VibeEncodingFailure>()
                  .having((e) => e.vibeIndex, 'vibeIndex', 0)
                  .having((e) => e.canRetry, 'canRetry', isFalse)
                  .having((e) => e.isTransient, 'isTransient', isFalse),
            ),
          );
          expect(paramsNotifier.vibeEncodingCacheSize, 0);
        } finally {
          wired.container.dispose();
        }
      }
    });

    test(
      'disabled vibes are never encoded and do not trigger failures',
      () async {
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async {
                throw TimeoutException('should fail only for enabled slot');
              },
        );
        addTearDown(wired.container.dispose);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);

        final disabledOnly = await paramsNotifier.ensureVibeReferencesEncoded(
          [rawVibe('disabled', pngBytes, enabled: false)],
          model: ImageModels.animeDiffusionV45Full,
          syncCurrentState: false,
        );
        expect(disabledOnly.single.vibeEncoding, isEmpty);
        expect(wired.enhancement.callCount, 0);

        await expectLater(
          paramsNotifier.ensureVibeReferencesEncoded(
            [
              rawVibe('disabled', pngBytes, enabled: false),
              rawVibe('enabled', pngBytesAlt),
            ],
            model: ImageModels.animeDiffusionV45Full,
            syncCurrentState: false,
          ),
          throwsA(
            isA<VibeEncodingFailure>()
                .having((e) => e.vibeIndex, 'vibeIndex', 1)
                .having((e) => e.vibeName, 'vibeName', 'enabled'),
          ),
        );
        expect(wired.enhancement.callCount, 1);
      },
    );

    test(
      'cached encoding from earlier run is reused without calling API after removing failed vibe',
      () async {
        final wired = createWiredContainer(
          onEncode:
              (
                _, {
                required model,
                required informationExtracted,
                required callNumber,
              }) async {
                if (callNumber == 1) return 'enc-cached';
                throw TimeoutException('fail #2');
              },
        );
        addTearDown(wired.container.dispose);

        final paramsNotifier = wired.container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.updateModel(ImageModels.animeDiffusionV45Full);

        final vibes = [
          rawVibe('first', pngBytes),
          rawVibe('second', pngBytesAlt),
        ];
        await expectLater(
          paramsNotifier.ensureVibeReferencesEncoded(
            vibes,
            model: ImageModels.animeDiffusionV45Full,
            syncCurrentState: false,
          ),
          throwsA(isA<VibeEncodingFailure>()),
        );
        expect(wired.enhancement.callCount, 2);

        final retryWithFirstOnly = await paramsNotifier
            .ensureVibeReferencesEncoded(
              [vibes.first],
              model: ImageModels.animeDiffusionV45Full,
              syncCurrentState: false,
            );
        expect(retryWithFirstOnly.single.vibeEncoding, 'enc-cached');
        expect(wired.enhancement.callCount, 2);
      },
    );
  });

  group('independent NAIImageRequestBuilder and direct API paths', () {
    for (final isStream in [false, true]) {
      test(
        'builder throws VibeEncodingFailure and omits reference payload on failure (stream=$isStream)',
        () async {
          var calls = 0;
          final payload = <String, dynamic>{};
          final builder = NAIImageRequestBuilder(
            params: ImageParams(
              model: ImageModels.animeDiffusionV45Full,
              vibeReferencesV4: [
                const VibeReference(
                  displayName: 'pre',
                  vibeEncoding: 'pre-0',
                  encodingModel: ImageModels.animeDiffusionV45Full,
                  sourceType: VibeSourceType.naiv4vibe,
                ),
                rawVibe('failing', pngBytes),
                rawVibe('unreached', pngBytesAlt),
              ],
            ),
            encodeVibe: (_, {required model, informationExtracted = 1}) async {
              calls++;
              throw TimeoutException('builder timeout');
            },
          );

          await expectLater(
            builder.buildVibeTransferParameters(payload, isStream: isStream),
            throwsA(
              isA<VibeEncodingFailure>()
                  .having((e) => e.vibeIndex, 'vibeIndex', 1)
                  .having((e) => e.vibeName, 'vibeName', 'failing')
                  .having((e) => e.vibeEncodingMap, 'vibeEncodingMap', {
                    0: 'pre-0',
                  })
                  .having((e) => e.canRetry, 'canRetry', isFalse)
                  .having((e) => e.isTransient, 'isTransient', isFalse),
            ),
          );
          expect(calls, 1);
          expect(payload.containsKey('reference_image_multiple'), isFalse);
        },
      );

      test(
        'builder treats empty encode result as VibeEncodingFailure (stream=$isStream)',
        () async {
          final payload = <String, dynamic>{};
          final builder = NAIImageRequestBuilder(
            params: ImageParams(
              model: ImageModels.animeDiffusionV45Full,
              vibeReferencesV4: [rawVibe('empty', pngBytes)],
            ),
            encodeVibe: (_, {required model, informationExtracted = 1}) async =>
                '   ',
          );

          await expectLater(
            builder.buildVibeTransferParameters(payload, isStream: isStream),
            throwsA(
              isA<VibeEncodingFailure>()
                  .having((e) => e.vibeIndex, 'vibeIndex', 0)
                  .having((e) => e.canRetry, 'canRetry', isFalse)
                  .having((e) => e.isTransient, 'isTransient', isFalse),
            ),
          );
          expect(payload.containsKey('reference_image_multiple'), isFalse);
        },
      );

      test(
        'builder skips disabled vibe and succeeds on encoded + raw (stream=$isStream)',
        () async {
          var calls = 0;
          final payload = <String, dynamic>{};
          final builder = NAIImageRequestBuilder(
            params: ImageParams(
              model: ImageModels.animeDiffusionV45Full,
              vibeReferencesV4: [
                rawVibe('disabled', pngBytes, enabled: false),
                const VibeReference(
                  displayName: 'pre',
                  vibeEncoding: 'pre-1',
                  encodingModel: ImageModels.animeDiffusionV45Full,
                  sourceType: VibeSourceType.naiv4vibe,
                ),
                rawVibe('raw', pngBytesAlt),
              ],
            ),
            encodeVibe: (_, {required model, informationExtracted = 1}) async {
              calls++;
              return 'enc-2';
            },
          );

          final map = await builder.buildVibeTransferParameters(
            payload,
            isStream: isStream,
          );
          expect(calls, 1);
          expect(map, {1: 'pre-1', 2: 'enc-2'});
          expect(payload['reference_image_multiple'], ['pre-1', 'enc-2']);
        },
      );
    }

    test(
      'VibeEncodingFailure preserves stopsRun for 401/402/429 while disabling retry',
      () {
        for (final status in [401, 402, 429]) {
          final dioError = DioException(
            requestOptions: RequestOptions(path: '/ai/encode-vibe'),
            response: Response(
              requestOptions: RequestOptions(path: '/ai/encode-vibe'),
              statusCode: status,
            ),
            type: DioExceptionType.badResponse,
          );
          final failure = VibeEncodingFailure.from(
            dioError,
            vibeIndex: 0,
            vibeName: 'billing',
          );
          expect(failure.statusCode, status);
          expect(failure.stopsRun, isTrue);
          expect(failure.isTransient, isFalse);
          expect(failure.canRetry, isFalse);
          expect(GenerationFailure.from(failure), same(failure));
        }

        final status500 = VibeEncodingFailure.from(
          DioException(
            requestOptions: RequestOptions(path: '/ai/encode-vibe'),
            response: Response(
              requestOptions: RequestOptions(path: '/ai/encode-vibe'),
              statusCode: 500,
            ),
            type: DioExceptionType.badResponse,
          ),
          vibeIndex: 0,
        );
        expect(status500.statusCode, 500);
        expect(status500.stopsRun, isFalse);
        expect(status500.isTransient, isFalse);
        expect(status500.canRetry, isFalse);
      },
    );

    test(
      'VibeEncodingFailure.from does not double-wrap Exception or localized prefix',
      () {
        final alreadyPrefixed = currentL10n.enhance_vibeEncodeFailed('boom');
        final failure = VibeEncodingFailure.from(
          Exception(alreadyPrefixed),
          vibeIndex: 0,
        );
        expect(failure.message, alreadyPrefixed);
      },
    );

    test(
      'direct NAIImageGenerationApiService calls never send image request when vibe encode fails',
      () async {
        final adapter = _RecordingAdapter(pngBytes);
        final dio = Dio()..httpClientAdapter = adapter;
        final enhancement = _ScriptedEnhancementService(
          (
            _, {
            required model,
            required informationExtracted,
            required callNumber,
          }) async => throw TimeoutException('direct api timeout'),
        );
        final service = NAIImageGenerationApiService(
          dio,
          enhancement,
          NaiApiEndpointService(),
        );
        final params = ImageParams(
          model: ImageModels.animeDiffusionV45Full,
          vibeReferencesV4: [rawVibe('raw', pngBytes)],
        );

        await expectLater(
          service.generateImage(params),
          throwsA(
            isA<VibeEncodingFailure>()
                .having((e) => e.canRetry, 'canRetry', isFalse)
                .having((e) => e.isTransient, 'isTransient', isFalse),
          ),
        );
        expect(enhancement.callCount, 1);
        expect(adapter.requests, isEmpty);

        final chunks = await service.generateImageStream(params).toList();
        expect(chunks, hasLength(1));
        expect(chunks.single.hasError, isTrue);
        expect(chunks.single.failure, isA<VibeEncodingFailure>());
        expect(chunks.single.failure!.canRetry, isFalse);
        expect(enhancement.callCount, 2);
        expect(adapter.requests, isEmpty);
      },
    );
  });
}

class _MemoryVibeStorage extends VibeLibraryStorageService {
  String? _json;

  @override
  Future<void> saveGenerationStateJson(String stateJson) async {
    _json = stateJson;
  }

  @override
  Future<String?> loadGenerationStateJson() async => _json;
}

class _NoopGalleryNotifier extends LocalGalleryNotifier {
  @override
  LocalGalleryState build() => const LocalGalleryState(isInitialized: true);
}

class _CountingSubscriptionNotifier extends SubscriptionNotifier {
  int refreshCount = 0;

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
    refreshCount++;
  }
}

class _ScriptedEnhancementService extends NAIImageEnhancementApiService {
  _ScriptedEnhancementService(this._handler) : super(Dio());

  final Future<String> Function(
    Uint8List image, {
    required String model,
    required double informationExtracted,
    required int callNumber,
  })
  _handler;

  int callCount = 0;

  @override
  Future<String> encodeVibe(
    Uint8List image, {
    required String model,
    double informationExtracted = 1.0,
  }) {
    callCount++;
    return _handler(
      image,
      model: model,
      informationExtracted: informationExtracted,
      callNumber: callCount,
    );
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._png);

  final Uint8List _png;
  final List<Map<String, dynamic>> requests = [];

  Uint8List _msgpackFrame() {
    final payload = msgpack.serialize({
      'event_type': 'final',
      'samp_ix': 0,
      'image': _png,
    });
    final framed = Uint8List(4 + payload.length);
    final header = ByteData.sublistView(framed, 0, 4);
    header.setUint32(0, payload.length, Endian.big);
    framed.setRange(4, framed.length, payload);
    return framed;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data = options.data;
    if (data is Map) {
      requests.add(Map<String, dynamic>.from(data));
    } else if (data is String) {
      requests.add(Map<String, dynamic>.from(jsonDecode(data) as Map));
    } else {
      requests.add({'raw': data.runtimeType.toString()});
    }
    return ResponseBody(
      Stream.value(_msgpackFrame()),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/x-msgpack'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
