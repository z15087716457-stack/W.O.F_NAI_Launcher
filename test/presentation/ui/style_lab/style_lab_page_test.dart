import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/data/services/style_book_store.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_dock.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_fixture.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_inputs.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';
import 'package:nai_launcher/presentation/ui/style_lab/style_lab_page.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/style_lab_fixture.dart';
import '../blocks/blocks_test_harness.dart';

const _capture = bool.fromEnvironment('STYLE_SHOTS');
const _screen = Key('style-capture');

void main() {
  setUpAll(loadStudioCaptureFonts);
  final logo = find.byWidgetPredicate(
    (widget) =>
        widget is SvgPicture &&
        widget.bytesLoader ==
            const SvgAssetLoader('assets/images/wof_nai_lab.svg'),
    description: 'W.O.F NAI LAB logo',
  );
  late StyleBook book;
  late int presses, refreshes, settings, saves;
  setUp(() {
    book = StyleBook.empty('Night');
    presses = refreshes = settings = saves = 0;
  });
  Future<void> pump(
    WidgetTester t, {
    Size size = const Size(1440, 900),
    String lang = 'zh',
    bool dark = true,
    bool busy = false,
    double progress = 0,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    if (_capture) {
      debugDisableShadows = false;
      if (book.active.firstPreview case final path?) {
        await t.pumpWidget(const MaterialApp(home: SizedBox()));
        await t.runAsync(
          () => precacheImage(
            ResizeImage(FileImage(File(path)), width: 690),
            t.element(find.byType(ScaffoldMessenger)),
          ),
        );
      }
    }
    await t.pumpWidget(
      RepaintBoundary(
        key: _screen,
        child: MaterialApp(
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          debugShowCheckedModeBanner: false,
          theme: dark ? GeistTheme.dark : GeistTheme.light,
          home: Scaffold(
            body: StyleLabPage(
              book: book,
              busy: busy,
              progress: progress,
              quota: ({required openRight}) => styleLabQuota(
                openRight: openRight,
                steps: book.scene.request().steps,
                onRefresh: () => refreshes++,
                onSettings: () => settings++,
              ),
              changed: () {},
              generate: () => presses++,
              cancel: () {},
              save: (_) async {
                saves++;
                return true;
              },
              pick: () async => null,
              blockPicker: (selection) => BlocksDock(
                data: BlocksFixture.dock(),
                actions: RecordingBlocks().dock,
                selection: selection,
              ),
              readBlock: (id) => (
                id: id,
                title: BlocksFixture.byId(id).title,
                content: 'artist:A,artist:B, artist:C',
                preview: null,
              ),
            ),
          ),
        ),
      ),
    );
    if (busy) {
      await t.pump();
      await t.pump(const Duration(milliseconds: 220));
    } else {
      await t.pumpAndSettle();
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (!_capture) return;
    debugDisableShadows = false;
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 110));
      });
      await t.pump();
    }
    // The battery and working spinner animate continuously.
    if (!name.startsWith('quota') && name != 'polish-working') {
      await t.pumpAndSettle();
    }
    await t.runAsync(() async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
      final image = await b.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('.dart_tool/style-check/$name.png');
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
    debugDisableShadows = true;
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.tap(find.byKey(Key('style-$key')));
    await t.pumpAndSettle();
  }

  Future<void> key(WidgetTester t, LogicalKeyboardKey key) async {
    await t.sendKeyEvent(key);
    await t.pumpAndSettle();
  }

  void populate() {
    final lib = book.active..name = '蓝调幻想';
    final path = File('.dart_tool/readme-shots/images/s05.jpg');
    lib.add(
      StyleBlock(
        'a',
        '核心画师',
        true,
        List.generate(12, (i) => 'ink $i'),
        preview: _capture && path.existsSync() ? path.absolute.path : null,
        level: 3,
      ),
    );
    lib.add(
      StyleBlock(
        'b',
        '精选画师',
        true,
        List.generate(18, (i) => 'ink ${8 + i}'),
        level: 1,
      ),
    );
    lib.add(
      StyleBlock('c', '常用质量词', false, [
        'masterpiece',
        'very aesthetic',
        'lineart',
        'watercolor',
        'clear',
        'vivid',
      ], level: 4),
    );
    lib.add(
      StyleBlock('d', '光影与质感', false, List.generate(8, (i) => 'light $i')),
    );
    book.scene = const StyleScene(
      ImageParams(
        model: 'nai-diffusion-5-full',
        prompt: 'starry sky, glowing flowers, night, cinematic lighting',
        characters: [
          CharacterPrompt(
            prompt:
                '1girl, solo, long hair, silver hair, blue eyes, white coat',
          ),
        ],
      ),
    );
    for (final (i, id) in [
      's02',
      's04',
      's16',
      's20',
      's01',
      's05',
      's07',
    ].indexed) {
      final file = File('.dart_tool/readme-shots/images/$id.jpg');
      final bytes = _capture && file.existsSync()
          ? file.readAsBytesSync()
          : img.encodePng(img.Image(width: 8, height: 12));
      final proposal = StylePlanner.propose(
        lib.blocks,
        lib.history.map((f) => f.signal).toList(),
        lib.mode,
        lib.randomState,
        librarySeed: lib.seed,
      );
      lib.present(
        proposal,
        book.scene,
        StyleImage.memory(bytes),
        900 + i,
        'sky',
      );
      if (i.isEven && i < 6) lib.rate(lib.current!, StyleVote.like);
    }
  }

  testWidgets(
    'empty, add an artist block, five levels, no generate icon, draft cancel and save',
    (t) async {
      await pump(t, size: const Size(1280, 720), dark: false);
      expect(logo, findsOneWidget);
      await shot(t, 'empty');
      expect(
        find.descendant(
          of: find.byKey(const Key('style-generate')),
          matching: find.byType(UiGlyph),
        ),
        findsNothing,
      );
      await tap(t, 'start');
      await t.tap(find.byKey(const Key('dock-pill-pk')).first);
      await t.pumpAndSettle();
      await t.tap(find.text('添加'));
      await t.pumpAndSettle();
      expect(book.active.size(true), 3);
      expect(logo, findsOneWidget);
      expect(find.byKey(const Key('style-start')), findsNothing);
      final blockId = book.active.blocks.single.id;
      await t.tap(find.byKey(Key('style-freq-$blockId')));
      await t.pumpAndSettle();
      final sidebarRect = t.getRect(find.byKey(const Key('style-sidebar')));
      final menuRect = t.getRect(find.byKey(Key('style-freq-menu-$blockId')));
      expect(menuRect.left, greaterThan(sidebarRect.right));
      await t.tap(find.text('常用'));
      await t.pumpAndSettle();
      expect(book.active.blocks.single.level, 4);
      await tap(t, 'settings');
      await t.enterText(find.byKey(const Key('style-subject')), 'cancelled');
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(book.scene.params.prompt, isEmpty);
      await tap(t, 'settings');
      await t.enterText(find.byKey(const Key('style-subject')), 'saved');
      await tap(t, 'save-scene');
      expect(book.scene.params.prompt, 'saved');
      expect(presses, 0);
      await tap(t, 'generate');
      expect(presses, 1);
    },
  );

  testWidgets(
    'the library keeps its original height while the narrower picker fills the window',
    (t) async {
      await pump(t, size: const Size(1720, 1280));
      final library = find.byKey(const Key('style-sidebar'));
      final panel = find.byKey(const Key('style-block-picker'));
      final settings = find.byKey(const Key('style-settings'));
      final generate = find.byKey(const Key('style-generate'));
      final original = t.getRect(library);
      expect(original.height, 820);
      await shot(t, 'sidebar-tall');
      if (_capture) debugDisableShadows = false;
      await tap(t, 'start');
      expect(t.getRect(library), original);
      expect(t.getSize(panel).width, 416);
      await shot(t, 'picker-tall');
      for (final (height, libraryHeight) in [
        (1280, 820),
        (900, 714),
        (800, 648),
        (650, 498),
        (540, 388),
        (1100, 820),
      ]) {
        t.view.physicalSize = Size(1720, height.toDouble());
        await t.pumpAndSettle();
        final left = t.getRect(library);
        final right = t.getRect(panel);
        expect(left.top, right.top);
        expect(left.height, libraryHeight);
        expect(right.bottom, t.getBottomLeft(generate).dy);
        expect(t.getBottomLeft(settings).dy, closeTo(left.bottom, 1));
        expect(
          t.getBottomLeft(find.byKey(const Key('style-picker-add'))).dy,
          closeTo(right.bottom - 16, 1),
        );
        expect(t.takeException(), isNull);
      }
      await tap(t, 'picker-close');
      expect(t.getRect(library), original);
    },
  );

  testWidgets(
    'light picker docks to the library, keeps multi-selection and owns shortcuts',
    (t) async {
      await pump(t, dark: false);
      await tap(t, 'start');
      final panel = find.byKey(const Key('style-block-picker'));
      final picker = t.getRect(panel);
      expect(picker.height, greaterThan(650));
      expect(picker.width, 384);
      expect(
        picker.left,
        greaterThan(t.getTopRight(find.byKey(const Key('style-add-true'))).dx),
      );
      expect(find.byKey(const Key('dock-insert-mode-toggle')), findsNothing);
      expect(find.byKey(const Key('dock-create')), findsNothing);
      final search = find.byType(UiSearchField);
      void expectLightSearch() {
        final box = t.widget<Container>(
          find.descendant(of: search, matching: find.byType(Container)).first,
        );
        expect(
          (box.decoration! as BoxDecoration).color!.computeLuminance(),
          greaterThan(.8),
        );
      }

      final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: t.getCenter(search));
      await t.pumpAndSettle();
      expectLightSearch();
      await t.tap(search);
      await t.pumpAndSettle();
      expectLightSearch();
      await shot(t, 'picker-light');
      if (_capture) debugDisableShadows = false;
      await mouse.moveTo(
        t.getCenter(find.byKey(const Key('dock-pill-pk')).first),
      );
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('block-hover-card')), findsOneWidget);
      expect(find.text('点击插入'), findsNothing);
      expect(find.text('右键更多'), findsNothing);
      await shot(t, 'picker-hover');
      await mouse.removePointer();
      if (_capture) debugDisableShadows = false;
      await t.tap(find.byKey(const Key('dock-pill-pk')).first);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('dock-pill-bl')).first);
      await t.pumpAndSettle();
      await shot(t, 'picker-selected');
      await tap(t, 'unpick-pk');
      await key(t, LogicalKeyboardKey.enter);
      expect(presses, 0);
      expect(book.active.blocks, isEmpty);
      await tap(t, 'picker-add');
      expect(book.active.blocks.single.id, 'true/bl');
      expect(panel, findsNothing);
      await tap(t, 'add-true');
      await t.tap(find.byKey(const Key('dock-pill-bl')).first);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('style-unpick-bl')), findsNothing);
      await key(t, LogicalKeyboardKey.escape);
      expect(panel, findsNothing);
    },
  );

  testWidgets(
    'picker reflows with the canvas, keeps pending picks and cancels cleanly',
    (t) async {
      await pump(t, lang: 'en');
      await tap(t, 'start');
      await t.tap(find.byKey(const Key('dock-pill-pk')).first);
      await t.pumpAndSettle();
      for (final width in [1920, 1440, 1280, 1080, 1024, 961, 960, 760, 390]) {
        t.view.physicalSize = Size(width.toDouble(), 690);
        await t.pumpAndSettle();
        final picker = t.getRect(find.byKey(const Key('style-block-picker')));
        expect(picker.right, lessThan(width));
        if (width > 960) {
          final start = t.getRect(find.byKey(const Key('style-start')));
          expect(picker.right, lessThan(start.left));
        }
        expect(find.byKey(const Key('style-unpick-pk')), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'width $width');
        if (width == 1024) await shot(t, 'picker-compact');
      }
      await tap(t, 'picker-close');
      expect(book.active.blocks, isEmpty);
    },
  );

  testWidgets(
    'compact tag picker preserves pasted content across tab changes',
    (t) async {
      populate();
      await pump(t, size: const Size(390, 844));
      await t.tap(find.byTooltip('展开或收起设置'));
      await t.pumpAndSettle();
      await tap(t, 'add-false');
      await shot(t, 'picker-mobile');
      for (final id in ['pk', 'bl', 'cy', 'aq', 'y99', 'lk', 'yr']) {
        final pill = find.byKey(Key('dock-pill-$id')).first;
        await t.ensureVisible(pill);
        await t.tap(pill);
        await t.pumpAndSettle();
      }
      final last = find.byKey(const Key('style-unpick-yr'));
      await t.ensureVisible(last);
      await t.pumpAndSettle();
      await tap(t, 'unpick-yr');
      expect(last, findsNothing);
      final initialCount = book.active.blocks.length;
      await t.tap(find.text('粘贴内容'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('style-paste-name')), 'Light');
      await t.enterText(
        find.byKey(const Key('style-paste-0')),
        'halo, sunlight\nhalo',
      );
      await t.pumpAndSettle();
      await t.tap(find.text('我的积木'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('style-unpick-pk')), findsOneWidget);
      await t.tap(find.text('粘贴内容'));
      await t.pumpAndSettle();
      await shot(t, 'picker-paste');
      await tap(t, 'picker-add');
      expect(book.active.blocks.length, initialCount + 1);
      expect(book.active.blocks.last.title, 'Light');
      expect(book.active.blocks.last.names, ['halo', 'sunlight']);
      expect(book.active.blocks.last.artists, isFalse);
      expect(presses, 0);
    },
  );

  testWidgets(
    'new launcher shows only this session, archived likes remain interactive',
    (t) async {
      populate();
      book.active.favoritesOnly = true;
      await t.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('lab-session-ui-');
        addTearDown(() => dir.delete(recursive: true));
        await StyleBookStore(dir).save(book);
        final store = StyleBookStore(dir);
        await store.beginSession();
        book = await store.load('fallback');
      });
      expect(book.active.history, isEmpty);
      expect(book.active.liked, hasLength(3));
      await pump(t);
      expect(find.byKey(const Key('style-stage-feed')), findsNothing);
      expect(find.byKey(const Key('style-stage-aspect')), findsNothing);
      expect(find.text('暂无历史'), findsOneWidget);
      expect(find.byKey(const Key('style-heart-1')), findsNothing);
      await key(t, LogicalKeyboardKey.keyS);
      await key(t, LogicalKeyboardKey.keyL);
      expect(saves, 0);
      expect(book.active.liked, hasLength(3));
      expect(logo, findsOneWidget);
      expect(find.byKey(const Key('style-start')), findsNothing);
      await shot(t, 'session-empty');
      await t.tap(find.text('已喜欢').first);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('style-heart-0')), findsNothing);
      final heart = find.byKey(const Key('style-heart-1'));
      expect(heart, findsOneWidget);
      await t.tapAt(t.getCenter(heart) - const Offset(18, 32));
      // Switching from an empty stage waits for both decoded images.
      for (
        var i = 0;
        i < 100 &&
            find.byKey(const Key('style-stage-aspect')).evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 16));
      }
      await t.pumpAndSettle();
      expect(find.byKey(const Key('style-stage-aspect')), findsOneWidget);
      expect(logo, findsNothing);
      await key(t, LogicalKeyboardKey.keyS);
      expect(saves, 1);
      final previous = book.active.liked.first;
      await key(t, LogicalKeyboardKey.keyL);
      expect(previous.liked, isFalse);
      expect(book.active.liked, hasLength(2));
      await key(t, LogicalKeyboardKey.keyL);
      expect(previous.liked, isTrue);
      expect(book.active.learningHistory, hasLength(7));
      await key(t, LogicalKeyboardKey.keyZ);
      expect(find.byKey(const Key('style-detail-viewer')), findsOneWidget);
      await tap(t, 'viewer-close');
      await t.tap(find.text('历史').first);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('style-stage-aspect')), findsNothing);
      expect(find.text('暂无历史'), findsOneWidget);
      expect(logo, findsOneWidget);
      await tap(t, 'all');
      expect(find.text('历史 0'), findsOneWidget);
      expect(find.text('已喜欢 3'), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      await t.pumpWidget(const SizedBox());
      await pump(t, size: const Size(800, 650), dark: false);
      expect(find.text('暂无历史'), findsOneWidget);
      expect(logo, findsOneWidget);
      await shot(t, 'session-empty-narrow');
      await pump(t, size: const Size(620, 650), dark: false);
      expect(find.byKey(const Key('style-stage-aspect')), findsNothing);
      expect(
        t.getCenter(logo).dx,
        closeTo(t.getCenter(find.byKey(_screen)).dx, .5),
      );
      await t.tap(find.text('0').first);
      await t.pumpAndSettle();
      expect(find.text('已喜欢 3'), findsOneWidget);
      await shot(t, 'session-phone');
      await key(t, LogicalKeyboardKey.escape);
      expect(presses, 0);
    },
  );

  testWidgets(
    'returning to the page during the same launch keeps the stage and history',
    (t) async {
      populate();
      await pump(t);
      expect(find.byKey(const Key('style-stage-feed')), findsOneWidget);
      final latest = book.active.current;
      await t.pumpWidget(const SizedBox());
      await pump(t);
      expect(book.active.current, same(latest));
      expect(book.active.history, hasLength(7));
      expect(find.byKey(const Key('style-stage-feed')), findsOneWidget);
      await tap(t, 'all');
      expect(find.text('历史 7'), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      expect(logo, findsNothing);
      await shot(t, 'session-return');
    },
  );

  testWidgets('history backfill, compare, recipe, settings and shortcuts', (
    t,
  ) async {
    populate();
    await pump(t);
    await shot(t, 'desktop');
    if (_capture) debugDisableShadows = false;
    await tap(t, 'add-true');
    await shot(t, 'picker-dark');
    await tap(t, 'picker-close');
    await tap(t, 'heart-6');
    expect(book.active.history[5].liked, isTrue);
    await tap(t, 'all');
    await shot(t, 'history');
    await key(t, LogicalKeyboardKey.escape);
    await key(t, LogicalKeyboardKey.keyL);
    expect(book.active.current!.liked, isTrue);
    await key(t, LogicalKeyboardKey.keyR);
    await tap(t, 'recipe-scene-toggle');
    await shot(t, 'recipe');
    expect(find.text('复制搭配'), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyR);
    await tap(t, 'settings');
    await shot(t, 'settings');
    await t.tap(find.textContaining('角色 1').first);
    await t.pumpAndSettle();
    await shot(t, 'roles');
    await t.tap(find.text('参考图'));
    await t.pumpAndSettle();
    await shot(t, 'references');
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byTooltip('专注模式  F'), findsNothing);
    await tap(t, 'save');
    expect(saves, 1);
    await key(t, LogicalKeyboardKey.keyS);
    expect(saves, 2);
    await key(t, LogicalKeyboardKey.keyZ);
    expect(find.byKey(const Key('style-viewer-lens')), findsOneWidget);
    await shot(t, 'viewer-lens');
    await tap(t, 'viewer-save');
    expect(saves, 3);
    await tap(t, 'viewer-close');
    expect(presses, 0);
    await key(t, LogicalKeyboardKey.enter);
    expect(presses, 1);
  });

  testWidgets('polished menus, signal bars, block detail, cover and help', (
    t,
  ) async {
    populate();
    book.create('水彩练习');
    book.active = book.libraries.first;
    await pump(t);
    await t.tap(find.byKey(const Key('style-freq-a')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('style-freq-menu-a')), findsOneWidget);
    await shot(t, 'polish-dark-freq');
    await key(t, LogicalKeyboardKey.escape);

    await tap(t, 'libraries');
    expect(find.byKey(const Key('style-libraries-menu')), findsOneWidget);
    await shot(t, 'polish-libs-menu');
    await key(t, LogicalKeyboardKey.escape);

    await tap(t, 'more');
    expect(find.byKey(const Key('style-more-menu')), findsOneWidget);
    await shot(t, 'polish-more-menu');
    await key(t, LogicalKeyboardKey.escape);

    await t.tap(find.byKey(const Key('style-block-a')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('style-block-remove')), findsOneWidget);
    await shot(t, 'polish-block-detail');
    await key(t, LogicalKeyboardKey.escape);

    final coverHover = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
    await coverHover.addPointer(location: Offset.zero);
    await coverHover.moveTo(
      t.getCenter(find.byKey(const Key('style-libraries'))),
    );
    await t.pumpAndSettle();
    await tap(t, 'cover');
    await shot(t, 'polish-cover-live');
    await t.tap(find.text('自定义'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('style-cover-drop')), findsOneWidget);
    await shot(t, 'polish-cover-custom');
    await key(t, LogicalKeyboardKey.escape);
    await coverHover.moveTo(const Offset(600, 400));
    await coverHover.removePointer();
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('使用帮助'));
    await t.pumpAndSettle();
    await shot(t, 'polish-help');
    await key(t, LogicalKeyboardKey.escape);

    final compareGesture = await t.startGesture(
      t.getCenter(find.byKey(const Key('style-compare'))),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const Key('style-compare-pill')), findsOneWidget);
    await shot(t, 'polish-compare');
    await compareGesture.up();
    await t.pumpAndSettle();

    await tap(t, 'settings');
    await t.tap(find.text('V5 Full').first);
    await t.pumpAndSettle();
    await shot(t, 'polish-settings-dropdown');
    await key(t, LogicalKeyboardKey.escape);
    await t.tap(find.text('角色 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('手动定位'));
    await t.pumpAndSettle();
    await shot(t, 'polish-roles-manual');
    await key(t, LogicalKeyboardKey.escape);

    await t.tap(find.text('已喜欢').first);
    await t.pumpAndSettle();
    await shot(t, 'polish-like-rail');
    await t.tap(find.text('历史').first);
    await t.pumpAndSettle();

    await tap(t, 'all');
    await t.tap(find.text('本张').first);
    await t.pumpAndSettle();
    expect(find.text('保存到图库'), findsOneWidget);
    await shot(t, 'polish-record-detail');
    await key(t, LogicalKeyboardKey.escape);
    await key(t, LogicalKeyboardKey.escape);

    await pump(t, busy: true, progress: 0.42);
    expect(find.byKey(const Key('style-working-pill')), findsOneWidget);
    await shot(t, 'polish-working');

    await pump(t, dark: false);
    await t.tap(find.byKey(const Key('style-freq-a')));
    await t.pumpAndSettle();
    await shot(t, 'polish-light-freq');
    await key(t, LogicalKeyboardKey.escape);
  });

  testWidgets('modes stay beside the sidebar and clear quota on resize', (
    t,
  ) async {
    populate();
    await pump(t);
    final modes = find.byKey(const Key('style-modes'));
    final quota = find.byKey(const Key('gen-quota'));
    final fold = find.byTooltip('展开或收起设置');
    final x = t.getTopLeft(modes).dx;
    expect(x, closeTo(t.getTopRight(fold).dx + 20, 1));
    await t.tap(fold);
    await t.pumpAndSettle();
    expect(t.getTopLeft(modes).dx, closeTo(x, 1));
    await shot(t, 'folded');
    await t.tap(fold);
    await t.pumpAndSettle();
    for (final w in [1920, 1311, 1280, 1080, 1024, 960, 855, 800, 390, 1440]) {
      t.view.physicalSize = Size(w.toDouble(), 800);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'width $w');
      expect(
        t.getRect(modes).overlaps(t.getRect(quota)),
        isFalse,
        reason: 'width $w',
      );
    }
  });

  testWidgets('quota hover, refresh, settings and exit do not generate', (
    t,
  ) async {
    populate();
    await pump(t);
    final quota = find.byKey(const Key('gen-quota'));
    final card = find.byKey(const Key('gen-quota-card'));
    expect(find.text('11,488'), findsOneWidget);
    expect(card, findsNothing);
    final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(quota));
    await t.pump(const Duration(milliseconds: 310));
    await t.pump(const Duration(milliseconds: 50));
    expect(card, findsOneWidget);
    expect(t.getTopLeft(card).dx, closeTo(t.getTopLeft(quota).dx, 1));
    expect(t.getTopRight(card).dx, lessThan(t.view.physicalSize.width));
    await shot(t, 'quota');
    await mouse.moveTo(t.getCenter(card));
    await t.pump(const Duration(milliseconds: 220));
    await t.tap(find.byKey(const Key('gen-quota-refresh')));
    await t.tap(find.byKey(const Key('gen-quota-settings')));
    await mouse.moveTo(const Offset(220, 400));
    await t.pump(const Duration(milliseconds: 180));
    await t.pumpAndSettle();
    expect(refreshes, 1);
    expect(settings, 1);
    expect(presses, 0);
    expect(card, findsNothing);
    await mouse.removePointer();
  });

  testWidgets(
    'compact quota stays within the window, menus own the Enter key',
    (t) async {
      populate();
      await pump(t, size: const Size(390, 844));
      final quota = find.byKey(const Key('gen-quota'));
      final card = find.byKey(const Key('gen-quota-card'));
      final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(quota));
      await t.pump(const Duration(milliseconds: 350));
      await t.pump(const Duration(milliseconds: 50));
      expect(t.getTopLeft(card).dx, greaterThanOrEqualTo(0));
      expect(t.getTopRight(card).dx, lessThanOrEqualTo(390));
      await shot(t, 'quota-compact');
      await mouse.moveTo(Offset.zero);
      await t.pump(const Duration(milliseconds: 200));
      await mouse.removePointer();
      await t.pumpAndSettle();
      expect(card, findsNothing);
      t.view.physicalSize = const Size(1440, 900);
      await t.pumpAndSettle();
      await tap(t, 'libraries');
      await key(t, LogicalKeyboardKey.enter);
      expect(presses, 0);
    },
  );

  testWidgets('cover button follows the whole header hover region', (t) async {
    await pump(t);
    final target = find.byKey(const Key('style-cover'));
    final fade = find
        .ancestor(of: target, matching: find.byType(AnimatedOpacity))
        .first;
    expect(t.widget<AnimatedOpacity>(fade).opacity, 0);
    final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.byKey(const Key('style-libraries'))));
    await t.pumpAndSettle();
    expect(t.widget<AnimatedOpacity>(fade).opacity, 1);
    await shot(t, 'cover-hover');
    await tap(t, 'cover');
    await shot(t, 'cover');
    await key(t, LogicalKeyboardKey.escape);
    await mouse.moveTo(const Offset(600, 400));
    await t.pumpAndSettle();
    expect(t.widget<AnimatedOpacity>(fade).opacity, 0);
    await mouse.removePointer();
  });

  testWidgets(
    'right rail scrolls with mouse wheel without scrollbars and fades edges',
    (t) async {
      populate();
      await pump(t);
      final railList = find.byKey(const Key('style-rail-list'));
      expect(railList, findsOneWidget);
      expect(find.byKey(const Key('style-rail-fade')), findsOneWidget);
      expect(
        find.descendant(of: railList, matching: find.byType(RawScrollbar)),
        findsNothing,
      );
      final scroll = t.widget<ListView>(railList).controller!;
      expect(scroll.offset, 0);
      expect(scroll.position.maxScrollExtent, greaterThan(0));

      final center = t.getCenter(railList);
      final mouse = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await mouse.addPointer(location: center);
      await t.pump();
      // Scroll downward via wheel until the earliest frame enters the viewport.
      for (var i = 0; i < 6; i++) {
        t.binding.handlePointerEvent(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, 120),
          ),
        );
        await t.pumpAndSettle();
      }
      expect(scroll.offset, greaterThan(0));
      await shot(t, 'rail-scrolled');
      expect(find.byKey(const Key('style-heart-1')), findsOneWidget);

      // Switching tabs resets the rail scroll offset back to top.
      await t.tap(find.text('已喜欢').first);
      await t.pumpAndSettle();
      expect(scroll.offset, 0);
      await mouse.removePointer();
    },
  );

  testWidgets(
    'stage feed switches history via wheel, keyboard, rail tap and latest pill',
    (t) async {
      populate();
      // Ensure frame #6 (history[5]) starts unliked so L toggle is observable.
      expect(book.active.history[5].liked, isFalse);
      await pump(t);
      expect(find.byKey(const Key('style-feed-pill')), findsNothing);

      final stage = find.byKey(const Key('style-stage-feed'));
      expect(stage, findsOneWidget);
      final center = t.getCenter(stage);

      Future<void> wheel(double dy) async {
        t.binding.handlePointerEvent(
          PointerScrollEvent(position: center, scrollDelta: Offset(0, dy)),
        );
        await t.pump();
      }

      // One wheel notch down moves from latest (#7) to previous (#6).
      await wheel(120);
      // Immediate bursts inside the cooldown window must not skip multiple frames.
      await wheel(120);
      await wheel(120);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('style-feed-pill')), findsOneWidget);
      expect(find.text('6 / 7'), findsOneWidget);
      expect(t.widget<PageView>(stage).controller!.page, closeTo(1.0, 0.01));
      double pillOpacity() => t
          .widget<AnimatedOpacity>(
            find.byKey(const Key('style-feed-pill-opacity')),
          )
          .opacity;
      expect(pillOpacity(), 1.0);
      await shot(t, 'stage-feed-history');

      // History pill auto-fades after staying idle so it does not block the art.
      await t.pump(const Duration(milliseconds: 1900));
      await t.pumpAndSettle();
      expect(pillOpacity(), 0.0);

      // L and S target the frame currently shown in the stage feed (#6).
      await key(t, LogicalKeyboardKey.keyL);
      expect(book.active.history[5].liked, isTrue);
      expect(book.active.history[6].liked, isFalse);
      await key(t, LogicalKeyboardKey.keyS);
      expect(saves, 1);

      // Wait past cooldown, scroll down to #5 (re-showing the pill), and verify
      // hovering keeps it visible until the pointer leaves.
      await t.pump(const Duration(milliseconds: 250));
      await wheel(120);
      await t.pumpAndSettle();
      expect(find.text('5 / 7'), findsOneWidget);
      expect(t.widget<PageView>(stage).controller!.page, closeTo(2.0, 0.01));
      expect(pillOpacity(), 1.0);

      final hover = await t.createGesture(kind: ui.PointerDeviceKind.mouse);
      await hover.addPointer(location: Offset.zero);
      await hover.moveTo(t.getCenter(find.byKey(const Key('style-feed-pill'))));
      await t.pump(const Duration(milliseconds: 2200));
      expect(pillOpacity(), 1.0);
      await hover.moveTo(Offset.zero);
      await t.pump(const Duration(milliseconds: 1000));
      await t.pumpAndSettle();
      expect(pillOpacity(), 0.0);
      await hover.removePointer();

      await t.pump(const Duration(milliseconds: 250));
      await wheel(-120);
      await t.pumpAndSettle();
      expect(find.text('6 / 7'), findsOneWidget);
      expect(t.widget<PageView>(stage).controller!.page, closeTo(1.0, 0.01));
      expect(pillOpacity(), 1.0);

      // Keyboard arrows also step through the vertical feed.
      await key(t, LogicalKeyboardKey.arrowDown);
      expect(find.text('5 / 7'), findsOneWidget);
      expect(t.widget<PageView>(stage).controller!.page, closeTo(2.0, 0.01));
      await key(t, LogicalKeyboardKey.arrowUp);
      expect(find.text('6 / 7'), findsOneWidget);
      expect(t.widget<PageView>(stage).controller!.page, closeTo(1.0, 0.01));

      // Tapping an earlier thumbnail in the right rail jumps straight to it.
      final heart4 = find.byKey(const Key('style-heart-4'));
      expect(heart4, findsOneWidget);
      final heart4Rect = t.getRect(heart4);
      await t.tapAt(Offset(heart4Rect.left - 24, heart4Rect.top - 24));
      await t.pumpAndSettle();
      expect(find.text('4 / 7'), findsOneWidget);
      expect(t.widget<PageView>(stage).controller!.page, closeTo(3.0, 0.01));

      // Tapping the latest button returns to #7 and hides the history pill.
      await tap(t, 'feed-latest');
      expect(find.byKey(const Key('style-feed-pill')), findsNothing);
      expect(t.widget<PageView>(stage).controller!.page, closeTo(0.0, 0.01));
    },
  );

  testWidgets(
    'stage tap opens large detail viewer with zoom, paging, inspector toggle and outside dismiss',
    (t) async {
      populate();
      await pump(t);

      // Tapping the main canvas opens the unified large detail viewer.
      await t.tap(find.byKey(const Key('style-stage-aspect')));
      await t.pumpAndSettle();
      final viewer = find.byKey(const Key('style-detail-viewer'));
      expect(viewer, findsOneWidget);
      final viewerRect = t.getRect(viewer);
      expect(viewerRect.width, greaterThan(1200));
      expect(viewerRect.height, greaterThan(760));
      expect(viewerRect.left, greaterThan(20));
      expect(find.byKey(const Key('style-viewer-lens')), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);

      // Zoom in and reset via lens bar.
      await tap(t, 'viewer-zoom-in');
      expect(find.text('125%'), findsOneWidget);
      await t.tap(find.text('适应画布'));
      await t.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);

      // Navigate to previous frame (#6), like it, then return to #7.
      await tap(t, 'viewer-prev');
      expect(find.textContaining('6 / 7'), findsOneWidget);
      expect(book.active.history[5].liked, isFalse);
      await tap(t, 'viewer-like');
      expect(book.active.history[5].liked, isTrue);
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(find.textContaining('7 / 7'), findsOneWidget);

      // Collapsing the right inspector widens the stage and keeps save accessible.
      await tap(t, 'viewer-inspector-toggle');
      expect(find.byKey(const Key('style-viewer-like')), findsNothing);
      expect(find.byKey(const Key('style-viewer-save')), findsOneWidget);
      await shot(t, 'viewer-collapsed');
      await tap(t, 'viewer-inspector-toggle');
      expect(find.byKey(const Key('style-viewer-like')), findsOneWidget);

      // Clicking outside the dialog dismisses it cleanly.
      await t.tapAt(const Offset(12, 12));
      await t.pumpAndSettle();
      expect(viewer, findsNothing);

      // Verify light theme detail viewer renders cleanly too.
      await pump(t, dark: false);
      await t.tap(find.byKey(const Key('style-stage-aspect')));
      await t.pumpAndSettle();
      expect(viewer, findsOneWidget);
      await shot(t, 'viewer-light');
      await t.tapAt(const Offset(12, 12));
      await t.pumpAndSettle();
      expect(viewer, findsNothing);
    },
  );

  for (final (lang, size) in [
    ('zh', const Size(390, 844)),
    ('en', const Size(1024, 690)),
    ('ja', const Size(1280, 720)),
    ('ko', const Size(960, 650)),
  ]) {
    testWidgets('$lang layout at $size', (t) async {
      populate();
      await pump(t, size: size, lang: lang, dark: lang != 'ja');
      await shot(t, 'canvas-$lang');
      if (size.width <= 960) {
        await t.tap(
          find.byTooltip(
            AppLocalizations.of(
              t.element(find.byType(StyleLabPage)),
            )!.styleLabFold,
          ),
        );
        await t.pumpAndSettle();
      }
      await tap(t, 'settings');
      await shot(t, 'settings-$lang');
      expect(t.takeException(), isNull);
    });
  }
}
