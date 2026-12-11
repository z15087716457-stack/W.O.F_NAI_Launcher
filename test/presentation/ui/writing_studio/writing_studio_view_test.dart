import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_contract.dart';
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
    writerContextWindow: 200000,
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
  );
}

WritingStudioActions _noopActions({
  VoidCallback? onMountFolder,
  VoidCallback? onCreateProject,
  ValueChanged<bool>? onSetArchivistEnabled,
  ValueChanged<String>? onSendWriterMessage,
  ValueChanged<List<String>>? onSaveInlineLines,
  VoidCallback? onApprovePendingDiff,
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
  onJumpToLocation: (_) {},
  onClearJumpHighlight: () {},
  onSaveInlineLines: onSaveInlineLines ?? (_) {},
  onNotifyArchivistRecheck: () {},
  onApprovePendingDiff: onApprovePendingDiff ?? () {},
  onRejectPendingDiff: () {},
  onUndoLastWrite: () {},
  onSendWriterMessage: onSendWriterMessage ?? (_) {},
  onStopWriter: () {},
  onStartNewWriterSession: () {},
  onSetWriterModel: (_, _) {},
  onSetWriterEffort: (_) {},
  onSetArchivistEnabled: onSetArchivistEnabled ?? (_) {},
  onSetArchivistModel: (_, _) {},
  onSetArchivistEffort: (_) {},
  onSetWritePermission: (_) {},
  onToggleArchivistDock: () {},
  onOpenArchivistDock: () {},
  onRunCheck: () {},
  onRunExport: () {},
  onRunQuickAudit: () {},
  onOpenWorkspaceFolder: () {},
  onOpenModelSettings: () {},
  onRefreshWorkspace: () {},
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
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
          ),
          actions: _noopActions(
            onSetArchivistEnabled: (v) => toggledArchivist = v,
            onSendWriterMessage: (m) => sentMessage = m,
          ),
        ),
      ),
    );

    // 确认无旧快捷胶囊文案，也无保留思维链切换开关
    expect(find.text('切片备稿开新章'), findsNothing);
    expect(find.text('保留思维链'), findsNothing);

    // 打开方案 C 极简书签叠层编排器
    await tester.tap(find.byKey(const Key('writing-orchestrator-trigger')));
    await tester.pump();
    expect(find.byKey(const Key('writing-orchestrator-popover')), findsOneWidget);
    expect(find.textContaining('始终保留历史思维链'), findsOneWidget);

    // 关闭独立资料员开关 -> 单主笔直管
    await tester.tap(
      find.byKey(const Key('writing-orchestrator-archivist-switch')),
    );
    await tester.pump();
    expect(toggledArchivist, isFalse);

    // 关闭弹层并测试中央主笔发送
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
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
          actions: _noopActions(onSaveInlineLines: (l) => savedLines = l),
        ),
      ),
    );

    expect(find.text('手改'), findsOneWidget);
    expect(find.byKey(const Key('writing-recheck-pill')), findsOneWidget);

    // 点击「手改」后明确切至「编辑中 · 完成编辑」且出现逐行无框编辑器
    await tester.tap(find.byKey(const Key('writing-doc-edit-toggle')));
    await tester.pump();
    expect(find.text('编辑中 · 完成编辑'), findsOneWidget);
    expect(find.textContaining('原地行编辑'), findsOneWidget);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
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
              onRunCheck: () {},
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

    // 索引文件里的中文破折号行号区间（01:21–31）可点击跳行
    final jumpChip = find.textContaining('跳行 正文/奈落/01_坠落.md:21-31');
    expect(jumpChip, findsOneWidget);
    await tester.tap(jumpChip);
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
}
