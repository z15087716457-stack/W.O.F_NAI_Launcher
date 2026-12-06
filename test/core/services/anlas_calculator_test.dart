import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';

void main() {
  test('maxImagesPerRequest follows NovelAI pixel thresholds', () {
    expect(AnlasCalculator.maxImagesPerRequest(512, 768), 6);
    expect(AnlasCalculator.maxImagesPerRequest(640, 640), 6);
    expect(AnlasCalculator.maxImagesPerRequest(832, 1216), 4);
    expect(AnlasCalculator.maxImagesPerRequest(1024, 1536), 4);
    expect(AnlasCalculator.maxImagesPerRequest(1536, 1536), 4);
    expect(AnlasCalculator.maxImagesPerRequest(1088, 1920), 4);
    expect(AnlasCalculator.maxImagesPerRequest(1600, 1600), 1);
    expect(AnlasCalculator.maxImagesPerRequest(2048, 1536), 1);
  });

  test('V5 retained Vibes and infill carry no Vibe charges', () {
    for (final model in [
      'nai-diffusion-5-full',
      'nai-diffusion-5-curated',
      'nai-diffusion-5-full-medium',
      'nai-diffusion-4-5-full',
    ]) {
      final params = ImageParams(
        model: model,
        action: model.contains('4-5')
            ? ImageGenerationAction.infill
            : ImageGenerationAction.generate,
        vibeReferencesV4: List.generate(
          6,
          (_) => VibeReference(
            displayName: 'raw',
            vibeEncoding: '',
            rawImageData: Uint8List.fromList([1]),
          ),
        ),
      );
      expect(AnlasCalculator.usesVibeReferences(params), isFalse);
      expect(AnlasCalculator.resolveVibeEncodingCost(params), 0);
      expect(AnlasCalculator.resolveVibeReferenceExtraCost(params), 0);
      expect(
        AnlasCalculator.calculate(params),
        AnlasCalculator.calculate(params.copyWith(vibeReferencesV4: [])),
      );
      expect(params.vibeReferencesV4, hasLength(6));
    }
  });
  const model = 'nai-diffusion-4-5-full';

  group('AnlasCalculator base pricing', () {
    test('matches the web formula at non-default step counts', () {
      final cost = AnlasCalculator.calculateFromValues(
        width: 512,
        height: 768,
        steps: 10,
        nSamples: 1,
        smea: false,
        smeaDyn: false,
        model: model,
      );

      expect(cost, 4);
    });

    test('rounds the base price before applying SMEA multipliers', () {
      final smeaCost = AnlasCalculator.calculateFromValues(
        width: 512,
        height: 768,
        steps: 28,
        nSamples: 1,
        smea: true,
        smeaDyn: false,
        model: model,
      );
      final dynamicSmeaCost = AnlasCalculator.calculateFromValues(
        width: 512,
        height: 768,
        steps: 28,
        nSamples: 1,
        smea: true,
        smeaDyn: true,
        model: model,
      );

      expect(smeaCost, 10);
      expect(dynamicSmeaCost, 12);
    });

    test('uses inpaint strength instead of full-strength generation cost', () {
      final cost = AnlasCalculator.calculate(
        const ImageParams(
          model: model,
          action: ImageGenerationAction.infill,
          width: 1024,
          height: 1024,
          steps: 28,
          inpaintStrength: 0.5,
        ),
      );

      expect(cost, 10);
    });

    test('recognizes the current furry V3 model id', () {
      final cost = AnlasCalculator.calculateFromValues(
        width: 1024,
        height: 1024,
        steps: 28,
        nSamples: 1,
        smea: false,
        smeaDyn: false,
        model: 'nai-diffusion-furry-3',
      );

      expect(cost, 20);
    });

    test('uses the web model threshold for effective auto-SMEA', () {
      const belowThreshold = ImageParams(
        model: 'nai-diffusion-3',
        width: 1472,
        height: 1472,
        steps: 28,
        smeaAuto: true,
      );
      const aboveThreshold = ImageParams(
        model: 'nai-diffusion-3',
        width: 1536,
        height: 1536,
        steps: 28,
        smeaAuto: true,
      );
      const furryV3 = ImageParams(
        model: 'nai-diffusion-furry-3',
        width: 1024,
        height: 1088,
        steps: 28,
        smeaAuto: true,
      );
      const v4 = ImageParams(
        model: model,
        width: 1536,
        height: 1536,
        steps: 28,
        smeaAuto: true,
      );

      expect(belowThreshold.effectiveSmea, isFalse);
      expect(aboveThreshold.effectiveSmea, isTrue);
      expect(aboveThreshold.effectiveSmeaDyn, isFalse);
      expect(furryV3.effectiveSmea, isFalse);
      expect(v4.effectiveSmea, isFalse);
      expect(
        AnlasCalculator.calculate(aboveThreshold),
        AnlasCalculator.calculateFromValues(
          width: 1536,
          height: 1536,
          steps: 28,
          nSamples: 1,
          smea: true,
          smeaDyn: false,
          model: 'nai-diffusion-3',
        ),
      );
    });

    test('disables SMEA for img2img and applies redraw strength', () {
      final params = ImageParams(
        model: 'nai-diffusion-3',
        action: ImageGenerationAction.img2img,
        sourceImage: Uint8List.fromList([1, 2, 3]),
        width: 1536,
        height: 1536,
        steps: 28,
        strength: 0.5,
        smea: true,
        smeaDyn: true,
      );

      expect(params.effectiveSmea, isFalse);
      expect(params.effectiveSmeaDyn, isFalse);
      expect(
        AnlasCalculator.calculate(params),
        AnlasCalculator.calculateFromValues(
          width: 1536,
          height: 1536,
          steps: 28,
          nSamples: 1,
          smea: false,
          smeaDyn: false,
          model: 'nai-diffusion-3',
          strength: 0.5,
        ),
      );
    });

    test('returns the official invalid sentinel above the per-image cap', () {
      final cost = AnlasCalculator.calculateFromValues(
        width: 4096,
        height: 4096,
        steps: 50,
        nSamples: 1,
        smea: true,
        smeaDyn: true,
        model: model,
      );

      expect(cost, AnlasCalculator.invalidCost);
    });
  });

  group('AnlasCalculator request pricing', () {
    test('applies the Opus free image once per request', () {
      final cost = AnlasCalculator.calculateRequestCost(
        width: 1024,
        height: 1024,
        steps: 28,
        batchCount: 2,
        batchSize: 3,
        smea: false,
        smeaDyn: false,
        model: model,
        subscriptionTier: AnlasCalculator.opusTier,
      );

      expect(cost, 80);
    });

    test(
      'applies the Opus free image to base-image requests (img2img free too)',
      () {
        // 官方 SDK 免费判定不含底图排除：img2img/infill 满足尺寸/步数同样免费。
        // strength 先作用于单价再免费：ceil(20×0.5)=10 → 免费 0。
        final cost = AnlasCalculator.calculateRequestCost(
          width: 1024,
          height: 1024,
          steps: 28,
          batchCount: 1,
          batchSize: 1,
          smea: false,
          smeaDyn: false,
          model: model,
          subscriptionTier: AnlasCalculator.opusTier,
          strength: 0.5,
        );

        expect(cost, 0);
      },
    );

    // 移植自上游 374bff6b：isOpusFreeGeneration 对 infill 的免费资格判定，
    // 在我们的 SDK 实证公式下同样成立（832×1216 ≤ 1MP 且 ≤28 步免费，29 步不免）。
    test('uses the request calculator for Opus redraw eligibility', () {
      const eligible = ImageParams(
        model: model,
        action: ImageGenerationAction.infill,
        width: 832,
        height: 1216,
        steps: 28,
      );
      const overStepLimit = ImageParams(
        model: model,
        action: ImageGenerationAction.infill,
        width: 832,
        height: 1216,
        steps: 29,
      );

      expect(
        AnlasCalculator.isOpusFreeGeneration(eligible, isOpus: true),
        isTrue,
      );
      expect(
        AnlasCalculator.isOpusFreeGeneration(overStepLimit, isOpus: true),
        isFalse,
      );
    });

    test('applies the Opus free image even with character references', () {
      // 修正后的官方规则：PR 是独立附加费（+5/参考），不取消 Opus 免费资格。
      // 免费条件下基础为 0，只收 PR 附加费 5。
      final cost = AnlasCalculator.calculateRequestCost(
        width: 1024,
        height: 1024,
        steps: 28,
        batchCount: 1,
        batchSize: 1,
        smea: false,
        smeaDyn: false,
        model: model,
        subscriptionTier: AnlasCalculator.opusTier,
        extraPerSampleCost: 5,
      );

      expect(cost, 5);
    });

    test('keeps per-image, per-request, and one-time fees distinct', () {
      final cost = AnlasCalculator.calculateRequestCost(
        width: 1024,
        height: 1024,
        steps: 28,
        batchCount: 2,
        batchSize: 3,
        smea: false,
        smeaDyn: false,
        model: model,
        subscriptionTier: AnlasCalculator.opusTier,
        extraPerSampleCost: 5,
        extraPerRequestCost: 2,
        oneTimeCost: 4,
      );

      expect(cost, 118);
    });
  });

  group('AnlasCalculator upscale pricing', () {
    test('matches the current official V5 upscale input-area boundaries', () {
      const tiers = [(1048576, 1), (1747627, 2), (2446678, 3), (3145728, 4)];
      for (final (area, cost) in tiers) {
        expect(
          AnlasCalculator.calculateNovelAiUpscaleCost(
            inputWidth: area,
            inputHeight: 1,
          ),
          cost,
        );
        expect(
          AnlasCalculator.calculateNovelAiUpscaleCost(
            inputWidth: area + 1,
            inputHeight: 1,
          ),
          cost == 4 ? AnlasCalculator.invalidCost : cost + 1,
        );
      }
      expect(
        AnlasCalculator.calculateNovelAiUpscaleCost(
          inputWidth: 512,
          inputHeight: 768,
        ),
        1,
      );
      expect(
        AnlasCalculator.calculateNovelAiUpscaleCost(
          inputWidth: 640,
          inputHeight: 640,
        ),
        1,
      );
      expect(
        AnlasCalculator.calculateNovelAiUpscaleCost(
          inputWidth: 0,
          inputHeight: 640,
        ),
        AnlasCalculator.invalidCost,
      );
    });
  });

  group('AnlasCalculator Vibe pricing', () {
    test('charges encoding only for enabled uncached raw Vibes', () {
      final rawImage = Uint8List.fromList([1, 2, 3]);
      final params = ImageParams(
        model: model,
        vibeReferencesV4: [
          VibeReference(
            displayName: 'enabled',
            vibeEncoding: '',
            rawImageData: rawImage,
            sourceType: VibeSourceType.rawImage,
          ),
          VibeReference(
            displayName: 'disabled',
            vibeEncoding: '',
            rawImageData: rawImage,
            sourceType: VibeSourceType.rawImage,
            enabled: false,
          ),
        ],
      );

      expect(AnlasCalculator.resolveVibeEncodingCost(params), 2);
    });

    test('re-encodes raw-backed Vibes when their model changed', () {
      final rawImage = Uint8List.fromList([1, 2, 3]);
      final staleParams = ImageParams(
        model: model,
        vibeReferencesV4: [
          VibeReference(
            displayName: 'stale',
            vibeEncoding: 'encoded-for-v4',
            rawImageData: rawImage,
            encodingModel: 'nai-diffusion-4-full',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ],
      );
      final currentParams = staleParams.copyWith(
        vibeReferencesV4: [
          staleParams.vibeReferencesV4.single.copyWith(encodingModel: model),
        ],
      );

      expect(AnlasCalculator.resolveVibeEncodingCost(staleParams), 2);
      expect(AnlasCalculator.resolveVibeEncodingCost(currentParams), 0);
    });

    test('Precise Reference suppresses mutually exclusive Vibe fees', () {
      final rawImage = Uint8List.fromList([1, 2, 3]);
      final params = ImageParams(
        model: model,
        preciseReferences: [
          PreciseReference(image: rawImage, type: PreciseRefType.character),
        ],
        vibeReferencesV4: [
          VibeReference(
            displayName: 'raw-vibe',
            vibeEncoding: '',
            rawImageData: rawImage,
            sourceType: VibeSourceType.rawImage,
          ),
        ],
      );

      expect(AnlasCalculator.resolveVibeEncodingCost(params), 0);
      expect(AnlasCalculator.resolveVibeReferenceExtraCost(params), 0);
    });

    test('charges two Anlas per image for every Vibe after the fourth', () {
      final params = ImageParams(
        model: model,
        nSamples: 3,
        vibeReferencesV4: List.generate(
          6,
          (index) => VibeReference(
            displayName: 'vibe-$index',
            vibeEncoding: 'encoded-$index',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ),
      );

      expect(AnlasCalculator.resolveVibeReferenceExtraCost(params), 4);
      expect(AnlasCalculator.calculate(params, isOpus: true), 12);
    });

    test('does not charge Vibe extras for inpainting', () {
      final params = ImageParams(
        model: model,
        action: ImageGenerationAction.infill,
        vibeReferencesV4: List.generate(
          5,
          (index) => VibeReference(
            displayName: 'vibe-$index',
            vibeEncoding: 'encoded-$index',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ),
      );

      expect(AnlasCalculator.resolveVibeReferenceExtraCost(params), 0);
    });
  });

  group('Opus 免费与 PR 附加费（PR 不取消免费资格）', () {
    test(
      'V5 precise cost applies per sample and survives Opus free base pricing',
      () {
        final references = [
          PreciseReference(image: Uint8List(1), type: PreciseRefType.character),
          PreciseReference(image: Uint8List(1), type: PreciseRefType.outfit),
          PreciseReference(
            image: Uint8List(1),
            type: PreciseRefType.style,
            enabled: false,
          ),
        ];
        for (final model in [
          'nai-diffusion-5-full',
          'nai-diffusion-5-curated',
          'nai-diffusion-5-full-medium',
        ]) {
          final params = ImageParams(
            model: model,
            nSamples: 2,
            preciseReferences: references,
          );
          expect(AnlasCalculator.resolvePreciseReferenceExtraCost(params), 10);
          expect(AnlasCalculator.calculate(params, isOpus: true), 20);
          expect(
            AnlasCalculator.calculate(
              params,
              isOpus: true,
              opusUsageExhausted: true,
            ),
            80,
          );
          final inpaint = params.copyWith(action: ImageGenerationAction.infill);
          expect(AnlasCalculator.resolvePreciseReferenceExtraCost(inpaint), 0);
          expect(AnlasCalculator.calculate(inpaint, isOpus: true), 0);
        }
        final v45 = ImageParams(
          model: model,
          preciseReferences: [references[1]],
          vibeReferencesV4: const [
            VibeReference(displayName: 'vibe', vibeEncoding: ''),
          ],
        );
        expect(AnlasCalculator.resolvePreciseReferenceExtraCost(v45), 0);
        expect(AnlasCalculator.usesVibeReferences(v45), isTrue);
      },
    );

    int prCost({
      int width = 832,
      int height = 1216,
      int steps = 28,
      int tier = AnlasCalculator.opusTier,
      double strength = 1.0,
      int prFee = 0,
    }) {
      return AnlasCalculator.calculateRequestCost(
        width: width,
        height: height,
        steps: steps,
        batchCount: 1,
        batchSize: 1,
        smea: false,
        smeaDyn: false,
        model: model,
        subscriptionTier: tier,
        strength: strength,
        extraPerSampleCost: prFee,
      );
    }

    test('Opus 默认尺寸无 PR：基础免费 = 0', () {
      expect(prCost(), 0);
    });

    test('Opus 默认尺寸 + 1PR：只收 5 点附加费（基础照免）', () {
      expect(prCost(prFee: 5), 5);
    });

    test('Opus 默认尺寸 + 2PR：10 点', () {
      expect(prCost(prFee: 10), 10);
    });

    test('非 Opus 默认尺寸 + 1PR：基础 20 + 5 = 25', () {
      expect(prCost(tier: 0, prFee: 5), 25);
    });

    test('Opus 大尺寸 + 1PR：基础照收 + 5', () {
      final base = prCost(width: 1536, height: 1536);
      expect(base, greaterThan(0));
      expect(prCost(width: 1536, height: 1536, prFee: 5), base + 5);
    });

    test('Opus 图生图 1216×832 str0.7：免费（实证 case：误显 14 → 实扣 0）', () {
      expect(prCost(width: 1216, height: 832, strength: 0.7), 0);
    });

    test('非 Opus 图生图 1216×832 str0.7：14 点', () {
      expect(prCost(width: 1216, height: 832, strength: 0.7, tier: 0), 14);
    });

    test('Opus 底图但超尺寸：不免费，PR 附加费照加', () {
      final base = prCost(width: 1536, height: 1536, strength: 0.7);
      expect(base, greaterThan(0));
      expect(
        prCost(width: 1536, height: 1536, strength: 0.7, prFee: 5),
        base + 5,
      );
    });

    test('Opus 超 28 步：不免费', () {
      expect(prCost(steps: 40), greaterThan(0));
    });
  });

  group('AnlasCalculator V5 pricing（V4 系数 ×1.5）', () {
    // 官网 bundle：基础价按 V4 系数算出后 family===v5 则整体 ×1.5，
    // 乘在 SMEA 之后、img2img 强度之前。Opus 免费资格不受乘数影响。
    const v5 = 'nai-diffusion-5-full';

    test('默认尺寸 1216×832@28：V4.5 的 20 → 30', () {
      final v5Cost = AnlasCalculator.calculateFromValues(
        width: 1216,
        height: 832,
        steps: 28,
        nSamples: 1,
        smea: false,
        smeaDyn: false,
        model: v5,
      );
      final v45Cost = AnlasCalculator.calculateFromValues(
        width: 1216,
        height: 832,
        steps: 28,
        nSamples: 1,
        smea: false,
        smeaDyn: false,
        model: model,
      );

      expect(v45Cost, 20);
      expect(v5Cost, 30);
    });

    test('乘数作用在 img2img 强度之前：832×1216@28 str0.7 = 21', () {
      final cost = AnlasCalculator.calculateRequestCost(
        width: 832,
        height: 1216,
        steps: 28,
        batchCount: 1,
        batchSize: 1,
        smea: false,
        smeaDyn: false,
        model: v5,
        strength: 0.7,
      );

      expect(cost, 21);
    });

    test('Opus 免费资格不受乘数影响：默认尺寸@28 仍免费', () {
      final cost = AnlasCalculator.calculateRequestCost(
        width: 1216,
        height: 832,
        steps: 28,
        batchCount: 1,
        batchSize: 1,
        smea: false,
        smeaDyn: false,
        model: v5,
        subscriptionTier: AnlasCalculator.opusTier,
      );

      expect(cost, 0);
    });

    test('V5 额度耗尽（opusUsageLimit）：不再免费，全额 30', () {
      final cost = AnlasCalculator.calculateRequestCost(
        width: 1216,
        height: 832,
        steps: 28,
        batchCount: 1,
        batchSize: 1,
        smea: false,
        smeaDyn: false,
        model: v5,
        subscriptionTier: AnlasCalculator.opusTier,
        opusUsageExhausted: true,
      );

      expect(cost, 30);
    });

    test('超 1MP 大尺寸：1664×928@28 = 45（Opus 不免费但基础照加价）', () {
      final cost = AnlasCalculator.calculateRequestCost(
        width: 1664,
        height: 928,
        steps: 28,
        batchCount: 1,
        batchSize: 1,
        smea: false,
        smeaDyn: false,
        model: v5,
        subscriptionTier: AnlasCalculator.opusTier,
      );

      expect(cost, 45);
    });
  });
}
