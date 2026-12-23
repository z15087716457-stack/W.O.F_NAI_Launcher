part of 'stage_player.dart';

/// Shared composition for the editor's audience preview and the live reader.
class StageIllustration extends StatelessWidget {
  const StageIllustration({
    super.key,
    required this.storyId,
    required this.visual,
    required this.entities,
    required this.backdrops,
    required this.prefs,
    required this.resolver,
    required this.state,
    required this.child,
    this.world = '',
    this.deciding = false,
    this.clean = false,
    this.picture,
    this.mediaRevision = 0,
    this.pulse,
  });
  final String storyId, world;
  final TextStageVisualSnapshot visual;
  final List<TextStageEntity> entities;
  final List<TextStageBackdropAsset> backdrops;
  final TextReadingPrefs prefs;
  final TextStageImageResolver? resolver;
  final TextStoryStageState state;
  final TextStoryStagePulseEvent? pulse;
  final bool deciding, clean;
  final ImageProvider? picture;
  final int mediaRevision;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final enabled = prefs.visualStageMode != TextStageVisualDisplayMode.off;
    final motion =
        prefs.enableStageFx &&
        prefs.visualLivingMotion &&
        !MediaQuery.disableAnimationsOf(context);
    final asset = backdrops.where((b) => b.id == visual.bgId).firstOrNull;
    final still = enabled && prefs.showIllustrations
        ? picture ??
              (asset?.cg == true && world.isEmpty
                  ? resolver?.call(storyId, asset!.fileName)
                  : null)
        : null;
    const fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-.5, -.55),
          radius: 1.55,
          colors: [Color(0xff44505b), Color(0xff1c2a3b), Color(0xff101824)],
        ),
      ),
    );
    final plate = TextStudioVisualBackdropLayer(
      storyId: storyId,
      snapshot: visual,
      cinematic: true,
      motion: motion,
      backdrops: backdrops,
      displayMode: prefs.visualStageMode,
      bgDim: prefs.visualBgDim,
      mediaRevision: mediaRevision,
      imageResolver: resolver,
    );
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _StageStill(
            source: still,
            reduce:
                !prefs.enableStageFx || MediaQuery.disableAnimationsOf(context),
            live: TextStoryCanvasFxStage(
              storyId: storyId,
              stageState: state,
              enabled: prefs.enableStageFx,
              pulseEvent: pulse,
              backdropLayer: Stack(
                fit: StackFit.expand,
                children: [
                  fallback,
                  if (enabled && world.isNotEmpty)
                    StageWorld.background(
                      world,
                      motion: motion,
                      fallback: plate,
                    )
                  else if (enabled)
                    plate,
                ],
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (enabled && resolver != null)
                    TextStudioVisualSpritesLayer(
                      storyId: storyId,
                      snapshot: visual,
                      cinematic: true,
                      deciding: deciding,
                      entities: entities,
                      backdrops: backdrops,
                      displayMode: prefs.visualStageMode,
                      composerHeight: 134,
                      livingMotion: motion,
                      envTintStrength: prefs.visualEnvTint,
                      mediaRevision: mediaRevision,
                      imageResolver: resolver,
                    ),
                ],
              ),
            ),
          ),
          if (!clean)
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x40101b2b),
                      Colors.transparent,
                      Colors.transparent,
                      Color(0x83141d30),
                      Color(0xf3091020),
                    ],
                    stops: [0, .22, .52, .8, 1],
                  ),
                ),
              ),
            ),
          if (!clean)
            IgnorePointer(
              child: AnimatedContainer(
                duration: motion
                    ? const Duration(milliseconds: 500)
                    : Duration.zero,
                color: const Color(
                  0xff0c1525,
                ).withValues(alpha: deciding ? 0.25 : 0),
              ),
            ),
          if (!clean &&
              picture == null &&
              enabled &&
              (asset != null || world.isNotEmpty))
            Positioned(
              left: 23,
              top: 18,
              right: deciding ? 162 : 64,
              child: IgnorePointer(
                child: Row(
                  children: [
                    const UiGlyph(UiGlyphs.spark, color: _gold, size: 16),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        world.isNotEmpty
                            ? StageWorld.label(context, world)
                            : asset!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: literaryType(14, _ink).copyWith(
                          letterSpacing: 1.6,
                          shadows: const [
                            Shadow(color: Color(0x99000000), blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          KeyedSubtree(key: const ValueKey('stage-content'), child: child),
        ],
      ),
    );
  }
}

class StagePreviewCaption extends StatelessWidget {
  const StagePreviewCaption({
    super.key,
    required this.markup,
    required this.prefs,
  });
  final String markup;
  final TextReadingPrefs prefs;
  @override
  Widget build(BuildContext context) {
    final parsed = TextNarrativeStageParser.parse(markup);
    final name =
        parsed.blocks.whereType<TextStageSayBlock>().firstOrNull?.name ?? '';
    final line = StageLine(
      name,
      0,
      parsed.blocks.expand((b) => b.ops).toList(),
      parsed.totalVisibleRunes,
    );
    return StageCaption(line: line, shown: line.length, prefs: prefs);
  }
}

class StageCaption extends StatelessWidget {
  const StageCaption({
    super.key,
    required this.line,
    required this.shown,
    required this.prefs,
    this.tools = const [],
    this.advance,
  });
  final StageLine line;
  final int shown;
  final TextReadingPrefs prefs;
  final List<Widget> tools;
  final VoidCallback? advance;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth > 720;
      final w = math.min(1160.0, box.maxWidth * (wide ? 0.79 : .88));
      final fs = _font(prefs, box.maxWidth);
      final style = literaryType(fs, _ink).copyWith(
        fontWeight: FontWeight.w500,
        height: 1.72,
        letterSpacing: .65,
        shadows: const [Shadow(color: Color(0x88071325), blurRadius: 5)],
      );
      final ops = <TextStageTextOp>[];
      var left = shown;
      for (final op in line.ops.whereType<TextStageTextOp>()) {
        if (left <= 0) break;
        ops.add(
          left >= op.runeLength
              ? op
              : TextStageTextOp(
                  text: String.fromCharCodes(op.text.runes.take(left)),
                  style: op.style,
                ),
        );
        left -= op.runeLength;
      }
      final bottom = math.min(36.0, box.maxHeight * .052);
      final bodyHeight = math.min(
        box.maxHeight * .46,
        math.max(
          50.0,
          MediaQuery.textScalerOf(context).scale(fs) *
              1.8 *
              (box.maxWidth < 550 ? 3 : 2),
        ),
      );
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: SizedBox(
            width: w,
            child: SingleChildScrollView(
              reverse: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          line.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: literaryType(fs + 2, _gold).copyWith(
                            letterSpacing: 2,
                            shadows: const [
                              Shadow(blurRadius: 7, color: Colors.black54),
                            ],
                          ),
                        ),
                      ),
                      ...tools,
                    ],
                  ),
                  const SizedBox(height: 6),
                  const _Filigree(),
                  SizedBox(height: wide ? 13 : 9),
                  SizedBox(
                    height: bodyHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: SingleChildScrollView(
                              reverse: true,
                              child: SizedBox(
                                width: double.infinity,
                                child: stageLineText(
                                  ops,
                                  style,
                                  prefs.enableStageFx,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (advance != null)
                          Opacity(
                            opacity: shown >= line.length ? 1 : 0,
                            child: _Tool(
                              context.l10n.stageReadNext,
                              'M3 10L12 19L21 10M8 7L12 11L16 7L12 3Z',
                              advance!,
                              gold: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Tool extends StatelessWidget {
  const _Tool(this.tip, this.glyph, this.tap, {this.gold = false, super.key});
  final String tip, glyph;
  final VoidCallback tap;
  final bool gold;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: UiPressable(
      onTap: tap,
      builder: (_, hover) => Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: hover ? Colors.white12 : Colors.transparent,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: UiGlyph(glyph, color: hover || gold ? _gold : _ink, size: 17),
      ),
    ),
  );
}

class _Filigree extends StatelessWidget {
  const _Filigree();
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 5,
    child: Row(
      children: [
        _gem(true),
        const Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [_gold, Color(0x84ffdc9f), Color(0x55ffdc9f)],
              ),
            ),
            child: SizedBox(height: 1),
          ),
        ),
        _gem(true),
      ],
    ),
  );
}

Widget _gem(bool fill) => Transform.rotate(
  angle: math.pi / 4,
  child: Container(
    width: 5,
    height: 5,
    decoration: BoxDecoration(
      border: Border.all(color: _gold.withValues(alpha: fill ? 1 : .57)),
      color: fill ? _gold : null,
    ),
  ),
);

class _Option extends StatelessWidget {
  const _Option(
    this.text,
    this.tap, {
    super.key,
    required this.index,
    required this.animation,
    required this.reduced,
  });
  final String text;
  final VoidCallback tap;
  final int index;
  final Animation<double> animation;
  final bool reduced;
  @override
  Widget build(BuildContext context) {
    final start = .175 + math.min(index, 3) * .105;
    final fade = animation.drive(
      CurveTween(
        curve: Interval(start, start + .5, curve: Curves.easeOutCubic),
      ),
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .22),
          end: Offset.zero,
        ).animate(fade),
        child: Semantics(
          button: true,
          child: UiPressable(
            onTap: tap,
            builder: (_, hover) {
              final color = hover
                  ? const Color(0xee473829)
                  : const Color(0xe5152032);
              final rule = Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      _gold.withValues(alpha: hover ? 1 : .76),
                      Colors.transparent,
                    ],
                  ),
                ),
              );
              return AnimatedContainer(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      color.withValues(alpha: .68),
                      color,
                      color.withValues(alpha: .68),
                      Colors.transparent,
                    ],
                    stops: const [0, .18, .5, .82, 1],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    rule,
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 30),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 49),
                        child: Row(
                          children: [
                            _gem(hover),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Text(
                                  text,
                                  textAlign: TextAlign.center,
                                  style: literaryType(18, hover ? _gold : _ink)
                                      .copyWith(
                                        height: 1.48,
                                        letterSpacing: 1.05,
                                        shadows: const [
                                          Shadow(
                                            color: Colors.black54,
                                            blurRadius: 5,
                                          ),
                                        ],
                                      ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _gem(hover),
                          ],
                        ),
                      ),
                    ),
                    rule,
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

extension _StageScreen on _PerformanceState {
  Widget _mute(BuildContext context) {
    final l = context.l10n;
    return _Tool(
      prefs.soundscapeMuted ? l.gwAudioWake : l.gwAudioMute,
      prefs.soundscapeMuted
          ? 'M11 4L6 8H3V16H6L11 20ZM16 10L21 15M21 10L16 15'
          : 'M11 4L6 8H3V16H6L11 20ZM15 9Q18 12 15 15M18 6Q24 12 18 18',
      () => actions.onSoundscapeSetMuted?.call(!prefs.soundscapeMuted),
    );
  }

  Widget _screen(BuildContext context) {
    final l = context.l10n;
    final busy = data.generating;
    final deciding = player && !busy;
    final showDock = deciding && (!story.rp.closed || ooc);
    final feedback = dispatched;
    final images = pictures;
    final narrow = widget.size.width < 540;
    final secondary = <Widget>[
      if (reading && !narrow)
        _Tool(
          l.stageHistory,
          UiGlyphs.book,
          toggleHistory,
          key: const Key('stage-history'),
        ),
      if (!narrow)
        _Tool(
          l.stageHide,
          UiGlyphs.eyeOff,
          toggleClean,
          key: const Key('stage-clean'),
        ),
      if (actions.onSoundscapeSetMuted != null && !narrow) _mute(context),
    ];
    final primary = <Widget>[
      if (images.isNotEmpty)
        _Tool(
          l.stagePicture,
          UiGlyphs.image,
          cyclePicture,
          key: const Key('stage-picture'),
          gold: picture < images.length,
        ),
      if (reading && !inPast && skipTarget == null)
        _Tool(
          auto ? l.stageManual : l.stageAuto,
          auto ? UiGlyphs.pause : UiGlyphs.play,
          toggleAuto,
          key: const Key('stage-auto'),
          gold: auto,
        ),
      if (!reading)
        _Tool(
          l.stageHistory,
          UiGlyphs.book,
          toggleHistory,
          key: const Key('stage-history'),
        ),
      if (canBack)
        _Tool(
          l.stageReadPrevious,
          UiGlyphs.undo,
          back,
          key: const Key('stage-previous'),
        ),
      if (actions.onSoundscapeSetMuted != null &&
          narrow &&
          !(reading && images.isNotEmpty))
        _mute(context),
      if (inPast)
        _Tool(
          l.stageReadCurrent,
          UiGlyphs.play,
          advance,
          gold: true,
          key: const Key('stage-resume'),
        )
      else if (reading && skipTarget == null)
        _Tool(
          l.stageReadSkip,
          UiGlyphs.skip,
          () => advance(skip: true),
          key: const Key('stage-skip'),
        ),
    ];
    final controls = <Widget>[
      _StageControls(primary: primary, secondary: secondary, reduced: reduced),
    ];
    final visual = frame.visual;
    return Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: _keys,
      child: StageIllustration(
        storyId: story.id,
        visual: visual,
        entities: entities,
        backdrops: sets,
        prefs: prefs,
        resolver: data.visualImageResolver,
        mediaRevision: data.mediaRevision,
        world: place.world,
        deciding: deciding,
        clean: clean,
        picture: picture < images.length
            ? FileImage(File(images[picture]))
            : null,
        state: story.rp.overlay(story.stageState),
        pulse: data.lastStagePulse,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: clean || history != null,
              child: ExcludeFocus(
                excluding: clean || history != null,
                child: Listener(
                  onPointerSignal: wheel,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onSecondaryTap: toggleClean,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          key: const Key('stage-advance'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            dock?.leaveEditor();
                            focus.requestFocus();
                            advance();
                          },
                        ),
                        if (line != null && !jumped)
                          ExcludeFocus(
                            excluding: player,
                            child: IgnorePointer(
                              ignoring: player,
                              child: FadeTransition(
                                opacity: handoff
                                    .drive(
                                      CurveTween(curve: const Interval(0, .35)),
                                    )
                                    .drive(Tween<double>(begin: 1, end: 0)),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.deferToChild,
                                  onTap: advance,
                                  child: StageCaption(
                                    line: line!,
                                    shown: shown,
                                    prefs: prefs,
                                    tools: player ? const [] : controls,
                                    advance: advance,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (busy && reading)
                          Positioned(
                            right: 12,
                            top: 6,
                            child: UiBtn(
                              tone: UiBtnTone.media,
                              onTap: actions.onStopGeneration,
                              children: [
                                const UiGlyph(UiGlyphs.stop),
                                if (waiting) Text(l.stageReadWaiting),
                              ],
                            ),
                          ),
                        if (deciding)
                          Positioned(
                            top: 6,
                            right: 14,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: controls,
                            ),
                          ),
                        Column(
                          children: [
                            Expanded(
                              child: deciding
                                  ? _gate(_decisions(context))
                                  : busy &&
                                        feedback != null &&
                                        !reading &&
                                        !reduced
                                  ? IgnorePointer(
                                      child: Center(
                                        child: TweenAnimationBuilder<double>(
                                          tween: Tween(begin: 1, end: 0),
                                          duration: const Duration(
                                            milliseconds: 340,
                                          ),
                                          builder: (_, v, child) =>
                                              Opacity(opacity: v, child: child),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 24,
                                              vertical: 12,
                                            ),
                                            color: const Color(0xd7473829),
                                            child: Text(
                                              feedback,
                                              style: literaryType(18, _gold),
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            if (busy && !reading)
                              Align(
                                alignment: Alignment.center,
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: UiBtn(
                                    tone: UiBtnTone.media,
                                    onTap: actions.onStopGeneration,
                                    children: [
                                      const UiGlyph(UiGlyphs.stop),
                                      Text(l.stageReadWaiting),
                                    ],
                                  ),
                                ),
                              ),
                            if (deciding && host.error != null)
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: widget.size.height * .39,
                                ),
                                child: SingleChildScrollView(child: host.error),
                              ),
                            if (busy && host.progress != null) host.progress!,
                            Offstage(
                              offstage: !showDock,
                              child: TickerMode(
                                enabled: showDock,
                                child: _gate(
                                  FadeTransition(
                                    opacity: handoff.drive(
                                      CurveTween(
                                        curve: const Interval(.38, .93),
                                      ),
                                    ),
                                    child: SlideTransition(
                                      position: handoff
                                          .drive(
                                            CurveTween(
                                              curve: const Interval(
                                                .31,
                                                1,
                                                curve: Curves.easeOutCubic,
                                              ),
                                            ),
                                          )
                                          .drive(
                                            Tween(
                                              begin: const Offset(0, .2),
                                              end: Offset.zero,
                                            ),
                                          ),
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxHeight:
                                              widget.size.height *
                                              (host.error == null ? 0.70 : .53),
                                        ),
                                        child: SingleChildScrollView(
                                          reverse: true,
                                          child: host.dock,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (clean)
              GestureDetector(
                key: const Key('stage-restore'),
                behavior: HitTestBehavior.opaque,
                onTap: toggleClean,
                onSecondaryTap: toggleClean,
              ),
            ?history,
          ],
        ),
      ),
    );
  }

  Widget _gate(Widget child) => AnimatedBuilder(
    animation: handoff,
    child: child,
    builder: (_, content) {
      final blocked = !player || !handoffReady || data.generating;
      return ExcludeFocus(
        excluding: blocked,
        child: IgnorePointer(ignoring: blocked, child: content),
      );
    },
  );

  Widget _hotspot(BuildContext context, RpMap row) {
    final l = context.l10n;
    return UiBtn(
      key: ValueKey("rp-action-${row['id']}"),
      tone: UiBtnTone.media,
      tooltip: story.rp.allows(row)
          ? null
          : row['hint'] as String? ?? l.rpwLocked,
      onTap: story.rp.allows(row) && actions.onRpAction != null
          ? () => actions.onRpAction!(
              story.id,
              row['id'] as String,
              story.rp.version,
            )
          : null,
      children: [Flexible(child: Text(row['name'] as String))],
    );
  }

  Widget _decisions(BuildContext context) {
    final l = context.l10n;
    final width = widget.size.width;
    final list = options;
    final last = story.blocks.lastOrNull;
    final oocText = ooc && last?.source == TextBlockSource.oocAi
        ? last?.activeText
        : null;
    final hotspots = rpRows(story.rp.rules['actions']).where(
      (row) =>
          row['hotspot'] == true &&
          (row['hidden'] != true || story.rp.allows(row)),
    );
    final selected = picked;
    return ValueListenableBuilder<bool>(
      valueListenable: host.editing,
      builder: (context, editing, _) {
        final hidden = editing && !ooc;
        // Keep authored hotspot coordinates when the scene is unobstructed.
        // If a choice list needs the same space, group all actions into
        // one scrollable column so neither control can cover another.
        if (list.isEmpty &&
            !pending &&
            !ooc &&
            canRespond &&
            story.rp.ending.isEmpty &&
            story.timeline.brief(story) == null &&
            hotspots.isNotEmpty &&
            !editing) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 46, 12, 6),
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (final row in hotspots)
                  Align(
                    alignment: Alignment(
                      (row['x'] as num? ?? 50).clamp(0, 100) / 50 - 1,
                      (row['y'] as num? ?? 40).clamp(0, 100) / 50 - 1,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 190),
                      child: _hotspot(context, row),
                    ),
                  ),
              ],
            ),
          );
        }
        return IgnorePointer(
          ignoring: hidden,
          child: AnimatedOpacity(
            opacity: hidden ? 0 : 1,
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 270),
            child: Padding(
              padding: EdgeInsets.only(
                top: widget.size.height < 350
                    ? 29
                    : width < widget.size.height * 1.42 &&
                          frame.visual.placements.isNotEmpty &&
                          !pending
                    ? widget.size.height * .36
                    : 47,
                bottom: 6,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.min(
                      width - 8,
                      math.max(width * .47, math.min(440.0, width * .93)),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (story.rp.ending.isNotEmpty)
                          UiBtn(
                            tone: UiBtnTone.media,
                            onTap: actions.onOpenJournal,
                            children: [
                              Flexible(
                                child: Text(
                                  '${l.rpwEnding} · ${story.rp.ending['name']}',
                                ),
                              ),
                            ],
                          ),
                        if (story.rp.closed && !ooc)
                          UiBtn(
                            tone: UiBtnTone.media,
                            onTap: () =>
                                actions.onSetComposerMode(TextComposerMode.ooc),
                            children: [Text(l.textStudio_composerOoc)],
                          ),
                        if (oocText != null)
                          Container(
                            color: Colors.black45,
                            padding: const EdgeInsets.all(15),
                            child: SelectableText(
                              oocText,
                              style: UiText.sans(15, color: _ink),
                            ),
                          ),
                        if (pending && canRespond && !ooc)
                          TextPendingRollCheckCard(
                            check: story.pendingRollCheck!,
                            reducedMotion: reduced,
                            onPlayRollSfx: (id) =>
                                actions.onSoundscapePlaySfx?.call(id, vol: .85),
                            onResolved: (result) =>
                                actions.onRollCheckResolved?.call(result),
                            onDismiss: () => actions.onDismissRollCheck?.call(),
                          ),
                        if (!pending && canRespond && !ooc) ...[
                          if (selected != null) ...[
                            Text(
                              l.stageReadPending,
                              style: UiText.sans(14, color: _ink),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Text(
                                selected.text,
                                style: literaryType(17, _ink),
                              ),
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                UiBtn(
                                  tone: UiBtnTone.media,
                                  onTap: clearSelection,
                                  children: [Text(l.common_cancel)],
                                ),
                                UiBtn(
                                  tone: UiBtnTone.media,
                                  onTap: () {
                                    clearSelection();
                                    dock?.reviewChoice(selected);
                                  },
                                  children: [Text(l.stageReadAppend)],
                                ),
                              ],
                            ),
                          ] else ...[
                            for (final (index, item) in list.indexed)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 5,
                                ),
                                child: Semantics(
                                  label: l.stageReadChoices,
                                  child: _Option(
                                    item.text,
                                    () => _pick(item),
                                    key: ValueKey('stage-choice-$index'),
                                    index: index,
                                    animation: handoff,
                                    reduced: reduced,
                                  ),
                                ),
                              ),
                            for (final row in hotspots)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 3,
                                ),
                                child: _hotspot(context, row),
                              ),
                            host.brief,
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
