import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/text_studio/adventure_process_strip.dart';
import 'package:nai_launcher/presentation/ui/text_studio/adventure_trace_icons.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_stage_ui.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';

Widget _wrap(Widget child, {bool dark = true, bool disableAnimations = false}) {
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(800, 600),
      disableAnimations: disableAnimations,
    ),
    child: MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: dark ? GeistTheme.dark : GeistTheme.light,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: SizedBox(width: 680, child: child),
        ),
      ),
    ),
  );
}

void main() {
  test('classifyAdventureToolKind maps tools and read-only bash commands cleanly', () {
    expect(
      classifyAdventureToolKind(
        const TextStoryToolStep(id: '1', name: 'board_agent'),
      ),
      AdventureTraceKind.board,
    );
    expect(
      classifyAdventureToolKind(
        const TextStoryToolStep(id: '2', name: 'lorebook_manage'),
      ),
      AdventureTraceKind.lore,
    );
    expect(
      classifyAdventureToolKind(
        const TextStoryToolStep(id: '3', name: 'story_stage'),
      ),
      AdventureTraceKind.stage,
    );
    expect(
      classifyAdventureToolKind(
        const TextStoryToolStep(id: '4', name: 'schedule_event'),
      ),
      AdventureTraceKind.schedule,
    );
    expect(
      classifyAdventureToolKind(
        const TextStoryToolStep(
          id: '5',
          name: 'bash',
          summary: 'find . -maxdepth 3 -type f',
        ),
      ),
      AdventureTraceKind.search,
    );
    expect(
      classifyAdventureToolKind(
        const TextStoryToolStep(
          id: '6',
          name: 'bash',
          summary: 'python scripts/calc.py',
        ),
      ),
      AdventureTraceKind.tool,
    );
    expect(
      classifyAdventureToolKind(
        const TextStoryToolStep(id: '7', name: 'read', summary: 'notes.md'),
      ),
      AdventureTraceKind.search,
    );
  });

  testWidgets(
    'AdventureProcessStrip updates live verb/icon dynamically, collapses quietly on completion, and expands drawer on click',
    (tester) async {
      const searchRunning = TextStoryToolStep(
        id: 'tc_1',
        name: 'bash',
        summary: 'find . -maxdepth 2',
        status: 'running',
      );
      const boardRunning = TextStoryToolStep(
        id: 'tc_2',
        name: 'board_agent',
        summary: '更新落雁渡面板',
        inputDetail: '创建渡口状态卡',
        status: 'running',
      );
      const boardDone = TextStoryToolStep(
        id: 'tc_2',
        name: 'board_agent',
        summary: '更新落雁渡面板',
        inputDetail: '创建渡口状态卡',
        resultSummary: '已创建 1 张状态卡',
        status: 'done',
      );
      const failedStep = TextStoryToolStep(
        id: 'tc_3',
        name: 'bash',
        summary: 'cat missing.json',
        resultSummary: 'No such file',
        status: 'failed',
      );

      // 1. Live searching state
      await tester.pumpWidget(
        _wrap(
          const AdventureProcessStrip(
            blockId: 'b1',
            thinkingText: '先检索目录结构',
            thinkingCompleted: false,
            toolSteps: [searchRunning],
            isStreaming: true,
            hasProseStarted: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey('adventure-trace-icon-search')),
        findsOneWidget,
      );
      expect(find.text('正在检索'), findsOneWidget);
      expect(find.byKey(const Key('text-studio-tool-steps-b1')), findsNothing);

      // 2. Switches dynamically to board_agent icon & verb
      await tester.pumpWidget(
        _wrap(
          const AdventureProcessStrip(
            blockId: 'b1',
            thinkingText: '准备面板',
            thinkingCompleted: false,
            toolSteps: [
              TextStoryToolStep(
                id: 'tc_1',
                name: 'bash',
                summary: 'find .',
                status: 'done',
              ),
              boardRunning,
            ],
            isStreaming: true,
            hasProseStarted: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey('adventure-trace-icon-board')),
        findsOneWidget,
      );
      expect(find.text('正在布置面板'), findsOneWidget);
      expect(find.text('2 步'), findsOneWidget);

      // 3. Generation completes -> settles quietly to single collapsed line
      await tester.pumpWidget(
        _wrap(
          const AdventureProcessStrip(
            blockId: 'b1',
            thinkingText: '完整推理备忘',
            thinkingCompleted: true,
            toolSteps: [boardDone, failedStep],
            isStreaming: false,
            hasProseStarted: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('adventure-trace-icon-done')),
        findsOneWidget,
      );
      expect(find.text('幕后准备'), findsOneWidget);
      expect(find.textContaining('2 步'), findsOneWidget);
      expect(find.byKey(const Key('text-studio-tool-steps-b1')), findsNothing);

      // 4. Tap collapsed line -> opens drawer with thinking & tool rows
      await tester.tap(find.byKey(const Key('text-studio-thinking-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('完整推理备忘'), findsOneWidget);
      expect(find.byKey(const Key('text-studio-tool-steps-b1')), findsOneWidget);

      // 5. Tap a tool row -> opens detail card
      await tester.tap(find.byKey(const Key('text-studio-tool-pill-tc_2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('text-studio-tool-detail-tc_2')), findsOneWidget);
      expect(find.textContaining('已创建 1 张状态卡'), findsOneWidget);
    },
  );

  testWidgets('all 9 AdventureTraceIcon kinds render cleanly in dark, light, and reduced-motion modes', (tester) async {
    for (final dark in [true, false]) {
      for (final reduced in [false, true]) {
        await tester.pumpWidget(
          _wrap(
            Wrap(
              spacing: 12,
              children: [
                for (final kind in AdventureTraceKind.values)
                  AdventureTraceIcon(kind: kind, size: 20),
              ],
            ),
            dark: dark,
            disableAnimations: reduced,
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(AdventureTraceIcon), findsNWidgets(9));
      }
    }
  });

  testWidgets('captures real-font dark and light QC renders of Scheme A trace and left closing hairline', (tester) async {
    await loadStudioCaptureFonts();
    tester.view.physicalSize = const Size(900, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const sampleSteps = [
      TextStoryToolStep(
        id: 's1',
        name: 'bash',
        summary: 'find . -maxdepth 3 · 查阅故事目录',
        status: 'done',
      ),
      TextStoryToolStep(
        id: 's2',
        name: 'board_agent',
        summary: '创建「落雁渡」渡口状况面板',
        inputDetail: '为渡口开场创建状态卡',
        resultSummary: '已创建 **落雁渡** 状态卡。',
        status: 'done',
      ),
      TextStoryToolStep(
        id: 's3',
        name: 'story_stage',
        summary: 'bg=mist · amb(2)',
        status: 'done',
      ),
      TextStoryToolStep(
        id: 's4',
        name: 'bash',
        summary: 'cat missing.json',
        resultSummary: 'No such file',
        status: 'failed',
      ),
    ];

    for (final dark in [true, false]) {
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: dark ? GeistTheme.dark : GeistTheme.light,
          home: RepaintBoundary(
            key: boundaryKey,
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 18,
                  children: [
                    // 1. Live single-line board state
                    const AdventureProcessStrip(
                      blockId: 'qc_live',
                      thinkingText: '正在筹备面板',
                      thinkingCompleted: false,
                      toolSteps: [
                        TextStoryToolStep(
                          id: 'live1',
                          name: 'board_agent',
                          summary: '创建「落雁渡」渡口状况面板',
                          status: 'running',
                        ),
                      ],
                      isStreaming: true,
                      hasProseStarted: false,
                    ),
                    // 2. Quiet collapsed completed line
                    const AdventureProcessStrip(
                      blockId: 'qc_done',
                      thinkingText: '规划渡口雾气气氛并更新世界书与面板。',
                      thinkingCompleted: true,
                      toolSteps: sampleSteps,
                      isStreaming: false,
                      hasProseStarted: true,
                    ),
                    // 3. Expanded drawer + dialogue with left-aligned shorter closing hairline
                    const AdventureProcessStrip(
                      key: Key('qc-expand-strip'),
                      blockId: 'qc_expanded',
                      thinkingText: '确立中式志怪渡口基调 → 查阅目录 → 布置面板与夜雾江岸舞台。',
                      thinkingCompleted: true,
                      toolSteps: sampleSteps,
                      isStreaming: false,
                      hasProseStarted: true,
                    ),
                    TextStudioStageProseView(
                      rawText:
                          '<say name="老鸦" sub="守渡棚的人" tone="steel">“醒了。票攥那么紧做什么，攥皱了，明儿可就上不去了。”</say>\n\n缆绳在臂弯里绕了三圈，他才慢慢回头。雾还在往这边走。',
                      baseStyle: TextStyle(
                        fontSize: 15,
                        height: 1.88,
                        color: dark ? const Color(0xFFD6D6D6) : const Color(0xFF2B2B2B),
                      ),
                      isStreaming: false,
                      revealSpeed: TextRevealSpeed.instant,
                      enableStageFx: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 260));
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('qc-expand-strip')),
          matching: find.byKey(const Key('text-studio-thinking-toggle')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 260));
      await captureUiuxRegion(
        tester,
        find.byKey(boundaryKey),
        dark ? 'adventure-trace-dark' : 'adventure-trace-light',
        const Rect.fromLTWH(0, 0, 900, 760),
      );
    }
  });
}
