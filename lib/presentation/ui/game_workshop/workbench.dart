part of 'game_workshop_view.dart';

extension _WorkshopBench on _GameWorkshopViewState {
  Widget _railDivider() => Padding(
    padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
    child: ColoredBox(color: context.ui.line, child: const SizedBox(height: 1)),
  );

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
      final page = checking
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
          ? l.gwNotes
          : document?.path ??
                (graphOpen
                    ? l.gwPlot
                    : scene?.name ??
                          (authoring
                              ? p.program!.editors
                                    .firstWhere((e) => e.id == editorId)
                                    .title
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
            minimumInlineWidth: 680,
            inlineDragWidth: 20,
            decoration: BoxDecoration(
              color: c.page,
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: LayoutBuilder(
              builder: (context, h) {
                final tiny = h.maxWidth < 555;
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
                      if (!tiny)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: h.maxWidth * .19,
                          ),
                          child: Text(
                            p.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(13, color: c.muted),
                          ),
                        ),
                      if (!tiny)
                        Text('/', style: UiText.sans(12, color: c.faint)),
                      Expanded(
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
                      if (h.maxWidth > 670) ...[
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
                      if (back == null)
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
                          tooltip: l.gwPublish,
                          onTap: () => _launch(true),
                        )
                      else
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          size: UiBtnSize.small,
                          onTap: () => _launch(true),
                          children: [
                            const UiGlyph(UiGlyphs.upload),
                            Text(l.gwPublish),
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
          Expanded(child: _editor(p)),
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
                      child: Text(
                        l.gwWorkshop,
                        style: UiText.sans(
                          14,
                          color: c.ink,
                          weight: FontWeight.w600,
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
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(9, 13, 9, 12),
              children: [
                UiPressable(
                  onTap: () => _chooseProject(p),
                  builder: (_, over) => Container(
                    padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
                    decoration: BoxDecoration(
                      color: over ? c.hover : c.panel,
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
                        UiGlyph(UiGlyphs.chevronDown, size: 13, color: c.muted),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 11),
                ..._pages(p),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            padding: const EdgeInsets.all(9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.art != null)
                  UiBtn(
                    key: const Key('art-open'),
                    tone: artOpen ? UiBtnTone.normal : UiBtnTone.ghost,
                    onTap: () => _show(null, art: true),
                    children: [
                      const UiGlyph(UiGlyphs.palette),
                      Expanded(child: Text(l.gwArt)),
                      if (!blind && jobs.isNotEmpty)
                        Text(
                          '${jobs.where((e) => e.delivered != null).length} / ${jobs.length}',
                          style: UiText.mono(11, color: c.muted),
                        ),
                    ],
                  ),
                if (widget.copyTakeover case final copy?)
                  UiBtn(
                    key: const Key('game-copy-takeover'),
                    tone: UiBtnTone.ghost,
                    tooltip: l.bridge_agent,
                    onTap: () {
                      if (_flush()) copy(p);
                    },
                    children: [
                      const UiGlyph(UiGlyphs.link),
                      Expanded(child: Text(l.bridge_copyGuide)),
                    ],
                  ),
                UiBtn(
                  tone: settingsOpen ? UiBtnTone.normal : UiBtnTone.ghost,
                  onTap: () => _show(null, settings: true),
                  children: [
                    const UiGlyph(UiGlyphs.wrench),
                    Expanded(child: Text(l.gwDeskTools)),
                  ],
                ),
              ],
            ),
          ),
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
                  UiPressable(
                    onTap: () {
                      Navigator.pop(ctx);
                      _select(g);
                    },
                    builder: (_, over) => Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: over
                            ? c.hover
                            : p == g
                            ? c.control
                            : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        spacing: 12,
                        children: [
                          _mini(g),
                          Expanded(
                            child: Text(
                              g.title,
                              style: UiText.sans(14, color: c.ink),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (g == p) UiGlyph(UiGlyphs.check, color: c.accent),
                        ],
                      ),
                    ),
                  ),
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
