part of 'rp_workshop.dart';

extension _RpStage on _RpWorkshopState {
  TextStageVisualSnapshot get currentVisual {
    final raw = doc.script(opening: opening, through: index);
    if (replaying == null) return doc.visual(raw);
    return RpSequence(doc, line).frame(
      doc,
      doc.visual(doc.script(opening: opening, through: index - 1)),
      cueMillis,
      index,
    );
  }

  Widget stage(
    bool tools, {
    RpProject? preview,
    int entry = 0,
    int beat = 0,
    RpRun run = const RpRun(),
  }) => LayoutBuilder(
    builder: (ctx, size) {
      final prefs = widget.prefs;
      final doc = preview ?? this.doc;
      final line = preview == null
          ? this.line
          : doc.openings[entry].lines[beat];
      final playerView = preview != null || this.playerView;
      final snap = preview == null
          ? currentVisual
          : doc.visual(doc.script(opening: entry, through: beat));
      final cg =
          prefs.stageForNew &&
          prefs.showIllustrations &&
          doc.backgrounds.any((bg) => bg.id == snap.bgId && bg.cg);
      final narrow = size.maxWidth < 600;
      final playing = preview == null && replaying != null;
      final small = size.maxHeight < 440;
      final corner = snap.placements.isEmpty
          ? 0.0
          : TextStudioVisualSpritesLayer.cornerSize(
              size.maxWidth,
              prefs.visualStageMode,
            );
      final inset = corner == 0 && snap.placements.isNotEmpty
          ? math.min(320.0, size.maxWidth * .30)
          : narrow
          ? 19.0
          : 36.0;
      final right = corner > 0 ? corner + 30 : inset;
      final empty = line.text.trim().isEmpty;
      ImageProvider resolve(String _, String name) => widget.image(name);
      final bg = TextStudioVisualBackdropLayer(
        storyId: doc.id,
        snapshot: snap,
        motion: prefs.enableStageFx && prefs.visualLivingMotion,
        backdrops: doc.backgrounds,
        displayMode: prefs.visualStageMode,
        bgDim: prefs.visualBgDim,
        imageResolver: resolve,
      );
      final lower = playerView
          ? 32.0
          : small
          ? 54.0
          : 126.0;
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-.4, -.46),
                  radius: 1.13,
                  colors: [
                    Color.alphaBlend(
                      c.goldInk.withValues(alpha: c.dark ? .08 : .05),
                      c.page,
                    ),
                    c.page,
                  ],
                ),
              ),
            ),
            if (playerView && prefs.stageForNew)
              StageIllustration(
                storyId: doc.id,
                visual: snap,
                entities: doc.actors,
                backdrops: doc.backgrounds,
                prefs: prefs,
                resolver: resolve,
                state: run.overlay(
                  TextStoryStageState(
                    visualStage: snap,
                    bgFx: TextStageBgFx.fromName(doc.atmosphere),
                  ),
                ),
                child: StagePreviewCaption(
                  markup: line.markup(doc.actors),
                  prefs: prefs,
                ),
              )
            else
            TextStoryCanvasFxStage(
              storyId: doc.id,
              stageState: run.overlay(
                TextStoryStageState(
                  visualStage: snap,
                  bgFx: TextStageBgFx.fromName(doc.atmosphere),
                ),
              ),
              enabled: prefs.enableStageFx,
              backdropLayer: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: playerView ? null : () => showPage(_Page.stage),
                child: bg,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (!cg)
                    TextStudioVisualSpritesLayer(
                      storyId: doc.id,
                      snapshot: snap,
                      entities: doc.actors,
                      cinematic: prefs.stageForNew,
                      backdrops: doc.backgrounds,
                      displayMode: prefs.visualStageMode,
                      livingMotion: prefs.visualLivingMotion,
                      envTintStrength: prefs.visualEnvTint,
                      composerHeight: lower,
                      imageResolver: resolve,
                      onSelectActor: playerView
                          ? null
                          : (id) {
                              actorId = id;
                              showPage(
                                line['actor'] == id
                                    ? _Page.lines
                                    : _Page.cast,
                              );
                            },
                    ),
                  if (!snap.hasBg &&
                      snap.placements.isEmpty &&
                      empty &&
                      !playerView &&
                      !small &&
                      size.maxWidth > 320)
                    Positioned(
                      top: size.maxHeight * .19,
                      left: 32,
                      right: 32,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 15,
                          children: [
                            UiGlyph(
                              UiGlyphs.layers,
                              size: 36,
                              color: c.goldInk,
                            ),
                            Text(
                              l.stageRpEmpty,
                              textAlign: TextAlign.center,
                              style: UiText.sans(15, color: c.muted),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: [
                                btn(
                                  l.roleCast,
                                  () => showPage(_Page.cast),
                                  glyph: UiGlyphs.userPlus,
                                ),
                                btn(
                                  l.rpStageSets,
                                  () => showPage(_Page.stage),
                                  glyph: UiGlyphs.image,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    left: inset,
                    right: right,
                    bottom: lower + 16,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: prefs.columnWidth,
                          maxHeight: math.max(50, size.maxHeight - lower - 92),
                        ),
                        child: SingleChildScrollView(
                          reverse: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: playing || playerView
                                ? null
                                : () => showPage(_Page.lines),
                            child: SizedBox(
                              width: double.infinity,
                              child: empty
                                  ? Text(
                                      playerView ? '' : l.stageRpStart,
                                      style: UiText.sans(20, color: c.faint),
                                    )
                                  : TextStudioStageProseView(
                                      key: ValueKey((line.id, playing)),
                                      rawText: line.markup(doc.actors),
                                      baseStyle: UiText.sans(
                                        17,
                                        color: c.ink,
                                        height: 1.75,
                                      ),
                                      enableStageFx: prefs.enableStageFx,
                                      hasVisualAssets:
                                          doc.actors.isNotEmpty ||
                                          doc.backgrounds.isNotEmpty,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (preview == null)
              Positioned(
                top: 10,
                left: 14,
                right: 14,
                child: Row(
                  children: [
                    if (!playerView)
                      Expanded(
                        child: Text(
                          '${l.gwEntry} ${opening + 1}    /    ${(index + 1).toString().padLeft(2, '0')}    ·    ${lines.length}',
                          style: UiText.mono(11, color: c.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (playerView) const Spacer(),
                    if (!tools || playerView)
                      icon(
                        UiGlyphs.panel,
                        l.stageRpEdit,
                        () => showPage(page),
                        key: 'tools',
                      ),
                    if (!narrow || playerView)
                      icon(
                        playerView ? UiGlyphs.pencil : UiGlyphs.eye,
                        playerView ? l.stageRpBack : l.stageRpPreviewFull,
                        () => refresh(() {
                          this.playerView = !playerView;
                          if (this.playerView) {
                            replay(0);
                          } else {
                            halt();
                          }
                        }),
                        key: 'player',
                      ),
                    icon(
                      playing ? UiGlyphs.stop : UiGlyphs.play,
                      playing ? l.common_close : l.stageRpTest,
                      () => playing ? refresh(halt) : replay(0),
                      key: 'watch',
                    ),
                  ],
                ),
              ),
            if (!playerView)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: lower,
                  decoration: BoxDecoration(
                    color: c.page.withValues(alpha: .96),
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 46,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            spacing: 4,
                            children: [
                              icon(
                                UiGlyphs.chevronLeft,
                                l.wlBack,
                                index > 0 ? () => focusLine(index - 1) : null,
                                key: 'prev',
                              ),
                              icon(
                                UiGlyphs.chevronRight,
                                l.stageRpNext,
                                index < lines.length - 1
                                    ? () => focusLine(index + 1)
                                    : null,
                                key: 'next',
                              ),
                              if (!narrow)
                                btn(
                                  l.stageRpAdd,
                                  addLine,
                                  glyph: UiGlyphs.plus,
                                  ghost: true,
                                ),
                              if (narrow)
                                icon(UiGlyphs.plus, l.stageRpAdd, addLine),
                              const Spacer(),
                              if (narrow && size.maxWidth > 344)
                                icon(UiGlyphs.eye, l.stageRpPreviewFull, () {
                                  refresh(() => this.playerView = true);
                                  replay(0);
                                }),
                              if (!tools || narrow)
                                for (final t in _Page.values.take(4))
                                  icon(
                                    tabs[t.index].$2,
                                    tabs[t.index].$1,
                                    () => showPage(t),
                                    hot: t == page,
                                  )
                              else
                                btn(
                                  l.stageRpCloseTools,
                                  () => refresh(() => this.tools = false),
                                  glyph: UiGlyphs.panel,
                                  ghost: true,
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (!small)
                        Expanded(
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                            scrollDirection: Axis.horizontal,
                            itemCount: lines.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final beat = lines[i];
                              final speaker =
                                  doc.actors
                                      .where((a) => a.id == beat['actor'])
                                      .firstOrNull
                                      ?.name ??
                                  l.stageRpNarrator;
                              return UiPressable(
                                key: Key('stage-beat-$i'),
                                onTap: () {
                                  focusLine(i);
                                  if (!narrow) showPage(_Page.lines);
                                },
                                builder: (_, hover) => Container(
                                  width: 178,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: i == index ? c.goldInk : c.line,
                                    ),
                                    color: i == index
                                        ? c.goldInk.withValues(alpha: .08)
                                        : hover
                                        ? c.hover
                                        : c.panel,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    spacing: 4,
                                    children: [
                                      Text(
                                        '${(i + 1).toString().padLeft(2, '0')}   $speaker',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: UiText.sans(
                                          11,
                                          color: i == index
                                              ? c.goldInk
                                              : c.muted,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                      Flexible(
                                        child: Text(
                                          beat.text.isEmpty
                                              ? l.stageRpStart
                                              : TextNarrativeStageParser.stripNarrativeStageMarkup(
                                                  beat.text,
                                                ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(12, color: c.ink),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
