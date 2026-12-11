import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'writing_document_stage.dart';
import 'writing_studio_contract.dart';
import 'writing_studio_icons.dart';

/// #6 Harness 6 态极简章节状态图标（彻底消除 50 颗荧光绿点视觉疲劳）：
/// 1. writing（中性银旋转弧）
/// 2. indexing（暖棕旋转弧）
/// 3. diff（琥珀待审 Diff 徽标，点击可直达内联 Diff 卡）
/// 4. completed（克制绿圆勾 ✓，打开该章查看后即刻自动消退）
/// 5. error（克制红圆感叹号 !，编码 BOM/CRLF 或写入异常）
/// 6. unindexed（极淡暖棕虚线空心圆 ○，有正文但尚未入库）
/// 7. settled（正常归档历史章：完全零图标，右侧仅留等宽字数）
class WritingChapterStatusIcon extends StatefulWidget {
  const WritingChapterStatusIcon({
    super.key,
    required this.chapter,
    required this.activity,
    required this.hasPendingDiff,
    this.onTapPendingDiff,
  });

  final WritingChapterInfo chapter;
  final WritingChapterActivity activity;
  final bool hasPendingDiff;
  final VoidCallback? onTapPendingDiff;

  @override
  State<WritingChapterStatusIcon> createState() =>
      _WritingChapterStatusIconState();
}

enum _ChapterVisualStatus {
  writing,
  indexing,
  diff,
  completed,
  error,
  unindexed,
  settled,
}

class _WritingChapterStatusIconState extends State<WritingChapterStatusIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  _ChapterVisualStatus get _status {
    if (widget.activity == WritingChapterActivity.writing) {
      return _ChapterVisualStatus.writing;
    }
    if (widget.activity == WritingChapterActivity.indexing) {
      return _ChapterVisualStatus.indexing;
    }
    if (widget.hasPendingDiff) {
      return _ChapterVisualStatus.diff;
    }
    if (widget.activity == WritingChapterActivity.completed) {
      return _ChapterVisualStatus.completed;
    }
    if (widget.activity == WritingChapterActivity.error ||
        widget.chapter.hasBom ||
        widget.chapter.hasCrlf) {
      return _ChapterVisualStatus.error;
    }
    if (!widget.chapter.indexed && widget.chapter.wordCount > 0) {
      return _ChapterVisualStatus.unindexed;
    }
    return _ChapterVisualStatus.settled;
  }

  bool get _needsSpin =>
      _status == _ChapterVisualStatus.writing ||
      _status == _ChapterVisualStatus.indexing;

  void _syncAnimation() {
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_needsSpin && !disabled) {
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
    } else {
      if (_spinCtrl.isAnimating) _spinCtrl.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant WritingChapterStatusIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final status = _status;
    if (status == _ChapterVisualStatus.settled) {
      return const SizedBox.shrink();
    }

    final archAccent = WritingArchivistPalette.accent(c);
    final okColor = c.dark ? const Color(0xFF47B881) : const Color(0xFF2B8A5E);
    final errColor = c.dark ? const Color(0xFFE55353) : const Color(0xFFC53030);
    final diffColor = c.dark ? const Color(0xFFE5A00D) : const Color(0xFFB4780A);
    final silverColor = c.dark ? const Color(0xFFB4B4BC) : const Color(0xFF666670);

    final Widget icon = switch (status) {
      _ChapterVisualStatus.writing => Tooltip(
        message: '主笔写作中',
        child: AnimatedBuilder(
          key: Key('writing-ch-status-writing-${widget.chapter.numberLabel}'),
          animation: _spinCtrl,
          builder: (_, _) => CustomPaint(
            size: const Size.square(12),
            painter: _SpinnerArcPainter(
              progress: _spinCtrl.value,
              color: silverColor,
              trackColor: c.border,
            ),
          ),
        ),
      ),
      _ChapterVisualStatus.indexing => Tooltip(
        message: '资料员增量入库中',
        child: AnimatedBuilder(
          key: Key('writing-ch-status-indexing-${widget.chapter.numberLabel}'),
          animation: _spinCtrl,
          builder: (_, _) => CustomPaint(
            size: const Size.square(12),
            painter: _SpinnerArcPainter(
              progress: _spinCtrl.value,
              color: archAccent,
              trackColor: archAccent.withValues(alpha: 0.2),
            ),
          ),
        ),
      ),
      _ChapterVisualStatus.diff => Tooltip(
        message: '待审阅修订 Diff（点击查看）',
        child: InkWell(
          key: Key('writing-ch-status-diff-${widget.chapter.numberLabel}'),
          onTap: widget.onTapPendingDiff,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: Icon(
              Icons.difference_outlined,
              size: 12.5,
              color: diffColor,
            ),
          ),
        ),
      ),
      _ChapterVisualStatus.completed => Tooltip(
        message: '本轮刚完成（打开查看后自动归档）',
        child: CustomPaint(
          key: Key('writing-ch-status-completed-${widget.chapter.numberLabel}'),
          size: const Size.square(12),
          painter: _CircleCheckPainter(color: okColor),
        ),
      ),
      _ChapterVisualStatus.error => Tooltip(
        message: widget.chapter.hasBom || widget.chapter.hasCrlf
            ? '编码格式异常（含 BOM 或 CRLF）'
            : '写入或入库异常',
        child: CustomPaint(
          key: Key('writing-ch-status-error-${widget.chapter.numberLabel}'),
          size: const Size.square(12),
          painter: _CircleAlertPainter(color: errColor),
        ),
      ),
      _ChapterVisualStatus.unindexed => Tooltip(
        message: '尚未入库索引',
        child: CustomPaint(
          key: Key('writing-ch-status-unindexed-${widget.chapter.numberLabel}'),
          size: const Size.square(11),
          painter: _DashedRingPainter(
            color: archAccent.withValues(alpha: 0.55),
          ),
        ),
      ),
      _ChapterVisualStatus.settled => const SizedBox.shrink(),
    };

    return Padding(padding: const EdgeInsets.only(left: 5), child: icon);
  }
}

class _SpinnerArcPainter extends CustomPainter {
  const _SpinnerArcPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - 2.0) / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = trackColor,
    );
    final startAngle = -math.pi / 2 + progress * math.pi * 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      math.pi * 1.15,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SpinnerArcPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

class _CircleCheckPainter extends CustomPainter {
  const _CircleCheckPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = (size.width - 1.6) / 2;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = color.withValues(alpha: 0.78),
    );
    final p = Path()
      ..moveTo(size.width * 0.29, size.height * 0.52)
      ..lineTo(size.width * 0.45, size.height * 0.68)
      ..lineTo(size.width * 0.72, size.height * 0.35);
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _CircleCheckPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _CircleAlertPainter extends CustomPainter {
  const _CircleAlertPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = (size.width - 1.6) / 2;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = color.withValues(alpha: 0.85),
    );
    canvas.drawLine(
      Offset(size.width / 2, size.height * 0.28),
      Offset(size.width / 2, size.height * 0.57),
      Paint()
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    canvas.drawCircle(
      Offset(size.width / 2, size.height * 0.74),
      0.85,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _CircleAlertPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DashedRingPainter extends CustomPainter {
  const _DashedRingPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = (size.width - 1.8) / 2;
    final rect = Rect.fromCircle(center: center, radius: r);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..color = color;
    const dashes = 6;
    const sweep = (math.pi * 2 / dashes) * 0.52;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        rect,
        (math.pi * 2 / dashes) * i,
        sweep,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRingPainter oldDelegate) =>
      oldDelegate.color != color;
}

// ──────────────────────── 写作工坊 2.0：自由资料区树（支持行内拖拽） ────────────────────────

class WritingFreeAreaTree extends StatelessWidget {
  const WritingFreeAreaTree({
    super.key,
    required this.nodes,
    required this.activeDocPath,
    required this.docViewVisible,
    required this.activeWorld,
    required this.onOpenDocument,
    required this.onSelectBook,
    required this.onToggleFolder,
    required this.onRenameNode,
    required this.onSetNodeKind,
    required this.onMoveNode,
    required this.onRemoveNode,
  });

  final List<WritingFreeNode> nodes;
  final String? activeDocPath;
  final bool docViewVisible;
  final String activeWorld;
  final ValueChanged<String> onOpenDocument;
  final ValueChanged<String> onSelectBook;
  final ValueChanged<String>? onToggleFolder;
  final ValueChanged<WritingFreeNode>? onRenameNode;
  final void Function(String nodeId, WritingFreeNodeKind kind)? onSetNodeKind;
  final void Function(String nodeId, String? targetParentId, int? targetIndex)?
  onMoveNode;
  final ValueChanged<WritingFreeNode>? onRemoveNode;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (nodes.isEmpty) {
      return Padding(
        key: const Key('writing-free-area-empty'),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Text(
          '空白书桌 · 点右上「+」建分组/文档/索引/作品，或直接让主笔按需创建',
          style: UiText.sans(11.5, color: c.faint, height: 1.5),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < nodes.length; i++)
          _FreeNodeSubtree(
            node: nodes[i],
            parentId: null,
            indexInParent: i,
            depth: 0,
            activeDocPath: activeDocPath,
            docViewVisible: docViewVisible,
            activeWorld: activeWorld,
            onOpenDocument: onOpenDocument,
            onSelectBook: onSelectBook,
            onToggleFolder: onToggleFolder,
            onRenameNode: onRenameNode,
            onSetNodeKind: onSetNodeKind,
            onMoveNode: onMoveNode,
            onRemoveNode: onRemoveNode,
          ),
        // 底部顶层落点：拖到此处可将子项拖回自由资料区顶层末尾
        if (onMoveNode != null)
          DragTarget<String>(
            onWillAcceptWithDetails: (d) => d.data.isNotEmpty,
            onAcceptWithDetails: (d) =>
                onMoveNode!(d.data, null, nodes.length),
            builder: (ctx, candidates, _) => AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              height: candidates.isNotEmpty ? 18 : 6,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: candidates.isNotEmpty
                    ? WritingArchivistPalette.soft(c)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: candidates.isNotEmpty
                    ? Border.all(color: WritingArchivistPalette.border(c))
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}

class _FreeNodeSubtree extends StatelessWidget {
  const _FreeNodeSubtree({
    required this.node,
    required this.parentId,
    required this.indexInParent,
    required this.depth,
    required this.activeDocPath,
    required this.docViewVisible,
    required this.activeWorld,
    required this.onOpenDocument,
    required this.onSelectBook,
    required this.onToggleFolder,
    required this.onRenameNode,
    required this.onSetNodeKind,
    required this.onMoveNode,
    required this.onRemoveNode,
  });

  final WritingFreeNode node;
  final String? parentId;
  final int indexInParent;
  final int depth;
  final String? activeDocPath;
  final bool docViewVisible;
  final String activeWorld;
  final ValueChanged<String> onOpenDocument;
  final ValueChanged<String> onSelectBook;
  final ValueChanged<String>? onToggleFolder;
  final ValueChanged<WritingFreeNode>? onRenameNode;
  final void Function(String nodeId, WritingFreeNodeKind kind)? onSetNodeKind;
  final void Function(String nodeId, String? targetParentId, int? targetIndex)?
  onMoveNode;
  final ValueChanged<WritingFreeNode>? onRemoveNode;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FreeNodeRow(
          node: node,
          parentId: parentId,
          indexInParent: indexInParent,
          depth: depth,
          activeDocPath: activeDocPath,
          docViewVisible: docViewVisible,
          activeWorld: activeWorld,
          onOpenDocument: onOpenDocument,
          onSelectBook: onSelectBook,
          onToggleFolder: onToggleFolder,
          onRenameNode: onRenameNode,
          onSetNodeKind: onSetNodeKind,
          onMoveNode: onMoveNode,
          onRemoveNode: onRemoveNode,
        ),
        if (node.isFolder && node.expanded && node.children.isNotEmpty)
          for (var i = 0; i < node.children.length; i++)
            _FreeNodeSubtree(
              node: node.children[i],
              parentId: node.id,
              indexInParent: i,
              depth: depth + 1,
              activeDocPath: activeDocPath,
              docViewVisible: docViewVisible,
              activeWorld: activeWorld,
              onOpenDocument: onOpenDocument,
              onSelectBook: onSelectBook,
              onToggleFolder: onToggleFolder,
              onRenameNode: onRenameNode,
              onSetNodeKind: onSetNodeKind,
              onMoveNode: onMoveNode,
              onRemoveNode: onRemoveNode,
            ),
      ],
    );
  }
}

class _FreeNodeRow extends StatefulWidget {
  const _FreeNodeRow({
    required this.node,
    required this.parentId,
    required this.indexInParent,
    required this.depth,
    required this.activeDocPath,
    required this.docViewVisible,
    required this.activeWorld,
    required this.onOpenDocument,
    required this.onSelectBook,
    required this.onToggleFolder,
    required this.onRenameNode,
    required this.onSetNodeKind,
    required this.onMoveNode,
    required this.onRemoveNode,
  });

  final WritingFreeNode node;
  final String? parentId;
  final int indexInParent;
  final int depth;
  final String? activeDocPath;
  final bool docViewVisible;
  final String activeWorld;
  final ValueChanged<String> onOpenDocument;
  final ValueChanged<String> onSelectBook;
  final ValueChanged<String>? onToggleFolder;
  final ValueChanged<WritingFreeNode>? onRenameNode;
  final void Function(String nodeId, WritingFreeNodeKind kind)? onSetNodeKind;
  final void Function(String nodeId, String? targetParentId, int? targetIndex)?
  onMoveNode;
  final ValueChanged<WritingFreeNode>? onRemoveNode;

  @override
  State<_FreeNodeRow> createState() => _FreeNodeRowState();
}

class _FreeNodeRowState extends State<_FreeNodeRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final node = widget.node;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);

    final isActiveBook =
        node.isBook && (node.bookKey ?? node.label) == widget.activeWorld;
    final isActiveDoc =
        !node.isFolder &&
        !node.isBook &&
        node.relativePath != null &&
        widget.activeDocPath == node.relativePath &&
        widget.docViewVisible;
    final isActive = isActiveBook || isActiveDoc;

    final leftPad = 8.0 + widget.depth * 14.0;
    final hasWordLimit = node.isScratchpad && node.wordLimit != null && node.wordLimit! > 0;
    final limitRatio = hasWordLimit
        ? (node.wordCount / node.wordLimit!).clamp(0.0, 1.0)
        : 0.0;
    final overLimit = hasWordLimit && node.wordCount > node.wordLimit!;

    Widget leading;
    switch (node.kind) {
      case WritingFreeNodeKind.folder:
        leading = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              node.expanded
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.keyboard_arrow_right_rounded,
              size: 14,
              color: c.faint,
            ),
            const SizedBox(width: 2),
            Icon(
              node.expanded
                  ? Icons.folder_open_rounded
                  : Icons.folder_outlined,
              size: 13.5,
              color: c.muted,
            ),
          ],
        );
      case WritingFreeNodeKind.indexDoc:
        leading = WritingArchivistIcon(size: 14, color: archAccent);
      case WritingFreeNodeKind.scratchpad:
        leading = Icon(
          Icons.sticky_note_2_outlined,
          size: 14,
          color: overLimit ? c.amber : (isActive ? c.ink : c.muted),
        );
      case WritingFreeNodeKind.book:
        leading = Icon(
          Icons.auto_stories_outlined,
          size: 14,
          color: isActiveBook ? archAccent : c.muted,
        );
      case WritingFreeNodeKind.doc:
        leading = Icon(
          Icons.description_outlined,
          size: 13.5,
          color: isActive ? c.ink : c.muted,
        );
    }

    Widget? trailing;
    if (node.isIndex) {
      trailing = Text(
        node.badgeText.isNotEmpty ? node.badgeText : '索引',
        style: UiText.mono(10, color: archText),
      );
    } else if (node.isBook) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (node.badgeText.isNotEmpty)
            Text(
              node.badgeText,
              style: UiText.mono(10, color: isActiveBook ? archText : c.faint),
            ),
          if (isActiveBook)
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                color: archAccent,
                shape: BoxShape.circle,
              ),
            ),
        ],
      );
    } else if (hasWordLimit) {
      trailing = Text(
        '${node.wordCount}/${node.wordLimit}',
        style: UiText.mono(10, color: overLimit ? c.amber : c.faint),
      );
    } else if (node.isFolder && node.badgeText.isNotEmpty) {
      trailing = Text(node.badgeText, style: UiText.mono(10, color: c.faint));
    }

    void handleTap() {
      switch (node.kind) {
        case WritingFreeNodeKind.folder:
          widget.onToggleFolder?.call(node.id);
        case WritingFreeNodeKind.book:
          widget.onSelectBook(node.bookKey ?? node.label);
        case WritingFreeNodeKind.doc:
        case WritingFreeNodeKind.indexDoc:
        case WritingFreeNodeKind.scratchpad:
          if (node.relativePath != null && node.relativePath!.isNotEmpty) {
            widget.onOpenDocument(node.relativePath!);
          }
      }
    }

    final hasMenu =
        widget.onRenameNode != null ||
        widget.onSetNodeKind != null ||
        widget.onRemoveNode != null;

    Widget rowCard({bool dragHighlight = false}) => MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: Key('writing-free-node-${node.id}'),
            onTap: handleTap,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: EdgeInsets.fromLTRB(leftPad, 5.5, 6, 5.5),
              decoration: BoxDecoration(
                color: dragHighlight
                    ? WritingArchivistPalette.soft(c)
                    : (isActiveBook
                          ? WritingArchivistPalette.soft(c)
                          : (isActive ? c.hover : Colors.transparent)),
                borderRadius: BorderRadius.circular(6),
                border: dragHighlight
                    ? Border.all(color: WritingArchivistPalette.border(c))
                    : (isActiveBook
                          ? Border.all(
                              color: WritingArchivistPalette.border(c),
                            )
                          : null),
              ),
              child: Row(
                children: [
                  leading,
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      node.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12,
                        weight: (isActive || node.isFolder)
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: isActiveBook
                            ? archText
                            : (isActive ? c.ink : c.muted),
                      ),
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 5), trailing],
                  if (hasMenu && _hover)
                    SizedBox(
                      width: 20,
                      height: 18,
                      child: PopupMenuButton<String>(
                        tooltip: '节点操作',
                        padding: EdgeInsets.zero,
                        color: c.panel,
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          size: 13.5,
                          color: c.faint,
                        ),
                        onSelected: (act) {
                          switch (act) {
                            case 'rename':
                              widget.onRenameNode?.call(node);
                            case 'kind_index':
                              widget.onSetNodeKind?.call(
                                node.id,
                                WritingFreeNodeKind.indexDoc,
                              );
                            case 'kind_scratchpad':
                              widget.onSetNodeKind?.call(
                                node.id,
                                WritingFreeNodeKind.scratchpad,
                              );
                            case 'kind_doc':
                              widget.onSetNodeKind?.call(
                                node.id,
                                WritingFreeNodeKind.doc,
                              );
                            case 'move_root':
                              widget.onMoveNode?.call(node.id, null, null);
                            case 'remove':
                              widget.onRemoveNode?.call(node);
                          }
                        },
                        itemBuilder: (_) => [
                          if (widget.onRenameNode != null)
                            PopupMenuItem(
                              value: 'rename',
                              child: Text(
                                '重命名',
                                style: UiText.sans(12, color: c.ink),
                              ),
                            ),
                          if (widget.onSetNodeKind != null &&
                              !node.isFolder &&
                              !node.isBook) ...[
                            if (!node.isIndex)
                              PopupMenuItem(
                                value: 'kind_index',
                                child: Text(
                                  '标记为资料索引',
                                  style: UiText.sans(12, color: archText),
                                ),
                              ),
                            if (!node.isScratchpad)
                              PopupMenuItem(
                                value: 'kind_scratchpad',
                                child: Text(
                                  '标记为草稿纸',
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ),
                            if (node.kind != WritingFreeNodeKind.doc)
                              PopupMenuItem(
                                value: 'kind_doc',
                                child: Text(
                                  '恢复为普通文档',
                                  style: UiText.sans(12, color: c.ink),
                                ),
                              ),
                          ],
                          if (widget.onMoveNode != null && widget.depth > 0)
                            PopupMenuItem(
                              value: 'move_root',
                              child: Text(
                                '移出到顶层',
                                style: UiText.sans(12, color: c.ink),
                              ),
                            ),
                          if (widget.onRemoveNode != null)
                            PopupMenuItem(
                              value: 'remove',
                              child: Text(
                                '从侧栏移除',
                                style: UiText.sans(12, color: c.error),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (hasWordLimit)
            Padding(
              padding: EdgeInsets.fromLTRB(leftPad + 20, 1, 10, 5),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: limitRatio,
                  minHeight: 2.5,
                  backgroundColor: c.border,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    overLimit ? c.amber : c.faint,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (widget.onMoveNode == null) {
      return rowCard();
    }

    // 支持行内拖拽排序与拖入折叠分组
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data.isNotEmpty && d.data != node.id,
      onAcceptWithDetails: (d) {
        if (node.isFolder) {
          widget.onMoveNode!(d.data, node.id, null);
        } else {
          widget.onMoveNode!(d.data, widget.parentId, widget.indexInParent);
        }
      },
      builder: (ctx, candidates, _) {
        final draggingOver = candidates.isNotEmpty;
        return LongPressDraggable<String>(
          data: node.id,
          delay: const Duration(milliseconds: 160),
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: c.panel,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: c.strong),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Text(
                node.label,
                style: UiText.sans(12, weight: FontWeight.w500, color: c.ink),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.38, child: rowCard()),
          child: rowCard(dragHighlight: draggingOver),
        );
      },
    );
  }
}

// ──────────────────────── 写作工坊 2.0：内联红绿修订 Diff 卡 ────────────────────────

/// 嵌在主笔对话流中的小号红绿修订 Diff 审批卡（替代顶栏第 3 个常驻 Tab，保留全屏展开入口）。
class WritingInlineDiffCard extends StatelessWidget {
  const WritingInlineDiffCard({
    super.key,
    required this.diff,
    required this.archivistEnabled,
    required this.autoIndexEnabled,
    required this.onApprove,
    required this.onReject,
  });

  final WritingPendingDiff diff;
  final bool archivistEnabled;
  final bool autoIndexEnabled;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  void _openFullDiffDialog(BuildContext context) {
    final c = context.ui;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: c.bg,
        insetPadding: const EdgeInsets.all(28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.strong),
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 860,
          height: 620,
          child: WritingDiffStage(
            diff: diff,
            archivistEnabled: archivistEnabled,
            onApprove: () {
              Navigator.pop(ctx);
              onApprove();
            },
            onReject: () {
              Navigator.pop(ctx);
              onReject();
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final previewLines = diff.diffLines.take(28).toList();
    final truncated = diff.diffLines.length > previewLines.length;

    return Container(
      key: const Key('writing-inline-diff-card'),
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.strong),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              color: c.panel,
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                Icon(Icons.difference_outlined, size: 14, color: c.amber),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    diff.relativePath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.mono(11.5, weight: FontWeight.w600, color: c.ink),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '-${diff.removedCount}',
                  style: UiText.mono(11, weight: FontWeight.w600, color: c.error),
                ),
                const SizedBox(width: 5),
                Text(
                  '+${diff.addedCount}',
                  style: UiText.mono(11, weight: FontWeight.w600, color: c.ok),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: '展开完整修订对比',
                  child: InkWell(
                    key: const Key('writing-inline-diff-expand'),
                    onTap: () => _openFullDiffDialog(context),
                    borderRadius: BorderRadius.circular(5),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.open_in_full_rounded,
                        size: 13.5,
                        color: c.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (diff.reason.trim().isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Text(
                diff.reason.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(11.5, color: c.muted),
              ),
            ),

          // Compact red/green hunk viewport
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final line in previewLines) _buildDiffRow(c, line),
                  if (truncated)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                      child: Text(
                        '… 其余 ${diff.diffLines.length - previewLines.length} 行变动可点击右上角展开查看',
                        style: UiText.mono(10.5, color: c.faint),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Footer actions (monochrome Geist primary)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            decoration: BoxDecoration(
              color: c.panel,
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    archivistEnabled && autoIndexEnabled
                        ? '确认后落盘 UTF-8 LF 并后台自动重核行号'
                        : '确认后落盘 UTF-8 LF（可单步撤回）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(11, color: c.faint),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  key: const Key('writing-inline-diff-reject'),
                  onTap: onReject,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.control,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      '打回',
                      style: UiText.sans(11.5, color: c.muted),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  key: const Key('writing-inline-diff-approve'),
                  onTap: onApprove,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.ink,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '确认写入',
                      style: UiText.sans(
                        11.5,
                        weight: FontWeight.w600,
                        color: c.bg,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiffRow(UiColors c, WritingDiffLine h) {
    final isAdd = h.kind == WritingDiffLineKind.added;
    final isDel = h.kind == WritingDiffLineKind.removed;
    final bg = isAdd
        ? c.ok.withValues(alpha: c.dark ? 0.14 : 0.11)
        : (isDel
              ? c.error.withValues(alpha: c.dark ? 0.14 : 0.11)
              : Colors.transparent);
    final prefix = isAdd ? '+' : (isDel ? '-' : ' ');
    final prefixColor = isAdd ? c.ok : (isDel ? c.error : c.faint);
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: Text(
              h.lineNumber > 0 ? '${h.lineNumber}' : '',
              textAlign: TextAlign.right,
              style: UiText.mono(10, color: c.faint),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            prefix,
            style: UiText.mono(11.5, weight: FontWeight.w700, color: prefixColor),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: SelectableText(
              h.text.isEmpty ? ' ' : h.text,
              style: UiText.sans(
                12.5,
                color: isDel ? c.muted.withValues(alpha: 0.85) : c.ink,
                height: 1.55,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
