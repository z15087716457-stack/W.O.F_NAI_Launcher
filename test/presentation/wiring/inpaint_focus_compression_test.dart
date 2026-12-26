import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/core/utils/editor_compression_utils.dart';
import 'package:nai_launcher/core/utils/inpaint_focus_region.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart'
    as ui_char;
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/services/image_workflow_launcher.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_editor.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/image_editor_screen.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';

class _CapturedRequest {
  _CapturedRequest({required this.payload});

  final Map<String, dynamic> payload;

  String? get action => payload['action'] as String?;
  Map<String, dynamic> get parameters =>
      (payload['parameters'] as Map?)?.cast<String, dynamic>() ?? const {};
}

class _ForbidNetworkAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw StateError('Network forbidden in offline test: ${options.uri}');
  }

  @override
  void close({bool force = false}) {}
}

class _RejectingRecorder {
  _RejectingRecorder() {
    dio = Dio()
      ..httpClientAdapter = _ForbidNetworkAdapter()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            final payload = await _decode(options.data);
            requests.add(_CapturedRequest(payload: payload));
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response<dynamic>(
                  requestOptions: options,
                  statusCode: 500,
                  data: 'offline-test-rejection',
                ),
              ),
            );
          },
        ),
      );
  }

  late final Dio dio;
  final requests = <_CapturedRequest>[];

  void clear() => requests.clear();

  static Future<Map<String, dynamic>> _decode(Object? data) async {
    if (data is Map) return data.cast<String, dynamic>();
    if (data is FormData) {
      final reqEntry = data.files
          .where((entry) => entry.key == 'request')
          .firstOrNull;
      if (reqEntry != null) {
        final bytes = await reqEntry.value.finalize().fold<List<int>>(
          <int>[],
          (acc, chunk) => acc..addAll(chunk),
        );
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map) return decoded.cast<String, dynamic>();
      }
    }
    return const <String, dynamic>{};
  }
}

class _MemoryStorage extends LocalStorageService {
  final values = <String, Object?>{};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      (values[key] ?? defaultValue) as T?;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    values[key] = value;
  }
}

class _MemoryCharacters extends CharacterPromptRepository {
  ui_char.CharacterPromptConfig value = const ui_char.CharacterPromptConfig();

  @override
  ui_char.CharacterPromptConfig load() => value;

  @override
  Future<bool> save(ui_char.CharacterPromptConfig config) async {
    value = config;
    return true;
  }
}

class _EmptyBlocks extends PromptBlockLibraryNotifier {
  @override
  Future<PromptBlockLibraryState> build() async =>
      PromptBlockLibraryState(blocks: [], folders: []);
}

class _MemoryPlatform extends GenerationPlatform {
  @override
  Future<void> backupDraft(Map<String, dynamic> snapshot) async {}
}

class _FixedAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
    status: AuthStatus.authenticated,
    accountId: 'focus-compression-account',
  );
}

class _FixedBridge extends KritaBridgeNotifier {
  _FixedBridge() : super(persistEnabled: (_) {});
}

class _FixedSaveSettings extends ImageSaveSettingsNotifier {
  @override
  ImageSaveSettings build() => const ImageSaveSettings(autoSave: false);
}

class _FixedNotificationSettings extends NotificationSettingsNotifier {
  @override
  NotificationSettings build() =>
      const NotificationSettings(soundEnabled: false);
}

class _FixedSubscription extends SubscriptionNotifier {
  _FixedSubscription(this._initial);

  final SubscriptionState _initial;

  @override
  SubscriptionState build() => _initial;

  @override
  Future<bool> refreshBalance() async => state.isLoaded;

  @override
  void schedulePostBillingRefresh({Duration delay = Duration.zero}) {}
}

Uint8List _solidPng(int width, int height, {int a = 255}) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(100, 140, 180, a));
  return Uint8List.fromList(img.encodePng(image, level: 1));
}

Uint8List _rectMaskPng(
  int width,
  int height, {
  required int x1,
  required int y1,
  required int x2,
  required int y2,
}) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(0, 0, 0, 0));
  img.fillRect(
    image,
    x1: x1,
    y1: y1,
    x2: x2,
    y2: y2,
    color: img.ColorRgba8(255, 255, 255, 255),
  );
  return Uint8List.fromList(img.encodePng(image, level: 1));
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 4]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 42));
  }
}

Future<void> _waitForEditor(
  WidgetTester tester, {
  required int expectedWidth,
  int? expectFocusWidth,
  bool expectMaskMeasured = false,
}) async {
  for (var i = 0; i < 200; i++) {
    final pages = find.byType(ToolsEditorPage).evaluate();
    if (pages.length == 1) {
      final data = tester
          .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
          .data;
      final dynamic state = tester.state(find.bySubtype<ImageEditorScreen>());
      final focusOk =
          expectFocusWidth == null ||
          data.inpaint.focusWidth == expectFocusWidth;
      final measurementIdle =
          !expectMaskMeasured ||
          !(state.debugToolsMaskMeasurementPending as bool);
      if (data.width == expectedWidth &&
          focusOk &&
          measurementIdle &&
          find
              .byKey(const Key('tools-editor-apply-menu'))
              .evaluate()
              .isNotEmpty) {
        await _pumpFrames(tester);
        return;
      }
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  fail(
    'ToolsEditorPage did not settle: expectedWidth=$expectedWidth '
    'expectFocusWidth=$expectFocusWidth expectMaskMeasured=$expectMaskMeasured',
  );
}

Future<void> _drainFuture(WidgetTester tester, Future<void> future) async {
  var done = false;
  Object? error;
  StackTrace? stack;
  unawaited(
    future.then(
      (_) => done = true,
      onError: (Object e, StackTrace s) {
        error = e;
        stack = s;
        done = true;
      },
    ),
  );
  for (var i = 0; i < 200 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(done, isTrue, reason: 'Async operation did not complete');
  if (error != null) Error.throwWithStackTrace(error!, stack!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('InpaintFocusRegion shared geometry helpers', () {
    test('clipInterior and isInteriorEmpty match applyToBinaryMask', () {
      const empty = InpaintFocusRegion(
        x: 160,
        y: 160,
        width: 160,
        height: 160,
        context: 96,
      );
      expect(empty.clipInterior(512, 512), isNull);
      expect(empty.isInteriorEmpty(512, 512), isTrue);
      final wiped = Uint8List(512 * 512)..fillRange(0, 512 * 512, 1);
      empty.applyToBinaryMask(wiped, 512, 512);
      expect(wiped.every((v) => v == 0), isTrue);

      const offCanvas = InpaintFocusRegion(
        x: -160,
        y: 0,
        width: 256,
        height: 256,
        context: 96,
      );
      expect(offCanvas.clipInterior(512, 512), isNull);
      expect(offCanvas.isInteriorEmpty(512, 512), isTrue);
      final offMask = Uint8List(512 * 512)..fillRange(0, 512 * 512, 1);
      offCanvas.applyToBinaryMask(offMask, 512, 512);
      expect(offMask.every((v) => v == 0), isTrue);

      const valid = InpaintFocusRegion(
        x: 128,
        y: 128,
        width: 256,
        height: 256,
        context: 32,
      );
      expect(
        valid.clipInterior(512, 512),
        const Rect.fromLTRB(160, 160, 352, 352),
      );
      expect(valid.isInteriorEmpty(512, 512), isFalse);
    });

    test(
      'scaledTo returns receiver for equal dimensions and scales cleanly otherwise',
      () {
        const focus = InpaintFocusRegion(
          x: 1104,
          y: 1104,
          width: 400,
          height: 400,
          context: 64,
        );
        expect(
          identical(
            focus.scaledTo(
              fromWidth: 2048,
              fromHeight: 2048,
              toWidth: 2048,
              toHeight: 2048,
            ),
            focus,
          ),
          isTrue,
        );

        final half = focus.scaledTo(
          fromWidth: 2048,
          fromHeight: 2048,
          toWidth: 1024,
          toHeight: 1024,
        );
        expect(
          (half.x, half.y, half.width, half.height, half.context),
          (552, 552, 200, 200, 32),
        );
        expect(half.isInteriorEmpty(1024, 1024), isFalse);

        // Non-uniform compression (1408x704 -> 1344x640).
        const wideFocus = InpaintFocusRegion(
          x: 1088,
          y: 256,
          width: 256,
          height: 256,
          context: 64,
        );
        final wideScaled = wideFocus.scaledTo(
          fromWidth: 1408,
          fromHeight: 704,
          toWidth: 1344,
          toHeight: 640,
        );
        expect(wideScaled.x % 8, 0);
        expect(wideScaled.y % 8, 0);
        expect(wideScaled.width % 8, 0);
        expect(wideScaled.height % 8, 0);
        expect(wideScaled.x + wideScaled.width, lessThanOrEqualTo(1344));
        expect(wideScaled.y + wideScaled.height, lessThanOrEqualTo(640));
        expect(wideScaled.isInteriorEmpty(1344, 640), isFalse);
      },
    );
  });

  group('Compressed focus export, quote, and launcher alignment', () {
    late Directory suiteDir;
    late Box<dynamic> settingsBox;
    late Uint8List png2048;
    late Uint8List png1472x1216;
    late Uint8List mask2048;
    late Uint8List blankMask512;
    late _MemoryStorage storage;
    late _RejectingRecorder recorder;
    late ProviderContainer container;

    setUpAll(() async {
      suiteDir = await Directory.systemTemp.createTemp('inpaint_focus_comp_');
      Hive.init(p.join(suiteDir.path, 'hive'));
      await AppLogger.initialize(isTestEnvironment: true);
      settingsBox = await Hive.openBox<dynamic>(StorageKeys.settingsBox);
      png2048 = _solidPng(2048, 2048);
      png1472x1216 = _solidPng(1472, 1216);
      mask2048 = _rectMaskPng(
        2048,
        2048,
        x1: 1180,
        y1: 1180,
        x2: 1420,
        y2: 1420,
      );
      blankMask512 = _solidPng(512, 512, a: 0);
    });

    tearDownAll(() async {
      await Hive.close();
      if (await suiteDir.exists()) {
        await suiteDir.delete(recursive: true);
      }
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await settingsBox.clear();
      storage = _MemoryStorage()
        ..values[StorageKeys.protectionWarnHighAnlasCost] = true
        ..values[StorageKeys.protectionHighAnlasCostThreshold] = 100
        ..values[StorageKeys.protectionConfirmOpusExhausted] = true;
      recorder = _RejectingRecorder();
      container = ProviderContainer(
        overrides: [
          dioClientProvider.overrideWithValue(recorder.dio),
          imageGenerationDioClientProvider.overrideWithValue(recorder.dio),
          localStorageServiceProvider.overrideWithValue(storage),
          characterPromptRepositoryProvider.overrideWithValue(
            _MemoryCharacters(),
          ),
          promptBlockLibraryNotifierProvider.overrideWith(_EmptyBlocks.new),
          kritaBridgeNotifierProvider.overrideWith((_) => _FixedBridge()),
          authNotifierProvider.overrideWith(_FixedAuth.new),
          subscriptionNotifierProvider.overrideWith(
            () => _FixedSubscription(
              const SubscriptionState.loaded(
                UserSubscription(
                  tier: 3,
                  active: true,
                  trainingStepsLeft: TrainingStepsInfo(
                    fixedTrainingStepsLeft: 500,
                  ),
                  usage: OpusUsage(percent: 50),
                ),
              ),
            ),
          ),
          imageSaveSettingsNotifierProvider.overrideWith(
            _FixedSaveSettings.new,
          ),
          notificationSettingsNotifierProvider.overrideWith(
            _FixedNotificationSettings.new,
          ),
          generationPlatformProvider.overrideWithValue(_MemoryPlatform()),
        ],
      );
      container
          .read(naiApiEndpointServiceProvider)
          .setCurrent(NaiApiEndpointConfig.official);
      container.read(authNotifierProvider);
      container.listen(subscriptionNotifierProvider, (_, _) {});
      container.read(generationBackendProvider);
      await container.read(promptBlockLibraryNotifierProvider.future);
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updateModel(ImageModels.animeDiffusionV5Full);
      params.updatePromptImmediately('1girl, solo, compressed focus');
    });

    tearDown(() async {
      container.dispose();
      await settingsBox.clear();
    });

    testWidgets(
      'compressed 2048x2048 bottom-right focus scales coordinates consistently across quote, export, and launcher',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final plan = EditorCompressionPlan.resolve(
          workWidth: 2048,
          workHeight: 2048,
        );
        final targetIndex = plan.targets.indexWhere(
          (t) => t.width == 1024 && t.height == 1024,
        );
        expect(targetIndex, greaterThanOrEqualTo(0));
        final target = plan.targets[targetIndex];
        const workFocus = InpaintFocusRegion(
          x: 1104,
          y: 1104,
          width: 400,
          height: 400,
          context: 64,
        );
        final expectedScaled = workFocus.scaledTo(
          fromWidth: 2048,
          fromHeight: 2048,
          toWidth: target.width,
          toHeight: target.height,
        );

        late BuildContext hostContext;
        late WidgetRef hostRef;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: GeistTheme.dark,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    hostContext = context;
                    hostRef = ref;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        final launch = ImageWorkflowLauncher.openEditor(
          hostContext,
          hostRef,
          png2048,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(tester, expectedWidth: 2048);
        final dynamic screenState = tester.state(
          find.bySubtype<ImageEditorScreen>(),
        );
        screenState.debugEditorState.setInpaintFocusRegion(workFocus.rect);
        screenState.debugEditorState.setInpaintContextSize(64.0);
        await tester.runAsync(() async {
          await screenState.debugEditorState.layerManager.addLayerFromImage(
            mask2048,
            name: 'painted-mask',
          );
          final layers = screenState.debugEditorState.layerManager.layers;
          layers.last.inpaintMask = true;
        });
        screenState.debugSetCompressionTargetIndex(targetIndex);
        await _waitForEditor(
          tester,
          expectedWidth: 2048,
          expectFocusWidth: 400,
          expectMaskMeasured: true,
        );

        final editorData = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(editorData.inpaint.focusInteriorEmpty, isFalse);
        expect(editorData.inpaint.hasEffectiveMask, isTrue);
        final sub = container.read(subscriptionNotifierProvider).subscription;
        final expectedCost = generationRequestCost(
          container
              .read(generationParamsNotifierProvider)
              .copyWith(
                sourceImage: null,
                maskImage: null,
                width: target.width,
                height: target.height,
                action: ImageGenerationAction.infill,
                inpaintFocusRegion: expectedScaled,
              ),
          const ImageWorkflowState(mode: ImageWorkflowMode.inpaint),
          sub,
          1,
        );
        expect(editorData.applyCost, expectedCost);

        // Apply & Generate must succeed (not falsely rejected as empty interior).
        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('tools-apply-generate')));
        await _drainFuture(tester, launch);

        expect(recorder.requests, hasLength(1));
        expect(recorder.requests.single.action, 'infill');
        expect(recorder.requests.single.parameters['mask'], isNotNull);

        final saved = container.read(generationParamsNotifierProvider);
        expect(saved.width, target.width);
        expect(saved.height, target.height);
        expect(saved.inpaintFocusRegion?.x, expectedScaled.x);
        expect(saved.inpaintFocusRegion?.y, expectedScaled.y);
        expect(saved.inpaintFocusRegion?.width, expectedScaled.width);
        expect(saved.inpaintFocusRegion?.height, expectedScaled.height);
        expect(saved.inpaintFocusRegion?.context, expectedScaled.context);
        final exportedMask = img.decodePng(saved.maskImage!)!;
        expect(
          (exportedMask.width, exportedMask.height),
          (target.width, target.height),
        );
        expect(exportedMask.getPixel(650, 650).r.toInt(), 255);
        expect(exportedMask.getPixel(100, 100).r.toInt(), 0);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'normal uncompressed 1472x1216 focus keeps exact coordinates and quote',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const focus = InpaintFocusRegion(
          x: 128,
          y: 64,
          width: 1216,
          height: 1088,
          context: 64,
        );
        late BuildContext hostContext;
        late WidgetRef hostRef;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: GeistTheme.dark,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    hostContext = context;
                    hostRef = ref;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        final launch = ImageWorkflowLauncher.openEditor(
          hostContext,
          hostRef,
          png1472x1216,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(tester, expectedWidth: 1472);
        final dynamic screenState = tester.state(
          find.bySubtype<ImageEditorScreen>(),
        );
        screenState.debugEditorState.setInpaintFocusRegion(focus.rect);
        screenState.debugEditorState.setInpaintContextSize(64.0);
        await _waitForEditor(
          tester,
          expectedWidth: 1472,
          expectFocusWidth: 1216,
        );

        final data = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(data.applyCost, 39);
        expect(data.inpaint.focusInteriorEmpty, isFalse);

        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('tools-apply-generate')));
        await _drainFuture(tester, launch);

        final saved = container.read(generationParamsNotifierProvider);
        expect(saved.inpaintFocusRegion?.rect, focus.rect);
        expect(saved.inpaintFocusRegion?.context, focus.context);
        expect(recorder.requests, hasLength(1));
        expect(recorder.requests.single.action, 'infill');

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'compressed focus rounded to empty interior is blocked consistently in editor',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final plan = EditorCompressionPlan.resolve(
          workWidth: 2048,
          workHeight: 2048,
        );
        final targetIndex = plan.targets.indexWhere(
          (t) => t.width == 1024 && t.height == 1024,
        );
        // Valid 8x8 interior on 2048x2048, but snaps to 96x96 with context 48 (empty) on 1024x1024.
        const boundaryFocus = InpaintFocusRegion(
          x: 1112,
          y: 1112,
          width: 200,
          height: 200,
          context: 96,
        );
        expect(boundaryFocus.isInteriorEmpty(2048, 2048), isFalse);
        final scaled = boundaryFocus.scaledTo(
          fromWidth: 2048,
          fromHeight: 2048,
          toWidth: 1024,
          toHeight: 1024,
        );
        expect(scaled.isInteriorEmpty(1024, 1024), isTrue);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: GeistTheme.dark,
              home: Scaffold(
                body: ToolsEditorWiring(
                  initialImage: png2048,
                  mode: ImageEditorMode.inpaint,
                  existingFocusRegion: boundaryFocus,
                ),
              ),
            ),
          ),
        );
        await _waitForEditor(
          tester,
          expectedWidth: 2048,
          expectFocusWidth: 200,
        );
        final dynamic screenState = tester.state(
          find.bySubtype<ImageEditorScreen>(),
        );
        screenState.debugSetCompressionTargetIndex(targetIndex);
        await _pumpFrames(tester);

        final data = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(data.inpaint.focusInteriorEmpty, isTrue);
        expect(data.inpaint.hasEffectiveMask, isFalse);
        expect(data.applyCost, isNull);

        await tester.tap(find.byKey(const Key('tools-editor-apply-main')));
        await _pumpFrames(tester, 4);
        expect(
          find.byKey(const Key('tools-invalid-focus-dialog')),
          findsOneWidget,
        );
        expect(find.byType(ToolsEditorPage), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await _pumpFrames(tester);
      },
    );

    testWidgets(
      'blank existingMask never flashes cost 0 while mask measurement is pending',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: GeistTheme.dark,
              home: Scaffold(
                body: ToolsEditorWiring(
                  initialImage: _solidPng(512, 512),
                  existingMask: blankMask512,
                  mode: ImageEditorMode.inpaint,
                ),
              ),
            ),
          ),
        );

        var sawEditor = false;
        var measurementFinished = false;
        for (var i = 0; i < 120; i++) {
          if (find.byType(ToolsEditorPage).evaluate().length == 1) {
            sawEditor = true;
            final data = tester
                .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
                .data;
            // Neither pending measurement nor finished empty measurement may quote 0.
            expect(data.applyCost, isNot(0));
            final dynamic state = tester.state(
              find.bySubtype<ImageEditorScreen>(),
            );
            if (!(state.debugToolsMaskMeasurementPending as bool)) {
              expect(data.inpaint.hasEffectiveMask, isFalse);
              expect(data.applyCost, isNull);
              measurementFinished = true;
              break;
            }
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(sawEditor, isTrue);
        expect(measurementFinished, isTrue);

        await tester.pumpWidget(const SizedBox());
        await _pumpFrames(tester);
      },
    );
  });
}
