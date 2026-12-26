import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_page.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_context_menu.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_fixture_image.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_contract.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_page.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';

import '../../helpers/studio_capture_fonts.dart';
import 'gen/gen_test_harness.dart';

Future<void> _pumpFrames(
  WidgetTester t, {
  int count = 8,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < count; i++) {
    await t.pump(step);
  }
}

ViewerActions _noopViewerActions({VoidCallback? onInfo}) => ViewerActions(
  onClose: ({required keyboard}) {},
  onSelect: (_) {},
  onStep: (_) {},
  onJump: ({required last}) {},
  onLoadMore: ({required forward}) {},
  onInfoChanged: (_) => onInfo?.call(),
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

GenViewData _positionView(int count) {
  final base = GenFixture.view(v45: true);
  return base.copyWith(
    canvas: const GenCanvasData(positioning: true),
    characters: GenCharactersData(
      aiPosition: false,
      list: [
        for (var i = 0; i < count; i++)
          GenCharacter(id: 'c$i', name: 'Character ${i + 1}'),
      ],
    ),
  );
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  group('D08 (FC4): GenPositionBoard unplaced tray fits narrow windows', () {
    for (final (label, size, locale, count, scale) in [
      ('en-1280-6chars', const Size(1280, 800), 'en', 6, 1.0),
      ('en-1280-6chars-scaled', const Size(1280, 800), 'en', 6, 1.2),
      ('zh-800-4chars', const Size(800, 600), 'zh', 4, 1.0),
      ('zh-1280-6chars', const Size(1280, 800), 'zh', 6, 1.0),
    ]) {
      testWidgets(label, (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(size.width - genRail, size.height);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        final page = GenerationPage(
          data: _positionView(count),
          actions: GenActions.logging((_) {}),
          slots: const GenSlots(editor: GenFixtureEditor.builder),
        );
        await t.pumpWidget(
          genApp(
            scale == 1.0 ? page : UiScale(scale: scale, child: page),
            locale: locale,
          ),
        );
        await _pumpFrames(t);

        final canvasRect = t.getRect(find.byKey(const Key('gen-canvas')));
        final trayRect = t.getRect(find.byKey(const Key('gen-position-tray')));
        expect(t.takeException(), isNull);
        expect(trayRect.left, greaterThanOrEqualTo(canvasRect.left));
        expect(trayRect.right, lessThanOrEqualTo(canvasRect.right));
      });
    }
  });

  group('D09 (L4/L5): viewer narrow topbar and workbench semantics', () {
    testWidgets('English ViewerTopBar fits 800x600 at UiScale 1.5', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(800, 600);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(
        MaterialApp(
          theme: GeistTheme.dark,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: UiScale(
              scale: 1.5,
              child: WindowChromeScope(enabled: true, child: child!),
            ),
          ),
          home: ImageViewerPage(
            data: ViewerViewData(
              mode: ViewerMode.gallery,
              items: const [ViewerItem(key: '1', width: 1024, height: 1024)],
              currentKey: '1',
              now: DateTime(2026, 12, 26),
              position: 0,
              total: 1,
            ),
            actions: _noopViewerActions(),
          ),
        ),
      );
      await _pumpFrames(t);

      expect(t.takeException(), isNull);
      final infoRect = t.getRect(find.byKey(const Key('viewer-info-toggle')));
      expect(infoRect.right, lessThanOrEqualTo(800.0));
      expect(find.byKey(const Key('viewer-info')), findsNothing);
      await t.tap(find.byKey(const Key('viewer-info-toggle')));
      await _pumpFrames(t, count: 4);
      expect(find.byKey(const Key('viewer-info')), findsOneWidget);
      expect(t.takeException(), isNull);

      // Wide positive control: 1280x800 @ 1.0 fires onInfoChanged.
      t.view.physicalSize = const Size(1280, 800);
      var wideInfoToggled = false;
      await t.pumpWidget(
        MaterialApp(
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
              items: const [ViewerItem(key: '1', width: 1024, height: 1024)],
              currentKey: '1',
              now: DateTime(2026, 12, 26),
              position: 0,
              total: 1,
            ),
            actions: _noopViewerActions(onInfo: () => wideInfoToggled = true),
          ),
        ),
      );
      await _pumpFrames(t);
      expect(t.takeException(), isNull);
      final wideInfoRect = t.getRect(
        find.byKey(const Key('viewer-info-toggle')),
      );
      expect(wideInfoRect.right, lessThanOrEqualTo(1280.0));
      await t.tap(find.byKey(const Key('viewer-info-toggle')));
      await _pumpFrames(t, count: 4);
      expect(wideInfoToggled, isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('generate button and img2img toggle expose semantics', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      try {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1280 - genRail, 1120);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);

        final base = GenFixture.view(v45: true);
        final data = base.copyWith(
          refs: GenRefsData(
            img2img: GenImg2Img(
              image: UiFixtureImage.gradient('img2img'),
              width: 832,
              height: 1216,
              enabled: true,
            ),
          ),
        );
        await t.pumpWidget(
          genApp(
            GenerationPage(
              data: data,
              actions: GenActions.logging((_) {}),
              slots: const GenSlots(editor: GenFixtureEditor.builder),
            ),
            locale: 'en',
          ),
        );
        await _pumpFrames(t);

        final toggleFinder = find.byKey(const Key('gen-img2img-enabled'));
        await t.ensureVisible(toggleFinder);
        await _pumpFrames(t, count: 4);

        final generateFlags = t
            .getSemantics(find.byKey(const Key('gen-generate')))
            .getSemanticsData()
            .flagsCollection;
        final img2imgFlags = t
            .getSemantics(toggleFinder)
            .getSemanticsData()
            .flagsCollection;
        expect(generateFlags.isButton, isTrue);
        expect(img2imgFlags.isButton, isTrue);
        expect(img2imgFlags.isToggled, Tristate.isTrue);
        expect(t.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  });

  group('D11 (K5a/K5b): narrow history expand and minimum canvas width', () {
    testWidgets('850px narrow history strip reopens history panel', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(850, 700);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(
        genApp(
          GenerationPage(
            data: GenFixture.view(
              layout: const GenLayout(
                leftOpen: true,
                leftWidth: 420,
                historyOpen: true,
                historyWidth: 210,
              ),
            ),
            actions: GenActions.logging((_) {}),
            slots: const GenSlots(editor: GenFixtureEditor.builder),
          ),
        ),
      );
      await _pumpFrames(t);
      expect(find.byKey(const Key('gen-history-strip')), findsOneWidget);
      await t.tap(find.byKey(const Key('gen-history-expand')));
      await _pumpFrames(t);
      expect(find.byKey(const Key('gen-history')), findsOneWidget);
      expect(
        t.getSize(find.byKey(const Key('gen-canvas'))).width,
        greaterThan(0),
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('564px narrow width with dockOpen keeps canvas > 0', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(564, 700);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(
        genApp(
          GenerationPage(
            data: GenFixture.view(
              layout: const GenLayout(
                leftOpen: true,
                leftWidth: 420,
                historyOpen: true,
                historyWidth: 210,
                dockOpen: true,
              ),
            ),
            actions: GenActions.logging((_) {}),
            slots: const GenSlots(
              editor: GenFixtureEditor.builder,
              dock: ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      );
      await _pumpFrames(t);
      final canvasWidth = t.getSize(find.byKey(const Key('gen-canvas'))).width;
      expect(canvasWidth, greaterThan(0));
      expect(t.takeException(), isNull);
    });
  });

  group('D12 (M1): studio context menu keyboard selection and escape', () {
    for (final narrow in [false, true]) {
      testWidgets(
        'keyboard ArrowDown/Enter commits and Esc cancels narrow=$narrow',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = narrow
              ? const Size(400, 650)
              : const Size(1280, 800);
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);

          String? lastResult = 'initial';
          await t.pumpWidget(
            MaterialApp(
              theme: GeistTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: UiScale(scale: narrow ? 1.3 : 1.0, child: child!),
              ),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: TextButton(
                      key: const Key('open-menu'),
                      onPressed: () async {
                        lastResult = await showStudioContextMenu<String>(
                          context: ctx,
                          position: const Offset(100, 120),
                          items: const [
                            StudioContextMenuItem(
                              value: 'zh',
                              label: '中文',
                              checked: true,
                            ),
                            StudioContextMenuItem(label: 'More', header: true),
                            StudioContextMenuItem(
                              value: 'disabled',
                              label: 'Disabled',
                              enabled: false,
                            ),
                            StudioContextMenuItem(
                              value: 'en',
                              label: 'English',
                            ),
                            StudioContextMenuItem(value: 'ja', label: '日本語'),
                            StudioContextMenuItem(value: 'ko', label: '한국어'),
                          ],
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await _pumpFrames(t, count: 4);

          // Escape cancels without returning a value.
          await t.tap(find.byKey(const Key('open-menu')));
          await _pumpFrames(t);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpFrames(t);
          expect(lastResult, isNull);

          // ArrowDown twice skips header & disabled, landing on ja; Enter commits.
          await t.tap(find.byKey(const Key('open-menu')));
          await _pumpFrames(t);
          await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await t.pump(const Duration(milliseconds: 20));
          await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await t.pump(const Duration(milliseconds: 20));
          await t.sendKeyEvent(LogicalKeyboardKey.enter);
          await _pumpFrames(t);
          expect(lastResult, 'ja');
          expect(t.takeException(), isNull);
        },
      );
    }
  });
}
