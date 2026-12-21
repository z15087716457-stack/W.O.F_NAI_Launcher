part of 'game_workshop_view.dart';

extension _WorkshopBench on _GameWorkshopViewState {
  void _newProject() {
    if (_flush()) _refresh(() => creating = true);
  }

  String? _artFor(GameProject p) {
    if (p.spoilerFree && (p != project || blind)) return null;
    return p.jacket['banner'] ?? p.jacket['cover'] ?? p.scene(p.entry)?.art;
  }

  Widget _mini(GameProject p, {double size = 37}) {
    final id = _artFor(p);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox.square(
        dimension: size,
        child: id == null
            ? printImage(_defaultPrint(p), width: 130)
            : Image(
                image: widget.artwork(id),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    printImage(_defaultPrint(p), width: 130),
              ),
      ),
    );
  }

  int _defaultPrint(GameProject p) =>
      p.id.codeUnits.fold<int>(0, (n, v) => n + v) % 12;

  Widget _workbench(GameProject p) => LayoutBuilder(
    builder: (ctx, box) {
      final c = ctx.ui, l = ctx.l10n;
      final narrow = box.maxWidth < 754 || (artOpen && designerOpen);
      final dock = !narrow && !collapsed;
      final hasOwnHeading =
          graphOpen ||
          worldOpen ||
          rules ||
          settingsOpen ||
          artOpen ||
          checking;
      final page = p.nodeEngine != null
          ? nodePage.label
          : checking
          ? l.gwCheck
          : artOpen
          ? l.gwArt
          : blind && !settingsOpen
          ? l.gwIntro
          : settingsOpen
          ? l.gwDeskTools
          : worldOpen
          ? l.gwWorld
          : rules
          ? l.gwRules
          : notes
          ? l.gwMemory
          : (document == null ? null : path.basename(document!.path)) ??
                (graphOpen
                    ? l.gwPlot
                    : scene?.name ??
                          (authoring
                              ? _pageName(
                                  p.program!.editors.firstWhere(
                                    (e) => e.id == editorId,
                                  ),
                                )
                              : l.gwIntro));
      final saved = conflict
          ? l.gwConflict
          : pending == null
          ? l.gwSaved
          : '…';
      final back = widget.storyLink?.call(p.id);
      final area = Column(
        children: [
          WindowHeader(
            enabled: !designerOpen,
            dragBackground: true,
            dragBelowCaptions: true,
            minimumInlineWidth: 680,
            inlineDragWidth: 20,
            decoration: BoxDecoration(
              color: c.page,
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: LayoutBuilder(
              builder: (context, h) {
                final tiny = h.maxWidth < (authoring ? 670 : 555);
                final showProject =
                    tiny && hasOwnHeading && !blind && p.title.isNotEmpty;
                return Container(
                  height: 46,
                  padding: EdgeInsets.symmetric(horizontal: tiny ? 6 : 13),
                  child: Row(
                    spacing: tiny ? 4 : 9,
                    children: [
                      UiIconBox(
                        glyph: dock ? UiGlyphs.doubleLeft : UiGlyphs.panel,
                        tooltip: dock ? l.gwDeskFocus : l.gwDeskExpand,
                        onTap: () => _refresh(() {
                          if (narrow) {
                            drawerOpen = !drawerOpen;
                          } else {
                            collapsed = !collapsed;
                          }
                        }),
                      ),
                      if (tiny && authoring)
                        UiIconBox(
                          glyph: UiGlyphs.arrowLeft,
                          tooltip: l.gwIntro,
                          onTap: () => _show(null),
                        ),
                      if (!tiny)
                        UiPressable(
                          onTap: p.nodeEngine != null
                              ? (nodePage == NodeWorkshopPage.overview
                                    ? null
                                    : () => _openNodePage(
                                        NodeWorkshopPage.overview,
                                      ))
                              : (overview ? null : () => _show(null)),
                          builder: (_, hover) => ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: h.maxWidth * .19,
                            ),
                            child: Text(
                              p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                13,
                                color: hover ? c.ink : c.muted,
                              ),
                            ),
                          ),
                        ),
                      if (!tiny)
                        Text('/', style: UiText.sans(12, color: c.faint)),
                      Expanded(
                        child: IgnorePointer(
                          child: Text(
                            showProject ? p.title : page,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(
                              13,
                              color: c.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (authoring) ...[
                        if (p.program!.settings.isNotEmpty)
                          UiIconBox(
                            glyph: UiGlyphs.list,
                            tooltip: l.gwBasic,
                            onTap: () => _fields(p),
                          ),
                        if (undoSettings != null)
                          UiIconBox(
                            glyph: UiGlyphs.undo,
                            tooltip: l.gwPageUndo,
                            onTap: () =>
                                _settings(p, undoSettings!, undo: true),
                          ),
                      ],
                      if (h.maxWidth > (authoring ? 780 : 670)) ...[
                        UiGlyph(
                          conflict ? UiGlyphs.alert : UiGlyphs.check,
                          color: conflict ? c.error : c.faint,
                          size: 13,
                        ),
                        Text(
                          saved,
                          style: UiText.sans(
                            12,
                            color: conflict ? c.error : c.muted,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (conflict && h.maxWidth <= (authoring ? 780 : 670))
                        UiIconBox(
                          glyph: UiGlyphs.alert,
                          tooltip: l.gwConflict,
                          color: c.error,
                        ),
                      if (back == null && !(authoring && h.maxWidth < 420))
                        UiIconBox(
                          key: const ValueKey('game-share'),
                          glyph: UiGlyphs.external,
                          tooltip: l.gwShareTitle,
                          onTap: _share,
                        ),
                      if (back != null)
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          size: UiBtnSize.small,
                          onTap: () {
                            if (_flush()) back();
                          },
                          tooltip: l.rpGameReturn,
                          children: [
                            const UiGlyph(UiGlyphs.arrowLeft),
                            if (!tiny) Text(l.rpGameReturn),
                          ],
                        )
                      else if (tiny)
                        UiIconBox(
                          glyph: UiGlyphs.upload,
                          tooltip: _publishLabel(p),
                          onTap: () => _launch(true),
                        )
                      else
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          size: UiBtnSize.small,
                          onTap: () => _launch(true),
                          children: [
                            const UiGlyph(UiGlyphs.upload),
                            Text(_publishLabel(p)),
                          ],
                        ),
                      _trialLaunch(p),
                      if (tiny)
                        UiIconBox(
                          glyph: UiGlyphs.spark,
                          tooltip: l.gwDesign,
                          color: WritingArchivistPalette.text(c),
                          onTap: () =>
                              _refresh(() => designerOpen = !designerOpen),
                        )
                      else
                        _designToggle(),
                    ],
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: p.nodeEngine != null ? _nodeEditor(p) : _editor(p),
          ),
        ],
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (dock) _rail(p),
              Expanded(child: area),
            ],
          ),
          if (narrow && drawerOpen) ...[
            GestureDetector(
              onTap: () => _refresh(() => drawerOpen = false),
              child: const ColoredBox(color: Colors.black38),
            ),
            Align(alignment: Alignment.centerLeft, child: _rail(p)),
          ],
        ],
      );
    },
  );

  Widget _rail(GameProject p) {
    final c = context.ui, l = context.l10n;
    final jobs =
        widget.art?.read().where((b) => b.project == p.id).toList() ?? [];
    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: WindowHeaderDragSurface(
              child: Container(
                height: 46,
                padding: const EdgeInsets.fromLTRB(14, 0, 9, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: IgnorePointer(
                        child: Text(
                          l.gwWorkshop,
                          style: UiText.sans(
                            14,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.search,
                      tooltip: l.gwFind,
                      onTap: () => _chooseProject(p),
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.plus,
                      tooltip: l.gwNew,
                      onTap: _newProject,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 13, 9, 8),
            child: _ProjectChooser(
              button: (open, expanded) => UiPressable(
                key: const Key("game-project-button"),
                onTap: open,
                builder: (_, over) => Container(
                  padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
                  decoration: BoxDecoration(
                    color: over || expanded ? c.hover : c.panel,
                    border: Border.all(color: c.line),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    spacing: 11,
                    children: [
                      _mini(p, size: 40),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 3,
                          children: [
                            Text(
                              p.title.isEmpty ? l.gwTitle : p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                14,
                                color: c.ink,
                                weight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              [l.gwBuild, '${p.revision}'].join('  ·  '),
                              style: UiText.sans(11.5, color: c.muted),
                            ),
                          ],
                        ),
                      ),
                      UiGlyph(
                        expanded ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                        size: 13,
                        color: c.muted,
                      ),
                    ],
                  ),
                ),
              ),
              rows: (close) => [
                for (final g in projects)
                  _projectRow(p, g, close, () {
                    close();
                    if (p.id != g.id) _select(g);
                  }),
                if (recycled.isNotEmpty)
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    expand: true,
                    onTap: () {
                      close();
                      _recovery();
                    },
                    children: [
                      const UiGlyph(UiGlyphs.trash),
                      Expanded(child: Text(l.gwTrashBin)),
                    ],
                  ),
                if (widget.openTemplates != null) ...[
                  Divider(height: 9, color: c.line),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    expand: true,
                    onTap: () {
                      close();
                      widget.openTemplates!();
                    },
                    children: [
                      const UiGlyph(UiGlyphs.book),
                      Expanded(child: Text(l.rpOpenings)),
                      const UiGlyph(UiGlyphs.chevronRight),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: p.nodeEngine != null ? _nodeRailPanes(p) : _railPanes(p),
          ),
          p.nodeEngine != null ? _nodeFooter(p) : _footer(p, jobs.isNotEmpty),
        ],
      ),
    );
  }

  Future<void> _chooseProject(GameProject p) async {
    final l = context.l10n, c = context.ui;
    var search = '';
    await showStudioDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final matches = projects.where(
            (g) => g.title.toLowerCase().contains(search.trim().toLowerCase()),
          );
          return StudioDialogFrame(
            title: l.gwFind,
            closeTooltip: l.common_close,
            glyph: UiGlyphs.search,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                UiSearchField(
                  value: search,
                  hint: l.gwFind,
                  debounce: Duration.zero,
                  onChanged: (v) => refresh(() => search = v),
                ),
                if (matches.isEmpty)
                  Text(l.wlNoMatch, style: UiText.sans(13, color: c.muted)),
                for (final g in matches)
                  _projectRow(p, g, () => Navigator.pop(ctx), () {
                    Navigator.pop(ctx);
                    _select(g);
                  }),
              ],
            ),
            actions: [
              UiBtn(
                tone: UiBtnTone.ghost,
                onTap: () {
                  Navigator.pop(ctx);
                  _importProgram();
                },
                children: [
                  const UiGlyph(UiGlyphs.download),
                  Text(l.gwImportPage),
                ],
              ),
              UiBtn(
                tone: UiBtnTone.solid,
                onTap: () {
                  Navigator.pop(ctx);
                  _newProject();
                },
                children: [const UiGlyph(UiGlyphs.plus), Text(l.gwNew)],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProjectChooser extends StatefulWidget {
  const _ProjectChooser({required this.button, required this.rows});
  final Widget Function(VoidCallback, bool) button;
  final List<Widget> Function(VoidCallback) rows;
  @override
  State<_ProjectChooser> createState() => _ProjectChooserState();
}

class _ProjectChooserState extends State<_ProjectChooser> {
  UiPopoverAnchor? anchor;
  void close() => setState(() => anchor = null);
  void open() {
    final box = context.findRenderObject()! as RenderBox;
    setState(
      () => anchor = UiPopoverAnchor(
        box.localToGlobal(Offset(0, box.size.height + 6)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, b) => UiPopover(
      anchor: anchor,
      onDismiss: close,
      builder: (ctx) => UiPopoverSurface(
        key: const Key('game-project-menu'),
        width: b.maxWidth,
        padding: const EdgeInsets.all(5),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.min(
              400.0,
              math.max(
                60.0,
                MediaQuery.sizeOf(ctx).height - anchor!.point.dy - 24,
              ),
            ),
          ),
          child: ListView(
            primary: false,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: widget.rows(close),
          ),
        ),
      ),
      child: widget.button(open, anchor != null),
    ),
  );
}
