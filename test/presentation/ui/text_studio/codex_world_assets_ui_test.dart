import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_slider.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_codex_page.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_soundscape_panel.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';

TextStudioActions _noopActions({
  ValueChanged<double>? onBgmVol,
  ValueChanged<double>? onAmbVol,
  ValueChanged<double>? onSfxVol,
  ValueChanged<String>? onToggleGeneral,
  ValueChanged<String>? onOpenCodexSection,
  void Function(String storyId, String? personaId)? onBindStoryPersona,
  VoidCallback? onReloadFromDisk,
  ValueChanged<String>? onUpgradeLorebookGroupToProject,
  void Function(String storyId, String groupId)? onResetStoryGroupExclusions,
  void Function(
    String storyId,
    String groupId, {
    String? backdropId,
    String? audioId,
    String? personaId,
    String? lorebookId,
  })?
  onToggleStoryGroupExclusion,
}) => TextStudioActions(
  onSelectStory: (_) {},
  onCreateStory: ({required mode, required title, required opening, engine}) {},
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
      ({required name, required keys, required content, storyId, groupId}) {},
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
  onUpgradeCodexPackToProject: onUpgradeLorebookGroupToProject,
  onToggleStoryLoreGroup: (_, _) {},
  onUpdateLorebookCategories:
      ({
        storyId,
        groupId,
        required categories,
        categoryIcons,
        renames = const {},
        deleted = const {},
      }) {},
  onResetStoryGroupExclusions: onResetStoryGroupExclusions,
  onToggleStoryGroupExclusion: onToggleStoryGroupExclusion,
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
    'Codex 3.1 independent sidebar removes 故事专属, supports folders & 2-tier packs, compact soundboard grid + inspector, single ? tip, and unified 3-track mixer',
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
      final folder = TextCodexFolder(
        id: 'fld_1',
        name: '奇幻与散装世界书',
        order: 0,
        createdAt: now,
      );
      final worldProject = TextLorebookGroup(
        id: 'grp_proj',
        name: '十三楼怪谈世界观',
        kind: TextCodexPackKind.project,
        order: 0,
        createdAt: now,
      );
      final lightLorebook = TextLorebookGroup(
        id: 'grp_lore',
        name: '类脑散装规则书',
        kind: TextCodexPackKind.lorebook,
        folderId: folder.id,
        order: 1,
        createdAt: now,
      );

      double? lastBgm;
      String? upgradedGroupId;
      var reloadTapped = false;

      final data = TextStudioViewData(
        subPage: NavTextPage.lorebook,
        stories: [piStory],
        activeStory: piStory,
        lorebooks: const [],
        lorebookGroups: [worldProject, lightLorebook],
        codexFolders: [folder],
        availableModels: const [
          TextModelOption(
            modelId: 'gpt-5',
            displayName: 'GPT-5',
            badge: 'OpenAI',
            subtitle: '',
            providerId: 'p1',
            isOfficialNai: false,
          ),
        ],
        activeModel: const TextModelOption(
          modelId: 'gpt-5',
          displayName: 'GPT-5',
          badge: 'OpenAI',
          subtitle: '',
          providerId: 'p1',
          isOfficialNai: false,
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
              onReloadFromDisk: () => reloadTapped = true,
              onUpgradeLorebookGroupToProject: (id) => upgradedGroupId = id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The shared catalog keeps shortcuts before folders, never listing story-local entries.
      final personasRect = tester.getRect(
        find.byKey(const Key('codex-group-personas')),
      );
      final generalRect = tester.getRect(find.byKey(const Key('codex-sounds')));
      final projectRect = tester.getRect(
        find.byKey(const Key('codex-group-shared-grp_proj')),
      );
      expect(personasRect.top, lessThan(projectRect.top));
      expect(generalRect.top, lessThan(projectRect.top));
      expect(find.byKey(const Key('codex-group-story-story_pi')), findsNothing);
      expect(find.text('故事专属'), findsNothing);
      expect(find.byKey(const Key('codex-folder-fld_1')), findsOneWidget);
      expect(
        find.byKey(const Key('codex-group-shared-grp_lore')),
        findsOneWidget,
      );

      // Full packs expose four subtabs and the three-track mixer.
      expect(find.byKey(const Key('codex-subtab-lore')), findsNothing);
      await tester.tap(find.byKey(const Key('codex-group-shared-grp_proj')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-subtab-lore')), findsOneWidget);
      expect(find.byKey(const Key('codex-subtab-backdrops')), findsOneWidget);
      expect(find.byKey(const Key('codex-subtab-audio')), findsOneWidget);
      expect(find.byKey(const Key('codex-subtab-characters')), findsOneWidget);

      await tester.tap(find.byKey(const Key('codex-subtab-audio')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('codex-unified-audio-mixer')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('codex-mixer-bgm-slider')), findsOneWidget);
      expect(find.byKey(const Key('codex-mixer-amb-slider')), findsOneWidget);
      expect(find.byKey(const Key('codex-mixer-sfx-slider')), findsOneWidget);

      final bgmSlider = tester.widget<UiSlider>(
        find.descendant(
          of: find.byKey(const Key('codex-mixer-bgm-slider')),
          matching: find.byType(UiSlider),
        ),
      );
      bgmSlider.onChanged?.call(0.9);
      expect(lastBgm, closeTo(0.9, 0.001));

      // 3. Lightweight lorebook pack hides empty visual/audio/cast subtabs and offers lossless upgrade
      await tester.tap(find.byKey(const Key('codex-return')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('codex-group-shared-grp_lore')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-subtab-backdrops')), findsNothing);
      expect(find.byKey(const Key('codex-subtab-audio')), findsNothing);
      expect(find.text('扩展为设定包'), findsOneWidget);
      await tester.tap(find.text('扩展为设定包'));
      await tester.pump();
      expect(upgradedGroupId, 'grp_lore');

      // 4. General asset pool -> 音乐与音频: compact soundboard grid + base/custom switcher + single ? tip + collapsible inspector
      await tester.tap(find.byKey(const Key('codex-return')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('codex-sounds')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-return')), findsNothing);
      expect(find.byKey(const Key('codex-books')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-audio-tab-base')), findsOneWidget);
      expect(find.byKey(const Key('codex-audio-tab-custom')), findsOneWidget);
      expect(
        find.byKey(const Key('codex-audio-scope-help-tip')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('codex-audio-inspector')), findsNothing);

      final firstBuiltinTile = find.byKey(
        Key('codex-audio-tile-builtin:${kTextBuiltinAmbSounds.first.id}'),
      );
      expect(firstBuiltinTile, findsOneWidget);
      expect(tester.getSize(firstBuiltinTile).height, 40);
      expect(
        find.descendant(of: firstBuiltinTile, matching: find.byType(Image)),
        findsNothing,
      );
      expect(
        find.descendant(of: firstBuiltinTile, matching: find.text('环境音')),
        findsNothing,
      );
      expect(find.byKey(const Key('codex-audio-kind-legend')), findsOneWidget);
      final firstSfxTile = find.byKey(
        Key('codex-audio-tile-builtin:${kTextBuiltinSfxSounds.first.id}'),
      );
      expect(firstSfxTile, findsOneWidget);
      // 点击图例中的「音效」过滤仅展示音效卡片，再点一次取消筛选
      await tester.tap(find.byKey(const Key('codex-audio-legend-sfx')));
      await tester.pumpAndSettle();
      expect(firstBuiltinTile, findsNothing);
      expect(firstSfxTile, findsOneWidget);
      await tester.tap(find.byKey(const Key('codex-audio-legend-sfx')));
      await tester.pumpAndSettle();
      expect(firstBuiltinTile, findsOneWidget);

      expect(tester.getSize(firstSfxTile).height, 40);
      await tester.tap(firstBuiltinTile);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-audio-inspector')), findsNothing);
      await tester.tap(firstBuiltinTile, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-audio-inspector')), findsOneWidget);
      expect(find.byKey(const Key('codex-audio-gain-slider')), findsOneWidget);
      // #2: Mixer header has no redundant ? tip; #3: auto-normalize switch replaces old button
      expect(
        find.descendant(
          of: find.byKey(const Key('codex-unified-audio-mixer')),
          matching: find.text('?'),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const Key('codex-audio-auto-normalize-toggle')),
        findsOneWidget,
      );
      expect(find.text('一键响度归一化'), findsNothing);

      await tester.tap(find.byKey(const Key('codex-audio-inspector-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('codex-audio-inspector')), findsNothing);

      // #1: General asset pool -> 通用词条 shows minimal default ['规则'] + '+ 管理分类'
      await tester.tap(find.byKey(const Key('codex-audio-tab-custom')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('codex-general-lore')));
      await tester.pumpAndSettle();
      expect(find.text('规则'), findsOneWidget);
      expect(find.text('势力'), findsNothing);
      expect(find.byKey(const Key('world-categories')), findsOneWidget);

      // General categories stay at the same level.
      await tester.tap(find.byKey(const Key('codex-books')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('codex-sounds')));
      await tester.pumpAndSettle();
      expect(firstBuiltinTile, findsNothing);
      await tester.tap(find.byKey(const Key('codex-audio-tab-base')));
      await tester.pumpAndSettle();
      expect(firstBuiltinTile, findsOneWidget);
      await tester.tap(find.byKey(const Key('codex-books')));
      await tester.pumpAndSettle();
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
      // The same names and controls as the sound library.
      expect(find.text('配乐'), findsOneWidget);
      expect(find.text('环境音'), findsOneWidget);
      expect(find.text('音效'), findsOneWidget);
      expect(find.text('持续声场'), findsNothing);
      expect(find.text('瞬发音效'), findsNothing);

      for (final (bus, level) in [('bgm', 0.4), ('amb', 0.5), ('sfx', 0.6)]) {
        final slider = find.descendant(
          of: find.byKey(Key('text-studio-soundscape-$bus-slider')),
          matching: find.byType(UiSlider),
        );
        final rect = tester.getRect(slider);
        await tester.tapAt(
          Offset(rect.left + rect.width * level, rect.center.dy),
        );
        await tester.pump();
      }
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

  testWidgets(
    'Story right rail (#8) displays mounted pack capsules with 已微调 badge and opens per-session tune dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final now = DateTime(2026, 12, 11);
      final worldPack = TextLorebookGroup(
        id: 'grp_13f',
        name: '十三楼怪谈 · 物业异常档案',
        stageBackdrops: const [
          TextStageBackdropAsset(
            id: 'bg_corridor',
            name: '十三楼荧光走廊',
            fileName: 'world:grp_13f/bg_corridor.png',
          ),
          TextStageBackdropAsset(
            id: 'bg_elevator',
            name: '96 号老式电梯厅',
            fileName: 'world:grp_13f/bg_elevator.png',
          ),
        ],
        createdAt: now,
      );
      final story = TextStory(
        id: 'story_pi',
        mode: TextStoryMode.adventure,
        title: '电梯值班记录',
        engine: TextStoryEngine.thirdParty,
        modelId: 'gpt-5',
        providerId: 'p1',
        attachedLoreGroupIds: const ['grp_13f'],
        attachedGroupExclusions: const {
          'grp_13f': TextStoryPackExclusions(backdropIds: {'bg_elevator'}),
        },
        createdAt: now,
        updatedAt: now,
      );
      String? resetGroupId;

      final data = TextStudioViewData(
        subPage: NavTextPage.stories,
        stories: [story],
        activeStory: story,
        lorebooks: const [],
        lorebookGroups: [worldPack],
        availableModels: const [
          TextModelOption(
            modelId: 'gpt-5',
            displayName: 'GPT-5',
            badge: 'OpenAI',
            subtitle: '',
            providerId: 'p1',
            isOfficialNai: false,
          ),
        ],
        activeModel: const TextModelOption(
          modelId: 'gpt-5',
          displayName: 'GPT-5',
          badge: 'OpenAI',
          subtitle: '',
          providerId: 'p1',
          isOfficialNai: false,
        ),
        contextAssembly: null,
        readingPrefs: const TextReadingPrefs(),
        composerMode: TextComposerMode.doAction,
        scenarios: const [],
      );

      await tester.pumpWidget(
        _wrap(
          TextStudioView(
            data: data,
            actions: _noopActions(
              onToggleStoryGroupExclusion:
                  (_, _, {backdropId, audioId, personaId, lorebookId}) {},
              onResetStoryGroupExclusions: (_, gid) => resetGroupId = gid,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Switch right inspector rail to the 世界书 tab
      await tester.tap(find.text('世界书').last);
      await tester.pump(const Duration(milliseconds: 250));

      expect(
        find.byKey(const Key('text-studio-shared-groups-tray')),
        findsOneWidget,
      );
      expect(find.text('十三楼怪谈 · 物业异常档案'), findsOneWidget);
      expect(find.text('已微调'), findsOneWidget);

      await tester.tap(find.text('十三楼怪谈 · 物业异常档案'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const Key('story-pack-tune-dialog-grp_13f')),
        findsOneWidget,
      );
      expect(find.text('十三楼荧光走廊'), findsOneWidget);
      expect(find.text('96 号老式电梯厅'), findsOneWidget);

      await tester.tap(find.byKey(const Key('story-pack-tune-restore-btn')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(resetGroupId, 'grp_13f');
    },
  );
}
