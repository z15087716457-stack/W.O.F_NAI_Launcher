import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/providers/prompt_assistant_config_provider.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _StreamStubAdapter implements HttpClientAdapter {
  _StreamStubAdapter(
    this._ssePayload, {
    this.statusCode = 200,
    this.contentType = 'text/event-stream; charset=utf-8',
  });

  final String _ssePayload;
  final int statusCode;
  final String contentType;
  Map<String, dynamic>? lastBody;
  Map<String, dynamic>? lastHeaders;
  Uri? lastUri;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastUri = options.uri;
    lastHeaders = Map<String, dynamic>.from(options.headers);
    if (options.data is Map<String, dynamic>) {
      lastBody = Map<String, dynamic>.from(options.data as Map<String, dynamic>);
    }
    return ResponseBody.fromBytes(
      utf8.encode(_ssePayload),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeTextApi extends NaiTextGenerationApiService {
  _FakeTextApi(this._responses)
    : super(dio: Dio(), readNaiAccessToken: () async => 'pst-test-token');

  final List<List<String>> _responses;
  final List<TextGenerationRequest> captured = [];
  final List<List<TextAdventureSuggestion>> capturedAvoid = [];
  final List<({TextModelOption model, String reasoningEffort, TextComposerMode? targetMode})>
  capturedSuggestionsCalls = [];
  var _callCount = 0;
  var _suggestionCallCount = 0;

  @override
  Future<List<TextAdventureSuggestion>> generateSuggestions({
    required TextModelOption model,
    required TextStory story,
    String? externalApiKey,
    String? sessionId,
    Map<String, String> externalHeaders = const {},
    Map<String, dynamic> externalBodyOverrides = const {},
    String reasoningEffort = 'min',
    List<TextAdventureSuggestion> avoidSuggestions = const [],
    TextComposerMode? targetMode,
    CancelToken? cancelToken,
  }) async {
    capturedSuggestionsCalls.add((
      model: model,
      reasoningEffort: reasoningEffort,
      targetMode: targetMode,
    ));
    capturedAvoid.add(avoidSuggestions);
    _suggestionCallCount++;
    if (targetMode == TextComposerMode.doAction) {
      return [
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '行动刷新#$_suggestionCallCount',
          text: '定向行动建议 #$_suggestionCallCount',
        ),
      ];
    }
    if (targetMode == TextComposerMode.sayAction) {
      return [
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '对话刷新#$_suggestionCallCount',
          text: '定向对话建议 #$_suggestionCallCount',
        ),
      ];
    }
    return [
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        text: '动态行动建议 #$_suggestionCallCount',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        text: '动态对话建议 #$_suggestionCallCount',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        text: '动态探索建议 #$_suggestionCallCount',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        text: '动态追问建议 #$_suggestionCallCount',
      ),
    ];
  }

  @override
  Stream<TextStreamChunk> generateStream(
    TextGenerationRequest request, {
    CancelToken? cancelToken,
  }) async* {
    captured.add(request);
    final chunks = _responses[_callCount % _responses.length];
    _callCount++;
    var count = 0;
    for (final c in chunks) {
      if (cancelToken?.isCancelled == true) return;
      count++;
      yield TextStreamChunk(
        delta: c,
        tokensGenerated: count,
        tokensPerSecond: 40,
      );
    }
    yield TextStreamChunk(
      delta: '',
      tokensGenerated: count,
      tokensPerSecond: 40,
      done: true,
    );
  }
}

void main() {
  group('TextContextAssembly & formatting', () {
    test('formats Adventure Do/Say inputs for CJK and English', () {
      expect(
        formatAdventurePlayerInput(TextComposerMode.doAction, '推开铁门'),
        '你推开铁门',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.doAction, '你举起煤油灯'),
        '你举起煤油灯',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.sayAction, '我先过去看看。'),
        '你说道：“我先过去看看。”',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.sayAction, '有人吗？'),
        '你问道：“有人吗？”',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.sayAction, '快退后！'),
        '你喊道：“快退后！”',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.doAction, 'open the gate'),
        'You open the gate',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.sayAction, 'I am here.'),
        'You say, "I am here."',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.sayAction, 'Who is there?'),
        'You ask, "Who is there?"',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.sayAction, 'Watch out!'),
        'You yell, "Watch out!"',
      );
    });

    test('assembles memory, adventure notes, triggered lorebook, and stop seq', () {
      final now = DateTime(2026, 12, 7);
      final story = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        title: '雾港钟楼',
        genre: '奇幻悬疑',
        tags: '钟楼, 探索',
        memory: '林雾是守夜人。',
        authorsNote: '[ 保持悬疑节奏 ]',
        adventureNotes: const TextAdventureNotes(
          location: '钟楼三层',
          statuses: ['警觉'],
          items: ['煤油灯', '银钥'],
        ),
        blocks: [
          TextStoryBlock(
            id: 'b1',
            source: TextBlockSource.prompt,
            branches: const ['钟楼的铜摆慢了半拍。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b2',
            source: TextBlockSource.doAction,
            branches: const ['你摸向胸前的银钥。'],
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      const lore = [
        TextLorebookEntry(
          id: 'l1',
          name: '银钥',
          keys: ['银钥'],
          content: '旧港务协会的信物。',
        ),
        TextLorebookEntry(
          id: 'l2',
          name: '无关词条',
          keys: ['火山'],
          content: '不应触发。',
        ),
      ];

      final assembly = TextContextAssembly.assemble(
        story: story,
        availableLorebooks: lore,
      );

      expect(assembly.triggeredLorebooks.map((e) => e.id), ['l1']);
      expect(assembly.stopSequences, contains('\n>'));
      expect(assembly.messages.first['role'], 'system');
      // B9-4: NAI 官方引擎严格对齐官网，不注入非官方冒险便签或 Player Persona
      expect(
        assembly.messages.first['content'],
        isNot(contains('Location: 钟楼三层')),
      );
      expect(
        assembly.messages.first['content'],
        isNot(contains('Inventory: 煤油灯, 银钥')),
      );
      expect(assembly.messages.first['content'], contains('林雾是守夜人。'));
      expect(assembly.messages.first['content'], contains('旧港务协会的信物。'));
      expect(assembly.messages.last['content'], contains('> 你摸向胸前的银钥。'));
      expect(assembly.messages.last['content'], contains('[ 保持悬疑节奏 ]'));
    });
  });

  group('NaiTextGenerationApiService helpers', () {
    test('resolves official and external endpoints', () {
      const official = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
        isOfficialNai: true,
      );
      expect(
        NaiTextGenerationApiService.resolveEndpointUrl(official),
        'https://text.novelai.net/oa/v1/chat/completions',
      );

      const ext = TextModelOption(
        modelId: 'deepseek-chat',
        displayName: 'DeepSeek',
        badge: 'DeepSeek',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.example.com/v1/',
      );
      expect(
        NaiTextGenerationApiService.resolveEndpointUrl(ext),
        'https://api.example.com/v1/chat/completions',
      );
    });

    test('parses SSE delta and DONE lines', () {
      expect(
        NaiTextGenerationApiService.extractDeltaFromSseLine(
          'data: {"choices":[{"delta":{"content":"海雾渐浓"}}]}',
        ),
        '海雾渐浓',
      );
      expect(
        NaiTextGenerationApiService.extractDeltaFromSseLine('data: [DONE]'),
        isNull,
      );
      expect(
        NaiTextGenerationApiService.extractDeltaFromSseLine(': keep-alive'),
        '',
      );
    });

    test('parses all unique suggestions in JSON and list replies', () {
      final strict = NaiTextGenerationApiService.parseSuggestionsResponse(
        '[{"mode":"do","label":"提灯探井","text":"把煤油灯缓缓垂入配重井深处，借着微弱光晕辨认下方台阶"},'
        '{"mode":"say","label":"警觉喝问","text":"谁在下面？立刻把灯亮出来！"},'
        '{"mode":"do","label":"检查刻痕","text":"伏低身子细看铁栅门边沿留下的守夜人刻痕"},'
        '{"mode":"say","label":"追问井深","text":"这口井究竟有多深？"},'
        '{"mode":"say","label":"重复追问","text":"这口井究竟有多深？"}]',
      );
      expect(strict.map((s) => s.label), ['提灯探井', '警觉喝问', '检查刻痕', '追问井深']);
      expect(strict[0].mode, TextComposerMode.doAction);
      expect(strict[0].label, '提灯探井');
      expect(strict[0].text, '把煤油灯缓缓垂入配重井深处，借着微弱光晕辨认下方台阶');
      expect(strict[1].mode, TextComposerMode.sayAction);
      expect(strict[1].label, '警觉喝问');
      expect(strict[1].text, '谁在下面？立刻把灯亮出来！');

      final fenced = NaiTextGenerationApiService.parseSuggestionsResponse(
        '```json\n{"suggestions":[{"mode":"do","label":"拆开木箱","text":"用黄铜扳手撬开密封木箱的铁扣"},{"mode":"say","text":"把东西交出来"}]}\n```',
      );
      expect(fenced.length, 2);
      expect(fenced[0].label, '拆开木箱');
      expect(fenced[0].text, '用黄铜扳手撬开密封木箱的铁扣');
      expect(fenced[1].mode, TextComposerMode.sayAction);
      expect(fenced[1].displayLabel, '把东西交出来');

      final lines = NaiTextGenerationApiService.parseSuggestionsResponse(
        '1. [Do] 倾听回声 | 贴近铁栅门屏息倾听井底传来的水声与回响\n'
        '2. Say: “下面有人吗？”\n'
        '3. > 检查煤油灯油量\n'
        '4. > 捡起地上的铁钩\n'
        '5. > 检查煤油灯油量',
      );
      expect(lines.length, 4);
      expect(lines[0].mode, TextComposerMode.doAction);
      expect(lines[0].label, '倾听回声');
      expect(lines[0].text, '贴近铁栅门屏息倾听井底传来的水声与回响');
      expect(lines[1].mode, TextComposerMode.sayAction);
      expect(lines[1].text, '下面有人吗？');
      expect(lines[2].mode, TextComposerMode.doAction);
      expect(lines[2].text, '检查煤油灯油量');
      expect(lines.last.text, '捡起地上的铁钩');
    });
  });

  group('TextStudioStorageService & TextStudioController', () {
    late Directory tempDir;
    late TextStudioStorageService storage;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('text_studio_test_');
      storage = TextStudioStorageService(rootDirProvider: () async => tempDir);
    });

    tearDown(() async {
      await storage.flush();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<TextStory> reload(String id) async {
      await storage.flush();
      final reader = TextStudioStorageService(
        rootDirProvider: () async => tempDir,
      );
      final snap = await reader.loadAll(allowSeedStarterStories: false);
      return snap.stories.singleWhere((s) => s.id == id);
    }

    Future<TextStudioController> openStream(
      _ControllableTextApi api, {
      Future<String?> Function(String)? readKey,
    }) async {
      final controller = TextStudioController(
        storage: storage,
        api: api,
        readExternalApiKey: readKey ?? (_) async => null,
        readAvailableModels: () => const [
          TextModelOption(
            modelId: TextModels.xialongV1,
            displayName: 'NAI',
            badge: '',
            subtitle: '',
          ),
          TextModelOption(
            modelId: 'other',
            displayName: 'Other',
            badge: '',
            subtitle: '',
            providerId: 'local',
            isOfficialNai: false,
          ),
        ],
      );
      addTearDown(controller.dispose);
      await controller.ensureLoaded();
      return controller;
    }

    test(
      'stop settles the official send and commits visible prose exactly once',
      () async {
        final api = _ControllableTextApi();
        final controller = await openStream(api);
        final id = controller.state.activeStory!.id;
        final first = controller.submitAndGenerate(rawInput: '向前');
        await Future<void>.delayed(Duration.zero);
        await storage.flush();
        api.emit(
          const TextStreamChunk(
            delta: '灯亮了。',
            tokensGenerated: 3,
            tokensPerSecond: 5,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.activeStory!.blocks.last.activeText, '灯亮了。');
        final source = api._activeStream!;
        controller.stopGeneration();
        await first.timeout(const Duration(seconds: 2));
        expect(controller.state.generating, isFalse);
        expect(source.hasListener, isFalse);
        source.add(
          const TextStreamChunk(
            delta: '迟到',
            tokensGenerated: 5,
            tokensPerSecond: 5,
          ),
        );
        await source.close();
        expect((await reload(id)).blocks.last.activeText, '灯亮了。');
        api.autoReply = '又暗了。';
        await controller.submitAndGenerate(rawInput: '停下');
        final lines = (await reload(id)).blocks.map((b) => b.activeText);
        expect(lines.where((t) => t == '灯亮了。'), hasLength(1));
        expect(lines.last, '又暗了。');
      },
    );

    test(
      'stop while loading configuration cannot start a stale stream',
      () async {
        final api = _ControllableTextApi();
        final key = Completer<String?>();
        final controller = await openStream(api, readKey: (_) => key.future);
        controller.createStory(
          mode: TextStoryMode.adventure,
          title: 'A',
          engine: TextStoryEngine.thirdParty,
        );
        final first = controller.submitAndGenerate(rawInput: 'wait');
        controller.stopGeneration();
        await first.timeout(const Duration(seconds: 2));
        expect(controller.state.generating, isFalse);
        key.complete(null);
        await Future<void>.delayed(Duration.zero);
        expect(api.capturedRequests, isEmpty);
      },
    );

    for (final cancel in [true, false]) {
      test(
        'empty retry restores the selected earlier variant (cancel=$cancel)',
        () async {
          final api = _ControllableTextApi()..autoReply = 'A';
          final controller = await openStream(api);
          await controller.submitAndGenerate(rawInput: 'go');
          api.autoReply = 'B';
          await controller.retryLastBlock();
          final story = controller.state.activeStory!;
          controller.cycleBlockBranch(story.blocks.last.id, -1);
          expect(controller.state.activeStory!.blocks.last.activeText, 'A');

          api.autoReply = null;
          if (!cancel) api.failNextWith = StateError('offline');
          final run = controller.retryLastBlock();
          await Future<void>.delayed(Duration.zero);
          if (cancel) controller.stopGeneration();
          await run.timeout(const Duration(seconds: 2));
          expect(controller.state.activeStory!.blocks.last.activeText, 'A');
          final persisted = (await reload(story.id)).blocks.last;
          expect(persisted.branches, ['A', 'B']);
          expect(persisted.branchIndex, 0);
        },
      );
    }

    for (final seed in [false, true]) {
      test(
        'protects damaged lorebooks during load and edit (seed=$seed)',
        () async {
          if (!seed) await storage.loadAll();
          final file = File(
            '${await storage.resolveRootDirPath()}/lorebooks.json',
          );
          const raw = '{"entries":[{"id":"prior"';
          await file.writeAsString(raw);
          final controller = TextStudioController(
            storage: storage,
            api: _FakeTextApi([]),
            readExternalApiKey: (_) async => null,
            readAvailableModels: () => const [],
          );
          addTearDown(controller.dispose);
          await controller.ensureLoaded();
          expect(controller.state.loaded, isTrue);
          expect(controller.state.errorMessage, contains('lorebooks.json'));
          expect(await file.readAsString(), raw);
          controller.addLorebook(name: 'Another', keys: ['a'], content: 'b');
          await storage.saveReadingPrefs(const TextReadingPrefs());
          await storage.flush();
          expect(storage.saveStatus.value.failed, 'lorebooks.json');
          expect(await file.readAsString(), raw);

          await file.writeAsString('[]');
          await storage.loadAll();
          await storage.saveLorebooks(controller.state.lorebooks);
          await storage.flush();
          expect(storage.saveStatus.value.failed, isEmpty);
          expect(await file.readAsString(), contains('Another'));
        },
      );
    }

    test(
      'restoring the previous good bytes re-enables writes after reload',
      () async {
        final controller = TextStudioController(
          storage: storage,
          api: _FakeTextApi([]),
          readExternalApiKey: (_) async => null,
          readAvailableModels: () => const [],
        );
        addTearDown(controller.dispose);
        await controller.ensureLoaded();
        final file = File(
          '${await storage.resolveRootDirPath()}/lorebooks.json',
        );
        final good = await file.readAsBytes();
        await file.writeAsString('[{}, null]');
        expect(await controller.reloadFromDisk(), isTrue);
        expect(controller.state.errorMessage, contains('lorebooks.json'));
        await file.writeAsBytes(good);
        expect(await controller.reloadFromDisk(), isTrue);
        expect(controller.state.errorMessage, isNull);
        expect(storage.saveStatus.value.failed, isEmpty);
        await storage.saveLorebooks(controller.state.lorebooks);
      },
    );

    test('all stores preserve malformed bytes and recover independently', () async {
      await storage.loadAll();
      final root = await storage.resolveRootDirPath();
      final saves = <String, Future<void> Function()>{
        'stories.json': () => storage.saveStories([]),
        'story_folders.json': () => storage.saveFolders([]),
        'codex_folders.json': () => storage.saveCodexFolders([]),
        'lorebooks.json': () => storage.saveLorebooks([]),
        'lorebook_groups.json': () => storage.saveLorebookGroups([]),
        'general_assets.json': () => storage.saveGeneralAssets(TextGeneralAssetPool.empty),
        'personas.json': () => storage.savePersonas([]),
        'regex_rules.json': () => storage.saveRegexRules([]),
        'director_macros.json': () => storage.saveDirectorMacros([]),
        'prefs.json': () => storage.saveReadingPrefs(const TextReadingPrefs()),
        'presets.json': () => storage.saveCustomPresets([]),
        'scenarios.json': () => storage.saveCustomScenarios([]),
      };
      expect(saves.keys.toSet(), TextStudioStorageService.watchedJsonFiles);
      final originals = <String,List<int>>{};
      const bad = [0xff, 0x7b, 0x00];
      for (final entry in saves.entries) {
        await entry.value();
        final file = File('$root/${entry.key}');
        originals[entry.key] = await file.readAsBytes();
        await file.writeAsBytes(bad);
      }
      expect((await storage.loadAll()).failedStores, hasLength(saves.length));
      final backup = await storage.backupUnreadableFiles();
      for (final entry in saves.entries) {
        await expectLater(entry.value(), throwsA(isA<FileSystemException>()));
        final file = File('$root/${entry.key}');
        expect(await file.readAsBytes(), bad);
        expect(await File('${backup.path}/${entry.key}').readAsBytes(), bad);
        await file.writeAsBytes(originals[entry.key]!);
      }
      final snapshot = await storage.loadAll();
      expect(snapshot.failedStores, isEmpty);
      expect(snapshot.stories, isEmpty);
      expect(snapshot.lorebooks, isEmpty);
      for (final save in saves.values) {
        await save();
      }
      await storage.flush();
      expect(storage.saveStatus.value.failed, isEmpty);
    });

    test(
      'save indicator tracks failed writes until a successful retry',
      () async {
        await storage.loadAll();
        final tmp = Directory(
          '${await storage.resolveRootDirPath()}/prefs.json.tmp',
        );
        await tmp.create();
        final save = storage.saveReadingPrefs(const TextReadingPrefs());
        expect(storage.saveStatus.value.saving, isTrue);
        await expectLater(save, throwsA(isA<FileSystemException>()));
        await storage.flush();
        expect(storage.saveStatus.value, (saving: false, failed: 'prefs.json'));
        await tmp.delete();
        await storage.retryFailedWrites();
        expect(await File('${await storage.resolveRootDirPath()}/prefs.json').exists(), isTrue);
        await storage.flush();
        expect(storage.saveStatus.value, (saving: false, failed: ''));
      },
    );

    test('loads defaults, persists turns, retries branches, edits and rewinds', () async {
      final api = _FakeTextApi([
        ['铁门后', '传来水声。'],
        ['门框上', '刻着暗记。'],
      ]);
      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
      );
      final controller = TextStudioController(
        storage: storage,
        api: api,
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [model],
      );

      await controller.ensureLoaded();
      expect(controller.state.loaded, isTrue);
      expect(controller.state.stories, isNotEmpty);

      final initialStory = controller.state.activeStory!;
      expect(initialStory.mode, TextStoryMode.adventure);
      final initialBlockCount = initialStory.blocks.length;

      // 1. Submit Adventure Do action
      controller.setComposerMode(TextComposerMode.doAction);
      await controller.submitAndGenerate(rawInput: '推开铁栅门');
      var story = controller.state.activeStory!;
      expect(story.blocks.length, initialBlockCount + 2);
      expect(story.blocks[story.blocks.length - 2].source, TextBlockSource.doAction);
      expect(story.blocks[story.blocks.length - 2].activeText, '你推开铁栅门');
      expect(story.blocks.last.source, TextBlockSource.ai);
      expect(story.blocks.last.activeText, '铁门后传来水声。');

      // 1b. B9-4: NAI 官方引擎严格对齐官网，不自动刷新或调用 AI 行动建议
      await Future<void>.delayed(Duration.zero);
      expect(api.capturedSuggestionsCalls, isEmpty);
      await controller.refreshSuggestions(avoidCurrent: true);
      expect(api.capturedSuggestionsCalls, isEmpty);

      // 2. Retry last AI block creates a 2nd branch
      await controller.retryLastBlock();
      story = controller.state.activeStory!;
      expect(story.blocks.last.branches.length, 2);
      expect(story.blocks.last.activeText, '门框上刻着暗记。');

      // 3. Cycle branch back to branch 0
      controller.cycleBlockBranch(story.blocks.last.id, -1);
      story = controller.state.activeStory!;
      expect(story.blocks.last.activeText, '铁门后传来水声。');

      // 4. Inline edit marks AI block as edited
      controller.editBlock(story.blocks.last.id, '铁门后一片寂静。');
      story = controller.state.activeStory!;
      expect(story.blocks.last.source, TextBlockSource.edited);
      expect(story.blocks.last.activeText, '铁门后一片寂静。');

      // 5. Rewind to opening block
      controller.rewindToBlock(story.blocks.first.id);
      story = controller.state.activeStory!;
      expect(story.blocks.length, 1);

      // 6. Export & re-import story + lorebook
      final exportedStory = controller.exportActiveStoryJson()!;
      final reimported = controller.importStoryJson(exportedStory);
      expect(reimported, isNotNull);
      expect(reimported!.title, story.title);

      final exportedLore = controller.exportLorebookJson();
      final importedLoreCount = controller.importLorebookJson(exportedLore);
      expect(importedLoreCount, greaterThan(0));

      // 7. Custom sampling presets & scenarios CRUD + starter seeding/deletion persistence
      final preset = controller.saveCustomPreset(
        name: '冷峻悬疑',
        description: '低温度强连贯',
        params: TextGenerationParams.balanced.copyWith(temperature: 0.72),
      );
      expect(controller.state.customPresets.length, 1);
      // Fresh storage seeds the 3 editable/deletable starter scenarios once.
      expect(
        controller.state.customScenarios.length,
        TextStudioStorageService.builtInScenarios.length,
      );
      final scenario = controller.saveCustomScenario(
        mode: TextStoryMode.adventure,
        title: '深海潜艇 · 失联信号',
        description: '密闭空间科幻探索',
        opening: '声呐屏幕突然跳出一个不该存在的轮廓。',
      );
      expect(
        controller.state.customScenarios.length,
        TextStudioStorageService.builtInScenarios.length + 1,
      );

      await storage.flush();
      final reloaded = await storage.loadAll();
      expect(reloaded.customPresets.single.id, preset.id);
      expect(reloaded.customPresets.single.params.temperature, 0.72);
      expect(
        reloaded.customScenarios.any((s) => s.id == scenario.id && s.isCustom),
        isTrue,
      );

      controller.deleteCustomPreset(preset.id);
      // Delete every scenario including the 3 seeded starter scenarios.
      for (final s in List.of(controller.state.customScenarios)) {
        controller.deleteCustomScenario(s.id);
      }
      expect(controller.state.customPresets, isEmpty);
      expect(controller.state.customScenarios, isEmpty);

      // Reloading after deleting all scenarios must stay empty (never resurrect).
      await storage.flush();
      final reloadedEmpty = await storage.loadAll();
      expect(reloadedEmpty.customScenarios, isEmpty);

      // Restoring starter scenarios brings back the 3 defaults cleanly.
      controller.restoreDefaultScenarios();
      expect(
        controller.state.customScenarios.map((s) => s.id),
        TextStudioStorageService.builtInScenarios.map((s) => s.id),
      );

      controller.dispose();
    });
  });

  group('Third-party multi-protocol, reasoning & prompt orchestration', () {
    TextStory sampleStory({TextGenerationParams? params}) {
      final now = DateTime(2026, 12, 7);
      return TextStory(
        id: 's_tp',
        mode: TextStoryMode.adventure,
        title: '灰港迷雾',
        memory: '林雾手持黄铜提灯。',
        params: params ?? TextGenerationParams.balanced,
        blocks: [
          TextStoryBlock(
            id: 'b1',
            source: TextBlockSource.prompt,
            branches: const ['钟楼的指针在午夜前停住了。'],
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
    }

    test('ThinkTagStreamSplitter splits cross-chunk <think> blocks cleanly', () {
      final splitter = ThinkTagStreamSplitter();
      final r1 = splitter.push('前导<thi');
      final r2 = splitter.push('nk>内部推理第一段');
      final r3 = splitter.push('与第二段</thi');
      final r4 = splitter.push('nk>正文继续。');
      final rf = splitter.flush();

      expect(r1.content + r2.content + r3.content + r4.content + rf.content, '前导正文继续。');
      expect(
        r1.reasoning + r2.reasoning + r3.reasoning + r4.reasoning + rf.reasoning,
        '内部推理第一段与第二段',
      );
    });

    test('ContextAssembly uses only explicit systemPrompt, memory and lore without hidden boilerplate', () {
      final storyWithSys = sampleStory(
        params: TextGenerationParams.defaultPreset.copyWith(
          systemPrompt: '【自定义系统提示】注重冷硬侦探感。',
        ),
      );
      final assemblyWithSys = TextContextAssembly.assemble(
        story: storyWithSys,
        availableLorebooks: const [],
      );
      final sysContent = assemblyWithSys.messages.first['content']!;
      expect(sysContent, contains('【自定义系统提示】注重冷硬侦探感。'));
      expect(sysContent, contains('林雾手持黄铜提灯。'));
      expect(sysContent, isNot(contains('immersive second-person text adventure')));
      expect(sysContent, isNot(contains('creative fiction co-writer')));

      // 当 systemPrompt、title、memory、lorebook 全空时不发空 system 消息
      final bareStory = TextStory(
        id: 's_bare',
        mode: TextStoryMode.story,
        title: '',
        memory: '',
        blocks: [
          TextStoryBlock(
            id: 'b1',
            source: TextBlockSource.prompt,
            branches: const ['雨落下来了。'],
            createdAt: DateTime(2026, 12, 7),
          ),
        ],
        createdAt: DateTime(2026, 12, 7),
        updatedAt: DateTime(2026, 12, 7),
      );
      final bareAssembly = TextContextAssembly.assemble(
        story: bareStory,
        availableLorebooks: const [],
      );
      expect(bareAssembly.messages.length, 1);
      expect(bareAssembly.messages.first['role'], 'user');
      expect(bareAssembly.stopSequences, isEmpty);

      // 兼容旧存档反序列化：balanced -> default、静默忽略已移除字段、平滑保留旧前缀
      final migrated = TextGenerationParams.fromJson(const {
        'presetId': 'balanced',
        'temperature': 0.85,
        'topP': 0.92,
        'maxTokens': 350,
        'repetitionPenalty': 1.06,
        'systemPromptPrefix': '旧前置规则',
        'builtinPromptMode': 'keep',
        'postHistoryInstruction': '旧尾段',
      });
      expect(migrated.presetId, 'default');
      expect(migrated.isDefaultPreset, isTrue);
      expect(migrated.systemPromptPrefix, '旧前置规则');
      expect(migrated.systemPrompt, isEmpty);
      expect(migrated.stopSequences, isEmpty);
    });

    test('Official NAI default preset omits sampling overrides, handles enable_thinking & per-model max_tokens cap', () {
      final defaultStory = sampleStory(
        params: TextGenerationParams.defaultPreset,
      );
      final assembly = TextContextAssembly.assemble(
        story: defaultStory,
        availableLorebooks: const [],
      );

      const xialong = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
        isOfficialNai: true,
        availableReasoningEfforts: ['off', 'on'],
        maxOutputTokensLimit: 6144,
      );
      const glm46 = TextModelOption(
        modelId: TextModels.glm46,
        displayName: 'GLM-4.6',
        badge: 'All Tiers',
        subtitle: '',
        isOfficialNai: true,
        availableReasoningEfforts: ['off', 'on'],
        maxOutputTokensLimit: 4096,
      );
      expect(xialong.supportsReasoningEffort, isTrue);
      expect(xialong.effectiveReasoningEfforts, ['off', 'on']);
      expect(glm46.supportsReasoningEffort, isTrue);

      // Default preset + Auto: 省略 temperature / top_p / enable_thinking，不发 repetition_penalty
      final autoBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: xialong,
          assembly: assembly,
          params: defaultStory.params,
        ),
      );
      expect(autoBody.containsKey('temperature'), isFalse);
      expect(autoBody.containsKey('top_p'), isFalse);
      expect(autoBody.containsKey('repetition_penalty'), isFalse);
      expect(autoBody.containsKey('enable_thinking'), isFalse);
      expect(autoBody['max_tokens'], 350);

      // Off: 显式 enable_thinking=false
      final offBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: glm46,
          assembly: assembly,
          params: TextGenerationParams.creative.copyWith(reasoningEffort: 'off'),
        ),
      );
      expect(offBody['enable_thinking'], isFalse);
      expect(offBody['temperature'], TextGenerationParams.creative.temperature);
      expect(offBody['top_p'], TextGenerationParams.creative.topP);
      expect(offBody['max_tokens'], TextGenerationParams.creative.maxTokens);

      // On: 显式 enable_thinking=true 且自动加 +2048 思考预算缓冲，封顶模型上限
      final onXialongBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: xialong,
          assembly: assembly,
          params: defaultStory.params.copyWith(
            reasoningEffort: 'on',
            maxTokens: 350,
          ),
        ),
      );
      expect(onXialongBody['enable_thinking'], isTrue);
      expect(onXialongBody['max_tokens'], 2398);

      final onGlmCappedBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: glm46,
          assembly: assembly,
          params: defaultStory.params.copyWith(
            reasoningEffort: 'on',
            maxTokens: 3500,
          ),
        ),
      );
      expect(onGlmCappedBody['enable_thinking'], isTrue);
      expect(onGlmCappedBody['max_tokens'], 4096);

      // 第三方模型默认不发采样且最大输出直接跟随 configuredMaxOutputTokens
      const openAiModel = TextModelOption(
        modelId: 'gpt-5',
        displayName: 'GPT-5',
        badge: 'OpenAI',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.openai.com/v1',
        protocol: 'openaiChatCompletions',
      );
      final thirdPartyBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: openAiModel,
          assembly: assembly,
          params: defaultStory.params.copyWith(
            reasoningEffort: 'high',
            sendThirdPartySampling: false,
          ),
        ),
      );
      expect(thirdPartyBody.containsKey('temperature'), isFalse);
      expect(thirdPartyBody.containsKey('top_p'), isFalse);
      expect(thirdPartyBody.containsKey('stop'), isFalse);
      expect(thirdPartyBody.containsKey('max_tokens'), isFalse);
      expect(thirdPartyBody['reasoning_effort'], 'high');

      const openAiWithConfiguredMax = TextModelOption(
        modelId: 'gpt-5',
        displayName: 'GPT-5',
        badge: 'OpenAI',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.openai.com/v1',
        protocol: 'openaiChatCompletions',
        configuredMaxOutputTokens: 64000,
      );
      final optInBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: openAiWithConfiguredMax,
          assembly: assembly,
          params: TextGenerationParams.creative.copyWith(
            sendThirdPartySampling: true,
            sendTemperature: true,
            sendTopP: false,
            sendStopSequences: true,
          ),
        ),
      );
      expect(optInBody['temperature'], TextGenerationParams.creative.temperature);
      expect(optInBody.containsKey('top_p'), isFalse);
      expect(optInBody['max_tokens'], 64000);
      expect(optInBody['stop'], isNotEmpty);
    });

    test('Official NAI suggestions use streaming + enable_thinking=false and third-party strips <think>', () {
      final story = sampleStory();
      const naiModel = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
        isOfficialNai: true,
        availableReasoningEfforts: ['off', 'on'],
        maxOutputTokensLimit: 6144,
      );
      final naiSugBody = NaiTextGenerationApiService.buildSuggestionsRequestBody(
        model: naiModel,
        story: story,
      );
      expect(naiSugBody['stream'], isTrue);
      expect(naiSugBody['enable_thinking'], isFalse);

      // 非流式解析兼容夹带 <think> 标签的正文
      final parsed = NaiTextGenerationApiService.parseSuggestionsResponse(
        '<think>先分析一下[不需要解析的草稿]</think>\n'
        '[{"mode":"do","label":"推开铁门","text":"用黄铜扳手抵住门缝缓缓推开铁门"}]',
      );
      // parseSuggestionsResponse 本身不剥 think，由 _extractNonStreamContent 先剥离；
      // 此处验证 ThinkTagStreamSplitter 剥离后可准确解析
      final splitter = ThinkTagStreamSplitter();
      final stripped =
          splitter.push(
            '<think>先分析一下[不需要解析的草稿]</think>\n'
            '[{"mode":"do","label":"推开铁门","text":"用黄铜扳手抵住门缝缓缓推开铁门"}]',
          ).content +
          splitter.flush().content;
      final cleanParsed = NaiTextGenerationApiService.parseSuggestionsResponse(
        stripped,
      );
      expect(cleanParsed.length, 1);
      expect(cleanParsed.first.label, '推开铁门');
      expect(parsed, isA<List<TextAdventureSuggestion>>());
    });

    test('Multi-protocol endpoints, modern adaptive reasoning & SSE extraction work across Responses / Anthropic / Gemini', () {
      final story = sampleStory(
        params: TextGenerationParams.creative.copyWith(
          reasoningEffort: 'medium',
          sendThirdPartySampling: true,
          sendTemperature: true,
          sendTopP: true,
        ),
      );
      final assembly = TextContextAssembly.assemble(
        story: story,
        availableLorebooks: const [],
      );

      // OpenAI Responses
      const respModel = TextModelOption(
        modelId: 'o3',
        displayName: 'o3',
        badge: 'OpenAI',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.openai.com/v1',
        protocol: 'openaiResponses',
        configuredMaxOutputTokens: 128000,
      );
      expect(
        NaiTextGenerationApiService.resolveEndpointUrl(respModel),
        'https://api.openai.com/v1/responses',
      );
      final respBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(model: respModel, assembly: assembly, params: story.params),
      );
      expect(respBody['instructions'], isNotEmpty);
      expect(respBody['reasoning'], {'effort': 'medium'});
      expect(respBody['max_output_tokens'], 128000);
      final respReason = NaiTextGenerationApiService.extractSseEvent(
        'data: {"type":"response.reasoning_summary_text.delta","delta":"先检查线索"}',
        protocol: 'openaiResponses',
      );
      expect(respReason.reasoning, '先检查线索');
      final respText = NaiTextGenerationApiService.extractSseEvent(
        'data: {"type":"response.output_text.delta","delta":"门轴轻响"}',
        protocol: 'openaiResponses',
      );
      expect(respText.content, '门轴轻响');

      // Modern Anthropic Messages (adaptive + output_config.effort, no legacy budget_tokens)
      const claudeAdaptive = TextModelOption(
        modelId: 'claude-opus-4-7',
        displayName: 'Claude Opus 4.7',
        badge: 'Anthropic',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.anthropic.com',
        protocol: 'anthropicMessages',
        reasoningProtocol: 'adaptive',
        catalogMaxOutputTokens: 64000,
      );
      expect(
        NaiTextGenerationApiService.resolveEndpointUrl(claudeAdaptive),
        'https://api.anthropic.com/v1/messages',
      );
      final claudeBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(model: claudeAdaptive, assembly: assembly, params: story.params),
      );
      expect(claudeBody['thinking'], {'type': 'adaptive'});
      expect(claudeBody['output_config'], {'effort': 'medium'});
      expect(claudeBody['max_tokens'], 64000);
      expect(claudeBody.containsKey('temperature'), isFalse);
      expect(claudeBody.containsKey('top_p'), isFalse);
      final claudeThink = NaiTextGenerationApiService.extractSseEvent(
        'data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"分析节奏"}}',
        protocol: 'anthropicMessages',
      );
      expect(claudeThink.reasoning, '分析节奏');

      // Legacy Anthropic budget model still sends budget_tokens when explicitly flagged
      const claudeLegacy = TextModelOption(
        modelId: 'claude-3-7-sonnet',
        displayName: 'Claude 3.7',
        badge: 'Anthropic',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.anthropic.com',
        protocol: 'anthropicMessages',
        reasoningFormat: 'anthropicBudget',
        configuredMaxOutputTokens: 32000,
      );
      final claudeLegacyBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(model: claudeLegacy, assembly: assembly, params: story.params),
      );
      expect(claudeLegacyBody['thinking'], {'type': 'enabled', 'budget_tokens': 8192});
      expect(claudeLegacyBody['max_tokens'], 32000);

      // Modern Gemini GenerateContent uses thinkingLevel
      const geminiModel = TextModelOption(
        modelId: 'gemini-3-pro',
        displayName: 'Gemini',
        badge: 'Google',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://generativelanguage.googleapis.com',
        protocol: 'geminiGenerateContent',
      );
      expect(
        NaiTextGenerationApiService.resolveEndpointUrl(geminiModel),
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-3-pro:streamGenerateContent?alt=sse',
      );
      final gemBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(model: geminiModel, assembly: assembly, params: story.params),
      );
      expect(
        (gemBody['generationConfig'] as Map)['thinkingConfig'],
        {'thinkingLevel': 'MEDIUM', 'includeThoughts': true},
      );
      expect((gemBody['generationConfig'] as Map).containsKey('maxOutputTokens'), isFalse);
      final gemEvent = NaiTextGenerationApiService.extractSseEvent(
        'data: {"candidates":[{"content":{"parts":[{"text":"思考中","thought":true},{"text":"雾气散开"}]}}]}',
        protocol: 'geminiGenerateContent',
      );
      expect(gemEvent.reasoning, '思考中');
      expect(gemEvent.content, '雾气散开');
    });

    test('Official NAI generateSuggestions collects SSE stream and selectModel normalizes effort', () async {
      final sse = [
        'data: {"choices":[{"delta":{"role":"assistant","content":""}}]}',
        'data: {"choices":[{"delta":{"content":"[{\\"mode\\":\\"do\\",\\"label\\":\\"推门探查\\","}}]}',
        'data: {"choices":[{"delta":{"content":"\\"text\\":\\"举灯推开铁门探查回廊\\"}]"}}]}',
        'data: [DONE]',
        '',
      ].join('\n');
      final adapter = _StreamStubAdapter(sse);
      final dio = Dio()..httpClientAdapter = adapter;
      final api = NaiTextGenerationApiService(
        dio: dio,
        readNaiAccessToken: () async => 'pst-test-token',
      );
      const xialong = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
        isOfficialNai: true,
        availableReasoningEfforts: ['off', 'on'],
        maxOutputTokensLimit: 6144,
      );
      const externalModel = TextModelOption(
        modelId: 'gpt-5',
        displayName: 'GPT-5',
        badge: 'OpenAI',
        subtitle: '',
        providerId: 'p1',
        isOfficialNai: false,
        availableReasoningEfforts: ['off', 'low', 'medium', 'high'],
      );
      final suggestions = await api.generateSuggestions(
        model: xialong,
        story: sampleStory(),
      );
      expect(adapter.lastBody?['stream'], isTrue);
      expect(adapter.lastBody?['enable_thinking'], isFalse);
      expect(suggestions.length, 1);
      expect(suggestions.first.label, '推门探查');
      expect(suggestions.first.text, '举灯推开铁门探查回廊');

      // 跨模型切换归一化：第三方 high 切回官方模型时自动回落 auto
      final tmp = await Directory.systemTemp.createTemp('text_studio_norm_');
      final storage = TextStudioStorageService(rootDirProvider: () async => tmp);
      addTearDown(() async {
        await storage.flush();
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final controller = TextStudioController(
        storage: storage,
        api: _FakeTextApi(const []),
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [xialong, externalModel],
      );
      await controller.ensureLoaded();
      controller.selectModelForActiveStory(externalModel);
      controller.updateParams(
        controller.state.activeStory!.params.copyWith(reasoningEffort: 'high'),
      );
      expect(controller.state.activeStory!.params.reasoningEffort, 'high');

      controller.selectModelForActiveStory(xialong);
      expect(controller.state.activeStory!.params.reasoningEffort, 'auto');
      controller.dispose();
    });

    test('OpenCode Go injects x-opencode-session, preserves max reasoning, caps suggestion tokens and decodes stream HTTP 400 errors', () async {
      final story = sampleStory(
        params: TextGenerationParams.defaultPreset.copyWith(
          reasoningEffort: 'max',
        ),
      );
      final assembly = TextContextAssembly.assemble(
        story: story,
        availableLorebooks: const [],
      );
      const glmGo = TextModelOption(
        modelId: 'glm-5.3',
        displayName: 'GLM-5.3',
        badge: 'OpenCode Go',
        subtitle: 'https://opencode.ai/inference/go/openai/v1',
        providerId: 'opencode_go',
        isOfficialNai: false,
        baseUrl: 'https://opencode.ai/inference/go/openai/v1',
        protocol: 'openaiChatCompletions',
        availableReasoningEfforts: ['low', 'high', 'max'],
        configuredMaxOutputTokens: 131072,
        providerPreset: 'openCodeGo',
        isOfficialOpenCode: true,
      );

      // 1) 主请求保留 max 思考强度、允许合并 body 覆写但不覆盖 stream/model
      final reqBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: glmGo,
          assembly: assembly,
          params: story.params,
          externalBodyOverrides: const {
            'stream': false,
            'model': 'evil',
            'extra_flag': true,
          },
        ),
      );
      expect(reqBody['reasoning_effort'], 'max');
      expect(reqBody['max_tokens'], 131072);
      expect(reqBody['stream'], isTrue);
      expect(reqBody['model'], 'glm-5.3');
      expect(reqBody['extra_flag'], isTrue);

      // 2) OpenAI Chat 预设使用 max_completion_tokens
      const openAiChat = TextModelOption(
        modelId: 'gpt-5',
        displayName: 'GPT-5',
        badge: 'OpenAI',
        subtitle: 'https://api.openai.com/v1',
        isOfficialNai: false,
        baseUrl: 'https://api.openai.com/v1',
        protocol: 'openaiChatCompletions',
        configuredMaxOutputTokens: 16384,
        providerPreset: 'openaiChat',
      );
      final openAiBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: openAiChat,
          assembly: assembly,
          params: TextGenerationParams.defaultPreset,
        ),
      );
      expect(openAiBody['max_completion_tokens'], 16384);
      expect(openAiBody.containsKey('max_tokens'), isFalse);

      // 3) 第三方快捷建议上限夹紧至 4096，防止 131072 / 1048576 触发网关或 Anthropic 400
      final sugBody = NaiTextGenerationApiService.buildSuggestionsRequestBody(
        model: glmGo,
        story: story,
      );
      expect(sugBody['max_tokens'], 4096);
      expect(sugBody['stream'], isFalse);

      // 4) 请求头：官方 OpenCode 自动带 x-opencode-session 且不带 NovelAI UA；自定义中转不加
      final goHeaders = NaiTextGenerationApiService.buildHeaders(
        glmGo,
        'oc_secret_key_12345',
        stream: true,
        sessionId: 'text-studio-s1',
      );
      expect(goHeaders['x-opencode-session'], 'text-studio-s1');
      expect(goHeaders['Authorization'], 'Bearer oc_secret_key_12345');
      expect(goHeaders.containsKey('User-Agent'), isFalse);

      final relayHeaders = NaiTextGenerationApiService.buildHeaders(
        openAiChat,
        'sk-test',
        stream: true,
        sessionId: 'text-studio-s1',
      );
      expect(relayHeaders.containsKey('x-opencode-session'), isFalse);

      // 5) 实发流式请求验证头透传，并验证本地 Ollama 允许无 API Key
      final okSse = [
        'data: {"choices":[{"delta":{"reasoning_content":"先想一下","content":"游园地大门吱呀开启。"}}]}',
        'data: [DONE]',
        '',
      ].join('\n');
      final okAdapter = _StreamStubAdapter(okSse);
      final okApi = NaiTextGenerationApiService(
        dio: Dio()..httpClientAdapter = okAdapter,
        readNaiAccessToken: () async => null,
      );
      final chunks = await okApi
          .generateStream(
            TextGenerationRequest(
              model: glmGo,
              assembly: assembly,
              params: story.params,
              externalApiKey: 'oc_secret_key_12345',
              sessionId: 'text-studio-story-42',
              externalHeaders: const {'X-Custom-Trace': 'trace-1'},
            ),
          )
          .toList();
      expect(okAdapter.lastHeaders?['x-opencode-session'], 'text-studio-story-42');
      expect(okAdapter.lastHeaders?['X-Custom-Trace'], 'trace-1');
      expect(chunks.map((c) => c.delta).join(), '游园地大门吱呀开启。');
      expect(chunks.map((c) => c.reasoningDelta).join(), '先想一下');

      const ollamaModel = TextModelOption(
        modelId: 'qwen3:8b',
        displayName: 'Qwen3',
        badge: 'Ollama',
        subtitle: 'http://127.0.0.1:11434/v1',
        isOfficialNai: false,
        baseUrl: 'http://127.0.0.1:11434/v1',
        protocol: 'ollamaChatCompletions',
      );
      final ollamaChunks = await okApi
          .generateStream(
            TextGenerationRequest(
              model: ollamaModel,
              assembly: assembly,
              params: TextGenerationParams.defaultPreset,
              externalApiKey: null,
            ),
          )
          .toList();
      expect(ollamaChunks.map((c) => c.delta).join(), '游园地大门吱呀开启。');

      // 6) 流式 HTTP 400 错误体正确解码并脱敏（绝不泄露密钥）
      final errAdapter = _StreamStubAdapter(
        '{"type":"error","error":{"type":"MissingSessionID","message":"Missing header for key oc_secret_key_12345"}}',
        statusCode: 400,
        contentType: 'application/json',
      );
      final errApi = NaiTextGenerationApiService(
        dio: Dio()..httpClientAdapter = errAdapter,
        readNaiAccessToken: () async => null,
      );
      await expectLater(
        () => errApi
            .generateStream(
              TextGenerationRequest(
                model: glmGo,
                assembly: assembly,
                params: story.params,
                externalApiKey: 'oc_secret_key_12345',
              ),
            )
            .toList(),
        throwsA(
          isA<TextGenerationApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having(
                (e) => e.message,
                'message',
                allOf(
                  contains('HTTP 400: Missing header for key [redacted]'),
                  isNot(contains('oc_secret_key_12345')),
                ),
              ),
        ),
      );
    });

    test('textStudioAvailableModelsProvider resolves OpenCode Go per-model protocol and baseUrl', () {
      final goProvider = ProviderPreset.openCodeGo.createConfig(
        id: 'opencode_go',
      );
      final config = PromptAssistantConfigState.defaults().copyWith(
        providers: [goProvider],
        models: const [
          ModelConfig(
            name: 'glm-5.3',
            displayName: 'GLM-5.3',
            providerId: 'opencode_go',
            maxOutputTokens: 131072,
          ),
          ModelConfig(
            name: 'minimax-m3',
            displayName: 'MiniMax-M3',
            providerId: 'opencode_go',
          ),
          ModelConfig(
            name: 'qwen4-max',
            displayName: 'Qwen4 Max',
            providerId: 'opencode_go',
          ),
          ModelConfig(
            name: 'gpt-6-luna',
            displayName: 'GPT-6 Luna',
            providerId: 'opencode_go',
          ),
          ModelConfig(
            name: 'gemini-4-argon',
            displayName: 'Gemini 4 Argon',
            providerId: 'opencode_go',
          ),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          promptAssistantConfigProvider.overrideWith(
            (ref) => _StaticPromptAssistantConfigNotifier(config),
          ),
        ],
      );
      addTearDown(container.dispose);

      final models = container.read(textStudioAvailableModelsProvider);
      TextModelOption byId(String id) =>
          models.firstWhere((m) => !m.isOfficialNai && m.modelId == id);

      final glm = byId('glm-5.3');
      expect(glm.protocol, 'openaiChatCompletions');
      expect(glm.baseUrl, 'https://opencode.ai/inference/go/openai/v1');
      expect(glm.isOfficialOpenCode, isTrue);

      final minimax = byId('minimax-m3');
      expect(minimax.protocol, 'anthropicMessages');
      expect(minimax.baseUrl, 'https://opencode.ai/inference/go/anthropic/v1');
      expect(minimax.isOfficialOpenCode, isTrue);

      final qwen4 = byId('qwen4-max');
      expect(qwen4.protocol, 'anthropicMessages');
      expect(qwen4.baseUrl, 'https://opencode.ai/inference/go/anthropic/v1');

      final gpt = byId('gpt-6-luna');
      expect(gpt.protocol, 'openaiResponses');
      expect(gpt.baseUrl, 'https://opencode.ai/inference/go/openai/v1');

      final gemini = byId('gemini-4-argon');
      expect(gemini.protocol, 'geminiGenerateContent');
      expect(gemini.baseUrl, 'https://opencode.ai/inference/go/google/v1beta');
    });

    test('stopGeneration cleans up empty AI block and retryLastBlock resends failed steering without duplicating player input', () async {
      final tmp = await Directory.systemTemp.createTemp('text_studio_retry_');
      final storage = TextStudioStorageService(rootDirProvider: () async => tmp);
      addTearDown(() async {
        await storage.flush();
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final controllableApi = _ControllableTextApi();
      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
      );
      final controller = TextStudioController(
        storage: storage,
        api: controllableApi,
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [model],
      );
      addTearDown(controller.dispose);
      await controller.ensureLoaded();

      final initialBlocks = controller.state.activeStory!.blocks.length;

      // 1) 仍在思考、尚未吐正文时点击停止：空 AI 占位块必须被清理，不留空蓝框
      final run1 = controller.submitAndGenerate(rawInput: '绕到旋转木马后方');
      await Future<void>.delayed(Duration.zero);
      controllableApi.emit(
        const TextStreamChunk(
          delta: '',
          reasoningDelta: 'Analyzing the carousel...',
          tokensGenerated: 0,
          tokensPerSecond: 0,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.thinkingText, 'Analyzing the carousel...');
      expect(controller.state.thinkingCompleted, isFalse);

      controller.stopGeneration();
      await run1.timeout(const Duration(seconds: 2));
      // 只新增了 1 条玩家行动块，空 AI 块已清理
      expect(controller.state.activeStory!.blocks.length, initialBlocks + 1);
      expect(
        controller.state.activeStory!.blocks.last.source,
        TextBlockSource.doAction,
      );

      // 2) B9-4: 第三方非 Pi 兜底故事的幕后（OOC）请求报错：记录 generationError，点重试原样重发幕后指令且不重复插块
      controller.createStory(
        mode: TextStoryMode.adventure,
        title: '第三方兜底测试',
        opening: '钟楼雨夜。',
        engine: TextStoryEngine.thirdParty,
      );
      final tpInitialBlocks = controller.state.activeStory!.blocks.length;
      controller.setComposerMode(TextComposerMode.ooc);
      controllableApi.failNextWith = const TextGenerationApiException(
        statusCode: 502,
        message: 'HTTP 502: Bad Gateway',
      );
      await controller.submitAndGenerate(rawInput: '让广播在此刻突然中断');
      expect(controller.state.generationError, 'HTTP 502: Bad Gateway');
      // 第三方双边幕后会记录 1 条玩家幕后块（oocUser），报错后空 AI 块已清理
      expect(controller.state.activeStory!.blocks.length, tpInitialBlocks + 1);
      expect(
        controller.state.activeStory!.blocks.last.source,
        TextBlockSource.oocUser,
      );

      controllableApi.failNextWith = null;
      controllableApi.autoReply = '广播在半句处戛然而止，雨声陡然放大。';
      await controller.retryLastBlock();
      expect(controller.state.generationError, isNull);
      // 重试绝不重复插入玩家幕后块，仅补回 1 条 GM 幕后回复
      expect(controller.state.activeStory!.blocks.length, tpInitialBlocks + 2);
      expect(
        controller.state.activeStory!.blocks.last.activeText,
        '广播在半句处戛然而止，雨声陡然放大。',
      );
      // 核验重试确实原样带上了刚才的幕后指令
      expect(
        controllableApi.capturedRequests.last.assembly.messages.last['content'],
        contains('让广播在此刻突然中断'),
      );
    });

    test('legacy TextStory.fromJson auto-infers dual engine and selectModelForActiveStory blocks cross-engine switch', () async {
      final legacyOfficial = TextStory.fromJson(const {
        'id': 'legacy_nai',
        'mode': 'adventure',
        'title': '旧官方故事',
        'modelId': TextModels.xialongV1,
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-01T00:00:00.000Z',
      });
      expect(legacyOfficial.engine, TextStoryEngine.officialNai);

      final legacyThirdParty = TextStory.fromJson(const {
        'id': 'legacy_ext',
        'mode': 'story',
        'title': '旧第三方故事',
        'modelId': 'claude-opus-4-7',
        'providerId': 'anthropic_main',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-01T00:00:00.000Z',
      });
      expect(legacyThirdParty.engine, TextStoryEngine.thirdParty);

      final tmp = await Directory.systemTemp.createTemp('text_studio_engine_');
      final storage = TextStudioStorageService(rootDirProvider: () async => tmp);
      addTearDown(() async {
        await storage.flush();
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      const naiA = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
      );
      const naiB = TextModelOption(
        modelId: TextModels.glm46,
        displayName: 'GLM-4.6',
        badge: 'NAI',
        subtitle: '',
      );
      const extClaude = TextModelOption(
        modelId: 'claude-opus-4-7',
        displayName: 'Claude Opus 4.7',
        badge: 'Anthropic',
        subtitle: 'https://api.anthropic.com',
        isOfficialNai: false,
        providerId: 'anthropic_main',
        protocol: 'anthropicMessages',
        availableReasoningEfforts: ['low', 'medium', 'high'],
      );
      const extGpt = TextModelOption(
        modelId: 'gpt-5.4',
        displayName: 'GPT-5.4',
        badge: 'OpenAI',
        subtitle: 'https://api.openai.com/v1',
        isOfficialNai: false,
        providerId: 'openai_main',
        protocol: 'openaiResponses',
        availableReasoningEfforts: ['minimal', 'low', 'medium', 'high'],
      );

      final fakeApi = _FakeTextApi(const []);
      final controller = TextStudioController(
        storage: storage,
        api: fakeApi,
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [naiA, naiB, extClaude, extGpt],
      );
      addTearDown(controller.dispose);
      await controller.ensureLoaded();

      // 官方故事允许切换官方模型，阻止跨引擎切第三方
      expect(controller.state.activeStory!.engine, TextStoryEngine.officialNai);
      controller.selectModelForActiveStory(extClaude);
      expect(controller.state.activeStory!.modelId, TextModels.xialongV1);
      expect(controller.state.activeStory!.providerId, isNull);

      controller.selectModelForActiveStory(naiB);
      expect(controller.state.activeStory!.modelId, TextModels.glm46);

      // 创建第三方故事：锁定 thirdParty，阻止切官方，允许同类第三方模型切换
      controller.createStory(
        mode: TextStoryMode.adventure,
        title: '雾都调查',
        engine: TextStoryEngine.thirdParty,
      );
      expect(controller.state.activeStory!.engine, TextStoryEngine.thirdParty);
      expect(controller.state.activeStory!.modelId, 'claude-opus-4-7');
      controller.selectModelForActiveStory(naiA);
      expect(controller.state.activeStory!.modelId, 'claude-opus-4-7');
      controller.selectModelForActiveStory(extGpt);
      expect(controller.state.activeStory!.modelId, 'gpt-5.4');
      expect(controller.state.activeStory!.providerId, 'openai_main');
    });

    test('suggestions lowest reasoning effort resolves per model across protocols including max-only edge case', () {
      const openaiModel = TextModelOption(
        modelId: 'gpt-5.4',
        displayName: 'GPT-5.4',
        badge: 'OpenAI',
        subtitle: '',
        isOfficialNai: false,
        protocol: 'openaiResponses',
        availableReasoningEfforts: ['minimal', 'low', 'medium', 'high'],
      );
      const claudeModel = TextModelOption(
        modelId: 'claude-opus-4-7',
        displayName: 'Claude Opus 4.7',
        badge: 'Anthropic',
        subtitle: '',
        isOfficialNai: false,
        protocol: 'anthropicMessages',
        availableReasoningEfforts: ['low', 'medium', 'high', 'max'],
      );
      const kimiMaxOnly = TextModelOption(
        modelId: 'kimi-k3',
        displayName: 'Kimi K3',
        badge: 'Moonshot',
        subtitle: '',
        isOfficialNai: false,
        protocol: 'openaiChatCompletions',
        availableReasoningEfforts: ['max'],
      );
      const naiOfficial = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
        isOfficialNai: true,
        availableReasoningEfforts: ['off', 'on'],
      );

      expect(
        NaiTextGenerationApiService.resolveSuggestionsReasoningEffort(
          openaiModel,
          'min',
        ),
        'minimal',
      );
      expect(
        NaiTextGenerationApiService.resolveSuggestionsReasoningEffort(
          claudeModel,
          'min',
        ),
        'low',
      );
      expect(
        NaiTextGenerationApiService.resolveSuggestionsReasoningEffort(
          kimiMaxOnly,
          'min',
        ),
        'max',
      );
      expect(
        NaiTextGenerationApiService.resolveSuggestionsReasoningEffort(
          naiOfficial,
          'min',
        ),
        'off',
      );
      expect(
        NaiTextGenerationApiService.resolveSuggestionsReasoningEffort(
          openaiModel,
          'high',
        ),
        'high',
      );

      final story = TextStudioStorageService.buildDefaultStarterStories().first;
      final oaBody = NaiTextGenerationApiService.buildSuggestionsRequestBody(
        model: openaiModel,
        story: story,
        reasoningEffort: 'min',
      );
      expect((oaBody['reasoning'] as Map)['effort'], 'minimal');

      final claudeBody =
          NaiTextGenerationApiService.buildSuggestionsRequestBody(
            model: claudeModel,
            story: story,
            reasoningEffort: 'min',
          );
      expect(
        (claudeBody['output_config'] as Map)['effort'],
        'low',
      );

      final naiBody = NaiTextGenerationApiService.buildSuggestionsRequestBody(
        model: naiOfficial,
        story: story,
        reasoningEffort: 'min',
      );
      expect(naiBody['enable_thinking'], isFalse);
    });

    test('Story Codex enforces story isolation, shared groups, batch move, and cascade delete', () async {
      final tmp = await Directory.systemTemp.createTemp('text_studio_codex_');
      final storage = TextStudioStorageService(rootDirProvider: () async => tmp);
      addTearDown(() async {
        await storage.flush();
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
      );
      final controller = TextStudioController(
        storage: storage,
        api: _FakeTextApi(const []),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [model],
      );
      addTearDown(controller.dispose);
      await controller.ensureLoaded();

      final storyA = controller.state.activeStory!;
      controller.createStory(
        mode: TextStoryMode.story,
        title: '第二故事 · 沙海',
        opening: '风沙漫过石碑。',
      );
      final storyB = controller.state.activeStory!;

      // 添加故事 B 专属词条、共享组词条与未归类词条
      controller.addLorebook(
        name: '沙海石碑',
        keys: const ['石碑'],
        content: '只有故事 B 可见的专属词条。',
        storyId: storyB.id,
      );
      final group = controller.addLorebookGroup(
        name: '公共魔法法则',
        description: '跨故事复用',
      );
      controller.addLorebook(
        name: '以太共鸣',
        keys: const ['以太'],
        content: '所有挂载此共享组的故事共享。',
        groupId: group.id,
      );
      controller.addLorebook(
        name: '遗留未归类词条',
        keys: const ['遗留'],
        content: '待归类到具体故事。',
      );

      // 故事 B 看不到故事 A 专属词条，也看不到未挂载的共享组词条；兼容未归类/通用词条
      final storyAOnlyName = controller.state.lorebooks
          .firstWhere((e) => e.storyId == storyA.id)
          .name;
      final storyBEntriesBefore = controller.state.lorebooks
          .where((e) => e.appliesToStory(storyB))
          .map((e) => e.name)
          .toList();
      expect(storyBEntriesBefore, contains('沙海石碑'));
      expect(storyBEntriesBefore, isNot(contains(storyAOnlyName)));
      expect(storyBEntriesBefore, isNot(contains('以太共鸣')));
      expect(storyBEntriesBefore, contains('遗留未归类词条'));

      // 挂载共享组后，故事 B 立即生效共享词条
      controller.toggleStoryAttachedLoreGroup(storyB.id, group.id);
      final updatedB = controller.state.stories.firstWhere(
        (s) => s.id == storyB.id,
      );
      final storyBEntriesAfter = controller.state.lorebooks
          .where((e) => e.appliesToStory(updatedB))
          .map((e) => e.name)
          .toList();
      expect(storyBEntriesAfter, containsAll(['沙海石碑', '以太共鸣']));

      // 批量归入未归类词条到故事 B：此后故事 A 不再看到它
      final unassignedIds = controller.state.lorebooks
          .where((e) => e.isUnassigned)
          .map((e) => e.id)
          .toList();
      expect(unassignedIds, isNotEmpty);
      controller.batchMoveLorebooks(unassignedIds, storyId: storyB.id);
      expect(
        controller.state.lorebooks.where((e) => e.isUnassigned),
        isEmpty,
      );
      expect(
        controller.state.lorebooks
            .where((e) => e.appliesToStory(storyA))
            .map((e) => e.name),
        isNot(contains('遗留未归类词条')),
      );

      // 删除故事 B：级联删除故事 B 专属词条，保留共享组与故事 A 的词条
      await controller.deleteStory(storyB.id);
      final remainingNames = controller.state.lorebooks
          .map((e) => e.name)
          .toList();
      expect(remainingNames, isNot(contains('沙海石碑')));
      expect(remainingNames, isNot(contains('遗留未归类词条')));
      expect(remainingNames, contains('以太共鸣'));
      expect(
        controller.state.lorebooks.any((e) => e.storyId == storyA.id),
        isTrue,
      );
    });

    test('B10: story folders CRUD/persistence, fork preserves folderId, and mode-targeted suggestions merge', () async {
      final tmp = await Directory.systemTemp.createTemp('text_studio_b10_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final storage = TextStudioStorageService(rootDirProvider: () async => tmp);
      const tpModel = TextModelOption(
        modelId: 'deepseek-chat',
        displayName: 'DeepSeek',
        badge: 'DeepSeek',
        subtitle: 'Third Party',
        isOfficialNai: false,
        providerId: 'deepseek',
      );
      final api = _FakeTextApi(const []);
      final controller = TextStudioController(
        storage: storage,
        api: api,
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [tpModel],
      );
      addTearDown(controller.dispose);
      await controller.ensureLoaded();

      // 1. Folder CRUD + creating story inside folder
      final folder = controller.createFolder(
        name: '苍羽澪的冒险',
        iconName: 'feather',
      );
      expect(controller.state.folders.length, 1);
      expect(folder.iconName, 'feather');

      controller.createStory(
        mode: TextStoryMode.adventure,
        title: '汐见町的夏天',
        opening: '海风带着盐味吹过防波堤。',
        engine: TextStoryEngine.thirdParty,
        folderId: folder.id,
      );
      final mioStory = controller.state.activeStory!;
      expect(mioStory.folderId, folder.id);

      // Update lorebook category icons and fork story -> preserves both folderId and category icons
      controller.updateLorebookCategories(
        storyId: mioStory.id,
        categories: const ['PTQ特殊异常', '角色'],
        categoryIcons: const {'PTQ特殊异常': 'anomaly', '角色': 'person'},
      );
      controller.forkStoryFromBlock(
        mioStory.blocks.first.id,
        title: '汐见町 · 雨夜线',
      );
      final forked = controller.state.activeStory!;
      expect(forked.folderId, folder.id);
      expect(forked.lorebookCategoryIcons['PTQ特殊异常'], 'anomaly');

      // 2. Targeted suggestion refresh preserves opposite mode pool
      await controller.refreshSuggestions(avoidCurrent: false);
      final initialDo = controller.state.activeStory!.suggestions
          .where((s) => s.mode == TextComposerMode.doAction)
          .map((s) => s.text)
          .toList();
      final initialSay = controller.state.activeStory!.suggestions
          .where((s) => s.mode == TextComposerMode.sayAction)
          .map((s) => s.text)
          .toList();
      expect(initialDo.length, 2);
      expect(initialSay.length, 2);

      await controller.refreshSuggestions(
        avoidCurrent: true,
        targetMode: TextComposerMode.sayAction,
      );
      expect(api.capturedSuggestionsCalls.last.targetMode, TextComposerMode.sayAction);
      final afterSayRefresh = controller.state.activeStory!.suggestions;
      expect(
        afterSayRefresh
            .where((s) => s.mode == TextComposerMode.doAction)
            .map((s) => s.text)
            .toList(),
        initialDo,
      );
      expect(
        afterSayRefresh
            .where((s) => s.mode == TextComposerMode.sayAction)
            .map((s) => s.text)
            .toList(),
        ['定向对话建议 #2'],
      );

      // 3. Reload from disk confirms folders & story folderId persisted
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final reloaded = TextStudioController(
        storage: storage,
        api: api,
        readExternalApiKey: (_) async => 'sk-test',
        readAvailableModels: () => const [tpModel],
      );
      addTearDown(reloaded.dispose);
      await reloaded.ensureLoaded();
      expect(reloaded.state.folders.map((f) => f.name), ['苍羽澪的冒险']);
      expect(
        reloaded.state.stories.firstWhere((s) => s.id == mioStory.id).folderId,
        folder.id,
      );

      // 4. Deleting folder safely returns stories to root without deleting them
      reloaded.deleteFolder(folder.id);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(reloaded.state.folders, isEmpty);
      expect(
        reloaded.state.stories.any((s) => s.id == mioStory.id),
        isTrue,
      );
      expect(
        reloaded.state.stories.firstWhere((s) => s.id == mioStory.id).folderId,
        isNull,
      );
    });

    test('B11: editAndResendUserBlock rewinds trailing turns and regenerates from revised user message', () async {
      final tempDir = await Directory.systemTemp.createTemp('text_studio_b11_');
      final storage = TextStudioStorageService(
        rootDirProvider: () async => tempDir,
      );
      addTearDown(() async {
        await storage.flush();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final api = _ControllableTextApi()..autoReply = '这是编辑重发后的全新回复。';
      const naiModel = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'NAI',
        subtitle: 'NovelAI',
        isOfficialNai: true,
        contextLimit: 28672,
      );

      final controller = TextStudioController(
        storage: storage,
        api: api,
        readAvailableModels: () => const [naiModel],
        readExternalApiKey: (_) async => null,
      );
      addTearDown(controller.dispose);
      await controller.ensureLoaded();

      final story = controller.createStory(
        mode: TextStoryMode.adventure,
        title: '编辑重发测试',
        opening: '海风吹过防波堤。',
        engine: TextStoryEngine.officialNai,
      );
      controller.setComposerMode(TextComposerMode.doAction);
      await controller.submitAndGenerate(rawInput: '第一次行动');
      await controller.submitAndGenerate(rawInput: '第二次行动');

      final before = controller.state.activeStory!;
      expect(before.id, story.id);
      expect(before.blocks.length, 5); // opening + do1 + ai1 + do2 + ai2
      final firstUserBlock = before.blocks[1];
      expect(firstUserBlock.source, TextBlockSource.doAction);

      api.autoReply = '重发后的全新分支剧情！';
      await controller.editAndResendUserBlock(
        firstUserBlock.id,
        '你转身走向灯塔。',
      );

      final after = controller.state.activeStory!;
      expect(after.blocks.length, 3); // opening + edited do1 + fresh ai
      expect(after.blocks[1].id, firstUserBlock.id);
      expect(after.blocks[1].activeText, '你转身走向灯塔。');
      expect(after.blocks[2].source, TextBlockSource.ai);
      expect(after.blocks[2].activeText, '重发后的全新分支剧情！');
    });

    test('official NAI strictly isolates persona, visual stage & stage mutations', () {
      final now = DateTime(2026, 12, 11);
      final persona = TextPersona(
        id: 'p_lead',
        name: '林夜',
        stageEntity: const TextStageEntity(
          id: 'linye',
          name: '林夜',
          variants: [
            TextStageSpriteVariant(
              id: 'neutral',
              fileName: 'persona:p_lead/neutral.png',
            ),
          ],
        ),
        createdAt: now,
        updatedAt: now,
      );
      final officialStory = TextStory(
        id: 's_off_iso',
        title: '纯官方故事',
        engine: TextStoryEngine.officialNai,
        mode: TextStoryMode.adventure,
        personaId: 'p_lead',
        mountedPersonaIds: const ['p_lead'],
        stageEntities: const [
          TextStageEntity(
            id: 'prop',
            name: '无线电',
            variants: [
              TextStageSpriteVariant(id: 'idle', fileName: 'radio.png'),
            ],
          ),
        ],
        stageBackdrops: const [
          TextStageBackdropAsset(
            id: 'bg1',
            name: '雨夜',
            fileName: 'bg1.png',
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      final state = TextStudioState(
        stories: [officialStory],
        personas: [persona],
        activeStoryId: officialStory.id,
      );

      expect(state.resolvePersonaFor(officialStory), isNull);
      expect(state.activePersona, isNull);
      expect(state.resolveMountedCastFor(officialStory), isEmpty);
      expect(state.resolveStageEntitiesFor(officialStory), isEmpty);
      expect(state.hasVisualStageAssetsFor(officialStory), isFalse);
    });
  });
}

class _ControllableTextApi extends NaiTextGenerationApiService {
  _ControllableTextApi()
    : super(dio: Dio(), readNaiAccessToken: () async => 'pst-test-token');

  final List<TextGenerationRequest> capturedRequests = [];
  StreamController<TextStreamChunk>? _activeStream;
  Object? failNextWith;
  String? autoReply;

  void emit(TextStreamChunk chunk) => _activeStream?.add(chunk);

  @override
  Stream<TextStreamChunk> generateStream(
    TextGenerationRequest request, {
    CancelToken? cancelToken,
  }) {
    capturedRequests.add(request);
    if (failNextWith != null) {
      final err = failNextWith!;
      return Stream<TextStreamChunk>.error(err);
    }
    if (autoReply != null) {
      final text = autoReply!;
      return Stream<TextStreamChunk>.fromIterable([
        TextStreamChunk(
          delta: text,
          tokensGenerated: 10,
          tokensPerSecond: 20,
        ),
        const TextStreamChunk(
          delta: '',
          tokensGenerated: 10,
          tokensPerSecond: 20,
          done: true,
        ),
      ]);
    }
    _activeStream = StreamController<TextStreamChunk>();
    return _activeStream!.stream;
  }

  @override
  Future<List<TextAdventureSuggestion>> generateSuggestions({
    required TextModelOption model,
    required TextStory story,
    String? externalApiKey,
    String? sessionId,
    Map<String, String> externalHeaders = const {},
    Map<String, dynamic> externalBodyOverrides = const {},
    String reasoningEffort = 'min',
    List<TextAdventureSuggestion> avoidSuggestions = const [],
    TextComposerMode? targetMode,
    CancelToken? cancelToken,
  }) async => const [];
}

class _StaticPromptAssistantConfigNotifier
    extends StateNotifier<PromptAssistantConfigState>
    implements PromptAssistantConfigNotifier {
  _StaticPromptAssistantConfigNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
