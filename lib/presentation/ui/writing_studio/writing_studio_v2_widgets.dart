import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_scale.dart';
import '../kit/ui_text.dart';
import 'writing_studio_contract.dart';
import 'writing_studio_icons.dart';

/// 章节写入、待审、异常和索引状态。已归档章节不额外显示图标。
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

  bool get _needsSpin => _status == _ChapterVisualStatus.writing;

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
            : context.l10n.writing_writeError,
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
          _FreeNodeRow(
            key: ValueKey(nodes[i].id),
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
        if (onMoveNode != null)
          DragTarget<_DraggedNode>(
            onAcceptWithDetails: (d) => onMoveNode!(d.data.node.id, null, null),
            builder: (ctx, candidates, _) => Container(
              height: 10,
              alignment: Alignment.center,
              child: candidates.isEmpty
                  ? null
                  : Container(
                      height: 2,
                      color: WritingArchivistPalette.accent(c),
                    ),
            ),
          ),
      ],
    );
  }
}

typedef _DraggedNode = ({WritingFreeNode node, String? parent, int index});

enum _DropZone { before, inside, after }

class _FreeNodeRow extends StatefulWidget {
  const _FreeNodeRow({
    super.key,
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
  _DropZone? _zone;
  bool _canDrop(WritingFreeNode source) =>
      source.id != widget.node.id && source.children.every(_canDrop);

  _DropZone _zoneAt(BuildContext row, Offset offset) {
    final box = row.findRenderObject()! as RenderBox;
    final y = box.globalToLocal(offset).dy / box.size.height;
    if (widget.node.isFolder && y > .28 && y < .72) return _DropZone.inside;
    return y < .5 ? _DropZone.before : _DropZone.after;
  }

  void _move(_DraggedNode source, _DropZone zone) {
    final move = widget.onMoveNode!;
    if (zone == _DropZone.inside) {
      move(source.node.id, widget.node.id, null);
      return;
    }
    // 存储层先移除源项，向下移动时插入位置需前移一位。
    var index = widget.indexInParent + (zone == _DropZone.after ? 1 : 0);
    if (source.parent == widget.parentId) {
      if (source.index < index) index--;
      if (source.index == index) return;
    }
    move(source.node.id, widget.parentId, index);
  }

  bool _hover = false;
  bool _menuOpen = false;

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
        leading = UiGlyph(
          WritingGlyphs.volume,
          size: 16,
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

    Widget menuButton() => UiAnchoredMenu(
      right: true,
      width: 164,
      monochrome: true,
      // 指针移入弹出菜单时仍需保留按钮，避免触发器卸载。
      onOpened: () => setState(() => _menuOpen = true),
      onClosed: () {
        if (mounted) setState(() => _menuOpen = false);
      },
      items: [
        if (widget.onRenameNode != null)
          UiMenuItem(
            label: '重命名',
            onTap: () => widget.onRenameNode?.call(node),
          ),
        if (widget.onSetNodeKind != null && !node.isFolder && !node.isBook) ...[
          if (!node.isIndex)
            UiMenuItem(
              label: '标记为资料索引',
              onTap: () => widget.onSetNodeKind?.call(
                node.id,
                WritingFreeNodeKind.indexDoc,
              ),
            ),
          if (!node.isScratchpad)
            UiMenuItem(
              label: '标记为草稿纸',
              onTap: () => widget.onSetNodeKind?.call(
                node.id,
                WritingFreeNodeKind.scratchpad,
              ),
            ),
          if (node.kind != WritingFreeNodeKind.doc)
            UiMenuItem(
              label: '恢复为普通文档',
              onTap: () => widget.onSetNodeKind?.call(
                node.id,
                WritingFreeNodeKind.doc,
              ),
            ),
        ],
        if (widget.onMoveNode != null && widget.depth > 0)
          UiMenuItem(
            label: '移出到顶层',
            onTap: () => widget.onMoveNode?.call(node.id, null, null),
          ),
        if (widget.onRemoveNode != null)
          UiMenuItem(
            label: '从侧栏移除',
            danger: true,
            divider:
                widget.onRenameNode != null ||
                widget.onSetNodeKind != null ||
                (widget.onMoveNode != null && widget.depth > 0),
            onTap: () => widget.onRemoveNode?.call(node),
          ),
      ],
      trigger: (open) => Tooltip(
        message: '节点操作',
        child: InkWell(
          onTap: open,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(Icons.more_horiz_rounded, size: 13.5, color: c.faint),
          ),
        ),
      ),
    );

    // 菜单只切换可见性；悬停位移按物理像素对齐并整行合成，避免图标与文字错帧或停稳后错位。
    final lift = _hover && !MediaQuery.disableAnimationsOf(context);
    final pixelRatio =
        MediaQuery.devicePixelRatioOf(context) * UiScale.factorOf(context);
    final targetDy = pixelRatio > 0
        ? (-1.0 * pixelRatio).roundToDouble() / pixelRatio
        : -1.0;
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
              padding: EdgeInsets.fromLTRB(leftPad, 5, 6, 5),
              decoration: BoxDecoration(
                color: dragHighlight || isActiveBook
                    ? WritingArchivistPalette.soft(c)
                    : isActive
                    ? c.hover
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              foregroundDecoration: dragHighlight || isActiveBook
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: dragHighlight
                            ? archAccent
                            : WritingArchivistPalette.border(c),
                      ),
                    )
                  : null,
              child: TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 110),
                curve: Curves.easeOutCubic,
                tween: Tween(end: lift && !dragHighlight ? targetDy : 0.0),
                builder: (_, dy, child) {
                  final snappedDy = pixelRatio > 0
                      ? (dy * pixelRatio).roundToDouble() / pixelRatio
                      : dy;
                  return Transform.translate(
                    offset: Offset(0, snappedDy),
                    transformHitTests: false,
                    child: child,
                  );
                },
                child: RepaintBoundary(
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
                      if (trailing != null) ...[
                        const SizedBox(width: 5),
                        trailing,
                      ],
                      if (hasMenu)
                        SizedBox(
                          width: 20,
                          height: 18,
                          child: _hover || _menuOpen ? menuButton() : null,
                        ),
                    ],
                  ),
                ),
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

    final row = widget.onMoveNode == null
        ? rowCard()
        : Builder(
            builder: (rowContext) => DragTarget<_DraggedNode>(
              onWillAcceptWithDetails: (d) => _canDrop(d.data.node),
              onMove: (d) {
                if (!_canDrop(d.data.node)) return;
                final zone = _zoneAt(rowContext, d.offset);
                if (zone != _zone) setState(() => _zone = zone);
              },
              onLeave: (_) => setState(() => _zone = null),
              onAcceptWithDetails: (d) {
                setState(() => _zone = null);
                _move(d.data, _zoneAt(rowContext, d.offset));
              },
              builder: (ctx, candidates, _) => Draggable<_DraggedNode>(
                data: (
                  node: node,
                  parent: widget.parentId,
                  index: widget.indexInParent,
                ),
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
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
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                  ),
                ),
                childWhenDragging: Opacity(opacity: 0.38, child: rowCard()),
                child: rowCard(dragHighlight: _zone == _DropZone.inside),
              ),
            ),
          );
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row,
            if (node.isFolder && node.expanded)
              for (var i = 0; i < node.children.length; i++)
                _FreeNodeRow(
                  key: ValueKey(node.children[i].id),
                  node: node.children[i],
                  parentId: node.id,
                  indexInParent: i,
                  depth: widget.depth + 1,
                  activeDocPath: widget.activeDocPath,
                  docViewVisible: widget.docViewVisible,
                  activeWorld: widget.activeWorld,
                  onOpenDocument: widget.onOpenDocument,
                  onSelectBook: widget.onSelectBook,
                  onToggleFolder: widget.onToggleFolder,
                  onRenameNode: widget.onRenameNode,
                  onSetNodeKind: widget.onSetNodeKind,
                  onMoveNode: widget.onMoveNode,
                  onRemoveNode: widget.onRemoveNode,
                ),
          ],
        ),
        if (_zone == _DropZone.before || _zone == _DropZone.after)
          Positioned(
            left: widget.depth * 14.0 + 4,
            right: 4,
            top: _zone == _DropZone.before ? 0 : null,
            bottom: _zone == _DropZone.after ? 0 : null,
            child: IgnorePointer(
              child: Container(
                key: Key('writing-insert-${_zone!.name}'),
                height: 2,
                color: archAccent,
              ),
            ),
          ),
      ],
    );
  }
}
