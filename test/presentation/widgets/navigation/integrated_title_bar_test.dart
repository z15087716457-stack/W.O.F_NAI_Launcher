import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/wiring/text_studio_wiring.dart';
import 'package:nai_launcher/presentation/widgets/navigation/integrated_title_bar.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.nailauncher/titlebar');
  const windows = MethodChannel('window_manager');
  final calls = <MethodCall>[];
  final windowCalls = <String>[];
  var maximized = false;
  setUp(() {
    calls.clear();
    windowCalls.clear();
    maximized = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    messenger.setMockMethodCallHandler(windows, (call) async {
      windowCalls.add(call.method);
      if (call.method == 'isMaximized') return maximized;
      if (call.method == 'isFullScreen') return false;
      if (call.method == 'maximize') maximized = true;
      if (call.method == 'unmaximize') maximized = false;
      return null;
    });
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(windows, null);
  });
  Widget host(
    Widget child, {
    bool immersive = false,
    VoidCallback? toggle,
    Widget? languageButton,
    double scale = 1,
  }) => MaterialApp(
    builder: (_, child) => UiScale(scale: scale, child: child!),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: IntegratedTitleBarShell(
      immersive: immersive,
      onToggleTheme: toggle,
      entryLanguageButton: languageButton,
      child: child,
    ),
  );

  testWidgets('native caption exclusion follows interface scale', (t) async {
    for (final scale in [.8, 1.3, 1.5]) {
      await t.pumpWidget(
        host(const Scaffold(), immersive: true, toggle: () {}, scale: scale),
      );
      await t.pumpAndSettle();
      expect(
        (calls.last.arguments as Map)['barHeight'],
        closeTo(36 * scale, .001),
      );
      expect(
        (calls.last.arguments as Map)['reservedRight'],
        closeTo(187 * scale, .001),
      );
      expect(
        t.getRect(find.byKey(const Key('window-caption-controls'))).width,
        closeTo(187 * scale, .001),
      );
      await t.tap(find.byIcon(Icons.remove));
      expect(windowCalls.last, 'minimize');
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'content starts at zero; caption buttons stay fixed and callable',
    (tester) async {
      await tester.pumpWidget(host(const Scaffold(key: Key('page'))));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const Key('page'))), Offset.zero);
      expect(find.text('NAI Studio'), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(
        tester.getTopRight(find.byKey(const Key('window-caption-controls'))).dx,
        800,
      );
      expect((calls.last.arguments as Map)['barHeight'], 0);
      await tester.tap(find.byIcon(Icons.remove));
      await tester.tap(find.byIcon(Icons.crop_square));
      await tester.tap(find.byIcon(Icons.close));
      expect(windowCalls, containsAll(['minimize', 'maximize', 'close']));
      await tester.pumpWidget(const SizedBox());
      expect(calls.last.method, 'clear');
    },
  );

  testWidgets('文字工作台的窗口按钮跟随右上角首行，分隔线下可以点到正文', (t) async {
    var bodyTaps = 0;
    final controls = find.byKey(const Key('window-caption-controls'));
    Future<void> show(
      TextStudioSubPage page, {
      bool pi = false,
      bool agent = false,
      double inherited = 62,
    }) async {
      await t.pumpWidget(
        MaterialApp(
          home: IntegratedTitleBarShell(
            deferToRoute: true,
            captionHeight: inherited,
            child: textStudioWindow(
              page: page,
              writingPi: pi,
              agentOpen: agent,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => bodyTaps++,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    for (final inherited in [36.0, 61.0, 62.0]) {
      await show(TextStudioSubPage.writing, pi: true, inherited: inherited);
      expect(t.getRect(controls), const Rect.fromLTWH(662, 0, 138, 45));
    }
    windowCalls.clear();
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    for (final icon in [Icons.remove, Icons.crop_square, Icons.close]) {
      final center = t.getCenter(find.byIcon(icon));
      expect(center.dy, 22.5);
      await mouse.moveTo(center);
      await t.pump(const Duration(milliseconds: 450));
      final tip = find.descendant(of: controls, matching: find.byType(Text));
      expect(t.getRect(tip).right, lessThanOrEqualTo(800));
      await mouse.moveTo(Offset(center.dx, 51));
      await t.pump();
      expect(tip, findsNothing);
      await t.tapAt(Offset(center.dx, 51));
      await t.tapAt(Offset(center.dx, 44));
      await t.pump();
    }
    await mouse.removePointer();
    expect(bodyTaps, 3);
    expect(windowCalls, ['minimize', 'maximize', 'close']);

    await show(TextStudioSubPage.writing, pi: true, agent: true);
    expect(t.getSize(controls).height, 46);
    await show(TextStudioSubPage.statistics, agent: true);
    expect(t.getSize(controls).height, 57);
    await show(TextStudioSubPage.stories);
    expect(t.getSize(controls).height, 43);
    await show(TextStudioSubPage.writing);
    expect(t.getSize(controls).height, 43);
    await show(TextStudioSubPage.lorebook);
    expect(t.getSize(controls).height, WindowChromeScope.height);
    await show(TextStudioSubPage.characters);
    expect(t.getSize(controls).height, WindowChromeScope.height);
  });

  testWidgets('entry has native drag area; workspace clears it on transition', (
    tester,
  ) async {
    var toggles = 0;
    await tester.pumpWidget(
      host(const Scaffold(), immersive: true, toggle: () => toggles++),
    );
    await tester.pumpAndSettle();
    expect((calls.last.arguments as Map)['barHeight'], 36);
    expect((calls.last.arguments as Map)['reservedRight'], 187);
    await tester.tap(find.byKey(const Key('brand_appearance_toggle')));
    expect(toggles, 1);
    await tester.pumpWidget(host(const Scaffold()));
    await tester.pumpAndSettle();
    expect((calls.last.arguments as Map)['barHeight'], 0);
    expect(find.byKey(const Key('brand_appearance_toggle')), findsNothing);
  });

  testWidgets(
    'entry language control joins the native client area and stays out of workspace',
    (tester) async {
      var selections = 0;
      final languageButton = GestureDetector(
        key: const Key('test-language-button'),
        behavior: HitTestBehavior.opaque,
        onTap: () => selections++,
        child: const Icon(Icons.language),
      );
      await tester.pumpWidget(
        host(
          const Scaffold(),
          immersive: true,
          toggle: () {},
          languageButton: languageButton,
        ),
      );
      await tester.pumpAndSettle();
      expect((calls.last.arguments as Map)['barHeight'], 36);
      expect((calls.last.arguments as Map)['reservedRight'], 227);
      final languageRect = tester.getRect(
        find.byKey(const Key('test-language-button')),
      );
      final themeRect = tester.getRect(
        find.byKey(const Key('brand_appearance_toggle')),
      );
      expect(languageRect.width, 40);
      expect(languageRect.right, themeRect.left);
      await tester.tap(find.byKey(const Key('test-language-button')));
      expect(selections, 1);
      expect(windowCalls, isNot(contains('startDragging')));
      await tester.pumpWidget(
        host(const Scaffold(), languageButton: languageButton),
      );
      await tester.pumpAndSettle();
      expect((calls.last.arguments as Map)['barHeight'], 0);
      expect((calls.last.arguments as Map)['reservedRight'], 138);
      expect(find.byKey(const Key('test-language-button')), findsNothing);
      await tester.pumpWidget(
        host(const Scaffold(), immersive: true, toggle: () {}),
      );
      await tester.pumpAndSettle();
      expect((calls.last.arguments as Map)['reservedRight'], 187);
      await tester.pumpWidget(
        host(
          const Scaffold(),
          immersive: true,
          toggle: () {},
          languageButton: languageButton,
        ),
      );
      await tester.pumpAndSettle();
      expect((calls.last.arguments as Map)['reservedRight'], 227);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final width in [400.0, 1000.0]) {
    testWidgets(
      'header avoids captions at $width; controls and drag area are independent',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var taps = 0;
        await tester.pumpWidget(
          host(
            Scaffold(
              body: Column(
                children: [
                  WindowHeader(
                    child: SizedBox(
                      height: 56,
                      child: Row(
                        children: [
                          const Expanded(child: TextField(key: Key('search'))),
                          IconButton(
                            key: const Key('action'),
                            onPressed: () => taps++,
                            icon: const Icon(Icons.add),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Expanded(child: SizedBox()),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final action = tester.getRect(find.byKey(const Key('action')));
        final captions = tester.getRect(
          find.byKey(const Key('window-caption-controls')),
        );
        expect(action.overlaps(captions), isFalse);
        await tester.tap(find.byKey(const Key('action')));
        expect(taps, 1);
        await tester.enterText(
          find.byKey(const Key('search')),
          'keep this draft',
        );
        final drag = find.byType(WindowDragArea);
        await tester.drag(drag, const Offset(-32, 20));
        await tester.pumpAndSettle();
        expect(windowCalls, contains('startDragging'));
        windowCalls.clear();
        await tester.tap(drag);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tap(drag);
        await tester.pumpAndSettle();
        expect(windowCalls, contains('maximize'));
        expect(find.text('keep this draft'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final width in [400.0, 600.0, 1000.0]) {
    testWidgets('full-height canvas keeps only top toolbar clear at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: IntegratedTitleBarShell(
            accessoryWidth: 88,
            accessory: const SizedBox(),
            child: Scaffold(
              body: Row(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        const Positioned.fill(
                          child: ColoredBox(
                            key: Key('canvas-area'),
                            color: Colors.blue,
                          ),
                        ),
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: WindowSafeTopToolbar(
                              outsideRightWidth: 56,
                              child: SizedBox(
                                width: 300,
                                height: 40,
                                child: TextButton(
                                  key: const Key('canvas-top-tool'),
                                  onPressed: () => taps++,
                                  child: const Text('tool'),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final canvas = tester.getRect(find.byKey(const Key('canvas-area')));
      final tool = tester.getRect(find.byKey(const Key('canvas-top-tool')));
      expect(canvas.top, 0);
      expect(canvas.height, 600);
      expect(tool.overlaps(Rect.fromLTWH(width - 226, 0, 226, 36)), isFalse);
      if (width == 1000) {
        expect(tool.top, 16);
        expect(tool.center.dx, canvas.center.dx);
      }
      await tester.tap(find.byKey(const Key('canvas-top-tool')));
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
