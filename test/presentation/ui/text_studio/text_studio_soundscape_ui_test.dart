import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_dice_ui.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_soundscape_panel.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';

import '../../../helpers/studio_capture_fonts.dart';

TextStudioActions _soundscapeActions({
  void Function(String blockId, TextStageAudioOp op, {required bool isReplay})?
  onStageAudioCue,
  ValueChanged<String>? onBeginBlockReplay,
  ValueChanged<bool>? onSoundscapeSetMuted,
  ValueChanged<double>? onSoundscapeSetAmbVolume,
  ValueChanged<double>? onSoundscapeSetSfxVolume,
  void Function(
    String id, {
    double vol,
    TextAudioFilter filter,
    double pan,
    double pitch,
  })?
  onSoundscapeToggleAmbLayer,
  VoidCallback? onSoundscapeFadeAll,
  void Function(
    String id, {
    double vol,
    TextAudioFilter filter,
    double pan,
    double pitch,
  })?
  onSoundscapePlaySfx,
  VoidCallback? onImportCustomAudio,
}) => TextStudioActions(
  onSelectStory: (_) {},
  onCreateStory: ({required mode, required title, required opening, engine}) {},
  onCreateFromScenario: (tpl, {engine}) {},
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
  onStageAudioCue: onStageAudioCue,
  onBeginBlockReplay: onBeginBlockReplay,
  onSoundscapeSetMuted: onSoundscapeSetMuted,
  onSoundscapeSetAmbVolume: onSoundscapeSetAmbVolume,
  onSoundscapeSetSfxVolume: onSoundscapeSetSfxVolume,
  onSoundscapeToggleAmbLayer: onSoundscapeToggleAmbLayer,
  onSoundscapeFadeAll: onSoundscapeFadeAll,
  onSoundscapePlaySfx: onSoundscapePlaySfx,
  onImportCustomAudio: onImportCustomAudio,
);

Widget _wrapStudioView({
  required TextStory story,
  required TextStudioActions actions,
  TextSoundscapeLiveState soundscape = const TextSoundscapeLiveState(),
}) {
  const model = TextModelOption(
    modelId: 'gemini-pro',
    displayName: 'Gemini Pro',
    badge: 'Pi',
    subtitle: '1M',
    isOfficialNai: false,
    providerId: 'custom',
    contextLimit: 1000000,
  );
  return MaterialApp(
    theme: GeistTheme.dark,
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SizedBox(
        width: 1440,
        height: 900,
        child: TextStudioView(
          data: TextStudioViewData(
            subPage: NavTextPage.stories,
            stories: [story],
            activeStory: story,
            lorebooks: const [],
            scenarios: const [],
            contextAssembly: null,
            availableModels: const [model],
            activeModel: model,
            readingPrefs: const TextReadingPrefs(
              textRevealSpeed: TextRevealSpeed.normal,
              enableStageFx: true,
            ),
            composerMode: TextComposerMode.doAction,
            soundscape: soundscape,
          ),
          actions: actions,
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  group('Module 02 Soundscape UI placement & block replay', () {
    testWidgets(
      'soundscape controls live strictly inside right Parameters tab (zero pills in dialogue canvas/header/composer)',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        bool? mutedSet;
        var fadeAllCalled = false;
        var importCalled = false;
        final now = DateTime(2026, 12, 10, 21, 0);
        final story = TextStory(
          id: 's_audio_ui',
          mode: TextStoryMode.adventure,
          title: '深海前哨',
          engine: TextStoryEngine.thirdParty,
          modelId: 'gemini-pro',
          providerId: 'custom',
          blocks: [
            TextStoryBlock(
              id: 'b_ai_1',
              source: TextBlockSource.ai,
              branches: const [
                '<amb id="rain" vol="0.6"/>雨水敲打着舷窗。<sfx id="knock"/>门外响起两下轻敲。',
              ],
              createdAt: now,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(
          _wrapStudioView(
            story: story,
            soundscape: const TextSoundscapeLiveState(
              activeLayers: [TextSoundAmbLayer(id: 'rain', vol: 0.6)],
            ),
            actions: _soundscapeActions(
              onSoundscapeSetMuted: (v) => mutedSet = v,
              onSoundscapeFadeAll: () => fadeAllCalled = true,
              onImportCustomAudio: () => importCalled = true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // 1. Prose renders cleanly with zero <amb>/<sfx> tags and zero audio pills in main canvas
        expect(find.textContaining('雨水敲打着舷窗。门外响起两下轻敲。'), findsOneWidget);
        expect(find.textContaining('<amb'), findsNothing);
        expect(find.textContaining('<sfx'), findsNothing);
        // Right inspector defaults to Board/Memory tab, NOT Params tab yet -> soundscape card not shown on canvas
        expect(
          find.byKey(const Key('text-studio-soundscape-params-card')),
          findsNothing,
        );

        // 2. Switch right inspector to "参数" tab -> TextStudioSoundscapePanel appears cleanly
        await tester.tap(find.text('参数').last);
        await tester.pump(const Duration(milliseconds: 150));

        expect(
          find.byKey(const Key('text-studio-soundscape-params-card')),
          findsOneWidget,
        );
        expect(find.byType(TextStudioSoundscapePanel), findsOneWidget);

        // Toggle mute & fade all
        await tester.tap(
          find.byKey(const Key('text-studio-soundscape-mute-btn')),
        );
        await tester.pump();
        expect(mutedSet, isTrue);

        await tester.tap(
          find.byKey(const Key('text-studio-soundscape-fade-all-btn')),
        );
        await tester.pump();
        expect(fadeAllCalled, isTrue);

        // Expand custom audio section and trigger import
        await tester.tap(
          find.byKey(const Key('text-studio-soundscape-custom-toggle')),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const Key('text-studio-soundscape-import-custom-btn')),
        );
        await tester.pump();
        expect(importCalled, isTrue);
      },
    );

    testWidgets(
      'historical audio block opens silently; hovering shows 重演 button which replays cues and toggles to 跳过重演',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final firedOps = <(String, TextStageAudioOp, bool)>[];
        String? replayBeganFor;
        final now = DateTime(2026, 12, 10, 21, 5);
        final story = TextStory(
          id: 's_replay',
          mode: TextStoryMode.adventure,
          title: '雾楼',
          engine: TextStoryEngine.thirdParty,
          modelId: 'gemini-pro',
          providerId: 'custom',
          blocks: [
            TextStoryBlock(
              id: 'b_replay_1',
              source: TextBlockSource.ai,
              branches: const [
                '<amb id="rain" vol="0.5"/><pace v="slow">灯光暗下去了，走廊尽头传来缓慢而沉重的脚步声。</pace><sfx id="knock"/>门外有人。',
              ],
              createdAt: now,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(
          _wrapStudioView(
            story: story,
            actions: _soundscapeActions(
              onBeginBlockReplay: (id) => replayBeganFor = id,
              onStageAudioCue: (id, op, {required isReplay}) =>
                  firedOps.add((id, op, isReplay)),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Zero audio cues auto-played when opening historical block!
        expect(firedOps, isEmpty);

        // Hover over the AI prose block to reveal bottom-right hover row with 重演
        final proseFinder = find.textContaining('门外有人。');
        expect(proseFinder, findsOneWidget);
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(proseFinder));
        await tester.pump(const Duration(milliseconds: 180));

        final replayBtn = find.byKey(const Key('text-studio-block-replay-btn'));
        expect(replayBtn, findsOneWidget);
        expect(find.text('重演'), findsOneWidget);

        // Click 重演 -> waits past parent GestureDetector double-tap arena (300ms), then begins replay!
        await tester.tap(replayBtn);
        await tester.pump(const Duration(milliseconds: 350));
        expect(replayBeganFor, 'b_replay_1');
        expect(find.text('跳过重演'), findsOneWidget);
        expect(
          firedOps.any((e) => e.$2 is TextStageAmbOp && e.$3 == true),
          isTrue,
        );

        // Click 跳过重演 -> finishes immediately
        await tester.tap(replayBtn);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('重演'), findsOneWidget);
      },
    );

    testWidgets(
      'TextPendingRollCheckCard fires style-matched roll & tiered crit/fumble SFX',
      (tester) async {
        // 1. Tumbler -> tumbler start + crit_mech on critSuccess
        final tumblerSfx = <String>[];
        final tumblerCheck = TextPendingRollCheck(
          id: 'rc_mech',
          expr: '1d1',
          dc: 1,
          critSuccess: 1,
          label: '撬开密码锁',
          style: TextRollCheckStyle.tumbler,
          createdAt: DateTime(2026, 12, 10),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: TextPendingRollCheckCard(
                  check: tumblerCheck,
                  reducedMotion: true,
                  onPlayRollSfx: tumblerSfx.add,
                  onResolved: (_) {},
                  onDismiss: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('text-studio-roll-trigger-btn')));
        await tester.pump();
        expect(tumblerSfx, ['tumbler', 'crit_mech']);

        // 2. Crest -> tumbler start + fumble_mystic on critFailure
        final mysticSfx = <String>[];
        final crestCheck = TextPendingRollCheck(
          id: 'rc_mystic',
          expr: '1d1',
          dc: 20,
          critFail: 1,
          label: '破除封印',
          style: TextRollCheckStyle.crest,
          createdAt: DateTime(2026, 12, 10),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: TextPendingRollCheckCard(
                  check: crestCheck,
                  reducedMotion: true,
                  onPlayRollSfx: mysticSfx.add,
                  onResolved: (_) {},
                  onDismiss: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('text-studio-roll-trigger-btn')));
        await tester.pump();
        expect(mysticSfx, ['tumbler', 'fumble_mystic']);

        // 3. Plaque -> dice start + neutral crit on critSuccess
        final neutralSfx = <String>[];
        final plaqueCheck = TextPendingRollCheck(
          id: 'rc_neutral',
          expr: '1d1',
          dc: 1,
          critSuccess: 1,
          label: '精准闪避',
          style: TextRollCheckStyle.plaque,
          createdAt: DateTime(2026, 12, 10),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: TextPendingRollCheckCard(
                  check: plaqueCheck,
                  reducedMotion: true,
                  onPlayRollSfx: neutralSfx.add,
                  onResolved: (_) {},
                  onDismiss: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('text-studio-roll-trigger-btn')));
        await tester.pump();
        expect(neutralSfx, ['dice', 'crit']);
      },
    );
  });
}
