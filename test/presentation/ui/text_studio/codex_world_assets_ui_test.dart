import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_codex_page.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_soundscape_panel.dart';

TextStudioActions _noopActions({
  ValueChanged<double>? onBgmVol,
  ValueChanged<double>? onAmbVol,
  ValueChanged<double>? onSfxVol,
  ValueChanged<String>? onToggleGeneral,
  ValueChanged<String>? onOpenCodexSection,
  void Function(String storyId, String? personaId)? onBindStoryPersona,
  VoidCallback? onReloadFromDisk,
}) => TextStudioActions(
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
  onSoundscapeSetBgmVolume: onBgmVol,
  onSoundscapeSetAmbVolume: onAmbVol,
  onSoundscapeSetSfxVolume: onSfxVol,
  onToggleStoryUseGeneralAssets: onToggleGeneral,
  onOpenCodexSection: onOpenCodexSection,
  onBindStoryPersona: onBindStoryPersona,
  onReloadFromDisk: onReloadFromDisk,
);

Widget _wrap(Widget child) => MaterialApp(
  locale: const Locale('zh'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: ThemeData.dark(useMaterial3: true),
  home: Scaffold(body: child),
);

void main() {
  testWidgets(
    'Codex 3.0 3-tier rail places 通用素材库 under 角色与实体库, exposes 4 tabs & unified 3-track mixer on Pi stories, and hides them on Official NAI',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final now = DateTime(2026, 12, 11);
      final piStory = TextStory(
        id: 'story_pi',
        mode: TextStoryMode.adventure,
        title: '十三楼电梯值班记录',
        engine: TextStoryEngine.thirdParty,
        modelId: 'gpt-5',
        providerId: 'p1',
        createdAt: now,
        updatedAt: now,
      );
      final officialStory = TextStory(
        id: 'story_nai',
        mode: TextStoryMode.story,
        title: '官方纯续写',
        engine: TextStoryEngine.officialNai,
        modelId: TextModels.xialongV1,
        createdAt: now,
        updatedAt: now,
      );
      final worldGroup = TextLorebookGroup(
        id: 'grp_1',
        name: '十三楼怪谈世界观',
        createdAt: now,
      );

      double? lastBgm;
      String? toggledGeneralStoryId;
      var reloadTapped = false;

      final data = TextStudioViewData(
        subPage: NavTextPage.lorebook,
        stories: [piStory, officialStory],
        activeStory: piStory,
        lorebooks: const [],
        lorebookGroups: [worldGroup],
        availableModels: const [
          TextModelOption(
            modelId: TextModels.xialongV1,
            displayName: 'Xialong v1',
            badge: 'Opus',
            subtitle: '',
            isOfficialNai: true,
          ),
        ],
        activeModel: const TextModelOption(
          modelId: TextModels.xialongV1,
          displayName: 'Xialong v1',
          badge: 'Opus',
          subtitle: '',
          isOfficialNai: true,
        ),
        contextAssembly: null,
        readingPrefs: const TextReadingPrefs(),
        composerMode: TextComposerMode.doAction,
        scenarios: const [],
        soundscape: const TextSoundscapeLiveState(
          bgmVolume: 0.65,
          ambVolume: 0.45,
          sfxVolume: 0.75,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          TextStudioCodexPage(
            data: data,
            actions: _noopActions(
              onBgmVol: (v) => lastBgm = v,
              onToggleGeneral: (id) => toggledGeneralStoryId = id,
              onBindStoryPersona: (_, _) {},
              onReloadFromDisk: () => reloadTapped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 通用素材库 sits directly below 角色与实体库 in top 全局资产库 section (above 故事专属)
      final personasRect = tester.getRect(
        find.byKey(const Key('codex-group-personas')),
      );
      final generalRect = tester.getRect(
        find.byKey(const Key('codex-group-unassigned')),
      );
      final storyRect = tester.getRect(
        find.byKey(const Key('codex-group-story-story_pi')),
      );
      expect(generalRect.top, greaterThan(personasRect.top));
      expect(generalRect.top, lessThan(storyRect.top));

      // 2. Third-party story shows inheritance bar + 4 subtabs
      expect(
        find.byKey(const Key('codex-story-inheritance-strip')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('codex-subtab-lore')), findsOneWidget);
      expect(find.byKey(const Key('codex-subtab-backdrops')), findsOneWidget);
      expect(find.byKey(const Key('codex-subtab-audio')), findsOneWidget);
      expect(find.byKey(const Key('codex-subtab-characters')), findsOneWidget);

      // Tapping opt-in 通用素材库 chip invokes callback for story_pi
      await tester.tap(
        find.byKey(const Key('codex-inherit-general-assets')),
      );
      await tester.pump();
      expect(toggledGeneralStoryId, 'story_pi');

      // 3. Switching to 音乐与音频 tab renders unified 3-track BGM/AMB/SFX mixer
      await tester.tap(find.byKey(const Key('codex-subtab-audio')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('codex-unified-audio-mixer')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('codex-mixer-bgm-slider')), findsOneWidget);
      expect(find.byKey(const Key('codex-mixer-amb-slider')), findsOneWidget);
      expect(find.byKey(const Key('codex-mixer-sfx-slider')), findsOneWidget);

      final bgmSlider = tester.widget<Slider>(
        find.descendant(
          of: find.byKey(const Key('codex-mixer-bgm-slider')),
          matching: find.byType(Slider),
        ),
      );
      bgmSlider.onChanged?.call(0.9);
      expect(lastBgm, closeTo(0.9, 0.001));

      // 4. Selecting Official NAI story strictly hides inheritance strip, asset subtabs, and persona binding row
      await tester.tap(find.byKey(const Key('codex-group-story-story_nai')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('codex-story-inheritance-strip')),
        findsNothing,
      );
      expect(find.byKey(const Key('codex-subtab-bar')), findsNothing);
      expect(find.text('绑定玩家人设'), findsNothing);

      // 5. Manual reload button in Codex sidebar header triggers onReloadFromDisk
      await tester.tap(find.byKey(const Key('codex-reload-disk-btn')));
      await tester.pump();
      expect(reloadTapped, isTrue);
    },
  );

  testWidgets(
    'Story right TextStudioSoundscapePanel exposes all 3 unified BGM/AMB/SFX sliders and Codex jump link',
    (tester) async {
      final now = DateTime(2026, 12, 11);
      final story = TextStory(
        id: 'story_pi',
        mode: TextStoryMode.adventure,
        title: '测试故事',
        engine: TextStoryEngine.thirdParty,
        modelId: 'gpt-5',
        providerId: 'p1',
        createdAt: now,
        updatedAt: now,
      );
      double? bgmSet;
      double? ambSet;
      double? sfxSet;
      String? jumpedSection;

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: TextStudioSoundscapePanel(
                story: story,
                state: const TextSoundscapeLiveState(
                  bgmVolume: 0.65,
                  ambVolume: 0.55,
                  sfxVolume: 0.80,
                ),
                actions: _noopActions(
                  onBgmVol: (v) => bgmSet = v,
                  onAmbVol: (v) => ambSet = v,
                  onSfxVol: (v) => sfxSet = v,
                  onOpenCodexSection: (s) => jumpedSection = s,
                ),
              ),
            ),
          ),
        ),
      );

      expect(
        find.byKey(const Key('text-studio-soundscape-bgm-slider')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-soundscape-amb-slider')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('text-studio-soundscape-sfx-slider')),
        findsOneWidget,
      );

      tester
          .widget<Slider>(
            find.descendant(
              of: find.byKey(const Key('text-studio-soundscape-bgm-slider')),
              matching: find.byType(Slider),
            ),
          )
          .onChanged
          ?.call(0.4);
      tester
          .widget<Slider>(
            find.descendant(
              of: find.byKey(const Key('text-studio-soundscape-amb-slider')),
              matching: find.byType(Slider),
            ),
          )
          .onChanged
          ?.call(0.5);
      tester
          .widget<Slider>(
            find.descendant(
              of: find.byKey(const Key('text-studio-soundscape-sfx-slider')),
              matching: find.byType(Slider),
            ),
          )
          .onChanged
          ?.call(0.6);
      expect(bgmSet, closeTo(0.4, 0.001));
      expect(ambSet, closeTo(0.5, 0.001));
      expect(sfxSet, closeTo(0.6, 0.001));

      await tester.tap(
        find.byKey(const Key('text-studio-soundscape-open-codex-btn')),
      );
      await tester.pump();
      expect(jumpedSection, 'story:story_pi:audio');
    },
  );
}
