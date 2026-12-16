import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontVariation, ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_context_usage.dart';
import '../kit/ui_controls.dart' show UiSwitch;
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import '../text_studio/text_studio_markdown.dart';
import 'ridge_sky.dart';
import 'writing_document_stage.dart';
import 'writing_orchestrator_popover.dart';
import 'writing_studio_contract.dart';
import 'writing_scroll.dart';
import 'writing_studio_icons.dart';
import 'writing_studio_v2_widgets.dart';
import 'writing_workspace_map.dart';
import 'writing_tool_summary.dart';

part 'writing_workflow.dart';
part 'writing_context.dart';
part 'writing_attachments.dart';
part 'writing_conversation.dart';

/// 写作工坊纯 UI 主视图（严禁直接 import Riverpod / providers）：
/// - 左侧：可拖拽目录树（项目切换、系列世界切换、核心档案与当前作品草稿纸容量条、按卷折叠正文、底部校验/导出）；
/// - 中央：主笔创作流（恒定保留历史思维链，无开关） / 稿纸正文（#2 无框原地行编辑） / 修订 Diff 审批；
///   主笔输入栏左侧添加附件、引用与切换写入模式，右侧管理上下文与发送。
/// - 顶栏：方案 C「极简书签叠层」编排器 + 右侧暖棕常驻资料员抽屉开关（单主笔模式自动淡出隐藏）。
class WritingStudioView extends StatefulWidget {
  const WritingStudioView({
    super.key,
    required this.data,
    required this.actions,
  });

  static const toolbarHeight = 45.0;

  final WritingStudioViewData data;
  final WritingStudioActions actions;

  @override
  State<WritingStudioView> createState() => _WritingStudioViewState();
}

class _WritingStudioViewState extends State<WritingStudioView> {
  final TextEditingController _composerCtrl = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ScrollController _writerScrollCtrl = ScrollController();
  UiPopoverAnchor? _contextAnchor;
  UiPopoverAnchor? _addAnchor;
  UiPopoverAnchor? _folderAnchor, _publishAnchor;
  UiPopoverAnchor? _permissionAnchor;
  bool _readingAttachments = false;

  // 每组六幅随机排列，组与组相接时避免连用同一幅。
  final _ridges = <int>[];
  late int _ridge = _nextRidge();
  late RidgeSky _sky = _chooseSky();
  RidgeSky _chooseSky() =>
      RidgeSky.choose(DateTime.now(), math.Random().nextInt(100));

  int _nextRidge([int? last]) {
    if (_ridges.isEmpty) {
      _ridges.addAll(List.generate(6, (i) => i)..shuffle());
      if (_ridges.last == last) _ridges.insert(0, _ridges.removeLast());
    }
    return _ridges.removeLast();
  }

  bool _sidebarOpen = true;
  bool _treeOverlay = false;
  double _sidebarWidth = 248;
  bool _docEditing = false;
  double? _draggingSplitRatio;
  final List<WritingQuoteRef> _pendingQuotes = [];
  final _localDrafts = <(String?, String), WritingDraft>{};
  WritingDraft _draft(WritingStudioViewData data) =>
      data.draft ?? _localDrafts.putIfAbsent(data.scope, WritingDraft.new);
  final _turnKeys = <int, GlobalKey>{};
  String? _reviewId;
  bool _deciding = false;
  int? _jumpTarget;
  int _jumpEpoch = 0;
  final _activeTick = ValueNotifier<int>(0);
  void _mutate(VoidCallback action) => setState(action);

  @override
  void initState() {
    super.initState();
    _writerScrollCtrl.addListener(_rememberScroll);
    _restoreInput();
  }

  void _rememberScroll() {
    if (!_writerScrollCtrl.hasClients) return;
    final p = _writerScrollCtrl.position;
    _draft(widget.data).offset = p.pixels;
    widget.actions.onSaveDesk?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_writerScrollCtrl.hasClients ||
          widget.data.writerTurns.isEmpty) {
        return;
      }
      var current = widget.data.writerTurns.length - 1;
      if (_writerScrollCtrl.position.extentAfter > 4) {
        for (final entry in _turnKeys.entries) {
          if (entry.key >= current) continue;
          final box =
              entry.value.currentContext?.findRenderObject() as RenderBox?;
          if (box != null &&
              box.hasSize &&
              box.localToGlobal(Offset.zero).dy + box.size.height > 100) {
            current = entry.key;
          }
        }
      }
      _activeTick.value = current;
    });
  }

  void _restoreInput() {
    final draft = _draft(widget.data);
    _composerCtrl.text = draft.input;
    _pendingQuotes
      ..clear()
      ..addAll(draft.quotes);
    _restoreThreadScroll();
  }

  void _restoreThreadScroll() {
    final y = _draft(widget.data).offset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_writerScrollCtrl.hasClients) return;
      _writerScrollCtrl.jumpTo(
        y.clamp(0.0, _writerScrollCtrl.position.maxScrollExtent),
      );
    });
  }

  void _saveInput() {
    final draft = _draft(widget.data);
    draft.input = _composerCtrl.text;
    draft.quotes = List.of(_pendingQuotes);
    widget.actions.onSaveDesk?.call();
  }

  final Set<String> _collapsedParts = {};

  bool _composerDragOver = false;

  @override
  void didUpdateWidget(covariant WritingStudioView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.data.splitViewEnabled &&
        oldWidget.data.stageMode != widget.data.stageMode &&
        widget.data.stageMode != WritingStageMode.document) {
      _docEditing = false;
    }
    final changed =
        oldWidget.data.scope != widget.data.scope ||
        oldWidget.data.session != widget.data.session ||
        oldWidget.data.desk != widget.data.desk;
    if (changed) {
      _clearComposerMenus();
      _jumpEpoch++;
      _jumpTarget = null;
      _turnKeys.clear();
      _reviewId = null;
      _restoreInput();
      if (oldWidget.data.scope != widget.data.scope) _docEditing = false;
    }
    if (oldWidget.data.activeProject?.id != widget.data.activeProject?.id ||
        oldWidget.data.sidebar?.activeWorld !=
            widget.data.sidebar?.activeWorld) {
      _collapsedParts.clear();
    }
    if (widget.data.reviewed.length > oldWidget.data.reviewed.length) {
      _reviewId =
          widget.data.proposals.firstOrNull?.id ??
          widget.data.reviewed.keys.last.id;
    }
    if (oldWidget.data.activeDocPath != widget.data.activeDocPath) {
      _docEditing = false;
    }
    if (widget.data.autoEnterDocEditSeq != oldWidget.data.autoEnterDocEditSeq) {
      _docEditing = true;
    }
    if (!changed &&
        widget.data.stageMode == WritingStageMode.writer &&
        (oldWidget.data.stageMode != widget.data.stageMode ||
            (!widget.data.writerRunning &&
                oldWidget.data.writerTurns.isEmpty &&
                widget.data.writerTurns.isNotEmpty))) {
      _restoreThreadScroll();
    }
    if (!changed &&
        widget.data.writerTurns.length > oldWidget.data.writerTurns.length &&
        widget.data.writerRunning) {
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
    _composerCtrl.dispose();
    _composerFocus.dispose();
    _writerScrollCtrl.dispose();
    _activeTick.dispose();
    super.dispose();
  }

  void _clearComposerMenus() {
    _contextAnchor = null;
    _addAnchor = null;
    _permissionAnchor = null;
  }

  void _submitWriterPrompt() {
    if (_composerCtrl.value.isComposingRangeValid &&
        !_composerCtrl.value.composing.isCollapsed) {
      return;
    }
    final text = _composerCtrl.text.trim();
    final draft = _draft(widget.data);
    final files = draft.attachments;
    if ((text.isEmpty && _pendingQuotes.isEmpty && files.isEmpty) ||
        _readingAttachments ||
        widget.data.writerRunning) {
      return;
    }
    if (widget.data.resolvedWriterProviderId.isEmpty ||
        widget.data.resolvedWriterModelId.isEmpty) {
      widget.actions.onOpenModelSettings();
      return;
    }
    if (!_canSendFiles(files)) return;
    final buf = StringBuffer();
    for (final q in _pendingQuotes) {
      if (q.startLine == 0) {
        buf.writeln('@${q.relativePath}');
        continue;
      }
      buf.writeln('> [引用 ${q.displayRef}]');
      for (final line in q.snippet.split('\n')) {
        buf.writeln('> $line');
      }
      buf.writeln();
    }
    buf.write(
      text.isNotEmpty
          ? text
          : files.isNotEmpty
          ? context.l10n.wsFilePrompt
          : context.l10n.wsQuoteHint,
    );
    draft.attachments = [];
    _composerCtrl.clear();
    _pendingQuotes.clear();
    _saveInput();
    widget.actions.onSendWriterMessage(buf.toString().trim(), files);
    setState(() {});
  }

  void _handleQuoteSelection(WritingQuoteRef ref) {
    setState(() {
      _pendingQuotes.add(ref);
      _saveInput();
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
          wordLimit: snap.noteLimit,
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
      return ColoredBox(color: c.page, child: _buildEmptyOnboarding(context));
    }

    return CallbackShortcuts(
      bindings: {
        if (_addAnchor != null ||
            _permissionAnchor != null ||
            _contextAnchor != null)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              setState(_clearComposerMenus),
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
            _find(_Find.quick),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _find(_Find.chapter),
        const SingleActivator(
          LogicalKeyboardKey.keyF,
          control: true,
          shift: true,
        ): () =>
            _find(_Find.book),
        const SingleActivator(
          LogicalKeyboardKey.keyO,
          control: true,
          shift: true,
        ): () =>
            _newSession(),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth - _sidebarWidth - 4 < 900;
            return ColoredBox(
              color: c.page,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!narrow && _sidebarOpen) ...[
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
                                _sidebarWidth =
                                    (_sidebarWidth + details.delta.dx).clamp(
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
                            _buildCenterTopbar(context, narrow: narrow),
                            Expanded(child: _buildCenterBody(context)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (narrow && _treeOverlay) ...[
                    ModalBarrier(
                      dismissible: true,
                      color: Colors.black26,
                      onDismiss: () => setState(() => _treeOverlay = false),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: _sidebarWidth,
                      child: _buildLeftTree(context),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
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
          height: WritingStudioView.toolbarHeight + 1,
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
                          child: WritingWriterIcon(size: 18, color: archAccent),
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
                        context.l10n.writing_mountNotice,
                        style: UiText.sans(
                          12.5,
                          color: c.muted,
                        ).copyWith(height: 1.65),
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
                            icon: const Icon(
                              Icons.folder_open_rounded,
                              size: 17,
                            ),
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
                              side: BorderSide(
                                color: WritingArchivistPalette.border(c),
                              ),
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
    final snap = d.sidebar;
    final book = snap?.activeWorld ?? d.activeWorld;
    final archAccent = WritingArchivistPalette.accent(c);
    final freeNodes = _effectiveFreeNodes(d.snapshot, project);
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
              height: WritingStudioView.toolbarHeight + 1,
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
                            _switchSafely(
                              () => widget.actions.onSelectProject(value),
                            );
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
                                    color: p.id == project.id
                                        ? archAccent
                                        : c.muted,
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
                                Icon(
                                  Icons.folder_open_rounded,
                                  size: 15,
                                  color: c.muted,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '挂载本地写作文件夹…',
                                  style: UiText.sans(12.5, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem<String>(
                            value: '__create__',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.add_rounded,
                                  size: 15,
                                  color: c.muted,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '新建写作项目…',
                                  style: UiText.sans(12.5, color: c.ink),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem<String>(
                            value: '__unlink__',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.link_off_rounded,
                                  size: 15,
                                  color: c.error,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '移出列表（保留原文件）',
                                  style: UiText.sans(12, color: c.error),
                                ),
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
                                child: Tooltip(
                                  message: d.activeWorld.isEmpty
                                      ? context.l10n.wsWhole
                                      : context.l10n.wsBackScope,
                                  child: InkWell(
                                    key: const Key('writing-back-workspace'),
                                    onTap: d.activeWorld.isEmpty
                                        ? null
                                        : () => _switchSafely(
                                            () => widget.actions.onSelectWorld(
                                              '',
                                            ),
                                          ),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Text(
                                      project.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.sans(
                                        13,
                                        weight: FontWeight.w600,
                                        color: d.activeWorld.isEmpty
                                            ? archAccent
                                            : c.ink,
                                      ),
                                    ),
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
                    _smallIcon(
                      'writing-quick-find',
                      Icons.search_rounded,
                      context.l10n.wsOpening,
                      () => _find(_Find.quick),
                    ),
                    IconButton(
                      tooltip: '刷新本地目录',
                      onPressed: widget.actions.onRefreshWorkspace,
                      icon: Icon(
                        Icons.refresh_rounded,
                        size: 15,
                        color: c.muted,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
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
                                  context.l10n.wsNewScratchpad,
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
                                UiGlyph(
                                  WritingGlyphs.volume,
                                  size: 16,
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
                              Icon(
                                Icons.add_rounded,
                                size: 13.5,
                                color: c.muted,
                              ),
                              Text(
                                '新建',
                                style: UiText.sans(11, color: c.muted),
                              ),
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
                  activeWorld: book,
                  onOpenDocument: widget.actions.onOpenDocument,
                  onSelectBook:
                      d.activeWorld.isEmpty &&
                          widget.actions.onBrowseBook != null
                      ? widget.actions.onBrowseBook!
                      : (name) => _switchSafely(
                          () => widget.actions.onSelectWorld(name),
                        ),
                  onToggleFolder: widget.actions.onToggleFreeFolder,
                  onRenameNode: widget.actions.onRenameFreeNode,
                  onSetNodeKind: widget.actions.onSetFreeNodeKind,
                  onMoveNode: widget.actions.onMoveFreeNode,
                  onRemoveNode: widget.actions.onRemoveFreeNode,
                ),

                if (book.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _SectionHeader(
                          label: book != project.name
                              ? '正文 · $book（${snap?.chapters.length ?? 0}）'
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
                                d.activeDocPath == ch.relativePath &&
                                docVisible,
                            activity:
                                d.chapterActivities[ch.relativePath] ??
                                WritingChapterActivity.none,
                            hasPendingDiff: d.proposals.any(
                              (item) => item.relativePath == ch.relativePath,
                            ),
                            onTapPendingDiff: () => _openReview(
                              d.proposals
                                  .firstWhere(
                                    (p) => p.relativePath == ch.relativePath,
                                  )
                                  .id,
                            ),
                            onTap: () =>
                                widget.actions.onOpenDocument(ch.relativePath),
                          ),
                    ],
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
                      book.isEmpty
                          ? context.l10n.wsWhole
                          : '共 ${_formatWords(snap?.totalWords ?? 0)} 字',
                      style: UiText.mono(11, color: c.muted),
                    ),
                    const Spacer(),
                    Text(
                      book.isEmpty
                          ? context.l10n.wsBookCount(snap?.worlds.length ?? 0)
                          : '${snap?.chapters.length ?? 0} 章',
                      style: UiText.mono(11, color: c.faint),
                    ),
                  ],
                ),
                Row(
                  children: [
                    if (book.isNotEmpty) ...[
                      _FooterToolButton(
                        icon: UiGlyphs.book,
                        label: context.l10n.csExportBook,
                        onTap: widget.actions.onRunExport,
                        arrow: widget.actions.onPublishBook == null
                            ? null
                            : _footerMenu(publish: true),
                      ),
                      const SizedBox(width: 6),
                    ],
                    _FooterToolButton(
                      icon: UiGlyphs.folder,
                      label: context.l10n.csOpenDir,
                      arrow: _footerMenu(publish: false),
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

  // ──────────────────────── 中央顶栏 ────────────────────────

  Widget _buildCenterTopbar(BuildContext context, {required bool narrow}) {
    final treeVisible = narrow ? _treeOverlay : _sidebarOpen;
    final c = context.ui;
    final d = widget.data;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);
    final chromeReserve = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.reservedWidthOf(context)
        : 0.0;

    final l = context.l10n;
    final path = d.stageMode == WritingStageMode.document || d.splitViewEnabled
        ? d.activeDocPath
        : null;
    final project = d.activeProject!.name;
    final book = d.activeWorld.isEmpty ? project : d.activeWorld;
    final title = path ?? (project == book ? book : '$project · $book');
    final splitColor = d.splitViewEnabled ? archText : c.muted;
    final navigation = <Widget>[
      IconButton(
        key: const Key('writing-tree-toggle'),
        tooltip: treeVisible ? l.wsCollapseTree : l.wsExpandTree,
        onPressed: () => setState(() {
          if (narrow) {
            _treeOverlay = !_treeOverlay;
          } else {
            _sidebarOpen = !_sidebarOpen;
          }
        }),
        icon: UiGlyph(
          treeVisible ? WritingGlyphs.collapse : WritingGlyphs.expand,
          size: 18,
          color: c.muted,
        ),
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      ),
      SizedBox(width: narrow ? 4 : 8),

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
              label: narrow ? '主笔' : '主笔写作',
              active:
                  !d.splitViewEnabled &&
                  d.stageMode != WritingStageMode.document,
              onTap: () {
                if (d.splitViewEnabled) {
                  widget.actions.onSetSplitViewEnabled?.call(false);
                }
                widget.actions.onSetStageMode(WritingStageMode.writer);
              },
            ),
            _StageTab(
              label: narrow ? '正文' : '稿纸正文',
              active:
                  !d.splitViewEnabled &&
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
      if (widget.actions.onSetSplitViewEnabled case final toggle?) ...[
        const SizedBox(width: 6),
        Semantics(
          toggled: d.splitViewEnabled,
          child: Tooltip(
            message: d.splitViewEnabled ? l.wsSplitClose : l.wsSplitOpen,
            child: InkWell(
              key: const Key('writing-split-toggle-btn'),
              onTap: () => toggle(!d.splitViewEnabled),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    UiGlyph(WritingGlyphs.split, size: 16, color: splitColor),
                    if (!narrow)
                      Text(
                        l.wsSplit,
                        style: UiText.sans(
                          12,
                          weight: d.splitViewEnabled
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: splitColor,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],

      SizedBox(width: narrow ? 4 : 10),
      if (d.stageMode == WritingStageMode.writer &&
          !d.splitViewEnabled &&
          d.writerTurns.isEmpty &&
          d.proposals.isEmpty)
        const Spacer()
      else
        Expanded(
          child: Tooltip(
            message: title,
            child: LayoutBuilder(
              builder: (ctx, box) => Text(
                box.maxWidth < 150 ? path?.split('/').last ?? book : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(12.5, weight: FontWeight.w500, color: c.ink),
              ),
            ),
          ),
        ),

      if (d.proposals.isNotEmpty && d.stageMode != WritingStageMode.diff)
        TextButton(
          key: const Key('writing-review'),
          style: TextButton.styleFrom(
            foregroundColor: archAccent,
            minimumSize: const Size(30, 28),
            padding: const EdgeInsets.symmetric(horizontal: 5),
          ),
          onPressed: () => _openReview(null),
          child: Text(
            '${context.l10n.wsReview} ${d.proposals.length}',
            style: UiText.sans(12, color: archAccent),
          ),
        ),
    ];
    final writer = d.stageMode == WritingStageMode.writer || d.splitViewEnabled;
    final models = WritingOrchestratorButton(data: d, actions: widget.actions);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - 24;
        final available = width - chromeReserve;
        final split = d.splitViewEnabled;
        final toolsOwnRow = available < (split ? 578 : 460);
        final toolsWidth = toolsOwnRow ? width : available;
        final compact = toolsWidth < (split ? 980 : 730);
        final showLabels = toolsWidth >= (split ? 470 : 310);
        Widget action(
          String id,
          String path,
          String label,
          VoidCallback tap, {
          bool show = true,
          bool configured = false,
        }) {
          final ink = configured ? archText : c.muted;
          return Tooltip(
            message: label,
            child: InkWell(
              key: Key('writing-$id'),
              borderRadius: BorderRadius.circular(6),
              onTap: tap,
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    UiGlyph(path, size: 15, color: ink),
                    if (show) ...[
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: UiText.sans(
                          12,
                          color: ink,
                          weight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        final tools = <Widget>[
          // 文档阅读上下文操作：#6 系统字体选择器 + 明确切换态「手改 / 编辑中 · 完成编辑」
          if ((d.stageMode == WritingStageMode.document ||
                  d.splitViewEnabled) &&
              d.activeDocPath != null) ...[
            action(
              'versions',
              WritingGlyphs.history,
              context.l10n.wsVersions,
              () => _versions(d.activeDocPath!),
              show: false,
            ),
            _WritingFontPickerButton(
              compact: compact,
              currentFont: d.docFontFamily,
              systemFonts: d.availableSystemFonts,
              onSelect: (font) => widget.actions.onSetDocFontFamily?.call(font),
            ),
            const SizedBox(width: 6),
            _DocEditModeButton(
              compact: compact,
              editing: _docEditing,
              onTap: () => setState(() => _docEditing = !_docEditing),
            ),
            const SizedBox(width: 8),
          ],

          if (widget.actions.onOpenStyleInstructions case final open?)
            action(
              'style-btn',
              WritingGlyphs.style,
              l.wsStyle,
              open,
              show: !compact,
              configured: d.hasAnyStyleInstruction,
            ),
          if (writer) ...[
            action(
              'new-session-btn',
              UiGlyphs.plus,
              l.wsNew,
              _newSession,
              show: showLabels,
            ),
            Builder(
              builder: (ctx) => action(
                'history',
                WritingGlyphs.history,
                l.wsHistory,
                () => _history(ctx),
                show: showLabels,
              ),
            ),
          ],
          // 右侧常驻资料员抽屉开关（单主笔模式自动隐藏）
          if (d.archivistEnabled) ...[
            const SizedBox(width: 4),
            Tooltip(
              message: d.archivistBusy ? l.wsArchivistWorking : l.wsArchivist,
              child: InkWell(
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
                      WritingArchivistIcon(size: 14, color: archAccent),
                      if (!compact) const SizedBox(width: 5),
                      if (!compact)
                        Text(
                          d.archivistBusy
                              ? l.wsArchivistWorking
                              : l.wsArchivist,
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
            ),
          ],
        ];
        // 两翼始终等宽，系统窗口按钮只从右侧扣除，不改变模型选择器的中心。
        final wing = split
            ? 510.0
            : writer
            ? 320.0
            : 350.0;
        final modelWidth = math.min(380.0, width - 2 * (wing + chromeReserve));
        final separateModels = toolsOwnRow || modelWidth < 280;
        final actions = FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Row(mainAxisSize: MainAxisSize.min, children: tools),
        );
        return Container(
          decoration: BoxDecoration(
            color: c.bg,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: WritingStudioView.toolbarHeight,
                child: WindowHeaderDragSurface(
                  child: Row(
                    children: [
                      Expanded(child: Row(children: navigation)),
                      if (!separateModels)
                        SizedBox(
                          width: modelWidth,
                          child: Center(child: models),
                        ),
                      if (!separateModels)
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: chromeReserve),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: actions,
                            ),
                          ),
                        )
                      else ...[
                        if (!toolsOwnRow)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: available * .56,
                            ),
                            child: actions,
                          ),
                        SizedBox(width: chromeReserve),
                      ],
                    ],
                  ),
                ),
              ),
              if (separateModels)
                SizedBox(
                  height: 36,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: models,
                    ),
                  ),
                ),
              if (toolsOwnRow)
                SizedBox(
                  height: 36,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: actions,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  // ──────────────────────── 中央主舞台切换 ────────────────────────

  Widget _buildCenterBody(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    if (d.stageMode == WritingStageMode.diff &&
        (d.proposals.isNotEmpty || d.reviewed.isNotEmpty)) {
      return _reviewPage();
    }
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
          final minRatio = (320 / (box.maxWidth - 5)).clamp(0.28, 0.5);
          final ratio = (_draggingSplitRatio ?? d.splitRatio).clamp(
            minRatio,
            1 - minRatio,
          );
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
                      _draggingSplitRatio =
                          (ratio + details.delta.dx / box.maxWidth).clamp(
                            minRatio,
                            1 - minRatio,
                          );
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

  Widget _noteMenu(WritingNoteChoice choice) {
    final l = context.l10n;
    return Align(
      alignment: Alignment.centerLeft,
      child: UiAnchoredMenu(
        items: [
          for (final path in choice.paths)
            UiMenuItem(
              glyph: path == writingSharedNote
                  ? UiGlyphs.folder
                  : UiGlyphs.book,
              label: path == writingSharedNote ? l.wsSharedNotes : path,
              onTap: () => choice.select(path),
            ),
          UiMenuItem(
            divider: true,
            label: l.common_cancel,
            onTap: () => choice.select(null),
          ),
        ],
        trigger: (open) => UiBtn(
          key: const Key('writing-choose-note'),
          onTap: open,
          children: [
            const UiGlyph(UiGlyphs.folder),
            Text(l.wsChooseSave),
            const UiGlyph(UiGlyphs.chevronDown),
          ],
        ),
      ),
    );
  }

  Widget _scopePicker(Widget title) {
    final l = context.l10n;
    final d = widget.data;
    final books = d.snapshot?.worlds ?? const <String>[];
    return UiAnchoredMenu(
      items: [
        for (final name in ['', ...books])
          UiMenuItem(
            key: Key('writing-scope-$name'),
            glyph: name.isEmpty ? UiGlyphs.folder : UiGlyphs.book,
            label: name.isEmpty ? l.wsWhole : name,
            subtitle: name.isEmpty ? l.wsBookCount(books.length) : null,
            checked: name == d.activeWorld,
            divider: name.isNotEmpty && books.first == name,
            onTap: () {
              if (name != d.activeWorld) {
                _switchSafely(() => widget.actions.onSelectWorld(name));
              }
            },
          ),
      ],
      trigger: (open) => Tooltip(
        message: l.wsSwitchScope,
        child: InkWell(
          key: const Key('writing-scope-picker'),
          borderRadius: BorderRadius.circular(6),
          onTap: open,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 7,
            children: [
              Flexible(child: title),
              UiGlyph(UiGlyphs.chevronDown, color: context.ui.muted, size: 14),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWriterStage(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final welcome = d.writerTurns.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!welcome)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 20),
              child: _scopePicker(
                Text(
                  d.activeWorld.isEmpty ? context.l10n.wsWhole : d.activeWorld,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, color: c.muted),
                ),
              ),
            ),
          ),
        Expanded(
          child: Stack(
            key: const Key('writing-writer-stage'),
            children: [
              Positioned.fill(
                child: welcome
                    ? _buildWriterWelcome(context)
                    : Scrollbar(
                        controller: _writerScrollCtrl,
                        child: ListView.builder(
                          controller: _writerScrollCtrl,
                          padding: const EdgeInsets.fromLTRB(34, 24, 28, 10),
                          itemCount: d.writerTurns.length,
                          itemBuilder: (ctx, i) => Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 760),
                              key: _turnKeys.putIfAbsent(i, GlobalKey.new),
                              child: _buildWriterTurn(ctx, d.writerTurns[i], i),
                            ),
                          ),
                        ),
                      ),
              ),

              if (d.writerTurns.length > 1)
                Positioned(
                  left: 0,
                  top: 10,
                  right: 0,
                  bottom: 10,
                  child: _TurnRail(
                    key: ValueKey((d.scope, d.session)),
                    turns: d.writerTurns,
                    marks: _draft(d).marks,
                    current: _activeTick,
                    jump: _jump,
                    toggle: _bookmark,
                  ),
                ),
              // 顶部轻提示条（如撤销上一次写入）
              if (d.lastNotice?.isNotEmpty == true || d.canUndoWrite)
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
                                d.lastNotice ?? '',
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
            ],
          ),
        ),
        if (!welcome)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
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
    final project = d.activeProject!.name;
    final book = d.activeWorld.isEmpty ? project : d.activeWorld;
    final snap = d.snapshot;
    final l = context.l10n;
    final words = snap?.totalWords ?? 0;
    final unit = l.localeName == 'en' ? 1000 : 10000;
    final summary = [
      if (d.activeWorld.isEmpty) ...[
        l.wsWhole,
        l.wsBookCount(snap?.worlds.length ?? 0),
      ] else ...[
        if (book != project) project,
        l.writing_chapters('${snap?.chapters.length ?? 0}'),
        words < unit
            ? l.writing_chars('$words')
            : l.writing_largeChars((words / unit).toStringAsFixed(1)),
      ],
    ].join('  ·  ');
    return LayoutBuilder(
      builder: (context, box) {
        const inset = 18.0;
        const gap = 14.0;
        final side = math.max(22.0, (box.maxWidth - 760) / 2);
        final width = math.max(0.0, box.maxWidth - 2 * side);
        final shortWindow = box.maxHeight < 520;
        final compact = width < 560 || shortWindow;
        final art = width >= 310;
        final headingHeight = shortWindow
            ? (box.maxHeight * .18).clamp(64.0, 80.0)
            : compact
            ? (box.maxHeight * .22).clamp(84.0, 116.0)
            : math.min(width * .28, box.maxHeight * .30);
        // 从居中范围的底部扣掉题头和间距，输入框增高时仍以自身为中心。
        // 短窗按内容自然撑开，只滚动实际溢出的部分。
        final minHeight = box.maxHeight - 2 * inset - headingHeight - gap;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: side, vertical: inset),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0.0, minHeight)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: headingHeight),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (art)
                        Align(
                          alignment: Alignment.centerRight,
                          child: RidgeSkyArt(
                            key: ValueKey(_ridge),
                            sky: _sky,
                            color: WritingArchivistPalette.landscape(c),
                            child: Image.asset(
                              'assets/images/writing_ridge_$_ridge.png',
                              key: const Key('writing-welcome-ridge'),
                              width: width * (compact ? .51 : .67),
                              height: headingHeight,
                              fit: BoxFit.contain,
                              alignment: Alignment.centerRight,
                              color: WritingArchivistPalette.landscape(c),
                              excludeFromSemantics: true,
                              gaplessPlayback: true,
                              filterQuality: FilterQuality.medium,
                            ),
                          ),
                        ),
                      SizedBox(
                        width: width * (art ? (compact ? .56 : .49) : 1),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _scopePicker(
                              Text(
                                book,
                                key: const Key('writing-welcome-title'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    UiText.sans(
                                      compact ? 28 : 40,
                                      weight: FontWeight.w600,
                                      color: c.ink,
                                      height: 1.28,
                                    ).copyWith(
                                      fontFamily: 'Cormorant Garamond',
                                      fontFamilyFallback: const [
                                        'Noto Serif SC',
                                        'HarmonyOS Sans SC',
                                        'Pretendard',
                                      ],
                                      fontVariations: const [
                                        FontVariation('wght', 600),
                                      ],
                                    ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              summary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                compact ? 12 : 14.5,
                                color: c.faint,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: gap),
                _buildSchemeCFloatingComposer(context),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWriterTurn(
    BuildContext context,
    WritingChatTurn turn,
    int index,
  ) {
    final c = context.ui;
    final d = widget.data;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      color: _jumpTarget == index
          ? WritingArchivistPalette.soft(c)
          : Colors.transparent,
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (turn.userText.isNotEmpty || turn.attachments.isNotEmpty)
            _question(index, turn),
          if (turn.workspaceTree case final tree?)
            Align(
              alignment: Alignment.centerRight,
              child: WritingWorkspaceMap(key: ValueKey(turn.id), tree: tree),
            ),
          const SizedBox(height: 12),

          // 完整过程按本轮实际调用顺序排列。
          WritingProcessTimeline(
            key: ValueKey('process-${turn.id}'),
            turn: turn,
            onRetry:
                !widget.data.writerRunning &&
                    index == widget.data.writerTurns.length - 1
                ? (step) => widget.actions.onSendWriterMessage(
                    step == null
                        ? context.l10n.wsRetryRequest
                        : '${context.l10n.wsRetryRequest}\n[${step + 1}] ${writingToolLabel(context.l10n, turn.toolSteps[step].toolName)}',
                    const [],
                  )
                : null,
            onJump: widget.actions.onJumpToLocation,
            onOpenArchivist: widget.actions.onOpenArchivistDock,
          ),

          // 主笔正文输出（复用 CJK 容错 Markdown 渲染，排版干净无裸星号）
          if (turn.assistantText.trim().isNotEmpty) _answer(index, turn),
          if (index == d.writerTurns.length - 1 &&
              widget.actions.noteChoice != null)
            _noteMenu(widget.actions.noteChoice!),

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
                  if (!d.writerRunning &&
                      index == d.writerTurns.length - 1) ...[
                    const SizedBox(width: 10),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      key: const Key('writing-resume'),
                      onPressed: widget.actions.onResumeWriter,
                      child: Text(
                        context.l10n.wsResume,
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
    final files = _draft(d).attachments;
    final canSend =
        (_composerCtrl.text.trim().isNotEmpty ||
            _pendingQuotes.isNotEmpty ||
            files.isNotEmpty) &&
        !_readingAttachments &&
        !d.writerRunning;

    final contentColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (files.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final (i, file) in files.indexed)
                    _fileChip(
                      file,
                      remove: () => setState(() => files.removeAt(i)),
                      index: i,
                    ),
                ],
              ),
            ),
          ),
        // 可移除划选引用胶囊（由稿纸阅读态「引用给主笔」注入）
        if (_pendingQuotes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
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
                          Tooltip(
                            message: context.l10n.wsRemoveRef,
                            child: InkWell(
                              onTap: () => setState(() {
                                _pendingQuotes.removeAt(i);
                                _saveInput();
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Icon(
                                Icons.close_rounded,
                                size: 12.5,
                                color: c.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),

        // 上层：全宽纯无框透明输入区（显式使用 uiBareDecoration 关闭全局 filled 灰底）
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 6),
          child: Shortcuts(
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.keyV, control: true):
                  _WritingPasteIntent(),
              SingleActivator(LogicalKeyboardKey.keyV, meta: true):
                  _WritingPasteIntent(),
            },
            child: Actions(
              actions: {
                _WritingPasteIntent: CallbackAction<_WritingPasteIntent>(
                  onInvoke: (_) {
                    unawaited(_pasteAttachments());
                    return null;
                  },
                ),
                PasteTextIntent: CallbackAction<PasteTextIntent>(
                  onInvoke: (_) {
                    unawaited(_pasteAttachments());
                    return null;
                  },
                ),
              },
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
                  maxLines: 8,
                  contextMenuBuilder: (context, editable) =>
                      AdaptiveTextSelectionToolbar.buttonItems(
                        anchors: editable.contextMenuAnchors,
                        buttonItems: [
                          for (final item in editable.contextMenuButtonItems)
                            if (item.type == ContextMenuButtonType.paste)
                              ContextMenuButtonItem(
                                type: ContextMenuButtonType.paste,
                                onPressed: () {
                                  ContextMenuController.removeAny();
                                  unawaited(_pasteAttachments());
                                },
                              )
                            else
                              item,
                        ],
                      ),
                  onChanged: (value) {
                    setState(_saveInput);
                    final cursor = _composerCtrl.selection.extentOffset;
                    if (cursor > 0 &&
                        value[cursor - 1] == '@' &&
                        _composerCtrl.selection.isCollapsed &&
                        !_composerCtrl.value.composing.isValid) {
                      _find(_Find.cite, typed: true);
                    }
                  },
                  style: UiText.sans(14.5, color: c.ink, height: 1.64),
                  decoration: uiBareDecoration(
                    hintText: d.writerTurns.isEmpty
                        ? context.l10n.writing_begin
                        : context.l10n.writing_continue,
                    hintStyle: UiText.sans(14.5, color: c.faint, height: 1.64),
                  ),
                ),
              ),
            ),
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: LayoutBuilder(
            builder: (context, box) {
              final stacked = box.maxWidth < 186;
              final inputs = Row(
                children: [
                  _addMenu(),
                  Flexible(child: _permissionMenu()),
                ],
              );
              final actions = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _capacity(),
                  const SizedBox(width: 4),

                  // 右端唯一高对比圆形发送/停止按钮（32×32 精干比例）
                  Tooltip(
                    message: d.writerRunning
                        ? context.l10n.ag_stop
                        : context.l10n.ag_send,
                    child: InkWell(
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
                        alignment: Alignment.center,
                        child: UiGlyph(
                          d.writerRunning ? UiGlyphs.stop : UiGlyphs.arrowUp,
                          filled: d.writerRunning,
                          size: 16,
                          color: d.writerRunning
                              ? c.onError
                              : (canSend ? c.bg : c.faint),
                        ),
                      ),
                    ),
                  ),
                ],
              );
              if (stacked) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [inputs, actions],
                );
              }
              return Row(
                children: [
                  Expanded(child: inputs),
                  actions,
                ],
              );
            },
          ),
        ),
      ],
    );

    final composer = ListenableBuilder(
      listenable: _composerFocus,
      child: contentColumn,
      builder: (context, child) {
        // 磨砂层先取背景，再铺均匀的半透底。Pi 不复用冒险模式的高光与投影。
        final fill = c.dark ? Color.lerp(c.card, c.ink, .025)! : c.card;
        final surface = ColoredBox(
          color: fill.withValues(alpha: frosted ? .84 : 1),
          child: child!,
        );
        final radius = BorderRadius.circular(18);
        final dragBlue = c.dark
            ? const Color(0xFF60A5FA)
            : const Color(0xFF2563EB);
        return AnimatedContainer(
          key: const Key('writing-scheme-c-composer'),
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: _composerDragOver
                ? [
                    BoxShadow(
                      color: dragBlue.withValues(alpha: 0.18),
                      spreadRadius: 2,
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: _composerDragOver
                  ? dragBlue
                  : (_composerFocus.hasFocus ? c.strong : c.border),
              width: _composerDragOver ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: frosted
              ? BackdropFilter(
                  key: const Key('writing-composer-glass'),
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: surface,
                )
              : surface,
        );
      },
    );
    final wrapDrop = widget.actions.wrapComposerDrop;
    if (wrapDrop == null) return composer;
    return wrapDrop(context, composer, _appendAttachments, (over) {
      if (_composerDragOver != over && mounted) {
        setState(() => _composerDragOver = over);
      }
    });
  }

  UiPopoverAnchor _aboveControl(BuildContext ctx) {
    final box = ctx.findRenderObject()! as RenderBox;
    return UiPopoverAnchor(
      box.localToGlobal(const Offset(0, -8)),
      alignBottom: true,
    );
  }

  Widget _footerMenu({required bool publish}) {
    final l = context.l10n;
    void anchor(UiPopoverAnchor? value) => setState(() {
      if (publish) {
        _publishAnchor = value;
      } else {
        _folderAnchor = value;
      }
    });
    void close() => anchor(null);
    return UiPopover(
      anchor: publish ? _publishAnchor : _folderAnchor,
      onDismiss: close,
      builder: (_) => UiMenu(
        width: 232,
        onClose: close,
        items: publish
            ? [
                UiMenuItem(
                  glyph: UiGlyphs.book,
                  label: l.wlPublish,
                  subtitle: _docEditing ? l.wlSaveFirst : null,
                  enabled: !_docEditing,
                  onTap: () => widget.actions.onPublishBook?.call(),
                ),
              ]
            : [
                UiMenuItem(
                  glyph: UiGlyphs.copy,
                  label: l.bridge_copyGuide,
                  enabled: widget.actions.onCopyInstructions != null,
                  onTap: () => widget.actions.onCopyInstructions?.call(),
                ),
                UiMenuItem(
                  glyph: UiGlyphs.refresh,
                  label: l.csSync,
                  enabled: widget.actions.onSyncFiles != null,
                  onTap: () => widget.actions.onSyncFiles?.call(),
                ),
              ],
      ),
      child: Builder(
        builder: (ctx) => Tooltip(
          message: publish ? l.wlPublish : l.csExternal,
          child: InkWell(
            key: Key(publish ? 'writing-publish-more' : 'writing-folder-more'),
            onTap: () => anchor(_aboveControl(ctx)),
            child: SizedBox(
              width: 22,
              height: 26,
              child: Center(
                child: UiGlyph(
                  UiGlyphs.chevronUp,
                  color: context.ui.muted,
                  size: 13,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _addMenu() {
    final l = context.l10n, c = context.ui;
    void close() => setState(() => _addAnchor = null);
    return UiPopover(
      anchor: _addAnchor,
      onDismiss: close,
      builder: (_) => UiMenu(
        key: const Key('writing-add-menu'),
        width: 196,
        onClose: close,
        items: [
          UiMenuItem(
            key: const Key('writing-add-file'),
            glyph: UiGlyphs.file,
            label: l.wsAddFile,
            enabled: widget.actions.onPickAttachments != null,
            onTap: _pickFiles,
          ),
          if (widget.actions.onPasteAttachments != null)
            UiMenuItem(
              key: const Key('writing-add-paste'),
              glyph: UiGlyphs.copy,
              label: l.ag_attachPaste,
              onTap: () => unawaited(_pasteAttachments()),
            ),
          UiMenuItem(
            key: const Key('writing-cite'),
            glyph: WritingGlyphs.mention,
            label: l.wsCite,
            onTap: () => _find(_Find.cite),
          ),
        ],
      ),
      child: Builder(
        builder: (ctx) => Tooltip(
          message: l.common_add,
          child: _HoverPill(
            key: const Key('writing-add'),
            onTap: _readingAttachments
                ? null
                : () => setState(() => _addAnchor = _aboveControl(ctx)),
            child: SizedBox.square(
              dimension: 32,
              child: Center(
                child: _readingAttachments
                    ? SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(
                          color: c.muted,
                          strokeWidth: 1.5,
                        ),
                      )
                    : UiGlyph(UiGlyphs.plus, size: 19, color: c.muted),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _permissionMenu() {
    final l = context.l10n,
        c = context.ui,
        current = widget.data.writePermission;
    final modes = {
      WritingWritePermission.discuss: (l.wsDiscuss, l.wsDiscussHint),
      WritingWritePermission.standard: (l.wsStandard, l.wsStandardHint),
      WritingWritePermission.yolo: (l.wsDirect, l.wsDirectHint),
    };
    void close() => setState(() => _permissionAnchor = null);
    Widget option(
      WritingWritePermission mode,
      String label,
      String description,
    ) {
      final selected = mode == current;
      return Semantics(
        selected: selected,
        child: Material(
          borderRadius: BorderRadius.circular(8),
          color: selected ? c.hover : Colors.transparent,
          child: InkWell(
            key: Key('writing-permission-${mode.name}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              close();
              if (!selected) widget.actions.onSetWritePermission(mode);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: UiText.sans(
                      13,
                      weight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: UiText.sans(11.5, height: 1.45, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return UiPopover(
      anchor: _permissionAnchor,
      onDismiss: close,
      builder: (ctx) => UiPopoverSurface(
        key: const Key('writing-permission-menu'),
        width: 288,
        padding: const EdgeInsets.all(6),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in modes.entries)
                option(e.key, e.value.$1, e.value.$2),
            ],
          ),
        ),
      ),
      child: Builder(
        builder: (ctx) => Tooltip(
          message: l.wsWriteMode,
          child: _HoverPill(
            key: const Key('writing-permission-trigger'),
            onTap: () => setState(() => _permissionAnchor = _aboveControl(ctx)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              child: Text(
                modes[current]!.$1,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(
                  12.5,
                  color: current == WritingWritePermission.yolo
                      ? WritingArchivistPalette.landscape(c)
                      : c.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
  const _DocEditModeButton({
    required this.editing,
    required this.compact,
    required this.onTap,
  });
  final bool compact;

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
                compact ? '完成' : '编辑中 · 完成编辑',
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
    required this.compact,
    required this.currentFont,
    required this.systemFonts,
    required this.onSelect,
  });

  final bool compact;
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
                  if (!widget.compact) ...[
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
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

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
    this.arrow,
  });
  final String icon, label;
  final VoidCallback onTap;
  final Widget? arrow;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Expanded(
      child: Material(
        color: c.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: c.border),
        ),
        child: SizedBox(
          height: 26,
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: label,
                  child: InkWell(
                    onTap: onTap,
                    hoverColor: c.hover,
                    child: SizedBox.expand(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          UiGlyph(icon, size: 12.5, color: c.muted),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(11, color: c.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (arrow != null) ...[
                Container(width: 1, height: 13, color: c.line),
                arrow!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HoverPill extends StatefulWidget {
  const _HoverPill({super.key, required this.onTap, required this.child});
  final VoidCallback? onTap;
  final Widget child;
  @override
  State<_HoverPill> createState() => _HoverPillState();
}

class _HoverPillState extends State<_HoverPill> {
  bool hovering = false, blocked = false;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      onEnter: (_) {
        if (!blocked) setState(() => hovering = true);
      },
      onExit: (event) {
        // A popover can take the pointer without the mouse leaving the button.
        final box = context.findRenderObject()! as RenderBox;
        if (!box.size.contains(box.globalToLocal(event.position))) {
          blocked = false;
        }
        setState(() => hovering = false);
      },
      child: Material(
        color: hovering && widget.onTap != null ? c.hover : Colors.transparent,
        animationDuration: Duration.zero,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          hoverColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          borderRadius: BorderRadius.circular(999),
          onTap: widget.onTap == null
              ? null
              : () {
                  setState(() {
                    hovering = false;
                    blocked = true;
                  });
                  widget.onTap!();
                },
          child: widget.child,
        ),
      ),
    );
  }
}
