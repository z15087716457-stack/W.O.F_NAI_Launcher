import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_narrative_stage_parser.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_stage_ui.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_view.dart';

import '../../../helpers/studio_capture_fonts.dart';

TextStudioActions _noopActions({
  ValueChanged<TextReadingPrefs>? onUpdateReadingPrefs,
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
  onUpdateReadingPrefs: onUpdateReadingPrefs ?? (_) {},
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
  setUpAll(loadStudioCaptureFonts);

  group('TextStudioStageProseView & TextStageCharacterSayBlock (#8-#11)', () {
    testWidgets(
      'streaming RevealQueue paces slowly, pauses, bursts instant, and skips to full on tap',
      (tester) async {
        const script =
            '<pace v="slow">慢字</pace><pause ms="300"/><pace v="instant">瞬出完结</pace>';
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(20),
                child: TextStudioStageProseView(
                  rawText: script,
                  baseStyle: TextStyle(fontSize: 15.5, color: Colors.white),
                  isStreaming: true,
                  revealSpeed: TextRevealSpeed.normal,
                  enableStageFx: true,
                ),
              ),
            ),
          ),
        );

        // Initially 0 chars revealed
        expect(find.textContaining('瞬出完结'), findsNothing);

        // After 110ms, first slow char revealed, still not the instant burst
        await tester.pump(const Duration(milliseconds: 110));
        expect(find.textContaining('瞬出完结'), findsNothing);

        // Clicking anywhere on the streaming block skips instantaneously to full text
        await tester.tap(find.byType(TextStudioStageProseView));
        await tester.pump();
        expect(find.textContaining('瞬出完结'), findsOneWidget);
      },
    );

    testWidgets(
      'enableStageFx=false strips stage markup into calm plain prose',
      (tester) async {
        const script = '''
<say name="特莉波卡" tone="#DC2626" fx="glow" sub="终末审判" tintSpeech="true">
<pace v="slow">死与恶衔接黑暗之环。</pace>
</say>
''';
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: const Scaffold(
              body: TextStudioStageProseView(
                rawText: script,
                baseStyle: TextStyle(fontSize: 15.5, color: Colors.white),
                enableStageFx: false,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(TextStageCharacterSayBlock), findsNothing);
        expect(find.textContaining('特莉波卡：'), findsOneWidget);
        expect(find.textContaining('死与恶衔接黑暗之环。'), findsOneWidget);
      },
    );

    testWidgets(
      'silently peels hallucinated paired lowercase XML tags (e.g. <tone>) while preserving 4 whitelist tags, uppercase codes, Chinese brackets, and math',
      (tester) async {
        const rawOnlyHallucinated =
            '指示灯亮了。\n\n<tone>02:23。你在一层门厅，雾已越过七层窗台。</tone>\n\n信号 <ERR_13F> 与 <未识别> 满足 a < b > c。';
        final stripped = TextNarrativeStageParser.stripNarrativeStageMarkup(
          rawOnlyHallucinated,
        );
        expect(stripped, isNot(contains('<tone>')));
        expect(stripped, isNot(contains('</tone>')));
        expect(stripped, contains('02:23。你在一层门厅，雾已越过七层窗台。'));
        expect(stripped, contains('<ERR_13F>'));
        expect(stripped, contains('<未识别>'));
        expect(stripped, contains('a < b > c'));

        // Fast path (no whitelist tags at all) still renders peeled prose cleanly
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: const Scaffold(
              body: TextStudioStageProseView(
                rawText: rawOnlyHallucinated,
                baseStyle: TextStyle(fontSize: 15, color: Colors.white),
                enableStageFx: true,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.textContaining('<tone>'), findsNothing);
        expect(find.textContaining('02:23。你在一层门厅，雾已越过七层窗台。'), findsOneWidget);
        expect(find.textContaining('<ERR_13F>'), findsOneWidget);

        // Mixed with whitelist <say> and nested hallucinated shells
        const mixed =
            '<say name="阿柊" tone="#C39A5C">别按那个键。</say>\n\n<aside><note id="1">02:24。门缝收窄。</note></aside>';
        final doc = TextNarrativeStageParser.parse(mixed);
        expect(doc.blocks.length, 2);
        expect(doc.blocks.first, isA<TextStageSayBlock>());
        final proseBlock = doc.blocks.last as TextStageProseBlock;
        expect(proseBlock.rawText, '02:24。门缝收窄。');
      },
    );

    testWidgets(
      'Scheme A1 closing hairline renders ONLY when <say> is followed by narration prose, skipping consecutive <say> and trailing <say>',
      (tester) async {
        const openScript =
            '<say name="阿柊" tone="#C39A5C" fx="flicker" sub="主频道">第三，那块黄铜门牌要是电镀过的';
        const pingPongScript = '''
<say name="陈砚" tone="#9FB3C6">发烫了。关掉。</say>

然后她才看你。

<say name="陈砚" tone="#9FB3C6">报过名字没有。</say>

<say name="阿柊" tone="#C39A5C" sub="主频道 · 抢话">门卡住了对吧？</say>

<say name="陈砚" tone="#9FB3C6">先看地上。</say>''';

        // 1. Parser marks unclosed streaming <say> as isClosed=false, closed as true
        final openDoc = TextNarrativeStageParser.parse(
          openScript,
          streaming: true,
        );
        expect(openDoc.blocks.single, isA<TextStageSayBlock>());
        expect((openDoc.blocks.single as TextStageSayBlock).isClosed, isFalse);

        // 2. Unclosed streaming <say> with no following prose renders no closing line
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: const Scaffold(
              body: SizedBox(
                width: 680,
                child: TextStudioStageProseView(
                  rawText: openScript,
                  baseStyle: TextStyle(fontSize: 15, color: Colors.white),
                  isStreaming: true,
                  revealSpeed: TextRevealSpeed.instant,
                  enableStageFx: true,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(const Key('text-studio-say-closing-line-阿柊')),
          findsNothing,
        );

        // 3. Mixed ping-pong + narration: ONLY the first 陈砚 (followed by prose) gets a closing line;
        // consecutive 陈砚 -> 阿柊 -> 陈砚 and trailing 陈砚 get NONE.
        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.dark,
            home: const Scaffold(
              body: SizedBox(
                width: 680,
                child: TextStudioStageProseView(
                  rawText: pingPongScript,
                  baseStyle: TextStyle(fontSize: 15, color: Colors.white),
                  isStreaming: false,
                  revealSpeed: TextRevealSpeed.instant,
                  enableStageFx: true,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        // Exactly 1 closing line for 陈砚 (the first block before "然后她才看你。"), 0 for 阿柊
        final chenClosing = find.byKey(
          const Key('text-studio-say-closing-line-陈砚'),
        );
        expect(chenClosing, findsOneWidget);
        expect(
          find.byKey(const Key('text-studio-say-closing-line-阿柊')),
          findsNothing,
        );
        expect(tester.widget<AnimatedOpacity>(chenClosing).opacity, 1.0);

        final hostRect = tester.getRect(find.byType(TextStudioStageProseView));
        final lineRect = tester.getRect(
          find.descendant(of: chenClosing, matching: find.byType(CustomPaint)),
        );
        expect(lineRect.width, closeTo(180.0, 0.5));
        expect(lineRect.left, closeTo(hostRect.left, 0.5));
      },
    );

    testWidgets(
      'streaming paragraph reveal keeps height strictly monotonic across single and multiple newlines (no bounce)',
      (tester) async {
        Future<double> measureHeight(String rawText) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: GeistTheme.dark,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 620,
                    child: TextStudioStageProseView(
                      key: const ValueKey('monotonic-probe'),
                      rawText: rawText,
                      baseStyle: const TextStyle(
                        fontSize: 15,
                        height: 1.88,
                        color: Colors.white,
                      ),
                      isStreaming: true,
                      revealSpeed: TextRevealSpeed.instant,
                      enableStageFx: true,
                      trailingCaret: const SizedBox(width: 2, height: 15),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          return tester.getSize(find.byKey(const ValueKey('monotonic-probe'))).height;
        }

        final h1 = await measureHeight('江雾贴着水面浮过来。');
        final h2 = await measureHeight('江雾贴着水面浮过来。\n');
        final h3 = await measureHeight('江雾贴着水面浮过来。\n\n');
        final h4 = await measureHeight('江雾贴着水面浮过来。\n\n\n');
        final h5 = await measureHeight('江雾贴着水面浮过来。\n\n你睁开眼。');
        final h6 = await measureHeight('江雾贴着水面浮过来。\n\n\n\n你睁开眼。');

        // Dangling trailing newlines must NOT bounce height up and then shrink back down
        expect(h2, closeTo(h1, 0.5));
        expect(h3, closeTo(h1, 0.5));
        expect(h4, closeTo(h1, 0.5));
        // Real next paragraph expands cleanly once, and excess blank lines collapse to identical height
        expect(h5, greaterThan(h1 + 10));
        expect(h6, closeTo(h5, 0.5));
      },
    );

    testWidgets(
      'renders multi-character <say> aura blocks, symmetric player say header, Aa speed/fx controls, and captures Dark & Light QC PNGs',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final now = DateTime(2026, 12, 10, 10, 30);
        final persona = TextPersona(
          id: 'p_linye',
          name: '林夜',
          description: '外勤调查员',
          createdAt: now,
          updatedAt: now,
        );
        final story = TextStory(
          id: 'story_stage_qc',
          mode: TextStoryMode.adventure,
          title: '黑曜石神谕 · 终末之环',
          subtitle: '“凡凝视烟镜者，终将听见黑日敲响自己的名讳。”',
          engine: TextStoryEngine.thirdParty,
          modelId: 'deepseek-v4.1',
          providerId: 'prov_opencode',
          personaId: persona.id,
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
              id: 'st_open',
              source: TextBlockSource.prompt,
              branches: const [
                '''黑曜石大厅的穹顶裂开一道赤红缝隙，灰烬如逆流的雪缓缓浮向高空。

<say name="特莉波卡" tone="#DC2626" fx="glow" sub="终末审判" tintSpeech="true">
死与恶衔接黑暗之环。
生与善敲响末日之钟。
<tx color="#EF4444" size="lg" font="serif" fx="glow">**我手持镰刀收割万物——而你的名字，正在今夜的簿册之首。**</tx>
</say>

<say name="阿柊" tone="#60A5FA" fx="mist" sub="耳机频道 · 杂音" icon="radio">
新人，听得到吗？传感器多报了一层，<tx font="mono" color="#38BDF8">[ERR_13F]</tx> 千万别一个人上去！
</say>''',
              ],
              createdAt: now,
            ),
            TextStoryBlock(
              id: 'st_player_say',
              source: TextBlockSource.sayAction,
              branches: const ['“阿柊？频道里刚才是谁在说话——镜子里的门牌号为什么是十三？”'],
              createdAt: now,
            ),
            TextStoryBlock(
              id: 'st_proactive',
              source: TextBlockSource.ai,
              proactive: const TextProactiveBlockMeta(
                kind: TextProactiveEventKind.event,
                tag: '突发异象 · 门后敲击',
                icon: 'skull',
                tone: 'danger',
              ),
              branches: const [
                '''电梯轿厢的灯光猛地暗下去半秒，紧接着传来缓慢的第十三下敲门声。

<say name="未登记住户" tone="#DC2626" fx="glow" sub="来自 13F · 极近距离" icon="eye" tintSpeech="true">
你已经听见了。
<tx color="#DC2626" size="xl" font="serif" fx="tremor">**不 要 回 头 。**</tx>
</say>

<tx color="muted" size="sm" fx="whisper">（镜面上的雾气正一寸寸化开，倒影里的你，嘴角比现实慢了半拍。）</tx>''',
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
        TextReadingPrefs? updatedPrefs;

        for (final dark in [true, false]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('stage-qc-app-$dark'),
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
                    actions: _noopActions(
                      onUpdateReadingPrefs: (p) => updatedPrefs = p,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));

          expect(find.byKey(const Key('text-studio-say-block-特莉波卡')), findsOneWidget);
          expect(find.byKey(const Key('text-studio-say-block-阿柊')), findsOneWidget);
          expect(find.byKey(const Key('text-studio-say-block-未登记住户')), findsOneWidget);
          expect(find.byKey(const Key('text-studio-player-say-header')), findsOneWidget);

          if (qcDir != null) {
            await tester.runAsync(() async {
              await qcDir.create(recursive: true);
              final boundary = boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final data = await img.toByteData(format: ui.ImageByteFormat.png);
              final out = File(
                '${qcDir.path}/stage-batch-ab-${dark ? 'dark' : 'light'}.png',
              );
              await out.writeAsBytes(data!.buffer.asUint8List());
            });
          }
        }

        // Verify Aa popover exposes textRevealSpeed & enableStageFx toggles
        await tester.tap(find.text('Aa'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byKey(const Key('text-studio-reveal-speed-seg')), findsOneWidget);
        expect(find.byKey(const Key('text-studio-stage-fx-switch')), findsOneWidget);
        await tester.tap(find.text('快'));
        await tester.pump();
        expect(updatedPrefs?.textRevealSpeed, TextRevealSpeed.fast);
      },
    );
  });
}
