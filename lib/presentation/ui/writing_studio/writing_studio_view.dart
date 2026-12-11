import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import '../text_studio/text_studio_composer_fx.dart';
import '../text_studio/text_studio_markdown.dart';
import 'writing_document_stage.dart';
import 'writing_orchestrator_popover.dart';
import 'writing_studio_contract.dart';
import 'writing_studio_icons.dart';
import 'writing_studio_v2_widgets.dart';

/// 写作工坊纯 UI 主视图（严禁直接 import Riverpod / providers）：
/// - 左侧：可拖拽目录树（项目切换、系列世界切换、核心档案与 note.md 5000 字容量条、按卷折叠正文、底部校验/导出）；
/// - 中央：主笔创作流（恒定保留历史思维链，无开关） / 稿纸正文（#2 无框原地行编辑） / 修订 Diff 审批；
///   底部方案 C 磨砂悬浮输入栏（无上方快捷胶囊条，左下上下文与右下写入权限均为 #1/#3 无胶囊纯图标+文字）；
/// - 顶栏：方案 C「极简书签叠层」编排器 + 右侧暖棕常驻资料员抽屉开关（单主笔模式自动淡出隐藏）。
class WritingStudioView extends StatefulWidget {
  const WritingStudioView({
    super.key,
    required this.data,
    required this.actions,
  });

  final WritingStudioViewData data;
  final WritingStudioActions actions;

  @override
  State<WritingStudioView> createState() => _WritingStudioViewState();
}

class _WritingStudioViewState extends State<WritingStudioView> {
  final TextEditingController _composerCtrl = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ScrollController _writerScrollCtrl = ScrollController();
  final GlobalKey _contextTriggerKey = GlobalKey();
  OverlayEntry? _contextPopoverEntry;

  bool _sidebarOpen = true;
  double _sidebarWidth = 248;
  bool _docEditing = false;
  double? _draggingSplitRatio;
  final List<WritingQuoteRef> _pendingQuotes = [];
  final Set<String> _collapsedParts = {};
  final Set<String> _expandedThinkingIds = {};
  final Set<String> _expandedPrepIds = {};

  @override
  void didUpdateWidget(covariant WritingStudioView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.data.splitViewEnabled &&
        oldWidget.data.stageMode != widget.data.stageMode &&
        widget.data.stageMode != WritingStageMode.document) {
      _docEditing = false;
    }
    if (oldWidget.data.activeDocPath != widget.data.activeDocPath) {
      _docEditing = false;
    }
    if (widget.data.autoEnterDocEditSeq != oldWidget.data.autoEnterDocEditSeq) {
      _docEditing = true;
    }
    if (widget.data.writerTurns.length > oldWidget.data.writerTurns.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_writerScrollCtrl.hasClients) {
          _writerScrollCtrl.animateTo(
            _writerScrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _closeContextPopover();
    _composerCtrl.dispose();
    _composerFocus.dispose();
    _writerScrollCtrl.dispose();
    super.dispose();
  }

  void _closeContextPopover() {
    _contextPopoverEntry?.remove();
    _contextPopoverEntry = null;
  }

  void _submitWriterPrompt() {
    final text = _composerCtrl.text.trim();
    if ((text.isEmpty && _pendingQuotes.isEmpty) || widget.data.writerRunning) {
      return;
    }
    final buf = StringBuffer();
    for (final q in _pendingQuotes) {
      buf.writeln('> [引用 ${q.displayRef}]');
      for (final line in q.snippet.split('\n')) {
        buf.writeln('> $line');
      }
      buf.writeln();
    }
    buf.write(text.isEmpty ? '请参考以上引用片段继续推进或给出修改建议。' : text);
    _composerCtrl.clear();
    _pendingQuotes.clear();
    widget.actions.onSendWriterMessage(buf.toString().trim());
    setState(() {});
  }

  void _handleQuoteSelection(WritingQuoteRef ref) {
    setState(() {
      _pendingQuotes.add(ref);
    });
    if (!widget.data.splitViewEnabled &&
        widget.data.stageMode != WritingStageMode.writer) {
      widget.actions.onSetStageMode(WritingStageMode.writer);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _composerFocus.requestFocus();
    });
  }

  List<WritingFreeNode> _effectiveFreeNodes(
    WritingWorkspaceSnapshot? snap,
    WritingProjectEntry project,
  ) {
    if (snap == null) return const [];
    if (snap.freeNodes.isNotEmpty) return snap.freeNodes;
    // 兼容仅构造了旧快照字段的测试/调用方
    final fallback = <WritingFreeNode>[];
    if (snap.worlds.length > 1) {
      fallback.add(
        WritingFreeNode(
          id: 'fallback_books',
          kind: WritingFreeNodeKind.folder,
          label: '世界作品',
          expanded: true,
          badgeText: '${snap.worlds.length}',
          children: [
            for (final w in snap.worlds)
              WritingFreeNode(
                id: 'fallback_book_$w',
                kind: WritingFreeNodeKind.book,
                label: w,
                bookKey: w,
              ),
          ],
        ),
      );
    }
    if (snap.personaPath != null) {
      fallback.add(
        WritingFreeNode(
          id: 'fallback_persona',
          kind: WritingFreeNodeKind.doc,
          label: snap.personaPath!,
          relativePath: snap.personaPath,
          wordCount: snap.personaCharCount,
        ),
      );
    }
    if (snap.notePath != null) {
      fallback.add(
        WritingFreeNode(
          id: 'fallback_note',
          kind: WritingFreeNodeKind.scratchpad,
          label: '草稿纸 ${snap.notePath!}',
          relativePath: snap.notePath,
          wordLimit: project.noteLimit,
          wordCount: snap.noteCharCount,
        ),
      );
    }
    if (snap.outlinePath != null) {
      fallback.add(
        WritingFreeNode(
          id: 'fallback_outline',
          kind: WritingFreeNodeKind.doc,
          label: '大纲',
          relativePath: snap.outlinePath,
        ),
      );
    }
    if (snap.indexPath != null) {
      fallback.add(
        WritingFreeNode(
          id: 'fallback_index',
          kind: WritingFreeNodeKind.indexDoc,
          label: '资料索引',
          relativePath: snap.indexPath,
          badgeText: snap.indexCoverageLabel,
        ),
      );
    }
    return fallback;
  }

  void _insertMention(String token) {
    final cur = _composerCtrl.text;
    final spacer = cur.isEmpty || cur.endsWith(' ') || cur.endsWith('\n')
        ? ''
        : ' ';
    final next = '$cur$spacer$token ';
    _composerCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _composerFocus.requestFocus();
    setState(() {});
  }

  void _toggleContextPopover(BuildContext context) {
    if (_contextPopoverEntry != null) {
      _closeContextPopover();
      return;
    }
    final box =
        _contextTriggerKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayState = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlayState.context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || overlayBox == null) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final triggerRect = topLeft & box.size;
    final screen = overlayBox.size;
    final d = widget.data;
    final snap = d.snapshot;

    // 估算四项已用占比并确保总和与 writerContextTokens 一致
    final total = math.max(0, d.writerContextTokens);
    final window = math.max(1, d.writerContextWindow);
    final remaining = math.max(0, window - total);

    int systemTok = 0;
    int prepTok = 0;
    int thinkingTok = 0;
    int dialogTok = 0;
    if (total > 0) {
      final rawThinkingChars = d.writerTurns.fold<int>(
        0,
        (sum, t) => sum + t.thinking.length,
      );
      final rawPrepChars =
          (snap?.noteCharCount ?? 0) +
          d.writerTurns.fold<int>(
            0,
            (sum, t) => sum + (t.prepSummary?.length ?? 0),
          );
      systemTok = math.min(total, math.max(400, (total * 0.14).round()));
      final afterSys = math.max(0, total - systemTok);
      thinkingTok = math.min(afterSys, (rawThinkingChars * 0.55).round());
      final afterThink = math.max(0, afterSys - thinkingTok);
      prepTok = math.min(afterThink, (rawPrepChars * 0.55).round());
      dialogTok = math.max(0, afterThink - prepTok);
    }

    const popoverWidth = 224.0;
    final left = triggerRect.left
        .clamp(10.0, math.max(10.0, screen.width - popoverWidth - 10.0))
        .toDouble();
    final bottomOffset = screen.height - triggerRect.top + 8.0;

    _contextPopoverEntry = OverlayEntry(
      builder: (_) => _WritingContextUpwardPopover(
        left: left,
        bottom: bottomOffset,
        width: popoverWidth,
        totalTokens: total,
        windowTokens: window,
        systemTokens: systemTok,
        prepTokens: prepTok,
        thinkingTokens: thinkingTok,
        dialogTokens: dialogTok,
        remainingTokens: remaining,
        onDismiss: _closeContextPopover,
      ),
    );
    overlayState.insert(_contextPopoverEntry!);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final d = widget.data;

    if (!d.loaded && d.loading) {
      return ColoredBox(
        color: c.page,
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (d.activeProject == null) {
      return ColoredBox(
        color: c.page,
        child: _buildEmptyOnboarding(context),
      );
    }

    return ColoredBox(
      color: c.page,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_sidebarOpen) ...[
            SizedBox(
              width: _sidebarWidth,
              child: _buildLeftTree(context),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.resizeColumn,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (details) {
                  setState(() {
                    _sidebarWidth = (_sidebarWidth + details.delta.dx).clamp(
                      210.0,
                      340.0,
                    );
                  });
                },
                child: Container(
                  width: 4,
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: c.border, width: 1),
                    ),
                  ),
                ),
              ),
            ),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildCenterTopbar(context),
                Expanded(child: _buildCenterBody(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ──────────────────────── 空状态引导页 ────────────────────────

  Widget _buildEmptyOnboarding(BuildContext context) {
    final c = context.ui;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);

    return Column(
      children: [
        Container(
          width: double.infinity,
          height: 46,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: WindowHeaderDragSurface(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  if (widget.actions.onSetEngineMode != null)
                    SizedBox(
                      width: 212,
                      child: WritingEngineSwitchPill(
                        mode: widget.data.engineMode,
                        onSelect: widget.actions.onSetEngineMode!,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Container(
                key: const Key('writing-empty-onboarding'),
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: WritingArchivistPalette.soft(c),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: WritingArchivistPalette.border(c),
                      ),
                    ),
                    child: WritingWriterIcon(
                      size: 18,
                      color: archAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '写作工坊',
                          style: UiText.sans(
                            17,
                            weight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        Text(
                          '主笔专注创作 · 资料员常驻建索引 · 纯本地 Markdown 零锁死',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(12, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.page,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.border),
                ),
                child: Text(
                  '可以直接挂载你电脑上已有的 Markdown 写作目录（如单书目录或含「正文 / 大纲 / 资料」的系列多世界工作区），启动器不会往你的书稿目录写入任何多余配置或污染 Git 仓库；也可以新建标准项目一键落盘。',
                  style: UiText.sans(12.5, color: c.muted).copyWith(height: 1.65),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('writing-mount-folder-btn'),
                      onPressed: widget.actions.onMountFolder,
                      style: FilledButton.styleFrom(
                        backgroundColor: c.ink,
                        foregroundColor: c.bg,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      icon: const Icon(Icons.folder_open_rounded, size: 17),
                      label: Text(
                        '挂载本地写作文件夹',
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w600,
                          color: c.bg,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('writing-create-project-btn'),
                      onPressed: widget.actions.onCreateProject,
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: WritingArchivistPalette.border(c)),
                        backgroundColor: WritingArchivistPalette.soft(c),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      icon: Icon(
                        Icons.add_rounded,
                        size: 17,
                        color: archText,
                      ),
                      label: Text(
                        '新建写作项目',
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w600,
                          color: archText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
        ),
      ],
    );
  }

  // ──────────────────────── 左侧项目 / 档案 / 章节目录树 ────────────────────────

  Widget _buildLeftTree(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final project = d.activeProject!;
    final snap = d.snapshot;
    final archAccent = WritingArchivistPalette.accent(c);
    final freeNodes = _effectiveFreeNodes(snap, project);
    final docVisible =
        d.stageMode == WritingStageMode.document || d.splitViewEnabled;

    return ColoredBox(
      color: c.dark ? const Color(0xFF111111) : c.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 46px 顶栏（对齐中栏 1px 细线）：固定 `[ Pi 写作 | NAI 续写 ]` 切换胶囊
          if (widget.actions.onSetEngineMode != null)
            Container(
              height: 46,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: WindowHeaderDragSurface(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child: WritingEngineSwitchPill(
                      mode: d.engineMode,
                      onSelect: widget.actions.onSetEngineMode!,
                    ),
                  ),
                ),
              ),
            ),

          // 项目下拉选择器
          Container(
            height: widget.actions.onSetEngineMode != null ? 40 : 46,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: WindowHeaderDragSurface(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                Expanded(
                  child: PopupMenuButton<String>(
                    tooltip: '切换或管理写作项目',
                    color: c.panel,
                    offset: const Offset(0, 38),
                    onSelected: (value) {
                      if (value == '__mount__') {
                        widget.actions.onMountFolder();
                      } else if (value == '__create__') {
                        widget.actions.onCreateProject();
                      } else if (value == '__unlink__') {
                        widget.actions.onUnlinkProject(project.id);
                      } else {
                        widget.actions.onSelectProject(value);
                      }
                    },
                    itemBuilder: (ctx) => [
                      for (final p in d.projects)
                        PopupMenuItem<String>(
                          value: p.id,
                          child: Row(
                            children: [
                              Icon(
                                p.id == project.id
                                    ? Icons.check_rounded
                                    : Icons.book_outlined,
                                size: 15,
                                color: p.id == project.id ? archAccent : c.muted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(12.5, color: c.ink),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const PopupMenuDivider(),
                      PopupMenuItem<String>(
                        value: '__mount__',
                        child: Row(
                          children: [
                            Icon(Icons.folder_open_rounded, size: 15, color: c.muted),
                            const SizedBox(width: 8),
                            Text('挂载本地写作文件夹…', style: UiText.sans(12.5, color: c.ink)),
                          ],
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: '__create__',
                        child: Row(
                          children: [
                            Icon(Icons.add_rounded, size: 15, color: c.muted),
                            const SizedBox(width: 8),
                            Text('新建写作项目…', style: UiText.sans(12.5, color: c.ink)),
                          ],
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: '__unlink__',
                        child: Row(
                          children: [
                            Icon(Icons.link_off_rounded, size: 15, color: c.error),
                            const SizedBox(width: 8),
                            Text('移出列表（保留原文件）', style: UiText.sans(12, color: c.error)),
                          ],
                        ),
                      ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          WritingArchivistIcon(
                            size: 14.5,
                            color: archAccent,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              project.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                13,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.unfold_more_rounded,
                            size: 15,
                            color: c.faint,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '刷新本地目录',
                  onPressed: widget.actions.onRefreshWorkspace,
                  icon: Icon(Icons.refresh_rounded, size: 15, color: c.muted),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                ),
              ],
            ),
          ),
        ),
      ),

          // 自由资料区 + 正文区（写作工坊 2.0 统一结构）
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
              children: [
                Row(
                  children: [
                    const Expanded(child: _SectionHeader(label: '自由资料区')),
                    if (widget.actions.onCreateFreeItem != null)
                      PopupMenuButton<WritingFreeNodeKind>(
                        key: const Key('writing-free-add-btn'),
                        tooltip: '在自由资料区新建分组或组件',
                        color: c.panel,
                        offset: const Offset(0, 26),
                        onSelected: widget.actions.onCreateFreeItem!,
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: WritingFreeNodeKind.folder,
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(
                                  Icons.create_new_folder_outlined,
                                  size: 14.5,
                                  color: c.muted,
                                ),
                                Text(
                                  '新建分组（可折叠）',
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: WritingFreeNodeKind.doc,
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(
                                  Icons.description_outlined,
                                  size: 14.5,
                                  color: c.muted,
                                ),
                                Text(
                                  '新建文档（.md / .txt）',
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: WritingFreeNodeKind.indexDoc,
                            child: Row(
                              spacing: 8,
                              children: [
                                WritingArchivistIcon(
                                  size: 14.5,
                                  color: archAccent,
                                ),
                                Text(
                                  '新建资料索引（资料员可写）',
                                  style: UiText.sans(
                                    12,
                                    color: WritingArchivistPalette.text(c),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: WritingFreeNodeKind.scratchpad,
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(
                                  Icons.sticky_note_2_outlined,
                                  size: 14.5,
                                  color: c.muted,
                                ),
                                Text(
                                  '新建草稿纸（带字数上限）',
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: WritingFreeNodeKind.book,
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(
                                  Icons.auto_stories_outlined,
                                  size: 14.5,
                                  color: archAccent,
                                ),
                                Text(
                                  '新建作品 / 卷册（切换正文）',
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 2,
                            children: [
                              Icon(Icons.add_rounded, size: 13.5, color: c.muted),
                              Text('新建', style: UiText.sans(11, color: c.muted)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                WritingFreeAreaTree(
                  nodes: freeNodes,
                  activeDocPath: d.activeDocPath,
                  docViewVisible: docVisible,
                  activeWorld: d.activeWorld,
                  onOpenDocument: widget.actions.onOpenDocument,
                  onSelectBook: widget.actions.onSelectWorld,
                  onToggleFolder: widget.actions.onToggleFreeFolder,
                  onRenameNode: widget.actions.onRenameFreeNode,
                  onSetNodeKind: widget.actions.onSetFreeNodeKind,
                  onMoveNode: widget.actions.onMoveFreeNode,
                  onRemoveNode: widget.actions.onRemoveFreeNode,
                ),

                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _SectionHeader(
                        label: d.activeWorld.isNotEmpty &&
                                d.activeWorld != project.name
                            ? '正文 · ${d.activeWorld}（${snap?.chapters.length ?? 0}）'
                            : '正文卷章（${snap?.chapters.length ?? 0}）',
                      ),
                    ),
                    InkWell(
                      key: const Key('writing-new-chapter-btn'),
                      onTap: widget.actions.onCreateChapter,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          '+ 新章',
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ),
                    ),
                  ],
                ),
                if (snap == null || snap.chapters.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Text(
                      '暂无正文章节，可让主笔开写或点击「+ 新章」创建。',
                      style: UiText.sans(11.5, color: c.faint),
                    ),
                  )
                else
                  for (final part in snap.parts) ...[
                    if (snap.parts.length > 1)
                      _PartHeader(
                        title: part.title,
                        count: part.chapters.length,
                        collapsed: _collapsedParts.contains(part.title),
                        onTap: () => setState(() {
                          if (!_collapsedParts.remove(part.title)) {
                            _collapsedParts.add(part.title);
                          }
                        }),
                      ),
                    if (!_collapsedParts.contains(part.title))
                      for (final ch in part.chapters)
                        _ChapterTreeRow(
                          chapter: ch,
                          active:
                              d.activeDocPath == ch.relativePath && docVisible,
                          activity:
                              d.chapterActivities[ch.relativePath] ??
                              WritingChapterActivity.none,
                          hasPendingDiff:
                              d.pendingDiff?.relativePath == ch.relativePath,
                          onTapPendingDiff: () {
                            if (!d.splitViewEnabled &&
                                d.stageMode != WritingStageMode.writer) {
                              widget.actions.onSetStageMode(
                                WritingStageMode.writer,
                              );
                            }
                          },
                          onTap: () =>
                              widget.actions.onOpenDocument(ch.relativePath),
                        ),
                  ],
              ],
            ),
          ),

          // 底部汇总与工具按钮
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  children: [
                    Text(
                      '共 ${_formatWords(snap?.totalWords ?? 0)} 字',
                      style: UiText.mono(11, color: c.muted),
                    ),
                    const Spacer(),
                    Text(
                      '${snap?.chapters.length ?? 0} 章',
                      style: UiText.mono(11, color: c.faint),
                    ),
                  ],
                ),
                Row(
                  children: [
                    _FooterToolButton(
                      icon: Icons.book_outlined,
                      label: '导出成书',
                      onTap: widget.actions.onRunExport,
                    ),
                    const SizedBox(width: 6),
                    _FooterToolButton(
                      icon: Icons.folder_outlined,
                      label: '打开目录',
                      onTap: widget.actions.onOpenWorkspaceFolder,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ──────────────────────── 中央顶栏（46px） ────────────────────────

  Widget _buildCenterTopbar(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);
    final chromeReserve = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.reservedWidthOf(context)
        : 0.0;

    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: WindowHeaderDragSurface(
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12 + chromeReserve, 0),
          child: Row(
            children: [
          IconButton(
            tooltip: _sidebarOpen ? '收起目录树' : '展开目录树',
            onPressed: () => setState(() => _sidebarOpen = !_sidebarOpen),
            icon: Icon(
              _sidebarOpen
                  ? Icons.view_sidebar_outlined
                  : Icons.menu_open_rounded,
              size: 17,
              color: c.muted,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
          const SizedBox(width: 8),

          // 双态主舞台分段器（主笔写作 | 稿纸正文）+ 一键分屏按钮
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: c.dark ? const Color(0xFF151515) : c.control,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StageTab(
                  label: '主笔写作',
                  active: !d.splitViewEnabled &&
                      d.stageMode != WritingStageMode.document,
                  hasDot: d.pendingDiff != null,
                  onTap: () {
                    if (d.splitViewEnabled) {
                      widget.actions.onSetSplitViewEnabled?.call(false);
                    }
                    widget.actions.onSetStageMode(WritingStageMode.writer);
                  },
                ),
                _StageTab(
                  label: '稿纸正文',
                  active: !d.splitViewEnabled &&
                      d.stageMode == WritingStageMode.document,
                  onTap: () {
                    if (d.splitViewEnabled) {
                      widget.actions.onSetSplitViewEnabled?.call(false);
                    }
                    widget.actions.onSetStageMode(WritingStageMode.document);
                  },
                ),
              ],
            ),
          ),
          if (widget.actions.onSetSplitViewEnabled != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: d.splitViewEnabled ? '退出分屏' : '左稿纸 / 右主笔 一键分屏',
              child: InkWell(
                key: const Key('writing-split-toggle-btn'),
                onTap: () => widget.actions.onSetSplitViewEnabled!(
                  !d.splitViewEnabled,
                ),
                borderRadius: BorderRadius.circular(7),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: d.splitViewEnabled
                        ? c.selectedSegment
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: d.splitViewEnabled ? c.strong : c.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Icon(
                        Icons.vertical_split_outlined,
                        size: 13.5,
                        color: d.splitViewEnabled ? c.ink : c.muted,
                      ),
                      Text(
                        '分屏',
                        style: UiText.sans(
                          11.5,
                          weight: d.splitViewEnabled
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: d.splitViewEnabled ? c.ink : c.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(width: 10),
          Expanded(
            child: Text(
              (d.stageMode == WritingStageMode.document || d.splitViewEnabled) &&
                      d.activeDocPath != null
                  ? d.activeDocPath!
                  : (d.activeWorld.isNotEmpty &&
                            d.activeWorld != d.activeProject!.name
                        ? '${d.activeProject!.name} · ${d.activeWorld}'
                        : d.activeProject!.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12.5, weight: FontWeight.w500, color: c.ink),
            ),
          ),

          // 文档阅读上下文操作：#6 系统字体选择器 + 明确切换态「手改 / 编辑中 · 完成编辑」
          if ((d.stageMode == WritingStageMode.document ||
                  d.splitViewEnabled) &&
              d.activeDocPath != null) ...[
            _WritingFontPickerButton(
              currentFont: d.docFontFamily,
              systemFonts: d.availableSystemFonts,
              onSelect: (font) => widget.actions.onSetDocFontFamily?.call(font),
            ),
            const SizedBox(width: 6),
            _DocEditModeButton(
              editing: _docEditing,
              onTap: () => setState(() => _docEditing = !_docEditing),
            ),
            const SizedBox(width: 8),
          ],

          // #3 加宽编排器触发区：完整露出主笔/资料员模型全称与双方思考档位
          Flexible(
            flex: 3,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: WritingOrchestratorButton(data: d, actions: widget.actions),
            ),
          ),

          // 3.3 全局/本项目文风偏好入口
          if (widget.actions.onOpenStyleInstructions != null) ...[
            const SizedBox(width: 4),
            Tooltip(
              message: d.hasAnyStyleInstruction
                  ? '文风与写作偏好（已配置）'
                  : '配置全局与本项目文风指令',
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    key: const Key('writing-style-btn'),
                    onPressed: widget.actions.onOpenStyleInstructions,
                    icon: Icon(
                      Icons.tune_rounded,
                      size: 16,
                      color: d.hasAnyStyleInstruction ? c.ink : c.muted,
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                  ),
                  if (d.hasAnyStyleInstruction)
                    Positioned(
                      right: 4,
                      top: 4,
                      child: Container(
                        width: 5.5,
                        height: 5.5,
                        decoration: BoxDecoration(
                          color: archAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          if (d.stageMode != WritingStageMode.document ||
              d.splitViewEnabled) ...[
            const SizedBox(width: 2),
            Tooltip(
              message: '开启干净的新主笔会话（历史会话仍保留在本地）',
              child: IconButton(
                key: const Key('writing-new-session-btn'),
                onPressed: widget.actions.onStartNewWriterSession,
                icon: Icon(Icons.add_rounded, size: 17, color: c.muted),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ),
          ],

          // 右侧常驻资料员抽屉开关（单主笔模式自动隐藏）
          if (d.archivistEnabled) ...[
            const SizedBox(width: 4),
            InkWell(
              key: const Key('writing-archivist-dock-toggle'),
              onTap: widget.actions.onToggleArchivistDock,
              borderRadius: BorderRadius.circular(7),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: d.archivistDockOpen
                      ? WritingArchivistPalette.soft(c)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: d.archivistDockOpen
                        ? WritingArchivistPalette.border(c)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WritingArchivistIcon(
                      size: 14,
                      color: archAccent,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      d.archivistBusy ? '资料员检索中' : '资料员',
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w500,
                        color: d.archivistDockOpen ? archText : c.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
        ),
      ),
    );
  }

  // ──────────────────────── 中央主舞台切换 ────────────────────────

  Widget _buildCenterBody(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final docWidget = WritingDocumentStage(
      data: d,
      actions: widget.actions,
      editing: _docEditing,
      fontFamily: d.docFontFamily,
      onEditingChanged: (v) => setState(() => _docEditing = v),
      onReturnToWriter: () {
        if (d.splitViewEnabled) {
          _composerFocus.requestFocus();
        } else {
          widget.actions.onSetStageMode(WritingStageMode.writer);
        }
      },
      onQuoteSelection: _handleQuoteSelection,
    );

    if (d.splitViewEnabled) {
      return LayoutBuilder(
        key: const Key('writing-split-stage'),
        builder: (ctx, box) {
          final ratio = (_draggingSplitRatio ?? d.splitRatio).clamp(0.28, 0.72);
          final leftWidth = (box.maxWidth - 5) * ratio;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: leftWidth, child: docWidget),
              MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (details) {
                    if (box.maxWidth <= 10) return;
                    setState(() {
                      final cur = _draggingSplitRatio ?? d.splitRatio;
                      _draggingSplitRatio =
                          (cur + details.delta.dx / box.maxWidth)
                              .clamp(0.28, 0.72);
                    });
                  },
                  onHorizontalDragEnd: (_) {
                    final committed = _draggingSplitRatio;
                    if (committed != null) {
                      widget.actions.onSetSplitRatio?.call(committed);
                      setState(() => _draggingSplitRatio = null);
                    }
                  },
                  child: Container(
                    width: 5,
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: c.border, width: 1),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(child: _buildWriterStage(context)),
            ],
          );
        },
      );
    }

    if (d.stageMode == WritingStageMode.document) {
      return docWidget;
    }
    return _buildWriterStage(context);
  }

  // ──────────────────────── 中央主笔创作舞台 + 方案 C 磨砂输入栏 ────────────────────────

  Widget _buildWriterStage(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final hasStandaloneDiff =
        d.pendingDiff != null &&
        !d.writerTurns.any((t) => t.pendingDiffId == d.pendingDiff!.id);

    return Stack(
      children: [
        // 创作对话流（无文件树注入横幅；内联红绿修订 Diff 卡直接嵌在流中）
        Positioned.fill(
          child: (d.writerTurns.isEmpty && !hasStandaloneDiff)
              ? _buildWriterWelcome(context)
              : Scrollbar(
                  controller: _writerScrollCtrl,
                  child: ListView.builder(
                    controller: _writerScrollCtrl,
                    padding: const EdgeInsets.fromLTRB(28, 24, 28, 178),
                    itemCount:
                        d.writerTurns.length + (hasStandaloneDiff ? 1 : 0),
                    itemBuilder: (ctx, i) {
                      if (i < d.writerTurns.length) {
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 740),
                            child: _buildWriterTurn(ctx, d.writerTurns[i]),
                          ),
                        );
                      }
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 740),
                          child: WritingInlineDiffCard(
                            diff: d.pendingDiff!,
                            archivistEnabled: d.archivistEnabled,
                            autoIndexEnabled: d.autoIndexEnabled,
                            onApprove: widget.actions.onApprovePendingDiff,
                            onReject: widget.actions.onRejectPendingDiff,
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),

        // 顶部轻提示条（如撤销上一次写入）
        if (d.lastNotice != null && d.lastNotice!.isNotEmpty)
          Positioned(
            top: 10,
            left: 24,
            right: 24,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.card,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          d.lastNotice!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(11.5, color: c.muted),
                        ),
                      ),
                      if (d.canUndoWrite) ...[
                        const SizedBox(width: 10),
                        InkWell(
                          onTap: widget.actions.onUndoLastWrite,
                          child: Text(
                            '撤回写入',
                            style: UiText.sans(
                              11.5,
                              color: c.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),

        // 底部方案 C 磨砂悬浮主笔输入栏（绝无上方快捷胶囊条，且上下文/落盘权限完全无胶囊）
        Positioned(
          left: 24,
          right: 24,
          bottom: 18,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: _buildSchemeCFloatingComposer(context),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWriterWelcome(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final snap = d.snapshot;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 130, left: 24, right: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${d.activeProject!.name} · ${d.activeWorld}',
                style: UiText.sans(20, weight: FontWeight.w700, color: c.ink),
              ),
              const SizedBox(height: 6),
              Text(
                '已载入 ${snap?.chapters.length ?? 0} 章（${_formatWords(snap?.totalWords ?? 0)} 字）· 历史思维链默认持续保留',
                style: UiText.mono(11.5, color: c.faint),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Row(
                      children: [
                        WritingWriterIcon(
                          size: 14,
                          color: c.ink,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '专注叙事与落笔',
                          style: UiText.sans(
                            12.5,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '直接告诉我接下来要写的章节、切口或想讨论的剧情。新会话首轮会自动静默同步工作区文件树，开写时主笔按需切片备稿，不会吞读无关旧章污染上下文。',
                      style: UiText.sans(12, color: c.muted).copyWith(height: 1.6),
                    ),
                    if (d.archivistEnabled &&
                        (snap?.chapters.isNotEmpty ?? false) &&
                        widget.actions.onRequestHandoffBrief != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: InkWell(
                          key: const Key('writing-handoff-brief-btn'),
                          onTap: d.handoffBriefLoading
                              ? null
                              : widget.actions.onRequestHandoffBrief,
                          borderRadius: BorderRadius.circular(7),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: WritingArchivistPalette.soft(c),
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                color: WritingArchivistPalette.border(c),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 7,
                              children: [
                                if (d.handoffBriefLoading)
                                  SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.6,
                                      color: archAccent,
                                    ),
                                  )
                                else
                                  WritingArchivistIcon(
                                    size: 13.5,
                                    color: archAccent,
                                  ),
                                Text(
                                  d.handoffBriefLoading
                                      ? '资料员正在整理前情简报…'
                                      : '请资料员递交前情简报',
                                  style: UiText.sans(
                                    12,
                                    weight: FontWeight.w500,
                                    color: archText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (d.archivistEnabled) ...[
                      Divider(height: 12, color: c.border),
                      Row(
                        children: [
                          WritingArchivistIcon(
                            size: 14,
                            color: archAccent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '右侧常驻资料员已待命',
                            style: UiText.sans(
                              12.5,
                              weight: FontWeight.w600,
                              color: archText,
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: widget.actions.onOpenArchivistDock,
                            child: Text(
                              '打开右侧图书馆 ↗',
                              style: UiText.sans(11.5, color: archAccent),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWriterTurn(BuildContext context, WritingChatTurn turn) {
    final c = context.ui;
    final d = widget.data;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);
    final thinkingOpen = _expandedThinkingIds.contains(turn.id);
    final prepOpen = _expandedPrepIds.contains(turn.id);

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 用户输入
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 560),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: c.dark ? const Color(0xFF1E1E20) : c.control,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border),
              ),
              child: SelectableText(
                turn.userText,
                style: UiText.sans(13.5, color: c.ink).copyWith(height: 1.6),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // 切片备稿提示条
          if (turn.prepSummary != null && turn.prepSummary!.isNotEmpty) ...[
            InkWell(
              onTap: () => setState(() {
                if (!_expandedPrepIds.remove(turn.id)) {
                  _expandedPrepIds.add(turn.id);
                }
              }),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.layers_outlined, size: 13.5, color: c.faint),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        turn.prepSummary!,
                        style: UiText.mono(11, color: c.muted),
                      ),
                    ),
                    if (prepOpen) ...[
                      const SizedBox(width: 6),
                      Text('· 切片完成', style: UiText.mono(10.5, color: c.ok)),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],

          // 思考过程（默认恒定保留历史思维链，绝无开关按钮）
          if (turn.thinking.trim().isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () => setState(() {
                      if (!_expandedThinkingIds.remove(turn.id)) {
                        _expandedThinkingIds.add(turn.id);
                      }
                    }),
                    borderRadius: BorderRadius.circular(9),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.psychology_alt_outlined,
                            size: 14,
                            color: c.faint,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '思考过程 · 默认保留历史思维链',
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                          const Spacer(),
                          Icon(
                            thinkingOpen
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 15,
                            color: c.faint,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (thinkingOpen)
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: SelectableText(
                        turn.thinking.trim(),
                        style: UiText.sans(12, color: c.muted).copyWith(
                          height: 1.65,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          // 暖棕资料员回执卡（带可点击跳行 ↗ + 右侧完整对话跳转）
          for (final call in turn.archivistCalls)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: WritingArchivistPalette.bannerBg(c),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: WritingArchivistPalette.border(c)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      WritingArchivistIcon(
                        size: 14,
                        color: archAccent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        call.running
                            ? '资料员正在查阅图书馆索引…'
                            : '资料员回执 · 右侧常驻图书馆',
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: archText,
                        ),
                      ),
                      const Spacer(),
                      InkWell(
                        onTap: widget.actions.onOpenArchivistDock,
                        child: Text(
                          '在右侧查看完整对话 ↗',
                          style: UiText.sans(11, color: archAccent),
                        ),
                      ),
                    ],
                  ),
                  if (!call.running && call.reply.trim().isNotEmpty)
                    TextStudioMarkdown(
                      data: call.reply.trim(),
                      fontSize: 12.5,
                      lineHeight: 1.6,
                      textColor: c.ink,
                    ),
                  if (call.locations.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final loc in call.locations)
                          InkWell(
                            onTap: () => widget.actions.onJumpToLocation(loc),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: WritingArchivistPalette.soft(c),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: WritingArchivistPalette.border(c),
                                ),
                              ),
                              child: Text(
                                '${loc.displayRef} 跳行 ↗',
                                style: UiText.mono(10.5, color: archText),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),

          // 工具执行步骤摘要
          if (turn.toolSteps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in turn.toolSteps)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          s.failed
                              ? Icons.error_outline_rounded
                              : (s.done
                                    ? Icons.check_rounded
                                    : Icons.more_horiz_rounded),
                          size: 12.5,
                          color: s.failed
                              ? c.error
                              : (s.done ? c.ok : c.faint),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          s.label,
                          style: UiText.mono(11, color: c.faint),
                        ),
                      ],
                    ),
                ],
              ),
            ),

          // 主笔正文输出（复用 CJK 容错 Markdown 渲染，排版干净无裸星号）
          if (turn.assistantText.trim().isNotEmpty)
            TextStudioMarkdown(
              data: turn.assistantText.trim(),
              fontSize: 14.5,
              lineHeight: 1.85,
              textColor: c.ink,
            )
          else if (turn.streaming)
            Row(
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: c.muted,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '主笔正在构思与落笔…',
                  style: UiText.sans(12.5, color: c.faint),
                ),
              ],
            ),

          // 错误提示 + 一键重试
          if (turn.error != null && turn.error!.trim().isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: c.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.error.withValues(alpha: 0.32)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      turn.error!,
                      style: UiText.sans(12, color: c.error),
                    ),
                  ),
                  if (!d.writerRunning) ...[
                    const SizedBox(width: 10),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () =>
                          widget.actions.onSendWriterMessage(turn.userText),
                      child: Text(
                        '重试',
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: c.error,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

          // 嵌在主笔对话卡片里的小号红绿修订 Diff 审批卡
          if (turn.pendingDiffId != null &&
              d.pendingDiff != null &&
              d.pendingDiff!.id == turn.pendingDiffId)
            WritingInlineDiffCard(
              diff: d.pendingDiff!,
              archivistEnabled: d.archivistEnabled,
              autoIndexEnabled: d.autoIndexEnabled,
              onApprove: widget.actions.onApprovePendingDiff,
              onReject: widget.actions.onRejectPendingDiff,
            ),
        ],
      ),
    );
  }

  // ──────────────────────── 方案 C 磨砂悬浮输入栏（无胶囊 #1/#3） ────────────────────────

  Widget _buildSchemeCFloatingComposer(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final frosted = !reducedMotion;
    final canSend =
        (_composerCtrl.text.trim().isNotEmpty || _pendingQuotes.isNotEmpty) &&
        !d.writerRunning;

    final contentColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 可移除划选引用胶囊（由稿纸阅读态「引用给主笔」注入）
        if (_pendingQuotes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _pendingQuotes.length; i++)
                  Container(
                    key: Key('writing-composer-quote-$i'),
                    padding: const EdgeInsets.fromLTRB(8, 3, 5, 3),
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: c.strong),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        Icon(
                          Icons.format_quote_rounded,
                          size: 12.5,
                          color: WritingArchivistPalette.accent(c),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Text(
                            _pendingQuotes[i].displayRef,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.mono(10.5, color: c.ink),
                          ),
                        ),
                        InkWell(
                          onTap: () =>
                              setState(() => _pendingQuotes.removeAt(i)),
                          borderRadius: BorderRadius.circular(4),
                          child: Icon(
                            Icons.close_rounded,
                            size: 12.5,
                            color: c.faint,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

        // 上层：全宽纯无框透明输入区（显式使用 uiBareDecoration 关闭全局 filled 灰底）
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 5),
          child: Focus(
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
                  !HardwareKeyboard.instance.isShiftPressed) {
                _submitWriterPrompt();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              key: const Key('writing-composer-input'),
              controller: _composerCtrl,
              focusNode: _composerFocus,
              minLines: 2,
              maxLines: 5,
              onChanged: (_) => setState(() {}),
              style: UiText.sans(13.5, color: c.ink, height: 1.62),
              decoration: uiBareDecoration(
                hintText: d.archivistEnabled
                    ? '和主笔讨论剧情切口、节奏或直接下笔；需要查旧事时主笔会自动委托右侧资料员…'
                    : '和主笔讨论剧情切口、节奏或直接下笔（单主笔直管模式）…',
                hintStyle: UiText.sans(13.5, color: c.faint, height: 1.62),
              ),
            ),
          ),
        ),

        // 下层：左侧无胶囊上下文(#3)+@引用；右侧无胶囊落盘权限(#1)+纯白发送圆钮
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 10, 10),
          child: Row(
            children: [
              // #1 向上弹出 Harness 风格上下文构成浮窗触发器
              Container(
                key: _contextTriggerKey,
                child: _BorderlessActionChip(
                  key: const Key('writing-context-trigger'),
                  onTap: () => _toggleContextPopover(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ContextMicroRing(
                        fraction: d.writerContextWindow > 0
                            ? (d.writerContextTokens / d.writerContextWindow)
                                  .clamp(0.0, 1.0)
                            : 0.0,
                        color: c.muted,
                        trackColor: c.border,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${_formatTokens(d.writerContextTokens)} / ${_formatTokens(d.writerContextWindow)}',
                        style: UiText.mono(11, color: c.faint),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              // `@` 快捷插入引用
              PopupMenuButton<String>(
                tooltip: '插入文档引用',
                color: c.panel,
                onSelected: _insertMention,
                itemBuilder: (ctx) => [
                  if (d.activeDocPath != null)
                    PopupMenuItem(
                      value: '@${d.activeDocPath}',
                      child: Text(
                        '当前打开文档（${d.activeDocPath}）',
                        style: UiText.sans(12, color: c.ink),
                      ),
                    ),
                  if (d.snapshot?.notePath != null)
                    PopupMenuItem(
                      value: '@${d.snapshot!.notePath}',
                      child: Text(
                        '草稿纸 note.md',
                        style: UiText.sans(12, color: c.ink),
                      ),
                    ),
                  if (d.snapshot?.outlinePath != null)
                    PopupMenuItem(
                      value: '@${d.snapshot!.outlinePath}',
                      child: Text('当前大纲', style: UiText.sans(12, color: c.ink)),
                    ),
                  if (d.snapshot?.indexPath != null)
                    PopupMenuItem(
                      value: '@${d.snapshot!.indexPath}',
                      child: Text('资料索引', style: UiText.sans(12, color: c.ink)),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Icon(
                    Icons.alternate_email_rounded,
                    size: 15,
                    color: c.faint,
                  ),
                ),
              ),

              const Spacer(),

              // #1 无胶囊三档写入权限选择器（灰色图标 + 灰色文字 + 细小下箭头）
              PopupMenuButton<WritingWritePermission>(
                key: const Key('writing-permission-trigger'),
                tooltip: '选择主笔落盘写入权限',
                color: c.panel,
                offset: const Offset(0, -172),
                onSelected: widget.actions.onSetWritePermission,
                itemBuilder: (ctx) => [
                  _permMenuItem(
                    context,
                    WritingWritePermission.discuss,
                    Icons.chat_bubble_outline_rounded,
                    '只讨论（只读）',
                    '仅推敲剧情与查资料，物理拦截任何写文件操作',
                    d.writePermission == WritingWritePermission.discuss,
                  ),
                  _permMenuItem(
                    context,
                    WritingWritePermission.standard,
                    Icons.edit_note_rounded,
                    '常规写入（默认）',
                    '新章 / note / 大纲直写；改旧章先生成 Diff 审阅确认',
                    d.writePermission == WritingWritePermission.standard,
                  ),
                  _permMenuItem(
                    context,
                    WritingWritePermission.yolo,
                    Icons.bolt_rounded,
                    '全自动直写（YOLO）',
                    '新章与旧章均直接落盘（保留单步撤回快照）',
                    d.writePermission == WritingWritePermission.yolo,
                  ),
                ],
                child: _BorderlessHoverWrap(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _permIcon(d.writePermission),
                        size: 14,
                        color: d.writePermission == WritingWritePermission.yolo
                            ? c.amber
                            : c.faint,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _permLabel(d.writePermission),
                        style: UiText.sans(
                          12,
                          color:
                              d.writePermission == WritingWritePermission.yolo
                              ? c.amber
                              : c.muted,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 14,
                        color: c.faint,
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // 右端唯一高对比圆形发送/停止按钮（对齐互动冒险 32×32）
              InkWell(
                key: const Key('writing-send-btn'),
                onTap: d.writerRunning
                    ? widget.actions.onStopWriter
                    : (canSend ? _submitWriterPrompt : null),
                borderRadius: BorderRadius.circular(16),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: d.writerRunning
                        ? c.error
                        : (canSend ? c.ink : c.border),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    d.writerRunning
                        ? Icons.stop_rounded
                        : Icons.arrow_upward_rounded,
                    size: 16,
                    color: d.writerRunning
                        ? c.onError
                        : (canSend ? c.bg : c.faint),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return ListenableBuilder(
      listenable: _composerFocus,
      child: contentColumn,
      builder: (context, child) {
        final cardBorder = _composerFocus.hasFocus
            ? c.strong
            : TextStudioGlassStyle.rim(c);
        final innerWithTopHl = Stack(
          children: [
            child!,
            Positioned(
              top: 0,
              left: 10,
              right: 10,
              height: 1,
              child: IgnorePointer(
                child: ColoredBox(
                  color: TextStudioGlassStyle.topHighlight(c),
                ),
              ),
            ),
          ],
        );
        final body = frosted
            ? BackdropFilter(
                filter: buildTextStudioGlassFilter(
                  sigma: 20,
                  saturation: 1.52,
                ),
                child: innerWithTopHl,
              )
            : innerWithTopHl;

        return AnimatedContainer(
          key: const Key('writing-scheme-c-composer'),
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: TextStudioGlassStyle.composerFill(c, frosted: frosted),
            borderRadius: BorderRadius.circular(18),
            boxShadow: TextStudioGlassStyle.composerShadows(c),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cardBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: body,
        );
      },
    );
  }

  PopupMenuItem<WritingWritePermission> _permMenuItem(
    BuildContext context,
    WritingWritePermission value,
    IconData icon,
    String title,
    String subtitle,
    bool selected,
  ) {
    final c = context.ui;
    return PopupMenuItem<WritingWritePermission>(
      value: value,
      child: SizedBox(
        width: 276,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                icon,
                size: 15,
                color: selected ? c.ink : c.muted,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: UiText.sans(
                      12.5,
                      weight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: UiText.sans(11, color: c.faint).copyWith(height: 1.4),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_rounded, size: 15, color: c.ink),
          ],
        ),
      ),
    );
  }

  static IconData _permIcon(WritingWritePermission perm) => switch (perm) {
    WritingWritePermission.discuss => Icons.chat_bubble_outline_rounded,
    WritingWritePermission.standard => Icons.edit_note_rounded,
    WritingWritePermission.yolo => Icons.bolt_rounded,
  };

  static String _permLabel(WritingWritePermission perm) => switch (perm) {
    WritingWritePermission.discuss => '只讨论',
    WritingWritePermission.standard => '常规写入',
    WritingWritePermission.yolo => '全自动直写',
  };

  static String _formatTokens(int value) {
    if (value >= 1000000) {
      final m = value / 1000000;
      return m == m.roundToDouble()
          ? '${m.round()}M'
          : '${m.toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      final k = value / 1000;
      return k == k.roundToDouble()
          ? '${k.round()}k'
          : '${k.toStringAsFixed(1)}k';
    }
    return '$value';
  }

  static String _formatWords(int value) {
    if (value >= 10000) {
      return '${(value / 10000).toStringAsFixed(1)}万';
    }
    return '$value';
  }
}

// ──────────────────────── 细粒度纯 UI 辅助部件 ────────────────────────

class _DocEditModeButton extends StatelessWidget {
  const _DocEditModeButton({required this.editing, required this.onTap});

  final bool editing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);
    return InkWell(
      key: const Key('writing-doc-edit-toggle'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: editing ? WritingArchivistPalette.soft(c) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: editing ? WritingArchivistPalette.border(c) : c.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (editing) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: archAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '编辑中 · 完成编辑',
                style: UiText.sans(
                  11.5,
                  weight: FontWeight.w600,
                  color: archText,
                ),
              ),
            ] else ...[
              WritingWriterIcon(size: 12.5, color: c.muted),
              const SizedBox(width: 4),
              Text('手改', style: UiText.sans(11.5, color: c.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

/// #6 稿纸顶栏系统字体选择器（替代原先孤立的「宋体」按钮）：
/// 点击弹出带搜索过滤的浮层，首项「跟随默认字体」，下方完整列出本机已安装系统字体并支持实时字体预览。
class _WritingFontPickerButton extends StatefulWidget {
  const _WritingFontPickerButton({
    required this.currentFont,
    required this.systemFonts,
    required this.onSelect,
  });

  final String? currentFont;
  final List<String> systemFonts;
  final ValueChanged<String?> onSelect;

  @override
  State<_WritingFontPickerButton> createState() =>
      _WritingFontPickerButtonState();
}

class _WritingFontPickerButtonState extends State<_WritingFontPickerButton> {
  final _triggerKey = GlobalKey();
  OverlayEntry? _overlay;
  bool _hover = false;

  bool get _open => _overlay != null;

  @override
  void didUpdateWidget(covariant _WritingFontPickerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_overlay != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _overlay?.markNeedsBuild();
      });
    }
  }

  @override
  void dispose() {
    _close(notify: false);
    super.dispose();
  }

  void _close({bool notify = true}) {
    _overlay?.remove();
    _overlay = null;
    if (notify && mounted) setState(() {});
  }

  void _toggle() {
    if (_open) {
      _close();
      return;
    }
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    final anchorRect = (box != null && box.hasSize)
        ? (box.localToGlobal(Offset.zero) & box.size)
        : const Rect.fromLTWH(240, 44, 80, 26);
    final overlay = Overlay.of(context, rootOverlay: true);
    _overlay = OverlayEntry(
      builder: (_) => _WritingFontPickerOverlay(
        anchorRect: anchorRect,
        currentFont: widget.currentFont,
        systemFonts: widget.systemFonts,
        onSelect: (font) {
          widget.onSelect(font);
          _close();
        },
        onClose: _close,
      ),
    );
    overlay.insert(_overlay!);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final hasCustom =
        widget.currentFont != null && widget.currentFont!.trim().isNotEmpty;
    final label = hasCustom
        ? (widget.currentFont!.length > 10
              ? '${widget.currentFont!.substring(0, 9)}…'
              : widget.currentFont!)
        : '字体';
    return KeyedSubtree(
      key: _triggerKey,
      child: Tooltip(
        message: hasCustom ? '当前稿纸字体：${widget.currentFont}' : '选择系统已安装字体',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            key: const Key('writing-font-picker-btn'),
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: _open || _hover || hasCustom
                    ? c.hover
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _open || hasCustom ? c.border : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Aa',
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w600,
                      color: hasCustom ? c.ink : c.faint,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: UiText.sans(
                      11.5,
                      weight: hasCustom ? FontWeight.w600 : FontWeight.w400,
                      color: hasCustom ? c.ink : c.muted,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    _open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 13.5,
                    color: c.faint,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WritingFontPickerOverlay extends StatefulWidget {
  const _WritingFontPickerOverlay({
    required this.anchorRect,
    required this.currentFont,
    required this.systemFonts,
    required this.onSelect,
    required this.onClose,
  });

  final Rect anchorRect;
  final String? currentFont;
  final List<String> systemFonts;
  final ValueChanged<String?> onSelect;
  final VoidCallback onClose;

  @override
  State<_WritingFontPickerOverlay> createState() =>
      _WritingFontPickerOverlayState();
}

class _WritingFontPickerOverlayState extends State<_WritingFontPickerOverlay> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final screen = MediaQuery.sizeOf(context);
    const width = 264.0;
    final left = (widget.anchorRect.right - width)
        .clamp(12.0, math.max(12.0, screen.width - width - 12.0))
        .toDouble();
    final top = (widget.anchorRect.bottom + 6.0)
        .clamp(12.0, math.max(12.0, screen.height - 260.0))
        .toDouble();
    final maxH = math.max(220.0, math.min(390.0, screen.height - top - 16.0));
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = widget.systemFonts
        .where((f) => q.isEmpty || f.toLowerCase().contains(q))
        .toList();

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onClose,
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: width,
          child: Material(
            color: Colors.transparent,
            child: Container(
              key: const Key('writing-font-picker-popover'),
              height: maxH,
              decoration: BoxDecoration(
                color: c.panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: c.dark ? 0.5 : 0.16),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 搜索过滤框
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 14, color: c.faint),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              key: const Key('writing-font-search-input'),
                              controller: _searchCtrl,
                              onChanged: (_) => setState(() {}),
                              style: UiText.sans(12, color: c.ink),
                              decoration: uiBareDecoration(
                                hintText:
                                    '搜索系统已安装字体（${widget.systemFonts.length}）',
                                hintStyle: UiText.sans(11.5, color: c.faint),
                              ),
                            ),
                          ),
                          if (q.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                              child: Icon(
                                Icons.close_rounded,
                                size: 13,
                                color: c.faint,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 1, color: c.border),
                  // 虚拟化系统字体列表
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      itemCount: filtered.length + 1,
                      itemBuilder: (ctx, i) {
                        if (i == 0) {
                          final selected =
                              widget.currentFont == null ||
                              widget.currentFont!.isEmpty;
                          return _FontOptionRow(
                            label: '跟随全局默认字体',
                            previewFamily: null,
                            selected: selected,
                            onTap: () => widget.onSelect(null),
                          );
                        }
                        final font = filtered[i - 1];
                        return _FontOptionRow(
                          label: font,
                          previewFamily: font,
                          selected: widget.currentFont == font,
                          onTap: () => widget.onSelect(font),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FontOptionRow extends StatefulWidget {
  const _FontOptionRow({
    required this.label,
    required this.previewFamily,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? previewFamily;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_FontOptionRow> createState() => _FontOptionRowState();
}

class _FontOptionRowState extends State<_FontOptionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.selectedSegment
                : (_hover ? c.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12.5,
                    weight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                    color: widget.selected ? c.ink : c.muted,
                  ).copyWith(fontFamily: widget.previewFamily),
                ),
              ),
              if (widget.selected)
                Icon(Icons.check_rounded, size: 14, color: c.ink),
            ],
          ),
        ),
      ),
    );
  }
}

class _StageTab extends StatelessWidget {
  const _StageTab({
    required this.label,
    required this.active,
    required this.onTap,
    this.hasDot = false,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool hasDot;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? c.selectedSegment : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: UiText.sans(
                11.5,
                weight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? c.ink : c.muted,
              ),
            ),
            if (hasDot) ...[
              const SizedBox(width: 5),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: c.amber,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 5),
      child: Text(
        label,
        style: UiText.sans(11, weight: FontWeight.w600, color: c.faint),
      ),
    );
  }
}

class _PartHeader extends StatelessWidget {
  const _PartHeader({
    required this.title,
    required this.count,
    required this.collapsed,
    required this.onTap,
  });

  final String title;
  final int count;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 6, 4),
        child: Row(
          children: [
            Icon(
              collapsed
                  ? Icons.keyboard_arrow_right_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: c.faint,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(
                  11.5,
                  weight: FontWeight.w600,
                  color: c.muted,
                ),
              ),
            ),
            Text('$count', style: UiText.mono(10, color: c.faint)),
          ],
        ),
      ),
    );
  }
}

class _ChapterTreeRow extends StatelessWidget {
  const _ChapterTreeRow({
    required this.chapter,
    required this.active,
    required this.activity,
    required this.hasPendingDiff,
    required this.onTap,
    this.onTapPendingDiff,
  });

  final WritingChapterInfo chapter;
  final bool active;
  final WritingChapterActivity activity;
  final bool hasPendingDiff;
  final VoidCallback onTap;
  final VoidCallback? onTapPendingDiff;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5.5),
        decoration: BoxDecoration(
          color: active ? c.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text(
                chapter.numberLabel,
                style: UiText.mono(10.5, color: active ? c.ink : c.faint),
              ),
            ),
            Expanded(
              child: Text(
                chapter.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(
                  12,
                  weight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? c.ink : c.muted,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${chapter.wordCount}',
              style: UiText.mono(10, color: c.faint),
            ),
            WritingChapterStatusIcon(
              chapter: chapter,
              activity: activity,
              hasPendingDiff: hasPendingDiff,
              onTapPendingDiff: onTapPendingDiff,
            ),
          ],
        ),
      ),
    );
  }
}

class _FooterToolButton extends StatelessWidget {
  const _FooterToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: 26,
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 12.5, color: c.muted),
              const SizedBox(width: 4),
              Text(label, style: UiText.sans(11, color: c.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _BorderlessActionChip extends StatefulWidget {
  const _BorderlessActionChip({
    super.key,
    required this.onTap,
    required this.child,
  });

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_BorderlessActionChip> createState() => _BorderlessActionChipState();
}

class _BorderlessActionChipState extends State<_BorderlessActionChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: _hover ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _BorderlessHoverWrap extends StatefulWidget {
  const _BorderlessHoverWrap({required this.child});
  final Widget child;

  @override
  State<_BorderlessHoverWrap> createState() => _BorderlessHoverWrapState();
}

class _BorderlessHoverWrapState extends State<_BorderlessHoverWrap> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: _hover ? c.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: widget.child,
      ),
    );
  }
}

class _ContextMicroRing extends StatelessWidget {
  const _ContextMicroRing({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size.square(13),
      painter: _MicroRingPainter(
        fraction: fraction,
        color: color,
        trackColor: trackColor,
      ),
    );
  }
}

class _MicroRingPainter extends CustomPainter {
  const _MicroRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - 2.2) / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = trackColor,
    );
    if (fraction > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * fraction.clamp(0.02, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MicroRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

/// #1 主笔上下文向上弹出极简浮窗（224px Harness 风格：顶部标题+% + 6px 多色条 + 自然短词 5 项）。
class _WritingContextUpwardPopover extends StatelessWidget {
  const _WritingContextUpwardPopover({
    required this.left,
    required this.bottom,
    required this.width,
    required this.totalTokens,
    required this.windowTokens,
    required this.systemTokens,
    required this.prepTokens,
    required this.thinkingTokens,
    required this.dialogTokens,
    required this.remainingTokens,
    required this.onDismiss,
  });

  final double left;
  final double bottom;
  final double width;
  final int totalTokens;
  final int windowTokens;
  final int systemTokens;
  final int prepTokens;
  final int thinkingTokens;
  final int dialogTokens;
  final int remainingTokens;
  final VoidCallback onDismiss;

  static String _fmt(int tok) {
    if (tok >= 1000000) {
      final raw = (tok / 1000000).toStringAsFixed(tok % 1000000 == 0 ? 0 : 1);
      return '${raw.replaceFirst(RegExp(r'\.0$'), '')}M';
    }
    if (tok >= 1000) {
      final raw = (tok / 1000).toStringAsFixed(tok % 1000 == 0 ? 0 : 1);
      return '${raw.replaceFirst(RegExp(r'\.0$'), '')}k';
    }
    return '$tok';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final pct = windowTokens > 0
        ? (totalTokens / windowTokens * 100).clamp(0.0, 100.0)
        : 0.0;
    final pctLabel = pct > 0 && pct < 1
        ? '${pct.toStringAsFixed(1)}%'
        : '${pct.toStringAsFixed(pct == 0 ? 0 : 1)}%';

    final sysColor = c.dark
        ? const Color(0xFFA78BFA)
        : const Color(0xFF7C3AED);
    final prepColor = c.dark
        ? const Color(0xFFD99B52)
        : const Color(0xFFB4691E);
    final thinkColor = c.dark
        ? const Color(0xFF60A5FA)
        : const Color(0xFF2563EB);
    final dialogColor = c.dark
        ? const Color(0xFF34D399)
        : const Color(0xFF059669);

    final segments = <(Color, int)>[
      (sysColor, systemTokens),
      (prepColor, prepTokens),
      (thinkColor, thinkingTokens),
      (dialogColor, dialogTokens),
    ];

    return Positioned.fill(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): onDismiss,
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => onDismiss(),
                  onSecondaryTapDown: (_) => onDismiss(),
                ),
              ),
              Positioned(
                left: left,
                bottom: bottom,
                width: width,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 130),
                  curve: Curves.easeOutCubic,
                  builder: (ctx, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, 6 * (1 - t)),
                      child: child,
                    ),
                  ),
                  child: UiPopoverSurface(
                    key: const Key('writing-context-popover'),
                    width: width,
                    radius: 10,
                    padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              '上下文',
                              style: UiText.sans(
                                12,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              pctLabel,
                              style: UiText.mono(11.5, color: c.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: Container(
                            height: 6,
                            color: c.control,
                            child: totalTokens <= 0
                                ? null
                                : LayoutBuilder(
                                    builder: (ctx, box) {
                                      final usedRatio =
                                          (totalTokens / windowTokens).clamp(
                                            0.04,
                                            1.0,
                                          );
                                      final usedW = box.maxWidth * usedRatio;
                                      return Align(
                                        alignment: Alignment.centerLeft,
                                        child: SizedBox(
                                          width: usedW,
                                          height: 6,
                                          child: Row(
                                            children: [
                                              for (final (col, tok) in segments)
                                                if (tok > 0)
                                                  Expanded(
                                                    flex: tok,
                                                    child: Container(
                                                      color: col,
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
                        const SizedBox(height: 10),
                        _row(c, sysColor, '系统', _fmt(systemTokens)),
                        const SizedBox(height: 6),
                        _row(c, prepColor, '备稿资料', _fmt(prepTokens)),
                        const SizedBox(height: 6),
                        _row(c, thinkColor, '思维链', _fmt(thinkingTokens)),
                        const SizedBox(height: 6),
                        _row(c, dialogColor, '对话', _fmt(dialogTokens)),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Container(height: 1, color: c.border),
                        ),
                        _row(
                          c,
                          c.border,
                          '剩余',
                          _fmt(remainingTokens),
                          hollow: true,
                          dimValue: true,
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
    );
  }

  Widget _row(
    UiColors c,
    Color swatch,
    String label,
    String value, {
    bool hollow = false,
    bool dimValue = false,
  }) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: hollow ? Colors.transparent : swatch,
            border: hollow ? Border.all(color: c.strong, width: 1.2) : null,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: UiText.sans(12, color: hollow ? c.faint : c.muted),
          ),
        ),
        Text(
          value,
          style: UiText.mono(
            11.5,
            color: dimValue ? c.faint : c.ink,
          ),
        ),
      ],
    );
  }
}
