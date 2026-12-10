import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/presentation/widgets/common/middle_click_auto_scroll.dart';

import '../../../helpers/studio_capture_fonts.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);
  tearDown(MiddleClickAutoScroll.stop);

  group('computeMiddleClickAutoScrollVelocity', () {
    test('returns zero within ±14px deadzone and ramps smoothly outside', () {
      expect(computeMiddleClickAutoScrollVelocity(0), 0.0);
      expect(computeMiddleClickAutoScrollVelocity(14.0), 0.0);
      expect(computeMiddleClickAutoScrollVelocity(-14.0), 0.0);

      final gentle = computeMiddleClickAutoScrollVelocity(34.0);
      final medium = computeMiddleClickAutoScrollVelocity(114.0);
      final maxDown = computeMiddleClickAutoScrollVelocity(5000.0);
      final maxUp = computeMiddleClickAutoScrollVelocity(-5000.0);

      expect(gentle, greaterThan(0));
      expect(medium, greaterThan(gentle * 3));
      expect(
        computeMiddleClickAutoScrollVelocity(-114.0),
        closeTo(-medium, 1e-6),
      );
      expect(maxDown, kMiddleClickAutoScrollMaxSpeed);
      expect(maxUp, -kMiddleClickAutoScrollMaxSpeed);
    });
  });

  group('StudioScrollBehavior middle-click auto-scroll', () {
    testWidgets(
      'click-toggle mode scrolls down/up, blocks underlying button click on dismiss, and exits on Escape',
      (tester) async {
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);
        var buttonClicks = 0;

        await tester.pumpWidget(
          MaterialApp(
            scrollBehavior: const StudioScrollBehavior(),
            theme: GeistTheme.dark,
            home: Scaffold(
              body: ListView.builder(
                controller: ctrl,
                itemCount: 80,
                itemBuilder: (_, i) => SizedBox(
                  height: 48,
                  child: TextButton(
                    onPressed: () => buttonClicks++,
                    child: Text('Item $i'),
                  ),
                ),
              ),
            ),
          ),
        );

        final middle = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await middle.addPointer(location: const Offset(300, 300));
        addTearDown(middle.removePointer);
        await tester.pump();

        // Short middle-click press & release inside deadzone -> stays locked active
        await middle.down(const Offset(300, 300));
        await tester.pump();
        await middle.up();
        await tester.pump();

        expect(MiddleClickAutoScroll.isActive, isTrue);
        expect(
          find.byKey(const Key('middle-click-autoscroll-reticle')),
          findsOneWidget,
        );

        // Hover downward 120px below anchor -> scrolls down
        await middle.moveTo(const Offset(300, 420));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        final afterDown = ctrl.offset;
        expect(afterDown, greaterThan(20.0));

        // Hover upward 100px above anchor -> scrolls back up
        await middle.moveTo(const Offset(300, 200));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.offset, lessThan(afterDown));

        // Left-click dismisses autoscroll AND does not trigger TextButton underneath
        await tester.tapAt(const Offset(300, 200));
        await tester.pump();

        expect(MiddleClickAutoScroll.isActive, isFalse);
        expect(
          find.byKey(const Key('middle-click-autoscroll-reticle')),
          findsNothing,
        );
        expect(buttonClicks, 0);

        // Re-activate and verify Escape exits cleanly
        await middle.moveTo(const Offset(300, 300));
        await middle.down(const Offset(300, 300));
        await tester.pump();
        await middle.up();
        await tester.pump();
        expect(MiddleClickAutoScroll.isActive, isTrue);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(MiddleClickAutoScroll.isActive, isFalse);
      },
    );

    testWidgets(
      'hold-and-drag mode scrolls while held outside deadzone and stops immediately on release',
      (tester) async {
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            scrollBehavior: const StudioScrollBehavior(),
            theme: GeistTheme.dark,
            home: Scaffold(
              body: ListView.builder(
                controller: ctrl,
                itemCount: 80,
                itemBuilder: (_, i) => SizedBox(height: 50, child: Text('Row $i')),
              ),
            ),
          ),
        );

        final middle = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await middle.addPointer(location: const Offset(250, 200));
        addTearDown(middle.removePointer);
        await tester.pump();

        await middle.down(const Offset(250, 200));
        await tester.pump();
        await middle.moveTo(const Offset(250, 340));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        expect(MiddleClickAutoScroll.isActive, isTrue);
        expect(ctrl.offset, greaterThan(20.0));

        // Releasing middle button after dragging outside deadzone exits immediately
        await middle.up();
        await tester.pump();
        expect(MiddleClickAutoScroll.isActive, isFalse);
      },
    );

    testWidgets(
      'works even when ScrollConfiguration disables scrollbars (e.g. gallery/settings)',
      (tester) async {
        final ctrl = ScrollController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            scrollBehavior: const StudioScrollBehavior(),
            theme: GeistTheme.dark,
            home: Scaffold(
              body: Builder(
                builder: (context) => ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: ListView.builder(
                    controller: ctrl,
                    itemCount: 60,
                    itemBuilder: (_, i) => SizedBox(
                      height: 44,
                      child: Text('Gallery row $i'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final middle = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await middle.addPointer(location: const Offset(200, 200));
        addTearDown(middle.removePointer);
        await middle.down(const Offset(200, 200));
        await tester.pump();
        await middle.up();
        await tester.pump();

        expect(MiddleClickAutoScroll.isActive, isTrue);
        await middle.moveTo(const Offset(200, 320));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.offset, greaterThan(10.0));
      },
    );

    testWidgets(
      'respects MiddleClickAutoScrollScope.disabled and non-overflowing nested scrollables',
      (tester) async {
        final outerCtrl = ScrollController();
        addTearDown(outerCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            scrollBehavior: const StudioScrollBehavior(),
            theme: GeistTheme.dark,
            home: Scaffold(
              body: ListView(
                controller: outerCtrl,
                children: [
                  const MiddleClickAutoScrollScope.disabled(
                    child: SizedBox(
                      key: Key('disabled-canvas'),
                      height: 160,
                      child: Center(child: Text('Canvas')),
                    ),
                  ),
                  SizedBox(
                    key: const Key('short-inner'),
                    height: 120,
                    child: ListView(
                      children: const [
                        SizedBox(height: 40, child: Text('Short')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2400),
                ],
              ),
            ),
          ),
        );

        final middle = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );

        // 1. Middle-click inside disabled canvas does NOT activate autoscroll
        final canvasCenter = tester.getCenter(
          find.byKey(const Key('disabled-canvas')),
        );
        await middle.addPointer(location: canvasCenter);
        addTearDown(middle.removePointer);
        await middle.down(canvasCenter);
        await tester.pump();
        await middle.up();
        await tester.pump();
        expect(MiddleClickAutoScroll.isActive, isFalse);

        // 2. Middle-click inside non-overflowing inner list bubbles to outer ListView
        final innerCenter = tester.getCenter(
          find.byKey(const Key('short-inner')),
        );
        await middle.moveTo(innerCenter);
        await middle.down(innerCenter);
        await tester.pump();
        await middle.up();
        await tester.pump();
        expect(MiddleClickAutoScroll.isActive, isTrue);

        await middle.moveTo(innerCenter + const Offset(0, 120));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 50));
        expect(outerCtrl.offset, greaterThan(10.0));
      },
    );

    testWidgets(
      'positions Style C reticle accurately under UiScale and captures Dark & Light QC PNGs',
      (tester) async {
        tester.view.physicalSize = const Size(960, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final qcPath = Platform.environment['AUTOSCROLL_QC_DIR'];
        final qcDir = (qcPath != null && qcPath.isNotEmpty)
            ? Directory(qcPath)
            : null;

        for (final dark in [true, false]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundaryKey,
              child: MaterialApp(
                key: ValueKey('autoscroll-qc-$dark'),
                scrollBehavior: const StudioScrollBehavior(),
                theme: dark ? GeistTheme.dark : GeistTheme.light,
                builder: (_, child) => UiScale(
                  scale: 1.25,
                  child: child ?? const SizedBox.shrink(),
                ),
                home: Scaffold(
                  body: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 48,
                      vertical: 28,
                    ),
                    itemCount: 30,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        '第 ${i + 1} 段 · 凌晨两点十七分，雾港的雾涨到了六楼窗台，电梯面板最上面多了一块黄铜门牌。',
                        style: const TextStyle(fontSize: 15, height: 1.75),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final middle = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kMiddleMouseButton,
          );
          const clickPhysical = Offset(480, 260);
          await middle.addPointer(location: clickPhysical);
          await middle.down(clickPhysical);
          await tester.pump();
          await middle.up();
          await tester.pump(const Duration(milliseconds: 140));

          expect(MiddleClickAutoScroll.isActive, isTrue);

          // Move below anchor so downward arrow highlights
          await middle.moveTo(const Offset(480, 390));
          await tester.pump(const Duration(milliseconds: 16));
          await tester.pump(const Duration(milliseconds: 32));

          final reticleCenter = tester.getCenter(
            find.byKey(const Key('middle-click-autoscroll-reticle')),
          );
          expect(reticleCenter.dx, closeTo(clickPhysical.dx, 1.5));
          expect(reticleCenter.dy, closeTo(clickPhysical.dy, 1.5));

          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final data = await img.toByteData(format: ui.ImageByteFormat.png);
              await File(
                '${qcDir.path}/autoscroll-style-c-${dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(data!.buffer.asUint8List());
            });
          }

          MiddleClickAutoScroll.stop();
          await middle.removePointer();
          await tester.pump();
        }
      },
    );
  });
}
