import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:path/path.dart' as p;

Uint8List _encodePngWithTransparentMargin({
  int width = 64,
  int height = 64,
  int margin = 12,
  int r = 120,
  int g = 180,
  int b = 240,
}) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final inside =
          x >= margin &&
          x < width - margin &&
          y >= margin &&
          y < height - margin;
      image.setPixelRgba(x, y, r, g, b, inside ? 255 : 0);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('TextPersona global character & entity model', () {
    test('backwards-compatible deserialization of legacy personas.json', () {
      final legacy = TextPersona.fromJson(const {
        'id': 'persona_old',
        'name': '苍羽澪',
        'summary': '银发少女',
        'description': '外表约十四岁',
        'povHint': '第二人称「你」',
        'avatarPath': 'C:/legacy/mio.png',
        'isDefault': true,
        'createdAt': '2026-12-01T00:00:00.000Z',
        'updatedAt': '2026-12-01T00:00:00.000Z',
      });

      expect(legacy.kind, TextPersonaKind.character);
      expect(legacy.avatarSource, TextPersonaAvatarSource.custom);
      expect(legacy.resolvedAvatarSource, TextPersonaAvatarSource.custom);
      final av = legacy.resolveAvatarRender();
      expect(av.bodyRef, 'C:/legacy/mio.png');
      expect(av.headRef, isNull);
      expect(legacy.hasStageAssets, isFalse);
      expect(legacy.toContextBlock(), contains('Name: 苍羽澪 (第二人称「你」)'));
    });

    test('asset ref parsing rejects traversal and prefixes layered stage entities cleanly', () {
      expect(TextPersona.parseAssetRef('persona:p1/head_calm.png'), (
        personaId: 'p1',
        fileName: 'head_calm.png',
      ));
      expect(TextPersona.parseAssetRef('persona:../etc/passwd'), isNull);
      expect(TextPersona.parseAssetRef('persona:p1/../secret.png'), isNull);
      expect(TextPersona.parseAssetRef('persona:p1/sub/file.png'), isNull);
      expect(TextPersona.parseAssetRef('plain_story_file.png'), isNull);

      final now = DateTime.utc(2026, 12, 11);
      final mio = TextPersona(
        id: 'persona_mio',
        name: '苍羽澪',
        kind: TextPersonaKind.character,
        summary: '漂泊的银发少女',
        description: '银白长发，呆毛，冰蓝眼眸',
        povHint: '第二人称「你」',
        avatarSource: TextPersonaAvatarSource.sprite,
        sayTone: '#38BDF8',
        subHint: '旅人',
        visualPrompt: 'silver long hair, ahoge, ice blue eyes',
        stageEntity: const TextStageEntity(
          id: 'cangyumio',
          name: '苍羽澪',
          layered: true,
          defaultSlot: TextStageSlot.lb,
          defaultPoseId: 'default',
          defaultExprId: 'calm',
          poses: [
            TextStagePoseLayer(
              id: 'default',
              label: '常服',
              bodyFileName: 'body_def.png',
              headOverrides: {'shock': 'head_def_shock.png'},
            ),
          ],
          variants: [
            TextStageSpriteVariant(
              id: 'calm',
              label: '平静',
              note: '默认安静神情',
              fileName: 'head_calm.png',
            ),
            TextStageSpriteVariant(
              id: 'shock',
              label: '惊愕',
              fileName: 'head_shock.png',
            ),
          ],
        ),
        createdAt: now,
        updatedAt: now,
      );

      // JSON round-trip preserves all extended fields
      final roundTrip = TextPersona.fromJson(mio.toJson());
      expect(roundTrip.sayTone, '#38BDF8');
      expect(roundTrip.subHint, '旅人');
      expect(roundTrip.visualPrompt, contains('silver long hair'));
      expect(roundTrip.avatarSource, TextPersonaAvatarSource.sprite);
      expect(roundTrip.stageEntity?.layered, isTrue);

      // Sprite-synced avatar resolves BOTH body & head layers for layered characters
      final avatar = roundTrip.resolveAvatarRender();
      expect(avatar.bodyRef, 'persona:persona_mio/body_def.png');
      expect(avatar.headRef, 'persona:persona_mio/head_calm.png');
      expect(avatar.isSpriteCrop, isTrue);

      // Projected effective stage entity prefixes every referenced file with persona:<id>/
      final eff = roundTrip.toEffectiveStageEntity()!;
      expect(eff.id, 'cangyumio');
      expect(eff.poses.first.bodyFileName, 'persona:persona_mio/body_def.png');
      expect(
        eff.poses.first.headOverrides['shock'],
        'persona:persona_mio/head_def_shock.png',
      );
      expect(eff.variants.first.fileName, 'persona:persona_mio/head_calm.png');

      // Cast context omits protagonist povHint!
      final castBlock = roundTrip.toCastContextBlock();
      expect(castBlock, contains('苍羽澪'));
      expect(castBlock, contains('stage_id=cangyumio'));
      expect(castBlock, isNot(contains('第二人称')));
    });

    test('TextStory effective entities merge protagonist, mounted cast, and story-local overrides', () {
      final now = DateTime.utc(2026, 12, 11);
      final protag = TextPersona(
        id: 'p_mio',
        name: '苍羽澪',
        stageEntity: const TextStageEntity(
          id: 'mio',
          name: '苍羽澪',
          variants: [TextStageSpriteVariant(id: 'calm', fileName: 'mio.png')],
        ),
        createdAt: now,
        updatedAt: now,
      );
      final npc = TextPersona(
        id: 'p_ahiu',
        name: '阿柊',
        stageEntity: const TextStageEntity(
          id: 'ahiu',
          name: '阿柊',
          variants: [TextStageSpriteVariant(id: 'calm', fileName: 'ahiu.png')],
        ),
        createdAt: now,
        updatedAt: now,
      );
      final prop = TextPersona(
        id: 'p_radio',
        name: '旧无线电',
        kind: TextPersonaKind.entity,
        stageEntity: const TextStageEntity(
          id: 'radio',
          name: '旧无线电',
          kind: TextStageEntityKind.prop,
          variants: [
            TextStageSpriteVariant(id: 'static', fileName: 'radio.png'),
          ],
        ),
        createdAt: now,
        updatedAt: now,
      );
      const localOverrideAhiu = TextStageEntity(
        id: 'ahiu',
        name: '阿柊（本故事覆盖）',
        variants: [TextStageSpriteVariant(id: 'calm', fileName: 'local_ahiu.png')],
      );

      final story = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        title: '测试',
        engine: TextStoryEngine.thirdParty,
        personaId: 'p_mio',
        mountedPersonaIds: const ['p_mio', 'p_ahiu', 'p_radio'],
        stageEntities: const [localOverrideAhiu],
        createdAt: now,
        updatedAt: now,
      );

      final personas = [protag, npc, prop];
      final cast = story.resolveMountedCast(personas);
      expect(cast.map((e) => e.id), ['p_ahiu', 'p_radio']);

      final eff = story.resolveEffectiveStageEntities(personas);
      expect(eff.map((e) => e.id), ['ahiu', 'mio', 'radio']);
      expect(
        eff.firstWhere((e) => e.id == 'ahiu').variants.first.fileName,
        'local_ahiu.png',
      );
      expect(
        eff.firstWhere((e) => e.id == 'mio').variants.first.fileName,
        'persona:p_mio/mio.png',
      );
      expect(
        eff.firstWhere((e) => e.id == 'radio').variants.first.fileName,
        'persona:p_radio/radio.png',
      );
    });
  });

  group('TextStoryPiBridge cast & visual stage injection', () {
    test('injects mounted cast without povHint and merges global visual stage assets', () {
      final now = DateTime.utc(2026, 12, 11);
      final protag = TextPersona(
        id: 'p_mio',
        name: '苍羽澪',
        description: '银发少女',
        povHint: '第二人称「你」',
        stageEntity: const TextStageEntity(
          id: 'cangyumio',
          name: '苍羽澪',
          variants: [
            TextStageSpriteVariant(
              id: 'blush',
              note: '被直接夸可爱时',
              fileName: 'mio_blush.png',
            ),
          ],
        ),
        createdAt: now,
        updatedAt: now,
      );
      final radio = TextPersona(
        id: 'p_radio',
        name: '旧无线电',
        kind: TextPersonaKind.entity,
        description: '挂在腰间的老式双频通讯机',
        povHint: 'SHOULD_NOT_LEAK',
        stageEntity: const TextStageEntity(
          id: 'old_radio',
          name: '旧无线电',
          kind: TextStageEntityKind.prop,
          defaultSlot: TextStageSlot.lm,
          variants: [
            TextStageSpriteVariant(
              id: 'danger',
              note: '红灯过载',
              fileName: 'radio_danger.png',
            ),
          ],
        ),
        createdAt: now,
        updatedAt: now,
      );

      final story = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        title: '十三楼',
        engine: TextStoryEngine.thirdParty,
        personaId: protag.id,
        mountedPersonaIds: [radio.id],
        createdAt: now,
        updatedAt: now,
      );

      final payload = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: const [],
        userInputText: '检查无线电',
        isOpeningSeed: false,
        persona: protag,
        mountedCast: [radio],
      );

      expect(payload, contains('[Player Persona]'));
      expect(payload, contains('Name: 苍羽澪 (第二人称「你」)'));
      expect(payload, contains('[Mounted Cast & Entities'));
      expect(payload, contains('旧无线电 (entity, stage_id=old_radio)'));
      expect(payload, isNot(contains('SHOULD_NOT_LEAK')));
      expect(payload, contains('[Story Visual Stage Assets'));
      expect(payload, contains('- cangyumio「苍羽澪」'));
      expect(payload, contains('blush(被直接夸可爱时)'));
      expect(payload, contains('- old_radio「旧无线电」'));
      expect(payload, contains('danger(红灯过载)'));

      // ThirdPartyContextStats counts mounted cast tokens alongside protagonist
      final statsWithoutCast = ThirdPartyContextStats.compute(
        story: story,
        availableLorebooks: const [],
        contextWindow: 128000,
        persona: protag,
      );
      final statsWithCast = ThirdPartyContextStats.compute(
        story: story,
        availableLorebooks: const [],
        contextWindow: 128000,
        persona: protag,
        mountedCast: [radio],
      );
      expect(statsWithCast.personaTokens, greaterThan(statsWithoutCast.personaTokens));
      expect(statsWithCast.personaPreview, contains('[Mounted Cast & Entities]'));
      expect(statsWithCast.personaPreview, contains('旧无线电'));
      expect(statsWithCast.personaPreview, isNot(contains('SHOULD_NOT_LEAK')));
    });
  });

  group('TextStudioStorageService global persona assets, .charpack & .story bundling', () {
    late Directory tempDir;
    late TextStudioStorageService storage;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('wof_char_lib_test_');
      storage = TextStudioStorageService(rootDirProvider: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('imports avatar & sprites (trim flat, preserve layered), exports & imports .charpack and .story bundle', () async {
      final srcFlat = File(p.join(tempDir.path, 'src_flat.png'));
      final srcLayered = File(p.join(tempDir.path, 'src_layer.png'));
      final srcAvatar = File(p.join(tempDir.path, 'src_avatar.png'));
      await srcFlat.writeAsBytes(_encodePngWithTransparentMargin(width: 64, height: 64, margin: 12));
      await srcLayered.writeAsBytes(_encodePngWithTransparentMargin(width: 64, height: 64, margin: 12));
      await srcAvatar.writeAsBytes(_encodePngWithTransparentMargin(width: 80, height: 80, margin: 8));

      final avatarFile = await storage.importPersonaAvatar(
        'p_mio',
        srcAvatar.path,
        slugId: 'avatar_1',
      );
      final flatFile = await storage.importPersonaStageImage(
        'p_mio',
        srcFlat.path,
        slugId: 'mio_flat',
        trimTransparent: true,
      );
      final layerFile = await storage.importPersonaStageImage(
        'p_mio',
        srcLayered.path,
        slugId: 'mio_body',
        trimTransparent: false,
      );

      final pDir = await storage.resolvePersonaAssetsDir('p_mio');
      final decodedFlat = img.decodePng(
        await File(p.join(pDir.path, flatFile)).readAsBytes(),
      )!;
      final decodedLayer = img.decodePng(
        await File(p.join(pDir.path, layerFile)).readAsBytes(),
      )!;
      // Flat image trimmed transparent border (64 - 24 = 40, plus 2px safety pad each side -> 44), layered preserved 64x64 1:1
      expect(decodedFlat.width, 44);
      expect(decodedFlat.height, 44);
      expect(decodedLayer.width, 64);
      expect(decodedLayer.height, 64);

      final now = DateTime.utc(2026, 12, 11);
      final mio = TextPersona(
        id: 'p_mio',
        name: '苍羽澪',
        summary: '银发少女',
        description: '测试档案',
        avatarPath: avatarFile,
        avatarSource: TextPersonaAvatarSource.custom,
        stageEntity: TextStageEntity(
          id: 'cangyumio',
          name: '苍羽澪',
          layered: true,
          poses: [TextStagePoseLayer(id: 'default', bodyFileName: layerFile)],
          variants: [TextStageSpriteVariant(id: 'calm', fileName: flatFile)],
        ),
        createdAt: now,
        updatedAt: now,
      );

      // 1. .charpack round-trip under a brand-new ID
      final charpackJson = await storage.exportPersonaBundleJson(mio);
      final importedMio = await storage.importPersonaBundleJson(
        charpackJson,
        newId: 'p_mio_imported',
      );
      expect(importedMio, isNotNull);
      expect(importedMio!.id, 'p_mio_imported');
      expect(importedMio.name, '苍羽澪');
      final importedDir = await storage.resolvePersonaAssetsDir('p_mio_imported');
      expect(await File(p.join(importedDir.path, avatarFile)).exists(), isTrue);
      expect(await File(p.join(importedDir.path, layerFile)).exists(), isTrue);
      expect(await File(p.join(importedDir.path, flatFile)).exists(), isTrue);

      // 2. .story bundle embeds referenced global persona + assets and restores on another device
      final story = TextStory(
        id: 'story_1',
        mode: TextStoryMode.adventure,
        title: '跨设备故事',
        engine: TextStoryEngine.thirdParty,
        personaId: mio.id,
        createdAt: now,
        updatedAt: now,
      );
      final storyBundle = await storage.exportStoryBundleJson(
        story,
        personas: [mio],
      );
      final decodedBundle = jsonDecode(storyBundle) as Map<String, dynamic>;
      expect(decodedBundle['embeddedPersonas'], isList);
      expect(decodedBundle['embeddedPersonaAssets'], isMap);

      // Delete original dir, then restore as if on a fresh device
      await storage.deletePersonaAssetsDir('p_mio');
      expect(await pDir.exists(), isFalse);
      final restored = await storage.restoreEmbeddedPersonas(
        decodedBundle,
        existingPersonaIds: const {},
      );
      expect(restored.length, 1);
      expect(restored.first.id, 'p_mio');
      expect(await File(p.join(pDir.path, avatarFile)).exists(), isTrue);
      expect(await File(p.join(pDir.path, layerFile)).exists(), isTrue);
    });
  });

  group('TextStudioController character & entity mounting lifecycle', () {
    late Directory tempDir;
    late TextStudioStorageService storage;
    late TextStudioController controller;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('wof_char_ctrl_test_');
      storage = TextStudioStorageService(rootDirProvider: () async => tempDir);
      const testModel = TextModelOption(
        modelId: 'test-third-party',
        displayName: 'Test Model',
        badge: 'TEST',
        subtitle: 'Unit test model',
        providerId: 'p_test',
        isOfficialNai: false,
      );
      controller = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [testModel],
      );
      await controller.ensureLoaded();
      controller.createStory(
        mode: TextStoryMode.adventure,
        title: '十三楼值班',
        opening: '',
        engine: TextStoryEngine.thirdParty,
      );
    });

    tearDown(() async {
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('mounting, binding, type switch to entity, fork preservation, and cascade delete', () async {
      final mio = controller.createPersona(
        name: '苍羽澪',
        stageEntity: const TextStageEntity(
          id: 'cangyumio',
          name: '苍羽澪',
          variants: [TextStageSpriteVariant(id: 'calm', fileName: 'mio.png')],
        ),
      );
      final radio = controller.createPersona(
        name: '旧无线电',
        kind: TextPersonaKind.entity,
        stageEntity: const TextStageEntity(
          id: 'old_radio',
          name: '旧无线电',
          kind: TextStageEntityKind.prop,
          variants: [TextStageSpriteVariant(id: 'static', fileName: 'r.png')],
        ),
      );

      final storyId = controller.state.activeStory!.id;
      // Entity cannot be bound as protagonist {{user}}
      controller.bindStoryPersona(storyId, radio.id);
      expect(controller.state.activeStory!.personaId, isNull);

      // Character binds as protagonist; entity mounts as cast
      controller.bindStoryPersona(storyId, mio.id);
      controller.toggleStoryMountedPersona(storyId, radio.id);
      expect(controller.state.activeStory!.personaId, mio.id);
      expect(controller.state.activeStory!.mountedPersonaIds, [radio.id]);
      expect(
        controller.state.activeStageEntities.map((e) => e.id),
        containsAll(['cangyumio', 'old_radio']),
      );

      // Converting protagonist to entity automatically unbinds protagonist and shifts to mounted cast
      controller.updatePersona(mio.copyWith(kind: TextPersonaKind.entity));
      expect(controller.state.activeStory!.personaId, isNull);
      expect(
        controller.state.activeStory!.mountedPersonaIds,
        containsAll([radio.id, mio.id]),
      );

      // Fork preserves mountedPersonaIds
      controller.updateStoryById(
        storyId,
        (s) => s.copyWith(
          blocks: [
            TextStoryBlock(
              id: 'b1',
              source: TextBlockSource.prompt,
              branches: const ['开场'],
              createdAt: DateTime.now(),
            ),
          ],
        ),
      );
      final forked = await controller.forkStoryFromBlock('b1');
      expect(forked, isNotNull);
      expect(forked!.mountedPersonaIds, containsAll([radio.id, mio.id]));

      // Deleting persona removes it from all stories' mountedPersonaIds
      controller.deletePersona(radio.id);
      for (final s in controller.state.stories) {
        expect(s.mountedPersonaIds, isNot(contains(radio.id)));
      }
    });
  });
}
