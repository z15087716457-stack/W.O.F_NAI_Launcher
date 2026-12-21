part of 'art_desk.dart';

class ArtTray extends StatefulWidget {
  const ArtTray({super.key, required this.desk, this.active});
  final ArtDesk desk;
  final String? active;
  @override
  State<ArtTray> createState() => _ArtTrayState();
}

class _ArtTrayState extends State<ArtTray> {
  ArtDesk get desk => widget.desk;
  bool expanded = false;
  int _openSession = 0;
  String? project;
  final basket = <String, String>{};
  final strip = ScrollController(keepScrollOffset: false);
  final _portal = OverlayPortalController();

  @override
  void dispose() {
    strip.dispose();
    super.dispose();
  }

  void _setExpanded(bool next) {
    if (expanded == next) return;
    setState(() {
      expanded = next;
      if (next) _openSession++;
    });
    if (UiCanvasTrayHost.maybeOf(context) != null) {
      if (next) {
        if (!_portal.isShowing) _portal.show();
      } else if (_portal.isShowing) {
        _portal.hide();
      }
    }
  }

  void expand() => _setExpanded(true);

  Widget _brief(
    BuildContext context,
    GameProject project,
    GameArtBrief job,
    int index,
    bool included,
  ) {
    final c = context.ui, l = context.l10n;
    final hidden = project.spoilerFree;
    final title = hidden ? _publicBrief(context, job, index) : job.name;
    final note = hidden
        ? l.gwArtDrop
        : job.note.isEmpty
        ? _role(context, job.role)
        : job.note;
    final selected = job.selected;
    final delivered = !job.ready && job.delivered != null;
    final current = desk.current == true;
    return UiPressable(
      key: ValueKey('art-card-${job.id}'),
      onTap: () => openArtDesk(context, desk, project.id, focus: job.id),
      builder: (_, hover) => Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 7),
        decoration: BoxDecoration(
          color: included
              ? c.ink.withValues(alpha: c.dark ? .085 : .06)
              : hover
              ? c.hover
              : c.bg.withValues(alpha: c.dark ? .72 : .85),
          border: Border.all(
            color: included
                ? c.ink
                : hover
                ? c.strong
                : c.line,
            width: included ? 1.2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 5,
          children: [
            Expanded(
              child: selected != null && !hidden
                  ? Image(image: desk.image(selected), fit: BoxFit.contain)
                  : Center(child: _ArtOutline(job, 111, 59)),
            ),
            Row(
              spacing: 5,
              children: [
                if (delivered)
                  Tooltip(
                    message: l.gwArtSent,
                    child: UiGlyph(UiGlyphs.check, color: c.ink, size: 14),
                  ),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 78),
                  child: Tooltip(
                    message: '${job.width} × ${job.height}',
                    child: Text(
                      job.ratio,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(11, color: c.muted),
                    ),
                  ),
                ),
              ],
            ),
            Row(
              spacing: 4,
              children: [
                Expanded(
                  child: Tooltip(
                    message: '$title  ·  ${job.width} × ${job.height}\n$note',
                    child: Text(
                      note,
                      style: UiText.sans(11.5, color: c.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (job.ready)
                  _batchToggle(
                    context,
                    job: job,
                    selected: selected!,
                    included: included,
                  )
                else
                  UiIconBox(
                    key: ValueKey('art-use-${job.id}'),
                    size: 24,
                    glyphSize: 14,
                    tone: UiIconBoxTone.bordered,
                    color: c.ink,
                    glyph: current ? UiGlyphs.image : UiGlyphs.upload,
                    tooltip: current ? l.gwArtCurrent : l.gwArtPick,
                    onTap: () => desk.pick(job, current),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _batchToggle(
    BuildContext context, {
    required GameArtBrief job,
    required String selected,
    required bool included,
  }) {
    final c = context.ui, l = context.l10n;
    void toggle() => setState(() {
      if (included) {
        basket.remove(job.id);
      } else {
        basket[job.id] = selected;
      }
    });
    if (!included) {
      return UiIconBox(
        key: ValueKey('art-in-batch-${job.id}'),
        size: 24,
        glyphSize: 14,
        tone: UiIconBoxTone.bordered,
        color: c.ink,
        glyph: UiGlyphs.plus,
        tooltip: l.gwArtKeep,
        onTap: toggle,
      );
    }
    return Tooltip(
      message: l.gwArtUnkeep,
      child: UiPressable(
        key: ValueKey('art-in-batch-${job.id}'),
        onTap: toggle,
        builder: (_, hover) => Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: hover ? Color.lerp(c.ink, c.page, .14)! : c.ink,
            borderRadius: BorderRadius.circular(7),
          ),
          child: UiGlyph(UiGlyphs.check, size: 14, color: c.page),
        ),
      ),
    );
  }

  Widget _triggerPill(
    BuildContext context, {
    required GameProject draft,
    required int sent,
    required int total,
    required Widget Function(GameArtBrief?, Widget) wrap,
  }) {
    final c = context.ui, l = context.l10n;
    return GenFloat(
      children: [
        wrap(
          null,
          Tooltip(
            message: '${l.gwArt}  ·  ${draft.title}  ($sent / $total)',
            waitDuration: const Duration(milliseconds: 300),
            child: UiPressable(
              key: const Key('art-tray'),
              onTap: () => _setExpanded(!expanded),
              builder: (_, hover) => Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: expanded
                      ? c.ink.withValues(alpha: c.dark ? .14 : .085)
                      : hover
                      ? c.control
                      : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    UiGlyph(UiGlyphs.palette, size: 15, color: c.ink),
                    Text(
                      '$sent / $total',
                      style: UiText.mono(
                        11.5,
                        weight: expanded ? FontWeight.w600 : FontWeight.w500,
                        color: expanded ? c.ink : c.muted,
                      ),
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

  Widget _expandedPanel(
    BuildContext context, {
    required Set<String> ids,
    required GameProject draft,
    required List<GameArtBrief> jobs,
    required Map<String, String> batch,
    required Widget Function(GameArtBrief?, Widget) wrap,
  }) {
    final c = context.ui, l = context.l10n;
    final id = draft.id;
    final singleProject = ids.length == 1;
    final radius = BorderRadius.circular(13);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final title = Text(
      draft.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: UiText.sans(12, color: singleProject ? c.muted : c.ink),
    );
    final panel = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _setExpanded(false),
      },
      child: DecoratedBox(
        key: const Key('art-tray-panel'),
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: GenFormat.shadow(c),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: StudioGlassSurface(
          borderRadius: radius,
          backdropBlur: true,
          useGradient: false,
          tintColor: c.card.withValues(alpha: c.dark ? .88 : .93),
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < 495;
              const gap = 10.0;
              const sidePad = 10.0;
              final span = box.maxWidth - sidePad * 2 + gap;
              final columns = math.min(
                jobs.length,
                math.max(1, (span / (152 + gap)).floor()),
              );
              final width = math.min(238.0, span / columns - gap);
              final arrows = jobs.length > columns;
              void step(int sign) =>
                  _stepArtStrip(context, strip, sign * columns * (width + gap));
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: c.line)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
                      child: Row(
                        children: [
                          UiGlyph(UiGlyphs.palette, size: 14.5, color: c.ink),
                          if (!compact || (batch.isEmpty && !arrows)) ...[
                            const SizedBox(width: 7),
                            Text(
                              l.gwArt,
                              style: UiText.sans(
                                12.5,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ],
                          SizedBox(width: singleProject ? 10 : 6),
                          Expanded(
                            child: singleProject
                                ? title
                                : UiAnchoredMenu(
                                    above: true,
                                    monochrome: true,
                                    items: [
                                      for (final key in ids)
                                        if (desk.project(key) case final owner?)
                                          UiMenuItem(
                                            key: ValueKey('art-project-$key'),
                                            label: owner.title,
                                            checked: id == key,
                                            onTap: () =>
                                                setState(() => project = key),
                                          ),
                                    ],
                                    trigger: (open) => Align(
                                      alignment: Alignment.centerLeft,
                                      child: UiPressable(
                                        key: const Key('art-projects'),
                                        onTap: open,
                                        builder: (_, hover) => Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 3.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: hover
                                                ? c.hover
                                                : c.control.withValues(
                                                    alpha: .55,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            spacing: 4,
                                            children: [
                                              Flexible(child: title),
                                              UiGlyph(
                                                UiGlyphs.chevronDown,
                                                color: c.muted,
                                                size: 12,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                          if (arrows) ...[
                            UiIconBox(
                              key: const Key('art-tray-prev'),
                              size: 26,
                              glyph: UiGlyphs.chevronLeft,
                              tooltip: l.gwPrevPage,
                              onTap: () => step(-1),
                            ),
                            UiIconBox(
                              key: const Key('art-tray-next'),
                              size: 26,
                              glyph: UiGlyphs.chevronRight,
                              tooltip: l.gwNextPage,
                              onTap: () => step(1),
                            ),
                            const SizedBox(width: 4),
                          ],
                          if (batch.isNotEmpty) ...[
                            UiBtn(
                              key: const Key('art-batch'),
                              tone: UiBtnTone.solid,
                              size: UiBtnSize.small,
                              onTap: () {
                                desk.deliver(batch);
                                setState(
                                  () => basket.removeWhere(
                                    (id, _) => batch.containsKey(id),
                                  ),
                                );
                              },
                              children: [
                                Text('${l.gwArtSubmit}  ${batch.length}'),
                              ],
                            ),
                            const SizedBox(width: 4),
                          ],
                          if (desk.leave != null &&
                              (!compact || batch.isEmpty)) ...[
                            UiIconBox(
                              size: 26,
                              glyphSize: 14,
                              glyph: UiGlyphs.layers,
                              tooltip: l.gwArtWorkshop,
                              onTap: () => desk.leave!(id),
                            ),
                            const SizedBox(width: 2),
                          ],
                          UiIconBox(
                            key: const Key('art-tray-close'),
                            size: 26,
                            glyphSize: 14,
                            glyph: UiGlyphs.close,
                            tooltip: l.common_close,
                            onTap: () => _setExpanded(false),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 148,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        sidePad,
                        10,
                        sidePad,
                        10,
                      ),
                      child: ListView.separated(
                        key: ValueKey('art-strip-$id'),
                        controller: strip,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.zero,
                        itemCount: jobs.length,
                        separatorBuilder: (_, _) => const SizedBox(width: gap),
                        itemBuilder: (ctx, i) {
                          final job = jobs[i];
                          return SizedBox(
                            width: width,
                            child: wrap(
                              job,
                              _brief(
                                ctx,
                                draft,
                                job,
                                i,
                                batch.containsKey(job.id),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (reduce) return panel;
    return TweenAnimationBuilder<double>(
      key: ValueKey(_openSession),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 6),
          child: child,
        ),
      ),
      child: panel,
    );
  }

  @override
  void didUpdateWidget(ArtTray old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) project = widget.active;
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: desk.events,
    builder: (context, _) {
      final all = desk.read();
      if (all.isEmpty) return const SizedBox.shrink();
      final ids = all.map((e) => e.project).toSet();
      final focus = project ?? widget.active;
      final draft = {
        if (focus != null && ids.contains(focus)) focus,
        ...ids,
      }.map(desk.project).nonNulls.firstOrNull;
      if (draft == null) return const SizedBox.shrink();
      final id = draft.id;
      final jobs = all.where((e) => e.project == id).toList();
      final sent = jobs.where((e) => e.delivered != null).length;
      final batch = {
        for (final j in jobs)
          if (j.ready && basket[j.id] == j.selected) j.id: j.selected!,
      };
      Widget wrap(GameArtBrief? b, Widget child) =>
          desk.drop?.call(b, expand, child) ?? child;

      final pill = _triggerPill(
        context,
        draft: draft,
        sent: sent,
        total: jobs.length,
        wrap: wrap,
      );
      final host = UiCanvasTrayHost.maybeOf(context);
      if (host != null) {
        if (expanded && !_portal.isShowing) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && expanded && !_portal.isShowing) _portal.show();
          });
        }
        final active = TickerMode.valuesOf(context).enabled;
        return OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (overlayContext) {
            if (!expanded || !host.allowOverlay || !active) {
              return const SizedBox.shrink();
            }
            final width = math.max(0.0, host.size.width - 32);
            if (width <= 0) return const SizedBox.shrink();
            return Positioned(
              left: 0,
              top: 0,
              child: CompositedTransformFollower(
                link: host.link,
                showWhenUnlinked: false,
                targetAnchor: Alignment.bottomLeft,
                followerAnchor: Alignment.bottomLeft,
                offset: Offset(16, -host.bottomInset),
                child: SizedBox(
                  width: width,
                  child: _expandedPanel(
                    overlayContext,
                    ids: ids,
                    draft: draft,
                    jobs: jobs,
                    batch: batch,
                    wrap: wrap,
                  ),
                ),
              ),
            );
          },
          child: Padding(
            padding: EdgeInsets.only(right: host.hasSiblingActions ? 8 : 0),
            child: pill,
          ),
        );
      }

      // Standalone fallback (outside GenCanvas, e.g. isolated widget tests).
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: _expandedPanel(
                context,
                ids: ids,
                draft: draft,
                jobs: jobs,
                batch: batch,
                wrap: wrap,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: pill,
          ),
        ],
      );
    },
  );
}
