import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_window_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_provider.dart';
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
  Widget build(BuildContext context) => const SizedBox(
    key: Key('tracked-text-page'),
    child: Text('text-page'),
  );
}

void main() {
  testWidgets(
    'TextAgentDockHost preserves child state across toggle and grows/restores window bounds',
    (tester) async {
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
