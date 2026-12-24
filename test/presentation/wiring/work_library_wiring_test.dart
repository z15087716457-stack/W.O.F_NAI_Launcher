import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import '../../fixtures/offline_text_window.dart';
import '../../fixtures/branch_game.dart';
import '../../helpers/agent_data_reader.dart';
import '../../helpers/fake_local_gallery_service.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import '../../helpers/drop_session_fixture.dart';
import 'package:mocktail/mocktail.dart' show Mock;
import 'package:super_drag_and_drop/super_drag_and_drop.dart'
    show
        DragItemWidget,
        DragItemRequest,
        DragSession,
        DropRegion,
        DropOperation;
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/presentation/wiring/floating_resource_drag.dart';
import 'package:nai_launcher/data/services/game_tasks.dart';
import 'package:nai_launcher/presentation/providers/game_workshop/game_task_provider.dart';
import 'dart:io';
import 'package:nai_launcher/presentation/wiring/text_studio_wiring.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_character_workbench.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_codex_assets_views.dart'
    show showSoundImport;
import 'package:nai_launcher/presentation/wiring/world_shelf_wiring.dart';
import 'package:nai_launcher/presentation/wiring/game_sounds_wiring.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/game_sounds.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/opening_editor.dart';
import 'package:nai_launcher/presentation/wiring/story_artist_wiring.dart';
import 'package:nai_launcher/presentation/wiring/story_exchange_wiring.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/art_desk.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/design_contract.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_popover.dart';
import 'package:nai_launcher/presentation/wiring/art_desk_wiring.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent, kSecondaryMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/creation_statistics.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_slider.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_soundscape_engine.dart'
    show
        textSoundscapeControllerProvider,
        textSoundscapeBackendProvider,
        NoopTextSoundscapeBackend;
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/game_designer.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';
import 'package:nai_launcher/presentation/providers/work_library_provider.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_studio_provider.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/creation_statistics/creation_view.dart';
import 'package:nai_launcher/presentation/ui/work_library/reading_view.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_filmstrip.dart';
import 'package:nai_launcher/presentation/ui/work_library/jacket.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/wiring/game_program_viewport.dart';
import 'package:nai_launcher/presentation/wiring/game_workshop_wiring.dart';
import 'package:nai_launcher/presentation/wiring/game_examples.dart';
import 'package:nai_launcher/presentation/wiring/game_exchange_wiring.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/game_designer_wiring.dart';
import 'package:nai_launcher/presentation/wiring/text_navigation.dart';
import 'package:nai_launcher/presentation/wiring/work_library_wiring.dart';
import 'package:nai_launcher/presentation/widgets/navigation/integrated_title_bar.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart'
    show WindowChromeScope;
import '../../helpers/studio_capture_fonts.dart';
import '../../helpers/generation_drop_platform.dart';
import '../../helpers/uiux_frontend_capture.dart';

class _ReferencePicker extends FilePicker {
  _ReferencePicker(this.file);
  final File file;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    return FilePickerResult([
      PlatformFile(
        path: file.path,
        name: file.uri.pathSegments.last,
        size: file.lengthSync(),
      ),
    ]);
  }
}

class _GalleryDrag extends Mock implements DragSession {}

class _PreviewBackend extends NoopTextSoundscapeBackend {
  @override
  Future<Duration?> playPreview({
    required String sourcePath,
    required bool isFilePath,
    required bool loop,
    double volume = .85,
  }) async => const Duration(seconds: 2);
}

void main() {
  late Uint8List searail;
  Uint8List? packageBytes;
  String? packageName;
  late Directory root;
  late FakeLocalGalleryService photos;
  late WorkLibraryService library;
  late TextStudioStorageService storage;
  late WritingStudioService writing;
  late ProviderContainer providers;
  const boundary = Key('library-capture');
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    prepareGenerationDropTestPlatform();
    await loadStudioCaptureFonts();
    searail = (await rootBundle.load(
      'assets/channel_thumbs/searail.webp',
    )).buffer.asUint8List();
    await (FontLoader(
      'Noto Serif SC',
    )..addFont(rootBundle.load('assets/fonts/NotoSerifSC.ttf'))).load();
    await (FontLoader(
      'Cormorant Garamond',
    )..addFont(rootBundle.load('assets/fonts/CormorantGaramond.ttf'))).load();
  });
  GameTaskRunner? branchRunner;
  String? bookData, storyFile, storySave;

  setUp(() async {
    branchRunner = null;
    photos = FakeLocalGalleryService([]);
    bookData = null;
    storyFile = storySave = null;
    packageBytes = null;
    packageName = null;
    root = await Directory.systemTemp.createTemp('wof-library-ui-');
    library = WorkLibraryService(Directory('${root.path}/library'));
    storage = TextStudioStorageService(rootDirProvider: () async => root);
    writing = WritingStudioService(dataRoot: Directory('${root.path}/writing'));
    providers = ProviderContainer(
      overrides: [
        ...offlineTextServices(library, storage, writing),
        textSoundscapeBackendProvider.overrideWithValue(_PreviewBackend()),
        galleryServiceProvider.overrideWith(
          () => FakeGalleryServiceNotifier(photos),
        ),
        gameTaskRunnerProvider.overrideWith(
          (ref, owner) =>
              (m, sys, body, stop) => branchRunner!(m, sys, body, stop),
        ),
        worldBookFilesProvider.overrideWithValue((
          open: () async => bookData,
          save: (title, content) async {
            bookData = content;
            return true;
          },
        )),
        storyFilesProvider.overrideWithValue((
          open: () async => storyFile,
          save: (name) async => storySave,
        )),
        gameFilesProvider.overrideWithValue((
          open: () async => packageBytes,
          save: (name, bytes) async {
            packageName = name;
            packageBytes = bytes;
            return true;
          },
        )),
        programSurfaceProvider.overrideWithValue(({
          required script,
          required settings,
          required state,
          required commit,
          chooseArtwork,
          trial,
        }) {
          final author = settings.isEmpty;
          return Center(
            child: TextButton(
              onPressed: () => commit((
                label: 'turn',
                state: author
                    ? {...state, 'target': 5}
                    : {...state, 'phase': 2},
              )),
              child: Text(
                author
                    ? 'edit ${state["target"]}'
                    : 'play ${settings["target"]} / ${state["phase"]}',
              ),
            ),
          );
        }),
      ],
    );
  });
  tearDown(() async {
    providers.dispose();
    library.close();
    // The final asynchronous cover decode may still hold an open image.
    // Retry only the transient Windows sharing violation, and verify cleanup.
    for (var attempt = 0; await root.exists(); attempt++) {
      try {
        await root.delete(recursive: true);
      } on FileSystemException catch (e) {
        if (!Platform.isWindows || e.osError?.errorCode != 32 || attempt >= 8) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }
    expect(await root.exists(), isFalse);
  });

  Future<void> mount(
    WidgetTester tester, {
    bool books = true,
    bool workshop = false,
    Widget? child,
    bool dark = true,
    String lang = 'zh',
    bool animated = false,
    // Match the 1440 × 900 review, excluding the app's 48 px navigation rail.
    Size size = const Size(1392, 900),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: providers,
        child: MaterialApp(
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: dark ? GeistTheme.dark : GeistTheme.light,
          builder: (_, view) => RepaintBoundary(key: boundary, child: view),
          home: Scaffold(
            body:
                child ??
                (workshop
                    ? const GameWorkshopWiring()
                    : WorkLibraryWiring(books: books)),
          ),
        ),
      ),
    );
    if (animated) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
    } else {
      await tester.pumpAndSettle();
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    // File and codec work runs on the engine clock. pumpAndSettle by itself
    // can return before even the first frame of an illustration is decoded.
    bool ready() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .every((image) => image.image != null);
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    if (const {'game-play', 'game-editor', 'book-appearance'}.contains(name)) {
      expect(find.byType(RawImage), findsWidgets);
      expect(ready(), isTrue);
    }
    await captureUiuxRegion(
      tester,
      find.byKey(boundary),
      name,
      Offset.zero & tester.view.physicalSize,
    );
  }

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> checkWidths(WidgetTester tester, String page) async {
    final initial = tester.view.physicalSize;
    for (final width in [385, 1090, 1440]) {
      tester.view.physicalSize = Size(
        width.toDouble(),
        width == 385 ? 672 : 860,
      );
      await tester.pumpAndSettle();
      await shot(tester, '$page-$width');
      expect(tester.takeException(), isNull, reason: '$page at $width');
    }
    tester.view.physicalSize = initial;
    await tester.pumpAndSettle();
  }

  Future<void> waitFor(
    WidgetTester tester,
    bool Function() done, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final clock = Stopwatch()..start();
    while (!done() && clock.elapsed < timeout) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(done(), isTrue);
    await tester.pumpAndSettle();
  }

  Future<void> drain(WidgetTester tester) async {
    for (var i = 0; i < 200 && storage.saveStatus.value.saving; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(storage.saveStatus.value, (saving: false, failed: ''));
  }

  // The game designer and RP welcome illustrations keep animating while open.
  Future<void> interact(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
  }

  testWidgets(
    'standard RP creates a reusable opening and starts it with the chosen engine',
    (tester) async {
      final controller = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(controller.ensureLoaded);
      final novel = controller.saveCustomScenario(
        mode: TextStoryMode.story,
        title: '小说草稿',
        opening: '序章',
      );
      final page = providers.read(textStudioSubPageProvider.notifier);
      page.state = TextStudioSubPage.games;
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
      );
      await interact(tester, find.text('标准 RP').first);
      await drain(tester);
      Finder k(String key) => find.byKey(Key(key));
      Future<void> press(String key) => interact(tester, k(key));
      final editor = k('rp-opening-editor');
      final fields = find.descendant(
        of: editor,
        matching: find.byType(EditableText),
      );
      await press('rp-open-openings');
      expect(k('scenario-preview-${novel.id}'), findsNothing);
      await interact(tester, find.text('新建开局'));
      expect(page.state, TextStudioSubPage.stories);
      expect(find.text('小说续写'), findsNothing);
      expect(find.text('保存并选用'), findsOneWidget);
      await shot(tester, 'rp-new-opening');
      await press('opening-icon-field');
      await press('opening-icon-moon');
      await press('opening-engine-thirdParty');
      await tester.enterText(fields.first, '月台');
      await tester.enterText(fields.last, '钟响了。');
      await press('opening-add-line');
      await tester.enterText(fields.last, '下雪了。');
      await press('opening-line-menu');
      await interact(tester, find.text('设为默认'));
      await shot(tester, 'rp-opening-pi');
      await press('opening-save');
      expect(editor, findsNothing);
      expect(page.state, TextStudioSubPage.stories);
      final story = controller.state.activeStory!;
      expect(story.mode, TextStoryMode.adventure);
      expect(story.engine, TextStoryEngine.thirdParty);
      expect(story.blocks.first.activeText, '下雪了。');
      await drain(tester);
      final data = (await tester.runAsync(storage.loadAll))!;
      expect(data.customScenarios.any((t) => t.id == novel.id), isTrue);
      final created = data.customScenarios.singleWhere((t) => t.title == '月台');
      expect(created.allOpenings, ['下雪了。', '钟响了。']);
      expect(created.icon, 'moon');
      expect(created.preferredEngine, TextStoryEngine.thirdParty);
      expect(created.supportsOfficialNai, isTrue);
    },
  );

  testWidgets(
    'standard RP can reuse an adventure on a small screen without Pi',
    (tester) async {
      final controller = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(controller.ensureLoaded);
      final source = controller.createStory(
        mode: TextStoryMode.adventure,
        title: '灯塔',
        opening: '海面上升起一座城。',
        engine: TextStoryEngine.officialNai,
      );
      await drain(tester);
      await mount(
        tester,
        child: const SizedBox.shrink(),
        dark: false,
        size: const Size(385, 568),
      );
      final result = showOpeningEditor(
        tester.element(find.byType(Scaffold)),
        stories: [source],
        hasThirdParty: false,
      );
      await tester.pumpAndSettle();
      Finder k(String key) => find.byKey(Key(key));
      Future<void> press(String key) async {
        await tester.ensureVisible(k(key));
        await click(tester, k(key));
      }

      await press('opening-fill');
      await press('opening-source-${source.id}');
      await shot(tester, 'rp-opening-small');
      expect(find.text(source.title), findsOneWidget);
      await press('opening-engine-thirdParty');
      expect(find.text('保存并选用'), findsNothing);
      await press('opening-engine-officialNai');
      await press('opening-more');
      await press('opening-section-2');
      await press('opening-allow-both');
      await shot(tester, 'rp-opening-settings');
      await press('opening-save');
      final created = (await result)!;
      expect(created.supportedEngines, [TextStoryEngine.officialNai]);
      expect(created.opening, source.blocks.first.activeText);
      expect(created.title, source.title);
    },
  );

  for (final lang in ['en', 'ja', 'ko']) {
    testWidgets(
      'standard RP opening keeps both engines and controls visible in $lang',
      (tester) async {
        await mount(tester, child: const SizedBox.shrink(), lang: lang);
        final result = showOpeningEditor(
          tester.element(find.byType(Scaffold)),
          stories: const [],
          hasThirdParty: true,
        );
        await tester.pumpAndSettle();
        Finder k(String key) => find.byKey(Key(key));
        await click(tester, k('opening-add-line'));
        for (final width in [540, 385]) {
          tester.view.physicalSize = Size(width.toDouble(), 620);
          await tester.pumpAndSettle();
          expect(k('opening-engine-officialNai').hitTestable(), findsOneWidget);
          expect(k('opening-engine-thirdParty').hitTestable(), findsOneWidget);
          expect(k('opening-next-line').hitTestable(), findsOneWidget);
          expect(k('opening-back').hitTestable(), findsOneWidget);
          await shot(tester, 'rp-opening-$lang-$width');
        }
        await click(tester, k('opening-back'));
        await click(
          tester,
          find.text(
            AppLocalizations.of(
              tester.element(find.byType(Scaffold)),
            )!.modelSettings_discard,
          ),
        );
        expect(await result, isNull);
      },
    );
  }

  testWidgets(
    'standard RP edits openings in place and scopes parameters to this story',
    (tester) async {
      final controller = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(controller.ensureLoaded);
      final saved = controller.saveCustomScenario(
        mode: TextStoryMode.adventure,
        title: '夜车',
        opening: '窗外的站台上没有人。',
        alternateOpenings: ['最后一班车刚刚离站。'],
        characterName: '列车员',
        boardBlueprint: '旅客名单',
        supportedEngines: const [
          TextStoryEngine.thirdParty,
          TextStoryEngine.officialNai,
        ],
      );
      final before = controller.state.stories.length;
      final page = providers.read(textStudioSubPageProvider.notifier);
      page.state = TextStudioSubPage.games;
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
      );
      await interact(tester, find.text('标准 RP').first);
      Finder k(String key) => find.byKey(Key(key));
      Future<void> press(String key) => interact(tester, k(key));
      expect(page.state, TextStudioSubPage.stories);
      await drain(tester);
      await press('rp-open-openings');
      await shot(tester, 'rp-openings');
      expect(find.text('自由开局'), findsOneWidget);
      await press('scenario-icon-${saved.id}');
      await shot(tester, 'rp-icon-picker');
      expect(
        tester.getTopLeft(k('opening-icon-train')).dx,
        greaterThan(tester.getTopRight(k('scenario-preview-${saved.id}')).dx),
      );
      await press('opening-icon-train');
      await shot(tester, 'rp-opening-icons');
      expect(
        controller.state.customScenarios
            .firstWhere((t) => t.id == saved.id)
            .icon,
        'train',
      );
      expect(
        find.descendant(
          of: k('scenario-preview-${saved.id}'),
          matching: find.textContaining('NAI'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: k('scenario-preview-${saved.id}'),
          matching: find.textContaining('Pi'),
        ),
        findsNothing,
      );
      await press('scenario-preview-${saved.id}');
      await shot(tester, 'rp-preview');
      await tester.tapAt(const Offset(60, 90));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      await press('rp-open-openings');
      final row = k('scenario-preview-${saved.id}');
      final edit = find.byTooltip('编辑开局').hitTestable();
      final title = find.descendant(of: row, matching: find.text('夜车'));
      final original = tester.getRect(title);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      Future<void> hover(Offset point) async {
        await mouse.moveTo(point);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
      }

      expect(edit, findsNothing);
      await hover(original.center);
      expect(edit, findsOneWidget);
      expect(tester.getRect(title), original);
      expect(tester.getCenter(edit).dy, tester.getCenter(row).dy);
      await shot(tester, 'rp-opening-hover');
      await hover(Offset.zero);
      expect(edit, findsNothing);
      await hover(tester.getCenter(k('scenario-icon-${saved.id}')));
      await hover(tester.getCenter(edit));
      await interact(tester, edit);
      await mouse.removePointer();
      expect(page.state, TextStudioSubPage.stories);
      await shot(tester, 'rp-editor');
      await press('opening-next-line');
      await tester.enterText(
        find
            .descendant(
              of: k('rp-opening-editor'),
              matching: find.byType(EditableText),
            )
            .last,
        '凌晨三点，列车停在海上。',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      await press('opening-back');
      expect(find.text('放弃未保存的修改？'), findsOneWidget);
      await interact(tester, find.text('取消').last);
      expect(page.state, TextStudioSubPage.stories);
      await tester.ensureVisible(k('opening-save'));
      await press('opening-save');
      final updated = controller.state.customScenarios.firstWhere(
        (s) => s.id == saved.id,
      );
      expect(updated.alternateOpenings, ['凌晨三点，列车停在海上。']);
      expect(updated.characterName, '列车员');
      expect(updated.boardBlueprint, '旅客名单');
      expect(updated.icon, 'train');
      expect(k('rp-opening-editor'), findsNothing);
      expect(page.state, TextStudioSubPage.stories);
      await drain(tester);
      await press('rp-open-openings');
      await press('scenario-preview-${saved.id}');
      await interact(tester, find.byKey(const Key('opening-next')));
      expect(find.textContaining('列车停在海上'), findsOneWidget);
      await interact(tester, find.text('以 Pi 开局'));
      expect(
        controller.state.activeStory!.blocks.first.activeText,
        contains('列车停在海上'),
      );
      expect(controller.state.stories, hasLength(before + 1));
      await press('rp-inspector');
      await interact(tester, find.text('参数'));
      await press('session-presets');
      expect(find.text('导入酒馆预设'), findsOneWidget);
      await shot(tester, 'rp-session-params');
      await press('preset-card-pi_deep_rp');
      expect(controller.state.activeStory!.params.presetId, 'pi_deep_rp');
      await press('session-presets');
      await interact(tester, find.text('另存为预设'));
      await tester.enterText(
        find.descendant(
          of: k('preset-name'),
          matching: find.byType(EditableText),
        ),
        '夜班',
      );
      await tester.pump();
      await press('save-session-preset');
      expect(
        controller.state.activeStory!.params.presetId,
        controller.state.customPresets.singleWhere((p) => p.name == '夜班').id,
      );
      await drain(tester);
    },
  );

  testWidgets(
    'RC1 project button opens below itself and keeps search separate',
    (tester) async {
      final controller = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(controller.ensureLoaded);
      final samples = workshopSamples(library);
      final ids = <String, String>{};
      final selectedExamples = samples.where(
        (s) => const {'候月台', '十三楼怪谈'}.contains(s.name),
      );
      expect(selectedExamples.length, 2);
      for (final sample in selectedExamples) {
        final game = (await tester.runAsync(sample.open))!;
        ids[game.title] = game.id;
        library.saveDraft(game);
      }
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.workshop;
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
      );
      await interact(tester, find.byKey(const Key('stage-projects')));
      await interact(tester, find.byKey(const Key('stage-legacy')));
      final button = find.byKey(const Key('game-project-button'));
      final menu = find.byKey(const Key('game-project-menu'));
      await interact(tester, button);
      expect(
        tester.getRect(menu).top,
        closeTo(tester.getRect(button).bottom + 6, 1),
      );
      expect(tester.getSize(menu).width, tester.getSize(button).width);
      expect(find.text('开局模板'), findsOneWidget);
      await shot(tester, 'workshop-menu');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(menu, findsNothing);
      await interact(tester, button);
      await tester.tapAt(const Offset(450, 330));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(menu, findsNothing);
      await interact(tester, button);
      final name =
          find
              .descendant(of: button, matching: find.text('候月台'))
              .evaluate()
              .isEmpty
          ? '候月台'
          : '十三楼怪谈';
      final other = find.descendant(of: menu, matching: find.text(name));
      await interact(tester, other);
      expect(
        find.descendant(of: button, matching: find.text(name)),
        findsOneWidget,
      );
      await interact(tester, find.byTooltip('搜索项目'));
      expect(find.text('搜索项目'), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      final agent = (await tester.runAsync(() async {
        final a = providers.read(gameDesignerControllerProvider(ids[name]!));
        await a.ready;
        return a;
      }))!;
      await interact(tester, find.text('设计师').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await shot(tester, 'workshop-designer');
      await interact(tester, find.text('设计师').first);
      await interact(tester, find.byTooltip('新建项目').first);
      expect(find.text('开局模板'), findsNothing);
      await shot(tester, 'workshop-start');
      expect(
        tester.getCenter(find.byKey(const Key('game-idea'))).dy,
        lessThan(450),
      );
      await tester.runAsync(agent.close);
      await drain(tester);
    },
  );

  testWidgets('external workshop switches preserve an unsent game idea', (
    tester,
  ) async {
    await mount(tester, workshop: true, animated: true);
    final binding = providers.read(workshopBufferProvider).active!;
    final idea = find.byKey(const Key('game-idea'));
    await tester.enterText(idea, '开往星港的末班列车');
    await tester.pump();
    final draft = GameProject.blank('砂海旅店');
    expect(library.saveDraft(draft), isTrue);
    binding.replace(draft);
    expect(binding.navigate(draft), isFalse);
    expect(binding.navigate(null), isFalse);
    await tester.pump();
    expect(find.text('开往星港的末班列车'), findsOneWidget);
    await tester.enterText(idea, '');
    expect(binding.navigate(draft), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(providers.read(gameProjectIdProvider), draft.id);
    expect(find.text('砂海旅店'), findsWidgets);
    expect(idea, findsNothing);
    expect(binding.focus(draft.id), isNotNull);
  });

  testWidgets(
    'RC6 workshop context shows a real breakdown and a small nonzero estimate',
    (tester) async {
      const model = (
        id: 'million',
        provider: 'local',
        providerName: '本机测试',
        name: '示例模型',
        window: 1000000,
        efforts: <String, String>{},
        effort: null,
      );
      final page = ProviderScope(
        overrides: [
          designerLaunchProvider.overrideWithValue(
            () async => (models: [model], selected: model),
          ),
        ],
        child: const GameWorkshopWiring(),
      );
      final trigger = find.byKey(const Key('workshop-context-trigger'));
      final base = estimateTextTokens(GameDesigner.instruction);
      await mount(tester, child: page);
      await click(tester, trigger);
      expect(find.text('<0.1%'), findsOneWidget);
      expect(find.text('$base / 1M'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.textContaining('附件'), findsNothing);
      expect(find.text('设计师指令'), findsOneWidget);
      final panel = find.byKey(const Key('workshop-context-usage'));
      expect(
        tester.getCenter(panel).dx,
        closeTo(tester.getCenter(trigger).dx, 1),
      );
      expect(
        tester.getBottomLeft(panel).dy,
        lessThan(tester.getTopLeft(trigger).dy),
      );
      await shot(tester, 'rc6-context');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      const prompt = '海风吹过山间的药庐。';
      await tester.enterText(find.byKey(const Key('game-idea')), prompt);
      await tester.pumpAndSettle();
      FilePicker? original;
      try {
        original = FilePicker.platform;
      } catch (_) {
        // No platform picker registered in the test process.
      }
      addTearDown(() {
        if (original != null) FilePicker.platform = original;
      });
      const reference = '山间药庐的委托人与每一份药方背后的故事大纲.md';
      final file = File('${root.path}/$reference')
        ..writeAsStringSync('附件内容' * 500);
      FilePicker.platform = _ReferencePicker(file);
      await tester.tap(find.byTooltip('添加参考资料'));
      await waitFor(tester, () => find.text(reference).evaluate().isNotEmpty);
      await click(tester, trigger);
      expect(find.text('附件 1'), findsOneWidget);
      expect(find.textContaining('资料按需读取'), findsOneWidget);
      await shot(tester, 'rc6-context-attachment');
      expect(
        find.text('${base + estimateTextTokens(prompt)} / 1M'),
        findsOneWidget,
      );
      expect(find.text('${estimateTextTokens(prompt)}'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await mount(
        tester,
        child: page,
        size: const Size(385, 620),
        dark: false,
        lang: 'en',
      );
      await click(tester, trigger);
      final area = tester.getRect(panel);
      expect(area.left, greaterThan(0));
      expect(area.right, lessThan(385));
      await shot(tester, 'rc6-context-light');
    },
  );

  testWidgets(
    'RC6 move the plot group and panels, keep story order on reopen',
    (tester) async {
      final game = apothecary()..world = GameWorld();
      final panel = game.addPanel('对讲机');
      library.saveDraft(game);
      final saved = library.draft(game.id);
      await mount(tester, workshop: true, size: const Size(1392, 1080));
      final intro = find.text('项目概览').first;
      final add = find.text('添加制作页');
      final plot = find.byKey(const Key('section-plot'));
      final world = find.byKey(const Key('section-world'));
      final rules = find.byKey(const Key('section-rules'));
      final custom = find.byKey(ValueKey('page-${panel.id}'));
      final yard = find.byKey(const ValueKey('page-yard'));
      final quiet = find.byKey(const ValueKey('page-quiet'));
      double y(Finder f) => tester.getTopLeft(f).dy;
      Future<void> drag(
        Finder row,
        Finder target, {
        bool after = false,
        bool capture = false,
      }) async {
        final start = tester.getTopLeft(row) + const Offset(62, 15);
        final dy = after ? tester.getBottomLeft(target).dy - 4 : y(target) + 4;
        final pointer = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await pointer.moveTo(Offset(start.dx, dy));
        await tester.pump();
        await pointer.moveTo(Offset(start.dx, dy + 1));
        await tester.pump();
        expect(find.byKey(const Key('page-insertion-line')), findsOneWidget);
        if (capture) await shot(tester, 'rc6-pages-moving');
        await pointer.up();
        await tester.pumpAndSettle();
      }

      final top = y(intro);
      await drag(custom, world);
      expect(y(custom), lessThan(y(world)));
      await click(tester, find.byTooltip('场景列表'));
      await drag(plot, custom, capture: true);
      expect(y(plot), lessThan(y(yard)));
      expect(y(yard), lessThan(y(quiet)));
      expect(y(quiet), lessThan(y(custom)));
      await drag(quiet, yard);
      await drag(world, rules, after: true);
      expect(y(intro), top);
      expect(y(world), lessThan(y(add)));
      await shot(tester, 'rc6-pages');
      expect(
        library.draft(game.id).encode(draft: true),
        saved.encode(draft: true),
      );
      expect(library.draft(game.id).revision, saved.revision);
      await tester.pumpWidget(const SizedBox());
      await mount(tester, workshop: true, size: const Size(1392, 1080));
      await click(tester, find.byTooltip('场景列表'));
      final order = [intro, plot, quiet, yard, custom, rules, world, add];
      for (var i = 1; i < order.length; i++) {
        expect(y(order[i - 1]), lessThan(y(order[i])), reason: 'index $i');
      }
      expect(
        library.pageOrder(library.projectFiles(GameProject.blank('另一个项目'))),
        isEmpty,
      );
    },
  );

  testWidgets('Workshop effort menu follows the hovered row after scrolling', (
    tester,
  ) async {
    final models = <DesignModel>[
      for (var i = 0; i < 11; i++)
        (
          id: '$i',
          provider: 'local',
          providerName: 'OpenCode Go',
          name: i == 10 ? 'GLM-5.3' : '示例模型 $i',
          window: 65536,
          efforts: i == 9
              ? <String, String>{}
              : {'low': 'Low', 'high': 'High', 'max': 'Max'},
          effort: i == 9 ? null : 'low',
        ),
    ];
    final page = ProviderScope(
      overrides: [
        designerLaunchProvider.overrideWithValue(
          () async => (models: models, selected: models.first),
        ),
      ],
      child: const GameWorkshopWiring(),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    final flyout = find.byKey(const Key('design-efforts'));
    final last = find.text('GLM-5.3');
    final menu = find.ancestor(
      of: last,
      matching: find.byType(UiPopoverSurface),
    );
    Future<void> move(Offset point) async {
      await mouse.moveTo(point);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
    }

    for (final narrow in [false, true]) {
      await mount(
        tester,
        child: page,
        dark: !narrow,
        animated: true,
        size: narrow ? const Size(385, 590) : const Size(1392, 900),
      );
      await interact(tester, find.text(narrow ? 'GLM-5.3' : '示例模型 0'));
      expect(flyout, findsNothing);
      final list = find
          .descendant(of: menu, matching: find.byType(Scrollable))
          .first;
      final scroll = tester.state<ScrollableState>(list).position;
      expect(scroll.maxScrollExtent, greaterThan(0));
      await move(tester.getCenter(find.text('示例模型 4')));
      expect(flyout, findsOneWidget);
      final initialTop = tester.getTopLeft(flyout).dy;
      scroll.jumpTo(14);
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(flyout).dy, closeTo(initialTop - 14, 1));
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      await tester.pump();
      final main = tester.getRect(menu);
      final point = tester.getCenter(last.last);
      await move(point);
      final sub = tester.getRect(flyout);
      expect(tester.getRect(menu), main);
      expect(sub.top, lessThan(point.dy));
      expect(sub.bottom, greaterThan(point.dy));
      expect(sub.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));
      expect(sub.left, greaterThanOrEqualTo(0));
      expect(sub.right, lessThanOrEqualTo(tester.view.physicalSize.width));
      final edge = narrow ? main.left : main.right;
      final near = narrow ? sub.right : sub.left;
      expect(near - edge, closeTo(narrow ? -6 : 6, 1));
      await move(Offset((edge + near) / 2, point.dy));
      await move(Offset(sub.center.dx, point.dy));
      expect(flyout, findsOneWidget);
      await shot(tester, narrow ? 'efforts-left' : 'efforts-right');
      await move(tester.getCenter(find.text('示例模型 9')));
      expect(flyout, findsNothing);
      expect(tester.getRect(menu), main);
      await move(point);
      if (!narrow) {
        await interact(
          tester,
          find.descendant(of: flyout, matching: find.text('Max')),
        );
        expect(flyout, findsNothing);
        expect(find.text('Max'), findsOneWidget);
        expect(last, findsOneWidget);
      } else {
        tester.view.physicalSize = const Size(385, 360);
        await tester.pump();
        await tester.pump();
        expect(tester.getBottomLeft(flyout).dy, lessThanOrEqualTo(356));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(flyout, findsNothing);
        expect(menu, findsNothing);
      }
      await move(Offset.zero);
    }
    await mouse.removePointer();
  });

  testWidgets(
    'A21 drawer keeps the RP prompt private and returns candidates to the original node',
    (tester) async {
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      final story = ctrl.createStory(
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: '末班船',
        opening: '码头最后一盏灯亮了。',
      );
      final block = story.blocks.single;
      var studio = 0;
      await mount(
        tester,
        child: Consumer(
          builder: (context, ref, _) => Center(
            child: TextButton(
              onPressed: () =>
                  openStoryArt(context, ref, block.id, () => studio++),
              child: const Text('取景入口'),
            ),
          ),
        ),
      );
      await click(tester, find.text('取景入口'));
      await tester.enterText(
        find.byKey(const Key('plate-prompt')),
        '近景，信封背面的火漆。',
      );
      await click(tester, find.byKey(const Key('plate-request')));
      await drain(tester);
      expect(studio, 1);
      final req = library.artBriefs().single;
      expect(req.note, '近景，信封背面的火漆。');
      final a = (await tester.runAsync(() => library.storeArtwork(searail)))!;
      final b = (await tester.runAsync(
        () async => library.storeArtwork(
          (await rootBundle.load(
            'assets/channel_thumbs/lanterndrift.webp',
          )).buffer.asUint8List(),
        ),
      ))!;
      for (final hash in [a, b]) {
        library.reviseArt(req.id, (j) => j.offer(hash));
        library.deliverArt({req.id: hash});
      }
      await click(tester, find.text('取景入口'));
      await click(tester, find.byKey(const Key('plate-pick-1')));
      await click(tester, find.byKey(const Key('plate-pick-0')));
      await shot(tester, 'rp-artist');
      await checkWidths(tester, 'rp-artist');
      await click(tester, find.byKey(const Key('plate-adopt')));
      await drain(tester);
      final result = ctrl.state.activeStory!;
      expect(result.blocks, hasLength(1));
      expect(result.albumEntries.map((e) => e.illustration!.imagePath), [
        library.artwork(b).path,
        library.artwork(a).path,
      ]);
      expect(result.blocks.single.illustration, isNull);
      expect(result.toJson().toString(), isNot(contains('火漆')));
      expect(library.artBriefs(), isEmpty);
      expect(studio, 1);
    },
  );
  testWidgets('A04 isolate an unreadable draft in the workshop and art tray', (
    tester,
  ) async {
    final good = GameProject.blank('回声谷');
    final bad = GameProject.blank('旧手稿');
    for (final project in [good, bad]) {
      library.saveDraft(project);
      library.requestArt(
        GameArtBrief(
          project: project.id,
          name: '封面',
          width: 600,
          height: 900,
          role: ArtRole.cover,
        ),
      );
    }
    final db = sqlite3.open('${root.path}/library/library.sqlite');
    db.execute('UPDATE game_draft SET content=? WHERE id=?', ['{', bad.id]);
    db.dispose();
    await mount(tester, workshop: true);
    expect(find.text('部分草稿无法打开'), findsOneWidget);
    expect(find.text(bad.id), findsOneWidget);
    await shot(tester, 'recovery-draft');
    await checkWidths(tester, 'recovery-draft');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('部分草稿无法打开'), findsNothing);
    expect(find.text(good.title), findsWidgets);
    await mount(
      tester,
      child: Builder(
        builder: (context) => Align(
          alignment: Alignment.bottomCenter,
          child: ArtTray(
            active: bad.id,
            desk: artDesk(context, library, onCanvas: true),
          ),
        ),
      ),
    );
    await click(tester, find.byKey(const Key('art-tray')));
    expect(find.text(good.title), findsOneWidget);
    await click(tester, find.text(good.title));
    expect(find.text(bad.title), findsNothing);
    expect(library.artBriefs(bad.id).single.name, '封面');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'A20 gallery multi-selection and delayed drops stay on the original brief',
    (tester) async {
      final a = GameProject.blank('潮声录'), b = GameProject.blank('山间小记');
      library.saveDraft(a);
      library.saveDraft(b);
      final cover = GameArtBrief(
        project: a.id,
        name: '潮声录 · 封面',
        width: 900,
        height: 1350,
        role: ArtRole.cover,
        note: '远海落日，预留上方书名。',
      );
      final second = GameArtBrief(
        project: b.id,
        name: '海报',
        width: 600,
        height: 900,
        role: ArtRole.cover,
      );
      library.requestArt(cover);
      library.requestArt(second);
      GameArtBrief read() => library.artBriefs(a.id).single;
      final x = File('${root.path}/东海.png'), y = File('${root.path}/南岸.png');
      final sky = (await rootBundle.load(
        'assets/works/print7.jpg',
      )).buffer.asUint8List();
      final third = (await rootBundle.load(
        'assets/works/radio.png',
      )).buffer.asUint8List();
      final ids = await tester.runAsync(() async {
        final xPixels = gameArtworkPixels(searail),
            yPixels = gameArtworkPixels(sky);
        await x.writeAsBytes(xPixels);
        await y.writeAsBytes(yPixels);
        return [
          for (final pixels in [xPixels, yPixels, gameArtworkPixels(third)])
            sha256.convert(pixels).toString(),
        ];
      });
      final active = ValueNotifier(a.id);
      addTearDown(active.dispose);
      await mount(
        tester,
        child: Stack(
          children: [
            FloatingResourceDrag.gallery(
              record: LocalImageRecord(
                path: x.path,
                size: x.lengthSync(),
                modifiedAt: DateTime(2026),
              ),
              selectedPaths: [x.path, y.path],
              child: Image.memory(searail, width: 170),
            ),
            ValueListenableBuilder(
              valueListenable: active,
              builder: (context, id, _) => Align(
                alignment: Alignment.bottomCenter,
                child: ArtTray(
                  active: id,
                  desk: artDesk(context, library, onCanvas: true),
                ),
              ),
            ),
          ],
        ),
      );
      final drag = tester.widget<DragItemWidget>(find.byType(DragItemWidget));
      final item = await drag.dragItemProvider(
        DragItemRequest(location: Offset.zero, session: _GalleryDrag()),
      );
      final hold = HeldDropReader(bytes: third);
      final selected = FixtureDropSession([
        AgentFixtureDataReader(fileUri: x.uri),
        hold,
      ]);
      (selected.items.first as FixtureDropItem).localData = item!.localData;
      DropRegion target(Finder source) => tester.widget<DropRegion>(
        find.ancestor(of: source, matching: find.byType(DropRegion)).first,
      );
      final tray = target(find.byKey(const Key('art-tray')));
      expect(await tray.onDropOver(selected.over()), DropOperation.none);
      await tester.pumpAndSettle();
      expect(read().candidates, isEmpty);
      final drop = target(find.byKey(ValueKey('art-card-${cover.id}')));
      expect(await drop.onDropOver(selected.over()), DropOperation.copy);
      await tester.pumpAndSettle();
      await shot(tester, 'art-hover');
      await tester.runAsync(() async {
        await drop.onPerformDrop(selected.perform());
        hold.callbackReturned = true;
      });
      active.value = b.id;
      await tester.pumpAndSettle();
      hold.release.complete();
      await waitFor(tester, () => read().candidates.length == 3);
      for (final id in ids!) {
        expect(library.artwork(id).existsSync(), isTrue);
      }
      expect(read().candidates, ids);
      expect(read().references, isEmpty);
      expect(read().delivered, isNull);
      expect(library.artBriefs(b.id).single.candidates, isEmpty);
      expect(library.draft(a.id).jacket, isEmpty);
      active.value = a.id;
      await tester.pumpAndSettle();
      await click(tester, find.byKey(ValueKey('art-card-${cover.id}')));
      await shot(tester, 'art-multi');
      await click(tester, find.byKey(ValueKey('art-pick-${ids.first}')));
      await click(tester, find.text('设为参考'));
      expect(read().references, [ids.first]);
      await click(tester, find.byKey(ValueKey('art-pick-${ids[1]}')));
      await click(tester, find.byKey(const Key('art-send')));
      expect(read().deliveries, [ids[1]]);
      expect(read().references, [ids.first]);
      expect(library.draft(a.id).jacket, isEmpty);
      expect(library.artBriefs(b.id).single.candidates, isEmpty);
      await shot(tester, 'art-delivery');
      await checkWidths(tester, 'art-delivery');
    },
  );

  testWidgets(
    'A20 art tray counts deliveries only, neutral fitting, actual scene and install',
    (tester) async {
      final p = GameProject.blank('夜航手记')..spoilerFree = true;
      final s = p.addScene('第七码头')..body = '银杏树下藏着药方。';
      library.saveDraft(p);
      final art = await tester.runAsync(() async {
        final sky = (await rootBundle.load(
          'assets/channel_thumbs/lanterndrift.webp',
        )).buffer.asUint8List();
        return (
          await library.storeArtwork(gameArtworkPixels(searail)),
          await library.storeArtwork(gameArtworkPixels(sky)),
        );
      });
      final b =
          GameArtBrief(
              project: p.id,
              name: '渡口 · 入夜',
              width: 1600,
              height: 900,
              role: ArtRole.backdrop,
              target: s.id,
              note: '暖灯在右，留出左侧的水面。',
            )
            ..offer(art!.$1)
            ..offer(art.$2);
      library.requestArt(
        GameArtBrief(
          project: p.id,
          name: '船票',
          width: 640,
          height: 640,
          role: ArtRole.resource,
        ),
      );
      library.requestArt(
        GameArtBrief(
          project: p.id,
          name: '夜航手记',
          width: 800,
          height: 1200,
          role: ArtRole.cover,
        ),
      );
      library.requestArt(b);
      await mount(
        tester,
        child: Builder(
          builder: (context) => Align(
            alignment: Alignment.bottomCenter,
            child: ArtTray(desk: artDesk(context, library)),
          ),
        ),
      );
      expect(find.text('0 / 3'), findsOneWidget);
      await click(tester, find.byKey(const Key('art-tray')));
      await click(tester, find.byKey(ValueKey('art-in-batch-${b.id}')));
      expect(find.text(b.name), findsNothing);
      expect(find.text(b.note), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(ValueKey('art-card-${b.id}')),
          matching: find.byType(Image),
        ),
        findsNothing,
      );
      await shot(tester, 'art-tray');
      await click(tester, find.byKey(const Key('art-batch')));
      expect(find.text('1 / 3'), findsOneWidget);
      expect(library.draft(p.id).scenes.single.art, isNull);
      await mount(tester, workshop: true);
      await click(tester, find.byKey(const Key('art-open')));
      expect(find.text(s.body), findsNothing);
      expect(find.text(s.name), findsNothing);
      expect(find.text(b.name), findsNothing);
      expect(find.text(b.note), findsNothing);
      await shot(tester, 'art-private');
      await click(tester, find.byKey(const Key('art-reveal')));
      await shot(tester, 'art-layout');
      await tester.ensureVisible(find.byKey(const Key('art-compare')));
      await click(tester, find.byKey(const Key('art-compare')));
      await shot(tester, 'art-compare');
      expect(find.text(s.body), findsOneWidget);
      await shot(tester, 'art-fit');
      await checkWidths(tester, 'art-fit');
      expect(find.text(s.body), findsOneWidget);
      await click(tester, find.byKey(const Key('art-install')));
      expect(library.draft(p.id).scenes.first.art, art.$2);
      await click(tester, find.byKey(const Key('art-create')));
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('art-name')),
          matching: find.byType(EditableText),
        ),
        '印章',
      );
      await tester.pumpAndSettle();
      await shot(tester, 'art-create');
      await click(tester, find.byKey(const Key('art-new-confirm')));
      expect(library.artBriefs().first.name, '印章');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'A07 the world page uses live assets, filters, bulk editing and the same evaluator as play',
    (tester) async {
      final game = (await tester.runAsync(
        () => workshopSamples(
          library,
        ).singleWhere((s) => s.name == '十三楼怪谈').open(),
      ))!;
      library.saveDraft(game);
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      final before = ctrl.state.stories;
      await mount(tester, workshop: true);
      Future<void> tap(String key) => click(tester, find.byKey(ValueKey(key)));
      Future<void> close() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }

      await click(tester, find.text('世界与角色').first);
      expect(find.text('林夜'), findsOneWidget);
      await shot(tester, 'world-home');
      await tester.runAsync(() async {
        await providers.read(gameDesignerControllerProvider(game.id)).ready;
      });
      await click(tester, find.text('设计师').first);
      await shot(tester, 'world-designer');
      await click(tester, find.text('设计师').first);
      await checkWidths(tester, 'world-home');
      await tap('world-card-lin');
      await shot(tester, 'world-form');
      await checkWidths(tester, 'world-form');
      await tap('world-tab-rules');
      await shot(tester, 'world-rules');
      await checkWidths(tester, 'world-rules');
      await tap('world-tab-art');
      await tap('world-art');
      await shot(tester, 'world-pics');
      await close();
      await tap('world-tab-profile');
      const notes = {
        'identity': '夜班管理员，认识每一个住户。',
        'tone': '说话很轻，习惯用姓称呼对方。',
        'appearance': '深色风衣，领口夹着工牌。',
        'perspective': '遇到陌生的敲门声，先确认暗号。',
      };
      for (final field in notes.entries) {
        await tester.enterText(
          find.descendant(
            of: find.byKey(ValueKey('world-profile-${field.key}')),
            matching: find.byType(EditableText),
          ),
          field.value,
        );
      }
      await tester.pumpAndSettle();
      await tap('world-profile-save');
      await shot(tester, 'world-profile');
      await checkWidths(tester, 'world-profile');
      await tap('world-tab-entry');
      await tap('world-commit');
      final linked = ctrl.state.personas.singleWhere((e) => e.name == '林夜');
      expect(linked.speechStyle, notes['tone']);
      expect(linked.sayTone, isEmpty);
      expect(linked.toCastContextBlock(), contains(notes['tone']));
      expect(linked.toContextBlock(), contains(notes['tone']));
      expect(linked.povHint, notes['perspective']);
      expect(linked.visualPrompt, notes['appearance']);
      expect(linked.description, contains(notes['identity']));
      await tester.pump(const Duration(milliseconds: 550));
      final recorded = library.draft(game.id).world!;
      expect(recorded.profiles['lin'], linked.id);
      expect(recorded.entries.first.profile, notes);
      expect(
        jsonDecode(recorded.exportBook('夜班'))['entries'][0]['wofProfile'],
        notes,
      );
      await drain(tester);
      await tap('world-filter');
      await tap('world-test');
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('world-test-input')),
          matching: find.byType(EditableText),
        ),
        '陈砚走进电梯，看见林夜。',
      );
      await tester.pumpAndSettle();
      // The profile mentions a resident, then her description mentions floor 13.
      expect(find.textContaining('6 / 7'), findsOneWidget);
      await shot(tester, 'world-scan');
      await checkWidths(tester, 'world-scan');
      await tap('world-test-save');
      await tap('world-categories');
      await shot(tester, 'world-types');
      await checkWidths(tester, 'world-types');
      await tap('world-type-edit-1');
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('world-type-name-1')),
          matching: find.byType(EditableText),
        ),
        '区域',
      );
      await tap('world-type-ok-1');
      await tap('world-types-ok');
      expect(find.text('区域'), findsWidgets);
      await tap('world-mode');
      await tap('world-check-hall');
      await tap('world-check-lift');
      await shot(tester, 'world-list');
      await checkWidths(tester, 'world-list');
      await tap('world-move-cat');
      await click(tester, find.text('物品').last);
      await tap('world-toggle-night');
      await tester.pump(const Duration(milliseconds: 550));
      final stored = library.drafts().first.world!;
      expect(stored.entries.where((e) => e.category == '物品'), hasLength(3));
      expect(stored.entries.last.enabled, isFalse);
      expect(ctrl.state.stories, same(before));
      await tester.runAsync(
        () => providers.read(gameDesignerControllerProvider(game.id)).close(),
      );
    },
  );

  testWidgets(
    'A07 picks a role, updates linked text, keeps a copy, imports and exports in the same workshop',
    (tester) async {
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      final before = ctrl.state.stories;
      final role = ctrl.createPersona(name: '沈迟', description: '雾港的引航员。');
      final group = ctrl.addLorebookGroup(
        name: '雾海航路',
        kind: TextCodexPackKind.lorebook,
      );
      final signal = ctrl.addLorebook(
        name: '红色浮标',
        content: '靠岸前鸣笛。',
        keys: ['浮标'],
        category: '航路',
        groupId: group.id,
      );
      final game = GameProject.blank('夜渡')..world = GameWorld();
      library.saveDraft(game);
      await mount(tester, workshop: true);
      Future<void> tap(String key) => click(tester, find.byKey(ValueKey(key)));
      Future<void> tools(String text) async {
        await tap('world-tools');
        await click(tester, find.text(text).last);
      }

      await click(tester, find.text('世界与角色').first);
      await shot(tester, 'world-no-entries');
      await click(tester, find.text('管理挂载').first);
      await tap('world-link-${group.id}');
      await shot(tester, 'world-links');
      await tap('world-links-close');
      await tap('world-cast');
      await tap('world-person-${role.id}');
      await shot(tester, 'world-cast');
      await tap('world-cast-close');
      await tap('world-mode');
      await tester.pump(const Duration(milliseconds: 450));
      final added = library.drafts().first.world!.profiles.keys.single;
      await tap('world-actions-$added');
      await click(tester, find.text('设为玩家角色').last);
      await tap('world-toggle-${signal.id}');
      ctrl.updateLorebook(signal.copyWith(content: '响三次。'));
      await tap('world-mode');
      await shot(tester, 'world-pinned');
      await tools('管理挂载');
      await shot(tester, 'world-changed');
      await tap('world-refresh-${group.id}');
      await tap('world-links-close');
      await tap('world-entry-${signal.id}');
      await shot(tester, 'world-source');
      await click(tester, find.text('另存为项目条目').last);
      await tools('管理挂载');
      await tap('world-link-${group.id}');
      await tap('world-links-close');
      expect(find.text('响三次。'), findsOneWidget);
      await tools('导出 .lorebook');
      expect(bookData, contains('沈迟'));
      expect(bookData, isNot(contains(role.id)));
      await tools('导入世界书');
      expect(find.text('沈迟'), findsNWidgets(2));
      await tools('存入资源库');
      await shot(tester, 'world-store');
      await tap('world-store');
      await tester.pump(const Duration(milliseconds: 500));
      final draft = library.drafts().first;
      expect(draft.world!.entries, hasLength(4));
      expect(draft.world!.protagonist?.name, '沈迟');
      expect(draft.world!.books, isEmpty);
      expect(
        ctrl.state.lorebooks.where((e) => e.groupId == group.id),
        hasLength(1),
      );
      final stored = ctrl.state.lorebookGroups.firstWhere(
        (g) => g.name == '夜渡',
      );
      expect(
        ctrl.state.lorebooks.where((e) => e.groupId == stored.id),
        hasLength(4),
      );
      await click(tester, find.text('试玩'));
      await shot(tester, 'world-only');
      expect(find.text('文字冒险试演'), findsOneWidget);
      expect(ctrl.state.stories, same(before));
      await drain(tester);
    },
  );

  testWidgets(
    'A07 a world-only edition opens as standard RP with pinned scoped entries and a local hero',
    (tester) async {
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      final other = ctrl.createStory(
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: '另一局',
        opening: '早。',
      );
      final world = GameWorld(
        player: 'night',
        depth: 8,
        budget: 700,
        recursive: false,
        entries: const [
          TextLorebookEntry(
            id: 'night',
            name: '林夜',
            category: '角色',
            keys: ['林夜'],
            content: '值夜班的管理员。',
            profile: {
              'tone': '轻声',
              'perspective': '不说谎',
              'identity': '小区住户',
              'appearance': '工牌',
            },
          ),
          TextLorebookEntry(
            id: 'log',
            name: '交班簿',
            category: '记录',
            keys: ['值班'],
            content: '十三楼的钥匙挂在墙上。',
          ),
        ],
      );
      final draft = GameProject.blank('长夜')
        ..world = world
        ..description = '{{user}}正在值班。';
      library.saveDraft(draft);
      final published = library.publishGame(draft);
      world.entries.clear();
      await mount(tester, books: false);
      await click(tester, find.byKey(ValueKey(published.id)));
      await click(tester, find.text('开始游玩'));
      await click(tester, find.text('与主持人开局'));
      final active = ctrl.state.activeStory!;
      expect(active.blocks.first.activeText, '林夜正在值班。');
      expect(active.loreScanDepth, 8);
      expect(active.loreTokenBudget, 700);
      expect(active.loreRecursiveScanning, isFalse);
      expect(ctrl.state.activePersona?.name, '林夜');
      expect(ctrl.state.activePersona?.speechStyle, '轻声');
      expect(ctrl.state.activePersona?.povHint, '不说谎');
      expect(ctrl.state.activePersona?.visualPrompt, '工牌');
      expect(ctrl.state.activePersona?.description, contains('小区住户'));
      final rows = ctrl.state.lorebooks
          .where((e) => e.storyId == active.id)
          .toList();
      expect(rows, hasLength(2));
      expect(rows.any((e) => e.appliesToStory(other)), isFalse);
      expect(
        TextLorebookEvaluator.evaluate(
          story: active,
          availableLorebooks: rows,
        ).active,
        hasLength(2),
      );
      final restored = active.timeline.restore(active, active.blocks.last)!;
      expect(restored.lore, hasLength(2));
      expect(restored.story.personaId, active.personaId);
      expect(ctrl.state.personas.any((p) => p.name == '林夜'), isFalse);
      await drain(tester);
    },
  );

  testWidgets(
    'A22 RP stage and sound shelf uses story assets without advancing',
    (tester) async {
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      ctrl.updateReadingPrefs(
        ctrl.state.readingPrefs.copyWith(stageForNew: true),
      );
      final story = ctrl.createStory(
        mode: TextStoryMode.adventure,
        title: '雾港 · 第十三层',
        engine: TextStoryEngine.thirdParty,
        opening: '凌晨零点十四分，楼道里的灯依次熄灭。\n\n脚步声停在门外。值班室的对讲机忽然响了。',
      );
      const actor = TextStageEntity(
        id: 'watch',
        name: '夜班管理员',
        defaultSlot: TextStageSlot.lb,
        defaultExprId: 'calm',
        variants: [
          TextStageSpriteVariant(id: 'calm', label: '日常', fileName: 'lin.png'),
        ],
      );
      const prop = TextStageEntity(
        id: 'radio',
        name: '对讲机',
        kind: TextStageEntityKind.prop,
        variants: [
          TextStageSpriteVariant(
            id: 'idle',
            label: '待机',
            fileName: 'radio.png',
          ),
        ],
      );
      await tester.runAsync(() async {
        final dir = await storage.resolveStoryStageAssetsDir(story.id);
        for (final name in ['lin', 'radio', 'hall', 'lift']) {
          await File('assets/works/$name.png').copy('${dir.path}/$name.png');
        }
      });
      ctrl.updateStoryById(
        story.id,
        (s) => s.copyWith(
          stageEntities: const [actor, prop],
          customAudioEntries: [
            TextCustomAudioEntry(
              id: 'tide',
              name: '港口钟声',
              fileName: 'tide.wav',
              note: '午夜时分',
              kindHint: 'sfx',
              createdAt: DateTime(2026),
            ),
            TextCustomAudioEntry(
              id: 'drift',
              name: '雾港序曲',
              fileName: 'drift.wav',
              kindHint: 'bgm',
              createdAt: DateTime(2026),
            ),
          ],
          stageBackdrops: const [
            TextStageBackdropAsset(
              id: 'hall',
              name: '十三楼走廊',
              fileName: 'hall.png',
            ),
            TextStageBackdropAsset(
              id: 'lift',
              name: '旧电梯',
              fileName: 'lift.png',
            ),
          ],
        ),
      );
      final progress = ctrl.state.activeStory!.blocks.length;
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.stories;
      await drain(tester);
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
        animated: true,
      );
      expect(find.byKey(const Key('stage-skip')), findsOneWidget);
      await shot(tester, 'rp-live');
      Future<void> advance() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 620));
      }

      Future<void> press(Finder item) async {
        await tester.ensureVisible(item);
        await tester.pump();
        await tester.tap(item);
        await advance();
      }

      await press(find.byKey(const Key('rp-inspector')));
      await press(find.text('参数').last);
      Finder key(String name) => find.byKey(Key(name));
      final section = key('text-studio-visual-stage-params-card');
      Future<void> tab(String text) => press(
        find.descendant(of: key('rp-stage-tabs'), matching: find.text(text)),
      );
      await tab('背景');
      await press(find.text('十三楼走廊'));
      expect(ctrl.state.visualStageLive.bgId, 'hall');
      await tab('角色');
      await press(key('rp-cue-watch'));
      expect(ctrl.state.visualStageLive.placements.single.entityId, 'watch');
      expect(key('stage-entity-watch'), findsOneWidget);
      await press(key('text-studio-visual-style-silhouette'));
      expect(
        ctrl.state.visualStageLive.placements.single.style,
        TextStageSpriteStyle.silhouette,
      );
      await press(key('text-studio-visual-reveal-btn'));
      expect(
        ctrl.state.visualStageLive.placements.single.style,
        TextStageSpriteStyle.none,
      );
      await tester.ensureVisible(key('text-studio-soundscape-params-card'));
      await advance();
      await shot(tester, 'rp-params');
      await press(find.text('夜班管理员').last);
      await shot(tester, 'rp-portrait');
      await press(find.text('完成').last);
      await tab('道具');
      await press(key('rp-cue-radio'));
      expect(ctrl.state.visualStageLive.placements, hasLength(2));
      await tab('背景');
      await press(find.text('旧电梯'));
      expect(ctrl.state.visualStageLive.bgId, 'lift');
      await press(
        find.descendant(of: key('rp-bg-lift'), matching: find.byTooltip('更多')),
      );
      await shot(tester, 'rp-bg-options');
      await press(find.text('虚化'));
      expect(ctrl.state.visualStageLive.bgBlur, isTrue);
      await tester.ensureVisible(section);
      await advance();
      await shot(tester, 'rp-stage');
      await press(key('rp-bg-hide'));
      expect(ctrl.state.visualStageLive.hasBg, isFalse);
      await tab('道具');
      await press(key('rp-cue-radio'));
      expect(ctrl.state.visualStageLive.placements.single.entityId, 'watch');
      await press(key('rp-clear-stage'));
      expect(ctrl.state.visualStageLive.isNotEmpty, isFalse);
      await tab('角色');
      await press(key('rp-stage-add'));
      await shot(tester, 'rp-new-sprite');
      await press(find.text('取消').last);
      expect(ctrl.state.activeStory!.stageEntities, hasLength(2));
      final sound = key('text-studio-soundscape-params-card');
      await tester.ensureVisible(sound);
      await advance();
      await press(key('text-studio-soundscape-library-toggle'));
      await tester.ensureVisible(sound);
      await advance();

      await press(key('rp-audio-rain'));
      final mixer = textSoundscapeControllerProvider;
      expect(providers.read(mixer).activeLayers.single.id, 'rain');
      await tester.ensureVisible(sound);
      await advance();
      await shot(tester, 'rp-sounds');
      await press(key('rp-stop-rain'));
      expect(providers.read(mixer).activeLayers, isEmpty);
      await press(find.descendant(of: sound, matching: find.text('音效')).last);
      await press(key('text-studio-soundscape-custom-toggle'));
      await tester.ensureVisible(sound);
      await advance();
      await shot(tester, 'rp-local-sounds');
      final muted = ctrl.state.readingPrefs.soundscapeMuted;
      await press(key('text-studio-soundscape-mute-btn'));
      expect(ctrl.state.readingPrefs.soundscapeMuted, !muted);
      await press(key('text-studio-soundscape-mute-btn'));
      final slider = find.descendant(
        of: key('text-studio-soundscape-amb-slider'),
        matching: find.byType(UiSlider),
      );
      await press(slider);
      expect(ctrl.state.readingPrefs.ambVolume, closeTo(.5, .02));
      await press(key('text-studio-soundscape-custom-toggle'));
      await press(key('rp-cue-watch'));
      tester.view.physicalSize = const Size(385, 672);
      await advance();
      expect(key('stage-entity-watch'), findsOneWidget);
      expect(key('stage-corner-watch'), findsNothing);
      await shot(tester, 'rp-gal-385');
      final prefs = ctrl.state.readingPrefs;
      ctrl.updateReadingPrefs(
        prefs.withPlace(story.id, prefs.place(story.id).settings(enabled: false)),
      );
      await advance();
      expect(key('stage-skip'), findsNothing);
      final prose = find.textContaining('门外', findRichText: true).first;
      expect(
        tester.getRect(prose).right,
        lessThan(tester.getRect(key('stage-corner-watch')).left),
      );
      await shot(tester, 'rp-reading-385');
      await press(key('rp-inspector'));
      await press(find.text('参数').last);
      await tester.ensureVisible(section);
      await advance();
      await shot(tester, 'rp-inspector-385');
      await press(find.text('夜班管理员').last);
      await shot(tester, 'rp-portrait-385');
      await press(find.text('完成').last);

      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
        dark: false,
        lang: 'en',
        size: const Size(385, 672),
        animated: true,
      );
      if (find.byKey(const Key('text-studio-inspector')).evaluate().isEmpty) {
        await press(key('rp-inspector'));
      }
      await press(find.text('Params').last);
      await tester.ensureVisible(sound);
      await advance();
      await press(key('text-studio-soundscape-library-toggle'));
      await tester.ensureVisible(sound);
      await advance();
      await shot(tester, 'rp-sounds-en-385');
      await press(key('text-studio-soundscape-library-toggle'));
      await tester.ensureVisible(section);
      await advance();
      await shot(tester, 'rp-inspector-en-385');
      await press(find.text('夜班管理员').last);
      await shot(tester, 'rp-portrait-en-385');
      await press(find.text('Done').last);

      expect(ctrl.state.activeStory!.blocks.length, progress);
      await tester.pumpWidget(const SizedBox.shrink());
      await drain(tester);
    },
  );

  testWidgets(
    'A07 gallery backs the cast draft, cancel discards and save reloads',
    (tester) async {
      const paths = [
        'lin',
        'xiu',
        'yan',
        'radio',
        'relic_letter',
        'relic_compass',
        'relic_key',
        'relic_lantern',
        'relic_crystal',
        'relic_ember',
      ];
      final files = [
        for (final name in paths) File('assets/works/$name.png').absolute,
      ];
      photos = FakeLocalGalleryService([
        for (final f in files)
          LocalImageRecord(
            path: f.path,
            modifiedAt: DateTime(2026, 1, 1),
            size: f.lengthSync(),
          ),
      ]);
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.characters;
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
      );
      final count = ctrl.state.personas.length;
      Future<void> tap(String key) => click(tester, find.byKey(ValueKey(key)));
      Future<void> pick(String key, int i) async {
        await tap(key);
        final item = find.byKey(ValueKey(files[i].path));
        await waitFor(tester, () => item.evaluate().isNotEmpty);
        if (key == 'role-import-art') await shot(tester, 'cast-gallery');
        await click(tester, item);
        await waitFor(
          tester,
          () => find.byKey(const Key('artwork-search')).evaluate().isEmpty,
        );
      }

      await tap('codex-add-persona');
      expect(ctrl.state.personas, hasLength(count));
      final draft = tester.widget<TextStudioCharacterWorkbench>(
        find.byType(TextStudioCharacterWorkbench),
      );
      await tester.enterText(
        find.byKey(const Key('workbench-name-field')),
        '未登记',
      );
      await pick('workbench-upload-avatar', 0);
      final crop = find.byKey(const Key('persona-avatar-crop-dialog'));
      await waitFor(tester, () => crop.evaluate().isNotEmpty);
      await tap('persona-avatar-crop-apply');
      await pick('role-import-art', 1);
      await waitFor(
        tester,
        () => find.byKey(const Key('role-import-art')).evaluate().isEmpty,
      );
      final folder = (await tester.runAsync(
        () => storage.resolvePersonaAssetsDir(draft.persona.id),
      ))!;
      expect(folder.listSync().whereType<File>(), hasLength(2));
      await tap('character-workbench-back');
      expect(find.byType(TextStudioCharacterWorkbench), findsNothing);
      await waitFor(tester, () => folder.listSync().whereType<File>().isEmpty);
      expect(files.take(2).every((f) => f.existsSync()), isTrue);
      expect(ctrl.state.personas, hasLength(count));
      await tap('codex-add-persona');
      await tester.enterText(
        find.byKey(const Key('workbench-name-field')),
        '岑禾',
      );
      await pick('role-import-art', 1);
      await waitFor(
        tester,
        () => find.byKey(const Key('role-import-art')).evaluate().isEmpty,
      );
      await pick('workbench-upload-avatar', 0);
      await waitFor(tester, () => crop.evaluate().isNotEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('workbench-adjust-avatar-crop')),
        findsNothing,
      );
      await pick('workbench-upload-avatar', 1);
      await waitFor(tester, () => crop.evaluate().isNotEmpty);
      await tester.drag(
        find.byKey(const Key('persona-avatar-crop-zoom-slider')),
        const Offset(12, 0),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('persona-avatar-crop-canvas')),
        const Offset(0, 180),
      );
      await tester.pumpAndSettle();
      await shot(tester, 'cast-crop');
      await checkWidths(tester, 'cast-crop');
      await tap('persona-avatar-crop-apply');
      await tap('character-workbench-save');
      await drain(tester);
      expect(ctrl.state.personas, hasLength(count + 1));
      final data = (await tester.runAsync(
        () => storage.loadAll(allowSeedStarterStories: false),
      ))!;
      final saved = data.personas.singleWhere((p) => p.name == '岑禾');
      expect(saved.avatarZoom, greaterThan(1));
      expect(saved.avatarOffsetY, lessThan(-.4));
      expect(saved.referencedAssetFileNames, hasLength(2));
      final archive = (await tester.runAsync(
        () => storage.resolvePersonaAssetsDir(saved.id),
      ))!;
      await waitFor(
        tester,
        () => archive.listSync().whereType<File>().length == 2,
      );
      for (final image in saved.referencedAssetFileNames) {
        expect(File('${archive.path}/$image').existsSync(), isTrue);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await drain(tester);
    },
  );
  Future<void> harborCast(WidgetTester tester) async {
    final ctrl = providers.read(textStudioControllerProvider.notifier);
    for (final (key, name, summary, notes, prop) in [
      ('relic_letter', '未寄出的信', '旧码头邮局 · 退件', '信封里夹着一张轮渡票。盖戳日期比今晚晚了三天。', true),
      ('radio', '值班对讲机', '器材室 · 07 频道', '按住侧键时能听见广播。背面刻着一串陌生的门牌号。', true),
      ('xiu', '陈砚', '夜班电梯维修员', '总在胸前的口袋里放一小截白色粉笔。喜欢把工作单折成四折。', false),
      (
        'lin',
        '林夜',
        '雾港物业 · 新任管理员',
        '到任时上个班的人刚走。她记得每一层的灯光颜色，却从不搭最后一班电梯。',
        false,
      ),
    ]) {
      final p = ctrl.createPersona(
        name: name,
        summary: summary,
        description: notes,
        kind: prop ? TextPersonaKind.entity : TextPersonaKind.character,
        stageEntity: TextStageEntity(
          id: key,
          name: name,
          variants: [
            TextStageSpriteVariant(
              id: 'idle',
              label: '日常',
              fileName: '$key.png',
            ),
          ],
        ),
        avatarSource: TextPersonaAvatarSource.sprite,
      );
      await tester.runAsync(() async {
        final folder = await storage.resolvePersonaAssetsDir(p.id);
        await File('assets/works/$key.png').copy('${folder.path}/$key.png');
      });
    }
  }

  testWidgets('A07 populated cast edits sprite and profile across widths', (
    tester,
  ) async {
    final ctrl = providers.read(textStudioControllerProvider.notifier);
    await tester.runAsync(ctrl.ensureLoaded);
    final story = ctrl.createStory(
      mode: TextStoryMode.adventure,
      title: '雾港夜班',
      engine: TextStoryEngine.thirdParty,
    );
    await harborCast(tester);
    final role = ctrl.state.personas.first;
    ctrl.bindStoryPersona(story.id, role.id);
    ctrl.toggleStoryMountedPersona(story.id, ctrl.state.personas[2].id);
    providers.read(textStudioSubPageProvider.notifier).state =
        TextStudioSubPage.characters;
    await mount(tester, child: TextStudioWiring(onOpenImageGeneration: () {}));
    await shot(tester, 'cast');
    await checkWidths(tester, 'cast');
    await click(tester, find.byKey(Key('codex-persona-edit-${role.id}')));
    await shot(tester, 'cast-portrait');
    await checkWidths(tester, 'cast-portrait');
    await click(tester, find.text('舞台与对白'));
    await shot(tester, 'cast-speech');
    await checkWidths(tester, 'cast-speech');
    await click(tester, find.text('档案与身份'));
    await tester.enterText(
      find.byKey(const Key('workbench-name-field')),
      '林夜 · 夜班',
    );
    await click(tester, find.byKey(const Key('character-workbench-save')));
    expect(
      ctrl.state.personas.firstWhere((p) => p.id == role.id).name,
      '林夜 · 夜班',
    );
    final other = ctrl.state.personas[1];
    await click(tester, find.byKey(Key('cast-more-${other.id}')));
    await shot(tester, 'cast-options');
    await click(tester, find.text('删除').last);
    await shot(tester, 'cast-confirm');
    await click(tester, find.text('取消').last);
    expect(ctrl.state.personas, hasLength(4));
    final search = find.descendant(
      of: find.byKey(const Key('cast-search')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(search, '维修员');
    await tester.pumpAndSettle();
    expect(find.byKey(Key('codex-persona-${other.id}')), findsOneWidget);
    expect(find.byKey(Key('codex-persona-${role.id}')), findsNothing);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    tester.platformDispatcher.textScaleFactorTestValue = 1.2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(
      tester,
      child: TextStudioWiring(onOpenImageGeneration: () {}),
      lang: 'en',
      dark: false,
      size: const Size(385, 672),
    );
    await shot(tester, 'cast-en-385');
    await click(tester, find.byKey(Key('codex-persona-edit-${role.id}')));
    await click(tester, find.byKey(const Key('role-actions')));
    await shot(tester, 'cast-actions-en-385');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('workbench-name-field')), findsOneWidget);
    await shot(tester, 'cast-portrait-en-385');
    await click(tester, find.text('Stage & dialogue'));
    await shot(tester, 'cast-speech-en-385');
    await click(tester, find.byKey(const Key('character-workbench-back')));
    await mount(
      tester,
      child: TextStudioWiring(onOpenImageGeneration: () {}),
      lang: 'ja',
      dark: false,
      size: const Size(920, 710),
    );
    final propEdit = find.byKey(
      Key('codex-persona-edit-${ctrl.state.personas[2].id}'),
    );
    await tester.ensureVisible(propEdit);
    await tester.pumpAndSettle();
    await click(tester, propEdit);
    expect(find.byKey(const Key('character-workbench-save')), findsOneWidget);
    await shot(tester, 'cast-prop-ja');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await drain(tester);
  });

  testWidgets(
    'A07 sound labels, overrides, imported tracks and confirmation in the real library',
    (tester) async {
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      final imported = (await tester.runAsync(
        () => ctrl.importGeneralAudio(
          sourcePath: 'assets/sounds/text_studio/sfx_doorbell.ogg',
          name: '门口的风铃',
          kindHint: 'sfx',
        ),
      ))!;
      final image = (await tester.runAsync(
        () => ctrl.importGeneralBackdrop(
          sourcePath: 'assets/works/tower.png',
          name: 'Night watch',
          note: 'A window glows in the mist.',
        ),
      ))!;
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.lorebook;
      Finder k(String s) => find.byKey(ValueKey(s));
      Finder field(String name) =>
          find.descendant(of: k(name), matching: find.byType(EditableText));
      Future<void> press(String name) async {
        final button = k(name);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        if (name.startsWith('codex-audio-tile-')) {
          await tester.tap(button, buttons: kSecondaryMouseButton);
          await tester.pumpAndSettle();
        } else {
          await click(tester, button);
        }
      }

      Future<void> page(String lang, Size size) async {
        await mount(
          tester,
          child: TextStudioWiring(onOpenImageGeneration: () {}),
          lang: lang,
          dark: lang == 'zh',
          size: size,
        );
      }

      await page('zh', const Size(1392, 900));
      await press('codex-sounds');
      final first = k('codex-audio-tile-builtin:rain');
      final light = k('codex-audio-tile-builtin:rain_light');
      final bounds = tester.getRect(first);
      String? playing() =>
          providers.read(textSoundscapeControllerProvider).previewingId;
      await tester.tap(first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 360));
      expect(playing(), 'rain');
      expect(k('codex-audio-inspector'), findsNothing);
      expect(tester.getRect(first), bounds);
      await shot(tester, 'rc5-listen');
      Focus.of(tester.element(light)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(playing(), 'rain_light');
      await click(tester, light);
      expect(playing(), isNull);
      expect(tester.getRect(first), bounds);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: bounds.center);
      await mouse.moveTo(bounds.center);
      await tester.pumpAndSettle();
      expect(tester.getRect(first), bounds);
      await click(tester, k('sound-details-builtin:rain'));
      await mouse.removePointer();
      await tester.enterText(field('codex-audio-note'), '潮水漫过石阶时');
      await click(tester, k('codex-audio-inspector-close'));
      TextGeneralAssetPool pool() => ctrl.state.generalAssets;
      expect(pool().builtinSoundOverrides['rain']!.customNote, '潮水漫过石阶时');
      expect(pool().builtinSoundOverrides['rain']!.customLabelZh, isNull);
      await press('codex-audio-categories');
      await click(tester, k('codex-audio-category-modified'));
      expect(k('codex-audio-tile-builtin:rain'), findsOneWidget);
      expect(k('codex-audio-tile-builtin:rain_light'), findsNothing);
      await press('codex-audio-tile-builtin:rain');
      await shot(tester, 'world-audio-modified');
      await press('codex-audio-restore-builtin-btn');
      expect(pool().builtinSoundOverrides['rain'], isNull);
      expect(
        tester.widget<EditableText>(field('codex-audio-note')).controller.text,
        isEmpty,
      );
      await press('codex-audio-delete-btn');
      expect(pool().hiddenBuiltinIds, contains('rain'));
      await press('codex-restore-removed-builtins-btn');
      expect(pool().hiddenBuiltinIds, isNot(contains('rain')));
      await press('codex-audio-tab-custom');
      await press('codex-audio-tile-custom:${imported.id}');
      await press('audio-mode-amb');
      await press('codex-audio-auto-normalize-toggle');
      final track = pool().customAudioEntries.single;
      expect(track.kindHint, 'amb');
      expect(track.autoNormalize, isFalse);
      expect(track.fileName, imported.fileName);
      await shot(tester, 'world-audio-custom');
      await press('codex-audio-delete-btn');
      expect(find.text('确认删除'), findsOneWidget);
      await click(tester, find.text('取消'));
      expect(pool().customAudioEntries.single.id, imported.id);
      await press('codex-audio-inspector-close');
      await press('codex-audio-tab-base');
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await page('en', const Size(385, 672));
      await press('codex-audio-legend-sfx');
      expect(k('codex-audio-tile-builtin:rain'), findsNothing);
      await press('codex-audio-legend-amb');
      expect(find.text('Heavy rain'), findsOneWidget);
      await press('codex-audio-tile-builtin:rain');
      expect(
        tester.widget<EditableText>(field('codex-audio-name')).controller.text,
        'Heavy rain',
      );
      await tester.enterText(field('codex-audio-note'), 'At high tide');
      await press('codex-audio-auto-normalize-toggle');
      expect(pool().builtinSoundOverrides['rain']!.customLabelZh, isNull);
      expect(pool().builtinSoundOverrides['rain']!.customNote, 'At high tide');
      expect(pool().builtinSoundOverrides['rain']!.autoNormalize, isFalse);
      await shot(tester, 'world-mix-en-385');
      await press('codex-backgrounds');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      await shot(tester, 'world-backgrounds-en-385');
      await press('world-background-${image.id}');
      await shot(tester, 'world-backdrop-en-385');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await press('more-background-${image.id}');
      await click(tester, find.text('Delete'));
      await shot(tester, 'world-backdrop-confirm-en-385');
      await click(tester, find.text('Cancel'));
      expect(pool().stageBackdrops.single.id, image.id);
      for (final lang in ['ja', 'ko']) {
        await page(lang, const Size(390, 718));
        await press('edit-background-${image.id}');
        await shot(tester, 'world-background-edit-$lang');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await press('codex-sounds');
        await press('codex-audio-tab-custom');
        await press('codex-audio-tile-custom:${imported.id}');
        await shot(tester, 'world-audio-$lang');
        await press('codex-backgrounds');
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await drain(tester);
    },
  );

  testWidgets(
    'A07 the resource catalog links a pinned copy, opens original entries and preserves loose entries',
    (tester) async {
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      final game = GameProject.blank('潮汐纪事');
      final target = game.addScene('旧码头')..body = '潮声渐远。';
      library.saveDraft(game);
      final group = ctrl.addLorebookGroup(
        name: '雾海航路',
        kind: TextCodexPackKind.lorebook,
        description: '潮汐、船票与航海规则',
      );
      final lamp = ctrl.addLorebook(
        name: '白灯塔',
        keys: ['灯塔'],
        category: '地点',
        content: '退潮时，往北走三百步。',
        groupId: group.id,
      );
      ctrl.addLorebook(
        name: '引航员',
        keys: ['沈迟'],
        category: '角色',
        content: '在雾港替过路的船辨认航标。',
        groupId: group.id,
      );
      ctrl.addLorebook(
        name: '航路',
        keys: ['航线'],
        category: '规则',
        content: '日落前返港。',
        groupId: group.id,
      );
      ctrl.addLorebook(
        name: '船票',
        keys: ['旧票'],
        category: '道具',
        content: '折角处盖着灯塔的印章。',
        groupId: group.id,
      );
      ctrl.addLorebook(
        name: '钟声',
        keys: ['钟'],
        content: '每天只响一次。',
        groupId: group.id,
      );
      ctrl.createPersona(name: '沈迟', description: '从旧航道归来的引航员。');
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.lorebook;
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
      );
      Finder k(String name) => find.byKey(ValueKey(name));
      await checkWidths(tester, 'world-shelf');
      expect(k('codex-group-shared-${group.id}'), findsOneWidget);
      await click(tester, k('codex-link-${group.id}'));
      await shot(tester, 'world-destinations');
      await click(tester, k('codex-destination-${game.id}'));
      expect(library.draft(game.id).world!.entries, hasLength(5));
      await click(tester, k('codex-group-shared-${group.id}'));
      await shot(tester, 'world-original');
      await click(tester, k('world-toggle-${lamp.id}'));
      expect(
        ctrl.state.lorebooks.firstWhere((e) => e.id == lamp.id).enabled,
        isFalse,
      );
      expect(
        library
            .draft(game.id)
            .world!
            .entries
            .firstWhere((e) => e.id == lamp.id)
            .enabled,
        isTrue,
      );
      await click(tester, k('world-actions-${lamp.id}'));
      await click(tester, find.text('移动'));
      await click(tester, k('world-target-loose'));
      expect(
        ctrl.state.lorebooks.firstWhere((e) => e.id == lamp.id).isUnassigned,
        isTrue,
      );
      await click(tester, k('codex-return'));
      await click(tester, k('codex-general-lore'));
      expect(find.text('白灯塔'), findsOneWidget);
      await click(tester, k('codex-books'));
      await click(tester, k('codex-create-pack'));
      await tester.enterText(
        find.descendant(
          of: k('codex-name'),
          matching: find.byType(EditableText),
        ),
        '北岸见闻',
      );
      await tester.pumpAndSettle();
      await shot(tester, 'world-new-book');
      await click(tester, k('codex-save'));
      expect(
        ctrl.state.lorebookGroups
            .where((e) => e.name == '北岸见闻')
            .single
            .isLightweightLorebook,
        isTrue,
      );
      expect(find.text('北岸见闻'), findsOneWidget);
      await click(tester, k('codex-upgrade-pack-btn'));
      await click(tester, k('codex-subtab-characters'));
      await shot(tester, 'world-pack-people');
      await click(tester, k('codex-return'));
      await click(tester, k('codex-sounds'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final peaks =
          jsonDecode(File('assets/data/sound_peaks.json').readAsStringSync())
              as Map<String, dynamic>;
      final rain = k('codex-audio-tile-builtin:rain');
      final rainMeta = peaks['amb_rain.ogg'] as Map<String, dynamic>;
      final seconds = (rainMeta['ms'] as int) ~/ 1000;
      expect(seconds, greaterThanOrEqualTo(45));
      final rainDuration = find.descendant(
        of: rain,
        matching: find.text(
          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
        ),
      );
      await waitFor(tester, () => rainDuration.evaluate().isNotEmpty);
      expect(rainDuration, findsOneWidget);
      await shot(tester, 'world-sound');
      await checkWidths(tester, 'world-sound');
      final request = showSoundImport(
        tester.element(k('codex-import-base-audio-btn')),
        filename: '窗外夜雨',
        initialKind: 'sfx',
      );
      await tester.pumpAndSettle();
      await click(tester, k('sound-kind-amb'));
      await tester.enterText(
        find.descendant(
          of: k('sound-import-name'),
          matching: find.byType(EditableText),
        ),
        '北岸的雨',
      );
      await tester.enterText(
        find.descendant(
          of: k('sound-import-note'),
          matching: find.byType(EditableText),
        ),
        '值班室关灯后使用',
      );
      await tester.pumpAndSettle();
      await shot(tester, 'world-sound-import');
      await checkWidths(tester, 'world-sound-import');
      await click(tester, k('sound-import-confirm'));
      expect(await request, (name: '北岸的雨', kind: 'amb', note: '值班室关灯后使用'));
      expect(k('sound-use-builtin:rain'), findsNothing);
      expect(find.text('添加到场景'), findsNothing);
      expect(tester.getSize(rain).height, 40);
      final draft = library.draft(game.id);
      final soundScene = draft.scenes.single;
      unawaited(
        editSceneSounds(
          tester.element(rain),
          soundScene,
          providers.read(gameSoundsProvider),
          (update) {
            update();
            library.saveDraft(draft);
          },
        ),
      );
      await tester.pumpAndSettle();
      await click(tester, k('sound-load-atmosphere'));
      await shot(tester, 'world-sound-pick');
      await checkWidths(tester, 'world-sound-pick');
      await click(tester, k('sound-select-builtin:rain'));
      expect(soundScene.sounds, isEmpty);
      await click(tester, k('sound-pick-apply'));
      await waitFor(
        tester,
        () => soundScene.sounds.containsKey(GameTrack.atmosphere),
      );
      final key = library
          .draft(game.id)
          .scenes
          .single
          .sounds[GameTrack.atmosphere]!;
      expect(library.audioFile(key).lengthSync(), greaterThan(0));
      await click(tester, k('sound-load-atmosphere'));
      expect(find.textContaining(soundScene.clipNames[key]!), findsWidgets);
      await click(tester, k('sound-pick-custom'));
      expect(k('sound-pick-file'), findsOneWidget);
      await click(tester, find.text('取消').last);
      expect(soundScene.sounds[GameTrack.atmosphere], key);
      await click(tester, find.text('确定').last);
      await tester.tap(rain, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await shot(tester, 'world-mix');
      await checkWidths(tester, 'world-mix');
      await click(tester, k('codex-audio-inspector-close'));
      final picture = (await tester.runAsync(
        () => ctrl.importGeneralBackdrop(
          sourcePath: 'assets/works/tower.png',
          name: '夜班公寓',
          note: '夜里，顶楼还亮着一盏灯。',
        ),
      ))!;
      await tester.runAsync(
        () => ctrl.importGeneralBackdrop(
          sourcePath: 'assets/works/sea.png',
          name: '北岸灯塔',
          note: '潮水退去，灯塔的门开了。',
        ),
      );
      await click(tester, k('codex-backgrounds'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pumpAndSettle();
      await checkWidths(tester, 'world-backgrounds');
      Finder field(String name) =>
          find.descendant(of: k(name), matching: find.byType(EditableText));
      Future<void> searchBackground(String text) async {
        await tester.enterText(field('backdrop-search'), text);
        await tester.pump(const Duration(milliseconds: 160));
        await tester.pumpAndSettle();
      }

      await searchBackground('顶楼');
      expect(find.text('夜班公寓'), findsOneWidget);
      expect(find.text('北岸灯塔'), findsNothing);
      await searchBackground('找不到的场景');
      expect(find.text('没有匹配的素材'), findsOneWidget);
      await searchBackground('');
      expect(find.text('北岸灯塔'), findsOneWidget);
      final pencil = k('edit-background-${picture.id}');
      await click(tester, pencil);
      await tester.enterText(field('backdrop-name'), '取消的名字');
      await click(tester, find.text('取消'));
      expect(
        ctrl.state.generalAssets.stageBackdrops
            .firstWhere((b) => b.id == picture.id)
            .name,
        '夜班公寓',
      );
      await click(tester, pencil);
      await checkWidths(tester, 'world-backdrop-edit');
      await tester.enterText(field('backdrop-name'), '雾港夜班公寓');
      await tester.enterText(field('backdrop-note'), '值班室的灯亮了，海雾还没散。');
      await click(tester, find.text('保存'));
      final edited = ctrl.state.generalAssets.stageBackdrops.firstWhere(
        (b) => b.id == picture.id,
      );
      expect(edited.fileName, picture.fileName);
      expect(edited.name, '雾港夜班公寓');
      expect(edited.note, '值班室的灯亮了，海雾还没散。');
      await click(tester, k('world-background-${picture.id}'));
      final text = k('backdrop-reading-text');
      expect(tester.widget<Text>(text).data, edited.note);
      await shot(tester, 'world-backdrop');
      await checkWidths(tester, 'world-backdrop');
      await click(tester, k('backdrop-blur'));
      await shot(tester, 'world-backdrop-blur');
      await click(tester, find.text('原图'));
      expect(text, findsNothing);
      await shot(tester, 'world-backdrop-original');
      await click(tester, find.text('阅读预览'));
      expect(tester.widget<Text>(text).data, edited.note);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await click(tester, k('use-background-${picture.id}'));
      await click(tester, k('scene-destination-${target.id}'));
      await waitFor(
        tester,
        () => library.draft(game.id).scenes.single.art != null,
      );
      final scene = library.draft(game.id).scenes.single;
      expect(library.artwork(scene.art!).lengthSync(), greaterThan(0));
      expect(scene.sounds[GameTrack.atmosphere], key);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await click(tester, k('codex-group-personas'));
      expect(
        providers.read(textStudioSubPageProvider),
        TextStudioSubPage.characters,
      );
      await shot(tester, 'world-people');
      await checkWidths(tester, 'world-people');
      await click(
        tester,
        k(
          'codex-persona-edit-${ctrl.state.personas.firstWhere((p) => p.name == '沈迟').id}',
        ),
      );
      await shot(tester, 'world-role-editor');
      await checkWidths(tester, 'world-role-editor');
      await tester.pumpWidget(const SizedBox.shrink());
      await drain(tester);
    },
  );
  testWidgets(
    'A14 an author wires one action into the box and dialogue, quantity checks precede checkout',
    (tester) async {
      final p = GameProject.blank('末日咖啡馆');
      p.stats.addAll([
        GameStat(id: 'cash', name: '余额', initial: 30, floor: 0),
        GameStat(id: 'beans', name: '背包', initial: 0),
        GameStat(id: 'stock', name: '店内库存', initial: 3, floor: 0),
      ]);
      final s = p.addScene('海岸补给站')..body = '铺子里还有三袋咖啡豆。店主擦了擦标价牌。';
      s.choices.add(
        SceneChoice(
          label: '取一袋咖啡豆',
          target: s.id,
          rule: const GameRule(
            effects: [
              GameEffect('cash', delta: -20),
              GameEffect('beans', delta: 1),
              GameEffect('stock', delta: -1),
            ],
          ),
        ),
      );
      library.saveDraft(p);
      await mount(tester, workshop: true);
      Future<void> tap(String name) =>
          click(tester, find.byKey(ValueKey(name)));
      await click(tester, find.text('海岸补给站').first);
      await tap('rule-choice-0');
      await tap('trigger-open');
      await tap('trigger-box');
      await tap('trigger-quantity');
      expect(find.text('骰子面数'), findsNothing);
      expect(find.text('设为'), findsNothing);
      expect(find.text('增减'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('trigger-phrase')),
        '给我来一袋',
      );
      await tester.pumpAndSettle();
      await shot(tester, 'order-rule');
      await checkWidths(tester, 'order-rule');
      await click(tester, find.text('保存'));
      await tester.pump(const Duration(milliseconds: 500));
      final draft = library.drafts().single;
      final choice = draft.scenes.single.choices.single;
      expect(choice.quick && choice.batch, isTrue);
      expect(choice.command, '给我来一袋');
      final work = library.publishGame(draft);
      await tester.runAsync(() async {
        await storage.saveStories([], lastActiveStoryId: null);
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      await mount(tester, books: false);
      await click(tester, find.byKey(ValueKey(work.id)));
      await click(tester, find.text('开始游玩'));
      GameSession saved() =>
          library.resumeGame(library.plays(work.id).single.id);
      await tap('game-choice-0');
      await tap('action-plus');
      await shot(tester, 'order-blocked');
      expect(find.textContaining('≥ 40'), findsOneWidget);
      await tap('action-confirm');
      await click(tester, find.text('取消'));
      expect(saved().visits, hasLength(1));
      await click(tester, find.byTooltip('交互盒'));
      await tap('action-item-0');
      await shot(tester, 'order-box');
      await tester.enterText(find.byKey(const ValueKey('action-line')), '要两袋');
      await tester.pumpAndSettle();
      await tap('action-confirm');
      expect(saved().visits, hasLength(1));
      await tester.enterText(
        find.byKey(const ValueKey('action-line')),
        '给我来一袋',
      );
      await tester.pumpAndSettle();
      await checkWidths(tester, 'order-talk');
      await tap('action-confirm');
      expect(saved().visits, hasLength(2));
      expect(saved().visits.last.frame.values, {
        'cash': 10,
        'stock': 2,
        'beans': 1,
      });
      expect(saved().visits.last.frame.request, isNotNull);
      await shot(tester, 'order-done');
    },
  );

  testWidgets(
    'A15 a watch keeps one movement in the box, on stage and floating; pause and layout are not visits',
    (tester) async {
      final project = GameProject.blank('倒行之钟')..layout = PanelLayout.floating;
      final opening = project.addScene('停摆的客厅')..body = '壁炉旁有一只上过发条的旧怀表。';
      project.stats.add(
        GameStat(id: 'tick', name: '时针', initial: 3, floor: 1, ceiling: 12),
      );
      final watch = project.addPanel('黄铜怀表')
        ..control = 'tick'
        ..mark = PanelMark.device;
      watch.choices.add(
        SceneChoice(
          label: '回拨一格',
          target: '',
          rule: const GameRule(effects: [GameEffect('tick', delta: -1)]),
        ),
      );
      opening.choices.add(
        SceneChoice(
          label: '稍作等待',
          target: opening.id,
          rule: const GameRule(minutes: 1),
        ),
      );
      library.saveDraft(project);
      final work = library.publishGame(project);
      await tester.runAsync(() async {
        await storage.saveStories([], lastActiveStoryId: null);
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      await mount(tester, books: false);
      Future<void> via(String name) => click(tester, find.byTooltip(name));
      Future<void> tap(String name) =>
          click(tester, find.byKey(ValueKey(name)));
      await click(tester, find.byKey(ValueKey(work.id)));
      await click(tester, find.text('开始游玩'));
      GameSession saved() =>
          library.resumeGame(library.plays(work.id).single.id);
      await via('更换面板图标');
      await click(tester, find.text('时钟'));
      expect(
        library.preference('layout.${work.id}.icon.${watch.id}'),
        PanelMark.clock.index,
      );
      await tester.drag(
        find.byKey(const Key('panel-drag')),
        const Offset(-155, 90),
      );
      await tester.pumpAndSettle();
      final grip = find.byKey(const Key('panel-grip'));
      final point = tester.getCenter(grip);
      await via('展开到主画面');
      await tap('raise-${watch.id}');
      expect(saved().visits.last.frame.values['tick'], 4);
      await shot(tester, 'watch-focus');
      await checkWidths(tester, 'watch-focus');
      await via('收回面板');
      expect(tester.getCenter(grip), point);
      await via('关闭');
      await via('交互盒');
      await tap('open-panel-${watch.id}');
      await tap('raise-${watch.id}');
      await via('收回面板');
      expect(grip, findsNothing);
      expect(saved().visits.last.frame.values['tick'], 5);
      await via('暂停游戏');
      await tap('play-note');
      await tester.enterText(find.byKey(const Key('play-memo')), '五点 · 壁炉旁');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await shot(tester, 'watch-pause');
      await checkWidths(tester, 'watch-pause');
      await click(tester, find.text('继续游玩'));
      final latest = saved();
      expect(latest.visits, hasLength(3));
      expect(latest.visits.last.note, '五点 · 壁炉旁');
      expect(latest.project.panels.single.mark, PanelMark.device);
      expect(latest.project.stats.single.initial, 3);
      await via('暂停游戏');
      expect(find.text('五点 · 壁炉旁'), findsOneWidget);
      await click(tester, find.text('退出游玩'));
      expect(find.byKey(ValueKey(work.id)), findsOneWidget);
    },
  );

  testWidgets(
    'A20 artwork stays selected when the design sidebar and project rail reflow',
    (tester) async {
      final game = (await tester.runAsync(
        () => workshopSamples(
          library,
        ).singleWhere((s) => s.name == '十三楼怪谈').open(),
      ))!;
      library.saveDraft(game);
      final tower = game.scenes.first,
          hall = game.scenes[1],
          lift = game.scenes.last;
      final toPaint = GameArtBrief(
        project: game.id,
        name: '陈砚 · 回眸',
        width: 1024,
        height: 1536,
        role: ArtRole.portrait,
        target: hall.id,
        note: '维修工刚要离开，又回头看了一眼。保留冷色轮廓光。',
      );
      for (final item in [
        ('游戏封面', tower.art!),
        ('十三楼走廊', hall.art!),
        ('电梯内景', lift.art!),
        ('对讲机', game.panels.first.art!),
      ].reversed) {
        final job = GameArtBrief(
          project: game.id,
          name: item.$1,
          width: 1440,
          height: 810,
          role: ArtRole.resource,
        )..offer(item.$2);
        library.requestArt(job);
        library.deliverArt({job.id: item.$2});
      }
      library.requestArt(toPaint);
      await mount(tester, workshop: true);
      await click(tester, find.byKey(const Key('art-open')));
      await shot(tester, 'workshop-art');
      await tester.runAsync(() async {
        await providers.read(gameDesignerControllerProvider(game.id)).ready;
      });
      await click(tester, find.text('设计师').first);
      expect(find.text('这一幕该怎么画？'), findsOneWidget);
      await shot(tester, 'workshop-art-agent');
      await click(tester, find.text('设计师').first);
      expect(find.text(toPaint.note), findsOneWidget);
      final ref = find.byKey(ValueKey('art-ref-${tower.art}'));
      final tab = find.byKey(ValueKey('art-tab-${toPaint.id}'));
      await tester.dragFrom(
        tester.getCenter(ref),
        tester.getCenter(tab) - tester.getCenter(ref),
      );
      await tester.pumpAndSettle();
      expect(library.artBriefs().first.selected, tower.art);
      expect(library.artBriefs().first.delivered, isNull);
      await click(tester, find.byTooltip('调整委托'));
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('art-name')),
          matching: find.byType(EditableText),
        ),
        '陈砚 · 转身',
      );
      await tester.pumpAndSettle();
      await click(tester, find.text('保存').last);
      expect(library.artBriefs().first.selected, tower.art);
      expect(library.artBriefs().first.name, '陈砚 · 转身');
      await click(tester, find.text('十三楼走廊').last);
      expect(find.text(toPaint.note), findsNothing);
      await checkWidths(tester, 'art-selected');
      expect(find.text('十三楼走廊'), findsAtLeastNWidgets(2));
      await tester.runAsync(
        () => providers.read(gameDesignerControllerProvider(game.id)).close(),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'A18 an author scopes a cue, follows a stat reference and cancels a second edit',
    (tester) async {
      final draft = (await tester.runAsync(
        () => workshopSamples(
          library,
        ).singleWhere((s) => s.name == '十三楼怪谈').open(),
      ))!;
      draft.direction = const GameDirection(
        style: GameFreedom.guided,
        brief: '以林夜的视角写值班记录。守则可以被打破，后果由玩家承担。',
        endings: ['白灯', '空电梯'],
      );
      library.saveDraft(draft);
      await mount(tester, workshop: true);
      Future<void> reveal(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
      }

      Finder key(String s) => find.byKey(ValueKey(s));
      Future<void> tap(String id) async {
        final f = key(id);
        await reveal(f);
        await click(tester, f);
      }

      Future<void> enter(String id, String value, {int index = 0}) async {
        final input = find
            .descendant(of: key(id), matching: find.byType(EditableText))
            .at(index);
        await reveal(input);
        await tester.enterText(input, value);
        await tester.pumpAndSettle();
      }

      await click(tester, find.text('项目设置').first);
      await click(tester, find.text('剧情推演'));
      await shot(tester, 'directions-host');
      await checkWidths(tester, 'directions-host');
      await click(tester, find.text('幕后导演'));
      await tap('direction-new');
      await enter('direction-plan', '经理发现老周没有赴约，正在找人替班。');
      await enter('cue-trigger', '听录音');
      await enter('cue-lines', '录音中有两个人的脚步声。\n门缝里多了一张留言。');
      await enter('cue-witnesses', '林夜');
      await tap('cue-scene');
      await click(tester, find.text('异常来电').last);
      await tap('cue-limit-add');
      await click(tester, key('cue-limit-band'));
      await enter('cue-bounds-band', '8');
      await enter('cue-bounds-band', '7', index: 1);
      expect(find.textContaining('下限不能大于上限'), findsOneWidget);
      await reveal(find.textContaining('下限不能大于上限'));
      await shot(tester, 'directions-warning');
      await enter('cue-bounds-band', '7');
      expect(find.textContaining('下限不能大于上限'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await shot(tester, 'directions-cue');
      await checkWidths(tester, 'directions-cue');
      final initial = tester.view.physicalSize;
      tester.view.physicalSize = const Size(385, 672);
      await tester.pumpAndSettle();
      await reveal(key('cue-bounds-band'));
      await shot(tester, 'directions-bounds-385');
      tester.view.physicalSize = initial;
      await tester.pumpAndSettle();
      await tap('direction-new');
      await enter('cue-trigger', '听录音');
      await enter('cue-lines', '门关上了。');
      expect(find.textContaining('触发词不能重复'), findsOneWidget);
      await tap('direction-delete');
      expect(find.text('林夜'), findsWidgets);
      await reveal(find.text('主持与结局'));
      await click(tester, find.text('主持与结局'));
      expect(find.text('白灯\n空电梯'), findsOneWidget);
      await tap('direction-save');
      await tester.pump(const Duration(milliseconds: 500));
      GameDirection read() => library.draft(draft.id).direction!;
      final cue = read().cues['听录音']!;
      expect(cue.scene, draft.scenes.firstWhere((s) => s.name == '异常来电').id);
      expect(cue.witnesses, '林夜');
      expect(cue.lines, hasLength(2));
      expect(cue.conditions.single.minimum, 7);
      expect(cue.conditions.single.maximum, 7);
      expect(read().plan, contains('找人替班'));
      await click(tester, find.text('玩法与规则').first);
      await tap('links-band');
      await shot(tester, 'directions-links');
      await click(tester, find.text('幕后导演 · 听录音'));
      expect(key('cue-trigger'), findsOneWidget);
      await tap('direction-delete');
      await click(tester, find.text('取消'));
      expect(read().cues.keys, ['听录音']);
      await click(tester, find.text('剧情与结局').first);
      await tap('scene-${cue.scene}');
      await click(tester, find.byTooltip('编辑场景').first);
      await tap('cue-from-scene-听录音');
      expect(key('cue-trigger'), findsOneWidget);
      await click(tester, find.text('取消'));
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester, workshop: true, lang: 'en', dark: false);
      await click(tester, find.text('Project settings').first);
      await click(tester, find.text('Story direction'));
      await click(tester, find.text('Director'));
      tester.view.physicalSize = const Size(385, 672);
      await tester.pumpAndSettle();
      await reveal(key('cue-bounds-band'));
      await shot(tester, 'directions-light-385');
      await tap('direction-save');
      await tester.pump(const Duration(milliseconds: 500));
      expect(read().plan, contains('找人替班'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A09 A18 bound library campaign holds its edition across upgrades',
    (tester) async {
      final draft = GameProject.blank('春夜渡')
        ..direction = const GameDirection(
          style: GameFreedom.guided,
          brief: '老周是船家',
          cues: {
            '离开': GameCue(['对岸灯灭了']),
          },
        );
      final entry = draft.addScene('老渡口')..body = '江上有一艘小船。';
      library.saveDraft(draft);
      final v1 = library.publishGame(draft);
      final offline = library.startGame(v1);
      final controller = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(controller.ensureLoaded);
      await mount(tester, books: false);
      await click(tester, find.byKey(ValueKey(v1.id)));
      await click(tester, find.text('开始游玩'));
      expect(find.text('本地主持人'), findsOneWidget);
      await shot(tester, 'campaign-start');
      await click(tester, find.text('与主持人开局'));
      final game = controller.state.activeStory!;
      expect(game.timeline.origin, (work: v1.id, edition: 1));
      expect(game.timeline.game(game)!.at(0).body, entry.body);
      expect(game.timeline.performance(game).authorized, isNull);
      expect(controller.state.generating, isFalse);
      await drain(tester);
      final saved = (await tester.runAsync(
        storage.loadAll,
      ))!.stories.firstWhere((s) => s.id == game.id);
      expect(saved.timeline.origin, game.timeline.origin);
      expect(saved.timeline.game(saved)!.project.direction!.brief, '老周是船家');
      library.indexAdventures([game]);
      expect(
        library.list(WorkKind.adventure).where((w) => w.title == game.title),
        hasLength(1),
      );
      entry.body = '桥建好了。';
      draft.direction = const GameDirection(
        style: GameFreedom.free,
        requireModel: true,
      );
      library.saveDraft(draft);
      final v2 = library.publishGame(draft);
      expect(v2.edition, 2);
      expect(() => library.startGame(v2), throwsStateError);
      expect(library.resumeGame(offline.id).at(offline.head).body, '江上有一艘小船。');
      expect(game.timeline.game(game)!.at(0).body, '江上有一艘小船。');
      await mount(tester, workshop: true);
      await click(tester, find.text('项目设置').first);
      await click(tester, find.text('临时协作'));
      await shot(tester, 'team-permission');
      await click(tester, find.text('允许协作'));
      expect(
        providers
            .read(gameDesignerToolsProvider(draft.id))
            .tasks!
            .meter
            .value
            .remaining,
        1,
      );
      await click(tester, find.text('临时协作'));
      await click(tester, find.text('停止并撤销授权'));
      expect(
        providers
            .read(gameDesignerToolsProvider(draft.id))
            .tasks!
            .meter
            .value
            .remaining,
        0,
      );
      await click(tester, find.text('剧情推演'));
      await shot(tester, 'game-guidance');
      await click(tester, find.text('允许出现新结局'));
      await click(tester, find.text('保存'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(library.draft(draft.id).direction!.openEnd, isTrue);
      await mount(tester, books: false);
      await click(tester, find.byKey(ValueKey(v1.id)));
      await shot(tester, 'campaign-editions');
      expect(find.text('离线游玩 · v1'), findsOneWidget);
      await click(tester, find.text('继续游玩'));
      expect(
        controller.state.activeStory!.timeline.origin,
        game.timeline.origin,
      );
      await click(tester, find.text('离线游玩 · v1'));
      expect(find.text('江上有一艘小船。'), findsOneWidget);
      await drain(tester);
    },
  );

  testWidgets(
    'A19 authorize, dismiss, cancel and preview a commissioned shop without changing its sibling',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final ctrl = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(ctrl.ensureLoaded);
      ctrl.updateReadingPrefs(
        ctrl.state.readingPrefs.copyWith(stageForNew: true),
      );
      final home = ctrl.createStory(
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: '云外药庐',
        opening: '丹炉熄了火，篱外响起货郎的摇铃声。',
      );
      final source = apothecary();
      library.saveDraft(source);
      TextStory now() =>
          providers.read(textStudioControllerProvider).activeStory!;
      GameSession session() => now().timeline.game(now())!;
      final original = GameSession.preview(source);
      ctrl.playOnBranch(home, '推开院门', original);
      final brewed = original.follow(0, 0, (_, _, _) => 1);
      ctrl.playOnBranch(now(), '炼得一枚清心丹', brewed);
      final before = now();
      final depth = before.blocks.length;
      void offer() => ctrl.updateStoryById(
        home.id,
        (s) => s.copyWith(
          timeline: s.timeline.capture(s, [], brief: '在山下开间丹铺，卖一枚清心丹收二十七钱。'),
        ),
      );
      offer();
      var calls = 0;
      final slow = Completer<GameTaskResult>();
      NaiAgentCancellation? running;
      branchRunner = (model, system, body, stop) async {
        calls++;
        expect(model.id, 'short');
        expect(body, isNot(contains('私人药方')));
        expect(body, isNot(contains('山门钥匙')));
        expect(body, isNot(contains('幕后')));
        expect((jsonDecode(body)['existing'] as List).first['initial'], 3);
        if (calls == 1) return (text: '{}', tokens: 1);
        if (calls == 2) {
          running = stop;
          return slow.future;
        }
        return (text: shopReply, tokens: 35);
      };
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.stories;
      await drain(tester);
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
      );
      Future<void> press(String key) => click(tester, find.byKey(Key(key)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rp-offer')), findsNothing);
      await press('stage-skip');
      expect(calls, 0);
      expect(now().blocks, hasLength(depth));
      await shot(tester, 'branch-offer');
      await press('rp-offer');
      await press('commission-decline');
      expect(find.byKey(const Key('rp-offer')), findsNothing);
      expect(calls, 0);
      expect(now().blocks, hasLength(depth));
      offer();
      await tester.pumpAndSettle();
      await press('rp-offer');
      await shot(tester, 'branch-approve');
      await checkWidths(tester, 'branch-approve');
      await press('commission-model');
      await click(tester, find.text('小模型'));
      expect(calls, 0);
      await press('commission-approve');
      expect(find.textContaining('未通过本线检查'), findsOneWidget);
      expect(now().blocks, hasLength(depth));
      await press('commission-approve');
      await press('commission-stop');
      expect(running!.isCancelled, isTrue);
      slow.complete((text: shopReply, tokens: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('commission-apply')), findsNothing);
      await press('commission-approve');
      await shot(tester, 'branch-review');
      await checkWidths(tester, 'branch-review');
      await press('commission-preview');
      await shot(tester, 'branch-try');
      expect(find.text('清心丹   3'), findsOneWidget);
      await click(tester, find.text('卖一枚').hitTestable());
      expect(find.text('银钱   27'), findsOneWidget);
      await shot(tester, 'branch-preview-sale');
      expect(now().blocks, hasLength(depth));
      expect(session().project.panels, isEmpty);
      await click(tester, find.byTooltip('返回'));
      await press('commission-apply');
      expect(now().blocks, hasLength(depth + 1));
      final opened = now();
      expect(opened.timeline.isRuleTurn(opened.blocks.last), isFalse);
      expect(session().visit(0).frame.values['pill'], 3);
      expect(session().visit(0).frame.minute, 8);
      expect(session().project.panels.single.name, '山下丹铺');
      await click(tester, find.text('卖一枚').hitTestable());
      await shot(tester, 'branch-sold');
      await checkWidths(tester, 'branch-sold');
      expect(calls, 3);
      expect(now().blocks, hasLength(depth + 2));
      expect(now().timeline.isRuleTurn(now().blocks.last), isTrue);
      expect(session().visit(0).frame.values['pill'], 2);
      expect(session().visit(0).frame.values['silver'], 27);
      await drain(tester);
      await tester.runAsync(() async {
        final saved = (await storage.loadAll()).stories.singleWhere(
          (s) => s.id == home.id,
        );
        final sold = saved.timeline.game(saved)!;
        expect(sold.visit(0).frame.values['silver'], 27);
        final past = saved.timeline.restore(saved, before.blocks.last)!.story;
        expect(past.timeline.game(past)!.project.panels, isEmpty);
        final shelf = saved.timeline.restore(saved, opened.blocks.last)!.story;
        expect(shelf.timeline.game(shelf)!.visit(0).frame.values['pill'], 3);
      });
      expect(library.draft(source.id).panels, isEmpty);
      await click(tester, find.byTooltip('返回'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => ctrl.continueWorldline(home.id, before.blocks.last),
      );
      expect(session().project.panels, isEmpty);
      final sibling = session().follow(0, 1, (_, _, _) => 1);
      ctrl.playOnBranch(now(), '闭关', sibling);
      expect(session().project.panels, isEmpty);
      expect(now().timeline.brief(now()), isNull);
      await drain(tester);
    },
  );

  testWidgets(
    'A19 explicit branch consent, offline controls and RP design return',
    (tester) async {
      final controller = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(controller.ensureLoaded);
      final start = controller.createStory(
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: '荒渡',
        opening: '沿着江岸北上。',
      );
      final draft = GameProject.blank('江边一封信')
        ..description = '午夜之前，替陌生人寄出最后一封信。';
      final shore = draft.addScene('渡口')..body = '江上最后一盏渔火明明灭灭。';
      final post = draft.addScene('过江')..body = '你把信封交给了船家。';
      shore.choices.add(SceneChoice(label: '托人寄信', target: post.id));
      library.saveDraft(draft);
      final missing = GameProject.blank('山城旧地图')..description = '在古道边勘定一条新路。';
      missing.addScene('失落')
        ..body = '地图'
        ..art = 'a' * 64;
      library.saveDraft(missing);
      await mount(
        tester,
        child: Consumer(
          builder: (context, ref, _) => Center(
            child: TextButton(
              onPressed: () =>
                  openBranchGame(context, ref, controller.state.activeStory!),
              child: const Text('测试入口'),
            ),
          ),
        ),
      );
      await click(tester, find.text('测试入口'));
      await click(tester, find.text(draft.title));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.state.activeStory!.blocks, hasLength(1));
      await click(tester, find.text('测试入口'));
      await click(tester, find.text(missing.title));
      await click(tester, find.byKey(const Key('branch-start')));
      expect(find.textContaining('玩法未能启动'), findsOneWidget);
      expect(controller.state.activeStory!.blocks, hasLength(1));
      await click(tester, find.text(draft.title));
      await checkWidths(tester, 'branch-confirm');
      await click(tester, find.byKey(const Key('branch-start')));
      expect(find.text('托人寄信'), findsOneWidget);
      expect(find.text('世界线'), findsNothing);
      await click(tester, find.text('托人寄信'));
      expect(find.text(post.body), findsOneWidget);
      await shot(tester, 'branch-play');
      await click(tester, find.byTooltip('返回'));
      await checkWidths(tester, 'branch-active');
      expect(controller.state.activeStory!.blocks, hasLength(3));
      await click(tester, find.text('继续游玩'));
      expect(find.text(post.body), findsOneWidget);
      await click(tester, find.byTooltip('返回'));
      await click(tester, find.text('停用玩法'));
      expect(controller.state.activeStory!.blocks, hasLength(4));
      await click(tester, find.text('设计玩法'));
      expect(providers.read(gameProjectIdProvider), start.id);
      expect(
        providers.read(textStudioSubPageProvider),
        TextStudioSubPage.workshop,
      );
      final linked = library.draft(start.id);
      expect(linked.title, start.title);
      linked.addScene('渡口').body = '江上最后一盏渔火明明灭灭。';
      library.saveDraft(linked);
      await mount(tester, workshop: true);
      expect(find.text('更新游戏库'), findsNothing);
      expect(find.text('推送至游戏库'), findsNothing);
      await click(tester, find.byKey(const Key('trial-menu')));
      expect(find.text('推送至游戏库'), findsOneWidget);
      await shot(tester, 'rp-publish-menu');
      await tester.tapAt(const Offset(10, 100));
      await tester.pumpAndSettle();
      await click(tester, find.text('回到对话'));
      expect(
        providers.read(textStudioSubPageProvider),
        TextStudioSubPage.stories,
      );
      expect(controller.state.activeStory!.id, start.id);
      expect(
        library.list(WorkKind.adventure).where((w) => w.source.node == 'game'),
        isEmpty,
      );
      await drain(tester);
    },
  );

  testWidgets(
    'P4 author settings undo and preview share the pinned player boundary',
    (tester) async {
      final draft = GameProgram.fromSource(
        File('tool/game_workshop/examples/lunar.wof.json').readAsStringSync(),
      );
      library.saveDraft(draft);
      await mount(tester, workshop: true);
      expect(find.text('edit 7'), findsNothing);
      await shot(tester, 'program-project');
      await checkWidths(tester, 'program-project');
      await click(tester, find.text('编辑项目文件'));
      await tester.enterText(find.byType(EditableText).last, 'bad');
      await click(tester, find.text('保存'));
      expect(find.textContaining('无法读写项目文件'), findsOneWidget);
      await click(tester, find.text('取消'));
      expect(library.drafts().single.title, draft.title);
      await click(tester, find.text('编辑项目文件'));
      await tester.enterText(
        find.byType(EditableText).last,
        GameProgram.source(draft).replaceFirst('候月台', '潮汐站'),
      );
      await click(tester, find.text('保存'));
      await tester.pump(const Duration(milliseconds: 420));
      expect(library.drafts().single.title, '潮汐站');
      await click(tester, find.text('制作界面'));
      await click(tester, find.text('edit 7'));
      expect(library.drafts().single.program!.settings['target'], 5);
      await click(tester, find.byTooltip('撤销上次设定'));
      expect(library.drafts().single.program!.settings['target'], 7);
      await click(tester, find.text('edit 7'));
      await click(tester, find.text('试玩'));
      await click(tester, find.text('play 5 / 0'));
      expect(find.text('play 5 / 2'), findsOneWidget);
      await click(tester, find.byTooltip('返回'));
      await click(tester, find.text('项目概览'));
      await click(tester, find.text('推送至游戏库'));
      final work = library.list(WorkKind.adventure).single;
      expect(library.plays(work.id), isEmpty);
      await tester.runAsync(() async {
        await storage.saveStories([], lastActiveStoryId: null);
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      await mount(tester, books: false);
      await click(tester, find.byKey(ValueKey(work.id)));
      await click(tester, find.text('开始游玩'));
      await click(tester, find.text('play 5 / 0'));
      await click(tester, find.text('世界线'));
      expect(find.text('play 5 / 2'), findsNothing);
      final run = library.resumeGame(library.plays(work.id).single.id);
      expect(run.visit(run.head).frame.custom!['phase'], 2);
    },
  );

  testWidgets('Workshop basic fields scroll between fixed title and actions', (
    tester,
  ) async {
    final game = GameProgram.fromSource(
      File('tool/game_workshop/examples/lunar.wof.json').readAsStringSync(),
    );
    game.program!.settings = {
      'target': 7,
      'radio': [
        for (var i = 1; i <= 7; i++) [i, '第 $i 站', '远处有细碎的声音。', '打开电台，静静地听。'],
      ],
      'limit': 4,
    };
    library.saveDraft(game);
    await mount(tester, workshop: true);
    await click(tester, find.text('制作界面'));
    await click(tester, find.byTooltip('基础字段'));
    await shot(tester, 'basic-fields-top');
    tester.view.physicalSize = const Size(720, 480);
    await tester.pumpAndSettle();

    Future<void> wheel(Offset at, double dy) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: at, scrollDelta: Offset(0, dy)),
      );
      await tester.pumpAndSettle();
    }

    final first = find.byKey(const ValueKey('field/target'));
    final last = find.byKey(const ValueKey('field/limit'));
    final title = find.text('基础字段');
    final save = find.text('保存');
    final header = tester.getRect(title), footer = tester.getRect(save);
    expect(last.hitTestable(), findsNothing);
    await tester.enterText(first, '12');
    await tester.pumpAndSettle();
    final start = tester.getCenter(first);
    await wheel(start, 40);
    expect(tester.getCenter(first).dy, lessThan(start.dy));
    await wheel(tester.getCenter(find.text('radio')), 3000);
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(last).dy, lessThan(footer.top));
    expect(tester.getRect(title), header);
    expect(tester.getRect(save), footer);
    await shot(tester, 'basic-fields-bottom');
    await tester.enterText(last, '9');
    await tester.pumpAndSettle();
    await wheel(Offset(header.left - 10, tester.getCenter(last).dy), -3000);
    expect(first.hitTestable(), findsOneWidget);
    await click(tester, save);
    final saved = library.draft(game.id).program!.settings;
    expect(saved['target'], 12);
    expect(saved['limit'], 9);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'A16 private editors move, rename and hide without touching the published game',
    (tester) async {
      final game = GameProgram.fromSource(
        File('tool/game_workshop/examples/lunar.wof.json').readAsStringSync(),
      );
      game.program!.editors.add(GameEditor('map', '星图布置', 'return "布局";'));
      library.saveDraft(game);
      final work = library.publishGame(game);
      await mount(tester, workshop: true);
      expect(find.text('整理页面'), findsNothing);
      final row = find.byKey(const ValueKey('page-map'));
      final drag = await tester.startGesture(
        tester.getCenter(row),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(0, -8));
        await tester.pump(const Duration(milliseconds: 70));
      }
      await drag.up();
      await tester.pumpAndSettle();
      await tester.tap(row, buttons: 2);
      await tester.pumpAndSettle();
      await shot(tester, 'game-page-order');
      await click(tester, find.text('重命名'));
      await tester.enterText(
        find.descendant(of: row, matching: find.byType(EditableText)),
        '星图预览',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('page-main')), buttons: 2);
      await tester.pumpAndSettle();
      await click(tester, find.text('从侧栏隐藏'));
      expect(find.text('星图预览'), findsOneWidget);
      expect(find.text('制作界面'), findsNothing);
      final result = library.draft(game.id).program!;
      // Only the workshop navigation changes. Keep the designer's first editor.
      expect(result.editors.map((e) => e.id), ['main', 'map']);
      expect(result.editors.first.hidden, true);
      expect(library.pageOrder(library.projectFiles(game)), [
        'editor:map',
        'editor:main',
      ]);
      expect(result.settings, game.program!.settings);
      await click(tester, find.text('基础字段'));
      await tester.enterText(find.byKey(const ValueKey('field/target')), 'NaN');
      await tester.pumpAndSettle();
      expect(find.text('请检查标记的数值'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('field/target')),
        '1200',
      );
      await tester.pumpAndSettle();
      await click(tester, find.text('保存'));
      expect(library.draft(game.id).program!.settings['target'], 1200);
      await click(tester, find.text('撤销上次设定'));
      expect(library.draft(game.id).program!.settings['target'], 7);
      expect(library.publishedGame(work).program!.editors, isEmpty);
      await click(tester, find.text('已隐藏页面'));
      await click(tester, find.text('制作界面'));
      expect(find.text('制作界面'), findsOneWidget);
    },
  );

  testWidgets('RC5 custom editor icons, editable templates and removal', (
    tester,
  ) async {
    final game = GameProgram.fromSource(
      File('tool/game_workshop/examples/lunar.wof.json').readAsStringSync(),
    );
    game.program!.settings['items'] = [
      {'name': '北岸', 'count': 9},
    ];
    library.saveDraft(game);
    await mount(tester, workshop: true);
    await click(tester, find.text('添加制作页'));
    await shot(tester, 'rc5-templates');
    await click(tester, find.text('数据表格'));
    await click(tester, find.text('关联已有数据 · items'));
    await click(tester, find.text('添加'));
    final created = library.draft(game.id).program!;
    expect(created.settings, game.program!.settings);
    final page = created.editors.last;
    expect(page.title, '数据表格');
    expect(page.code, contains('"field":"items"'));
    final row = find.byKey(ValueKey('page-${page.id}'));
    await tester.tap(row, buttons: 2);
    await tester.pumpAndSettle();
    await click(tester, find.text('更换图标'));
    await click(tester, find.byKey(const ValueKey('icon-backpack')));
    await click(tester, find.byKey(const ValueKey('badge-star')));
    await shot(tester, 'rc5-icon');
    await click(tester, find.text('保存'));
    final saved = library.draft(game.id).program!.editors.last;
    expect((saved.icon, saved.badge), ('backpack', 'star'));
    await tester.tap(row, buttons: 2);
    await tester.pumpAndSettle();
    await click(tester, find.text('删除制作页'));
    await click(tester, find.text('删除制作页').last);
    final after = library.draft(game.id).program!;
    expect(after.editors, hasLength(1));
    expect(after.settings, game.program!.settings);
    expect(after.player, game.program!.player);
  });

  testWidgets('RC5 project menu moves to trash, restores last project', (
    tester,
  ) async {
    final first = GameProject.blank('第一册'), second = GameProject.blank('第二册');
    library.saveDraft(first);
    library.saveDraft(second);
    await mount(tester, workshop: true);
    await click(tester, find.text('项目设置'));
    Future<void> remove(GameProject p) async {
      await click(tester, find.byKey(const Key('game-project-button')));
      await tester.tap(find.byKey(ValueKey('project-${p.id}')), buttons: 2);
      await tester.pumpAndSettle();
      await shot(tester, 'rc5-project-menu');
      await click(tester, find.text('删除项目'));
      await shot(tester, 'rc5-delete');
      await click(tester, find.text('移入回收站'));
    }

    await remove(first);
    expect(find.byKey(const Key('game-title')), findsOneWidget);
    await remove(second);
    expect(library.drafts(), isEmpty);
    await click(tester, find.byKey(const Key('workshop-recover')));
    await click(tester, find.text('还原').first);
    expect(library.drafts().single.title, second.title);
    expect(library.recycledDrafts().single.title, first.title);
  });

  testWidgets(
    'RC5 create folders, reorder and move the open document back to root',
    (tester) async {
      final project = GameProject.blank('星河');
      library.saveDraft(project);
      final root = library.projectFiles(project);
      for (final name in ['手稿', '蓝图']) {
        File('${root.path}/$name.md').writeAsStringSync(name);
      }
      await mount(tester, workshop: true);
      await click(tester, find.byKey(const Key('workshop-new-md')));
      await click(tester, find.text('新建文件夹'));
      final input = find.descendant(
        of: find.byKey(const Key('workshop-create-name')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(input, '手记');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(Directory('${root.path}/手记').existsSync(), isTrue);
      Finder row(String name) => find.text(name).first;
      Future<void> drag(String name, String to, {double edge = 0}) async {
        final start = tester.getCenter(row(name));
        final end = tester.getCenter(row(to)) + Offset(0, edge);
        final gesture = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveTo(start + const Offset(24, 0));
        await tester.pump();
        await gesture.moveTo(end);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
      }

      await drag('蓝图.md', '手记', edge: -12);
      expect(
        tester.getTopLeft(row('蓝图.md')).dy,
        lessThan(tester.getTopLeft(row('手记')).dy),
      );
      await drag('蓝图.md', '手稿.md', edge: 12);
      expect(
        tester.getTopLeft(row('蓝图.md')).dy,
        greaterThan(tester.getTopLeft(row('手稿.md')).dy),
      );
      await click(tester, row('蓝图.md'));
      await click(tester, find.text('编辑'));
      await tester.enterText(
        find.byKey(const Key('workshop-file-editor')),
        '第十三阶的灯亮了。',
      );
      await drag('蓝图.md', '手记');
      expect(File('${root.path}/手记/蓝图.md').readAsStringSync(), '第十三阶的灯亮了。');
      expect(find.byKey(const Key('workshop-file-editor')), findsOneWidget);
      await shot(tester, 'rc5-folders');
      await drag('蓝图.md', '项目文件');
      expect(File('${root.path}/蓝图.md').readAsStringSync(), '第十三阶的灯亮了。');
      expect(File('${root.path}/手记/蓝图.md').existsSync(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('RC5 workspace split, conflicting edits and both photo strips', (
    tester,
  ) async {
    final project = GameProject.blank('海雾');
    library.saveDraft(project);
    final root = library.projectFiles(project);
    final file = File('${root.path}/故事.md')..writeAsStringSync('# 参考');
    for (final i in [1, 2, 3]) {
      File('${root.path}/view$i.jpg').writeAsBytesSync(searail);
    }
    await mount(tester, workshop: true);
    final split = find.byKey(const Key('workshop-divider'));
    final footer = find.byKey(const Key('workshop-footer'));
    final old = tester.getRect(footer);
    final start = tester.getCenter(split);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    for (final delta in [50.0, 125.0, 200.0]) {
      await gesture.moveTo(start + Offset(0, delta));
    }
    await tester.pump();
    expect(tester.getCenter(split).dy, closeTo(start.dy + 200, .5));
    await gesture.moveTo(start + const Offset(0, 80));
    await tester.pump();
    expect(tester.getCenter(split).dy, closeTo(start.dy + 80, .5));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(library.preference('workshop.split'), greaterThan(42));
    expect(tester.getRect(footer), old);
    await click(tester, find.text('故事.md'));
    await click(tester, find.text('编辑'));
    await tester.enterText(
      find.byKey(const Key('workshop-file-editor')),
      '桌面修改',
    );
    file.writeAsStringSync('外部修改');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(file.readAsStringSync(), '外部修改');
    await click(tester, find.text('另存副本'));
    expect(File('${root.path}/故事 (2).md').readAsStringSync(), '桌面修改');
    // Both strips read file headers independently of the image cache. Finish
    // each read before dismissing its viewer and deleting the test files.
    Future<void> waitForStrip() => waitFor(tester, () {
      final strip = tester
          .widgetList<ViewerFilmstrip>(find.byType(ViewerFilmstrip))
          .last;
      final photos = strip.photos!;
      return photos.length == 3 &&
          photos.every((p) => p.width > 0 && p.height > 0);
    });
    await click(tester, find.text('view1.jpg'));
    await waitForStrip();
    await shot(tester, 'rc5-photos');
    expect(find.byKey(const Key('viewer-filmstrip')), findsOneWidget);
    await click(tester, find.byKey(const Key('workshop-expand-image')));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await waitForStrip();
    await shot(tester, 'rc5-zoom');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('view2.jpg'), findsNWidgets(2));
  });
  testWidgets(
    'A18 project sidebar, private files, stale local text, handoff and undo',
    (tester) async {
      final project = GameProject.blank('白鹭湾');
      library.saveDraft(project);
      await mount(tester, workshop: true, size: const Size(1480, 840));
      final channel = gameDesignerControllerProvider(project.id);
      await tester.runAsync(() async {
        await providers.read(channel).ready;
      });
      final ctrl = providers.read(channel);
      expect(ctrl.initializationError, isNull);
      await click(tester, find.text('设计师'));
      expect(find.text('一起做个怎样的游戏？'), findsOneWidget);
      expect(find.textContaining('完全权限'), findsNothing);
      await shot(tester, 'game-designer');
      await click(tester, find.byKey(const Key('workshop-new-md')));
      await click(tester, find.text('新建 Markdown'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('workshop-file-editor')),
        '## 初稿',
      );
      expect(find.text('新建文档.md'), findsWidgets);
      await tester.pump(const Duration(milliseconds: 480));
      await click(tester, find.text('项目设置').last);
      await tester.enterText(find.byKey(const Key('game-title')), '手写标题');
      final tool = providers.read(gameDesignerToolsProvider(project.id));
      final read = await tool.execute('game_read', {}, NaiAgentCancellation());
      expect(read['details']['title'], '手写标题');
      await tool.execute('game_edit', {
        'revision': read['details']['revision'],
        'reason': '拟定篇名',
        'ops': [
          {'path': '/title', 'value': '白鹭湾的信'},
        ],
      }, NaiAgentCancellation());
      await tester.pumpAndSettle();
      expect(find.text('白鹭湾的信'), findsWidgets);
      expect(
        File('${read['details']['projectFiles']}/新建文档.md').readAsStringSync(),
        '## 初稿',
      );
      await click(tester, find.text('设计变更'));
      expect(find.text('拟定篇名'), findsOneWidget);
      await click(tester, find.text('撤销这次修改'));
      expect(library.draft(project.id).title, '手写标题');
      await tester.runAsync(() async {
        await ctrl.saveComposer('给我留一间房');
        final other = GameProject.blank('甲板');
        library.saveDraft(other);
        final next = providers.read(gameDesignerControllerProvider(other.id));
        await next.ready;
        expect(next.selected?.composer.text, isEmpty);
        expect(
          next.selected?.workspace.directory.path,
          isNot(ctrl.selected?.workspace.directory.path),
        );
        await next.close();
        await ctrl.close();
      });
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'A16 narrow graph follows a destination outside the canvas without resetting zoom',
    (tester) async {
      final project = GameProject.blank('渡船夜航');
      final scenes = [
        for (final name in ['码头', '登船', '远灯', '渡口'])
          project.addScene(name)..body = '夜色中的$name。',
      ];
      for (var i = 0; i < scenes.length - 1; i++) {
        scenes[i].choices.add(
          SceneChoice(
            label: '前往${scenes[i + 1].name}',
            target: scenes[i + 1].id,
          ),
        );
      }
      library.saveDraft(project);
      await mount(tester, workshop: true, size: const Size(385, 975));
      await click(tester, find.byTooltip('展开项目栏'));
      await click(tester, find.text('剧情与结局'));
      expect(find.text(project.title), findsOneWidget);
      expect(find.text('剧情与结局'), findsOneWidget);
      final viewer = find.byType(InteractiveViewer);
      final camera = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      final scale = camera.value.getMaxScaleOnAxis();
      void visible(int index) {
        final graph = tester.getRect(viewer);
        final node = tester.getRect(
          find.byKey(ValueKey('scene-${scenes[index].id}')),
        );
        expect(graph.contains(node.topLeft), isTrue);
        expect(graph.contains(node.bottomRight), isTrue);
        expect(camera.value.getMaxScaleOnAxis(), closeTo(scale, .001));
      }

      visible(0);
      visible(1);
      await shot(tester, 'graph-steps');
      for (var i = 1; i < scenes.length; i++) {
        await click(tester, find.byKey(const ValueKey('destination-0')));
        visible(i);
        expect(find.text(scenes[i].body), findsWidgets);
      }
      await shot(tester, 'graph-arrival');
    },
  );

  testWidgets(
    'A16 scene map navigates joined routes, search and spoiler control without playing',
    (tester) async {
      final project = GameProject.blank('雾港来信');
      final a = project.addScene('海边灯塔')..body = '灯光闪了三下。';
      final b = project.addScene('涨潮')..body = '水面高过昨日的刻痕。';
      final c = project.addScene('老人的船')..body = '一艘船靠近。';
      final end = project.addScene('第三封信')..body = '旧报纸里的秘密。';
      a.choices.addAll([
        SceneChoice(label: '等候', target: b.id),
        SceneChoice(label: '沿海岸走', target: c.id),
      ]);
      b.choices.add(SceneChoice(label: '登塔', target: end.id));
      c.choices.add(SceneChoice(label: '靠岸', target: end.id));
      c.choices.add(SceneChoice(label: '回头', target: a.id));
      library.saveDraft(project);
      await mount(tester, workshop: true, size: const Size(1260, 865));
      await click(tester, find.text('剧情与结局'));
      expect(find.text('回头'), findsOneWidget);
      await shot(tester, 'game-graph');
      await checkWidths(tester, 'game-graph');
      await tester.enterText(find.byKey(const Key('scene-search')), '报纸');
      await tester.pumpAndSettle();
      expect(find.text('1/1'), findsOneWidget);
      await click(tester, find.byKey(ValueKey('scene-${end.id}')));
      expect(find.text('旧报纸里的秘密。'), findsWidgets);
      await click(tester, find.byTooltip('编辑场景').first);
      await click(tester, find.byKey(const Key('trigger-secret')));
      expect(find.text('发现前不显示结局总数'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(library.draft(project.id).scenes.last.secretEnding, isTrue);
      await shot(tester, 'game-secret');
      await click(tester, find.text('项目设置').first);
      await click(tester, find.text('不剧透制作'));
      expect(find.text('第三封信'), findsNothing);
      expect(find.text('剧情与结局'), findsNothing);
      await click(tester, find.text('游戏检查'));
      expect(find.text('第三封信'), findsNothing);
      expect(find.textContaining('路径可达'), findsNothing);
      await click(tester, find.byTooltip('关闭').last);
      await click(tester, find.text('查看内容'));
      expect(find.text('第三封信'), findsWidgets);
      expect(library.list(WorkKind.adventure), isEmpty);
    },
  );

  testWidgets(
    'A16 workshop opens a playable sample with media and a collapsible rail',
    (tester) async {
      await mount(tester, workshop: true);
      await tester.runAsync(() async {
        await tester.tap(find.text('十三楼怪谈'));
        for (var count = 0; count < 200 && library.drafts().isEmpty; count++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pumpAndSettle();
      final draft = library.drafts().single;
      expect(draft.playable, true);
      expect(draft.scenes, hasLength(5));
      library.checkGameArt(draft);
      await shot(tester, 'workshop-overview');
      await checkWidths(tester, 'workshop-overview');
      await tester.runAsync(
        () => providers.read(gameDesignerControllerProvider(draft.id)).ready,
      );
      await click(tester, find.text('设计师').first);
      await shot(tester, 'workshop-overview-agent');
      await click(tester, find.text('设计师').first);
      await click(tester, find.byKey(const Key('intro-play')));
      expect(find.text(draft.scenes.first.body), findsWidgets);
      await click(tester, find.byTooltip('返回'));
      expect(library.list(WorkKind.adventure), isEmpty);
      await click(tester, find.byTooltip('收起项目栏'));
      expect(find.text('项目文件'), findsNothing);
      await click(tester, find.byTooltip('展开项目栏'));
      await click(tester, find.text('剧情与结局').first);
      expect(draft.scenes[2].portrait, draft.panels.single.art);
      await shot(tester, 'workshop-graph');
      final originalSize = tester.view.physicalSize;
      tester.view.physicalSize = const Size(1536, 941);
      await tester.pumpAndSettle();
      await click(tester, find.text('设计师').first);
      final graph = find.byType(InteractiveViewer);
      final area = tester.getRect(graph);
      for (final scene in draft.scenes) {
        final node = tester.getRect(find.byKey(ValueKey('scene-${scene.id}')));
        expect(area.contains(node.topLeft), isTrue);
        expect(area.contains(node.bottomRight), isTrue);
      }
      final edge = find.descendant(of: graph, matching: find.text('再等一分钟'));
      expect(tester.getRect(edge).width, greaterThanOrEqualTo(54));
      await shot(tester, 'workshop-graph-agent');
      await click(tester, find.text('设计师').first);
      tester.view.physicalSize = originalSize;
      await tester.pumpAndSettle();
      await checkWidths(tester, 'workshop-graph');
      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      final camera = viewer.transformationController!;
      final initial = camera.value.getMaxScaleOnAxis();
      await click(tester, find.byTooltip('缩小').first);
      expect(camera.value.getMaxScaleOnAxis(), closeTo(.8 * initial, .001));
      await click(tester, find.byTooltip('缩小').first);
      expect(camera.value.getMaxScaleOnAxis(), closeTo(.64 * initial, .001));
      await click(tester, find.byKey(const ValueKey('destination-0')));
      expect(camera.value.getMaxScaleOnAxis(), closeTo(.64 * initial, .001));
      expect(find.text(draft.scenes[1].body), findsOneWidget);
      await click(tester, find.byTooltip('显示全图'));
      await click(tester, find.text('场景列表'));
      await shot(tester, 'workshop-scenes');
      await click(tester, find.text('分支图'));
      await click(
        tester,
        find.byKey(ValueKey('scene-${draft.scenes.first.id}')),
      );
      await click(tester, find.byTooltip('编辑场景').first);
      await shot(tester, 'workshop-page');
      await checkWidths(tester, 'workshop-page');
      final studio = providers.read(textStudioControllerProvider.notifier);
      await tester.runAsync(studio.ensureLoaded);
      const bell = 'assets/sounds/text_studio/sfx_doorbell.ogg';
      final clip = (await tester.runAsync(
        () => studio.importGeneralAudio(
          sourcePath: bell,
          name: '门口的风铃',
          kindHint: 'sfx',
        ),
      ))!;
      Finder button(String s) => find.byKey(ValueKey(s));
      await tester.ensureVisible(button('scene-audio'));
      await click(tester, button('scene-audio'));
      await shot(tester, 'rc5-sound-lab');
      await click(tester, button('sound-load-effect'));
      final lookup = find.descendant(
        of: button('sound-pick-search'),
        matching: find.byType(EditableText),
      );
      await tester.enterText(lookup, '敲门');
      await tester.pump(const Duration(milliseconds: 350));
      expect(button('sound-select-builtin:rain'), findsNothing);
      expect(find.text('敲门声'), findsOneWidget);
      await click(tester, button('sound-pick-custom'));
      final choose = button('sound-select-custom:${clip.id}');
      await click(tester, choose);
      await shot(tester, 'rc5-sound-selection');
      await click(tester, button('sound-pick-apply'));
      await waitFor(
        tester,
        () =>
            find.text(clip.name).evaluate().length == 1 &&
            button('sound-pick-apply').evaluate().isEmpty,
      );
      await tester.pump(const Duration(milliseconds: 500));
      final changed = library.draft(draft.id).scenes.first;
      final bound = changed.sounds[GameTrack.effect]!;
      expect(changed.clipNames[bound], clip.name);
      expect(
        library.audioFile(bound).readAsBytesSync(),
        File(bell).readAsBytesSync(),
      );
      await click(tester, find.text('确定').last);
      await click(tester, find.byTooltip('查看原图'));
      await shot(tester, 'workshop-scene-art');
      await click(tester, find.byTooltip('关闭').last);
      await click(tester, find.text('试玩'));
      await shot(tester, 'workshop-play');
      await checkWidths(tester, 'workshop-play');
      await click(tester, find.byTooltip('阅读模式'));
      expect(find.text(draft.scenes.first.body), findsOneWidget);
      await shot(tester, 'workshop-reading');
      await click(tester, find.byTooltip('沉浸模式'));
      await click(tester, find.text('翻看值班簿'));
      expect(find.text('00:14'), findsOneWidget);
      await click(tester, find.text('再等一分钟'));
      expect(find.text('00:14'), findsOneWidget);
      final dial = find.byKey(ValueKey('dial-${draft.panels.single.id}'));
      await tester.tapAt(
        tester.getTopLeft(dial) + Offset(tester.getSize(dial).width * .4, 8),
      );
      await tester.pumpAndSettle();
      expect(find.text('7'), findsOneWidget);
      await shot(tester, 'workshop-radio');
      await click(tester, find.byTooltip('展开到主画面'));
      await shot(tester, 'focus-radio');
      await checkWidths(tester, 'focus-radio');
      await click(tester, find.byTooltip('收回面板'));
      expect(find.text('7'), findsOneWidget);
      await click(tester, find.text('再等一分钟'));
      expect(find.text('00:15'), findsOneWidget);
      await shot(tester, 'workshop-call');
      await checkWidths(tester, 'workshop-call');
      await click(tester, find.text('核实暗号'));
      expect(find.text('白灯'), findsOneWidget);
      await shot(tester, 'workshop-ending');
      await click(tester, find.text('世界线'));
      await click(tester, find.byKey(const ValueKey('orbit-node-3')));
      await click(tester, find.byKey(const Key('visit-continue')));
      await click(tester, find.text('打开门'));
      await click(tester, find.text('世界线'));
      await shot(tester, 'workshop-atlas');
      await checkWidths(tester, 'workshop-atlas');
      await click(tester, find.text('画册'));
      await shot(tester, 'workshop-album');
      await click(tester, find.text('星轨'));
      await click(tester, find.text('对照'));
      await click(tester, find.byKey(const ValueKey('orbit-node-4')));
      await shot(tester, 'workshop-compare');
      await click(tester, find.text('结束对照'));
      await click(tester, find.byTooltip('返回').last);
      expect(find.text('空电梯'), findsOneWidget);
      await tester.runAsync(
        () => providers.read(gameDesignerControllerProvider(draft.id)).close(),
      );
      expect(library.list(WorkKind.adventure), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A23 take over without advancing time, point to a choice and replay a copy',
    (tester) async {
      final game = (await tester.runAsync(
        () => workshopSamples(
          library,
        ).singleWhere((s) => s.name == '十三楼怪谈').open(),
      ))!;
      library.saveDraft(game);
      await mount(tester, workshop: true);
      final provider = gameDesignerControllerProvider(game.id);
      await tester.runAsync(() => providers.read(provider).ready);
      final ctrl = providers.read(provider);
      final agent = providers.read(gameDesignerToolsProvider(game.id));
      final result = (await tester.runAsync(
        () => agent.execute('game_trial', {
          'mode': 'start',
          'pause': true,
          'goal': '停在来电前一分钟，让我试试对讲机。',
          'steps': [
            {'id': '0'},
            {
              'id': 'dial:${game.panels.single.id}',
              'fields': {'value': '7'},
            },
          ],
        }, NaiAgentCancellation()),
      ))!;
      final String id = result['details']['trial'];
      GameTrial original() => library.trial(game.id, id)!;
      expect(original().current.frame.minute, 14);
      await tester.pumpAndSettle();
      await click(tester, find.text('试玩'));
      await shot(tester, 'trial-hold');
      await click(tester, find.text('接管试玩'));
      final next = find.byKey(const ValueKey('game-choice-0'));
      final point = tester.getCenter(next);
      await click(tester, find.byTooltip('标记问题'));
      await shot(tester, 'trial-mark');
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('trial-note')),
        '希望这里能看到调好频道后的指示灯。',
      );
      await tester.pumpAndSettle();
      await shot(tester, 'trial-feedback');
      await checkWidths(tester, 'trial-feedback');
      await click(tester, find.byKey(const Key('trial-post')));
      for (var i = 0; i < 200 && original().issues.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final issue = original().issues.single;
      expect(issue.target, 'game-choice-0');
      expect(issue.bounds, hasLength(4));
      expect(issue.image, isNotNull);
      expect(original().current.frame.minute, 14);
      await shot(tester, 'trial-contact');
      await click(tester, find.text('返回工坊').hitTestable());
      await click(tester, find.byKey(const Key('trial-menu')));
      await click(tester, find.text('往期试玩'));
      await click(tester, find.byKey(ValueKey('trial-$id')));
      await click(tester, find.byKey(const ValueKey('issue-0')));
      await shot(tester, 'trial-journal');
      await checkWidths(tester, 'trial-journal');
      await click(tester, find.byKey(const ValueKey('replay-0')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(library.trials(game.id), hasLength(2));
      await shot(tester, 'trial-retest');
      expect(find.text('已回到问题发生前'), findsOneWidget);
      await click(tester, find.text('接管试玩'));
      await click(tester, next);
      final fork = library.trial(game.id, library.trials(game.id).first.id)!;
      expect(fork.current.frame.minute, 15);
      expect(original().current.frame.minute, 14);
      await tester.runAsync(() => ctrl.close());
    },
  );

  testWidgets('A25 local report separates a seeded batch from actual play', (
    tester,
  ) async {
    final game = (await tester.runAsync(
      () =>
          workshopSamples(library).singleWhere((s) => s.name == '十三楼怪谈').open(),
    ))!;
    library.saveDraft(game);
    await mount(tester, workshop: true);
    await click(tester, find.byKey(const Key('trial-menu')));
    await shot(tester, 'trial-menu');
    await click(tester, find.text('游戏检查'));
    await shot(tester, 'trial-local');
    await click(tester, find.text('批量模拟').first);
    await click(tester, find.text('开始模拟'));
    await tester.pumpAndSettle();
    expect(library.trialReports(game.id).single['runs'], 100);
    expect(library.trials(game.id), isEmpty);
    await shot(tester, 'trial-batch');
    await checkWidths(tester, 'trial-batch');
    await click(tester, find.text('盲玩').first);
    await shot(tester, 'trial-blind');
    await click(tester, find.text('批量模拟').first);
    tester.view.physicalSize = const Size(385, 672);
    await tester.pumpAndSettle();
    final replay = find.byTooltip('按这条路线复测').at(2);
    await tester.ensureVisible(replay);
    await tester.pumpAndSettle();
    await click(tester, replay);
    await click(tester, find.text('接管试玩'));
    await shot(tester, 'trial-narrow');
    await click(tester, find.byTooltip('更多操作'));
    expect(find.text('设计师'), findsOneWidget);
    await shot(tester, 'trial-tools');
    await tester.tapAt(const Offset(10, 390));
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('game-choice-1'));
    await tester.ensureVisible(open);
    await click(tester, open);
    final trial = library.trial(game.id, library.trials(game.id).single.id)!;
    expect(trial.scene.name, '空电梯');
    expect(trial.current.frame.minute, 15);
    expect(library.list(WorkKind.adventure), isEmpty);
  });

  testWidgets(
    'A24 spoiler-free report stays closed until an individual reveal',
    (tester) async {
      final game = (await tester.runAsync(
        () => workshopSamples(
          library,
        ).singleWhere((s) => s.name == '十三楼怪谈').open(),
      ))!..spoilerFree = true;
      library.saveDraft(game);
      await mount(tester, workshop: true, dark: false);
      await click(tester, find.byKey(const Key('trial-menu')));
      await click(tester, find.text('游戏检查'));
      for (final title in ['白灯', '第一夜 · 值班室', '空电梯', '结局', '异常来电']) {
        expect(find.text(title), findsNothing);
      }
      await click(tester, find.text('批量模拟').first);
      await click(tester, find.text('开始模拟'));
      await shot(tester, 'trial-safe');
      expect(find.text('走到结局'), findsNothing);
      expect(find.textContaining('核实暗号'), findsNothing);
      await click(tester, find.text('查看内容').last);
      expect(find.text('第一夜 · 值班室'), findsOneWidget);
      expect(find.text('最后一分钟'), findsNothing);
      await click(tester, find.text('展开下一条'));
      expect(find.text('第一夜 · 值班室'), findsNothing);
      expect(find.text('最后一分钟'), findsOneWidget);
      expect(find.text('白灯'), findsNothing);
      await shot(tester, 'trial-safe-one');
    },
  );

  testWidgets('Workshop offers to republish a hidden game at narrow width', (
    tester,
  ) async {
    final game = GameProject.blank('夜航');
    game.addScene('甲板').body = '海面上升起薄雾。';
    library.saveDraft(game);
    final work = library.publishGame(game);
    library.setListed(work.id, false);

    await mount(tester, workshop: true, size: const Size(480, 800));
    await click(tester, find.byTooltip('推送至游戏库'));
    expect(library.list(WorkKind.adventure).single.id, work.id);
    expect(find.byTooltip('更新游戏库'), findsOneWidget);
  });

  testWidgets(
    'A16 workshop starts blank and does not publish unfinished pages',
    (tester) async {
      await mount(tester, workshop: true);
      await shot(tester, 'game-concept');
      await click(tester, find.text('选择模型'));
      expect(find.text('高'), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(find.text('示例模型')));
      await tester.pumpAndSettle();
      expect(find.text('高'), findsOneWidget);
      await click(tester, find.text('高'));
      await mouse.removePointer();
      expect(find.text('示例模型'), findsOneWidget);
      expect(find.text('高'), findsOneWidget);
      await click(tester, find.text('共同设计'));
      await click(tester, find.text('不剧透制作'));
      await tester.enterText(
        find.byKey(const Key('game-idea')),
        '希望做一间会在雨天出现的店铺。',
      );
      await tester.pumpAndSettle();
      await shot(tester, 'game-concept-selected');
      await checkWidths(tester, 'game-concept');
      await click(tester, find.text('新建项目'));
      expect(library.drafts().single.scenes, isEmpty);
      await shot(tester, 'game-blank');
      await checkWidths(tester, 'game-blank');
      final designer = gameDesignerControllerProvider(
        library.drafts().single.id,
      );
      await tester.runAsync(() => providers.read(designer).ready);
      await click(tester, find.text('共同设计'));
      expect(find.text('制作商店'), findsOneWidget);
      expect(find.text('检查与试跑'), findsNothing);
      await shot(tester, 'game-blank-agent');
      await click(tester, find.text('制作商店'));
      expect(find.textContaining('商品图片、价格、库存'), findsWidgets);
      expect(library.drafts().single.scenes, isEmpty);
      await click(tester, find.text('设计师').first);
      expect(find.byKey(const Key('intro-add')), findsOneWidget);
      await click(tester, find.text('添加制作页'));
      await shot(tester, 'game-add');
      await click(tester, find.text('新建场景'));
      await click(tester, find.text('推送至游戏库'));
      expect(library.list(WorkKind.adventure), isEmpty);
      expect(library.drafts().single.scenes, hasLength(1));
      await tester.enterText(find.byType(EditableText).last, '夜色渐深，巷口的店铺点起了灯。');
      await tester.pump(const Duration(milliseconds: 500));
      await click(tester, find.text('推送至游戏库'));
      expect(library.list(WorkKind.adventure).single.edition, 1);
      expect(find.text('更新游戏库'), findsOneWidget);
      expect(find.text('推送至游戏库'), findsNothing);
      await shot(tester, 'game-published');
      await tester.runAsync(() => providers.read(designer).close());
    },
  );

  testWidgets(
    'A15 floating, docked and inline panels share one state, history stays put',
    (tester) async {
      final p = GameProject.blank('海上气象站')..layout = PanelLayout.dock;
      p.stats.addAll([
        GameStat(id: 'x', name: '气压', initial: 1013),
        GameStat(id: 'y', name: '电量', initial: 80, floor: 0),
      ]);
      final panel = p.addPanel('遥测终端')
        ..body = '信号来自北岸的浮标。每次采样需要三分钟。'
        ..fields.addAll(['x', 'y']);
      panel.choices.add(
        SceneChoice(
          label: '采集读数',
          target: '',
          rule: const GameRule(
            minutes: 3,
            effects: [GameEffect('x', delta: -2), GameEffect('y', delta: -5)],
          ),
        ),
      );
      library.saveDraft(p);
      await mount(tester, workshop: true);
      await click(tester, find.text('遥测终端').first);
      await shot(tester, 'panel-editor');
      await click(tester, find.text('存为模板'));
      expect(find.text('已保存面板模板'), findsOneWidget);
      await click(tester, find.text('添加制作页'));
      await click(tester, find.text('从模板添加'));
      await shot(tester, 'panel-bind');
      await click(tester, find.text('取消'));
      expect(library.drafts().single.panels, hasLength(1));
      await click(tester, find.text('试玩'));
      await click(tester, find.text('采集读数'));
      expect(find.text('00:03'), findsOneWidget);
      await shot(tester, 'panel-dock');
      await click(tester, find.byTooltip('浮动面板'));
      await tester.drag(
        find.byKey(const Key('panel-drag')),
        const Offset(-180, 90),
      );
      await tester.pumpAndSettle();
      final grip = find.byKey(const Key('panel-grip'));
      final before = tester.getCenter(grip);
      await tester.drag(grip, const Offset(75, 55));
      await tester.pumpAndSettle();
      expect(tester.getCenter(grip).dx, greaterThan(before.dx));
      await click(tester, find.byTooltip('面板布局'));
      await click(tester, find.byKey(const Key('panel-opacity')));
      expect(find.text('00:03'), findsOneWidget);
      await shot(tester, 'panel-float');
      await click(tester, find.byTooltip('嵌入主画面'));
      expect(find.text('00:03'), findsOneWidget);
      await click(tester, find.text('采集读数'));
      expect(find.text('00:06'), findsOneWidget);
      await checkWidths(tester, 'panel-player');
      await click(tester, find.byTooltip('面板'));
      expect(find.text('采集读数'), findsNothing);
      await click(tester, find.byTooltip('面板'));
      expect(find.text('00:06'), findsOneWidget);
      await click(tester, find.text('世界线'));
      await click(tester, find.byKey(const ValueKey('orbit-node-0')));
      await click(tester, find.byKey(const Key('visit-continue')));
      expect(find.text('00:00'), findsOneWidget);
      await click(tester, find.byTooltip('返回'));
      await click(tester, find.text('推送至游戏库'));
      expect(library.list(WorkKind.adventure).single.title, '海上气象站');
    },
  );

  testWidgets(
    'A13 starting values are editable in the bound panel and never advance an active save',
    (tester) async {
      final draft = (await tester.runAsync(
        () => workshopSamples(
          library,
        ).singleWhere((s) => s.name == '十三楼怪谈').open(),
      ))!;
      library.saveDraft(draft);
      final live = library.startGame(library.publishGame(draft));
      await mount(tester, workshop: true, size: const Size(1392, 960));
      await click(tester, find.text('玩法与规则').first);
      final panel = draft.panels.first;
      final slider = find.byKey(ValueKey('start-${panel.id}'));
      expect(slider.hitTestable(), findsOneWidget);
      final box = tester.getRect(slider);
      await tester.tapAt(Offset(box.left + .4 * box.width, box.center.dy));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(library.draft(draft.id).stat(panel.control!).initial, 7);
      expect(
        library.resumeGame(live.id).project.stat(panel.control!).initial,
        1,
      );
      expect(library.resumeGame(live.id).visits, hasLength(1));
      await shot(tester, 'rule-device');
      await checkWidths(tester, 'rule-device');
      await tester.runAsync(
        () => providers.read(gameDesignerControllerProvider(draft.id)).ready,
      );
      await click(tester, find.text('设计师').first);
      expect(slider.hitTestable(), findsOneWidget);
      await shot(tester, 'rule-agent');
      await click(tester, find.text('设计师').first);
      await tester.runAsync(
        () => providers.read(gameDesignerControllerProvider(draft.id)).close(),
      );
      final links = find.byKey(ValueKey('links-${panel.control}'));
      await tester.ensureVisible(links);
      await tester.pumpAndSettle();
      await click(tester, links);
      expect(find.text(panel.name), findsAtLeastNWidgets(2));
      await shot(tester, 'rule-links');
      await click(tester, find.byKey(ValueKey('link-panel-${panel.id}')));
      expect(find.text('存为模板'), findsOneWidget);
    },
  );

  testWidgets(
    'A13 A14 edit and preview condition, price, stock, time, history',
    (tester) async {
      final draft = GameProject.blank('末日咖啡馆')..startMinute = 12;
      draft.stats.addAll([
        GameStat(id: 'coins', name: '余额', initial: 30, floor: 0, precision: 2),
        GameStat(id: 'stock', name: '库存', initial: 18, floor: 0),
        GameStat(id: 'coffee', name: '咖啡豆', initial: 0),
      ]);
      final cafe = draft.addScene('海岸补给站')
        ..body = '末班渡轮就要离港了。老板把最后一批深焙的豆子倒进纸袋，折好袋口，等你开口。';
      final out = draft.addScene('登船')..body = '汽笛响了。';
      cafe.choices.addAll([
        SceneChoice(
          label: '买一袋咖啡豆',
          target: cafe.id,
          rule: const GameRule(
            minutes: 3,
            effects: [
              GameEffect('coins', delta: -20),
              GameEffect('stock', delta: -1),
              GameEffect('coffee', delta: 1),
            ],
          ),
        ),
        SceneChoice(label: '登上渡轮', target: out.id),
      ]);
      cafe.choices.first.art = await tester.runAsync(
        () => library.storeArtwork(searail),
      );
      draft.events.add(const GameEvent(15, '码头传来一声汽笛。'));
      library.saveDraft(draft);
      await mount(tester, workshop: true);
      await click(tester, find.text('玩法与规则'));
      await shot(tester, 'game-rules');
      await checkWidths(tester, 'game-rules');
      await click(tester, find.byTooltip('库存  −1'));
      expect(find.text('17'), findsOneWidget);
      await click(tester, find.byTooltip('库存  +1'));
      expect(find.text('18'), findsOneWidget);
      await click(tester, find.text('添加事件'));
      await click(tester, find.text('保存'));
      expect(find.text('请检查名称、取值范围和时间'), findsOneWidget);
      await click(tester, find.text('取消'));
      await click(tester, find.text('添加数值'));
      await tester.enterText(find.byType(EditableText).first, '生命值');
      await tester.enterText(find.byType(EditableText).at(1), '2800');
      await click(tester, find.byKey(const Key('trigger-branch')));
      await shot(tester, 'branch-field');
      await checkWidths(tester, 'branch-field');
      await click(tester, find.text('保存'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(library.drafts().first.stats.last.initial, 2800);
      expect(library.drafts().first.stats.last.allowBranch, isTrue);
      await click(tester, find.byTooltip('场景列表'));
      await click(tester, find.text('海岸补给站').first);
      await click(tester, find.byKey(const ValueKey('rule-choice-0')));
      await shot(tester, 'rules-amount');
      final beans = find.byKey(const ValueKey('rule-coffee'));
      await click(tester, beans);
      expect(beans, findsNothing);
      await click(tester, find.byKey(const Key('rule-add')));
      await click(tester, find.byKey(const Key('rule-add-coffee')));
      expect(beans, findsOneWidget);
      final cash = find.descendant(
        of: find.byKey(const ValueKey('coins')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(cash.first, '500');
      await tester.enterText(cash.at(1), '10');
      await tester.pumpAndSettle();
      await click(tester, find.text('保存'));
      expect(find.text('下限不能大于上限'), findsOneWidget);
      await shot(tester, 'rules-out-of-order');
      await tester.enterText(cash.at(1), '900');
      await tester.pumpAndSettle();
      expect(find.text('下限不能大于上限'), findsNothing);
      await click(tester, find.text('取消'));
      await click(tester, find.byKey(const ValueKey('rule-choice-0')));
      expect(find.byType(EditableText), findsAtLeastNWidgets(16));
      expect(find.text('500'), findsNothing);
      expect(find.text('-20'), findsOneWidget);
      expect(find.text('骰子面数'), findsOneWidget);
      final initial = tester.view.physicalSize;
      tester.view.physicalSize = const Size(385, 672);
      await tester.pumpAndSettle();
      await tester.ensureVisible(beans);
      await tester.pumpAndSettle();
      await shot(tester, 'rules-amount-385');
      tester.view.physicalSize = initial;
      await tester.pumpAndSettle();
      await click(tester, find.text('保存'));
      await click(tester, find.text('试玩'));
      expect(find.text('00:12'), findsOneWidget);
      await shot(tester, 'game-supply');
      await click(tester, find.text('买一袋咖啡豆'));
      expect(find.text('00:15'), findsOneWidget);
      expect(find.text('余额 ≥ 20'), findsOneWidget);
      expect(find.text('码头传来一声汽笛。'), findsOneWidget);
      await shot(tester, 'game-purchase');
      await checkWidths(tester, 'game-purchase');
      await click(tester, find.text('买一袋咖啡豆'));
      expect(find.text('00:15'), findsOneWidget);
      await click(tester, find.text('登上渡轮'));
      expect(find.text('码头传来一声汽笛。'), findsNothing);
      await click(tester, find.byTooltip('返回'));
      expect(library.drafts().single.stats.first.initial, 30);
    },
  );

  testWidgets(
    'A22 isolated rehearsal and quiet reading when playback is unavailable',
    (tester) async {
      final draft = GameProject.blank('白沙渡');
      final p = draft.addScene('渡口')
        ..body = '广播里传来最后一班船的口令。'
        ..narrate = true;
      final next = draft.addScene('正午')..body = '把门推开。';
      p.choices.add(SceneChoice(label: '说出口令', target: next.id));
      library.saveDraft(draft);
      await mount(tester, workshop: true);
      await click(tester, find.text(p.name).first);
      await click(tester, find.byKey(const Key('scene-audio')));
      await shot(tester, 'audio-stage');
      await click(tester, find.byKey(const Key('sound-mute')));
      expect(library.preference('games.silent'), 1);
      await click(tester, find.text('确定'));
      await click(tester, find.text('试玩'));
      expect(find.text(p.body), findsOneWidget);
      await click(tester, find.byKey(const Key('sound-skip')));
      await click(tester, find.text('说出口令'));
      expect(find.text(next.body), findsOneWidget);
      expect(library.list(WorkKind.adventure), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('workshop preview and formal offline play do not share state', (
    tester,
  ) async {
    final draft = GameProject.blank('雾海来信')
      ..description = '一座无人值守的灯塔，一封来自明天的信。';
    final a = draft.addScene('潮汐')
      ..body = '潮水漫过石阶，信箱的铜扣上挂着一串水珠。码头那边，最后一班渡船刚刚拉响汽笛。';
    final b = draft.addScene('开信')..body = '信纸上写着明天的日期。';
    final c = draft.addScene('登船')..body = '松开缆绳，岛屿隐入一片雾色。';
    a.choices
      ..add(SceneChoice(label: '拆开那封信', target: b.id))
      ..add(SceneChoice(label: '赶往渡口', target: c.id));
    a.art = await tester.runAsync(() => library.storeArtwork(searail));
    expect(a.art, isNotNull);
    library.saveDraft(draft);
    await mount(tester, workshop: true);
    await click(tester, find.text('潮汐').first);
    expect(find.byKey(const Key('game-copy-takeover')), findsNothing);
    await click(tester, find.byKey(const Key('game-tools-menu')));
    expect(find.byKey(const Key('game-copy-takeover')), findsOneWidget);
    await shot(tester, 'workshop-tools');
    await tester.tapAt(const Offset(300, 220));
    await tester.pumpAndSettle();
    await shot(tester, 'game-editor');
    await checkWidths(tester, 'game-editor');
    await click(tester, find.text('试玩'));
    await click(tester, find.text('拆开那封信'));
    expect(find.text(b.body), findsOneWidget);
    await click(tester, find.byTooltip('返回'));
    await click(tester, find.text('推送至游戏库'));
    final work = library.list(WorkKind.adventure).single;
    expect(library.plays(work.id), isEmpty);
    await tester.runAsync(() async {
      await storage.saveStories([], lastActiveStoryId: null);
      await providers
          .read(textStudioControllerProvider.notifier)
          .ensureLoaded();
    });
    await mount(tester, books: false);
    await click(tester, find.byKey(ValueKey(work.id)));
    await click(tester, find.text('开始游玩'));
    await shot(tester, 'game-play');
    await click(tester, find.byTooltip('暂停游戏'));
    await shot(tester, 'game-pause');
    await checkWidths(tester, 'game-pause');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('play-note')), findsNothing);
    await click(tester, find.text('赶往渡口'));
    expect(find.text(c.body), findsOneWidget);
    await click(tester, find.text('世界线'));
    await click(tester, find.byTooltip('星轨外观'));
    await click(tester, find.byKey(const ValueKey('orbit-up')));
    await click(tester, find.text('应用'));
    expect(library.preference('orbit.style')! % 4, 1);
    await shot(tester, 'game-map');
    await click(tester, find.text('潮汐'));
    await click(tester, find.byKey(const Key('visit-continue')));
    await click(tester, find.text('拆开那封信'));
    await click(tester, find.text('世界线'));
    await tester.enterText(find.byType(EditableText).last, '已有两种结局');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await click(tester, find.byTooltip('修改路线名'));
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('route-name')),
        matching: find.byType(EditableText),
      ),
      '向北',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final renamed = library.resumeGame(library.plays(work.id).single.id);
    expect(renamed.visit(renamed.head).note, '已有两种结局');
    expect(renamed.visit(renamed.head).route, '向北');
    await shot(tester, 'game-branches');
    await checkWidths(tester, 'game-branches');
    expect(
      library.resumeGame(library.plays(work.id).single.id).visits,
      hasLength(3),
    );
    expect(tester.takeException(), isNull);
  });
  group('A05–06 book shelf', () {
    late LibraryWork work;
    late WritingProjectEntry series;
    setUp(() async {
      (series, work) = await sampleBooks(library, writing);
    });
    testWidgets('RC5 shelf preserves jacket bounds with details open', (
      tester,
    ) async {
      await mount(
        tester,
        size: const Size(1760, 900),
        child: const WindowChromeScope(child: WorkLibraryWiring(books: true)),
      );
      final first = find.byKey(ValueKey(library.list(WorkKind.book).first.id));
      final before = tester.getRect(first);
      await shot(tester, 'rc5-shelf');
      await click(tester, first);
      expect(tester.getRect(first), before);
      final banner = tester.getRect(
        find.byKey(const Key('library-detail-banner')),
      );
      expect(banner.top, 0);
      expect(banner.height, 250 + WindowChromeScope.height);
      expect(
        tester.getRect(find.byKey(const Key('library-detail-fade'))).height,
        48,
      );
      await shot(tester, 'rc5-shelf-detail');
      await mount(
        tester,
        size: const Size(385, 672),
        dark: false,
        child: const WindowChromeScope(child: WorkLibraryWiring(books: true)),
      );
      await shot(tester, 'rc5-shelf-overlay');
      expect(tester.takeException(), isNull);
    });
    testWidgets('A05 find a byline, jump to a chapter and reopen from recent', (
      tester,
    ) async {
      library.setImprint(work.id, (
        print: 4,
        author: '迟泉',
        subtitle: '渡口编年',
        synopsis: '不会熄灭的灯塔。',
      ));
      await mount(tester);
      final field = find.byType(EditableText).first;
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pump();
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      await tester.enterText(field, '迟泉');
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(work.id)), findsOneWidget);
      expect(
        find.byKey(ValueKey(library.list(WorkKind.book)[2].id)),
        findsNothing,
      );
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      await click(tester, find.byKey(ValueKey(work.id)));
      final ch = library.openBook(work).chapters.last;
      await click(tester, find.byKey(ValueKey('shelf-chapter-${ch.id}')));
      expect(library.openBook(work).position!.chapter, ch.id);
      await click(tester, find.byTooltip('返回'));
      await click(tester, find.text('最近'));
      expect(find.byKey(ValueKey(work.id)), findsOneWidget);
      expect(
        find.byKey(ValueKey(library.list(WorkKind.book)[2].id)),
        findsNothing,
      );
    });

    testWidgets(
      'A29 all seven text destinations share the real caption, rail and standard shortcuts',
      (tester) async {
        final calls = <String>[];
        const channel = MethodChannel('window_manager');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return ['isMaximized', 'isFullScreen'].contains(call.method)
              ? false
              : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await tester.runAsync(() => prepareTextWindow(providers, series));
        await harborCast(tester);
        final page = providers.read(textStudioSubPageProvider.notifier);
        final shell = offlineTextWindow();
        await mount(tester, child: shell, size: const Size(1440, 900));
        Finder rail(NavTextPage page) =>
            find.byKey(Key('main-nav-text-${page.name}'));
        for (final dest in NavTextPage.destinations) {
          expect(tester.getSemantics(rail(dest)).label, isNotEmpty);
          if (dest == NavTextPage.statistics) {
            await tester.tap(rail(dest));
            await tester.pump();
            await waitFor(
              tester,
              () => find.byType(CreationView).evaluate().isNotEmpty,
            );
            final data = tester
                .widget<CreationView>(find.byType(CreationView))
                .data;
            expect(data.books, hasLength(8));
            expect(
              data.activity
                  .where((e) => e.kind == ActivityKind.writing)
                  .single
                  .words,
              greaterThan(0),
            );
            expect(
              data.activity.where((e) => e.kind == ActivityKind.reply),
              hasLength(50),
            );
            expect(
              data.activity.where((e) => e.kind == ActivityKind.action),
              hasLength(2),
            );
            expect(data.forks, hasLength(1));
          } else {
            await click(tester, rail(dest));
          }
          expect(page.state, textDestination(dest));
          final title = 'rail-${dest.name}';
          if (dest == NavTextPage.lorebook || dest == NavTextPage.workshop) {
            for (final x in [
              174.0,
              524.0,
              710.0,
              828.0,
              if (dest == NavTextPage.lorebook) 1200.0,
            ]) {
              calls.clear();
              await tester.dragFrom(Offset(x, 19), const Offset(45, 10));
              await tester.pumpAndSettle();
              expect(calls, contains('startDragging'), reason: '$title · x=$x');
            }
          }
          await shot(tester, title);
          for (final width in [1440, 1024, 770]) {
            tester.view.physicalSize = Size(
              width.toDouble(),
              width == 1440 ? 900 : 720,
            );
            await tester.pumpAndSettle();
            final center = tester.getCenter(find.byIcon(Icons.crop_square));
            expect(center.dx, greaterThan(width - 100), reason: title);
            expect(center.dy, inInclusiveRange(14, 35), reason: title);
            for (final (i, label) in ['最小化', '最大化', '关闭'].indexed) {
              final rect = tester.getRect(find.bySemanticsLabel(label).last);
              expect(rect.center.dy, center.dy, reason: '$title · $label');
              expect(
                rect.right,
                lessThanOrEqualTo(width),
                reason: '$title · $label',
              );
              expect(
                rect.center.dx,
                closeTo(center.dx + (i - 1) * rect.width, 1),
                reason: '$title · $label',
              );
            }
            if (width != 1440) await shot(tester, '$title-$width');
            expect(tester.takeException(), isNull, reason: '$dest at $width');
          }
          tester.view.devicePixelRatio = 1.25;
          tester.view.physicalSize = const Size(1280, 900);
          tester.platformDispatcher.textScaleFactorTestValue = 1.2;
          await tester.pumpAndSettle();
          await shot(tester, '$title-scale');
          expect(tester.takeException(), isNull, reason: '$dest at 125%');
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(1440, 900);
          await tester.pumpAndSettle();
        }
        await click(tester, find.byIcon(Icons.crop_square));
        expect(calls, contains('maximize'));
        expect(find.byKey(const Key('main-nav-text-presets')), findsNothing);
        await click(tester, rail(NavTextPage.lorebook));
        expect(find.text('预设剧本'), findsNothing);
        expect(page.state, TextStudioSubPage.lorebook);
        for (final tab in [
          'codex-backgrounds',
          'codex-general-lore',
          'codex-sounds',
        ]) {
          calls.clear();
          await click(tester, find.byKey(Key(tab)));
          expect(page.state, TextStudioSubPage.lorebook);
          expect(calls, isNot(contains('startDragging')));
          await tester.dragFrom(const Offset(710, 19), const Offset(45, 10));
          await tester.pumpAndSettle();
          expect(calls, contains('startDragging'), reason: tab);
        }
        await shot(tester, 'rail-sounds');
        for (final width in [770, 433]) {
          tester.view.physicalSize = Size(width.toDouble(), 720);
          await tester.pumpAndSettle();
          await shot(tester, 'rail-sounds-$width');
          expect(tester.takeException(), isNull);
        }
        await mount(
          tester,
          child: shell,
          lang: 'en',
          dark: false,
          size: const Size(484, 720),
        );
        await shot(tester, 'rail-assets-en');
        expect(tester.takeException(), isNull);
        await mount(tester, child: shell, size: const Size(1440, 900));
        await click(tester, rail(NavTextPage.novels));
        expect(find.byKey(ValueKey(work.id)), findsOneWidget);
        await drain(tester);
      },
    );

    testWidgets('A08 return to a different book in the same mounted series', (
      tester,
    ) async {
      final other = library
          .list(WorkKind.book)
          .firstWhere((w) => w.title == '潮汐表');
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.novels;
      await mount(tester);
      await click(tester, find.byKey(ValueKey(other.id)));
      await tester.runAsync(() async {
        await tester.tap(find.text('返回原稿'));
        for (
          var i = 0;
          i < 200 &&
              providers.read(textStudioSubPageProvider) !=
                  TextStudioSubPage.writing;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pumpAndSettle();
      final state = providers.read(writingStudioControllerProvider);
      expect(state.activeWorld, '潮汐表');
      expect(state.snapshot?.source, other.source);
      expect(state.activeDocPath, startsWith('正文/潮汐表/'));
      expect(
        providers.read(textStudioSubPageProvider),
        TextStudioSubPage.writing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'A05 jacket picker isolates gallery search and three art slots',
      (tester) async {
        final files = List.generate(
          31,
          (i) => File('${root.path}/harbour-$i.jpg'),
        );
        await tester.runAsync(() async {
          for (final (i, file) in files.indexed) {
            await File('assets/works/print${(i + 7) % 12}.jpg').copy(file.path);
          }
        });
        photos = FakeLocalGalleryService([
          for (final (i, file) in files.indexed)
            LocalImageRecord(
              path: file.path,
              modifiedAt: DateTime(2026, 1, i + 1),
              size: file.lengthSync(),
              isFavorite: i == 1,
            ),
        ]);
        await photos.setSearchQuery('main selection');
        await mount(tester);
        await click(tester, find.byKey(ValueKey(work.id)));
        await click(tester, find.byTooltip('装帧'));
        Future<void> select(String slot) =>
            click(tester, find.byKey(ValueKey('pick-$slot')));
        Finder photo(int i) => find.byKey(ValueKey(files[i].path));
        Future<void> search(String term) async {
          await tester.enterText(
            find.descendant(
              of: find.byKey(const Key('artwork-search')),
              matching: find.byType(EditableText),
            ),
            term,
          );
          await tester.pump(const Duration(milliseconds: 420));
          await tester.pumpAndSettle();
        }

        await select('cover');
        await shot(tester, 'gallery-jacket');
        await checkWidths(tester, 'gallery-jacket');
        await click(tester, find.byTooltip('下一页'));
        expect(photo(30), findsOneWidget);
        await click(tester, find.text('收藏').last);
        expect(photo(30), findsNothing);
        expect(photo(1), findsOneWidget);
        await search('missing');
        expect(photo(1), findsNothing);
        await search('harbour-1.jpg');
        expect(photo(1), findsOneWidget);
        await click(tester, photo(1));
        await waitFor(tester, () => library.jacket(work.id).cover != null);
        final saved = library.jacket(work.id).cover;
        expect(library.banner(work.id), isNull);
        await select('banner');
        await click(tester, photo(0));
        await waitFor(tester, () => library.banner(work.id) != null);
        final banner = library.banner(work.id);
        await select('logo');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(library.jacket(work.id).logo, isNull);
        await select('logo');
        await click(tester, photo(2));
        await waitFor(tester, () => library.jacket(work.id).logo != null);
        expect(library.jacket(work.id).logo!.take(4), [137, 80, 78, 71]);
        expect(library.jacket(work.id).cover, saved);
        expect(library.banner(work.id), banner);
        expect(photos.currentFilter.searchQuery, 'main selection');
        await shot(tester, 'gallery-bound');
      },
    );

    testWidgets('A05 banner, cover and overlay use the selected work', (
      tester,
    ) async {
      library.setArt(work.id, LibraryArt.banner, searail);
      library.setArt(work.id, LibraryArt.cover, searail);
      await mount(tester);
      await click(tester, find.byKey(ValueKey(work.id)));
      await click(tester, find.byTooltip('装帧'));
      await shot(tester, 'book-appearance');
      await checkWidths(tester, 'book-appearance');
      await click(tester, find.text('叠加标题与装帧'));
      expect(library.jacket(work.id).overlay, isFalse);
      await click(tester, find.byTooltip('恢复默认封面'));
      await shot(tester, 'book-prints');
      expect(library.jacket(work.id).cover, isNull);
      expect(library.banner(work.id), searail);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'A05 A20 shelf art belongs to one book without creating an author project',
      (tester) async {
        final art = (await tester.runAsync(
          () => library.storeArtwork(searail),
        ))!;
        final job = GameArtBrief(
          project: 'shelf:${work.id}',
          role: ArtRole.cover,
          width: 800,
          height: 1200,
          name: '书衣',
        )..offer(art);
        library.requestArt(job);
        library.deliverArt({job.id: art});
        await mount(tester);
        await click(tester, find.byKey(ValueKey(work.id)));
        await click(tester, find.byTooltip('装帧'));
        await tester.ensureVisible(find.text('美术委托'));
        await click(tester, find.text('美术委托'));
        await shot(tester, 'book-art');
        await click(tester, find.byKey(const Key('art-install')));
        expect(library.jacket(work.id).cover, searail);
        expect(library.banner(work.id), isNull);
        expect(library.drafts(), isEmpty);
      },
    );

    testWidgets(
      'A05 choose an existing group, make a new one and ungroup without editing the book',
      (tester) async {
        final other = library
            .list(WorkKind.book)
            .firstWhere((w) => w.id != work.id);
        library.setGroup(other.id, '夜读');
        await mount(tester);
        await click(tester, find.byKey(ValueKey(work.id)));
        Future<void> choose(String label) async {
          await click(tester, find.byKey(const Key('shelf-group')));
          await click(tester, find.text(label).last);
        }

        String getGroup() => library.find(WorkKind.book, work.source)!.group;
        await choose('夜读');
        expect(getGroup(), '夜读');
        await click(tester, find.byKey(const Key('shelf-group')));
        await shot(tester, 'shelf-organize');
        await click(tester, find.text('新分组'));
        await tester.enterText(
          find.byKey(const Key('shelf-group-name')),
          '  周末随读  ',
        );
        await tester.pumpAndSettle();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(getGroup(), '周末随读');
        await choose('未分组');
        expect(getGroup(), isEmpty);
        expect(library.find(WorkKind.book, other.source)!.group, '夜读');
        expect(library.openBook(work).chapters.length, 2);
        await click(tester, find.byTooltip('更多操作'));
        await shot(tester, 'shelf-actions');
        expect(find.text('从架上移出'), findsOneWidget);
        expect(find.byTooltip('装帧'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('从架上移出'), findsNothing);
        expect(find.text('开始阅读'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('开始阅读'), findsNothing);
      },
    );

    testWidgets('A05 double click survives inspector reflow', (tester) async {
      await mount(tester);
      final candidate = library.list(WorkKind.book)[4];
      final point = tester.getCenter(find.byKey(ValueKey(candidate.id)));
      await tester.tapAt(point);
      await tester.pump();
      expect(find.text('开始阅读'), findsOneWidget);
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(
        tester.widget<ReadingView>(find.byType(ReadingView)).edition.work.id,
        candidate.id,
      );
    });

    testWidgets(
      'real authoring files, bookmark, reflow, return, hide and restore',
      (tester) async {
        final tide = library
            .list(WorkKind.book)
            .firstWhere((w) => w.title == '潮汐表');
        library.setImprint(tide.id, (
          print: 4,
          author: '叶湾',
          subtitle: '信号',
          synopsis: '',
        ));
        library.setImprint(work.id, (
          print: 7,
          author: '迟泉',
          subtitle: '渡口编年',
          synopsis: '邮船捎来一把锁在玻璃瓶里的钥匙。退潮以后，沉没了十七年的邮局又亮起了灯。',
        ));
        await mount(
          tester,
          child: const IntegratedTitleBarShell(
            deferToRoute: true,
            child: WorkLibraryWiring(books: true),
          ),
        );
        expect(find.text('私人书架'), findsOneWidget);
        await shot(tester, 'bookshelf');
        await click(tester, find.byKey(ValueKey(work.id)));
        await shot(tester, 'bookshelf-detail');
        await click(tester, find.text('开始阅读'));
        await click(tester, find.byTooltip('下一章'));
        await shot(tester, 'reading-start');
        final progress = find.byKey(const Key('reading-progress'));
        final initial = tester.widget<Text>(progress).data;
        await tester.dragFrom(const Offset(430, 530), const Offset(0, -396));
        await tester.pumpAndSettle();
        final place = library.openBook(work).position!;
        expect(place.chapter, library.openBook(work).chapters.last.id);
        expect(place.offset, greaterThan(0));
        expect(tester.widget<Text>(progress).data, isNot(initial));
        await click(tester, find.byTooltip('切换纸张'));
        await shot(tester, 'reading-papers');
        final caption = find.byKey(const Key('window-caption-controls'));
        Brightness captionMode() =>
            Theme.of(tester.element(caption)).brightness;
        expect(captionMode(), Brightness.dark);
        final pointer = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await pointer.addPointer();
        await pointer.moveTo(tester.getCenter(find.text('羊皮纸')));
        await tester.pumpAndSettle();
        expect(captionMode(), Brightness.light);
        expect(library.preference('paper'), isNull);
        await pointer.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(captionMode(), Brightness.dark);
        await pointer.removePointer();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(ReadingView), findsOneWidget);
        await click(tester, find.byTooltip('切换纸张'));
        await click(tester, find.text('羊皮纸').last);
        expect(captionMode(), Brightness.light);
        expect(library.preference('paper'), 13);
        expect(library.openBook(work).position, place);
        await click(tester, find.byTooltip('添加书签'));
        await click(tester, find.byTooltip('放大字号'));
        final pageScroll = find
            .descendant(
              of: find.byType(ReadingView),
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        expect(
          tester.getRect(pageScroll),
          tester.getRect(find.byType(ReadingView)),
        );
        await shot(tester, 'reading');
        final page = tester
            .widget<SingleChildScrollView>(pageScroll)
            .controller!;
        final readingOffset = page.offset;
        page.jumpTo(page.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(progress).data, '100%');
        await shot(tester, 'rc5-reading-end');
        page.jumpTo(readingOffset);
        await tester.pumpAndSettle();
        await click(tester, find.byTooltip('返回'));
        expect(find.text('继续阅读'), findsOneWidget);
        await click(tester, find.text('继续阅读'));
        expect(find.text('20'), findsOneWidget);
        expect(library.openBook(work).position, place);
        expect(library.openBook(work).chapters.last.bookmark, place.offset);
        await click(tester, find.byTooltip('目录'));
        await click(tester, find.text('书签'));
        final drawer = find.byKey(const Key('reading-contents'));
        void expectNoTocScrim() {
          final scrims = tester
              .widgetList<ColoredBox>(
                find.descendant(
                  of: find.byType(ReadingView),
                  matching: find.byType(ColoredBox),
                ),
              )
              .where((box) => box.color.a > 0 && box.color.a < 1);
          expect(scrims, isEmpty);
        }

        ColorScheme drawerColors() =>
            Theme.of(tester.element(drawer)).colorScheme;
        expect(drawerColors().brightness, Brightness.light);
        expect(
          drawerColors().onSurface,
          Theme.of(tester.element(caption)).colorScheme.onSurface,
        );
        expectNoTocScrim();
        await shot(tester, 'reading-toc');
        await checkWidths(tester, 'reading-toc');
        for (final (paper, mode) in [
          ('暖棕', Brightness.dark),
          ('宣纸', Brightness.light),
          ('炭纸', Brightness.dark),
          ('素白', Brightness.light),
          ('夜墨', Brightness.dark),
        ]) {
          await click(tester, find.byTooltip('切换纸张'));
          await click(tester, find.text(paper).last);
          expect(drawerColors().brightness, mode);
          expect(
            drawerColors().surface,
            Theme.of(tester.element(caption)).colorScheme.surface,
          );
          expectNoTocScrim();
          expect(library.openBook(work).position, place);
          if (paper == '暖棕') await shot(tester, 'reading-toc-tea');
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(ReadingView), findsOneWidget);
        await click(tester, find.byTooltip('返回'));
        await click(tester, find.byTooltip('更多操作'));
        await click(tester, find.text('从架上移出'));
        expect(find.byKey(ValueKey(work.id)), findsNothing);
        await click(tester, find.text('已移出'));
        await click(tester, find.byKey(ValueKey(work.id)));
        await click(tester, find.text('重新加入'));
        expect(library.list(WorkKind.book), hasLength(8));
        expect(library.openBook(work).position, place);
      },
    );

    testWidgets(
      'reading TOC omits middle scrim and leaves reading area scrollable',
      (tester) async {
        await mount(
          tester,
          child: const IntegratedTitleBarShell(
            deferToRoute: true,
            child: WorkLibraryWiring(books: true),
          ),
        );
        await click(tester, find.byKey(ValueKey(work.id)));
        await click(tester, find.text('开始阅读'));
        await click(tester, find.byTooltip('下一章'));
        await click(tester, find.byTooltip('目录'));
        final drawer = find.byKey(const Key('reading-contents'));
        final surface = find.byKey(const Key('reading-toc-surface'));
        expect(drawer, findsOneWidget);
        expect(surface, findsOneWidget);
        final viewRect = tester.getRect(find.byType(ReadingView));
        final drawerRect = tester.getRect(drawer);
        final surfaceRect = tester.getRect(surface);
        expect(drawerRect.left, viewRect.left);
        expect(drawerRect.width, 276);
        expect(drawerRect.top, greaterThan(viewRect.top));
        expect(drawerRect.bottom, lessThan(viewRect.bottom));
        expect(drawerRect.height, greaterThan(200));
        expect(surfaceRect.left, viewRect.left);
        expect(surfaceRect.width, 276);
        expect(surfaceRect.top, viewRect.top);
        expect(surfaceRect.bottom, viewRect.bottom);
        final scrims = tester
            .widgetList<ColoredBox>(
              find.descendant(
                of: find.byType(ReadingView),
                matching: find.byType(ColoredBox),
              ),
            )
            .where((box) => box.color.a > 0 && box.color.a < 1);
        expect(scrims, isEmpty);
        final pageScroll = find
            .descendant(
              of: find.byType(ReadingView),
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        final controller = tester
            .widget<SingleChildScrollView>(pageScroll)
            .controller!;
        final initialOffset = controller.offset;
        await tester.dragFrom(viewRect.center, const Offset(0, -240));
        await tester.pumpAndSettle();
        expect(controller.offset, greaterThan(initialOffset));
        expect(drawer, findsOneWidget);
        tester.view.physicalSize = const Size(1090, 860);
        await tester.pumpAndSettle();
        final compactViewRect = tester.getRect(find.byType(ReadingView));
        final compactSurfaceRect = tester.getRect(surface);
        expect(compactSurfaceRect.left, compactViewRect.left);
        expect(compactSurfaceRect.width, 276);
        expect(compactSurfaceRect.top, compactViewRect.top);
        expect(compactSurfaceRect.bottom, compactViewRect.bottom);
        await click(tester, find.byTooltip('目录'));
        expect(drawer, findsNothing);
        expect(surface, findsNothing);
      },
    );

    testWidgets(
      'A05 bound spines rise independently, retain baseline and reflow',
      (tester) async {
        final first = library.list(WorkKind.book).first;
        library.setFavorite(first.id, true);
        await mount(tester);
        await click(tester, find.text('书脊'));
        final books = find.byType(BookSpine);
        expect(books, findsNWidgets(8));
        Rect book(int n) => tester.getRect(books.at(n));
        final one = book(0), two = book(1);
        expect(one.bottom, two.bottom);
        expect(one.height, isNot(two.height));
        await shot(tester, 'spines-bound');
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(one.center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 225));
        expect(book(0).top, lessThan(one.top - 16));
        expect(book(1), two);
        await shot(tester, 'spines-lift');
        await mouse.removePointer();
        await tester.pumpAndSettle();
        await checkWidths(tester, 'spines-bound');
        await click(tester, find.byTooltip('调整密度'));
        await shot(tester, 'spines-large');
        await click(tester, find.byTooltip('调整密度'));
        await shot(tester, 'spines-dense');
        await click(tester, find.byKey(ValueKey(work.id)));
        expect(find.text('开始阅读'), findsOneWidget);
      },
    );

    testWidgets('keyboard, search, favorite, spine, compact light mode', (
      tester,
    ) async {
      await mount(tester, dark: false);
      await click(tester, find.text('书脊'));
      await shot(tester, 'spines');
      await click(tester, find.byKey(ValueKey(work.id)));
      await click(tester, find.byTooltip('收藏'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('开始阅读'), findsNothing);
      await click(tester, find.text('收藏'));
      expect(
        library.list(WorkKind.book).where((w) => w.favorite).single.id,
        work.id,
      );
      await tester.enterText(find.byType(EditableText).first, '不存在');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的作品'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, '');
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(460, 600);
      await tester.pumpAndSettle();
      await click(tester, find.byKey(ValueKey(work.id)));
      await shot(tester, 'bookshelf-narrow');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
    'A08 actual game selection uses the old story id, ignores cancelled turns',
    (tester) async {
      final now = DateTime.now();
      await tester.runAsync(() async {
        await storage.saveStories([
          for (final name in ['港湾', '花园', '未完成'])
            TextStory(
              id: name,
              title: name,
              subtitle: '从海岸出发，穿过浓雾。',
              mode: TextStoryMode.adventure,
              engine: TextStoryEngine.thirdParty,
              createdAt: now,
              updatedAt: now,
              blocks: [
                TextStoryBlock(
                  id: 'b',
                  source: name == '未完成'
                      ? TextBlockSource.user
                      : TextBlockSource.ai,
                  branches: const ['出发'],
                  createdAt: now,
                ),
              ],
            ),
        ], lastActiveStoryId: '花园');
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      await mount(tester, books: false);
      expect(find.text('未完成'), findsNothing);
      final a = library
          .list(WorkKind.adventure)
          .where((w) => w.title == '港湾')
          .single;
      await click(tester, find.byKey(ValueKey(a.id)));
      await shot(tester, 'game-library');
      await checkWidths(tester, 'game-library');
      await click(tester, find.byKey(const Key('shelf-album')));
      expect(find.text('还没有插图'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await click(tester, find.byKey(const Key('shelf-worldline')));
      await tester.enterText(find.byKey(const ValueKey('memo-b:0')), '远航之前');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await drain(tester);
      final after = providers.read(textStudioControllerProvider);
      expect(after.activeStoryId, '花园');
      expect(after.stories.firstWhere((s) => s.id == '港湾').timeline.notes, {
        'b:0': '远航之前',
      });
      expect(after.activeStory!.timeline.notes, isEmpty);
      expect(library.find(WorkKind.adventure, a.source)!.opened, isNull);
      await click(tester, find.text('回到工坊'));
      expect(
        providers.read(textStudioSubPageProvider),
        TextStudioSubPage.workshop,
      );
      expect(providers.read(gameProjectIdProvider), a.source.project);
      expect(library.draft(a.source.project).scenes, isEmpty);
      expect(providers.read(textStudioControllerProvider).activeStoryId, '花园');
      await click(tester, find.text('继续游玩'));
      await drain(tester);
      expect(providers.read(textStudioControllerProvider).activeStoryId, '港湾');
      expect(
        providers.read(textStudioSubPageProvider),
        TextStudioSubPage.stories,
      );
      expect(
        textNavigationTarget(TextStudioSubPage.stories),
        NavTextPage.stories,
      );

      // Giving the project rules and publishing does not retire the RP.
      final draft = library.draft(a.source.project);
      draft.addScene('出海').body = '海雾散开了。';
      library.saveDraft(draft);
      final upgraded = library.publishGame(draft);
      expect(upgraded.id, a.id);
      providers.read(textStudioControllerProvider.notifier).selectStory('花园');
      await drain(tester);
      await mount(tester, workshop: true);
      await mount(tester, books: false);
      await click(tester, find.byKey(ValueKey(a.id)));
      expect(find.text('开始游玩'), findsOneWidget);
      await click(tester, find.byTooltip('更多操作'));
      await click(tester, find.text('回到原对话'));
      await drain(tester);
      expect(providers.read(textStudioControllerProvider).activeStoryId, '港湾');
      expect(library.plays(a.id), isEmpty);
    },
  );

  testWidgets(
    'A08 mixed covers keep title, author, expansion and ordering at desktop sizes',
    (tester) async {
      const titles = [
        '樱下的灯',
        '雾海来信',
        '午夜旅店',
        '候月台',
        '月潮杂货铺',
        '盐风与旧港',
        '潮生',
        '穿过群岛的列车',
        '浮光',
        '归乡手记',
        '锈迹斑驳的星门与永远不会到站的旅客',
        '十三楼怪谈',
      ];
      final works = <LibraryWork>[];
      for (final (i, title) in titles.indexed) {
        final game = GameProject.blank(title)
          ..description = '凌晨一点，夜班的钟声迟到了。身后那部不该再启动的电梯，停在没有按钮的一层。';
        final first = game.addScene('第一个夜晚')..body = '大厅里只剩下你一个人。';
        final last = game.addScene('远处的灯火')..body = '天亮了。';
        first.choices.add(SceneChoice(label: '听着雨声', target: last.id));
        if (i == titles.length - 1) {
          final other = game.addScene('黄昏时刻')..body = '钟声没响。';
          first.choices.add(SceneChoice(label: '推门', target: other.id));
          first.art = await tester.runAsync(
            () => library.storeArtwork(searail),
          );
        }
        library.saveDraft(game);
        final work = library.publishGame(game);
        library.setImprint(work.id, (
          print: i == 0
              ? 11
              : i == 11
              ? 0
              : i,
          author: '迟泉',
          subtitle: '',
          synopsis: '',
        ));
        works.add(work);
      }
      await tester.runAsync(() async {
        await storage.saveStories([], lastActiveStoryId: null);
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      await mount(
        tester,
        books: false,
        child: const WindowChromeScope(child: WorkLibraryWiring(books: false)),
      );
      await shot(tester, 'game-wall');
      final long = find.byKey(ValueKey(works[10].id));
      await click(tester, long);
      await shot(tester, 'game-wall-long');
      await checkWidths(tester, 'game-wall-long');
      expect(library.plays(works[10].id), isEmpty);
      final work = works.last;
      final start = library.startGame(work);
      final older = library.advance(start, start.head, 0);
      library.annotate(older.id, older.head, '等天亮');
      final draft = library.draft(work.source.project);
      final extra = draft.addScene('今夜无事')
        ..body = '直到换班也没有人来。'
        ..secretEnding = true;
      draft.scenes.first.choices.add(
        SceneChoice(label: '关灯', target: extra.id),
      );
      library.saveDraft(draft);
      final fresh = library.publishGame(draft);
      final next = library.startGame(fresh);
      await mount(tester, books: true);
      await mount(tester, books: false);
      await click(tester, find.byKey(ValueKey(work.id)));
      expect(library.publishedGame(fresh).scenes.last.secretEnding, isTrue);
      expect(find.text('0 / 3'), findsNothing);
      expect(find.text('今夜无事'), findsNothing);
      await click(tester, find.text('存档 2 · v2'));
      await click(tester, find.text('存档 1 · v1').last);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('黄昏时刻'), findsNothing);
      expect(find.textContaining('当前存档 v1'), findsOneWidget);
      await shot(tester, 'game-journey');
      await checkWidths(tester, 'game-journey');
      final opened = library.find(WorkKind.adventure, work.source)!.opened;
      await click(tester, find.byKey(const Key('shelf-album')));
      await shot(tester, 'game-shelf-album');
      expect(find.byTooltip('暂停游戏'), findsNothing);
      await click(tester, find.byTooltip('返回'));
      expect(library.plays(work.id).first.id, next.id);
      expect(library.find(WorkKind.adventure, work.source)!.opened, opened);
      await click(tester, find.byKey(const Key('shelf-worldline')));
      expect(find.text('等天亮'), findsWidgets);
      await click(tester, find.byKey(const Key('visit-continue')));
      expect(library.plays(work.id).first.id, older.id);
      expect(library.resumeGame(older.id).visits, hasLength(2));
      expect(find.text('天亮了。'), findsOneWidget);
      await click(tester, find.byTooltip('暂停游戏'));
      await click(tester, find.text('退出游玩'));
      await click(tester, find.byTooltip('更多操作'));
      await click(tester, find.text('开始新局 · v2'));
      expect(library.plays(work.id), hasLength(3));
      expect(library.plays(work.id).first.edition, 2);
      expect(library.resumeGame(older.id).visits.last.note, '等天亮');
      await click(tester, find.text('关灯'));
      await click(tester, find.byTooltip('暂停游戏'));
      await click(tester, find.text('退出游玩'));
      expect(find.text('存档 3 · v2'), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);
    },
  );

  group('A08 story exchange', () {
    final loadPage = find.byKey(const Key('game-import-story'));
    const error = '没有可导入的故事内容，请检查文件格式。';
    TextStudioState stories() => providers.read(textStudioControllerProvider);
    TextStudioSubPage page() => providers.read(textStudioSubPageProvider);
    Future<void> start(WidgetTester tester) async {
      // An open adventure has an ambient animation and a live composer caret.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.runAsync(() async {
        await storage.saveStories([], lastActiveStoryId: null);
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.games;
      await mount(
        tester,
        child: TextStudioWiring(onOpenImageGeneration: () {}),
      );
    }

    Future<void> pick(WidgetTester tester, String name, String content) async {
      storyFile = '${root.path}/$name';
      await tester.runAsync(
        () => File(storyFile!).writeAsString(content, flush: true),
      );
      await click(tester, find.byKey(const Key('game-import')));
      if (name == '晨雾.md') await shot(tester, 'story-import-menu');
      await tester.tap(loadPage);
      await tester.pump();
    }

    testWidgets(
      'cancel, malformed and unrelated JSON leave the shelf and previous selection untouched',
      (tester) async {
        await start(tester);
        await tester.runAsync(() async {
          providers
              .read(textStudioControllerProvider.notifier)
              .createStory(
                mode: TextStoryMode.adventure,
                title: '港口',
                opening: '风停了。',
                engine: TextStoryEngine.thirdParty,
              );
        });
        await drain(tester);
        await tester.pumpAndSettle();
        final id = stories().activeStoryId;
        await click(tester, find.byKey(const Key('game-import')));
        await click(tester, loadPage);
        expect(page(), TextStudioSubPage.games);
        for (final content in [
          '[]',
          '{}',
          '{"entries":[]}',
          '{"blocks":[true]}',
          '{"blocks":[',
          '{"prompt":[]}',
          '{"story":"bad"}',
        ]) {
          await pick(tester, 'broken.story', content);
          await waitFor(tester, () => find.text(error).evaluate().isNotEmpty);
          expect(page(), TextStudioSubPage.games);
          expect(stories().activeStoryId, id);
          expect(stories().stories, hasLength(1));
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
        }
      },
    );
    testWidgets(
      'explicit Markdown RP opening, original NAI text continuation and subsequent adventure scenario',
      (tester) async {
        await start(tester);
        await shot(tester, 'empty-games');
        await checkWidths(tester, 'empty-games');
        await pick(tester, '晨雾.md', '灯塔边有一艘船。');
        await waitFor(tester, () => page() == TextStudioSubPage.stories);
        expect(stories().activeStory!.title, '晨雾');
        expect(stories().activeStory!.engine, TextStoryEngine.thirdParty);
        expect(stories().activeStory!.mode, TextStoryMode.adventure);
        expect(
          stories().activeStory!.blocks.single.branches.single,
          '灯塔边有一艘船。',
        );
        await drain(tester);
        await shot(tester, 'story-from-text');
        providers.read(textStudioSubPageProvider.notifier).state =
            TextStudioSubPage.games;
        await tester.pumpAndSettle();
        await pick(
          tester,
          '续写.scenario',
          jsonEncode({
            'title': '西岸',
            'prompt': '船快靠岸了。',
            'context': [
              {'text': '雨季'},
            ],
          }),
        );
        await waitFor(
          tester,
          () =>
              page() == TextStudioSubPage.writing &&
              providers.read(writingStudioControllerProvider).engineMode ==
                  WritingEngineMode.nai,
        );
        expect(stories().activeStory!.memory, '雨季');
        await drain(tester);
        await shot(tester, 'story-nai');
        storyFile = '${root.path}/日记.txt';
        await tester.runAsync(() => File(storyFile!).writeAsString('看见了第一道光。'));
        await tester.tap(find.byKey(const Key('text-studio-import-story')));
        await waitFor(tester, () => stories().activeStory?.title == '日记');
        expect(page(), TextStudioSubPage.writing);
        expect(stories().activeStory!.engine, TextStoryEngine.officialNai);
        expect(stories().activeStory!.mode, TextStoryMode.story);
        await drain(tester);
        storyFile = '${root.path}/夜航.scenario';
        await tester.runAsync(
          () => File(storyFile!).writeAsString(
            jsonEncode({
              'scenarioVersion': 3,
              'title': '渡口',
              'prompt': '夜深了。\n> 登船。',
            }),
          ),
        );
        await tester.tap(find.byKey(const Key('text-studio-import-story')));
        await waitFor(tester, () => page() == TextStudioSubPage.stories);
        expect(stories().activeStory!.title, '渡口');
        expect(stories().activeStory!.mode, TextStoryMode.adventure);
        await drain(tester);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'stage, audio and characters survive export into an empty library and missing media stays visible',
      (tester) async {
        await start(tester);
        late String contents;
        final date = DateTime.utc(2026, 12, 13);
        const voice = [1, 2, 3, 5, 8, 13];
        final picture = (await rootBundle.load(
          'assets/works/radio.png',
        )).buffer.asUint8List();
        await tester.runAsync(() async {
          final author = TextStudioStorageService(
            rootDirProvider: () async => Directory('${root.path}/author'),
          );
          const portrait = TextStageEntity(
            id: 'guest',
            name: '灯塔管理员',
            variants: [
              TextStageSpriteVariant(
                id: 'default',
                fileName: 'persona:guest/keeper.png',
              ),
            ],
          );
          final hero = TextPersona(
            id: 'guest',
            stageEntity: portrait,
            name: '灯塔管理员',
            avatarPath: 'keeper.png',
            createdAt: date,
            updatedAt: date,
          );
          final original = TextStory(
            id: 'original',
            mode: TextStoryMode.adventure,
            title: '海雾',
            engine: TextStoryEngine.thirdParty,
            personaId: hero.id,
            stageEntities: const [portrait],
            stageBackdrops: const [
              TextStageBackdropAsset(
                id: 'deck',
                name: '甲板',
                fileName: 'deck.png',
              ),
              TextStageBackdropAsset(
                id: 'sky',
                name: '星空',
                fileName: 'sky.png',
              ),
              TextStageBackdropAsset(id: 'sea', name: '海', fileName: 'big.png'),
            ],
            customAudioEntries: [
              TextCustomAudioEntry(
                id: 'wave',
                name: '海浪',
                fileName: 'wave.ogg',
                createdAt: date,
              ),
            ],
            blocks: [
              TextStoryBlock(
                id: 'start',
                source: TextBlockSource.prompt,
                branches: const ['海雾吞没码头。'],
                createdAt: date,
              ),
            ],
            createdAt: date,
            updatedAt: date,
          );
          final art = await author.resolveStoryStageAssetsDir(original.id);
          await File('${art.path}/deck.png').writeAsBytes(picture);
          final large = await File(
            '${art.path}/big.png',
          ).open(mode: FileMode.write);
          await large.truncate(12 * 1024 * 1024 + 1);
          await large.close();
          await File(
            '${(await author.resolveStoryAudioDir(original.id)).path}/wave.ogg',
          ).writeAsBytes(voice);
          await File(
            '${(await author.resolvePersonaAssetsDir(hero.id)).path}/keeper.png',
          ).writeAsBytes(picture);
          final report = StoryTransferReport();
          contents = await author.exportStoryBundleJson(
            original,
            personas: [hero],
            report: report,
          );
          expect(report.unavailable, unorderedEquals(['sky.png', 'big.png']));
        });
        await pick(tester, 'copy.story', contents);
        await waitFor(
          tester,
          () =>
              find.byKey(const Key('story-file-report')).evaluate().isNotEmpty,
        );
        expect(page(), TextStudioSubPage.stories);
        expect(find.text('有 2 项资源未能恢复'), findsOneWidget);
        await shot(tester, 'story-missing');
        await checkWidths(tester, 'story-missing');
        await click(tester, find.text('确定'));
        final copy = stories().activeStory!;
        expect(copy.id, isNot('original'));
        expect(
          copy.stageEntities.single.variants.single.fileName,
          'persona:guest/keeper.png',
        );
        expect(copy.blocks.single.branches.single, '海雾吞没码头。');
        expect(
          stories().personas.firstWhere((p) => p.id == copy.personaId).name,
          '灯塔管理员',
        );
        await drain(tester);
        await tester.runAsync(() async {
          final stage = await storage.resolveStoryStageAssetsDir(copy.id);
          final sounds = await storage.resolveStoryAudioDir(copy.id);
          final cast = await storage.resolvePersonaAssetsDir('guest');
          expect(await File('${stage.path}/deck.png').readAsBytes(), picture);
          expect(await File('${sounds.path}/wave.ogg').readAsBytes(), voice);
          expect(await File('${cast.path}/keeper.png').readAsBytes(), picture);
          expect(await File('${stage.path}/big.png').exists(), isFalse);
        });
        storySave = '${root.path}/roundtrip.story';
        final more = find.byKey(const Key('rp-archive-actions'));
        if (more.evaluate().isEmpty) {
          await click(tester, find.byKey(const Key('rp-archives')));
        }
        await click(tester, more);
        await tester.tap(find.text('导出 .story'));
        await waitFor(
          tester,
          () => find.text('有 2 项资源未能打包').evaluate().isNotEmpty,
        );
        await click(tester, find.text('确定'));
        await tester.runAsync(() async {
          final raw = jsonDecode(await File(storySave!).readAsString());
          expect(raw['embeddedStageAssets'].keys, ['deck.png']);
          expect(raw['embeddedAudioAssets']['wave.ogg'], base64Encode(voice));
          expect(raw['embeddedPersonaAssets'].keys, ['guest/keeper.png']);
        });
        await drain(tester);
        expect(tester.takeException(), isNull);
      },
    );
  });

  const confirmPackage = ValueKey('game-transfer-confirm');
  Future<void> openTransfer(
    WidgetTester tester, {
    bool share = false,
    String? message,
  }) async {
    await tester.tap(
      find.byKey(ValueKey(share ? 'game-share' : 'game-import')),
    );
    await tester.pump();
    if (!share) {
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('game-import-package')));
      await tester.pump();
    }
    final ready = message == null
        ? find.byKey(confirmPackage)
        : find.text(message);
    // Sharing redacts and re-encodes each illustration in an isolate.
    // A full illustrated game is substantially slower in a debug VM.
    await waitFor(
      tester,
      () => ready.evaluate().isNotEmpty,
      timeout: Duration(seconds: share ? 30 : 6),
    );
  }

  testWidgets(
    'A26 sharing from workshop shows a static receipt before saving',
    (tester) async {
      await tester.runAsync(() async {
        final game = await workshopSamples(
          library,
        ).singleWhere((s) => s.name == '十三楼怪谈').open();
        game.credit = '夜班编辑部';
        expect(library.saveDraft(game), isTrue);
      });
      await mount(tester, workshop: true);
      await openTransfer(tester, share: true);
      await shot(tester, 'package-export');
      await checkWidths(tester, 'package-export');
      expect(library.list(WorkKind.adventure), isEmpty);
      await click(tester, find.text('取消'));
      expect(packageBytes, isNull);
      expect(providers.read(tipJournalProvider).publishedGame, isFalse);
      expect(library.list(WorkKind.adventure), isEmpty);
      await openTransfer(tester, share: true);
      await click(tester, find.byKey(confirmPackage));
      final work = library.list(WorkKind.adventure).single;
      expect(work.importedGame, isFalse);
      expect(packageName, '十三楼怪谈-v1.wofgame');
      expect(providers.read(tipJournalProvider).publishedGame, isTrue);
      expect(packageBytes, isNotEmpty);
      await openTransfer(tester, share: true);
      expect(find.text('保存时同步更新本机游戏库'), findsNothing);
      await click(tester, find.byKey(confirmPackage));
      expect(library.list(WorkKind.adventure).single.edition, 1);
    },
  );

  testWidgets(
    'A26 clean player can inspect and start a package without an author link',
    (tester) async {
      await tester.runAsync(() async {
        final author = WorkLibraryService(Directory('${root.path}/sender'));
        final game = await workshopSamples(
          author,
        ).singleWhere((s) => s.name == '十三楼怪谈').open();
        game.credit = '夜班编辑部';
        packageBytes = (await author.packGame(game, 1)).bytes;
        author.close();
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      await mount(tester, books: false);
      tester.view.physicalSize = const Size(385, 672);
      await tester.pumpAndSettle();
      await shot(tester, 'package-toolbar-385');
      expect(
        (tester.getCenter(find.byKey(const ValueKey('game-import'))).dy -
                tester.getCenter(find.text('标准 RP').first).dy)
            .abs(),
        lessThan(2),
      );
      tester.view.physicalSize = const Size(1392, 900);
      await tester.pumpAndSettle();
      await openTransfer(tester);
      await shot(tester, 'package-receive');
      await checkWidths(tester, 'package-receive');
      expect(library.list(WorkKind.adventure), isEmpty);
      await tester.tap(find.byKey(confirmPackage));
      await waitFor(tester, () => library.list(WorkKind.adventure).isNotEmpty);
      final work = library.list(WorkKind.adventure).single;
      expect(work.importedGame, isTrue);
      expect(library.plays(work.id), hasLength(1));
      expect(library.drafts(), isEmpty);
      await shot(tester, 'package-play');
      expect(find.textContaining('翻看值班簿'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await mount(tester, books: false);
      await openTransfer(tester);
      expect(find.text('查看游戏'), findsOneWidget);
      await tester.tap(find.byKey(confirmPackage));
      await waitFor(
        tester,
        () => find.byKey(confirmPackage).evaluate().isEmpty,
      );
      expect(find.text('回到工坊'), findsNothing);
      expect(library.list(WorkKind.adventure), hasLength(1));
      await shot(tester, 'package-inspector');
    },
  );

  testWidgets(
    'A27 conflicting and damaged imports preserve the original card',
    (tester) async {
      final author = WorkLibraryService(Directory('${root.path}/sender'));
      addTearDown(author.close);
      final game = GameProject.blank('雾海来信')..description = '浮灯在港口升起。';
      game.addScene('黎明').body = '潮水退了。';
      await tester.runAsync(() async {
        await library.installGame(await author.packGame(game, 1));
        game.description = '不同的故事。';
        packageBytes = (await author.packGame(game, 1)).bytes;
        await providers
            .read(textStudioControllerProvider.notifier)
            .ensureLoaded();
      });
      await mount(
        tester,
        books: false,
        dark: false,
        size: const Size(1052, 753),
      );
      await openTransfer(tester, message: '同一版本的内容不一致，已保留原作品。');
      expect(find.byKey(confirmPackage), findsNothing);
      await shot(tester, 'package-conflict');
      await click(tester, find.text('取消'));
      packageBytes = Uint8List(7);
      await openTransfer(tester, message: '游戏包内容不完整或已损坏');
      await click(tester, find.text('取消'));
      expect(
        library
            .publishedGame(library.list(WorkKind.adventure).single)
            .description,
        '浮灯在港口升起。',
      );
      await tester.runAsync(() async {
        packageBytes = (await author.packGame(game, 2)).bytes;
      });
      await openTransfer(tester);
      await shot(tester, 'package-upgrade');
      await tester.tap(find.byKey(confirmPackage));
      await waitFor(
        tester,
        () => library.list(WorkKind.adventure).single.edition == 2,
      );
      expect(library.list(WorkKind.adventure), hasLength(1));
    },
  );

  testWidgets('A08 empty bookshelf leads to writing', (tester) async {
    await mount(tester);
    await shot(tester, 'empty-books');
    await checkWidths(tester, 'empty-books');
    await click(tester, find.text('故事工坊'));
    expect(
      providers.read(textStudioSubPageProvider),
      TextStudioSubPage.writing,
    );
  });
  testWidgets('empty English library at narrow width', (tester) async {
    await mount(tester, lang: 'en', dark: false, size: const Size(395, 560));
    expect(find.text('Bookshelf'), findsOneWidget);
    await shot(tester, 'empty-books-en');
    expect(tester.takeException(), isNull);
  });
}
