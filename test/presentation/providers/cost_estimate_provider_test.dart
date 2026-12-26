import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/core/utils/max_enhance_utils.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

void main() {
  late Directory hiveTempDir;

  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    hiveTempDir = await Directory.systemTemp.createTemp(
      'nai_launcher_cost_estimate_hive_',
    );
    Hive.init(hiveTempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox(StorageKeys.historyBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (await hiveTempDir.exists()) {
      await hiveTempDir.delete(recursive: true);
    }
  });

  group('estimatedCostProvider', () {
    test(
      'V5 single-image estimate follows Opus entitlement and remaining quota',
      () {
        const params = ImageParams(
          model: 'nai-diffusion-5-full',
          width: 832,
          height: 1216,
          steps: 28,
        );
        const workflow = ImageWorkflowState();
        const opus = UserSubscription(
          tier: 3,
          active: true,
          usage: OpusUsage(percent: 100),
        );
        expect(generationRequestCost(params, workflow, opus, 1), 0);
        expect(
          generationRequestCost(
            params,
            workflow,
            opus.copyWith(expiresAt: 1),
            1,
          ),
          30,
        );
        expect(
          generationRequestCost(
            params,
            workflow,
            opus.copyWith(usage: const OpusUsage(isNegative: true)),
            1,
          ),
          30,
        );
      },
    );
    late ProviderContainer container;

    setUp(() async {
      await Hive.box(StorageKeys.settingsBox).clear();
      await Hive.box(StorageKeys.historyBox).clear();
      container = ProviderContainer(
        overrides: [authNotifierProvider.overrideWith(_TestAuthNotifier.new)],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test(
      'canvas enhance price uses its own source and options without changing the draft',
      () {
        final workflow = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        container.read(subscriptionNotifierProvider.notifier).state =
            const SubscriptionState.loaded(UserSubscription(tier: 1));
        final before = container.read(generationParamsNotifierProvider);
        final exploreCost = container.read(
          estimatedCostForBatchSizeProvider(1),
        );
        workflow.openTemporaryTool(
          _buildPng(width: 832, height: 1216),
          ImageWorkflowMode.enhance,
        );
        workflow.updateEnhanceUpscaleFactor(1.5);
        workflow.updateEnhanceMagnitude(1);
        expect(container.read(generationParamsNotifierProvider), same(before));
        final request = container.read(generationRequestParamsProvider);
        final expected = AnlasCalculator.calculateRequestCost(
          width: 1280,
          height: 1856,
          strength: .7,
          steps: request.steps,
          batchCount: request.nSamples,
          batchSize: container.read(imagesPerRequestProvider),
          smea: request.effectiveSmea,
          smeaDyn: request.effectiveSmeaDyn,
          model: request.model,
          subscriptionTier: 0,
        );
        expect(container.read(estimatedCostProvider), expected);
        expect(
          container.read(estimatedCostForBatchSizeProvider(1)),
          exploreCost,
        );
      },
    );

    test(
      'local and legacy Comfy upscaling cost zero, cloud cost follows the image size',
      () {
        final wf = container.read(imageWorkflowControllerProvider.notifier);
        wf.replaceSourceImage(_buildPng(width: 512, height: 512));
        wf.enterUpscaleMode();
        for (final backend in [
          UpscaleBackend.local,
          UpscaleBackend.novelai,
          UpscaleBackend.local,
          UpscaleBackend.comfyui,
        ]) {
          wf.updateUpscaleBackend(backend);
          expect(
            container.read(estimatedCostProvider),
            backend == UpscaleBackend.novelai ? 1 : 0,
          );
        }
      },
    );

    test('should return zero for comfyui local upscale', () {
      final workflow = container.read(imageWorkflowControllerProvider.notifier);
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );

      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: 1),
      );

      workflow.replaceSourceImage(_buildPng(width: 768, height: 1024));
      workflow.enterUpscaleMode();
      workflow.updateUpscaleBackend(UpscaleBackend.comfyui);

      expect(container.read(estimatedCostProvider), equals(0));
    });

    test(
      'generation-size Max prices the new draft rather than an upscaled source',
      () {
        container.read(subscriptionNotifierProvider.notifier).state =
            const SubscriptionState.loaded(UserSubscription(tier: 1));
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        notifier.updateModel('nai-diffusion-5-full');
        notifier.updateSize(832, 1216);
        final workflow = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        workflow.openTemporaryTool(
          _buildPng(width: 1664, height: 2432),
          ImageWorkflowMode.enhance,
          enhanceUsesGenerationSize: true,
        );
        workflow.setEnhanceMaxUpscale(true);
        final params = container.read(generationRequestParamsProvider);
        final target = MaxEnhanceMath.targetSize(832, 1216);
        expect(
          container.read(estimatedCostProvider),
          AnlasCalculator.calculateRequestCost(
            width: target.width,
            height: target.height,
            steps: params.steps,
            batchCount: params.nSamples,
            batchSize: container.read(imagesPerRequestProvider),
            model: params.model,
            strength: params.strength,
            smea: false,
            smeaDyn: false,
          ),
        );
      },
    );

    test(
      'should estimate novelai upscale from upscale request instead of img2img',
      () {
        final workflow = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        final subscription = container.read(
          subscriptionNotifierProvider.notifier,
        );

        subscription.state = const SubscriptionState.loaded(
          UserSubscription(tier: 1),
        );

        workflow.replaceSourceImage(_buildPng(width: 512, height: 768));
        workflow.enterUpscaleMode();
        workflow.updateUpscaleBackend(UpscaleBackend.novelai);

        expect(container.read(estimatedCostProvider), equals(1));
      },
    );

    test('should treat Opus img2img requests within limits as free', () {
      // 官方 SDK：免费判定不含底图排除——1024×1024/≤28步 img2img 在 Opus 下免费
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );

      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: AnlasCalculator.opusTier, active: true),
      );
      paramsNotifier.updateAction(ImageGenerationAction.img2img);
      paramsNotifier.setSourceImage(_buildPng(width: 1024, height: 1024));
      paramsNotifier.updateSize(1024, 1024);
      paramsNotifier.updateStrength(0.5);

      final params = container.read(generationParamsNotifierProvider);
      final expected = AnlasCalculator.calculateRequestCost(
        width: 1024,
        height: 1024,
        steps: params.steps,
        batchCount: params.nSamples,
        batchSize: container.read(imagesPerRequestProvider),
        smea: params.effectiveSmea,
        smeaDyn: params.effectiveSmeaDyn,
        model: params.model,
        subscriptionTier: AnlasCalculator.opusTier,
        strength: 0.5,
      );

      expect(expected, 0);
      expect(container.read(estimatedCostProvider), expected);
    });

    // 移植自上游 a77a5689：超过免费分辨率（>1MP）的 img2img 在 Opus 下正常收费，
    // 与我们的 SDK 实证公式一致，保留为互补用例。
    test('should charge Opus img2img above the free resolution', () {
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );

      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: AnlasCalculator.opusTier, active: true),
      );
      paramsNotifier.updateAction(ImageGenerationAction.img2img);
      paramsNotifier.setSourceImage(_buildPng(width: 1536, height: 1024));
      paramsNotifier.updateSize(1536, 1024);
      paramsNotifier.updateSteps(28);
      paramsNotifier.updateStrength(0.5);

      final params = container.read(generationParamsNotifierProvider);
      final expected = AnlasCalculator.calculateRequestCost(
        width: 1536,
        height: 1024,
        steps: params.steps,
        batchCount: params.nSamples,
        batchSize: container.read(imagesPerRequestProvider),
        smea: params.effectiveSmea,
        smeaDyn: params.effectiveSmeaDyn,
        model: params.model,
        subscriptionTier: AnlasCalculator.opusTier,
        strength: 0.5,
      );

      expect(expected, greaterThan(0));
      expect(container.read(estimatedCostProvider), expected);
    });

    test('should keep small Opus img2img requests free', () {
      // Opus 免费额度不排除以图生图：分辨率和步数达标时服务端同样不扣点。
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );

      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: AnlasCalculator.opusTier, active: true),
      );
      paramsNotifier.updateAction(ImageGenerationAction.img2img);
      paramsNotifier.setSourceImage(_buildPng(width: 832, height: 1216));
      paramsNotifier.updateSize(832, 1216);
      paramsNotifier.updateSteps(28);
      paramsNotifier.updateStrength(0.5);

      expect(container.read(estimatedCostProvider), 0);
    });

    test('should keep small Opus inpaint requests free', () {
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );

      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: AnlasCalculator.opusTier, active: true),
      );
      paramsNotifier.updateAction(ImageGenerationAction.infill);
      paramsNotifier.setSourceImage(_buildPng(width: 832, height: 1216));
      paramsNotifier.updateSize(832, 1216);
      paramsNotifier.updateSteps(28);

      expect(container.read(estimatedCostProvider), 0);
    });

    test('should still charge free-size requests beyond the step limit', () {
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );

      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: AnlasCalculator.opusTier, active: true),
      );
      paramsNotifier.updateAction(ImageGenerationAction.img2img);
      paramsNotifier.setSourceImage(_buildPng(width: 832, height: 1216));
      paramsNotifier.updateSize(832, 1216);
      paramsNotifier.updateSteps(29);
      paramsNotifier.updateStrength(0.5);

      expect(container.read(estimatedCostProvider), greaterThan(0));
    });

    test('should use regular inpaint strength for the base price', () {
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: 1),
      );

      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateSize(1024, 1024, persist: false);
      params.updateSteps(28);
      params.updateSmea(false);
      params.updateSmeaDyn(false);
      params.updateAction(ImageGenerationAction.infill);
      params.setSourceImage(_buildPng(width: 1024, height: 1024));
      params.setMaskImage(
        _buildMask(
          width: 1024,
          height: 1024,
          rect: const Rect.fromLTWH(256, 256, 512, 512),
        ),
      );
      params.updateInpaintStrength(0.5);

      expect(container.read(estimatedCostProvider), 10);
    });

    test(
      'should price the same auto-SMEA flags sent by the request builder',
      () {
        final subscription = container.read(
          subscriptionNotifierProvider.notifier,
        );
        subscription.state = const SubscriptionState.loaded(
          UserSubscription(tier: 1),
        );

        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.updateModel('nai-diffusion-3', persist: false);
        params.updateSize(1536, 1536, persist: false);
        params.updateSteps(28);
        params.updateSmeaAuto(true);

        expect(container.read(estimatedCostProvider), 54);
      },
    );

    test('should include only enabled uncached Vibe encoding fees', () {
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: 3, active: true),
      );

      final rawImage = Uint8List.fromList([1, 2, 3]);
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateSize(512, 768, persist: false);
      params.updateSteps(28);
      params.setVibeReferences([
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
      ]);

      expect(container.read(estimatedCostProvider), 2);
    });

    test('explore batch size override ignores global batch size', () {
      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      paramsNotifier.updateSize(832, 1216, persist: false);
      paramsNotifier.updateSteps(28);
      paramsNotifier.updateNSamples(2);
      container.read(imagesPerRequestProvider.notifier).set(4);

      final mainCost = container.read(estimatedCostProvider);
      final exploreCost = container.read(estimatedCostForBatchSizeProvider(1));
      final expectedExploreCost = AnlasCalculator.calculateRequestCost(
        width: 832,
        height: 1216,
        steps: 28,
        batchCount: 1,
        batchSize: 1,
        model: paramsNotifier.state.model,
        smea: paramsNotifier.state.effectiveSmea,
        smeaDyn: paramsNotifier.state.effectiveSmeaDyn,
        strength: 1.0,
      );

      expect(mainCost, greaterThan(exploreCost));
      expect(exploreCost, expectedExploreCost);
    });

    test('Vibe fees after four apply to every image in each Opus request', () {
      final subscription = container.read(
        subscriptionNotifierProvider.notifier,
      );
      subscription.state = const SubscriptionState.loaded(
        UserSubscription(tier: 3, active: true),
      );

      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateSize(512, 768, persist: false);
      params.updateSteps(28);
      params.updateNSamples(3);
      container.read(imagesPerRequestProvider.notifier).set(2);
      final baseCost = container.read(estimatedCostProvider);
      params.setVibeReferences(
        List.generate(
          5,
          (index) => VibeReference(
            displayName: 'vibe-$index',
            vibeEncoding: 'encoded-$index',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ),
      );

      expect(container.read(estimatedCostProvider), baseCost + 4);
    });

    test(
      'V5 estimates charge PR per image and suspend it during inpainting',
      () {
        final params = ImageParams(
          model: 'nai-diffusion-5-full',
          nSamples: 1,
          preciseReferences: [
            PreciseReference(image: Uint8List(1), type: PreciseRefType.outfit),
          ],
        );
        const workflow = ImageWorkflowState();
        const opus = UserSubscription(tier: 3, active: true);
        for (final (model, action, surcharge) in [
          ('nai-diffusion-5-full', ImageGenerationAction.generate, 10),
          ('nai-diffusion-5-full', ImageGenerationAction.infill, 0),
          ('nai-diffusion-4-5-full', ImageGenerationAction.generate, 0),
        ]) {
          final input = params.copyWith(model: model, action: action);
          final base = generationRequestCost(
            input.copyWith(preciseReferences: []),
            workflow,
            opus,
            2,
          );
          expect(
            generationRequestCost(input, workflow, opus, 2),
            base + surcharge,
          );
        }
      },
    );
  });
}

class _TestAuthNotifier extends AuthNotifier {
  @override
  AuthState build() {
    return const AuthState(status: AuthStatus.unauthenticated);
  }
}

Uint8List _buildPng({required int width, required int height}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(255, 255, 255));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _buildMask({
  required int width,
  required int height,
  required Rect rect,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgba8(0, 0, 0, 255));
  for (var y = rect.top.toInt(); y < rect.bottom.toInt(); y++) {
    for (var x = rect.left.toInt(); x < rect.right.toInt(); x++) {
      image.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}
