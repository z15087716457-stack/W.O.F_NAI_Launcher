import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_proactive_ui.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';

const _piModel = TextModelOption(
  modelId: 'gemini-pro',
  displayName: 'Gemini Pro',
  badge: 'Pi',
  subtitle: '1M',
  isOfficialNai: false,
  providerId: 'custom',
  contextLimit: 1000000,
);

const _tpStats = ThirdPartyContextStats(
  contextWindow: 1000000,
  staticTokens: 1800,
  boardTokens: 2100,
  loreTokens: 1650,
  notesTokens: 650,
  personaTokens: 420,
  storyTokens: 2600,
  triggeredLorebooks: [],
  pinnedBoardSnippets: [],
  staticPreview: '',
);

TextStory _makeStory({
  TextStoryEngine engine = TextStoryEngine.thirdParty,
  bool proactiveEnabled = true,
  bool idleFallbackEnabled = false,
  int idleFallbackSeconds = 120,
  int proactiveBurstCount = 1,
  List<TextScheduledEvent> scheduledEvents = const [],
}) {
  final now = DateTime(2026, 12, 9, 20, 45);
  return TextStory(
    id: 'story_proactive_ui',
    mode: TextStoryMode.adventure,
    title: '汐见町 · 防波堤的黄昏',
    engine: engine,
    modelId: engine == TextStoryEngine.thirdParty
        ? 'gemini-pro'
        : TextModels.xialongV1,
    providerId: engine == TextStoryEngine.thirdParty ? 'custom' : null,
    proactiveEnabled: proactiveEnabled,
    idleFallbackEnabled: idleFallbackEnabled,
    idleFallbackSeconds: idleFallbackSeconds,
    proactiveBurstCount: proactiveBurstCount,
    scheduledEvents: scheduledEvents,
    suggestions: const [
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: '把铁皮盒塞进礁石缝',
        text: '把铁皮盒塞进礁石缝，假装路过',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: '跟着旬翻下坡道',
        text: '二话不说跟着旬翻下坡道',
      ),
    ],
    blocks: [
      TextStoryBlock(
        id: 'blk_user',
        source: TextBlockSource.doAction,
        branches: const ['我把铁皮盒往背后收了半寸，假装镇定地反问他怎么认得山顶的红土。'],
        createdAt: now,
      ),
      TextStoryBlock(
        id: 'blk_proactive',
        source: TextBlockSource.ai,
        branches: const [
          '轰隆——防波堤另一头的旧船坞突然传来一声沉闷巨响，海面腾起一圈白色水雾。旬脸色骤变，一把扣住你的手腕压低身形：“糟了，那不是汽艇的声音。”',
        ],
        proactive: const TextProactiveBlockMeta(
          kind: TextProactiveEventKind.event,
          tag: '强震警报',
          icon: 'quake',
          tone: 'warn',
        ),
        createdAt: now,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

TextStudioActions _noopActions({
  void Function({
    bool? proactiveEnabled,
    bool? idleFallbackEnabled,
    int? idleFallbackSeconds,
  })?
  onUpdateProactiveSettings,
  ValueChanged<String?>? onToggleDeadlinePaused,
  ValueChanged<String?>? onDismissDeadlineEvent,
  void Function({required bool hasDraft, bool typed})? onReportComposerActivity,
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
  onUpdateProactiveSettings: onUpdateProactiveSettings,
  onToggleDeadlinePaused: onToggleDeadlinePaused,
  onDismissDeadlineEvent: onDismissDeadlineEvent,
  onReportComposerActivity: onReportComposerActivity,
);

void main() {
  setUpAll(loadStudioCaptureFonts);

  group('TextProactiveDeadlineStrip & 16 custom icons', () {
    for (final fx in TextProactiveFx.values) {
      testWidgets('A2 strip renders & animates cleanly for fx=${fx.name}', (
        tester,
      ) async {
        var pausedTaps = 0;
        var cancelTaps = 0;
        final ev = TextScheduledEvent(
          id: 'ev_${fx.name}',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 20,
          remainingSeconds: fx == TextProactiveFx.beacon ? 4 : 12,
          prompt: 'Event fires.',
          label: '强震余波正在逼近，老旧吊灯剧烈晃动',
          tag: '强震警报',
          icon: 'quake',
          tone: fx == TextProactiveFx.pulse ? 'danger' : 'warn',
          fx: fx,
          createdAt: DateTime(2026, 12, 9),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: GeistTheme.dark,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(20),
                child: TextProactiveDeadlineStrip(
                  event: ev,
                  onTogglePause: () => pausedTaps++,
                  onDismiss: () => cancelTaps++,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 160));
        await tester.pump(const Duration(milliseconds: 240));
        expect(find.byKey(const Key('text-studio-deadline-strip')), findsOneWidget);
        expect(
          find.text(fx == TextProactiveFx.beacon ? '00:04' : '00:12'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('text-studio-deadline-pause-btn')));
        await tester.tap(find.byKey(const Key('text-studio-deadline-cancel-btn')));
        expect(pausedTaps, 1);
        expect(cancelTaps, 1);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('paused / none / reducedMotion run zero idle tickers', (
      tester,
    ) async {
      final pausedEv = TextScheduledEvent(
        id: 'dl',
        kind: TextProactiveEventKind.deadline,
        delaySeconds: 20,
        remainingSeconds: 10,
        prompt: 'x',
        label: '暂停态',
        fx: TextProactiveFx.sweep,
        paused: true,
        createdAt: DateTime(2026, 12, 9),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: GeistTheme.dark,
          home: Scaffold(
            body: TextProactiveDeadlineStrip(
              event: pausedEv,
              onTogglePause: () {},
              onDismiss: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.text('已暂停'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: GeistTheme.dark,
          home: Scaffold(
            body: TextProactiveDeadlineStrip(
              event: pausedEv.copyWith(paused: false),
              reducedMotion: true,
              onTogglePause: () {},
              onDismiss: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('TextStudioView proactive A2 + B1 + popover integration', () {
    testWidgets(
      'renders B1 eyebrow, A2 strip, and bottom proactive popover (hidden on official NAI)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 780);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var gmEnabled = true;
        var idleEnabled = false;
        var idleSec = 120;
        var paused = false;
        var dismissed = false;
        ({bool hasDraft, bool typed})? lastActivity;

        final dl = TextScheduledEvent(
          id: 'dl_1',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 20,
          remainingSeconds: 14,
          prompt: 'Timeout',
          label: '强震余波正在逼近，老旧吊灯剧烈晃动',
          tag: '强震警报',
          icon: 'quake',
          tone: 'warn',
          fx: TextProactiveFx.tremor,
          createdAt: DateTime(2026, 12, 9),
        );

        Widget buildView({TextStoryEngine engine = TextStoryEngine.thirdParty}) {
          final story = _makeStory(
            engine: engine,
            proactiveEnabled: gmEnabled,
            idleFallbackEnabled: idleEnabled,
            idleFallbackSeconds: idleSec,
            scheduledEvents: dismissed ? const [] : [dl.copyWith(paused: paused)],
          );
          return RepaintBoundary(
            key: const Key('proactive-view-capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: GeistTheme.dark,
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
                    availableModels: const [_piModel],
                    activeModel: _piModel,
                    contextAssembly: null,
                    thirdPartyContextStats: _tpStats,
                    readingPrefs: const TextReadingPrefs(),
                    scenarios: const [],
                    piContextTokens: 9200,
                    piContextWindow: 1000000,
                    composerMode: TextComposerMode.doAction,
                  ),
                  actions: _noopActions(
                    onUpdateProactiveSettings: ({
                      proactiveEnabled,
                      idleFallbackEnabled,
                      idleFallbackSeconds,
                    }) {
                      if (proactiveEnabled != null) gmEnabled = proactiveEnabled;
                      if (idleFallbackEnabled != null) {
                        idleEnabled = idleFallbackEnabled;
                      }
                      if (idleFallbackSeconds != null) {
                        idleSec = idleFallbackSeconds;
                      }
                    },
                    onToggleDeadlinePaused: (_) => paused = !paused,
                    onDismissDeadlineEvent: (_) => dismissed = true,
                    onReportComposerActivity: ({required hasDraft, typed = false}) {
                      lastActivity = (hasDraft: hasDraft, typed: typed);
                    },
                  ),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildView());
        await tester.pumpAndSettle();

        // B1 eyebrow + A2 deadline strip + bottom trigger visible in thirdParty mode
        expect(
          find.byKey(const Key('text-studio-proactive-eyebrow-blk_proactive')),
          findsOneWidget,
        );
        expect(find.text('强震警报'), findsOneWidget);
        expect(find.byKey(const Key('text-studio-deadline-strip')), findsOneWidget);
        expect(find.byKey(const Key('text-studio-proactive-btn')), findsOneWidget);

        await captureUiuxRegion(
          tester,
          find.byKey(const Key('proactive-view-capture')),
          'proactive-live-canvas-dark',
          const Rect.fromLTWH(262, 0, 700, 780),
        );

        // Typing reports draft activity
        await tester.enterText(
          find.byKey(const Key('text-studio-composer-input')),
          '先躲到桌子下面',
        );
        expect(lastActivity?.hasDraft, isTrue);
        expect(lastActivity?.typed, isTrue);

        // Open bottom popover, enable idle fallback, switch to 180s
        await tester.tap(find.byKey(const Key('text-studio-proactive-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('text-studio-proactive-popover')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('text-studio-proactive-idle-switch')),
        );
        await tester.pumpWidget(buildView());
        await tester.pumpAndSettle();
        expect(idleEnabled, isTrue);
        expect(
          find.byKey(const Key('text-studio-proactive-idle-seconds')),
          findsOneWidget,
        );
        await tester.tap(find.text('180s'));
        await tester.pumpWidget(buildView());
        await tester.pumpAndSettle();
        expect(idleSec, 180);

        await captureUiuxRegion(
          tester,
          find.byKey(const Key('proactive-view-capture')),
          'proactive-live-popover-dark',
          const Rect.fromLTWH(262, 260, 700, 520),
        );

        // Close popover via tapping trigger again, test pause & dismiss on A2 strip
        await tester.tap(find.byKey(const Key('text-studio-proactive-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('text-studio-deadline-pause-btn')));
        await tester.pumpWidget(buildView());
        await tester.pumpAndSettle();
        expect(paused, isTrue);

        await tester.tap(find.byKey(const Key('text-studio-deadline-cancel-btn')));
        await tester.pumpWidget(buildView());
        await tester.pumpAndSettle();
        expect(dismissed, isTrue);
        expect(find.byKey(const Key('text-studio-deadline-strip')), findsNothing);

        // Official NAI hides proactive controls completely
        await tester.pumpWidget(buildView(engine: TextStoryEngine.officialNai));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('text-studio-proactive-btn')), findsNothing);
        expect(find.byKey(const Key('text-studio-deadline-strip')), findsNothing);
      },
    );

    testWidgets('all 6 border FX strips & 16 monochrome icons real-font visual board', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(760, 440);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime(2026, 12, 9);
      final samples = [
        TextScheduledEvent(
          id: 's1',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 20,
          remainingSeconds: 16,
          prompt: 'p',
          label: 'sweep · 巡逻汽艇正在逼近防波堤拐角，快做决定',
          icon: 'timer',
          tone: 'accent',
          fx: TextProactiveFx.sweep,
          createdAt: now,
        ),
        TextScheduledEvent(
          id: 's2',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 15,
          remainingSeconds: 7,
          prompt: 'p',
          label: 'pulse · 沉重的脚步声停在了衣柜百叶门外，屏住呼吸',
          icon: 'skull',
          tone: 'danger',
          fx: TextProactiveFx.pulse,
          createdAt: now,
        ),
        TextScheduledEvent(
          id: 's3',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 18,
          remainingSeconds: 11,
          prompt: 'p',
          label: 'tremor · 强震余波正在逼近，老旧吊灯剧烈晃动',
          icon: 'quake',
          tone: 'warn',
          fx: TextProactiveFx.tremor,
          createdAt: now,
        ),
        TextScheduledEvent(
          id: 's4',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 16,
          remainingSeconds: 9,
          prompt: 'p',
          label: 'glitch · 收音机强行切入未知频道，404 室呼救正在畸变',
          icon: 'radio',
          tone: 'mystic',
          fx: TextProactiveFx.glitch,
          createdAt: now,
        ),
        TextScheduledEvent(
          id: 's5',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 14,
          remainingSeconds: 4,
          prompt: 'p',
          label: 'beacon · 港务区一级封锁警报拉响，探照灯即将扫过',
          icon: 'warning',
          tone: 'emerald',
          fx: TextProactiveFx.beacon,
          createdAt: now,
        ),
        TextScheduledEvent(
          id: 's6',
          kind: TextProactiveEventKind.deadline,
          delaySeconds: 24,
          remainingSeconds: 18,
          prompt: 'p',
          label: 'none · 雨宫澄正在加密频道输入回复…',
          icon: 'message',
          tone: '#FF2E63',
          fx: TextProactiveFx.none,
          createdAt: now,
        ),
      ];

      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('proactive-fx-board-capture'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: GeistTheme.dark,
            home: Scaffold(
              backgroundColor: const Color(0xFF0E0E0E),
              body: Builder(
                builder: (context) {
                  final c = context.ui;
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final s in samples)
                          TextProactiveDeadlineStrip(
                            event: s,
                            onTogglePause: () {},
                            onDismiss: () {},
                          ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: c.card,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: c.border),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              for (final k in TextProactiveVisuals.iconKeys)
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 4,
                                  children: [
                                    TextProactiveIcon(
                                      iconKey: k,
                                      size: 16,
                                      color: c.ink,
                                    ),
                                    Text(
                                      k.length > 4 ? k.substring(0, 4) : k,
                                      style: UiText.mono(9, color: c.faint),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);

      await captureUiuxRegion(
        tester,
        find.byKey(const Key('proactive-fx-board-capture')),
        'proactive-fx-board-dark',
        const Rect.fromLTWH(0, 0, 760, 440),
      );
    });
  });
}
