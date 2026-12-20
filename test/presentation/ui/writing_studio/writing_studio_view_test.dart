import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_controls.dart'
    show UiSwitch;
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_document_stage.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_contract.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_icons.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_view.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_studio_v2_widgets.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/writing_style_dialog.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';

import '../../../helpers/keyboard_traversal.dart';
import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';

WritingStudioViewData _sampleData({
  WritingProjectEntry? activeProject,
  WritingWorkspaceSnapshot? snapshot,
  WritingWorkspaceSnapshot? browsingBook,
  WritingStageMode stageMode = WritingStageMode.writer,
  String? activeDocPath,
  List<String> activeDocLines = const [],
  String activeDocSource = '',
  WritingDesk? desk,
  List<WritingPendingDiff> proposals = const [],
  Map<WritingPendingDiff, bool> reviewed = const {},
  String? staleProposal,
  int? highlight,
  List<WritingChatTurn> writerTurns = const [],
  int writerContextWindow = 1000000,
  String? docFontFamily,
  List<String> availableSystemFonts = const [
    'SimSun',
    'KaiTi',
    'Microsoft YaHei',
  ],
  Map<String, WritingChapterActivity> chapterActivities = const {},
  bool splitViewEnabled = false,
  bool vision = false,
  List<WritingModelChoice>? availableModels,
  String resolvedWriterProviderId = 'anth',
  String resolvedWriterModelId = 'claude-opus-4-6',
  String resolvedWriterEffort = 'high',
}) {
  final project = activeProject;
  return WritingStudioViewData(
    loaded: true,
    loading: false,
    projects: project == null ? const [] : [project],
    activeProject: project,
    snapshot: snapshot,
    browsingBook: browsingBook,
    stageMode: stageMode,
    activeDocPath: activeDocPath,
    activeDocLines: activeDocLines,
    activeDocSource: activeDocSource,
    highlightStartLine: highlight,
    highlightEndLine: highlight,
    desk: desk,
    proposals: proposals,
    reviewed: reviewed,
    staleProposal: staleProposal,
    jumpBannerReason: null,
    canUndoWrite: false,
    writerTurns: writerTurns,
    writerRunning: false,
    writerContextTokens: 28400,
    writerContextWindow: writerContextWindow,
    archivistBusy: false,
    archivistDockOpen: true,
    availableModels:
        availableModels ??
        [
          WritingModelChoice(
            vision: vision,
            providerId: 'anth',
            providerName: 'Anthropic',
            modelId: 'claude-opus-4-6',
            label: 'Claude Opus 4.6',
          ),
          const WritingModelChoice(
            providerId: 'goog',
            providerName: 'Google',
            modelId: 'gemini-2.5-flash',
            label: 'Gemini 2.5 Flash',
            isFast: true,
          ),
        ],
    resolvedWriterProviderId: resolvedWriterProviderId,
    resolvedWriterModelId: resolvedWriterModelId,
    resolvedWriterEffort: resolvedWriterEffort,
    resolvedArchivistProviderId: 'goog',
    resolvedArchivistModelId: 'gemini-2.5-flash',
    resolvedArchivistEffort: 'low',
    docFontFamily: docFontFamily,
    availableSystemFonts: availableSystemFonts,
    chapterActivities: chapterActivities,
    splitViewEnabled: splitViewEnabled,
  );
}

WritingStudioActions _noopActions({
  VoidCallback? onPublish,
  VoidCallback? onCompactWriter,
  VoidCallback? onResumeWriter,
  Future<List<WritingHistory>> Function()? onLoadHistory,
  Future<void> Function(WritingHistory)? onOpenSession,
  Future<void> Function(String, bool)? onDecide,
  Future<void> Function(WritingPendingDiff)? onRevisit,
  Future<String?> Function(String)? onReadDocument,
  ValueChanged<String>? onSelectWorld,
  WritingNoteChoice? noteChoice,
  Future<({String body, List<WritingVersion> older})> Function(String)?
  onVersions,
  Future<bool> Function(String, String, String)? onRestoreVersion,
  Future<List<WritingLocationRef>> Function(String)? onSearchBook,
  Future<void> Function(int, {String? resend})? onForkWriter,
  VoidCallback? onMountFolder,
  VoidCallback? onCreateProject,
  void Function(String, String)? onSetWriterModel,
  void Function(String, String)? onSetArchivistModel,
  ValueChanged<bool>? onSetArchivistEnabled,
  ValueChanged<String>? onSendWriterMessage,
  ValueChanged<List<WritingAttachment>>? onSendFiles,
  ValueChanged<WritingWritePermission>? onSetPermission,
  Future<List<WritingAttachment>> Function()? onPickAttachments,
  Future<({List<WritingAttachment> attachments, String? text})> Function()?
  onPasteAttachments,
  Future<bool> Function(WritingDocumentTarget, List<String>)? onSaveInlineLines,
  Future<({String disk, String copy})?> Function(WritingDocumentTarget, String)?
  onReviewInlineDraft,
  ValueChanged<WritingLocationRef>? onJumpToLocation,
  ValueChanged<String?>? onSetDocFontFamily,
  ValueChanged<WritingEngineMode>? onSetEngineMode,
  ValueChanged<bool>? onSetSplitViewEnabled,
  VoidCallback? onOpenStyleInstructions,
  ValueChanged<WritingFreeNodeKind>? onCreateFreeItem,
}) => WritingStudioActions(
  onCompactWriter: onCompactWriter,
  onResumeWriter: onResumeWriter,
  onLoadHistory: onLoadHistory,
  onOpenSession: onOpenSession,
  onDecide: onDecide,
  onRevisit: onRevisit,
  onReadDocument: onReadDocument,
  onVersions: onVersions,
  onCompare: (_, _) => [],
  onRestoreVersion: onRestoreVersion,
  onSearchBook: onSearchBook,
  onForkWriter: onForkWriter,
  onMountFolder: onMountFolder ?? () {},
  onCreateProject: onCreateProject ?? () {},
  onSelectProject: (_) {},
  onUnlinkProject: (_) {},
  onSelectWorld: onSelectWorld ?? (_) {},
  noteChoice: noteChoice,
  onCreateWorld: () {},
  onCreateChapter: () {},
  onSetStageMode: (_) {},
  onOpenDocument: (_) {},
  onJumpToLocation: onJumpToLocation ?? (_) {},
  onClearJumpHighlight: () {},
  onReviewInlineDraft: onReviewInlineDraft,
  onSaveInlineLines: onSaveInlineLines ?? (_, _) async => true,
  onUndoLastWrite: () {},
  onPickAttachments: onPickAttachments,
  onPasteAttachments: onPasteAttachments,
  onSendWriterMessage: (text, files) {
    onSendWriterMessage?.call(text);
    onSendFiles?.call(files);
  },
  onStopWriter: () {},
  onStartNewWriterSession: () {},
  onSetWriterModel: onSetWriterModel ?? (_, _) {},
  onSetWriterEffort: (_) {},
  onSetArchivistEnabled: onSetArchivistEnabled ?? (_) {},
  onSetArchivistModel: onSetArchivistModel ?? (_, _) {},
  onSetArchivistEffort: (_) {},
  onSetWritePermission: onSetPermission ?? (_) {},
  onToggleArchivistDock: () {},
  onOpenArchivistDock: () {},
  onRunExport: () {},
  onPublishBook: onPublish,
  onRunQuickAudit: () {},
  onOpenWorkspaceFolder: () {},
  onOpenModelSettings: () {},
  onRefreshWorkspace: () {},
  onSetDocFontFamily: onSetDocFontFamily,
  onSetEngineMode: onSetEngineMode,
  onSetSplitViewEnabled: onSetSplitViewEnabled,
  onOpenStyleInstructions: onOpenStyleInstructions,
  onCreateFreeItem: onCreateFreeItem,
);

Widget _host(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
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

  testWidgets('未选作品时可从题头切换范围，侧栏可返回整个工作区', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await loadStudioCaptureFonts();
      await (FontLoader(
        'Noto Serif SC',
      )..addFont(rootBundle.load('assets/fonts/NotoSerifSC.ttf'))).load();
      await (FontLoader(
        'Cormorant Garamond',
      )..addFont(rootBundle.load('assets/fonts/CormorantGaramond.ttf'))).load();
    });
    const key = Key('scope-capture');
    String? selection;
    final retries = <String>[];
    WritingNoteChoice? pending;
    Future<void> display(
      WritingWorkspaceSnapshot snapshot, {
      WritingWorkspaceSnapshot? browsingBook,
      List<WritingChatTurn> turns = const [],
    }) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: _host(
            WritingStudioView(
              data: _sampleData(
                activeProject: sampleProject,
                snapshot: snapshot,
                browsingBook: browsingBook,
                writerTurns: turns,
              ),
              actions: _noopActions(
                onSelectWorld: (name) => selection = name,
                onSendWriterMessage: retries.add,
                noteChoice: pending,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final whole = WritingWorkspaceSnapshot(
      project: sampleProject,
      worlds: sampleSnapshot.worlds,
      activeWorld: '',
    );
    await display(whole);
    final ridge = find.byKey(const Key('writing-welcome-ridge'));
    await tester.runAsync(
      () => precacheImage(
        tester.widget<Image>(ridge).image,
        tester.element(ridge),
      ),
    );
    await tester.pumpAndSettle();
    await captureUiuxRegion(
      tester,
      find.byKey(key),
      'workspace',
      Offset.zero & tester.view.physicalSize,
    );
    expect(find.byKey(const Key('writing-new-chapter-btn')), findsNothing);
    expect(find.text('2 部作品'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-scope-picker')));
    await tester.pumpAndSettle();
    await captureUiuxRegion(
      tester,
      find.byKey(key),
      'scope',
      Offset.zero & tester.view.physicalSize,
    );
    await tester.tap(find.byKey(const Key('writing-scope-奈落')));
    await tester.pumpAndSettle();
    expect(selection, '奈落');
    await display(sampleSnapshot);
    expect(find.byKey(const Key('writing-new-chapter-btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-back-workspace')));
    await tester.pumpAndSettle();
    expect(selection, '');
    await display(whole, browsingBook: sampleSnapshot);
    expect(find.byKey(const Key('writing-new-chapter-btn')), findsOneWidget);
    expect(
      tester
          .widget<InkWell>(find.byKey(const Key('writing-back-workspace')))
          .onTap,
      isNull,
    );
    expect(find.text('正文 · 奈落（1）'), findsOneWidget);
    expect(find.text('坠落'), findsOneWidget);
    expect(find.textContaining('整个工作区'), findsOneWidget);
    await captureUiuxRegion(
      tester,
      find.byKey(key),
      'writing-kept-book',
      Offset.zero & tester.view.physicalSize,
    );
    const first = '先核对书稿与章节目录。';
    const last = '再确认缺失的文件。';
    await display(
      whole,
      turns: [
        WritingChatTurn(
          id: 'scope',
          userText: '看一下工作区，找出接下来需要补的资料。',
          assistantText: '目录里有两部作品。缺少的草稿纸需要先确认归属。',
          thinking: first + last,
          createdAt: DateTime(2026, 12, 14, 8, 19),
          answeredAt: DateTime(2026, 12, 14, 8, 19, 4),
          toolSteps: [
            for (final name in ['novel_status', 'novel_toc'])
              WritingToolStep(
                toolName: name,
                detail: '',
                done: true,
                thoughtEnd: first.length,
              ),
            const WritingToolStep(
              toolName: 'novel_prep',
              detail: '奈落',
              done: true,
              thoughtEnd: first.length + last.length,
              error: 'book: unknown field',
            ),
            const WritingToolStep(
              toolName: 'read',
              detail: '草稿纸/奈落.md',
              done: true,
              thoughtEnd: first.length + last.length,
              error: 'file_not_found',
            ),
          ],
        ),
      ],
    );
    expect(find.text('思考过程'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.byKey(const Key('group0'))).dy,
      lessThan(tester.getTopLeft(find.text('思考过程').last).dy),
    );
    await captureUiuxRegion(
      tester,
      find.byKey(key),
      'timeline',
      Offset.zero & tester.view.physicalSize,
    );
    await tester.tap(find.byKey(const Key('step2')));
    await tester.pumpAndSettle();
    expect(find.text('book: unknown field'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-retry-2')));
    expect(retries.single, endsWith('[3] 备稿'));
    await tester.tap(find.text('重新核对失败项'));
    expect(retries.last, isNot(contains('novel_prep')));
    pending = (
      paths: const [writingSharedNote, '草稿纸/奈落.md', '草稿纸/泊舟.md'],
      select: (value) => selection = value,
    );
    await display(
      whole,
      turns: [
        WritingChatTurn(
          id: 'note',
          userText: '记下来，钟声是开篇的线索。',
          assistantText: '',
          streaming: true,
          createdAt: DateTime(2026, 12, 14, 8, 22),
          toolSteps: [
            WritingToolStep.start('novel_workspace_organize', const {
              'action': 'choose_target',
            }),
          ],
        ),
      ],
    );
    await tester.tap(find.byKey(const Key('writing-choose-note')));
    await tester.pumpAndSettle();
    await captureUiuxRegion(
      tester,
      find.byKey(key),
      'save-note',
      Offset.zero & tester.view.physicalSize,
    );
    await tester.tap(find.text('草稿纸/泊舟.md'));
    await tester.pumpAndSettle();
    expect(selection, '草稿纸/泊舟.md');
  });

  testWidgets('书架上架位于导出成书的子菜单，不覆盖目录菜单', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    var publications = 0;
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
          ),
          actions: _noopActions(onPublish: () => publications++),
        ),
      ),
    );
    expect(find.text('加入或更新书架'), findsNothing);
    await tester.tap(find.byKey(const Key('writing-publish-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入或更新书架'));
    await tester.pumpAndSettle();
    expect(publications, 1);
    expect(find.text('加入或更新书架'), findsNothing);
    expect(find.byKey(const Key('writing-folder-more')), findsOneWidget);
  });

  testWidgets('外部协作菜单与输入区临时悬停反馈', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
          ),
          actions: _noopActions(),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('writing-folder-more')));
    await tester.pumpAndSettle();
    expect(find.text('同步新增资料'), findsOneWidget);
    expect(find.text('复制接管说明'), findsOneWidget);
    await tester.tapAt(const Offset(400, 400));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    for (final key in ['writing-add', 'writing-permission-trigger']) {
      final button = find.byKey(Key(key));
      final center = tester.getCenter(button);
      Color? color() => tester
          .widget<Material>(
            find.descendant(of: button, matching: find.byType(Material)).first,
          )
          .color;
      await mouse.moveTo(center);
      await tester.pump();
      expect(color(), isNot(Colors.transparent));
      await mouse.down(center);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(color(), Colors.transparent);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(color(), Colors.transparent);
      await mouse.moveTo(Offset.zero);
      await mouse.moveTo(center);
      await tester.pump();
      expect(color(), isNot(Colors.transparent));
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(color(), Colors.transparent);
    }
  });

  testWidgets('主笔只在没有正文、思考或工具结果时显示等待文案', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1210, 780);
    addTearDown(tester.view.reset);
    final waiting = WritingChatTurn(
      id: 'working',
      userText: '继续',
      createdAt: DateTime.now(),
      streaming: true,
    );
    Future<void> show(WritingChatTurn turn) async {
      await tester.pumpWidget(
        _host(
          WritingStudioView(
            data: _sampleData(
              activeProject: sampleProject,
              snapshot: sampleSnapshot,
              writerTurns: [turn],
            ),
            actions: _noopActions(),
          ),
        ),
      );
      await tester.pump();
    }

    final line = find.byKey(const Key('agent-live-slogan'));
    await show(waiting);
    expect(line, findsOneWidget);
    await show(waiting.copyWith(thinking: '查看记录'));
    expect(line, findsNothing);
    await show(waiting.copyWith(assistantText: '第一句'));
    expect(line, findsNothing);
    await show(waiting.copyWith(error: '中断'));
    expect(line, findsNothing);
  });

  testWidgets('主笔查阅合并成一行，展开呈现部分失败、行号与资料员回执', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1210, 780);
    addTearDown(tester.view.reset);
    WritingLocationRef? jumped;
    const path = '正文/奈落/01_坠落.md';
    final turn = WritingChatTurn(
      id: 'ptc',
      userText: '查前文',
      assistantText: '已查阅。',
      createdAt: DateTime(2026),
      toolSteps: [
        for (final i in [1, 5])
          WritingToolStep.start('novel_read_lines', {
            'path': path,
            'start_line': i,
            'end_line': i + 1,
          }).finish(),
        WritingToolStep.start('novel_read_lines', const {
          'path': 'missing.md',
        }).finish(error: 'file_not_found'),
      ],
      archivistCalls: const [
        WritingArchivistCallRecord(
          reply: '查到开头。',
          locations: [
            WritingLocationRef(relativePath: path, startLine: 5, endLine: 6),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            writerTurns: [turn],
          ),
          actions: _noopActions(onJumpToLocation: (ref) => jumped = ref),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const Key('writing-tools-toggle'));
    expect(find.text('已查阅 1 章，共 2 处原文'), findsOneWidget);
    expect(find.text('1 项失败'), findsOneWidget);
    final error = find.textContaining('文件不存在', findRichText: true);
    expect(error, findsOneWidget);
    await tester.tap(find.byKey(const Key('group0')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('$path:1-2', findRichText: true));
    expect(jumped?.startLine, 1);
    await tester.tap(find.text('$path:5-6 ↗'));
    expect(jumped?.startLine, 5);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(error, findsNothing);
  });

  testWidgets('文风窗口按提示词顺序排列，保存返回两项，取消不提交', (tester) async {
    await tester.pumpWidget(_host(const SizedBox.shrink()));
    final context = tester.element(find.byType(Scaffold));
    final saved = showWritingStyleDialog(
      context,
      initialPrefix: '',
      initialGlobal: '原有文风',
    );
    await tester.pumpAndSettle();
    Finder field(String name) => find.descendant(
      of: find.byKey(Key('writing-style-$name')),
      matching: find.byType(EditableText),
    );
    final prefix = field('prefix');
    final global = field('global');
    expect(find.byType(EditableText), findsNWidgets(2));
    expect(tester.getCenter(prefix).dy, lessThan(tester.getCenter(global).dy));
    expect(tester.widget<EditableText>(prefix).controller.text, isEmpty);
    expect(tester.widget<EditableText>(global).controller.text, '原有文风');
    await tester.enterText(prefix, '读者设定');
    await tester.enterText(global, '清淡简练');
    await tester.tap(find.byKey(const Key('writing-style-save')));
    await tester.pumpAndSettle();
    expect(await saved, (prefix: '读者设定', global: '清淡简练'));

    final discarded = showWritingStyleDialog(
      context,
      initialPrefix: '读者设定',
      initialGlobal: '清淡简练',
    );
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(prefix).controller.text, '读者设定');
    await tester.enterText(prefix, '不保存的更改');
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(await discarded, isNull);
  });

  testWidgets('新会话以输入框自身为中心，分屏和多行草稿不改变中心点', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stage = find.byKey(const Key('writing-writer-stage'));
    final composer = find.byKey(const Key('writing-scheme-c-composer'));
    final title = find.byKey(const Key('writing-welcome-title'));
    void checkCenter() {
      expect(
        tester.getCenter(composer),
        within(distance: 1, from: tester.getCenter(stage)),
      );
      expect(
        tester.getBottomLeft(title).dy,
        lessThan(tester.getTopLeft(composer).dy),
      );
      expect(
        tester.getTopLeft(title).dy,
        greaterThan(tester.getTopLeft(stage).dy),
      );
    }

    for (final (size, split) in const [
      (Size(2069, 1345), false),
      (Size(1024, 720), true),
      (Size(440, 640), false),
      (Size(820, 480), false),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        _host(
          WritingStudioView(
            data: _sampleData(
              activeProject: sampleProject,
              snapshot: sampleSnapshot,
              splitViewEnabled: split,
            ),
            actions: _noopActions(),
          ),
        ),
      );
      checkCenter();
      final ridge = find.byKey(const Key('writing-welcome-ridge'));
      final image = tester.widget<Image>(ridge).image;
      await tester.runAsync(() => precacheImage(image, tester.element(ridge)));
      await tester.pumpAndSettle();
      checkCenter();
      final input = find.byKey(const Key('writing-composer-input'));
      await tester.enterText(input, '开篇\n转折\n结尾\n尾声');
      await tester.pumpAndSettle();
      checkCenter();
      await tester.enterText(input, '');
      await tester.pumpAndSettle();
    }
  });

  testWidgets('模型与磨砂输入框独立居中，工具靠右，写入模式只用文字', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1740, 880);
    addTearDown(tester.view.reset);
    WritingWritePermission? permission;
    final data = _sampleData(
      activeProject: sampleProject,
      snapshot: sampleSnapshot,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: GeistTheme.light,
        home: Scaffold(
          body: WritingStudioView(
            data: data,
            actions: _noopActions(
              onOpenStyleInstructions: () {},
              onSetPermission: (mode) => permission = mode,
            ),
          ),
        ),
      ),
    );
    Finder key(String name) => find.byKey(Key('writing-$name'));
    double center(String name) => tester.getCenter(key(name)).dx;
    final title = tester.widget<Text>(key('welcome-title'));
    expect(title.style!.fontFamily, 'Cormorant Garamond');
    expect(title.style!.fontFamilyFallback!.first, 'Noto Serif SC');
    expect(key('composer-glass'), findsOneWidget);
    expect(
      center('orchestrator-trigger'),
      closeTo(center('scheme-c-composer'), 1),
    );
    for (final group in [
      ['style-btn', 'new-session-btn', 'history', 'archivist-dock-toggle'],
      ['add', 'permission-trigger', 'context-trigger', 'send-btn'],
    ]) {
      for (var i = 1; i < group.length; i++) {
        expect(center(group[i]), greaterThan(center(group[i - 1])));
      }
    }
    for (final name in ['style-btn', 'new-session-btn', 'history']) {
      expect(
        find.descendant(of: key(name), matching: find.byType(Text)),
        findsOneWidget,
      );
    }
    expect(
      tester.getTopRight(key('archivist-dock-toggle')).dx,
      closeTo(1740 - 12, 1),
    );
    expect(key('cite'), findsNothing);
    expect(key('add-file'), findsNothing);
    expect(
      find.descendant(
        of: key('permission-trigger'),
        matching: find.byType(UiGlyph),
      ),
      findsNothing,
    );
    expect(center('permission-trigger') - center('add'), lessThan(80));
    await tester.tap(key('add'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('add-menu'), findsNothing);
    await tester.enterText(key('composer-input'), '第一行草稿');
    await tester.tap(key('add'));
    await tester.pumpAndSettle();
    expect(key('cite'), findsOneWidget);
    expect(key('add-file'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('add-menu'), findsNothing);
    expect(find.text('第一行草稿'), findsOneWidget);
    await tester.tap(key('permission-trigger'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(key('permission-menu')).dx,
      closeTo(tester.getTopLeft(key('permission-trigger')).dx, 1),
    );
    expect(
      find.descendant(of: key('permission-menu'), matching: find.byType(Icon)),
      findsNothing,
    );
    await tester.tap(key('permission-discuss'));
    await tester.pumpAndSettle();
    expect(permission, WritingWritePermission.discuss);
    expect(key('permission-menu'), findsNothing);
    await tester.tap(key('tree-toggle'));
    await tester.pumpAndSettle();
    expect(
      center('orchestrator-trigger'),
      closeTo(center('scheme-c-composer'), 1),
    );
  });

  testWidgets('附件可预览和移除，非视觉模型保留草稿，切换模型后图文一起发送', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1050, 720);
    addTearDown(tester.view.reset);
    final desk = WritingDesk();
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final sent = <List<WritingAttachment>>[];
    final messages = <String>[];
    Finder key(String name) => find.byKey(Key('writing-$name'));
    Future<void> tap(String name) async {
      await tester.tap(key(name));
      await tester.pumpAndSettle();
    }

    Widget render(bool vision) => _host(
      WritingStudioView(
        data: _sampleData(
          activeProject: sampleProject,
          snapshot: sampleSnapshot,
          desk: desk,
          vision: vision,
        ),
        actions: _noopActions(
          onPickAttachments: () async => [
            const WritingAttachment.document('资料.md', '书稿内容'),
            WritingAttachment.image('封面.png', png, 'image/png'),
            const WritingAttachment.document('草稿.txt', '临时'),
          ],
          onSendWriterMessage: messages.add,
          onSendFiles: sent.add,
        ),
      ),
    );
    await tester.pumpWidget(render(false));
    await tap('add');
    await tap('add-file');
    expect(key('add-menu'), findsNothing);
    expect(find.text('资料.md'), findsOneWidget);
    await tap('file-0');
    expect(find.text('书稿内容'), findsOneWidget);
    await tap('close-sheet');
    await tap('remove-file-2');
    expect(find.text('草稿.txt'), findsNothing);
    await tester.enterText(key('composer-input'), '核对这两处');
    await tap('send-btn');
    expect(messages, isEmpty);
    expect(desk.draft(null).input, '核对这两处');
    expect(desk.draft(null).attachments, hasLength(2));
    expect(jsonEncode(desk.draft(null)), isNot(contains('书稿内容')));
    await tester.pumpWidget(render(true));
    await tap('send-btn');
    expect(messages.single, '核对这两处');
    expect(sent.single.first.text, '书稿内容');
    expect(sent.single.last.bytes, png);
    expect(desk.draft(null).attachments, isEmpty);
    await tap('add');
    await tap('add-file');
    expect(key('add-menu'), findsNothing);
    await tap('send-btn');
    expect(messages.last, isNotEmpty);
    expect(sent.last, hasLength(3));
  });

  testWidgets('窄窗分屏预留系统按钮，模式与发送分行留出空间', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        WindowChromeScope(
          child: WritingStudioView(
            data: _sampleData(
              activeProject: sampleProject,
              snapshot: sampleSnapshot,
              splitViewEnabled: true,
              activeDocPath: '正文/奈落/01_坠落.md',
            ),
            actions: _noopActions(
              onSetSplitViewEnabled: (_) {},
              onOpenStyleInstructions: () {},
            ),
          ),
        ),
      ),
    );
    Finder key(String name) => find.byKey(Key('writing-$name'));
    expect(
      tester.getCenter(key('send-btn')).dy,
      greaterThan(tester.getCenter(key('add')).dy),
    );
    await tester.tap(key('permission-trigger'));
    await tester.pumpAndSettle();
    expect(key('permission-menu'), findsOneWidget);
  });

  testWidgets('作者消息靠右，刻度悬停收藏，搜索历史并打开命中对话', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1160, 820);
    addTearDown(tester.view.reset);
    final desk = WritingDesk();
    final turns = [
      for (var i = 0; i < 3; i++)
        WritingChatTurn(
          id: '$i',
          userText: '我的问题$i',
          assistantText: '回答$i',
          createdAt: DateTime.now(),
        ),
    ];
    String? selected;
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            desk: desk,
            writerTurns: turns,
          ),
          actions: _noopActions(
            onLoadHistory: () async => [
              for (final t in turns)
                (file: t.id, updated: t.createdAt, branch: false, turns: [t]),
            ],
            onOpenSession: (h) async {
              selected = h.file;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final question = find.byType(SelectableText).first;
    expect(tester.getCenter(question).dx, greaterThan(650));
    final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.addPointer(location: Offset.zero);
    await pointer.moveTo(
      tester.getCenter(find.byKey(const Key('writing-tick-1'))),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('writing-turn-preview')), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-rail-mark')));
    await tester.pumpAndSettle();
    expect(desk.draft(null).marks, {1});
    await pointer.removePointer();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-history')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('writing-search-history')),
      '没有这段文字',
    );
    await tester.pumpAndSettle();
    expect(find.text('没有匹配结果'), findsOneWidget);
    final history = tester.getRect(
      find.byKey(const Key('writing-history-panel')),
    );
    expect(
      history.top,
      greaterThan(
        tester.getRect(find.byKey(const Key('writing-history'))).bottom,
      ),
    );
    expect(history.width, 358);
    await tester.enterText(
      find.byKey(const Key('writing-search-history')),
      '回答1',
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(selected, '1');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('编辑重发从提问前分支，重新回答保留原问题，从此处分支保留回答', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1120, 820);
    addTearDown(tester.view.reset);
    final calls = <(int, String?)>[];
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            desk: WritingDesk(),
            writerTurns: [
              for (var i = 0; i < 2; i++)
                WritingChatTurn(
                  id: '$i',
                  userText: '写第$i段',
                  assistantText: '答复$i',
                  createdAt: DateTime.now(),
                ),
            ],
          ),
          actions: _noopActions(
            onForkWriter: (n, {resend}) async => calls.add((n, resend)),
          ),
        ),
      ),
    );
    final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await pointer.addPointer(location: Offset.zero);
    addTearDown(pointer.removePointer);
    Future<void> press(String action) async {
      final button = find.byKey(Key('writing-$action-1'));
      await pointer.moveTo(tester.getCenter(button));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await press('edit');
    await tester.enterText(
      find.byKey(const Key('writing-revise-text')),
      '换个视角',
    );
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    await press('regenerate');
    await press('fork');
    expect(calls, [(1, '换个视角'), (1, '写第1段'), (2, null)]);
  });

  testWidgets('自动压缩默认开启，手动压缩和续跑均不触发重发', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 760);
    addTearDown(tester.view.reset);
    final desk = WritingDesk();
    desk.draft(null).composition = const WritingComposition(
      dialog: 700,
      sources: 200,
      system: 100,
      tokens: 28400,
    );
    final log = <String>[];
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            desk: desk,
            writerTurns: [
              WritingChatTurn(
                id: 'a',
                userText: '正文',
                error: '中断',
                createdAt: DateTime.now(),
              ),
            ],
          ),
          actions: _noopActions(
            onSendWriterMessage: log.add,
            onResumeWriter: () => log.add('resume'),
            onCompactWriter: () => log.add('compact'),
          ),
        ),
      ),
    );
    Future<void> tap(String key) async {
      await tester.tap(find.byKey(Key('writing-$key')));
      await tester.pumpAndSettle();
    }

    await tap('resume');
    await tap('context-trigger');
    expect(desk.autoCompact, isTrue);
    for (final label in [
      '对话',
      '资料与引用',
      '系统指令',
      '≈ 70%',
      '≈ 20%',
      '≈ 10%',
      '28.4k / 1M',
    ]) {
      expect(
        find.descendant(
          of: find.byKey(const Key('writing-context-popover')),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
    expect(find.byType(Switch), findsNothing);
    final toggle = tester.widget<UiSwitch>(
      find.byKey(const Key('writing-auto-compact')),
    );
    expect(toggle.activeColor, const Color(0xffddb584));
    expect(
      tester.getSize(find.byKey(const Key('writing-auto-compact'))),
      const Size(30, 17),
    );
    expect(find.text('立即压缩'), findsOneWidget);
    expect(find.byKey(const Key('writing-handoff')), findsNothing);
    await tap('auto-compact');
    expect(desk.autoCompact, isFalse);
    expect(find.text('已关闭，随时可以手动压缩。'), findsOneWidget);
    await tap('compact');
    expect(log, ['resume', 'compact']);
  });

  testWidgets('本章查找及全书检索跳至对应行，@ 多选资料后与输入一起发送', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1120, 760);
    addTearDown(tester.view.reset);
    const path = '正文/奈落/01_坠落.md';
    final hits = <int>[];
    final sent = <String>[];
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            desk: WritingDesk(),
            activeDocPath: path,
            activeDocLines: const ['旅馆', '银雀', '面包店'],
          ),
          actions: _noopActions(
            onSendWriterMessage: sent.add,
            onJumpToLocation: (ref) => hits.add(ref.startLine),
            onSearchBook: (q) async => [
              WritingLocationRef(
                relativePath: path,
                startLine: 42,
                endLine: 42,
                description: q,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final full in [false, true]) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (full) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      if (full) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('writing-find')), '银雀');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
    }
    expect(hits, [2, 42]);
    await tester.enterText(
      find.byKey(const Key('writing-composer-input')),
      '查一下@',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).first);
    await tester.tap(find.byType(ListTile).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-add-refs')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-cite')));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);
    for (final i in [0, 1]) {
      await tester.tap(find.byKey(Key('writing-result-$i')));
      await tester.pumpAndSettle();
    }
    expect(find.text('已选 0 项'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-add-refs')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('writing-composer-quote-0')), findsNothing);
    await tester.tap(find.byKey(const Key('writing-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-cite')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-result-0')));
    await tester.tap(find.byKey(const Key('writing-result-1')));
    await tester.tap(find.byKey(const Key('writing-add-refs')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-send-btn')));
    await tester.pumpAndSettle();
    expect(sent.single, '@$path\n@note.md\n查一下');
  });

  testWidgets('审稿查找读取选中章节，冲突保留入口，退回后可重新审阅，版本恢复比较原稿', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    final proposal = WritingPendingDiff(
      id: 'review',
      relativePath: '正文/奈落/02_收尾.md',
      oldContent: '原稿',
      newContent: '修改',
      reason: '完善',
      createdAt: DateTime(2026),
      diffLines: const [],
    );
    String? reopened, chapter, world, restored;
    final desk = WritingDesk();
    Widget view({bool rejected = false, bool stale = false}) => _host(
      WritingStudioView(
        data: _sampleData(
          activeProject: sampleProject,
          snapshot: sampleSnapshot,
          activeDocPath: '正文/奈落/01_坠落.md',
          desk: desk,
          stageMode: WritingStageMode.diff,
          proposals: rejected ? [] : [proposal],
          reviewed: rejected ? {proposal: false} : {},
          staleProposal: stale ? proposal.id : null,
        ),
        actions: _noopActions(
          onRevisit: (p) async {
            reopened = p.id;
          },
          onSelectWorld: (value) => world = value,
          onReadDocument: (path) async {
            chapter = path;
            return '甲\n到这里收笔';
          },
          onVersions: (_) async => (
            body: '当前',
            older: [
              (
                time: DateTime(2026),
                text: '当前',
                reason: WritingVersionReason.edit,
              ),
              (
                time: DateTime(2025),
                text: '旧版',
                reason: WritingVersionReason.unknown,
              ),
            ],
          ),
          onRestoreVersion: (path, expected, content) async {
            restored = '$path $expected $content';
            return true;
          },
        ),
      ),
    );
    await tester.pumpWidget(view(stale: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('writing-review-accept')), findsNothing);
    expect(find.byKey(const Key('writing-review-open')), findsOneWidget);
    Future<void> shortcut(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await shortcut(LogicalKeyboardKey.keyF);
    expect(chapter, proposal.relativePath);
    await tester.enterText(find.byKey(const Key('writing-find')), '收笔');
    await tester.pumpAndSettle();
    expect(find.text('L2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-close-sheet')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(view(rejected: true));
    await tester.pumpAndSettle();
    expect(find.text('已审完'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writing-review-revisit')));
    expect(reopened, proposal.id);
    await tester.tap(find.text('章节版本'));
    await tester.pumpAndSettle();
    final restore = find.byKey(const Key('writing-restore-version'));
    expect(tester.widget<FilledButton>(restore).onPressed, isNull);
    await tester.tap(find.byKey(const Key('writing-version-1')));
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(restored, '${proposal.relativePath} 当前 旧版');
    await shortcut(LogicalKeyboardKey.keyP);
    expect(find.text('快速打开'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('writing-find')), '泊舟');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(world, '泊舟');
  });

  testWidgets('多章审稿选中哪一章就只操作哪一章，超窄窗口仍可用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 710);
    addTearDown(tester.view.reset);
    final results = <(String, bool)>[];
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            desk: WritingDesk(),
            stageMode: WritingStageMode.diff,
            proposals: [
              for (final name in ['a', 'b'])
                WritingPendingDiff(
                  id: name,
                  relativePath: '正文/$name.md',
                  reason: '测试修改',
                  oldContent: '旧稿',
                  newContent: '新稿',
                  createdAt: DateTime.now(),
                  diffLines: const [
                    WritingDiffLine(
                      lineNumber: 1,
                      text: '新稿',
                      kind: WritingDiffLineKind.added,
                    ),
                  ],
                ),
            ],
          ),
          actions: _noopActions(
            onDecide: (id, accept) async {
              results.add((id, accept));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('review-b')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-review-accept')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('review-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-review-reject')));
    await tester.pumpAndSettle();
    expect(results, [('b', true), ('a', false)]);
    for (final ratio in [1.25, 1.5]) {
      tester.view.devicePixelRatio = ratio;
      tester.view.physicalSize = Size(1152 * ratio, 800 * ratio);
      await tester.pumpAndSettle();
      await activateByKeyboard(tester, 'writing-review-reject');
      await activateByKeyboard(tester, 'writing-review-accept');
      expect(results.sublist(results.length - 2), [('a', false), ('a', true)]);
    }
  });

  testWidgets('恢复阅读位置，跨虚拟列表定位远处的原文', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 680);
    addTearDown(tester.view.reset);
    final desk = WritingDesk(pageOffsets: {'book.md': 520});
    Widget page([int? line]) => _host(
      WritingStudioView(
        data: _sampleData(
          activeProject: sampleProject,
          snapshot: sampleSnapshot,
          desk: desk,
          stageMode: WritingStageMode.document,
          activeDocPath: 'book.md',
          activeDocLines: List.generate(600, (i) => '## 小节 ${i + 1}'),
          highlight: line,
        ),
        actions: _noopActions(),
      ),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    final list = tester.widget<ListView>(
      find
          .descendant(
            of: find.byType(WritingDocumentStage),
            matching: find.byType(ListView),
          )
          .first,
    );
    expect(list.controller!.offset, 520);
    await tester.pumpWidget(page(512));
    await tester.pumpAndSettle();
    expect(desk.pageOffsets['book.md'], greaterThan(10000));
    expect(find.textContaining('小节 512', findRichText: true), findsWidgets);
  });

  testWidgets('工作区地图仅在点击后展开，保留发送时的章节和正文输入', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final turn = WritingChatTurn(
      id: 'frozen-map',
      userText: '从雨夜写起。',
      workspaceTree: sampleSnapshot.workspaceTreeMapText,
      createdAt: DateTime(2026),
    );
    Widget build() => _host(
      WritingStudioView(
        data: _sampleData(
          activeProject: sampleProject,
          snapshot: sampleSnapshot,
          writerTurns: [turn],
        ),
        actions: _noopActions(),
      ),
    );
    await tester.pumpWidget(build());
    final toggle = find.byKey(const Key('writing-map-toggle'));
    final contents = find.byKey(const Key('writing-map-contents'));
    expect(find.textContaining('<workspace_tree'), findsNothing);
    expect(find.text('从雨夜写起。'), findsOneWidget);
    expect(contents, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: contents, matching: find.textContaining('01_坠落.md')),
      findsOneWidget,
    );
    expect(find.text('从雨夜写起。'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(contents, findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(build());
    expect(contents, findsNothing);
  });

  testWidgets('新会话轮换六幅山景，组间不连用，输入不切换', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
          ),
          actions: _noopActions(),
        ),
      ),
    );
    String art() =>
        (tester
                    .widget<Image>(
                      find.byKey(const Key('writing-welcome-ridge')),
                    )
                    .image
                as AssetImage)
            .assetName;
    String? last;
    for (var group = 0; group < 2; group++) {
      final scenes = <String>{};
      for (var i = 0; i < 6; i++) {
        if (i > 0 || group > 0) {
          await tester.tap(find.byKey(const Key('writing-new-session-btn')));
          await tester.pump();
        }
        expect(art(), isNot(last));
        scenes.add(art());
        last = art();
      }
      expect(scenes, hasLength(6));
    }
    await tester.enterText(
      find.byKey(const Key('writing-composer-input')),
      '一阵风',
    );
    await tester.pump();
    expect(art(), last);
  });

  testWidgets('资料树悬停只上移本行图标与文件名，菜单不挤动相邻行', (tester) async {
    const labels = ['AGENTS.md', 'mio_old.md', '草稿.md'];
    String? renamed;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(360, 200));
    addTearDown(mouse.removePointer);
    Finder row(String id) => find.byKey(Key('writing-free-node-$id'));
    Finder icon(String id) => find.descendant(
      of: row(id),
      matching: find.byIcon(Icons.description_outlined),
    );
    for (final reduced in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: GeistTheme.dark,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Scaffold(
              body: SizedBox(
                width: 232,
                child: WritingFreeAreaTree(
                  nodes: [
                    for (final label in labels)
                      WritingFreeNode(
                        id: label,
                        label: label,
                        relativePath: label,
                        kind: WritingFreeNodeKind.doc,
                      ),
                  ],
                  activeDocPath: null,
                  docViewVisible: false,
                  activeWorld: '',
                  onOpenDocument: (_) {},
                  onSelectBook: (_) {},
                  onToggleFolder: null,
                  onRenameNode: (n) => renamed = n.id,
                  onSetNodeKind: null,
                  onRemoveNode: null,
                  onMoveNode: (_, _, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boxes = {for (final id in labels) id: tester.getRect(row(id))};
      final texts = {
        for (final id in labels) id: tester.getRect(find.text(id)),
      };
      final icons = {for (final id in labels) id: tester.getRect(icon(id))};
      for (final hovered in labels.take(2)) {
        await mouse.moveTo(boxes[hovered]!.center);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: row(hovered),
            matching: find.byIcon(Icons.more_horiz_rounded),
          ),
          findsOneWidget,
        );
        for (final id in labels) {
          final move = Offset(0, id == hovered && !reduced ? -1 : 0);
          expect(tester.getRect(row(id)), boxes[id]);
          expect(tester.getRect(icon(id)), icons[id]!.shift(move));
          expect(tester.getRect(find.text(id)), texts[id]!.shift(move));
        }
      }
      await mouse.moveTo(const Offset(360, 200));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    }
    await mouse.moveTo(tester.getCenter(row('mio_old.md')));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.byIcon(Icons.more_horiz_rounded)));
    await mouse.down(tester.getCenter(find.byIcon(Icons.more_horiz_rounded)));
    await mouse.up();
    await tester.pumpAndSettle();
    final menuItem = tester.getCenter(find.text('重命名'));
    await mouse.moveTo(menuItem);
    await tester.pumpAndSettle();
    await mouse.down(menuItem);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(renamed, 'mio_old.md');
  });

  testWidgets('资料树悬停在常见缩放比下图标与文件名像素同步平移', (tester) async {
    await tester.runAsync(loadStudioCaptureFonts);
    addTearDown(tester.view.reset);

    double centroidY(ByteData rgba, int w, int h, int x0, int x1) {
      var sum = 0.0;
      var wsum = 0.0;
      for (var y = 0; y < h; y++) {
        for (var x = x0; x < x1; x++) {
          final i = (y * w + x) * 4;
          final lum =
              ((rgba.getUint8(i) + rgba.getUint8(i + 1) + rgba.getUint8(i + 2)) /
                  3.0) -
              22.0;
          if (lum > 10) {
            sum += y * lum;
            wsum += lum;
          }
        }
      }
      return sum / wsum;
    }

    int firstActiveY(ByteData rgba, int w, int h, int x0, int x1) {
      for (var y = 0; y < h; y++) {
        for (var x = x0; x < x1; x++) {
          final i = (y * w + x) * 4;
          final lum =
              (rgba.getUint8(i) + rgba.getUint8(i + 1) + rgba.getUint8(i + 2)) /
              3.0;
          if (lum > 45) return y;
        }
      }
      return -1;
    }

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(200, 100));
    addTearDown(mouse.removePointer);

    for (final (dpr, scale) in [
      (1.0, 1.0),
      (1.25, 1.0),
      (1.5, 1.0),
      (2.0, 1.0),
      (1.0, 1.15),
    ]) {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(232 * dpr, 120 * dpr);
      final key = GlobalKey();
      await tester.pumpWidget(
        UiScale(
          scale: scale,
          child: MaterialApp(
            theme: GeistTheme.dark,
            home: Scaffold(
              backgroundColor: const Color(0xFF111111),
              body: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 232 / scale,
                  child: ColoredBox(
                    color: const Color(0xFF111111),
                    child: WritingFreeAreaTree(
                      nodes: const [
                        WritingFreeNode(
                          id: 'mio_old.md',
                          label: 'mio_old.md',
                          relativePath: 'mio_old.md',
                          kind: WritingFreeNodeKind.doc,
                        ),
                      ],
                      activeDocPath: null,
                      docViewVisible: false,
                      activeWorld: '',
                      onOpenDocument: (_) {},
                      onSelectBook: (_) {},
                      onToggleFolder: null,
                      onRenameNode: (_) {},
                      onSetNodeKind: null,
                      onRemoveNode: null,
                      onMoveNode: (_, _, _) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pr = dpr * scale;
      Future<(double, double, int, int)> snap() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final res = await tester.runAsync(() async {
          final img = await b.toImage(pixelRatio: pr);
          final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          final w = img.width;
          final h = img.height;
          img.dispose();
          return (
            centroidY(data!, w, h, (6 * pr).round(), (24 * pr).round()),
            centroidY(data, w, h, (26 * pr).round(), (120 * pr).round()),
            firstActiveY(data, w, h, (6 * pr).round(), (24 * pr).round()),
            firstActiveY(data, w, h, (26 * pr).round(), (120 * pr).round()),
          );
        });
        return res!;
      }

      final base = await snap();
      await mouse.moveTo(
        tester.getCenter(find.byKey(const Key('writing-free-node-mio_old.md'))),
      );
      for (final ms in [0, 16, 17, 17, 16, 17, 17, 20]) {
        await tester.pump(Duration(milliseconds: ms));
        final cur = await snap();
        final dIcon = cur.$1 - base.$1;
        final dText = cur.$2 - base.$2;
        final topI = cur.$3 - base.$3;
        final topT = cur.$4 - base.$4;
        expect(
          dIcon,
          closeTo(dText, 0.001),
          reason: 'dpr=$dpr scale=$scale +${ms}ms icon=$dIcon text=$dText',
        );
        expect(
          topI,
          topT,
          reason: 'dpr=$dpr scale=$scale +${ms}ms topI=$topI topT=$topT',
        );
        expect(
          dIcon,
          closeTo(dIcon.roundToDouble(), 0.001),
          reason: 'dpr=$dpr scale=$scale +${ms}ms non-integer shift $dIcon',
        );
      }
      await mouse.moveTo(const Offset(200, 100));
      await tester.pumpAndSettle();
      final back = await snap();
      expect(back.$1 - base.$1, closeTo(0, 0.001));
      expect(back.$2 - base.$2, closeTo(0, 0.001));
    }
  });

  testWidgets('资料树两端插入、移入分组、跨层拖出及取消', (tester) async {
    const leaf = WritingFreeNode(
      id: 'x',
      kind: WritingFreeNodeKind.doc,
      label: 'x.md',
    );
    const folder = WritingFreeNode(
      id: 'f',
      kind: WritingFreeNodeKind.folder,
      label: 'folder',
      children: [
        leaf,
        WritingFreeNode(id: 'y', kind: WritingFreeNodeKind.book, label: 'sub'),
      ],
    );
    final moves = <(String, String?, int?)>[];
    await tester.pumpWidget(
      _host(
        WritingFreeAreaTree(
          nodes: const [
            WritingFreeNode(
              id: 'a',
              kind: WritingFreeNodeKind.folder,
              label: 'first',
            ),
            folder,
            WritingFreeNode(
              id: 'b',
              kind: WritingFreeNodeKind.folder,
              label: 'last',
            ),
          ],
          activeDocPath: null,
          docViewVisible: false,
          activeWorld: 'sub',
          onOpenDocument: (_) {},
          onSelectBook: (_) {},
          onToggleFolder: null,
          onRenameNode: null,
          onSetNodeKind: null,
          onRemoveNode: null,
          onMoveNode: (id, parent, index) => moves.add((id, parent, index)),
        ),
      ),
    );
    Future<void> move(
      String from,
      String to,
      double fraction, {
      bool cancel = false,
    }) async {
      Rect rect(String id) =>
          tester.getRect(find.byKey(Key('writing-free-node-$id')));
      final r = rect(to);
      final g = await tester.startGesture(
        rect(from).center,
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(50, 0));
      await tester.pump();
      await g.moveTo(Offset(r.center.dx, r.top + r.height * fraction));
      await tester.pump();
      if (cancel) {
        await g.cancel();
      } else {
        await g.up();
      }
      await tester.pumpAndSettle();
    }

    await move('b', 'a', .1);
    await move('a', 'f', .9);
    await move('a', 'f', .5);
    await move('x', 'b', .9);
    await move('x', 'y', .9);
    expect(moves, [
      ('b', null, 0),
      ('a', null, 1),
      ('a', 'f', null),
      ('x', null, 3),
      ('x', 'f', 1),
    ]);
    moves.clear();
    await move('f', 'x', .1);
    await move('b', 'a', .15, cancel: true);
    expect(moves, isEmpty);
  });

  testWidgets('主笔草稿按项目隔离并在切回后恢复', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget render(WritingProjectEntry p) => _host(
      WritingStudioView(
        data: _sampleData(
          activeProject: p,
          activeDocPath: '同名.md',
          activeDocLines: const ['text'],
          splitViewEnabled: true,
        ),
        actions: _noopActions(),
      ),
    );
    await tester.pumpWidget(render(sampleProject));
    final input = find.byKey(const Key('writing-composer-input'));
    const quote = WritingQuoteRef(
      id: 'q',
      relativePath: 'A.md',
      startLine: 2,
      endLine: 4,
      snippet: 'quoted',
    );
    tester
        .widget<WritingDocumentStage>(find.byType(WritingDocumentStage))
        .onQuoteSelection!(quote);
    await tester.pumpAndSettle();
    await tester.enterText(input, 'draft from project A');
    await tester.pump();
    expect(
      tester.widget<TextField>(input).controller!.text,
      'draft from project A',
    );
    await tester.pumpWidget(
      render(
        WritingProjectEntry(
          id: 'p2',
          name: 'Another',
          rootPath: 'E:/demo/another',
          kind: WritingProjectKind.singleBook,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ),
    );
    final draft = tester.widget<TextField>(input).controller!.text;
    expect(draft, isEmpty);
    expect(find.text(quote.displayRef), findsNothing);
    await tester.pumpWidget(render(sampleProject));
    expect(find.text(quote.displayRef), findsOneWidget);
    expect(
      tester.widget<TextField>(input).controller!.text,
      'draft from project A',
    );
  });

  testWidgets('窄屏保留分屏编辑与目录，外部刷新不替换手稿的保存基准', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(752, 600);
    addTearDown(tester.view.reset);
    final attempts = <String>[];
    Widget render(String source) => _host(
      WindowChromeScope(
        enabled: true,
        child: WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            splitViewEnabled: true,
            activeDocPath: '正文/奈落/01_坠落.md',
            activeDocLines: [source.trimRight()],
            activeDocSource: source,
          ),
          actions: _noopActions(
            onSetSplitViewEnabled: (_) {},
            onOpenStyleInstructions: () {},
            onReviewInlineDraft: (_, _) async =>
                (disk: 'external', copy: 'recovery/a.md'),
            onSaveInlineLines: (target, lines) async {
              attempts.add(target.expectedContent);
              return attempts.length > 1;
            },
          ),
        ),
      ),
    );

    await tester.pumpWidget(render('before\n'));
    await tester.tap(find.byKey(const Key('writing-tree-toggle')));
    await tester.pumpAndSettle();
    final barrier = find.descendant(
      of: find.byType(WritingStudioView),
      matching: find.byType(ModalBarrier),
    );
    expect(barrier, findsOneWidget);
    await tester.tapAt(const Offset(480, 240));
    await tester.pumpAndSettle();
    expect(barrier, findsNothing);
    await tester.tap(find.byKey(const Key('writing-doc-edit-toggle')));
    await tester.pumpAndSettle();
    final editor = find
        .descendant(
          of: find.byType(WritingDocumentStage),
          matching: find.byType(TextField),
        )
        .first;
    await tester.enterText(editor, 'local');
    await tester.pumpWidget(render('external'));
    await tester.pump(const Duration(seconds: 1));
    expect(attempts, ['before\n']);
    expect(tester.widget<TextField>(editor).controller!.text, 'local');
    await tester.tap(find.byKey(const Key('writing-compare-draft')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('writing-reload-copy')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(editor).controller!.text, 'local');
    await tester.enterText(editor, 'second');
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(editor, 'third');
    await tester.pump(const Duration(seconds: 1));
    expect(attempts, ['before\n', 'before\n', 'second\n']);
    expect(tester.takeException(), isNull);
  });

  for (final split in [false, true]) {
    testWidgets('自动保存到期前切章，行编辑仍绑定原章（分屏 $split）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1360, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saved = <String, List<String>>{};
      Widget render(String path) => _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            stageMode: split
                ? WritingStageMode.writer
                : WritingStageMode.document,
            splitViewEnabled: split,
            activeDocPath: path,
            activeDocLines: [path],
          ),
          actions: _noopActions(
            onSaveInlineLines: (target, lines) async {
              expect(target.project.id, sampleProject.id);
              expect(target.world, sampleSnapshot.activeWorld);
              saved[target.relativePath] = lines;
              return true;
            },
          ),
        ),
      );
      await tester.pumpWidget(render('a.md'));
      await tester.tap(find.byKey(const Key('writing-doc-edit-toggle')));
      await tester.pump();
      final editor = find.descendant(
        of: find.byType(WritingDocumentStage),
        matching: find.byType(TextField),
      );
      await tester.enterText(editor.first, 'A-new');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(render('b.md'));
      await tester.pump(const Duration(seconds: 1));
      expect(saved, {
        'a.md': ['A-new'],
      });
    });
  }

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

  testWidgets('方案 C 模型编排器支持关闭独立资料员，且界面绝无思维链保留开关与快捷胶囊条', (tester) async {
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
    expect(find.text('2.8%'), findsNothing);
    expect(find.byTooltip('上下文 · ≈28.4k / 1M'), findsOneWidget);

    // #9 左上角 [ Pi 写作 | NAI 续写 ] 切换胶囊可切到 NAI 续写
    await tester.tap(find.byKey(const Key('writing-engine-opt-nai')));
    await tester.pump();
    expect(switchedEngine, WritingEngineMode.nai);

    // 打开方案 C 极简书签叠层编排器
    await tester.tap(find.byKey(const Key('writing-orchestrator-trigger')));
    await tester.pump();
    expect(
      find.byKey(const Key('writing-orchestrator-popover')),
      findsOneWidget,
    );
    expect(find.textContaining('始终保留历史思维链'), findsNothing);
    expect(find.text('Anthropic'), findsOneWidget);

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

    final archSwitch = find.byKey(
      const Key('writing-orchestrator-archivist-switch'),
    );
    expect(tester.getSize(archSwitch), const Size(30, 17));
    expect(
      tester.widget<UiSwitch>(archSwitch).activeColor,
      const Color(0xffddb584),
    );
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
    await activateByKeyboard(tester, 'writing-send-btn');
    await tester.pump();
    expect(sentMessage, '继续写第二章的开场');
  });

  testWidgets('稿纸正文 #2 原地行编辑保留切换标识，保存后不再提示重核', (tester) async {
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
          ),
          actions: _noopActions(
            onSaveInlineLines: (_, l) async {
              savedLines = l;
              return true;
            },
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
    expect(find.byKey(const Key('writing-recheck-pill')), findsNothing);

    // #6 点击顶栏「字体」选择器并选中系统已安装字体
    await tester.tap(find.byKey(const Key('writing-font-picker-btn')));
    await tester.pump();
    expect(
      find.byKey(const Key('writing-font-picker-popover')),
      findsOneWidget,
    );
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

  testWidgets('Windows 无边框窗口顶栏预留控制钮宽度且支持拖拽，索引 en-dash 范围可一键跳行', (tester) async {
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
              activeDocLines: const ['# 奈落·资料索引', '- 岩棚下方是浓雾（01:21–31）。'],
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
              onSaveInlineLines: (_, _) async => true,
              onUndoLastWrite: () {},
              onSendWriterMessage: (_, _) {},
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
    expect(
      toggleRect.right,
      lessThanOrEqualTo(1360 - WindowChromeScope.controlsWidth),
    );
    expect(
      find.byKey(const Key('window-header-background-drag')),
      findsAtLeastNWidgets(1),
    );

    // #2 资料索引彻底去除厚重行下胶囊，将 `章:行↗` 整体置入括号内成为可点橙色超链接
    expect(find.textContaining('跳行 正文/奈落/01_坠落.md'), findsNothing);
    final richFinder = find.byWidgetPredicate(
      (w) =>
          w is SelectableText &&
          (w.textSpan?.toPlainText().contains('（01:21–31↗）') ?? false),
    );
    expect(richFinder, findsOneWidget);
    final selectable = tester.widget<SelectableText>(richFinder);
    GestureRecognizer? linkRecognizer;
    selectable.textSpan?.visitChildren((span) {
      if (span is TextSpan &&
          span.text == '01:21–31↗' &&
          span.recognizer != null) {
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

  testWidgets(
    '写作工坊 2.0：顶栏双态 + 分屏、多章待审入口、#1 左对齐、#3 完整模型编排器、#6 Harness 6 态章节图标',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 860);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool? splitToggled;
      var styleOpened = false;

      const multiChapters = [
        WritingChapterInfo(
          number: 1,
          fileName: '01_归档.md',
          displayTitle: '归档',
          relativePath: '正文/奈落/01_归档.md',
          wordCount: 3200,
          indexed: true,
        ),
        WritingChapterInfo(
          number: 2,
          fileName: '02_写作中.md',
          displayTitle: '写作中',
          relativePath: '正文/奈落/02_写作中.md',
          wordCount: 2800,
          indexed: false,
        ),
        WritingChapterInfo(
          number: 3,
          fileName: '03_长夜.md',
          displayTitle: '长夜',
          relativePath: '正文/奈落/03_长夜.md',
          wordCount: 2900,
          indexed: false,
        ),
        WritingChapterInfo(
          number: 4,
          fileName: '04_待审Diff.md',
          displayTitle: '待审Diff',
          relativePath: '正文/奈落/04_待审Diff.md',
          wordCount: 3100,
          indexed: true,
        ),
        WritingChapterInfo(
          number: 5,
          fileName: '05_刚完成.md',
          displayTitle: '刚完成',
          relativePath: '正文/奈落/05_刚完成.md',
          wordCount: 3400,
          indexed: true,
        ),
        WritingChapterInfo(
          number: 6,
          fileName: '06_编码异常.md',
          displayTitle: '编码异常',
          relativePath: '正文/奈落/06_编码异常.md',
          wordCount: 1800,
          indexed: true,
          hasBom: true,
        ),
        WritingChapterInfo(
          number: 7,
          fileName: '07_未入库.md',
          displayTitle: '未入库',
          relativePath: '正文/奈落/07_未入库.md',
          wordCount: 2100,
          indexed: false,
        ),
      ];

      final snap = WritingWorkspaceSnapshot(
        project: sampleProject,
        activeWorld: '奈落',
        worlds: const ['奈落'],
        chapters: multiChapters,
        parts: const [
          WritingChapterPart(id: 'all', title: '全部章节', chapters: multiChapters),
        ],
        totalWords: 19300,
      );

      final diff = WritingPendingDiff(
        id: 'd1',
        relativePath: '正文/奈落/04_待审Diff.md',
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
              snapshot: snap,
              stageMode: WritingStageMode.writer,
              activeDocPath: '正文/奈落/01_归档.md',
              activeDocLines: const ['# 第一章 归档', '', '极短的一句。'],
              proposals: [diff],
              splitViewEnabled: true,
              chapterActivities: const {
                '正文/奈落/02_写作中.md': WritingChapterActivity.writing,
                '正文/奈落/05_刚完成.md': WritingChapterActivity.completed,
              },
            ),
            actions: _noopActions(
              onSetSplitViewEnabled: (v) => splitToggled = v,
              onOpenStyleInstructions: () => styleOpened = true,
              onCreateFreeItem: (_) {},
            ),
          ),
        ),
      );

      // 顶栏已去除第 3 个常驻「修订 Diff」Tab，保留双态 + 一键分屏
      expect(find.text('修订 Diff'), findsNothing);
      expect(find.byKey(const Key('writing-split-stage')), findsOneWidget);
      final splitButton = find.byKey(const Key('writing-split-toggle-btn'));
      final glyph = find.descendant(
        of: splitButton,
        matching: find.byType(UiGlyph),
      );
      expect(tester.widget<UiGlyph>(glyph).path, WritingGlyphs.split);
      expect(
        find.descendant(
          of: splitButton,
          matching: find.byType(AnimatedContainer),
        ),
        findsNothing,
      );

      // #3 编排器完整展示主笔/资料员名称与资料员思考档位（低）
      expect(find.text('Claude Opus 4.6'), findsOneWidget);
      expect(find.text('Gemini 2.5 Flash'), findsOneWidget);
      expect(
        find.byKey(const Key('writing-orchestrator-archivist-effort')),
        findsOneWidget,
      );

      // #1 左侧稿纸中的极短段落强制贴左，不居中飘浮
      final docHeaderRect = tester.getRect(
        find.descendant(
          of: find.byType(WritingDocumentStage),
          matching: find.text('正文/奈落/01_归档.md'),
        ),
      );
      final shortParaRect = tester.getRect(find.text('极短的一句。'));
      expect((shortParaRect.left - docHeaderRect.left).abs(), lessThan(4.0));

      // 已归档章无需状态图标
      expect(
        find.byKey(const Key('writing-ch-status-writing-02')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('writing-ch-status-diff-04')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('writing-ch-status-completed-05')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('writing-ch-status-error-06')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('writing-ch-status-unindexed-07')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('writing-ch-status-completed-01')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('writing-ch-status-unindexed-01')),
        findsNothing,
      );

      expect(find.byKey(const Key('writing-review')), findsOneWidget);
      expect(find.textContaining('首轮已注入'), findsNothing);

      // 分屏按钮、文风偏好入口与自由资料区「新建」按钮响应正常
      await tester.tap(splitButton);
      expect(splitToggled, isFalse);
      await tester.tap(find.byKey(const Key('writing-style-btn')));
      expect(styleOpened, isTrue);
      expect(find.byKey(const Key('writing-free-add-btn')), findsOneWidget);

      // 新会话可直接写作，不预设简报。
      await tester.pumpWidget(
        _host(
          WritingStudioView(
            data: _sampleData(
              activeProject: sampleProject,
              snapshot: snap,
              stageMode: WritingStageMode.writer,
            ),
            actions: _noopActions(),
          ),
        ),
      );
      expect(find.byKey(const Key('writing-handoff-brief-btn')), findsNothing);
      expect(find.byKey(const Key('writing-welcome-ridge')), findsOneWidget);
    },
  );

  testWidgets('主笔上下文向上浮窗、欢迎卡标题及引擎方正切换条回归检查', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('writing-usage-shot'),
        child: _host(
          WritingStudioView(
            data: _sampleData(
              activeProject: sampleProject,
              snapshot: sampleSnapshot,
              stageMode: WritingStageMode.writer,
            ),
            actions: _noopActions(onSetEngineMode: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // #4 欢迎卡主标题避免与「全自动直写」撞词
    expect(find.text('专注叙事与落笔'), findsNothing);
    expect(find.byKey(const Key('writing-welcome-title')), findsOneWidget);
    expect(find.text('主笔直写，专注叙事'), findsNothing);

    // #5 左上角 Pi/NAI 切换条采用方正 8px 圆角
    final pill = tester.widget<Container>(
      find.byKey(const Key('writing-engine-switch-pill')),
    );
    final pillDeco = pill.decoration! as BoxDecoration;
    expect(pillDeco.borderRadius, BorderRadius.circular(8));

    // 圆环独占一个点击区，具体用量留在悬停提示和浮窗。
    final triggerFinder = find.byKey(const Key('writing-context-trigger'));
    expect(triggerFinder, findsOneWidget);
    final triggerRect = tester.getRect(triggerFinder);
    expect(triggerRect.size, const Size.square(32));
    expect(
      find.descendant(of: triggerFinder, matching: find.byType(Text)),
      findsNothing,
    );
    final ring = find.descendant(
      of: triggerFinder,
      matching: find.byType(CustomPaint),
    );
    expect(tester.getSize(ring), const Size.square(15));

    await tester.tap(triggerFinder);
    await tester.pumpAndSettle();

    final popoverFinder = find.byKey(const Key('writing-context-popover'));
    expect(popoverFinder, findsOneWidget);
    final popoverRect = tester.getRect(popoverFinder);
    await captureUiuxRegion(
      tester,
      find.byKey(const Key('writing-usage-shot')),
      'rc6-writing-context',
      popoverRect.inflate(16),
    );
    expect(popoverRect.bottom, lessThanOrEqualTo(triggerRect.top));

    expect(popoverRect.width, 296);
    expect(find.byKey(const Key('writing-handoff')), findsNothing);
    expect(find.byKey(const Key('writing-new-session-btn')), findsOneWidget);
    final fill = find.descendant(
      of: find.descendant(
        of: popoverFinder,
        matching: find.byType(FractionallySizedBox),
      ),
      matching: find.byType(ColoredBox),
    );
    expect(tester.getSize(fill).height, 6);
    expect(tester.getSize(fill).width, closeTo(264 * 28400 / 1000000, .01));
    expect(find.text('当前上下文 · 估算'), findsNothing);
    expect(find.text('系统指令'), findsNothing);
    for (final label in const [
      '上下文',
      '估算',
      '2.8%',
      '28.4k / 1M',
      '剩余 971,600 tokens',
      '自动压缩',
      '立即压缩',
    ]) {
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

  testWidgets('编排弹层使用英文思考档位、保留超 4 档全部选项并自动加宽', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);

    const manyEfforts = [
      'none',
      'minimal',
      'low',
      'medium',
      'high',
      'xhigh',
      'max',
    ];
    final data = _sampleData(
      activeProject: sampleProject,
      snapshot: sampleSnapshot,
      availableModels: const [
        WritingModelChoice(
          providerId: 'opencode_go',
          providerName: 'OpenCode Go',
          modelId: 'deepseek-v4.1-flash',
          label: 'DeepSeek V4.1 Flash',
          efforts: manyEfforts,
          vision: true,
        ),
      ],
      resolvedWriterProviderId: 'opencode_go',
      resolvedWriterModelId: 'deepseek-v4.1-flash',
      resolvedWriterEffort: 'max',
    );

    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('orchestrator-shot'),
        child: _host(WritingStudioView(data: data, actions: _noopActions())),
      ),
    );
    await tester.pumpAndSettle();

    // 顶栏显示英文 Max 而非中文「极高」
    expect(find.text('Max'), findsOneWidget);
    expect(find.text('极高'), findsNothing);

    await tester.tap(find.byKey(const Key('writing-orchestrator-trigger')));
    await tester.pumpAndSettle();

    final pop = find.byKey(const Key('writing-orchestrator-popover'));
    expect(pop, findsOneWidget);
    final trigger = find.byKey(const Key('writing-orchestrator-trigger'));
    expect(tester.getCenter(pop).dx, closeTo(tester.getCenter(trigger).dx, 1));
    expect(tester.getSize(pop).width, greaterThan(384.0));
    await captureUiuxRegion(
      tester,
      find.byKey(const Key('orchestrator-shot')),
      'writing-centered',
      Offset.zero & tester.view.physicalSize,
    );
    expect(find.textContaining('始终保留历史思维链'), findsNothing);
    expect(find.text('OpenCode Go'), findsOneWidget);

    final writerCard = find.byKey(
      const Key('writing-orchestrator-writer-card'),
    );
    for (final label in const [
      'Off',
      'Minimal',
      'Low',
      'Medium',
      'High',
      'XHigh',
      'Max',
    ]) {
      expect(
        find.descendant(of: writerCard, matching: find.text(label)),
        findsOneWidget,
      );
    }
  });

  testWidgets('工作过程默认显示摘要，展开思考可查看模型返回的原文', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    addTearDown(tester.view.reset);

    final turn = WritingChatTurn(
      id: 'timeline-turn-1',
      userText: '核对夜市场景并补索引',
      thinking: '先核对大纲坐标，再校验第三章暗门。',
      assistantText: '已经完成核对与索引补写。',
      createdAt: DateTime(2026, 12, 13, 23, 20),
      toolSteps: const [
        WritingToolStep(
          toolName: 'novel_read_lines',
          detail: '大纲/长晴.md:1-68',
          done: true,
        ),
        WritingToolStep(
          toolName: 'novel_read_lines',
          detail: '世界图鉴/长晴.md',
          done: true,
          error: 'file_not_found',
        ),
      ],
    );

    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            writerTurns: [turn],
          ),
          actions: _noopActions(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('思考过程'), findsOneWidget);
    expect(find.textContaining('默认保留历史思维链'), findsNothing);
    expect(find.text('先核对大纲坐标，再校验第三章暗门。'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is SelectableText && w.data == '先核对大纲坐标，再校验第三章暗门。',
      ),
      findsNothing,
    );
    expect(find.text('工作过程'), findsOneWidget);

    await tester.tap(find.byKey(const Key('writing-thinking-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('先核对大纲坐标，再校验第三章暗门。'), findsOneWidget);

    await tester.tap(find.byKey(const Key('writing-thinking-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('先核对大纲坐标，再校验第三章暗门。'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is SelectableText && w.data == '先核对大纲坐标，再校验第三章暗门。',
      ),
      findsNothing,
    );
  });

  testWidgets('输入框支持粘贴图片/文档、渲染蓝色类型标记并对齐 14.5px 字号与 760px 中轴', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 960);
    addTearDown(tester.view.reset);

    final pngBytes = Uint8List.fromList(const [
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0x00,
      0x00,
      0x00,
      0x0D,
      0x49,
      0x48,
      0x44,
      0x52,
      0x00,
      0x00,
      0x00,
      0x01,
      0x00,
      0x00,
      0x00,
      0x01,
      0x08,
      0x06,
      0x00,
      0x00,
      0x00,
      0x1F,
      0x15,
      0xC4,
      0x89,
      0x00,
      0x00,
      0x00,
      0x0A,
      0x49,
      0x44,
      0x41,
      0x54,
      0x78,
      0x9C,
      0x63,
      0x00,
      0x01,
      0x00,
      0x00,
      0x05,
      0x00,
      0x01,
      0x0D,
      0x0A,
      0x2D,
      0xB4,
      0x00,
      0x00,
      0x00,
      0x00,
      0x49,
      0x45,
      0x4E,
      0x44,
      0xAE,
      0x42,
      0x60,
      0x82,
    ]);
    var pasteStep = 0;
    List<WritingAttachment>? sentFiles;

    await tester.pumpWidget(
      _host(
        WritingStudioView(
          data: _sampleData(
            activeProject: sampleProject,
            snapshot: sampleSnapshot,
            vision: true,
          ),
          actions: _noopActions(
            onPickAttachments: () async => const [],
            onPasteAttachments: () async {
              pasteStep++;
              if (pasteStep == 1) {
                return (
                  attachments: [
                    WritingAttachment.image(
                      'clipboard.png',
                      pngBytes,
                      'image/png',
                    ),
                    const WritingAttachment.document('设定补充.md', '# 夜市规则'),
                  ],
                  text: null,
                );
              }
              return (attachments: const <WritingAttachment>[], text: '粘贴纯文本');
            },
            onSendFiles: (files) => sentFiles = files,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 验证大屏输入框宽度为 760 且字号 14.5、maxLines 8、保留 minLines 2
    final composerRect = tester.getRect(
      find.byKey(const Key('writing-scheme-c-composer')),
    );
    expect(composerRect.width, closeTo(760.0, 2.0));
    final field = tester.widget<TextField>(
      find.byKey(const Key('writing-composer-input')),
    );
    expect(field.style?.fontSize, 14.5);
    expect(field.decoration?.hintStyle?.fontSize, 14.5);
    expect(field.minLines, 2);
    expect(field.maxLines, 8);

    // 通过 + 菜单「粘贴剪贴板」挂入图片与 Markdown 文档
    await tester.tap(find.byKey(const Key('writing-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-add-paste')));
    await tester.pumpAndSettle();

    expect(find.text('clipboard.png'), findsOneWidget);
    expect(find.text('设定补充.md'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('writing-file-badge-0')),
        matching: find.text('PNG'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('writing-file-badge-1')),
        matching: find.text('MD'),
      ),
      findsOneWidget,
    );

    // 再次粘贴纯文本应落入输入框正文
    await tester.tap(find.byKey(const Key('writing-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writing-add-paste')));
    await tester.pumpAndSettle();
    expect(field.controller?.text, '粘贴纯文本');

    // 发送带附件消息
    await tester.tap(find.byKey(const Key('writing-send-btn')));
    await tester.pumpAndSettle();
    expect(sentFiles?.length, 2);
  });
}
