import 'dart:async';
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
  final List<
    ({TextSoundBgmState bgm, String path, bool isFilePath, double gain})
  >
  bgmPlays = [];
  int bgmStops = 0;
  final List<double> bgmVolumes = [];
  final List<double> ambVolumes = [];
  final List<double> sfxVolumes = [];
  final List<
    ({TextSoundAmbLayer layer, String path, bool isFilePath, double gain})
  >
  ambPlays = [];
  double mockNormalizeGainDb = 0.0;

  @override
  Future<bool> ensureInitialized() async => true;

  @override
  Future<void> playBgm({
    required TextSoundBgmState bgm,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  }) async {
    bgmPlays.add((
      bgm: bgm,
      path: sourcePath,
      isFilePath: isFilePath,
      gain: gainMultiplier,
    ));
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
    double gainMultiplier = 1.0,
  }) async {
    ambPlays.add((
      layer: layer,
      path: sourcePath,
      isFilePath: isFilePath,
      gain: gainMultiplier,
    ));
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

  final List<({String path, bool isFilePath, bool loop, double volume})>
  previewPlays = [];
  int previewStops = 0;

  @override
  void setSuspended(bool suspended) {}

  @override
  Future<Duration?> playPreview({
    required String sourcePath,
    required bool isFilePath,
    required bool loop,
    double volume = 0.85,
  }) async {
    previewPlays.add((
      path: sourcePath,
      isFilePath: isFilePath,
      loop: loop,
      volume: volume,
    ));
    return const Duration(milliseconds: 970);
  }

  @override
  Future<void> stopPreview({int fadeMs = 180}) async {
    previewStops++;
  }

  @override
  void evictCachedFile(String filePath) {}

  @override
  Future<double> measureNormalizeGainDb({
    required String sourcePath,
    required bool isFilePath,
    required bool isAmb,
  }) async => mockNormalizeGainDb;

  @override
  Future<void> dispose() async {}
}

void main() {
  group('<bgm/> narrative parser & snapshot folding', () {
    test(
      'parses <bgm/> invisibly, holds partial tail, and folds final state cleanly',
      () {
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
        final ambSnap = TextNarrativeStageParser.extractFinalAmbSnapshot(raw);
        expect(ambSnap.map((e) => e.id).toList(), ['rain']);

        // Streaming partial tag withheld safely
        final partial = TextNarrativeStageParser.parse(
          '门缓缓打开。<bgm id="night_',
          streaming: true,
        );
        expect(partial.hasUnclosedTail, isTrue);
        expect(partial.totalVisibleRunes, '门缓缓打开。'.runes.length);
      },
    );
  });

  group('TextWorldAssetRef path traversal safety', () {
    test(
      'builds and parses valid world/general refs and rejects traversal',
      () {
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
        expect(
          TextWorldAssetRef.parseWorldRef('world:grp_1/../secret.png'),
          isNull,
        );
        expect(
          TextWorldAssetRef.parseWorldRef('world:grp_1/sub/a.png'),
          isNull,
        );
        expect(
          TextWorldAssetRef.parseGeneralRef('general/../secret.ogg'),
          isNull,
        );
        expect(TextWorldAssetRef.parseGeneralRef('general/a\\b.ogg'), isNull);
      },
    );
  });

  group('Codex 3.0 world group & general asset pool inheritance (2A)', () {
    late Directory tempDir;
    late TextStudioStorageService testStorage;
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

      testStorage = TextStudioStorageService(
        rootDirProvider: () async => tempDir,
      );
      backend = _TestBgmBackend();
      soundscape = TextSoundscapeController(
        backend: backend,
        storage: testStorage,
      );
      controller = TextStudioController(
        storage: testStorage,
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
      await testStorage.flush();
      controller.dispose();
      soundscape.dispose();
      await testStorage.flush();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'inherits world assets, enforces 2A general pool opt-in, supports override & default backdrop, and syncs 3-track volumes',
      () async {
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
        final npc = controller.createPersona(name: '林夜', summary: '夜班保安');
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
          controller.state
              .resolveBackdropsFor(updated)
              .map((b) => b.id)
              .toList(),
          [worldBg!.id],
        );
        expect(
          controller.state
              .resolveAudioEntriesFor(updated)
              .map((a) => a.id)
              .toList(),
          [worldBgm!.id],
        );
        expect(
          controller.state
              .resolveMountedCastFor(updated)
              .map((p) => p.id)
              .toList(),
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
          controller.state
              .resolveBackdropsFor(updated)
              .map((b) => b.id)
              .toList(),
          [worldBg.id, genBg.id],
        );
        expect(
          controller.state
              .resolveAudioEntriesFor(updated)
              .map((a) => a.id)
              .toList(),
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
      },
    );

    test(
      'Scheme A hot-reload ignores self-writes, reloads external JSON edits, evicts overwritten images, and restores world backdrop on startup',
      () async {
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

        // 手动变更检查与系统文件监听使用各自的快照，避免两者抢先消费同一次改动。
        await controller.reloadFromDisk(force: true);
        expect(await testStorage.hasExternalJsonChanges(), isFalse);

        // 2. External Agent writes a new world group on disk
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
        final groupVisible = Completer<void>();
        final stopWatchingGroup = watchedController.addListener((state) {
          if (!groupVisible.isCompleted &&
              state.lorebookGroups.any((g) => g.id == extGroup.id)) {
            groupVisible.complete();
          }
        });
        await File('${rootDir.path}/lorebook_groups.json').writeAsString(
          '[{"id":"${extGroup.id}","name":"${extGroup.name}","stageBackdrops":[{"id":"bg_ext_1","name":"外部注入大厅","fileName":"world:lgrp_ext_agent/bg_ext_1.png"}],"createdAt":"2026-12-11T00:00:00.000"}]',
          flush: true,
        );
        expect(await testStorage.hasExternalJsonChanges(), isTrue);
        expect(await controller.reloadFromDisk(), isTrue);
        expect(controller.state.lorebookGroups.single.id, extGroup.id);
        await groupVisible.future.timeout(const Duration(seconds: 5));
        stopWatchingGroup();
        expect(
          watchedController.state.lorebookGroups.any(
            (g) => g.id == 'lgrp_ext_agent',
          ),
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
        final imageChanged = Completer<void>();
        final stopWatchingImage = watchedController.addListener((state) {
          if (!imageChanged.isCompleted && state.mediaRevision > revBefore) {
            imageChanged.complete();
          }
        });
        await bgFile.writeAsBytes(await samplePng.readAsBytes(), flush: true);
        await imageChanged.future.timeout(const Duration(seconds: 5));
        stopWatchingImage();
        expect(watchedController.state.mediaRevision, greaterThan(revBefore));
        expect(
          watchedController.state.lastEvictedImagePaths.any(
            (p) => p.endsWith('live_hot_bg.png'),
          ),
          isTrue,
        );

        // 4. Fresh controller ensureLoaded() immediately resolves inherited world backdrop onto visualStageLive
        watchedController.toggleStoryAttachedLoreGroup(
          localStory.id,
          'lgrp_ext_agent',
        );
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
      },
    );

    testWidgets('preview honors silence and the decoded clip duration', (
      tester,
    ) async {
      final device = _TestBgmBackend();
      final player = TextSoundscapeController(backend: device);
      addTearDown(player.dispose);
      player.applyPreferences(muted: false, ambVolume: 0, sfxVolume: 0);
      await player.auditionBuiltinSound('knock');
      expect(device.previewPlays.single.volume, 0);
      expect(player.state.previewDuration, const Duration(milliseconds: 970));
      await tester.pump(const Duration(milliseconds: 969));
      expect(player.state.previewingId, 'knock');
      await tester.pump(const Duration(milliseconds: 1));
      expect(player.state.previewingId, isNull);
      await player.auditionBuiltinSound('rain');
      await tester.pump(const Duration(seconds: 3));
      expect(player.state.previewingId, 'rain');
      expect(device.previewPlays.last.volume, 0);
      await player.stopPreview();
      expect(player.state.previewingId, isNull);
    });

    test(
      'Codex 3.1: isolated preview (#2), base sound overrides & normalization (#4), per-session exclusions (#8), and independent folders/tiers (#10-#12)',
      () async {
        // #2 Preview runs on isolated preview bus even when story audio is suspended, without mutating activeBgm/activeLayers
        soundscape.setSuspended(true);
        await soundscape.auditionBuiltinSound(kTextBuiltinAmbSounds.first.id);
        expect(backend.previewPlays, hasLength(1));
        expect(soundscape.state.previewingId, kTextBuiltinAmbSounds.first.id);
        expect(soundscape.state.activeBgm, isNull);
        expect(soundscape.state.activeLayers, isEmpty);
        await soundscape.stopPreview();
        expect(soundscape.state.previewingId, isNull);
        soundscape.setSuspended(false);

        // #4 Base Sound Library: user-added base audio exposed by default even when useGeneralAssets == false
        final baseSfx = await controller.importGeneralBaseAudio(
          sourcePath: sampleOgg.path,
          name: '通用提示音',
          note: '默认暴露给所有第三方故事',
          kindHint: 'sfx',
        );
        expect(baseSfx, isNotNull);

        final story = controller.createStory(
          mode: TextStoryMode.adventure,
          title: '独立会话',
          opening: '开始。',
          engine: TextStoryEngine.thirdParty,
        );
        expect(story.useGeneralAssets, isFalse);
        expect(
          controller.state.resolveAudioEntriesFor(story).map((a) => a.id),
          contains(baseSfx!.id),
        );

        // #4 Builtin override: replace file, adjust gain, hide & restore + GM disabled list
        final targetBuiltin = kTextBuiltinAmbSounds.first.id;
        await controller.replaceBuiltinSoundFile(
          targetBuiltin,
          sourcePath: sampleOgg.path,
        );
        controller.updateBuiltinSoundOverride(
          targetBuiltin,
          (cur) => cur.copyWith(customLabelZh: '定制暴雨', gainDb: -4.0),
        );
        expect(
          TextSoundscapeCatalog.labelFor(
            targetBuiltin,
            builtinOverrides:
                controller.state.generalAssets.builtinSoundOverrides,
          ),
          '定制暴雨',
        );
        controller.updateBuiltinSoundOverride(
          targetBuiltin,
          (cur) => cur.copyWith(hidden: true),
        );
        final hiddenPayload = TextStoryPiBridge.buildTurnUserPayload(
          story: controller.state.activeStory!,
          availableLorebooks: const [],
          lorebookGroups: controller.state.lorebookGroups,
          generalAssets: controller.state.generalAssets,
          userInputText: '观察窗外',
          isOpeningSeed: false,
        );
        expect(hiddenPayload, contains('[Disabled Built-in Sound IDs'));
        expect(hiddenPayload, contains(targetBuiltin));
        await controller.restoreBuiltinSoundDefault(targetBuiltin);
        expect(
          controller.state.generalAssets.builtinSoundOverrides[targetBuiltin],
          isNull,
        );

        // #4 Pure-Dart WAV PCM loudness normalization estimator
        final quietWav = File('${tempDir.path}/quiet_test.wav');
        const sampleRate = 8000;
        const numSamples = 800;
        const dataSize = numSamples * 2;
        final bytes = <int>[
          // RIFF header
          ...'RIFF'.codeUnits,
          (36 + dataSize) & 0xFF,
          ((36 + dataSize) >> 8) & 0xFF,
          ((36 + dataSize) >> 16) & 0xFF,
          ((36 + dataSize) >> 24) & 0xFF,
          ...'WAVE'.codeUnits,
          ...'fmt '.codeUnits,
          16, 0, 0, 0,
          1, 0, // PCM
          1, 0, // mono
          sampleRate & 0xFF, (sampleRate >> 8) & 0xFF, 0, 0,
          (sampleRate * 2) & 0xFF, ((sampleRate * 2) >> 8) & 0xFF, 0, 0,
          2, 0, // block align
          16, 0, // 16-bit
          ...'data'.codeUnits,
          dataSize & 0xFF,
          (dataSize >> 8) & 0xFF,
          (dataSize >> 16) & 0xFF,
          (dataSize >> 24) & 0xFF,
        ];
        for (var i = 0; i < numSamples; i++) {
          final v = (i.isEven ? 600 : -600);
          bytes.add(v & 0xFF);
          bytes.add((v >> 8) & 0xFF);
        }
        await quietWav.writeAsBytes(bytes, flush: true);
        final storage = TextStudioStorageService(
          rootDirProvider: () async => tempDir,
        );
        final normGain = await storage.estimateNormalizeGainDb(
          quietWav.path,
          isAmb: false,
        );
        expect(normGain, greaterThan(0.0));
        expect(normGain, lessThanOrEqualTo(6.0));

        // #10/#11/#12 Independent folders, 2-tier packs, reorder, upgrade, and session deletion never deletes packs
        final folder = controller.createCodexFolder('跑团归档');
        final lightPack = controller.addLorebookGroup(
          name: '散装世界书',
          kind: TextCodexPackKind.lorebook,
          folderId: folder.id,
        );
        final fullPack = controller.addLorebookGroup(
          name: '完整设定项目',
          kind: TextCodexPackKind.project,
        );
        expect(lightPack.isLightweightLorebook, isTrue);
        expect(fullPack.isFullProject, isTrue);

        controller.upgradeLorebookGroupToProject(lightPack.id);
        expect(
          controller.state.lorebookGroups
              .firstWhere((g) => g.id == lightPack.id)
              .isFullProject,
          isTrue,
        );

        controller.reorderLorebookGroups([fullPack.id, lightPack.id]);
        expect(controller.state.lorebookGroups.first.id, fullPack.id);

        controller.deleteCodexFolder(folder.id);
        expect(
          controller.state.lorebookGroups
              .firstWhere((g) => g.id == lightPack.id)
              .folderId,
          isNull,
        );

        // #8 Per-session pack exclusions do not mutate master pack, and reset restores all
        final bgA = await controller.importWorldBackdrop(
          fullPack.id,
          sourcePath: samplePng.path,
          name: '大厅',
        );
        final bgB = await controller.importWorldBackdrop(
          fullPack.id,
          sourcePath: samplePng.path,
          name: '地下室',
        );
        final npc = controller.createPersona(name: '守门人', summary: 'NPC');
        controller.toggleWorldGroupPersona(fullPack.id, npc.id);
        controller.addLorebook(
          name: '守门人暗号',
          keys: const ['暗号'],
          content: '午夜敲三下。',
          groupId: fullPack.id,
        );
        final loreEntry = controller.state.lorebooks.firstWhere(
          (e) => e.groupId == fullPack.id,
        );

        controller.toggleStoryAttachedLoreGroup(story.id, fullPack.id);
        controller.toggleStoryGroupExclusion(
          story.id,
          fullPack.id,
          backdropId: bgB!.id,
        );
        controller.toggleStoryGroupExclusion(
          story.id,
          fullPack.id,
          personaId: npc.id,
        );
        controller.toggleStoryGroupExclusion(
          story.id,
          fullPack.id,
          lorebookId: loreEntry.id,
        );

        final tunedStory = controller.state.stories.firstWhere(
          (s) => s.id == story.id,
        );
        expect(tunedStory.hasExclusionsForGroup(fullPack.id), isTrue);
        expect(
          controller.state.resolveBackdropsFor(tunedStory).map((b) => b.id),
          [bgA!.id],
        );
        expect(controller.state.resolveMountedCastFor(tunedStory), isEmpty);
        expect(loreEntry.appliesToStory(tunedStory), isFalse);
        // Master pack untouched
        expect(
          controller.state.lorebookGroups
              .firstWhere((g) => g.id == fullPack.id)
              .stageBackdrops,
          hasLength(2),
        );

        controller.resetStoryGroupExclusions(story.id, fullPack.id);
        final restoredStory = controller.state.stories.firstWhere(
          (s) => s.id == story.id,
        );
        expect(restoredStory.hasExclusionsForGroup(fullPack.id), isFalse);
        expect(
          controller.state.resolveBackdropsFor(restoredStory),
          hasLength(2),
        );
        expect(loreEntry.appliesToStory(restoredStory), isTrue);

        // Deleting story session NEVER deletes independent Codex packs (#10)
        await controller.deleteStory(story.id);
        expect(
          controller.state.lorebookGroups.any((g) => g.id == fullPack.id),
          isTrue,
        );

        // #1 General asset pool defaults to single ['规则'] category, supports delete-to-empty persistence without resurrecting
        expect(controller.state.generalAssets.lorebookCategories, ['规则']);
        controller.updateLorebookCategories(
          categories: const [],
          deleted: const {'规则'},
        );
        expect(controller.state.generalAssets.lorebookCategories, isEmpty);
        final roundTripEmpty = TextGeneralAssetPool.fromJson(
          controller.state.generalAssets.toJson(),
        );
        expect(roundTripEmpty.lorebookCategories, isEmpty);
        controller.updateLorebookCategories(
          categories: const ['世界观', '旁白规范'],
          categoryIcons: const {'旁白规范': 'feather'},
        );
        expect(controller.state.generalAssets.lorebookCategories, [
          '世界观',
          '旁白规范',
        ]);
        expect(
          controller.state.generalAssets.lorebookCategoryIcons['旁白规范'],
          'feather',
        );

        // #3 Auto-normalize defaults ON (applies measured dB + user gainDb), disabling it bypasses measured dB
        backend.mockNormalizeGainDb = 6.0;
        await soundscape.auditionBuiltinSound(targetBuiltin);
        final volAutoOn = backend.previewPlays.last.volume;
        await soundscape.stopPreview();

        controller.updateBuiltinSoundOverride(
          targetBuiltin,
          (cur) => cur.copyWith(autoNormalize: false),
        );
        await soundscape.auditionBuiltinSound(targetBuiltin);
        final volAutoOff = backend.previewPlays.last.volume;
        await soundscape.stopPreview();
        expect(volAutoOn, greaterThan(volAutoOff * 1.5));
        backend.mockNormalizeGainDb = 0.0;
      },
    );
  });
}
