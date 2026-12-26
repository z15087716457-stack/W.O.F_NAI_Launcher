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
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/core/utils/inpaint_focus_region.dart';
import 'package:nai_launcher/core/utils/inpaint_mask_utils.dart';
import 'package:nai_launcher/core/utils/inpaint_outpaint_utils.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart'
    as ui_char;
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/services/image_workflow_launcher.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_contract.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_editor.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/layer_painter.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/image_editor_screen.dart';
import 'package:nai_launcher/presentation/wiring/generation_backend.dart';

class _CapturedRequest {
  _CapturedRequest({required this.payload, required this.multipartKeys});

  final Map<String, dynamic> payload;
  final List<String> multipartKeys;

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
            final parsed = await _decode(options.data);
            requests.add(
              _CapturedRequest(
                payload: parsed.payload,
                multipartKeys: parsed.keys,
              ),
            );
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

  static Future<({Map<String, dynamic> payload, List<String> keys})> _decode(
    Object? data,
  ) async {
    if (data is Map) {
      return (payload: data.cast<String, dynamic>(), keys: const <String>[]);
    }
    if (data is FormData) {
      final keys = [for (final entry in data.files) entry.key];
      final reqEntry = data.files
          .where((entry) => entry.key == 'request')
          .firstOrNull;
      if (reqEntry != null) {
        final bytes = await reqEntry.value.finalize().fold<List<int>>(
          <int>[],
          (acc, chunk) => acc..addAll(chunk),
        );
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map) {
          return (payload: decoded.cast<String, dynamic>(), keys: keys);
        }
      }
      return (payload: const <String, dynamic>{}, keys: keys);
    }
    return (payload: const <String, dynamic>{}, keys: const <String>[]);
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
    accountId: 'focus-billing-account',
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
  return Uint8List.fromList(img.encodePng(image));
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
  return Uint8List.fromList(img.encodePng(image));
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 4]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 42));
  }
}

Future<void> _waitForEditor(
  WidgetTester tester, {
  required int expectedWidth,
  bool expectMaskMeasured = false,
  bool expectPaintedMask = false,
  int? expectFocusWidth,
}) async {
  for (var i = 0; i < 200; i++) {
    final pages = find.byType(ToolsEditorPage).evaluate();
    if (pages.length == 1) {
      final data = tester
          .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
          .data;
      final dynamic state = tester.state(find.bySubtype<ImageEditorScreen>());
      final measurementIdle =
          !expectMaskMeasured ||
          !(state.debugToolsMaskMeasurementPending as bool);
      final focusOk =
          expectFocusWidth == null ||
          data.inpaint.focusWidth == expectFocusWidth;
      if (data.width == expectedWidth &&
          focusOk &&
          (!expectPaintedMask || data.inpaint.coverage > 0) &&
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
  final visible = tester
      .widgetList<ToolsEditorPage>(find.byType(ToolsEditorPage))
      .map(
        (page) => (
          page.data.width,
          page.data.height,
          page.data.inpaint.focusWidth,
          page.data.inpaint.coverage,
        ),
      );
  fail(
    'ToolsEditorPage did not settle: actual=$visible menus=${find.byKey(const Key("tools-editor-apply-menu")).evaluate().length}  expectedWidth=$expectedWidth '
    'expectMaskMeasured=$expectMaskMeasured expectFocusWidth=$expectFocusWidth',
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

  group('clipInpaintFocusInterior geometry matches applyToBinaryMask', () {
    test('returns null for empty, exact-zero, and off-canvas interiors', () {
      expect(
        clipInpaintFocusInterior(
          const Rect.fromLTWH(160, 160, 160, 160).deflate(96),
          const Size(512, 512),
        ),
        isNull,
      );
      expect(
        clipInpaintFocusInterior(
          const Rect.fromLTWH(160, 160, 192, 192).deflate(96),
          const Size(512, 512),
        ),
        isNull,
      );
      expect(
        clipInpaintFocusInterior(
          const Rect.fromLTWH(-160, 0, 256, 256).deflate(96),
          const Size(512, 512),
        ),
        isNull,
      );
    });

    test(
      'returns exact clipped interior for valid and partially outside boxes',
      () {
        expect(
          clipInpaintFocusInterior(
            const Rect.fromLTWH(128, 128, 256, 256).deflate(32),
            const Size(512, 512),
          ),
          const Rect.fromLTRB(160, 160, 352, 352),
        );
        expect(
          clipInpaintFocusInterior(
            const Rect.fromLTWH(160, 160, 200, 200).deflate(96),
            const Size(512, 512),
          ),
          const Rect.fromLTRB(256, 256, 264, 264),
        );
        expect(
          clipInpaintFocusInterior(
            const Rect.fromLTWH(-64, 0, 256, 256).deflate(96),
            const Size(512, 512),
          ),
          const Rect.fromLTRB(32, 96, 96, 160),
        );
      },
    );
  });

  group('ToolsEditorPage B01 UI contract', () {
    Widget buildPage(ToolsEditorData data, VoidCallback onClearFocus) =>
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: GeistTheme.dark,
          home: Scaffold(
            body: ToolsEditorPage(
              data: data,
              actions: ToolsEditorActions(
                onBack: () {},
                onApply: () {},
                onApplyAndGenerate: () {},
                onZoomIn: () {},
                onZoomOut: () {},
                onZoomFit: () {},
                onUndo: () {},
                onRedo: () {},
                onDownload: () {},
                onTool: (_) {},
                onOptions: (_) {},
                onColor: (_, {required secondary}) {},
                onSwapColors: () {},
                onMoreColors: (_) {},
                onMaskLook: (_) {},
                onAddLayer: () {},
                onAdd3dLayer: () {},
                onSelectLayer: (_) {},
                onLayerVisible: (_, _) {},
                onLayerAction: (_, _) {},
                onAdjust: (_) {},
                onAdjustReset: () {},
                onAdjustApply: () {},
                onResizeCanvas: () {},
                onClearMask: () {},
                onExpanding: (_) {},
                onExpand: (_) {},
                onFocusContext: (_) {},
                onClearFocus: onClearFocus,
                onInpaintStrength: (_) {},
              ),
            ),
          ),
        );

    testWidgets(
      'empty focus interior shows repair UI and live menu reflects blocked state',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var clearCalls = 0;
        const validData = ToolsEditorData(
          mode: ToolsEditorMode.inpaint,
          width: 512,
          height: 512,
          tool: ToolsTool.focus,
          applyCost: 39,
          inpaint: ToolsInpaintInfo(
            focusWidth: 256,
            focusHeight: 256,
            focusContext: 32,
          ),
        );
        const blockedData = ToolsEditorData(
          mode: ToolsEditorMode.inpaint,
          width: 512,
          height: 512,
          tool: ToolsTool.focus,
          inpaint: ToolsInpaintInfo(
            focusWidth: 160,
            focusHeight: 160,
            focusContext: 96,
            focusInteriorEmpty: true,
            hasEffectiveMask: false,
          ),
        );

        await tester.pumpWidget(buildPage(validData, () => clearCalls++));
        await _pumpFrames(tester);
        expect(
          find.byKey(const Key('tools-inpaint-focus-warning')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('tools-focus-empty-warning')),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        expect(
          find.descendant(
            of: find.byKey(const Key('tools-apply-menu')),
            matching: find.text('39'),
          ),
          findsOneWidget,
        );

        // Live update while popover stays open.
        await tester.pumpWidget(buildPage(blockedData, () => clearCalls++));
        await _pumpFrames(tester);
        expect(
          find.byKey(const Key('tools-inpaint-focus-warning')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('tools-focus-empty-warning')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('tools-apply-menu')),
            matching: find.text('39'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('tools-apply-menu')),
            matching: find.text('0'),
          ),
          findsNothing,
        );

        // The first outside tap dismisses the open menu.
        await tester.tapAt(const Offset(60, 84));
        await _pumpFrames(tester);
        expect(find.byKey(const Key('tools-apply-menu')), findsNothing);
        await tester.tap(find.byKey(const Key('tools-inpaint-clear-focus')));
        await _pumpFrames(tester);
        expect(clearCalls, 1);
      },
    );
  });

  group('B01/B04 full production wiring (#60/#64/#65)', () {
    late Directory suiteDir;
    late Box<dynamic> settingsBox;
    late Uint8List png832x1216;
    late Uint8List png1472x1216;
    late Uint8List png1024;
    late Uint8List png512;
    late Uint8List png64;
    late Uint8List blankMask64;
    late Uint8List blankMask512;
    late Uint8List paintedMask832x1216;
    late Uint8List paintedMask512;

    late _MemoryStorage storage;
    late _RejectingRecorder recorder;
    late ProviderContainer container;

    setUpAll(() async {
      suiteDir = await Directory.systemTemp.createTemp('inpaint_b01_b04_');
      Hive.init(p.join(suiteDir.path, 'hive'));
      await AppLogger.initialize(isTestEnvironment: true);
      settingsBox = await Hive.openBox<dynamic>(StorageKeys.settingsBox);
      png832x1216 = _solidPng(832, 1216);
      png1472x1216 = _solidPng(1472, 1216);
      png1024 = _solidPng(1024, 1024);
      png512 = _solidPng(512, 512);
      png64 = _solidPng(64, 64);
      blankMask64 = _solidPng(64, 64, a: 0);
      blankMask512 = _solidPng(512, 512, a: 0);
      paintedMask832x1216 = _rectMaskPng(
        832,
        1216,
        x1: 200,
        y1: 200,
        x2: 600,
        y2: 800,
      );
      paintedMask512 = _rectMaskPng(
        512,
        512,
        x1: 200,
        y1: 200,
        x2: 280,
        y2: 280,
      );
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
        ..values[StorageKeys.protectionHighAnlasCostThreshold] = 50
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
      params.updatePromptImmediately('1girl, solo, moonlight');
    });

    tearDown(() async {
      container.dispose();
      await settingsBox.clear();
    });

    testWidgets(
      '#64: empty mask with PR blocks Apply & Generate without img2img fallback; painted control submits infill',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final paramsNotifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.addPreciseReference(
          png64,
          type: PreciseRefType.character,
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

        // Defect path: open real inpaint editor with NO mask and 1 PR.
        final emptyRun = ImageWorkflowLauncher.openEditor(
          hostContext,
          hostRef,
          png832x1216,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(
          tester,
          expectedWidth: 832,
          expectMaskMeasured: true,
        );
        final emptyData = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(emptyData.inpaint.hasEffectiveMask, isFalse);
        expect(emptyData.inpaint.canApplyAndGenerate, isFalse);
        expect(emptyData.applyCost, isNull);

        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('tools-apply-generate')));
        await _pumpFrames(tester, 6);

        // Editor remains open, no request sent, draft not mutated to img2img.
        expect(find.byType(ToolsEditorPage), findsOneWidget);
        expect(recorder.requests, isEmpty);
        expect(
          container.read(generationParamsNotifierProvider).action,
          ImageGenerationAction.generate,
        );

        // Close editor via Back and finish the launcher future.
        await tester.tap(find.byKey(const Key('tools-editor-back')));
        await _drainFuture(tester, emptyRun);
        await tester.pumpAndSettle();
        expect(find.byType(ToolsEditorPage), findsNothing);

        // Control path: painted mask stays infill with PR suppressed and cost 0.
        container
            .read(imageWorkflowControllerProvider.notifier)
            .replaceSourceImage(png832x1216);
        paramsNotifier.setMaskImage(paintedMask832x1216);
        final validRun = ImageWorkflowLauncher.openEditor(
          hostContext,
          hostRef,
          png832x1216,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(
          tester,
          expectedWidth: 832,
          expectMaskMeasured: true,
          expectPaintedMask: true,
        );
        final validData = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(validData.inpaint.hasEffectiveMask, isTrue);
        expect(validData.applyCost, 0);
        // Let the warning from the previous empty mask dismiss before tapping
        // the top-right menu again.
        await tester.pump(const Duration(seconds: 5));
        await _pumpFrames(tester, 12);

        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('tools-apply-generate')));
        await _drainFuture(tester, validRun);

        expect(recorder.requests, hasLength(1));
        final wire = recorder.requests.single;
        expect(wire.action, 'infill');
        expect(wire.parameters['mask'], isNotNull);
        expect(wire.parameters['director_reference_images'], isNull);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      '#64 launcher guard: direct empty mask result with generateAfterApply does not mutate draft or submit',
      (tester) async {
        final navKey = GlobalKey<NavigatorState>();
        late BuildContext hostContext;
        late WidgetRef hostRef;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorKey: navKey,
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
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
        final paramsNotifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        paramsNotifier.addPreciseReference(
          png64,
          type: PreciseRefType.character,
        );

        final launch = ImageWorkflowLauncher.openEditor(
          hostContext,
          hostRef,
          png832x1216,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(tester, expectedWidth: 832);
        navKey.currentState!.pop(
          ImageEditorResult(
            generateAfterApply: true,
            maskImage: blankMask64,
            hasMaskChanges: true,
            inpaintStrength: 1,
          ),
        );
        await _drainFuture(tester, launch);

        expect(recorder.requests, isEmpty);
        expect(
          container.read(generationParamsNotifierProvider).action,
          ImageGenerationAction.generate,
        );
        expect(
          container.read(generationParamsNotifierProvider).maskImage,
          isNull,
        );

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      '#60: small focus wiping painted mask blocks Apply & Apply-and-Generate, preserves mask, and recovers after Clear Focus',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const smallFocus = InpaintFocusRegion(
          x: 160,
          y: 160,
          width: 160,
          height: 160,
          context: 96,
        );
        container
            .read(imageWorkflowControllerProvider.notifier)
            .replaceSourceImage(png512);
        container
            .read(generationParamsNotifierProvider.notifier)
            .setMaskImage(paintedMask512, focusRegion: smallFocus);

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

        final run = ImageWorkflowLauncher.openEditor(
          hostContext,
          hostRef,
          png512,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(
          tester,
          expectedWidth: 512,
          expectMaskMeasured: true,
          expectFocusWidth: 160,
        );

        final blocked = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(blocked.inpaint.focusInteriorEmpty, isTrue);
        expect(blocked.inpaint.hasEffectiveMask, isFalse);
        expect(blocked.applyCost, isNull);
        expect(
          find.byKey(const Key('tools-inpaint-focus-warning')),
          findsOneWidget,
        );

        // Apply Mask is blocked and preserves painted mask + focus.
        await tester.tap(find.byKey(const Key('tools-editor-apply-main')));
        await _pumpFrames(tester, 6);
        expect(
          find.byKey(const Key('tools-invalid-focus-dialog')),
          findsOneWidget,
        );
        expect(find.byType(ToolsEditorPage), findsOneWidget);
        expect(recorder.requests, isEmpty);

        // Keep Editing keeps mask + focus and switches to focus tool.
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('tools-invalid-focus-dialog')),
            matching: find.text(
              AppLocalizations.of(hostContext)!.tools_keepEditing,
            ),
          ),
        );
        await _pumpFrames(tester, 4);
        final dynamic screenState = tester.state(
          find.bySubtype<ImageEditorScreen>(),
        );
        expect(screenState.debugHasMaskContent, isTrue);
        expect(screenState.debugCurrentToolId, 'inpaint_focus');
        expect(
          find.byKey(const Key('tools-focus-empty-warning')),
          findsOneWidget,
        );

        // Apply & Generate is also blocked; Clear Focus inside dialog repairs it.
        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('tools-apply-generate')));
        await _pumpFrames(tester, 6);
        expect(
          find.byKey(const Key('tools-invalid-focus-dialog')),
          findsOneWidget,
        );
        expect(recorder.requests, isEmpty);

        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('tools-invalid-focus-dialog')),
            matching: find.text(
              AppLocalizations.of(hostContext)!.tools_clearFocus,
            ),
          ),
        );
        await _waitForEditor(
          tester,
          expectedWidth: 512,
          expectMaskMeasured: true,
        );
        final repaired = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(repaired.inpaint.focusInteriorEmpty, isFalse);
        expect(repaired.inpaint.hasEffectiveMask, isTrue);
        expect(repaired.applyCost, isNotNull);

        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('tools-apply-generate')));
        await _drainFuture(tester, run);

        expect(recorder.requests, hasLength(1));
        expect(recorder.requests.single.action, 'infill');
        expect(recorder.requests.single.parameters['mask'], isNotNull);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      '#60 launcher guard: direct empty focus interior result does not overwrite draft',
      (tester) async {
        final navKey = GlobalKey<NavigatorState>();
        late BuildContext hostContext;
        late WidgetRef hostRef;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorKey: navKey,
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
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
          png512,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(tester, expectedWidth: 512);
        navKey.currentState!.pop(
          ImageEditorResult(
            generateAfterApply: false,
            maskImage: blankMask512,
            hasMaskChanges: true,
            inpaintSourceWidth: 512,
            inpaintSourceHeight: 512,
            inpaintFocusRegion: const InpaintFocusRegion(
              x: 160,
              y: 160,
              width: 160,
              height: 160,
              context: 96,
            ),
          ),
        );
        await _drainFuture(tester, launch);

        expect(recorder.requests, isEmpty);
        expect(
          container.read(generationParamsNotifierProvider).action,
          ImageGenerationAction.generate,
        );
        expect(
          container.read(generationParamsNotifierProvider).inpaintFocusRegion,
          isNull,
        );

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      '#60 control: valid focus interior without painted strokes still applies infill',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const validFocus = InpaintFocusRegion(
          x: 128,
          y: 128,
          width: 256,
          height: 256,
          context: 32,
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

        final run = ImageWorkflowLauncher.openEditor(
          hostContext,
          hostRef,
          png512,
          mode: ImageEditorMode.inpaint,
        );
        await _waitForEditor(tester, expectedWidth: 512);
        final dynamic screenState = tester.state(
          find.bySubtype<ImageEditorScreen>(),
        );
        screenState.debugEditorState.setInpaintFocusRegion(validFocus.rect);
        screenState.debugEditorState.setInpaintContextSize(32.0);
        await _waitForEditor(tester, expectedWidth: 512, expectFocusWidth: 256);

        final data = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(data.inpaint.focusInteriorEmpty, isFalse);
        expect(data.inpaint.hasEffectiveMask, isTrue);
        expect(data.applyCost, isNotNull);

        await tester.tap(find.byKey(const Key('tools-editor-apply-menu')));
        await _pumpFrames(tester);
        await tester.tap(find.byKey(const Key('tools-apply-generate')));
        await _drainFuture(tester, run);

        expect(recorder.requests, hasLength(1));
        expect(recorder.requests.single.action, 'infill');
        expect(recorder.requests.single.parameters['mask'], isNotNull);

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      '#65: focused inpaint menu quotes current editor canvas instead of stale sidebar source',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const largeFocus = InpaintFocusRegion(
          x: 128,
          y: 64,
          width: 1216,
          height: 1088,
          context: 64,
        );
        const sideFocus = InpaintFocusRegion(
          x: 896,
          y: 64,
          width: 512,
          height: 1024,
          context: 64,
        );

        Future<int?> mountCost(InpaintFocusRegion focus) async {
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
                    initialImage: png1472x1216,
                    mode: ImageEditorMode.inpaint,
                    existingFocusRegion: focus,
                  ),
                ),
              ),
            ),
          );
          await _waitForEditor(
            tester,
            expectedWidth: 1472,
            expectFocusWidth: focus.width,
          );
          final cost = tester
              .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
              .data
              .applyCost;
          await tester.pumpWidget(const SizedBox());
          await _pumpFrames(tester);
          return cost;
        }

        final paramsNotifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        // Stale sidebar source + enhance flags must not poison the editor quote.
        paramsNotifier.setSourceImage(png832x1216);
        paramsNotifier.updateEnhanceWorkflow(true);
        paramsNotifier.updateUpscaledEnhance(true);
        final staleLargeQuote = await mountCost(largeFocus);
        final staleSideQuote = await mountCost(sideFocus);

        paramsNotifier.setSourceImage(null);
        paramsNotifier.updateEnhanceWorkflow(false);
        paramsNotifier.updateUpscaledEnhance(false);
        final cleanLargeQuote = await mountCost(largeFocus);
        final cleanSideQuote = await mountCost(sideFocus);

        // Compare against real post-apply confirmation cost.
        final wf = container.read(imageWorkflowControllerProvider.notifier);
        final painted1472 = _rectMaskPng(
          1472,
          1216,
          x1: 200,
          y1: 200,
          x2: 1200,
          y2: 1000,
        );
        wf.applyInpaintEditorResult(
          sourceImage: png1472x1216,
          sourceWidth: 1472,
          sourceHeight: 1216,
          maskImage: painted1472,
          focusRegion: largeFocus,
          sourceIsOutpaint: false,
        );
        int? confirmedLargeCost;
        await _drainFuture(
          tester,
          container
              .read(generationBackendProvider)
              .generate(
                confirm: (cost) async {
                  confirmedLargeCost = cost;
                  return true;
                },
              ),
        );

        recorder.clear();
        wf.applyInpaintEditorResult(
          sourceImage: png1472x1216,
          sourceWidth: 1472,
          sourceHeight: 1216,
          maskImage: painted1472,
          focusRegion: sideFocus,
          sourceIsOutpaint: false,
        );
        int? confirmedSideCost;
        await _drainFuture(
          tester,
          container
              .read(generationBackendProvider)
              .generate(
                confirm: (cost) async {
                  confirmedSideCost = cost;
                  return true;
                },
              ),
        );

        expect(confirmedLargeCost, 39);
        expect(staleLargeQuote, confirmedLargeCost);
        expect(cleanLargeQuote, confirmedLargeCost);
        expect(confirmedSideCost, 0);
        expect(staleSideQuote, confirmedSideCost);
        expect(cleanSideQuote, confirmedSideCost);
      },
    );

    testWidgets(
      'outpaint control stays valid with stale sidebar source and exports masked expansion strip',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        container
            .read(generationParamsNotifierProvider.notifier)
            .setSourceImage(png832x1216);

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
                  initialImage: png1024,
                  mode: ImageEditorMode.inpaint,
                ),
              ),
            ),
          ),
        );
        await _waitForEditor(tester, expectedWidth: 1024);
        final dynamic screenState = tester.state(
          find.bySubtype<ImageEditorScreen>(),
        );
        await _drainFuture(
          tester,
          screenState.debugApplyOutpaintFrameDelta(
                const OutpaintFrameDelta(right: 512),
              )
              as Future<void>,
        );
        await _waitForEditor(tester, expectedWidth: 1024);

        final data = tester
            .widget<ToolsEditorPage>(find.byType(ToolsEditorPage))
            .data;
        expect(data.outWidth, 1536);
        expect(data.outHeight, 1024);
        expect(data.inpaint.focusInteriorEmpty, isFalse);
        expect(data.inpaint.hasEffectiveMask, isTrue);
        expect(data.applyCost, isNotNull);

        late Uint8List maskBytes;
        await _drainFuture(
          tester,
          (screenState.debugExportMask() as Future<Uint8List>).then<void>(
            (value) => maskBytes = value,
          ),
        );
        expect(InpaintMaskUtils.hasMaskedPixels(maskBytes), isTrue);

        await tester.pumpWidget(const SizedBox());
        await _pumpFrames(tester);
      },
    );
  });
}
