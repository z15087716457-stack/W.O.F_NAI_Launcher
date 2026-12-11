import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_soundscape_engine.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _TestBgmBackend implements TextSoundscapeBackend {
  final List<({TextSoundBgmState bgm, String path, bool isFilePath})> bgmPlays =
      [];
  int bgmStops = 0;
  final List<double> bgmVolumes = [];
  final List<double> ambVolumes = [];
  final List<double> sfxVolumes = [];
  final List<({TextSoundAmbLayer layer, String path, bool isFilePath})>
  ambPlays = [];

  @override
  Future<bool> ensureInitialized() async => true;

  @override
  Future<void> playBgm({
    required TextSoundBgmState bgm,
    required String sourcePath,
    required bool isFilePath,
  }) async {
    bgmPlays.add((bgm: bgm, path: sourcePath, isFilePath: isFilePath));
  }

  @override
  Future<void> stopBgm({int fadeMs = 1000}) async {
    bgmStops++;
  }

  @override
  Future<void> setAmbLayer({
    required TextSoundAmbLayer layer,
    required String sourcePath,
    required bool isFilePath,
  }) async {
    ambPlays.add((layer: layer, path: sourcePath, isFilePath: isFilePath));
  }

  @override
  Future<void> updateAmbLayerVolume(
    String id,
    double volume, {
    int fadeMs = 120,
  }) async {}

  @override
  Future<void> stopAmbLayer(String id, {int fadeMs = 600}) async {}

  @override
  Future<void> stopAllAmb({int fadeMs = 600}) async {}

  @override
  Future<void> playSfx({
    required String sourcePath,
    required bool isFilePath,
    double volume = 0.85,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {}

  @override
  Future<void> playVoice({
    required String sourcePath,
    required bool isFilePath,
    double volume = 1.0,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {}

  @override
  void setBgmBusVolume(double volume) => bgmVolumes.add(volume);

  @override
  void setAmbBusVolume(double volume) => ambVolumes.add(volume);

  @override
  void setSfxBusVolume(double volume) => sfxVolumes.add(volume);

  @override
  void setVoiceBusVolume(double volume) {}

  @override
  void setMasterMuted(bool muted) {}

  @override
  void setVoiceDucking(bool active) {}

  @override
  void setSuspended(bool suspended) {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('<bgm/> narrative parser & snapshot folding', () {
    test('parses <bgm/> invisibly, holds partial tail, and folds final state cleanly', () {
      const raw =
          '<amb id="rain" vol="0.5"/><bgm id="custom:night_watch" vol="0.72" fade="1500"/>走廊灯光闪烁。<bgm id="custom:chase_theme" vol="0.80"/> footsteps!';
      final doc = TextNarrativeStageParser.parse(raw);
      expect(doc.hasAudioMarkup, isTrue);
      expect(doc.hasBgmMarkup, isTrue);
      expect(
        TextNarrativeStageParser.stripNarrativeStageMarkup(raw),
        '走廊灯光闪烁。 footsteps!',
      );

      final finalBgm = TextNarrativeStageParser.extractFinalBgm(raw);
      expect(finalBgm, isNotNull);
      expect(finalBgm!.id, 'custom:chase_theme');
      expect(finalBgm.vol, closeTo(0.80, 0.01));

      // Turning BGM off does not disturb AMB layers
      const stopRaw = '一切安静了。<bgm off="true"/>';
      expect(
        TextNarrativeStageParser.extractFinalBgm(stopRaw, baseBgm: finalBgm),
        isNull,
      );
      final ambSnap = TextNarrativeStageParser.extractFinalAmbSnapshot(
        raw,
      );
      expect(ambSnap.map((e) => e.id).toList(), ['rain']);

      // Streaming partial tag withheld safely
      final partial = TextNarrativeStageParser.parse(
        '门缓缓打开。<bgm id="night_',
        streaming: true,
      );
      expect(partial.hasUnclosedTail, isTrue);
      expect(partial.totalVisibleRunes, '门缓缓打开。'.runes.length);
    });
  });

  group('TextWorldAssetRef path traversal safety', () {
    test('builds and parses valid world/general refs and rejects traversal', () {
      final wRef = TextWorldAssetRef.worldRef('grp_1', 'hallway.jpg');
      expect(wRef, 'world:grp_1/hallway.jpg');
      final parsedW = TextWorldAssetRef.parseWorldRef(wRef);
      expect(parsedW?.groupId, 'grp_1');
      expect(parsedW?.fileName, 'hallway.jpg');

      final gRef = TextWorldAssetRef.generalRef('ambient_piano.ogg');
      expect(gRef, 'general/ambient_piano.ogg');
      expect(TextWorldAssetRef.parseGeneralRef(gRef), 'ambient_piano.ogg');

      // Rejects traversal & nested paths
      expect(TextWorldAssetRef.parseWorldRef('world:../etc/passwd'), isNull);
      expect(TextWorldAssetRef.parseWorldRef('world:grp_1/../secret.png'), isNull);
      expect(TextWorldAssetRef.parseWorldRef('world:grp_1/sub/a.png'), isNull);
      expect(TextWorldAssetRef.parseGeneralRef('general/../secret.ogg'), isNull);
      expect(TextWorldAssetRef.parseGeneralRef('general/a\\b.ogg'), isNull);
    });
  });

  group('Codex 3.0 world group & general asset pool inheritance (2A)', () {
    late Directory tempDir;
    late _TestBgmBackend backend;
    late TextSoundscapeController soundscape;
    late TextStudioController controller;
    late File samplePng;
    late File sampleOgg;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('codex_world_assets_');
      final image = img.Image(width: 64, height: 36);
      img.fill(image, color: img.ColorRgb8(24, 32, 48));
      samplePng = File('${tempDir.path}/sample_bg.png');
      await samplePng.writeAsBytes(img.encodePng(image));
      sampleOgg = File('${tempDir.path}/sample_bgm.ogg');
      await sampleOgg.writeAsBytes(List<int>.filled(1024, 0x4F));

      final storage = TextStudioStorageService(
        rootDirProvider: () async => tempDir,
      );
      backend = _TestBgmBackend();
      soundscape = TextSoundscapeController(
        backend: backend,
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
            badge: 'Opus',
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
      controller.dispose();
      soundscape.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('inherits world assets, enforces 2A general pool opt-in, supports override & default backdrop, and syncs 3-track volumes', () async {
      // 1. Unified 3-track volume mixer sync (single source of truth)
      controller.setSoundscapeBgmVolume(0.82);
      controller.setSoundscapeAmbVolume(0.38);
      controller.setSoundscapeSfxVolume(0.91);
      expect(controller.state.readingPrefs.bgmVolume, closeTo(0.82, 0.005));
      expect(soundscape.state.bgmVolume, closeTo(0.82, 0.005));
      expect(soundscape.state.ambVolume, closeTo(0.38, 0.005));
      expect(soundscape.state.sfxVolume, closeTo(0.91, 0.005));
      expect(backend.bgmVolumes.last, closeTo(0.82, 0.005));
      expect(backend.ambVolumes.last, closeTo(0.38, 0.005));
      expect(backend.sfxVolumes.last, closeTo(0.91, 0.005));

      // 2. Create world group + general assets + character
      final group = controller.addLorebookGroup(
        name: '十三楼怪谈',
        description: '都市异常世界观',
      );
      final npc = controller.createPersona(
        name: '林夜',
        summary: '夜班保安',
      );
      controller.toggleWorldGroupPersona(group.id, npc.id);

      final worldBg = await controller.importWorldBackdrop(
        group.id,
        sourcePath: samplePng.path,
        name: '十三楼走廊',
        note: '冷白荧光灯尽头',
      );
      final worldBgm = await controller.importWorldAudio(
        group.id,
        sourcePath: sampleOgg.path,
        name: '值班室深夜',
        note: '压抑悬疑钢琴',
        kindHint: 'bgm',
      );
      final genBg = await controller.importGeneralBackdrop(
        sourcePath: samplePng.path,
        name: '通用雨夜街道',
        note: '湿滑沥青路面',
      );
      final genBgm = await controller.importGeneralAudio(
        sourcePath: sampleOgg.path,
        name: '通用日常咖啡馆',
        note: '轻柔吉他',
        kindHint: 'bgm',
      );
      expect(worldBg, isNotNull);
      expect(worldBgm, isNotNull);
      expect(genBg, isNotNull);
      expect(genBgm, isNotNull);

      // 3. Create third-party story: initially useGeneralAssets == false (Policy 2A)
      final story = controller.createStory(
        mode: TextStoryMode.adventure,
        title: '电梯值班记录',
        opening: '夜班开始。',
        engine: TextStoryEngine.thirdParty,
      );
      expect(story.useGeneralAssets, isFalse);
      expect(controller.state.resolveBackdropsFor(story), isEmpty);
      expect(controller.state.resolveAudioEntriesFor(story), isEmpty);

      // Attach world group -> inherits world backdrop, world BGM, and world NPC
      controller.toggleStoryAttachedLoreGroup(story.id, group.id);
      var updated = controller.state.activeStory!;
      expect(
        controller.state.resolveBackdropsFor(updated).map((b) => b.id).toList(),
        [worldBg!.id],
      );
      expect(
        controller.state.resolveAudioEntriesFor(updated).map((a) => a.id).toList(),
        [worldBgm!.id],
      );
      expect(
        controller.state.resolveMountedCastFor(updated).map((p) => p.id).toList(),
        [npc.id],
      );

      // Payload has [Story Music BGM] for worldBgm, and does NOT leak general pool yet
      final payload = TextStoryPiBridge.buildTurnUserPayload(
        story: updated,
        availableLorebooks: const [],
        lorebookGroups: controller.state.lorebookGroups,
        generalAssets: controller.state.generalAssets,
        userInputText: '检查走廊',
        isOpeningSeed: false,
      );
      expect(payload, contains('[Story Music BGM'));
      expect(payload, contains(worldBgm.customRef));
      expect(payload, contains(worldBg.id));
      expect(payload, isNot(contains(genBg!.id)));
      expect(payload, isNot(contains(genBgm!.customRef)));

      // Opt-in to general assets (Policy 2A) -> now includes general pool too
      controller.toggleStoryUseGeneralAssets(story.id);
      updated = controller.state.activeStory!;
      expect(updated.useGeneralAssets, isTrue);
      expect(
        controller.state.resolveBackdropsFor(updated).map((b) => b.id).toList(),
        [worldBg.id, genBg.id],
      );
      expect(
        controller.state.resolveAudioEntriesFor(updated).map((a) => a.id).toList(),
        [worldBgm.id, genBgm.id],
      );

      // Story default backdrop fallback resolves onto visualStageLive
      controller.setStoryDefaultBackdrop(story.id, worldBg.id);
      expect(controller.state.visualStageLive.bgId, worldBg.id);

      // Auditioning world BGM plays via dedicated BGM bus
      await controller.playStoryBgm(worldBgm.customRef);
      expect(backend.bgmPlays, isNotEmpty);
      expect(backend.bgmPlays.last.bgm.id, worldBgm.customRef);
      expect(backend.bgmPlays.last.isFilePath, isTrue);

      // Official NAI story never inherits world/general visual or audio assets
      final officialStory = controller.createStory(
        mode: TextStoryMode.story,
        title: '官方纯小说',
        opening: 'Once upon a time.',
        engine: TextStoryEngine.officialNai,
      );
      controller.toggleStoryAttachedLoreGroup(officialStory.id, group.id);
      expect(controller.state.resolveBackdropsFor(officialStory), isEmpty);
      expect(controller.state.resolveAudioEntriesFor(officialStory), isEmpty);
      expect(controller.state.resolveMountedCastFor(officialStory), isEmpty);

      // Deleting world group cascades disk directory cleanup cleanly
      final storage = TextStudioStorageService(
        rootDirProvider: () async => tempDir,
      );
      final worldDir = Directory(
        '${await storage.resolveRootDirPath()}/worlds/${TextStudioStorageService.sanitizeId(group.id)}',
      );
      expect(worldDir.existsSync(), isTrue);
      controller.deleteLorebookGroup(group.id);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(worldDir.existsSync(), isFalse);
    });

    test('Scheme A hot-reload ignores self-writes, reloads external JSON edits, evicts overwritten images, and restores world backdrop on startup', () async {
      final storage = TextStudioStorageService(
        rootDirProvider: () async => tempDir,
      );
      final watchedController = TextStudioController(
        storage: storage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [
          TextModelOption(
            modelId: 'gpt-5',
            displayName: 'GPT-5',
            badge: 'OpenAI',
            subtitle: '',
            providerId: 'p1',
            isOfficialNai: false,
          ),
        ],
        enableExternalWatch: true,
        externalWatchDebounce: const Duration(milliseconds: 60),
      );
      addTearDown(watchedController.dispose);
      await watchedController.ensureLoaded();

      // 1. Self-write does NOT count as external change
      final localStory = watchedController.createStory(
        mode: TextStoryMode.adventure,
        title: '自建故事',
        opening: '开场。',
        engine: TextStoryEngine.thirdParty,
      );
      await storage.flush();
      expect(await storage.hasExternalJsonChanges(), isFalse);
      expect(await watchedController.reloadFromDisk(), isFalse);

      // 2. External Agent writes a new world group + general_assets.json on disk
      final rootDir = Directory(await storage.resolveRootDirPath());
      final extGroup = TextLorebookGroup(
        id: 'lgrp_ext_agent',
        name: '外部 Agent 创建的世界观',
        stageBackdrops: const [
          TextStageBackdropAsset(
            id: 'bg_ext_1',
            name: '外部注入大厅',
            fileName: 'world:lgrp_ext_agent/bg_ext_1.png',
          ),
        ],
        createdAt: DateTime(2026, 12, 11),
      );
      await File('${rootDir.path}/lorebook_groups.json').writeAsString(
        '[{"id":"${extGroup.id}","name":"${extGroup.name}","stageBackdrops":[{"id":"bg_ext_1","name":"外部注入大厅","fileName":"world:lgrp_ext_agent/bg_ext_1.png"}],"createdAt":"2026-12-11T00:00:00.000"}]',
        flush: true,
      );
      expect(await storage.hasExternalJsonChanges(), isTrue);

      final reloaded = await watchedController.reloadFromDisk();
      expect(reloaded, isTrue);
      expect(
        watchedController.state.lorebookGroups.any((g) => g.id == 'lgrp_ext_agent'),
        isTrue,
      );
      // Preserves user's active story selection
      expect(watchedController.state.activeStoryId, localStory.id);
      // Subsequent check with no new external change is clean no-op
      expect(await storage.hasExternalJsonChanges(), isFalse);

      // 3. Overwriting a PNG in general/stage_assets triggers mediaRevision + eviction path
      final genStageDir = await storage.resolveGeneralStageAssetsDir();
      final revBefore = watchedController.state.mediaRevision;
      final bgFile = File('${genStageDir.path}/live_hot_bg.png');
      await bgFile.writeAsBytes(await samplePng.readAsBytes(), flush: true);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(watchedController.state.mediaRevision, greaterThan(revBefore));
      expect(
        watchedController.state.lastEvictedImagePaths.any(
          (p) => p.endsWith('live_hot_bg.png'),
        ),
        isTrue,
      );

      // 4. Fresh controller ensureLoaded() immediately resolves inherited world backdrop onto visualStageLive
      watchedController.toggleStoryAttachedLoreGroup(localStory.id, 'lgrp_ext_agent');
      watchedController.setStoryDefaultBackdrop(localStory.id, 'bg_ext_1');
      await storage.flush();

      final freshStorage = TextStudioStorageService(
        rootDirProvider: () async => tempDir,
      );
      final freshController = TextStudioController(
        storage: freshStorage,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [
          TextModelOption(
            modelId: 'gpt-5',
            displayName: 'GPT-5',
            badge: 'OpenAI',
            subtitle: '',
            providerId: 'p1',
            isOfficialNai: false,
          ),
        ],
      );
      addTearDown(freshController.dispose);
      await freshController.ensureLoaded();
      expect(freshController.state.visualStageLive.bgId, 'bg_ext_1');
    });
  });
}
