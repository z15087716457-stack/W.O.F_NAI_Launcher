import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_soundscape_engine.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

class _RecordingSoundscapeBackend implements TextSoundscapeBackend {
  final List<({TextSoundBgmState bgm, String path, bool isFilePath})>
  bgmPlayCalls = [];
  int stopBgmCalls = 0;
  final List<double> bgmBusVolCalls = [];
  final List<({TextSoundAmbLayer layer, String path, bool isFilePath})>
  ambSetCalls = [];
  final List<({String id, double vol})> ambVolCalls = [];
  final List<({String id, int fadeMs})> ambStopCalls = [];
  int stopAllAmbCalls = 0;
  final List<
    ({
      String path,
      bool isFilePath,
      double vol,
      TextAudioFilter filter,
      double pan,
      double pitch,
    })
  >
  sfxCalls = [];
  final List<bool> mutedCalls = [];
  final List<bool> duckingCalls = [];
  final List<bool> suspendedCalls = [];
  final List<double> voiceBusVolCalls = [];
  bool disposed = false;

  @override
  Future<bool> ensureInitialized() async => true;

  @override
  Future<void> playBgm({
    required TextSoundBgmState bgm,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  }) async {
    bgmPlayCalls.add((bgm: bgm, path: sourcePath, isFilePath: isFilePath));
  }

  @override
  Future<void> stopBgm({int fadeMs = 1000}) async {
    stopBgmCalls++;
  }

  @override
  Future<void> setAmbLayer({
    required TextSoundAmbLayer layer,
    required String sourcePath,
    required bool isFilePath,
    double gainMultiplier = 1.0,
  }) async {
    ambSetCalls.add((layer: layer, path: sourcePath, isFilePath: isFilePath));
  }

  @override
  Future<void> updateAmbLayerVolume(
    String id,
    double volume, {
    int fadeMs = 180,
  }) async {
    ambVolCalls.add((id: id, vol: volume));
  }

  @override
  Future<void> stopAmbLayer(String id, {int fadeMs = 600}) async {
    ambStopCalls.add((id: id, fadeMs: fadeMs));
  }

  @override
  Future<void> stopAllAmb({int fadeMs = 600}) async {
    stopAllAmbCalls++;
  }

  @override
  Future<void> playSfx({
    required String sourcePath,
    required bool isFilePath,
    double volume = 0.85,
    TextAudioFilter filter = TextAudioFilter.none,
    double pan = 0.0,
    double pitch = 1.0,
  }) async {
    sfxCalls.add((
      path: sourcePath,
      isFilePath: isFilePath,
      vol: volume,
      filter: filter,
      pan: pan,
      pitch: pitch,
    ));
  }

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
  void setMasterMuted(bool muted) => mutedCalls.add(muted);

  @override
  void setBgmBusVolume(double volume) => bgmBusVolCalls.add(volume);

  @override
  void setAmbBusVolume(double volume) {}

  @override
  void setSfxBusVolume(double volume) {}

  @override
  void setVoiceBusVolume(double volume) => voiceBusVolCalls.add(volume);

  @override
  void setVoiceDucking(bool active) => duckingCalls.add(active);

  final List<({String path, bool isFilePath, bool loop, double volume})>
  previewCalls = [];
  int stopPreviewCalls = 0;

  @override
  void setSuspended(bool suspended) => suspendedCalls.add(suspended);

  @override
  Future<Duration?> playPreview({
    required String sourcePath,
    required bool isFilePath,
    required bool loop,
    double volume = 0.85,
  }) async {
    previewCalls.add((
      path: sourcePath,
      isFilePath: isFilePath,
      loop: loop,
      volume: volume,
    ));
    return const Duration(milliseconds: 970);
  }

  @override
  Future<void> stopPreview({int fadeMs = 180}) async {
    stopPreviewCalls++;
  }

  @override
  void evictCachedFile(String filePath) {}

  @override
  Future<double> measureNormalizeGainDb({
    required String sourcePath,
    required bool isFilePath,
    required bool isAmb,
  }) async => 0.0;

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeAudioPiBridge implements TextStoryPiEngineBridge {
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
    const reply =
        '<amb id="rain" vol="0.6"/><sfx id="door_creak" pan="-0.4"/>门缝缓缓打开。';
    onEvent(const TextStoryPiTurnEvent(textDelta: reply));
    return const TextStoryPiTurnResult(
      text: reply,
      thinking: '',
      toolSteps: [],
      sessionFile: '/fake/session.jsonl',
      userEntryId: 'u1',
      assistantEntryId: 'a1',
      contextTokens: 1200,
      contextWindow: 1000000,
    );
  }

  @override
  Future<void> abort(String storyId) async {}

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
  }) async => const TextStoryPiCompactionResult(entryId: 'c1', summary: 'ok');

  @override
  Future<({String entryId, String? parentEntryId})> updateCompaction({
    required TextStory story,
    required TextModelOption model,
    required String compactionEntryId,
    required String summary,
  }) async => (entryId: 'c2', parentEntryId: null);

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
  group('TextSoundscapeCatalog & 72-cue OGG library', () {
    testWidgets('bundled takes have waveforms and peak-safe playback levels', (
      tester,
    ) async {
      final backend = SoLoudTextSoundscapeBackend();
      addTearDown(backend.dispose);
      final index =
          jsonDecode(File('assets/data/sound_peaks.json').readAsStringSync())
              as Map<String, dynamic>;
      final seen = <String>{};
      for (final spec in [...kTextBuiltinAmbSounds, ...kTextBuiltinSfxSounds]) {
        for (final path in [spec.assetPath, ?spec.alternatePath]) {
          final name = path.split('/').last;
          expect(seen.add(name), isTrue);
          final row = index[name] as Map<String, dynamic>;
          expect(row['levels'], hasLength(128));
          expect(
            row['ms'],
            greaterThanOrEqualTo(spec.isAmbience ? 45000 : 100),
          );
          final gain = await backend.measureNormalizeGainDb(
            sourcePath: path,
            isFilePath: false,
            isAmb: spec.isAmbience,
          );
          final peak = (row['truePeakDb'] as num).toDouble();
          expect(peak + gain, lessThanOrEqualTo(-1.49), reason: name);
          final delta =
              (spec.isAmbience ? -23.0 : -20.0) - (row['lufs'] as num);
          final wanted = delta.clamp(-3.0, 1.5);
          expect(
            gain,
            closeTo(peak + wanted > -1.5 ? -1.5 - peak : wanted, 0.01),
            reason: name,
          );
        }
      }
      expect(index.keys, unorderedEquals(seen));
    });

    test(
      'contains 20 ambience + 52 SFX tracks and every OGG exists on disk',
      () {
        expect(kTextBuiltinAmbSounds.length, 20);
        expect(kTextBuiltinSfxSounds.length, 52);
        final allIds = <String>{};
        for (final spec in [
          ...kTextBuiltinAmbSounds,
          ...kTextBuiltinSfxSounds,
        ]) {
          expect(
            allIds.add(spec.id),
            isTrue,
            reason: 'Duplicate id ${spec.id}',
          );
          final file = File(spec.assetPath);
          expect(
            file.existsSync(),
            isTrue,
            reason: 'Missing bundled audio asset: ${spec.assetPath}',
          );
          expect(
            file.lengthSync(),
            greaterThan(1024),
            reason: 'Asset suspiciously small: ${spec.assetPath}',
          );
        }
        expect(allIds.length, 72);
      },
    );

    test(
      'resolves exact IDs, synonym aliases, off, custom:*, and rejects unknown',
      () {
        expect(TextSoundscapeCatalog.resolveAmbId('rain'), 'rain');
        expect(TextSoundscapeCatalog.resolveAmbId('storm'), 'rain');
        expect(TextSoundscapeCatalog.resolveAmbId('hearth'), 'fireplace');
        expect(TextSoundscapeCatalog.resolveAmbId('fire'), 'fireplace');
        expect(TextSoundscapeCatalog.resolveAmbId('siren'), 'alarm_distant');
        expect(TextSoundscapeCatalog.resolveAmbId('off'), 'off');
        expect(
          TextSoundscapeCatalog.resolveAmbId('custom:music_box'),
          'custom:music_box',
        );
        expect(TextSoundscapeCatalog.resolveAmbId('nonexistent_xyz'), isNull);

        expect(TextSoundscapeCatalog.resolveSfxId('gunshot'), 'gunshot');
        expect(TextSoundscapeCatalog.resolveSfxId('gun'), 'gunshot');
        expect(TextSoundscapeCatalog.resolveSfxId('tinnitus'), 'ringing');
        expect(TextSoundscapeCatalog.resolveSfxId('dice_roll'), 'dice');
        expect(
          TextSoundscapeCatalog.resolveSfxId('unlock_success'),
          'crit_mech',
        );
        expect(TextSoundscapeCatalog.resolveSfxId('lock_jam'), 'fumble_mech');
        expect(
          TextSoundscapeCatalog.resolveSfxId('crit_fantasy'),
          'crit_mystic',
        );
        expect(
          TextSoundscapeCatalog.resolveSfxId('fumble_fantasy'),
          'fumble_mystic',
        );
        expect(
          TextSoundscapeCatalog.resolveSfxId('custom:bell_01'),
          'custom:bell_01',
        );
        expect(TextSoundscapeCatalog.resolveSfxId('made_up_sfx'), isNull);

        expect(TextSoundscapeCatalog.compactPromptIndex, contains('rain'));
        expect(TextSoundscapeCatalog.compactPromptIndex, contains('gunshot'));
      },
    );
  });

  group('TextNarrativeStageParser (<amb/> & <sfx/> 6-tag whitelist)', () {
    test(
      'parses zero-rune audio cues, strips cleanly, and withholds streaming tails',
      () {
        const raw =
            '<amb id="rain" vol="0.65" fade="1200" filter="muffled"/>窗外下起雨。<sfx id="knock" pan="-0.7" vol="0.9"/>有人敲门。';
        expect(TextNarrativeStageParser.containsStageMarkup(raw), isTrue);
        expect(
          TextNarrativeStageParser.hasReplayableStagePerformance(raw),
          isTrue,
        );

        final doc = TextNarrativeStageParser.parse(raw);
        expect(doc.hasAudioMarkup, isTrue);
        expect(doc.totalVisibleRunes, '窗外下起雨。有人敲门。'.runes.length);

        final at0 = TextNarrativeStageParser.collectDueAudioOps(
          doc,
          revealedRunes: 0,
          consumedAudioOps: {},
        );
        expect(at0.length, 1);
        expect(at0.first, isA<TextStageAmbOp>());
        final amb = at0.first as TextStageAmbOp;
        expect(amb.id, 'rain');
        expect(amb.vol, closeTo(0.65, 0.001));
        expect(amb.fadeMs, 1200);
        expect(amb.filter, TextAudioFilter.muffled);

        final consumed = <int>{at0.first.opIndex};
        final atMid = TextNarrativeStageParser.collectDueAudioOps(
          doc,
          revealedRunes: 6,
          consumedAudioOps: consumed,
        );
        expect(atMid.length, 1);
        expect(atMid.first, isA<TextStageSfxOp>());
        final sfx = atMid.first as TextStageSfxOp;
        expect(sfx.id, 'knock');
        expect(sfx.pan, closeTo(-0.7, 0.001));

        final stripped = TextNarrativeStageParser.stripNarrativeStageMarkup(
          raw,
        );
        expect(stripped, '窗外下起雨。有人敲门。');
        expect(stripped, isNot(contains('<amb')));
        expect(stripped, isNot(contains('<sfx')));

        // Streaming partial tail withholding for <amb / <sfx
        const midAmb = '雨水顺着玻璃滑落。<amb id="thunder_di';
        final tailRes = TextNarrativeStageParser.stripUnclosedStreamingTail(
          midAmb,
        );
        expect(tailRes.withheldTail, isTrue);
        expect(tailRes.safeText, '雨水顺着玻璃滑落。');
      },
    );

    test(
      'extractFinalAmbSnapshot stacks layers, applies off, and enforces soft cap 6',
      () {
        const text =
            '<amb id="rain" vol="0.5"/>'
            '<amb id="fireplace" vol="0.6"/>'
            '<amb id="wind" vol="0.4"/>'
            '<amb id="ocean" vol="0.4"/>'
            '<amb id="clock_room" vol="0.3"/>'
            '<amb id="hum" vol="0.3"/>'
            '<amb id="ship_hum" vol="0.5"/>' // 7th -> evicts rain
            '<amb id="fireplace" off="true"/>';
        final snap = TextNarrativeStageParser.extractFinalAmbSnapshot(text);
        expect(snap.length, 5);
        expect(snap.map((e) => e.id).toList(), [
          'wind',
          'ocean',
          'clock_room',
          'hum',
          'ship_hum',
        ]);

        final cleared = TextNarrativeStageParser.extractFinalAmbSnapshot(
          '世界安静了。<amb id="off"/>',
          baseLayers: snap,
        );
        expect(cleared, isEmpty);
      },
    );
  });

  group('TextSoundscapeController (three-bus & guardrails)', () {
    test(
      'built-in takes alternate per cue, preserving overrides and aliases',
      () async {
        final temp = await Directory.systemTemp.createTemp('studio_takes_');
        final storage = TextStudioStorageService(
          rootDirProvider: () async => temp,
        );
        final backend = _RecordingSoundscapeBackend();
        final ctrl = TextSoundscapeController(
          backend: backend,
          storage: storage,
        );
        addTearDown(() async {
          ctrl.dispose();
          await storage.flush();
          await temp.delete(recursive: true);
        });
        final variants = kTextBuiltinSfxSounds.where(
          (s) => s.alternatePath != null,
        );
        expect(
          variants.map((s) => s.id),
          unorderedEquals(['knock', 'dice', 'page_turn', 'footsteps']),
        );
        for (final spec in variants) {
          final other = spec.alternatePath!;
          expect(File(other).lengthSync(), greaterThan(1024));
          expect(
            File(other).readAsBytesSync(),
            isNot(equals(File(spec.assetPath).readAsBytesSync())),
          );
          await ctrl.playSfx(spec.aliases.first);
          expect(backend.sfxCalls.last.path, spec.assetPath);
        }
        for (final spec in variants) {
          await ctrl.playSfx(spec.id);
          expect(backend.sfxCalls.last.path, spec.alternatePath);
          await ctrl.playSfx(spec.id);
          expect(backend.sfxCalls.last.path, spec.assetPath);
        }
        ctrl.syncGlobalSoundLibrary(
          TextGeneralAssetPool(
            builtinSoundOverrides: {
              'knock': TextBaseSoundOverride(
                id: 'knock',
                customFileName: TextWorldAssetRef.generalRef('mine.ogg'),
              ),
              'dice': const TextBaseSoundOverride(id: 'dice', hidden: true),
            },
          ),
        );
        final before = backend.sfxCalls.length;
        await ctrl.playSfx('dice');
        await ctrl.playSfx('knock');
        await ctrl.playSfx('door_knock');
        expect(backend.sfxCalls.length, before + 2);
        for (final call in backend.sfxCalls.skip(before)) {
          expect(call.isFilePath, isTrue);
          expect(call.path, endsWith('mine.ogg'));
        }
        ctrl.syncGlobalSoundLibrary(TextGeneralAssetPool.empty);
        await ctrl.playSfx('knock');
        expect(backend.sfxCalls.last.path, endsWith('sfx_knock_b.ogg'));
      },
    );

    test(
      'no residual playback when target story refers to missing BGM',
      () async {
        final temp = await Directory.systemTemp.createTemp('studio_music_');
        final storage = TextStudioStorageService(
          rootDirProvider: () async => temp,
        );
        final backend = _RecordingSoundscapeBackend();
        final sc = TextSoundscapeController(backend: backend, storage: storage);
        addTearDown(() async {
          sc.dispose();
          await storage.flush();
          await temp.delete(recursive: true);
        });
        await sc.syncStoryContext(
          storyId: 'A',
          customEntries: [
            TextCustomAudioEntry(
              id: 'trackA',
              name: 'A',
              fileName: 'a.ogg',
              kindHint: 'bgm',
              createdAt: DateTime.now(),
            ),
          ],
          restoreBgm: const TextSoundBgmState(id: 'trackA'),
        );
        expect(sc.state.activeBgm?.id, 'trackA');
        await sc.syncStoryContext(
          storyId: 'B',
          customEntries: const [],
          restoreBgm: const TextSoundBgmState(id: 'trackB'),
        );
        expect(backend.stopBgmCalls, 1);
        expect(sc.state.activeBgm, isNull);
      },
    );

    test(
      'enforces soft cap 6, per-turn 5 SFX cap, voice ducking, and suspend',
      () async {
        final backend = _RecordingSoundscapeBackend();
        final ctrl = TextSoundscapeController(backend: backend);
        addTearDown(ctrl.dispose);

        for (final id in [
          'rain',
          'fireplace',
          'wind',
          'ocean',
          'clock_room',
          'hum',
          'ship_hum',
        ]) {
          await ctrl.setAmbLayer(id, vol: 0.5);
        }
        expect(ctrl.state.activeLayers.length, 6);
        expect(ctrl.state.activeLayers.first.id, 'fireplace');
        expect(backend.ambStopCalls.any((c) => c.id == 'rain'), isTrue);

        // TTS pre-reserved voice ducking hook
        ctrl.setVoiceDucking(true);
        expect(ctrl.state.voiceDucking, isTrue);
        expect(backend.duckingCalls, [true]);
        ctrl.setVoiceDucking(false);
        expect(ctrl.state.voiceDucking, isFalse);

        // Suspend suppresses SFX
        ctrl.setSuspended(true);
        await ctrl.playSfx('knock');
        expect(backend.sfxCalls, isEmpty);
        ctrl.setSuspended(false);

        // Manual preview bypasses auto-stream guardrails
        await ctrl.playSfx('knock', fromAutoStream: false);
        await ctrl.playSfx('gunshot', fromAutoStream: false);
        expect(backend.sfxCalls.length, 2);

        // Auto-stream debounce suppresses immediate second SFX within 300ms
        ctrl.beginTurnAudioGuard('turn_1');
        await ctrl.playSfx('footstep', fromAutoStream: true, turnKey: 'turn_1');
        await ctrl.playSfx(
          'door_creak',
          fromAutoStream: true,
          turnKey: 'turn_1',
        );
        expect(backend.sfxCalls.length, 3); // second debounced
      },
    );
  });

  group(
    'TextStoryGmTools & TextStudioController three-way soundscape integration',
    () {
      late Directory tempDir;
      late TextStudioStorageService storage;
      late _RecordingSoundscapeBackend backend;
      late TextSoundscapeController soundscape;
      late TextStudioController controller;
      late DateTime fakeNow;

      setUp(() async {
        tempDir = await Directory.systemTemp.createTemp('soundscape_test_');
        storage = TextStudioStorageService(
          rootDirProvider: () async => tempDir,
        );
        backend = _RecordingSoundscapeBackend();
        soundscape = TextSoundscapeController(
          backend: backend,
          storage: storage,
        );
        fakeNow = DateTime(2026, 12, 10, 20, 30, 0);
        controller = TextStudioController(
          storage: storage,
          api: NaiTextGenerationApiService(
            dio: Dio(),
            readNaiAccessToken: () async => null,
          ),
          readExternalApiKey: (_) async => 'sk-test',
          readAvailableModels: () => const [
            TextModelOption(
              modelId: 'gemini-pro',
              displayName: 'Gemini Pro',
              badge: 'Pi',
              subtitle: '1M',
              isOfficialNai: false,
              providerId: 'custom',
              contextLimit: 1000000,
            ),
          ],
          piBridge: _FakeAudioPiBridge(),
          soundscape: soundscape,
          now: () => fakeNow,
        );
        await controller.ensureLoaded();
      });

      tearDown(() async {
        controller.dispose();
        soundscape.dispose();
        await storage.flush();
        await tempDir.delete(recursive: true);
        expect(storage.saveStatus.value.failed, isEmpty);
      });

      test(
        'story_stage amb_layers/clear_amb & schedule_event sfx round-trip + countdown ticks',
        () async {
          final story = controller.createStory(
            mode: TextStoryMode.adventure,
            title: '深海前哨',
            opening: '舱室一片静默。',
            engine: TextStoryEngine.thirdParty,
          );
          final tools = TextStoryGmTools(
            storyId: story.id,
            readStory: (id) =>
                controller.state.stories.where((s) => s.id == id).firstOrNull,
            readLorebooks: () => controller.state.lorebooks,
            upsertBoardCard: (_, _, {position, afterId}) {},
            removeBoardCard: (_, _) => false,
            addLorebook:
                ({
                  required name,
                  required keys,
                  required content,
                  storyId,
                  enabled = true,
                }) => throw UnimplementedError(),
            updateLorebook: (_) {},
            deleteLorebook: (_) {},
            upsertScheduledEvent: controller.upsertScheduledEvent,
            cancelScheduledEvent: controller.cancelScheduledEvent,
            updateStage: controller.updateStoryStage,
          );

          final cancel = NaiAgentCancellation();
          final stageRes = await tools.execute('story_stage', {
            'bg_fx': 'rain',
            'amb_layers': [
              {'id': 'rain', 'vol': 0.55, 'filter': 'muffled'},
              {'id': 'hearth', 'vol': 0.35}, // alias -> fireplace
            ],
          }, cancel);
          final stageJson =
              jsonDecode(
                    ((stageRes['content'] as List).first as Map)['text']
                        as String,
                  )
                  as Map<String, dynamic>;
          expect(stageJson['ok'], isTrue);
          expect(stageJson['amb_layers_count'], 2);
          expect(
            controller.state.activeStory!.stageState.ambLayers
                .map((e) => e.id)
                .toList(),
            ['rain', 'fireplace'],
          );

          // Preserves ambLayers when only bg_fx changes
          await tools.execute('story_stage', {'bg_fx': 'mist'}, cancel);
          expect(
            controller.state.activeStory!.stageState.ambLayers
                .map((e) => e.id)
                .toList(),
            ['rain', 'fireplace'],
          );

          // schedule_event with sfx + countdown final 5s tick + fire sfx
          final evRes = await tools.execute('schedule_event', {
            'action': 'set',
            'id': 'breach',
            'kind': 'deadline',
            'delay_seconds': 10,
            'label': '气闸即将失压',
            'sfx': 'airlock_hiss',
            'sfx_filter': 'radio',
            'sfx_pan': 0.5,
            'prompt': 'Hull breaches!',
          }, cancel);
          final evJson =
              jsonDecode(
                    ((evRes['content'] as List).first as Map)['text'] as String,
                  )
                  as Map<String, dynamic>;
          expect((evJson['event'] as Map)['sfx'], 'airlock_hiss');
          expect((evJson['event'] as Map)['sfx_filter'], 'radio');

          controller.setProactiveForegroundActive(true);
          backend.sfxCalls.clear();
          // Advance 5.5s -> remaining 4.5s (crosses into 5s zone: ceil 10 -> 5!)
          await controller.tickProactiveForTest(5.5);
          expect(
            backend.sfxCalls.any((c) => c.path.endsWith('sfx_tick.ogg')),
            isTrue,
          );
          // Advance remaining 5.0s -> deadline fires -> airlock_hiss plays with radio filter
          await controller.tickProactiveForTest(5.0);
          expect(
            backend.sfxCalls.any(
              (c) =>
                  c.path.endsWith('sfx_airlock_hiss.ogg') &&
                  c.filter == TextAudioFilter.radio &&
                  (c.pan - 0.5).abs() < 0.01,
            ),
            isTrue,
          );

          // clear_amb clears all ambient layers
          await tools.execute('story_stage', {'clear_amb': true}, cancel);
          expect(controller.state.activeStory!.stageState.ambLayers, isEmpty);
        },
      );

      test(
        'custom audio import copies into story dir, injects into turn payload, and deletes cleanly',
        () async {
          final story = controller.createStory(
            mode: TextStoryMode.adventure,
            title: '雾楼',
            opening: '八音盒放在桌面。',
            engine: TextStoryEngine.thirdParty,
          );
          final srcFile = File('${tempDir.path}/music_box_raw.ogg');
          await srcFile.writeAsBytes(List<int>.filled(2048, 0x4F));

          final entry = await controller.importStoryCustomAudio(
            sourcePath: srcFile.path,
            name: '旧八音盒',
            note: '关键回忆旋律',
          );
          expect(entry, isNotNull);
          expect(entry!.customRef, startsWith('custom:'));

          final audioDir = await storage.resolveStoryAudioDir(story.id);
          final copiedFile = File('${audioDir.path}/${entry.fileName}');
          expect(copiedFile.existsSync(), isTrue);

          controller.updateStoryCustomAudioNote(entry.id, '结局触发旋律');
          final updatedStory = controller.state.activeStory!;
          final payload = TextStoryPiBridge.buildTurnUserPayload(
            story: updatedStory,
            availableLorebooks: const [],
            userInputText: '拧动发条',
            isOpeningSeed: false,
          );
          expect(payload, contains('[Story Custom Audio Assets'));
          expect(payload, contains(entry.customRef));
          expect(payload, contains('结局触发旋律'));

          await controller.deleteStoryCustomAudio(entry.id);
          expect(controller.state.activeStory!.customAudioEntries, isEmpty);
          expect(copiedFile.existsSync(), isFalse);
        },
      );
    },
  );
}
