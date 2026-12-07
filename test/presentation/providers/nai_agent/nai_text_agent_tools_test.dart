import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/utils/app_bundle_paths.dart';
import 'package:nai_launcher/core/utils/app_language.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _NoopTextApi extends NaiTextGenerationApiService {
  _NoopTextApi()
    : super(dio: Dio(), readNaiAccessToken: () async => 'pst-test-token');
}

void main() {
  group('NaiTextAgentTools — 6 domain tools & isolation', () {
    late Directory tempDir;
    late TextStudioStorageService storage;
    late TextStudioController controller;
    late NaiTextAgentTools tools;
    late NaiAgentCancellation token;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('text_agent_tools_test_');
      storage = TextStudioStorageService(rootDirProvider: () async => tempDir);
      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '',
      );
      controller = TextStudioController(
        storage: storage,
        api: _NoopTextApi(),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [model],
      );
      await controller.ensureLoaded();
      tools = NaiTextAgentTools(
        readController: () => controller,
        readState: () => controller.state,
        isAlive: () => true,
      );
      token = NaiAgentCancellation();
    });

    tearDown(() async {
      controller.dispose();
      await storage.flush();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('six-layer isolation: data directory and default system prompt stay separate from image agent', () {
      expect(
        AppBundlePaths.textAgentDataDirectory,
        isNot(equals(AppBundlePaths.agentDataDirectory)),
      );
      expect(AppBundlePaths.textAgentDataDirectory, endsWith('text-agent-data'));

      final textPromptZh = textAgentDefaultSystemPromptFor(
        AppLanguage.simplifiedChinese,
      );
      final imagePromptZh = naiAgentDefaultSystemPromptFor(
        AppLanguage.simplifiedChinese,
      );
      expect(textPromptZh, contains('mcp__nai_text'));
      expect(textPromptZh, contains('nai-text-studio'));
      expect(textPromptZh, isNot(contains('nai-prompt')));
      expect(imagePromptZh, contains('nai-prompt'));
    });

    test('text_context returns active story, version hash, lorebook & assembly summary', () async {
      final res = await tools.execute(
        'text_context',
        {'scope': 'full'},
        token,
      );
      final details = res['details'] as Map<String, dynamic>;
      expect(details['active_story'], isNotNull);
      final story = details['active_story'] as Map<String, dynamic>;
      expect(story['story_version'], isA<String>());
      expect((story['story_version'] as String).isNotEmpty, isTrue);
      expect(details['lorebooks'], isA<List>());
      expect(details['context_budget'], isA<Map>());
    });

    test('lorebook_manage supports batch_create, update, analyze and delete', () async {
      final created = await tools.execute(
        'lorebook_manage',
        {
          'action': 'batch_create',
          'entries': [
            {
              'name': '港务守夜人',
              'keys': ['守夜人', '林雾'],
              'content': '负责巡查潮汐钟楼与防波堤异常的旧编织机构。',
            },
            {
              'name': '过宽噪音测试',
              'keys': ['的'],
              'content': '用于测试噪音词条检测。',
            },
          ],
        },
        token,
      );
      final ids = ((created['details'] as Map)['entries'] as List)
          .cast<Map>()
          .map((e) => e['id'] as String)
          .toList();
      expect(ids.length, 2);

      final audit = await tools.execute(
        'lorebook_manage',
        {'action': 'analyze'},
        token,
      );
      final auditDetails = audit['details'] as Map<String, dynamic>;
      expect(auditDetails['total_entries'], greaterThanOrEqualTo(2));
      expect(auditDetails['warnings'], isNotEmpty);

      await tools.execute(
        'lorebook_manage',
        {'action': 'delete', 'id': ids.last},
        token,
      );
      expect(controller.state.lorebooks.any((e) => e.id == ids.last), isFalse);
    });

    test('story_setup_update enforces optimistic lock expected_version and merges adventure notes', () async {
      final ctx = await tools.execute('text_context', const {}, token);
      final version =
          ((ctx['details'] as Map)['active_story'] as Map)['story_version']
              as String;

      // Wrong version must throw conflict
      await expectLater(
        () => tools.execute(
          'story_setup_update',
          {'expected_version': 'stale-version-hash', 'memory': '不应写入'},
          token,
        ),
        throwsA(isA<NaiAgentToolError>()),
      );

      final updated = await tools.execute(
        'story_setup_update',
        {
          'expected_version': version,
          'memory': '林雾已拿到配重井钥匙。',
          'adventure_notes': {
            'location': '钟楼配重井底',
            'add_items': ['黄铜钥匙'],
            'add_statuses': ['潮湿'],
          },
          'suggestions': [
            {'mode': 'do', 'label': '探查铁门', 'text': '借着煤油灯贴近观察井底铁门的锁孔'},
            {'mode': 'say', 'label': '低声试探', 'text': '下面有人在吗？'},
          ],
        },
        token,
      );
      expect((updated['details'] as Map)['story_version'], isNot(equals(version)));
      final story = controller.state.activeStory!;
      expect(story.memory, '林雾已拿到配重井钥匙。');
      expect(story.adventureNotes.location, '钟楼配重井底');
      expect(story.adventureNotes.items, contains('黄铜钥匙'));
      expect(story.suggestions.length, 2);
      expect(story.suggestions.first.label, '探查铁门');
    });

    test('story_blocks_manage supports append_block and lossless as_branch edit_block', () async {
      final storyBefore = controller.state.activeStory!;
      final firstBlockId = storyBefore.blocks.first.id;
      final originalText = storyBefore.blocks.first.activeText;
      final v1 = NaiTextAgentTools.storyVersionOf(storyBefore);

      // Edit with default as_branch=true preserves original branch
      final edited = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'edit_block',
          'expected_version': v1,
          'block_id': firstBlockId,
          'text': '【润色版】海雾裹挟着咸腥气漫上潮汐钟楼的石阶。',
        },
        token,
      );
      final v2 = (edited['details'] as Map)['story_version'] as String;
      final editedBlock = controller.state.activeStory!.blocks.first;
      expect(editedBlock.branches.length, 2);
      expect(editedBlock.branches.first, originalText);
      expect(editedBlock.activeText, '【润色版】海雾裹挟着咸腥气漫上潮汐钟楼的石阶。');

      // Append a new AI opening/transition block
      await tools.execute(
        'story_blocks_manage',
        {
          'action': 'append_block',
          'expected_version': v2,
          'source': 'ai',
          'text': '石阶尽头传来缓慢的金属摩擦声。',
        },
        token,
      );
      expect(controller.state.activeStory!.blocks.last.activeText, '石阶尽头传来缓慢的金属摩擦声。');
    });

    test('scenario_manage creates playable scenario with starter suggestions and starts story', () async {
      final created = await tools.execute(
        'scenario_manage',
        {
          'action': 'create',
          'mode': 'adventure',
          'title': '轨道站 · 静默协议',
          'description': '硬科幻密室调查跑团模组',
          'genre': '硬科幻悬疑',
          'opening': '失重舱的应急红灯每三秒闪烁一次。',
          'initial_suggestions': [
            {'mode': 'do', 'label': '检查气闸', 'text': '拉住扶手飘向三号气闸检查气压表'},
          ],
        },
        token,
      );
      final scenarioId = ((created['details'] as Map)['scenario'] as Map)['id'] as String;
      expect(controller.state.customScenarios.any((s) => s.id == scenarioId), isTrue);

      final started = await tools.execute(
        'scenario_manage',
        {'action': 'start_story', 'id': scenarioId},
        token,
      );
      expect((started['details'] as Map)['title'], '轨道站 · 静默协议');
      expect(controller.state.activeStory!.title, '轨道站 · 静默协议');
      expect(controller.state.activeStory!.suggestions.single.label, '检查气闸');
    });

    test('preset_manage creates custom preset with third-party prompt & reasoning fields and applies it', () async {
      final created = await tools.execute(
        'preset_manage',
        {
          'action': 'create',
          'name': '第三方长文防助手腔',
          'description': '适用于 GPT-5 / Claude / Gemini 的纯叙事预设',
          'reasoning_effort': 'medium',
          'send_third_party_sampling': false,
          'system_prompt_prefix': '始终使用细腻的中文小说笔触。',
          'builtin_prompt_mode': 'keep',
          'post_history_instruction': '直接续写正文，禁止客套。',
        },
        token,
      );
      final presetId = ((created['details'] as Map)['preset'] as Map)['id'] as String;
      await tools.execute(
        'preset_manage',
        {'action': 'apply', 'id': presetId},
        token,
      );
      final activeParams = controller.state.activeStory!.params;
      expect(activeParams.reasoningEffort, 'medium');
      expect(activeParams.sendThirdPartySampling, isFalse);
      expect(activeParams.systemPromptPrefix, '始终使用细腻的中文小说笔触。');
      expect(activeParams.postHistoryInstruction, '直接续写正文，禁止客套。');
    });
  });
}
