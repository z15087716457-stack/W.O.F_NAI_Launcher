import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/image/image_operation.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/upscale/local_upscale_models.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/local_upscale_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/cloud_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/preview_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_fixture_image.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_contract.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_page.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../wiring/generation_backend_test.dart' show SwitchingAuth;

class _CloudApi extends Mock implements NAIImageEnhancementApiService {}

class _LocalService extends Mock implements LocalUpscaleService {}

class _Storage extends LocalStorageService {
  @override
  T? getSetting<T>(String key, {T? defaultValue}) => defaultValue;
  @override
  Future<void> setSetting<T>(String key, T value) async {}
}

class _Params extends GenerationParamsNotifier {
  _Params([this._initial = const ImageParams(prompt: 'draft', seed: 999)]);
  final ImageParams _initial;
  @override
  ImageParams build() => _initial;
}

class _Save extends ImageSaveSettingsNotifier {
  @override
  ImageSaveSettings build() => const ImageSaveSettings(autoSave: false);
}

class _Subscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();
  @override
  void schedulePostBillingRefresh({Duration delay = Duration.zero}) {}
}

class _CancellingGeneration extends ImageGenerationNotifier {
  _CancellingGeneration({this.onRegister});
  final void Function(Ref ref)? onRegister;
  int registerCalls = 0;

  @override
  ImageGenerationState build() => const ImageGenerationState();

  @override
  Future<String?> registerExternalImage(
    Uint8List imageBytes, {
    required ImageParams params,
    int? width,
    int? height,
    bool saveToLocal = false,
    String? saveDirectoryPath,
    bool syncToGalleryIndex = true,
    bool addToDisplay = false,
    bool replaceCurrentDisplay = false,
    ImageOperation? operation,
    Uint8List? originalBytes,
    bool Function()? canApply,
    bool Function()? canReplaceDisplay,
    void Function(GeneratedImage image, bool displayed)? onRegistered,
  }) async {
    registerCalls++;
    onRegister?.call(ref);
    final created = GeneratedImage.create(
      imageBytes,
      width: width ?? 96,
      height: height ?? 64,
      operation: operation,
      originalBytes: originalBytes,
    );
    onRegistered?.call(created, true);
    return created.id;
  }
}

Uint8List _png(int w, int h) =>
    Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

ViewerActions _noopViewerActions() => ViewerActions(
  onClose: ({required keyboard}) {},
  onSelect: (_) {},
  onStep: (_) {},
  onJump: ({required last}) {},
  onLoadMore: ({required forward}) {},
  onInfoChanged: (_) {},
  onFullscreenChanged: (_) {},
  onSetFavorite: (_, _) {},
  onToggleCollection: (_, _, _) {},
  onCreateCollection: (_) {},
  onDelete: (_) {},
  onUndoDelete: () {},
  onDismissUndo: () {},
  onAction: (_, _) {},
  onCopy: (_, _) {},
  onToggleTranslation: (_, _) {},
  onSaveVibe: (_, _) {},
  onZoomHintSeen: () {},
  onCaptionOverStage: (_) {},
);

Future<void> _pumpFrames(
  WidgetTester t, {
  int count = 6,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < count; i++) {
    await t.pump(step);
  }
}

Widget _viewerApp(ViewerItem item) => MaterialApp(
  theme: GeistTheme.dark,
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: WindowChromeScope(enabled: true, child: child!),
  ),
  home: ImageViewerPage(
    data: ViewerViewData(
      mode: ViewerMode.gallery,
      items: [item],
      currentKey: item.key,
      now: DateTime(2026, 12, 26),
      position: 0,
      total: 1,
    ),
    actions: _noopViewerActions(),
  ),
);

void main() {
  setUpAll(() async {
    await loadStudioCaptureFonts();
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(CancelToken());
    registerFallbackValue(LocalUpscaleCancellation());
    registerFallbackValue(const Seedvr2Options());
  });

  group('FC5: viewer corrupt image and zero-size states', () {
    testWidgets('zero-size loaded image renders full-stage decode error', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(
        _viewerApp(
          ViewerItem(
            key: 'bad-size',
            width: 0,
            height: 0,
            image: UiFixtureImage.gradient('bad'),
          ),
        ),
      );
      await _pumpFrames(t);

      expect(t.takeException(), isNull);
      final errorFinder = find.byKey(const Key('viewer-decode-error'));
      expect(errorFinder, findsOneWidget);
      expect(find.byKey(const Key('viewer-loading')), findsNothing);
      final rect = t.getRect(errorFinder);
      expect(rect.width, greaterThan(0));
      expect(rect.height, greaterThan(0));
    });

    testWidgets('zero-size unloaded image renders full-stage loading state', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(
        _viewerApp(const ViewerItem(key: 'loading-zero', width: 0, height: 0)),
      );
      await _pumpFrames(t);

      expect(t.takeException(), isNull);
      final loadingFinder = find.byKey(const Key('viewer-loading'));
      expect(loadingFinder, findsOneWidget);
      expect(find.byKey(const Key('viewer-decode-error')), findsNothing);
      final rect = t.getRect(loadingFinder);
      expect(rect.width, greaterThan(0));
      expect(rect.height, greaterThan(0));
    });

    testWidgets('corrupt image bytes trigger decode error builder', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1280, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(
        _viewerApp(
          ViewerItem(
            key: 'corrupt-bytes',
            width: 256,
            height: 256,
            image: MemoryImage(Uint8List.fromList([1, 2, 3, 4])),
          ),
        ),
      );
      final errorFinder = find.byKey(const Key('viewer-decode-error'));
      for (var i = 0; i < 20; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 20));
        if (errorFinder.evaluate().isNotEmpty) break;
      }

      expect(t.takeException(), isNull);
      expect(errorFinder, findsOneWidget);
      expect(find.byKey(const Key('viewer-loading')), findsNothing);
    });
  });

  group('UR4: standalone upscale ownership and terminal states', () {
    test(
      'cloud cancel during registerExternalImage prevents completion and selection hijack',
      () async {
        final api = _CloudApi();
        when(
          () => api.upscaleImage(any(), cancelToken: any(named: 'cancelToken')),
        ).thenAnswer((_) async => _png(96, 64));
        late _CancellingGeneration gen;
        final container = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(SwitchingAuth.new),
            localStorageServiceProvider.overrideWithValue(_Storage()),
            generationParamsNotifierProvider.overrideWith(_Params.new),
            imageGenerationNotifierProvider.overrideWith(
              () => gen = _CancellingGeneration(
                onRegister: (ref) =>
                    ref.read(cloudUpscaleTaskProvider.notifier).cancel(),
              ),
            ),
            imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
            subscriptionNotifierProvider.overrideWith(_Subscription.new),
            naiImageEnhancementApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(generationPreviewSelectionProvider.notifier)
            .select('initial-selection');
        final image = GeneratedImage.create(
          _png(48, 32),
          width: 48,
          height: 32,
        );
        await container
            .read(cloudUpscaleTaskProvider.notifier)
            .start(image: image);

        final state = container.read(cloudUpscaleTaskProvider);
        expect(gen.registerCalls, 1);
        expect(state.cancelled, isTrue);
        expect(state.completed, isFalse);
        expect(
          container.read(generationPreviewSelectionProvider),
          'initial-selection',
        );
        expect(
          container.read(imageWorkflowControllerProvider).isToolRunning,
          isFalse,
        );
      },
    );

    test(
      'cloud start with null image rejects result if source is replaced and reverted',
      () async {
        final api = _CloudApi();
        final pending = Completer<Uint8List>();
        when(
          () => api.upscaleImage(any(), cancelToken: any(named: 'cancelToken')),
        ).thenAnswer((_) => pending.future);
        final source = _png(48, 32);
        late _CancellingGeneration gen;
        final container = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(SwitchingAuth.new),
            localStorageServiceProvider.overrideWithValue(_Storage()),
            generationParamsNotifierProvider.overrideWith(
              () => _Params(
                ImageParams(prompt: 'draft', seed: 999, sourceImage: source),
              ),
            ),
            imageGenerationNotifierProvider.overrideWith(
              () => gen = _CancellingGeneration(),
            ),
            imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
            subscriptionNotifierProvider.overrideWith(_Subscription.new),
            naiImageEnhancementApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(container.dispose);

        final work = container.read(cloudUpscaleTaskProvider.notifier).start();
        final params = container.read(
          generationParamsNotifierProvider.notifier,
        );
        params.setSourceImage(_png(32, 48));
        params.setSourceImage(source);
        pending.complete(_png(96, 64));
        await work;

        final state = container.read(cloudUpscaleTaskProvider);
        expect(gen.registerCalls, 0);
        expect(state.cancelled, isTrue);
        expect(state.completed, isFalse);
        expect(
          container.read(imageWorkflowControllerProvider).isToolRunning,
          isFalse,
        );
      },
    );

    test(
      'local cancel during registerExternalImage prevents completion and selection hijack',
      () async {
        final service = _LocalService();
        when(
          () => service.upscale(
            any(),
            modelId: any(named: 'modelId'),
            scale: any(named: 'scale'),
            seedvr2Options: any(named: 'seedvr2Options'),
            cancellation: any(named: 'cancellation'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) async => LocalUpscaleResult(_png(96, 64), 96, 64));
        late _CancellingGeneration gen;
        final container = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(SwitchingAuth.new),
            localStorageServiceProvider.overrideWithValue(_Storage()),
            generationParamsNotifierProvider.overrideWith(_Params.new),
            imageGenerationNotifierProvider.overrideWith(
              () => gen = _CancellingGeneration(
                onRegister: (ref) =>
                    ref.read(localUpscaleTaskProvider.notifier).cancel(),
              ),
            ),
            imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
            localUpscaleServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(generationPreviewSelectionProvider.notifier)
            .select('initial-selection');
        final image = GeneratedImage.create(
          _png(48, 32),
          width: 48,
          height: 32,
        );
        await container
            .read(localUpscaleTaskProvider.notifier)
            .start(image: image);

        final state = container.read(localUpscaleTaskProvider);
        expect(gen.registerCalls, 1);
        expect(state.completed, isFalse);
        expect(state.error, LocalUpscaleError.cancelled);
        expect(container.read(upscaleFailureProvider), isNull);
        expect(
          container.read(generationPreviewSelectionProvider),
          'initial-selection',
        );
        expect(
          container.read(imageWorkflowControllerProvider).isToolRunning,
          isFalse,
        );
      },
    );

    for (final error in <Object>[
      StateError('aborted'),
      const LocalUpscaleException(LocalUpscaleError.processFailed),
    ]) {
      test(
        'local cancel maps thrown ${error.runtimeType} to cancelled state',
        () async {
          final service = _LocalService();
          final pending = Completer<LocalUpscaleResult>();
          when(
            () => service.upscale(
              any(),
              modelId: any(named: 'modelId'),
              scale: any(named: 'scale'),
              seedvr2Options: any(named: 'seedvr2Options'),
              cancellation: any(named: 'cancellation'),
              onProgress: any(named: 'onProgress'),
            ),
          ).thenAnswer((_) => pending.future);
          final container = ProviderContainer(
            overrides: [
              authNotifierProvider.overrideWith(SwitchingAuth.new),
              localStorageServiceProvider.overrideWithValue(_Storage()),
              generationParamsNotifierProvider.overrideWith(_Params.new),
              imageGenerationNotifierProvider.overrideWith(
                _CancellingGeneration.new,
              ),
              imageSaveSettingsNotifierProvider.overrideWith(_Save.new),
              localUpscaleServiceProvider.overrideWithValue(service),
            ],
          );
          addTearDown(container.dispose);

          final image = GeneratedImage.create(
            _png(48, 32),
            width: 48,
            height: 32,
          );
          final task = container.read(localUpscaleTaskProvider.notifier);
          final work = task.start(image: image);
          task.cancel();
          pending.completeError(error);
          await work;

          final state = container.read(localUpscaleTaskProvider);
          expect(state.completed, isFalse);
          expect(state.error, LocalUpscaleError.cancelled);
          expect(container.read(upscaleFailureProvider), isNull);
          expect(
            container.read(imageWorkflowControllerProvider).isToolRunning,
            isFalse,
          );
        },
      );
    }
  });
}
