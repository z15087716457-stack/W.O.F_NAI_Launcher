import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../widgets/common/studio_icons.dart';
import '../kit/ui_block_pill.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_menu.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'blocks_contract.dart';
import 'blocks_parts.dart';
import 'blocks_rag_badge.dart';

/// 生图页块库侧栏（原型 `.dock`，默认宽 300，宽度由外面的 `BlockLibraryPanelSlot` 定）：
/// 标题行 44 · 搜索 32 · 一行分类筛选 · 收藏 / 最近使用置顶 · 文件夹树 · 底部提示 34。
/// 悬停药丸 180ms 后在侧栏右缘外 10 弹出预览卡；点击插到光标处，拖进提示词放到指定位置，右键更多。
class BlocksDock extends StatefulWidget {
  const BlocksDock({
    super.key,
    required this.data,
    required this.actions,
    this.selection,
  });

  final BlocksDockViewData data;
  final BlocksDockActions actions;
  final BlocksDockSelection? selection;

  /// 分组预览先显示这么多块。
  static const groupPreview = 12;

  @override
  State<BlocksDock> createState() => _BlocksDockState();
}

class _BlocksDockState extends State<BlocksDock> {
  final _portal = OverlayPortalController();
  final _key = GlobalKey();
  final _scrollStorage = PageStorageBucket();
  Timer? _hoverTimer;
  BlockData? _hover;
  Rect? _hoverRect;
  UiPopoverAnchor? _menu;
  List<UiMenuItem> _menuItems = const [];

  BlocksDockViewData get d => widget.data;
  BlocksDockActions get a => widget.actions;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _portal.show();
    });
  }

  @override
  void dispose() {
    _hoverTimer?.cancel();
    super.dispose();
  }

  void _enter(BlockData b, BuildContext pill) {
    _hoverTimer?.cancel();
    _hoverTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || !pill.mounted) return;
      final box = pill.findRenderObject()! as RenderBox;
      setState(() {
        _hover = b;
        _hoverRect = UiScale.globalRectOf(box);
      });
    });
  }

  void _exit() {
    _hoverTimer?.cancel();
    if (_hover != null) setState(() => _hover = null);
  }

  void _scheduleExit() {
    _hoverTimer?.cancel();
    _hoverTimer = Timer(const Duration(milliseconds: 160), _exit);
  }

  void _openMenu(BlockData b, Offset at) {
    final l10n = context.l10n;
    final isZh = l10n.localeName.startsWith('zh');
    final isText = d.insertMode == BlockInsertMode.text;
    final altMode = isText ? BlockInsertMode.block : BlockInsertMode.text;
    _exit();
    setState(() {
      _menu = UiPopoverAnchor(at);
      _menuItems = [
        UiMenuItem(
          glyph: UiGlyphs.plus,
          label: isText
              ? (isZh ? '以纯文本插到光标处' : 'Insert as plain text')
              : l10n.blocks_insertAtCursor,
          onTap: () => a.onInsert(b.id),
        ),
        if (a.onInsertWithMode case final insertWithMode?)
          UiMenuItem(
            glyph: isText ? UiGlyphs.box : UiGlyphs.pencil,
            label: isText
                ? (isZh ? '临时以块插入' : 'Insert as block')
                : (isZh ? '临时以纯文本插入' : 'Insert as plain text'),
            onTap: () => insertWithMode(b.id, altMode),
          ),
        UiMenuItem(
          glyph: UiGlyphs.pencil,
          label: l10n.blocks_edit,
          onTap: () => a.onEdit(b.id),
        ),
        UiMenuItem(
          glyph: UiGlyphs.star,
          label: b.favorite ? l10n.blocks_unfavorite : l10n.blocks_favorite,
          onTap: () => a.onSetFavorite(b.id, !b.favorite),
        ),
        UiMenuItem(
          glyph: UiGlyphs.box,
          label: l10n.blocks_addToPalette,
          onTap: () => a.onAddToPalette(b.id),
        ),
        UiMenuItem(
          glyph: UiGlyphs.external,
          label: l10n.blocks_showInLibrary,
          divider: true,
          onTap: () => a.onShowInLibrary(b.id),
        ),
      ];
    });
  }

  Widget _pill(BlockData b) => Builder(
    builder: (ctx) {
      if (widget.selection case final selection?) {
        final added = selection.added.contains(b.id);
        final selected = selection.selected.contains(b.id);
        final enabled = !added && b.atoms.isNotEmpty;
        final c = ctx.ui;
        return Semantics(
          button: true,
          enabled: enabled,
          selected: selected || added,
          child: MouseRegion(
            cursor: enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => _enter(b, ctx),
            onExit: (_) => _scheduleExit(),
            child: GestureDetector(
              key: Key('dock-pill-${b.id}'),
              onTap: enabled
                  ? () {
                      _exit();
                      selection.onToggle(b.id);
                    }
                  : null,
              child: Opacity(
                opacity: enabled ? 1 : .55,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    BlockPill(b, open: selected || _hover?.id == b.id),
                    if (selected || added)
                      Positioned(
                        right: -3,
                        top: -4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: added ? c.muted : c.brand,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: UiGlyph(
                              UiGlyphs.check,
                              size: 10,
                              color: c.onBrand,
                              strokeWidth: 3,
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
      }
      final pill = BlockPill(b, open: _hover?.id == b.id);
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _enter(b, ctx),
        onExit: (_) => _scheduleExit(),
        child: GestureDetector(
          key: Key('dock-pill-${b.id}'),
          onTap: () {
            _exit();
            a.onInsert(b.id);
          },
          onSecondaryTapUp: (e) => _openMenu(b, e.globalPosition),
          child: Draggable<Object>(
            data: a.dragDataOf(b.id),
            // 页面在分支 Navigator 内，预览须与积木浮窗同处根浮层，
            // 否则拖到浮窗上方时会被卡片遮住。
            rootOverlay: true,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            onDragStarted: _exit,
            feedback: Material(
              type: MaterialType.transparency,
              child: UiBlockPill(
                label: b.title,
                color: b.color,
                icon: b.icon,
                look: b.look,
                dragging: true,
                translationMark: context.l10n.blocks_translationMark,
              ),
            ),
            childWhenDragging: Opacity(opacity: .35, child: pill),
            child: pill,
          ),
        ),
      );
    },
  );

  Widget _pills(Iterable<BlockData> blocks) => Wrap(
    spacing: widget.selection == null ? 4 : 8,
    runSpacing: widget.selection == null ? 5 : 9,
    children: [for (final b in blocks) _pill(b)],
  );

  Widget _section({
    required Widget icon,
    required String title,
    int? count,
    required List<BlockData> blocks,
    Key? key,
  }) {
    final c = context.ui;
    final lab = widget.selection != null;
    return Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 22,
            child: Row(
              spacing: 6,
              children: [
                icon,
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: lab ? c.labSub : c.muted,
                    ),
                  ),
                ),
                if (count != null)
                  Text(
                    '$count',
                    style: UiText.mono(11, color: lab ? c.labSoft : c.faint),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          _pills(blocks),
        ],
      ),
    );
  }

  Widget _folderSection(
    BlocksDockGroup group,
    double maxIndent,
    double previewMaxHeight,
  ) {
    final c = context.ui;
    final l10n = context.l10n;
    final lab = widget.selection != null;
    final muted = lab ? c.labSub : c.muted;
    final faint = lab ? c.labSoft : c.faint;
    final ink = lab ? c.labInk : c.ink;
    final hover = lab ? c.labHover : null;
    final focused = d.filter.folderId == group.id;
    final canExpand = !focused && (group.hasChildren || group.count > 0);
    final indent = math.min(group.depth * 13.0, maxIndent);
    final glyph = canExpand
        ? (group.expanded ? UiGlyphs.chevronDown : UiGlyphs.chevronRight)
        : UiGlyphs.minus;
    final border = BorderRadius.circular(5);
    return Padding(
      key: Key('dock-group-${group.id}'),
      padding: EdgeInsets.fromLTRB(8 + indent, 0, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                if (focused)
                  SizedBox.square(
                    dimension: 30,
                    child: IconButton(
                      key: const Key('dock-folder-back'),
                      padding: EdgeInsets.zero,
                      tooltip: l10n.blocks_back,
                      icon: UiGlyph(UiGlyphs.arrowLeft, size: 15, color: muted),
                      onPressed: () =>
                          a.onFilterChanged(const BlocksDockFilter.all()),
                    ),
                  ),
                Expanded(
                  child: Semantics(
                    expanded: canExpand ? group.expanded : null,
                    child: InkWell(
                      key: Key('dock-group-toggle-${group.id}'),
                      borderRadius: border,
                      hoverColor: hover,
                      onTap: canExpand
                          ? () => a.onToggleGroup(group.id, !group.expanded)
                          : null,
                      child: SizedBox(
                        height: 30,
                        child: Row(
                          spacing: 5,
                          children: [
                            if (!focused)
                              UiGlyph(glyph, size: 13, color: muted),
                            UiGlyph(
                              group.id.isEmpty
                                  ? UiGlyphs.inbox
                                  : UiGlyphs.folder,
                              size: 14,
                              color: muted,
                            ),
                            Expanded(
                              child: Tooltip(
                                message: group.name,
                                child: Text(
                                  group.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(12, color: ink),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (!focused && group.count > 0)
                  InkWell(
                    key: Key('dock-group-all-${group.id}'),
                    borderRadius: border,
                    hoverColor: hover,
                    onTap: () => a.onFilterChanged(
                      group.id.isEmpty
                          ? const BlocksDockFilter.uncategorized()
                          : BlocksDockFilter.folder(group.id),
                    ),
                    child: SizedBox(
                      height: 30,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Center(
                          child: Text(
                            l10n.blocks_allN(group.count),
                            style: UiText.sans(11.5, color: muted),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '${group.count}',
                      style: UiText.mono(11, color: faint),
                    ),
                  ),
              ],
            ),
          ),
          if ((focused || group.expanded) && group.blocks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 18, top: 3, bottom: 5),
              child: !focused && group.blocks.length > BlocksDock.groupPreview
                  ? _DockGroupPreview(
                      blocks: group.blocks,
                      maxHeight: previewMaxHeight,
                      buildPills: _pills,
                      onToggle: _exit,
                    )
                  : _pills(group.blocks),
            ),
        ],
      ),
    );
  }

  List<Widget> _sections(double maxIndent, double previewMaxHeight) {
    final c = context.ui;
    final l10n = context.l10n;
    final searching = d.query.trim().isNotEmpty;

    return <Widget>[
      if (d.loading)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: UiSpinner(size: 18)),
        )
      else if (searching) ...[
        _section(
          key: const Key('dock-results'),
          icon: UiGlyph(UiGlyphs.search, size: 13, color: c.muted),
          title: l10n.blocks_searchResults,
          count: d.results.length,
          blocks: d.results,
        ),
        if (d.results.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Text(
              l10n.blocks_noResults,
              style: UiText.sans(12, color: c.faint),
            ),
          ),
      ] else if (d.total == 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
          child: Column(
            spacing: 10,
            children: [
              Icon(StudioIcons.promptBlocks, size: 28, color: c.faint),
              Text(
                widget.selection == null
                    ? l10n.blocks_dockEmpty
                    : l10n.styleLabNoBlocks,
                textAlign: TextAlign.center,
                style: UiText.sans(12.5, color: c.muted, height: 1.6),
              ),
              if (widget.selection == null)
                UiBtn(
                  size: UiBtnSize.small,
                  onTap: a.onCreate,
                  children: [
                    const UiGlyph(UiGlyphs.plus, size: 13),
                    Text(l10n.blocks_newBlock),
                  ],
                ),
            ],
          ),
        )
      else ...[
        if (d.favorites.isNotEmpty)
          _section(
            key: const Key('dock-favorites'),
            icon: UiGlyph(UiGlyphs.star, size: 13, filled: true, color: c.star),
            title: l10n.blocks_favorites,
            blocks: d.favorites,
          ),
        if (d.recent.isNotEmpty)
          _section(
            key: const Key('dock-recent'),
            icon: UiGlyph(
              UiGlyphs.clock,
              size: 13,
              color: widget.selection == null ? c.muted : c.labSub,
            ),
            title: l10n.blocks_recent,
            blocks: d.recent,
          ),
        if ((d.favorites.isNotEmpty || d.recent.isNotEmpty) &&
            d.groups.isNotEmpty)
          Container(
            height: 1,
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            color: widget.selection == null ? c.line : c.labLine,
          ),
        if (d.groups.isNotEmpty)
          Column(
            key: const Key('dock-folder-tree'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final group in d.groups)
                _folderSection(group, maxIndent, previewMaxHeight),
            ],
          ),
        if (d.filter.favorites && d.favorites.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
            child: Text(
              widget.selection == null
                  ? l10n.blocks_noFavorites
                  : l10n.blocks_noResults,
              style: UiText.sans(12, color: c.faint),
            ),
          ),
      ],
      const SizedBox(height: 10),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final dock = Container(
      key: _key,
      decoration: widget.selection == null
          ? BoxDecoration(
              color: c.bg,
              border: Border(right: BorderSide(color: c.line)),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.selection == null)
            SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.only(left: 11, right: 4),
                child: Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: Row(
                        spacing: 5,
                        children: [
                          Icon(
                            StudioIcons.promptBlocks,
                            size: 16,
                            color: c.muted,
                          ),
                          Flexible(
                            child: Text(
                              l10n.blocks_title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                13.5,
                                weight: FontWeight.w700,
                                color: c.ink,
                              ),
                            ),
                          ),
                          _Count(d.total),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 2,
                      children: [
                        if (a.onInsertModeChanged case final onModeChanged?)
                          Padding(
                            padding: const EdgeInsets.only(right: 3),
                            child: Builder(
                              builder: (context) {
                                final isText =
                                    d.insertMode == BlockInsertMode.text;
                                final isZh = l10n.localeName.startsWith('zh');
                                return Tooltip(
                                  message: isText
                                      ? (isZh
                                            ? '当前：纯文本插入（直接展开词条，附带参数仅块模式生效；点击切回块）'
                                            : 'Mode: Plain text (expands prompt directly; click to switch to block)')
                                      : (isZh
                                            ? '当前：块插入（点击切换为直接展开纯文本插入）'
                                            : 'Mode: Block pill (click to switch to plain text insertion)'),
                                  child: UiPressable(
                                    key: const Key('dock-insert-mode-toggle'),
                                    onTap: () => onModeChanged(
                                      isText
                                          ? BlockInsertMode.block
                                          : BlockInsertMode.text,
                                    ),
                                    builder: (context, hover) => Container(
                                      height: 24,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isText
                                            ? c.accent.withValues(
                                                alpha: hover ? .22 : .14,
                                              )
                                            : (hover ? c.hover : c.control),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: isText
                                              ? c.accent.withValues(alpha: .48)
                                              : c.line,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 3,
                                        children: [
                                          isText
                                              ? Icon(
                                                  Icons.title_rounded,
                                                  size: 12.5,
                                                  color: c.accent,
                                                )
                                              : Icon(
                                                  StudioIcons.promptBlocks,
                                                  size: 12,
                                                  color: c.muted,
                                                ),
                                          Text(
                                            isText
                                                ? (isZh ? '文本' : 'Text')
                                                : (isZh ? '块' : 'Block'),
                                            style: UiText.sans(
                                              11,
                                              weight: isText
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: isText
                                                  ? c.accent
                                                  : c.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        UiIconBox(
                          key: const Key('dock-create'),
                          glyph: UiGlyphs.plus,
                          glyphSize: 17,
                          size: 26,
                          tooltip: l10n.blocks_newBlock,
                          onTap: a.onCreate,
                        ),
                        UiIconBox(
                          key: const Key('dock-library'),
                          glyph: UiGlyphs.external,
                          size: 26,
                          tooltip: l10n.blocks_openLibrary,
                          onTap: a.onOpenLibrary,
                        ),
                        UiIconBox(
                          key: const Key('dock-close'),
                          glyph: UiGlyphs.close,
                          glyphSize: 16,
                          size: 26,
                          tooltip: l10n.blocks_close,
                          onTap: a.onClose,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: UiSearchField(
              key: const Key('dock-search'),
              value: d.query,
              height: widget.selection == null ? 32 : 36,
              hintColor: widget.selection == null ? null : c.labSoft,
              fillColor: widget.selection == null
                  ? null
                  : (c.dark ? c.labCompose : c.labField),
              borderColor: widget.selection == null ? null : c.labLine,
              hint: l10n.blocks_searchHint,
              onChanged: a.onQueryChanged,
              trailing: d.rag.enabled ? BlocksRagBadge(data: d.rag) : null,
            ),
          ),
          _Chips(
            data: d,
            onChanged: a.onFilterChanged,
            labTone: widget.selection != null,
          ),
          Container(
            height: 1,
            color: widget.selection == null ? c.line : c.labLine,
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollUpdateNotification) _exit();
                return false;
              },
              child: LayoutBuilder(
                builder: (context, constraints) => PageStorage(
                  bucket: _scrollStorage,
                  child: SingleChildScrollView(
                    key: PageStorageKey((d.filter, d.query.trim().isNotEmpty)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _sections(
                        constraints.maxWidth / 4,
                        math.min(360.0, constraints.maxHeight / 2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.selection == null)
            Container(
              key: const Key('dock-footer'),
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              alignment: Alignment.centerLeft,
              child: Text(
                d.insertMode == BlockInsertMode.text
                    ? (l10n.localeName.startsWith('zh')
                          ? '单击 / 拖拽：直接展开纯文本插入 · 右键更多'
                          : 'Click / drag to insert plain text · Right-click for more')
                    : l10n.blocks_dockHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(
                  11.5,
                  color: d.insertMode == BlockInsertMode.text
                      ? c.accent
                      : c.faint,
                ),
              ),
            ),
        ],
      ),
    );

    return UiPopover(
      anchor: _menu,
      onDismiss: () => setState(() => _menu = null),
      builder: (_) => UiMenu(
        items: _menuItems,
        onClose: () => setState(() => _menu = null),
      ),
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _preview,
        child: dock,
      ),
    );
  }

  /// 按卡片实际尺寸与药丸居中对齐；靠近窗口边缘时避边并连接两者中线。
  Widget _preview(BuildContext context) {
    final b = _hover;
    final r = _hoverRect;
    final dockBox = _key.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (b == null || r == null || dockBox == null || overlay == null) {
      return const SizedBox.shrink();
    }
    final dockRight = overlay
        .globalToLocal(dockBox.localToGlobal(Offset(dockBox.size.width, 0)))
        .dx;
    // A preview that covers the pill would prevent selecting it.
    if (widget.selection != null && overlay.size.width - dockRight < 318) {
      return const SizedBox.shrink();
    }
    final pill = Rect.fromPoints(
      overlay.globalToLocal(r.topLeft),
      overlay.globalToLocal(r.bottomRight),
    );
    final line = _PreviewLine();
    final reduce = MediaQuery.disableAnimationsOf(context);
    final c = context.ui;
    return Positioned.fill(
      child: CustomMultiChildLayout(
        delegate: _PreviewLayout(pill: pill, dockRight: dockRight, line: line),
        children: [
          LayoutId(
            id: _PreviewPart.line,
            child: IgnorePointer(
              child: CustomPaint(
                key: const Key('dock-preview-connector'),
                painter: _DashPainter(c.strong, line),
              ),
            ),
          ),
          LayoutId(
            id: _PreviewPart.card,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(b.id),
              tween: Tween(begin: reduce ? 1 : 0, end: 1),
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(-4 * (1 - t), 0),
                  child: child,
                ),
              ),
              child: MouseRegion(
                onEnter: (_) => _hoverTimer?.cancel(),
                onExit: (_) => _scheduleExit(),
                child: SingleChildScrollView(
                  primary: false,
                  child: BlockHoverCard(
                    b,
                    positiveOnly: widget.selection != null,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DockGroupPreview extends StatefulWidget {
  const _DockGroupPreview({
    required this.blocks,
    required this.maxHeight,
    required this.buildPills,
    required this.onToggle,
  });

  final List<BlockData> blocks;
  final double maxHeight;
  final Widget Function(Iterable<BlockData>) buildPills;
  final VoidCallback onToggle;

  @override
  State<_DockGroupPreview> createState() => _DockGroupPreviewState();
}

class _DockGroupPreviewState extends State<_DockGroupPreview>
    with SingleTickerProviderStateMixin {
  /// 到顶／到底后在交接给外侧栏前吸收的滚轮缓冲量（约 2 格滚轮）。
  static const _edgeBufferThreshold = 200.0;

  /// 内部列表刚滚到边界后的最短惯性锁定时长。
  static const _edgeLockDuration = Duration(milliseconds: 260);

  /// 边界缓冲停顿超过此时长后重置累积量，避免稍后误触直接滚走外侧栏。
  static const _bufferIdleReset = Duration(milliseconds: 900);

  /// 交接给外侧栏后保持连续滚动的宽限期。
  static const _handoffGrace = Duration(milliseconds: 400);

  /// 外侧栏正在滚动时穿过本分组的直通宽限期。
  static const _outerActiveGrace = Duration(milliseconds: 320);

  /// 缓冲吸收时的轻柔视觉回弹最大位移（逻辑像素）。
  static const _maxEdgeNudge = 7.0;

  final _scroll = ScrollController(keepScrollOffset: false);
  late final AnimationController _nudgeController;
  ScrollPosition? _outerPosition;
  double _lastOuterPixels = 0;

  bool _expanded = false;
  bool _canScrollUp = false;
  bool _canScrollDown = false;
  bool _refreshPending = false;

  int _edgeBufferSign = 0;
  double _absorbedDelta = 0;
  int _handoffSign = 0;
  int _outerActiveSign = 0;
  bool _outerOwnsScroll = false;

  Timer? _cooldownTimer;
  Timer? _idleResetTimer;
  Timer? _handoffTimer;
  Timer? _outerActiveTimer;

  double _nudgeStart = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onInnerScroll);
    _nudgeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final outer = Scrollable.maybeOf(context)?.position;
    if (outer != _outerPosition) {
      _outerPosition?.removeListener(_onOuterScroll);
      _outerPosition = outer;
      _lastOuterPixels = outer?.hasPixels == true ? outer!.pixels : 0;
      _outerPosition?.addListener(_onOuterScroll);
    }
  }

  @override
  void dispose() {
    _resetEdgeBuffer();
    _outerPosition?.removeListener(_onOuterScroll);
    _scroll.removeListener(_onInnerScroll);
    _nudgeController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _resetEdgeBuffer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    _idleResetTimer?.cancel();
    _idleResetTimer = null;
    _handoffTimer?.cancel();
    _handoffTimer = null;
    _outerActiveTimer?.cancel();
    _outerActiveTimer = null;
    _edgeBufferSign = 0;
    _absorbedDelta = 0;
    _handoffSign = 0;
    _outerActiveSign = 0;
    _outerOwnsScroll = false;
    _clearNudge();
  }

  void _onOuterScroll() {
    final outer = _outerPosition;
    if (outer == null || !outer.hasPixels) return;
    final pixels = outer.pixels;
    final delta = pixels - _lastOuterPixels;
    _lastOuterPixels = pixels;
    if (delta.abs() < 0.01) return;
    _outerActiveSign = delta > 0 ? 1 : -1;
    _outerOwnsScroll = true;
    _outerActiveTimer?.cancel();
    _outerActiveTimer = Timer(_outerActiveGrace, () {
      _outerActiveSign = 0;
      _outerOwnsScroll = false;
    });
  }

  void _onInnerScroll() {
    _refreshEdges();
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    _outerOwnsScroll = false;
    _handoffSign = 0;
    _handoffTimer?.cancel();
    _edgeBufferSign = 0;
    _absorbedDelta = 0;
    _idleResetTimer?.cancel();
  }

  void _refreshEdges() {
    if (!mounted ||
        !_expanded ||
        !_scroll.hasClients ||
        !_scroll.position.hasContentDimensions) {
      return;
    }
    final up = _scroll.position.extentBefore > 0.5;
    final down = _scroll.position.extentAfter > 0.5;
    if (up != _canScrollUp || down != _canScrollDown) {
      setState(() {
        _canScrollUp = up;
        _canScrollDown = down;
      });
    }
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0 && !_refreshPending) {
      _refreshPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _refreshPending = false;
        _refreshEdges();
      });
    }
    return false;
  }

  void _refreshHandoffTimer(int sign) {
    _handoffSign = sign;
    _handoffTimer?.cancel();
    _handoffTimer = Timer(_handoffGrace, () {
      _handoffSign = 0;
    });
  }

  void _onPointerExit() {
    _edgeBufferSign = 0;
    _absorbedDelta = 0;
    _idleResetTimer?.cancel();
  }

  double get _currentNudgeOffset {
    if (_nudgeStart == 0) return 0;
    final t = Curves.easeOutCubic.transform(_nudgeController.value);
    return _nudgeStart * (1 - t);
  }

  void _triggerNudge(int sign) {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    final ratio = (_absorbedDelta / _edgeBufferThreshold).clamp(0.0, 1.0);
    final curved = Curves.easeOut.transform(ratio);
    _nudgeStart = -sign * (_maxEdgeNudge * (0.35 + 0.65 * curved));
    _nudgeController.forward(from: 0);
  }

  void _clearNudge() {
    if (_nudgeStart == 0 && _nudgeController.value == 1.0) return;
    _nudgeStart = 0;
    _nudgeController.value = 1.0;
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) return;

    final delta = event.scrollDelta.dy;
    if (delta == 0) return;
    final sign = delta > 0 ? 1 : -1;

    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target != position.pixels) {
      // 内部滚动容器已注册此次事件并会消费它，同步武装触边惯性锁定。
      _outerOwnsScroll = false;
      _handoffSign = 0;
      _handoffTimer?.cancel();
      _edgeBufferSign = 0;
      _absorbedDelta = 0;
      _idleResetTimer?.cancel();
      _cooldownTimer?.cancel();
      _cooldownTimer = Timer(_edgeLockDuration, () {});
      _clearNudge();
      return;
    }

    // 内部滚动已到达当前方向的顶／底边界。
    if (_handoffSign == sign && (_handoffTimer?.isActive ?? false)) {
      _refreshHandoffTimer(sign);
      return;
    }

    if (_outerOwnsScroll &&
        _outerActiveSign == sign &&
        (_outerActiveTimer?.isActive ?? false)) {
      _refreshHandoffTimer(sign);
      return;
    }

    if (_edgeBufferSign != sign) {
      _edgeBufferSign = sign;
      _absorbedDelta = 0;
    }

    final inCooldown = _cooldownTimer?.isActive ?? false;
    if (inCooldown) {
      _absorbedDelta = math.min(
        _absorbedDelta + delta.abs(),
        _edgeBufferThreshold,
      );
    } else {
      _absorbedDelta += delta.abs();
    }

    if (!inCooldown && _absorbedDelta > _edgeBufferThreshold) {
      _edgeBufferSign = 0;
      _absorbedDelta = 0;
      _idleResetTimer?.cancel();
      _clearNudge();
      _refreshHandoffTimer(sign);
      return;
    }

    _idleResetTimer?.cancel();
    _idleResetTimer = Timer(_bufferIdleReset, () {
      _edgeBufferSign = 0;
      _absorbedDelta = 0;
    });
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      if (!mounted) return;
      widget.onToggle();
      _triggerNudge(sign);
      (resolved as PointerScrollEvent).respond(allowPlatformDefault: false);
    });
  }

  Shader _edgeFadeShader(Rect bounds) {
    final fade = bounds.height > 0
        ? (14.0 / bounds.height).clamp(0.0, 0.12)
        : 0.0;
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        _canScrollUp ? const Color(0x00000000) : const Color(0xFF000000),
        const Color(0xFF000000),
        const Color(0xFF000000),
        _canScrollDown ? const Color(0x00000000) : const Color(0xFF000000),
      ],
      stops: [0.0, fade, 1.0 - fade, 1.0],
    ).createShader(bounds);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final pills = widget.buildPills(
      _expanded ? widget.blocks : widget.blocks.take(BlocksDock.groupPreview),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        if (_expanded)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: MouseRegion(
              onExit: (_) => _onPointerExit(),
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerSignal: _onWheel,
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: _onMetrics,
                  child: RawScrollbar(
                    controller: _scroll,
                    thumbVisibility: true,
                    thumbColor: c.faint,
                    thickness: 3,
                    radius: const Radius.circular(2),
                    child: ShaderMask(
                      key: const Key('dock-group-scroll-fade'),
                      shaderCallback: _edgeFadeShader,
                      blendMode: BlendMode.dstIn,
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(
                          context,
                        ).copyWith(scrollbars: false),
                        child: SingleChildScrollView(
                          controller: _scroll,
                          primary: false,
                          child: AnimatedBuilder(
                            animation: _nudgeController,
                            builder: (context, child) {
                              final dy = _currentNudgeOffset;
                              if (dy == 0) return child!;
                              return Transform.translate(
                                offset: Offset(0, dy),
                                child: child,
                              );
                            },
                            child: pills,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          pills,
        Semantics(
          expanded: _expanded,
          child: TextButton(
            style: TextButton.styleFrom(
              alignment: AlignmentDirectional.centerStart,
              foregroundColor: c.muted,
              overlayColor: c.ink,
              minimumSize: const Size(0, 26),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onPressed: () {
              widget.onToggle();
              final nextExpanded = !_expanded;
              _resetEdgeBuffer();
              setState(() {
                _expanded = nextExpanded;
                if (!nextExpanded) {
                  _canScrollUp = false;
                  _canScrollDown = false;
                }
              });
              if (nextExpanded) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _refreshEdges();
                });
              }
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                Text(
                  _expanded
                      ? l10n.blocks_collapseMore
                      : l10n.blocks_expandRemaining(
                          widget.blocks.length - BlocksDock.groupPreview,
                        ),
                  style: UiText.sans(11.5, weight: FontWeight.w500),
                ),
                UiGlyph(
                  _expanded ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                  size: 12,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

enum _PreviewPart { card, line }

// Layout fills the endpoints before painting, using the measured card size.
class _PreviewLine {
  Offset start = Offset.zero;
  Offset end = Offset.zero;
}

class _PreviewLayout extends MultiChildLayoutDelegate {
  _PreviewLayout({
    required this.pill,
    required this.dockRight,
    required this.line,
  });
  final Rect pill;
  final double dockRight;
  final _PreviewLine line;

  @override
  void performLayout(Size size) {
    final card = layoutChild(
      _PreviewPart.card,
      BoxConstraints(
        maxWidth: math.min(300, math.max(0, size.width - 16)),
        maxHeight: math.max(0, size.height - 16),
      ),
    );
    final left = (dockRight + 10)
        .clamp(8.0, math.max(8.0, size.width - card.width - 8))
        .toDouble();
    final top = (pill.center.dy - card.height / 2)
        .clamp(8.0, math.max(8.0, size.height - card.height - 8))
        .toDouble();
    positionChild(_PreviewPart.card, Offset(left, top));
    line.start = Offset(pill.right, pill.center.dy);
    line.end = Offset(left, top + card.height / 2);
    layoutChild(_PreviewPart.line, BoxConstraints.tight(size));
    positionChild(_PreviewPart.line, Offset.zero);
  }

  @override
  bool shouldRelayout(_PreviewLayout old) =>
      old.pill != pill || old.dockRight != dockRight || old.line != line;
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color, this.line);
  final Color color;
  final _PreviewLine line;
  Offset get start => line.start;
  Offset get end => line.end;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    final delta = end - start;
    final distance = delta.distance;
    if (distance == 0) return;
    final direction = delta / distance;
    for (var x = 0.0; x < distance; x += 6) {
      canvas.drawLine(
        start + direction * x,
        start + direction * math.min(distance, x + 3),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) =>
      old.color != color || old.line != line;
}

/// 标题旁的计数（原型 `.cnt`）：18 高、圆角 9、控件底、11 / w600。
class _Count extends StatelessWidget {
  const _Count(this.n);
  final int n;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      height: 18,
      constraints: const BoxConstraints(minWidth: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.control,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        '$n',
        style: UiText.sans(
          11,
          weight: FontWeight.w600,
          color: c.muted,
          height: 1.2,
        ),
      ),
    );
  }
}

/// 一行分类筛选（原型 `.fchip`）：26 高、圆角 13、12 号；选中是正文色实心 + 窗口底色字。
/// “全部”固定；其余标签由滚轮左右滑动，两端按剩余内容渐隐。
class _Chips extends StatefulWidget {
  const _Chips({
    required this.data,
    required this.onChanged,
    this.labTone = false,
  });
  final BlocksDockViewData data;
  final ValueChanged<BlocksDockFilter> onChanged;
  final bool labTone;

  @override
  State<_Chips> createState() => _ChipsState();
}

class _ChipsState extends State<_Chips> {
  final _scroll = ScrollController();
  bool _left = false;
  bool _right = false;
  bool _refreshPending = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_refresh);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted ||
        !_scroll.hasClients ||
        !_scroll.position.hasContentDimensions) {
      return;
    }
    final left = _scroll.position.extentBefore > .5;
    final right = _scroll.position.extentAfter > .5;
    if (left != _left || right != _right) {
      setState(() {
        _left = left;
        _right = right;
      });
    }
  }

  bool _metrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0 && !_refreshPending) {
      _refreshPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _refreshPending = false;
        _refresh();
      });
    }
    return false;
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) return;
    final delta = event.scrollDelta.dx != 0
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (delta == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      if (!mounted || !_scroll.hasClients) return;
      final current = _scroll.position;
      _scroll.jumpTo(
        (current.pixels + delta).clamp(
          current.minScrollExtent,
          current.maxScrollExtent,
        ),
      );
      (resolved as PointerScrollEvent).respond(allowPlatformDefault: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final onChanged = widget.onChanged;
    final c = context.ui;
    final l10n = context.l10n;
    Widget chip(BlocksDockFilter f, String label, {int? count, String? glyph}) {
      final on = data.filter == f;
      final lab = widget.labTone;
      return UiPressable(
        key: Key('dock-chip-${f.favorites ? 'fav' : f.folderId ?? 'all'}'),
        onTap: () => onChanged(f),
        builder: (context, hover) {
          final fg = lab
              ? (on
                    ? c.labTint
                    : hover
                    ? c.labInk
                    : c.labSub)
              : (on ? c.bg : c.muted);
          return Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: lab
                  ? (on
                        ? c.labPick
                        : hover
                        ? c.labHover
                        : null)
                  : (on ? c.ink : (hover ? c.hover : null)),
              border: lab && on
                  ? Border.all(color: c.labTint.withValues(alpha: .35))
                  : null,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                if (glyph != null) UiGlyph(glyph, size: 12, color: fg),
                Text(
                  label,
                  style: UiText.sans(
                    12,
                    weight: on ? FontWeight.w600 : FontWeight.w400,
                    color: fg,
                    height: 1.2,
                  ),
                ),
                if (count != null)
                  Opacity(
                    opacity: .7,
                    child: Text(
                      '$count',
                      style: UiText.mono(10.5, color: fg, height: 1.2),
                    ),
                  ),
              ],
            ),
          );
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Row(
        children: [
          chip(const BlocksDockFilter.all(), l10n.blocks_filterAll),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: UiVSep(key: Key('dock-chips-divider'), height: 14),
          ),
          Expanded(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _metrics,
              child: Listener(
                onPointerSignal: _wheel,
                child: ShaderMask(
                  key: const Key('dock-chips-fade'),
                  shaderCallback: (r) => LinearGradient(
                    colors: [
                      _left ? const Color(0x00000000) : const Color(0xFF000000),
                      const Color(0xFF000000),
                      const Color(0xFF000000),
                      _right
                          ? const Color(0x00000000)
                          : const Color(0xFF000000),
                    ],
                    stops: const [0, .08, .92, 1],
                  ).createShader(r),
                  blendMode: BlendMode.dstIn,
                  child: SingleChildScrollView(
                    key: const Key('dock-chips-scroll'),
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 2,
                      children: [
                        chip(
                          const BlocksDockFilter.favorites(),
                          l10n.blocks_favorites,
                          glyph: UiGlyphs.star,
                        ),
                        for (final ch in [
                          ...data.chips.where((chip) => chip.count != 0),
                          ...data.chips.where((chip) => chip.count == 0),
                        ])
                          chip(
                            BlocksDockFilter.folder(ch.id),
                            ch.name,
                            count: ch.count,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
