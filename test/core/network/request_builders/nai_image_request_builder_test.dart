import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/enums/quality_tag_preset.dart';
import 'package:nai_launcher/core/network/request_builders/nai_image_request_builder.dart';
import 'package:nai_launcher/core/utils/nai_api_utils.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';

void main() {
  test('ordinary generation enforces the same grid and area as quoting', () {
    Map<String, dynamic> build(int w, int h) =>
        NAIImageRequestBuilder(
          params: ImageParams(width: w, height: h),
          encodeVibe: _fakeEncodeVibe,
        ).buildBaseParameters(
          sampler: 'k_euler',
          seed: 0,
          effectiveNegativePrompt: '',
          isStream: true,
        );
    expect(() => build(1000, 1000), throwsArgumentError);
    expect(() => build(2048, 2048), throwsArgumentError);
    expect(build(2048, 1536)['height'], 1536);
  });

  test(
    'V5 precise references use bucketed PNG, new captions and zero secondary strength',
    () async {
      final source = _validPngBytes(width: 8, height: 4);
      final references = [
        for (final (type, prefer) in [
          (PreciseRefType.character, true),
          (PreciseRefType.characterAndStyle, false),
          (PreciseRefType.outfit, null),
        ])
          PreciseReference(
            image: source,
            type: type,
            preferSameOutfit: prefer,
            strength: 4.2,
            fidelity: 0.4,
          ),
      ];
      final result = await NAIImageRequestBuilder(
        params: ImageParams(
          model: ImageModels.animeDiffusionV5Curated,
          preciseReferences: references,
        ),
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: 'k_euler');
      final parameters = result.requestParameters;
      expect(_preciseCaptions(parameters), [
        'character_mainoutfit',
        'character&style_anyoutfit',
        'costume',
      ]);
      expect(parameters['director_reference_strength_values'], [4.2, 4.2, 4.2]);
      expect(parameters['director_reference_secondary_strength_values'], [
        0.0,
        0.0,
        0.0,
      ]);
      for (final encoded
          in parameters['director_reference_images'] as List<String>) {
        final image = img.decodePng(base64Decode(encoded))!;
        expect((image.width, image.height), (1408, 704));
      }
    },
  );

  test(
    'PR overrides honor V5 inpainting and V4.5 outfit capabilities',
    () async {
      final source = NAIApiUtils.markNormalizedPreciseReferencePng(
        _validPngBytes(),
      );
      final references = [
        PreciseReference(image: source, type: PreciseRefType.outfit),
        PreciseReference(
          image: source,
          type: PreciseRefType.character,
          preferSameOutfit: true,
        ),
        PreciseReference(
          image: source,
          type: PreciseRefType.characterAndStyle,
          preferSameOutfit: false,
          fidelity: 0.5,
        ),
        PreciseReference(
          image: source,
          type: PreciseRefType.style,
          enabled: false,
        ),
      ];
      final v5Infill = <String, dynamic>{};
      await NAIImageRequestBuilder(
        params: const ImageParams(
          model: ImageModels.animeDiffusionV5FullInpainting,
          action: ImageGenerationAction.infill,
        ),
        preciseReferences: references,
        encodeVibe: _fakeEncodeVibe,
      ).buildPreciseReferenceParameters(v5Infill);
      expect(v5Infill, isEmpty);
      final v45Infill = <String, dynamic>{};
      await NAIImageRequestBuilder(
        params: const ImageParams(
          model: ImageModels.animeDiffusionV45FullInpainting,
          action: ImageGenerationAction.infill,
        ),
        preciseReferences: references,
        encodeVibe: _fakeEncodeVibe,
      ).buildPreciseReferenceParameters(v45Infill);
      expect(_preciseCaptions(v45Infill), ['character', 'character&style']);
      expect(v45Infill['director_reference_secondary_strength_values'], [
        0.0,
        0.5,
      ]);
    },
  );

  test(
    'skipped V4.5 outfit references leave Vibe active and PR is capped at 16',
    () async {
      final source = NAIApiUtils.markNormalizedPreciseReferencePng(
        _validPngBytes(),
      );
      final outfit = PreciseReference(
        image: source,
        type: PreciseRefType.outfit,
      );
      final params = ImageParams(
        model: ImageModels.animeDiffusionV45Full,
        preciseReferences: [outfit],
        vibeReferencesV4: const [
          VibeReference(displayName: 'encoded', vibeEncoding: 'vibe-code'),
        ],
      );
      final result = await NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: 'k_euler');
      expect(result.requestParameters['director_reference_images'], isNull);
      expect(result.requestParameters['reference_image_multiple'], [
        'vibe-code',
      ]);

      final capped = <String, dynamic>{};
      await NAIImageRequestBuilder(
        params: params,
        preciseReferences: [
          outfit,
          ...List.filled(17, outfit.copyWith(type: PreciseRefType.character)),
        ],
        encodeVibe: _fakeEncodeVibe,
      ).buildPreciseReferenceParameters(capped);
      expect(_preciseCaptions(capped), List.filled(16, 'character'));
    },
  );

  test(
    'unsupported V5 and infill never encode or send retained Vibes',
    () async {
      for (final model in [
        'nai-diffusion-5-full',
        'nai-diffusion-5-curated',
        'nai-diffusion-5-full-medium',
        'nai-diffusion-4-5-full',
      ]) {
        for (final stream in [false, true]) {
          var encodes = 0;
          final params = ImageParams(
            model: model,
            action: model.contains('4-5')
                ? ImageGenerationAction.infill
                : ImageGenerationAction.generate,
            vibeReferencesV4: [
              VibeReference(
                displayName: 'retained',
                vibeEncoding: 'old',
                rawImageData: Uint8List.fromList([1]),
              ),
            ],
          );
          final payload = <String, dynamic>{};
          final result = await NAIImageRequestBuilder(
            params: params,
            encodeVibe:
                (image, {required model, informationExtracted = 1}) async {
                  encodes++;
                  return 'unexpected';
                },
          ).buildVibeTransferParameters(payload, isStream: stream);
          expect(payload, isEmpty);
          expect(result, isEmpty);
          expect(encodes, 0);
          expect(params.vibeReferencesV4.single.enabled, isTrue);
        }
      }
    },
  );
  test(
    'V5 encoded-only remnants and infill omit Vibe arrays in full requests',
    () async {
      for (final model in [
        'nai-diffusion-5-full',
        'nai-diffusion-5-curated',
        'nai-diffusion-5-full-medium',
        'nai-diffusion-4-5-full',
      ]) {
        for (final stream in [false, true]) {
          final params = ImageParams(
            model: model,
            action: model.contains('4-5')
                ? ImageGenerationAction.infill
                : ImageGenerationAction.img2img,
            sourceImage: _validPngBytes(),
            vibeReferencesV4: const [
              VibeReference(displayName: 'old', vibeEncoding: 'v45-encoding'),
            ],
          );
          final built = await NAIImageRequestBuilder(
            params: params,
            encodeVibe:
                (image, {required model, informationExtracted = 1}) async {
                  fail('encoding must not be called');
                },
          ).build(sampler: Samplers.kEuler, isStream: stream);
          for (final key in [
            'reference_image_multiple',
            'reference_strength_multiple',
            'reference_information_extracted_multiple',
          ]) {
            expect(built.requestParameters.containsKey(key), isFalse);
          }
          expect(params.vibeReferencesV4.single.vibeEncoding, 'v45-encoding');
        }
      }
    },
  );
  group('NAIImageRequestBuilder.build', () {
    test(
      'old Furry uses prefix quality and its model-specific UC id',
      () async {
        final result = await NAIImageRequestBuilder(
          params: const ImageParams(
            model: ImageModels.furryDiffusion,
            prompt: 'anthro wolf',
            ucPreset: UcPresets.lowQualityApiValue,
          ),
          encodeVibe: _fakeEncodeVibe,
        ).build(sampler: Samplers.kEuler);
        expect(
          result.requestData['input'],
          'masterpiece, best quality, anthro wolf',
        );
        expect(result.requestParameters['ucPreset'], UCPresets.lowQuality);
        expect(
          result.requestParameters['negative_prompt'],
          UcPresets.furryPresets[UcPresetType.lowQuality],
        );
      },
    );

    test('preset left over from another model is sent as None', () async {
      final result = await NAIImageRequestBuilder(
        params: const ImageParams(
          model: ImageModels.animeDiffusionV5Full,
          prompt: '1girl',
          negativePrompt: 'blurry',
          ucPreset: UcPresets.lowQualityApiValue,
        ),
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: Samplers.kEuler);
      expect(result.requestParameters['ucPreset'], UcPresets.noneApiValue);
      expect(result.requestParameters['tag_hint_uc_preset'], 0);
      expect(result.requestParameters['negative_prompt'], 'blurry');
    });

    test('uses model-specific params_version for img2img requests', () async {
      final source = _validPngBytes();
      for (final (model, expectedVersion) in [
        (ImageModels.animeDiffusionV4Full, 3),
        (ImageModels.animeDiffusionV45Full, 3),
        (ImageModels.animeDiffusionV45Curated, 3),
        (ImageModels.animeDiffusionV5Full, 4),
        (ImageModels.animeDiffusionV5Curated, 4),
      ]) {
        final result = await NAIImageRequestBuilder(
          params: ImageParams(
            model: model,
            action: ImageGenerationAction.img2img,
            sourceImage: source,
          ),
          encodeVibe: _fakeEncodeVibe,
        ).build(sampler: Samplers.kEuler);

        expect(
          result.requestData['parameters']['params_version'],
          expectedVersion,
          reason: model,
        );
      }
    });

    test('should keep provided sampler and stream mode difference', () async {
      const params = ImageParams(model: 'nai-diffusion-4-full');
      final builder = NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      );

      final nonStreamResult = await builder.build(sampler: 'mapped_sampler');
      expect(nonStreamResult.requestParameters['sampler'], 'mapped_sampler');
      expect(nonStreamResult.requestParameters.containsKey('stream'), isFalse);

      final streamResult = await builder.build(
        sampler: 'raw_stream_sampler',
        isStream: true,
      );
      expect(streamResult.requestParameters['sampler'], 'raw_stream_sampler');
      expect(streamResult.requestParameters['stream'], 'msgpack');
    });

    test(
      'should send effective prompt while forwarding native preset flags',
      () async {
        final params = ImageParams(
          prompt: '1girl, sunset',
          negativePrompt: 'bad hands',
          model: ImageModels.animeDiffusionV45Full,
          qualityToggle: true,
          ucPreset: UcPresets.toApiValue(UcPresetType.heavy),
        );
        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final parameters = result.requestParameters;
        final preset = UcPresets.getPresetContent(
          ImageModels.animeDiffusionV45Full,
          UcPresetType.heavy,
        );

        expect(
          result.requestData['input'],
          equals(
            '1girl, sunset, location, very aesthetic, masterpiece, no text',
          ),
        );
        expect(parameters['negative_prompt'], equals('$preset, bad hands'));
        expect(parameters['qualityToggle'], isTrue);
        expect(parameters['ucPreset'], equals(0));
        expect(
          parameters['v4_prompt']['caption']['base_caption'],
          equals(
            '1girl, sunset, location, very aesthetic, masterpiece, no text',
          ),
        );
        expect(
          parameters['v4_negative_prompt']['caption']['base_caption'],
          equals('$preset, bad hands'),
        );
      },
    );

    test('should build all V5 quality presets with exact text and hints', () async {
      final cases = <({QualityTagPreset preset, String prompt, int hint, bool toggle})>[
        (
          preset: QualityTagPreset.standard,
          prompt:
              '1girl, transparent background, very aesthetic, masterpiece, no text',
          hint: 1,
          toggle: true,
        ),
        (
          preset: QualityTagPreset.light,
          prompt:
              '1girl, transparent background, very aesthetic, amazing quality, no text',
          hint: 3,
          toggle: true,
        ),
        (
          preset: QualityTagPreset.none,
          prompt: '1girl, transparent background',
          hint: 0,
          toggle: false,
        ),
      ];

      for (final entry in cases) {
        final result = await NAIImageRequestBuilder(
          params: ImageParams(
            prompt: '1girl',
            model: ImageModels.animeDiffusionV5Full,
            qualityToggle: entry.toggle,
            qualityTagPreset: entry.preset,
            transparentBackground: true,
            ucPreset: UcPresets.noneApiValue,
          ),
          encodeVibe: _fakeEncodeVibe,
        ).build(sampler: Samplers.kEuler);

        expect(result.effectivePrompt, entry.prompt);
        expect(result.requestData['input'], entry.prompt);
        expect(
          result.requestParameters['v4_prompt']['caption']['base_caption'],
          entry.prompt,
        );
        expect(result.requestParameters['qualityToggle'], entry.toggle);
        expect(result.requestParameters['tag_hint_qt'], entry.hint);
      }
    });

    test('should match web SMEA thresholds and img2img disabling', () async {
      const belowThreshold = ImageParams(
        model: ImageModels.animeDiffusionV3,
        width: 1472,
        height: 1472,
        smeaAuto: true,
      );
      const aboveThreshold = ImageParams(
        model: ImageModels.animeDiffusionV3,
        width: 1536,
        height: 1536,
        smeaAuto: true,
      );
      final img2img = ImageParams(
        model: ImageModels.animeDiffusionV3,
        action: ImageGenerationAction.img2img,
        sourceImage: _validPngBytes(),
        smeaAuto: false,
        smea: true,
        smeaDyn: true,
      );

      final belowResult = await NAIImageRequestBuilder(
        params: belowThreshold,
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: Samplers.kEulerAncestral);
      final aboveResult = await NAIImageRequestBuilder(
        params: aboveThreshold,
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: Samplers.kEulerAncestral);
      final img2imgResult = await NAIImageRequestBuilder(
        params: img2img,
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: Samplers.kEulerAncestral);

      expect(belowResult.requestParameters['sm'], isFalse);
      expect(aboveResult.requestParameters['sm'], isTrue);
      expect(aboveResult.requestParameters['sm_dyn'], isFalse);
      expect(img2imgResult.requestParameters['sm'], isFalse);
      expect(img2imgResult.requestParameters['sm_dyn'], isFalse);
    });

    test('should throw ArgumentError when sampler is empty', () async {
      const params = ImageParams();
      final builder = NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      );

      expect(() => builder.build(sampler: ''), throwsA(isA<ArgumentError>()));
    });

    test(
      'should keep explicit centers and give all six characters a fallback',
      () async {
        final params = ImageParams(
          model: ImageModels.animeDiffusionV45Full,
          useCoords: true,
          characters: [
            const CharacterPrompt(
              prompt: 'explicit',
              negativePrompt: 'explicit negative',
              positionX: 0.37,
              positionY: 0.64,
            ),
            for (var index = 1; index < 6; index++)
              CharacterPrompt(prompt: 'character $index'),
          ],
        );
        final result = await NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        ).build(sampler: 'k_euler');

        final v4Prompt =
            result.requestParameters['v4_prompt'] as Map<String, dynamic>;
        final caption = v4Prompt['caption'] as Map<String, dynamic>;
        final captions = caption['char_captions'] as List<dynamic>;
        final explicitCenter =
            (captions.first as Map<String, dynamic>)['centers']
                as List<dynamic>;
        final lastCenter =
            (captions.last as Map<String, dynamic>)['centers'] as List<dynamic>;

        expect(explicitCenter.single, equals({'x': 0.37, 'y': 0.64}));
        expect(lastCenter.single, equals({'x': 0.8, 'y': 0.75}));
        expect(
          result
              .requestParameters['v4_negative_prompt']['caption']['char_captions'][0]['centers'][0],
          equals({'x': 0.37, 'y': 0.64}),
        );
      },
    );

    test(
      'should apply native quality and UC presets only at request boundary',
      () async {
        final params = ImageParams(
          prompt: 'fixed positive, user positive',
          negativePrompt: 'fixed negative, user negative',
          model: ImageModels.animeDiffusionV45Full,
          qualityToggle: true,
          ucPreset: UcPresets.toApiValue(UcPresetType.heavy),
        );
        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final preset = UcPresets.getPresetContent(
          ImageModels.animeDiffusionV45Full,
          UcPresetType.heavy,
        );

        expect(
          result.effectivePrompt,
          equals(
            'fixed positive, user positive, location, very aesthetic, masterpiece, no text',
          ),
        );
        expect(
          result.effectiveNegativePrompt,
          equals('$preset, fixed negative, user negative'),
        );
        expect(result.requestData['input'], equals(result.effectivePrompt));
        expect(
          result.requestParameters['negative_prompt'],
          equals(result.effectiveNegativePrompt),
        );
        expect(result.requestParameters['ucPreset'], equals(0));
        expect(result.effectiveNegativePrompt, isNot(contains('nsfw')));
      },
    );

    test('should return vibeEncodingMap in both stream modes', () async {
      final params = ImageParams(
        model: 'nai-diffusion-4-full',
        vibeReferencesV4: [
          VibeReference(
            displayName: 'raw',
            vibeEncoding: '',
            rawImageData: Uint8List.fromList([1, 2, 3]),
            sourceType: VibeSourceType.rawImage,
          ),
          const VibeReference(
            displayName: 'pre',
            vibeEncoding: 'pre-encoded',
            sourceType: VibeSourceType.png,
          ),
        ],
      );

      final builder = NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      );

      final expectedEncodings = {0: 'encoded-vibe', 1: 'pre-encoded'};
      final nonStreamResult = await builder.build(
        sampler: 'sampler_non_stream',
      );
      expect(nonStreamResult.vibeEncodingMap, expectedEncodings);

      final streamResult = await builder.build(
        sampler: 'sampler_stream',
        isStream: true,
      );
      expect(streamResult.vibeEncodingMap, expectedEncodings);
    });

    test('should re-encode a Vibe created for a different model', () async {
      final params = ImageParams(
        model: 'nai-diffusion-4-5-full',
        vibeReferencesV4: [
          VibeReference(
            displayName: 'stale',
            vibeEncoding: 'stale-encoding',
            rawImageData: Uint8List.fromList([1, 2, 3]),
            encodingModel: 'nai-diffusion-4-full',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ],
      );

      final result = await NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: 'k_euler');

      expect(
        result.requestParameters['reference_image_multiple'],
        equals(['encoded-vibe']),
      );
      expect(result.vibeEncodingMap, equals({0: 'encoded-vibe'}));
    });

    test(
      'should omit disabled vibe transfer references from request payload',
      () async {
        const params = ImageParams(
          model: 'nai-diffusion-4-full',
          vibeReferencesV4: [
            VibeReference(
              displayName: 'disabled',
              vibeEncoding: 'disabled-encoded',
              sourceType: VibeSourceType.png,
              strength: 0.9,
              infoExtracted: 0.8,
              enabled: false,
            ),
            VibeReference(
              displayName: 'enabled',
              vibeEncoding: 'enabled-encoded',
              sourceType: VibeSourceType.png,
              strength: 0.4,
              infoExtracted: 0.3,
            ),
          ],
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');

        expect(
          result.requestParameters['reference_image_multiple'],
          equals(['enabled-encoded']),
        );
        expect(
          result.requestParameters['reference_strength_multiple'],
          equals([0.4]),
        );
        expect(
          result.requestParameters['reference_information_extracted_multiple'],
          equals([0.3]),
        );
        expect(result.vibeEncodingMap, equals({1: 'enabled-encoded'}));
      },
    );

    test('should forward uncapped vibe strength', () async {
      const params = ImageParams(
        model: 'nai-diffusion-4-full',
        vibeReferencesV4: [
          VibeReference(
            displayName: 'uncapped',
            vibeEncoding: 'encoded-vibe',
            sourceType: VibeSourceType.png,
            strength: 3.25,
          ),
        ],
      );

      final result = await NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: 'k_euler');

      expect(
        result.requestParameters['reference_strength_multiple'],
        equals([3.25]),
      );
    });

    test(
      'should not let disabled precise references block enabled vibe transfer',
      () async {
        final params = ImageParams(
          model: 'nai-diffusion-4-5-full',
          preciseReferences: [
            PreciseReference(
              image: _validPngBytes(),
              type: PreciseRefType.character,
              enabled: false,
            ),
          ],
          vibeReferencesV4: const [
            VibeReference(
              displayName: 'enabled',
              vibeEncoding: 'enabled-vibe',
              sourceType: VibeSourceType.png,
            ),
          ],
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');

        expect(
          result.requestParameters.containsKey('director_reference_images'),
          isFalse,
        );
        expect(
          result.requestParameters['reference_image_multiple'],
          equals(['enabled-vibe']),
        );
      },
    );

    test(
      'should omit disabled precise references from request payload',
      () async {
        final params = ImageParams(
          model: 'nai-diffusion-4-5-full',
          preciseReferences: [
            PreciseReference(
              image: _validPngBytes(width: 2, height: 2),
              type: PreciseRefType.character,
              strength: 0.9,
              fidelity: 0.8,
              enabled: false,
            ),
            PreciseReference(
              image: _validPngBytes(width: 3, height: 3),
              type: PreciseRefType.style,
              strength: 0.4,
              fidelity: 0.25,
            ),
          ],
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');

        expect(
          result.requestParameters['director_reference_images'],
          hasLength(1),
        );
        expect(
          result.requestParameters['director_reference_strength_values'],
          equals([0.4]),
        );
        expect(
          result
              .requestParameters['director_reference_secondary_strength_values'],
          equals([0.75]),
        );
        expect(
          result.requestParameters['director_reference_descriptions'],
          equals([
            {
              'caption': {'base_caption': 'style', 'char_captions': <Object>[]},
              'legacy_uc': false,
            },
          ]),
        );
      },
    );

    test(
      'V4.5 caps precise strength without rewriting fidelity or the V5 draft',
      () async {
        final params = ImageParams(
          model: 'nai-diffusion-4-5-full',
          preciseReferences: [
            PreciseReference(
              image: _validPngBytes(),
              type: PreciseRefType.character,
              strength: 1.5,
              fidelity: 1.5,
            ),
          ],
        );

        final result = await NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        ).build(sampler: 'k_euler');

        expect(
          result.requestParameters['director_reference_strength_values'],
          equals([1.0]),
        );
        expect(params.preciseReferences.single.strength, 1.5);
        final v5 = await NAIImageRequestBuilder(
          params: params.copyWith(model: 'nai-diffusion-5-full'),
          encodeVibe: _fakeEncodeVibe,
        ).build(sampler: 'k_euler');
        expect(
          v5.requestParameters['director_reference_strength_values'],
          equals([1.5]),
        );
        expect(
          result
              .requestParameters['director_reference_secondary_strength_values'],
          equals([-0.5]),
        );
      },
    );

    test('V4 ignores precise references', () async {
      final params = ImageParams(
        model: 'nai-diffusion-4-full',
        preciseReferences: [
          PreciseReference(
            image: _validPngBytes(),
            type: PreciseRefType.character,
          ),
        ],
      );

      final builder = NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      );

      final result = await builder.build(sampler: 'ddim_v3');
      expect(
        result.requestParameters.containsKey('director_reference_images'),
        isFalse,
      );
    });

    test('should include precise references for v4.5 model', () async {
      final params = ImageParams(
        model: 'nai-diffusion-4-5-full',
        preciseReferences: [
          PreciseReference(
            image: _validPngBytes(),
            type: PreciseRefType.character,
          ),
        ],
      );

      final builder = NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      );

      final result = await builder.build(sampler: 'k_euler');
      expect(
        result.requestParameters.containsKey('director_reference_images'),
        isTrue,
      );
    });

    test(
      'should reuse normalized precise reference image without reprocessing',
      () async {
        final normalizedBytes = NAIApiUtils.markNormalizedPreciseReferencePng(
          _validPngBytes(),
        );
        final params = ImageParams(
          model: 'nai-diffusion-4-5-full',
          preciseReferences: [
            PreciseReference(
              image: normalizedBytes,
              type: PreciseRefType.character,
            ),
          ],
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final encodedImages =
            result.requestParameters['director_reference_images'] as List;

        expect(base64Decode(encodedImages.single as String), normalizedBytes);
      },
    );

    test(
      'should normalize landscape precise references to official aspect target',
      () async {
        final normalizedBytes = await NAIApiUtils.ensurePngFormatAsync(
          _validPngBytes(width: 8, height: 4),
        );
        final decoded = img.decodeImage(normalizedBytes);

        expect(decoded, isNotNull);
        expect('${decoded!.width}x${decoded.height}', '1536x1024');
        expect(
          NAIApiUtils.isKnownNormalizedPreciseReferencePng(normalizedBytes),
          isTrue,
        );
      },
    );

    test(
      'should normalize square precise references to official square target',
      () {
        final normalizedBytes = NAIApiUtils.ensurePngFormat(
          _validPngBytes(width: 8, height: 8),
        );
        final decoded = img.decodeImage(normalizedBytes);

        expect(decoded, isNotNull);
        expect('${decoded!.width}x${decoded.height}', '1472x1472');
      },
    );

    test(
      'should round official fitted precise reference size before centering',
      () {
        final normalizedBytes = NAIApiUtils.ensurePngFormat(
          _solidPngBytes(width: 5, height: 3),
        );
        final decoded = img.decodeImage(normalizedBytes);

        expect(decoded, isNotNull);
        expect('${decoded!.width}x${decoded.height}', '1536x1024');
        expect(decoded.getPixel(768, 50).r.toInt(), 0);
        expect(decoded.getPixel(768, 51).r.toInt(), 255);
        expect(decoded.getPixel(768, 972).r.toInt(), 255);
        expect(decoded.getPixel(768, 973).r.toInt(), 0);
      },
    );

    test(
      'should normalize img2img source image to request dimensions',
      () async {
        final params = ImageParams(
          action: ImageGenerationAction.img2img,
          model: ImageModels.animeDiffusionV45Curated,
          width: 1472,
          height: 896,
          sourceImage: _validPngBytes(width: 1500, height: 900),
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final sourceBytes = base64Decode(
          result.requestParameters['image'] as String,
        );
        final decodedSource = img.decodeImage(sourceBytes);

        expect(decodedSource, isNotNull);
        expect('${decodedSource!.width}x${decodedSource.height}', '1472x896');
        expect(result.normalizedSourceImageBytes, equals(sourceBytes));
        expect(result.inpaintMaskArtifacts, isNull);
        expect(result.requestParameters['width'], equals(1472));
        expect(result.requestParameters['height'], equals(896));
        expect(result.requestData['action'], equals('img2img'));
      },
    );

    test(
      'should build official V4 inpaint model and img2img strength parameters',
      () async {
        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: ImageModels.animeDiffusionV4Full,
          sourceImage: Uint8List.fromList([1, 2, 3]),
          maskImage: Uint8List.fromList([4, 5, 6]),
          strength: 0.42,
          noise: 0.13,
          inpaintStrength: 0.55,
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');

        expect(result.requestParameters['strength'], equals(0.42));
        expect(result.requestParameters['noise'], equals(0.13));
        expect(
          result.requestParameters['inpaintImg2ImgStrength'],
          equals(0.55),
        );
        expect(
          result.requestParameters['img2img'],
          equals({'strength': 0.55, 'color_correct': true}),
        );
        expect(result.requestParameters['mask'], isNotNull);
        expect(
          result.requestData['model'],
          ImageModels.animeDiffusionV4FullInpainting,
        );
        expect(params.model, ImageModels.animeDiffusionV4Full);
      },
    );

    test(
      'should omit nested img2img config at full inpaint strength',
      () async {
        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: ImageModels.animeDiffusionV45Curated,
          sourceImage: Uint8List.fromList([1, 2, 3]),
          maskImage: Uint8List.fromList([4, 5, 6]),
        );

        final result = await NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        ).build(sampler: 'k_euler', isStream: true);

        expect(result.requestParameters.containsKey('img2img'), isFalse);
        expect(
          result.requestData['model'],
          ImageModels.animeDiffusionV45CuratedInpainting,
        );
        expect(result.requestParameters['stream'], 'msgpack');
      },
    );

    test('should send supported inpaint strength config to V3', () async {
      final params = ImageParams(
        action: ImageGenerationAction.infill,
        model: ImageModels.animeDiffusionV3,
        sourceImage: Uint8List.fromList([1, 2, 3]),
        maskImage: Uint8List.fromList([4, 5, 6]),
        inpaintStrength: 0.55,
      );

      final result = await NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      ).build(sampler: 'k_euler');

      expect(
        result.requestParameters['img2img'],
        equals({'strength': 0.55, 'color_correct': true}),
      );
      expect(
        result.requestData['model'],
        ImageModels.animeDiffusionV3Inpainting,
      );
    });

    test('should omit vibe transfer payload for infill requests', () async {
      final params = ImageParams(
        action: ImageGenerationAction.infill,
        model: 'nai-diffusion-4-full-inpainting',
        sourceImage: Uint8List.fromList([1, 2, 3]),
        maskImage: Uint8List.fromList([4, 5, 6]),
        vibeReferencesV4: const [
          VibeReference(
            displayName: 'pre',
            vibeEncoding: 'pre-encoded',
            sourceType: VibeSourceType.png,
          ),
        ],
      );

      final builder = NAIImageRequestBuilder(
        params: params,
        encodeVibe: _fakeEncodeVibe,
      );

      final nonStreamResult = await builder.build(sampler: 'k_euler');
      expect(
        nonStreamResult.requestParameters.containsKey(
          'reference_image_multiple',
        ),
        isFalse,
      );
      expect(nonStreamResult.vibeEncodingMap, isEmpty);

      final streamResult = await builder.build(
        sampler: 'k_euler',
        isStream: true,
      );
      expect(
        streamResult.requestParameters.containsKey('reference_image_multiple'),
        isFalse,
      );
      expect(streamResult.vibeEncodingMap, isEmpty);
    });

    test(
      'should send the full official infill mask and retain latent artifacts',
      () async {
        final noisyMask = img.Image(width: 128, height: 128);
        img.fill(noisyMask, color: img.ColorRgba8(0, 0, 0, 255));
        for (var y = 80; y <= 111; y++) {
          for (var x = 80; x <= 111; x++) {
            noisyMask.setPixelRgba(x, y, 90, 160, 255, 200);
          }
        }

        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full',
          width: 128,
          height: 128,
          sourceImage: _validPngBytes(width: 128, height: 128),
          maskImage: Uint8List.fromList(img.encodePng(noisyMask)),
          addOriginalImage: true,
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final maskBytes = base64Decode(
          result.requestParameters['mask'] as String,
        );
        final decodedMask = img.decodeImage(maskBytes)!;

        expect(result.requestParameters['add_original_image'], isFalse);
        expect('${decodedMask.width}x${decodedMask.height}', '128x128');
        expect(decodedMask.getPixel(0, 0).r.toInt(), equals(0));
        expect(decodedMask.getPixel(80, 80).r.toInt(), equals(255));
        expect(decodedMask.getPixel(111, 111).r.toInt(), equals(255));
        expect(decodedMask.getPixel(79, 80).r.toInt(), equals(0));
        expect(decodedMask.every((pixel) => pixel.a.toInt() == 255), isTrue);
        expect(result.inpaintMaskArtifacts, isNotNull);
        expect(
          result.inpaintMaskArtifacts!.requestMaskBytes,
          equals(maskBytes),
        );
        expect(result.inpaintMaskArtifacts!.latentWidth, equals(16));
        expect(result.inpaintMaskArtifacts!.latentHeight, equals(16));
        final latentMask = img.decodeImage(
          result.inpaintMaskArtifacts!.latentMaskBytes,
        )!;
        expect('${latentMask.width}x${latentMask.height}', '16x16');
      },
    );

    test(
      'should normalize infill source image to request dimensions',
      () async {
        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full',
          width: 128,
          height: 128,
          sourceImage: _validPngBytes(width: 256, height: 128),
          maskImage: _validPngBytes(width: 128, height: 128),
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final sourceBytes = base64Decode(
          result.requestParameters['image'] as String,
        );
        final maskBytes = base64Decode(
          result.requestParameters['mask'] as String,
        );
        final decodedSource = img.decodeImage(sourceBytes);
        final decodedMask = img.decodeImage(maskBytes);

        expect(decodedSource, isNotNull);
        expect(decodedMask, isNotNull);
        expect('${decodedSource!.width}x${decodedSource.height}', '128x128');
        expect('${decodedMask!.width}x${decodedMask.height}', '128x128');
        expect(result.normalizedSourceImageBytes, equals(sourceBytes));
        expect(
          result.inpaintMaskArtifacts!.requestMaskBytes,
          equals(maskBytes),
        );
        expect(result.requestData['action'], equals('infill'));
      },
    );

    test(
      'should send expanded infill source and full-size request mask for outpaint',
      () async {
        final expandedSource = _validPngBytes(width: 1472, height: 1664);
        final expandedMask = img.Image(width: 1472, height: 1664);
        img.fill(expandedMask, color: img.ColorRgba8(0, 0, 0, 255));
        for (var y = 0; y < 64; y++) {
          for (var x = 0; x < expandedMask.width; x++) {
            expandedMask.setPixelRgba(x, y, 255, 255, 255, 255);
          }
        }

        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full',
          width: 1472,
          height: 1664,
          sourceImage: expandedSource,
          maskImage: Uint8List.fromList(img.encodePng(expandedMask)),
          strength: 0.42,
          noise: 0.13,
          addOriginalImage: true,
          vibeReferencesV4: const [
            VibeReference(
              displayName: 'pre',
              vibeEncoding: 'pre-encoded',
              sourceType: VibeSourceType.png,
            ),
          ],
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final parameters = result.requestParameters;
        final decodedSource = img.decodeImage(
          base64Decode(parameters['image'] as String),
        );
        final decodedMask = img.decodeImage(
          base64Decode(parameters['mask'] as String),
        );

        expect(parameters['width'], equals(1472));
        expect(parameters['height'], equals(1664));
        expect(
          base64Decode(parameters['image'] as String),
          equals(expandedSource),
        );
        expect(decodedSource, isNotNull);
        expect(decodedMask, isNotNull);
        expect('${decodedSource!.width}x${decodedSource.height}', '1472x1664');
        expect('${decodedMask!.width}x${decodedMask.height}', '1472x1664');
        expect(decodedMask.getPixel(0, 0).r.toInt(), equals(255));
        expect(decodedMask.getPixel(0, 63).r.toInt(), equals(255));
        expect(decodedMask.getPixel(0, 64).r.toInt(), equals(0));
        expect(decodedMask.getPixel(0, 64).a.toInt(), equals(255));
        expect(result.normalizedSourceImageBytes, equals(expandedSource));
        expect(
          result.inpaintMaskArtifacts!.requestMaskBytes,
          equals(base64Decode(parameters['mask'] as String)),
        );
        expect(parameters['strength'], equals(0.42));
        expect(parameters['noise'], equals(0.13));
        expect(parameters['add_original_image'], isFalse);
        expect(parameters.containsKey('reference_image_multiple'), isFalse);
        expect(result.vibeEncodingMap, isEmpty);
        expect(result.requestData['action'], equals('infill'));
      },
    );

    test(
      'should allow small inpaint masks to skip extra post expansion',
      () async {
        final singlePixelMask = img.Image(width: 128, height: 128);
        img.fill(singlePixelMask, color: img.ColorRgba8(0, 0, 0, 255));
        for (var y = 64; y <= 71; y++) {
          for (var x = 64; x <= 71; x++) {
            singlePixelMask.setPixelRgba(x, y, 255, 255, 255, 255);
          }
        }

        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full',
          width: 128,
          height: 128,
          sourceImage: _validPngBytes(width: 128, height: 128),
          maskImage: Uint8List.fromList(img.encodePng(singlePixelMask)),
          inpaintMaskClosingIterations: 0,
          inpaintMaskExpansionIterations: 0,
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        final maskBytes = base64Decode(
          result.requestParameters['mask'] as String,
        );
        final decodedMask = img.decodeImage(maskBytes)!;

        expect('${decodedMask.width}x${decodedMask.height}', '128x128');
        expect(decodedMask.getPixel(64, 64).r.toInt(), equals(255));
        expect(decodedMask.getPixel(71, 71).r.toInt(), equals(255));
        expect(decodedMask.getPixel(63, 64).r.toInt(), equals(0));
        expect(decodedMask.getPixel(64, 63).r.toInt(), equals(0));
        expect(decodedMask.getPixel(72, 64).r.toInt(), equals(0));
      },
    );

    test(
      'should prefer precise reference over vibe transfer on v4.5 requests',
      () async {
        final params = ImageParams(
          model: 'nai-diffusion-4-5-full',
          preciseReferences: [
            PreciseReference(
              image: _validPngBytes(),
              type: PreciseRefType.character,
            ),
          ],
          vibeReferencesV4: const [
            VibeReference(
              displayName: 'pre',
              vibeEncoding: 'pre-encoded',
              sourceType: VibeSourceType.png,
            ),
          ],
        );

        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: 'k_euler');
        expect(
          result.requestParameters.containsKey('director_reference_images'),
          isTrue,
        );
        expect(
          result.requestParameters.containsKey('reference_image_multiple'),
          isFalse,
        );
        expect(result.vibeEncodingMap, isEmpty);
      },
    );

    test(
      'should inject fur dataset prefix into v4_prompt base_caption only',
      () async {
        const params = ImageParams(
          prompt: '1girl',
          model: ImageModels.animeDiffusionV5Full,
          furryMode: true,
          ucPreset: UcPresets.noneApiValue,
        );
        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: Samplers.kEuler);

        // 官网 modelMode=Furry 的机制：前缀注入 v4_prompt.base_caption，
        // input/effectivePrompt 保持原文，元数据回环不被污染
        expect(
          result.requestParameters['v4_prompt']['caption']['base_caption'],
          startsWith('fur dataset, '),
        );
        expect(
          result.requestParameters['v4_prompt']['caption']['base_caption'],
          contains('1girl'),
        );
        expect(result.requestData['input'], isNot(startsWith('fur dataset')));
        expect(result.effectivePrompt, isNot(startsWith('fur dataset')));
      },
    );

    test(
      'should not inject fur dataset prefix when furryMode is off',
      () async {
        const params = ImageParams(
          prompt: '1girl',
          model: ImageModels.animeDiffusionV5Full,
          ucPreset: UcPresets.noneApiValue,
        );
        final builder = NAIImageRequestBuilder(
          params: params,
          encodeVibe: _fakeEncodeVibe,
        );

        final result = await builder.build(sampler: Samplers.kEuler);

        expect(
          result.requestParameters['v4_prompt']['caption']['base_caption'],
          isNot(startsWith('fur dataset')),
        );
      },
    );
  });
}

Iterable<dynamic> _preciseCaptions(Map<String, dynamic> parameters) =>
    (parameters['director_reference_descriptions'] as List).map(
      (description) => description['caption']['base_caption'],
    );

Future<String> _fakeEncodeVibe(
  Uint8List image, {
  required String model,
  double informationExtracted = 1.0,
}) async {
  return 'encoded-vibe';
}

Uint8List _validPngBytes({int width = 2, int height = 2}) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

Uint8List _solidPngBytes({required int width, required int height}) {
  final image = img.Image(width: width, height: height, numChannels: 3);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(x, y, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}
