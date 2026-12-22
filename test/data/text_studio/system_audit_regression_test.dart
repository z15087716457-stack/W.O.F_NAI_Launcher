import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/sillytavern_interop_service.dart';
import 'package:nai_launcher/data/services/text_studio_soundscape_engine.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

void main() {
  group('Full System Audit Regression Suite', () {
    late Directory tempDir;
    late TextStudioStorageService storage;
    late TextSoundscapeController soundscape;
    late TextStudioController controller;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('wof_audit_reg_');
      storage = TextStudioStorageService(rootDirProvider: () async => tempDir);
      soundscape = TextSoundscapeController(
        backend: NoopTextSoundscapeBackend(),
        storage: storage,
      );
      controller = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [
          TextModelOption(
            modelId: TextModels.xialongV1,
            displayName: 'Xialong v1',
            badge: 'NAI',
            subtitle: '',
            isOfficialNai: true,
          ),
          TextModelOption(
            modelId: 'gpt-5',
            displayName: 'GPT-5',
            badge: 'OpenAI',
            subtitle: '',
            providerId: 'p1',
            isOfficialNai: false,
          ),
        ],
        soundscape: soundscape,
      );
      await controller.ensureLoaded();
    });

    tearDown(() async {
      await storage.flush();
      controller.dispose();
      soundscape.dispose();
      await storage.flush();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('damaged cold start blocks writes until a valid retry', () async {
      final file = File('${await storage.resolveRootDirPath()}/stories.json');
      await storage.flush();
      final original = await file.readAsString();
      const damaged = '{"stories":[{"id":"old"},{"id":"truncated"';
      await file.writeAsString(damaged);
      final cold = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [],
      );
      addTearDown(cold.dispose);
      await cold.ensureLoaded();
      expect(cold.state.loaded, isFalse);
      expect(cold.state.errorMessage, contains('stories.json'));
      expect(
        () => cold.createStory(mode: TextStoryMode.story, title: 'new'),
        throwsStateError,
      );
      expect(await cold.importStoryBundleJson('{}'), isNull);
      await cold.deleteStory('old');
      await storage.flush();
      expect(await file.readAsString(), damaged);
      await file.writeAsString(original);
      await cold.ensureLoaded();
      expect(cold.state.loaded, isTrue);
      expect(cold.state.errorMessage, isNull);
      expect(cold.state.stories, isNotEmpty);
    });

    test(
      'reloadFromDisk preserves in-memory stories when stories.json is corrupt or missing mid-write',
      () async {
        final created = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '保留中的故事',
          opening: '开场白。',
          engine: TextStoryEngine.thirdParty,
        );
        await storage.flush();

        final rootDir = await storage.resolveRootDirPath();
        // Simulate partial/corrupt stories.json alongside a valid external lorebook_groups.json write
        await File(
          '$rootDir/stories.json',
        ).writeAsString('{"stories": [TRUNCATED', flush: true);
        await File('$rootDir/lorebook_groups.json').writeAsString(
          '[{"id":"grp_ext","name":"外部健康设定包","createdAt":"2026-12-11T00:00:00.000"}]',
          flush: true,
        );

        final reloaded = await controller.reloadFromDisk();
        expect(reloaded, isTrue);
        expect(controller.state.stories.any((s) => s.id == created.id), isTrue);
        expect(
          controller.state.lorebookGroups.any((g) => g.id == 'grp_ext'),
          isTrue,
        );

        // Missing stories.json during hot-reload also never wipes or re-seeds
        await File('$rootDir/stories.json').delete();
        final reloadedMissing = await controller.reloadFromDisk(force: true);
        expect(reloadedMissing, isTrue);
        expect(controller.state.stories.any((s) => s.id == created.id), isTrue);
      },
    );

    test(
      'bgmCleared prevents older BGM resurrection and manual stopStoryBgm persists across story switch',
      () async {
        final s1 = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '配乐故事 A',
          opening: '夜雨初歇。',
          engine: TextStoryEngine.thirdParty,
        );
        final now = DateTime(2026, 12, 11);
        const bgmA = TextSoundBgmState(id: 'custom:theme_a', vol: 0.7);
        controller.updateStoryById(
          s1.id,
          (s) => s.copyWith(
            blocks: [
              TextStoryBlock(
                id: 'b0',
                source: TextBlockSource.ai,
                branches: const ['第一幕开始。'],
                bgmSnapshotAfter: bgmA,
                createdAt: now,
              ),
              TextStoryBlock(
                id: 'b1',
                source: TextBlockSource.ai,
                branches: const ['音乐骤停。'],
                bgmCleared: true,
                createdAt: now,
              ),
            ],
            stageState: s.stageState.copyWith(clearActiveBgm: true),
          ),
        );
        final updatedS1 = controller.state.stories.firstWhere(
          (s) => s.id == s1.id,
        );
        expect(controller.resolveStoryBgmState(updatedS1), isNull);
        expect(
          controller.resolveStoryBgmState(updatedS1, upToBlockIndex: 0)?.id,
          'custom:theme_a',
        );

        // Now set active BGM on last block, manually stop it, switch away and back -> must stay stopped
        controller.updateStoryById(
          s1.id,
          (s) => s.copyWith(
            blocks: [
              TextStoryBlock(
                id: 'b0',
                source: TextBlockSource.ai,
                branches: const ['音乐再起。'],
                bgmSnapshotAfter: bgmA,
                createdAt: now,
              ),
            ],
            stageState: s.stageState.copyWith(activeBgm: bgmA),
          ),
        );
        await controller.stopStoryBgm();
        final s2 = controller.createStory(
          mode: TextStoryMode.story,
          title: '故事 B',
          opening: '空白。',
          engine: TextStoryEngine.thirdParty,
        );
        controller.selectStory(s2.id);
        controller.selectStory(s1.id);
        final reloadedS1 = controller.state.stories.firstWhere(
          (s) => s.id == s1.id,
        );
        expect(controller.resolveStoryBgmState(reloadedS1), isNull);
      },
    );

    test(
      'exportStoryBundleJson strips machine-local paths and embeds/restores story custom audio',
      () async {
        final s = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '音频迁移故事',
          opening: '海风吹过。',
          engine: TextStoryEngine.thirdParty,
        );
        final fakeAudioSrc = File('${tempDir.path}/sample_theme.ogg');
        await fakeAudioSrc.writeAsBytes(const [79, 103, 103, 83, 1, 2, 3, 4]);
        final audioEntry = await controller.importStoryCustomAudio(
          sourcePath: fakeAudioSrc.path,
          name: '主题曲',
          kindHint: 'bgm',
        );
        expect(audioEntry, isNotNull);

        final now = DateTime(2026, 12, 11);
        controller.updateStoryById(
          s.id,
          (cur) => cur.copyWith(
            piSessionFile: 'C:/Users/secret/session.jsonl',
            boardAgentSessionFile: 'C:/Users/secret/board.jsonl',
            piSentContextDigests: const {'memory': 'abc123'},
            folderId: 'fld_local_only',
            attachedLoreGroupIds: const ['grp_local_only'],
            boardCards: [
              TextStoryBoardCard(
                id: 'c1',
                title: '状态',
                forgeSessionFile: 'C:/Users/secret/forge.jsonl',
                updatedAt: now,
              ),
            ],
            compactions: [
              TextStoryCompactionCheckpoint(
                id: 'cmp1',
                upToBlockId: cur.blocks.first.id,
                summary: '摘要',
                compactedBlockCount: 1,
                piEntryId: 'pi_entry_1',
                piParentEntryId: 'pi_parent_1',
                createdAt: now,
              ),
            ],
          ),
        );

        const imagePath = 'C:/Users/secret/sketch.png';
        controller.attachIllustration(
          s.blocks.first.id,
          const TextSceneIllustration(title: 'sketch', imagePath: imagePath),
        );
        expect(controller.exportActiveStoryJson(), isNot(contains(imagePath)));
        final bundleJson = await controller.exportActiveStoryBundleJson();
        expect(bundleJson, isNot(contains(imagePath)));
        expect(
          controller.state.activeStory!.blocks.first.illustration!.imagePath,
          imagePath,
        );
        expect(bundleJson, isNotNull);
        final decoded = jsonDecode(bundleJson!) as Map<String, dynamic>;
        expect(decoded.containsKey('piSessionFile'), isFalse);
        expect(decoded.containsKey('boardAgentSessionFile'), isFalse);
        expect(decoded.containsKey('piSentContextDigests'), isFalse);
        expect(decoded.containsKey('folderId'), isFalse);
        expect(decoded.containsKey('attachedLoreGroupIds'), isFalse);
        expect(
          (decoded['boardCards'] as List).first,
          isNot(contains('forgeSessionFile')),
        );
        expect(
          (decoded['compactions'] as List).first,
          isNot(contains('piEntryId')),
        );
        expect(decoded['embeddedAudioAssets'], isA<Map>());
        expect(
          (decoded['embeddedAudioAssets'] as Map).containsKey(
            audioEntry!.fileName,
          ),
          isTrue,
        );

        final imported = await controller.importStoryBundleJson(bundleJson);
        expect(imported, isNotNull);
        expect(imported!.blocks.first.illustration!.imagePath, isNull);
        expect(imported.blocks.first.illustration!.title, 'sketch');
        final restoredDir = await storage.resolveStoryAudioDir(imported.id);
        final restoredFile = File('${restoredDir.path}/${audioEntry.fileName}');
        expect(await restoredFile.exists(), isTrue);
        expect(await restoredFile.readAsBytes(), const [
          79,
          103,
          103,
          83,
          1,
          2,
          3,
          4,
        ]);
      },
    );

    test(
      'SillyTavern Option 2A: atomic lorebook pack import, iconName roundtrip, and CharX asset skip warning',
      () {
        final groupsBefore = controller.state.lorebookGroups.length;
        // 0-entry JSON must NOT create an orphan empty pack
        expect(
          controller.importLorebookAsNewPack(
            '{"name":"空包","entries":{}}',
            fallbackName: 'empty',
          ),
          isNull,
        );
        expect(controller.state.lorebookGroups.length, groupsBefore);

        // Export World Info preserves iconName and roundtrips cleanly
        final exported = SillyTavernInteropService.exportWorldInfoJson(const [
          TextLorebookEntry(
            id: 'e1',
            name: '红雾协议',
            keys: ['红雾'],
            content: '午夜触发的异常协议。',
            category: '规则',
            iconName: 'warning',
            caseSensitive: true,
            matchWholeWords: true,
          ),
        ], name: '雾港档案');
        final importedPack = controller.importLorebookAsNewPack(
          jsonEncode(exported),
          fallbackName: 'fallback_name',
        );
        expect(importedPack, isNotNull);
        expect(importedPack!.group.name, '雾港档案');
        expect(importedPack.group.kind, TextCodexPackKind.lorebook);
        expect(importedPack.count, 1);
        final importedEntry = controller.state.lorebooks.firstWhere(
          (e) => e.groupId == importedPack.group.id,
        );
        expect(importedEntry.iconName, 'warning');
        expect(importedEntry.caseSensitive, isTrue);
        expect(importedEntry.matchWholeWords, isTrue);

        // CharX archive with embedded character_book + extra non-cover assets
        final archive = Archive();
        final cardJson = utf8.encode(
          jsonEncode({
            'spec': 'chara_card_v3',
            'data': {
              'name': '夜班调查员',
              'description': '值守十三楼。',
              'first_mes': '电梯停在了十三楼。',
              'assets': [
                {
                  'type': 'icon',
                  'name': 'main',
                  'uri': 'embeded://assets/cover.png',
                },
                {
                  'type': 'emotion',
                  'name': 'angry',
                  'uri': 'embeded://assets/angry.png',
                },
              ],
              'character_book': {
                'name': '十三楼世界书',
                'entries': [
                  {
                    'keys': ['十三楼'],
                    'content': '不存在的楼层。',
                  },
                ],
              },
            },
          }),
        );
        archive.addFile(ArchiveFile('card.json', cardJson.length, cardJson));
        archive.addFile(
          ArchiveFile('assets/cover.png', 4, Uint8List.fromList([1, 2, 3, 4])),
        );
        archive.addFile(
          ArchiveFile('assets/angry.png', 4, Uint8List.fromList([5, 6, 7, 8])),
        );
        final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
        final parsed = SillyTavernInteropService.parseCharacterCardBytes(
          zipBytes,
          fileName: 'night_shift.charx',
          idGenerator: () => 'id1',
        );
        expect(parsed.loreGroup?.kind, TextCodexPackKind.lorebook);
        expect(parsed.warnings.any((w) => w.contains('非封面内嵌资产')), isTrue);
      },
    );

    test(
      'opening a template keeps edits and existing saves after reloading',
      () async {
        final saved = controller.saveCustomScenario(
          mode: TextStoryMode.adventure,
          title: '夜班',
          opening: '电梯停在十三楼。',
        );
        controller.startStandardRp('标准 RP');
        final previous = controller.state.activeStoryId;
        controller.updateMemory('已设定的角色背景');
        final created = controller.createFromScenario(
          saved,
          engine: TextStoryEngine.thirdParty,
        );
        await storage.flush();
        await controller.reloadFromDisk();
        expect(
          controller.state.stories
              .singleWhere((story) => story.id == previous)
              .memory,
          '已设定的角色背景',
        );
        expect(
          controller.state.stories
              .singleWhere((story) => story.id == created.id)
              .blocks
              .first
              .activeText,
          '电梯停在十三楼。',
        );
      },
    );
    test(
      'saveCustomScenario preserves unedited fields and createFromScenario isolates official vs thirdParty',
      () {
        final group = controller.addLorebookGroup(name: '模组世界书');
        final saved = controller.saveCustomScenario(
          id: 'scn_keep_meta',
          mode: TextStoryMode.adventure,
          title: '原始剧本',
          description: '简介',
          opening: '开场。',
          linkedLoreGroupId: group.id,
          coverPath: 'card_cover.png',
          boardBlueprint: '【状态卡】体力 100',
          initialSuggestions: const [
            TextAdventureSuggestion(
              mode: TextComposerMode.doAction,
              label: '行动',
              text: '调查房间',
            ),
          ],
          supportedEngines: const [
            TextStoryEngine.officialNai,
            TextStoryEngine.thirdParty,
          ],
        );

        // Editing title/description via editor omits coverPath & linkedLoreGroupId -> must preserve them!
        final edited = controller.saveCustomScenario(
          id: saved.id,
          mode: saved.mode,
          title: '改名后的剧本',
          description: '更新简介',
          opening: saved.opening,
          boardBlueprint: saved.boardBlueprint,
          supportedEngines: saved.supportedEngines,
        );
        expect(edited.coverPath, 'card_cover.png');
        expect(edited.linkedLoreGroupId, group.id);
        expect(edited.initialSuggestions.length, 1);

        // Launch as third-party: keeps boardBlueprint & suggestions
        final tpStory = controller.createFromScenario(
          edited,
          engine: TextStoryEngine.thirdParty,
        );
        expect(tpStory.initialBoardBlueprint, '【状态卡】体力 100');
        expect(tpStory.suggestions.length, 1);

        // Launch as official NAI: strictly strips third-party suggestions, deck, stage, persona & blueprint
        final naiStory = controller.createFromScenario(
          edited,
          engine: TextStoryEngine.officialNai,
        );
        expect(naiStory.initialBoardBlueprint, isEmpty);
        expect(naiStory.suggestions, isEmpty);
        expect(naiStory.personaId, isNull);
        expect(naiStory.stageEntities, isEmpty);
        expect(naiStory.stageBackdrops, isEmpty);
      },
    );

    test(
      'cascade deletes clean linkedPersonaIds, attachedGroupExclusions, story regexRules, and invalid OOC composerMode',
      () async {
        final persona = controller.createPersona(name: '林夜');
        final group = controller.addLorebookGroup(name: '测试设定包');
        controller.toggleWorldGroupPersona(group.id, persona.id);
        controller.saveCustomScenario(
          id: 'scn_linked',
          mode: TextStoryMode.adventure,
          title: '关联剧本',
          linkedLoreGroupId: group.id,
        );

        final official = controller.createStory(
          mode: TextStoryMode.story,
          title: '官方故事',
          opening: '开篇。',
          engine: TextStoryEngine.officialNai,
        );
        final tp = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '第三方故事',
          opening: '开篇。',
          engine: TextStoryEngine.thirdParty,
          attachedLoreGroupIds: [group.id],
        );
        controller.toggleStoryGroupExclusion(
          tp.id,
          group.id,
          personaId: persona.id,
        );
        controller.upsertRegexRule(
          TextRegexRule(
            id: 'rx_story_only',
            name: '仅本故事规则',
            pattern: 'foo',
            replacement: 'bar',
            storyId: tp.id,
          ),
        );
        controller.setComposerMode(TextComposerMode.ooc);
        expect(controller.state.composerMode, TextComposerMode.ooc);

        // deletePersona cleans world pack linkedPersonaIds & story exclusions
        controller.deletePersona(persona.id);
        expect(
          controller.state.lorebookGroups
              .firstWhere((g) => g.id == group.id)
              .linkedPersonaIds,
          isEmpty,
        );
        expect(
          controller.state.stories
              .firstWhere((s) => s.id == tp.id)
              .attachedGroupExclusions,
          isEmpty,
        );

        // deleteLorebookGroup cleans scenario linkedLoreGroupId
        controller.deleteLorebookGroup(group.id);
        expect(
          controller.state.customScenarios
              .firstWhere((s) => s.id == 'scn_linked')
              .linkedLoreGroupId,
          isNull,
        );

        // deleteStory deletes story-scoped regex rules and resets invalid OOC mode when falling back to official story
        await controller.deleteStory(tp.id);
        expect(
          controller.state.regexRules.any((r) => r.id == 'rx_story_only'),
          isFalse,
        );
        expect(controller.state.activeStoryId, official.id);
        expect(controller.state.composerMode, isNot(TextComposerMode.ooc));
      },
    );
  });
}
