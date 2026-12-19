import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/game_project.dart';

void main() {
  group('GameNodeEngine model & serialization', () {
    test('all 4 flagship samples encode/decode losslessly and pass diagnostics', () {
      final samples = [
        GameNodeSamples.sakuraPlatform(),
        GameNodeSamples.frostportTactics(),
        GameNodeSamples.floor13Logbook(),
        GameNodeSamples.moontideCaravan(),
      ];

      for (final sample in samples) {
        expect(sample.playable, isTrue, reason: '${sample.title} playable');
        final report = GameNodeDiagnostics.analyze(sample);
        expect(
          report.canPublish,
          isTrue,
          reason:
              '${sample.title} diagnostics errors: ${report.items.where((i) => i.level == GameDiagnosticLevel.error).map((i) => i.detail).toList()}',
        );

        final encoded = sample.encode(draft: true);
        final decoded = GameProject.decode(encoded);
        expect(decoded.id, sample.id);
        expect(decoded.title, sample.title);
        expect(decoded.nodeEngine, isNotNull);
        expect(decoded.nodeEngine!.genre, sample.nodeEngine!.genre);
        expect(
          decoded.nodeEngine!.graph.nodes.length,
          sample.nodeEngine!.graph.nodes.length,
        );
        expect(
          decoded.nodeEngine!.graph.edges.length,
          sample.nodeEngine!.graph.edges.length,
        );
        expect(decoded.playable, isTrue);

        final inspect = GameInspection(decoded);
        expect(inspect.blockers, isEmpty);

        // Published WorkLibrary playback (GameSession.preview) must never null-crash
        final previewSession = GameSession.preview(decoded);
        expect(previewSession.at(previewSession.head).name, decoded.title);
      }
    });

    test('graph enforces strict port dtypes and packs drillable subgraphs', () {
      final graph = GameNodeGraph(
        nodes: [
          GameGraphNode(id: 'a', kind: NodePrimitiveKind.input, title: 'In'),
          GameGraphNode(id: 'b', kind: NodePrimitiveKind.branch, title: 'Br'),
          GameGraphNode(id: 'c', kind: NodePrimitiveKind.state, title: 'St'),
        ],
      );

      // Valid exec -> exec
      expect(
        graph.canConnect(
          fromNode: 'a',
          fromPort: 'exec',
          toNode: 'b',
          toPort: 'exec',
        ),
        isTrue,
      );
      final e1 = graph.connect(
        fromNode: 'a',
        fromPort: 'exec',
        toNode: 'b',
        toPort: 'exec',
      );
      expect(e1, isNotNull);

      // Duplicate rejected
      expect(
        graph.connect(
          fromNode: 'a',
          fromPort: 'exec',
          toNode: 'b',
          toPort: 'exec',
        ),
        isNull,
      );

      // Type mismatch rejected: exec -> state
      expect(
        graph.canConnect(
          fromNode: 'a',
          fromPort: 'exec',
          toNode: 'b',
          toPort: 'state',
        ),
        isFalse,
      );

      // Self-loop rejected
      expect(
        graph.canConnect(
          fromNode: 'b',
          fromPort: 'true',
          toNode: 'b',
          toPort: 'exec',
        ),
        isFalse,
      );

      // Valid state -> state
      expect(
        graph.connect(
          fromNode: 'c',
          fromPort: 'read',
          toNode: 'b',
          toPort: 'state',
        ),
        isNotNull,
      );

      // Pack subgraph
      final packed = graph.packSubgraph(
        name: '判定模块',
        genre: 'Galgame',
        nodeIds: ['a', 'b'],
      );
      expect(packed.node.kind, NodePrimitiveKind.subgraph);
      expect(packed.node.internal, isNotNull);
      expect(packed.node.internal!.nodes.length, 2);
      expect(packed.node.internal!.edges.length, 1);

      // Disconnect & remove node
      expect(graph.disconnect(e1!.id), isTrue);
      expect(graph.removeNode(packed.node.id), isTrue);
    });
  });

  group('GameNodeSession multi-genre deterministic runtimes', () {
    test('Galgame full run: JS hook, 60fps QTE commit, true ending, Q.Save & worldline branch', () {
      final project = GameNodeSamples.sakuraPlatform();
      final session = GameNodeSession(project);

      expect(session.currentGalLine?.id, 'L01');
      final rootWl = project.nodeEngine!.currentWorldlineId;
      expect(rootWl, isNotEmpty);

      session.galAdvance();
      expect(session.currentGalLine?.id, 'L02');

      // Quick save at L02
      session.galQuickSave();

      // Choose warm route (delta affinity +12, plus JS hook +2 => 56 + 14 = 70)
      expect(session.galChoose(0), isTrue);
      expect(session.currentGalLine?.id, 'L03');
      expect(session.galResources['affinity'], 70);

      // Advance triggers local 60fps QTE
      session.galAdvance();
      expect(session.galQteActive, isTrue);

      // Resolve QTE hit inside 40..64%
      expect(session.galResolveQte(52.0), isTrue);
      expect(session.galQteActive, isFalse);
      expect(session.galFlags['qte_win'], isTrue);
      expect(session.galResources['affinity'], 80);

      // Proceed to L05 climax and enter True Ending
      session.galAdvance();
      expect(session.currentGalLine?.id, 'L05');
      expect(session.galChoose(0), isTrue);
      expect(session.currentGalLine?.id, 'L06_TRUE');
      expect(project.nodeEngine!.persistent.unlockedCgs, contains('cg_sakura_true'));
      expect(project.nodeEngine!.persistent.endings, contains('真结局 · 樱落同行'));

      // Jump back to earlier worldline and branch to alternative ending
      final l02BranchWl = project.nodeEngine!.worldlines[1].id;
      expect(session.jumpWorldline(l02BranchWl), isTrue);
      expect(session.galLineId, 'L03');

      // Quick load returns to L02 and allows choosing branch 1
      expect(session.galQuickLoad(), isTrue);
      expect(session.galLineId, 'L02');
      expect(session.galChoose(1), isTrue);
      expect(session.galLineId, 'L04');

      // Restart preserves persistent endings & CGs
      session.galRestart();
      expect(session.galLineId, 'L01');
      expect(project.nodeEngine!.persistent.endings, contains('真结局 · 樱落同行'));
    });

    test('SLG 7x5 tactical grid: move, fort income subgraph, blizzard JS hook, and table sync', () {
      final project = GameNodeSamples.frostportTactics();
      final session = GameNodeSession(project);

      // Edit table:units ATK and verify live sync
      final unitTable = project.nodeEngine!.assets.tables
          .firstWhere((t) => t.id == 'table:units');
      unitTable.rows.first.numValue = 19;
      session.syncFromAssetTables();
      expect(session.slgUnits.firstWhere((u) => u.id == 'u_lin').atk, 19);

      // Select ally unit at (2, 0) and move to (2, 1)
      session.slgSelectTile(2, 0);
      expect(session.slgSelectedUnit?.id, 'u_lin');
      final reachable = session.slgReachableTiles(session.slgSelectedUnit!);
      expect(reachable, contains((2, 1)));
      session.slgSelectTile(2, 1);
      final lin = session.slgUnits.firstWhere((u) => u.id == 'u_lin');
      expect((lin.r, lin.c), (2, 1));
      expect(lin.acted, isTrue);

      // End turn triggers fort economy + blizzard JS hook + enemy AI
      final goldBefore = session.slgGold;
      session.slgEndTurn();
      expect(session.slgTurn, 2);
      expect(session.slgGold, greaterThan(goldBefore));
      expect(session.slgBlizzardOn, isTrue);
      expect(lin.acted, isFalse);
    });

    test('AVG mystery: radio dial lock, drawer search, and cross-deduction unlock', () {
      final project = GameNodeSamples.floor13Logbook();
      final session = GameNodeSession(project);

      expect(session.avgDeduce(), isFalse);
      session.avgSetFrequency(96.4);
      expect(session.avgLocked, isTrue);
      expect(session.avgClues, contains('clue_freq'));

      session.avgSearchDrawer();
      expect(session.avgDrawerSearched, isTrue);
      expect(session.avgClues, contains('clue_key'));

      expect(session.avgDeduce(), isTrue);
      expect(session.avgTruthUnlocked, isTrue);
      expect(project.nodeEngine!.persistent.unlockedCgs, contains('cg_avg_truth'));
    });

    test('TRPG caravan: staged ActionDeck cards boost TextDiceEngine win probability and resolve deterministically', () {
      final project = GameNodeSamples.moontideCaravan();
      final session = GameNodeSession(project);

      final baseProb = session.trpgWinProbability;
      expect(session.trpgToggleStageCard('card_compass'), isTrue);
      expect(session.trpgToggleStageCard('card_bribe'), isTrue);
      expect(session.trpgWinProbability, greaterThan(baseProb));

      // Buy shop relic
      expect(session.trpgBuyItem('shop_crystal'), isTrue);
      expect(session.trpgCardById('shop_crystal')!.owned, isTrue);

      final result = session.trpgRollCheck();
      expect(result, isNotNull);
      expect(session.trpgStagedCardIds, isEmpty);
      expect(session.trpgLastRoll, isNotNull);
    });
  });

  group('Diagnostics, worldbook matching & legacy upgrade', () {
    test('static diagnostics detects missing entry, bad JS brackets, and dangling links', () {
      final broken = GameNodeSamples.blankNodeProject('测试错误');
      broken.nodeEngine!.graph.nodes.removeWhere(
        (n) => n.kind == NodePrimitiveKind.input,
      );
      broken.nodeEngine!.graph.nodes.add(
        GameGraphNode(
          id: 'bad_js',
          kind: NodePrimitiveKind.script,
          title: '损坏脚本',
          code: 'function run(ctx) { return { broken: [1, 2 }; }',
        ),
      );
      broken.nodeEngine!.assets.scriptLines.first.choices.add(
        GameScriptChoice(label: '悬空', nextLineId: 'MISSING_LINE'),
      );

      final report = GameNodeDiagnostics.analyze(broken);
      expect(report.canPublish, isFalse);
      expect(report.errorCount, greaterThanOrEqualTo(3));
    });

    test('worldbook live keyword matcher triggers constant and matching entries', () {
      final project = GameNodeSamples.sakuraPlatform();
      final hits = GameWorldMatcher.match(project.world, '我们在临海站台等末班电车');
      expect(hits.map((e) => e.id), containsAll(['lore_station', 'lore_tone']));
      expect(hits.map((e) => e.id), isNot(contains('lore_ticket')));
    });

    test('legacy wof-game/1 project upgrades cleanly without erasing legacy fields', () {
      final legacy = GameProject.blank('旧版十三楼');
      legacy.stats.add(GameStat(id: 'sanity', name: '理智', initial: 80));
      final s1 = legacy.addScene('序章')..body = '雨水敲打窗玻璃。';
      final s2 = legacy.addScene('结局')..body = '天亮了。';
      s1.choices.add(SceneChoice(label: '等到黎明', target: s2.id));

      expect(legacy.nodeEngine, isNull);
      final upgraded = GameNodeSamples.upgradeLegacyProject(legacy);
      expect(legacy.nodeEngine, same(upgraded));
      expect(legacy.scenes.length, 2);
      expect(upgraded.assets.scriptLines.length, 2);
      expect(upgraded.initialResources['sanity'], 80);
      expect(GameNodeDiagnostics.analyze(legacy).canPublish, isTrue);
    });
  });
}
