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
  String? project;
  final basket = <String, String>{};
  final strip = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    strip.dispose();
    super.dispose();
  }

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
              ? c.goldInk.withValues(alpha: .065)
              : hover
              ? c.hover
              : c.bg,
          border: Border.all(
            color: included
                ? c.goldInk
                : hover
                ? c.faint
                : c.line,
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
                    child: UiGlyph(UiGlyphs.check, color: c.ok, size: 14),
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
                  UiIconBox(
                    key: ValueKey('art-in-batch-${job.id}'),
                    size: 24,
                    glyphSize: 14,
                    tone: included
                        ? UiIconBoxTone.plain
                        : UiIconBoxTone.bordered,
                    color: included ? c.goldInk : c.ink,
                    glyph: included ? UiGlyphs.check : UiGlyphs.plus,
                    tooltip: included ? l.gwArtUnkeep : l.gwArtKeep,
                    onTap: () => setState(() {
                      if (included) {
                        basket.remove(job.id);
                      } else {
                        basket[job.id] = selected!;
                      }
                    }),
                  )
                else
                  UiIconBox(
                    key: ValueKey('art-use-${job.id}'),
                    size: 24,
                    glyphSize: 14,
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

  void expand() {
    if (!expanded) setState(() => expanded = true);
  }

  @override
  void didUpdateWidget(ArtTray old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) project = widget.active;
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: desk.events,
    builder: (_, _) {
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
      final singleProject = ids.length == 1;
      final jobs = all.where((e) => e.project == id).toList();
      final sent = jobs.where((e) => e.delivered != null).length;
      final l = context.l10n, c = context.ui;
      final batch = {
        for (final j in jobs)
          if (j.ready && basket[j.id] == j.selected) j.id: j.selected!,
      };
      final title = Text(
        draft.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: UiText.sans(12, color: c.muted),
      );
      Widget wrap(GameArtBrief? b, Widget child) =>
          desk.drop?.call(b, expand, child) ?? child;

      return DecoratedBox(
        decoration: BoxDecoration(
          color: c.card,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxWidth < 495;
            const gap = 10.0;
            final span = box.maxWidth - 28 + gap;
            final columns = math.min(
              jobs.length,
              math.max(1, (span / (165 + gap)).floor()),
            );
            final width = math.min(238.0, span / columns - gap);
            final arrows = expanded && jobs.length > columns;
            void step(int sign) =>
                _stepArtStrip(context, strip, sign * columns * (width + gap));
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                wrap(
                  null,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
                    child: Row(
                      children: [
                        UiBtn(
                          key: const Key('art-tray'),
                          tone: UiBtnTone.ghost,
                          size: UiBtnSize.small,
                          onTap: () => setState(() => expanded = !expanded),
                          children: [
                            UiGlyph(UiGlyphs.palette, color: c.goldInk),
                            if (!compact || (batch.isEmpty && !arrows))
                              Text(l.gwArt),
                            Text(
                              '$sent / ${jobs.length}',
                              style: UiText.mono(11, color: c.muted),
                            ),
                            UiGlyph(
                              expanded
                                  ? UiGlyphs.chevronDown
                                  : UiGlyphs.chevronUp,
                            ),
                          ],
                        ),
                        // The project switcher already has 5 px of inner padding.
                        SizedBox(width: singleProject ? 10 : 5),
                        Expanded(
                          child: singleProject
                              ? title
                              : UiAnchoredMenu(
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
                                          horizontal: 5,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: hover ? c.hover : null,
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
                          const SizedBox(width: 5),
                        ],
                        if (batch.isNotEmpty)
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
                        if (desk.leave != null && (!compact || batch.isEmpty))
                          UiIconButton(
                            glyph: UiGlyphs.layers,
                            tooltip: l.gwArtWorkshop,
                            onPressed: () => desk.leave!(id),
                          ),
                      ],
                    ),
                  ),
                ),
                if (expanded)
                  SizedBox(
                    height: 146,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 5, 14, 10),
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
      );
    },
  );
}
