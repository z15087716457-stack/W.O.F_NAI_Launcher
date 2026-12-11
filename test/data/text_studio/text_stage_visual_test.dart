import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';

void main() {
  const ahiu = TextStageEntity(
    id: 'ahiu',
    name: '阿柊',
    kind: TextStageEntityKind.person,
    layered: true,
    defaultSlot: TextStageSlot.lb,
    defaultPoseId: 'default',
    defaultExprId: 'calm',
    poses: [
      TextStagePoseLayer(
        id: 'default',
        label: '常服',
        bodyFileName: 'ahiu_body_default.png',
      ),
      TextStagePoseLayer(
        id: 'action',
        label: '扶耳麦',
        bodyFileName: 'ahiu_body_action.png',
        headOverrides: {'shock': 'ahiu_head_action_shock.png'},
      ),
    ],
    variants: [
      TextStageSpriteVariant(
        id: 'calm',
        label: '平静',
        fileName: 'ahiu_head_calm.png',
      ),
      TextStageSpriteVariant(
        id: 'smirk',
        label: '轻笑',
        fileName: 'ahiu_head_smirk.png',
      ),
      TextStageSpriteVariant(
        id: 'shock',
        label: '惊愕',
        fileName: 'ahiu_head_shock.png',
      ),
    ],
  );

  const chenyan = TextStageEntity(
    id: 'chenyan',
    name: '陈砚',
    kind: TextStageEntityKind.person,
    defaultSlot: TextStageSlot.rb,
    defaultFlip: true,
    defaultExprId: 'calm',
    variants: [
      TextStageSpriteVariant(id: 'calm', fileName: 'chenyan_calm.png'),
      TextStageSpriteVariant(id: 'tense', fileName: 'chenyan_tense.png'),
    ],
  );

  const linye = TextStageEntity(
    id: 'linye',
    name: '林夜',
    kind: TextStageEntityKind.person,
    defaultSlot: TextStageSlot.rb,
    defaultExprId: 'calm',
    variants: [
      TextStageSpriteVariant(id: 'calm', fileName: 'linye_calm.png'),
      TextStageSpriteVariant(id: 'tense', fileName: 'linye_tense.png'),
    ],
  );

  const radio = TextStageEntity(
    id: 'radio',
    name: '旧无线电',
    kind: TextStageEntityKind.prop,
    defaultSlot: TextStageSlot.lm,
    defaultExprId: 'active',
    variants: [
      TextStageSpriteVariant(id: 'active', fileName: 'radio_active.png'),
      TextStageSpriteVariant(id: 'overload', fileName: 'radio_overload.png'),
    ],
  );

  const titan = TextStageEntity(
    id: 'titan',
    name: '机甲巨影',
    kind: TextStageEntityKind.giant,
    defaultSlot: TextStageSlot.center,
    defaultScale: 1.5,
    variants: [
      TextStageSpriteVariant(id: 'awaken', fileName: 'titan_awaken.png'),
    ],
  );

  const entities = [ahiu, chenyan, linye, radio, titan];
  const backdrops = [
    TextStageBackdropAsset(
      id: 'bg_elevator',
      name: '96号电梯轿厢',
      note: '冷绿窄空间',
      fileName: 'bg_elevator.jpg',
    ),
    TextStageBackdropAsset(
      id: 'bg_corridor_13f',
      name: '13F走廊',
      note: '应急红灯',
      fileName: 'bg_corridor_13f.jpg',
    ),
  ];

  group('TextNarrativeStageParser visual stage markup', () {
    test('parses <bg/>, <cue/>, <expr/> and <say> visual attributes cleanly', () {
      const raw =
          '<bg id="bg_elevator" transition="black" blur="true"/>'
          '门合上了。'
          '<say name="阿柊" pose="action" expr="calm" kine="lean_in" flip="true">'
          '前半句。<expr id="shock" fx="recoil"/>后半句！</say>'
          '<cue id="radio" state="overload" slot="lm" glow="crimson"/>';

      final doc = TextNarrativeStageParser.parse(raw, streaming: false);
      expect(doc.hasStageMarkup, isTrue);
      expect(doc.hasVisualMarkup, isTrue);

      final visualOps = [
        for (final b in doc.blocks)
          ...b.ops.whereType<TextStageVisualOp>(),
      ];
      expect(visualOps.length, 4);

      final bg = visualOps[0] as TextStageBgOp;
      expect(bg.id, 'bg_elevator');
      expect(bg.transition, TextStageBgTransition.black);
      expect(bg.blur, isTrue);

      final sayCue = visualOps[1] as TextStageCueOp;
      expect(sayCue.id, '阿柊');
      expect(sayCue.pose, 'action');
      expect(sayCue.expr, 'calm');
      expect(sayCue.kine, TextStageBodyKine.leanIn);
      expect(sayCue.flip, isTrue);
      expect(sayCue.fromSay, isTrue);
      expect(sayCue.hasGlowAttr, isFalse);

      final midExpr = visualOps[2] as TextStageCueOp;
      expect(midExpr.id, '阿柊');
      expect(midExpr.expr, 'shock');
      expect(midExpr.fx, TextStageSpriteFx.recoil);

      final propCue = visualOps[3] as TextStageCueOp;
      expect(propCue.id, 'radio');
      expect(propCue.expr, 'overload');
      expect(propCue.slot, TextStageSlot.lm);
      expect(propCue.hasGlowAttr, isTrue);
      expect(propCue.glow, 'crimson');

      // stripNarrativeStageMarkup strips all visual tags cleanly
      final stripped = TextNarrativeStageParser.stripNarrativeStageMarkup(raw);
      expect(stripped, contains('门合上了。'));
      expect(stripped, contains('前半句。后半句！'));
      expect(stripped, isNot(contains('<bg')));
      expect(stripped, isNot(contains('<cue')));
      expect(stripped, isNot(contains('<expr')));
    });

    test('streaming mode withholds partial <bg>, <cue>, <expr> tails', () {
      for (final partial in [
        '走廊尽头<bg id="bg_cor',
        '门缝微动<cue id="ahiu" slo',
        '<say name="阿柊">等等<expr id="sho',
      ]) {
        final res = TextNarrativeStageParser.stripUnclosedStreamingTail(partial);
        expect(res.withheldTail, isTrue, reason: 'should withhold: $partial');
        expect(res.safeText, isNot(contains('<bg')));
        expect(res.safeText, isNot(contains('<cue')));
        expect(res.safeText, isNot(contains('<expr')));
      }
    });

    test('extractVisualSnapshotAtOp deterministically restores earlier state without future leakage', () {
      const turn =
          '<bg id="bg_elevator"/>'
          '<say name="阿柊" expr="calm">刚进电梯。</say>'
          '<cue id="radio" state="active" slot="rb" solo="true" glow="amber"/>'
          '无线电突然响了。'
          '<bg id="bg_corridor_13f" transition="black"/>'
          '<cue id="chenyan" slot="rb" expr="calm"/>'
          '<cue id="linye" slot="rb" expr="tense"/>'
          '<cue id="radio" slot="lm" state="overload" glow="crimson"/>'
          '<say name="林夜" expr="tense">不要回头。</say>';

      // Final snapshot has corridor bg, chenyan + linye in rb (linye foreground), radio moved to lm
      final finalSnap = TextNarrativeStageParser.extractFinalVisualSnapshot(
        turn,
        entities: entities,
        backdrops: backdrops,
      );
      expect(finalSnap.bgId, 'bg_corridor_13f');
      expect(finalSnap.placements.map((p) => p.entityId).toSet(), {
        'chenyan',
        'linye',
        'radio',
      });
      final rbSorted = finalSnap.placements
          .where((p) => p.slot == TextStageSlot.rb)
          .toList()
        ..sort((a, b) => a.orderSeq.compareTo(b.orderSeq));
      expect(rbSorted.length, 2);
      expect(rbSorted.first.entityId, 'chenyan'); // rear
      expect(rbSorted.last.entityId, 'linye'); // foreground speaker
      expect(rbSorted.last.speaking, isTrue);

      // Clicking opIndex 1 (<say name="阿柊" expr="calm">) restores elevator bg + ONLY ahiu!
      final rewindAhiu = TextNarrativeStageParser.extractVisualSnapshotAtOp(
        turn,
        targetOpIndex: 1,
        entities: entities,
        backdrops: backdrops,
      );
      expect(rewindAhiu.bgId, 'bg_elevator');
      expect(rewindAhiu.placements.length, 1);
      expect(rewindAhiu.placements.first.entityId, 'ahiu');
      expect(rewindAhiu.placements.first.exprId, 'calm');
      expect(rewindAhiu.placements.first.hasGlow, isFalse); // default NO glow!

      // Clicking opIndex 2 (radio solo) shows ONLY radio in rb with opt-in amber glow!
      final rewindRadioSolo = TextNarrativeStageParser.extractVisualSnapshotAtOp(
        turn,
        targetOpIndex: 2,
        entities: entities,
        backdrops: backdrops,
      );
      expect(rewindRadioSolo.bgId, 'bg_elevator');
      expect(rewindRadioSolo.placements.length, 1);
      expect(rewindRadioSolo.placements.first.entityId, 'radio');
      expect(rewindRadioSolo.placements.first.slot, TextStageSlot.rb);
      expect(rewindRadioSolo.placements.first.glow, 'amber');
    });

    test('lb/rb rear character speaking swaps to foreground; upper/mid enforces 1-slot-1-entity', () {
      var snap = TextStageVisualSnapshot.empty;
      snap = TextStageVisualReducer.applyEntityCue(
        snap,
        rawId: 'chenyan',
        slot: TextStageSlot.rb,
        entities: entities,
      );
      snap = TextStageVisualReducer.applyEntityCue(
        snap,
        rawId: 'linye',
        slot: TextStageSlot.rb,
        fromSay: true,
        entities: entities,
      );
      // Now chenyan is rear, linye is foreground
      var rb = snap.placements.where((p) => p.slot == TextStageSlot.rb).toList()
        ..sort((a, b) => a.orderSeq.compareTo(b.orderSeq));
      expect(rb.map((p) => p.entityId).toList(), ['chenyan', 'linye']);

      // Chenyan speaks -> smoothly swaps ahead of linye while keeping defaultFlip=true
      snap = TextStageVisualReducer.applyEntityCue(
        snap,
        rawId: 'chenyan',
        expr: 'tense',
        fromSay: true,
        entities: entities,
      );
      rb = snap.placements.where((p) => p.slot == TextStageSlot.rb).toList()
        ..sort((a, b) => a.orderSeq.compareTo(b.orderSeq));
      expect(rb.map((p) => p.entityId).toList(), ['linye', 'chenyan']);
      expect(rb.last.flip, isTrue);
      expect(rb.last.speaking, isTrue);

      // Upper/mid slot strict 1-slot-1-entity
      snap = TextStageVisualReducer.applyEntityCue(
        snap,
        rawId: 'radio',
        slot: TextStageSlot.lm,
        entities: entities,
      );
      snap = TextStageVisualReducer.applyEntityCue(
        snap,
        rawId: 'ahiu',
        slot: TextStageSlot.lm,
        entities: entities,
      );
      final lm = snap.placements.where((p) => p.slot == TextStageSlot.lm).toList();
      expect(lm.length, 1);
      expect(lm.first.entityId, 'ahiu');

      // Layered pose head override resolution
      final defaultFiles = ahiu.resolveRenderFiles(poseId: 'default', exprId: 'shock');
      expect(defaultFiles.bodyFile, 'ahiu_body_default.png');
      expect(defaultFiles.headFile, 'ahiu_head_shock.png');
      final actionFiles = ahiu.resolveRenderFiles(poseId: 'action', exprId: 'shock');
      expect(actionFiles.bodyFile, 'ahiu_body_action.png');
      expect(actionFiles.headFile, 'ahiu_head_action_shock.png');
    });

    test('defaultSlot defaults to null (unconstrained) and auto-assigns unoccupied slots on cue', () {
      const freeA = TextStageEntity(
        id: 'free_a',
        name: '自由角色A',
        variants: [TextStageSpriteVariant(id: 'neutral', fileName: 'a.png')],
      );
      const freeB = TextStageEntity(
        id: 'free_b',
        name: '自由角色B',
        variants: [TextStageSpriteVariant(id: 'neutral', fileName: 'b.png')],
      );
      expect(freeA.defaultSlot, isNull);
      expect(freeA.toCompactPromptLine(), isNot(contains('slot=')));
      expect(freeA.toJson().containsKey('defaultSlot'), isFalse);
      expect(TextStageEntity.tryFromJson(freeA.toJson())?.defaultSlot, isNull);

      final pinned = freeA.copyWith(defaultSlot: TextStageSlot.rt);
      expect(pinned.defaultSlot, TextStageSlot.rt);
      expect(pinned.toCompactPromptLine(), contains('slot=rt'));
      expect(
        TextStageEntity.tryFromJson(pinned.toJson())?.defaultSlot,
        TextStageSlot.rt,
      );
      expect(pinned.copyWith(clearDefaultSlot: true).defaultSlot, isNull);

      // When both cue and defaultSlot omit slot, first person gets lb and second gets unoccupied rb
      var snap = TextStageVisualSnapshot.empty;
      snap = TextStageVisualReducer.applyEntityCue(
        snap,
        rawId: 'free_a',
        entities: const [freeA, freeB],
      );
      snap = TextStageVisualReducer.applyEntityCue(
        snap,
        rawId: 'free_b',
        entities: const [freeA, freeB],
      );
      expect(
        snap.placements.firstWhere((p) => p.entityId == 'free_a').slot,
        TextStageSlot.lb,
      );
      expect(
        snap.placements.firstWhere((p) => p.entityId == 'free_b').slot,
        TextStageSlot.rb,
      );
    });
  });

  group('Visual stage models JSON & Storage lifecycle', () {
    test('TextStory, TextStoryBlock, TextReadingPrefs round-trip visual stage fields', () {
      final now = DateTime.utc(2026, 12, 10);
      const snap = TextStageVisualSnapshot(
        bgId: 'bg_elevator',
        bgBlur: true,
        bgTransition: TextStageBgTransition.black,
        placements: [
          TextStageEntityPlacement(
            entityId: 'ahiu',
            poseId: 'action',
            exprId: 'smirk',
            slot: TextStageSlot.lb,
            flip: true,
            kine: TextStageBodyKine.leanIn,
            speaking: true,
            orderSeq: 3,
            fx: TextStageSpriteFx.recoil,
            fxSeq: 9,
          ),
        ],
      );
      final story = TextStory(
        id: 'story_vis_1',
        mode: TextStoryMode.adventure,
        title: '视觉测试',
        stageEntities: entities,
        stageBackdrops: backdrops,
        stageState: const TextStoryStageState(visualStage: snap),
        blocks: [
          TextStoryBlock(
            id: 'b1',
            source: TextBlockSource.ai,
            branches: const ['测试'],
            stageVisualSnapshotAfter: snap,
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final parsed = TextStory.fromJson(story.toJson());
      expect(parsed.stageEntities.length, entities.length);
      expect(parsed.stageEntities.first.layered, isTrue);
      expect(parsed.stageEntities.first.poses.last.headOverrides['shock'],
          'ahiu_head_action_shock.png');
      expect(parsed.stageBackdrops.length, 2);
      expect(parsed.stageState.bgImageId, 'bg_elevator');
      expect(parsed.stageState.bgBlur, isTrue);
      // Transient fx is intentionally stripped on JSON persistence
      final persistedBlockSnap = parsed.blocks.first.stageVisualSnapshotAfter!;
      expect(persistedBlockSnap.placements.first.flip, isTrue);
      expect(persistedBlockSnap.placements.first.fx, TextStageSpriteFx.none);
      expect(persistedBlockSnap.placements.first.fxSeq, 0);

      const prefs = TextReadingPrefs(
        visualStageMode: TextStageVisualDisplayMode.singleCorner,
        visualBgDim: 0.72,
        visualLivingMotion: false,
      );
      final parsedPrefs = TextReadingPrefs.fromJson(prefs.toJson());
      expect(parsedPrefs.visualStageMode, TextStageVisualDisplayMode.singleCorner);
      expect(parsedPrefs.visualBgDim, closeTo(0.72, 0.001));
      expect(parsedPrefs.visualLivingMotion, isFalse);
    });

    test('Storage auto-trims single PNG, preserves layered canvas, forks, bundles & deletes cleanly', () async {
      final tmp = await Directory.systemTemp.createTemp('wof_stage_test_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final storage = TextStudioStorageService(rootDirProvider: () async => tmp);

      // Build a 100x100 RGBA PNG with opaque 20x30 rect inside (40..59, 30..59)
      final canvas = img.Image(width: 100, height: 100, numChannels: 4);
      for (var y = 30; y < 60; y++) {
        for (var x = 40; x < 60; x++) {
          canvas.setPixelRgba(x, y, 220, 80, 90, 255);
        }
      }
      final srcPng = File('${tmp.path}/src_sprite.png');
      await srcPng.writeAsBytes(img.encodePng(canvas));

      // Non-layered single sprite -> auto-trimmed (20+4 x 30+4 = 24x34)
      final trimmedName = await storage.importStoryStageImage(
        'story_a',
        srcPng.path,
        slugId: 'single_calm',
        trimTransparent: true,
        maxEdgePx: 2048,
      );
      final assetsDir = await storage.resolveStoryStageAssetsDir('story_a');
      final trimmedImg = img.decodePng(
        await File('${assetsDir.path}/$trimmedName').readAsBytes(),
      )!;
      expect(trimmedImg.width, 24);
      expect(trimmedImg.height, 34);

      // Layered sprite -> canvas preserved 100x100 for 1:1 alignment!
      final layeredName = await storage.importStoryStageImage(
        'story_a',
        srcPng.path,
        slugId: 'layered_head',
        trimTransparent: false,
        maxEdgePx: 2048,
      );
      final layeredImg = img.decodePng(
        await File('${assetsDir.path}/$layeredName').readAsBytes(),
      )!;
      expect(layeredImg.width, 100);
      expect(layeredImg.height, 100);

      // Fork copies stage_assets cleanly
      await storage.cloneStoryMediaForFork(
        sourceStoryId: 'story_a',
        targetStoryId: 'story_b',
      );
      final bDir = await storage.resolveStoryStageAssetsDir('story_b');
      expect(await File('${bDir.path}/$trimmedName').exists(), isTrue);
      expect(await File('${bDir.path}/$layeredName').exists(), isTrue);

      // Bundle export & restore embeds stage assets
      final now = DateTime.utc(2026, 12, 10);
      final story = TextStory(
        id: 'story_a',
        mode: TextStoryMode.adventure,
        title: '导出测试',
        stageEntities: [
          TextStageEntity(
            id: 'e1',
            name: '测试',
            variants: [
              TextStageSpriteVariant(id: 'calm', fileName: trimmedName),
            ],
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      final bundleJson = await storage.exportStoryBundleJson(story);
      final decoded = jsonDecode(bundleJson) as Map<String, dynamic>;
      expect(decoded['embeddedStageAssets'], isA<Map>());
      final restoredCount = await storage.restoreEmbeddedStageAssets(
        'story_c',
        decoded,
      );
      expect(restoredCount, 1);
      final cDir = await storage.resolveStoryStageAssetsDir('story_c');
      expect(await File('${cDir.path}/$trimmedName').exists(), isTrue);

      // Delete story directory cleans assets on disk
      await storage.deleteStoryLocalDir('story_a');
      expect(await assetsDir.exists(), isFalse);
    });
  });

  group('GM story_stage backdrop tool & zero-asset zero-token context', () {
    test('story_stage switches and clears bg_image without adding a new tool', () async {
      final now = DateTime.utc(2026, 12, 10);
      var story = TextStory(
        id: 's1',
        mode: TextStoryMode.adventure,
        title: '舞台测试',
        engine: TextStoryEngine.thirdParty,
        stageBackdrops: backdrops,
        stageEntities: entities,
        createdAt: now,
        updatedAt: now,
      );

      final host = TextStoryGmTools(
        storyId: story.id,
        readStory: (_) => story,
        readLorebooks: () => const [],
        upsertBoardCard: (_, _, {position, afterId}) {},
        removeBoardCard: (_, _) => false,
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => throw UnimplementedError(),
        updateLorebook: (_) {},
        deleteLorebook: (_) {},
        updateStage: (
          id, {
          subtitle,
          stageState,
          pulseFx,
          pulseTone,
          choices,
          ambLayers,
          clearAmb = false,
          bgm,
          clearBgm = false,
        }) {
          if (stageState != null) {
            story = story.copyWith(stageState: stageState);
          }
          return story.stageState;
        },
      );

      final cancel = NaiAgentCancellation();
      final res1 = await host.execute(
        'story_stage',
        {
          'bg_image': 'bg_corridor_13f',
          'bg_transition': 'black',
          'bg_blur': true,
        },
        cancel,
      );
      expect(res1['isError'], isNot(true));
      expect(story.stageState.bgImageId, 'bg_corridor_13f');
      expect(story.stageState.bgTransition, TextStageBgTransition.black);
      expect(story.stageState.bgBlur, isTrue);

      await host.execute('story_stage', {'clear_bg_image': true}, cancel);
      expect(story.stageState.bgImageId, isEmpty);
      expect(story.stageState.bgBlur, isFalse);
    });

    test('zero-asset story injects 0 visual tokens; configured story injects compact manifest', () {
      final now = DateTime.utc(2026, 12, 10);
      final emptyStory = TextStory(
        id: 's_empty',
        mode: TextStoryMode.adventure,
        title: '纯文本',
        engine: TextStoryEngine.thirdParty,
        createdAt: now,
        updatedAt: now,
      );
      final promptEmpty = TextStoryPiBridge.buildTurnUserPayload(
        story: emptyStory,
        availableLorebooks: const [],
        userInputText: '推开门。',
        isOpeningSeed: false,
      );
      expect(promptEmpty, isNot(contains('Story Visual Stage Assets')));

      final configuredStory = emptyStory.copyWith(
        stageEntities: const [ahiu],
        stageBackdrops: [backdrops.first],
      );
      final promptConfigured = TextStoryPiBridge.buildTurnUserPayload(
        story: configuredStory,
        availableLorebooks: const [],
        userInputText: '推开门。',
        isOpeningSeed: false,
      );
      expect(promptConfigured, contains('Story Visual Stage Assets'));
      expect(promptConfigured, contains('bg_elevator'));
      expect(promptConfigured, contains('ahiu「阿柊」'));
      expect(promptConfigured, contains('WITHOUT glow by default'));
      expect(promptConfigured, contains('style="none|silhouette|comms|glitch|memory|backlight"'));
      expect(promptConfigured, contains('flash_in|dissolve'));
    });

    test('Sprite visual styles, new FX, dissolve-leave, and envTint parse & persist deterministically', () {
      // 1. Style aliases + reveal reset
      expect(TextStageSpriteStyle.tryParse('silhouette'), TextStageSpriteStyle.silhouette);
      expect(TextStageSpriteStyle.tryParse('shadow'), TextStageSpriteStyle.silhouette);
      expect(TextStageSpriteStyle.tryParse('comms'), TextStageSpriteStyle.comms);
      expect(TextStageSpriteStyle.tryParse('hologram'), TextStageSpriteStyle.comms);
      expect(TextStageSpriteStyle.tryParse('glitch'), TextStageSpriteStyle.glitch);
      expect(TextStageSpriteStyle.tryParse('memory'), TextStageSpriteStyle.memory);
      expect(TextStageSpriteStyle.tryParse('ghost'), TextStageSpriteStyle.memory);
      expect(TextStageSpriteStyle.tryParse('backlight'), TextStageSpriteStyle.backlight);
      expect(TextStageSpriteStyle.tryParse('rim_light'), TextStageSpriteStyle.backlight);
      expect(TextStageSpriteStyle.tryParse('reveal'), TextStageSpriteStyle.none);

      // 2. New FX + enter alias
      expect(TextStageSpriteFx.tryParse('hit'), TextStageSpriteFx.hit);
      expect(TextStageSpriteFx.tryParse('startle'), TextStageSpriteFx.startle);
      expect(TextStageSpriteFx.tryParse('flash_in'), TextStageSpriteFx.flashIn);
      expect(TextStageSpriteFx.tryParse('dissolve'), TextStageSpriteFx.dissolve);

      // 3. Inline cue parsing with style, body alias, enter alias, mid-line reveal, and dissolve leave
      const script =
          '<cue id="ahiu" body="action" expr="calm" slot="rb" style="silhouette" enter="flash_in"/>'
          '<say name="阿柊" style="comms" fx="hit">滋滋……<expr id="shock" style="reveal" fx="startle"/>听见了吗？</say>'
          '<cue id="ahiu" fx="dissolve" leave="true"/>';

      final doc = TextNarrativeStageParser.parse(script);
      final cues = doc.blocks
          .expand((b) => b.ops)
          .whereType<TextStageCueOp>()
          .toList();
      expect(cues.length, 4);
      expect(cues[0].pose, 'action');
      expect(cues[0].style, TextStageSpriteStyle.silhouette);
      expect(cues[0].fx, TextStageSpriteFx.flashIn);
      expect(cues[1].style, TextStageSpriteStyle.comms);
      expect(cues[1].fx, TextStageSpriteFx.hit);
      expect(cues[2].style, TextStageSpriteStyle.none);
      expect(cues[2].fx, TextStageSpriteFx.startle);
      expect(cues[3].isLeave, isTrue);
      expect(cues[3].fx, TextStageSpriteFx.dissolve);

      // Step-by-step reduction preserves style in JSON/context summary and tracks dissolve-leave transiently
      var snap = TextStageVisualSnapshot.empty;
      snap = TextNarrativeStageParser.applyVisualOp(
        snap,
        cues[0],
        entities: entities,
        backdrops: backdrops,
        fxSeq: 1,
      );
      expect(snap.placements.single.style, TextStageSpriteStyle.silhouette);
      expect(snap.toCompactContextSummary(), contains('style:silhouette'));
      final roundTrip = TextStageVisualSnapshot.fromJson(snap.toJson());
      expect(roundTrip.placements.single.style, TextStageSpriteStyle.silhouette);

      // Dissolve-leave removes placement cleanly and sets transient lastDissolveEntityId
      snap = TextNarrativeStageParser.applyVisualOp(
        snap,
        cues[3],
        entities: entities,
        backdrops: backdrops,
        fxSeq: 4,
      );
      expect(snap.placements, isEmpty);
      expect(snap.lastDissolveEntityId, 'ahiu');
      expect(snap.lastDissolveSeq, 4);
      final persisted = snap.withoutTransientFx();
      expect(persisted.lastDissolveEntityId, isEmpty);
      expect(persisted.lastDissolveSeq, 0);

      // TextReadingPrefs.visualEnvTint default & persistence
      const defaultPrefs = TextReadingPrefs();
      expect(defaultPrefs.visualEnvTint, closeTo(0.12, 0.001));
      expect(defaultPrefs.toJson().containsKey('visualEnvTint'), isFalse);
      final customPrefs = defaultPrefs.copyWith(visualEnvTint: 0.22);
      expect(
        TextReadingPrefs.fromJson(customPrefs.toJson()).visualEnvTint,
        closeTo(0.22, 0.001),
      );
      final offPrefs = defaultPrefs.copyWith(visualEnvTint: 0.0);
      expect(
        TextReadingPrefs.fromJson(offPrefs.toJson()).visualEnvTint,
        0.0,
      );
    });
  });
}
