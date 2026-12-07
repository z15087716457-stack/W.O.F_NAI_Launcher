import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _FakeTextApi extends NaiTextGenerationApiService {
  _FakeTextApi(this._responses)
    : super(dio: Dio(), readNaiAccessToken: () async => 'pst-test-token');

  final List<List<String>> _responses;
  final List<TextGenerationRequest> captured = [];
  final List<List<TextAdventureSuggestion>> capturedAvoid = [];
  var _callCount = 0;
  var _suggestionCallCount = 0;

  @override
  Future<List<TextAdventureSuggestion>> generateSuggestions({
    required TextModelOption model,
    required TextStory story,
    String? externalApiKey,
    List<TextAdventureSuggestion> avoidSuggestions = const [],
    CancelToken? cancelToken,
  }) async {
    capturedAvoid.add(avoidSuggestions);
    _suggestionCallCount++;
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
        formatAdventurePlayerInput(TextComposerMode.sayAction, '有人吗？'),
        '你说道：“有人吗？”',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.doAction, 'open the gate'),
        'You open the gate',
      );
      expect(
        formatAdventurePlayerInput(TextComposerMode.sayAction, 'Who is there?'),
        'You say, "Who is there?"',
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
      expect(assembly.messages.first['content'], contains('Location: 钟楼三层'));
      expect(assembly.messages.first['content'], contains('Inventory: 煤油灯, 银钥'));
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

      // 1b. Auto-refreshed suggestions after AI turn + manual refresh avoids current
      await Future<void>.delayed(Duration.zero);
      story = controller.state.activeStory!;
      expect(story.suggestions.first.text, '动态行动建议 #1');
      expect(story.suggestions.length, 4);
      await controller.refreshSuggestions(avoidCurrent: true);
      story = controller.state.activeStory!;
      expect(story.suggestions.first.text, '动态行动建议 #2');
      expect(api.capturedAvoid.last.first.text, '动态行动建议 #1');
      expect(api.capturedAvoid.last.length, 4);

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

      // 7. Custom sampling presets & custom scenarios CRUD + persistence
      final preset = controller.saveCustomPreset(
        name: '冷峻悬疑',
        description: '低温度强连贯',
        params: TextGenerationParams.balanced.copyWith(temperature: 0.72),
      );
      expect(controller.state.customPresets.length, 1);
      final scenario = controller.saveCustomScenario(
        mode: TextStoryMode.adventure,
        title: '深海潜艇 · 失联信号',
        description: '密闭空间科幻探索',
        opening: '声呐屏幕突然跳出一个不该存在的轮廓。',
      );
      expect(controller.state.customScenarios.length, 1);

      await storage.flush();
      final reloaded = await storage.loadAll();
      expect(reloaded.customPresets.single.id, preset.id);
      expect(reloaded.customPresets.single.params.temperature, 0.72);
      expect(reloaded.customScenarios.single.id, scenario.id);
      expect(reloaded.customScenarios.single.isCustom, isTrue);

      controller.deleteCustomPreset(preset.id);
      controller.deleteCustomScenario(scenario.id);
      expect(controller.state.customPresets, isEmpty);
      expect(controller.state.customScenarios, isEmpty);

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

    test('ContextAssembly honors systemPromptPrefix, builtinPromptMode and postHistoryInstruction', () {
      final keepStory = sampleStory(
        params: TextGenerationParams.balanced.copyWith(
          systemPromptPrefix: '【前置规则】始终保持简体中文。',
          builtinPromptMode: 'keep',
          systemPrompt: '【追加文风】注重冷硬侦探感。',
          postHistoryInstruction: '【尾段指令】直接续写下一段正文，不输出解释。',
        ),
      );
      final keepAssembly = TextContextAssembly.assemble(
        story: keepStory,
        availableLorebooks: const [],
      );
      final keepSys = keepAssembly.messages.first['content']!;
      expect(keepSys.indexOf('【前置规则】'), lessThan(keepSys.indexOf('immersive second-person text adventure')));
      expect(keepSys.indexOf('immersive second-person text adventure'), lessThan(keepSys.indexOf('【追加文风】')));
      expect(keepAssembly.messages.last['content'], contains('【尾段指令】直接续写下一段正文'));

      final replaceStory = sampleStory(
        params: TextGenerationParams.balanced.copyWith(
          systemPromptPrefix: '【全局前缀】',
          builtinPromptMode: 'replace',
          systemPrompt: '【纯自定义系统提示】',
        ),
      );
      final replaceAssembly = TextContextAssembly.assemble(
        story: replaceStory,
        availableLorebooks: const [],
      );
      final replaceSys = replaceAssembly.messages.first['content']!;
      expect(replaceSys, contains('【全局前缀】'));
      expect(replaceSys, contains('【纯自定义系统提示】'));
      expect(replaceSys, isNot(contains('immersive second-person text adventure')));
    });

    test('Official NAI keeps native payload untouched while third-party omits sampling by default', () {
      final story = sampleStory(
        params: TextGenerationParams.balanced.copyWith(
          reasoningEffort: 'high',
          sendThirdPartySampling: false,
        ),
      );
      final assembly = TextContextAssembly.assemble(
        story: story,
        availableLorebooks: const [],
      );

      const naiModel = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
        isOfficialNai: true,
      );
      final naiBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: naiModel,
          assembly: assembly,
          params: story.params,
        ),
      );
      expect(naiBody['temperature'], story.params.temperature);
      expect(naiBody['top_p'], story.params.topP);
      expect(naiBody.containsKey('reasoning_effort'), isFalse);

      const openAiModel = TextModelOption(
        modelId: 'gpt-5',
        displayName: 'GPT-5',
        badge: 'OpenAI',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.openai.com/v1',
        protocol: 'openaiChatCompletions',
      );
      final defaultThirdPartyBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: openAiModel,
          assembly: assembly,
          params: story.params,
        ),
      );
      expect(defaultThirdPartyBody.containsKey('temperature'), isFalse);
      expect(defaultThirdPartyBody.containsKey('top_p'), isFalse);
      expect(defaultThirdPartyBody.containsKey('stop'), isFalse);
      expect(defaultThirdPartyBody['reasoning_effort'], 'high');

      final optInBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(
          model: openAiModel,
          assembly: assembly,
          params: story.params.copyWith(
            sendThirdPartySampling: true,
            sendTemperature: true,
            sendTopP: false,
            sendStopSequences: true,
          ),
        ),
      );
      expect(optInBody['temperature'], story.params.temperature);
      expect(optInBody.containsKey('top_p'), isFalse);
      expect(optInBody['stop'], isNotEmpty);
    });

    test('Multi-protocol endpoints, request bodies & SSE extraction work across Responses / Anthropic / Gemini', () {
      final story = sampleStory(
        params: TextGenerationParams.balanced.copyWith(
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

      // Anthropic Messages (must suppress temperature & top_p when thinking is enabled)
      const claudeModel = TextModelOption(
        modelId: 'claude-sonnet-4-5',
        displayName: 'Claude',
        badge: 'Anthropic',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://api.anthropic.com',
        protocol: 'anthropicMessages',
      );
      expect(
        NaiTextGenerationApiService.resolveEndpointUrl(claudeModel),
        'https://api.anthropic.com/v1/messages',
      );
      final claudeBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(model: claudeModel, assembly: assembly, params: story.params),
      );
      expect(claudeBody['thinking'], {'type': 'enabled', 'budget_tokens': 4096});
      expect(claudeBody.containsKey('temperature'), isFalse);
      expect(claudeBody.containsKey('top_p'), isFalse);
      final claudeThink = NaiTextGenerationApiService.extractSseEvent(
        'data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"分析节奏"}}',
        protocol: 'anthropicMessages',
      );
      expect(claudeThink.reasoning, '分析节奏');

      // Gemini GenerateContent
      const geminiModel = TextModelOption(
        modelId: 'gemini-2.5-pro',
        displayName: 'Gemini',
        badge: 'Google',
        subtitle: '',
        isOfficialNai: false,
        baseUrl: 'https://generativelanguage.googleapis.com',
        protocol: 'geminiGenerateContent',
      );
      expect(
        NaiTextGenerationApiService.resolveEndpointUrl(geminiModel),
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-pro:streamGenerateContent?alt=sse',
      );
      final gemBody = NaiTextGenerationApiService.buildRequestBody(
        TextGenerationRequest(model: geminiModel, assembly: assembly, params: story.params),
      );
      expect(
        (gemBody['generationConfig'] as Map)['thinkingConfig'],
        {'thinkingBudget': 4096, 'includeThoughts': true},
      );
      final gemEvent = NaiTextGenerationApiService.extractSseEvent(
        'data: {"candidates":[{"content":{"parts":[{"text":"思考中","thought":true},{"text":"雾气散开"}]}}]}',
        protocol: 'geminiGenerateContent',
      );
      expect(gemEvent.reasoning, '思考中');
      expect(gemEvent.content, '雾气散开');
    });
  });
}
