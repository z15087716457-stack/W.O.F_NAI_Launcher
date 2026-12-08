import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/scene_html_sanitizer.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_scene_forge_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_widgets.dart';

class _SlowFakePiBridge implements TextStoryPiEngineBridge {
  int abortCount = 0;
  int runCount = 0;

  @override
  Future<TextStoryPiTurnResult> runTurn({
    required TextStory story,
    required TextModelOption model,
    required List<TextLorebookEntry> availableLorebooks,
    required String userInputText,
    required bool isOpeningSeed,
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    List<String> pendingEdits = const [],
    bool branchBeforeRun = false,
    String? branchParentEntryId,
    required void Function(TextStoryPiTurnEvent event) onEvent,
  }) async {
    runCount++;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return const TextStoryPiTurnResult(
      text: 'Generated turn prose.',
      thinking: '',
      toolSteps: [],
      sessionFile: '/fake/story.jsonl',
      userEntryId: 'u_1',
      assistantEntryId: 'a_1',
      contextTokens: 3200,
      contextWindow: 1000000,
    );
  }

  @override
  Future<void> abort(String storyId) async {
    abortCount++;
  }

  @override
  Future<void> branchTo({
    required TextStory story,
    required TextModelOption model,
    required String? entryId,
  }) async {}

  @override
  Future<TextStoryPiCompactionResult> compact({
    required TextStory story,
    required TextModelOption model,
    String? instructions,
  }) async => const TextStoryPiCompactionResult(
    entryId: 'c_1',
    parentEntryId: 'a_1',
    summary: 'summary',
    tokensBefore: 1000,
    sessionFile: '/fake/story.jsonl',
  );

  @override
  Future<({String entryId, String? parentEntryId})> updateCompaction({
    required TextStory story,
    required TextModelOption model,
    required String compactionEntryId,
    required String summary,
  }) async => (entryId: 'c_2', parentEntryId: 'a_1');

  @override
  Future<void> syncOptions({
    required TextStory story,
    required TextModelOption model,
  }) async {}

  @override
  Future<void> closeStorySession(String storyId) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('SceneHtmlSanitizer', () {
    test('sanitizeBoardSvg strips dangerous tags/handlers and resolves theme vars', () {
      const dirty = '''
<svg viewBox="0 0 100 100" onload="alert(1)">
  <script>fetch("https://evil.test")</script>
  <foreignObject><div>nope</div></foreignObject>
  <rect width="100" height="100" fill="var(--bg)" stroke="var(--accent)" onclick="evil()"/>
  <a href="javascript:alert(2)"><circle cx="50" cy="50" r="20" fill="var(--ink)"/></a>
</svg>
''';
      final clean = SceneHtmlSanitizer.sanitizeBoardSvg(
        dirty,
        themeVars: const {
          '--bg': '#111214',
          '--accent': '#6366f1',
          '--ink': '#f4f4f6',
        },
      );
      expect(clean, isNotNull);
      expect(clean, contains('<svg'));
      expect(clean, contains('#111214'));
      expect(clean, contains('#6366f1'));
      expect(clean, contains('#f4f4f6'));
      expect(clean, isNot(contains('<script')));
      expect(clean, isNot(contains('foreignObject')));
      expect(clean, isNot(contains('onload')));
      expect(clean, isNot(contains('onclick')));
      expect(clean, isNot(contains('javascript:')));
    });

    test('validateSceneHtml blocks external URLs, network APIs, storage, and unbalanced tags', () {
      const badHtml = '''
<div id="app"></div>
<script src="https://cdn.example.com/lib.js"></script>
<script>
  fetch("https://api.example.com");
  localStorage.setItem("a", "b");
  window.open("https://example.com");
</script>
''';
      final res = SceneHtmlSanitizer.validateSceneHtml(badHtml);
      expect(res.ok, isFalse);
      expect(res.errors.length, greaterThanOrEqualTo(3));

      final unbalanced = SceneHtmlSanitizer.validateSceneHtml(
        '<div id="a"></div><script>const x = 1;',
      );
      expect(unbalanced.ok, isFalse);
    });

    test('validateSceneHtml accepts offline Canvas/SVG micro-scene and wraps strict CSP + storyHost SDK', () {
      const goodHtml = '''
<style>body{background:var(--bg);color:var(--ink);}</style>
<canvas id="c"></canvas>
<button id="go">Go</button>
<script>
  storyHost.onState(s => { document.getElementById('go').textContent = s.location || 'Go'; });
  document.getElementById('go').onclick = () => storyHost.sendAction('走入钟楼', 'do');
</script>
''';
      final res = SceneHtmlSanitizer.validateSceneHtml(goodHtml);
      expect(res.ok, isTrue, reason: res.errors.join('; '));

      final doc = SceneHtmlSanitizer.buildSandboxedSceneDocument(
        html: res.sanitizedHtml,
        initialState: const {'location': 'clocktower', 'floor': 2},
        cssVars: const {'--bg': '#0c0d0f', '--accent': '#7c8cff'},
        dark: true,
        generating: false,
        paused: false,
      );
      expect(doc, contains('Content-Security-Policy'));
      expect(doc, contains("connect-src 'none'"));
      expect(doc, contains('window.storyHost'));
      expect(doc, contains('__storyHostPushState'));
      expect(doc, contains('--accent: #7c8cff'));
      expect(doc, contains('"location":"clocktower"'));
    });
  });

  group('TextStoryBoardCard 2.0 & 3-way decoupling', () {
    test('JSON roundtrip preserves meters, svg, scene metadata, and readingPrefs.sceneForgeModelKey', () {
      final now = DateTime(2026, 12, 8, 17, 0);
      final metersCard = TextStoryBoardCard(
        id: 'vitals',
        title: '状态槽',
        kind: TextStoryBoardCardKind.meters,
        meters: const [
          TextStoryBoardMeter(label: '理智', value: 72, max: 100, tone: 'warn'),
          TextStoryBoardMeter(label: '电量', value: 45, max: 100, unit: '%', tone: 'ok'),
        ],
        updatedAt: now,
      );
      final svgCard = TextStoryBoardCard(
        id: 'sigil',
        title: '铜钟纹章',
        kind: TextStoryBoardCardKind.svg,
        svg: '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9"/></svg>',
        summary: '刻有双蛇环绕齿轮的黄铜徽章',
        updatedAt: now,
      );
      final sceneCard = TextStoryBoardCard(
        id: 'park_map',
        title: '游乐园动态地图',
        kind: TextStoryBoardCardKind.scene,
        html: '<canvas id="map"></canvas><script>console.log("secret-source")</script>',
        previousHtml: '<canvas id="old"></canvas>',
        summary: '交互式游乐园像素俯瞰地图，支持点击景点出发',
        sceneState: const {'location': 'carousel', 'time': '22:15'},
        stateSchema: const {'location': 'carousel|ferris_wheel', 'time': 'HH:MM'},
        actionsEmitted: const ['前往摩天轮'],
        forgeSessionFile: '/tmp/story/sessions/forge_park_map.jsonl',
        updatedAt: now,
      );

      final roundMeters = TextStoryBoardCard.fromJson(metersCard.toJson());
      final roundSvg = TextStoryBoardCard.fromJson(svgCard.toJson());
      final roundScene = TextStoryBoardCard.fromJson(sceneCard.toJson());

      expect(roundMeters.kind, TextStoryBoardCardKind.meters);
      expect(roundMeters.meters.length, 2);
      expect(roundMeters.meters.first.value, 72);
      expect(roundSvg.kind, TextStoryBoardCardKind.svg);
      expect(roundSvg.summary, '刻有双蛇环绕齿轮的黄铜徽章');
      expect(roundScene.kind, TextStoryBoardCardKind.scene);
      expect(roundScene.canRollbackScene, isTrue);
      expect(roundScene.sceneState['location'], 'carousel');
      expect(roundScene.stateSchema['time'], 'HH:MM');
      expect(roundScene.actionsEmitted, ['前往摩天轮']);
      expect(roundScene.forgeSessionFile, '/tmp/story/sessions/forge_park_map.jsonl');

      // 3-way decoupling: context snippet MUST NEVER leak raw HTML or SVG markup!
      final sceneSnippet = roundScene.toContextSnippet();
      expect(sceneSnippet, contains('交互式游乐园像素俯瞰地图'));
      expect(sceneSnippet, contains('carousel'));
      expect(sceneSnippet, isNot(contains('<canvas')));
      expect(sceneSnippet, isNot(contains('secret-source')));

      final svgSnippet = roundSvg.toContextSnippet();
      expect(svgSnippet, contains('刻有双蛇环绕齿轮的黄铜徽章'));
      expect(svgSnippet, isNot(contains('<svg')));

      const prefs = TextReadingPrefs(sceneForgeModelKey: 'third:p1:claude-sonnet');
      expect(
        TextReadingPrefs.fromJson(prefs.toJson()).sceneForgeModelKey,
        'third:p1:claude-sonnet',
      );
    });

    test('formatTextStudioTokens formats 1M+ windows cleanly', () {
      expect(formatTextStudioTokens(850), '850');
      expect(formatTextStudioTokens(128000), '128k');
      expect(formatTextStudioTokens(1000000), '1M');
      expect(formatTextStudioTokens(1500000), '1.5M');
      expect(formatTextStudioTokens(2000000), '2M');
    });
  });

  group('TextStoryGmTools 2.0 + Scene Forge execution + re-entry guard', () {
    late Directory tmpDir;
    late TextStudioStorageService storage;
    late _SlowFakePiBridge fakeBridge;
    late TextStudioController controller;

    const millionModel = TextModelOption(
      modelId: 'gemini-3-pro',
      displayName: 'Gemini 3 Pro',
      badge: 'Google',
      subtitle: 'https://generativelanguage.googleapis.com',
      providerId: 'prov_google',
      isOfficialNai: false,
      protocol: 'googleGemini',
      contextLimit: 1000000,
    );

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('scene_board_v2_');
      storage = TextStudioStorageService(rootDirProvider: () async => tmpDir);
      fakeBridge = _SlowFakePiBridge();
      controller = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [millionModel],
        piBridge: fakeBridge,
      );
      await controller.ensureLoaded();
      controller.createStory(
        mode: TextStoryMode.adventure,
        title: '午夜游乐园',
        opening: '生锈的检票口亮起暖黄灯带。',
        engine: TextStoryEngine.thirdParty,
      );
    });

    tearDown(() async {
      controller.dispose();
      await storage.flush();
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('supports meters, sanitized svg, build_scene delegation, patch_state, rollback, and zero HTML leaks', () async {
      final storyId = controller.state.activeStory!.id;
      final forgeCalls = <SceneForgeRequest>[];

      final gmTools = TextStoryGmTools(
        storyId: storyId,
        readStory: (id) => controller.state.stories
            .where((s) => s.id == id)
            .firstOrNull,
        readLorebooks: () => controller.state.lorebooks,
        upsertBoardCard: (sid, card, {position, afterId}) =>
            controller.upsertBoardCard(
              card,
              storyId: sid,
              position: position,
              afterId: afterId,
            ),
        removeBoardCard: (sid, cid) =>
            controller.removeBoardCard(cid, storyId: sid),
        reorderBoardCards: (sid, ids) =>
            controller.reorderBoardCards(ids, storyId: sid),
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => controller.addLorebook(
          name: name,
          keys: keys,
          content: content,
          storyId: storyId,
        ),
        updateLorebook: controller.updateLorebook,
        deleteLorebook: controller.deleteLorebook,
        forgeScene: (req, cancel) async {
          forgeCalls.add(req);
          // Simulate isolated Scene Forge committing via shared executeForgeTool
          final res = TextSceneForgeService.executeForgeTool(
            toolName: 'forge_commit_scene',
            params: {
              'title': req.title,
              'summary': '游乐园交互地图 v${forgeCalls.length}',
              'html': '<div id="v${forgeCalls.length}">map</div>',
              'state': req.initialState.isEmpty
                  ? {'location': 'gate', 'power': 40}
                  : req.initialState,
              'state_schema': {'location': 'gate|carousel', 'power': '0..100'},
              'actions_emitted': ['前往旋转木马'],
            },
            storyId: req.storyId,
            cardId: req.cardId,
            defaultTitle: req.title,
            defaultPinned: req.pinned,
            readStory: (id) => controller.state.stories
                .where((s) => s.id == id)
                .firstOrNull,
            upsertBoardCard: (sid, card, {position, afterId}) =>
                controller.upsertBoardCard(
                  card,
                  storyId: sid,
                  position: position,
                  afterId: afterId,
                ),
            forgeSessionFile: '/fake/sessions/forge_${req.cardId}.jsonl',
          );
          final details = res['details'] as Map<String, dynamic>;
          return {
            'ok': true,
            'id': details['id'],
            'title': details['title'],
            'summary': details['summary'],
            'state': details['state'],
            'state_schema': details['state_schema'],
            'actions_emitted': details['actions_emitted'],
          };
        },
      );

      // 1. Native meters card
      await gmTools.execute(
        'story_board',
        {
          'action': 'set_card',
          'id': 'vitals',
          'title': '状态',
          'kind': 'meters',
          'meters': [
            {'label': 'HP', 'value': 80, 'max': 100, 'tone': 'ok'},
          ],
        },
        NaiAgentCancellation(),
      );
      expect(
        controller.state.activeStory!.boardCards.first.kind,
        TextStoryBoardCardKind.meters,
      );

      // 2. Sanitized inline SVG card
      await gmTools.execute(
        'story_board',
        {
          'action': 'set_card',
          'id': 'badge',
          'title': '门票徽章',
          'kind': 'svg',
          'svg': '<svg viewBox="0 0 24 24"><script>bad()</script><circle cx="12" cy="12" r="8"/></svg>',
          'summary': '褪色的黄金门票印章',
        },
        NaiAgentCancellation(),
      );
      final svgCard = controller.state.activeStory!.boardCards
          .firstWhere((c) => c.id == 'badge');
      expect(svgCard.svg, isNot(contains('<script')));

      // 3. Delegate build_scene -> returns compact receipt with NO raw HTML
      final built = await gmTools.execute(
        'story_board',
        {
          'action': 'build_scene',
          'id': 'park_map',
          'title': '游乐园地图',
          'brief': '绘制俯瞰地图',
          'state': {'location': 'gate', 'power': 50},
        },
        NaiAgentCancellation(),
      );
      final builtJson = jsonEncode(built);
      expect(builtJson, contains('游乐园交互地图 v1'));
      expect(builtJson, isNot(contains('<div id=')));
      expect(forgeCalls.length, 1);

      // 4. Lightweight patch_state merges without touching html
      await gmTools.execute(
        'story_board',
        {
          'action': 'patch_state',
          'id': 'park_map',
          'state': {'location': 'carousel'},
        },
        NaiAgentCancellation(),
      );
      final afterPatch = controller.state.activeStory!.boardCards
          .firstWhere((c) => c.id == 'park_map');
      expect(afterPatch.sceneState['location'], 'carousel');
      expect(afterPatch.sceneState['power'], 50);
      expect(afterPatch.html, '<div id="v1">map</div>');

      // 5. list never leaks html/svg markup
      final listRes = await gmTools.execute(
        'story_board',
        {'action': 'list'},
        NaiAgentCancellation(),
      );
      final listStr = jsonEncode(listRes);
      expect(listStr, isNot(contains('<div id=')));
      expect(listStr, isNot(contains('<svg')));

      // 6. Second edit_scene stores previousHtml snapshot & rollback restores v1
      await gmTools.execute(
        'story_board',
        {
          'action': 'edit_scene',
          'id': 'park_map',
          'instruction': '升级为3D像素风',
        },
        NaiAgentCancellation(),
      );
      final v2 = controller.state.activeStory!.boardCards
          .firstWhere((c) => c.id == 'park_map');
      expect(v2.html, '<div id="v2">map</div>');
      expect(v2.previousHtml, '<div id="v1">map</div>');
      expect(v2.canRollbackScene, isTrue);

      controller.rollbackBoardSceneHtml('park_map');
      final rolledBack = controller.state.activeStory!.boardCards
          .firstWhere((c) => c.id == 'park_map');
      expect(rolledBack.html, '<div id="v1">map</div>');
      expect(rolledBack.previousHtml, '<div id="v2">map</div>');
      expect(rolledBack.canRollbackScene, isTrue);

      // 7. executeForgeTool rejects unsafe HTML with structured error
      expect(
        () => TextSceneForgeService.executeForgeTool(
          toolName: 'forge_commit_scene',
          params: {
            'summary': 'unsafe',
            'html': '<script>fetch("https://evil.test")</script>',
          },
          storyId: storyId,
          cardId: 'park_map',
          defaultTitle: '游乐园地图',
          defaultPinned: true,
          readStory: (id) => controller.state.stories
              .where((s) => s.id == id)
              .firstOrNull,
          upsertBoardCard: (sid, card, {position, afterId}) =>
              controller.upsertBoardCard(
                card,
                storyId: sid,
                position: position,
                afterId: afterId,
              ),
        ),
        throwsA(isA<NaiAgentToolError>()),
      );
    });

    test('B3 board_agent 7-tool suite: position top/after_id, board_reorder, in-place order preservation, and board_agent bridge', () async {
      final storyId = controller.state.activeStory!.id;
      final delegated = <String>[];

      final gmTools = TextStoryGmTools(
        storyId: storyId,
        readStory: (id) =>
            controller.state.stories.where((s) => s.id == id).firstOrNull,
        readLorebooks: () => controller.state.lorebooks,
        upsertBoardCard: (sid, card, {position, afterId}) =>
            controller.upsertBoardCard(
              card,
              storyId: sid,
              position: position,
              afterId: afterId,
            ),
        removeBoardCard: (sid, cid) =>
            controller.removeBoardCard(cid, storyId: sid),
        reorderBoardCards: (sid, ids) =>
            controller.reorderBoardCards(ids, storyId: sid),
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => controller.addLorebook(
          name: name,
          keys: keys,
          content: content,
          storyId: storyId,
        ),
        updateLorebook: controller.updateLorebook,
        deleteLorebook: controller.deleteLorebook,
        delegateBoard: ({
          required storyId,
          required message,
          required cancellation,
        }) async {
          delegated.add(message);
          return {'ok': true, 'reply': '已更新卡片顺序并补齐理智条'};
        },
      );

      // Main GM calls minimal board_agent(message) bridge
      final bridgeRes = await gmTools.execute(
        'board_agent',
        {'message': '更新理智到 65，并把状态卡置顶'},
        NaiAgentCancellation(),
      );
      expect(delegated, ['更新理智到 65，并把状态卡置顶']);
      expect(jsonEncode(bridgeRes), contains('已更新卡片顺序'));

      // Subagent executes board_set_card with bottom/top/after_id + board_reorder
      Map<String, dynamic> execBoard(String name, Map<String, dynamic> params) =>
          TextSceneForgeService.executeBoardAgentTool(
            toolName: name,
            params: params,
            storyId: storyId,
            readStory: (id) => controller.state.stories
                .where((s) => s.id == id)
                .firstOrNull,
            upsertBoardCard: (sid, card, {position, afterId}) =>
                controller.upsertBoardCard(
                  card,
                  storyId: sid,
                  position: position,
                  afterId: afterId,
                ),
            removeBoardCard: (sid, cid) =>
                controller.removeBoardCard(cid, storyId: sid),
            reorderBoardCards: (sid, ids) =>
                controller.reorderBoardCards(ids, storyId: sid),
          );

      execBoard('board_set_card', {
        'id': 'clues',
        'title': '线索',
        'kind': 'list',
        'items': ['铁门编号 013'],
      });
      execBoard('board_set_card', {
        'id': 'status',
        'title': '状态',
        'kind': 'kv',
        'entries': {'位置': '售票亭'},
        'position': 'top',
      });
      execBoard('board_set_card', {
        'id': 'bag',
        'title': '物品',
        'kind': 'tags',
        'tags': ['半张门票'],
        'after_id': 'status',
      });
      expect(
        controller.state.activeStory!.boardCards.map((c) => c.id).toList(),
        ['status', 'bag', 'clues'],
      );

      // Updating existing card without position preserves current order
      execBoard('board_set_card', {
        'id': 'bag',
        'title': '随身物品',
        'kind': 'tags',
        'tags': ['半张门票', '红章'],
      });
      expect(
        controller.state.activeStory!.boardCards.map((c) => c.id).toList(),
        ['status', 'bag', 'clues'],
      );

      // board_reorder moves clues to top, appends omitted cards in relative order
      execBoard('board_reorder', {
        'card_ids': ['clues', 'status'],
      });
      expect(
        controller.state.activeStory!.boardCards.map((c) => c.id).toList(),
        ['clues', 'status', 'bag'],
      );

      // Story persists boardAgentSessionFile cleanly
      controller.setBoardAgentSessionFile(
        storyId,
        '/fake/sessions/board_agent.jsonl',
      );
      final round = TextStory.fromJson(controller.state.activeStory!.toJson());
      expect(round.boardAgentSessionFile, '/fake/sessions/board_agent.jsonl');
    });

    test('submitActionFromScene does not abort an in-flight generation turn', () async {
      final firstTurn = controller.submitActionFromScene(
        '推开检票口铁门',
        mode: TextComposerMode.doAction,
      );
      // Give the controller a microtask to enter generating == true
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(controller.state.generating, isTrue);

      // Clicking a scene canvas action button while generating MUST NOT cancel!
      await controller.submitActionFromScene(
        '再次点击',
        mode: TextComposerMode.doAction,
      );
      expect(fakeBridge.abortCount, 0);

      await firstTurn;
      expect(fakeBridge.runCount, 1);
      expect(controller.state.piContextWindow, 1000000);
    });
  });
}
