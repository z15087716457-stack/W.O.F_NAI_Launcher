import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_deck_ui.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_dice_ui.dart';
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
  boardTokens: 1900,
  loreTokens: 1200,
  notesTokens: 500,
  personaTokens: 360,
  storyTokens: 2400,
  triggeredLorebooks: [],
  pinnedBoardSnippets: [],
  staticPreview: '',
);

TextStudioActions _noopActions({
  ValueChanged<String>? onSubmitGenerate,
  ValueChanged<TextRollCheckResult>? onRollCheckResolved,
  VoidCallback? onDismissRollCheck,
  void Function(String tabId, String itemId)? onToggleStageDeckItem,
  void Function(String tabId, String itemId)? onUnstageDeckItem,
  void Function(String tabId, String itemId)? onDiscardDeckItem,
  void Function(String tabId, String itemId)? onUndoDiscardDeckItem,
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
  onSubmitGenerate: onSubmitGenerate ?? (_) {},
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
  onRollCheckResolved: onRollCheckResolved,
  onDismissRollCheck: onDismissRollCheck,
  onToggleStageDeckItem: onToggleStageDeckItem,
  onUnstageDeckItem: onUnstageDeckItem,
  onDiscardDeckItem: onDiscardDeckItem,
  onUndoDiscardDeckItem: onUndoDiscardDeckItem,
);

Widget _wrapApp({required Widget child, bool dark = true}) => MaterialApp(
  key: ValueKey('dice-deck-app-$dark'),
  debugShowCheckedModeBanner: false,
  locale: const Locale('zh'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: dark ? GeistTheme.dark : GeistTheme.light,
  home: Scaffold(
    backgroundColor: dark ? const Color(0xFF0E0E0E) : const Color(0xFFF6F6F7),
    body: child,
  ),
);

TextActionDeck _backpackDeck({required bool overloaded}) => TextActionDeck(
  title: '破旧的背包',
  icon: 'pouch',
  tone: '#FF6B4A',
  size: TextActionDeckSize.md,
  tabs: [
    TextActionTab(
      id: 'pack',
      title: '破旧的背包',
      icon: 'pouch',
      capacity: 4,
      items: [
        const TextActionItem(
          id: 'match',
          name: '受潮火柴盒',
          hint: '在伸手不见五指的走廊划亮三秒微光',
          icon: 'match',
          tone: '#FF6B4A',
          meta: '×3',
          verb: '划燃',
          discardable: true,
        ),
        const TextActionItem(
          id: 'pipe',
          name: '生锈铁管',
          hint: '沉重且顺手的防身钝器，但占一格空间',
          icon: 'sword',
          tone: 'muted',
          meta: '钝器',
          discardable: true,
        ),
        const TextActionItem(
          id: 'tape',
          name: '残缺录音带',
          hint: '标着“304 病房”的磁带，尚未找到播放机',
          icon: 'radio',
          tone: 'mystic',
          meta: '线索',
          discardable: true,
        ),
        const TextActionItem(
          id: 'key304',
          name: '304 铜钥匙',
          hint: '沾着暗红锈迹的老式病房钥匙',
          icon: 'key',
          tone: 'warn',
          meta: '钥匙',
          discardable: true,
        ),
        if (overloaded)
          const TextActionItem(
            id: 'lantern',
            name: '碎裂煤油灯',
            hint: '刚捡到的备用光源，把破背包撑得鼓鼓囊囊',
            icon: 'lantern',
            tone: 'warn',
            meta: '超载',
            discardable: true,
          ),
      ],
    ),
  ],
);

TextActionDeck _ledgerDeck() => const TextActionDeck(
  title: '经营总账',
  icon: 'ledger',
  tone: 'emerald',
  size: TextActionDeckSize.xl,
  tabs: [
    TextActionTab(
      id: 'equip',
      title: '设备采购',
      icon: 'coin',
      tone: 'warn',
      items: [
        TextActionItem(
          id: 'roaster',
          name: '商用咖啡烘焙机',
          hint: '每日精品豆产出 +40%，吸引熟客回头',
          icon: 'flame',
          tone: 'warn',
          meta: '¥1,200',
          verb: '采购',
        ),
        TextActionItem(
          id: 'fridge',
          name: '双门冷链冰柜',
          hint: '生鲜损耗率降至 5%，解锁冷饮品类',
          icon: 'snow',
          tone: 'accent',
          meta: '¥860',
          verb: '采购',
        ),
        TextActionItem(
          id: 'espresso',
          name: '古董拉杆意式机',
          hint: '店铺声望不足（需 3 级声望解锁）',
          icon: 'crown',
          tone: 'mystic',
          meta: '¥4,800',
          enabled: false,
        ),
        TextActionItem(
          id: 'grinder',
          name: '锥刀手摇磨豆器',
          hint: '手冲出品风味更均衡，单杯溢价 +¥6',
          icon: 'gear',
          tone: 'emerald',
          meta: '¥340',
          verb: '采购',
        ),
      ],
    ),
    TextActionTab(
      id: 'upgrade',
      title: '店铺升级',
      icon: 'compass',
      items: [
        TextActionItem(
          id: 'neon',
          name: '雨夜霓虹招牌',
          hint: '夜间过路客进店率翻倍',
          icon: 'bolt',
          tone: 'accent',
          meta: '¥980',
        ),
      ],
    ),
    TextActionTab(
      id: 'stock',
      title: '库房',
      icon: 'crate',
      capacity: 6,
      items: [
        TextActionItem(
          id: 'beans',
          name: '耶加雪菲熟豆',
          hint: '柑橘花香调，剩余可冲煮 12 杯',
          icon: 'leaf',
          tone: 'emerald',
          meta: '×12',
          discardable: true,
        ),
      ],
    ),
    TextActionTab(id: 'staff', title: '雇员名册', icon: 'mask', items: []),
    TextActionTab(id: 'policy', title: '营业策略', icon: 'scroll', items: []),
  ],
);

void main() {
  setUpAll(() async {
    await loadStudioCaptureFonts();
  });

  group('TextPendingRollCheckCard (1+6 styles) & TextRollResultStrip', () {
    for (final style in TextRollCheckStyle.values) {
      testWidgets('style=${style.name} renders cleanly, rolls, and skips', (
        tester,
      ) async {
        TextRollCheckResult? resolved;
        var dismissed = false;
        final check = TextPendingRollCheck(
          id: 'chk_${style.name}',
          label: style == TextRollCheckStyle.ticket
              ? '理智 · 直视深海古神真容'
              : '敏捷 · 强行扭开生锈铁门',
          expr: style == TextRollCheckStyle.ticket ? '1d20' : '2d20kh1',
          style: style,
          dc: style == TextRollCheckStyle.ticket ? 99999999 : 14,
          modifiers: const [
            TextDiceModifier(label: '万能撬锁器', value: 3),
            TextDiceModifier(label: '潮湿打滑', value: -1),
          ],
          icon: style == TextRollCheckStyle.ticket ? 'skull' : 'key',
          tone: style == TextRollCheckStyle.ticket ? 'danger' : 'accent',
          createdAt: DateTime(2026, 12, 9, 23, 0),
        );

        await tester.pumpWidget(
          _wrapApp(
            child: Center(
              child: SizedBox(
                width: 520,
                child: TextPendingRollCheckCard(
                  check: check,
                  reducedMotion: true,
                  random: math.Random(17),
                  onResolved: (r) => resolved = r,
                  onDismiss: () => dismissed = true,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(uiuxOverflowDetails(tester), isEmpty);
        expect(
          find.byKey(Key('text-studio-pending-roll-${style.name}')),
          findsOneWidget,
        );

        // Skip button works
        await tester.tap(find.byKey(const Key('text-studio-roll-skip-btn')));
        await tester.pump();
        expect(dismissed, isTrue);

        // Trigger roll resolves with deterministic engine result
        await tester.tap(find.byKey(const Key('text-studio-roll-trigger-btn')));
        await tester.pump();
        expect(resolved, isNotNull);
        expect(resolved!.id, check.id);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'TextRollResultStrip filters hidden rolls, stays compact inline-fit, and expands details',
      (tester) async {
        final now = DateTime(2026, 12, 9, 23, 5);
        final rVisible1 = TextDiceEngine.evaluate(
          TextPendingRollCheck(
            id: 'vis_1',
            label: '守卫察觉 · 瞬时明骰',
            expr: '1d20+2',
            dc: 14,
            icon: 'eye',
            tone: 'emerald',
            createdAt: now,
          ),
          isAuto: true,
          hidden: false,
          random: math.Random(3),
        );
        final rVisible2 = TextDiceEngine.evaluate(
          TextPendingRollCheck(
            id: 'vis_2',
            label: '铁门锈蚀度',
            expr: '1d6',
            compare: TextRollCompareMode.raw,
            icon: 'lock',
            tone: 'warn',
            modifiers: const [TextDiceModifier(label: '海风侵蚀', value: 1)],
            createdAt: now,
          ),
          isAuto: true,
          hidden: false,
          random: math.Random(5),
        );
        final rHidden = TextDiceEngine.evaluate(
          TextPendingRollCheck(
            id: 'hid_1',
            label: '暗中危机',
            expr: '1d100',
            dc: 50,
            createdAt: now,
          ),
          isAuto: true,
          hidden: true,
          random: math.Random(9),
        );

        await tester.pumpWidget(
          _wrapApp(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SizedBox(
                width: 760,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextRollResultStrip(
                      results: [rVisible1, rVisible2, rHidden],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('text-studio-roll-result-vis_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('text-studio-roll-result-vis_2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('text-studio-roll-result-hid_1')),
          findsNothing,
        );

        // Compact inline-fit: NEVER stretches 100% of 760px width
        final tagSize = tester.getSize(
          find.byKey(const Key('text-studio-roll-result-vis_1')),
        );
        expect(tagSize.width, lessThan(480));

        // Tap expands raw faces + modifier details
        await tester.tap(
          find.byKey(const Key('text-studio-roll-result-vis_2')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('海风侵蚀'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TextActionDeck 1A on-demand, soft-overload, wheel tabs & 2A discard', () {
    testWidgets(
      '4/4 calm hides trash until hover; 5/4 red overload exposes trash & in-place confirm; wheel scrolls multi-tabs',
      (tester) async {
        // 1. Calm 4/4 backpack: no overload badge, trash hidden until hover
        await tester.pumpWidget(
          _wrapApp(
            child: Center(
              child: TextActionDeckPopoverCard(
                deck: _backpackDeck(overloaded: false),
                stagedActions: const [],
                pendingDiscards: const [],
                onToggleStageItem: (_, _) {},
                onDiscardItem: (_, _) {},
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('4 / 4'), findsOneWidget);
        expect(
          find.byKey(const Key('text-studio-deck-overload-badge')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('text-studio-deck-discard-pack-match')),
          findsNothing,
        );

        // 2. Soft-overloaded 5/4 backpack: overload badge + all red trash icons immediately shown -> in-place confirm
        String? discardedItem;
        await tester.pumpWidget(
          _wrapApp(
            child: Center(
              child: TextActionDeckPopoverCard(
                deck: _backpackDeck(overloaded: true),
                stagedActions: const [],
                pendingDiscards: const [],
                onToggleStageItem: (_, _) {},
                onDiscardItem: (_, itemId) => discardedItem = itemId,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('5 / 4'), findsOneWidget);
        expect(
          find.byKey(const Key('text-studio-deck-overload-badge')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('text-studio-deck-discard-pack-pipe')),
          findsOneWidget,
        );

        // Click trash -> in-place confirm -> click confirm -> fires callback
        await tester.tap(
          find.byKey(const Key('text-studio-deck-discard-pack-pipe')),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('text-studio-deck-confirm-discard-pack-pipe')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('text-studio-deck-confirm-discard-pack-pipe')),
        );
        await tester.pump();
        expect(discardedItem, 'pipe');

        // 3. Narrow multi-tab deck: vertical mouse wheel scrolls horizontal tab strip!
        await tester.pumpWidget(
          _wrapApp(
            child: Center(
              child: TextActionDeckPopoverCard(
                deck: _ledgerDeck(),
                width: 310,
                stagedActions: const [],
                pendingDiscards: const [],
                onToggleStageItem: (_, _) {},
                onDiscardItem: (_, _) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scrollFinder = find.byKey(
          const Key('text-studio-deck-tabs-scroll'),
        );
        expect(scrollFinder, findsOneWidget);
        final scrollWidget = tester.widget<SingleChildScrollView>(scrollFinder);
        final ctrl = scrollWidget.controller!;
        expect(ctrl.offset, 0);

        final center = tester.getCenter(scrollFinder);
        tester.binding.handlePointerEvent(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, 120),
          ),
        );
        await tester.pump();
        expect(ctrl.offset, greaterThan(0));
      },
    );

    testWidgets(
      'TextStudioView hides deck when empty (1A), places pending roll ABOVE A2 strip, and supports 2A undo & empty-text send',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2026, 12, 9, 23, 15);
        // Empty deck -> 1A hidden
        final emptyStory = TextStory(
          id: 'story_empty_deck',
          mode: TextStoryMode.adventure,
          title: '纯小说测试',
          engine: TextStoryEngine.thirdParty,
          modelId: 'gemini-pro',
          providerId: 'custom',
          createdAt: now,
          updatedAt: now,
        );
        await tester.pumpWidget(
          _wrapApp(
            child: TextStudioView(
              data: TextStudioViewData(
                subPage: NavTextPage.stories,
                stories: [emptyStory],
                activeStory: emptyStory,
                lorebooks: const [],
                availableModels: const [_piModel],
                activeModel: _piModel,
                contextAssembly: null,
                thirdPartyContextStats: _tpStats,
                readingPrefs: const TextReadingPrefs(showSuggestions: false),
                composerMode: TextComposerMode.doAction,
                scenarios: const [],
              ),
              actions: _noopActions(),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('text-studio-deck-btn')), findsNothing);

        // Full live story: compact result tag + player chips + pending check ABOVE A2 strip + deck btn + staged/undo pills
        String? submittedText;
        String? undoneItem;
        final liveStory = TextStory(
          id: 'story_live_dice',
          mode: TextStoryMode.adventure,
          title: '雾港夜潜 · 304 码头',
          engine: TextStoryEngine.thirdParty,
          modelId: 'gemini-pro',
          providerId: 'custom',
          proactiveEnabled: true,
          actionDeck: _backpackDeck(overloaded: true),
          pendingRollCheck: TextPendingRollCheck(
            id: 'chk_live',
            label: '敏捷 · 趁光柱间隙强行扭开生锈铁门',
            expr: '2d20kh1',
            style: TextRollCheckStyle.crest,
            dc: 14,
            modifiers: const [
              TextDiceModifier(label: '万能撬锁器', value: 3),
              TextDiceModifier(label: '潮湿打滑', value: -1),
            ],
            icon: 'key',
            tone: 'accent',
            createdAt: now,
          ),
          scheduledEvents: [
            TextScheduledEvent(
              id: 'beam_deadline',
              kind: TextProactiveEventKind.deadline,
              delaySeconds: 20,
              remainingSeconds: 14,
              prompt: 'Searchlight sweeps across the gate.',
              label: '探照灯光柱正在回扫，未及时行动将被发现',
              icon: 'eye',
              tone: 'warn',
              fx: TextProactiveFx.none,
              createdAt: now,
            ),
          ],
          blocks: [
            TextStoryBlock(
              id: 'b_user',
              source: TextBlockSource.doAction,
              branches: const ['我压低身形贴近生锈铁门，趁探照灯移开的一瞬把撬锁器探进锁芯。'],
              invokedActions: const [
                TextInvokedActionRef(
                  tabId: 'pack',
                  tabTitle: '破旧的背包',
                  itemId: 'match',
                  name: '受潮火柴盒',
                  icon: 'match',
                  tone: '#FF6B4A',
                  verb: '划燃',
                  meta: '×3',
                ),
              ],
              createdAt: now,
            ),
            TextStoryBlock(
              id: 'b_ai',
              source: TextBlockSource.ai,
              branches: const [
                '远处哨亭里的守卫只匆匆扫了一眼雨幕，没有发现阴影里的你。铁门锁芯咔哒一响松动了半圈，但锈蚀比预想更深——探照灯光柱已经开始回扫，你必须在最后一刻强行扭开锁舌！',
              ],
              rollChecks: [
                TextDiceEngine.evaluate(
                  TextPendingRollCheck(
                    id: 'auto_guard',
                    label: '守卫察觉 · 瞬时明骰',
                    expr: '1d20+2',
                    dc: 14,
                    icon: 'eye',
                    tone: 'emerald',
                    createdAt: now,
                  ),
                  isAuto: true,
                  random: math.Random(4),
                ),
              ],
              createdAt: now,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        );

        const staged = [
          TextInvokedActionRef(
            tabId: 'pack',
            tabTitle: '破旧的背包',
            itemId: 'key304',
            name: '304 铜钥匙',
            icon: 'key',
            tone: 'warn',
            meta: '钥匙',
          ),
        ];
        const discards = [
          TextDiscardedActionRef(
            tabId: 'pack',
            tabTitle: '破旧的背包',
            item: TextActionItem(id: 'pipe', name: '生锈铁管'),
            originalIndex: 1,
          ),
        ];

        for (final dark in [true, false]) {
          await tester.pumpWidget(
            RepaintBoundary(
              key: const Key('dice-live-canvas-capture'),
              child: _wrapApp(
                dark: dark,
                child: TextStudioView(
                  data: TextStudioViewData(
                    subPage: NavTextPage.stories,
                    stories: [liveStory],
                    activeStory: liveStory,
                    lorebooks: const [],
                    availableModels: const [_piModel],
                    activeModel: _piModel,
                    contextAssembly: null,
                    thirdPartyContextStats: _tpStats,
                    readingPrefs: const TextReadingPrefs(
                      showSuggestions: false,
                    ),
                    composerMode: TextComposerMode.doAction,
                    scenarios: const [],
                    stagedDeckActions: staged,
                    pendingDeckDiscards: discards,
                  ),
                  actions: _noopActions(
                    onSubmitGenerate: (t) => submittedText = t,
                    onUndoDiscardDeckItem: (_, itemId) => undoneItem = itemId,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(tester.takeException(), isNull);

          // Verify EXACT vertical order: Pending Check Card ABOVE A2 Strip ABOVE Composer!
          final checkTop = tester
              .getTopLeft(
                find.byKey(const Key('text-studio-pending-roll-crest')),
              )
              .dy;
          final deadlineTop = tester
              .getTopLeft(find.byKey(const Key('text-studio-deadline-strip')))
              .dy;
          final composerTop = tester
              .getTopLeft(find.byKey(const Key('text-studio-composer-card')))
              .dy;
          expect(checkTop, lessThan(deadlineTop));
          expect(deadlineTop, lessThan(composerTop));

          // Verify deck button shows 5/4 red badge and hugs content tightly (no expansion to maxWidth)
          final deckBtn = find.byKey(const Key('text-studio-deck-btn'));
          expect(deckBtn, findsOneWidget);
          expect(find.text('5/4'), findsOneWidget);
          expect(tester.getSize(deckBtn).width, lessThan(132));

          await captureUiuxRegion(
            tester,
            find.byKey(const Key('dice-live-canvas-capture')),
            dark ? 'dice-live-canvas-dark' : 'dice-live-canvas-light',
            const Rect.fromLTWH(0, 0, 1280, 820),
          );
        }

        // Undo 2A discard pill & submit empty text with staged action
        await tester.tap(
          find.byKey(const Key('text-studio-discard-undo-btn-pack-pipe')),
        );
        await tester.pump();
        expect(undoneItem, 'pipe');

        await tester.tap(find.byKey(const Key('text-studio-generate-btn')));
        await tester.pump();
        expect(submittedText, '');
      },
    );
  });

  group('Real-font Visual QC Captures (Dark & Light)', () {
    testWidgets('captures 7-style dice gallery and Action Deck popovers', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1120, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime(2026, 12, 9, 23, 20);
      final crestCheck = TextPendingRollCheck(
        id: 'g_crest',
        label: '敏捷 · 强行扭开生锈铁门',
        expr: '2d20kh1',
        style: TextRollCheckStyle.crest,
        dc: 14,
        modifiers: const [
          TextDiceModifier(label: '万能撬锁器', value: 3),
          TextDiceModifier(label: '潮湿打滑', value: -1),
        ],
        icon: 'key',
        tone: 'accent',
        createdAt: now,
      );
      final lotCheck = TextPendingRollCheck(
        id: 'g_lot',
        label: '天劫 · 灵台守一渡雷劫',
        expr: '1d100',
        style: TextRollCheckStyle.lot,
        compare: TextRollCompareMode.lte,
        dc: 65,
        icon: 'bolt',
        tone: '#E5534B',
        createdAt: now,
      );

      final galleryChecks = [
        (
          TextPendingRollCheck(
            id: 'g_plaque',
            label: '常驻默认 · 潜行绕过哨塔探照灯',
            expr: '2d20kh1',
            style: TextRollCheckStyle.plaque,
            dc: 14,
            modifiers: const [TextDiceModifier(label: '夜行斗篷', value: 2)],
            icon: 'cloak',
            tone: 'accent',
            createdAt: now,
          ),
          null,
        ),
        (
          TextPendingRollCheck(
            id: 'g_horizon',
            label: '理智 · 直视深海古神真容',
            expr: '1d20',
            style: TextRollCheckStyle.horizon,
            dc: 99999999,
            modifiers: const [TextDiceModifier(label: '凡人理智', value: -10)],
            icon: 'skull',
            tone: 'danger',
            createdAt: now,
          ),
          null,
        ),
        (
          crestCheck,
          TextDiceEngine.evaluate(
            crestCheck,
            random: math.Random(100),
          ),
        ),
        (
          TextPendingRollCheck(
            id: 'g_ticket',
            label: '理智 · 直视深海古神真容（超长数不断行）',
            expr: '1d20',
            style: TextRollCheckStyle.ticket,
            dc: 99999999,
            modifiers: const [TextDiceModifier(label: '凡人理智', value: -10)],
            icon: 'skull',
            tone: 'danger',
            createdAt: now,
          ),
          null,
        ),
        (
          TextPendingRollCheck(
            id: 'g_tumbler',
            label: '赌命 · 拨动三重保险箱机械密码锁',
            expr: '1d20',
            style: TextRollCheckStyle.tumbler,
            dc: 16,
            modifiers: const [TextDiceModifier(label: '听音辨位', value: 4)],
            icon: 'lock',
            tone: 'warn',
            createdAt: now,
          ),
          null,
        ),
        (
          TextPendingRollCheck(
            id: 'g_wheel',
            label: '占星 · 迷雾航线命运星盘',
            expr: '1d100',
            style: TextRollCheckStyle.wheel,
            compare: TextRollCompareMode.lte,
            dc: 62,
            icon: 'compass',
            tone: 'mystic',
            createdAt: now,
          ),
          null,
        ),
        (
          lotCheck,
          TextDiceEngine.evaluate(
            lotCheck,
            random: math.Random(2),
          ),
        ),
      ];

      for (final dark in [true, false]) {
        await tester.pumpWidget(
          RepaintBoundary(
            key: const Key('dice-7-styles-capture'),
            child: _wrapApp(
              dark: dark,
              child: Builder(
                builder: (context) {
                  final c = context.ui;
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '1+6 居中检定卡全形态视觉自查（${dark ? "暗色" : "亮色"}）',
                          style: UiText.sans(
                            14,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 18,
                          runSpacing: 12,
                          children: [
                            for (final entry in galleryChecks)
                              SizedBox(
                                width: 520,
                                child: TextPendingRollCheckCard(
                                  check: entry.$1,
                                  previewResolved: entry.$2,
                                  onResolved: (_) {},
                                  onDismiss: () {},
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(uiuxOverflowDetails(tester), isEmpty);
        await captureUiuxRegion(
          tester,
          find.byKey(const Key('dice-7-styles-capture')),
          dark ? 'dice-7-styles-dark' : 'dice-7-styles-light',
          const Rect.fromLTWH(0, 0, 1120, 920),
        );
      }

      // Action Deck popovers (5/4 overload + xl multi-tab 2-col ledger)
      for (final dark in [true, false]) {
        await tester.pumpWidget(
          RepaintBoundary(
            key: const Key('deck-popovers-capture'),
            child: _wrapApp(
              dark: dark,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 24,
                  children: [
                    TextActionDeckPopoverCard(
                      key: ValueKey('backpack-pop-$dark'),
                      deck: _backpackDeck(overloaded: true),
                      maxListHeight: 360,
                      stagedActions: const [
                        TextInvokedActionRef(
                          tabId: 'pack',
                          tabTitle: '破旧的背包',
                          itemId: 'match',
                          name: '受潮火柴盒',
                          icon: 'match',
                          tone: '#FF6B4A',
                        ),
                      ],
                      pendingDiscards: const [],
                      onToggleStageItem: (_, _) {},
                      onDiscardItem: (_, _) {},
                    ),
                    TextActionDeckPopoverCard(
                      key: ValueKey('ledger-pop-$dark'),
                      deck: _ledgerDeck(),
                      stagedActions: const [
                        TextInvokedActionRef(
                          tabId: 'equip',
                          tabTitle: '设备采购',
                          itemId: 'roaster',
                          name: '商用咖啡烘焙机',
                          icon: 'flame',
                          tone: 'warn',
                          verb: '采购',
                          meta: '¥1,200',
                        ),
                      ],
                      pendingDiscards: const [],
                      onToggleStageItem: (_, _) {},
                      onDiscardItem: (_, _) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // Flip one row into in-place '确认丢弃' state for visual inspection!
        await tester.tap(
          find.byKey(const Key('text-studio-deck-discard-pack-lantern')),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(uiuxOverflowDetails(tester), isEmpty);
        await captureUiuxRegion(
          tester,
          find.byKey(const Key('deck-popovers-capture')),
          dark ? 'deck-popovers-dark' : 'deck-popovers-light',
          const Rect.fromLTWH(0, 0, 1020, 480),
        );
      }
    });
  });
}
