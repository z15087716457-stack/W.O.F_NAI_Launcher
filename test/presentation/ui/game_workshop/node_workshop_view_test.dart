import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/design_contract.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/game_workshop_view.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/node_workshop_pages.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/scene_player.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/trial_desk.dart';

import '../../../helpers/uiux_frontend_capture.dart';

Widget _buildWorkshopHarness({
  required List<GameProject> projects,
  required Directory tempDir,
  bool dark = true,
  String? initial,
}) {
  final meter = ValueNotifier<GameMeter>((
    grant: null,
    remaining: 0,
    active: 0,
    sent: 0,
    failed: 0,
    tokens: 0,
  ));
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: dark ? GeistTheme.dark : GeistTheme.light,
    home: Builder(
      builder: (ctx) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
        child: Scaffold(
          body: GameWorkshopView(
            key: ValueKey('${projects.first.id}-${dark ? "dark" : "light"}'),
            projects: projects,
          initial: initial ?? projects.first.id,
          unreadable: const [],
          storage: WorkshopStorage(
            files: (p) {
              final d = Directory('${tempDir.path}/${p.id}');
              if (!d.existsSync()) d.createSync(recursive: true);
              return d;
            },
            recycle: (_) => true,
            restore: (_) => null,
            recycled: () => const [],
            reveal: (_) {},
            pick: () async => const [],
            split: 0.42,
            setSplit: (_) {},
            pageOrder: (_) => const [],
            setPageOrder: (_, _) {},
          ),
          trials: TrialDesk(
            all: (_) => const [],
            load: (_, _) => null,
            save: (_) {},
            updates: const Stream<GameTrial>.empty(),
            reports: (_) => const [],
            capture: (_) async => 'art_stub',
            inspect: (p) => GameInspection(p).toJson(),
            run: (_, _) => (
              result: Future<Map<String, dynamic>>.value(const {}),
              cancel: () {},
            ),
            contact: (_, _) async {},
          ),
          designer: WorkshopDesigner(
            attach: (_) {},
            sidebar: (_, _, _, _) => const SizedBox.shrink(),
            models: () async => (models: const <DesignModel>[], selected: null),
            team: (_) => (meter: meter, authorize: (_) {}),
            configure: () {},
            create: (_, _) async {},
            references: () async => const [],
            latest: (_) => null,
            undo: (_, _) => null,
            examples: const [],
            templates: () => const [],
            saveTemplate: (_) {},
            removeTemplate: (_) {},
            baseTokens: 0,
          ),
          surface: ({
            required script,
            required settings,
            required state,
            required commit,
            chooseArtwork,
            trial,
          }) => const SizedBox.shrink(),
          importFile: () async => null,
          exportFile: (_) {},
          select: (_) {},
          save: (_) => true,
          isGameListed: (_) => false,
          publish: (_) => null,
          share: (_) async => true,
          attach: () async => null,
          artwork: (_) => const AssetImage('assets/works/sea.png'),
        ),
      ),
    ),
    ),
  );
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('wof_node_workshop_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets('Galgame sample renders V5 shell in Dark & Light themes and navigates all rail pages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    for (final dark in const [true, false]) {
      final gal = GameNodeSamples.sakuraPlatform();
      await tester.pumpWidget(
        _buildWorkshopHarness(projects: [gal], tempDir: tempDir, dark: dark),
      );
      await tester.pumpAndSettle();

      expect(find.text('樱落站台 · 末班电车'), findsWidgets);
      expect(find.byKey(const ValueKey('node-rail-create')), findsOneWidget);
      expect(find.byKey(const ValueKey('node-rail-assetChars')), findsOneWidget);
      expect(find.byKey(const ValueKey('node-rail-assetWorld')), findsOneWidget);
      expect(uiuxOverflowDetails(tester), isEmpty);

      // Walk through all disciplined V5 left-rail pages (dark mode full sweep)
      if (dark) {
        final pages = [
          NodeWorkshopPage.graph,
          NodeWorkshopPage.stage,
          NodeWorkshopPage.state,
          NodeWorkshopPage.subgraphs,
          NodeWorkshopPage.assetChars,
          NodeWorkshopPage.assetScenes,
          NodeWorkshopPage.assetScripts,
          NodeWorkshopPage.assetTables,
          NodeWorkshopPage.assetMedia,
          NodeWorkshopPage.assetWorld,
          NodeWorkshopPage.worldline,
          NodeWorkshopPage.overview,
        ];
        for (final pg in pages) {
          final btn = find.byKey(ValueKey('node-rail-${pg.id}'));
          await tester.ensureVisible(btn);
          await tester.tap(btn);
          await tester.pumpAndSettle();
          expect(
            uiuxOverflowDetails(tester),
            isEmpty,
            reason: 'Overflow detected on page ${pg.id}',
          );
        }

        // Footer diagnostics & collab
        await tester.tap(find.byKey(const ValueKey('node-footer-diagnostics')));
        await tester.pumpAndSettle();
        expect(find.text('可以发布'), findsOneWidget);
        expect(uiuxOverflowDetails(tester), isEmpty);

        await tester.tap(find.byKey(const ValueKey('node-footer-collab')));
        await tester.pumpAndSettle();
        expect(uiuxOverflowDetails(tester), isEmpty);
      }
    }
  });

  testWidgets('Node graph drills into Subgraph, returns via breadcrumb, and toggles split live view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final gal = GameNodeSamples.sakuraPlatform();
    await tester.pumpWidget(
      _buildWorkshopHarness(projects: [gal], tempDir: tempDir),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('node-rail-graph')));
    await tester.pumpAndSettle();

    // Select subgraph node `n_sg_gal` and drill into it
    await tester.tap(find.byKey(const ValueKey('graph-node-n_sg_gal')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inspector-drill-subgraph')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('graph-exit-subgraph')), findsOneWidget);
    expect(find.byKey(const ValueKey('graph-node-ig_1')), findsOneWidget);

    // Return to root graph via breadcrumb click (`节点画布`)
    await tester.tap(find.byKey(const Key('graph-breadcrumb-root')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('graph-exit-subgraph')), findsNothing);
    expect(find.byKey(const ValueKey('graph-node-n_in')), findsOneWidget);

    // Toggle `联调` live split mode and verify auto-fit without overflow
    await tester.tap(find.text('联调'));
    await tester.pumpAndSettle();
    expect(find.textContaining('实时联调预览'), findsOneWidget);
    expect(uiuxOverflowDetails(tester), isEmpty);
  });

  testWidgets('Galgame QTE commit + Worldline OrbitMap jump work end-to-end', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final gal = GameNodeSamples.sakuraPlatform();
    await tester.pumpWidget(
      _buildWorkshopHarness(projects: [gal], tempDir: tempDir),
    );
    await tester.pumpAndSettle();

    // Jump directly to L03 via filmstrip (which has triggerQte = true)
    await tester.tap(find.byKey(const ValueKey('filmstrip-L03')));
    await tester.pumpAndSettle();

    // Click dialogue area to trigger local 60fps QTE
    await tester.tap(find.textContaining('点击继续'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('gal-qte-commit')), findsOneWidget);

    // Commit QTE transaction (stops ticker cleanly!)
    await tester.tap(find.byKey(const Key('gal-qte-commit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gal-qte-commit')), findsNothing);

    // Open Worldlines (OrbitMap) and jump back
    final wlRail = find.byKey(const ValueKey('node-rail-worldline'));
    await tester.ensureVisible(wlRail);
    await tester.tap(wlRail);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('worldline-jump-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('worldline-jump-btn')));
    await tester.pumpAndSettle();
    expect(uiuxOverflowDetails(tester), isEmpty);
  });

  testWidgets('SLG, AVG, and TRPG samples run interactively in Creative Desk with zero overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // 1. SLG
    final slg = GameNodeSamples.frostportTactics();
    await tester.pumpWidget(
      _buildWorkshopHarness(projects: [slg], tempDir: tempDir),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('slg-end-turn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('slg-end-turn')));
    await tester.pumpAndSettle();
    expect(find.text('第 2 回合'), findsOneWidget);
    expect(uiuxOverflowDetails(tester), isEmpty);

    // 2. AVG
    final avg = GameNodeSamples.floor13Logbook();
    await tester.pumpWidget(
      _buildWorkshopHarness(projects: [avg], tempDir: tempDir),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('avg-search-drawer')));
    await tester.pumpAndSettle();
    expect(find.text('已搜查抽屉'), findsOneWidget);
    expect(uiuxOverflowDetails(tester), isEmpty);

    // 3. TRPG
    final trpg = GameNodeSamples.moontideCaravan();
    await tester.pumpWidget(
      _buildWorkshopHarness(projects: [trpg], tempDir: tempDir),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trpg-card-card_compass')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('trpg-roll-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('投出'), findsOneWidget);
    expect(uiuxOverflowDetails(tester), isEmpty);
  });

  testWidgets('Legacy wof-game/1 project renders normally and upgrades losslessly in 1 click', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final legacy = GameProject.blank('旧版规则怪谈');
    final s1 = legacy.addScene('序章')..body = '走廊的灯闪了一下。';
    final s2 = legacy.addScene('结局')..body = '天亮了。';
    s1.choices.add(SceneChoice(label: '推门', target: s2.id));

    await tester.pumpWidget(
      _buildWorkshopHarness(projects: [legacy], tempDir: tempDir),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('legacy-upgrade-node-engine')), findsOneWidget);
    await tester.tap(find.byKey(const Key('legacy-upgrade-node-engine')));
    await tester.pumpAndSettle();

    expect(legacy.nodeEngine, isNotNull);
    expect(find.byKey(const ValueKey('node-rail-create')), findsOneWidget);
    expect(find.byKey(const ValueKey('node-rail-graph')), findsOneWidget);
    expect(uiuxOverflowDetails(tester), isEmpty);
  });

  testWidgets('Published wof-game/2 sample plays cleanly inside WorkLibrary ScenePlayer & narrow window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(840, 680);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // 1. Published work played via ScenePlayer (same path as WorkLibraryView)
    final published = GameProject.decode(GameNodeSamples.sakuraPlatform().encode());
    final run = GameSession.preview(published);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: GeistTheme.dark,
        home: Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
            child: Scaffold(
              body: ScenePlayer(
                session: run,
                artwork: (_) => const AssetImage('assets/works/sea.png'),
                surface: ({
                  required script,
                  required settings,
                  required state,
                  required commit,
                  chooseArtwork,
                  trial,
                }) => const SizedBox.shrink(),
                onExit: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('23 点 47 分'), findsOneWidget);
    expect(uiuxOverflowDetails(tester), isEmpty);

    // 2. Narrow window GameWorkshopView (840x680) has zero layout overflows
    final trpg = GameNodeSamples.moontideCaravan();
    await tester.pumpWidget(
      _buildWorkshopHarness(projects: [trpg], tempDir: tempDir),
    );
    await tester.pumpAndSettle();
    expect(uiuxOverflowDetails(tester), isEmpty);
  });
}
