import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/utils/nai_api_utils.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nai_launcher/core/utils/inpaint_focus_region.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:msgpack_dart/msgpack_dart.dart' as msgpack;
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';

void main() {
  const handshakeClosed = HandshakeException(
    'Connection terminated during handshake',
  );

  for (final streamed in [false, true]) {
    test('retries TLS EOF once before upload, stream=$streamed', () async {
      final adapter = _PendingDioAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final endpoints = NaiApiEndpointService();
      final service = NAIImageGenerationApiService(
        dio,
        NAIImageEnhancementApiService(dio, endpoints),
        endpoints,
      );
      final source = _solidPng(width: 64, height: 64, r: 20, g: 40, b: 60);
      final params = ImageParams(
        action: ImageGenerationAction.img2img,
        prompt: 'fixture',
        seed: 123,
        width: 64,
        height: 64,
        sourceImage: source,
      );
      final operation = streamed
          ? service.generateImageStream(params).last.then((it) => it.finalImage)
          : service.generateImage(params).then((it) => it.$1.single);
      await _waitForRequestCount(adapter, 1);
      final first = adapter.requests.single;
      first.completeWithError(handshakeClosed);
      await _waitForRequestCount(adapter, 2);
      final second = adapter.requests.last;
      final firstBody = first.options.data as FormData;
      final secondBody = second.options.data as FormData;
      expect(secondBody, isNot(same(firstBody)));
      expect(secondBody.boundary, firstBody.boundary);
      expect(second.options.uri, first.options.uri);
      expect(
        await second.requestStream!.expand((chunk) => chunk).toList(),
        await firstBody.clone().readAsBytes(),
      );
      if (streamed) {
        second.completeWithMsgpackMessages([
          {'event_type': 'final', 'samp_ix': 0, 'image': source},
        ]);
      } else {
        second.completeWithZipImage(source);
      }
      expect(await operation, source);
      expect(adapter.requests, hasLength(2));
    });
  }

  for (final scenario in [
    'second handshake closes',
    'certificate is invalid',
    'body has been sent',
    'cancel during retry delay',
  ]) {
    test('generation TLS retry stops when $scenario', () async {
      final adapter = _PendingDioAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final endpoints = NaiApiEndpointService();
      final service = NAIImageGenerationApiService(
        dio,
        NAIImageEnhancementApiService(dio, endpoints),
        endpoints,
      );
      final operation = service
          .generateImageStream(const ImageParams(prompt: 'fixture'))
          .last;
      await _waitForRequestCount(adapter, 1);
      final first = adapter.requests.single;
      if (scenario == 'body has been sent') {
        await first.requestStream!.drain<void>();
      }
      first.completeWithError(
        scenario == 'certificate is invalid'
            ? const HandshakeException('CERTIFICATE_VERIFY_FAILED')
            : handshakeClosed,
      );

      final retries = scenario == 'second handshake closes';
      if (retries) {
        await _waitForRequestCount(adapter, 2);
        adapter.requests.last.completeWithError(handshakeClosed);
      }
      if (scenario == 'cancel during retry delay') {
        // Let Dio deliver the handshake failure before cancelling the delay.
        await Future<void>.delayed(Duration.zero);
        service.cancelGeneration();
        expect((await operation).error, 'Cancelled');
      } else {
        expect((await operation).failure?.canRetry, isFalse);
      }
      expect(adapter.requests, hasLength(retries ? 2 : 1));
    });
  }

  for (final streamed in [false, true]) {
    test(
      'V5 PR rejects Turbo request constraints in both transports, stream=$streamed',
      () async {
        final adapter = _PendingDioAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        final endpoints = NaiApiEndpointService();
        final service = NAIImageGenerationApiService(
          dio,
          NAIImageEnhancementApiService(dio, endpoints),
          endpoints,
        );
        final reference = _solidPng(
          width: 1024,
          height: 1024,
          r: 70,
          g: 80,
          b: 90,
        );
        final output = _solidPng(width: 4, height: 4, r: 23, g: 45, b: 67);
        final params = ImageParams(
          model: 'nai-diffusion-5-full-medium',
          prompt: 'a silk coat',
          negativePrompt: 'blur',
          steps: 25,
          preciseReferences: [
            PreciseReference(
              image: reference,
              type: PreciseRefType.outfit,
              strength: 4.5,
              fidelity: .6,
            ),
          ],
        );
        final operation = streamed
            ? service
                  .generateImageStream(params)
                  .toList()
                  .then((chunks) => chunks.last.finalImage)
            : service.generateImage(params).then((result) => result.$1.single);
        await _waitForRequestCount(adapter, 1);
        final request = adapter.requests.single;
        if (streamed) {
          request.completeWithMsgpackMessages([
            {'event_type': 'final', 'samp_ix': 0, 'image': output},
          ]);
        } else {
          request.completeWithZipImage(output);
        }
        expect(await operation, output);
        final body = request.options.data as Map<String, dynamic>;
        final parameters = body['parameters'] as Map<String, dynamic>;
        expect(body['model'], 'nai-diffusion-5-full');
        expect(parameters['steps'], 25);
        expect(parameters['negative_prompt'], contains('blur'));
        expect(
          parameters['director_reference_descriptions'][0]['caption']['base_caption'],
          'costume',
        );
        expect(parameters['director_reference_strength_values'], [4.5]);
        expect(parameters['director_reference_secondary_strength_values'], [
          0.0,
        ]);
        expect(parameters['director_reference_images'], [
          base64Encode(reference),
        ]);
      },
    );
  }

  for (final prefix in ['/v1', '/v1/novelai']) {
    for (final streamed in [false, true]) {
      test(
        'native gateway $prefix retains request and decodes image, stream=$streamed',
        () async {
          final adapter = _PendingDioAdapter();
          final dio = Dio()..httpClientAdapter = adapter;
          final endpoints = NaiApiEndpointService()
            ..setCurrent(
              NaiApiEndpointConfig.fromInput(
                mainBaseUrl: 'https://gateway.invalid$prefix',
              ),
            );
          final service = NAIImageGenerationApiService(
            dio,
            NAIImageEnhancementApiService(dio, endpoints),
            endpoints,
          );
          const params = ImageParams(
            model: 'nai-diffusion-5-full',
            prompt: 'blue ceramic cup',
            negativePrompt: 'blurry',
            seed: 42,
          );
          final png = _solidPng(width: 4, height: 4, r: 20, g: 50, b: 90);
          final operation = streamed
              ? service
                    .generateImageStream(params)
                    .toList()
                    .then((chunks) => chunks.last.finalImage)
              : service
                    .generateImage(params)
                    .then((result) => result.$1.single);
          await _waitForRequestCount(adapter, 1);
          final request = adapter.requests.single;
          expect(
            request.options.uri.toString(),
            'https://gateway.invalid$prefix/ai/generate-image${streamed ? '-stream' : ''}',
          );
          final body = request.options.data as Map<String, dynamic>;
          expect(body['model'], params.model);
          final parameters = body['parameters'] as Map<String, dynamic>;
          expect(parameters['n_samples'], 1);
          expect(
            parameters['v4_prompt']['caption']['base_caption'],
            contains('blue ceramic cup'),
          );
          expect(
            parameters['v4_negative_prompt']['caption']['base_caption'],
            contains('blurry'),
          );
          if (streamed) {
            request.completeWithMsgpackMessages([
              {'event_type': 'final', 'samp_ix': 0, 'image': png},
            ]);
          } else {
            request.completeWithZipImage(png);
          }
          expect(await operation, orderedEquals(png));
          expect(adapter.requests, hasLength(1));
        },
      );
    }
  }

  test(
    'stream concurrency error preserves the HTTP Retry-After header',
    () async {
      final adapter = _PendingDioAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final endpoint = NaiApiEndpointService();
      final service = NAIImageGenerationApiService(
        dio,
        NAIImageEnhancementApiService(dio, endpoint),
        endpoint,
      );
      final result = service
          .generateImageStream(const ImageParams(prompt: 'test'))
          .toList();
      await _waitForRequestCount(adapter, 1);
      adapter.requests.single.response.complete(
        ResponseBody.fromString(
          '{"message":"Busy"}',
          429,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
            'retry-after': ['12'],
          },
        ),
      );
      final failure = (await result).last.failure;
      expect(failure?.statusCode, 429);
      expect(failure?.retryAfter, const Duration(seconds: 12));
    },
  );

  for (final streamed in [false, true]) {
    test(
      'V5 Full 1.5x Enhance uploads 64px-aligned image and request stream=$streamed',
      () async {
        final adapter = _PendingDioAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        final endpoint = NaiApiEndpointService();
        final service = NAIImageGenerationApiService(
          dio,
          NAIImageEnhancementApiService(dio, endpoint),
          endpoint,
        );
        final source = _solidPng(width: 1216, height: 832, r: 10, g: 20, b: 30);
        final params = canvasEnhanceRequest(
          const ImageParams(
            model: 'nai-diffusion-5-full',
            prompt: 'source prompt',
            seed: 123,
            steps: 28,
          ),
          const EnhanceWorkflowSettings(magnitude: 0, upscaleFactor: 1.5),
          source,
          1216,
          832,
        );
        final operation = streamed
            ? service.generateImageStream(params).drain<Object?>()
            : service.generateImage(params).then<Object?>((_) => null);
        final handled = operation.catchError((_) => null);
        await _waitForRequestCount(adapter, 1);
        final parts = Map.fromEntries(
          (adapter.requests.single.options.data as FormData).files,
        );
        expect(parts.keys, unorderedEquals(['image', 'request']));
        final uploaded = img.decodeImage(
          Uint8List.fromList(
            await parts['image']!.clone().finalize().expand((b) => b).toList(),
          ),
        )!;
        final payload =
            jsonDecode(
                  utf8.decode(
                    await parts['request']!
                        .clone()
                        .finalize()
                        .expand((b) => b)
                        .toList(),
                  ),
                )
                as Map;
        final parameters = payload['parameters'] as Map;
        expect((parameters['width'], parameters['height']), (1856, 1280));
        expect((uploaded.width, uploaded.height), (1856, 1280));
        expect((parameters['strength'], parameters['noise']), (.2, 0));
        expect(parameters['image'], 'image');
        expect(parameters.containsKey('upscaled_enhance'), isFalse);
        expect(payload['model'], 'nai-diffusion-5-full');
        expect(payload['action'], 'img2img');
        expect(payload['input'], contains('-2::upscaled, blurry::'));
        expect(params.sourceImage, same(source));
        adapter.requests.single.completeWithEmptyZip();
        await handled;
      },
    );

    for (final action in [
      ImageGenerationAction.img2img,
      ImageGenerationAction.infill,
    ]) {
      test(
        'multipart precise references are real attachments: $action stream=$streamed',
        () async {
          final adapter = _PendingDioAdapter();
          final dio = Dio()..httpClientAdapter = adapter;
          final endpoint = NaiApiEndpointService();
          final service = NAIImageGenerationApiService(
            dio,
            NAIImageEnhancementApiService(dio, endpoint),
            endpoint,
          );
          final source = _solidPng(
            width: 256,
            height: 256,
            r: 10,
            g: 20,
            b: 30,
          );
          final references = [
            NAIApiUtils.markNormalizedPreciseReferencePng(
              _solidPng(width: 256, height: 256, r: 70, g: 80, b: 90),
            ),
            NAIApiUtils.markNormalizedPreciseReferencePng(
              _solidPng(width: 256, height: 256, r: 40, g: 50, b: 60),
            ),
          ];
          final params = ImageParams(
            prompt: 'source prompt',
            negativePrompt: 'source negative',
            seed: 123,
            action: action,
            model: action == ImageGenerationAction.infill
                ? 'nai-diffusion-4-5-full-inpainting'
                : 'nai-diffusion-4-5-full',
            width: 256,
            height: 256,
            sourceImage: source,
            maskImage: action == ImageGenerationAction.infill
                ? _rectMaskPng(
                    width: 256,
                    height: 256,
                    x: 112,
                    y: 112,
                    rectWidth: 32,
                    rectHeight: 32,
                  )
                : null,
            preciseReferences: [
              PreciseReference(
                image: references[0],
                type: PreciseRefType.character,
                strength: .8,
                fidelity: .7,
              ),
              PreciseReference(
                image: references[1],
                type: PreciseRefType.style,
                strength: .6,
                fidelity: .5,
              ),
            ],
          );
          final operation = streamed
              ? service.generateImageStream(params).drain<Object?>()
              : service.generateImage(params).then<Object?>((_) => null);
          final handled = operation.catchError((_) => null);
          await _waitForRequestCount(adapter, 1);
          final request = adapter.requests.single;
          final parts = Map.fromEntries(
            (request.options.data as FormData).files,
          );
          final payload =
              jsonDecode(
                    utf8.decode(
                      await parts['request']!
                          .clone()
                          .finalize()
                          .expand((b) => b)
                          .toList(),
                    ),
                  )
                  as Map;
          if (streamed) {
            request.completeWithEmptyStream();
          } else {
            request.completeWithEmptyZip();
          }
          await handled;
          expect(payload['action'], action.value);
          final parameters = payload['parameters'] as Map;
          expect(parameters['image'], 'image');
          expect(
            await parts['image']!.clone().finalize().expand((b) => b).toList(),
            source,
          );
          if (action == ImageGenerationAction.infill) {
            expect(parameters['mask'], 'mask');
            expect(
              img.decodeImage(
                Uint8List.fromList(
                  await parts['mask']!
                      .clone()
                      .finalize()
                      .expand((b) => b)
                      .toList(),
                ),
              ),
              isNotNull,
            );
          }
          final referenceParts =
              parameters['director_reference_images'] as List;
          expect(referenceParts, hasLength(2));
          expect(referenceParts.toSet(), hasLength(2));
          for (final (i, name) in referenceParts.indexed) {
            expect(
              parts.containsKey(name),
              isTrue,
              reason: 'Every PR image must name an uploaded form part',
            );
            expect(
              await parts[name]!.clone().finalize().expand((b) => b).toList(),
              references[i],
            );
          }
          expect(
            parts,
            hasLength(action == ImageGenerationAction.infill ? 5 : 4),
          );
          expect(parameters['director_reference_strength_values'], [.8, .6]);
          expect(parameters['director_reference_secondary_strength_values'], [
            closeTo(.3, .000001),
            .5,
          ]);
          expect(
            (parameters['director_reference_descriptions'] as List).map(
              (d) => d['caption']['base_caption'],
            ),
            ['character', 'style'],
          );
          expect(parameters['seed'], 123);
          expect(params.sourceImage, same(source));
          expect(params.preciseReferences[0].image, same(references[0]));
          expect(params.preciseReferences[1].image, same(references[1]));
        },
      );
    }
  }

  test('a relay billing error preserves the provider message', () async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpoint = NaiApiEndpointService()
      ..setCurrent(
        NaiApiEndpointConfig.fromInput(mainBaseUrl: 'https://relay.example/v1'),
      );
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpoint),
      endpoint,
    );
    final result = service
        .generateImageStream(const ImageParams(prompt: 'test'))
        .last;
    await _waitForRequestCount(adapter, 1);
    adapter.requests.single.response.complete(
      ResponseBody.fromString(
        '{"message":"Your relay quota is exhausted"}',
        402,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    final error = await result;
    expect(error.error, 'API_ERROR_402|Your relay quota is exhausted');
    expect(error.failure?.stopsRun, isTrue);
    expect(adapter.requests, hasLength(1));
  });

  test(
    'stream gateway HTML is mapped through the common error formatter',
    () async {
      final adapter = _PendingDioAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final endpoint = NaiApiEndpointService();
      final service = NAIImageGenerationApiService(
        dio,
        NAIImageEnhancementApiService(dio, endpoint),
        endpoint,
      );
      final result = service
          .generateImageStream(const ImageParams(prompt: 'test'))
          .toList();
      await _waitForRequestCount(adapter, 1);
      adapter.requests.single.response.complete(
        ResponseBody.fromString(
          '<!DOCTYPE html><html><body>gateway error</body></html>',
          504,
          statusMessage: 'Gateway Time-out',
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        ),
      );
      final chunks = await result;
      expect(chunks.last.error, 'API_ERROR_HTTP_504|Gateway Time-out');
      expect(chunks.last.failure?.statusCode, 504);
      expect(chunks.last.failure?.isTransient, isTrue);
    },
  );

  for (final streamed in [false, true]) {
    for (final action in [
      ImageGenerationAction.generate,
      ImageGenerationAction.img2img,
    ]) {
      test(
        'V4.5 pre-encoded Vibe transport: $action stream=$streamed',
        () async {
          final adapter = _PendingDioAdapter();
          final dio = Dio()..httpClientAdapter = adapter;
          final endpoint = NaiApiEndpointService();
          final service = NAIImageGenerationApiService(
            dio,
            NAIImageEnhancementApiService(dio, endpoint),
            endpoint,
          );
          final source = _solidPng(
            width: 256,
            height: 256,
            r: 10,
            g: 20,
            b: 30,
          );
          const vibeBytes = [
            [1, 3, 7, 255],
            [2, 4, 8, 254],
            [3, 5, 9, 253],
            [4, 6, 10, 252],
          ];
          const strengths = [.14, .12, .14, .13];
          const infoExtracted = [.7, .75, .8, .85];
          final encodings = vibeBytes.map(base64Encode).toList();
          final img2img = action == ImageGenerationAction.img2img;
          final params = ImageParams(
            model: 'nai-diffusion-4-5-full',
            action: action,
            sourceImage: img2img ? source : null,
            width: 256,
            height: 256,
            vibeReferencesV4: [
              for (final (index, encoding) in encodings.indexed)
                VibeReference(
                  displayName: 'Vibe $index',
                  vibeEncoding: encoding,
                  strength: strengths[index],
                  infoExtracted: infoExtracted[index],
                ),
            ],
          );
          final operation = streamed
              ? service.generateImageStream(params).drain<Object?>()
              : service.generateImage(params).then<Object?>((_) => null);
          final handled = operation.catchError((_) => null);
          await _waitForRequestCount(adapter, 1);
          final request = adapter.requests.single;
          if (streamed) {
            request.completeWithEmptyStream();
          } else {
            request.completeWithEmptyZip();
          }
          await handled;
          expect(adapter.requests, hasLength(1));
          final body = request.options.data;
          final parts = img2img
              ? Map.fromEntries((body as FormData).files)
              : const <String, MultipartFile>{};
          final payload = img2img
              ? jsonDecode(
                      utf8.decode(
                        await parts['request']!
                            .clone()
                            .finalize()
                            .expand((b) => b)
                            .toList(),
                      ),
                    )
                    as Map
              : body as Map;
          expect(payload['action'], action.value);
          expect(payload['model'], 'nai-diffusion-4-5-full');
          final parameters = payload['parameters'] as Map;
          final references = parameters['reference_image_multiple'] as List;
          expect(parameters['reference_strength_multiple'], strengths);
          expect(
            parameters['reference_information_extracted_multiple'],
            infoExtracted,
          );
          if (img2img) {
            expect(parameters['image'], 'image');
            expect(
              parts.keys,
              unorderedEquals(['image', 'request', ...references]),
            );
            expect(references.toSet(), hasLength(vibeBytes.length));
            for (final (index, name) in references.indexed) {
              final part = parts[name]!;
              expect(part.contentType.toString(), 'application/octet-stream');
              expect(
                await part.clone().finalize().expand((b) => b).toList(),
                vibeBytes[index],
              );
            }
            expect(
              await parts['image']!
                  .clone()
                  .finalize()
                  .expand((b) => b)
                  .toList(),
              source,
            );
          } else {
            expect(references, encodings);
          }
        },
      );
    }
    test(
      'uploads source and mask as binary multipart (stream=$streamed)',
      () async {
        final adapter = _PendingDioAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        final endpoint = NaiApiEndpointService();
        final service = NAIImageGenerationApiService(
          dio,
          NAIImageEnhancementApiService(dio, endpoint),
          endpoint,
        );
        final source = _solidPng(width: 256, height: 256, r: 10, g: 20, b: 30);
        final mask = _rectMaskPng(
          width: 256,
          height: 256,
          x: 112,
          y: 112,
          rectWidth: 32,
          rectHeight: 32,
        );
        final params = ImageParams(
          prompt: 'source prompt',
          negativePrompt: 'source negative',
          seed: 123,
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full-inpainting',
          width: 256,
          height: 256,
          sourceImage: source,
          maskImage: mask,
        );
        final operation = streamed
            ? service.generateImageStream(params).drain<Object?>()
            : service.generateImage(params).then<Object?>((_) => null);
        final handled = operation.catchError((_) => null);
        await _waitForRequestCount(adapter, 1);
        final request = adapter.requests.single;
        expect(request.options.contentType, contains('multipart/form-data'));
        final form = request.options.data as FormData;
        final parts = Map.fromEntries(form.files);
        expect(parts.keys, unorderedEquals(['image', 'mask', 'request']));
        final bytes = await parts['image']!
            .clone()
            .finalize()
            .expand((b) => b)
            .toList();
        expect(bytes, orderedEquals(source));
        final maskBytes = await parts['mask']!
            .clone()
            .finalize()
            .expand((b) => b)
            .toList();
        expect(img.decodeImage(Uint8List.fromList(maskBytes)), isNotNull);
        final jsonBytes = await parts['request']!
            .clone()
            .finalize()
            .expand((b) => b)
            .toList();
        final payload = jsonDecode(utf8.decode(jsonBytes)) as Map;
        expect(payload['input'], contains('source prompt'));
        expect(payload['parameters']['image'], 'image');
        expect(payload['parameters']['mask'], 'mask');
        expect(
          payload['parameters']['negative_prompt'],
          contains('source negative'),
        );
        expect(payload['parameters']['seed'], 123);
        expect(params.sourceImage, same(source));
        expect(params.maskImage, same(mask));
        if (streamed) {
          request.completeWithEmptyStream();
        } else {
          request.completeWithEmptyZip();
        }
        await handled;
      },
    );
  }

  test('completed older request must not clear newer cancel token', () async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpointService = NaiApiEndpointService();
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );

    final first = service.generateImage(
      const ImageParams(prompt: 'first request'),
    );
    final firstHandled = first
        .then<Object?>((_) => null)
        .catchError((_) => null);
    await _waitForRequestCount(adapter, 1);

    final second = service.generateImage(
      const ImageParams(prompt: 'second request'),
    );
    final secondHandled = second
        .then<Object?>((_) => null)
        .catchError((_) => null);
    await _waitForRequestCount(adapter, 2);

    adapter.requests[0].completeWithEmptyZip();
    await firstHandled;

    service.cancelGeneration();

    expect(
      await adapter.requests[1].cancelledWithin(
        const Duration(milliseconds: 100),
      ),
      isTrue,
    );

    adapter.requests[1].completeWithError(
      DioException(
        requestOptions: adapter.requests[1].options,
        type: DioExceptionType.cancel,
      ),
    );
    await secondHandled;
  });

  test(
    'completed older stream request must not clear newer cancel token',
    () async {
      final adapter = _PendingDioAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final endpointService = NaiApiEndpointService();
      final service = NAIImageGenerationApiService(
        dio,
        NAIImageEnhancementApiService(dio, endpointService),
        endpointService,
      );

      final first = service
          .generateImageStream(const ImageParams(prompt: 'first stream'))
          .drain<Object?>();
      final firstHandled = first
          .then<Object?>((_) => null)
          .catchError((_) => null);
      await _waitForRequestCount(adapter, 1);

      final second = service
          .generateImageStream(const ImageParams(prompt: 'second stream'))
          .drain<Object?>();
      final secondHandled = second
          .then<Object?>((_) => null)
          .catchError((_) => null);
      await _waitForRequestCount(adapter, 2);

      adapter.requests[0].completeWithError(
        DioException(
          requestOptions: adapter.requests[0].options,
          type: DioExceptionType.cancel,
        ),
      );
      await firstHandled;

      service.cancelGeneration();

      expect(
        await adapter.requests[1].cancelledWithin(
          const Duration(milliseconds: 100),
        ),
        isTrue,
      );

      adapter.requests[1].completeWithError(
        DioException(
          requestOptions: adapter.requests[1].options,
          type: DioExceptionType.cancel,
        ),
      );
      await secondHandled;
    },
  );

  test(
    'non-stream inpaint returns one display and transparent patch artifact',
    () async {
      final adapter = _PendingDioAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final endpointService = NaiApiEndpointService();
      final service = NAIImageGenerationApiService(
        dio,
        NAIImageEnhancementApiService(dio, endpointService),
        endpointService,
      );
      final source = _solidPng(width: 256, height: 256, r: 10, g: 20, b: 30);
      final mask = _rectMaskPng(
        width: 256,
        height: 256,
        x: 112,
        y: 112,
        rectWidth: 32,
        rectHeight: 32,
      );
      final generated = _solidPng(
        width: 256,
        height: 256,
        r: 200,
        g: 210,
        b: 220,
      );

      final resultFuture = service.generateImageArtifactsCancellable(
        ImageParams(
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full-inpainting',
          width: 256,
          height: 256,
          sourceImage: source,
          maskImage: mask,
        ),
      );
      await _waitForRequestCount(adapter, 1);
      adapter.requests.single.completeWithZipImage(generated);

      final artifacts = await resultFuture.timeout(const Duration(seconds: 2));
      expect(artifacts, hasLength(1));
      final display = img.decodeImage(artifacts.single.displayImageBytes)!;
      final patch = img.decodeImage(artifacts.single.transparentPatchBytes!)!;
      final reconstructed = img.decodeImage(source)!;
      img.compositeImage(reconstructed, patch, blend: img.BlendMode.alpha);

      expect((display.width, display.height), equals((256, 256)));
      expect((patch.width, patch.height), equals((256, 256)));
      expect(display.getPixel(0, 0).r.toInt(), equals(10));
      expect(display.getPixel(128, 128).r.toInt(), greaterThan(190));
      expect(patch.getPixel(0, 0).a.toInt(), equals(0));
      expect(patch.getPixel(128, 128).a.toInt(), equals(255));
      _expectSameImagePixels(reconstructed, display);
    },
  );

  test('stream cancelled before listen must not start a request', () async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpointService = NaiApiEndpointService();
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );

    final stream = service.generateImageStream(
      const ImageParams(prompt: 'cancel before listen'),
    );
    service.cancelGeneration();

    final chunksFuture = stream.toList();
    await _waitForOptionalRequest(adapter);
    if (adapter.requests.isNotEmpty) {
      adapter.requests.single.completeWithEmptyStream();
    }
    final chunks = await chunksFuture.timeout(
      const Duration(milliseconds: 100),
    );

    expect(adapter.requests, isEmpty);
    expect(chunks, hasLength(1));
    expect(chunks.single.error, contains('Cancelled'));
  });

  test('stream completes only from final event image', () async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpointService = NaiApiEndpointService();
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );

    final chunksFuture = service
        .generateImageStream(const ImageParams(prompt: 'final'))
        .toList();
    await _waitForRequestCount(adapter, 1);

    final preview = Uint8List.fromList([1, 2, 3]);
    final finalImage = Uint8List.fromList([9, 8, 7]);
    adapter.requests.single.completeWithMsgpackMessages([
      {
        'event_type': 'intermediate',
        'samp_ix': 0,
        'step_ix': 0,
        'image': preview,
      },
      {'event_type': 'final', 'samp_ix': 0, 'image': finalImage},
    ]);

    final chunks = await chunksFuture.timeout(const Duration(seconds: 2));

    expect(chunks, hasLength(2));
    expect(chunks.first.hasPreview, isTrue);
    expect(chunks.first.sampleIndex, 0);
    expect(chunks.first.previewImage, orderedEquals(preview));
    expect(chunks.last.hasFinalImage, isTrue);
    expect(chunks.last.sampleIndex, 0);
    expect(chunks.last.finalImage, orderedEquals(finalImage));
  });

  test('stream ending without final event returns error', () async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpointService = NaiApiEndpointService();
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );

    final chunksFuture = service
        .generateImageStream(const ImageParams(prompt: 'missing final'))
        .toList();
    await _waitForRequestCount(adapter, 1);

    final preview = Uint8List.fromList([1, 2, 3]);
    adapter.requests.single.completeWithMsgpackMessages([
      {
        'event_type': 'intermediate',
        'samp_ix': 0,
        'step_ix': 0,
        'image': preview,
      },
    ]);

    final chunks = await chunksFuture.timeout(const Duration(seconds: 2));

    expect(chunks, hasLength(2));
    expect(chunks.first.previewImage, orderedEquals(preview));
    expect(chunks.last.hasError, isTrue);
    expect(chunks.last.error, contains('No final image'));
    expect(chunks.last.hasFinalImage, isFalse);
  });

  test('stream preserves sample indexes for multi-sample finals', () async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpointService = NaiApiEndpointService();
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );

    final chunksFuture = service
        .generateImageStream(const ImageParams(prompt: 'multi', nSamples: 2))
        .toList();
    await _waitForRequestCount(adapter, 1);

    final first = Uint8List.fromList([1]);
    final second = Uint8List.fromList([2]);
    adapter.requests.single.completeWithMsgpackMessages([
      {'event_type': 'final', 'samp_ix': 1, 'image': second},
      {'event_type': 'final', 'samp_ix': 0, 'image': first},
    ]);

    final chunks = await chunksFuture.timeout(const Duration(seconds: 2));

    expect(chunks, hasLength(2));
    expect(chunks[0].sampleIndex, 1);
    expect(chunks[0].finalImage, orderedEquals(second));
    expect(chunks[1].sampleIndex, 0);
    expect(chunks[1].finalImage, orderedEquals(first));
    expect(chunks.any((chunk) => chunk.hasError), isFalse);
  });

  for (final stream in [false, true]) {
    test(
      'unchanged JPEG multipart keeps its bytes and MIME type, stream=$stream',
      () async {
        final adapter = _PendingDioAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        addTearDown(() => dio.close(force: true));
        final endpoints = NaiApiEndpointService();
        final service = NAIImageGenerationApiService(
          dio,
          NAIImageEnhancementApiService(dio, endpoints),
          endpoints,
        );
        final jpeg = img.encodeJpg(img.Image(width: 128, height: 128));
        final params = ImageParams(
          model: 'nai-diffusion-5-full',
          action: ImageGenerationAction.infill,
          width: 128,
          height: 128,
          sourceImage: jpeg,
          maskImage: _rectMaskPng(
            width: 128,
            height: 128,
            x: 32,
            y: 32,
            rectWidth: 64,
            rectHeight: 64,
          ),
        );
        final future = stream
            ? service.generateImageStream(params).drain<void>()
            : service.generateImage(params).then<void>((_) {});
        await _waitForRequestCount(adapter, 1);
        final request = adapter.requests.single;
        final parts = Map.fromEntries((request.options.data as FormData).files);
        final output = _solidPng(width: 128, height: 128, r: 1, g: 2, b: 3);
        if (stream) {
          request.completeWithMsgpackMessages([
            {'event_type': 'final', 'samp_ix': 0, 'image': output},
          ]);
        } else {
          request.completeWithZipImage(output);
        }
        await future;
        expect(parts['image']!.contentType.toString(), 'image/jpeg');
        expect(
          await parts['image']!
              .clone()
              .finalize()
              .expand((chunk) => chunk)
              .toList(),
          orderedEquals(jpeg),
        );
        expect(parts['mask']!.contentType.toString(), 'image/png');
      },
    );
  }

  Future<void> checkFocusedPlacement(int targetWidth, int targetHeight) async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpointService = NaiApiEndpointService();
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );
    final source = _solidPng(width: 256, height: 256, r: 10, g: 20, b: 30);
    final mask = _rectMaskPng(
      width: 256,
      height: 256,
      x: 80,
      y: 80,
      rectWidth: 96,
      rectHeight: 96,
    );
    final generated = _solidPng(
      width: 1024,
      height: 1024,
      r: 200,
      g: 210,
      b: 220,
    );
    final future = service
        .generateImageStream(
          ImageParams(
            action: ImageGenerationAction.infill,
            model: 'nai-diffusion-4-5-full',
            width: targetWidth,
            height: targetHeight,
            sourceImage: source,
            maskImage: mask,
            inpaintFocusRegion: const InpaintFocusRegion(
              x: 64,
              y: 64,
              width: 128,
              height: 128,
              context: 16,
            ),
          ),
        )
        .toList();
    await _waitForRequestCount(adapter, 1);
    adapter.requests.single.completeWithMsgpackMessages([
      {
        'event_type': 'intermediate',
        'samp_ix': 0,
        'step_ix': 0,
        'image': generated,
      },
      {'event_type': 'final', 'samp_ix': 0, 'image': generated},
    ]);
    final chunks = await future.timeout(const Duration(seconds: 10));
    expect(chunks.any((chunk) => chunk.hasError), isFalse);
    final placement = chunks.first.inpaintPreviewPlacement!;
    expect(placement.sourceImage, source);
    expect(
      (
        placement.xPercent,
        placement.yPercent,
        placement.widthPercent,
        placement.heightPercent,
      ),
      (.25, .25, .5, .5),
    );
    final display = img.decodePng(chunks.last.finalImage!)!;
    expect((display.width, display.height), (256, 256));
    expect(display.getPixel(0, 0).r.toInt(), 10);
    expect(display.getPixel(128, 128).r.toInt(), greaterThan(190));
    dio.close(force: true);
  }

  test(
    'focused inpaint stream places its crop and returns full-source artifacts',
    () => checkFocusedPlacement(256, 256),
  );
  test(
    'a smaller full-frame target does not clip the focus or shift its preview and patch',
    () => checkFocusedPlacement(128, 192),
  );

  test(
    'stream inpaint preview reuses full-frame artifacts and final composites',
    () async {
      final adapter = _PendingDioAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final endpointService = NaiApiEndpointService();
      final service = NAIImageGenerationApiService(
        dio,
        NAIImageEnhancementApiService(dio, endpointService),
        endpointService,
      );

      final source = _solidPng(width: 256, height: 256, r: 10, g: 20, b: 30);
      final mask = _rectMaskPng(
        width: 256,
        height: 256,
        x: 120,
        y: 120,
        rectWidth: 16,
        rectHeight: 16,
      );
      final generated = _solidPng(
        width: 256,
        height: 256,
        r: 200,
        g: 210,
        b: 220,
      );

      final chunksFuture = service
          .generateImageStream(
            ImageParams(
              action: ImageGenerationAction.infill,
              model: 'nai-diffusion-4-5-full-inpainting',
              width: 256,
              height: 256,
              sourceImage: source,
              maskImage: mask,
            ),
          )
          .toList();
      await _waitForRequestCount(adapter, 1);

      adapter.requests.single.completeWithMsgpackMessages([
        {
          'event_type': 'intermediate',
          'samp_ix': 0,
          'step_ix': 0,
          'image': generated,
        },
        {'event_type': 'final', 'samp_ix': 0, 'image': generated},
      ]);

      final chunks = await chunksFuture.timeout(const Duration(seconds: 2));
      final placement = chunks.first.inpaintPreviewPlacement;
      final decoded = img.decodeImage(chunks.last.finalImage!)!;

      expect(chunks, hasLength(2));
      expect(placement, isNotNull);
      expect(placement!.sourceImage, orderedEquals(source));
      expect(placement.hasMask, isTrue);
      expect(placement.xPercent, 0);
      expect(placement.yPercent, 0);
      expect(placement.widthPercent, 1);
      expect(placement.heightPercent, 1);
      final previewMask = img.decodeImage(placement.maskImage!)!;
      expect(previewMask.width, 256);
      expect(previewMask.height, 256);
      expect(previewMask.getPixel(0, 0).a.toInt(), 0);
      expect(previewMask.getPixel(128, 128).a.toInt(), greaterThan(250));

      expect(decoded.getPixel(0, 0).r.toInt(), equals(10));
      expect(decoded.getPixel(0, 0).g.toInt(), equals(20));
      expect(decoded.getPixel(0, 0).b.toInt(), equals(30));
      expect(decoded.getPixel(128, 128).r.toInt(), greaterThan(190));
      expect(decoded.getPixel(128, 128).g.toInt(), greaterThan(200));
      expect(decoded.getPixel(128, 128).b.toInt(), greaterThan(210));
    },
  );

  test('stream outpaint final preserves official raw service image', () async {
    final adapter = _PendingDioAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final endpointService = NaiApiEndpointService();
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );

    final source = _solidPng(width: 256, height: 256, r: 10, g: 20, b: 30);
    final mask = _rectMaskPng(
      width: 256,
      height: 256,
      x: 224,
      y: 0,
      rectWidth: 32,
      rectHeight: 256,
    );
    final generated = _solidPng(
      width: 256,
      height: 256,
      r: 200,
      g: 210,
      b: 220,
    );

    final chunksFuture = service
        .generateImageStream(
          ImageParams(
            action: ImageGenerationAction.infill,
            model: 'nai-diffusion-4-5-full-inpainting',
            width: 256,
            height: 256,
            sourceImage: source,
            maskImage: mask,
            isOutpaint: true,
          ),
        )
        .toList();
    await _waitForRequestCount(adapter, 1);

    adapter.requests.single.completeWithMsgpackMessages([
      {'event_type': 'final', 'samp_ix': 0, 'image': generated},
    ]);

    final chunks = await chunksFuture.timeout(const Duration(seconds: 2));
    final decoded = img.decodeImage(chunks.single.finalImage!)!;

    expect(decoded.getPixel(0, 0).r.toInt(), equals(200));
    expect(decoded.getPixel(0, 0).g.toInt(), equals(210));
    expect(decoded.getPixel(0, 0).b.toInt(), equals(220));
    expect(decoded.getPixel(240, 128).r.toInt(), equals(200));
    expect(decoded.getPixel(240, 128).g.toInt(), equals(210));
    expect(decoded.getPixel(240, 128).b.toInt(), equals(220));
  });

  test('cancelGeneration must abort the connection on the wire', () async {
    // 真实 socket 验证：取消必须让服务器观察到连接断开，
    // 否则 NovelAI 不会释放账号并发额度，后续请求持续 429。
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close());

    final requestReceived = Completer<void>();
    final connectionClosed = Completer<void>();
    server.listen((socket) {
      socket.listen(
        (_) {
          if (!requestReceived.isCompleted) requestReceived.complete();
        },
        onDone: () {
          if (!connectionClosed.isCompleted) connectionClosed.complete();
        },
        onError: (_) {
          if (!connectionClosed.isCompleted) connectionClosed.complete();
        },
      );
    });

    // 与 imageGenerationDioClient 一致：默认 HTTP/1.1 适配器
    final dio = Dio();
    final endpointService = NaiApiEndpointService()
      ..setCurrent(
        NaiApiEndpointConfig.fromInput(mainBaseUrl: '127.0.0.1:${server.port}'),
      );
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpointService),
      endpointService,
    );

    final generation = service
        .generateImageStream(const ImageParams(prompt: 'abort on wire'))
        .drain<Object?>()
        .then<Object?>((_) => null)
        .catchError((_) => null);

    // 服务器已收到请求但故意不响应（模拟 NAI 正在排队出图）
    await requestReceived.future.timeout(const Duration(seconds: 10));
    expect(connectionClosed.isCompleted, isFalse);

    service.cancelGeneration();

    await connectionClosed.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () => fail(
        'cancelGeneration() did not abort the connection: the server never '
        'observed a disconnect, so NovelAI would keep the per-account '
        'generation slot busy',
      ),
    );

    await generation;
  });
}

Future<void> _waitForOptionalRequest(_PendingDioAdapter adapter) async {
  for (var attempt = 0; attempt < 10; attempt += 1) {
    if (adapter.requests.isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<void> _waitForRequestCount(
  _PendingDioAdapter adapter,
  int expectedCount,
) async {
  // 重绘预处理已移入后台 isolate，请求发出前存在真实耗时；
  // 条件满足即返回，上限放宽不会拖慢通过路径。
  for (var attempt = 0; attempt < 500; attempt += 1) {
    if (adapter.requests.length >= expectedCount) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Expected $expectedCount request(s), got ${adapter.requests.length}.');
}

class _PendingDioAdapter implements HttpClientAdapter {
  final List<_PendingRequest> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final request = _PendingRequest(options, requestStream, cancelFuture);
    requests.add(request);
    return request.response.future;
  }

  @override
  void close({bool force = false}) {}
}

Uint8List _solidPng({
  required int width,
  required int height,
  required int r,
  required int g,
  required int b,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _rectMaskPng({
  required int width,
  required int height,
  required int x,
  required int y,
  required int rectWidth,
  required int rectHeight,
}) {
  final mask = img.Image(width: width, height: height);
  img.fill(mask, color: img.ColorRgba8(0, 0, 0, 255));
  for (var py = y; py < y + rectHeight; py++) {
    for (var px = x; px < x + rectWidth; px++) {
      mask.setPixelRgba(px, py, 255, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(mask));
}

class _PendingRequest {
  _PendingRequest(
    this.options,
    this.requestStream,
    Future<void>? cancelFuture,
  ) {
    cancelFuture?.then((_) {
      if (!_cancelled.isCompleted) {
        _cancelled.complete();
      }
    });
  }

  final RequestOptions options;
  final Stream<Uint8List>? requestStream;
  final Completer<ResponseBody> response = Completer<ResponseBody>();
  final Completer<void> _cancelled = Completer<void>();

  Future<bool> cancelledWithin(Duration timeout) async {
    try {
      await _cancelled.future.timeout(timeout);
      return true;
    } on TimeoutException {
      return false;
    }
  }

  void completeWithEmptyZip() {
    final bytes = ZipEncoder().encode(Archive()) ?? const <int>[];
    response.complete(
      ResponseBody.fromBytes(
        bytes,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/x-zip-compressed'],
        },
      ),
    );
  }

  void completeWithZipImage(Uint8List imageBytes) {
    final archive = Archive()
      ..addFile(ArchiveFile('image.png', imageBytes.length, imageBytes));
    final bytes = ZipEncoder().encode(archive) ?? const <int>[];
    response.complete(
      ResponseBody.fromBytes(
        bytes,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/x-zip-compressed'],
        },
      ),
    );
  }

  void completeWithEmptyStream() {
    response.complete(
      ResponseBody.fromBytes(
        const <int>[],
        200,
        headers: {
          Headers.contentTypeHeader: ['application/x-msgpack'],
        },
      ),
    );
  }

  void completeWithMsgpackMessages(List<Map<String, Object?>> messages) {
    final bytes = <int>[];
    for (final message in messages) {
      final encoded = msgpack.serialize(message);
      final length = encoded.length;
      bytes
        ..add((length >> 24) & 0xFF)
        ..add((length >> 16) & 0xFF)
        ..add((length >> 8) & 0xFF)
        ..add(length & 0xFF)
        ..addAll(encoded);
    }
    response.complete(
      ResponseBody.fromBytes(
        Uint8List.fromList(bytes),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/x-msgpack'],
        },
      ),
    );
  }

  void completeWithError(Object error) {
    response.completeError(error);
  }
}

void _expectSameImagePixels(img.Image actual, img.Image expected) {
  expect((actual.width, actual.height), (expected.width, expected.height));
  for (var y = 0; y < actual.height; y++) {
    for (var x = 0; x < actual.width; x++) {
      final a = actual.getPixel(x, y);
      final b = expected.getPixel(x, y);
      expect(
        (a.r.toInt(), a.g.toInt(), a.b.toInt(), a.a.toInt()),
        (b.r.toInt(), b.g.toInt(), b.b.toInt(), b.a.toInt()),
        reason: 'Pixel mismatch at $x,$y',
      );
    }
  }
}
