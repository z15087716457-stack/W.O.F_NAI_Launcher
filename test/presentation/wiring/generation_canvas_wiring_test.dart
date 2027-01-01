import '../../helpers/empty_tag_expansion.dart';
import '../../helpers/grouped_canvas_batches.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as pixels;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/shortcuts/default_shortcuts.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/presentation/providers/work_library_provider.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_popover.dart';

import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/data/services/canvas_pin_repository.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/canvas_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/canvas_channel_provider.dart';
import 'package:nai_launcher/presentation/providers/canvas_channel_feed_provider.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_geometry.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_layer.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_settings.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_shader_worlds.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_action_providers.dart';
import 'package:nai_launcher/presentation/providers/generation/preview_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/providers/simple_output_viewer_provider.dart';
import 'package:nai_launcher/presentation/providers/simple_viewer_group_batches_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/canvas_feed_layout.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/canvas_tile_toolbar.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/canvas_world_viewport.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/generation_canvas_controller.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/generation_canvas_view.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_canvas.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_page.dart';
import 'package:nai_launcher/presentation/wiring/generation_canvas_wiring.dart';
import 'package:nai_launcher/presentation/wiring/generation_data_wiring.dart';
import 'package:nai_launcher/presentation/wiring/generation_history_actions.dart';
import 'package:nai_launcher/presentation/wiring/generation_wiring.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/widgets/shortcuts/shortcut_aware_widget.dart';
import '../../helpers/studio_capture_fonts.dart';
import '../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings, EmptyBlocks, OfflineAuth;
import 'generation_data_wiring_test.dart'
    show DataGeneration, DataSubscription, DataShortcuts, DataRecents;
import '../../helpers/generation_drop_platform.dart';
import '../../helpers/uiux_frontend_capture.dart';

class _CountingTipDeck extends TipDeck {
  _CountingTipDeck() : super(seed: 23);
  int generatingDraws = 0;
  @override
  Tip draw(TipSurface surface, {DateTime? now}) {
    if (surface == TipSurface.generating) generatingDraws++;
    return super.draw(surface, now: now);
  }
}

void main() {
  prepareGenerationDropTestPlatform();
  late Directory directory;
  late ProviderContainer container;
  late MemoryDraftSettings storage;
  late _CountingTipDeck deck;
  final events = <String>[];
  final bytes = Uint8List.fromList(
    pixels.encodePng(
      pixels.Image(width: 64, height: 96)
        ..clear(pixels.ColorRgb8(40, 100, 190)),
    ),
  );
  GeneratedImage image(int run, [int index = 0]) => GeneratedImage(
    id: '$run-$index',
    bytes: bytes,
    width: 512,
    height: 768,
    generationRunId: run,
    batchIndex: index,
  );
  void publish(ImageGenerationState value) =>
      (container.read(imageGenerationNotifierProvider.notifier)
              as DataGeneration)
          .publish(value);
  CanvasCamera camera() => container.read(generationCanvasCameraProvider);
  ImageGenerationState loading(int run, {int count = 1}) =>
      ImageGenerationState(
        status: GenerationStatus.generating,
        generationRunId: run,
        totalImages: count,
        currentImage: 1,
        batchWidth: 512,
        batchHeight: 768,
      );
  final boundary = GlobalKey();
  Finder canvasBackdrop() => find.descendant(
    of: find.byType(GenCanvas),
    matching: find.byType(ChannelBackdrop),
  );

  ChannelViewData panelBackdrop(WidgetTester tester) => tester
      .widget<ChannelBackdrop>(
        find.byKey(const ValueKey('gen-panel-backdrop-stage')),
      )
      .data;

  void expectPanelBackdropAligned(WidgetTester tester) {
    final centerWidget = tester.widget<ChannelBackdrop>(canvasBackdrop());
    final center = centerWidget.data;
    final viewport = tester.getRect(find.byKey(const Key('gen-canvas')));
    final page = tester.getRect(find.byType(GenerationPage));
    final stageFinder = find.byKey(const ValueKey('gen-panel-backdrop-stage'));
    expect(stageFinder, findsOneWidget);
    final stageWidget = tester.widget<ChannelBackdrop>(stageFinder);
    final stage = stageWidget.data;
    expect(centerWidget.pass, ChannelPaintPass.annotations);
    expect(stageWidget.pass, ChannelPaintPass.scene);
    expect(stage.camera.offset, center.camera.offset + viewport.topLeft);
    expect(tester.getSize(stageFinder), page.size);
    expect(stage.camera.scale, center.camera.scale);
    expect(stage.welcome, center.welcome);
    expect(stage.settings.fixed, center.settings.fixed);
    expect(stage.settings.seed, center.settings.seed);
    expect(stage.settings.motion, center.settings.motion);
    expect(stage.settings.ruler, isFalse);
    expect(
      find.ancestor(of: stageFinder, matching: find.byType(ImageFiltered)),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('gen-panel-veil-left')),
      viewport.left > page.left ? findsOneWidget : findsNothing,
    );
    expect(
      find.byKey(const ValueKey('gen-panel-veil-right')),
      viewport.right < page.right ? findsOneWidget : findsNothing,
    );
  }

  setUpAll(loadStudioCaptureFonts);
  setUp(() async {
    events.clear();
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('canvas-wiring-');
    Hive.init(directory.path);
    await Hive.openBox(StorageKeys.settingsBox);
    storage = MemoryDraftSettings();
    deck = _CountingTipDeck();
    storage.values[StorageKeys.canvasReducedMotion] = true;
    container = ProviderContainer(
      overrides: [
        workLibraryProvider.overrideWith((ref) {
          final library = WorkLibraryService(
            Directory('${directory.path}/library'),
          );
          ref.onDispose(library.close);
          return library;
        }),
        emptyTagExpansionOverride,
        groupedCanvasBatchesOverride,
        tipDeckProvider.overrideWithValue(deck),
        tipEpochProvider.overrideWith((ref) => Stream.value(0)),
        localStorageServiceProvider.overrideWithValue(storage),
        canvasChannelSeedProvider.overrideWithValue(7),
        characterPromptRepositoryProvider.overrideWithValue(MemoryCharacters()),
        promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
        authNotifierProvider.overrideWith(OfflineAuth.new),
        imageGenerationNotifierProvider.overrideWith(DataGeneration.new),
        subscriptionNotifierProvider.overrideWith(DataSubscription.new),
        shortcutConfigNotifierProvider.overrideWith(DataShortcuts.new),
        referencePanelNotifierProvider.overrideWith(DataRecents.new),
        localUpscaleModelsProvider.overrideWith((ref) async => []),
        generationFavoriteImagesProvider.overrideWith((ref) async => {}),
      ],
    );
    container.read(canvasPinnedNotifierProvider.notifier).debugRepository =
        CanvasPinRepository(storage: storage, directory: directory);
    await container.read(promptBlockLibraryNotifierProvider.future);
  });
  tearDown(() async {
    container.dispose();
    await Hive.close();
    await directory.delete(recursive: true);
  });
  // The image codec runs outside the fake clock. Let the mounted backdrop
  // finish its own load before changing scenes or ending the widget test.
  Future<void> waitForAtlas(WidgetTester tester, ChannelTheme theme) async {
    if (ChannelShaderWorldSpec.of(theme)?.atlas == null) return;
    final engine = ChannelShaderEngine.instance;
    final wait = Stopwatch()..start();
    while (!engine.isReady(theme) &&
        wait.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 16)),
      );
      await tester.pump();
    }
    expect(engine.isReady(theme), isTrue, reason: '$theme should be ready');
    await tester.pumpAndSettle();
  }

  Future<void> waitForMountedAtlas(WidgetTester tester) async {
    final backdrops = tester
        .widgetList<ChannelBackdrop>(find.byType(ChannelBackdrop))
        .toList();
    for (final backdrop in backdrops) {
      if (backdrop.pass == ChannelPaintPass.annotations) continue;
      final env = ChannelEnv.of(backdrop.data.settings);
      if (!env.off) await waitForAtlas(tester, env.activeTheme);
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    bool fullPage = false,
    bool shortcutHost = false,
    String language = 'zh',
    bool dark = false,
    bool highContrast = false,
    GenTileBuilder? customTileBuilder,
  }) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: language == 'zh_TW'
                ? const Locale('zh', 'TW')
                : Locale(language),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: dark ? GeistTheme.dark : GeistTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: true, highContrast: highContrast),
              child: child!,
            ),
            home: Scaffold(
              body: fullPage
                  ? const GenerationWiring()
                  : GenerationWiring(
                      builder:
                          ({required data, required actions, required slots}) =>
                              GenHost(
                                data: data,
                                actions: GenActions.logging(
                                  events.add,
                                ).withChannel(actions.onChannelChanged),
                                slots: customTileBuilder == null
                                    ? slots
                                    : GenSlots(
                                        editor: slots.editor,
                                        canvas: (context, tile) =>
                                            GenerationCanvasWiring(
                                              tileBuilder: customTileBuilder,
                                            ),
                                      ),
                                child: shortcutHost
                                    ? ShortcutAwareWidget(
                                        contextType: ShortcutContext.generation,
                                        shortcuts: {
                                          ShortcutIds.togglePromptMode: () =>
                                              events.add('host-toggle'),
                                        },
                                        child: const GenCanvas(),
                                      )
                                    : const GenCanvas(),
                              ),
                    ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        MemoryImage(bytes),
        tester.element(find.byType(GenCanvas)),
      ),
    );
    await tester.pumpAndSettle();
    await waitForMountedAtlas(tester);
  }

  Future<void> wheel(WidgetTester tester, Offset delta, {Offset? at}) async {
    final location =
        at ?? tester.getCenter(find.byKey(const Key('gen-canvas')));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: location, scrollDelta: delta),
    );
    await tester.pumpAndSettle();
  }

  void bars() {
    for (final key in ['gen-bar-top', 'gen-bar-info', 'gen-bar-actions']) {
      expect(find.byKey(Key(key)), findsOneWidget);
    }
    expect(find.byType(CanvasEdgeToolbar), findsNothing);
    expect(find.byKey(const ValueKey('canvas-pixel-background')), findsNothing);
  }

  void expectVerticallyCentered(WidgetTester tester, Rect image) {
    final top = tester.getRect(find.byKey(const Key('gen-bar-top'))).bottom;
    final bottom = math.min(
      tester.getRect(find.byKey(const Key('gen-bar-info'))).top,
      tester.getRect(find.byKey(const Key('gen-bar-actions'))).top,
    );
    expect(image.top - top, greaterThanOrEqualTo(7.99));
    expect(image.top - top, closeTo(bottom - image.bottom, .01));
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final welcome =
        (Platform.environment['CAPTURE_WELCOME_ALIGNMENT'] == '1' ||
            Platform.environment['SIDE_GLASS_CAPTURE_DIR'] != null) &&
        name.startsWith('welcome-');
    final feedback =
        Platform.environment['CAPTURE_R6_FEEDBACK'] == '1' &&
        name.startsWith('r6-');
    final channel =
        Platform.environment['CAPTURE_CHANNEL_BACKEND'] == '1' &&
        name.startsWith('channel-');
    final oldCompare = Platform.environment['CAPTURE_OLD_COMPARE'] == '1';
    final retiredEntry =
        Platform.environment['CAPTURE_CANVAS_MENU_RETIRED_ENTRY'] == '1';
    final imageMenu = Platform.environment['CAPTURE_CANVAS_IMAGE_MENU'] == '1';
    final contextMenu =
        Platform.environment['CAPTURE_CANVAS_CONTEXT_MENU'] == '1';
    final restored = Platform.environment['CAPTURE_CANVAS_PRESENTATION'] == '1';
    final sideGlass =
        Platform.environment['SIDE_GLASS_CAPTURE_DIR'] != null &&
        (name.startsWith('r6-') || name.endsWith('-narrow'));
    if (!welcome &&
        !feedback &&
        !channel &&
        !oldCompare &&
        !retiredEntry &&
        !imageMenu &&
        !contextMenu &&
        !restored &&
        !sideGlass &&
        Platform.environment['CAPTURE_INFINITE_CANVAS'] != '1') {
      return;
    }
    await tester.runAsync(() async {
      final target =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final snapshot = await target.toImage(pixelRatio: 1);
      final data = await snapshot.toByteData(format: ui.ImageByteFormat.png);
      final area = welcome
          ? 'canvas-welcome-alignment-20261015'
          : feedback
          ? 'feedback-r6-20261015'
          : channel
          ? 'channel-backend-20261015'
          : oldCompare
          ? 'inpaint-old-compare-20261014'
          : retiredEntry
          ? 'canvas-menu-retired-entry-20261014'
          : imageMenu
          ? 'canvas-image-menu-20261014'
          : contextMenu
          ? 'canvas-context-menu-20261014'
          : restored
          ? 'canvas-presentation-20261014'
          : 'infinite-canvas-20261014';
      final output = Platform.environment['SIDE_GLASS_CAPTURE_DIR'];
      final file = File(
        output == null
            ? '.dart_tool/$area/captures/$name.png'
            : '$output/$name.png',
      );
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
      snapshot.dispose();
    });
  }

  Future<List<Color>> menuFills(WidgetTester tester, List<Rect> buttons) =>
      tester
          .runAsync(() async {
            final target =
                boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            final snapshot = await target.toImage(pixelRatio: 1);
            final data = (await snapshot.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            final width = snapshot.width;
            final result = [
              for (final button in buttons)
                () {
                  final point = target.globalToLocal(
                    Offset(button.center.dx, button.top + 5),
                  );
                  final offset =
                      (point.dy.floor() * width + point.dx.floor()) * 4;
                  return Color.fromARGB(
                    data.getUint8(offset + 3),
                    data.getUint8(offset),
                    data.getUint8(offset + 1),
                    data.getUint8(offset + 2),
                  );
                }(),
            ];
            snapshot.dispose();
            return result;
          })
          .then((colors) => colors!);

  testWidgets('滚轮自动切图后往返报价不闪空，工具条逐帧保持位置', (tester) async {
    final sources = [
      for (final (run, steps) in [(60, 28), (61, 50)])
        GeneratedImage(
          id: 'quote-scroll-$run',
          bytes: bytes,
          width: 512,
          height: 768,
          generationRunId: run,
          metadata: NaiImageMetadata(
            prompt: 'synthetic scroll source',
            steps: steps,
            model: 'nai-diffusion-4-5-full',
          ),
        ),
    ];
    // Create the real isolate work in runAsync before the widget can start it
    // in the fake async zone (which cannot deliver compute completions).
    await tester.runAsync(() async {
      for (final image in sources) {
        await container.read(generatedImageMetadataProvider(image).future);
      }
    });
    publish(ImageGenerationState(history: sources));
    await pump(tester);
    final initialBar = tester.getRect(find.byKey(const Key('gen-bar-top')));
    final initialDraft = container.read(generationParamsNotifierProvider);
    final prices = <String, int>{};
    await tester.pumpAndSettle();

    for (final image in [...sources, ...sources, ...sources]) {
      final layout = container.read(canvasFeedLayoutProvider);
      final item = layout.items.firstWhere(
        (item) => item.image?.id == image.id,
      );
      final view = tester.getSize(find.byKey(const Key('gen-canvas')));
      final center = camera().worldToScreen(item.worldRect.center);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byKey(const Key('gen-canvas'))),
          scrollDelta: Offset(0, center.dy - view.height / 2),
        ),
      );
      for (var frame = 0; frame < 16; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getRect(find.byKey(const Key('gen-bar-top'))),
          initialBar,
        );
        expect(tester.takeException(), isNull);
      }
      final selected = container.read(generationCanvasGroupSelectionProvider);
      expect(selected?.group, 'run:${image.generationRunId}');
      final info = container
          .read(
            generationViewDataProvider(
              AppLocalizations.of(tester.element(find.byType(GenCanvas)))!,
            ),
          )
          .canvas
          .info!;
      expect(info.tileId, image.id);
      expect(info.variationsCostLoading, isFalse);
      expect(info.variationsCost, isNotNull);
      expect(
        container.read(generatedImageMetadataProvider(image)).isLoading,
        isFalse,
      );
      prices[image.id] = info.variationsCost!;
    }
    expect(prices.values.toSet(), hasLength(2));
    expect(container.read(generationParamsNotifierProvider), initialDraft);
    expect(events, isEmpty);
  });

  testWidgets(
    'A20 the art drawer offers the selected canvas tile and delivers only the checked request',
    (tester) async {
      final library = container.read(workLibraryProvider);
      final second = GameProject.blank('长巷的夜班车与最后一位乘客');
      library.saveDraft(second);
      final poster = GameArtBrief(
        project: second.id,
        name: '限时通行证',
        role: ArtRole.cover,
        width: 500,
        height: 800,
      );
      library.requestArt(poster);
      final game = GameProject.blank('雾海来信');
      final scene = game.addScene('渡口');
      library.saveDraft(game);
      final backdrop = GameArtBrief(
        project: game.id,
        name: '渡口 · 入夜',
        role: ArtRole.backdrop,
        target: scene.id,
        width: 1600,
        height: 900,
        note: '暖灯在右，留出左侧水面。',
      );
      library.requestArt(
        GameArtBrief(
          project: game.id,
          name: '雾海来信',
          role: ArtRole.cover,
          width: 800,
          height: 1200,
          note: '一封被雨打湿的信。',
        ),
      );
      library.requestArt(
        GameArtBrief(
          project: game.id,
          name: '航海图',
          role: ArtRole.resource,
          width: 600,
          height: 600,
          note: '折痕与褪色的铅笔标记。',
        ),
      );
      library.requestArt(backdrop);
      // Supply local artwork to the same history and selection as a finished canvas tile.
      final local = (await tester.runAsync(
        () async => (await rootBundle.load(
          'assets/works/sea.png',
        )).buffer.asUint8List(),
      ))!;
      final tile = GeneratedImage(
        id: 'evening',
        bytes: local,
        width: 1600,
        height: 900,
        generationRunId: 32,
        batchIndex: 0,
      );
      await container
          .read(canvasChannelNotifierProvider.notifier)
          .set(
            container
                .read(canvasChannelNotifierProvider)
                .copyWith(
                  mode: ChannelMode.fixed,
                  fixed: ChannelTheme.searail,
                  motion: false,
                ),
          );
      publish(ImageGenerationState(history: [tile]));
      await pump(tester, fullPage: true, dark: true);
      await tester.runAsync(
        () => precacheImage(
          MemoryImage(local),
          tester.element(find.byType(GenCanvas)),
        ),
      );
      await tester.pumpAndSettle();
      final draft = container.read(generationParamsNotifierProvider);
      Finder key(String name) => find.byKey(ValueKey(name));
      Future<void> click(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> shot(String name) async {
        // The engine may still be decoding the canvas tile or the submitted artwork.
        for (var i = 0; i < 80; i++) {
          if (tester
              .widgetList<RawImage>(find.byType(RawImage))
              .every((w) => w.image != null)) {
            break;
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await captureUiuxRegion(
          tester,
          find.byKey(boundary),
          name,
          Offset.zero & tester.view.physicalSize,
        );
      }

      final tray = key('art-tray'), card = key('art-card-${backdrop.id}');
      final actions = key('gen-bar-actions');
      final viewport = key('canvas-world-viewport');
      final height = tester.getSize(viewport).height;
      expect(tray, findsOneWidget);
      expect(card, findsNothing);
      expect(tester.getRect(tray).right, lessThan(tester.getRect(actions).left));
      expect(
        tester.getRect(tray).center.dy,
        closeTo(tester.getRect(actions).center.dy, 1.0),
      );
      await shot('canvas-inbox');
      await click(tray);
      expect(tester.getSize(viewport).height, height);
      expect(key('art-tray-panel'), findsOneWidget);
      expect(
        tester.getRect(key('art-tray-panel')).bottom,
        lessThanOrEqualTo(tester.getRect(tray).top),
      );
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await shot('canvas-open');
      final use = key('art-use-${backdrop.id}');
      expect(use, findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(use);
        for (
          var i = 0;
          i < 200 && !library.artBriefs(game.id).any((b) => b.ready);
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      });
      await tester.pumpAndSettle();
      GameArtBrief read() =>
          library.artBriefs(game.id).firstWhere((e) => e.id == backdrop.id);
      final selected = read().selected!;
      final img = pixels.decodePng(
        library.artwork(selected).readAsBytesSync(),
      )!;
      expect((img.width, img.height), (1600, 900));
      expect(read().delivered, isNull);
      await click(key('art-in-batch-${backdrop.id}'));
      expect(key('art-batch'), findsOneWidget);
      await click(key('art-in-batch-${backdrop.id}'));
      expect(key('art-batch'), findsNothing);
      await click(key('art-in-batch-${backdrop.id}'));
      await shot('canvas-batch');
      expect(
        tester
            .widget<RawImage>(
              find.descendant(of: card, matching: find.byType(RawImage)),
            )
            .image,
        isNotNull,
      );
      for (final size in [
        const Size(1250, 820),
        const Size(1024, 700),
        const Size(770, 680),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final panelRect = tester.getRect(key('art-tray-panel'));
        final viewportRect = tester.getRect(viewport);
        final infoRect = tester.getRect(key('gen-bar-info'));
        final actionsRect = tester.getRect(actions);
        final trayRect = tester.getRect(tray);
        expect(panelRect.left, greaterThanOrEqualTo(viewportRect.left));
        expect(panelRect.right, lessThanOrEqualTo(viewportRect.right));
        expect(panelRect.bottom, lessThanOrEqualTo(infoRect.top));
        expect(panelRect.bottom, lessThanOrEqualTo(actionsRect.top));
        expect(trayRect.right, lessThan(actionsRect.left));
        expect(trayRect.overlaps(infoRect), isFalse);
        expect(
          tester.getRect(key('art-batch')).right,
          lessThanOrEqualTo(size.width),
        );
        await shot('canvas-batch-${size.width.toInt()}');
        if (size.width == 770) {
          final strip = tester.getRect(key('art-strip-${game.id}'));
          final jobs = library.artBriefs(game.id);
          final middle = key('art-card-${jobs[1].id}');
          final last = key('art-card-${jobs.last.id}');
          void fullyVisible(Finder f) {
            final rect = tester.getRect(f);
            expect(rect.left, greaterThanOrEqualTo(strip.left));
            expect(rect.right, lessThanOrEqualTo(strip.right));
          }

          fullyVisible(card);
          expect(tester.getRect(card).left, strip.left);
          expect(tester.getRect(middle).right, strip.right);
          await click(key('art-tray-next'));
          fullyVisible(last);
          expect(tester.getRect(last).right, strip.right);
          expect(tester.getRect(middle).left, strip.left);
          await shot('canvas-end-770');
          await click(key('art-tray-prev'));
          fullyVisible(card);
          await click(key('art-projects'));
          await shot('canvas-projects-770');
          await click(key('art-project-${second.id}'));
          expect(key('art-batch'), findsNothing);
          fullyVisible(key('art-card-${poster.id}'));
          expect(key('art-tray-next'), findsNothing);
          await click(key('art-projects'));
          await click(key('art-project-${game.id}'));
          fullyVisible(card);
          expect(key('art-batch'), findsOneWidget);
        }
      }
      tester.view.physicalSize = const Size(1600, 1000);
      await tester.pumpAndSettle();
      await click(key('art-batch'));
      expect(read().delivered, selected);
      expect(library.artBriefs(second.id).single.delivered, isNull);
      expect(
        library.artBriefs(game.id).where((e) => e.delivered != null),
        hasLength(1),
      );
      expect(library.draft(game.id).scenes.single.art, isNull);
      expect(container.read(generationParamsNotifierProvider), draft);
      await shot('canvas-delivered');
      await click(tray);
      expect(key('art-tray-panel'), findsNothing);
      expect(tester.getSize(viewport).height, height);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('首张出图前保留同一背景和画布，出图后欢迎内容退场', (tester) async {
    publish(const ImageGenerationState());
    await pump(tester, fullPage: true);
    expect(find.byType(ChannelBackdrop), findsNWidgets(2));
    expectPanelBackdropAligned(tester);
    expect(find.byKey(const Key('tip-welcome-text')), findsOneWidget);
    final logo = find.byWidgetPredicate(
      (widget) => widget is Image && widget.semanticLabel == 'W.O.F NAI Studio',
    );
    expect(logo, findsOneWidget);
    expect(find.text('本次通道'), findsNothing);
    await tester.runAsync(
      () => precacheImage(
        tester.widget<Image>(logo).image,
        tester.element(find.byType(GenCanvas)),
      ),
    );
    await tester.pump();
    final canvasState = tester.state(find.byType(GenerationCanvasView));
    final backdrop = tester
        .widget<ChannelBackdrop>(canvasBackdrop())
        .data
        .settings;
    await capture(tester, 'r6-before-first-image');
    publish(ImageGenerationState(history: [image(42)]));
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(GenerationCanvasView)), same(canvasState));
    expectPanelBackdropAligned(tester);
    expect(find.byKey(const Key('tip-welcome-text')), findsNothing);
    expect(logo, findsNothing);
    expect(
      tester.widget<ChannelBackdrop>(canvasBackdrop()).data.settings,
      backdrop,
    );
    expect(find.byKey(const ValueKey('canvas-world-viewport')), findsOneWidget);
    await capture(tester, 'r6-after-first-image');
  });

  Finder welcomeLogo() => find.byWidgetPredicate(
    (widget) => widget is Image && widget.semanticLabel == 'W.O.F NAI Studio',
  );

  void expectWelcomeCentered(WidgetTester tester) {
    expectPanelBackdropAligned(tester);
    final viewport = tester.getRect(find.byKey(const Key('gen-canvas')));
    final logo = tester.getRect(welcomeLogo());
    final tip = tester.getRect(find.byKey(const Key('tip-welcome-text')));
    final background = tester.widget<ChannelBackdrop>(canvasBackdrop()).data;
    final quietCenter =
        viewport.left + background.camera.worldToScreen(Offset.zero).dx;
    expect(logo.center.dx, closeTo(viewport.center.dx, .01));
    expect(quietCenter, closeTo(logo.center.dx, .01));
    expect(tip.center.dx, closeTo(quietCenter, .01));
    expect(background.welcome, isTrue);
    final scale = viewport.width / 922;
    expect(background.camera.scale, closeTo((880 / 1216) * scale, .00001));
    expect(
      background.camera.offset.dy,
      closeTo((viewport.height - 1000 * scale) / 2 + 50 * scale, .01),
    );
    expect(logo.left, greaterThanOrEqualTo(quietCenter - 416));
    expect(logo.right, lessThanOrEqualTo(quietCenter + 416));
    expect(tip.left, greaterThanOrEqualTo(quietCenter - 416));
    expect(tip.right, lessThanOrEqualTo(quietCenter + 416));
    final world = tester.widget<CanvasWorldViewport>(
      find.byType(CanvasWorldViewport),
    );
    expect(world.camera.offset, background.camera.offset);
    expect(world.camera.scale, background.camera.scale);
  }

  for (final dark in [false, true]) {
    testWidgets('空态各通道背景与 Logo 同轴，缩窗和重进不继承偏移：$dark', (tester) async {
      publish(const ImageGenerationState());
      final controller = container.read(
        generationCanvasCameraProvider.notifier,
      );
      controller.jump(
        const CanvasCamera(offset: Offset(-800, 9000), scale: .4),
        notifyIdle: false,
      );
      await pump(tester, fullPage: true, dark: dark);
      await tester.runAsync(
        () => precacheImage(
          tester.widget<Image>(welcomeLogo()).image,
          tester.element(find.byType(GenCanvas)),
        ),
      );
      await tester.pump();
      expectWelcomeCentered(tester);
      final state = tester.state(find.byType(GenerationCanvasView));
      final settings = container.read(canvasChannelNotifierProvider.notifier);
      for (final theme in ChannelTheme.values) {
        await settings.set(
          container
              .read(canvasChannelNotifierProvider)
              .copyWith(mode: ChannelMode.fixed, fixed: theme, motion: false),
        );
        for (final width in [2240.0, 1280.0]) {
          tester.view.physicalSize = Size(width, width == 2240 ? 1345 : 850);
          await tester.pumpAndSettle();
          await waitForAtlas(tester, theme);
          expectWelcomeCentered(tester);
          final tipStyle = tester
              .widget<Text>(find.byKey(const Key('tip-welcome-text')))
              .style;
          expect(tipStyle?.shadows, isNotEmpty);
          expect(tipStyle?.color?.a, greaterThan(0.8));
          final mixed =
              theme == ChannelTheme.searail ||
              theme == ChannelTheme.lanterndrift ||
              theme == ChannelTheme.nuclearWinter ||
              theme == ChannelTheme.level0 ||
              theme == ChannelTheme.brutalistDam ||
              theme == ChannelTheme.hangingCity ||
              theme == ChannelTheme.oneillColony ||
              theme == ChannelTheme.whiteFoundry ||
              theme == ChannelTheme.tideBells ||
              theme == ChannelTheme.sleepingHarbor ||
              theme == ChannelTheme.eighthAfternoon ||
              theme == ChannelTheme.afterTheEbb ||
              theme == ChannelTheme.ringSea ||
              theme == ChannelTheme.northCoast ||
              theme == ChannelTheme.deepBlue ||
              theme == ChannelTheme.glassAge ||
              theme == ChannelTheme.seaWall ||
              theme == ChannelTheme.warmBed ||
              theme == ChannelTheme.districtZero ||
              theme == ChannelTheme.leviathanWall;
          if (mixed) {
            expect(tipStyle!.color!.computeLuminance(), greaterThan(.85));
            expect(
              tipStyle.shadows!.any(
                (shadow) => shadow.blurRadius < 2 && shadow.color.a > .9,
              ),
              isTrue,
              reason:
                  'The tip crosses bright mist or lobby lights at small heights.',
            );
          }
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.state(find.byType(GenerationCanvasView)), same(state));
          expect(tester.takeException(), isNull);
          await capture(
            tester,
            'welcome-${theme.name}-${dark ? 'dark' : 'light'}-${width.toInt()}',
          );
        }
      }
      await settings.set(
        container
            .read(canvasChannelNotifierProvider)
            .copyWith(mode: ChannelMode.off, motion: false),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('tip-welcome-text')))
            .style
            ?.shadows,
        isNull,
      );
      await settings.set(
        container
            .read(canvasChannelNotifierProvider)
            .copyWith(
              mode: ChannelMode.fixed,
              fixed: ChannelTheme.nimbus,
              motion: false,
            ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('tip-welcome-text')))
            .style
            ?.shadows,
        isNotEmpty,
      );
      await wheel(tester, const Offset(200, 800));
      expectWelcomeCentered(tester);
      await tester.pumpWidget(const SizedBox());
      controller.jump(
        const CanvasCamera(offset: Offset(3000, -7000), scale: .1),
        notifyIdle: false,
      );
      await pump(tester, fullPage: true, dark: dark);
      expectWelcomeCentered(tester);
    });
  }

  testWidgets('空态切换简洁查看器时全窗背景无缝沿用同一构图', (tester) async {
    publish(const ImageGenerationState());
    await pump(tester, fullPage: true);
    final canvas = tester.widget<ChannelBackdrop>(canvasBackdrop()).data;
    final viewport = tester.getRect(find.byKey(const Key('gen-canvas')));
    final page = tester.getRect(find.byType(GenerationPage));
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(true);
    await tester.pumpAndSettle();
    final stage = find.byKey(const ValueKey('gen-panel-backdrop-stage'));
    final simple = tester.widget<ChannelBackdrop>(stage).data;
    expect(tester.getRect(stage), page);
    expect(simple.camera.offset, canvas.camera.offset + viewport.topLeft);
    expect(simple.camera.scale, canvas.camera.scale);
    expect(simple.welcome, isTrue);
    expect(find.byKey(const Key('tip-welcome-text')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(false);
    await tester.pumpAndSettle();
    expect(stage, findsOneWidget);
    expectWelcomeCentered(tester);
  });

  testWidgets('首批从空态实际视图接续，完成后正常滚动，清空后恢复居中', (tester) async {
    storage.values[StorageKeys.canvasReducedMotion] = false;
    publish(const ImageGenerationState());
    final controller = container.read(generationCanvasCameraProvider.notifier);
    controller.jump(
      const CanvasCamera(offset: Offset(6000, -9000), scale: .2),
      notifyIdle: false,
    );
    await pump(tester, fullPage: true);
    final before = tester.widget<ChannelBackdrop>(canvasBackdrop()).data.camera;
    expect(panelBackdrop(tester).mouseParallax, isTrue);
    publish(loading(71));
    await tester.pump();
    expect(find.byKey(const Key('tip-welcome-text')), findsNothing);
    expect(camera().offset, before.offset);
    expect(camera().scale, before.scale);
    expect(
      tester.widget<ChannelBackdrop>(canvasBackdrop()).data.welcome,
      isFalse,
    );
    // The sibling panel rebuild is queued if layout changes during paint setup.
    await tester.pump();
    expectPanelBackdropAligned(tester);
    expect(panelBackdrop(tester).mouseParallax, isFalse);
    publish(ImageGenerationState(history: [image(71)]));
    await tester.pumpAndSettle();
    expectVerticallyCentered(
      tester,
      tester.getRect(find.byKey(const Key('gen-tile-71-0'))),
    );
    final settled = camera();
    await wheel(tester, const Offset(0, 80));
    expect(camera().offset, settled.offset - const Offset(0, 80));
    publish(const ImageGenerationState());
    await tester.pumpAndSettle();
    expectWelcomeCentered(tester);
    expect(panelBackdrop(tester).mouseParallax, isTrue);
  });

  testWidgets('主画布显式启用通道，开关不重挂图块，设置回调落到存储', (tester) async {
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await pump(tester);
    expect(find.byType(ChannelBackdrop), findsOneWidget);
    final backdrop = tester.widget<ChannelBackdrop>(canvasBackdrop()).data;
    final feed = container.read(canvasChannelFeedProvider);
    expect(backdrop.batches, same(feed.batches));
    expect(backdrop.camera.offset, camera().offset);
    expect(backdrop.camera.scale, camera().scale);
    expect(
      backdrop.settings.motion,
      isFalse,
    ); // Application reduced-motion setting.
    final tile = find.byKey(const Key('gen-tile-1-0'));
    final element = tester.element(tile);
    await tester.tap(find.byKey(const Key('gen-display')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gen-channel-details')));
    await tester.pumpAndSettle();
    final section = tester.widget<ChannelSettingsSection>(
      find.byType(ChannelSettingsSection),
    );
    section.onChanged(section.settings.copyWith(mode: ChannelMode.off));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelBackdrop), findsNothing);
    expect(tester.element(tile), same(element));
    expect(
      storage.values.containsKey(StorageKeys.canvasChannelPreferences),
      isTrue,
    );
    expect(container.read(canvasChannelNotifierProvider).mode, ChannelMode.off);
  });

  testWidgets('画布右缘可平移，右侧历史缩略图可定位', (tester) async {
    publish(ImageGenerationState(history: [image(2), image(1)]));
    await pump(tester, fullPage: true);
    final canvas = tester.getRect(find.byKey(const Key('gen-canvas')));
    final edge = Offset(canvas.right - 16, canvas.center.dy);
    final before = camera();
    final drag = await tester.startGesture(
      edge,
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    const delta = Offset(-36, -45);
    await drag.moveBy(delta);
    await tester.pump();
    expect(camera().offset, before.offset + delta);
    await drag.cancel();
    await tester.pumpAndSettle();

    final moved = camera();
    await tester.tap(find.byKey(const Key('gen-batch-tile-run:1')));
    await tester.pumpAndSettle();
    expect(container.read(generationPreviewSelectionProvider), image(1).id);
    expect(camera().offset, isNot(moved.offset));
  });

  testWidgets('通道启用时可点击图块、滚轮、Ctrl 缩放与 WASD', (tester) async {
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await pump(tester);
    await tester.tap(find.byKey(const Key('gen-tile-1-1')));
    await tester.pumpAndSettle();
    expect(container.read(generationPreviewSelectionProvider), '1-1');
    final before = camera();
    await wheel(tester, const Offset(0, 45));
    expect(camera().offset, before.offset - const Offset(0, 45));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await wheel(tester, const Offset(0, -50));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(camera().scale, greaterThan(before.scale));
    final moved = camera().offset;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    expect(camera().offset, isNot(moved));
    expect(tester.takeException(), isNull);
  });

  testWidgets('未显式启用的嵌入视图不出现通道', (tester) async {
    final data = ImageGenerationState(history: [image(1)]);
    publish(data);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: GeistTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: GenerationCanvasView(
            generationState: data,
            tileBuilder: (_, _, _, _, _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChannelBackdrop), findsNothing);
  });

  testWidgets('生成占位与首张结果映射到真实批次数量和时间', (tester) async {
    publish(loading(71, count: 2));
    await pump(tester);
    var data = tester.widget<ChannelBackdrop>(canvasBackdrop()).data;
    expect(data.generating, isTrue);
    expect(data.batches.first.count, 2);
    expect(data.batches.first.pending, isTrue);
    expect(data.batches.first.time, isNull);
    final result = image(71);
    publish(
      ImageGenerationState(
        status: GenerationStatus.generating,
        generationRunId: 71,
        totalImages: 2,
        currentImage: 2,
        currentImages: [result],
        batchWidth: 512,
        batchHeight: 768,
      ),
    );
    await tester.pumpAndSettle();
    data = tester.widget<ChannelBackdrop>(canvasBackdrop()).data;
    expect(data.batches.first.count, 2);
    expect(data.batches.first.pending, isFalse);
    expect(data.batches.first.time, result.createdAt);
  });

  for (final language in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets('真实通道设置与本次顺序 $language dark=$dark', (tester) async {
        publish(ImageGenerationState(history: [image(1), image(2)]));
        await pump(tester, fullPage: true, language: language, dark: dark);
        expect(tester.takeException(), isNull);
        await capture(tester, 'channel-$language-$dark-canvas');
        await tester.tap(find.byKey(const Key('gen-display')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('gen-channel-details')));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byKey(const Key('gen-display-popover'))).width,
          316,
        );
        expect(find.byType(ChannelSettingsSection), findsOneWidget);
        expect(find.byKey(const Key('channel-sequence')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await capture(tester, 'channel-$language-$dark-settings');
      });
    }
  }

  GeneratedImage comparisonImage(String id, {bool masked = true}) {
    final original = Uint8List.fromList(
      pixels.encodePng(
        pixels.Image(width: 64, height: 96)
          ..clear(pixels.ColorRgb8(70, 160, 80)),
      ),
    );
    final mask = pixels.Image(width: 64, height: 96)
      ..clear(pixels.ColorRgb8(0, 0, 0));
    pixels.fillRect(
      mask,
      x1: 20,
      y1: 40,
      x2: 43,
      y2: 51,
      color: pixels.ColorRgb8(255, 255, 255),
    );
    return GeneratedImage(
      id: id,
      bytes: bytes,
      width: 512,
      height: 768,
      generationRunId: 70,
      originalBytes: original,
      inpaintMaskBytes: masked
          ? Uint8List.fromList(pixels.encodePng(mask))
          : null,
    );
  }

  Future<void> settleComparison(WidgetTester tester, String id) async {
    await tester.pump();
    final builders = find.descendant(
      of: find.byKey(Key('gen-original-$id')),
      matching: find.byType(FutureBuilder<Uint8List?>),
    );
    if (builders.evaluate().isNotEmpty) {
      // The isolate is real; its completion callback runs in the widget test's
      // fake zone. Pump between real waits rather than await that fake-zone Future.
      for (
        var attempt = 0;
        attempt < 100 &&
            find.byKey(Key('gen-original-mask-$id')).evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
    }
    await tester.pump();
    await tester.runAsync(() async {
      for (final node
          in find
              .descendant(
                of: find.byKey(Key('gen-original-$id')),
                matching: find.byType(Image),
              )
              .evaluate()) {
        await precacheImage((node.widget as Image).image, node);
      }
    });
    await tester.pumpAndSettle();
  }

  for (final language in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets('$language dark=$dark OLD 按住原图蒙版、松手恢复且不改相机和结果', (
        tester,
      ) async {
        final result = comparisonImage('old-test');
        publish(ImageGenerationState(history: [result]));
        await pump(tester, language: language, dark: dark);
        expect(find.byKey(const Key('gen-old')), findsOneWidget);
        final before = camera();
        final draft = Map<String, dynamic>.from(storage.values);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const Key('gen-old'))),
          kind: PointerDeviceKind.mouse,
        );
        await settleComparison(tester, result.id);
        expect(find.byKey(Key('gen-original-${result.id}')), findsOneWidget);
        final mask = tester.widget<Image>(
          find.byKey(Key('gen-original-mask-${result.id}')),
        );
        final overlay = pixels.decodePng((mask.image as MemoryImage).bytes)!;
        expect(overlay.getPixel(0, 0).a, 0);
        expect(overlay.getPixel(30, 45).a, 77);
        expect(camera().offset, before.offset);
        expect(camera().scale, before.scale);
        expect(
          container.read(imageGenerationNotifierProvider).history.single,
          same(result),
        );
        expect(storage.values, draft);
        expect(events, isEmpty);
        if (language == 'zh') {
          await capture(tester, 'studio-old-held-${dark ? 'dark' : 'light'}');
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.byKey(Key('gen-original-${result.id}')), findsNothing);
        await tester.tap(find.byKey(const Key('gen-save')));
        await tester.tap(find.byKey(const Key('gen-copy')));
        expect(events, ['onSaveImage(old-test)', 'onCopyImage(old-test)']);
        expect(
          container.read(imageGenerationNotifierProvider).history.single.bytes,
          same(bytes),
        );
        expect(tester.takeException(), isNull);
        if (language == 'zh') {
          await capture(tester, 'studio-result-${dark ? 'dark' : 'light'}');
        }
      });
    }
  }

  testWidgets('OLD 简单视图、无蒙版、移出后释放和取消均恢复', (tester) async {
    final result = comparisonImage('simple-old', masked: false);
    publish(ImageGenerationState(history: [result]));
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(true);
    await pump(tester);
    final old = find.byKey(const Key('gen-old'));
    var gesture = await tester.startGesture(
      tester.getCenter(old),
      kind: PointerDeviceKind.mouse,
    );
    await settleComparison(tester, result.id);
    expect(find.byKey(Key('gen-original-${result.id}')), findsOneWidget);
    expect(find.byKey(Key('gen-original-mask-${result.id}')), findsNothing);
    await gesture.moveTo(const Offset(20, 20));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${result.id}')), findsNothing);
    gesture = await tester.startGesture(
      tester.getCenter(old),
      kind: PointerDeviceKind.mouse,
    );
    await settleComparison(tester, result.id);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${result.id}')), findsNothing);
  });

  testWidgets('OLD 换图、新生成和回到原图不会留住旧预览', (tester) async {
    final first = comparisonImage('first-old');
    final second = comparisonImage('second-old');
    publish(ImageGenerationState(history: [first, second]));
    await pump(tester);
    final history = container.read(generationHistoryActionsProvider);
    history.focusTile(first.id);
    await tester.pumpAndSettle();
    var gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('gen-old'))),
    );
    await settleComparison(tester, first.id);
    expect(find.byKey(Key('gen-original-${first.id}')), findsOneWidget);
    expect(find.byKey(Key('gen-original-${second.id}')), findsNothing);
    history.focusTile(second.id);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${first.id}')), findsNothing);
    await gesture.up();
    history.focusTile(first.id);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${first.id}')), findsNothing);
    gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('gen-old'))),
    );
    await settleComparison(tester, first.id);
    publish(loading(71).copyWith(history: [first, second]));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${first.id}')), findsNothing);
    await gesture.up();
    publish(ImageGenerationState(history: [first, second]));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${first.id}')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OLD 支持空格按住，失焦恢复，右键不进入对比', (tester) async {
    final result = comparisonImage('keyboard-old', masked: false);
    publish(ImageGenerationState(history: [result]));
    await pump(tester);
    await tester.tap(find.byKey(const Key('gen-old')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await settleComparison(tester, result.id);
    expect(find.byKey(Key('gen-original-${result.id}')), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${result.id}')), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-original-${result.id}')), findsNothing);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('gen-old'))),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    expect(find.byKey(Key('gen-original-${result.id}')), findsNothing);
    await gesture.up();
    expect(events, isEmpty);
  });

  testWidgets('无原图与失败快照不出现 OLD', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester);
    expect(find.byKey(const Key('gen-old')), findsNothing);
    final result = comparisonImage('failed-old');
    publish(
      ImageGenerationState(
        history: [
          GeneratedImage(
            id: result.id,
            bytes: bytes,
            width: 512,
            height: 768,
            kind: GeneratedImageKind.failedStreamSnapshot,
            originalBytes: result.originalBytes,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gen-old')), findsNothing);
  });

  testWidgets('OLD 窄画布保留完整种子，图片在分行工具条之间居中', (tester) async {
    final source = comparisonImage('narrow-old', masked: false);
    final result = GeneratedImage(
      id: source.id,
      bytes: bytes,
      width: 512,
      height: 768,
      originalBytes: source.originalBytes,
      metadata: const NaiImageMetadata(seed: 4294967295),
    );
    publish(ImageGenerationState(history: [result]));
    await pump(tester);
    for (final width in [320.0, 360.0]) {
      tester.view.physicalSize = Size(width, 600);
      await tester.pumpAndSettle();
      final info = tester.getRect(find.byKey(const Key('gen-bar-info')));
      final actions = tester.getRect(find.byKey(const Key('gen-bar-actions')));
      expect(info.bottom, lessThan(actions.top));
      expectVerticallyCentered(
        tester,
        tester.getRect(find.byKey(Key('gen-tile-${result.id}'))),
      );
    }
    expect(find.text('4294967295'), findsOneWidget);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('gen-old'))),
    );
    await settleComparison(tester, result.id);
    expect(find.byKey(Key('gen-original-${result.id}')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await capture(tester, 'studio-old-narrow');
    await gesture.up();
  });

  testWidgets('真实页面默认挂无限画布，仅保留新图块和三条工具条', (tester) async {
    publish(ImageGenerationState(history: [image(2), image(1)]));
    await pump(tester, fullPage: true);
    expect(find.byType(GenerationCanvasWiring), findsOneWidget);
    expect(find.byType(CanvasWorldViewport), findsOneWidget);
    expect(find.byType(GenCanvasTile), findsWidgets);
    bars();
    expect(find.byType(BackdropFilter), findsNWidgets(3));
    for (final name in ['gen-bar-top', 'gen-bar-info', 'gen-bar-actions']) {
      expect(
        Theme.of(tester.element(find.byKey(Key(name)))).brightness,
        Brightness.light,
      );
    }
    expect(
      Theme.of(tester.element(find.byType(GenCanvas))).brightness,
      Brightness.light,
    );
    expectPanelBackdropAligned(tester);
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(true);
    await tester.pumpAndSettle();
    final simpleStage = find.byKey(const ValueKey('gen-panel-backdrop-stage'));
    expect(simpleStage, findsOneWidget);
    expect(
      find.ancestor(of: simpleStage, matching: find.byType(ImageFiltered)),
      findsNothing,
    );
    bars();
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(false);
    await tester.pumpAndSettle();
    expectPanelBackdropAligned(tester);
    await capture(tester, 'full-page-light');
    await pump(tester, fullPage: true, highContrast: true);
    expect(find.byKey(const ValueKey('gen-panel-veil-left')), findsNothing);
    expect(find.byKey(const ValueKey('gen-panel-veil-right')), findsNothing);
    expect(simpleStage, findsOneWidget);
    bars();
    expect(find.byType(BackdropFilter), findsNothing);
    for (final name in ['gen-bar-top', 'gen-bar-info', 'gen-bar-actions']) {
      expect(
        Theme.of(tester.element(find.byKey(Key(name)))).brightness,
        Brightness.light,
      );
    }
    expect(tester.takeException(), isNull);
  });
  testWidgets('分组开关同时控制简洁查看器与无限画布，切换保留选中图', (tester) async {
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(false);
    final a = image(4, 0);
    final b = image(4, 1);
    publish(ImageGenerationState(history: [a, b], displayImages: [a, b]));
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(true);
    await pump(tester, fullPage: true);
    expect(container.read(generationHistoryBatchesProvider), hasLength(2));
    expect(find.byKey(Key('gen-tile-${b.id}')), findsOneWidget);
    expect(find.byKey(Key('gen-tile-${a.id}')), findsNothing);
    container.read(generationHistoryActionsProvider).focusBatch('img:${a.id}');
    await tester.pumpAndSettle();
    expect(find.byKey(Key('gen-tile-${a.id}')), findsOneWidget);
    container.read(generationPreviewFocusNodeProvider).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(container.read(generationPreviewSelectionProvider), b.id);
    expect(find.byKey(Key('gen-tile-${b.id}')), findsOneWidget);
    expect(find.byKey(Key('gen-tile-${a.id}')), findsNothing);
    await captureUiuxRegion(
      tester,
      find.byType(RepaintBoundary).first,
      'group-toggle-off',
      const Rect.fromLTWH(900, 0, 700, 360),
    );
    await tester.tap(find.byKey(const Key('simple-viewer-group-batches')));
    await tester.pumpAndSettle();
    expect(container.read(simpleViewerGroupBatchesProvider), true);
    await captureUiuxRegion(
      tester,
      find.byType(RepaintBoundary).first,
      'group-toggle-on',
      const Rect.fromLTWH(900, 0, 700, 360),
    );
    expect(
      storage.getSetting<bool>(StorageKeys.simpleViewerGroupBatches),
      true,
    );
    expect(container.read(generationHistoryBatchesProvider), hasLength(1));
    expect(find.byKey(Key('gen-tile-${a.id}')), findsOneWidget);
    expect(find.byKey(Key('gen-tile-${b.id}')), findsOneWidget);
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(false);
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(false);
    await tester.pumpAndSettle();
    await waitForMountedAtlas(tester);
    expect(container.read(generationHistoryBatchesProvider), hasLength(2));
    expect(find.byType(GenerationCanvasWiring), findsOneWidget);
    expect(find.byKey(const Key('simple-viewer-group-batches')), findsNothing);
    final singles = container.read(canvasFeedLayoutProvider);
    expect(singles.groups.map((group) => group.key), [
      'img:${a.id}',
      'img:${b.id}',
    ]);
    expect(singles.groups.every((group) => group.tiles.length == 1), isTrue);
    expect(
      singles.items[1].worldRect.center.dx,
      singles.items[0].worldRect.center.dx,
    );
    expect(
      singles.items[1].worldRect.top,
      greaterThan(singles.items[0].worldRect.bottom),
    );
    container.read(generationHistoryActionsProvider).focusBatch('img:${b.id}');
    await tester.pumpAndSettle();
    expect(container.read(generationPreviewSelectionProvider), b.id);
    expect(
      container.read(generationCanvasGroupSelectionProvider)!.group,
      'img:${b.id}',
    );
    final beforeWheel = camera();
    await wheel(tester, const Offset(0, 80));
    expect(camera().offset, isNot(beforeWheel.offset));
    expect(camera().scale, beforeWheel.scale);
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(true);
    await tester.pumpAndSettle();
    expect(container.read(canvasFeedLayoutProvider).groups.single.key, 'run:4');
    expect(container.read(generationHistoryBatchesProvider), hasLength(1));
    expect(container.read(generationPreviewSelectionProvider), b.id);
    expect(container.read(generationCanvasGroupSelectionProvider)!.subimage, 1);
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(false);
    await tester.pumpAndSettle();
    expect(container.read(generationPreviewSelectionProvider), b.id);
    expect(
      container.read(generationCanvasGroupSelectionProvider)!.group,
      'img:${b.id}',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('无限画布逐张模式保留生成多槽位，完成后逐张接管', (tester) async {
    final old = image(4);
    final first = image(9);
    final last = image(9, 1);
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(false);
    publish(
      ImageGenerationState(
        status: GenerationStatus.generating,
        generationRunId: 9,
        totalImages: 2,
        currentImage: 1,
        batchWidth: 512,
        batchHeight: 768,
        history: [old],
      ),
    );
    await pump(tester, fullPage: true);
    final pending = container.read(canvasFeedLayoutProvider);
    expect(pending.groups.map((group) => group.key), [
      'run:9',
      'img:${old.id}',
    ]);
    expect(pending.groups.first.tiles, hasLength(2));
    expect(pending.groups.first.tiles.every((tile) => tile.isInFlight), isTrue);
    publish(
      ImageGenerationState(
        status: GenerationStatus.generating,
        generationRunId: 9,
        totalImages: 2,
        currentImage: 2,
        batchWidth: 512,
        batchHeight: 768,
        currentImages: [first],
        history: [old],
      ),
    );
    await tester.pumpAndSettle();
    final partial = container.read(canvasFeedLayoutProvider).groups.first;
    expect(partial.key, 'run:9');
    expect(partial.tiles.first.image, same(first));
    expect(partial.tiles.last.isInFlight, isTrue);
    container
        .read(generationHistoryActionsProvider)
        .focusBatch('img:${old.id}');
    await tester.pumpAndSettle();
    expect(container.read(generationFocusViewProvider)!.id, 'img:${old.id}');
    expect(
      tester
          .widget<GenerationPage>(find.byType(GenerationPage))
          .data
          .history
          .selected,
      'img:${old.id}',
    );
    container.read(generationHistoryActionsProvider).focusBatch('run:9');
    await tester.pumpAndSettle();
    publish(
      ImageGenerationState(
        status: GenerationStatus.completed,
        generationRunId: 9,
        currentImages: [first, last],
        history: [old],
        displayImages: [first, last],
      ),
    );
    await tester.pumpAndSettle();
    final completed = container.read(canvasFeedLayoutProvider);
    expect(completed.groups.map((group) => group.key), [
      'img:${first.id}',
      'img:${last.id}',
      'img:${old.id}',
    ]);
    expect(completed.groups.every((group) => group.tiles.length == 1), isTrue);
    expect(container.read(generationHistoryBatchesProvider), hasLength(3));
    expect(container.read(generationPreviewSelectionProvider), first.id);
    expect(first.generationRunId, last.generationRunId);
    expect(tester.takeException(), isNull);
  });

  testWidgets('简洁模式新批完成显示最新单张，生成中保留多槽位', (tester) async {
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(false);
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(true);
    final old = image(1);
    publish(ImageGenerationState(history: [old], displayImages: [old]));
    await pump(tester, fullPage: true);
    publish(loading(9, count: 2));
    await tester.pump();
    expect(container.read(generationFocusViewProvider)!.tiles, hasLength(2));
    final first = image(9, 0);
    final last = image(9, 1);
    publish(
      ImageGenerationState(
        status: GenerationStatus.completed,
        currentImages: [first, last],
        history: [old],
        displayImages: [first, last],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(generationFocusViewProvider)!.tiles.single.id,
      last.id,
    );
    expect(find.byKey(Key('gen-tile-${last.id}')), findsOneWidget);
    expect(find.byKey(Key('gen-tile-${first.id}')), findsNothing);
  });

  for (final grouped in [false, true]) {
    for (final browseHistory in [false, true]) {
      testWidgets('简洁分组=$grouped 新生成跟随新批次，手动历史=$browseHistory', (tester) async {
        await container
            .read(simpleViewerGroupBatchesProvider.notifier)
            .setGrouped(grouped);
        await container
            .read(simpleOutputViewerNotifierProvider.notifier)
            .setSimple(true);
        final old = image(1, 1);
        final previous = image(2);
        final first = image(9);
        final last = image(9, 1);
        publish(
          ImageGenerationState(
            status: GenerationStatus.completed,
            generationRunId: 2,
            currentImages: [previous],
            history: [previous, old],
            displayImages: [previous],
          ),
        );
        await pump(tester, fullPage: true);
        container.read(generationHistoryActionsProvider).focusTile(old.id);
        await tester.pumpAndSettle();
        expect(
          container.read(generationFocusViewProvider)!.tiles.single.id,
          old.id,
        );

        publish(
          loading(
            9,
            count: 2,
          ).copyWith(history: [previous, old], displayImages: [previous]),
        );
        await tester.pump();
        expect(container.read(generationFocusViewProvider)!.id, 'run:9');
        expect(
          container.read(generationFocusViewProvider)!.tiles,
          hasLength(2),
        );
        expect(find.byKey(const Key('gen-tile-slot:run:9:0')), findsOneWidget);

        if (browseHistory) {
          // The right panel shows a batch cover when grouped, a single image
          // otherwise. This earlier run only has its second slot in history.
          final row = grouped ? 'run:1' : 'img:${old.id}';
          await tester.tap(find.byKey(Key('gen-batch-tile-$row')));
          await tester.pump();
          expect(container.read(generationPreviewSelectionProvider), old.id);
          expect(
            container.read(generationCanvasGroupSelectionProvider)?.subimage,
            1,
          );
        }
        publish(
          loading(9, count: 2).copyWith(
            currentImages: [first],
            history: [first, previous, old],
            displayImages: [previous],
            currentImage: 2,
            progress: .4,
          ),
        );
        await tester.pump();
        final during = container.read(generationFocusViewProvider)!;
        expect(during.tiles.first.id, browseHistory ? old.id : first.id);

        publish(
          ImageGenerationState(
            status: GenerationStatus.completed,
            generationRunId: 9,
            currentImages: [first, last],
            history: [first, last, previous, old],
            displayImages: [first, last],
          ),
        );
        await tester.pumpAndSettle();
        final done = container.read(generationFocusViewProvider)!;
        expect(
          done.tiles.map((tile) => tile.id),
          browseHistory
              ? [old.id]
              : grouped
              ? [first.id, last.id]
              : [last.id],
        );
        if (browseHistory) {
          expect(container.read(generationPreviewSelectionProvider), old.id);
          expect(
            container.read(generationCanvasGroupSelectionProvider)?.subimage,
            1,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('简单模式不挂相机，切回后定位原选择且可反复切换', (tester) async {
    final selected = image(1, 1);
    publish(ImageGenerationState(history: [image(2), selected]));
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(true);
    await pump(tester);
    expect(find.byType(GenerationCanvasView), findsNothing);
    container.read(generationHistoryActionsProvider).focusTile(selected.id);
    for (var i = 0; i < 3; i++) {
      await container
          .read(simpleOutputViewerNotifierProvider.notifier)
          .setSimple(false);
      await tester.pumpAndSettle();
      await waitForMountedAtlas(tester);
      expect(find.byKey(Key('gen-tile-${selected.id}')), findsOneWidget);
      expect(container.read(generationPreviewSelectionProvider), selected.id);
      final tile = container
          .read(canvasFeedLayoutProvider)
          .items
          .singleWhere((item) => item.image?.id == selected.id);
      final focus = container.read(generationCanvasGroupSelectionProvider)!;
      expect(focus.group, tile.group.key);
      expect(focus.subimage, tile.subimageIndex);
      await container
          .read(simpleOutputViewerNotifierProvider.notifier)
          .setSimple(true);
      await tester.pumpAndSettle();
      expect(find.byType(GenerationCanvasView), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });
  testWidgets('滚轮平移和 Ctrl 缩放不移动外围工具条，缩放锚定光标', (tester) async {
    publish(ImageGenerationState(history: [image(2), image(1)]));
    await pump(tester);
    bars();
    final barRect = tester.getRect(find.byKey(const Key('gen-bar-top')));
    final before = camera();
    await wheel(tester, const Offset(13, 47));
    expect(camera().offset, before.offset - const Offset(13, 47));
    expect(camera().scale, before.scale);
    const at = Offset(500, 350);
    final world = camera().screenToWorld(at);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await wheel(tester, const Offset(0, -20), at: at);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(camera().scale, greaterThan(before.scale));
    expect((camera().screenToWorld(at) - world).distance, lessThan(.001));
    expect(tester.getRect(find.byKey(const Key('gen-bar-top'))), barRect);
  });
  testWidgets('Shift 滚轮横移，锁相机阻止手动移动但历史定位仍有效', (tester) async {
    publish(ImageGenerationState(history: [image(2), image(1)]));
    await pump(tester);
    final before = camera();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await wheel(tester, const Offset(0, 40));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(camera().offset, before.offset - const Offset(40, 0));
    await container
        .read(canvasLockCameraNotifierProvider.notifier)
        .setLocked(true);
    final locked = camera();
    await wheel(tester, const Offset(0, 80));
    expect(camera(), locked);
    container.read(generationHistoryActionsProvider).focusBatch('run:1');
    await tester.pumpAndSettle();
    expect(camera(), isNot(locked));
  });
  testWidgets('单击选图，双击只开一次大图，不退整组', (tester) async {
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await pump(tester);
    final target = find.byKey(Key('gen-tile-${image(1, 1).id}'));
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(container.read(generationPreviewSelectionProvider), image(1, 1).id);
    expect(container.read(generationCanvasGroupSelectionProvider)!.subimage, 1);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(events.where((event) => event.startsWith('onOpenViewer')), [
      'onOpenViewer(1-1)',
    ]);
    expect(container.read(generationCanvasGroupSelectionProvider)!.subimage, 1);
  });
  testWidgets('Shift 左键拖动图块不选图、不打开大图', (tester) async {
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await pump(tester);
    final selected = container.read(generationPreviewSelectionProvider);
    final before = camera();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.drag(
      find.byKey(Key('gen-tile-${image(1, 1).id}')),
      const Offset(35, 25),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(camera().offset, isNot(before.offset));
    expect(container.read(generationPreviewSelectionProvider), selected);
    expect(events.where((event) => event.startsWith('onOpenViewer')), isEmpty);
  });
  testWidgets('重复单图定位与历史整组定位都能从移开的相机返回', (tester) async {
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await pump(tester);
    final history = container.read(generationHistoryActionsProvider);
    history.focusTile('1-1');
    await tester.pumpAndSettle();
    final target = camera();
    await wheel(tester, const Offset(0, 90));
    history.focusTile('1-1');
    await tester.pumpAndSettle();
    expect(camera().offset, target.offset);
    expect(camera().scale, target.scale);
    history.focusBatch('run:1');
    await tester.pumpAndSettle();
    expect(
      container.read(generationCanvasGroupSelectionProvider)!.subimage,
      isNull,
    );
    expect(camera().scale, lessThanOrEqualTo(target.scale));
  });
  testWidgets('生成占位到流式到完成保持同一相机和运行身份', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester);
    final engine = tester.state(find.byType(GenerationCanvasView));
    publish(
      ImageGenerationState(
        status: GenerationStatus.generating,
        generationRunId: 2,
        history: [image(1)],
        totalImages: 2,
        currentImage: 1,
        batchWidth: 512,
        batchHeight: 768,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(GenerationCanvasView)), same(engine));
    expect(find.byKey(const Key('gen-tile-slot:run:2:0')), findsOneWidget);
    expect(find.byKey(const Key('gen-tile-slot:run:2:1')), findsOneWidget);
    await capture(tester, 'pending-two');
    final selected = camera();
    publish(
      container
          .read(imageGenerationNotifierProvider)
          .copyWith(
            streamPreviewSlots: [
              StreamPreviewSlot(
                imageNumber: 1,
                totalImages: 2,
                progress: .5,
                previewBytes: bytes,
              ),
            ],
          ),
    );
    await tester.pumpAndSettle();
    expect(camera(), selected);
    expect(
      tester
          .widget<GenCanvasTile>(
            find.ancestor(
              of: find.byKey(const Key('gen-tile-slot:run:2:0')),
              matching: find.byType(GenCanvasTile),
            ),
          )
          .tile
          .state,
      GenTileState.streaming,
    );
    publish(
      ImageGenerationState(
        status: GenerationStatus.completed,
        generationRunId: 2,
        currentImages: [image(2), image(2, 1)],
        history: [image(1)],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(GenerationCanvasView)), same(engine));
    expect(
      container.read(generationCanvasGroupSelectionProvider)!.group,
      'run:2',
    );
    expect(camera(), selected);
  });
  testWidgets('独立固定图区在清空历史后可定位，点击保持 pin 分组身份', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    final history = container.read(generationHistoryActionsProvider);
    await tester.runAsync(() => history.pin(image(1).id, true));
    await pump(tester);
    history.clear();
    history.focusPins();
    await tester.pumpAndSettle();
    final target = find.byKey(const Key('gen-tile-1-0'));
    expect(target, findsWidgets);
    // 当前图仍在 display，钉板实例位于当前相机视口。
    final visible = target.hitTestable();
    await tester.tap(visible);
    await tester.pumpAndSettle();
    expect(
      container.read(generationCanvasGroupSelectionProvider)!.group,
      'pin:1-0',
    );
    expect(container.read(canvasPinnedNotifierProvider), {'1-0'});
  });
  testWidgets('工具返回的 display 图与清历史保留图仍显示，不重复入库', (tester) async {
    final kept = image(1);
    publish(
      ImageGenerationState(
        displayImages: [kept],
        displayWidth: 512,
        displayHeight: 768,
      ),
    );
    await pump(tester);
    expect(find.byKey(const Key('gen-tile-1-0')), findsOneWidget);
    expect(container.read(canvasFeedLayoutProvider).items, hasLength(1));
    publish(ImageGenerationState(history: [kept], displayImages: [kept]));
    await tester.pumpAndSettle();
    expect(container.read(canvasFeedLayoutProvider).items, hasLength(1));
    container.read(generationHistoryActionsProvider).clear();
    await tester.pumpAndSettle();
    expect(container.read(imageGenerationNotifierProvider).history, isEmpty);
    expect(find.byKey(const Key('gen-tile-1-0')), findsOneWidget);
  });
  testWidgets('画布有焦点时，自定义 F 快捷键优先交给页面宿主', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await tester.runAsync(() async {
      await container.read(shortcutConfigNotifierProvider.future);
      await container
          .read(shortcutConfigNotifierProvider.notifier)
          .setCustomShortcut(ShortcutIds.togglePromptMode, 'F');
    });
    await pump(tester, shortcutHost: true);
    await tester.tap(find.byKey(const Key('gen-tile-1-0')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(events.where((event) => event == 'host-toggle'), hasLength(1));
    await tester.runAsync(
      () => container
          .read(shortcutConfigNotifierProvider.notifier)
          .setEnabled(ShortcutIds.togglePromptMode, false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gen-tile-1-0')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    expect(events.where((event) => event == 'host-toggle'), hasLength(1));
  });
  testWidgets('相机连续帧复用已挂载图片，不重新构建或解码图块', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester);
    final element = find.byType(GenCanvasTile).evaluate().single;
    final widget = element.widget;
    final imageWidget = find
        .descendant(
          of: find.byType(GenCanvasTile),
          matching: find.byType(Image),
        )
        .evaluate()
        .single
        .widget;
    for (var i = 0; i < 4; i++) {
      container
          .read(generationCanvasCameraProvider.notifier)
          .panBy(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(GenCanvasTile).evaluate().single, same(element));
      expect(element.widget, same(widget));
      expect(
        find
            .descendant(
              of: find.byType(GenCanvasTile),
              matching: find.byType(Image),
            )
            .evaluate()
            .single
            .widget,
        same(imageWidget),
      );
    }
  });
  testWidgets('替换图块构建器会刷新缓存且保留相机宿主', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(
      tester,
      customTileBuilder: (context, tile, {focused = false}) =>
          Text('first:${tile.id}'),
    );
    final engine = tester.state(find.byType(GenerationCanvasView));
    expect(find.text('first:1-0'), findsOneWidget);
    await pump(
      tester,
      customTileBuilder: (context, tile, {focused = false}) =>
          Text('second:${tile.id}'),
    );
    expect(tester.state(find.byType(GenerationCanvasView)), same(engine));
    expect(find.text('second:1-0'), findsOneWidget);
    expect(find.text('first:1-0'), findsNothing);
  });

  testWidgets('空态、错误和恢复不卸载画布，错误仍由新页面展示', (tester) async {
    await pump(tester, fullPage: true);
    expect(panelBackdrop(tester).mouseParallax, isTrue);
    final engine = tester.state(find.byType(GenerationCanvasView));
    expect(find.byType(GenCanvasTile), findsNothing);
    publish(
      const ImageGenerationState(
        status: GenerationStatus.error,
        errorMessage: 'test error',
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(GenerationCanvasView)), same(engine));
    final error = find.byKey(const Key('gen-error'));
    expect(error, findsOneWidget);
    expect(panelBackdrop(tester).welcome, isTrue);
    expect(panelBackdrop(tester).mouseParallax, isFalse);
    expect(
      GenScope.of(tester.element(error)).data.canvas.error!.detail,
      'test error',
    );
    publish(ImageGenerationState(history: [image(1)]));
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(GenerationCanvasView)), same(engine));
    expect(find.byKey(const Key('gen-tile-1-0')), findsOneWidget);
  });
  testWidgets('窗口缩窄重新对焦，图片避开新工具条和底栏', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester, fullPage: true);
    tester.view.physicalSize = const Size(1280, 700);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(find.byKey(const Key('gen-canvas')));
    final tile = tester.getRect(find.byKey(const Key('gen-tile-1-0')));
    expect(tile.left, greaterThanOrEqualTo(viewport.left + 40));
    expect(tile.right, lessThanOrEqualTo(viewport.right - 40));
    expectVerticallyCentered(tester, tile);
    await capture(tester, 'canvas-centered');
    await container
        .read(simpleOutputViewerNotifierProvider.notifier)
        .setSimple(true);
    await tester.pumpAndSettle();
    expectVerticallyCentered(
      tester,
      tester.getRect(find.byKey(const Key('gen-tile-1-0'))),
    );
  });
  testWidgets('画布文字放大后按工具条实际高度重新居中', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester);
    final info = find.byKey(const Key('gen-bar-info'));
    final tile = find.byKey(const Key('gen-tile-1-0'));
    final infoHeight = tester.getSize(info).height;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    await tester.pumpAndSettle();
    expect(tester.getSize(info).height, greaterThan(infoHeight));
    expectVerticallyCentered(tester, tester.getRect(tile));
  });
  testWidgets('局部重绘流式预览继续使用源图与裁片位置合成', (tester) async {
    publish(
      ImageGenerationState(
        status: GenerationStatus.generating,
        generationRunId: 2,
        totalImages: 1,
        currentImage: 1,
        batchWidth: 512,
        batchHeight: 768,
        streamPreviewSlots: [
          StreamPreviewSlot(
            imageNumber: 1,
            totalImages: 1,
            progress: .5,
            previewBytes: bytes,
            inpaintPreviewPlacement: InpaintStreamPreviewPlacement(
              sourceImage: bytes,
              xPercent: .2,
              yPercent: .3,
              widthPercent: .4,
              heightPercent: .4,
            ),
          ),
        ],
      ),
    );
    await pump(tester);
    final scope = tester.widget<GenCanvasTileScope>(
      find.byType(GenCanvasTileScope),
    );
    expect(scope.preview, isNotNull);
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));
    await capture(tester, 'inpaint-stream');
  });
  testWidgets('旧图块回调不选中已移除的图片，也不覆盖最新选择', (tester) async {
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await pump(tester);
    final old = tester.widget<GenCanvasTileScope>(
      find.ancestor(
        of: find.byKey(const Key('gen-tile-1-1')),
        matching: find.byType(GenCanvasTileScope),
      ),
    );
    publish(ImageGenerationState(history: [image(1)]));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gen-tile-1-0')));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final focus = container.read(generationCanvasGroupSelectionProvider);
    expect(focus, isNull);
    final selected = container.read(generationPreviewSelectionProvider);
    old.onFocus();
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(generationCanvasGroupSelectionProvider), focus);
    expect(container.read(generationPreviewSelectionProvider), selected);
    expect(find.byKey(const Key('gen-tile-1-1')), findsNothing);
  });
  testWidgets('旧悬浮动效从 .98 平滑到 1，离开后恢复且不改变相机', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester);
    final scale = find.byKey(const ValueKey('canvas-tile-scale:run:1:0'));
    final target = find.byKey(const Key('gen-tile-1-0'));
    expect(tester.widget<AnimatedScale>(scale).scale, .98);
    final width = tester.getRect(target).width;
    final before = camera();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await mouse.moveTo(tester.getCenter(target));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    expect(tester.getRect(target).width / width, closeTo(1 / .98, .001));
    expect(camera().offset, before.offset);
    expect(camera().scale, before.scale);
    await capture(tester, 'hover-restored');
    await mouse.moveTo(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, .98);
    await mouse.removePointer();
  });
  testWidgets('子图已选中时保持 1 倍，不随移入移出收缩', (tester) async {
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester);
    await tester.tap(find.byKey(const Key('gen-tile-1-0')));
    await tester.pumpAndSettle();
    final scale = find.byKey(const ValueKey('canvas-tile-scale:run:1:0'));
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await mouse.moveTo(tester.getCenter(find.byKey(const Key('gen-tile-1-0'))));
    await tester.pumpAndSettle();
    await mouse.moveTo(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    await mouse.removePointer();
  });
  testWidgets('生成文案跨进度、流式帧、可见剔除保持，同槽位只抽一次', (tester) async {
    publish(loading(2));
    await pump(tester);
    final tip = find.byKey(const Key('canvas-inflight-tip'));
    final text = tester.widget<Text>(tip).data;
    expect(text, isNotEmpty);
    expect(deck.generatingDraws, 1);
    publish(
      container
          .read(imageGenerationNotifierProvider)
          .copyWith(progress: .5, streamPreview: bytes),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(tip).data, text);
    final before = camera();
    container
        .read(generationCanvasCameraProvider.notifier)
        .panBy(const Offset(0, -5000));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tip, findsNothing);
    container.read(generationCanvasCameraProvider.notifier).jump(before);
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.widget<Text>(tip).data, text);
    expect(deck.generatingDraws, 1);
    await capture(tester, 'stable-generating-tip');
    publish(loading(3));
    await tester.pumpAndSettle();
    expect(deck.generatingDraws, 2);
  });
  testWidgets('生成动效跟随减少动态设置，停止动画仍显示文案', (tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('zh'),
          home: Scaffold(body: Center(child: CanvasGeneratingContent())),
        ),
      ),
    );
    await tester.pump();
    final animated = find.descendant(
      of: find.byType(CanvasGeneratingContent),
      matching: find.byType(AnimatedBuilder),
    );
    final animation =
        tester.widget<AnimatedBuilder>(animated).animation
            as AnimationController;
    expect(animation.isAnimating, isFalse);
    await container
        .read(canvasReducedMotionNotifierProvider.notifier)
        .setReduced(false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(animation.isAnimating, isTrue);
    await container
        .read(canvasReducedMotionNotifierProvider.notifier)
        .setReduced(true);
    await tester.pump();
    expect(animation.isAnimating, isFalse);
    expect(find.byKey(const Key('canvas-inflight-tip')), findsOneWidget);
  });
  testWidgets('固定与变体原图标记保留，主画布不叠加批次数量', (tester) async {
    final original = GeneratedImage(
      id: 'original',
      bytes: bytes,
      width: 512,
      height: 768,
      generationRunId: 1,
      batchIndex: 0,
      isVariationOriginal: true,
    );
    publish(ImageGenerationState(history: [original, image(1, 1)]));
    await tester.runAsync(
      () => container
          .read(generationHistoryActionsProvider)
          .pin(original.id, true),
    );
    await pump(tester);
    final item = find.byKey(const ValueKey('canvas-tile:run:1:0'));
    expect(
      find.descendant(
        of: item,
        matching: find.byKey(
          const ValueKey('canvas-variation-original:original'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: item,
        matching: find.byKey(const ValueKey('canvas-pin:original')),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('canvas-batch-count:run:1')),
      findsNothing,
    );
    final pin = find.descendant(
      of: item,
      matching: find.byIcon(Icons.push_pin),
    );
    final width = tester.getRect(pin).width;
    final before = camera();
    container
        .read(generationCanvasCameraProvider.notifier)
        .jump(CanvasCamera(offset: before.offset, scale: before.scale * 2));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(pin).width, closeTo(width, .001));
    await capture(tester, 'restored-badges');
  });

  testWidgets('画布与历史共用图片级多选，部分选中只删除实际选中的图', (tester) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await tester.runAsync(() async {
      container.read(generationHistoryActionsProvider);
    });
    await pump(tester, fullPage: true);
    Finder border(String id) => find.descendant(
      of: find.byKey(Key('gen-tile-$id')),
      matching: find.byWidgetPredicate(
        (widget) => widget is Container && widget.foregroundDecoration != null,
      ),
    );
    expect(border('1-0'), findsNothing);
    expect(border('1-1'), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.byKey(const Key('gen-tile-1-0')));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(border('1-0'), findsOneWidget);
    expect(border('1-1'), findsNothing);
    expect(find.text('已选 1 张'), findsOneWidget);
    final historyRow = find.byKey(const Key('gen-batch-tile-run:1'));
    expect(
      find.descendant(
        of: historyRow,
        matching: find.byWidgetPredicate(
          (widget) => widget is UiGlyph && widget.path == UiGlyphs.minus,
        ),
      ),
      findsOneWidget,
    );
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(false);
    await tester.pumpAndSettle();
    expect(find.text('已选 1 张'), findsOneWidget);
    expect(border('1-0'), findsOneWidget);
    await container
        .read(simpleViewerGroupBatchesProvider.notifier)
        .setGrouped(true);
    await tester.pumpAndSettle();
    expect(border('1-0'), findsOneWidget);
    expect(border('1-1'), findsNothing);
    container.read(generationHistoryActionsProvider).focusBatch('run:1');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gen-tile-1-1')));
    await tester.pumpAndSettle();
    expect(border('1-1'), findsOneWidget);
    expect(find.text('已选 2 张'), findsOneWidget);
    await tester.tap(historyRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gen-history-selection')), findsNothing);
    expect(border('1-0'), findsNothing);
    expect(border('1-1'), findsNothing);
    await tester.tap(find.byKey(const Key('gen-history-select')));
    await tester.pump();
    await tester.tap(historyRow);
    await tester.pumpAndSettle();
    expect(border('1-0'), findsOneWidget);
    expect(border('1-1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('gen-tile-1-1')));
    await tester.pumpAndSettle();
    expect(
      GenScope.read(
        tester.element(find.byKey(const Key('gen-history'))),
      ).controller.selection.images,
      ['1-0'],
    );
    await tester.tap(find.byKey(const Key('gen-history-delete-selected')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final removed = Completer<void>();
      final subscription = container.listen(imageGenerationNotifierProvider, (
        _,
        state,
      ) {
        if (!state.mergedPanelImages.any((image) => image.id == '1-0')) {
          removed.complete();
        }
      });
      try {
        await tester.tap(find.byKey(const Key('gen-confirm-ok')));
        await removed.future.timeout(const Duration(seconds: 5));
      } finally {
        subscription.close();
      }
    });
    await tester.pumpAndSettle();
    expect(
      container
          .read(imageGenerationNotifierProvider)
          .mergedPanelImages
          .map((i) => i.id),
      ['1-1'],
    );
    expect(find.byKey(const Key('gen-history-selection')), findsNothing);
  });

  testWidgets('单张生成也能多选画框，Esc先退出多选且相机保持', (tester) async {
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    publish(ImageGenerationState(history: [image(1)]));
    await pump(tester, fullPage: true);
    final target = find.byKey(const Key('gen-tile-1-0'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(target);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('已选 1 张'), findsOneWidget);
    expect(
      find.descendant(
        of: target,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container && widget.foregroundDecoration != null,
        ),
      ),
      findsOneWidget,
    );
    final before = camera();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gen-history-selection')), findsNothing);
    expect(camera(), before);
  });
  testWidgets('右击未选中图的菜单操作准确指向该图，无真实请求', (tester) async {
    publish(ImageGenerationState(history: [image(1), image(1, 1)]));
    await pump(tester);
    await tester.tap(
      find.byKey(const Key('gen-tile-1-1')),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    final selected = container.read(generationPreviewSelectionProvider);
    expect(find.byKey(const Key('gen-canvas-menu-save')), findsOneWidget);
    await capture(tester, 'restored-context-menu');
    await tester.tap(find.byKey(const Key('gen-canvas-menu-save')));
    await tester.pumpAndSettle();
    expect(events, contains('onSaveImage(1-1)'));
    expect(container.read(generationPreviewSelectionProvider), selected);
    await tester.tap(
      find.byKey(const Key('gen-tile-1-1')),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gen-canvas-menu-delete')));
    await tester.pumpAndSettle();
    expect(events, contains('onDeleteImages([1-1])'));
  });
  for (final simple in [false, true]) {
    testWidgets('${simple ? '简单模式' : '无限画布'}正中央焦点图右击显示菜单且指向本图', (tester) async {
      publish(ImageGenerationState(history: [image(1)]));
      await container
          .read(simpleOutputViewerNotifierProvider.notifier)
          .setSimple(simple);
      await pump(tester);
      final target = find.byKey(const Key('gen-tile-1-0'));
      final center = tester.getCenter(find.byKey(const Key('gen-canvas')));
      expect(tester.getRect(target).contains(center), isTrue);
      final selected = container.read(generationPreviewSelectionProvider);
      await tester.tapAt(center, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gen-canvas-menu-copy')), findsOneWidget);
      expect(events, isEmpty);
      expect(container.read(generationPreviewSelectionProvider), selected);
      await capture(
        tester,
        simple ? 'simple-center-menu' : 'canvas-center-menu',
      );
      await tester.tap(find.byKey(const Key('gen-canvas-menu-copy')));
      await tester.pumpAndSettle();
      expect(events, ['onCopyImage(1-0)']);
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('gen-canvas'))) +
            const Offset(20, 100),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gen-canvas-menu-copy')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('切换画布模式后右键保持目标图，生成槽不会弹图片菜单', (tester) async {
    publish(loading(2).copyWith(history: [image(1)]));
    await pump(tester);
    for (final simple in [false, true, false]) {
      await container
          .read(simpleOutputViewerNotifierProvider.notifier)
          .setSimple(simple);
      container.read(generationHistoryActionsProvider).focusTile('1-0');
      await tester.pumpAndSettle();
      await waitForMountedAtlas(tester);
      await tester.tap(
        find.byKey(const Key('gen-tile-1-0')),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gen-canvas-menu-copy')), findsOneWidget);
      await tester.tap(find.byKey(const Key('gen-canvas-menu-copy')));
      await tester.pumpAndSettle();
      container.read(generationHistoryActionsProvider).focusBatch('run:2');
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('gen-tile-slot:run:2:0')),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gen-canvas-menu-copy')), findsNothing);
    }
    expect(events, List.filled(3, 'onCopyImage(1-0)'));
    expect(tester.takeException(), isNull);
  });
  testWidgets('生成期间右键禁用派生入口，保留成图保存和查看', (tester) async {
    publish(loading(2).copyWith(history: [image(1)]));
    await pump(tester);
    container.read(generationHistoryActionsProvider).focusBatch('run:1');
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('gen-tile-1-0')),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gen-canvas-menu-edit-group')));
    await tester.pumpAndSettle();
    final disabled = tester.widget<UiPressable>(
      find.byKey(const Key('gen-canvas-menu-variations')),
    );
    expect(disabled.onTap, isNull);
    expect(
      tester
          .widget<UiPressable>(find.byKey(const Key('gen-canvas-menu-save')))
          .onTap,
      isNotNull,
    );
    await tester.ensureVisible(
      find.byKey(const Key('gen-canvas-menu-variations')),
    );
    await tester.tap(find.byKey(const Key('gen-canvas-menu-variations')));
    await tester.pumpAndSettle();
    expect(events.where((event) => event.startsWith('onVariations')), isEmpty);
  });
  testWidgets('失败快照仍渲染原图片与状态标签，双击可查看，派生保存禁用', (tester) async {
    final failed = GeneratedImage(
      id: 'failed',
      bytes: bytes,
      width: 512,
      height: 768,
      generationRunId: 1,
      kind: GeneratedImageKind.failedStreamSnapshot,
    );
    publish(ImageGenerationState(history: [failed]));
    await pump(tester);
    final target = find.byKey(const Key('gen-tile-failed'));
    expect(
      find.descendant(of: target, matching: find.byType(Image)),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('canvas-failed-snapshot:failed')),
      findsOneWidget,
    );
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(events, contains('onOpenViewer(failed)'));
    await tester.tap(target, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    for (final key in ['save', 'copy', 'img2img']) {
      expect(
        tester
            .widget<UiPressable>(find.byKey(Key('gen-canvas-menu-$key')))
            .onTap,
        isNull,
      );
    }
    await tester.tap(find.byKey(const Key('gen-canvas-menu-edit-group')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<UiPressable>(
            find.byKey(const Key('gen-canvas-menu-variations')),
          )
          .onTap,
      isNull,
    );
    await capture(tester, 'failed-frame-retained');
  });
  for (final language in ['zh', 'en', 'ja', 'ko', 'zh_TW']) {
    for (final dark in [false, true]) {
      testWidgets('$language ${dark ? 'dark' : 'light'} 图片菜单双快捷按钮、详情下删除及分层', (
        tester,
      ) async {
        publish(ImageGenerationState(history: [image(1)]));
        await pump(tester, language: language, dark: dark);
        await tester.tap(
          find.byKey(const Key('gen-tile-1-0')),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        final save = tester.getRect(
          find.byKey(const Key('gen-canvas-menu-save')),
        );
        final copy = tester.getRect(
          find.byKey(const Key('gen-canvas-menu-copy')),
        );
        final detail = tester.getRect(
          find.byKey(const Key('gen-canvas-menu-viewer')),
        );
        final trash = find.byKey(const Key('gen-canvas-menu-delete'));
        expect(save.top, closeTo(copy.top, .001));
        expect(save.right, lessThan(copy.left));
        expect(tester.getRect(trash).top, closeTo(detail.bottom, .001));
        expect(
          find.descendant(
            of: trash,
            matching: find.byIcon(Icons.delete_outline),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('gen-canvas-menu-edit')), findsNothing);
        expect(find.byKey(const Key('gen-canvas-menu-reveal')), findsNothing);
        final colors = tester.element(trash).ui;
        expect(
          tester
              .widget<Text>(
                find.descendant(of: trash, matching: find.byType(Text)),
              )
              .style
              ?.color,
          colors.error,
        );
        final surface = find.byKey(const Key('image-action-menu'));
        expect(
          tester.widget<UiPopoverSurface>(surface).color ?? colors.raised,
          colors.raised,
        );
        final viewer = find.byKey(const Key('gen-canvas-menu-viewer'));
        expect(tester.getSize(viewer).height, 34);
        expect(
          tester
              .widget<Text>(
                find.descendant(of: viewer, matching: find.byType(Text)),
              )
              .style
              ?.fontWeight,
          FontWeight.w400,
        );
        await capture(
          tester,
          'compact-menu-$language-${dark ? 'dark' : 'light'}',
        );
        final menuRect = tester.getRect(surface);
        expect(save.top - menuRect.top, closeTo(6, .001));
        expect(save.left - menuRect.left, closeTo(8, .001));
        expect(menuRect.right - copy.right, closeTo(8, .001));
        expect(copy.left - save.right, closeTo(4, .001));
        await tester.tap(find.byKey(const Key('gen-canvas-menu-edit-group')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('gen-canvas-menu-inpaint')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('gen-canvas-menu-upscale')),
          findsOneWidget,
        );
        await capture(tester, 'edit-menu-$language-${dark ? 'dark' : 'light'}');
        await tester.tap(find.byKey(const Key('gen-canvas-menu-edit')));
        await tester.pumpAndSettle();
        expect(events, ['onEditImage(1-0)']);
        expect(find.byKey(const Key('image-action-menu')), findsNothing);
        await tester.tap(
          find.byKey(const Key('gen-tile-1-0')),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        final more = find.byKey(const Key('gen-canvas-menu-more-group'));
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('image-action-submenu')),
            matching: find.byType(UiPressable),
          ),
          findsNWidgets(3),
        );
        for (final key in ['precise-library', 'reveal', 'krita']) {
          expect(find.byKey(Key('gen-canvas-menu-$key')), findsOneWidget);
        }
        expect(
          find.byKey(const Key('gen-canvas-menu-block-library')),
          findsNothing,
        );
        await capture(tester, 'more-menu-$language-${dark ? 'dark' : 'light'}');
        await tester.tap(find.byKey(const Key('gen-canvas-menu-reveal')));
        await tester.pumpAndSettle();
        expect(events, ['onEditImage(1-0)', 'onReveal(1-0)']);
        expect(find.byKey(const Key('image-action-menu')), findsNothing);
        await tester.tap(
          find.byKey(const Key('gen-tile-1-0')),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        final quickButtons = [save, copy];
        expect(await menuFills(tester, quickButtons), [
          colors.raised,
          colors.raised,
        ], reason: 'Quick actions blend into the menu until hovered.');
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        for (var index = 0; index < quickButtons.length; index++) {
          await mouse.moveTo(quickButtons[index].center);
          await tester.pumpAndSettle();
          expect(await menuFills(tester, quickButtons), [
            for (var i = 0; i < quickButtons.length; i++)
              i == index ? colors.control : colors.raised,
          ]);
          await capture(
            tester,
            'compact-menu-hover-$index-$language-${dark ? 'dark' : 'light'}',
          );
        }
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(await menuFills(tester, quickButtons), [
          colors.raised,
          colors.raised,
        ]);
        expect(tester.takeException(), isNull);
      });
      testWidgets('$language ${dark ? 'dark' : 'light'} 生成文案实绘和布局', (
        tester,
      ) async {
        publish(loading(2, count: 2));
        await pump(tester, fullPage: true, language: language, dark: dark);
        expect(find.byKey(const Key('canvas-inflight-tip')), findsNWidgets(2));
        expect(deck.generatingDraws, 2);
        for (final element in find.byType(CanvasGeneratingContent).evaluate()) {
          final widget = element.widget as CanvasGeneratingContent;
          final text = widget.tip!.text(element.l10n);
          expect(
            find.descendant(
              of: find.byWidget(widget),
              matching: find.text(text),
            ),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
        await capture(tester, 'tips-$language-${dark ? 'dark' : 'light'}');
      });
    }
  }
  for (final language in ['zh', 'en', 'ja', 'ko', 'zh_TW']) {
    for (final dark in [false, true]) {
      testWidgets('$language ${dark ? 'dark' : 'light'} 新页面完整挂载与缩窄', (
        tester,
      ) async {
        publish(ImageGenerationState(history: [image(1), image(1, 1)]));
        await pump(tester, fullPage: true, language: language, dark: dark);
        bars();
        expectPanelBackdropAligned(tester);
        tester.view.physicalSize = const Size(1280, 850);
        await tester.pumpAndSettle();
        final viewport = tester.getRect(find.byKey(const Key('gen-canvas')));
        expectPanelBackdropAligned(tester);
        final info = tester.getRect(find.byKey(const Key('gen-bar-info')));
        expect(viewport.contains(info.center), isTrue);
        expect(tester.takeException(), isNull);
        await capture(tester, '$language-${dark ? 'dark' : 'light'}-narrow');
      });
    }
  }
}
