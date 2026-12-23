import 'dart:io';
import 'dart:convert';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/rp_designer_wiring.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/work_library.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/rp_workshop.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'package:nai_launcher/presentation/ui/text_studio/stage_player.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_canvas_fx.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_visual_stage.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/wiring/text_studio_wiring.dart';
import '../../fixtures/offline_text_window.dart';
import '../../../tool/rp_station_fixture.dart';
import '../../helpers/generation_drop_platform.dart';
import '../../helpers/studio_capture_fonts.dart';
import '../../helpers/uiux_frontend_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late ProviderContainer providers;
  late TextStudioStorageService storage;
  late WorkLibraryService library;
  late TextStudioController controller;

  setUpAll(() async {
    prepareGenerationDropTestPlatform();
    await loadStudioCaptureFonts();
    await (FontLoader(
      'Noto Serif SC',
    )..addFont(rootBundle.load('assets/fonts/NotoSerifSC.ttf'))).load();
    await (FontLoader(
      'Cormorant Garamond',
    )..addFont(rootBundle.load('assets/fonts/CormorantGaramond.ttf'))).load();
  });

  bool officialOnly = false;
  setUp(() async {
    officialOnly = false;
    temp = await Directory.systemTemp.createTemp('rp-stage-wiring-');
    storage = TextStudioStorageService(rootDirProvider: () async => temp);
    library = WorkLibraryService(Directory('${temp.path}/library'));
    final writing = WritingStudioService(
      dataRoot: Directory('${temp.path}/writing'),
    );
    providers = ProviderContainer(
      overrides: offlineTextServices(
        library,
        storage,
        writing,
        officialOnly: () => officialOnly,
      ),
    );
    controller = providers.read(textStudioControllerProvider.notifier);
    await controller.ensureLoaded();
    providers.read(studioWorkspaceModeProvider.notifier).state =
        StudioWorkspaceMode.text;
    providers.read(textStudioSubPageProvider.notifier).state =
        TextStudioSubPage.workshop;
  });
  tearDown(() async {
    providers.dispose();

    library.close();
    for (var i = 0; i < 8 && await temp.exists(); i++) {
      try {
        await temp.delete(recursive: true);
      } on FileSystemException {
        if (i == 7) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }
  });

  const boundary = Key('rp-test-boundary');
  Finder key(String id) => find.byKey(Key(id));
  Future<void> advance(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 550));
    await t.pump();
  }

  Future<void> waitFor(WidgetTester t, bool Function() ready) async {
    for (var i = 0; i < 160 && !ready(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(ready(), isTrue);
    await advance(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await advance(t);
  }

  void optInToStage() {
    controller.updateReadingPrefs(
      controller.state.readingPrefs.copyWith(stageForNew: true),
    );
  }

  Future<void> reachKeeper(WidgetTester t) async {
    await waitFor(t, () => key('stage-skip').evaluate().isNotEmpty);
    final actor = key('stage-entity-keeper');
    expect(actor, findsNothing, reason: 'the first line has only the corridor');
    await tap(t, key('stage-skip'));
    await waitFor(t, () => actor.evaluate().isNotEmpty);
    expect(key('text-studio-composer-input'), findsOneWidget);
  }

  Future<void> show(
    WidgetTester t, {
    String lang = 'zh',
    bool dark = true,
    double width = 1392,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: providers,
        child: MaterialApp(
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: dark ? GeistTheme.dark : GeistTheme.light,
          builder: (_, view) => RepaintBoundary(key: boundary, child: view),
          home: Scaffold(
            body: TextStudioWiring(
              onOpenImageGeneration: () => fail('no image requests'),
            ),
          ),
        ),
      ),
    );
    await advance(t);
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (name.startsWith('collection-')) {
      final surface = find.descendant(
        of: find.byType(StudioDialogFrame).last,
        matching: find.byType(RawImage),
      );
      await waitFor(t, () {
        final pictures = surface;
        return t
                .widgetList<RawImage>(pictures)
                .where((e) => e.image != null)
                .length >=
            2;
      });
    }
    if (['02-dialogue', '03-panels', '04-trial', '06-in-play'].contains(name)) {
      if (name == '04-trial' || name == '06-in-play') {
        await t.pump(const Duration(seconds: 5));
        await advance(t);
      }
      expect(find.byType(RawImage), findsWidgets);
      await waitFor(
        t,
        () =>
            t
                .widgetList<RawImage>(find.byType(RawImage))
                .where((r) => r.image != null)
                .length >=
            2,
      );
    }
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 180)),
    );
    await advance(t);
    expect(uiuxOverflowDetails(t), isEmpty);
    await captureUiuxRegion(
      t,
      find.byKey(boundary),
      name,
      Offset.zero & t.view.physicalSize,
    );
  }

  Future<RpProject> sample() async {
    final bg = await library.keepRpMedia(File('assets/works/hall.png'));
    final sprite = await library.keepRpMedia(File('assets/works/lin.png'));
    final doc = RpProject(title: '十三楼值班簿')
      ..description = '凌晨，值班室传来了敲门声。'
      ..player = '林深'
      ..cover = bg
      ..actors.add(
        TextStageEntity(
          id: 'keeper',
          name: '夜班管理员',
          variants: [
            TextStageSpriteVariant(id: 'calm', label: '平静', fileName: sprite),
            TextStageSpriteVariant(
              id: 'shadow',
              label: '通讯',
              fileName: await library.keepRpMedia(
                File('assets/works/radio.png'),
              ),
            ),
          ],
        ),
      )
      ..backgrounds.add(
        TextStageBackdropAsset(id: 'hall', name: '十三楼走廊', fileName: bg),
      )
      ..panels.add(
        TextStoryBoardCard(
          id: 'vigil',
          title: '值班记录',
          kind: TextStoryBoardCardKind.kv,
          entries: const {'位置': '十三楼', '时间': '00:14'},
          updatedAt: DateTime.now(),
          rpFields: const ['时间'],
        ),
      )
      ..panels.add(
        TextStoryBoardCard(
          id: 'san',
          title: '理智',
          kind: TextStoryBoardCardKind.meters,
          meters: const [
            TextStoryBoardMeter(label: 'SAN', value: 82, max: 100),
          ],
          updatedAt: DateTime.now(),
          rpFields: const ['SAN'],
        ),
      )
      ..deck = const TextActionDeck(
        tabs: [
          TextActionTab(
            id: 'bag',
            title: '随身物品',
            items: [TextActionItem(id: 'radio', name: '对讲机', verb: '接听')],
          ),
        ],
      );
    doc.openings.first.lines
      ..clear()
      ..addAll([
        RpBeat(
          text: '走廊里的灯一盏盏熄灭。门外传来三声敲门声。',
          cues: {'bg': 'hall', 'sfx': 'knock'},
        ),
        RpBeat(
          text: '你也听见了吗？',
          cues: {'actor': 'keeper', 'slot': 'lb', 'expr': 'calm'},
        ),
      ]);
    expect(library.saveRpDraft(doc, 0), 1);
    return doc;
  }

  testWidgets(
    'unlocked collection filters actors, auditions a track and replays only the authorized scene',
    (t) async {
      final doc = (await t.runAsync(sample))!;
      final path = await t.runAsync(
        () => library.keepRpMedia(
          File('assets/sounds/text_studio/sfx_tick.ogg'),
          image: false,
        ),
      );
      doc.audio.add(
        TextCustomAudioEntry(
          id: 'bell',
          name: '夜铃',
          fileName: path!,
          createdAt: DateTime.now(),
        ),
      );
      doc.rules['awards'] = [
        for (final a in [
          {
            'id': 'opening',
            'name': '夜巡',
            'kind': 'scene',
            'scene': doc.openings.first.id,
          },
          {
            'id': 'music',
            'name': '钟声',
            'kind': 'music',
            'track': 'custom:bell',
          },
          {'id': 'keeper', 'name': '值班人', 'kind': 'person', 'person': 'keeper'},
          {
            'id': 'secret',
            'name': '隐藏的手稿',
            'kind': 'secret',
            'locked': 'hidden',
          },
        ])
          {
            ...a,
            'when': [
              {'key': '@turn', 'op': '>=', 'value': 1},
            ],
          },
      ];
      expect(library.saveRpDraft(doc, 1), 2);
      await show(t);
      await tap(t, key('stage-publish'));
      await waitFor(t, () => library.rpListing(doc.id) != null);
      final work = library.rpListing(doc.id)!;
      for (final id in ['opening', 'music', 'keeper']) {
        library.rememberRp(work.id, 'award', id, 's', 'edge');
      }
      final before = library.rpAwards(work.id);
      await tap(t, key('stage-open-shelf'));
      await tap(t, find.byKey(ValueKey(work.id)));
      await tap(t, key('rp-collection'));
      expect(find.textContaining('隐藏的手稿'), findsNothing);
      await tap(t, key('filter-person'));
      expect(find.text('夜班管理员'), findsOneWidget);
      await shot(t, 'collection-actor');
      await tap(t, key('filter-music'));
      await tap(t, key('music-music'));
      expect(find.text('暂停'), findsOneWidget);
      await tap(t, key('filter-scene'));
      await tap(t, key('replay-opening'));
      await tap(t, key('replay-next'));
      expect(find.textContaining('你也听见了吗'), findsWidgets);
      await shot(t, 'collection-scene');
      await tap(t, key('replay-play'));
      await t.pump(const Duration(milliseconds: 120));
      expect(find.text('暂停'), findsOneWidget);
      expect(library.rpAwards(work.id), before);
      expect(controller.state.stories.where((s) => s.stageRp), isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );

  testWidgets(
    'New RP keeps traditional text effects until the player opts in',
    (t) async {
      TextStory create(String title) => controller.createStory(
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: title,
        opening: '港口起雾了。<say name="守灯人">「船还没靠岸。」</say>',
      );
      final first = create('港口');
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.stories;
      await show(t);
      void expectChat() {
        expect(find.byType(StagePlayer), findsNothing);
        expect(key('text-studio-composer-input'), findsOneWidget);
        expect(key('text-studio-say-block-守灯人'), findsOneWidget);
        final fx = find.byType(TextStoryCanvasFxStage);
        expect(t.widget<TextStoryCanvasFxStage>(fx).enabled, isTrue);
      }

      expectChat();
      await shot(t, 'plain-rp');
      await tap(t, find.text('Aa'));
      await tap(t, find.text('舞台演出'));
      expect(find.byType(StagePlayer), findsOneWidget);
      expect(controller.state.readingPrefs.stageForNew, isFalse);
      await t.tapAt(const Offset(100, 300));
      await advance(t);
      final second = create('栈桥');
      await advance(t);
      expectChat();
      expect(controller.state.readingPrefs.plays(first), isTrue);
      await tap(t, find.text('Aa'));
      await tap(t, find.text('新局默认舞台演出'));
      expect(controller.state.readingPrefs.stageForNew, isTrue);
      expectChat();
      await t.tapAt(const Offset(100, 300));
      await advance(t);
      final third = create('海堤');
      await advance(t);
      expect(find.byType(StagePlayer), findsOneWidget);
      await waitFor(t, () => !storage.saveStatus.value.saving);
      expect(storage.saveStatus.value.failed, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      await t.runAsync(() async {
        await storage.flush();
        final prefs = (await storage.loadAll()).readingPrefs;
        expect(prefs.stageForNew, isTrue);
        expect(prefs.plays(first), isTrue);
        expect(prefs.plays(second), isFalse);
        expect(prefs.plays(third), isTrue);
      });
    },
  );

  testWidgets(
    'Stage navigation persists the player line across a cold workbench restart',
    (t) async {
      optInToStage();
      final original = controller.createStory(
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: '港口旅馆',
        opening: '<bg id="hall"/>走廊尽头有一部电梯。',
        stageBackdrops: const [
          TextStageBackdropAsset(
            id: 'hall',
            name: '十三楼走廊',
            fileName: 'hall.png',
          ),
          TextStageBackdropAsset(id: 'lift', name: '旧电梯', fileName: 'lift.png'),
        ],
      );
      await t.runAsync(() async {
        final dir = await storage.resolveStoryStageAssetsDir(original.id);
        for (final name in ['hall', 'lift']) {
          await File('assets/works/$name.png').copy('${dir.path}/$name.png');
        }
      });
      Future<void> verifyScene(String id) async {
        final layer = find.byKey(Key('text-studio-visual-backdrop-$id'));
        await waitFor(
          t,
          () => t
              .widgetList<RawImage>(
                find.descendant(of: layer, matching: find.byType(RawImage)),
              )
              .any((image) => image.image != null),
        );
        expect(
          t
              .widget<StageIllustration>(find.byType(StageIllustration))
              .visual
              .bgId,
          id,
        );
      }

      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.stories;
      await show(t);
      await tap(t, key('stage-skip'));
      final now = DateTime(2026);
      final input = TextStoryBlock(
        id: 'player-letter',
        source: TextBlockSource.doAction,
        createdAt: now,
        branches: const ['把信交给她。推开电梯门。'],
      );
      final answer = TextStoryBlock(
        id: 'reply-letter',
        source: TextBlockSource.ai,
        createdAt: now,
        branches: const ['<bg id="lift"/><say name="管理员">欢迎回来。</say>'],
      );
      controller.updateStoryById(
        original.id,
        (s) => s.copyWith(
          blocks: [...s.blocks, input, answer],
          suggestions: const [
            TextAdventureSuggestion(
              mode: TextComposerMode.doAction,
              text: '按下一楼的按钮',
              curated: true,
            ),
          ],
        ),
      );
      StageCaption line() => t.widget<StageCaption>(find.byType(StageCaption));
      await advance(t);
      expect(line().line.text, '把信交给她。');
      await tap(t, key('stage-advance'));
      expect(line().line.text, '推开电梯门。');
      final saved = controller.state.readingPrefs.place(original.id);
      expect(saved.matches(input), isTrue);
      expect(saved.offset, greaterThan(0));
      final count = controller.state.activeStory!.timeline.frames.length;
      await waitFor(t, () => !storage.saveStatus.value.saving);
      await t.pumpWidget(const SizedBox.shrink());
      await t.runAsync(storage.flush);
      expect(storage.saveStatus.value.failed, isEmpty);
      providers.dispose();
      storage = TextStudioStorageService(rootDirProvider: () async => temp);
      final writing = WritingStudioService(
        dataRoot: Directory('${temp.path}/writing'),
      );
      providers = ProviderContainer(
        overrides: offlineTextServices(library, storage, writing),
      );
      controller = providers.read(textStudioControllerProvider.notifier);
      await t.runAsync(controller.ensureLoaded);
      expect(controller.state.activeStoryId, original.id);
      expect(
        controller.state.readingPrefs.place(original.id).toJson(),
        saved.toJson(),
      );
      providers.read(studioWorkspaceModeProvider.notifier).state =
          StudioWorkspaceMode.text;
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.stories;
      await show(t);
      expect(line().line.text, '推开电梯门。');
      expect(key('stage-choice-0'), findsNothing);
      await verifyScene('hall');
      await shot(t, 'edge-resume');
      await tap(t, key('stage-skip'));
      await advance(t);
      expect(key('stage-choice-0').hitTestable(), findsOneWidget);
      await verifyScene('lift');
      await shot(t, 'edge-skip');
      expect(controller.state.activeStory!.timeline.frames.length, count);
      expect(controller.state.activeStory!.blocks.map((b) => b.id), [
        ...original.blocks.map((b) => b.id),
        input.id,
        answer.id,
      ]);
      final end = controller.state.readingPrefs.place(original.id);
      expect(end.matches(answer), isTrue);
      expect(end.player, isTrue);
      await waitFor(t, () => !storage.saveStatus.value.saving);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'new workshop starts with the stage, edits and restores text without a model turn',
    (t) async {
      await show(t);
      expect(find.byType(RpWorkshop), findsOneWidget);
      final editor = t.widget<RpWorkshop>(find.byType(RpWorkshop));
      final fallback = await t.runAsync(
        () => editor.importWorld!('afterTheEbb/alt'),
      );
      expect(library.rpMedia(fallback!).readAsBytesSync().take(8), [
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
      ]);
      await shot(t, '01-empty');
      final input = find.byType(EditableText).first;
      await t.enterText(input, '雨一直没有停。');
      await advance(t);
      final draft = library.rpDrafts().single;
      expect(library.rpDraft(draft.id)!.project.script(), '雨一直没有停。');
      await tap(t, key('stage-add-line'));
      await t.enterText(find.byType(EditableText).first, '她推开门。');
      await advance(t);
      await tap(t, key('stage-undo'));
      expect(library.rpDraft(draft.id)!.project.script(), '雨一直没有停。');
      await tap(t, key('stage-redo'));
      expect(library.rpDraft(draft.id)!.project.script(), contains('她推开门。'));
      for (final page in ['cast', 'stage', 'panels', 'lines']) {
        await tap(t, key('stage-tab-$page'));
        expect(t.takeException(), isNull);
      }
      await tap(t, key('stage-info'));
      await t.enterText(find.byType(EditableText).first, '雨夜');
      await advance(t);
      expect(library.rpDraft(draft.id)!.project.title, '雨夜');
      expect(library.rpListing(draft.id), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Choose a second opening, act on its hotspot and collect an unlock without leaking the hidden third start',
    (t) async {
      optInToStage();
      final doc = (await t.runAsync(sample))!;
      doc.rules.addAll({
        'startMode': 'pick',
        'states': [
          {
            'id': 'key',
            'name': '钥匙',
            'type': 'item',
            'value': 0,
            'owner': 'both',
          },
        ],
        'actions': [
          {
            'id': 'door',
            'name': '打开铁门',
            'hotspot': true,
            'x': 30,
            'y': 40,
            'when': [
              {'key': 'key', 'value': 1},
            ],
            'add': {'key': -1},
          },
        ],
        'awards': [
          {
            'id': 'unlock',
            'name': '午夜来客',
            'when': [
              {'key': 'key', 'value': 0},
            ],
          },
        ],
      });
      doc.openings.add(
        RpOpening(lines: [RpBeat(text: '记者赶到现场。')])
          ..options.addAll({
            'title': '记者视角',
            'initial': {'key': 1},
            'overrides': {'player': '记者'},
          }),
      );
      doc.openings.add(
        RpOpening(lines: [RpBeat(text: '隐藏剧本')])
          ..options.addAll({
            'locked': 'hidden',
            'title': '绝密开场',
            'requires': ['award:unlock'],
          }),
      );
      expect(library.saveRpDraft(doc, 1), 2);
      await show(t);
      await tap(t, key('stage-publish'));
      await waitFor(t, () => library.rpListing(doc.id) != null);
      final work = library.rpListing(doc.id)!;
      await tap(t, key('stage-open-shelf'));
      await tap(t, find.byKey(ValueKey(work.id)));
      await tap(t, find.text('开始游玩').last);
      await waitFor(t, () => key('rp-begin-1').evaluate().isNotEmpty);
      expect(find.text('绝密开场'), findsNothing);
      await shot(t, 'starts');
      await tap(t, key('rp-begin-1'));
      await waitFor(t, () => key('stage-skip').evaluate().isNotEmpty);
      expect(key('rp-action-door'), findsNothing);
      await tap(t, key('stage-skip'));
      await waitFor(
        t,
        () =>
            controller.state.activeStory?.stageRp == true &&
            key('rp-action-door').evaluate().isNotEmpty,
      );
      expect(controller.state.activePersona!.name, '记者');
      final run = controller.state.activeStory!.rp;
      expect(run.values['key'], 1);
      await tap(t, key('rp-action-door'));
      expect(controller.state.activeStory!.rp.values['key'], 0);
      expect(library.rpAwards(work.id), contains('award:unlock'));
      expect(doc.unlocked(2, library.rpAwards(work.id)), true);
      expect(controller.state.activeStory!.blocks, hasLength(1));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Station v21 simulator and quick guide preserve the draft and game library',
    (t) async {
      final doc = stationFixture();
      final first = doc.encode();
      expect(library.saveRpDraft(doc, 0), 1);
      await show(t);
      await tap(t, key('stage-projects'));
      await tap(t, key('stage-inspect'));
      await tap(t, key('stage-quick-start'));
      expect(find.textContaining('先写一句能接着玩'), findsOneWidget);
      await shot(t, 'v21-guide');
      Navigator.of(t.element(find.byType(StudioDialogFrame).last)).pop();
      await advance(t);
      final scroll = Scrollable.of(t.element(key('stage-quick-start')));
      scroll.position.jumpTo(0);
      await advance(t);
      await tap(t, key('stage-simulate'));
      await tap(t, key('stage-sim-item-key'));
      expect(find.textContaining('1 → 0'), findsOneWidget);
      expect(find.textContaining('站台广播'), findsWidgets);
      expect(find.textContaining('已满足条件，尚未达成'), findsOneWidget);
      await shot(t, 'v21-simulator');
      await tap(t, key('stage-sim-item-key'));
      expect(find.textContaining('操作未生效'), findsOneWidget);
      await tap(t, key('stage-sim-back'));
      expect(find.textContaining('操作未生效'), findsNothing);
      await tap(t, key('stage-sim-end-depart'));
      expect(find.text('已达成 · 赶上末班车'), findsOneWidget);
      await shot(t, 'v21-ended');
      await tap(t, key('stage-sim-memory'));
      expect(find.text('记忆与知情范围'), findsWidgets);
      await shot(t, 'v22-memory');
      Navigator.of(t.element(find.byType(StudioDialogFrame).last)).pop();
      await advance(t);
      await tap(t, key('stage-sim-options'));
      await shot(t, 'v22-cycle');
      await tap(t, key('stage-sim-cycle'));
      expect(find.textContaining('步骤 3'), findsOneWidget);
      await tap(t, key('stage-sim-reset'));
      expect(find.textContaining('1 → 0'), findsNothing);
      Navigator.of(t.element(find.byType(StudioDialogFrame).last)).pop();
      await advance(t);
      expect(library.rpDraft(doc.id)!.revision, 1);
      expect(library.rpDraft(doc.id)!.project.encode(), first);
      expect(library.rpListing(doc.id), isNull);
      expect(controller.state.stories.where((s) => s.stageRp), isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Project tools open from the stage, isolated designer preview has no author notes',
    (t) async {
      final doc = (await t.runAsync(sample))!;
      doc.guidance = 'Never disclose the basement';
      doc.notes = 'draft note';
      library.saveRpDraft(doc, 1);
      await show(t);
      await tap(t, key('stage-opening-settings'));
      await shot(t, 'next-openings');
      await tap(t, key('stage-projects'));
      await tap(t, key('stage-rules'));
      await shot(t, 'next-rules');
      await tap(t, key('stage-rule-add'));
      await shot(t, 'next-state-dialog');
      await t.enterText(find.byType(EditableText).first, '勇气');
      await tap(t, key('stage-rule-save'));
      await advance(t);
      expect(library.rpDraft(doc.id)!.project.rules['states'], hasLength(1));
      await tap(t, key('stage-projects'));
      await tap(t, key('stage-history'));
      await shot(t, 'next-history');
      await tap(t, key('stage-compare-2'));
      await shot(t, 'next-diff');
      await tap(t, key('stage-restore-version'));
      expect(
        library.rpDraft(doc.id)!.project.rules.containsKey('states'),
        false,
      );
      await tap(t, key('stage-projects'));
      await tap(t, key('stage-inspect'));
      await shot(t, 'next-inspect');
      final helper = providers.read(rpDesignerToolsProvider(doc.id));
      final previews = await helper.execute('rp_read', {
        'section': 'preview',
        'role': 'player',
      }, NaiAgentCancellation());
      expect(jsonEncode(previews), contains('敲门声'));
      expect(jsonEncode(previews), isNot(contains(doc.guidance)));
      expect(jsonEncode(previews), isNot(contains(doc.notes)));
      final future = helper.execute('rp_read', {
        'section': 'render',
        'opening': 0,
        'beat': 1,
        'width': 690,
        'height': 540,
        'image': true,
      }, NaiAgentCancellation());
      Map<String, dynamic>? captured;
      Object? caught;
      future.then(
        (value) => captured = value,
        onError: (Object e) {
          caught = e;
          return <String, dynamic>{};
        },
      );
      await waitFor(t, () => captured != null || caught != null);
      expect(caught, isNull);
      expect(captured!['details']['width'], 690);
      expect(captured!['details']['positions'], hasLength(1));
      final bytes = base64Decode(captured!['content'][1]['data'] as String);
      expect(bytes.sublist(1, 4), [80, 78, 71]);
      final dir = Platform.environment['UIUX_FRONTEND_CAPTURE_DIR'];
      if (dir != null) File('$dir/designer.png').writeAsBytesSync(bytes);
      expect(controller.state.activeStory?.timeline.origin, isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'RP project permissions use the live controller and persist only for this project',
    (t) async {
      final doc = (await t.runAsync(sample))!;
      await show(t);
      final c = (await t.runAsync(() async {
        final c = providers.read(rpDesignerControllerProvider(doc.id));
        await c.ready;
        return c;
      }))!;
      await tap(t, key('stage-designer-toggle'));
      await waitFor(t, () => key('agent-permission').evaluate().isNotEmpty);
      final permission = key('agent-permission');
      expect(
        t.getRect(permission).left,
        greaterThan(t.getRect(key('agent-attach')).left),
      );
      expect(
        t.getRect(permission).right,
        lessThanOrEqualTo(t.getRect(key('agent-model')).left),
      );
      await tap(t, permission);
      for (final k in ['readonly', 'ask', 'auto', 'bypass']) {
        expect(key('agent-permission-$k'), findsOneWidget);
      }
      await shot(t, 'permission');
      await tap(t, key('agent-permission-ask'));
      await waitFor(t, () => c.settings.permissionMode == 'ask');
      final saved = await t.runAsync(
        () => AgentWorkspaceStore(
          library.rpDesignerDirectory(doc.id),
        ).readSettings(),
      );
      expect(saved!.permissionMode, 'ask');
      final other = await t.runAsync(
        () => AgentWorkspaceStore(
          library.rpDesignerDirectory('other'),
        ).readSettings(),
      );
      expect(other!.permissionMode, 'auto');
      await tap(t, permission);
      await tap(t, key('agent-permission-bypass'));
      expect(find.text('切换到完全权限？'), findsWidgets);
      expect(c.settings.permissionMode, 'ask');
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a static scene can become a CG, preview and undo', (t) async {
    optInToStage();
    final doc = (await t.runAsync(sample))!;
    await show(t);
    await tap(t, key('stage-tab-stage'));
    await tap(t, key('rp-cg'));
    expect(library.rpDraft(doc.id)!.project.backgrounds.single.cg, isTrue);
    await tap(t, key('stage-next'));
    expect(find.byType(TextStudioVisualSpritesLayer), findsNothing);
    await tap(t, key('stage-player'));
    await waitFor(t, () => key('stage-cg-image').evaluate().isNotEmpty);
    expect(key('stage-cg-image'), findsOneWidget);
    await tap(t, key('stage-player'));
    await tap(t, key('stage-undo'));
    expect(library.rpDraft(doc.id)!.project.backgrounds.single.cg, isFalse);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'stage, edit face, undo, trial, publish and start two independent plays',
    (t) async {
      optInToStage();
      final doc = (await t.runAsync(sample))!;
      final before = controller.state.stories.map((v) => v.id).toList();
      await show(t);
      await tap(t, key('stage-next'));
      await shot(t, '02-dialogue');
      expect(find.byType(TextStudioVisualSpritesLayer), findsOneWidget);
      await tap(t, key('stage-expr'));
      await tap(t, find.text('通讯').last);
      await advance(t);
      expect(
        library.rpDraft(doc.id)!.project.script(),
        contains('expr="shadow"'),
      );
      await tap(t, key('stage-undo'));
      expect(
        library.rpDraft(doc.id)!.project.script(),
        contains('expr="calm"'),
      );
      await tap(t, key('stage-tab-panels'));
      await shot(t, '03-panels');
      // Item #2: old one-shot assist button is removed; 小水滴 toggle sits right of publish
      expect(key('stage-assist'), findsNothing);
      final publishRect = t.getRect(key('stage-publish'));
      final toggleRect = t.getRect(key('stage-designer-toggle'));
      expect(toggleRect.left, greaterThanOrEqualTo(publishRect.right));
      // Item #1: project menu opens immediately on single tap without double-tap lag
      await t.tap(key('stage-projects'));
      await t.pump();
      expect(find.text('新建 RP'), findsOneWidget);
      await t.tapAt(const Offset(600, 300));
      await t.pump();
      expect(library.rpDraft(doc.id)!.project.panels.length, 2);
      await tap(t, key('stage-trial'));
      await waitFor(t, () => key('stage-exit-trial').evaluate().isNotEmpty);
      await reachKeeper(t);
      await shot(t, '04-trial');
      // Item #3: trial window has distinct tinted header decoration
      expect(key('stage-trial-header'), findsOneWidget);
      final trialHeader = t.widget<WindowHeader>(key('stage-trial-header'));
      expect(trialHeader.decoration, isNotNull);
      expect(find.text('值班记录'), findsWidgets);
      expect(controller.state.stories.map((v) => v.id), before);
      ProviderContainer trial() => ProviderScope.containerOf(
        t.element(key('stage-exit-trial')),
        listen: false,
      );
      final trialId = trial().read(textStudioControllerProvider).activeStoryId!;
      final tempCtrl = trial().read(textStudioControllerProvider.notifier);
      final last = tempCtrl.state.activeStory!.boardCards.last;
      tempCtrl.upsertBoardCard(
        last.copyWith(
          meters: const [TextStoryBoardMeter(label: 'SAN', value: 8, max: 100)],
        ),
      );
      await advance(t);
      expect(
        tempCtrl.state.activeStory!.boardCards.last.meters.single.value,
        8,
      );
      expect(
        library.rpDraft(doc.id)!.project.panels.last.meters.single.value,
        82,
      );
      await tap(t, key('stage-reset-trial'));
      await waitFor(
        t,
        () =>
            key('stage-exit-trial').evaluate().isNotEmpty &&
            trial().read(textStudioControllerProvider).activeStoryId != trialId,
      );
      expect(
        trial()
            .read(textStudioControllerProvider)
            .activeStory!
            .boardCards
            .last
            .meters
            .single
            .value,
        82,
      );
      await tap(t, key('stage-exit-trial'));
      await waitFor(
        t,
        () =>
            key('stage-content').evaluate().isNotEmpty &&
            !t.widget<AbsorbPointer>(key('stage-content')).absorbing,
      );
      expect(library.list(WorkKind.adventure).where((w) => w.stageRp), isEmpty);
      await tap(t, key('stage-publish'));
      await waitFor(t, () => library.rpListing(doc.id) != null);
      final work = library.rpListing(doc.id)!;
      await tap(t, key('stage-open-shelf'));
      await tap(t, find.byKey(ValueKey(work.id)));
      await shot(t, '05-shelf');
      await tap(t, find.text('开始游玩').last);
      await waitFor(
        t,
        () =>
            providers.read(textStudioSubPageProvider) ==
                TextStudioSubPage.stories &&
            controller.state.activeStory?.stageRp == true,
      );
      await reachKeeper(t);
      await shot(t, '06-in-play');
      final first = controller.state.activeStory!;
      expect(first.timeline.origin, (work: work.id, edition: 1));
      expect(controller.state.activePersona?.name, '林深');
      expect(first.boardCards.length, 2);
      expect(first.actionDeck!.tabs.single.items.single.name, '对讲机');
      expect(
        first.blocks.first.stageVisualSnapshotAfter!.placements.single.exprId,
        'calm',
      );
      expect(first.initialBoardBlueprint, isEmpty);
      controller.upsertBoardCard(
        first.boardCards.last.copyWith(
          meters: const [
            TextStoryBoardMeter(label: 'SAN', value: 54, max: 100),
          ],
        ),
      );
      providers.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.games;
      await advance(t);
      await tap(t, find.byKey(ValueKey(work.id)));
      await tap(t, key('rp-new-run'));
      await waitFor(
        t,
        () =>
            providers.read(textStudioSubPageProvider) ==
                TextStudioSubPage.stories &&
            controller.state.activeStory?.id != first.id,
      );
      expect(
        controller.state.activeStory!.boardCards.last.meters.single.value,
        82,
      );
      expect(
        controller.state.stories
            .firstWhere((s) => s.id == first.id)
            .boardCards
            .last
            .meters
            .single
            .value,
        54,
      );
      await reachKeeper(t);
      await waitFor(t, () => !storage.saveStatus.value.saving);
      expect(storage.saveStatus.value.failed, isEmpty);
      await waitFor(
        t,
        () =>
            t
                .widgetList<RawImage>(find.byType(RawImage))
                .where((r) => r.image != null)
                .length >=
            2,
      );
      final disk = await t.runAsync(
        () => TextStudioStorageService(
          rootDirProvider: () async => temp,
        ).loadAll(),
      );
      expect(disk!.stories.where((v) => v.stageRp).length, 2);
      for (final saved in disk.stories.where((v) => v.stageRp)) {
        expect(disk.readingPrefs.plays(saved), isTrue);
        final mark = disk.readingPrefs.place(saved.id);
        expect(mark.matches(saved.blocks.first), isTrue);
        expect(mark.player, isTrue);
      }
      expect(disk.readingPrefs.stagePlaces.containsKey(trialId), isFalse);
      expect(
        disk.stories
            .firstWhere((s) => s.id == first.id)
            .boardCards
            .last
            .meters
            .single
            .value,
        54,
      );
      expect(
        disk.stories
            .firstWhere((s) => s.id == controller.state.activeStoryId)
            .boardCards
            .last
            .meters
            .single
            .value,
        82,
      );
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'no Pi model still allows saving, preview and publishing, with no lost draft',
    (t) async {
      officialOnly = true;
      await show(t, width: 1232);
      await t.enterText(find.byType(EditableText).first, '深夜，门外有雨声。');
      await advance(t);
      final saved = library.rpDrafts().single;
      await tap(t, key('stage-player'));
      expect(find.byType(TextStudioVisualSpritesLayer), findsOneWidget);
      await tap(t, key('stage-player'));
      await tap(t, key('stage-trial'));
      expect(key('stage-exit-trial'), findsNothing);
      final l = AppLocalizations.of(t.element(key('stage-trial')))!;
      expect(
        find.textContaining(l.textStudio_noThirdPartyModelsHint),
        findsOneWidget,
      );
      await tap(t, key('stage-publish'));
      await waitFor(t, () => library.rpListing(saved.id) != null);
      expect(
        library.rpEdition(library.rpListing(saved.id)!).script(),
        '深夜，门外有雨声。',
      );
      expect(controller.state.stories.where((s) => s.stageRp), isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'stage around the full-size breakpoint keeps both faces and text in view',
    (t) async {
      final doc = (await t.runAsync(sample))!;
      final actor = doc.actors.first;
      doc.actors.add(actor.copyWith(id: 'friend', name: '来客'));
      doc.openings.first.lines.add(
        RpBeat(
          text: '还没有。' * 32,
          cues: {'actor': 'friend', 'slot': 'rb', 'expr': 'calm'},
        ),
      );
      expect(library.saveRpDraft(doc, 1), 2);
      await show(t);
      await tap(t, key('stage-next'));
      await tap(t, key('stage-next'));
      for (final width in [1059, 1060, 1061]) {
        t.view.physicalSize = Size((width + 324).toDouble(), 900);
        await advance(t);
        final layer = find.byType(TextStudioVisualSpritesLayer);
        expect(t.getSize(layer).width, width.toDouble());
        expect(
          t.widget<TextStudioVisualSpritesLayer>(layer).snapshot.placements,
          hasLength(2),
        );
        await waitFor(
          t,
          () =>
              t
                  .widgetList<RawImage>(find.byType(RawImage))
                  .where((r) => r.image != null)
                  .length >=
              (width < 1060 ? 2 : 3),
        );
        await shot(t, '08-width-$width');
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('small and light editor reflows with all four tools', (t) async {
    await t.runAsync(sample);
    for (final lang in ['zh', 'en', 'ja', 'ko']) {
      await show(t, lang: lang, dark: false, width: 385);
      if (lang == 'zh') {
        await tap(t, key('stage-next'));
        await waitFor(
          t,
          () =>
              t
                  .widgetList<RawImage>(find.byType(RawImage))
                  .where((r) => r.image != null)
                  .length >=
              2,
        );
        await shot(t, '07-compact-stage');
      }
      await tap(t, key('stage-tools'));
      for (final page in ['cast', 'stage', 'panels', 'lines']) {
        await tap(t, key('stage-tab-$page'));
        expect(t.takeException(), isNull);
      }
      await shot(t, '07-compact-$lang');
      await tap(t, key('stage-hide'));
    }
    await t.pumpWidget(const SizedBox.shrink());
  });
}
