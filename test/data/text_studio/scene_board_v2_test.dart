import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/pi_host_client.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/scene_html_sanitizer.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/text_scene_forge_session_provider.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_scene_forge_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_widgets.dart';

class _FakeBoardPiClient implements PiHostClient {
  _FakeBoardPiClient(
    this._state, {
    this.onNavigate,
    this.onPrompt,
    this.onPromptWithImages,
  });

  final Map<String, dynamic> _state;
  final Future<Map<String, dynamic>> Function(String entryId)? onNavigate;
  final Future<Map<String, dynamic>> Function(String text, bool steer)? onPrompt;
  final Future<Map<String, dynamic>> Function(
    String text,
    List<Map<String, dynamic>>? images,
    bool steer,
  )? onPromptWithImages;
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  var _closed = false;

  @override
  Map<String, dynamic> get initialState => Map.of(_state);

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  @override
  bool get isClosed => _closed;

  @override
  Future<Map<String, dynamic>> state() async => Map.of(_state);

  @override
  Future<Map<String, dynamic>> navigate(String entryId) async {
    if (onNavigate != null) return onNavigate!(entryId);
    return Map.of(_state);
  }

  @override
  Future<Map<String, dynamic>> prompt(
    String text, {
    List<Map<String, dynamic>>? images,
    String? queueId,
    bool steer = false,
  }) async {
    if (onPromptWithImages != null) {
      return onPromptWithImages!(text, images, steer);
    }
    if (onPrompt != null) return onPrompt!(text, steer);
    return Map.of(_state);
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _events.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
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
  Future<void> retryNow(String storyId, int retryId) async {}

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
    TextPersona? persona,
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

    test('supports meters, sanitized svg, board_agent scene delegation, patch_state, rollback, and zero HTML leaks', () async {
      final storyId = controller.state.activeStory!.id;
      final forgeCalls = <SceneForgeRequest>[];
      Map<String, dynamic> commit(
        SceneForgeRequest req, {
        String? id,
        String? html,
      }) {
        TextStoryBoardCard? committed;
        TextSceneForgeService.executeBoardAgentTool(
          toolName: 'board_commit_scene',
          params: {
            'id': id ?? req.cardId,
            'title': req.title,
            'summary': '游乐园交互地图 v${forgeCalls.length}',
            'html': html ?? '<div id="v${forgeCalls.length}">map</div>',
            'state_schema': {'location': 'gate|carousel', 'power': '0..100'},
            'actions_emitted': ['前往旋转木马'],
          },
          storyId: storyId,
          scene: req,
          readStory: (id) => controller.state.activeStory,
          upsertBoardCard: (sid, card, {position, afterId}) {
            controller.upsertBoardCard(card, storyId: sid);
            committed = card;
          },
          removeBoardCard: (_, _) => false,
          reorderBoardCards: (_, _) {},
        );
        return req.receipt(committed);
      }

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
        delegateBoard: ({
          required storyId,
          required message,
          required cancellation,
          scene,
        }) async {
          final req = scene!;
          forgeCalls.add(req);
          expect(req.prompt(message), contains(req.isEdit ? '升级为3D像素风' : '绘制俯瞰地图'));
          return commit(req);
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

      // 3. Only the requested interactive card can produce a receipt.
      final built = await gmTools.execute(
        'board_agent',
        {
          'message': '绘制俯瞰地图',
          'scene': {
            'action': 'create',
            'id': 'park_map',
            'title': '游乐园地图',
            'initial_state': {'location': 'gate', 'power': 50},
            'pinned': false,
          },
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

      // 6. Editing keeps live state and a rollback snapshot.
      await gmTools.execute(
        'board_agent',
        {
          'message': '升级为3D像素风',
          'scene': {'action': 'edit', 'id': 'park_map'},
        },
        NaiAgentCancellation(),
      );
      final v2 = controller.state.activeStory!.boardCards
          .firstWhere((c) => c.id == 'park_map');
      expect(v2.html, '<div id="v2">map</div>');
      expect(v2.previousHtml, '<div id="v1">map</div>');
      expect(v2.canRollbackScene, isTrue);
      expect(v2.pinToContext, isFalse);
      expect(v2.sceneState['location'], 'carousel');
      expect(v2.title, '游乐园地图');

      controller.rollbackBoardSceneHtml('park_map');
      final rolledBack = controller.state.activeStory!.boardCards
          .firstWhere((c) => c.id == 'park_map');
      expect(rolledBack.html, '<div id="v1">map</div>');
      expect(rolledBack.previousHtml, '<div id="v2">map</div>');
      expect(rolledBack.canRollbackScene, isTrue);

      // A previous version or a different card is not a successful commit.
      final edit = forgeCalls.last;
      expect(() => edit.receipt(null), throwsA(isA<NaiAgentToolError>()));
      expect(() => edit.receipt(svgCard), throwsA(isA<NaiAgentToolError>()));
      expect(() => commit(edit, id: 'wrong'), throwsA(isA<NaiAgentToolError>()));
      expect(
        () => commit(edit, html: '<script>fetch("https://evil.test")</script>'),
        throwsA(
          isA<NaiAgentToolError>().having(
            (e) => e.code, 'code', 'scene_validation_failed',
          ),
        ),
      );
      for (final scene in [
        {'action': 'create', 'id': 'vitals'},
        {'action': 'edit', 'id': 'missing'},
        {'action': 'edit', 'id': 'vitals'},
      ]) {
        await expectLater(
          gmTools.execute(
            'board_agent',
            {'message': '绘制地图', 'scene': scene},
            NaiAgentCancellation(),
          ),
          throwsA(isA<NaiAgentToolError>()),
        );
      }
      expect(forgeCalls, hasLength(2));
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
          scene,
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

    test('B4·8.6: legacy unassigned starter lorebooks auto-migrate onto starter_adv_clocktower and never leak into new stories', () async {
      final migDir = await Directory.systemTemp.createTemp('lore_mig_b4_');
      addTearDown(() async {
        if (await migDir.exists()) {
          await migDir.delete(recursive: true);
        }
      });
      final migDataDir = Directory('${migDir.path}/text_studio');
      await migDataDir.create(recursive: true);
      final legacyLoreFile = File('${migDataDir.path}/lorebooks.json');
      await legacyLoreFile.writeAsString(
        jsonEncode([
          {
            'id': 'lore_clocktower',
            'name': '潮汐钟楼',
            'keys': ['潮汐钟楼'],
            'content': '百年石塔',
            'enabled': true,
          },
          {
            'id': 'lore_linwu',
            'name': '林雾',
            'keys': ['林雾'],
            'content': '守夜人',
            'enabled': true,
          },
          {
            'id': 'lore_silver_key',
            'name': '银钥徽章',
            'keys': ['银钥'],
            'content': '旧信物',
            'enabled': true,
          },
          {
            'id': 'lore_custom_global',
            'name': '自定义全局词条',
            'keys': ['全局'],
            'content': '保留不改动',
            'enabled': true,
          },
        ]),
      );

      final migStorage = TextStudioStorageService(
        rootDirProvider: () async => migDir,
      );
      final loaded = await migStorage.loadAll();
      final byId = {for (final e in loaded.lorebooks) e.id: e};
      expect(byId['lore_clocktower']!.storyId, 'starter_adv_clocktower');
      expect(byId['lore_linwu']!.storyId, 'starter_adv_clocktower');
      expect(byId['lore_silver_key']!.storyId, 'starter_adv_clocktower');
      expect(byId['lore_custom_global']!.storyId, isNull);

      // New unrelated story should NOT see the migrated starter lorebooks
      final now = DateTime(2026, 12, 8);
      final newStory = TextStory(
        id: 'story_cyberpunk_clinic',
        title: '义体诊所',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        createdAt: now,
        updatedAt: now,
      );
      final visible = loaded.lorebooks
          .where((e) => e.appliesToStory(newStory))
          .map((e) => e.id)
          .toList();
      expect(visible, isNot(contains('lore_clocktower')));
      expect(visible, isNot(contains('lore_linwu')));
      expect(visible, isNot(contains('lore_silver_key')));
      expect(visible, contains('lore_custom_global'));
    });

    test('B4·8.7: TextStoryToolStep.inputDetail & TextReadingPrefs sidebar widths roundtrip with clamping', () {
      const step = TextStoryToolStep(
        id: 'tc_b4',
        name: 'board_agent',
        summary: '置顶倒计时卡',
        inputDetail: '请把术室 B3 倒计时置顶并标红剩余时间',
        status: 'done',
        resultSummary: '已置顶 countdown_b3',
      );
      final stepRound = TextStoryToolStep.fromJson(step.toJson());
      expect(stepRound.inputDetail, '请把术室 B3 倒计时置顶并标红剩余时间');
      expect(stepRound.resultSummary, '已置顶 countdown_b3');

      final prefs = TextReadingPrefs.fromJson(const {
        'leftSidebarWidth': 500.0, // clamped to max 380
        'rightInspectorWidth': 120.0, // clamped to min 260
      });
      expect(prefs.leftSidebarWidth, TextReadingPrefs.maxLeftSidebarWidth);
      expect(prefs.rightInspectorWidth, TextReadingPrefs.minRightInspectorWidth);

      const customPrefs = TextReadingPrefs(
        leftSidebarWidth: 310,
        rightInspectorWidth: 460,
      );
      final roundPrefs = TextReadingPrefs.fromJson(customPrefs.toJson());
      expect(roundPrefs.leftSidebarWidth, 310);
      expect(roundPrefs.rightInspectorWidth, 460);
    });

    test('B4·8.3: TextSceneForgeSessionController hydrates paged historyMessages and hot-reloads on sessionUpdates', () async {
      final story = controller.state.activeStory!;
      final sessionPath = '${tmpDir.path}/board_agent.jsonl';
      await File(sessionPath).writeAsString('{}\n');
      controller.setBoardAgentSessionFile(story.id, sessionPath);

      final fakeNode = File('${tmpDir.path}/fake_node.exe');
      final fakeHost = File('${tmpDir.path}/fake_host.mjs');
      await fakeNode.writeAsString('');
      await fakeHost.writeAsString('');

      final sessionUpdates = StreamController<String>.broadcast();
      addTearDown(sessionUpdates.close);

      var startCount = 0;
      final forgeSession = TextSceneForgeSessionController(
        storage: storage,
        textAgentStore: AgentWorkspaceStore(Directory('${tmpDir.path}/agent')),
        runtimePaths: NaiAgentRuntimePaths(
          node: fakeNode.path,
          host: fakeHost.path,
        ),
        sessionStarter: ({
          required providerId,
          required modelId,
          required workspaceId,
          chatId,
          required workspace,
          required data,
          required nodeExecutable,
          required hostScript,
          required systemPrompt,
          sessionDirectory,
          sessionFile,
          sessionName,
          maxRequestsPerRun,
          reasoningEffort,
          permissionMode,
          cacheWarming,
          nextSuggestion,
          keepThinkingHistory,
          autoCompactionEnabled,
          compactionKeepRecentTokens,
          extraBodyOverrides,
          agentProfile = 'image',
          executeDomainTool,
          domainToolNames,
          executeExtraTool,
          extraToolNames,
          extensionPaths,
          mcp,
          skills,
          prompts,
          packages,
        }) async {
          startCount++;
          final history = <Map<String, dynamic>>[
            {
              'role': 'user',
              'content': '主代理发来的第 1 条面板指令',
              'timestamp': 1000,
            },
            {
              'role': 'assistant',
              'content': [
                {'type': 'text', 'text': '已更新倒计时卡并置顶'},
              ],
              'timestamp': 1001,
            },
            if (startCount >= 2) ...[
              {
                'role': 'user',
                'content': '主代理发来的第 2 条增量指令',
                'timestamp': 2000,
              },
              {
                'role': 'assistant',
                'content': [
                  {'type': 'text', 'text': '已补充热敏纸队列卡'},
                ],
                'timestamp': 2001,
              },
            ],
          ];
          return _FakeBoardPiClient({
            'sessionFile': sessionPath,
            'messages': const [], // Pi pagedHistory mode sends persisted turns in historyMessages!
            'historyMessages': history,
            'historyOffset': 0,
            'historyUserOffset': 0,
            'context': {'tokens': 1850, 'contextWindow': 1000000},
          });
        },
        readStory: (id) =>
            controller.state.stories.where((s) => s.id == id).firstOrNull,
        resolveForgeModel: (_) => millionModel,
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
        setBoardAgentSessionFile: controller.setBoardAgentSessionFile,
        readFallbackModel: () => ('prov_google', 'gemini-3-pro'),
        sessionUpdates: sessionUpdates.stream,
      );
      addTearDown(forgeSession.dispose);

      // 1. Opening target hydrates persisted paged historyMessages & contextUsage (never blank / 0%!)
      await forgeSession.openTarget(
        TextSceneForgeTarget(storyId: story.id, storyTitle: story.title),
      );
      expect(forgeSession.runtime, isNotNull);
      expect(forgeSession.runtime!.displayMessages.length, 2);
      expect(forgeSession.runtime!.context['tokens'], 1850);

      // 2. Main GM finishes a new board_agent turn -> sessionUpdates triggers hot-reload in open sidebar!
      sessionUpdates.add(story.id);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(startCount, 2);
      expect(forgeSession.runtime!.displayMessages.length, 4);
    });

    test('B5·9.5: forge sidebar regenerate & resendFrom recover after 402 error and model switch', () async {
      final story = controller.state.activeStory!;
      final sessionPath = '${tmpDir.path}/board_retry.jsonl';
      await File(sessionPath).writeAsString('{}\n');
      controller.setBoardAgentSessionFile(story.id, sessionPath);

      final fakeNode = File('${tmpDir.path}/fake_node_retry.exe');
      final fakeHost = File('${tmpDir.path}/fake_host_retry.mjs');
      await fakeNode.writeAsString('');
      await fakeHost.writeAsString('');

      final startedModels = <String>[];
      final navigatedIds = <String>[];
      final promptedTexts = <String>[];

      final forgeSession = TextSceneForgeSessionController(
        storage: storage,
        textAgentStore: AgentWorkspaceStore(Directory('${tmpDir.path}/agent_retry')),
        runtimePaths: NaiAgentRuntimePaths(
          node: fakeNode.path,
          host: fakeHost.path,
        ),
        sessionStarter: ({
          required providerId,
          required modelId,
          required workspaceId,
          chatId,
          required workspace,
          required data,
          required nodeExecutable,
          required hostScript,
          required systemPrompt,
          sessionDirectory,
          sessionFile,
          sessionName,
          maxRequestsPerRun,
          reasoningEffort,
          permissionMode,
          cacheWarming,
          nextSuggestion,
          keepThinkingHistory,
          autoCompactionEnabled,
          compactionKeepRecentTokens,
          extraBodyOverrides,
          agentProfile = 'image',
          executeDomainTool,
          domainToolNames,
          executeExtraTool,
          extraToolNames,
          extensionPaths,
          mcp,
          skills,
          prompts,
          packages,
        }) async {
          startedModels.add('$providerId/$modelId');
          final initialHistory = <Map<String, dynamic>>[
            {
              'role': 'user',
              'content': '升级面板卡片为 3D 像素风 SVG',
              'timestamp': 1000,
            },
            {
              'role': 'assistant',
              'stopReason': 'error',
              'errorMessage': '402: Insufficient Balance',
              'content': const [],
              'timestamp': 1001,
            },
          ];
          final entries = <Map<String, dynamic>>[
            {
              'id': 'u_entry_1',
              'type': 'message',
              'message': initialHistory.first,
            },
          ];
          return _FakeBoardPiClient(
            {
              'sessionFile': sessionPath,
              'messages': const [],
              'historyMessages': initialHistory,
              'historyOffset': 0,
              'historyUserOffset': 0,
              'entries': entries,
              'userMessages': entries,
              'lastAssistantError': {
                'stopReason': 'error',
                'errorMessage': '402: Insufficient Balance',
              },
            },
            onNavigate: (entryId) async {
              navigatedIds.add(entryId);
              return {
                'sessionFile': sessionPath,
                'messages': const [],
                'historyMessages': const [],
                'entries': const [],
                'userMessages': entries,
              };
            },
            onPrompt: (text, steer) async {
              promptedTexts.add(text);
              return {
                'sessionFile': sessionPath,
                'messages': const [],
                'historyMessages': [
                  {'role': 'user', 'content': text, 'timestamp': 2000},
                  {
                    'role': 'assistant',
                    'content': [
                      {'type': 'text', 'text': '已完成 SVG 升级'},
                    ],
                    'timestamp': 2001,
                  },
                ],
                'entries': [
                  {
                    'id': 'u_entry_2',
                    'type': 'message',
                    'message': {'role': 'user', 'content': text, 'timestamp': 2000},
                  },
                ],
                'userMessages': [
                  {
                    'id': 'u_entry_2',
                    'type': 'message',
                    'message': {'role': 'user', 'content': text, 'timestamp': 2000},
                  },
                ],
              };
            },
          );
        },
        readStory: (id) =>
            controller.state.stories.where((s) => s.id == id).firstOrNull,
        resolveForgeModel: (_) => millionModel,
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
        setBoardAgentSessionFile: controller.setBoardAgentSessionFile,
        readFallbackModel: () => ('prov_google', 'gemini-3-pro'),
      );
      addTearDown(forgeSession.dispose);

      // 1. Open sidebar showing the 402 failed turn
      await forgeSession.openTarget(
        TextSceneForgeTarget(storyId: story.id, storyTitle: story.title),
      );
      expect(startedModels, ['prov_google/gemini-3-pro']);
      expect(forgeSession.runtime!.userEntryIdsByTimestamp[1000], 'u_entry_1');

      // 2. User switches model to OpenCode DeepSeek and clicks Retry (regenerate)
      await forgeSession.selectModel('prov_opencode', 'deepseek-v4.1');
      final retried = await forgeSession.regenerate(
        entryId: 'u_entry_1',
        fallbackText: '升级面板卡片为 3D 像素风 SVG',
      );
      expect(retried, isTrue);
      expect(startedModels.last, 'prov_opencode/deepseek-v4.1');
      expect(navigatedIds, ['u_entry_1']);
      expect(promptedTexts, ['升级面板卡片为 3D 像素风 SVG']);
      expect(forgeSession.runtime!.error, isNull);
      expect(forgeSession.runtime!.displayMessages.last['role'], 'assistant');

      // 3. Edit & Resend from the new user entry also succeeds
      final resent = await forgeSession.resendFrom('u_entry_2', '改为暗金高对比度风格');
      expect(resent, isTrue);
      expect(navigatedIds, ['u_entry_1', 'u_entry_2']);
      expect(promptedTexts.last, '改为暗金高对比度风格');
    });

    test('A1 #3 & A2 #1: TextSceneForgeSessionController attaches/sends multimodal images and board_set_card persists icon/tone/border/fill', () async {
      final story = controller.state.activeStory!;
      final fakeNode = File('${tmpDir.path}/fake_node_img.exe');
      final fakeHost = File('${tmpDir.path}/fake_host_img.mjs');
      await fakeNode.writeAsString('');
      await fakeHost.writeAsString('');

      // 1x1 transparent PNG
      final pngBytes = Uint8List.fromList(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
        ),
      );

      List<Map<String, dynamic>>? receivedImages;
      String? receivedText;

      final forgeSession = TextSceneForgeSessionController(
        storage: storage,
        textAgentStore: AgentWorkspaceStore(Directory('${tmpDir.path}/agent_img')),
        runtimePaths: NaiAgentRuntimePaths(
          node: fakeNode.path,
          host: fakeHost.path,
        ),
        sessionStarter: ({
          required providerId,
          required modelId,
          required workspaceId,
          chatId,
          required workspace,
          required data,
          required nodeExecutable,
          required hostScript,
          required systemPrompt,
          sessionDirectory,
          sessionFile,
          sessionName,
          maxRequestsPerRun,
          reasoningEffort,
          permissionMode,
          cacheWarming,
          nextSuggestion,
          keepThinkingHistory,
          autoCompactionEnabled,
          compactionKeepRecentTokens,
          extraBodyOverrides,
          agentProfile = 'image',
          executeDomainTool,
          domainToolNames,
          executeExtraTool,
          extraToolNames,
          extensionPaths,
          mcp,
          skills,
          prompts,
          packages,
        }) async => _FakeBoardPiClient(
          {
            'model': {'vision': true},
            'messages': const [],
            'historyMessages': const [],
          },
          onPromptWithImages: (text, images, steer) async {
            receivedText = text;
            receivedImages = images;
            return {
              'model': {'vision': true},
              'messages': const [],
              'historyMessages': const [],
            };
          },
        ),
        readStory: (id) =>
            controller.state.stories.where((s) => s.id == id).firstOrNull,
        resolveForgeModel: (_) => millionModel,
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
        setBoardAgentSessionFile: controller.setBoardAgentSessionFile,
        readFallbackModel: () => ('prov_google', 'gemini-3-pro'),
      );
      addTearDown(forgeSession.dispose);

      await forgeSession.openTarget(
        TextSceneForgeTarget(storyId: story.id, storyTitle: story.title),
      );
      await forgeSession.attachImage('ref.png', pngBytes, 'image/png');
      expect(forgeSession.runtime!.composer.attachments.length, 1);
      final attId = forgeSession.runtime!.composer.attachments.first.id;
      expect(forgeSession.attachmentPreview(attId), isNotNull);

      forgeSession.updateComposerDraft('照着这张参考图配色');
      final ok = await forgeSession.send();
      expect(ok, isTrue);
      expect(receivedText, contains('照着这张参考图配色'));
      expect(receivedImages, isNotNull);
      expect(receivedImages!.length, 1);
      expect(receivedImages!.first['type'], 'image');
      expect(forgeSession.runtime!.composer.attachments, isEmpty);

      // A2 #1: board_set_card persists icon/tone/title_border/title_fill + JSON roundtrip
      final res = TextSceneForgeService.executeBoardAgentTool(
        toolName: 'board_set_card',
        params: {
          'id': 'styled_card',
          'title': '案件档案',
          'kind': 'kv',
          'entries': [
            {'key': '地点', 'value': '雾隐公寓'},
          ],
          'icon': 'scroll',
          'tone': '#D4B475',
          'title_border': true,
          'title_fill': true,
        },
        storyId: story.id,
        readStory: (id) =>
            controller.state.stories.where((s) => s.id == id).firstOrNull,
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
      expect(res, isNotNull);
      final saved = controller.state.activeStory!.boardCards
          .firstWhere((c) => c.id == 'styled_card');
      final roundtrip = TextStoryBoardCard.fromJson(saved.toJson());
      expect(roundtrip.icon, 'scroll');
      expect(roundtrip.tone, '#D4B475');
      expect(roundtrip.titleBorder, isTrue);
      expect(roundtrip.titleFill, isTrue);
    });
  });
}
