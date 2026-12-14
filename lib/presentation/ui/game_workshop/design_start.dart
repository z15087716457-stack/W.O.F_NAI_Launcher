part of 'game_workshop_view.dart';

class _DesignStart extends StatefulWidget {
  const _DesignStart({
    required this.port,
    required this.back,
    required this.artwork,
    required this.start,
    required this.blank,
    required this.importFile,
    required this.example,
  });
  final WorkshopDesigner port;
  final VoidCallback? back;
  final VoidCallback blank, importFile;
  final ValueChanged<GameProject> example;
  final ImageProvider Function(String) artwork;
  final ValueChanged<DesignRequest> start;
  @override
  State<_DesignStart> createState() => _DesignStartState();
}

class _DesignStartState extends State<_DesignStart> {
  final idea = TextEditingController();
  final docs = <GameDocument>[];
  bool choosing = false;
  List<DesignModel> models = [];
  DesignModel? selected, hover;
  String? effort;
  bool delegated = false, blind = false;
  UiPopoverAnchor? anchor;
  String? menu;
  @override
  void initState() {
    super.initState();
    widget.port.models().then((setup) {
      if (!mounted) return;
      setState(() {
        models = setup.models;
        selected = setup.selected;
        effort = selected?.effort;
      });
    });
  }

  @override
  void dispose() {
    idea.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    final files = await widget.port.references();
    if (mounted) setState(() => docs.addAll(files));
  }

  void _dismiss() => setState(() {
    menu = null;
    anchor = null;
    hover = null;
  });

  void _open(BuildContext key, String next) {
    final box = key.findRenderObject()! as RenderBox;
    setState(() {
      final corner = next == 'design'
          ? Offset.zero
          : box.size.topRight(Offset.zero);
      anchor = UiPopoverAnchor(
        box.localToGlobal(corner) + const Offset(0, -6),
        alignBottom: true,
        alignRight: next != 'design',
      );
      menu = next;
      if (next == 'models') hover = selected ?? models.firstOrNull;
    });
  }

  Widget _row(
    String label,
    VoidCallback action, {
    bool active = false,
    bool expand = false,
    String? hint,
    String? glyph,
  }) {
    final c = context.ui;
    return UiPressable(
      onTap: action,
      builder: (ctx, over) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          color: over
              ? c.hover
              : active
              ? c.control
              : null,
        ),
        child: Row(
          spacing: 8,
          children: [
            if (glyph != null) UiGlyph(glyph, color: c.muted, size: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(13, color: c.ink),
                  ),
                  if (hint != null)
                    Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11, color: c.muted),
                    ),
                ],
              ),
            ),
            if (active)
              UiGlyph(
                UiGlyphs.check,
                size: 13,
                color: WritingArchivistPalette.accent(c),
              ),
            if (expand)
              UiGlyph(UiGlyphs.chevronRight, size: 12, color: c.faint),
          ],
        ),
      ),
    );
  }

  void _select(DesignModel next, String? level) {
    selected = next;
    effort = level;
    _dismiss();
  }

  Widget _popup(BuildContext ctx) {
    final l = context.l10n, c = context.ui;
    Widget body;
    var width = 246.0;
    if (menu == 'models') {
      final target = hover;
      final levels = target != null && target.efforts.isNotEmpty;
      width = levels ? 418 : 258;
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in models)
                  MouseRegion(
                    onEnter: (_) {
                      if (hover != item) setState(() => hover = item);
                    },
                    child: _row(
                      item.name,
                      () => _select(
                        item,
                        selected == item ? effort : item.effort,
                      ),
                      hint: item.providerName,
                      active: selected == item,
                      expand: item.efforts.isNotEmpty,
                    ),
                  ),
                if (models.isNotEmpty) Divider(color: c.line, height: 10),
                _row(l.modelService_modelSettings, () {
                  _dismiss();
                  widget.port.configure();
                }, glyph: UiGlyphs.wrench),
              ],
            ),
          ),
          if (levels) ...[
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      l.modelReasoning_strength,
                      style: UiText.sans(11, color: c.muted),
                    ),
                  ),
                  for (final level in target.efforts.entries)
                    _row(
                      level.value,
                      () => _select(target, level.key),
                      active: target == selected
                          ? level.key == effort
                          : level.key == target.effort,
                    ),
                ],
              ),
            ),
          ],
        ],
      );
    } else if (menu == 'usage') {
      final limit = selected?.window;
      body = Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 11,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l.ag_usageContext,
              style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
            ),
            Text(
              '$_tokens / ${limit ?? "—"}',
              style: UiText.sans(14, color: c.ink),
            ),
            if (limit != null)
              Text(
                l.ag_usageRemaining(
                  (limit - _tokens).clamp(0, limit).toString(),
                ),
                style: UiText.sans(12, color: c.muted),
              ),
            Divider(height: 1, color: c.line),
            Text(
              '${l.ag_shelfAttachments(docs.length)}  ·  ${l.gwOnDemand}',
              style: UiText.sans(12, color: c.muted),
            ),
            for (final doc in docs)
              Text(
                doc.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(12, color: c.ink),
              ),
          ],
        ),
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _row(
            l.gwCoDesign,
            () {
              delegated = false;
              _dismiss();
            },
            active: !delegated,
            glyph: UiGlyphs.user,
          ),
          _row(
            l.gwDelegate,
            () {
              delegated = true;
              _dismiss();
            },
            active: delegated,
            glyph: UiGlyphs.spark,
          ),
          Divider(color: c.line, height: 10),
          _row(
            l.gwBlind,
            () {
              blind = !blind;
              _dismiss();
            },
            active: blind,
            glyph: UiGlyphs.eyeOff,
          ),
        ],
      );
    }
    return UiPopoverSurface(
      width: width.clamp(0.0, MediaQuery.sizeOf(ctx).width - 12),
      padding: const EdgeInsets.all(5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 350),
        child: SingleChildScrollView(child: body),
      ),
    );
  }

  // Attachments live in the private reference area. The designer fetches only
  // selected passages, so whole novels don't count as an initial prompt.
  int get _tokens => widget.port.baseTokens + estimateTextTokens(idea.text);

  Widget _samples(double width) {
    final games = widget.port.examples;
    final c = context.ui;
    final count = width > 600
        ? 3
        : width > 435
        ? 2
        : 1;
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final game in games)
          UiPressable(
            onTap: choosing
                ? null
                : () async {
                    setState(() => choosing = true);
                    final draft = await game.open();
                    if (!mounted) return;
                    widget.example(draft);
                    if (mounted) setState(() => choosing = false);
                  },
            builder: (_, hover) => Container(
              width: (width - 10 * (count - 1)) / count,
              padding: const EdgeInsets.fromLTRB(8, 8, 17, 8),
              decoration: BoxDecoration(
                color: hover ? c.hover : c.panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: hover ? c.strong : c.line),
              ),
              child: Row(
                spacing: 12,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: Image.asset(
                      game.preview,
                      width: 64,
                      height: 55,
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 5,
                      children: [
                        Text(
                          game.name,
                          style: UiText.sans(
                            14,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          game.genre,
                          style: UiText.sans(12, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  UiGlyph(
                    UiGlyphs.chevronRight,
                    size: 13,
                    color: hover ? c.ink : c.muted,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _composer(double width) {
    final c = context.ui, l = context.l10n;
    final ready = idea.text.trim().isNotEmpty || docs.isNotEmpty;
    final limit = selected?.window;
    final compact = width < 590;
    final left = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        UiIconBox(glyph: UiGlyphs.plus, tooltip: l.gwReference, onTap: _attach),
        Builder(
          builder: (key) => UiBtn(
            tone: UiBtnTone.ghost,
            size: UiBtnSize.small,
            onTap: () => _open(key, 'design'),
            children: [
              UiGlyph(
                blind
                    ? UiGlyphs.eyeOff
                    : delegated
                    ? UiGlyphs.spark
                    : UiGlyphs.user,
                size: 14,
              ),
              Text(delegated ? l.gwDelegate : l.gwCoDesign),
            ],
          ),
        ),
      ],
    );
    final right = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Builder(
          builder: (key) => Tooltip(
            message: l.ag_usageTitle,
            child: UiPressable(
              onTap: () => _open(key, 'usage'),
              builder: (_, over) => Padding(
                padding: const EdgeInsets.all(6),
                child: AgentRing(
                  size: 16,
                  fraction: limit == null || limit < 1
                      ? 0
                      : (_tokens / limit).clamp(0, 1),
                ),
              ),
            ),
          ),
        ),
        Flexible(
          child: Builder(
            builder: (key) => UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: () => _open(key, 'models'),
              children: [
                Flexible(
                  child: Text(
                    selected?.name ?? l.naiAgent_chooseModel,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (effort != null && selected?.efforts[effort] != null)
                  Text(
                    selected!.efforts[effort]!,
                    style: UiText.sans(11, color: c.muted),
                  ),
                const UiGlyph(UiGlyphs.chevronDown, size: 12),
              ],
            ),
          ),
        ),
        UiBtn(
          tone: UiBtnTone.solid,
          onTap: !ready
              ? null
              : () => widget.start((
                  idea: idea.text.trim(),
                  docs: docs,
                  model: selected,
                  effort: effort,
                  delegated: delegated,
                  spoilerFree: blind,
                )),
          children: [const UiGlyph(UiGlyphs.arrowRight), Text(l.gwDraft)],
        ),
      ],
    );
    return UiPopover(
      anchor: anchor,
      onDismiss: _dismiss,
      builder: _popup,
      child: Container(
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(19),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: c.dark ? .13 : .045),
              blurRadius: 24,
              offset: const Offset(0, 7),
            ),
          ],
          border: Border.all(color: c.line),
        ),
        padding: const EdgeInsets.fromLTRB(15, 20, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (docs.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final doc in docs)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 195),
                      child: UiBtn(
                        size: UiBtnSize.small,
                        tooltip: doc.path,
                        onTap: () => setState(() => docs.remove(doc)),
                        children: [
                          if (doc.art case final art?)
                            Image(
                              image: widget.artwork(art),
                              width: 19,
                              height: 19,
                              fit: BoxFit.cover,
                            )
                          else
                            const UiGlyph(UiGlyphs.file, size: 13),
                          Flexible(
                            child: Text(
                              doc.path,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const UiGlyph(UiGlyphs.close, size: 12),
                        ],
                      ),
                    ),
                ],
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(4, docs.isEmpty ? 0 : 12, 4, 19),
              child: TextField(
                key: const Key('game-idea'),
                controller: idea,
                style: UiText.sans(14, color: c.ink, height: 1.55),
                minLines: 3,
                maxLines: 8,
                onChanged: (_) => setState(() {}),
                decoration: uiBareDecoration(
                  hintText: l.gwNewPrompt,
                  hintStyle: UiText.sans(13, color: c.faint),
                ),
              ),
            ),
            if (compact) left,
            Row(
              spacing: 8,
              children: [
                if (!compact) left,
                Expanded(
                  child: Align(alignment: Alignment.centerRight, child: right),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    return LayoutBuilder(
      builder: (ctx, b) {
        final width = (b.maxWidth - 40).clamp(0.0, 760.0);
        return Column(
          children: [
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: Row(
                spacing: 8,
                children: [
                  if (widget.back != null)
                    UiIconBox(
                      glyph: UiGlyphs.arrowLeft,
                      tooltip: l.wlBack,
                      onTap: widget.back,
                    ),
                  Text(
                    l.gwWelcome,
                    style: UiText.sans(
                      13,
                      color: c.ink,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 30,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (b.maxHeight - 106).clamp(0, double.infinity),
                  ),
                  child: Center(
                    child: SizedBox(
                      width: width,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: width > 480 ? 155 : 106,
                            child: Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                if (width > 480)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: Image.asset(
                                      'assets/images/writing_ridge_2.png',
                                      width: width * .5,
                                      fit: BoxFit.contain,
                                      color: WritingArchivistPalette.landscape(
                                        c,
                                      ),
                                    ),
                                  ),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: width > 480 ? width * .56 : width,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 9,
                                    children: [
                                      Text(
                                        'W.O.F     /     GAME STUDIO',
                                        style: UiText.mono(
                                          11,
                                          color: WritingArchivistPalette.text(
                                            c,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        l.gwNewConcept,
                                        style: literaryType(
                                          width < 615 ? 23 : 32,
                                          c.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          _composer(width),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              if (width >= 570)
                                Expanded(
                                  child: Text(
                                    l.gwTemplate,
                                    style: UiText.sans(12, color: c.faint),
                                  ),
                                ),
                              UiBtn(
                                tone: UiBtnTone.ghost,
                                size: UiBtnSize.small,
                                onTap: widget.importFile,
                                children: [
                                  const UiGlyph(UiGlyphs.download),
                                  Text(l.gwImportPage),
                                ],
                              ),
                              UiBtn(
                                tone: UiBtnTone.ghost,
                                size: UiBtnSize.small,
                                onTap: widget.blank,
                                tooltip: l.gwBlank,
                                children: [
                                  const UiGlyph(UiGlyphs.plus),
                                  Text(l.gwNew),
                                ],
                              ),
                            ],
                          ),
                          if (widget.port.examples.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _samples(width),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
