import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/models/metadata/metadata_import_options.dart';
import 'package:nai_launcher/data/models/online_gallery/danbooru_post.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/presentation/utils/metadata_import_applier.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/image_detail_data.dart';

void main() {
  group('NaiImageMetadata', () {
    test('records reference usage without inventing importable material', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': 'source prompt',
        'reference_strength_multiple': [0.6],
        'director_reference_strengths': [1.0],
        'request_type': 'NativeInfillingRequest',
      });
      expect(metadata.usedVibeTransfer, isTrue);
      expect(metadata.usedPreciseReference, isTrue);
      expect(metadata.usedInpainting, isTrue);
      expect(metadata.vibeReferences, isEmpty);
      expect(metadata.preciseReferences, isEmpty);
      final restored = NaiImageMetadata.fromJson(metadata.toJson());
      expect(restored, metadata);
    });

    test(
      'empty reference defaults and ordinary img2img are not usage evidence',
      () {
        final metadata = NaiImageMetadata.fromNaiComment({
          'prompt': 'source prompt',
          'reference_image_multiple': <String>[],
          'reference_strength_multiple': <double>[],
          'director_reference_images': <String>[],
          'director_reference_strengths': [null, 'invalid'],
          'use_precise_ref': false,
          'request_type': 'Img2ImgRequest',
          'image': 'source',
          'strength': .7,
          'noise': .2,
        });
        expect(metadata.usedVibeTransfer, isFalse);
        expect(metadata.usedPreciseReference, isFalse);
        expect(metadata.usedInpainting, isFalse);
      },
    );

    test('recognizes explicit legacy PR and request action records', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': 'source',
        'reference_strength': .4,
        'use_precise_ref': true,
        'action': 'infill',
      });
      expect(metadata.usedVibeTransfer, isTrue);
      expect(metadata.usedPreciseReference, isTrue);
      expect(metadata.usedInpainting, isTrue);
    });

    test(
      'old caches recover marker-only usage from their original Comment',
      () {
        final raw = jsonEncode({
          'Software': 'NovelAI',
          'Comment': jsonEncode({
            'prompt': 'original',
            'reference_strength_multiple': [0.5],
            'director_reference_strength_values': [.8],
            'request_type': 'NativeInfillingRequest',
          }),
        });
        final oldJson = const NaiImageMetadata(prompt: 'original').toJson()
          ..remove('usedVibeTransfer')
          ..remove('usedPreciseReference')
          ..remove('usedInpainting')
          ..['rawJson'] = raw;
        final metadata = NaiImageMetadata.fromJson(
          oldJson,
        ).upgradeFromRawJsonIfNeeded();
        expect(metadata.usedVibeTransfer, isTrue);
        expect(metadata.usedPreciseReference, isTrue);
        expect(metadata.usedInpainting, isTrue);
        expect(metadata.rawJson, raw);
        expect(metadata.vibeReferences, isEmpty);
        expect(metadata.preciseReferences, isEmpty);
        expect(metadata.upgradeFromRawJsonIfNeeded(), metadata);
      },
    );

    test(
      'old wrapped caches recognize an infill action without other markers',
      () {
        final cached = NaiImageMetadata(
          prompt: 'source',
          rawJson: jsonEncode({
            'Comment': jsonEncode({'prompt': 'source', 'action': 'infill'}),
          }),
        );
        expect(cached.upgradeFromRawJsonIfNeeded().usedInpainting, isTrue);
      },
    );

    test('old Furry import restores only explicitly recorded presets', () {
      final metadata = NaiImageMetadata(
        prompt: 'masterpiece, best quality, anthro wolf',
        negativePrompt:
            '${UcPresets.furryPresets[UcPresetType.badAnatomy]}, blurry',
        model: ImageModels.furryDiffusion,
        qualityToggle: true,
        ucPreset: UCPresets.badAnatomy,
      );
      expect(
        MetadataImportApplier.resolveImportedPrompt(
          metadata,
          importQualityPreset: true,
          currentModel: ImageModels.furryDiffusion,
        ),
        'anthro wolf',
      );
      expect(
        MetadataImportApplier.recordedUcPreset(metadata),
        UcPresetType.badAnatomy,
      );
      expect(
        MetadataImportApplier.resolveImportedNegativePrompt(
          metadata,
          importUcPreset: true,
          currentModel: ImageModels.furryDiffusion,
        ),
        'blurry',
      );
      expect(
        MetadataImportApplier.recordedUcPreset(
          const NaiImageMetadata(
            model: ImageModels.furryDiffusion,
            ucPreset: 42,
          ),
        ),
        isNull,
      );
      expect(
        MetadataImportApplier.recordedUcPreset(
          const NaiImageMetadata(
            model: ImageModels.animeDiffusionV4Full,
            ucPreset: UCPresets.furryFocus,
          ),
        ),
        UcPresetType.none,
      );
    });

    test('displayNegativePrompt should mirror embedded raw uc text', () {
      final preset = UcPresets.getPresetContent(
        ImageModels.animeDiffusionV45Full,
        UcPresetType.heavy,
      );

      final metadata = NaiImageMetadata(
        negativePrompt: '$preset, custom_negative, extra_tag',
        ucPreset: 0,
        model: ImageModels.animeDiffusionV45Full,
      );

      expect(
        metadata.displayNegativePrompt,
        equals('$preset, custom_negative, extra_tag'),
      );
    });

    test(
      'displayNegativePrompt should keep original content when no preset is active',
      () {
        const metadata = NaiImageMetadata(
          negativePrompt: 'plain_negative',
          ucPreset: 3,
          model: ImageModels.animeDiffusionV45Full,
        );

        expect(metadata.displayNegativePrompt, equals('plain_negative'));
      },
    );

    test('explicit None UC preset keeps raw spacing on import', () {
      const metadata = NaiImageMetadata(
        negativePrompt: '  bad hands  ',
        ucPreset: UcPresets.noneApiValue,
      );

      expect(
        MetadataImportApplier.resolveImportedNegativePrompt(
          metadata,
          importUcPreset: true,
          currentModel: ImageModels.animeDiffusionV45Full,
        ),
        '  bad hands  ',
      );
    });

    test('fromNaiComment should parse structured negative fixed words', () {
      const metadata = NaiImageMetadata(
        negativePrompt: 'bad anatomy, plain_negative, text',
        fixedNegativePrefixTags: ['bad anatomy'],
        fixedNegativeSuffixTags: ['text'],
      );

      expect(
        metadata.displayNegativePrompt,
        equals('bad anatomy, plain_negative, text'),
      );
    });

    test(
      'fromNaiComment should map known V4.5 source fingerprint without inferring uc preset',
      () {
        final preset = UcPresets.getPresetContent(
          ImageModels.animeDiffusionV45Full,
          UcPresetType.heavy,
        );
        final metadata = NaiImageMetadata.fromNaiComment({
          'Comment': jsonEncode({
            'prompt': '1girl, sunset, very aesthetic, masterpiece, no text',
            'uc': '$preset, custom_negative',
            'seed': 1,
          }),
          'Software': 'NovelAI',
          'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
        });

        expect(metadata.source, equals('NovelAI Diffusion V4.5 4BDE2A90'));
        expect(metadata.model, equals(ImageModels.animeDiffusionV45Full));
        expect(metadata.ucPreset, isNull);
        expect(
          metadata.displayNegativePrompt,
          equals('$preset, custom_negative'),
        );
      },
    );

    test(
      'cached Comment adds explicit preset hints without inferring them',
      () {
        final rawJson = jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'tag_hint_qt': 3,
          'tag_hint_uc_preset': 4,
        });
        final upgraded = NaiImageMetadata(
          prompt: '1girl',
          negativePrompt: 'bad hands',
          rawJson: rawJson,
        ).upgradeFromRawJsonIfNeeded();

        expect(upgraded.qualityTagHint, 3);
        expect(upgraded.ucPresetTagHint, 4);
        expect(upgraded.qualityToggle, isNull);
        expect(upgraded.ucPreset, isNull);
      },
    );

    test('unrecognized V5 hints do not use conflicting old fields', () {
      const metadata = NaiImageMetadata(
        qualityTagHint: 99,
        ucPresetTagHint: 1,
        qualityToggle: true,
        ucPreset: UcPresets.heavyApiValue,
      );

      expect(MetadataImportApplier.recordedQualityPreset(metadata), isNull);
      expect(MetadataImportApplier.recordedUcPreset(metadata), isNull);
    });

    test(
      'fromNaiComment should prefer source over legacy Comment model field',
      () {
        final metadata = NaiImageMetadata.fromNaiComment({
          'Comment': jsonEncode({
            'prompt': '1girl',
            'uc': 'bad hands',
            'model': ImageModels.animeDiffusionV45Curated,
          }),
          'Software': 'NovelAI',
          'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
        });

        expect(metadata.source, equals('NovelAI Diffusion V4.5 4BDE2A90'));
        expect(metadata.model, equals(ImageModels.animeDiffusionV45Full));
      },
    );

    test('fromNaiComment defaults ambiguous V4.5 source to V4.5 Full', () {
      // Source 只有版本字样、变体不可知（无哈希/full/curated 标记）时按
      // Full 归——与 V5 分支同策略，否则版本过滤对这类图永远为空
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({'prompt': '1girl', 'uc': 'bad hands'}),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5',
      });

      expect(metadata.source, equals('NovelAI Diffusion V4.5'));
      expect(metadata.model, equals(ImageModels.animeDiffusionV45Full));
    });

    test('cached Full recovers explicit Curated model from raw Comment', () {
      const cached = NaiImageMetadata(
        model: ImageModels.animeDiffusionV5Full,
        source: 'NovelAI Diffusion V5',
        rawJson: '{"prompt":"fixture","model":"nai-diffusion-5-curated"}',
      );
      final upgraded = cached.upgradeFromRawJsonIfNeeded();
      expect(upgraded.model, ImageModels.animeDiffusionV5Curated);
      expect(upgraded.effectiveModel, ImageModels.animeDiffusionV5Curated);
      expect(
        MetadataImportApplier.resolveImportableModel(upgraded),
        ImageModels.animeDiffusionV5Curated,
      );
      expect(
        cached
            .copyWith(source: 'NovelAI Diffusion V5 (Full)')
            .upgradeFromRawJsonIfNeeded()
            .model,
        ImageModels.animeDiffusionV5Full,
      );
    });

    test('generic Source only accepts a variant from the same generation', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': 'fixture',
          'model': ImageModels.animeDiffusionV5Curated,
        }),
        'Source': 'NovelAI Diffusion V4.5',
      });
      expect(metadata.effectiveModel, ImageModels.animeDiffusionV45Full);
    });

    test('source model should override stale cached model values', () {
      const metadata = NaiImageMetadata(
        source: 'NovelAI Diffusion V4.5 4BDE2A90',
        model: ImageModels.animeDiffusionV45Curated,
        seed: 1,
      );

      expect(
        metadata.effectiveModel,
        equals(ImageModels.animeDiffusionV45Full),
      );
      expect(
        metadata.upgradeFromRawJsonIfNeeded().model,
        equals(ImageModels.animeDiffusionV45Full),
      );
    });

    test('source-only metadata should resolve model for import', () {
      const metadata = NaiImageMetadata(
        source: 'NovelAI Diffusion V4.5 4BDE2A90',
        seed: 1,
      );

      final applied = <String, Object?>{};
      final count = MetadataImportApplier.applyPromptAndGenerationParams(
        metadata: metadata,
        options: const MetadataImportOptions(importModel: true),
        currentModel: ImageModels.animeDiffusionV45Curated,
        target: MetadataImportTarget(
          updatePrompt: (_) {},
          updateNegativePrompt: (_) {},
          updateSeed: (_) {},
          updateSteps: (_) {},
          updateScale: (_) {},
          updateSize: (width, height) {},
          updateSampler: (_) {},
          updateModel: (value) => applied['model'] = value,
          updateSmea: (_) {},
          updateSmeaDyn: (_) {},
          updateVarietyPlus: (_) {},
          updateNoiseSchedule: (_) {},
          updateCfgRescale: (_) {},
          updateQualityToggle: (_) {},
          updateUcPreset: (_) {},
        ),
      );

      expect(count, 1);
      expect(applied['model'], equals(ImageModels.animeDiffusionV45Full));
    });

    test(
      'self-contained NovelAI PNG metadata applies readable generation params',
      () {
        final image = img.Image(
          width: 512,
          height: 1920,
          textData: {
            'Software': 'NovelAI',
            'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
            'Comment': jsonEncode({
              'prompt': '1girl, sunset',
              'uc': 'bad hands, blurry',
              'seed': 3451713783,
              'steps': 28,
              'width': 512,
              'height': 1920,
              'scale': 5.0,
              'sampler': 'k_dpmpp_2m',
              'sm': false,
              'sm_dyn': false,
              'skip_cfg_above_sigma': null,
              'noise_schedule': 'karras',
              'cfg_rescale': 0.0,
            }),
          },
        );
        final png = img.encodePng(image);
        expect(img.decodePng(png)!.width, 512);
        final result = UnifiedMetadataParser.parseFromPng(png);
        expect(result.success, isTrue);
        final metadata = result.metadata!;

        final applied = <String, Object?>{};
        final count = MetadataImportApplier.applyPromptAndGenerationParams(
          metadata: metadata,
          options: MetadataImportOptions.all(),
          currentModel: ImageModels.animeDiffusionV45Curated,
          target: MetadataImportTarget(
            updatePrompt: (value) => applied['prompt'] = value,
            updateNegativePrompt: (value) => applied['negativePrompt'] = value,
            updateSeed: (value) => applied['seed'] = value,
            updateSteps: (value) => applied['steps'] = value,
            updateScale: (value) => applied['scale'] = value,
            updateSize: (width, height) {
              applied['width'] = width;
              applied['height'] = height;
            },
            updateSampler: (value) => applied['sampler'] = value,
            updateModel: (value) => applied['model'] = value,
            updateSmea: (value) => applied['smea'] = value,
            updateSmeaDyn: (value) => applied['smeaDyn'] = value,
            updateVarietyPlus: (value) => applied['varietyPlus'] = value,
            updateNoiseSchedule: (value) => applied['noiseSchedule'] = value,
            updateCfgRescale: (value) => applied['cfgRescale'] = value,
            updateQualityToggle: (value) => applied['qualityToggle'] = value,
            updateUcPreset: (value) => applied['ucPreset'] = value,
          ),
        );

        expect(metadata.source, equals('NovelAI Diffusion V4.5 4BDE2A90'));
        expect(metadata.model, equals(ImageModels.animeDiffusionV45Full));
        expect(metadata.prompt, '1girl, sunset');
        expect(metadata.negativePrompt, 'bad hands, blurry');
        expect(applied['prompt'], '1girl, sunset');
        expect(applied['negativePrompt'], 'bad hands, blurry');
        expect(count, equals(13));
        expect(applied['model'], equals(ImageModels.animeDiffusionV45Full));
        expect(applied['seed'], equals(3451713783));
        expect(applied['steps'], equals(28));
        expect(applied['width'], equals(512));
        expect(applied['height'], equals(1920));
        expect(applied['scale'], equals(5.0));
        expect(applied['sampler'], equals('k_dpmpp_2m'));
        expect(applied['smea'], isFalse);
        expect(applied['smeaDyn'], isFalse);
        expect(applied['varietyPlus'], isFalse);
        expect(applied['noiseSchedule'], equals('karras'));
        expect(applied['cfgRescale'], equals(0.0));
        expect(applied, isNot(contains('qualityToggle')));
        expect(applied, isNot(contains('ucPreset')));
      },
    );

    test('fromNaiComment should parse NovelAI Vibe array metadata', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'reference_image_multiple': ['encoded-vibe-a', 'encoded-vibe-b'],
          'reference_strength_multiple': [2.35, -3.25],
          'reference_information_extracted_multiple': [0.4, 0.85],
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.vibeReferences, hasLength(2));
      expect(metadata.vibeReferences[0].vibeEncoding, 'encoded-vibe-a');
      expect(metadata.vibeReferences[0].strength, 2.35);
      expect(metadata.vibeReferences[0].infoExtracted, 0.4);
      expect(metadata.vibeReferences[1].vibeEncoding, 'encoded-vibe-b');
      expect(metadata.vibeReferences[1].strength, -3.25);
      expect(metadata.vibeReferences[1].infoExtracted, 0.85);
    });

    test('fromNaiComment should parse official V4 centers and use_coords', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl, 1boy',
          'uc': 'bad hands',
          'v4_prompt': {
            'caption': {
              'base_caption': '1girl, 1boy',
              'char_captions': [
                {
                  'char_caption': '1girl, blue hair',
                  'centers': [
                    {'x': 0.23, 'y': 0.71},
                  ],
                },
                {
                  'char_caption': '1boy, black hair',
                  'centers': [
                    {'x': 0.82, 'y': 0.36},
                  ],
                },
              ],
            },
            'use_coords': true,
          },
          'v4_negative_prompt': {
            'caption': {
              'base_caption': 'bad hands',
              'char_captions': [
                {'char_caption': 'lowres'},
                {'char_caption': 'bad anatomy'},
              ],
            },
          },
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.characterUseCoords, isTrue);
      expect(metadata.characterInfos, hasLength(2));
      expect(metadata.characterInfos.first.centerX, 0.23);
      expect(metadata.characterInfos.first.centerY, 0.71);
      expect(metadata.characterInfos.first.negativePrompt, 'lowres');
      expect(metadata.characterInfos.last.centerX, 0.82);
      expect(metadata.characterInfos.last.centerY, 0.36);
    });

    test('fromNaiComment should parse Variety+ metadata', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'variety_plus': true,
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.varietyPlus, isTrue);
    });

    test('fromNaiComment should infer Variety+ from skip cfg metadata', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'skip_cfg_above_sigma': 58.0,
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.varietyPlus, isTrue);
    });

    test('fromNaiComment should parse null skip cfg as Variety+ disabled', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'skip_cfg_above_sigma': null,
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.varietyPlus, isFalse);
    });

    test('fromNaiComment should parse legacy Vibe reference shapes', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'reference_image': 'single-encoded-vibe',
          'reference_strength': 0.25,
          'reference_information_extracted': 0.45,
          'vibeReferences': [
            {
              'displayName': 'old app vibe',
              'vibeEncoding': 'app-encoded-vibe',
              'strength': 0.55,
              'infoExtracted': 0.65,
            },
          ],
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.vibeReferences, hasLength(2));
      expect(metadata.vibeReferences[0].vibeEncoding, 'single-encoded-vibe');
      expect(metadata.vibeReferences[0].strength, 0.25);
      expect(metadata.vibeReferences[0].infoExtracted, 0.45);
      expect(metadata.vibeReferences[1].displayName, 'old app vibe');
      expect(metadata.vibeReferences[1].vibeEncoding, 'app-encoded-vibe');
      expect(metadata.vibeReferences[1].strength, 0.55);
      expect(metadata.vibeReferences[1].infoExtracted, 0.65);
    });

    test('cached rawJson metadata should upgrade Vibe and Variety+ fields', () {
      final rawJson = jsonEncode({
        'prompt': '1girl',
        'uc': 'bad hands',
        'reference_image_multiple': ['cached-encoded-vibe'],
        'reference_strength_multiple': [0.35],
        'reference_information_extracted_multiple': [0.6],
        'skip_cfg_above_sigma': 58.0,
      });
      final stale = NaiImageMetadata(
        prompt: '1girl',
        negativePrompt: 'bad hands',
        rawJson: rawJson,
        software: 'NovelAI',
        source: 'NovelAI Diffusion V4.5 4BDE2A90',
      );

      final upgraded = stale.upgradeFromRawJsonIfNeeded();

      expect(upgraded.vibeReferences, hasLength(1));
      expect(
        upgraded.vibeReferences.single.vibeEncoding,
        'cached-encoded-vibe',
      );
      expect(upgraded.varietyPlus, isTrue);
    });

    test('cached rawJson metadata should upgrade V4 character prompts', () {
      final rawJson = jsonEncode({
        'prompt': '1girl, 1boy, indoor',
        'uc': 'bad hands',
        'v4_prompt': {
          'caption': {
            'base_caption': '1girl, 1boy, indoor',
            'char_captions': [
              {
                'char_caption': '1girl, rabbit girl, target#holding hands',
                'centers': [
                  {'x': 0.2, 'y': 0.7},
                ],
              },
              {
                'char_caption': '1boy, suit, source#holding hands',
                'centers': [
                  {'x': 0.8, 'y': 0.3},
                ],
              },
            ],
          },
          'use_coords': false,
        },
        'v4_negative_prompt': {
          'caption': {
            'base_caption': 'bad hands',
            'char_captions': [
              {'char_caption': 'lowres'},
              {'char_caption': 'bad anatomy'},
            ],
          },
        },
      });
      final stale = NaiImageMetadata(
        prompt: '1girl, 1boy, indoor',
        negativePrompt: 'bad hands',
        rawJson: rawJson,
        software: 'NovelAI',
        source: 'NovelAI Diffusion V4.5 4BDE2A90',
        characterInfos: const [
          CharacterPromptInfo(
            prompt: '1girl, rabbit girl, target#holding hands',
          ),
        ],
      );

      final upgraded = stale.upgradeFromRawJsonIfNeeded();

      expect(
        upgraded.characterPrompts,
        equals([
          '1girl, rabbit girl, target#holding hands',
          '1boy, suit, source#holding hands',
        ]),
      );
      expect(
        upgraded.characterNegativePrompts,
        equals(['lowres', 'bad anatomy']),
      );
      expect(upgraded.characterUseCoords, isFalse);
      expect(upgraded.characterInfos, hasLength(2));
      expect(upgraded.characterInfos.first.centerX, 0.2);
      expect(upgraded.characterInfos.first.centerY, 0.7);
      expect(upgraded.characterInfos.last.centerX, 0.8);
      expect(upgraded.characterInfos.last.centerY, 0.3);
    });

    test(
      'local gallery detail should upgrade rawJson character prompts',
      () async {
        final rawJson = jsonEncode({
          'prompt': '1girl, 1boy, indoor',
          'uc': 'bad hands',
          'v4_prompt': {
            'caption': {
              'base_caption': '1girl, 1boy, indoor',
              'char_captions': [
                {
                  'char_caption': '1girl, rabbit girl, target#holding hands',
                  'position': 'A',
                },
                {
                  'char_caption': '1boy, suit, source#holding hands',
                  'position': 'B',
                },
              ],
            },
          },
          'v4_negative_prompt': {
            'caption': {
              'base_caption': 'bad hands',
              'char_captions': [
                {'char_caption': 'lowres'},
                {'char_caption': 'bad anatomy'},
              ],
            },
          },
        });
        final stale = NaiImageMetadata(
          prompt: '1girl, 1boy, indoor',
          negativePrompt: 'bad hands',
          rawJson: rawJson,
          software: 'NovelAI',
          source: 'NovelAI Diffusion V4.5 4BDE2A90',
        );
        final record = LocalImageRecord(
          path: r'G:\test\image.png',
          size: 1,
          modifiedAt: DateTime(2026, 5, 4),
          metadata: stale,
          metadataStatus: MetadataStatus.success,
        );

        final metadata = await LocalImageDetailData(record).getMetadataAsync();

        expect(
          metadata?.characterPrompts,
          equals([
            '1girl, rabbit girl, target#holding hands',
            '1boy, suit, source#holding hands',
          ]),
        );
        expect(metadata?.characterInfos, hasLength(2));
        expect(metadata?.characterInfos.first.position, 'A');
        expect(metadata?.characterInfos.last.negativePrompt, 'bad anatomy');
      },
    );

    test('fromNaiComment should parse precise reference metadata', () {
      final referenceImage = base64Encode([1, 2, 3, 4]);
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'director_reference_images': [referenceImage],
          'director_reference_descriptions': [
            {
              'caption': {'base_caption': 'style', 'char_captions': []},
              'legacy_uc': false,
            },
          ],
          'director_reference_strengths': [0.65],
          'director_reference_secondary_strengths': [0.2],
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.preciseReferences, hasLength(1));
      expect(metadata.preciseReferences[0].image, [1, 2, 3, 4]);
      expect(metadata.preciseReferences[0].type, PreciseRefType.style);
      expect(metadata.preciseReferences[0].strength, 0.65);
      expect(metadata.preciseReferences[0].fidelity, 0.8);
    });

    test(
      'preserves V5 precise captions and restores the outfit preferences',
      () {
        const captions = [
          'costume',
          'character_mainoutfit',
          'character&style_anyoutfit',
          'character',
          'character&style',
          'style',
        ];
        final comment = <String, dynamic>{
          'prompt': 'silk coat',
          'model': ImageModels.animeDiffusionV5Full,
          'director_reference_images': List.filled(captions.length, 'AQIDBA=='),
          'director_reference_descriptions': [
            for (final caption in captions)
              {
                'caption': {'base_caption': caption},
              },
          ],
          'director_reference_secondary_strength_values': List.filled(
            captions.length,
            0.0,
          ),
        };
        final metadata = NaiImageMetadata.fromNaiComment(
          comment,
          rawJson: jsonEncode(comment),
        );
        expect(metadata.preciseReferenceTypes, captions);
        expect(metadata.preciseReferences.map((reference) => reference.type), [
          PreciseRefType.outfit,
          PreciseRefType.character,
          PreciseRefType.characterAndStyle,
          PreciseRefType.character,
          PreciseRefType.characterAndStyle,
          PreciseRefType.style,
        ]);
        expect(
          metadata.preciseReferences.map(
            (reference) => reference.preferSameOutfit,
          ),
          [null, true, false, false, true, null],
        );
        expect(
          metadata.preciseReferences.map((reference) => reference.fidelity),
          List.filled(captions.length, 1.0),
        );
        expect(
          metadata
              .copyWith(
                preciseReferenceTypes: List.filled(
                  captions.length,
                  'character',
                ),
              )
              .upgradeFromRawJsonIfNeeded()
              .preciseReferenceTypes,
          captions,
        );
      },
    );

    test('fromNaiComment should preserve uncapped precise parameters', () {
      final referenceImage = base64Encode([1, 2, 3, 4]);
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl',
          'uc': 'bad hands',
          'director_reference_images': [referenceImage],
          'director_reference_strengths': [1.5],
          'director_reference_secondary_strengths': [-0.5],
        }),
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      });

      expect(metadata.preciseReferences, hasLength(1));
      expect(metadata.preciseReferences[0].strength, 1.5);
      expect(metadata.preciseReferences[0].fidelity, 1.5);
    });

    test('fromNaiComment should parse structured negative fixed tags', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': '1girl',
        'uc': 'bad anatomy, bad hands, text',
        'fixed_negative_prefix': ['bad anatomy'],
        'fixed_negative_suffix': ['text'],
      });

      expect(metadata.fixedNegativePrefixTags, equals(['bad anatomy']));
      expect(metadata.fixedNegativeSuffixTags, equals(['text']));
      expect(
        metadata.displayNegativePrompt,
        equals('bad anatomy, bad hands, text'),
      );
    });

    test('fromNaiComment should parse Variety Plus flag', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': '1girl',
        'uc': 'bad hands',
        'skip_cfg_above_sigma': 19,
      });

      expect(metadata.varietyPlus, isTrue);
    });

    test('fromNaiComment should parse string-list Vibe metadata', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': '1girl',
        'uc': 'bad hands',
        'reference_image_multiple': ['encoded-a', 'encoded-b'],
        'reference_strength_multiple': [0.25, 0.75],
        'reference_information_extracted_multiple': [0.4, 0.8],
      });

      expect(metadata.vibeReferences, hasLength(2));
      expect(metadata.vibeReferences.first.vibeEncoding, equals('encoded-a'));
      expect(metadata.vibeReferences.first.strength, equals(0.25));
      expect(metadata.vibeReferences.last.infoExtracted, equals(0.8));
    });

    test(
      'V5 params model_name key resolves V5 Full (schema version=1 ignored)',
      () {
        final metadata = NaiImageMetadata.fromNaiComment({
          'prompt': 'test',
          'model_name': 'DiffusionModelMetaName.NAIv5',
          'model_hash': '0B1DA8F5',
          'version': 1,
        });

        expect(metadata.model, ImageModels.animeDiffusionV5Full);
      },
    );

    test('V5 params model_name with curated suffix resolves V5 Curated', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': 'test',
        'model_name': 'DiffusionModelMetaName.NAIv5Curated',
      });

      expect(metadata.model, ImageModels.animeDiffusionV5Curated);
    });

    test('official slug in version key falls back to model resolution', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': 'test',
        'version': 'nai-diffusion-5-full',
      });

      expect(metadata.model, ImageModels.animeDiffusionV5Full);
    });

    test('V5 params model_name text form resolves V5 Full', () {
      // 部分 V5 图 model_name 是文本形 "NovelAI Diffusion V5" 而非
      // 枚举形 "DiffusionModelMetaName.NAIv5"，同样要识别
      final metadata = NaiImageMetadata.fromNaiComment({
        'prompt': 'test',
        'model_name': 'NovelAI Diffusion V5',
        'model_hash': '0ADF9AB7',
        'version': 1,
      });

      expect(metadata.model, ImageModels.animeDiffusionV5Full);
    });

    for (final (family, hash, expected) in [
      ('V5', 'DB276663', ImageModels.animeDiffusionV5Curated),
      ('V5', '0ADF9AB7', ImageModels.animeDiffusionV5Full),
      ('V4.5', 'B9F340FD', ImageModels.animeDiffusionV45Curated),
      ('V4.5', 'C02D4F98', ImageModels.animeDiffusionV45Curated),
      ('V4.5', '4BDE2A90', ImageModels.animeDiffusionV45Full),
    ]) {
      test('PNG Source fingerprint $family $hash survives import', () {
        final image = img.Image(
          width: 4,
          height: 4,
          textData: {
            'Software': 'NovelAI',
            'Source': 'NovelAI Diffusion $family $hash',
            'Comment': jsonEncode({
              'prompt': 'sea',
              'model_name': 'NovelAI Diffusion $family',
            }),
          },
        );
        final parsed = UnifiedMetadataParser.parseFromPng(img.encodePng(image));
        expect(parsed.success, isTrue);
        final meta = parsed.metadata!;
        expect(meta.model, expected);
        expect(meta.effectiveModel, expected);
        expect(MetadataImportApplier.resolveImportableModel(meta), expected);
      });

      test('params fingerprint $family $hash without Source', () {
        final parsed = UnifiedMetadataParser.parseFromTextData({
          'Comment': jsonEncode({
            'software': 'NovelAI',
            'params': {
              'prompt': 'sea',
              'model_name': 'NovelAI Diffusion $family',
              'model_hash': hash.toLowerCase(),
            },
          }),
        });
        expect(parsed.metadata!.model, expected);
      });
    }

    test('fingerprints respect family, token boundaries and Turbo', () {
      const full = ImageModels.animeDiffusionV5Full;
      const curated = ImageModels.animeDiffusionV5Curated;
      const turbo = ImageModels.animeDiffusionV5FullMedium;
      for (final (source, model, expected) in [
        ('V5 db276663', full, curated),
        ('V5 0ADF9AB7', curated, full),
        ('V5 0ADF9AB7', turbo, turbo),
        ('V5 ADB276663', full, full),
        ('V5 DB2766630', full, full),
        ('V5 B9F340FD', full, full),
        ('V4.5 DB276663', full, ImageModels.animeDiffusionV45Full),
      ]) {
        final meta = NaiImageMetadata(
          source: 'NovelAI Diffusion $source',
          model: model,
          prompt: 'DB276663',
        ).upgradeFromRawJsonIfNeeded();
        expect(meta.model, expected, reason: source);
        expect(meta.effectiveModel, expected, reason: source);
      }
      expect(
        NaiImageMetadata.fromNaiComment({
          'model_name': 'NovelAI Diffusion V4.5',
          'model_hash': 'DB276663',
        }).model,
        ImageModels.animeDiffusionV45Full,
      );
    });

    test('only a structured, complete hash can identify a missing model', () {
      for (final (raw, expected) in [
        ('{"model_hash":"DB276663"}', ImageModels.animeDiffusionV5Curated),
        ('{"model_hash":"DB276663A"}', null),
        ('{"prompt":"DB276663","software":"NovelAI"}', null),
      ]) {
        final cached = NaiImageMetadata(prompt: 'sky', rawJson: raw);
        expect(cached.upgradeFromRawJsonIfNeeded().model, expected);
      }
      const other = NaiImageMetadata(prompt: 'sky', software: 'Other app V5');
      expect(other.upgradeFromRawJsonIfNeeded().model, isNull);
    });

    test('V3 XL-hash Source fingerprint resolves V3', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({'prompt': 'test'}),
        'Source': 'Stable Diffusion XL 7BCCAA2C',
        'Software': 'NovelAI',
      });

      expect(metadata.model, ImageModels.animeDiffusionV3);
    });

    test('V4 hash-only Source defaults to V4 Full', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({'prompt': 'test'}),
        'Source': 'NovelAI Diffusion V4 37442FCA',
        'Software': 'NovelAI',
      });

      expect(metadata.model, ImageModels.animeDiffusionV4Full);
    });

    test('V4.5 unknown-hash Source defaults to V4.5 Full', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({'prompt': 'test'}),
        'Source': 'NovelAI Diffusion V4.5 1229B44F',
        'Software': 'NovelAI',
      });

      expect(metadata.model, ImageModels.animeDiffusionV45Full);
    });

    test('model fingerprint in Software field resolves via fallback', () {
      // 转存件把 Source 指纹写进 software 列（EXIF 工具链），source 缺失时兜底
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({'prompt': 'test'}),
        'Software': 'Stable Diffusion XL C1E1DE52',
      });

      expect(metadata.model, ImageModels.animeDiffusionV3);
    });

    test('envelope Source still wins over params model_name', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': 'test',
          'model_name': 'DiffusionModelMetaName.NAIv5',
        }),
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
        'Software': 'NovelAI',
      });

      expect(metadata.model, ImageModels.animeDiffusionV45Full);
    });

    test('envelope Source containing V5 resolves V5 Full', () {
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({'prompt': 'test'}),
        'Source': 'NovelAI Diffusion V5 XXXXXXXX',
      });

      expect(metadata.model, ImageModels.animeDiffusionV5Full);
    });

    test('stale cache with model_name rawJson upgrades model field', () {
      final params = {
        'prompt': 'test',
        'model_name': 'DiffusionModelMetaName.NAIv5',
        'model_hash': '0B1DA8F5',
        'v4_prompt': {
          'caption': {'base_caption': 'test', 'char_captions': <dynamic>[]},
        },
      };
      final stale = NaiImageMetadata.fromNaiComment(
        Map<String, dynamic>.from(params),
        rawJson: jsonEncode(params),
      );
      final degraded = stale.copyWith(model: null);

      final upgraded = degraded.upgradeFromRawJsonIfNeeded();

      expect(upgraded.model, ImageModels.animeDiffusionV5Full);
    });
  });

  group('Real PNG metadata drag flow', () {
    test('official PNG with Source=4BDE2A90 should resolve to full model', () {
      // 这是实际官网图片，解析时必须从 Source 读出模型
      const metadata = NaiImageMetadata(
        source: 'NovelAI Diffusion V4.5 4BDE2A90',
        model: null, // 官网图没有 Comment.model
        prompt: 'test',
        seed: 3451713783,
        steps: 28,
        scale: 5,
      );

      // sourceModel 应该从 Source 推导出 full
      expect(metadata.sourceModel, ImageModels.animeDiffusionV45Full);
      expect(metadata.effectiveModel, ImageModels.animeDiffusionV45Full);

      // resolveImportableModel 应该返回可应用的模型 ID
      final importable = MetadataImportApplier.resolveImportableModel(metadata);
      expect(importable, isNotNull);
      expect(importable, ImageModels.animeDiffusionV45Full);
      expect(
        ImageModels.allModels.contains(importable),
        true,
        reason: 'Model must be in allModels for UI to accept it',
      );
    });

    test('real PNG file drag-in should preserve source field', () {
      // 模拟拖入时传的 PNG 字节，模拟 UnifiedMetadataParser 的解析
      // 官网 PNG 的 Source 字段应该被正确提取
      final result = NaiImageMetadata.fromNaiComment(
        {
          'Comment': jsonEncode({
            'prompt': 'masterpiece, best quality',
            'uc': 'bad anatomy',
            'seed': 3451713783,
            'steps': 28,
            'scale': 5,
            'sampler': 'k_dpmpp_2m',
            'width': 512,
            'height': 1920,
          }),
          'Software': 'NovelAI',
          'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
        },
        rawJson: jsonEncode({
          'prompt': 'masterpiece, best quality',
          'uc': 'bad anatomy',
        }),
      );

      // PNG 应该被解析出 source
      expect(
        result.source,
        isNotNull,
        reason: 'PNG source field must be extracted during parsing',
      );
      expect(
        result.source,
        contains('V4.5'),
        reason: 'Source should contain model family info',
      );
      expect(
        result.source,
        contains('4BDE2A90'),
        reason: 'Source should contain Full fingerprint',
      );

      // sourceModel 应该从 source 推导出具体模型
      expect(
        result.sourceModel,
        ImageModels.animeDiffusionV45Full,
        reason: 'sourceModel must be resolved from source with 4BDE2A90',
      );
      expect(
        result.effectiveModel,
        ImageModels.animeDiffusionV45Full,
        reason: 'effectiveModel must be full when source has fingerprint',
      );

      // 应用层应该能读到可用模型
      final importable = MetadataImportApplier.resolveImportableModel(result);
      expect(
        importable,
        ImageModels.animeDiffusionV45Full,
        reason: 'Must resolve to nai-diffusion-4-5-full for drag-in',
      );
      expect(
        ImageModels.allModels.contains(importable),
        true,
        reason: 'Resolved model must be in allModels',
      );
    });

    test('metadata apply should call updateModel for source-only PNG', () {
      const metadata = NaiImageMetadata(
        source: 'NovelAI Diffusion V4.5 4BDE2A90',
        model: null,
        prompt: 'test prompt',
        seed: 3451713783,
      );

      String? appliedModel;
      const options = MetadataImportOptions(importModel: true);
      final target = MetadataImportTarget(
        updatePrompt: (_) {},
        updateNegativePrompt: (_) {},
        updateSeed: (_) {},
        updateSteps: (_) {},
        updateScale: (_) {},
        updateSize: (_, __) {},
        updateSampler: (_) {},
        updateModel: (model) {
          appliedModel = model;
        },
        updateSmea: (_) {},
        updateSmeaDyn: (_) {},
        updateVarietyPlus: (_) {},
        updateNoiseSchedule: (_) {},
        updateCfgRescale: (_) {},
        updateQualityToggle: (_) {},
        updateUcPreset: (_) {},
      );

      MetadataImportApplier.applyPromptAndGenerationParams(
        metadata: metadata,
        options: options,
        currentModel: ImageModels.animeDiffusionV45Full,
        target: target,
      );

      expect(appliedModel, isNotNull, reason: 'updateModel must be called');
      expect(
        appliedModel,
        ImageModels.animeDiffusionV45Full,
        reason: 'Applied model must be the one resolved from Source',
      );
    });
  });

  group('DanbooruPost', () {
    test(
      'bestQualityUrl prefers the original file over sample and preview',
      () {
        const post = DanbooruPost(
          id: 1,
          fileUrl: 'https://example.com/original.png',
          largeFileUrl: 'https://example.com/sample.jpg',
          previewFileUrl: 'https://example.com/preview.jpg',
        );

        expect(post.bestQualityUrl, 'https://example.com/original.png');
      },
    );

    test('bestQualityUrl falls back from sample to preview when needed', () {
      const sampleOnlyPost = DanbooruPost(
        id: 2,
        largeFileUrl: 'https://example.com/sample.jpg',
        previewFileUrl: 'https://example.com/preview.jpg',
      );
      const previewOnlyPost = DanbooruPost(
        id: 3,
        previewFileUrl: 'https://example.com/preview.jpg',
      );

      expect(sampleOnlyPost.bestQualityUrl, 'https://example.com/sample.jpg');
      expect(previewOnlyPost.bestQualityUrl, 'https://example.com/preview.jpg');
    });
  });
}
