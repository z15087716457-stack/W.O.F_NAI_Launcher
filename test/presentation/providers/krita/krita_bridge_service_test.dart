import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/krita/krita_bridge_models.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Turbo bridge reports effective settings and keeps the original draft',
    () async {
      const raw = ImageParams(
        model: ImageModels.animeDiffusionV5FullMedium,
        steps: 37,
        sampler: Samplers.kDpmpp2m,
        cfgRescale: .65,
        negativePrompt: 'retained negative',
      );
      final sent = <Map<String, dynamic>>[];
      final service = KritaBridgeService(
        readBaseParams: () => raw,
        readCharacters: () => [
          {'prompt': 'positive', 'uc': 'retained character negative'},
        ],
        send: sent.add,
        isUiGenerating: () => false,
        generateStream: (_) => throw StateError('read only'),
        generateFallback: (_) => throw StateError('read only'),
        registerExternalImage: (_, {required params, addToDisplay}) async =>
            null,
        cancelGeneration: () {},
      );
      await service.handle(const KritaGetParamsMessage(id: 'turbo-read'));
      final reply = sent.single;
      expect(reply['steps'], 14);
      expect(reply['sampler'], Samplers.kEulerAncestral);
      expect(reply['cfg_rescale'], 0);
      expect(reply['negative_prompt'], isEmpty);
      expect(reply['characters'].single['uc'], isEmpty);
      expect(reply['model_constraints']['fixed_uc_preset'], 0);
      expect(raw.steps, 37);
      expect(raw.negativePrompt, 'retained negative');
    },
  );

  group('KritaBridgeService', () {
    test('responds to get_params with current generation snapshot', () async {
      final sent = <Map<String, dynamic>>[];
      final service = KritaBridgeService(
        readBaseParams: () => const ImageParams(
          prompt: '1girl',
          negativePrompt: 'bad hands',
          model: 'nai-diffusion-4-curated-preview',
          sampler: 'k_euler',
          steps: 30,
          scale: 5.5,
          seed: 123,
          width: 1024,
          height: 1024,
          strength: 0.45,
          noise: 0.1,
          inpaintStrength: 0.8,
        ),
        send: sent.add,
        isUiGenerating: () => false,
        generateStream: (_) => const Stream.empty(),
        generateFallback: (_) async => const [],
        registerExternalImage: (_, {required params, addToDisplay}) async =>
            null,
        cancelGeneration: () {},
      );

      await service.handle(const KritaGetParamsMessage(id: 'params-1'));

      expect(sent, hasLength(1));
      expect(sent.single, containsPair('type', 'params'));
      expect(sent.single['id'], 'params-1');
      expect(sent.single['prompt'], '1girl');
      expect(sent.single['negative_prompt'], 'bad hands');
      expect(sent.single['model'], 'nai-diffusion-4-curated-preview');
      expect(sent.single['sampler'], 'k_euler');
      expect(sent.single['steps'], 30);
      expect(sent.single['cfg_scale'], 5.5);
      expect(sent.single['seed'], 123);
      expect(sent.single['width'], 1024);
      expect(sent.single['height'], 1024);
      expect(sent.single['strength'], 0.45);
      expect(sent.single['noise'], 0.1);
      expect(sent.single['inpaint_strength'], 0.8);
      expect(sent.single['quality_toggle'], isTrue);
      expect(sent.single['quality_preset'], 'standard');
      expectNoSensitiveBridgeData(sent.single);
    });

    test('responds to get_params with composed launcher prompts', () async {
      final sent = <Map<String, dynamic>>[];
      final service = KritaBridgeService(
        readBaseParams: () => const ImageParams(
          prompt: 'base prompt',
          negativePrompt: 'base negative',
        ),
        readPromptSnapshot: (params) => (
          prompt: 'fixed prefix, ${params.prompt}, fixed suffix',
          negativePrompt: 'negative fixed prefix, ${params.negativePrompt}',
        ),
        send: sent.add,
        isUiGenerating: () => false,
        generateStream: (_) => const Stream.empty(),
        generateFallback: (_) async => const [],
        registerExternalImage: (_, {required params, addToDisplay}) async =>
            null,
        cancelGeneration: () {},
      );

      await service.handle(const KritaGetParamsMessage(id: 'params-fixed'));

      expect(sent, hasLength(1));
      expect(sent.single['prompt'], 'fixed prefix, base prompt, fixed suffix');
      expect(
        sent.single['negative_prompt'],
        'negative fixed prefix, base negative',
      );
    });

    test(
      'rejects all automated external generation and quote messages without running NAI requests',
      () async {
        final sent = <Map<String, dynamic>>[];
        var streamCalled = false;
        var fallbackCalled = false;
        var registeredCalled = false;
        final service = KritaBridgeService(
          readBaseParams: () => const ImageParams(),
          prepareParams: (_, __) => fail('disabled generation prepared'),
          onGenerationEnqueued: () => fail('disabled generation rolled'),
          send: sent.add,
          isUiGenerating: () => false,
          generateStream: (_) {
            streamCalled = true;
            return const Stream.empty();
          },
          generateFallback: (_) async {
            fallbackCalled = true;
            return const [];
          },
          registerExternalImage: (_, {required params, addToDisplay}) async {
            registeredCalled = true;
            return null;
          },
          cancelGeneration: () {},
        );

        final messages = <KritaBridgeMessage>[
          const KritaGenerateMessage(id: 'gen-1', payload: {}),
          KritaImg2ImgMessage(
            id: 'img-1',
            image: Uint8List.fromList([1]),
            prompt: 'cat',
            negativePrompt: '',
            strength: 0.5,
            noise: 0.0,
          ),
          KritaInpaintMessage(
            id: 'inpaint-1',
            image: Uint8List.fromList([1]),
            mask: Uint8List.fromList([1]),
            prompt: 'repair',
            negativePrompt: '',
            strength: 0.7,
            noise: 0.0,
            inpaintStrength: 1.0,
            maskClosingIterations: 0,
            maskExpansionIterations: 0,
          ),
          const KritaQuoteMessage(id: 'quote-1', payload: {}),
        ];

        for (final message in messages) {
          await service.handle(message);
        }

        expect(streamCalled, isFalse);
        expect(fallbackCalled, isFalse);
        expect(registeredCalled, isFalse);
        expect(service.isBridgeGenerating, isFalse);
        expect(sent, hasLength(messages.length));
        for (var i = 0; i < messages.length; i++) {
          expect(sent[i]['type'], 'error');
          expect(sent[i]['id'], messages[i].id);
          expect(sent[i]['code'], KritaBridgeErrorCode.invalidRequest.value);
          expectNoSensitiveBridgeData(sent[i]);
        }
      },
    );

    test(
      'handles cancel and disconnect safely when no bridge generation is active',
      () async {
        final sent = <Map<String, dynamic>>[];
        var cancelCalled = false;
        final service = KritaBridgeService(
          readBaseParams: () => const ImageParams(),
          send: sent.add,
          isUiGenerating: () => false,
          generateStream: (_) => const Stream.empty(),
          generateFallback: (_) async => const [],
          registerExternalImage: (_, {required params, addToDisplay}) async =>
              null,
          cancelGeneration: () {
            cancelCalled = true;
          },
        );

        await service.handle(const KritaCancelMessage(id: 'cancel-none'));
        service.handleClientDisconnected();

        expect(cancelCalled, isFalse);
        expect(sent, hasLength(1));
        expect(sent.single['type'], 'error');
        expect(sent.single['id'], 'cancel-none');
        expect(sent.single['code'], KritaBridgeErrorCode.invalidRequest.value);
      },
    );
  });
}

void expectNoSensitiveBridgeData(Map<String, dynamic> message) {
  const forbiddenFragments = [
    'token',
    'access_key',
    'accesskey',
    'api_key',
    'apikey',
    'account',
    'endpoint',
    'base_url',
    'baseurl',
    'cookie',
    'session',
    'pst-',
    'bearer ',
  ];

  void check(Object? value) {
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key.toString().toLowerCase();
        for (final fragment in forbiddenFragments) {
          expect(
            key,
            isNot(contains(fragment)),
            reason: 'Bridge payload leaked sensitive key: ${entry.key}',
          );
        }
        check(entry.value);
      }
      return;
    }

    if (value is Iterable) {
      for (final item in value) {
        check(item);
      }
      return;
    }

    if (value is String) {
      final lower = value.toLowerCase();
      for (final fragment in forbiddenFragments) {
        expect(
          lower,
          isNot(contains(fragment)),
          reason: 'Bridge payload leaked sensitive text.',
        );
      }
    }
  }

  check(message);
}
