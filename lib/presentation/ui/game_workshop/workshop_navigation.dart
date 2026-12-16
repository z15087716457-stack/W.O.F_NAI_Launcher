part of 'game_workshop_view.dart';

const _symbols = <String, String>{
  'file': UiGlyphs.file,
  'journal': 'M5 3H20V21H5Z M3 7h4M3 12h4M3 17h4M10 8h6M10 12h5',
  'backpack':
      'M8 6V4Q8 2 10 2H14Q16 2 16 4V6M4 19V11Q4 6 9 6H15Q20 6 20 11V19Q20 22 17 22H7Q4 22 4 19Z M8 21V14H16V21M10 10H14',
  'mail': 'M3 5H21V19H3Z M3 6L12 13L21 6',
  'map': 'M3 5L9 3L15 6L21 4V19L15 21L9 18L3 20Z M9 3V18M15 6V21',
  'actor': UiGlyphs.user,
  'clock': UiGlyphs.clock,
  'art': UiGlyphs.image,
  'box': UiGlyphs.box,
  'table': UiGlyphs.grid,
  'graph': UiGlyphs.branch,
  'list': UiGlyphs.list,
  'book': UiGlyphs.book,
  'dice': UiGlyphs.dice,
  'star': UiGlyphs.star,
  'spark': UiGlyphs.spark,
  'tag': UiGlyphs.tag,
  'heart': UiGlyphs.heart,
  'globe': UiGlyphs.globe,
  'layers': UiGlyphs.layers,
};
const _badges = {
  '': UiGlyphs.ban,
  'star': UiGlyphs.star,
  'plus': UiGlyphs.plus,
  'check': UiGlyphs.check,
  'pin': UiGlyphs.pin,
  'clock': UiGlyphs.clock,
  'lock': UiGlyphs.lock,
};

Widget _symbol(
  BuildContext ctx,
  String icon,
  String badge, {
  double size = 16,
}) {
  final c = ctx.ui;
  return Stack(
    clipBehavior: Clip.none,
    children: [
      UiGlyph(_symbols[icon] ?? UiGlyphs.file, color: c.muted, size: size),
      if (badge.isNotEmpty && _badges.containsKey(badge))
        Positioned(
          bottom: -size * .15,
          right: -size * .19,
          child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.bg),
            child: UiGlyph(_badges[badge]!, size: size * .68, color: c.goldInk),
          ),
        ),
    ],
  );
}

class _ManageRow extends StatefulWidget {
  const _ManageRow({
    super.key,
    required this.name,
    required this.leading,
    required this.menu,
    required this.selected,
    required this.tap,
    this.rename,
    this.height = 34,
    this.indent = 10,
    this.project = false,
  });
  final Widget leading;
  final String name;
  final List<UiMenuItem> menu;
  final bool selected, project;
  final VoidCallback tap;
  final ValueChanged<String>? rename;
  final double height, indent;
  @override
  State<_ManageRow> createState() => _ManageRowState();
}

class _ManageRowState extends State<_ManageRow> {
  bool editing = false;
  DateTime? lastClick;
  void tap() {
    final now = DateTime.now();
    if (widget.rename != null &&
        lastClick != null &&
        now.difference(lastClick!) < const Duration(milliseconds: 350)) {
      lastClick = null;
      setState(() => editing = true);
    } else {
      lastClick = now;
      widget.tap();
    }
  }

  void finish(String name) {
    if (!editing) return;
    setState(() => editing = false);
    final value = name.trim();
    if (value.isNotEmpty && value != widget.name) widget.rename!(value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    if (editing) {
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => finish(''),
        },
        child: Padding(
          padding: EdgeInsets.only(left: widget.indent),
          child: UiTextInput(
            value: widget.name,
            autofocus: true,
            selectAll: true,
            onSubmitted: finish,
            height: widget.height,
          ),
        ),
      );
    }
    return UiAnchoredMenu(
      items: [
        if (widget.rename != null)
          UiMenuItem(
            label: l.common_rename,
            glyph: UiGlyphs.pencil,
            onTap: () => setState(() => editing = true),
          ),
        ...widget.menu,
      ],
      trigger: (open) => UiPressable(
        onTap: tap,
        onSecondaryTap: open,
        builder: (_, hover) => Container(
          height: widget.height,
          padding: EdgeInsets.only(left: widget.indent, right: 4),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.control
                : hover
                ? c.hover
                : null,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            spacing: 9,
            children: [
              widget.leading,
              Expanded(
                child: Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    widget.height < 32 ? 12.5 : 13,
                    color: c.ink,
                    weight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (hover)
                UiIconBox(
                  glyph: UiGlyphs.more,
                  tooltip: l.localGallery_moreActions,
                  onTap: open,
                )
              else if (widget.project && widget.selected)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: UiGlyph(UiGlyphs.check, color: c.accent),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _WorkshopNavigation on _GameWorkshopViewState {
  Future<bool> _confirmDrop(
    String title,
    String name,
    String detail, {
    String? action,
  }) async {
    final l = context.l10n;
    return await showStudioDialog<bool>(
          context: context,
          builder: (ctx) => StudioDialogFrame(
            title: title,
            subtitle: name,
            glyph: UiGlyphs.trash,
            danger: true,
            width: 415,
            body: Text(
              detail,
              style: UiText.sans(13, color: ctx.ui.muted, height: 1.65),
            ),
            actions: [
              StudioDialogBtn(
                label: l.common_cancel,
                onPressed: () => Navigator.pop(ctx),
              ),
              StudioDialogBtn(
                label: action ?? title,
                tone: StudioDialogBtnTone.danger,
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _commitPage(GameProject p, VoidCallback action, {bool leave = false}) {
    if (p != project || !_flush()) return;
    _edit(action);
    _flush();
    if (leave) _show(null);
  }

  String _pageName(WorkshopPage page) => page.name.isNotEmpty
      ? page.name
      : page is GameEditor
      ? context.l10n.gwPageEditor
      : context.l10n.gwPageName;
  List<UiMenuItem> _hiddenItems(GameProject p) => [
    for (final item in <WorkshopPage>[...p.pages, ...?p.program?.editors])
      if (item.hidden)
        UiMenuItem(
          glyph: UiGlyphs.eye,
          label: _pageName(item),
          onTap: () {
            _commitPage(p, () => item.hidden = false);
            if (p.scenes.contains(item)) _refresh(() => showScenes = true);
          },
        ),
  ];

  List<Widget> _orderedPages(
    GameProject p,
    Map<String, Widget> items, {
    bool minor = false,
    List<Widget> children = const [],
  }) {
    final known = pageOrder.toSet();
    final newIds = items.keys.where((id) => !known.contains(id));
    final names = [...known.where(items.containsKey), ...newIds];
    void move(String id, String target, bool after) {
      if (p != project || !items.containsKey(id)) return;
      final order = [...known, ...newIds];
      order.remove(id);
      order.insert(order.indexOf(target) + (after ? 1 : 0), id);
      _fileAction(() {
        widget.storage.setPageOrder(fileRoot!, order);
        _refresh(() => pageOrder = order);
      });
    }

    return [
      for (final id in names)
        _PageSlot(
          key: ValueKey(
            id.contains(':')
                ? 'page-${id.substring(id.indexOf(':') + 1)}'
                : 'section-$id',
          ),
          id: id,
          minor: minor,
          move: names.length > 1 ? move : null,
          children: id == 'plot' ? children : const [],
          child: items[id]!,
        ),
    ];
  }

  Widget _pageRow(GameProject p, WorkshopPage page, {bool minor = false}) {
    final l = context.l10n, c = context.ui;
    final active = page is GameEditor
        ? editorId == page.id
        : scene == page && !graphOpen;
    final name = _pageName(page);
    final canRemove = page is GameEditor || p.canRemove(page.id);
    return _ManageRow(
      height: minor ? 30 : 34,
      indent: minor ? 25 : 10,
      leading: page is GameEditor
          ? _symbol(context, page.icon, page.badge)
          : UiGlyph(
              minor
                  ? (p.entry == page.id ? UiGlyphs.play : UiGlyphs.file)
                  : (page as GameScene).mark.glyph,
              size: minor ? 13 : 15,
              color: c.muted,
            ),
      selected: active,
      name: name,
      tap: () => page is GameEditor
          ? _show(null, editor: page.id)
          : _show(page as GameScene),
      rename: (v) => _commitPage(p, () => page.name = v),
      menu: [
        if (page is GameEditor)
          UiMenuItem(
            label: l.gwIconPick,
            glyph: UiGlyphs.grid,
            onTap: () => _chooseIcon(p, page),
          ),
        UiMenuItem(
          label: l.gwHidePage,
          glyph: UiGlyphs.eyeOff,
          onTap: () => _commitPage(p, () => page.hidden = true, leave: active),
        ),
        UiMenuItem(
          label: page is GameEditor ? l.gwDropPage : l.common_delete,
          divider: true,
          danger: true,
          glyph: UiGlyphs.trash,
          enabled: canRemove,
          subtitle: canRemove ? null : l.gwUnlink,
          onTap: () async {
            if (!await _confirmDrop(
                  page is GameEditor ? l.gwDropPage : l.common_delete,
                  name,
                  page is GameEditor ? l.gwDropPageNote : l.gwConfirm,
                ) ||
                !mounted) {
              return;
            }
            _commitPage(p, () {
              if (page is GameEditor) {
                p.program!.editors.remove(page);
              } else {
                p.removeScene(page.id);
              }
            }, leave: active);
          },
        ),
      ],
    );
  }

  Future<void> _chooseIcon(GameProject p, GameEditor e) async {
    String key = e.icon, badge = e.badge;
    final l = context.l10n;
    final done = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final c = ctx.ui;
          Widget picker(
            Map<String, String> choices,
            String current,
            ValueChanged<String> change,
          ) => Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final pair in choices.entries)
                UiPressable(
                  key: ValueKey(
                    '${choices == _symbols ? 'icon' : 'badge'}-${pair.key}',
                  ),
                  onTap: () => refresh(() => change(pair.key)),
                  builder: (_, over) => Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: current == pair.key
                          ? c.accent.withValues(alpha: .14)
                          : over
                          ? c.hover
                          : c.panel,
                      border: Border.all(
                        color: current == pair.key ? c.accent : c.line,
                      ),
                    ),
                    child: UiGlyph(
                      pair.value,
                      size: 18,
                      color: current == pair.key ? c.accent : c.ink,
                    ),
                  ),
                ),
            ],
          );
          return StudioDialogFrame(
            title: l.gwIconPick,
            subtitle: _pageName(e),
            width: 466,
            headerTrailing: _symbol(ctx, key, badge, size: 28),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label(l.gwPageIcon),
                picker(_symbols, key, (v) => key = v),
                const SizedBox(height: 20),
                _label(l.gwBadgePick),
                picker(_badges, badge, (v) => badge = v),
              ],
            ),
            actions: [
              StudioDialogBtn(
                label: l.common_cancel,
                onPressed: () => Navigator.pop(ctx),
              ),
              StudioDialogBtn(
                label: l.common_save,
                tone: StudioDialogBtnTone.primary,
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && done == true) {
      _commitPage(p, () {
        e.icon = key;
        e.badge = badge;
      });
    }
  }

  Widget _projectRow(
    GameProject current,
    GameProject p,
    VoidCallback close,
    VoidCallback select,
  ) {
    final l = context.l10n;
    final title = p.title.isEmpty ? l.gwTitle : p.title;
    return _ManageRow(
      key: ValueKey('project-${p.id}'),
      name: title,
      leading: _mini(p, size: 32),
      height: 49,
      project: true,
      selected: p == current,
      tap: select,
      menu: [
        UiMenuItem(
          label: l.common_rename,
          glyph: UiGlyphs.pencil,
          onTap: () async {
            close();
            var name = title;
            final save = await showStudioDialog<bool>(
              context: context,
              builder: (ctx) => StudioDialogFrame(
                title: l.common_rename,
                glyph: UiGlyphs.pencil,
                body: UiTextInput(
                  value: title,
                  autofocus: true,
                  selectAll: true,
                  onChanged: (v) => name = v,
                  submitOnBlur: false,
                  onSubmitted: (_) => Navigator.pop(ctx, true),
                ),
                actions: [
                  StudioDialogBtn(
                    label: l.common_cancel,
                    onPressed: () => Navigator.pop(ctx),
                  ),
                  StudioDialogBtn(
                    label: l.common_save,
                    tone: StudioDialogBtnTone.primary,
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ],
              ),
            );
            if (!mounted ||
                save != true ||
                name.trim().isEmpty ||
                !projects.contains(p) ||
                !_flush()) {
              return;
            }
            _refresh(() {
              final before = p.title;
              p.title = name.trim();
              if (!widget.save(p)) {
                p.title = before;
                feedback = l.gwConflict;
              }
            });
          },
        ),
        if (!p.spoilerFree || p == project && !blind) ...[
          UiMenuItem(
            label: l.csOpenDir,
            glyph: UiGlyphs.folder,
            onTap: () {
              close();
              if (_flush()) widget.storage.reveal(widget.storage.files(p));
            },
          ),
          if (p.program != null)
            UiMenuItem(
              label: l.gwExportPage,
              glyph: UiGlyphs.upload,
              onTap: () {
                close();
                if (_flush()) widget.exportFile(p);
              },
            ),
        ],
        UiMenuItem(
          label: l.gwDropProject,
          glyph: UiGlyphs.trash,
          divider: true,
          danger: true,
          onTap: () async {
            close();
            if (!await _confirmDrop(
                  l.gwDropProject,
                  title,
                  l.gwDropProjectNote,
                  action: l.gwMoveBin,
                ) ||
                !mounted ||
                !_flush()) {
              return;
            }
            if (!widget.storage.recycle(p)) {
              _refresh(() => feedback = l.gwConflict);
              return;
            }
            _refresh(() {
              projects.removeWhere((e) => e.id == p.id);
              recentlyUsed.remove(p.id);
              recycled.insert(0, p);
              if (project?.id != p.id) return;
              final next =
                  projects
                      .where((e) => e.id == recentlyUsed.firstOrNull)
                      .firstOrNull ??
                  projects.firstOrNull;
              if (next != null) {
                _select(next);
              } else {
                project = null;
                designerOpen = false;
                document = null;
                _watchProject();
              }
            });
          },
        ),
      ],
    );
  }

  Future<void> _recovery() async {
    final l = context.l10n;
    final picked = await showStudioDialog<GameProject>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: l.gwTrashBin,
        glyph: UiGlyphs.trash,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in recycled)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  spacing: 10,
                  children: [
                    _mini(p),
                    Expanded(
                      child: Text(
                        p.title.isEmpty ? l.gwTitle : p.title,
                        style: UiText.sans(13, color: ctx.ui.ink),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    UiBtn(
                      onTap: () => Navigator.pop(ctx, p),
                      children: [
                        const UiGlyph(UiGlyphs.undo),
                        Text(l.refs_revert),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (!mounted || picked == null || !_flush()) return;
    final restored = widget.storage.restore(picked.id);
    if (restored == null) return;
    _refresh(() {
      recycled.remove(picked);
      projects.insert(0, restored);
    });
    if (project == null) _select(restored);
  }

  Widget _railPanes(GameProject p) {
    final c = context.ui;
    final pages = ListView(
      key: PageStorageKey('pages-${p.id}'),
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      children: _pages(p),
    );
    if (blind) return pages;
    return LayoutBuilder(
      builder: (ctx, box) {
        final h = math.max(0.0, box.maxHeight - 14);
        final min = math.min(90.0, h / 2);
        final upper = filesOpen
            ? (h * split).clamp(min, h - min)
            : math.max(0.0, h - 34);
        return Column(
          children: [
            SizedBox(height: upper, child: pages),
            UiPressable(
              key: const Key('workshop-divider'),
              onTap: () {},
              mouseCursor: SystemMouseCursors.resizeRow,
              builder: (_, hover) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: () {
                  _refresh(() {
                    split = .42;
                    filesOpen = true;
                  });
                  widget.storage.setSplit(split);
                },
                dragStartBehavior: DragStartBehavior.down,
                onVerticalDragStart: (d) =>
                    dividerOffset = d.globalPosition.dy - upper,
                onVerticalDragUpdate: (d) {
                  if (h > 0) {
                    _refresh(() {
                      filesOpen = true;
                      split =
                          (d.globalPosition.dy - dividerOffset).clamp(
                            min,
                            h - min,
                          ) /
                          h;
                    });
                  }
                },
                onVerticalDragEnd: (_) => widget.storage.setSplit(split),
                child: Container(
                  height: 14,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  child: Container(
                    height: hover ? 2 : 1,
                    color: hover ? c.accent : c.line,
                  ),
                ),
              ),
            ),
            Expanded(child: _filesPane(p)),
          ],
        );
      },
    );
  }

  Widget _footer(GameProject p, bool jobs) {
    final c = context.ui, l = context.l10n, copy = widget.copyTakeover;
    Widget button(
      String label,
      String glyph,
      bool active,
      VoidCallback tap, {
      Widget? tail,
      Key? key,
    }) => Expanded(
      child: Container(
        height: 28,
        decoration: BoxDecoration(
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(7),
          color: active ? c.control : c.panel,
        ),
        child: Row(
          children: [
            Expanded(
              child: UiBtn(
                key: key,
                tone: UiBtnTone.ghost,
                size: UiBtnSize.small,
                tooltip: label,
                onTap: tap,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                children: [
                  UiGlyph(glyph, size: 13),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            if (tail != null) tail,
          ],
        ),
      ),
    );
    return Container(
      key: const Key('workshop-footer'),
      height: 47,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        spacing: 6,
        children: [
          if (widget.art != null)
            button(
              l.gwArt,
              UiGlyphs.palette,
              artOpen,
              () => _show(null, art: true),
              key: const Key('art-open'),
              tail: jobs && !blind
                  ? Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.only(right: 7),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.goldInk,
                      ),
                    )
                  : null,
            ),
          button(
            l.gwDeskTools,
            UiGlyphs.wrench,
            settingsOpen,
            () => _show(null, settings: true),
            tail: copy == null
                ? null
                : UiAnchoredMenu(
                    above: true,
                    right: true,
                    items: [
                      UiMenuItem(
                        key: const Key('game-copy-takeover'),
                        label: l.bridge_copyGuide,
                        glyph: UiGlyphs.copy,
                        onTap: () {
                          if (_flush()) copy(p);
                        },
                      ),
                    ],
                    trigger: (open) => UiPressable(
                      key: const Key('game-tools-menu'),
                      onTap: open,
                      builder: (_, over) => Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: over ? c.hover : null,
                          border: Border(left: BorderSide(color: c.line)),
                        ),
                        child: UiGlyph(
                          UiGlyphs.chevronUp,
                          size: 12,
                          color: c.muted,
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

typedef _PageDrag = ({String id, bool minor});

/// The plot title moves its entire group. Its child rows only accept scenes.
class _PageSlot extends StatefulWidget {
  const _PageSlot({
    super.key,
    required this.id,
    required this.minor,
    required this.move,
    required this.children,
    required this.child,
  });
  final String id;
  final bool minor;
  final void Function(String id, String target, bool after)? move;
  final List<Widget> children;
  final Widget child;

  @override
  State<_PageSlot> createState() => _PageSlotState();
}

class _PageSlotState extends State<_PageSlot> {
  bool after = false;
  bool dragging = false;
  EdgeDraggingAutoScroller? scroll;

  bool _after(Offset offset) {
    final box = context.findRenderObject()! as RenderBox;
    return box.globalToLocal(offset).dy >= box.size.height / 2;
  }

  @override
  void dispose() {
    scroll?.stopAutoScroll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final move = widget.move;
    if (move == null) {
      return Column(children: [widget.child, ...widget.children]);
    }
    final c = context.ui;
    return DragTarget<_PageDrag>(
      onWillAcceptWithDetails: (d) =>
          d.data.minor == widget.minor && d.data.id != widget.id,
      onMove: (d) {
        final next = _after(d.offset);
        if (next != after) setState(() => after = next);
      },
      onAcceptWithDetails: (d) => move(d.data.id, widget.id, _after(d.offset)),
      builder: (ctx, candidates, _) => Stack(
        children: [
          Opacity(
            opacity: dragging ? .32 : 1,
            child: Column(
              children: [
                Draggable<_PageDrag>(
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  data: (id: widget.id, minor: widget.minor),
                  axis: Axis.vertical,
                  affinity: Axis.vertical,
                  onDragStarted: () => setState(() => dragging = true),
                  onDragUpdate: (d) {
                    scroll ??= EdgeDraggingAutoScroller(
                      Scrollable.of(context),
                      velocityScalar: 12,
                    );
                    scroll!.startAutoScrollIfNecessary(
                      Rect.fromCenter(
                        center: d.globalPosition,
                        width: 1,
                        height: 52,
                      ),
                    );
                  },
                  onDragEnd: (_) {
                    scroll?.stopAutoScroll();
                    setState(() => dragging = false);
                  },
                  feedback: Transform.translate(
                    offset: Offset(14, widget.minor ? -15 : -17),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Container(
                        width: 186,
                        decoration: BoxDecoration(
                          color: c.card,
                          border: Border.all(color: c.border),
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .18),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            widget.child,
                            ...widget.children.take(3),
                            if (widget.children.length > 3)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text(
                                  '+${widget.children.length - 3}',
                                  style: UiText.mono(11, color: c.muted),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  child: widget.child,
                ),
                ...widget.children,
              ],
            ),
          ),
          if (candidates.isNotEmpty)
            Positioned(
              left: widget.minor ? 24 : 0,
              right: 0,
              top: after ? null : 0,
              bottom: after ? 0 : null,
              child: IgnorePointer(
                child: Container(
                  key: const Key('page-insertion-line'),
                  height: 2,
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
