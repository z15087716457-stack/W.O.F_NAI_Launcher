import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/app_visibility_scope.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_composer_fx.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_widgets.dart';

import '../../../helpers/studio_capture_fonts.dart';

Future<void> _loadWindowsNarrativeFonts() async {
  await loadStudioCaptureFonts();
  if (!Platform.isWindows) return;
  for (final entry in const {
    'Georgia': ['georgia.ttf', 'georgiab.ttf'],
    'Noto Serif SC': ['STSONG.TTF'],
    'STSong': ['STSONG.TTF'],
    'KaiTi': ['simkai.ttf'],
  }.entries) {
    final loader = FontLoader(entry.key);
    var found = false;
    for (final fileName in entry.value) {
      final f = File('C:/Windows/Fonts/$fileName');
      if (await f.exists()) {
        loader.addFont(f.readAsBytes().then(ByteData.sublistView));
        found = true;
      }
    }
    if (found) await loader.load();
  }
}

TextStudioActions _noopActions({
  ValueChanged<TextComposerMode>? onSetComposerMode,
  VoidCallback? onCycleComposerMode,
  VoidCallback? onRetryLast,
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
  onSetComposerMode: onSetComposerMode ?? (_) {},
  onCycleComposerMode: onCycleComposerMode ?? () {},
  onSubmitGenerate: (_) {},
  onStopGeneration: () {},
  onRetryLast: onRetryLast ?? () {},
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
);

const _testModel = TextModelOption(
  modelId: 'deepseek-v4.1',
  displayName: 'DeepSeek V4.1',
  badge: 'Pi',
  subtitle: 'OpenCode',
  providerId: 'prov_opencode',
  isOfficialNai: false,
);

TextStory _makeShowcaseStory({
  TextComposerAuraFx composerFx = TextComposerAuraFx.embers,
  String composerTone = '#F97316',
  TextStageBgFx bgFx = TextStageBgFx.embers,
  String bgTone = '#DC2626',
  int extraFillerBlocks = 0,
}) {
  final now = DateTime(2026, 12, 10, 12, 0);
  return TextStory(
    id: 'story_scheme_c',
    mode: TextStoryMode.adventure,
    title: '雾港夜班档案 · 第十三层',
    subtitle: '案卷编号 A-1147 · 凌晨 02:17 · 不要在深雾期按下不存在的楼层。',
    engine: TextStoryEngine.thirdParty,
    modelId: _testModel.modelId,
    providerId: _testModel.providerId,
    personaId: 'persona_linye',
    proactiveEnabled: true,
    stageState: TextStoryStageState(
      bgFx: bgFx,
      bgTone: bgTone,
      bgIntensity: TextStageBgIntensity.high,
      composerFx: composerFx,
      composerTone: composerTone,
    ),
    actionDeck: const TextActionDeck(
      title: '随身背包',
      icon: 'backpack',
      tone: 'warn',
      tabs: [
        TextActionTab(
          id: 'bag',
          title: '随身背包',
          capacity: 6,
          items: [
            TextActionItem(id: 'lamp', name: '煤油手电', icon: 'torch'),
            TextActionItem(id: 'salt', name: '粗盐小袋', icon: 'spark'),
            TextActionItem(id: 'watch', name: '停摆怀表', icon: 'clock'),
            TextActionItem(id: 'key13', name: '铜钥匙', icon: 'key'),
          ],
        ),
      ],
    ),
    suggestions: const [
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: '贴近门缝倾听',
        text: '屏住呼吸贴近电梯门缝，辨认十三层门后的声响与空气流动',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: '检查手电电量',
        text: '侧身背对镜面，低头核对煤油手电与拾音器剩余电量',
        icon: 'torch',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: '触碰十三号按钮',
        text: '顶着镜中逐渐逼近的影子，伸手按下那个发烫渗血的十三号金属按钮',
        icon: 'skull',
        tone: '#DC2626',
        shape: TextChoiceShape.chamfer,
        fx: TextChoiceFx.blood,
        hint: '极高风险：会直接唤醒十三层未登记住户',
      ),
      TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: '唤醒怀表回溯',
        text: '捏紧发冷的银质怀表，尝试回拨三秒钟避开这一次敲门',
        icon: 'clock',
        tone: '#D4B475',
        shape: TextChoiceShape.seal,
        fx: TextChoiceFx.glint,
        hint: '圣印契机：消耗怀表仅剩的一次逆流',
      ),
    ],
    blocks: [
      for (var i = 0; i < extraFillerBlocks; i++)
        TextStoryBlock(
          id: 'filler_$i',
          source: TextBlockSource.ai,
          branches: [
            '【历史案卷段 ${i + 1}】走廊尽头的应急灯滋滋闪烁，潮湿的混凝土墙面渗出细密水珠，远处的电梯钢缆发出一声沉闷的金属回响。你放慢呼吸，确认每一个门牌号都仍在原来的位置，直到空气中飘来一阵若有若无的铁锈气味。',
          ],
          createdAt: now,
        ),
      TextStoryBlock(
        id: 'b_open',
        source: TextBlockSource.prompt,
        branches: const [
          '''凌晨两点十七分，雾港的雾涨到了六楼窗台。你站在雾隐公寓空荡荡的门厅里，拾音器 MK-3 的指示灯忽然由绿转红。

<say name="阿柊" tone="#60A5FA" fx="mist" sub="耳机频道 · 滋滋杂音" icon="radio">
新人，听得到吗？电梯井的传感器刚刚多报了一层。千万别一个人上去，等陈砚——
</say>

对讲机「啪」地一声断了。门厅尽头的电梯门无声滑开，镜面上浮起一行刚按上去的湿指印。''',
        ],
        createdAt: now,
      ),
      TextStoryBlock(
        id: 'b_say',
        source: TextBlockSource.sayAction,
        branches: const ['“阿柊？频道里刚才是谁在说话——镜子里的门牌号为什么是十三？”'],
        createdAt: now,
      ),
      TextStoryBlock(
        id: 'b_ai_last',
        source: TextBlockSource.ai,
        proactive: const TextProactiveBlockMeta(
          kind: TextProactiveEventKind.event,
          tag: '突发异象 · 门后敲击',
          icon: 'skull',
          tone: 'danger',
        ),
        branches: const [
          '''电梯轿厢的灯光猛地暗下去半秒，紧接着镜面里多出了一张贴在玻璃后的侧脸，呼吸声几乎擦过你的后颈外侧。

<say name="未登记住户" tone="#DC2626" fx="glow" sub="来自 13F · 极近距离" icon="eye" tintSpeech="true">
你已经听见了。
<tx color="#DC2626" size="xl" font="serif" fx="tremor">**不 要 回 头 。**</tx>
</say>''',
        ],
        createdAt: now,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  setUpAll(_loadWindowsNarrativeFonts);

  group('1. Models, story_stage composer_fx/choices, and suggestions parser', () {
    test('TextAdventureSuggestion & TextStoryStageState JSON roundtrip and compact defaults', () {
      const plain = TextAdventureSuggestion(
        mode: TextComposerMode.doAction,
        label: '观察四周',
        text: '放慢呼吸环顾四周',
      );
      final plainJson = plain.toJson();
      expect(plainJson.containsKey('icon'), isFalse);
      expect(plainJson.containsKey('tone'), isFalse);
      expect(plainJson.containsKey('shape'), isFalse);
      expect(plainJson.containsKey('fx'), isFalse);
      expect(TextAdventureSuggestion.fromJson(plainJson), plain);

      const styled = TextAdventureSuggestion(
        mode: TextComposerMode.sayAction,
        label: '献祭契约',
        text: '我接受这场交换。',
        icon: 'skull',
        tone: '#DC2626',
        shape: TextChoiceShape.jagged,
        fx: TextChoiceFx.blood,
        hint: '不可逆代价',
      );
      final rt = TextAdventureSuggestion.fromJson(styled.toJson());
      expect(rt, styled);
      expect(rt.hasSpecialFx, isTrue);
      expect(rt.isStyled, isTrue);

      const stage = TextStoryStageState(
        bgFx: TextStageBgFx.embers,
        bgTone: '#DC2626',
        bgIntensity: TextStageBgIntensity.high,
        composerFx: TextComposerAuraFx.sweep,
        composerTone: '#6EA8FE',
      );
      expect(TextStoryStageState.fromJson(stage.toJson()), stage);
      expect(stage.hasBgFx, isTrue);
      expect(stage.hasComposerFx, isTrue);
      expect(stage.isActive, isTrue);
      expect(stage.toContextSummary(), contains('composer_fx=sweep'));
      expect(stage.toContextSummary(), contains('composer_tone=#6EA8FE'));

      const onlyComposer = TextStoryStageState(
        composerFx: TextComposerAuraFx.frost,
      );
      expect(onlyComposer.hasBgFx, isFalse);
      expect(onlyComposer.hasComposerFx, isTrue);
      expect(onlyComposer.isActive, isTrue);
    });

    test('story_stage updates composer_fx independently of bg_fx and enforces choices FX cap', () async {
      var story = _makeShowcaseStory(
        bgFx: TextStageBgFx.mist,
        bgTone: '#6EA8FE',
        composerFx: TextComposerAuraFx.none,
        composerTone: '',
      );
      final gm = TextStoryGmTools(
        storyId: story.id,
        readStory: (id) => id == story.id ? story : null,
        readLorebooks: () => const [],
        upsertBoardCard: (_, _, {position, afterId}) {},
        removeBoardCard: (_, _) => false,
        addLorebook: ({
          required name,
          required keys,
          required content,
          storyId,
          enabled = true,
        }) => TextLorebookEntry(
          id: 'l1',
          name: name,
          keys: keys,
          content: content,
          storyId: storyId,
          enabled: enabled,
        ),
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
          story = story.copyWith(
            subtitle: subtitle ?? story.subtitle,
            stageState: stageState ?? story.stageState,
            suggestions: choices != null ? List.unmodifiable(choices) : story.suggestions,
          );
          return story.stageState;
        },
      );

      // Setting composer_fx preserves existing bg_fx
      await gm.execute(
        'story_stage',
        const {
          'composer_fx': 'pulse',
          'composer_tone': '#dc2626',
          'choices': [
            {'mode': 'do', 'label': '选择一', 'text': '一', 'fx': 'blood', 'shape': 'chamfer', 'icon': 'skull', 'tone': '#dc2626'},
            {'mode': 'do', 'label': '选择二', 'text': '二', 'fx': 'ember', 'shape': 'seal'},
            {'mode': 'do', 'label': '选择三', 'text': '三', 'fx': 'glitch', 'shape': 'jagged'},
            {'mode': 'say', 'label': '选择四', 'text': '四', 'fx': 'pulse'},
            {'mode': 'do', 'label': '被截断', 'text': '五'},
          ],
        },
        NaiAgentCancellation(),
      );
      expect(story.stageState.bgFx, TextStageBgFx.mist);
      expect(story.stageState.composerFx, TextComposerAuraFx.pulse);
      expect(story.stageState.composerTone, '#DC2626');
      expect(story.suggestions.length, 4);
      // Max 2 animated special FX kept; 3rd & 4th demoted to none
      expect(story.suggestions.where((s) => s.hasSpecialFx).length, 2);
      expect(story.suggestions[0].fx, TextChoiceFx.blood);
      expect(story.suggestions[1].fx, TextChoiceFx.ember);
      expect(story.suggestions[2].fx, TextChoiceFx.none);
      expect(story.suggestions[3].fx, TextChoiceFx.none);

      // <turn_context> includes composer_fx summary
      final payload = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: const [],
        userInputText: '继续前进',
        isOpeningSeed: false,
      );
      expect(payload, contains('composer_fx=pulse'));

      // clear_bg_fx clears only bgFx and preserves composerFx
      await gm.execute(
        'story_stage',
        const {'clear_bg_fx': true},
        NaiAgentCancellation(),
      );
      expect(story.stageState.bgFx, TextStageBgFx.none);
      expect(story.stageState.composerFx, TextComposerAuraFx.pulse);

      // clear_composer_fx clears composerFx cleanly
      await gm.execute(
        'story_stage',
        const {'clear_composer_fx': true},
        NaiAgentCancellation(),
      );
      expect(story.stageState.composerFx, TextComposerAuraFx.none);
      expect(story.stageState.isActive, isFalse);
    });

    test('parseSuggestionsResponse parses styled choices and caps special FX to 1 per mode', () {
      const raw = '''
      [
        {"mode":"do","label":"强行撞门","text":"沉肩撞开木门","icon":"skull","tone":"danger","shape":"chamfer","fx":"blood","hint":"可能受伤"},
        {"mode":"do","label":"点燃火油","text":"划燃火柴丢向地面","icon":"flame","tone":"#f97316","shape":"jagged","fx":"ember"},
        {"mode":"say","label":"低语咒名","text":"呼唤那位不可名状的真名","icon":"eye","tone":"mystic","shape":"seal","fx":"glitch"}
      ]
      ''';
      final parsed = NaiTextGenerationApiService.parseSuggestionsResponse(raw);
      expect(parsed.length, 3);
      expect(parsed[0].shape, TextChoiceShape.chamfer);
      expect(parsed[0].fx, TextChoiceFx.blood);
      expect(parsed[0].icon, 'skull');
      expect(parsed[0].hint, '可能受伤');
      // 2nd do choice has fx demoted to none (max 1 special FX per mode)
      expect(parsed[1].fx, TextChoiceFx.none);
      expect(parsed[1].shape, TextChoiceShape.jagged);
      // 1st say choice keeps its own mode quota (1)
      expect(parsed[2].mode, TextComposerMode.sayAction);
      expect(parsed[2].fx, TextChoiceFx.glitch);
      expect(parsed[2].shape, TextChoiceShape.seal);
    });
  });

  group('2. Scheme C Composer, Relocated Retry, Scroll Pill & T3 BackdropFilter Rule', () {
    testWidgets('Scheme C removes bottom Undo/Retry, de-capsulates Deck & t/s, unmounts BackdropFilter when FX disabled, and relocates Retry to last AI block', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1360, 880);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var retried = false;
      TextComposerMode? pickedMode;
      final story = _makeShowcaseStory(extraFillerBlocks: 10);

      Widget buildApp({
        required bool enableStageFx,
        bool generating = false,
        double tps = 0,
        TextComposerMode mode = TextComposerMode.doAction,
        bool disableAnimations = false,
      }) => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: GeistTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: TextStudioView(
            data: TextStudioViewData(
              subPage: NavTextPage.stories,
              stories: [story],
              activeStory: story,
              lorebooks: const [],
              availableModels: const [_testModel],
              activeModel: _testModel,
              contextAssembly: null,
              readingPrefs: TextReadingPrefs(enableStageFx: enableStageFx),
              composerMode: mode,
              generating: generating,
              tokensPerSecond: tps,
              scenarios: const [],
            ),
            actions: _noopActions(
              onSetComposerMode: (m) => pickedMode = m,
              onRetryLast: () => retried = true,
            ),
          ),
        ),
      );

      // 1) Frosted active state: BackdropFilter mounted, mode popover works, no Undo in composer
      await tester.pumpWidget(
        buildApp(enableStageFx: true, generating: true, tps: 52.4),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(const Key('text-studio-composer-backdrop')), findsOneWidget);
      expect(find.byKey(const Key('text-studio-composer-aura-embers')), findsOneWidget);
      // Plain de-capsulated TPS text
      expect(find.byKey(const Key('text-studio-tps-label')), findsOneWidget);
      expect(find.text('52.4 t/s'), findsOneWidget);
      // Bottom Undo is gone
      expect(find.text('回退'), findsNothing);
      // Deck button is calm & flat (transparent bg, no border when idle)
      final deckBtnFinder = find.byKey(const Key('text-studio-deck-btn'));
      expect(deckBtnFinder, findsOneWidget);
      final deckContainer = tester.widget<Container>(
        find.descendant(of: deckBtnFinder, matching: find.byType(Container)).first,
      );
      final deckDec = deckContainer.decoration! as BoxDecoration;
      expect(deckDec.color, Colors.transparent);
      expect(deckDec.border, isNull);

      // Mode dropdown trigger opens popover & selects sayAction
      await tester.tap(find.byKey(const Key('text-studio-composer-mode-trigger')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('text-studio-composer-mode-popover')), findsOneWidget);
      await tester.tap(find.byKey(const Key('text-studio-mode-opt-sayAction')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(pickedMode, TextComposerMode.sayAction);

      // 2) T3 Code Perf Rule: when enableStageFx == false, BackdropFilter & aura host completely unmount!
      await tester.pumpWidget(buildApp(enableStageFx: false, generating: false));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const Key('text-studio-composer-backdrop')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('text-studio-composer-card')),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('text-studio-composer-aura-embers')), findsNothing);

      // 3) Scroll-to-bottom pill shows when away from bottom (ListView starts at offset 0 on long story!)
      expect(find.byKey(const Key('text-studio-scroll-to-bottom-btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('text-studio-scroll-to-bottom-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('text-studio-scroll-to-bottom-btn')), findsNothing);

      // 4) Relocated Retry appears on the LAST AI block when hovered and invokes onRetryLast
      final retryFinder = find.byKey(const Key('text-studio-block-retry-btn'));
      expect(retryFinder, findsOneWidget);
      final lastBlockText = find.textContaining('未登记住户').first;
      final hoverGesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await hoverGesture.addPointer(location: Offset.zero);
      addTearDown(hoverGesture.removePointer);
      await hoverGesture.moveTo(tester.getCenter(lastBlockText));
      await tester.pump(const Duration(milliseconds: 180));
      await tester.tap(retryFinder);
      await tester.pump(const Duration(milliseconds: 350));
      expect(retried, isTrue);
    });
  });

  group('3. Choice Chips & Composer Outer-Rim Aura FX Lifecycle & Real-Font Visual QC', () {
    testWidgets('All 6 composer aura FX render cleanly and run zero tickers when none/disabled/hidden', (
      tester,
    ) async {
      final visibility = ValueNotifier<bool>(true);
      addTearDown(visibility.dispose);

      Widget wrap(TextComposerAuraFx fx, {bool enabled = true}) => MaterialApp(
        theme: GeistTheme.dark,
        home: AppVisibilityScope(
          visibility: visibility,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 600,
                height: 110,
                child: TextComposerAuraHost(
                  fx: fx,
                  enabled: enabled,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xCC18181A),
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      for (final fx in TextComposerAuraFx.values) {
        await tester.pumpWidget(wrap(fx));
        await tester.pump(const Duration(milliseconds: 120));
        if (fx == TextComposerAuraFx.none) {
          expect(find.byKey(const Key('text-studio-composer-aura-none')), findsNothing);
        } else {
          expect(find.byKey(Key('text-studio-composer-aura-${fx.wireName}')), findsOneWidget);
        }
      }

      // Disabled -> zero Stack/tickers
      await tester.pumpWidget(wrap(TextComposerAuraFx.sweep, enabled: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('text-studio-composer-aura-sweep')), findsNothing);

      // Hidden window -> pauses cleanly without pending frame errors
      await tester.pumpWidget(wrap(TextComposerAuraFx.pulse, enabled: true));
      await tester.pump(const Duration(milliseconds: 60));
      visibility.value = false;
      await tester.pumpWidget(wrap(TextComposerAuraFx.pulse, enabled: true));
      await tester.pumpAndSettle();
    });

    testWidgets('Real-Font Dark & Light Visual QC Captures (Live Crimson Embers + Scheme C + FX Gallery)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1360, 880);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final qcPath = Platform.environment['TEXT_STUDIO_STAGE_QC_DIR'];
      final qcDir = (qcPath != null && qcPath.isNotEmpty)
          ? Directory(qcPath)
          : null;

      final persona = TextPersona(
        id: 'persona_linye',
        name: '林夜',
        summary: '外勤调查员',
        createdAt: DateTime(2026, 12, 10),
        updatedAt: DateTime(2026, 12, 10),
      );
      final story = _makeShowcaseStory(
        bgFx: TextStageBgFx.embers,
        bgTone: '#DC2626',
        composerFx: TextComposerAuraFx.embers,
        composerTone: '#F97316',
        extraFillerBlocks: 3,
      );

      final prevDisableShadows = debugDisableShadows;
      debugDisableShadows = false;
      try {
        // 1) Live Scheme C over crimson embers canvas (Dark & Light)
        for (final dark in [true, false]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('composer-live-qc-$dark'),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: dark ? GeistTheme.dark : GeistTheme.light,
              home: RepaintBoundary(
                key: boundaryKey,
                child: Scaffold(
                  body: TextStudioView(
                    data: TextStudioViewData(
                      subPage: NavTextPage.stories,
                      stories: [story],
                      activeStory: story,
                      activePersona: persona,
                      lorebooks: const [],
                      availableModels: const [_testModel],
                      activeModel: _testModel,
                      contextAssembly: null,
                      readingPrefs: const TextReadingPrefs(),
                      composerMode: TextComposerMode.doAction,
                      scenarios: const [],
                    ),
                    actions: _noopActions(),
                  ),
                ),
              ),
            ),
          );
          // Pump to mid-animation frame so sparks, droplets, and embers are visible
          await tester.pump(const Duration(milliseconds: 680));
          // Scroll to reveal the dramatic bottom prose while keeping scroll-to-bottom pill visible?
          // Let's scroll to near bottom (~120px up) so both "未登记住户" red glow AND "↓ 滚动到底部" pill appear!
          final listView = find.byKey(const Key('text-studio-story-scroll'));
          final scrollCtrl = tester.widget<ListView>(listView).controller!;
          if (scrollCtrl.hasClients && scrollCtrl.position.maxScrollExtent > 110) {
            scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent - 105);
            await tester.pump(const Duration(milliseconds: 120));
          }

          expect(find.byKey(const Key('text-studio-composer-backdrop')), findsOneWidget);
          expect(find.byKey(const Key('text-studio-composer-aura-embers')), findsOneWidget);

          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
              await File(
                '${qcDir.path}/composer-c-crimson-embers-${dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            });
          }
        }

        // 2) Full Choice Shapes × FX + All 6 Composer Outer-Rim Aura Matrix (Dark & Light)
        const galleryChoices = [
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '默认干净微签 (clean)',
            text: '日常选择保持干净',
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '触碰十三号按钮 (chamfer+blood)',
            text: '致命风险',
            icon: 'skull',
            tone: '#DC2626',
            shape: TextChoiceShape.chamfer,
            fx: TextChoiceFx.blood,
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '投入炭火炉 (chamfer+ember)',
            text: '烈焰风险',
            icon: 'flame',
            tone: '#F97316',
            shape: TextChoiceShape.chamfer,
            fx: TextChoiceFx.ember,
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '唤醒怀表回溯 (seal+glint)',
            text: '稀有契机',
            icon: 'clock',
            tone: '#D4B475',
            shape: TextChoiceShape.seal,
            fx: TextChoiceFx.glint,
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '直视门缝倒影 (jagged+tremor)',
            text: '理智动摇',
            icon: 'eye',
            tone: '#E5484D',
            shape: TextChoiceShape.jagged,
            fx: TextChoiceFx.tremor,
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '切入未知频段 (jagged+glitch)',
            text: '信号污染',
            icon: 'radio',
            tone: '#9E8CFC',
            shape: TextChoiceShape.jagged,
            fx: TextChoiceFx.glitch,
          ),
          TextAdventureSuggestion(
            mode: TextComposerMode.doAction,
            label: '趁电梯闭合前冲出 (clean+pulse)',
            text: '紧急抉择',
            icon: 'bolt',
            tone: '#3B82F6',
            shape: TextChoiceShape.clean,
            fx: TextChoiceFx.pulse,
          ),
        ];

        const auraSpecs = [
          (TextComposerAuraFx.mist, '#6EA8FE', 'mist · 寒雾幽气'),
          (TextComposerAuraFx.embers, '#F97316', 'embers · 火星余烬'),
          (TextComposerAuraFx.frost, '#38BDF8', 'frost · 霜晶凝寒'),
          (TextComposerAuraFx.pulse, '#DC2626', 'pulse · 濒危心跳'),
          (TextComposerAuraFx.sweep, '#6EA8FE', 'sweep · 轮廓扫光'),
          (TextComposerAuraFx.glitch, '#9E8CFC', 'glitch · 终端干扰'),
        ];

        for (final dark in [true, false]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('composer-fx-matrix-qc-$dark'),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: dark ? GeistTheme.dark : GeistTheme.light,
              home: RepaintBoundary(
                key: boundaryKey,
                child: Builder(
                  builder: (ctx) {
                    final c = ctx.ui;
                    return Scaffold(
                      backgroundColor: c.page,
                      body: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '叙事选项微签矩阵（4 外形 × 6 边缘动效）',
                              style: UiText.sans(
                                15,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Wrap(
                              spacing: 14,
                              runSpacing: 22,
                              children: [
                                for (final sg in galleryChoices)
                                  TextNarrativeChoiceChip(
                                    suggestion: sg,
                                    onTap: () {},
                                    enableStageFx: true,
                                    allowAnimatedFx: true,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 36),
                            Text(
                              '输入框外缘气息矩阵（严守 18px 圆角磨砂壳几何）',
                              style: UiText.sans(
                                15,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 22),
                            Expanded(
                              child: GridView.count(
                                crossAxisCount: 3,
                                mainAxisSpacing: 34,
                                crossAxisSpacing: 32,
                                childAspectRatio: 3.1,
                                clipBehavior: Clip.none,
                                children: [
                                  for (final (fx, hex, title) in auraSpecs)
                                    TextComposerAuraHost(
                                      fx: fx,
                                      tone: hex,
                                      borderRadius: 18,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 14,
                                        ),
                                        decoration: BoxDecoration(
                                          color: TextStudioGlassStyle.composerFill(
                                            c,
                                            frosted: true,
                                          ),
                                          borderRadius: BorderRadius.circular(18),
                                          border: Border.all(
                                            color: Color.lerp(
                                              TextStudioGlassStyle.rim(c),
                                              TextComposerAuraHost.resolveActiveTone(
                                                c,
                                                fx,
                                                hex,
                                              )!,
                                              c.dark ? 0.36 : 0.44,
                                            )!,
                                          ),
                                          boxShadow:
                                              TextStudioGlassStyle.composerShadows(c),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              title,
                                              style: UiText.sans(
                                                12.5,
                                                weight: FontWeight.w600,
                                                color: c.ink,
                                              ),
                                            ),
                                            Text(
                                              '输入你的行动…（Tab 切换模式）',
                                              style: UiText.sans(
                                                11.5,
                                                color: c.faint,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
          // Pump to ~5.81s so pulse (0.14 peak), glitch (0.87 active), blood droplet, embers, and sweep are all clearly visible
          await tester.pump(const Duration(milliseconds: 5810));

          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
              await File(
                '${qcDir.path}/composer-c-fx-matrix-${dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            });
          }
        }

        // 3) Full-state audit captures: hovered last AI block (relocated Retry) + open Mode Popover (Dark & Light)
        // Wrap MaterialApp inside RepaintBoundary so OverlayEntry popovers are captured in the PNG!
        for (final dark in [true, false]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundaryKey,
              child: MaterialApp(
                key: ValueKey('audit-popover-retry-$dark'),
                locale: const Locale('zh'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: dark ? GeistTheme.dark : GeistTheme.light,
                home: Scaffold(
                  body: TextStudioView(
                    data: TextStudioViewData(
                      subPage: NavTextPage.stories,
                      stories: [story],
                      activeStory: story,
                      activePersona: persona,
                      lorebooks: const [],
                      availableModels: const [_testModel],
                      activeModel: _testModel,
                      contextAssembly: null,
                      readingPrefs: const TextReadingPrefs(),
                      composerMode: TextComposerMode.doAction,
                      scenarios: const [],
                    ),
                    actions: _noopActions(),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 220));
          final scrollCtrl = tester
              .widget<ListView>(find.byKey(const Key('text-studio-story-scroll')))
              .controller!;
          if (scrollCtrl.hasClients) {
            scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent);
            await tester.pump(const Duration(milliseconds: 120));
          }
          // Hover last AI block so `编辑 · ↻ 重试 · 分叉 · 挂接图片 · 送去生图` fades in
          final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await hover.addPointer(location: Offset.zero);
          await hover.moveTo(tester.getCenter(find.textContaining('未登记住户').first));
          await tester.pump(const Duration(milliseconds: 180));
          // Open frosted Mode Dropdown Popover
          await tester.tap(find.byKey(const Key('text-studio-composer-mode-trigger')));
          await tester.pump(const Duration(milliseconds: 180));
          expect(find.byKey(const Key('text-studio-composer-mode-popover')), findsOneWidget);
          expect(find.byKey(const Key('text-studio-block-retry-btn')), findsOneWidget);

          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
              await File(
                '${qcDir.path}/audit-popover-retry-${dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            });
          }
          await hover.removePointer();
        }

        // 4) All composer states board: Generating (plain t/s + Stop), Say + Staged Bar, OOC + Macros, FX-off + Overloaded Deck + A2 Strip
        final now = DateTime(2026, 12, 10, 12, 0);
        final overloadedStory = story.copyWith(
          stageState: const TextStoryStageState(),
          actionDeck: const TextActionDeck(
            title: '随身背包',
            icon: 'backpack',
            tone: 'warn',
            tabs: [
              TextActionTab(
                id: 'bag',
                title: '随身背包',
                capacity: 4,
                items: [
                  TextActionItem(id: 'i1', name: '煤油手电', icon: 'torch'),
                  TextActionItem(id: 'i2', name: '粗盐小袋', icon: 'spark'),
                  TextActionItem(id: 'i3', name: '停摆怀表', icon: 'clock'),
                  TextActionItem(id: 'i4', name: '铜钥匙', icon: 'key'),
                  TextActionItem(id: 'i5', name: '磁带盒', icon: 'radio'),
                ],
              ),
            ],
          ),
          scheduledEvents: [
            TextScheduledEvent(
              id: 'ev_1',
              kind: TextProactiveEventKind.deadline,
              label: '十三层电梯门即将彻底闭合',
              prompt: '电梯闭合',
              icon: 'alarm',
              tone: 'danger',
              fx: TextProactiveFx.sweep,
              delaySeconds: 45,
              remainingSeconds: 18,
              createdAt: now,
            ),
          ],
        );
        final sayStory = story.copyWith(
          stageState: const TextStoryStageState(
            composerFx: TextComposerAuraFx.sweep,
            composerTone: '#F1A10D',
          ),
          suggestions: const [
            TextAdventureSuggestion(
              mode: TextComposerMode.sayAction,
              label: '轻声试探',
              text: '“镜子里的那位，你是十三层的住户吗？”',
            ),
            TextAdventureSuggestion(
              mode: TextComposerMode.sayAction,
              label: '念出禁语真名',
              text: '“我记得你的名字——从现在起，走廊归我管。”',
              icon: 'eye',
              tone: '#D4B475',
              shape: TextChoiceShape.seal,
              fx: TextChoiceFx.glint,
            ),
          ],
        );
        final oocMacros = [
          const TextDirectorMacro(
            id: 'm1',
            label: '放慢恐怖节奏',
            instruction: '接下来两回合放慢节奏，多写环境声响细节',
          ),
          const TextDirectorMacro(
            id: 'm2',
            label: '切回门厅视角',
            instruction: '把视角切到门厅外的陈砚那边',
            autoSubmit: true,
          ),
        ];
        const stagedSample = <TextInvokedActionRef>[
          TextInvokedActionRef(
            tabId: 'bag',
            tabTitle: '随身背包',
            itemId: 'lamp',
            name: '煤油手电',
            icon: 'torch',
            tone: 'warn',
            verb: '照亮',
            meta: '电量 64%',
          ),
        ];

        for (final dark in [true, false]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('audit-states-board-$dark'),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: dark ? GeistTheme.dark : GeistTheme.light,
              home: RepaintBoundary(
                key: boundaryKey,
                child: Builder(
                  builder: (ctx) {
                    final c = ctx.ui;
                    Widget rowBlock(String title, Widget dock) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 24, bottom: 2),
                          child: Text(
                            title,
                            style: UiText.sans(
                              11.5,
                              weight: FontWeight.w600,
                              color: c.muted,
                            ),
                          ),
                        ),
                        dock,
                      ],
                    );
                    return Scaffold(
                      backgroundColor: c.page,
                      body: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  rowBlock(
                                    '① 生成中（无胶囊淡灰 t/s + 红色停止圆钮 + 常态平铺交互盒）',
                                    TextStudioComposerDock(
                                      data: TextStudioViewData(
                                        subPage: NavTextPage.stories,
                                        stories: [story],
                                        activeStory: story,
                                        lorebooks: const [],
                                        availableModels: const [_testModel],
                                        activeModel: _testModel,
                                        contextAssembly: null,
                                        readingPrefs: const TextReadingPrefs(),
                                        composerMode: TextComposerMode.doAction,
                                        generating: true,
                                        tokensPerSecond: 52.4,
                                        scenarios: const [],
                                      ),
                                      actions: _noopActions(),
                                      onOpenContextModal: () {},
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  rowBlock(
                                    '② 对话模式（暖金边框/触发器/发送钮 + 挂载物品栏 + 扫光）',
                                    TextStudioComposerDock(
                                      data: TextStudioViewData(
                                        subPage: NavTextPage.stories,
                                        stories: [sayStory],
                                        activeStory: sayStory,
                                        lorebooks: const [],
                                        availableModels: const [_testModel],
                                        activeModel: _testModel,
                                        contextAssembly: null,
                                        readingPrefs: const TextReadingPrefs(),
                                        composerMode: TextComposerMode.sayAction,
                                        stagedDeckActions: stagedSample,
                                        scenarios: const [],
                                      ),
                                      actions: _noopActions(),
                                      onOpenContextModal: () {},
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  rowBlock(
                                    '③ 幕后模式（导演紫边框/发送钮 + 8px 导演宏条）',
                                    TextStudioComposerDock(
                                      data: TextStudioViewData(
                                        subPage: NavTextPage.stories,
                                        stories: [story],
                                        activeStory: story,
                                        lorebooks: const [],
                                        availableModels: const [_testModel],
                                        activeModel: _testModel,
                                        contextAssembly: null,
                                        readingPrefs: const TextReadingPrefs(),
                                        composerMode: TextComposerMode.ooc,
                                        directorMacros: oocMacros,
                                        scenarios: const [],
                                      ),
                                      actions: _noopActions(),
                                      onOpenContextModal: () {},
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  rowBlock(
                                    '④ 关闭特效降级态（卸载 BackdropFilter）+ 超载背包 5/4 + A2 倒计时条',
                                    TextStudioComposerDock(
                                      data: TextStudioViewData(
                                        subPage: NavTextPage.stories,
                                        stories: [overloadedStory],
                                        activeStory: overloadedStory,
                                        lorebooks: const [],
                                        availableModels: const [_testModel],
                                        activeModel: _testModel,
                                        contextAssembly: null,
                                        readingPrefs: const TextReadingPrefs(
                                          enableStageFx: false,
                                        ),
                                        composerMode: TextComposerMode.doAction,
                                        scenarios: const [],
                                      ),
                                      actions: _noopActions(),
                                      onOpenContextModal: () {},
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 520));
          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
              await File(
                '${qcDir.path}/audit-states-board-${dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            });
          }
        }
      } finally {
        debugDisableShadows = prevDisableShadows;
      }
    });
  });

  group('4. Sidebar card cleanup, choice hover stability, and auto-follow bottom scroll', () {
    testWidgets(
      'sidebar story card omits model display name while keeping engine badge icon and turns',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final story = _makeShowcaseStory();
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: GeistTheme.dark,
            home: Scaffold(
              body: TextStudioView(
                data: TextStudioViewData(
                  subPage: NavTextPage.stories,
                  stories: [story],
                  activeStory: story,
                  lorebooks: const [],
                  availableModels: const [_testModel],
                  activeModel: _testModel,
                  contextAssembly: null,
                  readingPrefs: const TextReadingPrefs(),
                  composerMode: TextComposerMode.doAction,
                  scenarios: const [],
                ),
                actions: _noopActions(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        final cardFinder = find.byKey(Key('text-studio-story-card-${story.id}'));
        expect(cardFinder, findsOneWidget);
        expect(
          find.descendant(
            of: cardFinder,
            matching: find.byKey(Key('story-engine-badge-${story.id}')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: cardFinder,
            matching: find.textContaining('deepseek'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: cardFinder,
            matching: find.textContaining('DeepSeek'),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'animated choice chip keeps state, hit-test stability, and tooltip alive across parent rebuilds',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final baseStory = _makeShowcaseStory().copyWith(
          suggestions: const [
            TextAdventureSuggestion(
              mode: TextComposerMode.doAction,
              label: '蹲下验脚印',
              text: '蹲下身，指尖悬在那枚湿脚印上方半寸。',
              icon: 'eye',
              tone: '#9E8CFC',
              shape: TextChoiceShape.seal,
              fx: TextChoiceFx.glitch,
              hint: '真实地面干净，湿痕只在镜中',
            ),
            TextAdventureSuggestion(
              mode: TextComposerMode.doAction,
              label: '横刀卡门',
              text: '反手将短刃横卡在门缝里。',
              fx: TextChoiceFx.tremor,
              hint: '震颤选项测试',
            ),
          ],
        );

        Widget buildDock(int tick) {
          // Changing scheduledEvents remainingSeconds simulates 500ms proactive ticker rebuilds
          final tickingStory = baseStory.copyWith(
            scheduledEvents: [
              TextScheduledEvent(
                id: 'ev_1',
                kind: TextProactiveEventKind.deadline,
                label: '门后倒计时',
                prompt: '倒计时触发',
                icon: 'alarm',
                tone: 'danger',
                fx: TextProactiveFx.sweep,
                delaySeconds: 60,
                remainingSeconds: 60.0 - tick * 0.5,
                createdAt: DateTime(2026, 12, 10),
              ),
            ],
          );
          return MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: GeistTheme.dark,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: TextStudioComposerDock(
                  data: TextStudioViewData(
                    subPage: NavTextPage.stories,
                    stories: [tickingStory],
                    activeStory: tickingStory,
                    lorebooks: const [],
                    availableModels: const [_testModel],
                    activeModel: _testModel,
                    contextAssembly: null,
                    readingPrefs: const TextReadingPrefs(),
                    composerMode: TextComposerMode.doAction,
                    scenarios: const [],
                  ),
                  actions: _noopActions(),
                  onOpenContextModal: () {},
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildDock(0));
        await tester.pump(const Duration(milliseconds: 50));

        final chipFinder = find.widgetWithText(TextNarrativeChoiceChip, '蹲下验脚印');
        expect(chipFinder, findsOneWidget);
        final initialElement = tester.element(chipFinder);

        // Verify Transform inside chip disables hit-test shifting
        final transforms = tester
            .widgetList<Transform>(
              find.descendant(
                of: chipFinder,
                matching: find.byType(Transform),
              ),
            )
            .toList();
        expect(transforms, isNotEmpty);
        expect(transforms.every((t) => t.transformHitTests == false), isTrue);

        // Hover over the chip until Tooltip shows
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await tester.pump();
        await mouse.moveTo(tester.getCenter(chipFinder));
        await tester.pump(const Duration(milliseconds: 420));

        expect(find.textContaining('真实地面干净，湿痕只在镜中'), findsOneWidget);

        // Simulate 4 proactive ticker rebuilds while mouse stays hovered
        for (var tick = 1; tick <= 4; tick++) {
          await tester.pumpWidget(buildDock(tick));
          await tester.pump(const Duration(milliseconds: 120));
          expect(identical(tester.element(chipFinder), initialElement), isTrue);
          expect(find.textContaining('真实地面干净，湿痕只在镜中'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'auto-follows bottom on send and streaming, detaches immediately on upward user scroll, and re-attaches on next send',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 760);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var story = _makeShowcaseStory(extraFillerBlocks: 16);
        var generating = false;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: GeistTheme.dark,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return TextStudioView(
                    data: TextStudioViewData(
                      subPage: NavTextPage.stories,
                      stories: [story],
                      activeStory: story,
                      lorebooks: const [],
                      availableModels: const [_testModel],
                      activeModel: _testModel,
                      contextAssembly: null,
                      readingPrefs: const TextReadingPrefs(
                        enableStageFx: false,
                      ),
                      composerMode: TextComposerMode.doAction,
                      generating: generating,
                      scenarios: const [],
                    ),
                    actions: _noopActions(),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        final listFinder = find.byKey(const Key('text-studio-story-scroll'));
        final ctrl = tester.widget<ListView>(listFinder).controller!;
        expect(ctrl.position.maxScrollExtent, greaterThan(400));
        expect(ctrl.offset, equals(0.0));

        // 1. User sends a message -> auto-follow engages and scrolls to bottom
        setHostState(() {
          generating = true;
          story = story.copyWith(
            blocks: [
              ...story.blocks,
              TextStoryBlock(
                id: 'u_new_1',
                source: TextBlockSource.doAction,
                branches: const ['我伸手推开十三层那扇半掩的铁门。'],
                createdAt: DateTime(2026, 12, 10, 12, 5),
              ),
              TextStoryBlock(
                id: 'ai_stream_1',
                source: TextBlockSource.ai,
                branches: const ['铁门发出一声刺耳的长鸣。'],
                createdAt: DateTime(2026, 12, 10, 12, 5),
              ),
            ],
          );
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 260));
        await tester.pump();
        expect(
          (ctrl.position.maxScrollExtent - ctrl.offset).abs(),
          lessThanOrEqualTo(2.0),
        );

        // 2. Streaming grows content -> stays pinned at bottom while attached
        setHostState(() {
          final updated = List<TextStoryBlock>.from(story.blocks);
          updated[updated.length - 1] = updated.last.copyWith(
            branches: [
              List.filled(
                8,
                '铁门后的冷雾扑面而来，走廊深处的应急灯一盏接一盏亮起，照出满地湿漉漉的脚印。',
              ).join('\n\n'),
            ],
          );
          story = story.copyWith(blocks: updated);
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          (ctrl.position.maxScrollExtent - ctrl.offset).abs(),
          lessThanOrEqualTo(2.0),
        );

        // 3. User scrolls UP -> detaches immediately and further streaming does NOT pull back down
        final detachedTarget = (ctrl.position.maxScrollExtent - 320).clamp(
          0.0,
          ctrl.position.maxScrollExtent,
        );
        ctrl.jumpTo(detachedTarget);
        await tester.pump();
        expect(ctrl.offset, closeTo(detachedTarget, 1.0));

        setHostState(() {
          final updated = List<TextStoryBlock>.from(story.blocks);
          updated[updated.length - 1] = updated.last.copyWith(
            branches: [
              '${updated.last.activeText}\n\n${List.filled(6, '脚步声在更远处停了下来，门缝里的寒意又沉了一分。').join('\n\n')}',
            ],
          );
          story = story.copyWith(blocks: updated);
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(ctrl.offset, closeTo(detachedTarget, 1.0));
        expect(
          ctrl.position.maxScrollExtent - ctrl.offset,
          greaterThan(250.0),
        );

        // 4. User sends another message -> re-engages auto-follow and scrolls back to bottom
        setHostState(() {
          generating = false;
        });
        await tester.pump();
        setHostState(() {
          generating = true;
          story = story.copyWith(
            blocks: [
              ...story.blocks,
              TextStoryBlock(
                id: 'u_new_2',
                source: TextBlockSource.sayAction,
                branches: const ['“谁在那边？”'],
                createdAt: DateTime(2026, 12, 10, 12, 6),
              ),
            ],
          );
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 260));
        await tester.pump();
        expect(
          (ctrl.position.maxScrollExtent - ctrl.offset).abs(),
          lessThanOrEqualTo(2.0),
        );

        // 5. Mouse wheel UP during active streaming also detaches immediately
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: tester.getCenter(listFinder));
        await tester.pump();
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(listFinder),
            scrollDelta: const Offset(0, -240),
          ),
        );
        await tester.pump();
        final wheelDetachedOffset = ctrl.offset;
        expect(ctrl.position.maxScrollExtent - wheelDetachedOffset, greaterThan(100.0));

        setHostState(() {
          final updated = List<TextStoryBlock>.from(story.blocks);
          updated.add(
            TextStoryBlock(
              id: 'ai_after_wheel',
              source: TextBlockSource.ai,
              branches: [
                List.filled(6, '门后的脚步声又近了一步，但视野仍稳稳停在你向上翻阅的段落。').join('\n\n'),
              ],
              createdAt: DateTime(2026, 12, 10, 12, 7),
            ),
          );
          story = story.copyWith(blocks: updated);
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(ctrl.offset, closeTo(wheelDetachedOffset, 1.0));
      },
    );
  });
}
