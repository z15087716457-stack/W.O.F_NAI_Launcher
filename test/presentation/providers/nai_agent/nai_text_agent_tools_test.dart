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
  group('NaiTextAgentTools — dual-engine, Story Codex & board_agent (B5)', () {
    late Directory tempDir;
    late TextStudioStorageService storage;
    late TextStudioController controller;
    late NaiTextAgentTools tools;
    late NaiAgentCancellation token;
    late List<({String storyId, String message})> boardDelegations;

    const naiModel = TextModelOption(
      modelId: TextModels.xialongV1,
      displayName: 'Xialong v1',
      badge: 'Opus',
      subtitle: '',
    );
    const tpModelA = TextModelOption(
      modelId: 'deepseek-v3.2',
      displayName: 'DeepSeek V3.2',
      badge: 'OpenCode',
      subtitle: 'opencode',
      providerId: 'prov_opencode',
      isOfficialNai: false,
      contextLimit: 128000,
    );
    const tpModelB = TextModelOption(
      modelId: 'gemini-3-pro',
      displayName: 'Gemini 3 Pro',
      badge: 'Google',
      subtitle: 'google',
      providerId: 'prov_google',
      isOfficialNai: false,
      contextLimit: 1000000,
    );

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('text_agent_tools_test_');
      storage = TextStudioStorageService(rootDirProvider: () async => tempDir);
      boardDelegations = [];
      controller = TextStudioController(
        storage: storage,
        api: _NoopTextApi(),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [naiModel, tpModelA, tpModelB],
      );
      await controller.ensureLoaded();
      tools = NaiTextAgentTools(
        readController: () => controller,
        readState: () => controller.state,
        delegateBoard:
            ({
              required storyId,
              required message,
              required cancellation,
              scene,
            }) async {
              boardDelegations.add((storyId: storyId, message: message));
              return {
                'ok': true,
                'story_id': storyId,
                if (scene != null) 'id': scene.cardId,
                'reply': '已由工匠完成更新',
                'cards': const [],
              };
            },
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

    for (final template in [false, true]) {
      test(
        'invalid implicit-engine model never creates a story (template=$template)',
        () async {
          final active = controller.state.activeStory!;
          final ids = controller.state.stories.map((s) => s.id).toList();
          final scenario = template
              ? await tools.execute('scenario_manage', {
                  'action': 'create',
                  'title': 'Start',
                  'opening': 'Opening',
                }, token)
              : null;
          await expectLater(
            tools
                .execute(template ? 'scenario_manage' : 'story_blocks_manage', {
                  'action': template ? 'start_story' : 'create_story',
                  if (scenario != null)
                    'id': scenario['details']['scenario']['id'],
                  if (!template) 'title': 'Start',
                  'model_id': 'no-such-model',
                }, token),
            throwsA(
              isA<NaiAgentToolError>().having(
                (e) => e.code,
                'code',
                'model_not_found',
              ),
            ),
          );
          expect(controller.state.activeStoryId, active.id);
          expect(controller.state.stories.map((s) => s.id), ids);
          final disk = await storage.loadAll(allowSeedStarterStories: false);
          expect(disk.stories.map((s) => s.id), unorderedEquals(ids));
        },
      );
    }

    test(
      'implicit third-party model and story mode use the same engine and input mode',
      () async {
        controller.createStory(
          title: 'RP',
          mode: TextStoryMode.adventure,
          engine: TextStoryEngine.thirdParty,
        );
        final response = await tools.execute('story_blocks_manage', {
          'action': 'create_story',
          'mode': 'adventure',
          'title': 'Next',
          'model_id': tpModelB.modelId,
        }, token);
        expect(controller.state.activeStory!.modelId, tpModelB.modelId);
        controller.setComposerMode(TextComposerMode.sayAction);
        await tools.execute('story_setup_update', {
          'expected_version': response['details']['story_version'],
          'mode': 'story',
        }, token);
        expect(controller.state.activeStory!.mode, TextStoryMode.story);
        expect(controller.state.composerMode, TextComposerMode.story);
      },
    );

    test('six-layer isolation: data directory and dual-engine system prompt stay separate from image agent', () {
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
      expect(textPromptZh, contains('officialNai'));
      expect(textPromptZh, contains('thirdParty'));
      expect(textPromptZh, contains('board_agent'));
      expect(textPromptZh, isNot(contains('nai-prompt')));
      expect(imagePromptZh, contains('nai-prompt'));
    });

    test('text_context returns engine-aware story summary, available_models, lorebook_groups & context_budget', () async {
      final res = await tools.execute(
        'text_context',
        {'scope': 'full'},
        token,
      );
      final details = res['details'] as Map<String, dynamic>;
      expect(details['active_story'], isNotNull);
      final story = details['active_story'] as Map<String, dynamic>;
      expect(story['engine'], 'officialNai');
      expect(story['story_version'], isA<String>());
      expect((story['story_version'] as String).isNotEmpty, isTrue);
      // Official NAI stories omit third-party-only adventure_notes / suggestions / persona_id
      expect(story.containsKey('adventure_notes'), isFalse);
      expect(story.containsKey('suggestions'), isFalse);
      expect(story.containsKey('persona_id'), isFalse);
      expect((details['counts'] as Map)['folders'], isA<int>());
      expect(details['lorebooks'], isA<List>());
      expect(details['lorebook_groups'], isA<List>());
      expect(details['available_models'], isA<List>());
      expect((details['available_models'] as List).length, 3);
      expect((details['context_budget'] as Map)['engine'], 'officialNai');
    });

    test('lorebook_group_manage & lorebook_manage support shared worldbook groups, scoped list/analyze and batch_move', () async {
      // 1. Create a shared worldbook group
      final createdGroup = await tools.execute(
        'lorebook_group_manage',
        {
          'action': 'create',
          'name': '白礁港世界观',
          'description': '跨局复用港口设定',
        },
        token,
      );
      final groupId = ((createdGroup['details'] as Map)['group'] as Map)['id'] as String;
      expect(controller.state.lorebookGroups.any((g) => g.id == groupId), isTrue);

      // 2. Batch create entries inside the shared group
      final created = await tools.execute(
        'lorebook_manage',
        {
          'action': 'batch_create',
          'group_id': groupId,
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

      // Before attach, active_story scoped list does NOT include group entries
      final beforeAttach = await tools.execute(
        'lorebook_manage',
        {'action': 'list', 'scope': 'active_story'},
        token,
      );
      final beforeIds = ((beforeAttach['details'] as Map)['entries'] as List)
          .cast<Map>()
          .map((e) => e['id'])
          .toList();
      expect(beforeIds, isNot(contains(ids.first)));

      // 3. Attach shared group to active story
      await tools.execute(
        'lorebook_group_manage',
        {'action': 'attach_story', 'id': groupId},
        token,
      );
      expect(controller.state.activeStory!.attachedLoreGroupIds, contains(groupId));

      final audit = await tools.execute(
        'lorebook_manage',
        {'action': 'analyze', 'scope': 'active_story'},
        token,
      );
      final auditDetails = audit['details'] as Map<String, dynamic>;
      expect(auditDetails['total_entries'], greaterThanOrEqualTo(2));
      expect(auditDetails['warnings'], isNotEmpty);

      // 4. Move an entry from shared group into current story-exclusive scope
      final activeStoryId = controller.state.activeStory!.id;
      await tools.execute(
        'lorebook_manage',
        {
          'action': 'batch_move',
          'ids': [ids.first],
          'story_id': activeStoryId,
        },
        token,
      );
      final moved = controller.state.lorebooks.firstWhere((e) => e.id == ids.first);
      expect(moved.storyId, activeStoryId);
      expect(moved.groupId, isNull);

      // 5. Detach and delete group
      await tools.execute(
        'lorebook_group_manage',
        {'action': 'detach_story', 'id': groupId},
        token,
      );
      expect(controller.state.activeStory!.attachedLoreGroupIds, isNot(contains(groupId)));

      await tools.execute(
        'lorebook_group_manage',
        {'action': 'delete', 'id': groupId},
        token,
      );
      expect(controller.state.lorebookGroups.any((g) => g.id == groupId), isFalse);

      await tools.execute(
        'lorebook_manage',
        {'action': 'delete', 'id': ids.last},
        token,
      );
      expect(controller.state.lorebooks.any((e) => e.id == ids.last), isFalse);
    });

    test('story_setup_update enforces optimistic lock expected_version and merges adventure notes on officialNai', () async {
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
          'authors_note': '[ 悬疑慢节奏，重环境细节。 ]',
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
      final updatedDetails = updated['details'] as Map<String, dynamic>;
      expect(updatedDetails['story_version'], isNot(equals(version)));
      expect(
        updatedDetails['ignored_third_party_only_fields'],
        containsAll(['adventure_notes', 'suggestions']),
      );
      final story = controller.state.activeStory!;
      expect(story.memory, '林雾已拿到配重井钥匙。');
      expect(story.authorsNote, '[ 悬疑慢节奏，重环境细节。 ]');
      expect(story.adventureNotes.isEmpty, isTrue);
      expect(story.suggestions, isEmpty);
    });

    test('B5 dual-engine lifecycle: thirdParty create_story, same-engine switch, engine_mismatch, board_agent, oocUser & delete_story', () async {
      // Official NAI story rejects board_agent and story_board
      await expectLater(
        () => tools.execute('board_agent', {'message': '建一个面板'}, token),
        throwsA(
          isA<NaiAgentToolError>().having((e) => e.code, 'code', 'unsupported_engine'),
        ),
      );

      // 1. Create a thirdParty story explicitly selecting DeepSeek V3.2
      final created = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'create_story',
          'title': '硝基特快 · 副驾空缺',
          'mode': 'adventure',
          'engine': 'thirdParty',
          'model_id': tpModelA.modelId,
          'provider_id': tpModelA.providerId,
          'opening': '凌晨两点，酸雨拍打着卡车挡风玻璃。',
        },
        token,
      );
      final createdDetails = created['details'] as Map<String, dynamic>;
      final tpStoryId = createdDetails['story_id'] as String;
      expect(createdDetails['engine'], 'thirdParty');
      expect(createdDetails['model_id'], tpModelA.modelId);
      expect(controller.state.activeStory!.engine, TextStoryEngine.thirdParty);
      expect(controller.state.activeStory!.providerId, tpModelA.providerId);

      // 2. text_context reflects thirdParty stats, board_cards, and omits NAI-only fields
      final tpCtx = await tools.execute(
        'text_context',
        {'scope': 'active_story'},
        token,
      );
      final tpCtxDetails = tpCtx['details'] as Map<String, dynamic>;
      final activeJson = tpCtxDetails['active_story'] as Map<String, dynamic>;
      expect(activeJson['engine'], 'thirdParty');
      expect(activeJson.containsKey('adventure_notes'), isFalse);
      expect(activeJson['board_cards'], isA<List>());
      expect((tpCtxDetails['context_budget'] as Map)['engine'], 'thirdParty');
      final v1 = activeJson['story_version'] as String;

      // 3. Cross-engine model switch via story_setup_update must throw engine_mismatch
      await expectLater(
        () => tools.execute(
          'story_setup_update',
          {
            'expected_version': v1,
            'model_id': naiModel.modelId,
          },
          token,
        ),
        throwsA(
          isA<NaiAgentToolError>().having((e) => e.code, 'code', 'engine_mismatch'),
        ),
      );

      // 4. Same-engine model switch + thirdParty params + ignored NAI field warning
      final patched = await tools.execute(
        'story_setup_update',
        {
          'expected_version': v1,
          'model_id': tpModelB.modelId,
          'provider_id': tpModelB.providerId,
          'system_prompt_prefix': '硬核赛博公路片基调',
          'keep_thinking_history': true,
          'auto_compaction_enabled': false,
          'adventure_notes': {'location': '应被忽略'},
        },
        token,
      );
      final patchedDetails = patched['details'] as Map<String, dynamic>;
      expect(patchedDetails['ignored_nai_only_fields'], contains('adventure_notes'));
      final updatedStory = controller.state.activeStory!;
      expect(updatedStory.modelId, tpModelB.modelId);
      expect(updatedStory.providerId, tpModelB.providerId);
      expect(updatedStory.params.systemPromptPrefix, '硬核赛博公路片基调');
      expect(updatedStory.params.keepThinkingHistory, isTrue);
      expect(updatedStory.params.autoCompact, isFalse);

      // 5. preset_manage(apply) rejects thirdParty story
      await expectLater(
        () => tools.execute('preset_manage', {'action': 'apply', 'id': 'default'}, token),
        throwsA(
          isA<NaiAgentToolError>().having((e) => e.code, 'code', 'unsupported_engine'),
        ),
      );

      // 6. board_agent delegates to persistent per-story craft subagent
      final delegated = await tools.execute(
        'board_agent',
        {'message': '建一张仪表盘卡片显示油量与引擎温度'},
        token,
      );
      expect((delegated['details'] as Map)['ok'], isTrue);
      expect(boardDelegations.length, 1);
      expect(boardDelegations.single.storyId, tpStoryId);
      expect(boardDelegations.single.message, contains('仪表盘'));
      final targeted = await tools.execute('board_agent', {
        'story_id': tpStoryId,
        'message': '绘制地图',
        'scene': {'id': 'map', 'action': 'create'},
      }, token);
      expect(targeted['details']['id'], 'map');
      expect(boardDelegations.last.storyId, tpStoryId);

      // 7. Append an oocUser block & rewind
      final v2 = NaiTextAgentTools.storyVersionOf(controller.state.activeStory!);
      final appended = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'append_block',
          'expected_version': v2,
          'source': 'oocUser',
          'text': '幕后测试：把下一站改成废弃加油站',
        },
        token,
      );
      expect(controller.state.activeStory!.blocks.last.source, TextBlockSource.oocUser);
      final v3 = (appended['details'] as Map)['story_version'] as String;
      final firstId = controller.state.activeStory!.blocks.first.id;

      final rewound = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'rewind',
          'expected_version': v3,
          'block_id': firstId,
        },
        token,
      );
      expect((rewound['details'] as Map)['dropped_blocks'], 1);
      expect(controller.state.activeStory!.blocks.length, 1);

      // 8. Delete the temporary story
      final deleted = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'delete_story',
          'story_id': tpStoryId,
        },
        token,
      );
      expect((deleted['details'] as Map)['deleted_story_id'], tpStoryId);
      expect(controller.state.stories.any((s) => s.id == tpStoryId), isFalse);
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

    test('scenario_manage creates playable scenario and starts story with explicit thirdParty engine', () async {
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
        {
          'action': 'start_story',
          'id': scenarioId,
          'engine': 'thirdParty',
          'model_id': tpModelA.modelId,
          'provider_id': tpModelA.providerId,
        },
        token,
      );
      expect((started['details'] as Map)['title'], '轨道站 · 静默协议');
      expect((started['details'] as Map)['engine'], 'thirdParty');
      expect((started['details'] as Map)['model_id'], tpModelA.modelId);
      expect(controller.state.activeStory!.title, '轨道站 · 静默协议');
      expect(controller.state.activeStory!.engine, TextStoryEngine.thirdParty);
      expect(controller.state.activeStory!.suggestions.single.label, '检查气闸');
    });

    test('preset_manage creates custom preset with clean fields and applies it to officialNai story', () async {
      final created = await tools.execute(
        'preset_manage',
        {
          'action': 'create',
          'name': '高长度叙事',
          'description': '适用于 Xialong v1 的长文预设',
          'max_tokens': 6144,
          'reasoning_effort': 'medium',
          'send_third_party_sampling': false,
          'system_prompt': '始终使用细腻的中文小说笔触。',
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
      expect(activeParams.maxTokens, 6144);
      expect(activeParams.reasoningEffort, 'medium');
      expect(activeParams.sendThirdPartySampling, isFalse);
      expect(activeParams.systemPrompt, '始终使用细腻的中文小说笔触。');
    });

    test('B7 dual-engine presets & scenario board_blueprint support both officialNai and thirdParty cleanly', () async {
      // 1. preset_manage(list) exposes both officialNai & thirdParty built-in presets
      final listed = await tools.execute(
        'preset_manage',
        {'action': 'list'},
        token,
      );
      final builtIns = ((listed['details'] as Map)['built_in'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        builtIns.any((p) => p['id'] == 'pi_balanced' && p['engine'] == 'thirdParty'),
        isTrue,
      );
      expect(
        builtIns.any((p) => p['id'] == 'pi_deep_rp' && p['engine'] == 'thirdParty'),
        isTrue,
      );

      // 2. Applying a thirdParty preset to an officialNai story throws unsupported_engine
      await expectLater(
        () => tools.execute('preset_manage', {'action': 'apply', 'id': 'pi_deep_rp'}, token),
        throwsA(
          isA<NaiAgentToolError>().having((e) => e.code, 'code', 'unsupported_engine'),
        ),
      );

      // 3. Create a Pi-only scenario with board_blueprint and start_story (defaults to thirdParty)
      final scRes = await tools.execute(
        'scenario_manage',
        {
          'action': 'create',
          'mode': 'adventure',
          'title': '潜艇深海惊魂',
          'description': '第三方动态面板专用剧本',
          'supported_engines': ['thirdParty'],
          'board_blueprint': '舱压仪表条 / 氧气余量 / 船员线索',
          'opening': '声呐屏幕亮起未知回波。',
        },
        token,
      );
      final scMap = (scRes['details'] as Map)['scenario'] as Map<String, dynamic>;
      expect(scMap['supported_engines'], ['thirdParty']);
      expect(scMap['board_blueprint'], contains('舱压仪表条'));

      await tools.execute(
        'scenario_manage',
        {'action': 'start_story', 'id': scMap['id']},
        token,
      );
      expect(controller.state.activeStory!.engine, TextStoryEngine.thirdParty);
      expect(
        controller.state.activeStory!.initialBoardBlueprint,
        contains('舱压仪表条'),
      );
      expect(
        controller.state.activeStory!.authorsNote,
        isNot(contains('舱压仪表条')),
      );

      // 4. Create and apply a custom thirdParty Pi style preset, plus apply built-in pi_deep_rp
      final piPresetRes = await tools.execute(
        'preset_manage',
        {
          'action': 'create',
          'engine': 'thirdParty',
          'name': '深海克苏鲁 GM',
          'description': '压抑节奏 + 75% 压缩',
          'system_prompt_prefix': '保持缓慢压抑的深海悬疑氛围。',
          'keep_thinking_history': true,
          'auto_compaction_enabled': true,
          'auto_compaction_threshold': 0.75,
          'reasoning_effort': 'high',
        },
        token,
      );
      final piPresetMap = (piPresetRes['details'] as Map)['preset'] as Map<String, dynamic>;
      expect(piPresetMap['engine'], 'thirdParty');

      await tools.execute(
        'preset_manage',
        {'action': 'apply', 'id': piPresetMap['id']},
        token,
      );
      final piParams = controller.state.activeStory!.params;
      expect(piParams.systemPromptPrefix, '保持缓慢压抑的深海悬疑氛围。');
      expect(piParams.keepThinkingHistory, isTrue);
      expect(piParams.autoCompact, isTrue);
      expect(piParams.autoCompactThreshold, closeTo(0.75, 0.001));
      expect(piParams.reasoningEffort, 'high');

      await tools.execute(
        'preset_manage',
        {'action': 'apply', 'id': 'pi_deep_rp'},
        token,
      );
      expect(controller.state.activeStory!.params.presetId, 'pi_deep_rp');
    });

    test('V2: persona_manage, E2 lorebook_manage, fork_story, modular preset_manage, and text_context evaluation', () async {
      // 1. Switch to a thirdParty story
      final scRes = await tools.execute(
        'scenario_manage',
        {
          'action': 'create',
          'mode': 'adventure',
          'title': '汐见町 V2 测试',
          'description': 'V2 能力测试剧本',
          'supported_engines': ['thirdParty'],
          'opening': '防波堤上的旧钟停在 17:47。',
        },
        token,
      );
      final scId = ((scRes['details'] as Map)['scenario'] as Map)['id'] as String;
      await tools.execute(
        'scenario_manage',
        {'action': 'start_story', 'id': scId},
        token,
      );
      final parentStory = controller.state.activeStory!;
      expect(parentStory.engine, TextStoryEngine.thirdParty);

      // 2. persona_manage create -> set_default -> bind_story -> list
      final pCreate = await tools.execute(
        'persona_manage',
        {
          'action': 'create',
          'name': '苍羽澪',
          'role_tag': '漂泊少女',
          'description': '银白及腰长发，冷静敏锐。',
          'is_default': true,
        },
        token,
      );
      final pId = ((pCreate['details'] as Map)['persona'] as Map)['id'] as String;
      await tools.execute(
        'persona_manage',
        {'action': 'bind_story', 'id': pId},
        token,
      );
      expect(controller.state.activeStory!.personaId, pId);
      final pList = await tools.execute('persona_manage', {'action': 'list'}, token);
      expect(((pList['details'] as Map)['personas'] as List).length, 1);

      // 3. lorebook_manage with E2 fields (category, trigger_mode, sticky, secondary_keys)
      final loreCreate = await tools.execute(
        'lorebook_manage',
        {
          'action': 'create',
          'name': '停摆的钟楼',
          'category': 'location',
          'trigger_mode': 'normal',
          'keys': ['17:47', '钟楼'],
          'secondary_keys': ['防波堤'],
          'selective_logic': 'and_any',
          'sticky': 2,
          'cooldown': 1,
          'content': '镇上的旧钟永远停在 17:47。',
        },
        token,
      );
      final loreMap = (loreCreate['details'] as Map)['entry'] as Map<String, dynamic>;
      expect(loreMap['category'], '地点');
      expect(loreMap['sticky'], 2);

      // B9-2 & B10-3: custom genre-specific category, entry icon & category_icons
      final customLore = await tools.execute(
        'lorebook_manage',
        {
          'action': 'create',
          'name': 'PTQ-017 潮声异常',
          'category': 'PTQ特殊异常',
          'icon': 'anomaly',
          'keys': ['潮声'],
          'content': '收容等级 Euclid。',
        },
        token,
      );
      expect(
        ((customLore['details'] as Map)['entry'] as Map)['category'],
        'PTQ特殊异常',
      );
      expect(
        ((customLore['details'] as Map)['entry'] as Map)['icon'],
        'anomaly',
      );
      expect(
        controller.state.activeStory!.lorebookCategories,
        contains('PTQ特殊异常'),
      );
      await tools.execute(
        'lorebook_manage',
        {
          'action': 'set_categories',
          'categories': ['PTQ特殊异常', '角色'],
          'category_icons': {'PTQ特殊异常': 'anomaly', '角色': 'person'},
        },
        token,
      );
      expect(
        controller.state.activeStory!.lorebookCategories,
        ['PTQ特殊异常', '角色'],
      );
      expect(
        controller.state.activeStory!.lorebookCategoryIcons['PTQ特殊异常'],
        'anomaly',
      );

      // 4. text_context reports active_persona, lorebook_evaluation & lorebook_category_icons
      final ctxRes = await tools.execute(
        'text_context',
        {'include_lorebook': true},
        token,
      );
      final ctxDetails = ctxRes['details'] as Map<String, dynamic>;
      expect((ctxDetails['active_persona'] as Map)['name'], '苍羽澪');
      expect(
        ((ctxDetails['active_story'] as Map)['lorebook_category_icons'] as Map)['PTQ特殊异常'],
        'anomaly',
      );
      final loreEval = ctxDetails['lorebook_evaluation'] as Map<String, dynamic>;
      expect((loreEval['active'] as List), isNotEmpty);

      // 5. preset_manage modular prompt_modules
      final modPreset = await tools.execute(
        'preset_manage',
        {
          'action': 'create',
          'engine': 'thirdParty',
          'name': '模块化深潜',
          'description': '自定义两段模块',
          'prompt_modules': [
            {
              'id': 'm1',
              'name': '克制叙事',
              'role': 'style',
              'enabled': true,
              'content': '保持冷静克制的白描。',
            },
            {
              'id': 'm2',
              'name': '禁用模块',
              'role': 'rule',
              'enabled': false,
              'content': '此段不应生效。',
            },
          ],
        },
        token,
      );
      final modPresetId = ((modPreset['details'] as Map)['preset'] as Map)['id'] as String;
      await tools.execute('preset_manage', {'action': 'apply', 'id': modPresetId}, token);
      expect(controller.state.activeStory!.params.promptModules.length, 2);
      expect(
        controller.state.activeStory!.params.composeEffectiveSystemPrompt(),
        contains('保持冷静克制的白描'),
      );
      expect(
        controller.state.activeStory!.params.composeEffectiveSystemPrompt(),
        isNot(contains('此段不应生效')),
      );

      // 6. story_blocks_manage fork_story creates an independent branch
      final blockId = controller.state.activeStory!.blocks.first.id;
      final forkRes = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'fork_story',
          'block_id': blockId,
          'title': '汐见町 · 暴雨支线',
        },
        token,
      );
      final forkedStoryMap = forkRes['details'] as Map<String, dynamic>;
      expect(forkedStoryMap['title'], '汐见町 · 暴雨支线');
      expect(controller.state.activeStory!.id, forkedStoryMap['story_id']);
      expect(controller.state.activeStory!.forkedFromStoryId, parentStory.id);
      expect(controller.state.activeStory!.forkedAtBlockIndex, 0);
    });

    test('B10 Agent sync: workspace folder CRUD/assign, direct story prompt_modules, and scenario start_story folder_id', () async {
      // 1. Create folder with custom icon and verify list_folders
      final createdFld = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'create_folder',
          'name': '苍羽澪的冒险',
          'icon': 'feather',
        },
        token,
      );
      final fldMap = (createdFld['details'] as Map)['folder'] as Map<String, dynamic>;
      final folderId = fldMap['id'] as String;
      expect(fldMap['name'], '苍羽澪的冒险');
      expect(fldMap['icon'], 'feather');

      final listed = await tools.execute(
        'story_blocks_manage',
        {'action': 'list_folders'},
        token,
      );
      expect(
        (((listed['details'] as Map)['folders'] as List).first as Map)['id'],
        folderId,
      );

      // 2. Create third-party story directly inside folder
      final createdStory = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'create_story',
          'title': '汐见町的夏天',
          'engine': 'thirdParty',
          'model_id': tpModelA.modelId,
          'provider_id': tpModelA.providerId,
          'folder_id': folderId,
          'opening': '潮声退去了。',
        },
        token,
      );
      final storyId = (createdStory['details'] as Map)['story_id'] as String;
      var version = (createdStory['details'] as Map)['story_version'] as String;
      expect((createdStory['details'] as Map)['folder_id'], folderId);
      expect(controller.state.activeStory!.folderId, folderId);

      // 3. Direct prompt_modules & dual-pool suggestions update on active thirdParty story
      final setupRes = await tools.execute(
        'story_setup_update',
        {
          'expected_version': version,
          'prompt_modules': [
            {
              'id': 'm_sea',
              'name': '克制海边白描',
              'enabled': true,
              'content': '用盐味、海风与木地板声响推进日常氛围。',
            },
            {
              'id': 'm_off',
              'name': '暂停模块',
              'enabled': false,
              'content': '未启用。',
            },
          ],
          'suggestions': [
            {'mode': 'do', 'label': '观察潮线', 'text': '低头看防波堤潮线'},
            {'mode': 'do', 'label': '摸摸三花猫', 'text': '伸手轻抚三花猫'},
            {'mode': 'say', 'label': '询问阿婆', 'text': '今天退潮早吗？'},
            {'mode': 'say', 'label': '打听旧书店', 'text': '旧书店几点开门？'},
          ],
        },
        token,
      );
      final setupDetails = setupRes['details'] as Map<String, dynamic>;
      version = setupDetails['story_version'] as String;
      expect(controller.state.activeStory!.params.promptModules.length, 2);
      expect(
        controller.state.activeStory!.params.composeEffectiveSystemPrompt(),
        contains('用盐味、海风与木地板声响推进日常氛围'),
      );
      expect(controller.state.activeStory!.suggestions.length, 4);

      // 4. Update folder icon/name/collapsed, move story out and back via assign_folder
      final updFld = await tools.execute(
        'story_blocks_manage',
        {
          'action': 'update_folder',
          'folder_id': folderId,
          'name': '苍羽澪 · 海边篇',
          'icon': 'wave',
          'collapsed': true,
        },
        token,
      );
      final updFldMap = (updFld['details'] as Map)['folder'] as Map<String, dynamic>;
      expect(updFldMap['name'], '苍羽澪 · 海边篇');
      expect(updFldMap['icon'], 'wave');
      expect(updFldMap['collapsed'], isTrue);

      await tools.execute(
        'story_blocks_manage',
        {'action': 'assign_folder', 'story_id': storyId, 'folder_id': null},
        token,
      );
      expect(controller.state.stories.firstWhere((s) => s.id == storyId).folderId, isNull);

      await tools.execute(
        'story_blocks_manage',
        {'action': 'assign_folder', 'story_id': storyId, 'folder_id': folderId},
        token,
      );
      expect(controller.state.stories.firstWhere((s) => s.id == storyId).folderId, folderId);

      // 5. scenario_manage start_story honors folder_id
      final scList = await tools.execute('scenario_manage', {'action': 'list'}, token);
      final firstScId = (((scList['details'] as Map)['scenarios'] as List).first as Map)['id'] as String;
      final started = await tools.execute(
        'scenario_manage',
        {
          'action': 'start_story',
          'id': firstScId,
          'engine': 'thirdParty',
          'model_id': tpModelA.modelId,
          'provider_id': tpModelA.providerId,
          'folder_id': folderId,
        },
        token,
      );
      expect((started['details'] as Map)['folder_id'], folderId);

      // 6. delete_folder safely unfolders stories without deleting them
      final delRes = await tools.execute(
        'story_blocks_manage',
        {'action': 'delete_folder', 'folder_id': folderId},
        token,
      );
      expect((delRes['details'] as Map)['unfoldered_stories'], 2);
      expect(controller.state.folders, isEmpty);
      expect(controller.state.stories.any((s) => s.id == storyId), isTrue);
      expect(controller.state.stories.firstWhere((s) => s.id == storyId).folderId, isNull);
    });
  });
}
