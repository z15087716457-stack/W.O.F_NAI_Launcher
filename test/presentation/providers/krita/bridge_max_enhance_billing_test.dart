import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/core/utils/max_enhance_utils.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import '../nai_agent/generation_binding_test.dart' show GenerationTestAuth;

void main() {
  test(
    'Max quote uses the native target dimensions and cannot retain source-size Opus free pricing',
    () {
      final container = ProviderContainer(
        overrides: [authNotifierProvider.overrideWith(GenerationTestAuth.new)],
      );
      addTearDown(container.dispose);
      const p = ImageParams(
        model: 'nai-diffusion-5-curated',
        width: 832,
        height: 1216,
        steps: 28,
        action: ImageGenerationAction.img2img,
        strength: .5,
        upscaledEnhance: true,
      );
      final target = MaxEnhanceMath.targetSize(p.width, p.height);
      final expected = AnlasCalculator.calculateRequestCost(
        width: target.width,
        height: target.height,
        steps: p.steps,
        model: p.model,
        strength: p.strength,
        subscriptionTier: AnlasCalculator.opusTier,
        batchCount: 1,
        batchSize: 1,
        smea: false,
        smeaDyn: false,
      );
      expect(expected, greaterThan(0));
      final actual = container.read(
        Provider((ref) => readBridgeBilling(ref, p)),
      );
      expect(actual['estimated_anlas'], expected);
      expect(actual['per_request_anlas'], expected);
      for (final plain in [
        p.copyWith(upscaledEnhance: false),
        p.copyWith(model: 'nai-diffusion-4-5-full'),
      ]) {
        expect(
          container.read(
            Provider((ref) => readBridgeBilling(ref, plain)),
          )['estimated_anlas'],
          0,
        );
      }
    },
  );

  test(
    '#67: bridge billing enforces execution size validity and batch limits',
    () {
      final container = ProviderContainer(
        overrides: [authNotifierProvider.overrideWith(GenerationTestAuth.new)],
      );
      addTearDown(container.dispose);
      final subscription = UserSubscription.fromJson(
        container.read(authNotifierProvider).subscriptionInfo!,
      );

      // 1) Over-3MP sample must report invalidCost and invalid_size.
      const oversize = ImageParams(
        model: 'nai-diffusion-5-curated',
        width: 2048,
        height: 2048,
        steps: 28,
      );
      final invalidQuote = container.read(
        Provider((ref) => readBridgeBilling(ref, oversize, batchSize: 4)),
      );
      expect(invalidQuote['estimated_anlas'], AnlasCalculator.invalidCost);
      expect(invalidQuote['per_request_anlas'], AnlasCalculator.invalidCost);
      expect(invalidQuote['encoding_anlas'], 0);
      expect(invalidQuote['samples'], 0);
      expect(invalidQuote['images_per_request'], 0);
      expect(invalidQuote['max_images_per_request'], 1);
      expect(invalidQuote['billing_width'], 2048);
      expect(invalidQuote['billing_height'], 2048);
      expect(invalidQuote['blocked_reason'], 'invalid_size');
      expect(
        invalidQuote['estimated_anlas'],
        generationRequestCost(
          oversize,
          const ImageWorkflowState(),
          subscription,
          4,
        ),
      );

      // 2) Valid >1536^2 Wallpaper clamps requested batchSize=4 down to 1.
      const wallpaper = ImageParams(
        model: 'nai-diffusion-5-curated',
        width: 1600,
        height: 1600,
        steps: 28,
      );
      final wallpaperQuote = container.read(
        Provider((ref) => readBridgeBilling(ref, wallpaper, batchSize: 4)),
      );
      expect(wallpaperQuote['blocked_reason'], isNull);
      expect(wallpaperQuote['max_images_per_request'], 1);
      expect(wallpaperQuote['images_per_request'], 1);
      expect(wallpaperQuote['samples'], 1);
      expect(
        wallpaperQuote['estimated_anlas'],
        generationRequestCost(
          wallpaper,
          const ImageWorkflowState(),
          subscription,
          4,
        ),
      );

      // 3) Standard size clamps oversized batchSize=10 to 4 across 2 requests.
      const standard = ImageParams(
        model: 'nai-diffusion-5-curated',
        width: 832,
        height: 1216,
        steps: 28,
      );
      final clampedBatch = container.read(
        Provider(
          (ref) =>
              readBridgeBilling(ref, standard, batchCount: 2, batchSize: 10),
        ),
      );
      expect(clampedBatch['blocked_reason'], isNull);
      expect(clampedBatch['max_images_per_request'], 4);
      expect(clampedBatch['images_per_request'], 4);
      expect(clampedBatch['samples'], 8);
      expect(
        clampedBatch['estimated_anlas'],
        generationRequestCost(
          standard,
          const ImageWorkflowState(),
          subscription,
          10,
          batchCountOverride: 2,
        ),
      );

      // 4) Non-positive batchCount/batchSize reports 0 matching execution quote.
      final zeroQuote = container.read(
        Provider((ref) => readBridgeBilling(ref, standard, batchSize: 0)),
      );
      expect(zeroQuote['estimated_anlas'], 0);
      expect(zeroQuote['per_request_anlas'], 0);
      expect(zeroQuote['encoding_anlas'], 0);
      expect(zeroQuote['samples'], 0);
      expect(zeroQuote['images_per_request'], 0);
      expect(zeroQuote['blocked_reason'], isNull);
    },
  );
}
