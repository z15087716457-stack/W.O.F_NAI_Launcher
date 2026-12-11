import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_stage_ui.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_visual_panel.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_visual_stage.dart';

Uint8List _makeSolidPng(int w, int h, int r, int g, int b, {int a = 255}) {
  final image = img.Image(width: w, height: h, numChannels: 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      image.setPixelRgba(x, y, r, g, b, a);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Widget _wrap(Widget child, {Size size = const Size(1280, 760)}) => MaterialApp(
  theme: ThemeData.dark(),
  home: Scaffold(
    body: Center(
      child: SizedBox(width: size.width, height: size.height, child: child),
    ),
  ),
);

void main() {
  final bodyPng = _makeSolidPng(32, 64, 90, 130, 180);
  final headPng = _makeSolidPng(32, 64, 240, 210, 180);
  final bgPng = _makeSolidPng(64, 36, 30, 40, 60);

  ImageProvider? resolver(String storyId, String fileName) {
    if (fileName.contains('bg')) return MemoryImage(bgPng);
    if (fileName.contains('head')) return MemoryImage(headPng);
    return MemoryImage(bodyPng);
  }

  const ahiu = TextStageEntity(
    id: 'ahiu',
    name: '阿柊',
    kind: TextStageEntityKind.person,
    layered: true,
    defaultSlot: TextStageSlot.lb,
    poses: [
      TextStagePoseLayer(id: 'default', bodyFileName: 'ahiu_body.png'),
    ],
    variants: [
      TextStageSpriteVariant(id: 'calm', fileName: 'ahiu_head_calm.png'),
    ],
  );

  const radio = TextStageEntity(
    id: 'radio',
    name: '旧无线电',
    kind: TextStageEntityKind.prop,
    defaultSlot: TextStageSlot.lm,
    variants: [
      TextStageSpriteVariant(id: 'overload', fileName: 'radio.png'),
    ],
  );

  const backdrops = [
    TextStageBackdropAsset(
      id: 'bg_13f',
      name: '13F走廊',
      fileName: 'bg_13f.png',
    ),
  ];

  testWidgets('Visual backdrop & 6+1 sprites render cleanly with opt-in glow only and zero nameplate chrome', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const snap = TextStageVisualSnapshot(
      bgId: 'bg_13f',
      bgBlur: false,
      placements: [
        TextStageEntityPlacement(
          entityId: 'ahiu',
          poseId: 'default',
          exprId: 'calm',
          slot: TextStageSlot.lb,
          flip: true,
          speaking: true,
          orderSeq: 2,
        ),
        TextStageEntityPlacement(
          entityId: 'radio',
          exprId: 'overload',
          slot: TextStageSlot.lm,
          glow: 'crimson',
          orderSeq: 1,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        Stack(
          fit: StackFit.expand,
          children: [
            TextStudioVisualBackdropLayer(
              storyId: 's1',
              snapshot: snap,
              backdrops: backdrops,
              displayMode: TextStageVisualDisplayMode.sixSlot,
              bgDim: 0.54,
              imageResolver: resolver,
            ),
            TextStudioVisualSpritesLayer(
              storyId: 's1',
              snapshot: snap,
              entities: const [ahiu, radio],
              displayMode: TextStageVisualDisplayMode.sixSlot,
              livingMotion: false,
              composerHeight: 112,
              imageResolver: resolver,
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    // Backdrop + 6-slot stage active
    expect(find.byKey(const Key('text-studio-visual-backdrop-bg_13f')), findsOneWidget);
    expect(find.byKey(const Key('text-studio-visual-stage-six-slot')), findsOneWidget);

    // Layered body + head rendered for ahiu
    expect(find.byKey(const Key('stage-layered-ahiu')), findsOneWidget);

    // Opt-in glow ONLY for radio (crimson), NEVER for ahiu (default off)
    expect(find.byKey(const Key('stage-glow-radio-crimson')), findsOneWidget);
    expect(find.byKey(const Key('stage-glow-ahiu-')), findsNothing);

    // ZERO gameplay nameplate pills / expression chips rendered!
    expect(find.textContaining('阿柊'), findsNothing);
    expect(find.textContaining('旧无线电'), findsNothing);
    expect(find.textContaining('左下'), findsNothing);
  });

  testWidgets('Narrow canvas (< 1060px) gracefully collapses to single-corner mode; off mode renders nothing', (tester) async {
    const snap = TextStageVisualSnapshot(
      bgId: 'bg_13f',
      placements: [
        TextStageEntityPlacement(
          entityId: 'ahiu',
          poseId: 'default',
          exprId: 'calm',
          slot: TextStageSlot.lb,
          speaking: true,
          orderSeq: 1,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        TextStudioVisualSpritesLayer(
          storyId: 's1',
          snapshot: snap,
          entities: const [ahiu],
          displayMode: TextStageVisualDisplayMode.sixSlot,
          livingMotion: false,
          composerHeight: 112,
          imageResolver: resolver,
        ),
        size: const Size(820, 640),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('text-studio-visual-stage-single-corner')),
      findsOneWidget,
    );

    // Off mode renders zero stage containers
    await tester.pumpWidget(
      _wrap(
        TextStudioVisualSpritesLayer(
          storyId: 's1',
          snapshot: snap,
          entities: const [ahiu],
          displayMode: TextStageVisualDisplayMode.off,
          livingMotion: false,
          composerHeight: 112,
          imageResolver: resolver,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('text-studio-visual-stage-six-slot')), findsNothing);
    expect(find.byKey(const Key('text-studio-visual-stage-single-corner')), findsNothing);
  });

  testWidgets('TextStudioStageProseView emits visual cues and clicks rewind timeline without expression chips', (tester) async {
    final inspectedOps = <int>[];
    final firedVisualOps = <TextStageVisualOp>[];
    const raw =
        '<say name="阿柊" expr="calm">前半句。<expr id="shock"/>后半句！</say>';

    await tester.pumpWidget(
      _wrap(
        TextStudioStageProseView(
          rawText: raw,
          baseStyle: const TextStyle(fontSize: 15, color: Colors.white),
          isStreaming: false,
          hasVisualAssets: true,
          onStageVisualCue: (op, {required isReplay}) =>
              firedVisualOps.add(op),
          onInspectVisualOp: inspectedOps.add,
        ),
      ),
    );
    await tester.pump();

    // Zero expression pill noise
    expect(find.textContaining('表情：'), findsNothing);
    expect(find.textContaining('<expr'), findsNothing);

    // Clicking speaker header triggers rewind to entry op (0)
    await tester.tap(find.text('阿柊'));
    await tester.pump();
    expect(inspectedOps, [0]);
  });

  testWidgets('Black-cut backdrop interrupted mid-flight never stalls dark; bgBlur and kine animate cleanly', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const bgs = [
      TextStageBackdropAsset(id: 'bg_1', name: '场景一', fileName: 'bg_1.png'),
      TextStageBackdropAsset(id: 'bg_2', name: '场景二', fileName: 'bg_2.png'),
    ];

    Widget buildStage(TextStageVisualSnapshot snap) => _wrap(
      Stack(
        fit: StackFit.expand,
        children: [
          TextStudioVisualBackdropLayer(
            storyId: 's1',
            snapshot: snap,
            backdrops: bgs,
            displayMode: TextStageVisualDisplayMode.sixSlot,
            bgDim: 0.54,
            imageResolver: resolver,
          ),
          TextStudioVisualSpritesLayer(
            storyId: 's1',
            snapshot: snap,
            entities: const [ahiu],
            displayMode: TextStageVisualDisplayMode.sixSlot,
            livingMotion: true,
            composerHeight: 112,
            imageResolver: resolver,
          ),
        ],
      ),
    );

    // 1. Start with bg_1 + blur + ahiu none
    await tester.pumpWidget(
      buildStage(
        const TextStageVisualSnapshot(
          bgId: 'bg_1',
          bgBlur: true,
          placements: [
            TextStageEntityPlacement(
              entityId: 'ahiu',
              poseId: 'default',
              exprId: 'calm',
              slot: TextStageSlot.lb,
              kine: TextStageBodyKine.none,
              orderSeq: 1,
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // 2. Trigger black-cut transition to bg_2 + leanIn + unblur
    await tester.pumpWidget(
      buildStage(
        const TextStageVisualSnapshot(
          bgId: 'bg_2',
          bgBlur: false,
          bgTransition: TextStageBgTransition.black,
          placements: [
            TextStageEntityPlacement(
              entityId: 'ahiu',
              poseId: 'default',
              exprId: 'calm',
              slot: TextStageSlot.lb,
              kine: TextStageBodyKine.leanIn,
              fx: TextStageSpriteFx.recoil,
              fxSeq: 1,
              orderSeq: 1,
            ),
          ],
        ),
      ),
    );
    // Advance mid-blackout (200ms) then interrupt immediately with fade back to bg_1
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(
      buildStage(
        const TextStageVisualSnapshot(
          bgId: 'bg_1',
          bgBlur: false,
          bgTransition: TextStageBgTransition.fade,
          placements: [
            TextStageEntityPlacement(
              entityId: 'ahiu',
              poseId: 'default',
              exprId: 'calm',
              slot: TextStageSlot.lb,
              kine: TextStageBodyKine.turnAway,
              orderSeq: 1,
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));

    // Must cleanly display bg_1 with zero stuck blackout ColoredBox
    expect(find.byKey(const Key('text-studio-visual-backdrop-bg_1')), findsOneWidget);
    final blackVeils = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .where((b) => b.color.r == 0 && b.color.g == 0 && b.color.b == 0 && b.color.a > 0.01);
    expect(blackVeils, isEmpty);
  });

  testWidgets('All 6 sprite visual styles, silhouette reveal, new FX, and dissolve-leave ghost render cleanly', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget buildSprites(TextStageVisualSnapshot snap) => _wrap(
      TextStudioVisualSpritesLayer(
        storyId: 's_fx',
        snapshot: snap,
        entities: const [ahiu, radio],
        backdrops: backdrops,
        displayMode: TextStageVisualDisplayMode.sixSlot,
        livingMotion: true,
        envTintStrength: 0.12,
        composerHeight: 112,
        imageResolver: resolver,
      ),
    );

    // 1. Silhouette -> Reveal (none) + all styles render without throwing
    for (final st in const [
      TextStageSpriteStyle.silhouette,
      TextStageSpriteStyle.none,
      TextStageSpriteStyle.comms,
      TextStageSpriteStyle.glitch,
      TextStageSpriteStyle.memory,
      TextStageSpriteStyle.backlight,
    ]) {
      await tester.pumpWidget(
        buildSprites(
          TextStageVisualSnapshot(
            bgId: 'bg_13f',
            placements: [
              TextStageEntityPlacement(
                entityId: 'ahiu',
                poseId: 'default',
                exprId: 'calm',
                slot: TextStageSlot.rb,
                style: st,
                orderSeq: 1,
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        find.byKey(Key('stage-style-ahiu-${st.wireName}')),
        findsOneWidget,
      );
    }

    // 2. Trigger each new one-shot FX (`hit`, `startle`, `flashIn`, `dissolve`)
    var seq = 1;
    for (final fx in const [
      TextStageSpriteFx.hit,
      TextStageSpriteFx.startle,
      TextStageSpriteFx.flashIn,
      TextStageSpriteFx.dissolve,
    ]) {
      await tester.pumpWidget(
        buildSprites(
          TextStageVisualSnapshot(
            bgId: 'bg_13f',
            placements: [
              TextStageEntityPlacement(
                entityId: 'ahiu',
                poseId: 'default',
                exprId: 'calm',
                slot: TextStageSlot.rb,
                style: TextStageSpriteStyle.none,
                fx: fx,
                fxSeq: seq++,
                orderSeq: 1,
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 600));
    }

    // 3. Dissolve-leave spawns transient ghost and cleans up after 660ms
    await tester.pumpWidget(
      buildSprites(
        const TextStageVisualSnapshot(
          bgId: 'bg_13f',
          placements: [],
          lastDissolveEntityId: 'ahiu',
          lastDissolveSeq: 99,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('stage-dissolve-ahiu-99')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const ValueKey('stage-dissolve-ahiu-99')), findsNothing);

    // 4. Switching silhouette -> none -> comms mid-reveal must immediately show comms (never hijacked by reveal)
    await tester.pumpWidget(
      buildSprites(
        const TextStageVisualSnapshot(
          bgId: 'bg_13f',
          placements: [
            TextStageEntityPlacement(
              entityId: 'ahiu',
              poseId: 'default',
              exprId: 'calm',
              slot: TextStageSlot.rb,
              style: TextStageSpriteStyle.silhouette,
              orderSeq: 1,
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(
      buildSprites(
        const TextStageVisualSnapshot(
          bgId: 'bg_13f',
          placements: [
            TextStageEntityPlacement(
              entityId: 'ahiu',
              poseId: 'default',
              exprId: 'calm',
              slot: TextStageSlot.rb,
              style: TextStageSpriteStyle.none,
              orderSeq: 1,
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpWidget(
      buildSprites(
        const TextStageVisualSnapshot(
          bgId: 'bg_13f',
          placements: [
            TextStageEntityPlacement(
              entityId: 'ahiu',
              poseId: 'default',
              exprId: 'calm',
              slot: TextStageSlot.rb,
              style: TextStageSpriteStyle.comms,
              orderSeq: 1,
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const Key('stage-style-ahiu-comms')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TextStudioVisualPanel exposes live FX preview strip and silhouette reveal button', (tester) async {
    final ops = <TextStageVisualOp>[];
    final now = DateTime.utc(2026, 12, 11);
    final story = TextStory(
      id: 's_panel',
      mode: TextStoryMode.adventure,
      title: '特效试演测试',
      engine: TextStoryEngine.thirdParty,
      stageEntities: const [ahiu],
      stageBackdrops: backdrops,
      createdAt: now,
      updatedAt: now,
    );

    const liveSil = TextStageVisualSnapshot(
      bgId: 'bg_13f',
      placements: [
        TextStageEntityPlacement(
          entityId: 'ahiu',
          poseId: 'default',
          exprId: 'calm',
          slot: TextStageSlot.rb,
          style: TextStageSpriteStyle.silhouette,
          orderSeq: 1,
        ),
      ],
    );

    await tester.pumpWidget(
      _wrap(
        SingleChildScrollView(
          child: TextStudioVisualPanel(
            story: story,
            liveSnapshot: liveSil,
            imageResolver: resolver,
            actions: TextStudioActions(
              onSelectStory: (_) {},
              onCreateStory: ({
                required mode,
                required title,
                required opening,
                engine,
              }) {},
              onCreateFromScenario: (_, {engine}) {},
              onDeleteStory: (_) {},
              onRenameStory: (_) {},
              onToggleStoryMode: () {},
              onSelectModel: (_) {},
              onUpdateMemory: (_) {},
              onUpdateAuthorsNote: (_) {},
              onUpdateGenreTags: ({genre, tags}) {},
              onUpdateAdventureNotes: (_) {},
              onUpdateParams: (_) {},
              onUpdateReadingPrefs: (_) {},
              onSetComposerMode: (_) {},
              onCycleComposerMode: () {},
              onSubmitGenerate: (_) {},
              onStopGeneration: () {},
              onRetryLast: () {},
              onUndoLast: () {},
              onRewindToBlock: (_) {},
              onCycleBranch: (_, _) {},
              onEditBlock: (_, _) {},
              onAttachImageToBlock: (_) {},
              onToggleIllusCollapsed: (_) {},
              onRemoveIllus: (_) {},
              onSendBlockToImageStudio: (_) {},
              onAddLorebook: ({
                required name,
                required keys,
                required content,
                storyId,
                groupId,
              }) {},
              onUpdateLorebook: (_) {},
              onToggleLorebook: (_) {},
              onDeleteLorebook: (_) {},
              onImportStory: () {},
              onExportStory: () {},
              onImportLorebook: () {},
              onExportLorebook: () {},
              onDismissError: () {},
              onPreviewStageVisual: ops.add,
            ),
          ),
        ),
        size: const Size(380, 760),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('text-studio-visual-live-fx-card')), findsOneWidget);
    expect(find.byKey(const Key('text-studio-visual-reveal-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('text-studio-visual-reveal-btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('text-studio-visual-style-comms')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('text-studio-visual-fx-hit')));
    await tester.pump();

    expect(ops.length, 3);
    expect((ops[0] as TextStageCueOp).style, TextStageSpriteStyle.none);
    expect((ops[1] as TextStageCueOp).style, TextStageSpriteStyle.comms);
    expect((ops[2] as TextStageCueOp).fx, TextStageSpriteFx.hit);
  });
}
