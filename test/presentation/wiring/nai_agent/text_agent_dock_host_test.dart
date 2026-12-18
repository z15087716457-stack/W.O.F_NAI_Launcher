import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_window_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_provider.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/text_agent_dock_host.dart';

class _FakeWindowHost extends NaiAgentWindowHost {
  _FakeWindowHost({
    required this.currentBounds,
    required this.screenWorkArea,
  });

  Rect currentBounds;
  final Rect screenWorkArea;
  final List<Rect> revealedTargets = [];
  final List<Rect> setBoundsCalls = [];

  @override
  Future<Rect> bounds() async => currentBounds;

  @override
  Future<bool> locked() async => false;

  @override
  Future<List<Rect>> workAreas() async => [screenWorkArea];

  @override
  Future<void> setBounds(Rect bounds) async {
    setBoundsCalls.add(bounds);
    currentBounds = bounds;
  }

  @override
  Future<bool> reveal(Rect original, Rect target) async {
    revealedTargets.add(target);
    currentBounds = target;
    return true;
  }
}

class _StateTracker extends StatefulWidget {
  const _StateTracker({required this.onInit, required this.onDispose});

  final VoidCallback onInit;
  final VoidCallback onDispose;

  @override
  State<_StateTracker> createState() => _StateTrackerState();
}

class _StateTrackerState extends State<_StateTracker> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox(key: Key('tracked-text-page'), child: Text('text-page'));
}

void main() {
  for (final floating in [false, true]) {
    testWidgets(
      'TextAgentDockHost preserves state and window bounds (floating grip: $floating)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final host = _FakeWindowHost(
          currentBounds: const Rect.fromLTWH(100, 100, 1200, 800),
          screenWorkArea: const Rect.fromLTWH(0, 0, 2560, 1440),
        );
        var initCount = 0;
        var disposeCount = 0;

        late NaiAgentWindowController windowController;
        final container = ProviderContainer(
          overrides: [
            naiAgentWindowHostProvider.overrideWithValue(host),
            textAgentWindowControllerProvider.overrideWith((ref) {
              windowController = NaiAgentWindowController(
                host: host,
                readSettings: () async => AgentSettings(
                  panelExpanded: ref.read(textAgentDockExpandedProvider),
                  panelWidth: 420,
                ),
                saveExpanded: (expanded) async {
                  ref.read(textAgentDockExpandedProvider.notifier).state =
                      expanded;
                },
              );
              return windowController;
            }),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(
                body: TextAgentDockHost(
                  overlayHandle: floating,
                  child: _StateTracker(
                    onInit: () => initCount++,
                    onDispose: () => disposeCount++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(initCount, 1);
        expect(disposeCount, 0);

        // 展开：触发原生窗口向右扩容，且不卸载重建子页面（保护小水滴动画）
        await tester.runAsync(() => windowController.open());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(host.revealedTargets, hasLength(1));
        expect(host.revealedTargets.single.width, greaterThan(1200));
        expect(initCount, 1);
        expect(disposeCount, 0);

        if (floating) {
          tester.view.physicalSize = host.currentBounds.size;
          await tester.pump();
          final dock = find.byKey(const Key('text-agent-dock'));
          final handle = find.byKey(const Key('text-agent-resize'));
          final page = find.byKey(const Key('tracked-text-page'));
          final left = tester.getTopLeft(dock).dx;
          expect(tester.getTopRight(page).dx, left);
          expect(tester.getCenter(handle).dx, left);
          final grip = find.byKey(const Key('writing-resize-grip'));
          double opacity() => tester
              .widget<AnimatedOpacity>(
                find
                    .ancestor(of: grip, matching: find.byType(AnimatedOpacity))
                    .first,
              )
              .opacity;
          expect(opacity(), 0);
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(tester.getCenter(handle));
          await tester.pump();
          expect(opacity(), 1);
          expect(tester.getSize(grip), const Size(2, 24));
          expect(tester.getSize(handle).width, 12);
          await mouse.moveTo(tester.getCenter(handle) + const Offset(18, 0));
          await tester.pump();
          expect(opacity(), 0);
          await mouse.removePointer();
          await tester.drag(handle, const Offset(-56, 0));
          await tester.pump();
          expect(tester.getTopLeft(dock).dx, lessThan(left));
          expect(tester.getTopRight(page).dx, tester.getTopLeft(dock).dx);
        }

        // 收起：恢复原始窗口宽度，同样不卸载重建子页面
        await tester.runAsync(() => windowController.close());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(host.setBoundsCalls, isNotEmpty);
        expect(host.currentBounds.width, 1200);
        expect(initCount, 1);
        expect(disposeCount, 0);
      },
    );
  }

  testWidgets(
    'TextAgentDockHost shrinks cleanly under UiScale without sticking',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _FakeWindowHost(
        currentBounds: const Rect.fromLTWH(100, 100, 1200, 800),
        screenWorkArea: const Rect.fromLTWH(0, 0, 2560, 1440),
      );
      late NaiAgentWindowController windowController;
      final container = ProviderContainer(
        overrides: [
          naiAgentWindowHostProvider.overrideWithValue(host),
          textAgentWindowControllerProvider.overrideWith((ref) {
            windowController = NaiAgentWindowController(
              host: host,
              readSettings: () async => AgentSettings(
                panelExpanded: ref.read(textAgentDockExpandedProvider),
                panelWidth: 520,
              ),
              saveExpanded: (expanded) async {
                ref.read(textAgentDockExpandedProvider.notifier).state =
                    expanded;
              },
              readUiScale: () => 1.25,
            );
            return windowController;
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: UiScale(
              scale: 1.25,
              child: Scaffold(
                body: TextAgentDockHost(
                  child: SizedBox.expand(key: Key('scaled-text-page')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => windowController.open());
      expect(host.currentBounds.width, closeTo(1200 + 528 * 1.25, 0.01));
      tester.view.physicalSize = host.currentBounds.size;
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('text-agent-reveal'))).width,
        closeTo(528, 0.01),
      );

      // Move window while expanded; closing must keep new position and restore width.
      host.currentBounds = host.currentBounds.shift(const Offset(-40, 20));
      final movedTopLeft = host.currentBounds.topLeft;
      await tester.runAsync(() => windowController.close());
      expect(host.currentBounds.topLeft, movedTopLeft);
      expect(host.currentBounds.width, 1200);
      tester.view.physicalSize = host.currentBounds.size;
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const Key('text-agent-reveal'))).width,
        0,
      );
    },
  );
}
