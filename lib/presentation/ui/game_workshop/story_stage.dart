part of 'scene_player.dart';

const _paperInk = Color(0xfff7f1e6);
const _goldInk = Color(0xffe9c385);

extension _StoryStage on _ScenePlayerState {
  Widget _toolbar(GameScene scene, VoidCallback back) {
    final l = context.l10n, c = context.ui;
    final title =
        widget.branchLabel ?? (preview ? l.gwPreview : 'v${run.edition}');
    final tone = immersive ? UiBtnTone.media : UiBtnTone.ghost;
    return WindowHeader(
      enabled: !widget.branch && !widget.besideDesigner,
      dragBackground: !widget.branch,
      minimumInlineWidth: 590,
      inlineDragWidth: 16,
      decoration: const BoxDecoration(),
      child: LayoutBuilder(
        builder: (ctx, box) {
          final compact = box.maxWidth < (widget.trial == null ? 640 : 895);
          final tight = box.maxWidth < (widget.trial == null ? 420 : 520);
          final overflow = <UiMenuItem>[
            if (!history &&
                run.project.program == null &&
                (activePanels.isNotEmpty ||
                    run
                        .options(cursor)
                        .any((o) => o.quick || o.command.isNotEmpty)))
              UiMenuItem(
                glyph: UiGlyphs.inbox,
                label: l.gwActionBox,
                onTap: () => _openActions(cursor),
              ),
            if (scene.illustrated) ...[
              UiMenuItem(
                glyph: UiGlyphs.image,
                label: l.gwExpandScene,
                onTap: () =>
                    openSceneIllustration(context, scene, widget.artwork),
              ),
              UiMenuItem(
                glyph: immersive ? UiGlyphs.book : UiGlyphs.expand,
                label: immersive ? l.gwTextView : l.gwStageView,
                onTap: () {
                  _update(() {
                    reading = !reading;
                    entering = false;
                  });
                  widget.saveLayout?.call('reader', reading ? 1 : 0);
                },
              ),
            ],
            if (activePanels.isNotEmpty)
              UiMenuItem(
                glyph: activePanels.singleOrNull?.mark.glyph ?? UiGlyphs.panel,
                label: l.gwPanel,
                onTap: () => _place(
                  layout == PanelLayout.hidden
                      ? run.project.layout == PanelLayout.hidden
                            ? PanelLayout.inline
                            : run.project.layout
                      : PanelLayout.hidden,
                ),
              ),
            if (widget.designerToggle case final toggle? when tight)
              UiMenuItem(
                glyph: UiGlyphs.spark,
                label: l.gwDesign,
                onTap: toggle,
              ),
          ];
          Widget action(
            String glyph,
            String tooltip,
            VoidCallback tap, {
            String? title,
            bool force = false,
          }) => UiBtn(
            tone: tone,
            size: compact ? UiBtnSize.normal : UiBtnSize.large,
            padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 13),
            tooltip: tooltip,
            onTap: tap,
            children: [
              UiGlyph(glyph),
              if (title != null && (!compact || force)) Text(title),
            ],
          );
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 18,
              vertical: immersive && !compact ? 17 : 10,
            ),
            child: Row(
              spacing: compact ? 5 : 9,
              children: [
                action(
                  UiGlyphs.arrowLeft,
                  l.wlBack,
                  back,
                  title: preview ? l.gwReturnDesk : null,
                ),
                if (!tight || widget.branch) ...[
                  Text(
                    title,
                    style: UiText.sans(
                      12.5,
                      color: immersive
                          ? _paperInk
                          : widget.branch
                          ? c.goldInk
                          : c.muted,
                    ),
                  ),
                  Text(
                    '/',
                    style: UiText.mono(
                      12,
                      color: immersive ? Colors.white60 : c.faint,
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    run.project.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      13.5,
                      color: immersive ? _paperInk : c.ink,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                if (cursor != run.head && !history)
                  action(
                    UiGlyphs.arrowRight,
                    l.gwHistoryAt,
                    () => _update(() {
                      cursor = run.head;
                      expandedPanel = null;
                      surfaceRevision++;
                      entering = false;
                    }),
                    title: l.gwHistoryAt,
                  ),
                if (widget.trial != null) ...[
                  action(
                    UiGlyphs.select,
                    l.gwPreviewFlag,
                    _mark,
                    title: l.gwPreviewFlag,
                  ),
                  action(
                    UiGlyphs.pause,
                    l.gwTryPause,
                    () => _owner(TrialOwner.paused),
                  ),
                ],
                if (widget.trial == null && !widget.branch && !history)
                  action(UiGlyphs.pause, l.gwPlayPause, _pauseGame),
                if (!tight)
                  for (final item in overflow)
                    action(
                      item.glyph!,
                      item.label,
                      item.onTap,
                      title: item.glyph == UiGlyphs.inbox && box.maxWidth > 1040
                          ? item.label
                          : null,
                    ),
                if (!widget.branch)
                  action(
                    UiGlyphs.branch,
                    l.gwWorlds,
                    _toggle,
                    title: l.gwWorlds,
                    force: !tight && widget.trial == null,
                  ),
                if (widget.designerToggle case final toggle? when !tight)
                  action(UiGlyphs.spark, l.gwDesign, toggle),
                if (tight && overflow.isNotEmpty)
                  UiAnchoredMenu(
                    right: true,
                    items: overflow,
                    trigger: (open) =>
                        action(UiGlyphs.more, l.imageMenu_more, open),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _adventure(GameScene scene, GameFrame frame, bool inline) {
    final c = context.ui, l = context.l10n;
    final chapter = (run.project.scenes.indexOf(scene) + 1).toString().padLeft(
      2,
      '0',
    );
    final illustrated = immersive;
    final gold = illustrated ? _goldInk : c.goldInk;
    final ink = illustrated ? _paperInk : c.ink;
    return LayoutBuilder(
      builder: (ctx, size) {
        final narrow = size.maxWidth < 600;
        final pad = narrow ? 16.0 : math.min(84.0, size.maxWidth * .055);
        final gutter = narrow ? 18.0 : 28.0;
        final showClock = illustrated && run.project.usesTime;
        final hasPanel =
            activePanels.isNotEmpty && layout != PanelLayout.hidden;
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (illustrated) ...[
              Row(
                spacing: 13,
                children: [
                  Text(
                    'SCENE   /   $chapter',
                    style: UiText.mono(11.5, color: gold, letterSpacing: .8),
                  ),
                  if (showClock) ...[
                    const Spacer(),
                    UiGlyph(UiGlyphs.clock, size: 14, color: gold),
                    Text(
                      gameClock(frame.minute),
                      style: UiText.mono(14, color: gold),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
            ] else if (scene.illustrated) ...[
              UiPressable(
                onTap: () =>
                    openSceneIllustration(context, scene, widget.artwork),
                builder: (_, over) => ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: narrow ? 175 : 244,
                    child: StagePicture(
                      image: widget.artwork,
                      backdrop: scene.art,
                      portrait: scene.portrait,
                      expression: scene.expression,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 27),
            ],
            Text(scene.name, style: literaryType(narrow ? 25 : 31, ink)),
            if (scene.hasAudio && widget.sounds != null)
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Theme(
                  data: illustrated ? GeistTheme.dark : Theme.of(context),
                  child: GameSoundControls(
                    sounds: widget.sounds!,
                    scene: scene,
                    visit: cursor,
                    entering: entering,
                    paused: history || paused || frozen,
                  ),
                ),
              ),
            _status(frame, inline: hasPanel, showTime: !showClock),
            if (scene.body.isNotEmpty) ...[
              SizedBox(height: illustrated ? 16 : 22),
              SelectionArea(
                child: Text(
                  scene.body,
                  style: illustrated
                      ? UiText.sans(narrow ? 15 : 16, color: ink, height: 1.95)
                      : literaryType(
                          narrow ? 17 : 19,
                          ink,
                        ).copyWith(height: 1.9, fontWeight: FontWeight.w400),
                ),
              ),
            ],
            for (final message in frame.events)
              Padding(
                padding: const EdgeInsets.only(top: 15),
                child: Text(message, style: literaryType(17, gold)),
              ),
            if (scene.body.isNotEmpty || inline)
              SizedBox(height: illustrated ? 19 : 29),
            for (final (i, choice) in scene.choices.indexed)
              _option(cursor, i, choice, stage: illustrated),
            if (inline) ...[
              const SizedBox(height: 14),
              _panels(PanelLayout.inline),
            ],
            if (run.project.isEnding(scene))
              Text(
                '—  ${l.gwEnd}  —',
                textAlign: TextAlign.center,
                style: UiText.sans(
                  13,
                  color: illustrated ? gold : c.faint,
                  letterSpacing: 2,
                ),
              ),
          ],
        );
        final story = illustrated
            ? ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 17, sigmaY: 17),
                  child: Container(
                    padding: EdgeInsets.all(gutter),
                    decoration: BoxDecoration(
                      color: const Color(0xc30c1014),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .16),
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: content,
                  ),
                ),
              )
            : content;
        return Align(
          alignment: illustrated ? Alignment.bottomLeft : Alignment.center,
          child: SingleChildScrollView(
            key: ValueKey(cursor),
            padding: EdgeInsets.fromLTRB(
              pad,
              16,
              pad,
              narrow ? 20 : math.min(65, size.maxHeight * .075),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: illustrated ? 640 : 660),
              child: story,
            ),
          ),
        );
      },
    );
  }
}
