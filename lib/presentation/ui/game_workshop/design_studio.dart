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
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.page,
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
      'notes': l.gwNotes,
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
    if (_flush()) _refresh(() => checking = true);
  }

  void _addDocument(GameProject p) {
    final doc = GameDocument(
      const Uuid().v4(),
      '${context.l10n.gwAddDoc} ${p.documents.length + 1}.md',
    );
    _edit(() => p.documents.add(doc));
    _show(null, doc: doc);
  }

  List<Widget> _references(GameProject p) {
    final l = context.l10n;
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => _addDocument(p),
            children: [const UiGlyph(UiGlyphs.plus), Text(l.gwAddDoc)],
          ),
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () async {
              final files = await widget.designer.references();
              if (!mounted || project != p || files.isEmpty) return;
              _edit(() => p.documents.addAll(files));
              _show(null, doc: files.first);
            },
            children: [const UiGlyph(UiGlyphs.download), Text(l.gwReference)],
          ),
        ],
      ),
      const SizedBox(height: 20),
      if (!p.spoilerFree) ...[
        _label(l.gwMemory),
        _paragraph(
          value: p.memory,
          hint: l.gwMemory,
          write: (text) => _edit(() => p.memory = text),
        ),
        const SizedBox(height: 20),
      ],
    ];
  }

  List<Widget> _document(GameProject p, GameDocument doc) {
    final l = context.l10n;
    return [
      _label(l.gwPrivate),
      UiTextInput(
        value: doc.path,
        onChanged: (text) => _edit(() => doc.path = text),
      ),
      const SizedBox(height: 16),
      if (doc.art case final id?) ...[
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 310),
          child: Image(
            image: widget.artwork(id),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const UiGlyph(UiGlyphs.image),
          ),
        ),
        const SizedBox(height: 16),
      ],
      _paragraph(
        value: doc.text,
        hint: l.gwNotes,
        write: (text) => _edit(() => doc.text = text),
      ),
      const SizedBox(height: 20),
      Align(
        alignment: Alignment.centerRight,
        child: UiBtn(
          tone: confirm ? UiBtnTone.danger : UiBtnTone.ghost,
          onTap: () {
            if (!confirm) {
              _refresh(() => confirm = true);
              return;
            }
            _edit(() => p.documents.remove(doc));
            _show(null, private: true);
          },
          children: [Text(confirm ? l.gwConfirm : l.common_delete)],
        ),
      ),
    ];
  }

  Future<void> _manage(GameProject p) async {
    if (!_flush()) return;
    final l = context.l10n,
        c = context.ui,
        ordered = GameProject.decode(p.encode(draft: true));
    final groups = <List<_PageItem>>[
      for (final pages in [ordered.scenes, ordered.panels])
        if (pages.isNotEmpty)
          [
            for (final s in pages)
              _PageItem(s.id, s.name, s.hidden, (name, hide) {
                s.name = name;
                s.hidden = hide;
              }, (from, to) => pages.insert(to, pages.removeAt(from))),
          ],
      if (ordered.program case final program?)
        [
          for (final e in program.editors)
            _PageItem(
              e.id,
              e.title,
              e.hidden,
              (name, hide) {
                e.title = name;
                e.hidden = hide;
              },
              (from, to) =>
                  program.editors.insert(to, program.editors.removeAt(from)),
            ),
        ],
    ];
    final saved = await showStudioDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (ctx, update) {
          Widget list(List<_PageItem> pages) {
            void move(int from, int to) {
              if (from == to) return;
              update(() {
                pages[from].move(from, to);
                pages.insert(to, pages.removeAt(from));
              });
            }

            return ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: move,
              itemCount: pages.length,
              proxyDecorator: (child, index, animation) =>
                  ColoredBox(color: c.card, child: child),
              itemBuilder: (ctx, i) {
                final item = pages[i];
                return Padding(
                  key: ValueKey(item.id),
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    spacing: 5,
                    children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: UiGlyph(UiGlyphs.drag, color: c.muted),
                          ),
                        ),
                      ),
                      Expanded(
                        child: UiTextInput(
                          value: item.name,
                          hint: l.gwPageName,
                          onChanged: (text) {
                            item.name = text;
                            item.write(text, item.hidden);
                          },
                        ),
                      ),
                      UiIconButton(
                        glyph: UiGlyphs.arrowUp,
                        tooltip: l.layer_moveUp,
                        onPressed: i > 0 ? () => move(i, i - 1) : null,
                      ),
                      UiIconButton(
                        glyph: UiGlyphs.arrowDown,
                        tooltip: l.layer_moveDown,
                        onPressed: i < pages.length - 1
                            ? () => move(i, i + 1)
                            : null,
                      ),
                      UiIconButton(
                        glyph: item.hidden ? UiGlyphs.eyeOff : UiGlyphs.eye,
                        tooltip: item.hidden ? l.gwShowPage : l.gwHidePage,
                        onPressed: () => update(() {
                          item.hidden = !item.hidden;
                          item.write(item.name, item.hidden);
                        }),
                      ),
                    ],
                  ),
                );
              },
            );
          }

          return StudioDialogFrame(
            title: l.gwManagePages,
            width: 530,
            glyph: UiGlyphs.layers,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [for (final pages in groups) list(pages)],
            ),
            actions: [
              UiBtn(
                tone: UiBtnTone.ghost,
                onTap: () => Navigator.pop(dialog),
                children: [Text(l.common_cancel)],
              ),
              UiBtn(
                tone: UiBtnTone.solid,
                onTap: () => Navigator.pop(dialog, true),
                children: [Text(l.common_save)],
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || saved != true) return;
    if (project != p) {
      _refresh(() => feedback = l.gwConflict);
      return;
    }
    ordered.revision = p.revision;
    if (widget.save(ordered)) {
      _receive(ordered);
    } else {
      _refresh(() => feedback = l.gwConflict);
    }
  }
}

class _PageItem {
  _PageItem(this.id, this.name, this.hidden, this.write, this.move);
  final String id;
  String name;
  bool hidden;
  final void Function(String, bool) write;
  final void Function(int, int) move;
}
