import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/inpaint_focus_region.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_snapshot.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';

import '../krita/agent_bridge_draft_test.dart'
    show
        EmptyBlocks,
        MemoryCharacters,
        MemoryDraftSettings,
        OfflineAuth,
        IdleGeneration;

class _NoopVibeStorage extends VibeLibraryStorageService {
  @override
  Future<void> saveGenerationStateJson(String value) async {}

  @override
  Future<String?> loadGenerationStateJson() async => null;
}

Uint8List _solidPng(int width, int height, int r, int g, int b, int a) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, b, a));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  late Directory root;
  late ProviderContainer container;
  late Uint8List source1024;
  late Uint8List mask1024;
  late Uint8List mask1024Alt;
  late Uint8List source1088;
  late Uint8List mask1088;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('wave3-workflow-snapshot-');
    Hive.init(root.path);
    await Hive.openBox(StorageKeys.settingsBox);
    source1024 = _solidPng(1024, 1024, 120, 140, 180, 255);
    mask1024 = _solidPng(1024, 1024, 255, 255, 255, 255);
    mask1024Alt = _solidPng(1024, 1024, 200, 200, 200, 255);
    source1088 = _solidPng(1088, 1024, 120, 140, 180, 0);
    mask1088 = _solidPng(1088, 1024, 255, 255, 255, 255);
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
        characterPromptRepositoryProvider.overrideWithValue(MemoryCharacters()),
        promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
        vibeLibraryStorageServiceProvider.overrideWithValue(_NoopVibeStorage()),
        authNotifierProvider.overrideWith(OfflineAuth.new),
        imageGenerationNotifierProvider.overrideWith(IdleGeneration.new),
      ],
    );
    await container.read(promptBlockLibraryNotifierProvider.future);
  });

  tearDown(() async {
    await container.read(generationImg2ImgEnabledProvider.notifier).flush();
    container.dispose();
    await Hive.close();
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  group('C01 (#47): inpaint snapshot workflow & img2img toggle restoration', () {
    test(
      'restoring saved inpaint snapshot while img2img toggle is off projects infill with original geometry',
      () {
        final controller = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        const focus = InpaintFocusRegion(
          x: 64,
          y: 64,
          width: 512,
          height: 512,
          context: 64,
        );
        controller.applyInpaintEditorResult(
          sourceImage: source1088,
          sourceWidth: 1088,
          sourceHeight: 1024,
          maskImage: mask1088,
          focusRegion: focus,
          sourceIsOutpaint: true,
        );
        container.read(generationImg2ImgEnabledProvider.notifier).set(true);

        final savedParams = container.read(generationParamsNotifierProvider);
        final savedWorkflow = container.read(imageWorkflowControllerProvider);
        final savedToggle = container.read(generationImg2ImgEnabledProvider);
        final encoded = encodeImageWorkflowConfiguration(
          savedWorkflow,
          savedParams,
          img2ImgEnabled: savedToggle,
        );
        expect(encoded['img2ImgEnabled'], isTrue);

        // User clears source and disables img2img before loading snapshot.
        controller.clearSourceImage();
        container.read(generationImg2ImgEnabledProvider.notifier).set(false);
        expect(
          container.read(generationRequestParamsProvider).action,
          ImageGenerationAction.generate,
        );

        final restoredWorkflow = decodeImageWorkflowConfiguration(
          encoded,
          savedParams,
        );
        final restoredToggle = decodeImageWorkflowImg2ImgEnabled(
          encoded,
          savedParams,
        );
        expect(restoredToggle, isTrue);

        controller.restoreConfiguration(
          savedParams,
          restoredWorkflow,
          img2ImgEnabled: restoredToggle,
        );

        final projected = container.read(generationRequestParamsProvider);
        expect(container.read(generationImg2ImgEnabledProvider), isTrue);
        expect(
          container.read(imageWorkflowControllerProvider).mode,
          ImageWorkflowMode.inpaint,
        );
        expect(
          container.read(imageWorkflowControllerProvider).isOutpaint,
          isTrue,
        );
        expect(projected.action, ImageGenerationAction.infill);
        expect(projected.sourceImage, isNotNull);
        expect(projected.maskImage, isNotNull);
        expect(projected.inpaintFocusRegion, focus);
        expect(projected.isOutpaint, isTrue);
      },
    );

    test('explicitly saved img2ImgEnabled=false stays false on restore', () {
      final controller = container.read(
        imageWorkflowControllerProvider.notifier,
      );
      controller.applyInpaintEditorResult(
        sourceImage: source1024,
        sourceWidth: 1024,
        sourceHeight: 1024,
        maskImage: mask1024,
        sourceIsOutpaint: false,
      );
      container.read(generationImg2ImgEnabledProvider.notifier).set(false);

      final savedParams = container.read(generationParamsNotifierProvider);
      final encoded = encodeImageWorkflowConfiguration(
        container.read(imageWorkflowControllerProvider),
        savedParams,
        img2ImgEnabled: false,
      );
      expect(encoded['img2ImgEnabled'], isFalse);

      container.read(generationImg2ImgEnabledProvider.notifier).set(true);
      controller.restoreConfiguration(
        savedParams,
        decodeImageWorkflowConfiguration(encoded, savedParams),
        img2ImgEnabled: decodeImageWorkflowImg2ImgEnabled(encoded, savedParams),
      );

      expect(container.read(generationImg2ImgEnabledProvider), isFalse);
      expect(
        container.read(generationRequestParamsProvider).action,
        ImageGenerationAction.generate,
      );
    });

    test('legacy snapshot without img2ImgEnabled infers from content', () {
      final inpaintParams = ImageParams(
        width: 1024,
        height: 1024,
        action: ImageGenerationAction.infill,
        sourceImage: source1024,
        maskImage: mask1024,
      );
      final encodedLegacy = encodeImageWorkflowConfiguration(
        const ImageWorkflowState(
          mode: ImageWorkflowMode.inpaint,
          sourceWidth: 1024,
          sourceHeight: 1024,
          sourceImageWidth: 1024,
          sourceImageHeight: 1024,
        ),
        inpaintParams,
      )..remove('img2ImgEnabled');

      expect(
        decodeImageWorkflowImg2ImgEnabled(encodedLegacy, inpaintParams),
        isTrue,
      );
      expect(
        decodeImageWorkflowImg2ImgEnabled(const {
          'version': 1,
        }, const ImageParams(action: ImageGenerationAction.generate)),
        isFalse,
      );
      expect(
        () => decodeImageWorkflowImg2ImgEnabled(const {
          'version': 1,
          'img2ImgEnabled': 'yes',
        }, inpaintParams),
        throwsFormatException,
      );
    });
  });

  group('C02 (#48): outpaint flag preserved across repeated mask edits', () {
    test(
      'secondary mask-only edit keeps isOutpaint true and replacing source resets it',
      () {
        final controller = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        controller.applyInpaintEditorResult(
          sourceImage: source1088,
          sourceWidth: 1088,
          sourceHeight: 1024,
          maskImage: mask1088,
          sourceIsOutpaint: true,
        );
        expect(
          container.read(imageWorkflowControllerProvider).isOutpaint,
          isTrue,
        );
        expect(
          container.read(generationParamsNotifierProvider).isOutpaint,
          isTrue,
        );

        // Second edit modifies only the mask without replacing source image.
        controller.applyInpaintEditorResult(
          sourceImage: null,
          maskImage: mask1024Alt,
          sourceIsOutpaint: false,
        );
        expect(
          container.read(imageWorkflowControllerProvider).isOutpaint,
          isTrue,
        );
        expect(
          container.read(generationParamsNotifierProvider).isOutpaint,
          isTrue,
        );
        expect(
          container.read(imageWorkflowControllerProvider).sourceWidth,
          1088,
        );
        expect(
          container.read(imageWorkflowControllerProvider).sourceHeight,
          1024,
        );

        // Replacing the base image must reset outpaint state.
        controller.replaceSourceImage(
          source1024,
          sourceWidth: 1024,
          sourceHeight: 1024,
        );
        expect(
          container.read(imageWorkflowControllerProvider).isOutpaint,
          isFalse,
        );
        expect(
          container.read(generationParamsNotifierProvider).isOutpaint,
          isFalse,
        );
      },
    );
  });
}
