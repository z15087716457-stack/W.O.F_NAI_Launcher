import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_animated_icon.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_fixture.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_shell.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_text_icons.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'nav_test_harness.dart';

TextNavIconPainter _painterOf(WidgetTester tester, Finder iconFinder) {
  final customPaint = find.descendant(
    of: iconFinder,
    matching: find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is TextNavIconPainter,
    ),
  );
  expect(customPaint, findsOneWidget);
  return tester.widget<CustomPaint>(customPaint).painter! as TextNavIconPainter;
}

Widget _iconHost(
  NavTextPage page,
  int trigger, {
  bool reduce = false,
  bool ticking = true,
  bool preferenceReduced = false,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: TickerMode(
        enabled: ticking,
        child: Center(
          child: TextNavAnimatedIcon(
            key: const Key('subject-text-nav-icon'),
            page: page,
            trigger: trigger,
            color: Colors.white,
            reducedMotion: preferenceReduced,
          ),
        ),
      ),
    ),
  );
}

NavViewData _textNavData({
  NavTextPage textPage = NavTextPage.stories,
  bool pinned = false,
  bool reducedMotion = false,
}) {
  final base = NavFixture.view(pinned: pinned);
  return NavViewData(
    current: base.current,
    workspace: NavWorkspaceData(
      mode: NavWorkspaceMode.text,
      textPage: textPage,
    ),
    shortcuts: base.shortcuts,
    pinned: pinned,
    account: base.account,
    reducedMotion: reducedMotion,
  );
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  group('TextNavAnimatedIcon 矢量与动效状态机', () {
    for (final page in NavTextPage.destinations.where(
      (p) => p != NavTextPage.statistics,
    )) {
      testWidgets('${page.name}: 空闲零 ticker，触发后完整播放一次并归位', (tester) async {
        const subject = Key('subject-text-nav-icon');
        await tester.pumpWidget(_iconHost(page, 0));
        await tester.pumpAndSettle();
        expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);
        expect(tester.binding.transientCallbackCount, 0);

        await tester.pumpWidget(_iconHost(page, 1));
        await tester.pump(const Duration(milliseconds: 140));
        final active = _painterOf(tester, find.byKey(subject));
        expect(active.playing, isTrue);
        expect(active.progress.value, greaterThan(0));

        await tester.pump(const Duration(milliseconds: 180));
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pumpAndSettle();

        expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);
        expect(tester.binding.transientCallbackCount, 0);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('连点期间不重启不排队，卸载时立即清理 ticker', (tester) async {
      const subject = Key('subject-text-nav-icon');
      await tester.pumpWidget(_iconHost(NavTextPage.stories, 0));
      await tester.pumpWidget(_iconHost(NavTextPage.stories, 1));
      await tester.pump(const Duration(milliseconds: 200));

      final painter = _painterOf(tester, find.byKey(subject));
      expect(painter.playing, isTrue);
      final before = painter.progress.value;

      for (var i = 2; i < 10; i++) {
        await tester.pumpWidget(_iconHost(NavTextPage.stories, i));
      }
      expect(
        _painterOf(tester, find.byKey(subject)).progress.value,
        closeTo(before, 0.001),
      );

      await tester.pump(const Duration(milliseconds: 500));
      expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);

      await tester.pumpWidget(_iconHost(NavTextPage.stories, 10));
      await tester.pump(const Duration(milliseconds: 80));
      expect(_painterOf(tester, find.byKey(subject)).playing, isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reducedMotion、disableAnimations 与 TickerMode 禁用时取消且不回放旧点击', (
      tester,
    ) async {
      const subject = Key('subject-text-nav-icon');
      await tester.pumpWidget(
        _iconHost(NavTextPage.lorebook, 0, preferenceReduced: true),
      );
      await tester.pumpWidget(
        _iconHost(NavTextPage.lorebook, 1, preferenceReduced: true),
      );
      expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);

      await tester.pumpWidget(_iconHost(NavTextPage.lorebook, 1));
      expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);

      await tester.pumpWidget(_iconHost(NavTextPage.lorebook, 2));
      await tester.pump(const Duration(milliseconds: 90));
      expect(_painterOf(tester, find.byKey(subject)).playing, isTrue);

      await tester.pumpWidget(_iconHost(NavTextPage.lorebook, 2, reduce: true));
      expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);

      await tester.pumpWidget(_iconHost(NavTextPage.lorebook, 3, reduce: true));
      await tester.pumpWidget(_iconHost(NavTextPage.lorebook, 3));
      expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);

      await tester.pumpWidget(_iconHost(NavTextPage.lorebook, 4));
      await tester.pump(const Duration(milliseconds: 90));
      expect(_painterOf(tester, find.byKey(subject)).playing, isTrue);

      await tester.pumpWidget(
        _iconHost(NavTextPage.lorebook, 4, ticking: false),
      );
      expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);

      await tester.pumpWidget(
        _iconHost(NavTextPage.lorebook, 5, ticking: false),
      );
      await tester.pumpWidget(_iconHost(NavTextPage.lorebook, 5));
      expect(_painterOf(tester, find.byKey(subject)).playing, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('六枚图标 t=0 与 t=1 轮廓无跳变，且点击中段有明确可视位移', (tester) async {
      final key = GlobalKey();
      Future<ui.Image> render(NavTextPage page, double t) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: CustomPaint(
                    size: const Size.square(24),
                    painter: TextNavIconPainter(
                      page: page,
                      progress: AlwaysStoppedAnimation(t),
                      playing: t > 0,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        return tester
            .runAsync(
              () =>
                  (key.currentContext!.findRenderObject()!
                          as RenderRepaintBoundary)
                      .toImage(pixelRatio: 3),
            )
            .then((v) => v!);
      }

      for (final page in NavTextPage.destinations.where(
        (p) => p != NavTextPage.statistics,
      )) {
        final start = await render(page, 0);
        final peak = await render(page, 0.44);
        final end = await render(page, 1);

        final startBytes = (await tester.runAsync(
          () => start.toByteData(),
        ))!.buffer.asUint8List();
        final peakBytes = (await tester.runAsync(
          () => peak.toByteData(),
        ))!.buffer.asUint8List();
        final endBytes = (await tester.runAsync(
          () => end.toByteData(),
        ))!.buffer.asUint8List();

        var returnDiff = 0;
        var inkPixels = 0;
        var peakDiff = 0;
        for (var i = 3; i < startBytes.length; i += 4) {
          if (startBytes[i] > 16) inkPixels++;
          if ((startBytes[i] - endBytes[i]).abs() > 16) returnDiff++;
          if ((startBytes[i] - peakBytes[i]).abs() > 32) peakDiff++;
        }

        expect(
          returnDiff,
          lessThan(30),
          reason: '${page.name} 动效收尾 t=1 应无跳变地回到初始轮廓',
        );
        expect(
          peakDiff,
          greaterThan(inkPixels * 0.14),
          reason: '${page.name} 点击中段应有肉眼可辨的部件运动',
        );

        start.dispose();
        peak.dispose();
        end.dispose();
      }
    });
  });

  group('NavRail / NavPanel 文本模式图标与主工作区分隔符', () {
    testWidgets('NavRail 展示七入口和三处分隔符，且点击触发各自矢量动效', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final opened = <NavTextPage>[];
      var activePage = NavTextPage.stories;
      final rec = RecordingNavActions();

      Widget buildShell() {
        final actions = NavActions(
          onOpenPage: rec.actions.onOpenPage,
          onPinnedChanged: rec.actions.onPinnedChanged,
          onHiddenChanged: rec.actions.onHiddenChanged,
          onCtrlNumbersChanged: rec.actions.onCtrlNumbersChanged,
          onCtrlHintSeen: rec.actions.onCtrlHintSeen,
          onSwitchAccount: rec.actions.onSwitchAccount,
          onAddAccount: rec.actions.onAddAccount,
          onManageAccounts: rec.actions.onManageAccounts,
          onLogout: rec.actions.onLogout,
          onCancelTask: rec.actions.onCancelTask,
          onUndoTask: rec.actions.onUndoTask,
          onOpenUpdate: rec.actions.onOpenUpdate,
          onOpenTextPage: (p) => opened.add(p),
        );
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: GeistTheme.dark,
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: NavShell(
              data: _textNavData(textPage: activePage),
              actions: actions,
              child: const SizedBox.expand(),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildShell());
      await tester.pump();

      for (final tp in NavTextPage.destinations) {
        expect(find.byKey(Key('main-nav-text-${tp.name}')), findsOneWidget);
        expect(
          find.byKey(Key('main-nav-text-icon-${tp.name}')),
          findsOneWidget,
        );
      }

      final storiesRect = tester.getRect(
        find.byKey(const Key('main-nav-text-stories')),
      );
      final dividerFinder = find.byKey(const Key('main-nav-text-line'));
      expect(dividerFinder, findsOneWidget);
      final dividerRect = tester.getRect(dividerFinder);
      final lorebookRect = tester.getRect(
        find.byKey(const Key('main-nav-text-workshop')),
      );
      final presetsRect = tester.getRect(
        find.byKey(const Key('main-nav-text-lorebook')),
      );

      expect(dividerRect.top, greaterThanOrEqualTo(storiesRect.bottom - 0.1));
      expect(dividerRect.bottom, lessThanOrEqualTo(lorebookRect.top + 0.1));
      final writingRect = tester.getRect(
        find.byKey(const Key('main-nav-text-writing')),
      );
      final resourceLine = tester.getRect(
        find.byKey(const Key('main-nav-text-resources-line')),
      );
      final charactersRect = tester.getRect(
        find.byKey(const Key('main-nav-text-characters')),
      );
      expect(dividerRect.bottom, lessThanOrEqualTo(writingRect.top));
      expect(writingRect.bottom, lessThanOrEqualTo(lorebookRect.top));
      expect(resourceLine.top, greaterThanOrEqualTo(lorebookRect.bottom));
      expect(resourceLine.bottom, lessThanOrEqualTo(charactersRect.top));
      expect(presetsRect.top - charactersRect.bottom, lessThan(4));

      for (final tp in NavTextPage.destinations) {
        final btn = find.byKey(Key('main-nav-text-${tp.name}'));
        final icon = find.byKey(Key('main-nav-text-icon-${tp.name}'));

        await tester.tap(btn);
        activePage = tp;
        await tester.pumpWidget(buildShell());
        await tester.pump(const Duration(milliseconds: 140));

        if (tp == NavTextPage.statistics) {
          final stats = tester.widget<StudioAnimatedIcon>(
            find.descendant(
              of: icon,
              matching: find.byType(StudioAnimatedIcon),
            ),
          );
          expect(stats.icon, StudioIcons.statistics);
          expect(stats.trigger, greaterThan(0));
          expect(
            find.byKey(const Key('main-nav-text-statistics-line')),
            findsOneWidget,
          );
          await tester.pump(const Duration(milliseconds: 800));
          continue;
        }
        final painter = _painterOf(tester, icon);
        expect(painter.playing, isTrue, reason: '点击 ${tp.name} 应触发图标矢量动效');
        expect(painter.progress.value, greaterThan(0));

        await tester.pump(const Duration(milliseconds: 620));
        expect(
          _painterOf(tester, icon).playing,
          isFalse,
          reason: '${tp.name} 动效播完应归位',
        );
      }

      expect(opened, NavTextPage.destinations);
      expect(tester.takeException(), isNull);
    });

    testWidgets('展开 NavPanel 同步使用原创图标并在故事工坊下方显示分隔线', (tester) async {
      await pumpNav(
        tester,
        data: _textNavData(textPage: NavTextPage.stories, pinned: true),
        dark: true,
        size: const Size(960, 720),
      );

      for (final tp in NavTextPage.destinations) {
        final row = find.byKey(Key('main-nav-panel-text-${tp.name}'));
        expect(row, findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.byType(TextNavAnimatedIcon)),
          findsOneWidget,
        );
      }

      final storiesRect = tester.getRect(
        find.byKey(const Key('main-nav-panel-text-stories')),
      );
      expect(
        find.byKey(const Key('main-nav-panel-text-statistics-line')),
        findsOneWidget,
      );
      final dividerFinder = find.byKey(const Key('main-nav-panel-text-line'));
      expect(dividerFinder, findsOneWidget);
      final dividerRect = tester.getRect(dividerFinder);
      final lorebookRect = tester.getRect(
        find.byKey(const Key('main-nav-panel-text-lorebook')),
      );

      expect(dividerRect.top, greaterThanOrEqualTo(storiesRect.bottom - 0.1));
      expect(dividerRect.bottom, lessThanOrEqualTo(lorebookRect.top + 0.1));
    });

    testWidgets('文本导航栏与展开面板真字体截图自查（设置 UIUX_FRONTEND_CAPTURE_DIR 时输出）', (
      tester,
    ) async {
      const boundary = Key('nav-capture');

      await pumpNav(
        tester,
        data: _textNavData(textPage: NavTextPage.stories),
        dark: true,
        size: const Size(640, 560),
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundary),
        'text-nav-rail-dark-stories',
        const Rect.fromLTWH(0, 0, 120, 420),
      );

      await pumpNav(
        tester,
        data: _textNavData(textPage: NavTextPage.lorebook),
        dark: true,
        size: const Size(640, 560),
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundary),
        'text-nav-rail-dark-lorebook',
        const Rect.fromLTWH(0, 0, 120, 420),
      );

      await pumpNav(
        tester,
        data: _textNavData(textPage: NavTextPage.workshop),
        dark: true,
        size: const Size(640, 560),
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundary),
        'text-nav-rail-dark-workshop',
        const Rect.fromLTWH(0, 0, 120, 420),
      );

      await pumpNav(
        tester,
        data: _textNavData(textPage: NavTextPage.stories),
        dark: false,
        size: const Size(640, 560),
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundary),
        'text-nav-rail-light-stories',
        const Rect.fromLTWH(0, 0, 120, 420),
      );

      await pumpNav(
        tester,
        data: _textNavData(textPage: NavTextPage.stories, pinned: true),
        dark: true,
        size: const Size(640, 560),
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundary),
        'text-nav-panel-dark',
        const Rect.fromLTWH(0, 0, 260, 494),
      );

      // 关键帧放大检视图（6 枚图标 × t=0 / 0.32 / 0.54 / 1.0）
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 560);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('icons-closeup-capture'),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ColoredBox(
              color: const Color(0xFF0E0F13),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final page in NavTextPage.destinations.where(
                      (p) => p != NavTextPage.statistics,
                    ))
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (final t in const [0.0, 0.32, 0.54, 1.0])
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: t == 0.0
                                    ? const Color(0xFF1A2636)
                                    : const Color(0xFF151820),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: CustomPaint(
                                size: const Size.square(44),
                                painter: TextNavIconPainter(
                                  page: page,
                                  progress: AlwaysStoppedAnimation(t),
                                  playing: t > 0,
                                  color: t == 0.0
                                      ? const Color(0xFF5CA4FF)
                                      : const Color(0xFFD6DAE4),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await captureUiuxRegion(
        tester,
        find.byKey(const Key('icons-closeup-capture')),
        'text-nav-icons-closeup',
        const Rect.fromLTWH(0, 0, 480, 320),
      );
    });
  });
}
