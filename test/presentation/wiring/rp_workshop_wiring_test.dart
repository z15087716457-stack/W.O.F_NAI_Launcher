import 'dart:io';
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
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_visual_stage.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/wiring/text_studio_wiring.dart';
import '../../fixtures/offline_text_window.dart';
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
    'new workshop starts with the stage, edits and restores text without a model turn',
    (t) async {
      await show(t);
      expect(find.byType(RpWorkshop), findsOneWidget);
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

  testWidgets(
    'stage, edit face, undo, trial, publish and start two independent plays',
    (t) async {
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
