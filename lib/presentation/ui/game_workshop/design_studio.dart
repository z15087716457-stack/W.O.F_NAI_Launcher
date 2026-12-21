part of 'game_workshop_view.dart';

extension _DesignStudio on _GameWorkshopViewState {
  Widget _split(GameProject p, Widget workbench) => LayoutBuilder(
    builder: (ctx, box) {
      final overlay = box.maxWidth < 836;
      final width = overlay
          ? box.maxWidth.clamp(0.0, 410.0)
          : designerWidth.clamp(340.0, box.maxWidth - 490);
      final c = context.ui;
      return Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsets.only(
              right: designerOpen && !overlay ? width : 0,
            ),
            child: workbench,
          ),
          if (designerOpen) ...[
            if (overlay)
              GestureDetector(
                onTap: () => _refresh(() => designerOpen = false),
                child: ColoredBox(color: c.bg.withValues(alpha: .52)),
              ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: width,
              child: Container(
                color: c.page,
                foregroundDecoration: BoxDecoration(
                  border: Border(left: BorderSide(color: c.line)),
                ),
                child: widget.designer.sidebar(
                  p.id,
                  () => _refresh(() => designerOpen = false),
                  preview != null
                      ? DesignSurface.play
                      : artOpen
                      ? DesignSurface.art
                      : _firstPage(p)
                      ? DesignSurface.start
                      : DesignSurface.workbench,
                  blind,
                ),
              ),
            ),
            if (!overlay)
              Positioned(
                right: width - 4,
                top: 0,
                bottom: 0,
                width: 8,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (e) => _refresh(
                      () => designerWidth = (width - e.delta.dx).clamp(
                        340,
                        box.maxWidth - 490,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      );
    },
  );

  Widget _designToggle() => UiBtn(
    tone: designerOpen ? UiBtnTone.normal : UiBtnTone.ghost,
    size: UiBtnSize.small,
    color: WritingArchivistPalette.text(context.ui),
    onTap: () => _refresh(() => designerOpen = !designerOpen),
    children: [const UiGlyph(UiGlyphs.spark), Text(context.l10n.gwDesign)],
  );

  Future<void> _beginDesign(DesignRequest request) async {
    final l = context.l10n;
    final idea = request.idea, heading = idea.split('\n').first.trim();
    final draft =
        GameProject.blank(
            heading.isEmpty
                ? '${l.wlNewAdventure} ${projects.length + 1}'
                : heading.characters.take(24).toString(),
          )
          ..delegated = request.delegated
          ..spoilerFree = request.spoilerFree
          ..notes = idea
          ..documents.addAll(request.docs);
    _insert(draft);
    if (project != draft) return;
    _refresh(() {
      designerOpen = true;
      if (request.model == null) feedback = l.gwNoModel;
    });
    try {
      await widget.designer.create(draft.id, request);
    } on Object {
      if (mounted && project?.id == draft.id) {
        _refresh(() => feedback = l.naiAgent_error);
      }
    }
  }

  List<Widget> _designActions(GameProject p) {
    final l = context.l10n;
    Widget toggle(
      String glyph,
      String title,
      bool selected,
      VoidCallback action,
    ) => UiBtn(
      tone: selected ? UiBtnTone.normal : UiBtnTone.ghost,
      onTap: action,
      children: [UiGlyph(glyph), Text(title)],
    );
    return [
      Wrap(
        spacing: 6,
        runSpacing: 8,
        children: [
          toggle(
            p.delegated ? UiGlyphs.spark : UiGlyphs.user,
            p.delegated ? l.gwDelegate : l.gwCoDesign,
            p.delegated,
            () => _edit(() => p.delegated = !p.delegated),
          ),
          toggle(
            p.spoilerFree ? UiGlyphs.eyeOff : UiGlyphs.eye,
            l.gwBlind,
            p.spoilerFree,
            () => _edit(() {
              p.spoilerFree = !p.spoilerFree;
              graphOpen = revealed = false;
            }),
          ),
          if (!blind)
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => _direction(p),
              children: [const UiGlyph(UiGlyphs.book), Text(l.gwRole)],
            ),
          _teamButton(p),
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => _check(p),
            children: [const UiGlyph(UiGlyphs.check), Text(l.gwCheck)],
          ),
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => _changes(p),
            children: [const UiGlyph(UiGlyphs.undo), Text(l.gwDesignChanges)],
          ),
        ],
      ),
      const SizedBox(height: 24),
    ];
  }

  Future<void> _changes(GameProject p) async {
    if (!_flush()) return;
    final l = context.l10n, c = context.ui;
    final last = widget.designer.latest(p.id);
    final changed = last == null
        ? <String>{}
        : last.after.changesSince(last.before);
    final manual = last == null ? <String>{} : p.changesSince(last.after);
    final conflict = manual.any(changed.contains);
    final revision = p.revision;
    final names = {
      'title': l.gwTitle,
      'description': l.gwSummary,
      'notes': l.stageRpNotes,
      'memory': l.gwMemory,
      'documents': l.gwDocuments,
      'scenes': l.gwScene,
      'panels': l.gwPanel,
      'entry': l.gwEntry,
      'program': l.gwPageEditor,
      'stats': l.gwStats,
      'events': l.gwEvents,
      'startMinute': l.gwStartTime,
      'layout': l.gwAppearance,
    };
    final undo = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: l.gwDesignChanges,
        glyph: UiGlyphs.undo,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              last == null
                  ? l.gwDesignNoUndo
                  : p.spoilerFree
                  ? l.gwDesignHistory
                  : last.reason,
              style: UiText.sans(14, color: c.ink),
            ),
            if (changed.isNotEmpty)
              Text(
                changed.map((k) => names[k] ?? k).join('  ·  '),
                style: UiText.sans(13, color: c.muted),
              ),
            if (manual.isNotEmpty) ...[
              Text(l.gwDesignManual, style: UiText.sans(13, color: c.goldInk)),
              Text(
                manual.map((k) => names[k] ?? k).join('  ·  '),
                style: UiText.sans(13, color: c.muted),
              ),
            ],
          ],
        ),
        actions: [
          if (last != null)
            UiBtn(
              tone: UiBtnTone.solid,
              onTap: conflict ? null : () => Navigator.pop(ctx, true),
              children: [Text(l.gwDesignUndo)],
            ),
        ],
      ),
    );
    if (!mounted || undo != true) return;
    final restored = widget.designer.undo(p.id, revision);
    if (restored != null) {
      _receive(restored);
    } else {
      _refresh(() => feedback = l.gwConflict);
    }
  }

  void _check(GameProject p) {
    if (!_flush()) return;
    if (p.nodeEngine != null) {
      _openNodePage(NodeWorkshopPage.diagnostics);
      return;
    }
    _refresh(() => checking = true);
  }
}
