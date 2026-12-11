import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_icons.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_view.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';

WritingStudioViewData _sampleData({
  WritingProjectEntry? activeProject,
  WritingWorkspaceSnapshot? snapshot,
  WritingStageMode stageMode = WritingStageMode.writer,
  String? activeDocPath,
  List<String> activeDocLines = const [],
  bool activeDocEditedDirty = false,
  WritingPendingDiff? pendingDiff,
  List<WritingChatTurn> writerTurns = const [],
  int writerContextWindow = 1000000,
  String? docFontFamily,
  List<String> availableSystemFonts = const ['SimSun', 'KaiTi', 'Microsoft YaHei'],
}) {
  final project = activeProject;
  return WritingStudioViewData(
    loaded: true,
    loading: false,
    projects: project == null ? const [] : [project],
    activeProject: project,
    snapshot: snapshot,
    stageMode: stageMode,
    activeDocPath: activeDocPath,
    activeDocLines: activeDocLines,
    activeDocEditedDirty: activeDocEditedDirty,
    highlightStartLine: null,
    highlightEndLine: null,
    jumpBannerReason: null,
    pendingDiff: pendingDiff,
    canUndoWrite: false,
    writerTurns: writerTurns,
    writerRunning: false,
    writerContextTokens: 28400,
    writerContextWindow: writerContextWindow,
    archivistBusy: false,
    archivistDockOpen: true,
    availableModels: const [
      WritingModelChoice(
        providerId: 'anth',
        providerName: 'Anthropic',
        modelId: 'claude-opus-4-6',
        label: 'Claude Opus 4.6',
      ),
      WritingModelChoice(
        providerId: 'goog',
        providerName: 'Google',
        modelId: 'gemini-2.5-flash',
        label: 'Gemini 2.5 Flash',
        isFast: true,
      ),
    ],
    resolvedWriterProviderId: 'anth',
    resolvedWriterModelId: 'claude-opus-4-6',
    resolvedWriterEffort: 'high',
    resolvedArchivistProviderId: 'goog',
    resolvedArchivistModelId: 'gemini-2.5-flash',
    resolvedArchivistEffort: 'low',
    docFontFamily: docFontFamily,
    availableSystemFonts: availableSystemFonts,
  );
}

WritingStudioActions _noopActions({
  VoidCallback? onMountFolder,
  VoidCallback? onCreateProject,
  void Function(String, String)? onSetWriterModel,
  void Function(String, String)? onSetArchivistModel,
  ValueChanged<bool>? onSetArchivistEnabled,
  ValueChanged<String>? onSendWriterMessage,
  ValueChanged<List<String>>? onSaveInlineLines,
  VoidCallback? onApprovePendingDiff,
  ValueChanged<WritingLocationRef>? onJumpToLocation,
  ValueChanged<String?>? onSetDocFontFamily,
  ValueChanged<WritingEngineMode>? onSetEngineMode,
}) => WritingStudioActions(
  onMountFolder: onMountFolder ?? () {},
  onCreateProject: onCreateProject ?? () {},
  onSelectProject: (_) {},
  onUnlinkProject: (_) {},
  onSelectWorld: (_) {},
  onCreateWorld: () {},
  onCreateChapter: () {},
  onSetStageMode: (_) {},
  onOpenDocument: (_) {},
  onJumpToLocation: onJumpToLocation ?? (_) {},
  onClearJumpHighlight: () {},
  onSaveInlineLines: onSaveInlineLines ?? (_) {},
  onNotifyArchivistRecheck: () {},
  onApprovePendingDiff: onApprovePendingDiff ?? () {},
  onRejectPendingDiff: () {},
  onUndoLastWrite: () {},
  onSendWriterMessage: onSendWriterMessage ?? (_) {},
  onStopWriter: () {},
  onStartNewWriterSession: () {},
  onSetWriterModel: onSetWriterModel ?? (_, _) {},
  onSetWriterEffort: (_) {},
  onSetArchivistEnabled: onSetArchivistEnabled ?? (_) {},
  onSetArchivistModel: onSetArchivistModel ?? (_, _) {},
  onSetArchivistEffort: (_) {},
  onSetWritePermission: (_) {},
  onToggleArchivistDock: () {},
  onOpenArchivistDock: () {},
  onRunExport: () {},
  onRunQuickAudit: () {},
  onOpenWorkspaceFolder: () {},
  onOpenModelSettings: () {},
  onRefreshWorkspace: () {},
  onSetDocFontFamily: onSetDocFontFamily,
  onSetEngineMode: onSetEngineMode,
);

Widget _host(Widget child) => MaterialApp(
  theme: GeistTheme.dark,
  home: MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: Scaffold(body: child),
  ),
);

void main() {
  final sampleProject = WritingProjectEntry(
    id: 'p1',
    name: '星轨手记',
    rootPath: 'E:/demo/novel',
    kind: WritingProjectKind.series,
    activeWorld: '奈落',
    archivistEnabled: true,
    writePermission: WritingWritePermission.standard,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 2),
  );

  final sampleSnapshot = WritingWorkspaceSnapshot(
    project: sampleProject,
    activeWorld: '奈落',
    worlds: const ['奈落', '泊舟'],
    personaPath: 'mio.md',
    notePath: 'note.md',
    noteCharCount: 1200,
    outlinePath: '大纲/奈落.md',
    indexPath: '资料/奈落.md',
    indexCoverageLabel: '01–01',
    totalWords: 3200,
    chapters: const [
      WritingChapterInfo(
        number: 1,
        fileName: '01_坠落.md',
        displayTitle: '坠落',
        relativePath: '正文/奈落/01_坠落.md',
        wordCount: 3200,
        indexed: true,
      ),
    ],
    parts: const [
      WritingChapterPart(
        id: 'part_1',
        title: '第一部',
        chapters: [
          WritingChapterInfo(
            number: 1,
            fileName: '01_坠落.md',
            displayTitle: '坠落',
            relativePath: '正文/奈落/01_坠落.md',
            wordCount: 3200,
            indexed: true,
          ),
        ],
      ),
    ],
  );

  testWidgets('空状态展示挂载本地写作文件夹与新建写作项目按钮', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var mountedClicked = false;
    var createClicked = false;
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(),
          actions: _noopActions(
            onMountFolder: () => mountedClicked = true,
            onCreateProject: () => createClicked = true,
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('writing-empty-onboarding')), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-mount-folder-btn')));
    await tester.tap(find.byKey(const Key('writing-create-project-btn')));
    expect(mountedClicked, isTrue);
    expect(createClicked, isTrue);
  });

  testWidgets('方案 C 模型编排器支持关闭独立资料员，且界面绝无思维链保留开关与快捷胶囊条', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    bool? toggledArchivist;
    String? sentMessage;
    String? pickedWriterModel;
    WritingEngineMode? switchedEngine;
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
          ),
          actions: _noopActions(
            onSetWriterModel: (_, mid) => pickedWriterModel = mid,
            onSetArchivistEnabled: (v) => toggledArchivist = v,
            onSendWriterMessage: (m) => sentMessage = m,
            onSetEngineMode: (m) => switchedEngine = m,
          ),
        ),
      ),
    );

    // 确认无旧快捷胶囊文案、无保留思维链切换开关、无冗余「校验」底栏按钮、定制图标已挂载、1M 窗口格式正确
    expect(find.text('切片备稿开新章'), findsNothing);
    expect(find.text('保留思维链'), findsNothing);
    expect(find.text('校验'), findsNothing);
    expect(find.text('导出成书'), findsOneWidget);
    expect(find.text('打开目录'), findsOneWidget);
    expect(find.byType(WritingWriterIcon), findsAtLeastNWidgets(1));
    expect(find.byType(WritingArchivistIcon), findsAtLeastNWidgets(1));
    expect(find.text('28.4k / 1M'), findsOneWidget);

    // #9 左上角 [ Pi 写作 | NAI 续写 ] 切换胶囊可切到 NAI 续写
    await tester.tap(find.byKey(const Key('writing-engine-opt-nai')));
    await tester.pump();
    expect(switchedEngine, WritingEngineMode.nai);

    // 打开方案 C 极简书签叠层编排器
    await tester.tap(find.byKey(const Key('writing-orchestrator-trigger')));
    await tester.pump();
    expect(find.byKey(const Key('writing-orchestrator-popover')), findsOneWidget);
    expect(find.textContaining('始终保留历史思维链'), findsOneWidget);

    // #2 点击模型名称旁的下拉箭头，能正常展开模型清单并切换模型（无 IntrinsicHeight 崩溃）
    await tester.tap(
      find.byKey(const Key('writing-orchestrator-writer-model-trigger')),
    );
    await tester.pump();
    expect(
      find.byKey(const Key('writing-orchestrator-writer-picker')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('writing-orchestrator-writer-picker')),
        matching: find.text('Gemini 2.5 Flash'),
      ),
    );
    await tester.pump();
    expect(pickedWriterModel, 'gemini-2.5-flash');

    // 关闭独立资料员开关 -> 单主笔直管
    await tester.tap(
      find.byKey(const Key('writing-orchestrator-archivist-switch')),
    );
    await tester.pump();
    expect(toggledArchivist, isFalse);

    // 关闭弹层并测试中央主笔发送（且验证主笔输入框显式 filled: false 不漏全局灰框）
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    final composerField = tester.widget<TextField>(
      find.byKey(const Key('writing-composer-input')),
    );
    expect(composerField.decoration?.filled, isFalse);
    await tester.enterText(
      find.byKey(const Key('writing-composer-input')),
      '继续写第二章的开场',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('writing-send-btn')));
    await tester.pump();
    expect(sentMessage, '继续写第二章的开场');
  });

  testWidgets('稿纸正文 #2 原地无框行编辑具备清晰切换标识并展示通知资料员重核胶囊', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    List<String>? savedLines;
    String? pickedFont;
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            stageMode: WritingStageMode.document,
            activeDocPath: '正文/奈落/01_坠落.md',
            activeDocLines: const ['# 第一章 坠落', '', '雨水顺着铁梯往下滴。'],
            activeDocEditedDirty: true,
          ),
          actions: _noopActions(
            onSaveInlineLines: (l) => savedLines = l,
            onSetDocFontFamily: (f) => pickedFont = f,
          ),
        ),
      ),
    );

    // #5 默认预览态隐藏行号并完整渲染 Markdown（不露出裸 `# `，且未创建任何行 TextField）
    expect(find.text('第一章 坠落'), findsOneWidget);
    expect(find.text('# 第一章 坠落'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('手改'), findsOneWidget);
    expect(find.byKey(const Key('writing-recheck-pill')), findsOneWidget);

    // #6 点击顶栏「字体」选择器并选中系统已安装字体
    await tester.tap(find.byKey(const Key('writing-font-picker-btn')));
    await tester.pump();
    expect(find.byKey(const Key('writing-font-picker-popover')), findsOneWidget);
    await tester.tap(find.text('SimSun'));
    await tester.pump();
    expect(pickedFont, 'SimSun');

    // 点击「手改」后明确切至「编辑中 · 完成编辑」且出现逐行无框编辑器
    await tester.tap(find.byKey(const Key('writing-doc-edit-toggle')));
    await tester.pump();
    expect(find.text('编辑中 · 完成编辑'), findsOneWidget);
    expect(find.textContaining('原地行编辑'), findsOneWidget);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    expect(tester.widget<TextField>(fields.first).decoration?.filled, isFalse);
    expect(
      tester.widget<TextField>(fields.first).decoration?.hoverColor,
      Colors.transparent,
    );
    // 多行粘贴应即时拆分为独立行号，绝不漂移
    await tester.enterText(fields.at(2), '雨水顺着铁梯无声滑落。\n远处的雾灯亮了一下。');
    await tester.pump();
    expect(find.byType(TextField), findsNWidgets(4));

    await tester.tap(find.byKey(const Key('writing-doc-edit-toggle')));
    await tester.pump();

    expect(savedLines, isNotNull);
    expect(savedLines!.length, 4);
    expect(savedLines![2], '雨水顺着铁梯无声滑落。');
    expect(savedLines![3], '远处的雾灯亮了一下。');
  });

  testWidgets('Windows 无边框窗口顶栏预留控制钮宽度且支持拖拽，索引 en-dash 范围可一键跳行', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    WritingLocationRef? jumped;
    await tester.pumpWidget(
      _host(
        WindowChromeScope(
          enabled: true,
          child: WritingStudioView(
            data: _sampleData(
              activeProject: sampleProject,
              snapshot: sampleSnapshot,
              stageMode: WritingStageMode.document,
              activeDocPath: '资料/奈落.md',
              activeDocLines: const [
                '# 奈落·资料索引',
                '- 岩棚下方是浓雾（01:21–31）。',
              ],
            ),
            actions: WritingStudioActions(
              onMountFolder: () {},
              onCreateProject: () {},
              onSelectProject: (_) {},
              onUnlinkProject: (_) {},
              onSelectWorld: (_) {},
              onCreateWorld: () {},
              onCreateChapter: () {},
              onSetStageMode: (_) {},
              onOpenDocument: (_) {},
              onJumpToLocation: (loc) => jumped = loc,
              onClearJumpHighlight: () {},
              onSaveInlineLines: (_) {},
              onNotifyArchivistRecheck: () {},
              onApprovePendingDiff: () {},
              onRejectPendingDiff: () {},
              onUndoLastWrite: () {},
              onSendWriterMessage: (_) {},
              onStopWriter: () {},
              onStartNewWriterSession: () {},
              onSetWriterModel: (_, _) {},
              onSetWriterEffort: (_) {},
              onSetArchivistEnabled: (_) {},
              onSetArchivistModel: (_, _) {},
              onSetArchivistEffort: (_) {},
              onSetWritePermission: (_) {},
              onToggleArchivistDock: () {},
              onOpenArchivistDock: () {},
              onRunExport: () {},
              onRunQuickAudit: () {},
              onOpenWorkspaceFolder: () {},
              onOpenModelSettings: () {},
              onRefreshWorkspace: () {},
            ),
          ),
        ),
      ),
    );

    // 顶栏右侧资料员按钮不得落入右上 138px 窗口控制钮区域
    final toggleRect = tester.getRect(
      find.byKey(const Key('writing-archivist-dock-toggle')),
    );
    expect(toggleRect.right, lessThanOrEqualTo(1360 - WindowChromeScope.controlsWidth));
    expect(find.byKey(const Key('window-header-background-drag')), findsAtLeastNWidgets(1));

    // #8 资料索引彻底去除厚重行下胶囊，保留紧贴括号的行内橙色可点 `↗` 跳行链接
    expect(find.textContaining('跳行 正文/奈落/01_坠落.md'), findsNothing);
    final richFinder = find.byWidgetPredicate(
      (w) => w is SelectableText && (w.textSpan?.toPlainText().contains('↗') ?? false),
    );
    expect(richFinder, findsOneWidget);
    final selectable = tester.widget<SelectableText>(richFinder);
    GestureRecognizer? linkRecognizer;
    selectable.textSpan?.visitChildren((span) {
      if (span is TextSpan && span.text == '↗' && span.recognizer != null) {
        linkRecognizer = span.recognizer;
        return false;
      }
      return true;
    });
    expect(linkRecognizer, isA<TapGestureRecognizer>());
    (linkRecognizer! as TapGestureRecognizer).onTap?.call();
    expect(jumped?.startLine, 21);
    expect(jumped?.endLine, 31);
  });

  testWidgets('修订 Diff 舞台展示红绿对照与确认写入按钮', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var approved = false;
    final diff = WritingPendingDiff(
      id: 'd1',
      relativePath: '正文/奈落/01_坠落.md',
      reason: '修正门牌号细节',
      oldContent: '旧句\n',
      newContent: '新句\n',
      diffLines: const [
        WritingDiffLine(
          lineNumber: 1,
          kind: WritingDiffLineKind.removed,
          text: '旧句',
        ),
        WritingDiffLine(
          lineNumber: 1,
          kind: WritingDiffLineKind.added,
          text: '新句',
        ),
      ],
      createdAt: DateTime(2026, 1, 2),
    );
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            stageMode: WritingStageMode.diff,
            pendingDiff: diff,
          ),
          actions: _noopActions(onApprovePendingDiff: () => approved = true),
        ),
      ),
    );

    expect(find.byKey(const Key('writing-diff-banner')), findsOneWidget);
    expect(find.text('确认写入并重核行号'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-diff-approve-btn')));
    expect(approved, isTrue);
  });

  testWidgets('主笔上下文向上浮窗、欢迎卡标题及引擎方正切换条回归检查', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            stageMode: WritingStageMode.writer,
          ),
          actions: _noopActions(onSetEngineMode: (_) {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // #4 欢迎卡主标题避免与「全自动直写」撞词
    expect(find.text('专注叙事与落笔'), findsOneWidget);
    expect(find.text('主笔直写，专注叙事'), findsNothing);

    // #5 左上角 Pi/NAI 切换条采用方正 8px 圆角
    final pill = tester.widget<Container>(
      find.byKey(const Key('writing-engine-switch-pill')),
    );
    final pillDeco = pill.decoration! as BoxDecoration;
    expect(pillDeco.borderRadius, BorderRadius.circular(8));

    // #1 点击上下文触发条后在触发条正上方弹出精简浮窗
    final triggerFinder = find.byKey(const Key('writing-context-trigger'));
    expect(triggerFinder, findsOneWidget);
    final triggerRect = tester.getRect(triggerFinder);

    await tester.tap(triggerFinder);
    await tester.pumpAndSettle();

    final popoverFinder = find.byKey(const Key('writing-context-popover'));
    expect(popoverFinder, findsOneWidget);
    final popoverRect = tester.getRect(popoverFinder);
    expect(popoverRect.bottom, lessThanOrEqualTo(triggerRect.top));

    for (final label in const ['上下文', '系统', '备稿资料', '思维链', '对话', '剩余']) {
      expect(
        find.descendant(of: popoverFinder, matching: find.text(label)),
        findsOneWidget,
      );
    }

    // 点外部遮罩收起浮窗
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(popoverFinder, findsNothing);
  });
}
