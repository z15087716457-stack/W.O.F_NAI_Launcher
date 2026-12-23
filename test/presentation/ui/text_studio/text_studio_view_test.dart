import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/opening_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/presentation/ui/text_studio/stage_player.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_fixture.dart';
import 'package:nai_launcher/presentation/ui/text_studio/scene_forge_icon.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_engine_badge.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_soundscape_panel.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_visual_panel.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_visual_stage.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_widgets.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import '../nav/nav_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  TextStudioActions noopActions({
    void Function(String, StagePlace)? bookmark,
    void Function(String, TextStageAudioOp, {required bool isReplay})? audioCue,
    void Function(String, List<TextSoundAmbLayer>, TextSoundBgmState?)? mix,
    StoryWorldlineActions? worldline,
    StoryAttachmentActions? attachments,
    void Function(String, String)? onToggleStoryMountedPersona,
    void Function({String? storyId, String? groupId})? onImportLorebookScoped,
    VoidCallback? onRetrySave,
    ValueChanged<String>? onSubmit,
    VoidCallback? onToggleMode,
    ValueChanged<TextComposerMode>? onSetComposer,
    ValueChanged<TextGenerationParams>? onUpdateParams,
    void Function(TextStoryEngine engine, TextGenerationParams params)?
    onApplyPresetForEngine,
    void Function(TextScenarioTemplate template, {TextStoryEngine? engine})?
    onCreateFromScenario,
    void Function({
      String? id,
      required String name,
      required String description,
      required TextGenerationParams params,
      TextStoryEngine engine,
    })?
    onSaveCustomPreset,
    ValueChanged<TextReadingPrefs>? onUpdateReadingPrefs,
    VoidCallback? onRefreshSuggestions,
    ValueChanged<TextComposerMode?>? onRefreshSuggestionsForMode,
    void Function(String text, TextComposerMode mode)? onSendSceneAction,
    ValueChanged<TextStoryBoardCard>? onOpenSceneForge,
    void Function({TextStoryBoardCard? focusCard})? onOpenBoardAgent,
    VoidCallback? onCompactNow,
    ValueChanged<List<String>>? onReorderBoardCards,
    ValueChanged<String>? onRollbackBoardScene,
    VoidCallback? onToggleAgent,
    Future<TextScenarioTemplate?> Function()? onImportSillyTavernCard,
    VoidCallback? onImportSillyTavernPreset,
    void Function(String storyId, String? personaId)? onBindStoryPersona,
    void Function(String blockId, {String? title})? onForkStoryFromBlock,
    ValueChanged<TextRegexRule>? onUpsertRegexRule,
    void Function({
      String? storyId,
      String? groupId,
      required List<String> categories,
      Map<String, String>? categoryIcons,
      Map<String, String> renames,
      Set<String> deleted,
    })?
    onUpdateLorebookCategories,
    void Function({required String name, String? iconName})? onCreateFolder,
    void Function(
      String folderId, {
      String? name,
      String? iconName,
      bool clearIconName,
      bool? collapsed,
    })?
    onUpdateFolder,
    ValueChanged<String>? onDeleteFolder,
    void Function(String storyId, String? folderId)? onMoveStoryToFolder,
    void Function(String storyId, String groupId)? onToggleStoryLoreGroup,
    void Function(String blockId, String text)? onEditBlock,
    void Function(String blockId, String text)? onEditAndResendBlock,
    ValueChanged<String>? onUpdateSubtitle,
    VoidCallback? onSwitchToWritingPi,
  }) => TextStudioActions(
    worldline: worldline,
    onStageBookmark: bookmark,
    onStageAudioCue: audioCue,
    onStageMix: mix,
    onOpenWorkshop: () {},
    onOpenGames: () {},
    attachments: attachments,
    onToggleStoryMountedPersona: onToggleStoryMountedPersona,
    onImportLorebookScoped: onImportLorebookScoped,
    onRetrySave: onRetrySave,
    onSelectStory: (_) {},
    onCreateStory:
        ({required mode, required title, required opening, engine}) {},
    onCreateFromScenario: onCreateFromScenario ?? (_, {engine}) {},
    onDeleteStory: (_) {},
    onRenameStory: (_) {},
    onUpdateSubtitle: onUpdateSubtitle,
    onToggleStoryMode: onToggleMode ?? () {},
    onSelectModel: (_) {},
    onUpdateMemory: (_) {},
    onUpdateAuthorsNote: (_) {},
    onUpdateGenreTags: ({genre, tags}) {},
    onUpdateAdventureNotes: (_) {},
    onUpdateParams: onUpdateParams ?? (_) {},
    onApplyPresetForEngine: onApplyPresetForEngine,
    onSaveCustomPreset: onSaveCustomPreset,
    onUpdateReadingPrefs: onUpdateReadingPrefs ?? (_) {},
    onSetComposerMode: onSetComposer ?? (_) {},
    onCycleComposerMode: () {},
    onSubmitGenerate: onSubmit ?? (_) {},
    onStopGeneration: () {},
    onRetryLast: () {},
    onUndoLast: () {},
    onRewindToBlock: (_) {},
    onCycleBranch: (_, _) {},
    onEditBlock: onEditBlock ?? (_, _) {},
    onEditAndResendBlock: onEditAndResendBlock,
    onAttachImageToBlock: (_) {},
    onToggleIllusCollapsed: (_) {},
    onRemoveIllus: (_) {},
    onSendBlockToImageStudio: (_) {},
    onAddLorebook:
        ({required name, required keys, required content, storyId, groupId}) {},
    onUpdateLorebook: (_) {},
    onToggleLorebook: (_) {},
    onDeleteLorebook: (_) {},
    onImportStory: () {},
    onExportStory: () {},
    onImportLorebook: () {},
    onExportLorebook: () {},
    onDismissError: () {},
    onRefreshSuggestions: onRefreshSuggestions,
    onRefreshSuggestionsForMode: onRefreshSuggestionsForMode,
    onSendSceneAction: onSendSceneAction,
    onOpenSceneForge: onOpenSceneForge,
    onOpenBoardAgent: onOpenBoardAgent,
    onCompactNow: onCompactNow,
    onReorderBoardCards: onReorderBoardCards,
    onRollbackBoardScene: onRollbackBoardScene,
    onToggleAgent: onToggleAgent,
    onImportSillyTavernCard: onImportSillyTavernCard,
    onImportSillyTavernPreset: onImportSillyTavernPreset,
    onBindStoryPersona: onBindStoryPersona,
    onForkStoryFromBlock: onForkStoryFromBlock,
    onUpsertRegexRule: onUpsertRegexRule,
    onUpdateLorebookCategories: onUpdateLorebookCategories,
    onCreateFolder: onCreateFolder,
    onUpdateFolder: onUpdateFolder,
    onDeleteFolder: onDeleteFolder,
    onMoveStoryToFolder: onMoveStoryToFolder,
    onToggleStoryLoreGroup: onToggleStoryLoreGroup,
    onSwitchToWritingPi: onSwitchToWritingPi,
  );

  group('Stage navigation', () {
    final now = DateTime(2026);
    TextStoryBlock beat(String id, TextBlockSource source, String line) =>
        TextStoryBlock(
          id: id,
          source: source,
          branches: [line],
          createdAt: now,
        );
    final start = beat('deck', TextBlockSource.prompt, '<bgm id="wind"/>风又起了。');
    final mine = beat('player', TextBlockSource.doAction, '把信交给她。推开舱门。');
    final reply = beat(
      'salon',
      TextBlockSource.ai,
      '<bgm id="keys"/><sfx id="bell"/><say name="艾莉西亚">欢迎回来。</say>'
          '<bgm id="nocturne"/><sfx id="knock"/>琴声停了。',
    );
    final cue = beat(
      'lights',
      TextBlockSource.prompt,
      '<bgm id="wind"/><sfx id="bell"/>',
    );
    const model = TextModelOption(
      modelId: 'test',
      displayName: 'Pi',
      badge: '',
      subtitle: '',
      isOfficialNai: false,
    );
    const choose = TextAdventureSuggestion(
      curated: true,
      mode: TextComposerMode.doAction,
      text: '翻开琴谱',
    );
    late TextReadingPrefs prefs;
    late TextStory story;
    int mount = 0;
    final sent = <String>[], sounds = <String>[], music = <String?>[];
    Finder key(String s) => find.byKey(Key(s));
    StageCaption line(WidgetTester t) =>
        t.widget<StageCaption>(find.byType(StageCaption));
    setUp(() {
      sent.clear();
      sounds.clear();
      music.clear();
      story = TextStudioStorageService.buildDefaultStarterStories().first
          .copyWith(
            id: 'stage-nav',
            mode: TextStoryMode.adventure,
            engine: TextStoryEngine.thirdParty,
            blocks: [start],
            suggestions: const [choose],
          );
      prefs = const TextReadingPrefs(
        stageForNew: true,
        textRevealSpeed: TextRevealSpeed.instant,
      ).newSession(story);
    });
    Future<void> draw(
      WidgetTester t,
      List<TextStoryBlock> blocks, {
      bool busy = false,
      bool reopen = false,
      String? error,
    }) async {
      if (reopen) {
        mount++;
        prefs = TextReadingPrefs.fromJson(prefs.toJson());
      }
      story = story.copyWith(blocks: blocks);
      await t.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          home: Scaffold(
            body: TextStudioView(
              key: ValueKey(mount),
              data: TextStudioViewData(
                workbenchScope: TextStudioWorkbenchScope.adventureOnly,
                subPage: NavTextPage.stories,
                activeStory: story,
                stories: [story],
                lorebooks: const [],
                availableModels: const [model],
                activeModel: model,
                contextAssembly: null,
                readingPrefs: prefs,
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
                generating: busy,
                generationError: error,
              ),
              actions: noopActions(
                bookmark: (id, value) => prefs = prefs.withPlace(id, value),
                onSubmit: sent.add,
                onSendSceneAction: (text, mode) => sent.add(text),
                audioCue: (_, op, {required isReplay}) {
                  if (op is TextStageSfxOp) sounds.add(op.id);
                },
                mix: (_, layers, track) => music.add(track?.id),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      expect(t.takeException(), isNull);
    }

    Future<void> tap(WidgetTester t, String k) async {
      await t.tap(key(k));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1000));
    }

    Future<void> done(WidgetTester t) async {
      await t.pumpWidget(const SizedBox.shrink());
      expect(sent, isEmpty);
      expect(t.takeException(), isNull);
    }

    testWidgets(
      'restore a player page after the host commits without leaking its scene',
      (t) async {
        await draw(t, [start]);
        final route = [start, mine, reply];
        await draw(t, route, busy: true);
        expect(line(t).line.text, '把信交给她。');
        await tap(t, 'stage-advance');
        expect(line(t).line.text, '推开舱门。');
        expect(prefs.place(story.id).block, start.id);
        await draw(t, route);
        await draw(t, route, reopen: true);
        expect(line(t).line.text, '推开舱门。');
        expect(line(t).line.name, '你');
        expect(music.last, 'wind');
        expect(sounds, isEmpty);
        await tap(t, 'stage-advance');
        expect(line(t).line.text, '欢迎回来。');
        expect(sounds, ['bell_chime']);
        await draw(t, route, reopen: true);
        expect(line(t).line.text, '欢迎回来。');
        expect(sounds, ['bell_chime']);
        await done(t);
      },
    );
    testWidgets(
      'skip from player lands on choices without triggering the reply',
      (t) async {
        await draw(t, [start]);
        await draw(t, [start, mine, reply]);
        expect(line(t).line.text, '把信交给她。');
        await tap(t, 'stage-skip');
        expect(key('stage-choice-0').hitTestable(), findsOneWidget);
        expect(key('text-studio-composer-input'), findsOneWidget);
        expect(sounds, isEmpty);
        expect(music.last, 'nocturne');
        expect(prefs.place(story.id).player, isTrue);
        await draw(t, [start, mine, reply], reopen: true);
        expect(key('stage-choice-0').hitTestable(), findsOneWidget);
        expect(sounds, isEmpty);
        await done(t);
      },
    );
    testWidgets('one skip survives streaming text and waits for the decision', (
      t,
    ) async {
      await draw(t, [start]);
      await draw(t, [
        start,
        mine,
        reply.copyWith(branches: const ['']),
      ], busy: true);
      await tap(t, 'stage-skip');
      await draw(t, [
        start,
        mine,
        reply.copyWith(
          branches: const ['<sfx id="bell"/><say name="艾莉西亚">欢迎回来。</say>'],
        ),
      ], busy: true);
      expect(key('stage-choice-0'), findsNothing);
      expect(key('text-studio-composer-input'), findsNothing);
      expect(sounds, isEmpty);
      await draw(t, [start, mine, reply], busy: true);
      expect(key('stage-choice-0'), findsNothing);
      await draw(t, [start, mine, reply]);
      await t.pump(const Duration(seconds: 1));
      expect(key('stage-choice-0').hitTestable(), findsOneWidget);
      expect(sounds, isEmpty);
      expect(music.last, 'nocturne');
      await done(t);
    });

    testWidgets('reply edit or retry invalidates a saved player page', (
      t,
    ) async {
      await draw(t, [start]);
      await draw(t, [start, mine, reply]);
      final saved = prefs;
      expect(saved.place(story.id).block, mine.id);
      final revision = reply.copyWith(branches: const ['换一条航线。']);
      await draw(t, [start, mine, revision], reopen: true);
      expect(line(t).line.text, '换一条航线。');
      prefs = saved;
      await draw(t, [
        start,
        mine,
        reply.copyWith(
          branches: [reply.activeText, reply.activeText],
          branchIndex: 1,
        ),
      ], reopen: true);
      expect(line(t).line.text, '欢迎回来。');
      prefs = saved;
      await draw(t, [
        start,
        mine.copyWith(branches: const ['被改写的行动。']),
        reply,
      ], reopen: true);
      expect(line(t).line.text, '欢迎回来。');
      await done(t);
    });
    testWidgets(
      'skip while reading a partial host response consumes only this answer',
      (t) async {
        await draw(t, [start]);
        final partial = reply.copyWith(
          branches: const ['<say name="A">潮声。</say>'],
        );
        await draw(t, [start, partial], busy: true);
        expect(line(t).line.text, '潮声。');
        await tap(t, 'stage-skip');
        await draw(t, [start, reply], busy: true);
        expect(sounds, isEmpty);
        await draw(t, [start, reply]);
        await t.pump(const Duration(seconds: 1));
        expect(key('stage-choice-0').hitTestable(), findsOneWidget);
        expect(sounds, isEmpty);
        expect(music.last, 'nocturne');
        await done(t);
      },
    );
    testWidgets(
      'stop and rollback disarm a pending skip before the next action',
      (t) async {
        await draw(t, [start]);
        await tap(t, 'stage-skip');
        await draw(t, [
          start,
          mine,
          reply.copyWith(branches: const ['']),
        ], busy: true);
        await tap(t, 'stage-skip');
        await draw(t, [start]);
        expect(key('stage-choice-0').hitTestable(), findsOneWidget);
        await draw(t, [start, mine, reply]);
        expect(line(t).line.text, '把信交给她。');
        expect(sounds, isEmpty);
        await done(t);
      },
    );
    testWidgets('a failed skip never bypasses a rewritten response', (t) async {
      await draw(t, [start]);
      await draw(t, [start, mine, reply], busy: true);
      await tap(t, 'stage-skip');
      await draw(t, [start], error: 'Interrupted');
      expect(key('stage-choice-0'), findsNothing);
      await draw(t, [start, mine, reply], busy: true);
      await draw(t, [start, mine, reply]);
      expect(line(t).line.text, '把信交给她。');
      expect(sounds, isEmpty);
      await done(t);
    });
    testWidgets('review never enters an opening made only of cues', (t) async {
      await draw(t, [cue, reply]);
      expect(line(t).line.text, '欢迎回来。');
      expect(key('stage-previous'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump();
      expect(line(t).line.text, '欢迎回来。');
      await tap(t, 'stage-advance');
      expect(line(t).line.text, '琴声停了。');
      await done(t);
    });
    testWidgets(
      'review crosses silent blocks and can return from a silent tail',
      (t) async {
        await draw(t, [start, cue, reply]);
        await tap(t, 'stage-previous');
        expect(line(t).line.text, '风又起了。');
        expect(key('stage-previous'), findsNothing);
        await tap(t, 'stage-resume');
        expect(line(t).line.text, '欢迎回来。');
        await draw(t, [start, reply, cue], reopen: true);
        expect(key('stage-choice-0'), findsOneWidget);
        await tap(t, 'stage-previous');
        expect(line(t).line.text, '琴声停了。');
        await tap(t, 'stage-resume');
        expect(key('stage-choice-0').hitTestable(), findsOneWidget);
        expect(music.last, 'wind');
        expect(sounds, ['bell_chime']);
        await done(t);
      },
    );
  });

  testWidgets(
    'Gal stage full workbench: camera, sound, input and presentation roundtrip',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1160, 710);
      addTearDown(t.view.reset);
      for (final e in {
        'Noto Serif SC': 'NotoSerifSC',
        'Cormorant Garamond': 'CormorantGaramond',
      }.entries) {
        await (FontLoader(
          e.key,
        )..addFont(rootBundle.load('assets/fonts/${e.value}.ttf'))).load();
      }
      const model = TextModelOption(
        modelId: 'test',
        displayName: 'Pi',
        badge: '',
        subtitle: '',
        isOfficialNai: false,
      );
      const locations = [
        TextStageBackdropAsset(id: 'sea', name: '消失的海', fileName: 'outside'),
        TextStageBackdropAsset(id: 'cabin', name: '一等舱', fileName: 'inside'),
      ];
      const cast = [
        TextStageEntity(
          id: 'a',
          name: '艾莉西亚',
          defaultSlot: TextStageSlot.rb,
          variants: [TextStageSpriteVariant(id: 'calm', fileName: 'character')],
        ),
      ];
      final now = DateTime(2026);
      final b = TextStoryBlock(
        id: 'opening',
        source: TextBlockSource.prompt,
        createdAt: now,
        branches: const [
          '<bg id="sea"/><bgm id="wind"/><say name="艾莉西亚" id="a" slot="rb">「你看那盏红色的航标。海都干了一百年了，它还在随潮起伏。」</say>'
              '<sfx id="bell"/><say name="艾莉西亚" id="a">「听，船上又有人弹琴了。」</say>',
        ],
      );
      var story = TextStudioStorageService.buildDefaultStarterStories().first
          .copyWith(
            id: 'demo',
            title: '退潮之后',
            mode: TextStoryMode.adventure,
            engine: TextStoryEngine.thirdParty,
            stageEntities: cast,
            stageBackdrops: locations,
            blocks: [b],
            suggestions: const [
              TextAdventureSuggestion(
                mode: TextComposerMode.doAction,
                text: '循着琴声登船',
              ),
              TextAdventureSuggestion(
                mode: TextComposerMode.doAction,
                text: '走近那盏红色航标',
              ),
              TextAdventureSuggestion(
                mode: TextComposerMode.sayAction,
                text: '问她在这里等谁',
              ),
            ],
          );
      final music = <String?>[], sfx = <String>[], sent = <String>[];
      var prefs = const TextReadingPrefs(
        stageForNew: true,
        visualLivingMotion: false,
        textRevealSpeed: TextRevealSpeed.instant,
      ).newSession(story);
      var mode = TextComposerMode.doAction;
      late StateSetter paint;
      const boundary = Key('gal-capture');
      final images = <String, ImageProvider>{};
      final folder = Platform.environment['STAGE_CAPTURE_ASSETS'];
      if (folder != null) {
        for (final scene in ['outside', 'inside', 'character']) {
          images[scene] = MemoryImage(
            File('$folder/$scene.png').readAsBytesSync(),
          );
        }
      }
      var busy = false;
      var epoch = 0;
      final app = RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(
            AppStyle.geist,
            Brightness.dark,
          ).copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) {
                paint = update;
                return TextStudioView(
                  key: ValueKey(epoch),
                  data: TextStudioViewData(
                    workbenchScope: TextStudioWorkbenchScope.adventureOnly,
                    subPage: NavTextPage.stories,
                    activeStory: story,
                    stories: [story],
                    lorebooks: const [],
                    availableModels: const [model],
                    activeModel: model,
                    contextAssembly: null,
                    readingPrefs: prefs,
                    composerMode: mode,
                    scenarios: const [],
                    generating: busy,
                    visualImageResolver: (_, name) =>
                        images[name] ??
                        const AssetImage('assets/works/radio.png'),
                  ),
                  actions: noopActions(
                    onUpdateReadingPrefs: (v) => update(() => prefs = v),
                    onSetComposer: (v) => update(() => mode = v),
                    onSubmit: (text) => sent.add(text),
                    onSendSceneAction: (text, mode) =>
                        sent.add('${mode.name}:$text'),
                    bookmark: (id, place) =>
                        update(() => prefs = prefs.withPlace(id, place)),
                    mix: (_, layers, bgm) => music.add(bgm?.id),
                    audioCue: (_, op, {required isReplay}) {
                      if (op is TextStageSfxOp) sfx.add(op.id);
                    },
                  ),
                );
              },
            ),
          ),
        ),
      );
      Finder k(String s) => find.byKey(Key(s));
      StageIllustration scene() =>
          t.widget<StageIllustration>(find.byType(StageIllustration));
      Future<void> pump([int ms = 0]) async {
        await t.pump();
        await t.pump(Duration(milliseconds: ms));
        await t.pump();
        expect(t.takeException(), isNull);
      }

      Future<void> shot(String name) async {
        if (folder == null) return;
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 190)),
        );
        await pump();
        await captureUiuxRegion(
          t,
          find.byKey(boundary),
          name,
          Offset.zero & t.view.physicalSize,
        );
      }

      Future<void> advance() async {
        await t.tapAt(t.getCenter(k('stage-advance')));
        await pump(410);
      }

      await t.pumpWidget(app);
      await pump(800);
      expect(scene().visual.bgId, 'sea');
      expect(scene().visual.placements.single.slot, TextStageSlot.rb);
      expect(music.last, 'wind');
      expect(sfx, isEmpty);
      expect(k('text-studio-composer-input'), findsNothing);
      await shot('gal-read');
      final pointer = await t.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer();
      final autoAt = t.getCenter(k('stage-auto'));
      expect(k('stage-clean').hitTestable(), findsNothing);
      await pointer.moveTo(autoAt);
      await pump(180);
      expect(k('stage-clean').hitTestable(), findsOneWidget);
      expect(autoAt, t.getCenter(k('stage-auto')));
      await shot('gal-tools');
      await pointer.removePointer();
      await pump(200);
      StageCaption current() =>
          t.widget<StageCaption>(find.byType(StageCaption));
      final book = k('stage-log');
      Future<void> openLog() async {
        await t.sendEventToBinding(
          PointerScrollEvent(
            position: t.getCenter(k('stage-advance')),
            scrollDelta: const Offset(0, -48),
          ),
        );
        await pump(300);
        expect(book, findsOneWidget);
      }

      await t.tap(k('stage-auto'));
      await pump();
      await openLog();
      await pump(10000);
      expect(find.textContaining('那盏红色的航标'), findsOneWidget);
      expect(find.textContaining('又有人弹琴'), findsNothing);
      expect(sfx, isEmpty);
      await t.tap(k('stage-log-close'));
      await pump();
      await t.sendKeyEvent(LogicalKeyboardKey.keyA);
      await pump(10000);
      expect(sfx, isEmpty);
      await t.tapAt(
        t.getCenter(k('stage-advance')),
        buttons: kSecondaryMouseButton,
      );
      await pump(460);
      expect(k('stage-restore'), findsOneWidget);
      expect(find.byType(StageCaption), findsNothing);
      expect(find.text('Aa'), findsNothing);
      expect(find.text('消失的海'), findsNothing);
      await shot('gal-clean');
      await t.tap(k('stage-restore'));
      await pump(250);
      expect(find.byType(StageCaption), findsOneWidget);
      expect(sfx, isEmpty);
      await advance();
      expect(sfx, ['bell_chime']);
      expect(prefs.place('demo').offset, greaterThan(0));
      paint(() => epoch++);
      await pump(700);
      expect(sfx, ['bell_chime']);
      expect(
        t.widget<StageCaption>(find.byType(StageCaption)).line.text,
        contains('弹琴'),
      );
      await advance();
      expect(k('stage-choice-1').hitTestable(), findsNothing);
      expect(k('text-studio-composer-input').hitTestable(), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.digit2);
      expect(sent, isEmpty);
      await shot('gal-switch');
      await pump(650);
      expect(k('stage-choice-1'), findsOneWidget);
      expect(k('text-studio-composer-input'), findsOneWidget);
      expect(k('text-studio-suggestions-header'), findsNothing);
      await shot('gal-choice');
      await t.tap(k('stage-previous'));
      await pump(440);
      expect(sfx, ['bell_chime']);
      expect(k('stage-choice-1'), findsNothing);
      await t.tap(k('stage-resume'));
      await pump(980);
      for (final width in [700.0, 392.0, 320.0]) {
        t.view.physicalSize = Size(width, 635);
        await pump(780);
        expect(scene().visual.bgId, 'sea');
        expect(scene().visual.placements.single.entityId, 'a');
        expect(k('stage-choice-1'), findsOneWidget);
        await shot('gal-${width.toInt()}');
      }
      t.view.physicalSize = const Size(1160, 710);
      await pump(810);
      final input = k('text-studio-composer-input');
      paint(
        () => story = story.copyWith(
          pendingRollCheck: TextPendingRollCheck(
            id: 'r1',
            label: '听辨',
            expr: '1d20',
            dc: 10,
            createdAt: now,
          ),
        ),
      );
      await pump(500);
      expect(k('stage-choice-1'), findsNothing);
      expect(find.textContaining('听辨'), findsWidgets);
      await shot('gal-roll');
      paint(() {
        story = story.copyWith(clearPendingRollCheck: true);
        prefs = prefs.copyWith(showSuggestions: false);
      });
      await pump();
      expect(k('stage-choice-1'), findsNothing);
      expect(input, findsOneWidget);
      final original = story.suggestions;
      paint(
        () => story = story.copyWith(
          suggestions: [
            ...original,
            const TextAdventureSuggestion(
              mode: TextComposerMode.sayAction,
              text: '「你在等谁？」',
              curated: true,
            ),
          ],
        ),
      );
      await pump();
      expect(find.text('「你在等谁？」'), findsOneWidget);
      expect(k('stage-choice-1'), findsNothing);
      paint(() => prefs = prefs.copyWith(showSuggestions: true));
      await pump();
      expect(find.text('「你在等谁？」'), findsOneWidget);
      expect(k('stage-choice-1'), findsNothing);
      paint(() => story = story.copyWith(suggestions: original));
      await pump();
      await t.enterText(input, '把船票交给她');
      await pump(320);
      await pump(300);
      expect(k('stage-choice-1').hitTestable(), findsNothing);
      await shot('gal-edit');
      for (final key in [
        LogicalKeyboardKey.keyH,
        LogicalKeyboardKey.keyL,
        LogicalKeyboardKey.keyA,
      ]) {
        await t.sendKeyEvent(key);
      }
      await pump();
      expect(book, findsNothing);
      expect(k('stage-restore'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await pump(340);
      expect(k('stage-choice-1').hitTestable(), findsOneWidget);
      await t.tap(find.text('Aa'));
      await pump(400);
      await t.tap(find.text('传统对话'));
      await pump(450);
      expect(find.byType(StagePlayer), findsNothing);
      expect(t.widget<TextField>(input).controller!.text, '把船票交给她');
      await t.tap(find.text('舞台演出'));
      await pump(450);
      await t.tapAt(const Offset(100, 300));
      await pump(350);
      expect(find.byType(StagePlayer), findsOneWidget);
      expect(t.widget<TextField>(input).controller!.text, '把船票交给她');
      await t.tap(k('stage-choice-2'));
      await pump();
      expect(sent, isEmpty);
      expect(find.text('加入草稿'), findsOneWidget);
      await t.tap(find.text('取消'));
      await pump(350);
      await t.enterText(input, '');
      await pump(350);
      await t.tap(k('stage-choice-1'));
      await t.tap(k('stage-choice-1'));
      await pump(350);
      expect(sent, ['doAction:走近那盏红色航标']);
      final reply = TextStoryBlock(
        id: 'reply',
        source: TextBlockSource.ai,
        createdAt: now,
        branches: const [
          '<bg id="cabin"/><bgm id="nocturne"/><say name="艾莉西亚" id="a" slot="lb" flip="true">还差最后一个音。</say>',
        ],
      );
      paint(() {
        busy = true;
        story = story.copyWith(
          blocks: [
            b,
            reply.copyWith(
              branches: ['<bg id="cabin"/><say name="艾莉西亚">还差最后一个'],
            ),
          ],
        );
      });
      await pump(260);
      expect(k('stage-choice-0'), findsNothing);
      expect(
        scene().visual.bgId,
        'sea',
        reason: 'an incomplete stream must not replace the previous scene',
      );
      paint(() {
        story = story.copyWith(blocks: [b, reply]);
        busy = false;
      });
      await pump(950);
      expect(scene().visual.bgId, 'cabin');
      expect(music.last, 'nocturne');
      await shot('gal-cabin');
      await advance();
      await pump(900);
      await t.enterText(input, '把失落的琴谱放在琴架上');
      await pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await pump();
      expect(sent.last, '把失落的琴谱放在琴架上');
      expect(sent, hasLength(2));

      // A fast answer may arrive with the user's turn. Never skip the player
      // or show the new camera before the player's line is read.
      final mine = TextStoryBlock(
        id: 'player',
        source: TextBlockSource.doAction,
        createdAt: now,
        branches: [sent.last],
      );
      final private = TextStoryBlock(
        id: 'private',
        source: TextBlockSource.oocAi,
        createdAt: now,
        branches: const ['幕后保密信息'],
      );
      final next = TextStoryBlock(
        id: 'reply2',
        source: TextBlockSource.ai,
        createdAt: now,
        branches: const [
          '<bg id="sea"/><say name="艾莉西亚" id="a">琴声回来了。你听到了吗？</say>',
        ],
      );
      final cgPath = folder == null
          ? 'assets/works/hall.png'
          : '$folder/outside.png';
      await t.runAsync(
        () => precacheImage(
          FileImage(File(cgPath)),
          t.element(find.byType(StagePlayer)),
        ),
      );
      paint(() {
        busy = true;
        story = story.copyWith(blocks: [b, reply, private, mine, next]);
        story = story.copyWith(
          timeline: story.timeline.withAlbum(
            story.timeline.album.write(
              story.artPoint(next),
              StoryArtPage(adopted: [cgPath], title: '海市蜃楼'),
            ),
          ),
        );
      });
      await pump(510);
      expect(current().line.text, sent.last);
      expect(current().line.name, '你');
      expect(scene().visual.bgId, 'cabin');
      expect(k('stage-cg-image'), findsNothing);
      await shot('gal-player');
      paint(() => busy = false);
      await pump(180);
      expect(current().line.text, sent.last);
      await t.sendKeyEvent(LogicalKeyboardKey.keyA);
      await pump(1500);
      expect(current().line.text, sent.last);
      await pump(800);
      expect(current().line.text, '琴声回来了。');
      expect(scene().visual.bgId, 'sea');
      await pump(470);
      expect(k('stage-cg-image'), findsOneWidget);
      bool runningBehindCg() => TickerMode.valuesOf(
        t.element(find.byType(TextStudioVisualSpritesLayer)),
      ).enabled;
      expect(runningBehindCg(), isFalse);
      await shot('gal-cg');
      await openLog();
      expect(find.text(sent.last), findsOneWidget);
      expect(find.text('琴声回来了。'), findsOneWidget);
      expect(find.textContaining('你听到了吗'), findsNothing);
      expect(find.textContaining('幕后保密信息'), findsNothing);
      await shot('gal-log');
      await pump(8000);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await pump(40);
      expect(book, findsNothing);
      expect(current().line.text, '琴声回来了。');
      await t.tap(k('stage-picture'));
      await pump(600);
      expect(k('stage-cg-image'), findsNothing);
      expect(runningBehindCg(), isTrue);
      await pump(2100);
      expect(current().line.text, '你听到了吗？');
      await pump(3000);
      await pump(950);
      expect(input, findsOneWidget);
      expect(k('stage-choice-0').hitTestable(), findsOneWidget);
      await pump(10000);
      expect(sent, hasLength(2));
      await t.tap(k('stage-previous'));
      await pump();
      await t.tap(k('stage-previous'));
      await pump();
      await t.tap(k('stage-previous'));
      await pump();
      expect(current().line.text, sent.last);
      expect(current().line.name, '你');
      await t.tap(k('stage-resume'));
      await pump(1000);
      expect(input, findsOneWidget);
      expect(sfx, ['bell_chime']);
      await t.sendKeyEvent(LogicalKeyboardKey.keyH);
      await pump();
      expect(k('stage-restore'), findsOneWidget);
      expect(input, findsNothing);
      expect(k('stage-choice-0'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.digit1);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await pump();
      expect(input, findsOneWidget);
      expect(sent, hasLength(2));

      // A new blank story begins at the composer. An incomplete or stopped
      // first turn must never pick a choice or show an empty caption.
      paint(() {
        prefs = prefs.copyWith(textRevealSpeed: TextRevealSpeed.slow);
        story = story.copyWith(
          blocks: const [],
          suggestions: const [],
          stageEntities: const [],
          stageBackdrops: const [],
        );
        busy = true;
      });
      await pump(80);
      expect(find.byType(StageCaption), findsNothing);
      expect(input, findsNothing);
      paint(() => busy = false);
      await pump(200);
      expect(input, findsOneWidget);
      paint(
        () => story = story.copyWith(
          blocks: [
            b.copyWith(branches: const ['甲板上还有一张被风吹干的船票。有人在等你。']),
          ],
        ),
      );
      await pump(5);
      expect(current().shown, lessThan(current().line.length));
      final visible = current().shown;
      await openLog();
      expect(find.textContaining('被风吹干的船票'), findsNothing);
      await t.tap(k('stage-log-close'));
      await pump();
      expect(current().shown, visible);
      await advance();
      expect(current().shown, current().line.length);
      expect(current().line.text, contains('甲板'));
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await pump(10);
      expect(current().line.text, '有人在等你。');
      await t.tap(k('stage-auto'));
      await pump(50);
      await t.sendKeyEvent(LogicalKeyboardKey.keyH);
      await pump(15000);
      expect(k('stage-restore'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.keyH);
      await pump();
      expect(current().line.text, '有人在等你。');
      await t.tap(k('stage-skip'));
      await pump(980);
      expect(input, findsOneWidget);
      expect(k('stage-choice-0'), findsNothing);
      expect(sent, hasLength(2));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );

  testWidgets(
    'RP worldline previews, compares, marks and only resumes on confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final entry in const {
        'Noto Serif SC': 'NotoSerifSC',
        'Cormorant Garamond': 'CormorantGaramond',
      }.entries) {
        await (FontLoader(
          entry.key,
        )..addFont(rootBundle.load('assets/fonts/${entry.value}.ttf'))).load();
      }
      var minute = 0;
      TextStoryBlock line(
        TextBlockSource source,
        String text, {
        String? picture,
      }) {
        final id = 'point-${++minute}';
        return TextStoryBlock(
          id: id,
          source: source,
          branches: [text],
          illustration: picture == null
              ? null
              : TextSceneIllustration(
                  title: picture,
                  imagePath: File(
                    'assets/channel_thumbs/searail.webp',
                  ).absolute.path,
                ),
          branchPiEntryIds: source == TextBlockSource.ai
              ? ['pi-$id']
              : const [],
          createdAt: DateTime(2026, 12, 13, 19, 40 + minute),
        );
      }

      const prompt = '黄昏时，末班列车驶进雾里。';
      final origin = line(TextBlockSource.prompt, prompt);
      final lighthouse = line(TextBlockSource.ai, '潮水漫过铁轨。远处，灯塔亮了两次。');
      var s = TextStudioStorageService.buildDefaultStarterStories().first
          .copyWith(
            id: 'dusk',
            title: '暮色渡口',
            mode: TextStoryMode.adventure,
            engine: TextStoryEngine.thirdParty,
            providerId: 'deepseek',
            modelId: 'deepseek-chat',
            blocks: [
              origin,
              line(TextBlockSource.doAction, '沿着铁轨向海边走'),
              lighthouse,
            ],
          );
      s = s.copyWith(
        timeline: s.timeline.capture(s, []).mark(lighthouse, '灯塔的信号'),
      );
      const train = '她站在车站的另一头，手里捏着两张旧车票。';
      final other = line(TextBlockSource.doAction, '回到车站');
      final station = line(TextBlockSource.ai, train, picture: '海岸线 · 黄昏');
      s = s.copyWith(blocks: [...s.blocks, other, station]);
      s = s.timeline.capture(s, []).restore(s, lighthouse)!.story;
      s = s.copyWith(
        blocks: [
          ...s.blocks,
          line(TextBlockSource.doAction, '在海边等下一班船'),
          line(TextBlockSource.ai, '海水退了，留下半枚锈蚀的铜币。船还没来。'),
        ],
      );
      s = s.copyWith(timeline: s.timeline.capture(s, []));
      const model = TextModelOption(
        modelId: 'deepseek-chat',
        displayName: 'DeepSeek',
        badge: 'DeepSeek',
        subtitle: 'Third Party',
        isOfficialNai: false,
        providerId: 'deepseek',
      );
      final paused = <bool>[], moves = <String>[], marks = <String>[];
      const frame = Key('rp-frame');
      final selected = <String>[];
      Future<void> showStory(TextStory s, {bool standard = false}) =>
          tester.pumpWidget(
            RepaintBoundary(
              key: frame,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: const Locale('zh'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: true),
                  child: child!,
                ),
                home: Scaffold(
                  body: TextStudioView(
                    data: TextStudioViewData(
                      subPage: NavTextPage.stories,
                      stories: standard
                          ? [
                              s,
                              if (s.id != 'dusk')
                                s.copyWith(
                                  id: 'ferry',
                                  title: '暮色渡口',
                                  subtitle: '灯塔的信号',
                                ),
                            ]
                          : [s],
                      workbenchScope: standard
                          ? TextStudioWorkbenchScope.adventureOnly
                          : TextStudioWorkbenchScope.all,
                      activeStory: s,
                      lorebooks: const [],
                      availableModels: const [model],
                      activeModel: model,
                      personas: [
                        TextPersona(
                          id: 'ferry',
                          name: '林舟',
                          createdAt: origin.createdAt,
                          updatedAt: origin.createdAt,
                        ),
                      ],
                      lorebookGroups: [
                        TextLorebookGroup(
                          id: 'port',
                          name: '北岸记事',
                          createdAt: origin.createdAt,
                        ),
                      ],
                      contextAssembly: null,
                      readingPrefs: const TextReadingPrefs(),
                      composerMode: TextComposerMode.doAction,
                      scenarios: TextStudioStorageService.builtInScenarios,
                    ),
                    actions: noopActions(
                      onBindStoryPersona: (id, p) => selected.add('lead-$p'),
                      onToggleStoryMountedPersona: (id, p) => selected.add(p),
                      onToggleStoryLoreGroup: (id, g) => selected.add(g),
                      onImportLorebookScoped: ({storyId, groupId}) =>
                          selected.add(storyId!),
                      attachments: (
                        pick: () async => const [
                          WritingAttachment.document('车票.txt', '北岸'),
                        ],
                        submit: (id, text, files) async {
                          selected.add('$id/$text/${files.single.name}');
                          return true;
                        },
                      ),
                      worldline: (
                        viewing: paused.add,
                        mark: (id, point, note, {bool route = false}) =>
                            marks.add(note),
                        resume: (id, point) async {
                          moves.add(point.id);
                          return moves.length == 2;
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Future<void> shot(String name) async {
        bool ready() => tester
            .widgetList<RawImage>(find.byType(RawImage))
            .every((image) => image.image != null);
        for (var i = 0; i < 100 && !ready(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        if (name == 'rp-compare' || name == 'rp-album') {
          expect(find.byType(RawImage), findsWidgets);
          expect(ready(), isTrue);
        }
        await tester.pumpAndSettle();
        await captureUiuxRegion(
          tester,
          find.byKey(frame),
          name,
          Offset.zero & tester.view.physicalSize,
        );
      }

      await tester.pumpAndSettle();
      final empty = s.copyWith(blocks: [], timeline: const TextWorldline());
      await showStory(empty);
      await tester.pumpAndSettle();
      final cast = find.byKey(const Key('rp-open-cast'));
      final lore = find.byKey(const Key('rp-open-lore'));
      final addFile = find.byKey(const Key('rp-attach'));
      BoxDecoration attachmentStyle() =>
          tester
                  .widget<Container>(
                    find
                        .descendant(
                          of: addFile,
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration;
      final buttonRect = tester.getRect(addFile);
      final castRect = tester.getRect(cast);
      expect(buttonRect.size, const Size.square(30));
      expect(attachmentStyle().border, isNull);
      expect(attachmentStyle().color, isNull);
      await shot('rp-attach-idle');
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(location: buttonRect.center);
      await tester.pumpAndSettle();
      expect(attachmentStyle().color, isNotNull);
      expect(tester.getRect(cast), castRect);
      await shot('rp-attach-hover');
      await pointer.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(attachmentStyle().color, isNull);
      await pointer.removePointer();
      await tap(addFile);
      await tap(find.text('车票.txt'));
      expect(find.text('车票.txt'), findsNothing);
      await tap(addFile);
      final input = find.descendant(
        of: find.byKey(const Key('text-studio-composer-input')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(input, '车票草稿');
      await showStory(empty.copyWith(id: 'different'));
      await tester.pumpAndSettle();
      expect(find.text('车票草稿'), findsNothing);
      expect(find.text('车票.txt'), findsNothing);
      await showStory(empty);
      await tester.pumpAndSettle();
      expect(find.text('车票草稿'), findsOneWidget);
      expect(find.text('车票.txt'), findsOneWidget);
      await tester.enterText(input, '');
      await tap(cast);
      await tap(find.text('林舟').last);
      await tester.tapAt(const Offset(500, 150));
      await tester.pumpAndSettle();
      await tap(lore);
      await shot('rp-opening');
      await tap(find.text('北岸记事').last);
      await tap(find.text('导入 .lorebook').last);
      expect(selected, ['ferry', 'port', 'dusk']);
      await showStory(s);
      await tester.pumpAndSettle();
      expect(cast, findsNothing);
      expect(lore, findsNothing);
      expect(addFile, findsNothing);
      await tap(find.text('车票.txt'));
      await tap(find.byKey(const Key('rp-more')));
      await tap(find.text('添加图片或文件').last);
      await shot('rp-attachments');
      await tap(find.byKey(const Key('text-studio-generate-btn')));
      expect(selected.last, 'dusk//车票.txt');
      expect(find.text('车票.txt'), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final jump = find.byKey(ValueKey('rp-point-${lighthouse.id}'));
      await mouse.moveTo(
        tester.getCenter(
          find.byKey(Key('text-studio-block-surface-${lighthouse.id}')),
        ),
      );
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(jump));
      await tester.pumpAndSettle();
      await mouse.down(tester.getCenter(jump));
      await mouse.up();
      await tester.pumpAndSettle();
      await shot('rp-point');
      expect(paused, [true]);
      expect(
        find.byKey(ValueKey('memo-${TextWorldline.key(lighthouse)}')),
        findsOneWidget,
      );
      await tap(find.byTooltip('当前进度'));
      expect(
        find.byKey(ValueKey('memo-${TextWorldline.key(s.blocks.last)}')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(paused, [true, false]);
      expect(moves, isEmpty);
      paused.clear();
      await tap(find.byKey(const Key('rp-worldline')));
      expect(paused, [true]);
      await tap(find.byTooltip('缩小'));
      await tap(find.byTooltip('定位所选位置'));
      await tap(find.byTooltip('星轨外观'));
      await tap(find.byKey(const ValueKey('orbit-up')));
      await shot('rp-orbit-style');
      await tap(find.text('取消'));
      await tap(find.byTooltip('折叠连续经历'));
      await tap(find.byTooltip('展开全部'));
      await tap(find.byTooltip('路线列表'));
      await tap(find.byTooltip('星轨'));
      expect(moves, isEmpty);
      await tap(find.byTooltip('仅看标记'));
      expect(find.text(train), findsNothing);
      await tap(find.byTooltip('全部记录'));
      final search = find.descendant(
        of: find.byKey(const Key('rp-search')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(search, '灯塔的信号');
      await tester.pumpAndSettle();
      expect(find.text(train), findsNothing);
      expect(find.text(lighthouse.activeText), findsWidgets);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      await tap(find.text(prompt).last);
      expect(find.text('仅可回看'), findsOneWidget);
      await tap(find.text(lighthouse.activeText).last);
      await shot('rp-tree');
      await tap(find.text('对照'));
      await tap(find.text(train).first);
      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey('memo-${TextWorldline.key(station)}')),
          matching: find.byType(EditableText),
        ),
        '回程票',
      );
      await tester.pumpAndSettle();
      await shot('rp-compare');
      await tap(find.byTooltip('画册'));
      await shot('rp-album');
      await tap(find.text('海岸线 · 黄昏').first);
      expect(
        find.byKey(ValueKey('memo-${TextWorldline.key(station)}')),
        findsOneWidget,
      );
      expect(moves, isEmpty);
      await tap(find.text('从这里继续'));
      expect(find.text('无法恢复此处的会话，原进度已保留。'), findsOneWidget);
      expect(paused, [true]);
      tester.view.physicalSize = const Size(390, 814);
      await tester.pumpAndSettle();
      await shot('rp-compact');
      await tap(find.text('从这里继续'));
      expect(paused, [true, false]);
      expect(moves, [station.id, station.id]);
      expect(marks, ['回程票']);
      final fresh = empty.copyWith(id: 'start', title: '新的冒险');
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.physicalSize = const Size(1392, 900);
      await showStory(fresh, standard: true);
      await shot('rp-standard');
      expect(find.byKey(const Key('rp-intro')), findsOneWidget);
      expect(find.byKey(const Key('rp-mark')), findsNothing);
      await tap(find.text('明日船票'));
      expect(find.textContaining('一张明天的船票'), findsOneWidget);
      await tester.enterText(input, '');
      tester.view.physicalSize = const Size(385, 690);
      await shot('rp-standard-385');
      await tap(find.byKey(const Key('rp-more')));
      await shot('rp-standard-menu');
      await tester.tapAt(const Offset(20, 395));
      await tester.pumpAndSettle();
      await showStory(s, standard: true);
      await shot('rp-standard-small');
      expect(cast, findsNothing);
      expect(lore, findsNothing);
      for (final width in [620.0, 810.0, 1090.0, 1190.0, 1392.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await shot('rp-standard-play');
      await tap(find.byKey(const Key('rp-mark')));
      expect(marks.last, isNotEmpty);
      await tap(find.byKey(const Key('rp-inspector')));
      await shot('rp-standard-both');
      expect(find.text('游戏工坊'), findsOneWidget);
      await tap(find.byKey(const Key('rp-archives')));
      await shot('rp-standard-side');
      await tap(find.byKey(const Key('rp-pick-lead')));
      await tap(find.text('林舟').last);
      expect(selected.last, 'lead-ferry');
    },
  );

  testWidgets(
    'TextStudioView renders Adventure workbench and submits Do turn',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stories = TextStudioStorageService.buildDefaultStarterStories();
      final tpStory = stories.first.copyWith(
        engine: TextStoryEngine.thirdParty,
        providerId: 'deepseek',
        modelId: 'deepseek-chat',
        suggestions: const [
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '提灯探查井底',
            text: '提着煤油灯凑近铁栅门，辨认下方台阶与松木焦味的源头',
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.sayAction,
            label: '警觉喝问',
            text: '下面是什么人？立刻把灯亮出来！',
          ),
        ],
      );
      final lore = TextStudioStorageService.buildDefaultStarterLorebooks();
      const model = TextModelOption(
        modelId: 'deepseek-chat',
        displayName: 'DeepSeek',
        badge: 'DeepSeek',
        subtitle: 'Third Party',
        isOfficialNai: false,
        providerId: 'deepseek',
      );

      final status = ValueNotifier((saving: false, failed: ''));
      addTearDown(status.dispose);
      String? submitted;
      var retried = false;
      var modeToggled = false;
      var suggestionsRefreshed = false;
      TextComposerMode? setComposerMode;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                saveStatus: status,
                subPage: NavTextPage.stories,
                stories: [tpStory, ...stories.skip(1)],
                activeStory: tpStory,
                lorebooks: lore,
                availableModels: const [model],
                activeModel: model,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: TextStudioStorageService.builtInScenarios,
              ),
              actions: noopActions(
                onRetrySave: () => retried = true,
                onSubmit: (v) => submitted = v,
                onToggleMode: () => modeToggled = true,
                onSetComposer: (m) => setComposerMode = m,
                onRefreshSuggestions: () => suggestionsRefreshed = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('text-studio-workbench')), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-story-sidebar')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('text-studio-inspector')), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-model-capsule')),
        findsOneWidget,
      );

      // 顶栏右侧工具组必须严格贴紧中栏右边缘（距右侧栏分割线 12px）
      final inspectorLeft = tester
          .getTopLeft(find.byKey(const Key('text-studio-inspector')))
          .dx;
      final rightDockRect = tester.getRect(
        find
            .ancestor(
              of: find.byIcon(Icons.dock_outlined),
              matching: find.byType(MouseRegion),
            )
            .first,
      );
      expect(inspectorLeft - rightDockRect.right, closeTo(12.0, 1.0));

      // B10-5：行动模式下仅渲染行动建议，对话建议隔离不混排；点击填入输入框且不直接提交
      expect(find.text('提灯探查井底'), findsOneWidget);
      expect(find.text('警觉喝问'), findsNothing);
      await tester.tap(find.text('提灯探查井底'));
      await tester.pump();
      expect(setComposerMode, TextComposerMode.doAction);
      expect(submitted, isNull);
      final composerField = tester.widget<TextField>(
        find.byKey(const Key('text-studio-composer-input')),
      );
      expect(composerField.controller?.text, isNotEmpty);
      await tester.tap(
        find.byKey(const Key('text-studio-refresh-suggestions')),
      );
      await tester.pump();
      expect(suggestionsRefreshed, isTrue);

      await tester.enterText(
        find.byKey(const Key('text-studio-composer-input')),
        '举起煤油灯照向井底',
      );
      await tester.tap(find.byKey(const Key('text-studio-generate-btn')));
      await tester.pump();
      expect(submitted, '举起煤油灯照向井底');

      await tester.tap(find.byKey(const Key('text-studio-mode-pill')));
      await tester.pump();
      expect(modeToggled, isTrue);
      status.value = (saving: true, failed: '');
      await tester.pump();
      expect(find.text('正在保存…'), findsOneWidget);
      status.value = (saving: false, failed: 'prefs.json');
      await tester.pump();
      expect(find.text('未保存'), findsOneWidget);
      tester.view.physicalSize = const Size(752, 600);
      await tester.pumpAndSettle();
      final retry = find.byKey(const Key('text-retry-save'));
      final l = AppLocalizations.of(tester.element(retry))!;
      expect(
        find.byTooltip('${l.textStudio_writeFailed}\nprefs.json'),
        findsOneWidget,
      );
      await tester.tap(retry);
      expect(retried, isTrue);
      expect(find.byKey(const Key('text-studio-inspector')), findsNothing);
      await tester.tap(find.byIcon(Icons.dock_outlined));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('text-studio-inspector')), findsOneWidget);
      expect(find.byKey(const Key('text-studio-story-sidebar')), findsNothing);
      await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-story-sidebar')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('model picker uses English reasoning labels in Chinese UI', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final stories = [
      TextStudioStorageService.buildDefaultStarterStories().first.copyWith(
        engine: TextStoryEngine.thirdParty,
        modelId: 'test-reasoner',
        providerId: 'test-provider',
      ),
    ];
    const model = TextModelOption(
      modelId: 'test-reasoner',
      displayName: 'Test reasoner',
      badge: 'Test',
      subtitle: 'https://example.test/v1',
      isOfficialNai: false,
      providerId: 'test-provider',
      availableReasoningEfforts: [
        'off',
        'on',
        'minimal',
        'low',
        'medium',
        'high',
        'xhigh',
        'max',
      ],
    );
    String? selectedEffort;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: TextStudioView(
            data: TextStudioViewData(
              subPage: NavTextPage.stories,
              stories: stories,
              activeStory: stories.first,
              lorebooks: const [],
              availableModels: const [model],
              activeModel: model,
              contextAssembly: null,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [],
            ),
            actions: noopActions(
              onUpdateParams: (params) =>
                  selectedEffort = params.reasoningEffort,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final capsule = find.byKey(const Key('text-studio-model-capsule'));
    expect(
      find.descendant(of: capsule, matching: find.text('Auto')),
      findsOneWidget,
    );
    await tester.tap(capsule);
    await tester.pumpAndSettle();

    final submenu = find.byKey(const Key('text-studio-reasoning-submenu'));
    for (final label in const [
      '思考强度',
      'Auto',
      'Off',
      'On',
      'Minimal',
      'Low',
      'Medium',
      'High',
      'XHigh',
      'Max',
    ]) {
      expect(
        find.descendant(of: submenu, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.tap(find.descendant(of: submenu, matching: find.text('Max')));
    await tester.pumpAndSettle();
    expect(selectedEffort, 'max');
  });

  testWidgets(
    'official NAI models show Auto/Off/On thinking submenu and hide repetition penalty',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stories = TextStudioStorageService.buildDefaultStarterStories();
      const xialong = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
        isOfficialNai: true,
        availableReasoningEfforts: ['off', 'on'],
        maxOutputTokensLimit: 6144,
      );
      String? selectedEffort;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: stories,
                activeStory: stories.first,
                lorebooks: const [],
                availableModels: const [xialong],
                activeModel: xialong,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: noopActions(
                onUpdateParams: (params) =>
                    selectedEffort = params.reasoningEffort,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final capsule = find.byKey(const Key('text-studio-model-capsule'));
      expect(
        find.descendant(of: capsule, matching: find.text('Auto')),
        findsOneWidget,
      );
      await tester.tap(capsule);
      await tester.pumpAndSettle();

      final submenu = find.byKey(const Key('text-studio-reasoning-submenu'));
      for (final label in const ['思考强度', 'Auto', 'Off', 'On']) {
        expect(
          find.descendant(of: submenu, matching: find.text(label)),
          findsOneWidget,
        );
      }
      await tester.tap(find.descendant(of: submenu, matching: find.text('On')));
      await tester.pumpAndSettle();
      expect(selectedEffort, 'on');

      // 切到参数页签：无重复惩罚、有默认预设、官方模型有 Max Tokens、高级选项仅留 System 与停止序列
      await tester.tap(find.text('参数'));
      await tester.pumpAndSettle();
      expect(find.text('默认'), findsWidgets);
      expect(find.text('重复惩罚'), findsNothing);
      expect(find.text('单次输出上限'), findsOneWidget);

      await tester.tap(find.byKey(const Key('text-studio-advanced-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('System 提示（可选）'), findsOneWidget);
      expect(find.text('停止序列（逗号分隔）'), findsOneWidget);
      expect(find.text('尾段防助手腔指令'), findsNothing);
      expect(find.text('内置叙事提示词'), findsNothing);
      expect(find.text('内置提示词前置指令'), findsNothing);
    },
  );

  testWidgets(
    'third-party story hides ATTG, NAI presets, Max Tokens and shows third-party params & locked engine popover',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stories = [
        TextStudioStorageService.buildDefaultStarterStories().first.copyWith(
          engine: TextStoryEngine.thirdParty,
          modelId: 'claude-opus-4-7',
          providerId: 'anthropic',
        ),
      ];
      const naiModel = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
        isOfficialNai: true,
      );
      const externalModel = TextModelOption(
        modelId: 'claude-opus-4-7',
        displayName: 'Claude Opus 4.7',
        badge: 'Anthropic',
        subtitle: 'https://api.anthropic.com',
        isOfficialNai: false,
        providerId: 'anthropic',
        protocol: 'anthropicMessages',
        configuredMaxOutputTokens: 64000,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: stories,
                activeStory: stories.first,
                lorebooks: const [],
                availableModels: const [naiModel, externalModel],
                activeModel: externalModel,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: noopActions(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 侧栏显示 T3 Code 风格引擎角标
      expect(
        find.byKey(Key('story-engine-badge-${stories.first.id}')),
        findsOneWidget,
      );
      // 第三方故事记忆页签不显示 ATTG 题材头
      expect(find.byKey(const Key('text-studio-attg-card')), findsNothing);

      // 模型切换浮层锁定同引擎：仅显示第三方模型，不显示官方模型，并带锁提示
      await tester.tap(find.byKey(const Key('text-studio-model-capsule')));
      await tester.pumpAndSettle();
      final popover = find.byKey(const Key('text-studio-model-popover'));
      expect(
        find.descendant(of: popover, matching: find.text('Claude Opus 4.7')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: popover, matching: find.text('Xialong v1')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-engine-locked-hint')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // 参数页签无 NAI 预设、无 Max Tokens，显示本故事前置提示词、思维链与全局行动建议配置
      await tester.tap(find.text('参数'));
      await tester.pumpAndSettle();
      expect(find.text('单次输出上限'), findsNothing);
      expect(find.text('重复惩罚'), findsNothing);
      expect(
        find.byKey(const Key('text-studio-nai-presets-card')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-story-prefix-input')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-keep-thinking-toggle')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-suggestions-config-card')),
        findsOneWidget,
      );
    },
  );

  testWidgets('quick suggestions scroll independently and reset on refresh', (
    tester,
  ) async {
    List<TextAdventureSuggestion> choices(String prefix, int count) => [
      for (var i = 1; i <= count; i++)
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '$prefix $i',
          text: '$prefix的完整候选 $i',
        ),
    ];

    var story = TextStudioStorageService.buildDefaultStarterStories().first
        .copyWith(
          engine: TextStoryEngine.thirdParty,
          providerId: 'deepseek',
          modelId: 'deepseek-chat',
          suggestions: choices('谨慎探索', 10),
        );
    TextComposerMode? selectedMode;
    const model = TextModelOption(
      modelId: 'deepseek-chat',
      displayName: 'DeepSeek',
      badge: 'DeepSeek',
      subtitle: '',
      isOfficialNai: false,
      providerId: 'deepseek',
    );
    const boundaryKey = Key('suggestions-capture');

    Future<void> showDock() async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: boundaryKey,
                child: SizedBox(
                  width: 520,
                  child: TextStudioComposerDock(
                    data: TextStudioViewData(
                      subPage: NavTextPage.stories,
                      stories: [story],
                      activeStory: story,
                      lorebooks: const [],
                      availableModels: const [model],
                      activeModel: model,
                      contextAssembly: null,
                      readingPrefs: const TextReadingPrefs(),
                      composerMode: TextComposerMode.doAction,
                      scenarios: const [],
                    ),
                    actions: noopActions(
                      onSetComposer: (mode) => selectedMode = mode,
                      onRefreshSuggestions: () => story = story.copyWith(
                        suggestions: choices('寻找线索', 10),
                      ),
                    ),
                    onOpenContextModal: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final strip = find.byKey(const Key('text-studio-suggestions-scroll'));
    final refresh = find.byKey(const Key('text-studio-refresh-suggestions'));
    final header = find.byKey(const Key('text-studio-suggestions-header'));
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.descendant(of: strip, matching: find.byType(Scrollable)),
        )
        .position;

    Future<void> wheelAt(Finder target, Offset delta) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: tester.getCenter(target),
          scrollDelta: delta,
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      final boundary = find.byKey(boundaryKey);
      final bounds = tester.getRect(boundary);
      final top = tester.getTopLeft(strip).dy - bounds.top;
      await captureUiuxRegion(
        tester,
        boundary,
        'text-studio-suggestions-$name',
        Rect.fromLTWH(0, top - 6, bounds.width, 70),
      );
    }

    await showDock();
    expect(position().maxScrollExtent, greaterThan(150));
    expect(position().pixels, 0);
    final headerRect = tester.getRect(header);
    final refreshRect = tester.getRect(refresh);
    await capture('start');

    await wheelAt(refresh, const Offset(0, 120));
    expect(position().pixels, 0);
    await wheelAt(strip, const Offset(0, 120));
    expect(position().pixels, 120);
    expect(tester.getRect(header), headerRect);
    expect(tester.getRect(refresh), refreshRect);
    await capture('middle');

    await wheelAt(strip, const Offset(1000, 0));
    expect(position().pixels, position().maxScrollExtent);
    final lastChoice = find.text('谨慎探索 10').hitTestable();
    expect(lastChoice, findsOneWidget);
    await capture('end');
    await tester.tap(lastChoice);
    await tester.pump();
    expect(selectedMode, TextComposerMode.doAction);
    final input = tester.widget<TextField>(
      find.byKey(const Key('text-studio-composer-input')),
    );
    expect(input.controller?.text, '谨慎探索的完整候选 10');

    await tester.tap(refresh);
    await showDock();
    expect(position().pixels, 0);
    expect(find.text('寻找线索 1').hitTestable(), findsOneWidget);
    expect(position().maxScrollExtent, greaterThan(0));

    story = story.copyWith(suggestions: choices('返回原路', 2));
    await showDock();
    expect(position().maxScrollExtent, 0);
    await wheelAt(strip, const Offset(0, 120));
    expect(position().pixels, 0);
    await capture('fits');
  });

  testWidgets('NavShell dual-workspace switcher toggles Image and Text modes', (
    tester,
  ) async {
    NavWorkspaceMode? switchedMode;
    NavTextPage? openedTextPage;

    final base = NavFixture.view();
    final data = NavViewData(
      current: base.current,
      workspace: const NavWorkspaceData(
        mode: NavWorkspaceMode.image,
        textPage: NavTextPage.stories,
      ),
      shortcuts: base.shortcuts,
      account: base.account,
    );

    final rec = RecordingNavActions();
    final actions = NavActions(
      onOpenPage: rec.actions.onOpenPage,
      onPinnedChanged: rec.actions.onPinnedChanged,
      onHiddenChanged: rec.actions.onHiddenChanged,
      onCtrlNumbersChanged: rec.actions.onCtrlNumbersChanged,
      onCtrlHintSeen: rec.actions.onCtrlHintSeen,
      onSwitchAccount: rec.actions.onSwitchAccount,
      onAddAccount: rec.actions.onAddAccount,
      onManageAccounts: rec.actions.onManageAccounts,
      onLogout: rec.actions.onLogout,
      onCancelTask: rec.actions.onCancelTask,
      onUndoTask: rec.actions.onUndoTask,
      onOpenUpdate: rec.actions.onOpenUpdate,
      onSwitchWorkspace: (m) => switchedMode = m,
      onOpenTextPage: (p) => openedTextPage = p,
    );

    await pumpNav(tester, data: data, actions: actions);
    expect(find.byKey(const Key('main-nav-workspace-switch')), findsOneWidget);
    await tester.tap(find.byKey(const Key('main-nav-workspace-switch')));
    await tester.pump();
    expect(switchedMode, NavWorkspaceMode.text);

    // Re-pump in Text mode and verify Text subpages appear
    final textData = NavViewData(
      current: base.current,
      workspace: const NavWorkspaceData(
        mode: NavWorkspaceMode.text,
        textPage: NavTextPage.stories,
      ),
      shortcuts: base.shortcuts,
      account: base.account,
    );
    await pumpNav(tester, data: textData, actions: actions);
    expect(find.byKey(const Key('main-nav-text-stories')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-text-lorebook')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-text-workshop')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-text-novels')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-text-characters')), findsOneWidget);
    expect(find.byKey(const Key('main-nav-text-presets')), findsNothing);
    expect(find.byKey(const Key('main-nav-localGallery')), findsNothing);

    await tester.tap(find.byKey(const Key('main-nav-text-lorebook')));
    await tester.pump();
    expect(openedTextPage, NavTextPage.lorebook);
    expect(find.byKey(const Key('main-nav-workspace-fluid')), findsOneWidget);
    // 悬停整槽（N3 磁悬浮光槽）并再次点击切换回图像模式，确保联动无异常
    await hoverOver(tester, find.byKey(const Key('main-nav-workspace-fluid')));
    await tester.tap(find.byKey(const Key('main-nav-workspace-fluid')));
    await tester.pump();
    expect(switchedMode, NavWorkspaceMode.image);
  });

  testWidgets(
    'thinking strip scrolls ticker horizontally, expands with scroll body, and preserves expanded state on completion',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final longThinking = List.generate(
        24,
        (i) =>
            'Step ${i + 1}: Analyzing the abandoned carousel clues and clock countdown at 23:47.',
      ).join('\n');

      Widget wrap(String text, bool completed) => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 680,
              child: TextStudioThinkingStrip(
                key: const Key('text-studio-thinking-strip'),
                thinkingText: text,
                completed: completed,
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(wrap(longThinking, false));
      await tester.pump();
      await tester.pump();

      expect(find.text('正在思考…'), findsOneWidget);
      final tickerScroll = tester.widget<SingleChildScrollView>(
        find.byKey(const Key('text-studio-thinking-ticker-scroll')),
      );
      expect(tickerScroll.controller!.offset, greaterThan(0));
      expect(
        find.byKey(const Key('text-studio-thinking-expanded-body')),
        findsNothing,
      );

      // 点击展开并验证内部滚动体与最大高度限制（加载圈持续旋转，用固定 pump）
      await tester.tap(find.byKey(const Key('text-studio-thinking-toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const Key('text-studio-thinking-expanded-body')),
        findsOneWidget,
      );
      final bodyRect = tester.getRect(
        find.byKey(const Key('text-studio-thinking-expanded-body')),
      );
      expect(bodyRect.height, lessThanOrEqualTo(241.0));

      // 正文开始输出（completed = true）时切为「思考完成」且不强行关闭已展开面板
      await tester.pumpWidget(wrap(longThinking, true));
      await tester.pump();
      expect(find.text('思考完成'), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-thinking-expanded-body')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'TextStudioView shows inline generation error card with retry/dismiss and compact Actions label',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stories = TextStudioStorageService.buildDefaultStarterStories();
      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
      );
      var retried = false;
      var dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: stories,
                activeStory: stories.first,
                lorebooks: const [],
                availableModels: const [model],
                activeModel: model,
                contextAssembly: TextContextAssembly.assemble(
                  story: stories.first,
                  availableLorebooks: const [],
                ),
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: TextStudioStorageService.builtInScenarios,
                generationError: 'HTTP 502: Upstream gateway timeout',
              ),
              actions: TextStudioActions(
                onSelectStory: (_) {},
                onCreateStory:
                    ({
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
                onRetryLast: () => retried = true,
                onUndoLast: () {},
                onRewindToBlock: (_) {},
                onCycleBranch: (_, _) {},
                onEditBlock: (_, _) {},
                onAttachImageToBlock: (_) {},
                onToggleIllusCollapsed: (_) {},
                onRemoveIllus: (_) {},
                onSendBlockToImageStudio: (_) {},
                onAddLorebook:
                    ({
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
                onDismissGenerationError: () => dismissed = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 快捷建议已改名更紧凑的「行动」
      expect(find.text('行动'), findsWidgets);
      expect(find.text('快捷建议'), findsNothing);

      // 就地错误卡片与重试/关闭按钮可见可点
      expect(
        find.byKey(const Key('text-studio-generation-error-card')),
        findsOneWidget,
      );
      expect(find.text('HTTP 502: Upstream gateway timeout'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('text-studio-generation-error-retry')),
      );
      await tester.pump();
      expect(retried, isTrue);
      await tester.tap(
        find.byKey(const Key('text-studio-generation-error-dismiss')),
      );
      await tester.pump();
      expect(dismissed, isTrue);
    },
  );

  testWidgets(
    'top header drag areas across left/center/right panes remain unblocked and non-zero width',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stories = TextStudioStorageService.buildDefaultStarterStories();
      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          home: WindowChromeScope(
            enabled: true,
            draggable: true,
            captionHeight: 36,
            child: Scaffold(
              body: TextStudioView(
                data: TextStudioViewData(
                  subPage: NavTextPage.stories,
                  stories: stories,
                  activeStory: stories.first,
                  lorebooks: const [],
                  availableModels: const [model],
                  activeModel: model,
                  contextAssembly: TextContextAssembly.assemble(
                    story: stories.first,
                    availableLorebooks: const [],
                  ),
                  readingPrefs: const TextReadingPrefs(),
                  composerMode: TextComposerMode.doAction,
                  scenarios: TextStudioStorageService.builtInScenarios,
                ),
                actions: noopActions(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dragAreas = find.byKey(const Key('window-header-background-drag'));
      // 左栏 + 中栏 + 右栏顶部均有有效拖拽面
      expect(dragAreas, findsNWidgets(3));
      for (var i = 0; i < 3; i++) {
        final rect = tester.getRect(dragAreas.at(i));
        expect(rect.width, greaterThan(120), reason: 'drag area #$i width');
        expect(
          rect.height,
          greaterThanOrEqualTo(36),
          reason: 'drag area #$i height',
        );
      }
      // 中栏顶栏空白处直接命中测试可达 WindowDragArea（不被带背景色 Container 拦死）
      final centerDrag = tester.getRect(dragAreas.at(1));
      final hit = tester.hitTestOnBinding(
        Offset(centerDrag.center.dx, centerDrag.center.dy),
      );
      final hitTypes = hit.path
          .map((e) => e.target.runtimeType.toString())
          .join(',');
      expect(hitTypes, contains('RenderPointerListener'));
    },
  );

  testWidgets(
    'Story Codex groups entries by story, shared worldbook groups, and unassigned bucket',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final stories = TextStudioStorageService.buildDefaultStarterStories();
      final storyA = stories.first;
      final sharedGroup = TextLorebookGroup(
        id: 'grp_ocean',
        name: '深海编年史',
        description: '跨剧本共享设定',
        createdAt: DateTime(2026, 1, 1),
      );
      final entries = [
        TextLorebookEntry(
          id: 'lore_a',
          name: '潮汐钟楼',
          keys: const ['钟楼'],
          content: '故事 A 专属词条',
          storyId: storyA.id,
        ),
        const TextLorebookEntry(
          id: 'lore_shared',
          name: '深海公约',
          keys: ['公约'],
          content: '共享组词条',
          groupId: 'grp_ocean',
        ),
        const TextLorebookEntry(
          id: 'lore_orphan',
          name: '旧遗留词条',
          keys: ['遗留'],
          content: '尚未归属到任何故事',
        ),
      ];
      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
      );
      String? openedStoryId;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.lorebook,
                stories: stories,
                activeStory: storyA,
                lorebooks: entries,
                lorebookGroups: [sharedGroup],
                availableModels: const [model],
                activeModel: model,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: TextStudioActions(
                onSelectStory: (_) {},
                onCreateStory:
                    ({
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
                onAddLorebook:
                    ({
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
                onOpenWorkbenchForStory: (id) => openedStoryId = id,
                onDismissError: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 3.1 独立设定库默认选中独立设定包，不再镜像故事工坊会话列表
      expect(
        find.byKey(const Key('text-studio-lorebook-page')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-codex-catalog')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('codex-group-shared-grp_ocean')),
        findsOneWidget,
      );
      expect(find.text('深海公约'), findsNothing);
      await tester.tap(find.byKey(const Key('codex-group-shared-grp_ocean')));
      await tester.pumpAndSettle();
      expect(find.text('深海公约'), findsOneWidget);
      expect(find.text('潮汐钟楼'), findsNothing);
      expect(find.text('旧遗留词条'), findsNothing);
      expect(openedStoryId, isNull);

      // 切换到通用素材库 → 通用词条标签（已移除旧版「未归类 / 全部归入故事」横条）
      await tester.tap(find.byKey(const Key('codex-return')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('codex-general-lore')));
      await tester.pumpAndSettle();
      expect(find.text('旧遗留词条'), findsOneWidget);
      expect(
        find.byKey(const Key('codex-batch-move-unassigned')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'third-party story renders Dynamic Story Board, inline Harness thinking/tools, and lossless compaction divider',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const thirdPartyModel = TextModelOption(
        modelId: 'claude-sonnet-4-6',
        displayName: 'Claude Sonnet 4.6',
        badge: 'Anthropic',
        subtitle: 'https://api.anthropic.com',
        providerId: 'prov_anthropic',
        isOfficialNai: false,
        protocol: 'anthropicMessages',
        availableReasoningEfforts: ['off', 'low', 'medium', 'high'],
        contextLimit: 128000,
      );

      final emptyBoardStory = TextStory(
        id: 'story_pi_1',
        mode: TextStoryMode.adventure,
        title: '克苏鲁雨夜',
        engine: TextStoryEngine.thirdParty,
        modelId: thirdPartyModel.modelId,
        providerId: thirdPartyModel.providerId,
        params: const TextGenerationParams(keepThinkingHistory: true),
        blocks: [
          TextStoryBlock(
            id: 'blk_open',
            source: TextBlockSource.prompt,
            branches: const ['雨滴敲打着废弃钟楼的彩绘玻璃。'],
            createdAt: DateTime(2026),
          ),
          TextStoryBlock(
            id: 'blk_ai_1',
            source: TextBlockSource.ai,
            branches: const ['钟摆停在午夜十二点，角落里的铜铃微微晃动。'],
            branchThinkings: const [
              'Check scene tension and update clues card.',
            ],
            branchToolSteps: const [
              [
                TextStoryToolStep(
                  id: 'tc_board',
                  name: 'story_board',
                  summary: 'set_card · 线索',
                  status: 'done',
                  resultSummary: '{"ok":true}',
                ),
              ],
            ],
            createdAt: DateTime(2026),
          ),
        ],
        compactions: [
          TextStoryCompactionCheckpoint(
            id: 'cmp_1',
            upToBlockId: 'blk_ai_1',
            summary: '主角抵达雨夜钟楼并发现铜铃异动。',
            compactedBlockCount: 2,
            tokensBefore: 1850,
            piEntryId: 'pi_cmp_1',
            createdAt: DateTime(2026),
          ),
        ],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      String? editedSummary;
      String? undoneCheckpointId;
      var compactedNow = false;
      (String, int)? toggledListItem;

      TextStudioActions buildActions() => TextStudioActions(
        onSelectStory: (_) {},
        onCreateStory:
            ({required mode, required title, required opening, engine}) {},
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
        onAddLorebook:
            ({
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
        onCompactNow: () => compactedNow = true,
        onUpdateCompactionSummary: (_, summary) => editedSummary = summary,
        onUndoCompaction: (id) => undoneCheckpointId = id,
        onToggleBoardListItemChecked: (cardId, idx) =>
            toggledListItem = (cardId, idx),
      );

      Widget wrap(
        TextStory story, {
        bool generating = false,
        String thinkingText = '',
      }) => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: TextStudioView(
            data: TextStudioViewData(
              subPage: NavTextPage.stories,
              stories: [story],
              activeStory: story,
              lorebooks: const [],
              availableModels: const [thirdPartyModel],
              activeModel: thirdPartyModel,
              contextAssembly: TextContextAssembly.assemble(
                story: story,
                availableLorebooks: const [],
              ),
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [],
              generating: generating,
              thinkingText: thinkingText,
            ),
            actions: buildActions(),
          ),
        ),
      );

      // 1. Empty board state + persisted inline Harness strip + lossless compaction divider
      await tester.pumpWidget(wrap(emptyBoardStory));
      await tester.pumpAndSettle();

      expect(find.text('面板'), findsWidgets);
      expect(find.byKey(const Key('text-studio-board-empty')), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-inline-thinking-blk_ai_1')),
        findsOneWidget,
      );
      // Completed trace defaults to a quiet collapsed single line; click to inspect details
      expect(
        find.byKey(const Key('text-studio-tool-steps-blk_ai_1')),
        findsNothing,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('text-studio-inline-thinking-blk_ai_1')),
          matching: find.byKey(const Key('text-studio-thinking-toggle')),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-tool-steps-blk_ai_1')),
        findsOneWidget,
      );
      expect(find.text('story_board'), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-compaction-divider-cmp_1')),
        findsOneWidget,
      );
      expect(find.text('已压缩以上 2 段剧情'), findsOneWidget);
      // Original prose above checkpoint remains fully intact
      expect(find.text('雨滴敲打着废弃钟楼的彩绘玻璃。'), findsOneWidget);

      // Edit compaction summary via modal dialog
      await tester.tap(
        find.byKey(const Key('text-studio-compaction-edit-cmp_1')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('text-studio-compaction-summary-input')),
        '修订后的无损压缩摘要',
      );
      await tester.tap(
        find.byKey(const Key('text-studio-compaction-save-btn')),
      );
      await tester.pumpAndSettle();
      expect(editedSummary, '修订后的无损压缩摘要');

      // Undo compaction
      await tester.tap(
        find.byKey(const Key('text-studio-compaction-undo-cmp_1')),
      );
      await tester.pump();
      expect(undoneCheckpointId, 'cmp_1');

      // Switch inspector to Params tab -> Compact Now button works
      await tester.tap(find.text('参数'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('text-studio-compact-now-btn')),
      );
      await tester.tap(find.byKey(const Key('text-studio-compact-now-btn')));
      await tester.pump();
      expect(compactedNow, isTrue);

      // 2. While streaming with keepThinkingHistory == true, NO duplicate bottom thinking strip
      await tester.pumpWidget(
        wrap(
          emptyBoardStory,
          generating: true,
          thinkingText: 'Live chain of thought...',
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('text-studio-inline-thinking-blk_ai_1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('text-studio-thinking-strip')), findsNothing);

      // 3. Even when keepThinkingHistory == false (context-only toggle),
      //    thinking strip ALWAYS stays inline inside the dialogue stream (never in composer dock)
      final populatedStory = emptyBoardStory.copyWith(
        params: const TextGenerationParams(keepThinkingHistory: false),
        boardCards: [
          TextStoryBoardCard(
            id: 'quests',
            title: '待办线索',
            kind: TextStoryBoardCardKind.list,
            items: const ['检查铜铃'],
            checked: const [false],
            updatedAt: DateTime(2026),
          ),
        ],
      );
      await tester.pumpWidget(
        wrap(
          populatedStory,
          generating: true,
          thinkingText: 'Transient thought',
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('text-studio-thinking-strip')), findsNothing);
      expect(
        find.byKey(const Key('text-studio-inline-thinking-blk_ai_1')),
        findsOneWidget,
      );

      // After generation finishes with keepThinkingHistory == false, persisted thinking
      // still remains inspectable inline above the AI block in the dialogue stream.
      await tester.pumpWidget(wrap(populatedStory, generating: false));
      await tester.pump();
      expect(find.byKey(const Key('text-studio-thinking-strip')), findsNothing);
      expect(
        find.byKey(const Key('text-studio-inline-thinking-blk_ai_1')),
        findsOneWidget,
      );

      // Switch back to Board tab and toggle checklist item
      await tester.tap(find.text('面板').first);
      await tester.pump();
      expect(
        find.byKey(const Key('text-studio-board-card-quests')),
        findsOneWidget,
      );
      await tester.tap(find.text('检查铜铃'));
      await tester.pump();
      expect(toggledListItem, ('quests', 0));
    },
  );

  testWidgets(
    'new story third-party engine choice uses official Pi SVG while story list keeps provider icon',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const dsModel = TextModelOption(
        providerId: 'deepseek',
        modelId: 'deepseek-reasoner',
        displayName: 'DeepSeek R1',
        badge: 'DeepSeek',
        subtitle: 'https://api.deepseek.com',
        logoAsset: 'deepseek-color',
        isOfficialNai: false,
      );
      const officialModel = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
        isOfficialNai: true,
      );
      final dsStory = TextStory(
        id: 'st_ds',
        title: '深海钟楼',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        providerId: 'deepseek',
        modelId: 'deepseek-reasoner',
        blocks: const [],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final assembly = TextContextAssembly.assemble(
        story: dsStory,
        availableLorebooks: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: [dsStory],
                activeStory: dsStory,
                lorebooks: const [],
                availableModels: const [officialModel, dsModel],
                activeModel: dsModel,
                contextAssembly: assembly,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: TextStudioStorageService.builtInScenarios,
              ),
              actions: noopActions(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 列表故事卡仍显示具体第三方模型厂商图标（DeepSeek）
      final cardBadgeSvg = tester.widget<SvgPicture>(
        find.descendant(
          of: find.byKey(const Key('story-engine-badge-st_ds')),
          matching: find.byType(SvgPicture),
        ),
      );
      expect(
        (cardBadgeSvg.bytesLoader as SvgAssetLoader).assetName,
        'assets/icons/providers/deepseek-color.svg',
      );

      // 打开「新建本地故事」对话框：第三方引擎选择卡必须强制显示官方 Pi SVG
      await tester.tap(find.byKey(const Key('text-studio-new-story')));
      await tester.pumpAndSettle();

      final thirdPartyCard = find.byKey(
        const Key('new-story-engine-third-party'),
      );
      expect(thirdPartyCard, findsOneWidget);
      final badge = tester.widget<TextStoryEngineBadge>(
        find.descendant(
          of: thirdPartyCard,
          matching: find.byType(TextStoryEngineBadge),
        ),
      );
      expect(badge.forcePiIcon, isTrue);

      final choiceSvg = tester.widget<SvgPicture>(
        find.descendant(of: thirdPartyCard, matching: find.byType(SvgPicture)),
      );
      expect(
        (choiceSvg.bytesLoader as SvgAssetLoader).assetName,
        'assets/icons/pi-icon.svg',
      );
    },
  );

  testWidgets(
    'B1+B2: 1M third-party context dialog, streaming caret, meters/svg/scene single-active popout & custom Forge icon',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 8, 17, 30);
      const millionModel = TextModelOption(
        modelId: 'gemini-3-pro',
        displayName: 'Gemini 3 Pro',
        badge: 'Google',
        subtitle: 'https://generativelanguage.googleapis.com',
        providerId: 'prov_google',
        isOfficialNai: false,
        protocol: 'googleGemini',
        contextLimit: 1000000,
        catalogMaxOutputTokens: 65536,
      );
      final story = TextStory(
        id: 'st_b2',
        title: '午夜游乐园',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        modelId: millionModel.modelId,
        providerId: millionModel.providerId,
        memory: '暴雨夜里的废弃游乐园。',
        blocks: [
          TextStoryBlock(
            id: 'b_open',
            source: TextBlockSource.prompt,
            branches: const ['生锈的检票口铁门微微敞开。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_stream',
            source: TextBlockSource.ai,
            branches: const [''],
            createdAt: now,
          ),
        ],
        boardCards: [
          TextStoryBoardCard(
            id: 'park_map',
            title: '游乐园动态地图',
            kind: TextStoryBoardCardKind.scene,
            html: '<canvas id="map"></canvas>',
            previousHtml: '<canvas id="prev"></canvas>',
            summary: '像素游乐园互动地图',
            sceneState: const {'location': 'gate'},
            updatedAt: now,
          ),
          TextStoryBoardCard(
            id: 'vitals',
            title: '角色状态',
            kind: TextStoryBoardCardKind.meters,
            meters: const [
              TextStoryBoardMeter(
                label: '理智',
                value: 78,
                max: 100,
                tone: 'warn',
              ),
            ],
            updatedAt: now,
          ),
          TextStoryBoardCard(
            id: 'emblem',
            title: '游乐园徽章',
            kind: TextStoryBoardCardKind.svg,
            svg:
                '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" fill="var(--accent)"/></svg>',
            summary: '生锈的黄铜徽章',
            updatedAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final assembly = TextContextAssembly.assemble(
        story: story,
        availableLorebooks: const [],
        contextBudget: 1000000,
      );

      TextStoryBoardCard? forgedCard;
      ({String text, TextComposerMode mode})? sceneAction;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              sceneViewportBuilder:
                  (
                    ctx, {
                    required card,
                    required generating,
                    required paused,
                    required hiddenForModal,
                    required onSetState,
                    required onSendAction,
                    required onFillInput,
                  }) => GestureDetector(
                    key: Key('fake-scene-viewport-${card.id}'),
                    onTap: () =>
                        onSendAction('前往摩天轮', TextComposerMode.doAction),
                    child: Center(
                      child: Text('LIVE:${card.title}:$hiddenForModal'),
                    ),
                  ),
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: [story],
                activeStory: story,
                lorebooks: const [],
                availableModels: const [millionModel],
                activeModel: millionModel,
                contextAssembly: assembly,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: TextStudioStorageService.builtInScenarios,
                generating: true,
                piContextTokens: 4200,
                piContextWindow: 1000000,
              ),
              actions: noopActions(
                onOpenSceneForge: (card) => forgedCard = card,
                onSendSceneAction: (text, mode) =>
                    sceneAction = (text: text, mode: mode),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // B1·5.5: streaming empty AI block shows crisp blinking caret
      expect(
        find.byKey(const Key('text-studio-streaming-caret')),
        findsOneWidget,
      );

      expect(
        find.byKey(const ValueKey('adventure-trace-icon-thinking')),
        findsOneWidget,
      );

      // B1·5.4: 1M context window displayed in composer pill (never 131.1k!)
      expect(find.text('4.2k / 1M'), findsOneWidget);

      // B2: meters card, svg card, and single-active docked scene viewport all render
      expect(find.text('理智'), findsOneWidget);
      expect(find.text('游乐园徽章'), findsOneWidget);
      expect(
        find.byKey(const Key('fake-scene-viewport-park_map')),
        findsOneWidget,
      );
      expect(find.byType(SceneForgeIcon), findsWidgets);

      // Clicking canvas triggers sendAction callback directly
      await tester.tap(find.byKey(const Key('fake-scene-viewport-park_map')));
      await tester.pump();
      expect(sceneAction?.text, '前往摩天轮');
      expect(sceneAction?.mode, TextComposerMode.doAction);

      // Clicking the single top Board header Forge button fires onOpenSceneForge fallback (8.5 consolidated entry)
      expect(
        find.byKey(const Key('text-studio-scene-forge-btn-park_map')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('text-studio-board-forge-btn')));
      await tester.pump();
      expect(forgedCard?.id, 'park_map');

      // Option B pop-out: single-active viewport moves into floating window, docked stage shows banner!
      await tester.tap(
        find.byKey(const Key('text-studio-scene-popout-park_map')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('text-studio-scene-popout')), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-scene-dock-back-banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('fake-scene-viewport-park_map')),
        findsOneWidget,
      );

      // Opening third-party 1M context popover renders compact upward summary without NAI official endpoint
      await tester.tap(find.text('4.2k / 1M'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const Key('text-studio-third-party-context-popover')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('text-studio-third-party-context-popover')),
          matching: find.text('4.2k / 1M'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('text.novelai.net'), findsNothing);
    },
  );

  testWidgets(
    'B3: third-party 3-mode composer, bilateral OOC styling & toggle, board header Forge + drag handles, and hidden NAI presets',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 8, 19, 0);
      const thirdPartyModel = TextModelOption(
        modelId: 'deepseek-v4.1-flash',
        displayName: 'DeepSeek V4.1 Flash',
        badge: 'DeepSeek',
        subtitle: 'https://api.deepseek.com',
        providerId: 'prov_ds',
        isOfficialNai: false,
        protocol: 'openaiCompatible',
        contextLimit: 1000000,
      );
      final story = TextStory(
        id: 'st_b3',
        title: '环月游园地',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        modelId: thirdPartyModel.modelId,
        providerId: thirdPartyModel.providerId,
        blocks: [
          TextStoryBlock(
            id: 'b_prose',
            source: TextBlockSource.ai,
            branches: const ['雨声停了，雨还在下。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ooc_u',
            source: TextBlockSource.oocUser,
            branches: const ['下一段先不要直接跳脸，把悬疑拉满'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ooc_a',
            source: TextBlockSource.oocAi,
            branches: const ['好的，接下来我用环境细节和旧票根慢慢铺垫。'],
            createdAt: now,
          ),
        ],
        boardCards: [
          TextStoryBoardCard(
            id: 'status',
            title: '角色状态',
            kind: TextStoryBoardCardKind.kv,
            entries: const {'位置': '售票亭'},
            updatedAt: now,
          ),
          TextStoryBoardCard(
            id: 'ticket_svg',
            title: '半张门票',
            kind: TextStoryBoardCardKind.svg,
            svg:
                '<svg viewBox="0 0 24 24"><rect width="20" height="12" x="2" y="6" fill="var(--accent)"/></svg>',
            summary: '编号 013 的半张入园券',
            updatedAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final tpStats = ThirdPartyContextStats.compute(
        story: story,
        availableLorebooks: const [],
        contextWindow: 1000000,
      );

      TextStoryBoardCard? boardAgentFocus;
      var boardAgentOpened = false;

      Widget wrap({
        NavTextPage subPage = NavTextPage.stories,
        TextComposerMode composerMode = TextComposerMode.doAction,
        bool showOocBlocks = true,
      }) => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: TextStudioView(
            data: TextStudioViewData(
              subPage: subPage,
              stories: [story],
              activeStory: story,
              lorebooks: const [],
              availableModels: const [thirdPartyModel],
              activeModel: thirdPartyModel,
              contextAssembly: null,
              thirdPartyContextStats: tpStats,
              readingPrefs: TextReadingPrefs(showOocBlocks: showOocBlocks),
              composerMode: composerMode,
              scenarios: TextStudioStorageService.builtInScenarios,
            ),
            actions: noopActions(
              onReorderBoardCards: (_) {},
              onOpenBoardAgent: ({focusCard}) {
                boardAgentOpened = true;
                boardAgentFocus = focusCard;
              },
            ),
          ),
        ),
      );

      // 1. Third-party Adventure has strictly 3 composer modes (行动/对话/幕后, NO 剧情) inside Scheme C mode popover
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-composer-mode-trigger')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('text-studio-composer-mode-trigger')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-mode-opt-doAction')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-mode-opt-sayAction')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('text-studio-mode-opt-ooc')), findsOneWidget);
      expect(find.byKey(const Key('text-studio-mode-opt-story')), findsNothing);
      expect(find.text('行动'), findsWidgets);
      expect(find.text('对话'), findsOneWidget);
      expect(find.text('幕后'), findsWidgets);
      expect(find.text('剧情'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Bilateral OOC blocks render with distinct badges
      expect(
        find.byKey(const Key('text-studio-ooc-block-b_ooc_u')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-ooc-block-b_ooc_a')),
        findsOneWidget,
      );
      expect(find.text('幕后 · 你'), findsOneWidget);
      expect(find.text('幕后 · GM'), findsOneWidget);

      // Board header Forge button is the single consolidated entry (no per-card SVG forge button), plus drag handles & de-NAI notes title
      expect(
        find.byKey(const Key('text-studio-board-forge-btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-board-forge-ticket_svg')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-board-drag-status')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-board-drag-ticket_svg')),
        findsOneWidget,
      );
      expect(find.text('故事背景'), findsOneWidget);

      await tester.tap(find.byKey(const Key('text-studio-board-forge-btn')));
      await tester.pump();
      expect(boardAgentOpened, isTrue);
      expect(boardAgentFocus, isNull);

      // 2. OOC composer mode uses OOC send tooltip on circular send button & hides OOC blocks when showOocBlocks == false
      await tester.pumpWidget(
        wrap(composerMode: TextComposerMode.ooc, showOocBlocks: false),
      );
      await tester.pumpAndSettle();
      final sendTooltip = tester.widget<Tooltip>(
        find.descendant(
          of: find.byKey(const Key('text-studio-generate-btn')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(sendTooltip.message, contains('发送'));
      expect(
        find.byKey(const Key('text-studio-ooc-block-b_ooc_u')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-ooc-block-b_ooc_a')),
        findsNothing,
      );
      expect(find.text('雨声停了，雨还在下。'), findsWidgets);

      expect(find.byKey(const Key('rp-open-openings')), findsNothing);
    },
  );

  testWidgets(
    'B4: board_agent animated expandable strip, resizable sidebars, and full CJK Markdown + lorebook highlight',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 8, 21, 0);
      const thirdPartyModel = TextModelOption(
        modelId: 'deepseek-v4.1-flash',
        displayName: 'DeepSeek V4.1 Flash',
        badge: 'DeepSeek',
        subtitle: 'https://api.deepseek.com',
        providerId: 'prov_ds',
        isOfficialNai: false,
        protocol: 'openaiCompatible',
        contextLimit: 1000000,
      );
      const loreEntry = TextLorebookEntry(
        id: 'lore_clinic',
        storyId: 'st_b4',
        name: '义体诊所',
        keys: ['义体诊所'],
        content: '下城区地下二层的旧式义体诊所。',
      );
      final story = TextStory(
        id: 'st_b4',
        title: '霓虹雨夜 · 义体诊所',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        modelId: thirdPartyModel.modelId,
        providerId: thirdPartyModel.providerId,
        blocks: [
          TextStoryBlock(
            id: 'b_prose',
            source: TextBlockSource.ai,
            branches: const [
              '你推开义体诊所的铁门，听见对讲机把编号称作「**供体栏**」，又补了一句 "退" & 1 < 2。',
            ],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ooc_a',
            source: TextBlockSource.oocAi,
            branches: const ['**面板（6 张卡） **\n- `countdown_b3` 倒计时置顶\n- 已核对状态卡'],
            branchToolSteps: const [
              [
                TextStoryToolStep(
                  id: 'tc_done',
                  name: 'board_agent',
                  summary: '请把术室 B3 倒计时卡置顶并同步更新现场状态卡的供电与时间条目',
                  inputDetail: '请把术室 B3 倒计时卡置顶，并把时间改为 03:08，同时补齐证物热敏纸队列。',
                  status: 'done',
                  resultSummary: '已完成：**术室 B3** 已置顶，共更新 2 张卡。',
                ),
              ],
            ],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_streaming',
            source: TextBlockSource.ai,
            branches: const [''],
            createdAt: now,
          ),
        ],
        boardCards: [
          TextStoryBoardCard(
            id: 'doubt',
            title: '疑点 · 供体栏',
            kind: TextStoryBoardCardKind.text,
            text: '对讲机称作「**供体栏**」，随即改口为「病人栏」。',
            updatedAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      final tpStats = ThirdPartyContextStats.compute(
        story: story,
        availableLorebooks: [loreEntry],
        contextWindow: 1000000,
      );
      var currentPrefs = const TextReadingPrefs();

      const liveStep = TextStoryToolStep(
        id: 'tc_live',
        name: 'board_agent',
        summary: '剧情推进，请更新面板并加一个醒目的术室 B3 倒计时告警组件以提醒玩家时间紧迫',
        inputDetail: '剧情推进：请把术室 B3 倒计时拨到 09:00，并高亮铁皮工具箱的异响线索。',
        status: 'running',
      );

      Widget buildApp({
        required bool generating,
        required TextReadingPrefs prefs,
      }) => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: TextStudioView(
            data: TextStudioViewData(
              subPage: NavTextPage.stories,
              stories: [story],
              activeStory: story,
              lorebooks: const [loreEntry],
              availableModels: const [thirdPartyModel],
              activeModel: thirdPartyModel,
              contextAssembly: null,
              thirdPartyContextStats: tpStats,
              readingPrefs: prefs,
              composerMode: TextComposerMode.doAction,
              scenarios: TextStudioStorageService.builtInScenarios,
              generating: generating,
              activeToolSteps: generating ? const [liveStep] : const [],
              boardAgentOpen: true,
            ),
            actions: noopActions(
              onOpenBoardAgent: ({focusCard}) {},
              onUpdateReadingPrefs: (next) => currentPrefs = next,
            ),
          ),
        ),
      );

      // 1. Live running board_agent strip: single-line Scheme A header shows animated board icon & dynamic verb;
      //    tapping header expands drawer where each tool row is inspectable while running!
      await tester.pumpWidget(buildApp(generating: true, prefs: currentPrefs));
      await tester.pump(const Duration(milliseconds: 60));

      expect(
        find.byKey(const ValueKey('adventure-trace-icon-board')),
        findsOneWidget,
      );
      expect(find.text('正在布置面板'), findsOneWidget);
      // Default collapsed to single line
      expect(
        find.byKey(const Key('text-studio-tool-pill-tc_live')),
        findsNothing,
      );

      // Expand Scheme A drawer on the live block
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('text-studio-inline-thinking-b_streaming')),
          matching: find.byKey(const Key('text-studio-thinking-toggle')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      final livePillFinder = find.byKey(
        const Key('text-studio-tool-pill-tc_live'),
      );
      expect(livePillFinder, findsOneWidget);

      // Tap running row -> expands detail card showing sent instruction & working label
      await tester.ensureVisible(livePillFinder);
      await tester.tap(livePillFinder);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const Key('text-studio-tool-detail-tc_live')),
        findsOneWidget,
      );
      expect(find.textContaining('铁皮工具箱的异响线索'), findsOneWidget);

      // 2. Done board_agent row inside historic block (collapsed by default, click to inspect)
      final doneToggle = find.descendant(
        of: find.byKey(const Key('text-studio-inline-thinking-b_ooc_a')),
        matching: find.byKey(const Key('text-studio-thinking-toggle')),
      );
      await tester.ensureVisible(doneToggle);
      await tester.tap(doneToggle);
      await tester.pump(const Duration(milliseconds: 50));
      final donePillFinder = find.byKey(
        const Key('text-studio-tool-pill-tc_done'),
      );
      await tester.ensureVisible(donePillFinder);
      await tester.tap(donePillFinder);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const Key('text-studio-tool-detail-tc_done')),
        findsOneWidget,
      );
      expect(find.textContaining('热敏纸队列'), findsOneWidget);
      expect(find.textContaining('共更新 2 张卡'), findsOneWidget);

      // 3. Full CJK Markdown rendering: ZERO raw `**` markers and ZERO HTML entity leaks (`&quot;`/`&amp;`/`&lt;`)!
      expect(find.textContaining('**'), findsNothing);
      expect(find.textContaining('&quot;'), findsNothing);
      expect(find.textContaining('&amp;'), findsNothing);
      expect(find.textContaining('&lt;'), findsNothing);
      expect(find.textContaining('"退" & 1 < 2'), findsWidgets);
      expect(find.textContaining('面板（6 张卡）'), findsOneWidget);
      expect(find.textContaining('countdown_b3'), findsOneWidget);
      expect(find.textContaining('供体栏'), findsWidgets);

      // 4. Resizable sidebars (8.4): drag right divider left to widen inspector, double-tap resets to 320
      await tester.pumpWidget(buildApp(generating: false, prefs: currentPrefs));
      await tester.pumpAndSettle();

      final leftHandle = find.byKey(
        const Key('text-studio-left-resize-handle'),
      );
      final rightHandle = find.byKey(
        const Key('text-studio-right-resize-handle'),
      );
      expect(leftHandle, findsOneWidget);
      expect(rightHandle, findsOneWidget);

      // Drag right divider -100px (leftward) -> inspector widens from 320 to ~420
      await tester.drag(rightHandle, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(currentPrefs.rightInspectorWidth, greaterThanOrEqualTo(400));

      // Re-pump with persisted width, then double-tap right handle to reset to 320
      await tester.pumpWidget(buildApp(generating: false, prefs: currentPrefs));
      await tester.pumpAndSettle();
      await tester.tap(rightHandle);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(rightHandle);
      await tester.pumpAndSettle();
      expect(
        currentPrefs.rightInspectorWidth,
        TextReadingPrefs.defaultRightInspectorWidth,
      );

      // Drag left divider +80px (rightward, accounting for gesture slop) -> left sidebar widens past 300
      await tester.drag(leftHandle, const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(currentPrefs.leftSidebarWidth, greaterThanOrEqualTo(300));
    },
  );

  testWidgets(
    'B4·8.9: empty stories list reserves Windows caption button width in top toolbar',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const model = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: WindowChromeScope(
              enabled: true,
              child: TextStudioView(
                data: const TextStudioViewData(
                  subPage: NavTextPage.stories,
                  stories: [],
                  activeStory: null,
                  lorebooks: [],
                  availableModels: [model],
                  activeModel: model,
                  contextAssembly: null,
                  readingPrefs: TextReadingPrefs(),
                  composerMode: TextComposerMode.doAction,
                  scenarios: TextStudioStorageService.builtInScenarios,
                ),
                actions: noopActions(onToggleAgent: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final agentBtn = find.byKey(const Key('text-studio-agent-toggle'));
      expect(agentBtn, findsOneWidget);
      final rect = tester.getRect(agentBtn);
      // Must stay strictly left of the 138px Windows - / □ / × caption cluster
      expect(rect.right, lessThanOrEqualTo(1440 - 138));
    },
  );

  testWidgets(
    'B6·10.2 & 10.4: board notes drawer toggles cleanly with content, and Story Codex shows framework icons right of title without provider logos',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const dsModel = TextModelOption(
        providerId: 'deepseek',
        modelId: 'deepseek-reasoner',
        displayName: 'DeepSeek R1',
        badge: 'DeepSeek',
        subtitle: 'https://api.deepseek.com',
        logoAsset: 'deepseek-color',
        isOfficialNai: false,
      );
      final tpStory = TextStory(
        id: 'st_b6',
        title: '硝基特快 · 副驾空缺',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        providerId: 'deepseek',
        modelId: 'deepseek-reasoner',
        memory: '卡带市：十二张关卡，永不熄火。',
        authorsNote: '保持公路赛博张力。',
        blocks: [
          TextStoryBlock(
            id: 'b_open',
            source: TextBlockSource.prompt,
            branches: const ['凌晨两点，雨刮器发出刺耳摩擦。'],
            createdAt: DateTime(2026),
          ),
        ],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final sharedGroup = TextLorebookGroup(
        id: 'grp_b6',
        name: '卡带市通史',
        description: '双引擎共享世界观',
        createdAt: DateTime(2026),
      );

      // 1. B6·10.2: Board tab notes drawer starts collapsed even when memory/authorsNote are populated, and toggles open/closed
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: [tpStory],
                activeStory: tpStory,
                lorebooks: const [],
                lorebookGroups: [sharedGroup],
                availableModels: const [dsModel],
                activeModel: dsModel,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: noopActions(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const Key('text-studio-board-notes-toggle'));
      expect(toggle, findsOneWidget);
      // Collapsed by default even though memory & authorsNote are non-empty
      expect(find.text('背景设定'), findsNothing);

      // Tap -> expands
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('背景设定'), findsOneWidget);
      expect(find.text('导演提示'), findsOneWidget);

      // Tap again -> collapses cleanly (previously stuck open by `|| hasManualNotes`)
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('背景设定'), findsNothing);

      // 2. B6·10.4: Story Codex has NO provider logo in sidebar, and shows official Pi/NAI framework icons right of title
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.lorebook,
                stories: [tpStory],
                activeStory: tpStory,
                lorebooks: const [],
                lorebookGroups: [sharedGroup],
                availableModels: const [dsModel],
                activeModel: dsModel,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: noopActions(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 资源库不堆放引擎徽标，角色库保留通用双框架徽标。
      final packRow = find.byKey(const Key('codex-group-shared-grp_b6'));
      expect(packRow, findsOneWidget);
      expect(
        find.descendant(
          of: packRow,
          matching: find.byType(TextStoryEngineBadge),
        ),
        findsNothing,
      );

      expect(find.byType(TextStoryEngineBadge), findsNothing);
      await tester.tap(find.byKey(const Key('codex-group-personas')));
      await tester.pumpAndSettle();
      final piHeaderBadge = find.byKey(
        const Key('codex-header-engine-thirdParty'),
      );
      expect(piHeaderBadge, findsOneWidget);
      final piSvg = tester.widget<SvgPicture>(
        find.descendant(of: piHeaderBadge, matching: find.byType(SvgPicture)),
      );
      expect(
        (piSvg.bytesLoader as SvgAssetLoader).assetName,
        'assets/icons/pi-icon.svg',
      );
      expect(
        find.byKey(const Key('codex-header-engine-officialNai')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'B7·11.1 & 11.2: composer border uses foregroundDecoration, RP opening and session presets & monochrome icons',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const officialModel = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: '355B MoE',
        isOfficialNai: true,
      );
      const dsModel = TextModelOption(
        providerId: 'deepseek',
        modelId: 'deepseek-reasoner',
        displayName: 'DeepSeek R1',
        badge: 'DeepSeek',
        subtitle: 'https://api.deepseek.com',
        logoAsset: 'deepseek-color',
        isOfficialNai: false,
      );
      final tpStory = TextStory(
        id: 'st_b7',
        title: '雾港列车',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        providerId: 'deepseek',
        modelId: 'deepseek-reasoner',
        params: TextGenerationParams.piBalanced,
        blocks: [
          TextStoryBlock(
            id: 'b_open',
            source: TextBlockSource.prompt,
            branches: const ['雾气漫过月台边缘。'],
            createdAt: DateTime(2026),
          ),
        ],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      const piOnlyScenario = TextScenarioTemplate(
        id: 'sc_pi_only',
        mode: TextStoryMode.adventure,
        title: '深渊考察站 · 面板特化',
        description: '专为第三方 Pi 动态面板打造的潜艇生存剧本。',
        folder: '',
        genre: '深海惊悚',
        tags: '',
        memory: '',
        authorsNote: '',
        opening: '艇体发出低沉的金属呻吟，深度计停在 3800 米。',
        isCustom: true,
        supportedEngines: [TextStoryEngine.thirdParty],
        boardBlueprint: '氧气与舱压仪表条 / 船员信任清单',
      );
      final customPiPreset = TextSamplingPreset(
        id: 'pre_pi_noir',
        name: '冷峻黑色侦探',
        description: '强约束硬派侦探文风与缓存锚点',
        engine: TextStoryEngine.thirdParty,
        params: TextGenerationParams.piBalanced.copyWith(
          presetId: 'pre_pi_noir',
          systemPromptPrefix: '保持冷峻克制的硬汉侦探视角。',
          keepThinkingHistory: true,
        ),
      );
      final customNaiPreset = TextSamplingPreset(
        id: 'pre_nai_prose',
        name: '古典文学腔',
        description: '偏低温度的官方续写采样配置',
        engine: TextStoryEngine.officialNai,
        params: TextGenerationParams.defaultPreset.copyWith(
          presetId: 'pre_nai_prose',
          temperature: 0.72,
        ),
      );

      ({TextScenarioTemplate tpl, TextStoryEngine? engine})? launched;
      ({TextStoryEngine engine, TextGenerationParams params})? appliedPreset;

      Widget wrap(NavTextPage page) => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: TextStudioView(
            data: TextStudioViewData(
              subPage: page,
              stories: [tpStory],
              activeStory: tpStory,
              lorebooks: const [],
              availableModels: const [officialModel, dsModel],
              activeModel: dsModel,
              contextAssembly: null,
              readingPrefs: const TextReadingPrefs(),
              composerMode: TextComposerMode.doAction,
              scenarios: const [
                ...TextStudioStorageService.builtInScenarios,
                piOnlyScenario,
              ],
              customPresets: [customPiPreset, customNaiPreset],
            ),
            actions: noopActions(
              onCreateFromScenario: (tpl, {engine}) =>
                  launched = (tpl: tpl, engine: engine),
              onApplyPresetForEngine: (engine, params) =>
                  appliedPreset = (engine: engine, params: params),
              onSaveCustomPreset:
                  ({
                    id,
                    required name,
                    required description,
                    required params,
                    engine = TextStoryEngine.officialNai,
                  }) {},
            ),
          ),
        ),
      );

      // 1. B7·11.2 & 11.7 + Floating Island: Main composer card paints border via foregroundDecoration, and floating dock wrapper stays transparent with zero gradient banding
      await tester.pumpWidget(wrap(NavTextPage.stories));
      await tester.pumpAndSettle();
      final dockSurface = tester.widget<Container>(
        find.byKey(const Key('text-studio-composer-dock-surface')),
      );
      expect(dockSurface.decoration, isNull);
      expect(dockSurface.color, Colors.transparent);
      final composerCard = tester.widget<AnimatedContainer>(
        find.byKey(const Key('text-studio-composer-card')),
      );
      final fgDeco = composerCard.foregroundDecoration as BoxDecoration?;
      final bgDeco = composerCard.decoration as BoxDecoration?;
      expect(fgDeco?.border, isNotNull);
      expect(bgDeco?.border, isNull);

      // Global monochrome icon check: provider SVG badge carries a ColorFilter (not rainbow)
      final badgeSvg = tester.widget<SvgPicture>(
        find.descendant(
          of: find.byKey(const Key('story-engine-badge-st_b7')),
          matching: find.byType(SvgPicture),
        ),
      );
      expect(badgeSvg.colorFilter, isNotNull);

      await tester.tap(find.byKey(const Key('rp-open-openings')));
      await tester.pumpAndSettle();
      final template = find.byKey(const Key('scenario-preview-sc_pi_only'));
      await tester.ensureVisible(template);
      await tester.pumpAndSettle();
      await tester.tap(template);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('scenario-preview-dialog-sc_pi_only')),
        findsOneWidget,
      );
      expect(find.text('以 NAI 开局'), findsNothing);
      await tester.tap(find.text('以 Pi 开局'));
      await tester.pumpAndSettle();
      expect(launched?.engine, TextStoryEngine.thirdParty);
      expect(launched?.tpl.id, 'sc_pi_only');
      await tester.tap(find.text('参数'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('session-presets')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('preset-card-pi_balanced')), findsOneWidget);
      expect(find.byKey(const Key('preset-card-pre_pi_noir')), findsOneWidget);
      expect(find.byKey(const Key('preset-card-pre_nai_prose')), findsNothing);
      expect(find.byKey(const Key('preset-card-default')), findsOneWidget);
      expect(find.byKey(const Key('preset-card-creative')), findsNothing);
      expect(find.byKey(const Key('preset-card-strict_gm')), findsNothing);
      await tester.tap(find.byKey(const Key('preset-card-pi_deep_rp')));
      await tester.pumpAndSettle();
      expect(appliedPreset?.engine, TextStoryEngine.thirdParty);
      expect(appliedPreset?.params.keepThinkingHistory, isTrue);
    },
  );

  testWidgets(
    'B8 + V2: glyph-aligned block bar, displayOnly regex, OOC director macros, Persona library, Codex labels, and ST multi-opening preview',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const dsModel = TextModelOption(
        providerId: 'deepseek',
        modelId: 'deepseek-chat',
        displayName: 'DeepSeek Chat',
        badge: 'DeepSeek',
        subtitle: 'https://api.deepseek.com',
        logoAsset: 'deepseek-color',
        isOfficialNai: false,
      );
      final persona = TextPersona(
        id: 'p_mio',
        name: '苍羽澪',
        summary: '漂泊少女',
        description: '银白及腰长发，随身携带小石子。',
        isDefault: true,
        createdAt: DateTime(2026, 12, 9),
        updatedAt: DateTime(2026, 12, 9),
      );
      const loreConst = TextLorebookEntry(
        id: 'l_const',
        storyId: 'st_v2',
        name: '叙事禁令',
        category: '规则',
        triggerMode: LorebookTriggerMode.constant,
        keys: ['少年'],
        content: '严禁替玩家决定行动。',
      );
      const loreKw = TextLorebookEntry(
        id: 'l_kw',
        storyId: 'st_v2',
        name: '小野寺旬',
        category: '角色',
        triggerMode: LorebookTriggerMode.keyword,
        keys: ['少年'],
        content: '高二少年，在鱼市帮忙。',
      );
      const regexHideStatus = TextRegexRule(
        id: 'rx_status',
        name: '隐藏旧状态标签',
        pattern: r'<status>[\s\S]*?</status>',
        replacement: '',
        stage: TextRegexStage.displayOnly,
        enabled: true,
      );
      const macro = TextDirectorMacro(
        id: 'dm_slow',
        label: '放慢节奏',
        instruction: '下一段放慢节奏，重点描写环境细节。',
      );
      final story = TextStory(
        id: 'st_v2',
        title: '汐见町的夏天',
        engine: TextStoryEngine.thirdParty,
        mode: TextStoryMode.adventure,
        providerId: 'deepseek',
        modelId: 'deepseek-chat',
        personaId: persona.id,
        memory: '海边小镇汐见町。',
        authorsNote: '克制日常感。',
        params: TextGenerationParams.piBalanced,
        blocks: [
          TextStoryBlock(
            id: 'b1',
            source: TextBlockSource.ai,
            branches: const [
              '<status>HP:100</status>坡道下面有个少年在喊你。\n海风里有味噌汤的味道。',
            ],
            createdAt: DateTime(2026, 12, 9, 10, 0),
          ),
        ],
        createdAt: DateTime(2026, 12, 9),
        updatedAt: DateTime(2026, 12, 9),
      );
      const stScenario = TextScenarioTemplate(
        id: 'sc_st_v2',
        mode: TextStoryMode.adventure,
        title: '雾港旧书店',
        description: '从酒馆卡导入的多开场白剧本',
        folder: '',
        genre: '悬疑日常',
        tags: '酒馆导入',
        memory: '',
        authorsNote: '',
        opening: '风铃轻响，{{user}}推开了门。',
        alternateOpenings: ['暴雨倾盆，{{user}}躲进屋檐下。'],
        characterName: '雨宫澄',
        sourceFormat: 'st_v2',
        hasLegacyStatusBar: true,
        supportedEngines: [TextStoryEngine.thirdParty],
      );

      Widget wrap({
        required NavTextPage subPage,
        bool empty = false,
        TextComposerMode composerMode = TextComposerMode.doAction,
      }) {
        return MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: subPage,
                stories: [story],
                activeStory: empty ? story.copyWith(blocks: const []) : story,
                lorebooks: const [loreConst, loreKw],
                personas: [persona],
                activePersona: persona,
                regexRules: const [regexHideStatus],
                directorMacros: const [macro],
                availableModels: const [dsModel],
                activeModel: dsModel,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: composerMode,
                scenarios: const [stScenario],
              ),
              actions: noopActions(
                onImportSillyTavernCard: () async => stScenario,
                onImportSillyTavernPreset: () {},
              ),
            ),
          ),
        );
      }

      // 1. Studio canvas: B8 12.1 aligned vertical bar does NOT extend over bottom action row,
      // and displayOnly regex hides <status> without mutating original block text.
      await tester.pumpWidget(wrap(subPage: NavTextPage.stories));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-topbar-persona-btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-board-persona-card')),
        findsOneWidget,
      );
      final barFinder = find.byKey(const Key('text-studio-block-bar-b1'));
      final cardFinder = find.byType(TextStudioStoryBlockCard);
      // #5 语义竖线收窄：常规 AI 正文不再展示左侧竖线，保持干净书页感
      expect(barFinder, findsNothing);
      expect(cardFinder, findsOneWidget);
      // displayOnly regex stripped <status>HP:100</status> from rendered view
      expect(find.textContaining('HP:100'), findsNothing);
      expect(find.textContaining('坡道下面有个'), findsOneWidget);
      expect(find.textContaining('海风里有味噌汤的味道'), findsOneWidget);

      // 2. OOC mode exposes Director Macro strip
      await tester.pumpWidget(
        wrap(subPage: NavTextPage.stories, composerMode: TextComposerMode.ooc),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-director-macros-bar')),
        findsOneWidget,
      );
      expect(find.text('放慢节奏'), findsOneWidget);

      // 3. Codex page (3.1): independent Codex with 角色与实体库 & 通用素材库
      await tester.pumpWidget(wrap(subPage: NavTextPage.lorebook));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-group-personas')), findsOneWidget);
      await tester.tap(find.byKey(const Key('codex-group-personas')));
      await tester.pumpAndSettle();
      expect(find.text('苍羽澪'), findsWidgets);

      await tester.pumpWidget(wrap(subPage: NavTextPage.stories, empty: true));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rp-open-openings')));
      await tester.pumpAndSettle();
      expect(find.text('导入酒馆卡'), findsOneWidget);
      await tester.tap(find.byKey(const Key('scenario-preview-sc_st_v2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('scenario-opening-pager')), findsOneWidget);
      expect(find.textContaining('苍羽澪推开了门'), findsOneWidget);
      await tester.tap(find.byKey(const Key('opening-next')));
      await tester.pumpAndSettle();
      expect(find.textContaining('苍羽澪躲进屋檐下'), findsOneWidget);
    },
  );

  testWidgets(
    'B9: custom lore categories grouped sidebar, official NAI strict alignment, autoCompact default true & concise copy',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // B9-5: TextGenerationParams.autoCompact defaults to true and persists explicit false
      expect(const TextGenerationParams().autoCompact, isTrue);
      expect(
        TextGenerationParams.fromJson(const {
          'presetId': 'default',
        }).autoCompact,
        isTrue,
      );
      expect(
        TextGenerationParams.fromJson(
          const TextGenerationParams(autoCompact: false).toJson(),
        ).autoCompact,
        isFalse,
      );

      // 1. Official NAI story: strictly aligned with NovelAI official (no Persona, no Forge, no Regex, no Suggestions, no Adventure Notes, no Fork)
      const officialModel = TextModelOption(
        modelId: TextModels.xialongV1,
        displayName: 'Xialong v1',
        badge: 'Opus',
        subtitle: 'Official',
        isOfficialNai: true,
      );
      const thirdPartyModel = TextModelOption(
        modelId: 'deepseek-chat',
        displayName: 'DeepSeek',
        badge: 'DeepSeek',
        subtitle: 'Third Party',
        isOfficialNai: false,
        providerId: 'deepseek',
      );
      final persona = TextPersona(
        id: 'p_official_test',
        name: '苍羽澪',
        description: '不应出现在官方 NAI',
        createdAt: DateTime(2026, 12, 9),
        updatedAt: DateTime(2026, 12, 9),
      );
      final officialStory = TextStory(
        id: 'st_official_b9',
        title: '官方纯正测试',
        engine: TextStoryEngine.officialNai,
        mode: TextStoryMode.adventure,
        modelId: TextModels.xialongV1,
        memory: '林雾是守夜人。',
        authorsNote: '[ 保持悬疑 ]',
        adventureNotes: const TextAdventureNotes(
          location: '钟楼三层',
          statuses: ['警觉'],
          items: ['煤油灯'],
        ),
        suggestions: const [
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '不应显示',
            text: '不应显示建议',
          ),
        ],
        stageState: const TextStoryStageState(
          composerFx: TextComposerAuraFx.embers,
          composerTone: 'err',
        ),
        stageEntities: const [
          TextStageEntity(
            id: 'linye',
            name: '林夜',
            variants: [
              TextStageSpriteVariant(
                id: 'neutral',
                fileName: 'linye_neutral.png',
              ),
            ],
          ),
        ],
        stageBackdrops: const [
          TextStageBackdropAsset(
            id: 'corridor',
            name: '走廊',
            fileName: 'corridor.png',
          ),
        ],
        blocks: [
          TextStoryBlock(
            id: 'b_off_1',
            source: TextBlockSource.ai,
            branches: const ['<status>原样保留</status>海雾漫过防波堤。'],
            createdAt: DateTime(2026, 12, 9),
          ),
        ],
        createdAt: DateTime(2026, 12, 9),
        updatedAt: DateTime(2026, 12, 9),
      );
      const rxRule = TextRegexRule(
        id: 'rx_b9',
        name: '隐藏标签',
        pattern: r'<status>.*?</status>',
        replacement: '',
        stage: TextRegexStage.displayOnly,
        enabled: true,
      );
      final officialAssembly = TextContextAssembly.assemble(
        story: officialStory,
        availableLorebooks: const [],
        persona: persona,
      );

      const officialBoundaryKey = Key('b9-official-boundary');
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: RepaintBoundary(
              key: officialBoundaryKey,
              child: TextStudioView(
                data: TextStudioViewData(
                  subPage: NavTextPage.stories,
                  stories: [officialStory],
                  activeStory: officialStory,
                  lorebooks: const [],
                  personas: [persona],
                  activePersona: null,
                  regexRules: const [rxRule],
                  availableModels: const [officialModel, thirdPartyModel],
                  activeModel: officialModel,
                  contextAssembly: officialAssembly,
                  readingPrefs: const TextReadingPrefs(),
                  composerMode: TextComposerMode.doAction,
                  visualStageRewinding: true,
                  scenarios: const [],
                ),
                actions: noopActions(
                  onBindStoryPersona: (_, __) {},
                  onForkStoryFromBlock: (_, {title}) {},
                  onUpsertRegexRule: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Official NAI hides topbar Persona, quick suggestions, adventure notes, composer aura FX, visual stage layers & rewind banner, and does NOT strip regex
      expect(
        find.byKey(const Key('text-studio-topbar-persona-btn')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-suggestions-scroll')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-composer-aura-embers')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-visual-rewind-banner')),
        findsNothing,
      );
      expect(find.byType(TextStudioVisualSpritesLayer), findsNothing);
      expect(find.byType(TextStudioVisualBackdropLayer), findsNothing);
      expect(find.text('不应显示'), findsNothing);
      expect(find.text('钟楼三层'), findsNothing);
      expect(find.textContaining('<status>原样保留</status>'), findsOneWidget);

      // Official NAI adventure composer popover strictly has Do / Say / Story (3 official modes, no OOC/Instruct)
      await tester.tap(
        find.byKey(const Key('text-studio-composer-mode-trigger')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-mode-opt-doAction')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-mode-opt-sayAction')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-mode-opt-story')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('text-studio-mode-opt-ooc')), findsNothing);
      expect(
        find.byKey(const Key('text-studio-mode-opt-instruct')),
        findsNothing,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Official NAI Aa reading prefs hides third-party reveal speed, visual stage, stage FX, living motion, suggestions & OOC switches
      await tester.tap(find.text('Aa'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-reveal-speed-seg')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-visual-stage-mode-seg')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-visual-bg-dim-slider')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-stage-fx-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-visual-living-motion-switch')),
        findsNothing,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Official NAI Params tab hides Forge model, global suggestions config, regex rules, soundscape & visual stage panels
      await tester.tap(find.text('参数'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-scene-forge-model-dropdown')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-suggestions-config-card')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-regex-rules-card')),
        findsNothing,
      );
      expect(find.byType(TextStudioSoundscapePanel), findsNothing);
      expect(find.byType(TextStudioVisualPanel), findsNothing);
      await captureUiuxRegion(
        tester,
        find.byKey(officialBoundaryKey),
        'b9-official-nai-params',
        const Rect.fromLTWH(1100, 0, 340, 860),
      );

      // 2. Third-party story: B9-1 bar alignment, B9-2 custom lorebook categories ('PTQ特殊异常'), grouped sidebar & concise B9-5 copy
      final tpStory = TextStory(
        id: 'st_tp_b9',
        title: 'PTQ 异常档案',
        engine: TextStoryEngine.thirdParty,
        mode: TextStoryMode.adventure,
        providerId: 'deepseek',
        modelId: 'deepseek-chat',
        lorebookCategories: const ['PTQ特殊异常', '角色'],
        blocks: [
          TextStoryBlock(
            id: 'b_tp_1',
            source: TextBlockSource.prompt,
            branches: const [
              '潮声是先从耳朵里退出去的。\n\n不是变小，是“退”——像有人把整片海往外拉了一截。\n\n更外面的那块水泥墩上，坐着一只三花猫，耳朵后贴，它也不动。',
            ],
            createdAt: DateTime(2026, 12, 9, 10, 0),
          ),
          TextStoryBlock(
            id: 'b_tp_2',
            source: TextBlockSource.doAction,
            branches: const ['缓步走近水泥墩，观察那只三花猫的反应。'],
            createdAt: DateTime(2026, 12, 9, 10, 1),
          ),
          TextStoryBlock(
            id: 'b_tp_3',
            source: TextBlockSource.oocAi,
            branches: const ['已为你收容「PTQ-017 潮声」档案，并挂载自定义分类。'],
            createdAt: DateTime(2026, 12, 9, 10, 2),
          ),
        ],
        createdAt: DateTime(2026, 12, 9),
        updatedAt: DateTime(2026, 12, 9),
      );
      const customLore = [
        TextLorebookEntry(
          id: 'l_ptq',
          storyId: 'st_tp_b9',
          name: 'PTQ-017 潮声',
          category: 'PTQ特殊异常',
          keys: ['潮声'],
          content: '不可逆时空回响异常。',
        ),
        TextLorebookEntry(
          id: 'l_ptq2',
          storyId: 'st_tp_b9',
          name: '停摆的钟与退潮',
          category: 'PTQ特殊异常',
          keys: ['钟楼'],
          content: '退潮时滩上会露出不属于这里的东西。',
        ),
        TextLorebookEntry(
          id: 'l_char',
          storyId: 'st_tp_b9',
          name: '三花猫「盐」',
          category: '角色',
          keys: ['三花猫'],
          content: '爱坐在防波堤最外面的水泥墩上。',
        ),
        TextLorebookEntry(
          id: 'l_uncat',
          storyId: 'st_tp_b9',
          name: '防波堤随记',
          category: '',
          keys: ['水泥墩'],
          content: '未分类的旧笔记。',
        ),
      ];
      final tpStats = ThirdPartyContextStats.compute(
        story: tpStory,
        availableLorebooks: customLore,
        contextWindow: 128000,
      );

      const tpBoundaryKey = Key('b9-tp-boundary');
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: RepaintBoundary(
              key: tpBoundaryKey,
              child: TextStudioView(
                data: TextStudioViewData(
                  subPage: NavTextPage.stories,
                  stories: [tpStory],
                  activeStory: tpStory,
                  lorebooks: customLore,
                  availableModels: const [officialModel, thirdPartyModel],
                  activeModel: thirdPartyModel,
                  contextAssembly: null,
                  thirdPartyContextStats: tpStats,
                  readingPrefs: const TextReadingPrefs(),
                  composerMode: TextComposerMode.doAction,
                  scenarios: const [],
                ),
                actions: noopActions(
                  onUpdateLorebookCategories:
                      ({
                        storyId,
                        groupId,
                        required categories,
                        categoryIcons,
                        renames = const {},
                        deleted = const {},
                      }) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Lorebook tab: always-visible filter bar & collapsible custom category sections
      await tester.tap(find.text('世界书'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-lore-filter-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-lore-group-PTQ特殊异常')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-lore-group-角色')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('text-studio-lore-group-')), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-lore-manage-categories-btn')),
        findsOneWidget,
      );

      // Capture real-font prose bar alignment + grouped lorebook sidebar
      await captureUiuxRegion(
        tester,
        find.byKey(tpBoundaryKey),
        'b9-prose-bar-alignment',
        const Rect.fromLTWH(280, 50, 760, 420),
      );
      await captureUiuxRegion(
        tester,
        find.byKey(tpBoundaryKey),
        'b9-lorebook-sidebar',
        const Rect.fromLTWH(1100, 0, 340, 760),
      );

      // Expand one lore card -> verify inline custom category switcher renders
      await tester.tap(find.text('PTQ-017 潮声'));
      await tester.pumpAndSettle();
      expect(find.text('+ 新分类'), findsOneWidget);
      await captureUiuxRegion(
        tester,
        find.byKey(tpBoundaryKey),
        'b9-lorebook-sidebar-expanded',
        const Rect.fromLTWH(1100, 0, 340, 760),
      );

      // Open New Entry dialog -> verify no duplicated "（逗号分隔）（逗号分隔）"
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();
      expect(find.textContaining('（逗号分隔）（逗号分隔）'), findsNothing);
      expect(find.text('PTQ特殊异常'), findsWidgets);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // Switch to Params tab -> verify B9-5 concise labels & default-on autoCompact
      await tester.tap(find.text('参数'));
      await tester.pumpAndSettle();
      expect(find.text('自动压缩'), findsOneWidget);
      expect(find.text('高水位自动压缩'), findsNothing);
      expect(find.textContaining('防止依赖历史思维链的模型降智'), findsOneWidget);
      expect(find.textContaining('最最前面'), findsNothing);
      await captureUiuxRegion(
        tester,
        find.byKey(tpBoundaryKey),
        'b9-third-party-params',
        const Rect.fromLTWH(1100, 0, 340, 860),
      );
    },
  );

  testWidgets(
    'B10: folders tree, no excerpt, lorebook 3-tier icons & rails, modules tray, and 3-mode pixel matrix suggestions',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const thirdPartyModel = TextModelOption(
        modelId: 'glm-5.3',
        displayName: 'glm-5.3',
        badge: 'GLM',
        subtitle: 'Third Party',
        isOfficialNai: false,
        providerId: 'zhipu',
      );
      final now = DateTime(2026, 12, 9, 14, 0);
      final folders = <TextStoryFolder>[
        TextStoryFolder(
          id: 'fld_mio',
          name: '苍羽澪的冒险',
          iconName: 'feather',
          order: 0,
          createdAt: now,
        ),
        TextStoryFolder(
          id: 'fld_ptq',
          name: 'PTQ 异常收容档案',
          iconName: 'anomaly',
          collapsed: true,
          order: 1,
          createdAt: now,
        ),
      ];
      var activeStory = TextStory(
        id: 'st_mio_summer',
        title: '汐见町的夏天',
        folderId: 'fld_mio',
        engine: TextStoryEngine.thirdParty,
        mode: TextStoryMode.adventure,
        providerId: 'zhipu',
        modelId: 'glm-5.3',
        lorebookCategories: const [
          'PTQ特殊异常',
          '角色',
          '地点',
          '道具',
          '势力',
          '规则',
          '记忆碎片',
          '海岸仪式',
        ],
        lorebookCategoryIcons: const {
          'PTQ特殊异常': 'anomaly',
          '地点': 'torii',
          '记忆碎片': 'hourglass',
          '海岸仪式': 'wave',
        },
        params: TextGenerationParams.piBalanced.copyWith(
          promptModules: const [
            TextPromptModule(
              id: 'm_style',
              name: '叙事文风与感官细节',
              content: '以克制、细腻的文学笔法推进剧情，多用光线与温度描写。',
              enabled: true,
            ),
            TextPromptModule(
              id: 'm_agency',
              name: '严禁代演玩家行动与台词',
              content: '绝不替玩家角色决定动作、台词或心理结论。',
              enabled: true,
            ),
            TextPromptModule(
              id: 'm_pacing',
              name: '去机械复读与模板腔',
              content: '严禁机械复述玩家刚输入的动作。',
              enabled: true,
            ),
            TextPromptModule(
              id: 'm_drama',
              name: '深层戏剧张力',
              content: '按需开启的强冲突模块。',
              enabled: false,
            ),
          ],
        ),
        suggestions: const [
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '蹲下摸摸三花猫',
            text: '缓步走近水泥墩，伸手在三花猫面前停住让它闻一闻',
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '检视防波堤潮线',
            text: '低头观察退潮后水泥堤壁上留下的深色水痕与贝壳',
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '望向旧钟楼方向',
            text: '抬头循着海风传来的方向望向坡道尽头的停摆钟楼',
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.sayAction,
            label: '轻声招呼阿婆',
            text: '阿婆，今天的退潮好像比平时早了一点？',
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.sayAction,
            label: '询问旧书店招牌',
            text: '这家写着「凪」字的旧书店，平时什么时候开门呀？',
          ),
        ],
        blocks: [
          TextStoryBlock(
            id: 'b_mio_1',
            source: TextBlockSource.prompt,
            branches: const [
              '潮声是先从耳朵里退出去的。不是变小，是“退”——像有人把整片海往外拉了一截。\n\n苍羽澪赤脚踩在发烫的水泥防波堤上，远处汐见町的旧钟楼停在五点四十七分，一动不动。',
            ],
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now.subtract(const Duration(minutes: 6)),
      );
      final secondMioStory = TextStory(
        id: 'st_mio_train',
        title: '雪原夜行电车',
        folderId: 'fld_mio',
        engine: TextStoryEngine.thirdParty,
        mode: TextStoryMode.adventure,
        providerId: 'zhipu',
        modelId: 'glm-5.3',
        blocks: [
          TextStoryBlock(
            id: 'b_train_1',
            source: TextBlockSource.prompt,
            branches: const ['车窗外的雪原漫无边际，这段摘要绝不应出现在左侧故事卡上。'],
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now.subtract(const Duration(hours: 2)),
      );
      final rootStory = TextStory(
        id: 'st_root_1',
        title: '雾港钟楼 · 独立支线',
        engine: TextStoryEngine.thirdParty,
        mode: TextStoryMode.story,
        providerId: 'zhipu',
        modelId: 'glm-5.3',
        genre: '奇幻悬疑',
        blocks: [
          TextStoryBlock(
            id: 'b_root_1',
            source: TextBlockSource.prompt,
            branches: const ['这段独立故事摘要也不应出现在左侧列表卡片中。'],
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now.subtract(const Duration(hours: 5)),
      );
      const lore = [
        TextLorebookEntry(
          id: 'l_mio',
          storyId: 'st_mio_summer',
          name: '苍羽澪',
          category: '角色',
          iconName: 'feather',
          keys: ['苍羽澪', '澪'],
          content:
              '在无数世界之间漂泊的银发少女，头顶有一小撮呆毛，总想找一个「家」。\n外表约十四岁，蓝白偏大的连帽外套、灰色高帮战术靴，斜挎旧帆布包。',
        ),
        TextLorebookEntry(
          id: 'l_ptq_tide',
          storyId: 'st_mio_summer',
          name: 'PTQ-017 潮声',
          category: 'PTQ特殊异常',
          keys: ['潮声'],
          content: '不可逆时空回响异常，退潮前五分钟所有背景海浪声会突然抽空。',
        ),
        TextLorebookEntry(
          id: 'l_town',
          storyId: 'st_mio_summer',
          name: '汐见町',
          category: '地点',
          keys: ['汐见町'],
          content: '停留在旧夏日的海边小镇，坡道尽头是总差半拍的旧钟楼。',
        ),
        TextLorebookEntry(
          id: 'l_clock',
          storyId: 'st_mio_summer',
          name: '停摆的钟与退潮',
          category: '记忆碎片',
          keys: ['钟楼'],
          content: '钟楼指针常年停在 17:47。',
        ),
        TextLorebookEntry(
          id: 'l_uncat',
          storyId: 'st_mio_summer',
          name: '旧书店「凪」',
          category: '',
          keys: ['旧书店'],
          content: '藏在防波堤坡道旁的小书店。',
        ),
      ];

      var composerMode = TextComposerMode.doAction;
      TextComposerMode? refreshedMode;
      String? movedStoryId;
      String? movedToFolderId = '__unset__';
      ({String name, String? iconName})? createdFolder;
      var liveAnimationMode = false;

      const boundaryKey = Key('b10-workbench-boundary');
      final sharedGroups = <TextLorebookGroup>[
        TextLorebookGroup(
          id: 'grp_mio_rules',
          name: '苍羽澪 · 漂泊者规则',
          createdAt: now,
        ),
        TextLorebookGroup(
          id: 'grp_ptq_common',
          name: 'PTQ 异常局通用档案',
          createdAt: now,
        ),
      ];

      Future<void> pumpStudio() async {
        final stats = ThirdPartyContextStats.compute(
          story: activeStory,
          availableLorebooks: lore,
          contextWindow: 128000,
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: !liveAnimationMode),
                child: child!,
              ),
              home: Scaffold(
                body: TextStudioView(
                  data: TextStudioViewData(
                    subPage: NavTextPage.stories,
                    stories: [activeStory, secondMioStory, rootStory],
                    folders: folders,
                    activeStory: activeStory,
                    lorebooks: lore,
                    lorebookGroups: sharedGroups,
                    availableModels: const [thirdPartyModel],
                    activeModel: thirdPartyModel,
                    contextAssembly: null,
                    thirdPartyContextStats: stats,
                    readingPrefs: const TextReadingPrefs(),
                    composerMode: composerMode,
                    directorMacros: TextDirectorMacro.defaults,
                    scenarios: const [],
                  ),
                  actions: noopActions(
                    onSetComposer: (m) => composerMode = m,
                    onUpdateParams: (p) =>
                        activeStory = activeStory.copyWith(params: p),
                    onRefreshSuggestionsForMode: (m) => refreshedMode = m,
                    onOpenBoardAgent: ({focusCard}) {},
                    onCompactNow: () {},
                    onCreateFolder: ({required name, iconName}) =>
                        createdFolder = (name: name, iconName: iconName),
                    onUpdateFolder:
                        (
                          id, {
                          name,
                          iconName,
                          clearIconName = false,
                          collapsed,
                        }) {},
                    onDeleteFolder: (_) {},
                    onMoveStoryToFolder: (sid, fid) {
                      movedStoryId = sid;
                      movedToFolderId = fid;
                    },
                    onToggleStoryLoreGroup: (sid, gid) {
                      final next = List<String>.from(
                        activeStory.attachedLoreGroupIds,
                      );
                      if (!next.remove(gid)) next.add(gid);
                      activeStory = activeStory.copyWith(
                        attachedLoreGroupIds: next,
                      );
                    },
                    onUpdateLorebookCategories:
                        ({
                          storyId,
                          groupId,
                          required categories,
                          categoryIcons,
                          renames = const {},
                          deleted = const {},
                        }) {},
                  ),
                ),
              ),
            ),
          ),
        );
        if (liveAnimationMode) {
          await tester.pump(const Duration(milliseconds: 260));
        } else {
          await tester.pumpAndSettle();
        }
      }

      await pumpStudio();

      // B10-6: Left sidebar story cards no longer render 2-line prose excerpt
      expect(find.textContaining('这段摘要绝不应出现在左侧故事卡上'), findsNothing);
      expect(find.textContaining('这段独立故事摘要也不应出现在左侧列表卡片中'), findsNothing);
      expect(find.text('汐见町的夏天'), findsWidgets);
      expect(find.text('雪原夜行电车'), findsOneWidget);
      expect(find.text('雾港钟楼 · 独立支线'), findsOneWidget);

      // B10-7: Workspace folders tree renders expanded & collapsed folders + new folder button
      expect(find.byKey(const Key('text-studio-new-folder')), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-folder-fld_mio')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-folder-fld_ptq')),
        findsOneWidget,
      );

      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-left-folders',
        const Rect.fromLTWH(0, 0, 275, 560),
      );

      // Verify unified Scheme B「组件维护」hazard-stripe capsule renders cleanly in Dynamic Board header
      expect(find.byType(MaintenanceHazardButton), findsOneWidget);
      expect(find.text('组件维护'), findsOneWidget);
      expect(find.text('工匠'), findsNothing);
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-board-maintenance',
        const Rect.fromLTWH(1090, 0, 350, 340),
      );

      // Drag root story into collapsed PTQ folder
      await tester.drag(
        find.byKey(const Key('text-studio-story-draggable-st_root_1')),
        tester.getCenter(
              find.byKey(const Key('text-studio-folder-header-fld_ptq')),
            ) -
            tester.getCenter(
              find.byKey(const Key('text-studio-story-draggable-st_root_1')),
            ),
      );
      await tester.pumpAndSettle();
      expect(movedStoryId, 'st_root_1');
      expect(movedToFolderId, 'fld_ptq');

      // B10-5: Do mode shows 7x7 pixel chevron icon & strictly do suggestions (no say pills, no '行动' text label)
      expect(
        find.byKey(const Key('text-studio-mode-pixel-icon-doAction')),
        findsOneWidget,
      );
      final composerCardRect = tester.getRect(
        find.byKey(const Key('text-studio-composer-card')),
      );
      final modeIconRect = tester.getRect(
        find.byKey(const Key('text-studio-mode-pixel-icon-doAction')),
      );
      expect(
        modeIconRect.left - composerCardRect.left,
        inInclusiveRange(6.0, 9.0),
      );
      expect(find.text('蹲下摸摸三花猫'), findsOneWidget);
      expect(find.text('轻声招呼阿婆'), findsNothing);
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-composer-do',
        const Rect.fromLTWH(280, 695, 800, 195),
      );

      // Switch to Say mode -> shows warm-amber bubble pixel icon & strictly say suggestions, refresh targets sayAction
      composerMode = TextComposerMode.sayAction;
      await pumpStudio();
      expect(
        find.byKey(const Key('text-studio-mode-pixel-icon-sayAction')),
        findsOneWidget,
      );
      expect(find.text('轻声招呼阿婆'), findsOneWidget);
      expect(find.text('蹲下摸摸三花猫'), findsNothing);
      await tester.tap(
        find.byKey(const Key('text-studio-refresh-suggestions')),
      );
      await tester.pump();
      expect(refreshedMode, TextComposerMode.sayAction);
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-composer-say',
        const Rect.fromLTWH(280, 695, 800, 195),
      );

      // Switch to OOC mode -> shows violet starburst pixel icon & director macros
      composerMode = TextComposerMode.ooc;
      await pumpStudio();
      expect(
        find.byKey(const Key('text-studio-mode-pixel-icon-ooc')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-director-macros-bar')),
        findsOneWidget,
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-composer-ooc',
        const Rect.fromLTWH(280, 695, 800, 195),
      );

      // Verify live animation mode ticks cleanly without errors
      liveAnimationMode = true;
      composerMode = TextComposerMode.doAction;
      await pumpStudio();
      await tester.pump(const Duration(milliseconds: 220));
      liveAnimationMode = false;
      await pumpStudio();

      // B10-1, B10-2, B10-3: Lorebook tab shows horizontal scrollable filter rail, 3-tier icons, tall content box, no ellipsis
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('text-studio-inspector')),
          matching: find.text('世界书'),
        ),
      );
      await tester.pumpAndSettle();
      final loreFilterBar = find.byKey(
        const Key('text-studio-lore-filter-bar'),
      );
      expect(loreFilterBar, findsOneWidget);
      final loreFilterScroll = tester.state<ScrollableState>(
        find.descendant(of: loreFilterBar, matching: find.byType(Scrollable)),
      );
      expect(loreFilterScroll.position.maxScrollExtent, greaterThan(0));
      // Mounted packs collapsible tray (3.1): 0-mounted shows '+ 挂载' -> expand -> mount 1 -> collapse shows ONLY mounted
      expect(
        find.byKey(const Key('text-studio-shared-groups-tray')),
        findsOneWidget,
      );
      expect(find.text('+ 挂载'), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-shared-group-chip-grp_mio_rules')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const Key('text-studio-shared-groups-toggle')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-shared-group-chip-grp_mio_rules')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-shared-group-chip-grp_ptq_common')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('text-studio-shared-group-chip-grp_mio_rules')),
      );
      await pumpStudio();
      await tester.tap(
        find.byKey(const Key('text-studio-shared-groups-toggle')),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 包 · + 挂载'), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-shared-group-chip-grp_mio_rules')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-shared-group-chip-grp_ptq_common')),
        findsNothing,
      );

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('text-studio-inspector')),
          matching: find.text('苍羽澪'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('高级触发'), findsOneWidget);
      expect(find.text('高级触发…'), findsNothing);
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-lorebook-icons-rail',
        const Rect.fromLTWH(1090, 0, 350, 860),
      );

      // Open Create Folder dialog + nested Icon Picker dialog -> verify clean layout & submit
      await tester.tap(find.byKey(const Key('text-studio-new-folder')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('folder-dialog-icon-btn')));
      await tester.pumpAndSettle();
      expect(find.text('选择文件夹图标'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('text-studio-icon-option-torii')),
      );
      await tester.tap(find.byKey(const Key('text-studio-icon-option-torii')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('folder-dialog-name-input')),
        '海边怪谈集',
      );
      await tester.tap(find.byKey(const Key('folder-dialog-confirm-btn')));
      await tester.pumpAndSettle();
      expect(createdFolder?.name, '海边怪谈集');
      expect(createdFolder?.iconName, 'torii');

      // B10-4: Params tab shows inline extended capsule tray for modular static presets & disables a pill in place
      await tester.tap(find.text('参数'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('text-studio-modules-tray')), findsOneWidget);
      expect(find.text('模块化静态预设'), findsOneWidget);
      expect(find.text('配置模块化静态预设…'), findsNothing);
      expect(
        find.byKey(const Key('text-studio-module-pill-m_style')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-module-pill-m_drama')),
        findsNothing,
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-modules-tray',
        const Rect.fromLTWH(1090, 0, 350, 760),
      );

      // Disable one module directly via its capsule ×
      await tester.tap(
        find.byKey(const Key('text-studio-module-pill-disable-m_pacing')),
      );
      await pumpStudio();
      expect(
        find.byKey(const Key('text-studio-module-pill-m_pacing')),
        findsNothing,
      );
      expect(
        activeStory.params.promptModules
            .firstWhere((m) => m.id == 'm_pacing')
            .enabled,
        isFalse,
      );

      // Open redesigned Scheme B context capsule & compact upward Context Summary Popover (#3)
      expect(
        find.byKey(const Key('text-studio-context-capsule')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('text-studio-context-capsule')));
      await tester.pumpAndSettle();
      final popover = find.byKey(
        const Key('text-studio-third-party-context-popover'),
      );
      expect(popover, findsOneWidget);
      expect(
        find.descendant(of: popover, matching: find.text('上下文构成')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: popover, matching: find.text('静态前缀')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: popover, matching: find.text('世界书')),
        findsOneWidget,
      );
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b10-context-dialog',
        tester.getRect(popover).inflate(12),
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Honest empty state when promptModules is empty (never secretly pre-fills 4/5)
      activeStory = activeStory.copyWith(
        params: activeStory.params.copyWith(promptModules: const []),
      );
      await pumpStudio();
      expect(find.textContaining('暂未启用预设模块'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('text-studio-configure-modules-btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('载入推荐模板'), findsWidgets);
      expect(find.text('新增空白模块'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'B11: user edit dual-insurance Send/Save-only buttons and empty OOC streaming caret width + bar alignment',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 9, 17, 30);
      const thirdPartyModel = TextModelOption(
        modelId: 'glm-5.3',
        displayName: 'glm-5.3',
        badge: 'GLM',
        subtitle: 'ThirdParty',
        providerId: 'prov_zhipu',
        isOfficialNai: false,
        protocol: 'openaiChatCompletions',
        contextLimit: 128000,
      );

      final boundaryKey = GlobalKey();
      String? savedOnlyText;
      String? resentText;
      String? resentBlockId;

      var blocks = <TextStoryBlock>[
        TextStoryBlock(
          id: 'b_open',
          source: TextBlockSource.prompt,
          branches: const ['潮声退去，防波堤在暮色里显得格外安静。'],
          createdAt: now,
        ),
        TextStoryBlock(
          id: 'b_ooc_u1',
          source: TextBlockSource.oocUser,
          branches: const ['ok，目前我还在开发这个RP框架，你觉得目前的框架怎么样？'],
          createdAt: now,
        ),
        TextStoryBlock(
          id: 'b_ooc_a1',
          source: TextBlockSource.oocAi,
          branches: const [''],
          createdAt: now,
        ),
      ];
      var generating = true;

      Future<void> pumpB11() async {
        final story = TextStory(
          id: 'st_b11',
          title: '汐见町的夏天',
          mode: TextStoryMode.adventure,
          engine: TextStoryEngine.thirdParty,
          modelId: thirdPartyModel.modelId,
          providerId: thirdPartyModel.providerId,
          blocks: blocks,
          createdAt: now,
          updatedAt: now,
        );
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: Scaffold(
                body: TextStudioView(
                  data: TextStudioViewData(
                    subPage: NavTextPage.stories,
                    stories: [story],
                    activeStory: story,
                    lorebooks: const [],
                    availableModels: const [thirdPartyModel],
                    activeModel: thirdPartyModel,
                    contextAssembly: null,
                    thirdPartyContextStats: ThirdPartyContextStats.compute(
                      story: story,
                      availableLorebooks: const [],
                      contextWindow: 128000,
                    ),
                    readingPrefs: const TextReadingPrefs(),
                    composerMode: TextComposerMode.ooc,
                    generating: generating,
                    scenarios: const [],
                  ),
                  actions: noopActions(
                    onEditBlock: (id, text) => savedOnlyText = '$id:$text',
                    onEditAndResendBlock: (id, text) {
                      resentBlockId = id;
                      resentText = text;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // 1. Empty streaming OOC AI block: caret stays crisp 2px (NOT stretched full-width) & bar bottom aligns with caret
      await pumpB11();
      final caretFinder = find.byKey(const Key('text-studio-streaming-caret'));
      final barFinder = find.byKey(const Key('text-studio-block-bar-b_ooc_a1'));
      expect(caretFinder, findsOneWidget);
      expect(barFinder, findsOneWidget);
      final caretRect = tester.getRect(caretFinder);
      final barRect = tester.getRect(barFinder);
      expect(caretRect.width, lessThanOrEqualTo(4.0));
      expect((barRect.bottom - caretRect.bottom).abs(), lessThanOrEqualTo(2.0));
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b11-ooc-streaming-caret',
        const Rect.fromLTWH(280, 220, 780, 260),
      );

      // 2. Finish streaming -> edit middle user OOC block -> dual-insurance shows 取消 Esc + 仅保存 + 发送 Ctrl↵
      generating = false;
      blocks = [
        blocks[0],
        blocks[1],
        TextStoryBlock(
          id: 'b_ooc_a1',
          source: TextBlockSource.oocAi,
          branches: const ['框架衔接很顺畅，子代理回执也很清晰。'],
          createdAt: now,
        ),
      ];
      await pumpB11();
      await tester.tap(find.textContaining('目前我还在开发这个RP框架'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.textContaining('目前我还在开发这个RP框架'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-edit-save-only-btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-edit-send-btn')),
        findsOneWidget,
      );
      expect(find.text('仅保存'), findsOneWidget);
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b11-user-edit-dual',
        const Rect.fromLTWH(280, 175, 780, 240),
      );

      // Tapping 仅保存 invokes onEditBlock without resending
      await tester.enterText(
        find.byKey(const Key('text-studio-edit-field-b_ooc_u1')),
        '仅保存测试文本',
      );
      await tester.tap(find.byKey(const Key('text-studio-edit-save-only-btn')));
      await tester.pumpAndSettle();
      expect(savedOnlyText, 'b_ooc_u1:仅保存测试文本');
      expect(resentText, isNull);

      // Re-open edit and tap 发送 -> invokes onEditAndResendBlock
      await tester.tap(find.textContaining('目前我还在开发这个RP框架'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.textContaining('目前我还在开发这个RP框架'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('text-studio-edit-send-btn')));
      await tester.pumpAndSettle();
      expect(resentBlockId, 'b_ooc_u1');
      expect(resentText, contains('目前我还在开发这个RP框架'));

      // 3. When user block IS the last block -> hides 仅保存, shows only 取消 + 发送
      blocks = [blocks[0], blocks[1]];
      await pumpB11();
      await tester.tap(find.textContaining('目前我还在开发这个RP框架'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.textContaining('目前我还在开发这个RP框架'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-edit-save-only-btn')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-edit-send-btn')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'B11-B: player messages (doAction / sayAction / oocUser) align right with right-edge bar while AI & novel user prose stay left',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 9, 18, 35);
      const thirdPartyModel = TextModelOption(
        modelId: 'glm-5.3',
        displayName: 'glm-5.3',
        badge: 'GLM',
        subtitle: 'ThirdParty',
        providerId: 'prov_zhipu',
        isOfficialNai: false,
        protocol: 'openaiChatCompletions',
        contextLimit: 128000,
      );

      final boundaryKey = GlobalKey();
      final story = TextStory(
        id: 'st_b11_right',
        title: '汐见町的夏天',
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        modelId: thirdPartyModel.modelId,
        providerId: thirdPartyModel.providerId,
        blocks: [
          TextStoryBlock(
            id: 'b_open',
            source: TextBlockSource.prompt,
            branches: const ['潮声退去，防波堤在暮色里显得格外安静。小野寺旬把自行车停在路灯下，回头看你。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_do_short',
            source: TextBlockSource.doAction,
            branches: const ['顺着防波堤朝灯塔走去。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_say_short',
            source: TextBlockSource.sayAction,
            branches: const ['我没有恶意，只是想弄清楚眼前的状况。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ai_1',
            source: TextBlockSource.ai,
            branches: const ['她把风衣领子往上拉了拉，没有立刻回答，只是指了指远处已经熄灭的旧灯塔。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ooc_u_short',
            source: TextBlockSource.oocUser,
            branches: const ['ok，目前我还在开发这个RP框架，你觉得怎么样？'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ooc_u_long',
            source: TextBlockSource.oocUser,
            branches: const [
              '这是一段刻意写得比较长的幕后消息，用来验证超过右侧最大内容宽度之后，容器整体依然贴靠右侧紫色竖条，同时多行正文内部仍然保持舒适的左对齐阅读体验。',
            ],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_ooc_a',
            source: TextBlockSource.oocAi,
            branches: const ['戏外回答：右侧用户对齐与左侧 GM 回复形成了非常清晰的视觉对位。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'b_novel_user',
            source: TextBlockSource.user,
            branches: const ['海风卷起几片干枯的紫阳花瓣，沿着石阶一路滚到脚边。'],
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: Scaffold(
              body: TextStudioView(
                data: TextStudioViewData(
                  subPage: NavTextPage.stories,
                  stories: [story],
                  activeStory: story,
                  lorebooks: const [],
                  availableModels: const [thirdPartyModel],
                  activeModel: thirdPartyModel,
                  contextAssembly: null,
                  thirdPartyContextStats: ThirdPartyContextStats.compute(
                    story: story,
                    availableLorebooks: const [],
                    contextWindow: 128000,
                  ),
                  readingPrefs: const TextReadingPrefs(),
                  composerMode: TextComposerMode.doAction,
                  scenarios: const [],
                ),
                actions: noopActions(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Rect surfaceOf(String id) =>
          tester.getRect(find.byKey(Key('text-studio-block-surface-$id')));
      Rect barOf(String id) =>
          tester.getRect(find.byKey(Key('text-studio-block-bar-$id')));
      Rect bubbleOf(String id) =>
          tester.getRect(find.byKey(Key('text-studio-user-bubble-$id')));

      // #5 常规正文/开场白/小说续写去左线；仅对方幕后（oocAi）与主动事件留左侧竖线
      for (final id in ['b_open', 'b_ai_1', 'b_novel_user']) {
        expect(
          find.byKey(Key('text-studio-block-bar-$id')),
          findsNothing,
          reason: id,
        );
      }
      {
        final s = surfaceOf('b_ooc_a');
        final b = barOf('b_ooc_a');
        expect(
          (b.left - s.left).abs(),
          lessThanOrEqualTo(0.5),
          reason: 'b_ooc_a',
        );
      }

      // Right-aligned player blocks place their vertical bar at the right edge
      // and shrink-wrap short single-line text flush against the right bar (12px gap)
      for (final id in ['b_do_short', 'b_say_short', 'b_ooc_u_short']) {
        final s = surfaceOf(id);
        final b = barOf(id);
        final bubble = bubbleOf(id);
        expect((b.right - s.right).abs(), lessThanOrEqualTo(0.5), reason: id);
        expect(
          (b.left - bubble.right - 12.0).abs(),
          lessThanOrEqualTo(1.5),
          reason: '$id bubble should sit flush 12px inside right bar',
        );
        expect(
          bubble.width,
          lessThan(s.width * 0.72),
          reason: '$id short single-line text must shrink-wrap to right',
        );
      }

      // Multi-line long user OOC message caps width (~84%) and stays flush against right bar
      final longSurface = surfaceOf('b_ooc_u_long');
      final longBar = barOf('b_ooc_u_long');
      final longBubble = bubbleOf('b_ooc_u_long');
      expect((longBar.right - longSurface.right).abs(), lessThanOrEqualTo(0.5));
      expect(
        (longBar.left - longBubble.right - 12.0).abs(),
        lessThanOrEqualTo(1.5),
      );
      expect(longBubble.width, lessThanOrEqualTo(longSurface.width * 0.85));
      expect(longBubble.height, greaterThan(50.0));

      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        'b11-right-user-messages',
        const Rect.fromLTWH(270, 48, 840, 760),
      );

      // Double-tapping right-aligned doAction still enters inline edit mode cleanly
      await tester.tap(find.textContaining('顺着防波堤朝灯塔走去'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.textContaining('顺着防波堤朝灯塔走去'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('text-studio-edit-field-b_do_short')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'opening templates support removing a starter and restoring missing examples',
    (tester) async {
      String? removed;
      var restored = false;
      final tpl = TextStudioStorageService.builtInScenarios.first;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          home: Scaffold(
            body: WorkshopOpeningEditor(
              templates: [tpl],
              initialId: tpl.id,
              stories: const [],
              save: (v) => v,
              play: (_, _) {},
              remove: (id) => removed = id,
              restore: () => restored = true,
              close: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('删除').first);
      await tester.pumpAndSettle();
      expect(removed, isNull);
      await tester.tap(find.text('删除').last);
      await tester.pumpAndSettle();
      expect(removed, tpl.id);
      await tester.tap(find.byKey(const Key('opening-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复默认示例'));
      await tester.pumpAndSettle();
      expect(restored, isTrue);
    },
  );

  testWidgets(
    'Batch A (#1/#2/#4/#5/#6/#7): 1:1 popout drag/resize, clean popout & custom board headers, book header subtitle, and expandable codex description',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 12, 10, 10, 0);
      final sceneCard = TextStoryBoardCard(
        id: 'apt_13f',
        title: '雾隐公寓 · 剖面',
        kind: TextStoryBoardCardKind.scene,
        html: '<div>13F</div>',
        summary: '十三层剖面微场景',
        icon: 'tower',
        tone: '#D4B475',
        titleBorder: true,
        titleFill: false,
        updatedAt: now,
      );
      final kvCard = TextStoryBoardCard(
        id: 'case_info',
        title: '案件档案',
        kind: TextStoryBoardCardKind.kv,
        entries: const {'地点': '雾隐公寓'},
        icon: 'scroll',
        tone: '#3DD68C',
        titleBorder: true,
        titleFill: true,
        updatedAt: now,
      );
      final story = TextStory(
        id: 'story_batch_a',
        mode: TextStoryMode.adventure,
        title: '雾港夜班档案 · 第十三层',
        subtitle: '案卷编号 A-1147 · 凌晨 02:17 · 不要在深雾期按下不存在的楼层。',
        engine: TextStoryEngine.thirdParty,
        modelId: 'deepseek-v4.1',
        providerId: 'prov_opencode',
        boardCards: [sceneCard, kvCard],
        blocks: [
          TextStoryBlock(
            id: 'ba_open',
            source: TextBlockSource.prompt,
            branches: const ['凌晨两点十七分，雾隐公寓的雾涨到了六楼窗台。'],
            createdAt: now,
          ),
          TextStoryBlock(
            id: 'ba_pro',
            source: TextBlockSource.ai,
            branches: const ['电梯门在你身后无声滑开。'],
            proactive: const TextProactiveBlockMeta(
              kind: TextProactiveEventKind.event,
              tag: '突发异象',
              icon: 'skull',
              tone: 'danger',
            ),
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
      const model = TextModelOption(
        modelId: 'deepseek-v4.1',
        displayName: 'DeepSeek V4.1',
        badge: 'Pi',
        subtitle: 'OpenCode',
        providerId: 'prov_opencode',
        isOfficialNai: false,
      );
      final longGroup = TextLorebookGroup(
        id: 'grp_long',
        name: '雾港 · 异常调查科',
        description:
            '雾港市半公开部门「异常调查科」及其处理的错层现象。'
            '可复用的都市悬疑怪谈世界观包：组织架构、夜班规程、错层规则、特殊地点、拾音器与雾灯装备、'
            '关键外勤调查员档案、历史清空事件记录以及十三层电梯井未登记建筑图纸说明，'
            '支持跨多篇调查故事共享挂载并自动按触发词与粘性规则注入上下文，超长简介在此验证展开与收起交互。'
            '补充更多世界观说明以确保在宽屏 1024px 布局下也稳定超过三行阈值，从而可靠展示展开全部按钮。'
            '第五行补充：所有进入十三层错层的调查员必须在出发前登记随身拾音器编号与黄铜钥匙去向，'
            '若深雾期结束后仍未收到回传信号，夜班调度须立即封存当夜全部原始磁带并向城市测绘档案馆报备。'
            '第六行补充：本世界观包兼容官方与第三方引擎，支持关键词触发、粘性保持与递归扫描全部高级规则。',
        createdAt: now,
      );

      String? updatedSubtitle;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              sceneViewportBuilder:
                  (
                    _, {
                    required card,
                    required generating,
                    required paused,
                    required hiddenForModal,
                    required onSetState,
                    required onSendAction,
                    required onFillInput,
                  }) => Center(child: Text('SCENE:${card.id}')),
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: [story],
                activeStory: story,
                lorebooks: const [],
                lorebookGroups: [longGroup],
                availableModels: const [model],
                activeModel: model,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: noopActions(
                onOpenBoardAgent: ({focusCard}) {},
                onUpdateSubtitle: (v) => updatedSubtitle = v,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // #4 & #6: clean book header with subtitle, no round badge or legend, barless prompt + proactive left bar
      expect(
        find.byKey(const Key('text-studio-story-subtitle')),
        findsOneWidget,
      );
      expect(find.textContaining('第 1 回合'), findsNothing);
      expect(find.textContaining('世界书关键词'), findsNothing);
      expect(
        find.byKey(const Key('text-studio-block-bar-ba_open')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('text-studio-block-bar-ba_pro')),
        findsOneWidget,
      );

      // #6 inline subtitle edit
      await tester.tap(find.byKey(const Key('text-studio-story-subtitle')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('text-studio-subtitle-input')),
        '案卷 A-1147 · 十三层已开启',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(updatedSubtitle, '案卷 A-1147 · 十三层已开启');

      // #1: single maintenance entry in Board top bar; popping out scene has NO duplicate forge button or wrench
      expect(
        find.byKey(const Key('text-studio-board-forge-btn')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('text-studio-scene-popout-apt_13f')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('text-studio-scene-popout')), findsOneWidget);
      expect(
        find.byKey(const Key('text-studio-scene-popout-forge')),
        findsNothing,
      );
      expect(
        find.byType(SceneForgeIcon),
        findsOneWidget,
      ); // ONLY the top-right Board button!

      // #2: high-rate multi-delta drag tracks 1:1 without dropping 3/4 of deltas!
      final popoutBefore = tester.getRect(
        find.byKey(const Key('text-studio-scene-popout')),
      );
      final dragHandle = find.byKey(
        const Key('text-studio-scene-popout-drag-handle'),
      );
      final gesture = await tester.startGesture(tester.getCenter(dragHandle));
      // Simulate 4 rapid pointer moves BEFORE pumping a frame (1000Hz polling inside 1 60Hz frame!)
      await gesture.moveBy(const Offset(30, 20));
      await gesture.moveBy(const Offset(30, 20));
      await gesture.moveBy(const Offset(30, 20));
      await gesture.moveBy(const Offset(30, 20));
      await gesture.up();
      await tester.pumpAndSettle();
      final popoutAfter = tester.getRect(
        find.byKey(const Key('text-studio-scene-popout')),
      );
      expect(popoutAfter.left - popoutBefore.left, greaterThan(90));
      expect(popoutAfter.top - popoutBefore.top, greaterThan(55));

      // #7: Codex header renders full-width expandable description cleanly
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.lorebook,
                stories: const [],
                activeStory: null,
                lorebooks: const [],
                lorebookGroups: [longGroup],
                availableModels: const [model],
                activeModel: model,
                contextAssembly: null,
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: noopActions(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('雾港 · 异常调查科').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-header-description')), findsOneWidget);
      expect(
        find.byKey(const Key('codex-header-description-toggle')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('codex-header-description-toggle')),
      );
      await tester.pumpAndSettle();
      expect(find.text('收起简介'), findsOneWidget);
    },
  );

  testWidgets(
    'Writing Studio #9: officialNaiStoryOnly shows Pi/NAI toggle & minimal shelf, adventureOnly removes Story card',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1360, 860);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const officialModel = TextModelOption(
        modelId: 'glm-4-6',
        displayName: 'GLM-4.6',
        badge: 'NovelAI',
        subtitle: 'Official',
        isOfficialNai: true,
        providerId: 'novelai',
      );
      final naiNovel = TextStory(
        id: 'st_nai_novel_1',
        title: '雾都夜航',
        engine: TextStoryEngine.officialNai,
        mode: TextStoryMode.story,
        modelId: 'glm-4-6',
        blocks: [
          TextStoryBlock(
            id: 'b1',
            source: TextBlockSource.prompt,
            branches: const ['钟楼的指针停在零点前三分。'],
            createdAt: DateTime(2026, 12, 11, 21, 0),
          ),
        ],
        createdAt: DateTime(2026, 12, 11, 21, 0),
        updatedAt: DateTime(2026, 12, 11, 21, 5),
      );

      var switchedToPi = false;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.writing,
                workbenchScope: TextStudioWorkbenchScope.officialNaiStoryOnly,
                stories: [naiNovel],
                activeStory: naiNovel,
                lorebooks: const [],
                availableModels: const [officialModel],
                activeModel: officialModel,
                contextAssembly: TextContextAssembly.assemble(
                  story: naiNovel,
                  availableLorebooks: const [],
                ),
                readingPrefs: const TextReadingPrefs(),
                composerMode: TextComposerMode.story,
                scenarios: const [],
              ),
              actions: noopActions(
                onSwitchToWritingPi: () => switchedToPi = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. NAI 续写分栏：左上角展示 [ Pi 写作 | NAI 续写 ] 胶囊，去掉筛选行与卡片重复引擎/小说角标
      expect(
        find.byKey(const Key('writing-engine-switch-pill')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('story-engine-badge-st_nai_novel_1')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('writing-engine-opt-pi')));
      await tester.pump();
      expect(switchedToPi, isTrue);

      // 2. NAI 续写分栏点击新建直接弹出极简「新建 NovelAI 小说续写」（无引擎选择卡片）
      await tester.tap(find.byKey(const Key('text-studio-new-story')));
      await tester.pumpAndSettle();
      expect(find.text('新建 NovelAI 小说续写'), findsOneWidget);
      expect(
        find.byKey(const Key('new-story-engine-third-party')),
        findsNothing,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // 3. 互动冒险 adventureOnly：即便选 NovelAI 官方也不再出现「小说续写」二选一卡片
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: TextStudioView(
              data: const TextStudioViewData(
                subPage: NavTextPage.stories,
                workbenchScope: TextStudioWorkbenchScope.adventureOnly,
                stories: [],
                activeStory: null,
                lorebooks: [],
                availableModels: [officialModel],
                activeModel: officialModel,
                contextAssembly: null,
                readingPrefs: TextReadingPrefs(),
                composerMode: TextComposerMode.doAction,
                scenarios: [],
              ),
              actions: noopActions(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('writing-engine-switch-pill')), findsNothing);
      await tester.tap(find.byKey(const Key('text-studio-new-story')));
      await tester.pumpAndSettle();
      expect(find.text('新建互动冒险'), findsOneWidget);
      expect(
        find.byKey(const Key('new-story-engine-official')),
        findsOneWidget,
      );
      expect(find.text('Do / Say'), findsNothing);
      expect(find.text('Story'), findsNothing);
    },
  );
}
