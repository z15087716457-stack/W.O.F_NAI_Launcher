import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_gm_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_story_pi_bridge.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/app_visibility_scope.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_canvas_fx.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';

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

TextStudioActions _noopActions() => TextStudioActions(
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
);

void main() {
  setUpAll(_loadWindowsNarrativeFonts);

  group('C1 + C2: story_stage tool & TextStoryCanvasFxStage (#6 + #12)', () {
    test('TextStoryStageState JSON roundtrip & TextStoryGmTools story_stage + <turn_context>', () async {
      final now = DateTime(2026, 12, 10, 11, 0);
      var story = TextStory(
        id: 'story_c1',
        mode: TextStoryMode.adventure,
        title: '黑曜石神谕',
        engine: TextStoryEngine.thirdParty,
        createdAt: now,
        updatedAt: now,
      );
      TextStagePulseFx? firedPulse;
      String? firedTone;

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
          if (pulseFx != null) {
            firedPulse = pulseFx;
            firedTone = pulseTone;
          }
          return story.stageState;
        },
      );

      // 1. Set subtitle + embers + heartbeat pulse
      await gm.execute(
        'story_stage',
        const {
          'subtitle': '终末之环 · 午夜',
          'bg_fx': 'embers',
          'bg_tone': '#DC2626',
          'bg_intensity': 'high',
          'pulse_fx': 'heartbeat',
        },
        NaiAgentCancellation(),
      );
      expect(story.subtitle, '终末之环 · 午夜');
      expect(story.stageState.bgFx, TextStageBgFx.embers);
      expect(story.stageState.bgTone, '#DC2626');
      expect(story.stageState.bgIntensity, TextStageBgIntensity.high);
      expect(firedPulse, TextStagePulseFx.heartbeat);
      expect(firedTone, '#DC2626');

      // JSON roundtrip preserves subtitle & stageState
      final roundtrip = TextStory.fromJson(story.toJson());
      expect(roundtrip.subtitle, '终末之环 · 午夜');
      expect(roundtrip.stageState, story.stageState);

      // <turn_context> includes active Story Stage summary
      final payload = TextStoryPiBridge.buildTurnUserPayload(
        story: story,
        availableLorebooks: const [],
        userInputText: '向前迈出一步',
        isOpeningSeed: false,
      );
      expect(payload, contains('[Story Stage'));
      expect(payload, contains('bg_fx=embers'));
      expect(payload, contains('终末之环 · 午夜'));

      // 2. Clear bg_fx back to none
      await gm.execute(
        'story_stage',
        const {'clear_bg_fx': true},
        NaiAgentCancellation(),
      );
      expect(story.stageState.isActive, isFalse);
      expect(story.stageState.bgFx, TextStageBgFx.none);
    });

    testWidgets(
      'renders all 6 ambient FX modes, fires flash/quake/heartbeat pulses, and runs zero tickers when hidden or disabled',
      (tester) async {
        final visibility = ValueNotifier<bool>(true);
        addTearDown(visibility.dispose);

        for (final fx in TextStageBgFx.values) {
          await tester.pumpWidget(
            MaterialApp(
              theme: GeistTheme.dark,
              home: AppVisibilityScope(
                visibility: visibility,
                child: Scaffold(
                  body: TextStoryCanvasFxStage(
                    storyId: 's1',
                    stageState: TextStoryStageState(
                      bgFx: fx,
                      bgTone: '#DC2626',
                      bgIntensity: TextStageBgIntensity.mid,
                    ),
                    enabled: true,
                    child: const Center(child: Text('Story Prose')),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 60));
          expect(find.text('Story Prose'), findsOneWidget);
          if (fx == TextStageBgFx.none) {
            expect(find.byKey(const Key('text-studio-canvas-fx-none')), findsNothing);
          } else {
            expect(
              find.byKey(Key('text-studio-canvas-fx-${fx.wireName}')),
              findsOneWidget,
            );
          }
        }

        // Turning off global enableStageFx removes ambient layer immediately
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: AppVisibilityScope(
              visibility: visibility,
              child: const Scaffold(
                body: TextStoryCanvasFxStage(
                  storyId: 's1',
                  stageState: TextStoryStageState(
                    bgFx: TextStageBgFx.embers,
                    bgTone: '#DC2626',
                  ),
                  enabled: false,
                  child: Center(child: Text('Story Prose')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('text-studio-canvas-fx-embers')), findsNothing);

        // Pulse cues fire once when sequence advances on mounted stage and finish cleanly
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: AppVisibilityScope(
              visibility: visibility,
              child: const Scaffold(
                body: TextStoryCanvasFxStage(
                  storyId: 's1',
                  stageState: TextStoryStageState(),
                  enabled: true,
                  child: Center(child: Text('Pulse Test')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        for (final entry in [
          (1, TextStagePulseFx.flash),
          (2, TextStagePulseFx.quake),
          (3, TextStagePulseFx.heartbeat),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: GeistTheme.dark,
              home: AppVisibilityScope(
                visibility: visibility,
                child: Scaffold(
                  body: TextStoryCanvasFxStage(
                    storyId: 's1',
                    stageState: const TextStoryStageState(),
                    enabled: true,
                    pulseEvent: TextStoryStagePulseEvent(
                      storyId: 's1',
                      kind: entry.$2,
                      sequence: entry.$1,
                      tone: '#DC2626',
                    ),
                    child: const Center(child: Text('Pulse Test')),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            find.byKey(Key('text-studio-canvas-pulse-${entry.$2.name}')),
            findsOneWidget,
          );
          await tester.pump(const Duration(milliseconds: 1000));
          expect(
            find.byKey(Key('text-studio-canvas-pulse-${entry.$2.name}')),
            findsNothing,
          );
        }

        // Hidden visibility stops frames cleanly
        visibility.value = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: AppVisibilityScope(
              visibility: visibility,
              child: const Scaffold(
                body: TextStoryCanvasFxStage(
                  storyId: 's1',
                  stageState: TextStoryStageState(bgFx: TextStageBgFx.mist),
                  enabled: true,
                  child: Center(child: Text('Hidden')),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'Final Full A+B+C Real-Font Visual QC Captures (Dark & Light with embers + Tezcatlipoca glow + custom board)',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final now = DateTime(2026, 12, 10, 11, 30);
        final persona = TextPersona(
          id: 'p_obs',
          name: '林夜',
          description: '外勤调查员',
          createdAt: now,
          updatedAt: now,
        );
        final story = TextStory(
          id: 'story_final_abc',
          mode: TextStoryMode.adventure,
          title: '黑曜石神谕 · 终末之环',
          subtitle: '“凡凝视烟镜者，终将听见黑日敲响自己的名讳。”',
          engine: TextStoryEngine.thirdParty,
          modelId: 'deepseek-v4.1',
          providerId: 'prov_opencode',
          personaId: persona.id,
          stageState: const TextStoryStageState(
            bgFx: TextStageBgFx.embers,
            bgTone: '#DC2626',
            bgIntensity: TextStageBgIntensity.mid,
          ),
          boardCards: [
            TextStoryBoardCard(
              id: 'case_card',
              title: '案件档案 · A-1147',
              kind: TextStoryBoardCardKind.kv,
              entries: const {
                '地点': '雾隐公寓 · 临江路 88 号',
                '异级': 'B-（十三层未登记）',
              },
              icon: 'scroll',
              tone: '#D4B475',
              titleBorder: true,
              titleFill: false,
              updatedAt: now,
            ),
            TextStoryBoardCard(
              id: 'vitals_card',
              title: '调查员状态',
              kind: TextStoryBoardCardKind.meters,
              meters: const [
                TextStoryBoardMeter(
                  label: '理智 SAN',
                  value: 68,
                  max: 100,
                  tone: 'accent',
                ),
                TextStoryBoardMeter(
                  label: '雾蚀污染',
                  value: 24,
                  max: 100,
                  tone: 'err',
                ),
              ],
              icon: 'heart',
              tone: '#3DD68C',
              titleBorder: false,
              titleFill: true,
              updatedAt: now,
            ),
          ],
          blocks: [
            TextStoryBlock(
              id: 'abc_open',
              source: TextBlockSource.prompt,
              branches: const [
                '''黑曜石大厅的穹顶裂开一道赤红缝隙，灰烬如逆流的雪缓缓浮向高空。

<say name="特莉波卡" tone="#DC2626" fx="glow" sub="终末审判" tintSpeech="true">
死与恶衔接黑暗之环。
生与善敲响末日之钟。
<tx color="#EF4444" size="lg" font="serif" fx="glow">**我手持镰刀收割万物——而你的名字，正在今夜的簿册之首。**</tx>
</say>

<say name="太虚剑灵" tone="#C084FC" fx="mist" sub="灵台传音" icon="sword">
<tx font="kai" size="lg" color="#C084FC">心若冰清，天塌不惊。</tx>
</say>''',
              ],
              createdAt: now,
            ),
            TextStoryBlock(
              id: 'abc_say',
              source: TextBlockSource.sayAction,
              branches: const ['“阿柊？频道里刚才是谁在说话——镜子里的门牌号为什么是十三？”'],
              createdAt: now,
            ),
            TextStoryBlock(
              id: 'abc_pro',
              source: TextBlockSource.ai,
              proactive: const TextProactiveBlockMeta(
                kind: TextProactiveEventKind.event,
                tag: '突发异象 · 门后敲击',
                icon: 'skull',
                tone: 'danger',
              ),
              branches: const [
                '''<say name="未登记住户" tone="#DC2626" fx="glow" sub="来自 13F · 极近距离" icon="eye" tintSpeech="true">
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
        const model = TextModelOption(
          modelId: 'deepseek-v4.1',
          displayName: 'DeepSeek V4.1',
          badge: 'Pi',
          subtitle: 'OpenCode',
          providerId: 'prov_opencode',
          isOfficialNai: false,
        );

        final qcPath = Platform.environment['TEXT_STUDIO_STAGE_QC_DIR'];
        final qcDir = (qcPath != null && qcPath.isNotEmpty)
            ? Directory(qcPath)
            : null;

        final prevDisableShadows = debugDisableShadows;
        debugDisableShadows = false;
        try {
          for (final dark in [true, false]) {
            final boundaryKey = GlobalKey();
            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('final-abc-qc-$dark'),
                locale: const Locale('zh'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: dark ? GeistTheme.dark : GeistTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(disableAnimations: true),
                  child: child!,
                ),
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
                        availableModels: const [model],
                        activeModel: model,
                        contextAssembly: null,
                        readingPrefs: const TextReadingPrefs(),
                        composerMode: TextComposerMode.sayAction,
                        scenarios: const [],
                      ),
                      actions: _noopActions(),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 120));
            expect(find.byKey(const Key('text-studio-canvas-fx-embers')), findsOneWidget);

            if (qcDir != null) {
              await tester.runAsync(() async {
                await qcDir.create(recursive: true);
                final boundary = boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
                final img = await boundary.toImage(pixelRatio: 1.0);
                final data = await img.toByteData(format: ui.ImageByteFormat.png);
                final out = File(
                  '${qcDir.path}/final-abc-${dark ? 'dark' : 'light'}.png',
                );
                await out.writeAsBytes(data!.buffer.asUint8List());
              });
            }
          }
          // 1:1 Preset ①（雾隐公寓 · 恐怖红字）parity capture: blue mist + 阿柊 flicker + 外勤调查员 林夜 + 未登记住户 glow
          final horrorStory = TextStory(
            id: 'story_horror_parity',
            mode: TextStoryMode.adventure,
            title: '雾港夜班档案 · 第十三层',
            subtitle: '案卷编号 A-1147 · 凌晨 02:17 · 不要在深雾期按下不存在的楼层。',
            engine: TextStoryEngine.thirdParty,
            modelId: 'deepseek-v4.1',
            providerId: 'prov_opencode',
            personaId: persona.id,
            stageState: const TextStoryStageState(
              bgFx: TextStageBgFx.mist,
              bgTone: '#6EA8FE',
              bgIntensity: TextStageBgIntensity.mid,
            ),
            blocks: [
              TextStoryBlock(
                id: 'hp_1',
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
                id: 'hp_2',
                source: TextBlockSource.sayAction,
                branches: const ['“阿柊？频道里刚才是谁在说话——镜子里的门牌号为什么是十三？”'],
                createdAt: now,
              ),
              TextStoryBlock(
                id: 'hp_3',
                source: TextBlockSource.ai,
                proactive: const TextProactiveBlockMeta(
                  kind: TextProactiveEventKind.event,
                  tag: '突发异象 · 门后敲击',
                  icon: 'skull',
                  tone: 'danger',
                ),
                branches: const [
                  '''电梯轿厢的灯光猛地暗下去半秒，紧接着，耳机里传来清晰而缓慢的第十三下敲门声——就在你的后颈外侧。

<say name="未登记住户" tone="#DC2626" fx="glow" sub="来自 13F · 极近距离" icon="eye" tintSpeech="true">
你已经听见了。
<tx color="#DC2626" size="xl" font="serif" fx="tremor">**不 要 回 头 。**</tx>
</say>

<tx fx="whisper" size="sm" color="muted">（镜面上的雾气正一寸寸化开，倒影里的你，嘴角比现实慢了半拍。）</tx>''',
                ],
                createdAt: now,
              ),
            ],
            createdAt: now,
            updatedAt: now,
          );
          final horrorKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              key: const ValueKey('parity-horror-preset'),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: GeistTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: RepaintBoundary(
                key: horrorKey,
                child: Scaffold(
                  body: TextStudioView(
                    data: TextStudioViewData(
                      subPage: NavTextPage.stories,
                      stories: [horrorStory],
                      activeStory: horrorStory,
                      activePersona: persona,
                      lorebooks: const [],
                      availableModels: const [model],
                      activeModel: model,
                      contextAssembly: null,
                      readingPrefs: const TextReadingPrefs(),
                      composerMode: TextComposerMode.sayAction,
                      scenarios: const [],
                    ),
                    actions: _noopActions(),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = horrorKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final data = await img.toByteData(format: ui.ImageByteFormat.png);
              await File('${qcDir.path}/parity-horror-dark.png')
                  .writeAsBytes(data!.buffer.asUint8List());
            });
          }

          // 6-mode BG FX visual matrix (vignette / mist / embers / rain / snow / static)
          final matrixKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              key: const ValueKey('parity-bg-matrix'),
              theme: GeistTheme.dark,
              home: RepaintBoundary(
                key: matrixKey,
                child: Scaffold(
                  backgroundColor: const Color(0xFF0E0E0E),
                  body: GridView.count(
                    crossAxisCount: 3,
                    childAspectRatio: 1.45,
                    padding: const EdgeInsets.all(14),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    children: [
                      for (final item in const [
                        ('vignette · 呼吸暗角', TextStageBgFx.vignette, '#DC2626'),
                        ('mist · 流动冷雾', TextStageBgFx.mist, '#6EA8FE'),
                        ('embers · 飘浮余烬', TextStageBgFx.embers, '#DC2626'),
                        ('rain · 细雨斜丝', TextStageBgFx.rain, '#94A3B8'),
                        ('snow · 慢飘雪粒', TextStageBgFx.snow, '#CBD5E1'),
                        ('static · 信号雪花', TextStageBgFx.staticNoise, '#3B82F6'),
                      ])
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFF111111),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF262626)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: TextStoryCanvasFxStage(
                            storyId: 'm_${item.$2.wireName}',
                            stageState: TextStoryStageState(
                              bgFx: item.$2,
                              bgTone: item.$3,
                              bgIntensity: TextStageBgIntensity.high,
                            ),
                            enabled: true,
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    item.$1,
                                    style: const TextStyle(
                                      color: Color(0xFFEDEDED),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Text(
                                    '正文阅读对比度清晰，底层氛围克制通透。',
                                    style: TextStyle(
                                      color: Color(0xFFA1A1A1),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 180));
          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = matrixKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final data = await img.toByteData(format: ui.ImageByteFormat.png);
              await File('${qcDir.path}/parity-bg-matrix-dark.png')
                  .writeAsBytes(data!.buffer.asUint8List());
            });
          }
        } finally {
          debugDisableShadows = prevDisableShadows;
        }
      },
    );

    testWidgets(
      'canvas_ambient_fx.frag loads and renders unified dithered mist/vignette/embers without errors',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prog = await tester.runAsync(
          () => ui.FragmentProgram.fromAsset(
            'shaders/text_studio/canvas_ambient_fx.frag',
          ),
        );
        expect(prog, isNotNull);

        final qcPath = Platform.environment['TEXT_STUDIO_STAGE_QC_DIR'];
        final qcDir = (qcPath != null && qcPath.isNotEmpty)
            ? Directory(qcPath)
            : null;

        for (final sample in const [
          ('mist-blue', TextStageBgFx.mist, '#6EA8FE', TextStageBgIntensity.mid),
          ('mist-slate', TextStageBgFx.mist, '#52525B', TextStageBgIntensity.low),
          ('vignette', TextStageBgFx.vignette, '#A855F7', TextStageBgIntensity.mid),
          ('embers', TextStageBgFx.embers, '#DC2626', TextStageBgIntensity.mid),
        ]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('shader-qc-${sample.$1}'),
              theme: GeistTheme.dark,
              home: RepaintBoundary(
                key: boundaryKey,
                child: Scaffold(
                  backgroundColor: const Color(0xFF141416),
                  body: TextStoryCanvasFxStage(
                    storyId: 'shader_${sample.$1}',
                    stageState: TextStoryStageState(
                      bgFx: sample.$2,
                      bgTone: sample.$3,
                      bgIntensity: sample.$4,
                    ),
                    enabled: true,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(
            find.byKey(Key('text-studio-canvas-fx-${sample.$2.wireName}')),
            findsOneWidget,
          );
          if (qcDir != null && sample.$2 == TextStageBgFx.mist) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
              await File('${qcDir.path}/shader-${sample.$1}.png')
                  .writeAsBytes(bytes!.buffer.asUint8List());
            });
          }
        }

        // Also verify flash (mode 3) and heartbeat (mode 1) pulse overlays render via shader cleanly
        await tester.pumpWidget(
          const MaterialApp(
            key: ValueKey('shader-pulse-host'),
            themeMode: ThemeMode.dark,
            home: Scaffold(
              backgroundColor: Color(0xFF141416),
              body: TextStoryCanvasFxStage(
                storyId: 'shader_pulse',
                stageState: TextStoryStageState(),
                enabled: true,
                child: SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pump();
        for (final entry in const [
          (1, TextStagePulseFx.flash, '#FFFFFF'),
          (2, TextStagePulseFx.heartbeat, '#DC2626'),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              key: const ValueKey('shader-pulse-host'),
              theme: GeistTheme.dark,
              home: Scaffold(
                backgroundColor: const Color(0xFF141416),
                body: TextStoryCanvasFxStage(
                  storyId: 'shader_pulse',
                  stageState: const TextStoryStageState(),
                  enabled: true,
                  pulseEvent: TextStoryStagePulseEvent(
                    storyId: 'shader_pulse',
                    kind: entry.$2,
                    sequence: entry.$1,
                    tone: entry.$3,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
          expect(
            find.byKey(Key('text-studio-canvas-pulse-${entry.$2.name}')),
            findsOneWidget,
          );
          await tester.pump(const Duration(milliseconds: 950));
          expect(
            find.byKey(Key('text-studio-canvas-pulse-${entry.$2.name}')),
            findsNothing,
          );
        }
      },
    );
  });
}
