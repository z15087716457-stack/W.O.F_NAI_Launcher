import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_writer.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/quality_preset_provider.dart';
import 'package:nai_launcher/presentation/providers/uc_preset_provider.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_diff_undo.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_thread_mapper.dart';
import '../../providers/krita/agent_bridge_draft_test.dart'
    show MemoryCharacters, MemoryDraftSettings, EmptyBlocks;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late ProviderContainer container;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('agent-undo-');
    Hive.init(directory.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox<String>(PillWorkspaceStorage.boxName);
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryDraftSettings()),
        characterPromptRepositoryProvider.overrideWithValue(MemoryCharacters()),
        promptBlockLibraryNotifierProvider.overrideWith(EmptyBlocks.new),
      ],
    );
    await container.read(promptBlockLibraryNotifierProvider.future);
    container.listen(bridgeDraftVersionProvider, (_, __) {});
  });
  tearDown(() async {
    container.dispose();
    await Hive.close();
    await directory.delete(recursive: true);
  });
  final refProvider = Provider<Ref>((ref) => ref);
  Map<String, dynamic> snapshot() =>
      // The UI loads the backup from disk via readAgentDraftBackup.
      jsonDecode(
            jsonEncode(readBridgeDraft(container.read(refProvider)).toJson()),
          )
          as Map<String, dynamic>;
  String version() => container.read(bridgeDraftVersionProvider);
  test(
    'real bridge writer undo restores only requested prompt, pill structure, backs up first',
    () async {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updatePromptImmediately('before, tags');
      final lane = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      lane.insertTranslationAt(offset: 0, source: 'artist tag', zh: '画师');
      final before = snapshot();
      final originalDoc = before['documents']['prompt'];
      params.updatePromptImmediately('after');
      params.updateNegativePromptImmediately('leave this alone');
      final current = version();
      final diff = AgentDiffRestore(
        id: 'd',
        version: current,
        backup: before,
        field: 'prompt',
      );
      expect(
        await container.read(agentDiffUndoProvider).restore(diff, directory),
        true,
      );
      expect(snapshot()['fields']['prompt'], before['fields']['prompt']);
      expect(snapshot()['fields']['negative_prompt'], 'leave this alone');
      expect(snapshot()['documents']['prompt'], originalDoc);
      expect(
        Directory('${directory.path}/draft-backups').listSync(),
        hasLength(1),
      );
      expect(
        await container.read(agentDiffUndoProvider).restore(diff, directory),
        false,
      );
    },
  );
  test(
    'single prompt redo restores the lane and cannot overwrite a later edit',
    () async {
      final params = container.read(generationParamsNotifierProvider.notifier);
      final service = container.read(agentDiffUndoProvider);
      params.updatePromptImmediately('old tag');
      final before = snapshot();
      params.updatePromptImmediately('new tag');
      final lane = container.read(
        pillWorkspaceProvider(PillScopes.main).notifier,
      );
      lane.insertTranslationAt(offset: 0, source: 'train', zh: '列车');
      final after = snapshot();
      final diff = AgentDiffRestore(
        id: 'd',
        version: version(),
        backup: before,
        field: 'prompt',
      );
      final redo = await service.swapPrompt(diff, directory);
      expect(redo?.version, version());
      expect(snapshot()['fields']['prompt'], before['fields']['prompt']);
      final undo = await service.swapPrompt(redo!, directory);
      expect(snapshot()['documents']['prompt'], after['documents']['prompt']);
      expect(snapshot()['fields']['prompt'], after['fields']['prompt']);
      final stale = await service.swapPrompt(undo!, directory);
      params.updatePromptImmediately('newer user draft');
      expect(await service.swapPrompt(stale!, directory), isNull);
      expect(snapshot()['fields']['prompt'], 'newer user draft');
      expect(
        Directory('${directory.path}/draft-backups').listSync(),
        hasLength(3),
      );
    },
  );
  test('stale version does not write or create a backup', () async {
    final before = snapshot();
    final current = version();
    container
        .read(generationParamsNotifierProvider.notifier)
        .updatePromptImmediately('new user input');
    final diff = AgentDiffRestore(
      id: 'd',
      version: current,
      backup: before,
      field: 'prompt',
    );
    expect(
      await container.read(agentDiffUndoProvider).restore(diff, directory),
      false,
    );
    expect(snapshot()['fields']['prompt'], 'new user input');
    expect(Directory('${directory.path}/draft-backups').existsSync(), false);
  });
  test(
    'character field undo preserves current other lane and identity',
    () async {
      final before = snapshot();
      final writer = container.read(bridgeDraftWriterProvider);
      writer({
        'characters': [
          for (final c in agentMaps(before['fields']['characters']))
            {...c, 'prompt': 'after character', 'uc': 'keep current uc'},
        ],
      });
      final diff = AgentDiffRestore(
        id: 'char',
        version: version(),
        backup: before,
        field: 'characters/kept/prompt',
        characterId: 'kept',
        characterIndex: 0,
      );
      expect(
        await container.read(agentDiffUndoProvider).restore(diff, directory),
        true,
      );
      final c = container
          .read(characterPromptNotifierProvider)
          .characters
          .single;
      expect(c.id, 'kept');
      expect(c.prompt, 'raw character');
      expect(c.negativePrompt, 'keep current uc');
      expect(c.thumbnailPath, 'local-thumbnail');
    },
  );
  test(
    'params card restores its keys; several cards undo in one write',
    () async {
      final params = container.read(generationParamsNotifierProvider.notifier);
      params.updatePromptImmediately('before');
      params.updateSteps(28);
      params.updateSeed(-1);
      final before = snapshot();
      params.updatePromptImmediately('after');
      params.updateSteps(40);
      params.updateSeed(1234);
      params.updateScale(7);
      final current = version();
      final restores = [
        AgentDiffRestore(
          id: 'p',
          version: current,
          backup: before,
          field: 'prompt',
        ),
        AgentDiffRestore(
          id: 'params',
          version: current,
          backup: before,
          field: 'params',
          params: const ['steps', 'seed'],
        ),
      ];
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restoreAll(restores, directory),
        true,
      );
      final now = snapshot()['fields'];
      expect(now['prompt'], 'before');
      expect(now['steps'], 28);
      expect(now['seed'], -1);
      // 卡上没有的参数（引导）保持用户当前值。
      expect(now['cfg_scale'], 7);
      expect(
        Directory('${directory.path}/draft-backups').listSync(),
        hasLength(1),
        reason: '一次写入、一份备份',
      );
      // 草稿已变：整组都不写。
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restoreAll(restores, directory),
        false,
      );
    },
  );

  test(
    'A17 (#51): undoing a newly added character removes it from UI and generation params with no empty ghost',
    () async {
      final writer = container.read(bridgeDraftWriterProvider);
      writer({'clear_characters': true});
      final beforeEmpty = snapshot();
      writer({
        'characters': [
          {
            'id': 'added-char',
            'name': 'Added',
            'prompt': 'blue hair, ribbon',
            'uc': 'hat',
            'enabled': true,
          },
        ],
      });
      final afterAddedVersion = version();
      final restores = [
        AgentDiffRestore(
          id: 'c/characters/added-char/prompt',
          version: afterAddedVersion,
          backup: beforeEmpty,
          field: 'characters/added-char/prompt',
          characterId: 'added-char',
          characterIndex: -1,
        ),
        AgentDiffRestore(
          id: 'c/characters/added-char/uc',
          version: afterAddedVersion,
          backup: beforeEmpty,
          field: 'characters/added-char/uc',
          characterId: 'added-char',
          characterIndex: -1,
        ),
      ];
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restoreAll(restores, directory),
        isTrue,
      );
      expect(
        container.read(characterPromptNotifierProvider).characters,
        isEmpty,
      );
      expect(
        container.read(generationParamsNotifierProvider).characters,
        isEmpty,
      );
    },
  );

  test(
    'A17 (#51): adding beside an existing character undoes only the added one; deleting restores order, id, metadata and pill docs',
    () async {
      final charNotifier = container.read(
        characterPromptNotifierProvider.notifier,
      );
      charNotifier.restoreAgentSnapshot(
        const CharacterPromptConfig(
          globalAiChoice: false,
          characters: [
            CharacterPrompt(
              id: 'first',
              name: 'First',
              nameIsCustom: true,
              gender: CharacterGender.male,
              prompt: '1boy, coat',
              negativePrompt: 'hat',
              thumbnailPath: 'thumb-first',
              positionMode: CharacterPositionMode.custom,
              customPosition: CharacterPosition(
                mode: CharacterPositionMode.custom,
                column: 0.25,
                row: 0.4,
              ),
            ),
            CharacterPrompt(
              id: 'second',
              name: 'Second',
              nameIsCustom: true,
              gender: CharacterGender.female,
              prompt: '1girl, scarf',
              negativePrompt: 'glasses',
              thumbnailPath: 'thumb-second',
              positionMode: CharacterPositionMode.custom,
              customPosition: CharacterPosition(
                mode: CharacterPositionMode.custom,
                column: 0.75,
                row: 0.6,
              ),
            ),
          ],
        ),
      );
      container
          .read(pillWorkspaceProvider(PillScopes.charPos('first')).notifier)
          .insertTranslationAt(offset: 0, source: '1boy, coat', zh: '外套男孩');
      final beforeAdd = snapshot();
      final firstPosDoc =
          beforeAdd['documents']['characters']['lanes']['first']['positive'];

      // 1) Add a third character, then undo only the added character.
      final writer = container.read(bridgeDraftWriterProvider);
      writer({
        'characters': [
          ...agentMaps(beforeAdd['fields']['characters']),
          {
            'id': 'third',
            'name': 'Third',
            'prompt': 'cat',
            'uc': 'dog',
            'enabled': true,
          },
        ],
      });
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restore(
              AgentDiffRestore(
                id: 'c/characters/third/prompt',
                version: version(),
                backup: beforeAdd,
                field: 'characters/third/prompt',
                characterId: 'third',
                characterIndex: -1,
              ),
              directory,
            ),
        isTrue,
      );
      final afterAddUndo = container
          .read(characterPromptNotifierProvider)
          .characters;
      expect(afterAddUndo.map((c) => c.id), ['first', 'second']);
      expect(afterAddUndo.first.thumbnailPath, 'thumb-first');
      expect(
        container.read(generationParamsNotifierProvider).characters,
        hasLength(2),
      );

      // 2) Delete 'first', then undo -> restores original order, id, gender,
      //    thumbnailPath, custom position and pill document.
      final beforeDelete = snapshot();
      writer({
        'characters': [
          for (final c in agentMaps(beforeDelete['fields']['characters']))
            if (c['id'] != 'first') c,
        ],
      });
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .map((c) => c.id),
        ['second'],
      );
      final deleteVer = version();
      expect(
        await container.read(agentDiffUndoProvider).restoreAll([
          AgentDiffRestore(
            id: 'c/characters/first/prompt',
            version: deleteVer,
            backup: beforeDelete,
            field: 'characters/first/prompt',
            characterId: 'first',
            characterIndex: 0,
          ),
          AgentDiffRestore(
            id: 'c/characters/first/uc',
            version: deleteVer,
            backup: beforeDelete,
            field: 'characters/first/uc',
            characterId: 'first',
            characterIndex: 0,
          ),
        ], directory),
        isTrue,
      );
      final restored = container
          .read(characterPromptNotifierProvider)
          .characters;
      expect(restored.map((c) => c.id), ['first', 'second']);
      expect(restored.first.name, 'First');
      expect(restored.first.nameIsCustom, isTrue);
      expect(restored.first.gender, CharacterGender.male);
      expect(restored.first.thumbnailPath, 'thumb-first');
      expect(restored.first.customPosition?.column, 0.25);
      expect(restored.first.customPosition?.row, 0.4);
      expect(restored.first.prompt, '1boy, coat');
      expect(restored.first.negativePrompt, 'hat');
      expect(
        container
            .read(pillWorkspaceProvider(PillScopes.charPos('first')))
            .document
            .toJson(),
        firstPosDoc,
      );
    },
  );

  test(
    'A18 (#52): undoing cleared custom quality/UC presets restores custom ids and underlying UC preset type',
    () async {
      container
          .read(generationParamsNotifierProvider.notifier)
          .updateCustomQualityPreset('custom-q-block');
      container
          .read(ucPresetNotifierProvider.notifier)
          .setPresetType(UcPresetType.light);
      container
          .read(ucPresetNotifierProvider.notifier)
          .setCustomEntry('custom-uc-block');
      final before = snapshot();
      container.read(bridgeDraftWriterProvider)({
        'quality_preset': 'none',
        'uc_preset': 0,
      });
      expect(container.read(qualityPresetNotifierProvider).isCustom, isFalse);
      expect(container.read(ucPresetNotifierProvider).isCustom, isFalse);

      expect(
        await container
            .read(agentDiffUndoProvider)
            .restore(
              AgentDiffRestore(
                id: 'p/params',
                version: version(),
                backup: before,
                field: 'params',
                params: const ['quality_preset', 'uc_preset'],
              ),
              directory,
            ),
        isTrue,
      );
      final q = container.read(qualityPresetNotifierProvider);
      final uc = container.read(ucPresetNotifierProvider);
      expect(q.isCustom, isTrue);
      expect(q.customEntryId, 'custom-q-block');
      expect(uc.isCustom, isTrue);
      expect(uc.customEntryId, 'custom-uc-block');
      expect(uc.presetType, UcPresetType.light);
    },
  );

  test(
    'A17 (#51): single-card undo after mixed head insertion and tail deletion preserves original relative order',
    () async {
      final charNotifier = container.read(
        characterPromptNotifierProvider.notifier,
      );
      charNotifier.restoreAgentSnapshot(
        const CharacterPromptConfig(
          globalAiChoice: false,
          characters: [
            CharacterPrompt(
              id: 'first',
              name: 'First',
              prompt: '1boy, jacket',
              negativePrompt: 'hat',
            ),
            CharacterPrompt(
              id: 'second',
              name: 'Second',
              prompt: '1girl, ribbon',
              negativePrompt: 'glasses',
            ),
            CharacterPrompt(
              id: 'third',
              name: 'Third',
              prompt: 'cat',
              negativePrompt: 'dog',
            ),
          ],
        ),
      );
      final before = snapshot();
      final writer = container.read(bridgeDraftWriterProvider);

      // Head insertion ('head-new') + deleting 'second' and 'third' + tail insertion ('tail-new').
      writer({
        'characters': [
          {
            'id': 'head-new',
            'name': 'HeadNew',
            'prompt': 'star',
            'uc': '',
            'enabled': true,
          },
          for (final c in agentMaps(before['fields']['characters']))
            if (c['id'] == 'first') c,
          {
            'id': 'tail-new',
            'name': 'TailNew',
            'prompt': 'moon',
            'uc': '',
            'enabled': true,
          },
        ],
      });

      // Undo 'third' alone first: no successor in oldOrder, must insert right after
      // predecessor 'first' (NOT at raw characterIndex 2 or before 'first').
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restore(
              AgentDiffRestore(
                id: 'c/characters/third/prompt',
                version: version(),
                backup: before,
                field: 'characters/third/prompt',
                characterId: 'third',
                characterIndex: 2,
              ),
              directory,
            ),
        isTrue,
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .map((c) => c.id),
        ['head-new', 'first', 'third', 'tail-new'],
      );

      // Re-run simpler 2-character case: [first, second] -> [head-new, first],
      // single-card undo of 'second' must produce [head-new, first, second].
      charNotifier.restoreAgentSnapshot(
        const CharacterPromptConfig(
          globalAiChoice: false,
          characters: [
            CharacterPrompt(id: 'first', prompt: '1boy'),
            CharacterPrompt(id: 'second', prompt: '1girl'),
          ],
        ),
      );
      final beforeTwo = snapshot();
      writer({
        'characters': [
          {
            'id': 'head-new',
            'name': 'HeadNew',
            'prompt': 'star',
            'uc': '',
            'enabled': true,
          },
          for (final c in agentMaps(beforeTwo['fields']['characters']))
            if (c['id'] == 'first') c,
        ],
      });
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restore(
              AgentDiffRestore(
                id: 'c/characters/second/prompt',
                version: version(),
                backup: beforeTwo,
                field: 'characters/second/prompt',
                characterId: 'second',
                characterIndex: 1,
              ),
              directory,
            ),
        isTrue,
      );
      expect(
        container
            .read(characterPromptNotifierProvider)
            .characters
            .map((c) => c.id),
        ['head-new', 'first', 'second'],
      );
    },
  );

  test(
    'A17 (#51): in-memory BridgeDraftSnapshot backup with CharacterPrompt/CharacterPosition restores cleanly while rejecting invalid types',
    () async {
      final charNotifier = container.read(
        characterPromptNotifierProvider.notifier,
      );
      charNotifier.restoreAgentSnapshot(
        const CharacterPromptConfig(
          globalAiChoice: false,
          characters: [
            CharacterPrompt(
              id: 'mem-1',
              name: 'MemOne',
              nameIsCustom: true,
              gender: CharacterGender.male,
              prompt: '1boy, cape',
              negativePrompt: 'hat',
              thumbnailPath: 'thumb-mem-1',
              positionMode: CharacterPositionMode.custom,
              customPosition: CharacterPosition(
                mode: CharacterPositionMode.custom,
                column: 0.25,
                row: 0.4,
              ),
            ),
          ],
        ),
      );
      // Intentionally raw in-memory toJson() without JSON roundtrip.
      final inMemoryBackup = readBridgeDraft(
        container.read(refProvider),
      ).toJson();
      final writer = container.read(bridgeDraftWriterProvider);
      writer({'clear_characters': true});

      // 1) Single-card deleted character restore from in-memory backup.
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restore(
              AgentDiffRestore(
                id: 'c/characters/mem-1/prompt',
                version: version(),
                backup: inMemoryBackup,
                field: 'characters/mem-1/prompt',
                characterId: 'mem-1',
                characterIndex: 0,
              ),
              directory,
            ),
        isTrue,
      );
      final singleRestored = container
          .read(characterPromptNotifierProvider)
          .characters
          .single;
      expect(singleRestored.id, 'mem-1');
      expect(singleRestored.thumbnailPath, 'thumb-mem-1');
      expect(singleRestored.customPosition?.column, 0.25);
      expect(singleRestored.customPosition?.row, 0.4);

      // 2) Full characters field restore from in-memory backup.
      writer({'clear_characters': true});
      expect(
        await container
            .read(agentDiffUndoProvider)
            .restore(
              AgentDiffRestore(
                id: 'c/characters',
                version: version(),
                backup: inMemoryBackup,
                field: 'characters',
              ),
              directory,
            ),
        isTrue,
      );
      final wholeRestored = container
          .read(characterPromptNotifierProvider)
          .characters
          .single;
      expect(wholeRestored.id, 'mem-1');
      expect(wholeRestored.gender, CharacterGender.male);
      expect(wholeRestored.customPosition?.column, 0.25);

      // 3) Malformed entry type in characters config still fails closed before writing.
      final malformedBackup = snapshot();
      ((malformedBackup['documents'] as Map)['characters'] as Map)['config'] = {
        'globalAiChoice': false,
        'characters': [123],
      };
      writer({'clear_characters': true});
      await expectLater(
        container
            .read(agentDiffUndoProvider)
            .restore(
              AgentDiffRestore(
                id: 'c/characters/bad',
                version: version(),
                backup: malformedBackup,
                field: 'characters',
              ),
              directory,
            ),
        throwsFormatException,
      );
      expect(
        container.read(characterPromptNotifierProvider).characters,
        isEmpty,
      );
    },
  );
}
