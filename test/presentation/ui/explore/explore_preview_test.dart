// 预览模拟器冒烟：用 tool/ui_shell/explore_preview.dart 的模拟器驱动页面，走一遍抽候选 → 收藏 → 删除撤销 → 进化 → 培育，
// 确保预览里的按钮都能点、状态往返不崩。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/explore/explore_fixture_editor.dart';
import 'package:nai_launcher/presentation/ui/explore/explore_page.dart';

import '../../../../tool/ui_shell/explore_preview.dart';
import '../../../helpers/studio_capture_fonts.dart';
import 'explore_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  Future<ExplorePreviewSim> pumpSim(WidgetTester t, ExploreScene scene) async {
    final logs = <String>[];
    final sim = ExplorePreviewSim(log: logs.add)..scene = scene;
    addTearDown(sim.dispose);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1600 - exploreRail, 1000);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      exploreApp(
        ListenableBuilder(
          listenable: sim,
          builder: (context, _) => StyleExplorePage(
            data: sim.data,
            actions: sim.actions,
            editor: (context, parts) => exploreFixtureEditor(context, parts),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return sim;
  }

  testWidgets('连续抽两张候选，最新一张排在同一行左边', (t) async {
    final sim = await pumpSim(t, ExploreScene.empty);
    await tapKey(t, 'explore-onboarding-draw');
    expect(find.byKey(const Key('explore-progress')), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 700));
    }
    await t.pumpAndSettle();
    expect(sim.data.run!.progress, isNull);
    final first = sim.data.run!.candidates.single;
    expect(first.done, isTrue);
    await tapKey(t, 'explore-generate');
    await t.pump(const Duration(milliseconds: 1400));
    await t.pumpAndSettle();
    final second = sim.data.run!.candidates.last;
    expect(second.done, isTrue);
    expect(second.number, first.number + 1);
    final left = t.getTopLeft(find.byKey(Key('explore-card-${second.key}')));
    final right = t.getTopLeft(find.byKey(Key('explore-card-${first.key}')));
    expect(left.dy, right.dy);
    expect(left.dx, lessThan(right.dx));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('收藏、删除撤销、进化、培育一路点下来', (t) async {
    final sim = await pumpSim(t, ExploreScene.main);
    await tapKey(t, 'explore-act-favorite');
    expect(sim.data.run!.candidate('c38')!.favorite, isTrue);

    await tapKey(t, 'explore-inspector-delete');
    expect(sim.data.run!.candidate('c38'), isNull);
    await tapKey(t, 'explore-undo-button');
    expect(sim.data.run!.candidate('c38'), isNotNull);

    await tapKey(t, 'explore-select');
    await tapKey(t, 'explore-card-c37');
    await tapKey(t, 'explore-card-c36');
    await tapKey(t, 'explore-sel-evo');
    await tapKey(t, 'explore-evo-create-generate');
    expect(sim.data.run!.lines, hasLength(3));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 700));
    }
    await t.pumpAndSettle();
    expect(sim.data.run!.lines.last.current.childKeys, hasLength(1));

    await tapKey(t, 'explore-tab-evolution');
    await tapKey(t, 'explore-generate-children');
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 700));
    }
    await t.pumpAndSettle();
    expect(sim.data.run!.lines.last.current.childKeys, hasLength(2));

    final kids = sim.data.run!.lines.last.current.childKeys;
    await tapKey(t, 'explore-kid-check-${kids[0]}');
    await tapKey(t, 'explore-kid-check-${kids[1]}');
    await tapKey(t, 'explore-breed');
    expect(sim.data.run!.lines.last.generations, hasLength(2));
    expect(sim.data.run!.lines.last.current.parents, hasLength(2));
    expect(sim.data.run!.lines.last.current.childKeys, isEmpty);

    await tapKey(t, 'explore-mode-refine');
    await tapKey(t, 'explore-generate-children');
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 700));
    }
    await t.pumpAndSettle();
    expect(sim.data.run!.progress, isNull);
    expect(sim.data.run!.lines.last.current.childKeys, hasLength(1));

    // 展开第 1 代补抽 1 张子代，确认补抽落在第 1 代且不破坏第 2 代。
    await t.ensureVisible(find.byKey(const Key('explore-gen-1')));
    await tapKey(t, 'explore-gen-1');
    await t.ensureVisible(find.byKey(const Key('explore-gen-1-generate')));
    await tapKey(t, 'explore-gen-1-generate');
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 700));
    }
    await t.pumpAndSettle();
    expect(sim.data.run!.progress, isNull);
    expect(sim.data.run!.lines.last.generations.first.childKeys, hasLength(3));
    expect(sim.data.run!.lines.last.current.childKeys, hasLength(1));
    await t.pumpWidget(const SizedBox());
  });
}
