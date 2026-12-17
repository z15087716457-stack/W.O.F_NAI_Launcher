part of 'style_lab_page.dart';

extension _History on _LabState {
  bool get favorites => lib.favoritesOnly;
  String modeLabel(StyleMode mode) =>
      [l.styleLabAuto, l.styleLabExplore, l.styleLabFocus][mode.index];

  Widget feedTabs({StateSetter? update, bool showCounts = false}) => segments(
    showCounts
        ? [
            '${l.generation_history} ${lib.history.length}',
            '${l.styleLabLiked} ${lib.liked.length}',
          ]
        : [l.generation_history, l.styleLabLiked],
    favorites ? 1 : 0,
    (i) {
      refresh(() => lib.favoritesOnly = i == 1);
      widget.changed();
      update?.call(() {});
    },
    intrinsic: !showCounts,
    flexes: showCounts ? const [1, 1] : null,
    activeFill: favorites ? c.labRose : null,
    activeColor: favorites ? c.labHeart : null,
    trackColor: showCounts ? c.labLow : c.labBox,
    height: showCounts ? 36 : 34,
  );

  Widget tile(StyleFrame f, {StateSetter? update}) {
    final grid = update != null;
    final i = lib.history.indexOf(f) + 1;
    final isCur = f == current;
    final peeking = !grid && compare == f;
    Future<void> openRecord() async {
      await viewRecord(f);
      if (mounted) update?.call(() {});
    }

    final imageBox = _HoverScale(
      enabled: !grid,
      child: GestureDetector(
        onTap: openRecord,
        onLongPressStart: grid ? null : (_) => peek(f),
        onLongPressEnd: grid ? null : (_) => peek(null),
        onLongPressCancel: grid ? null : () => peek(null),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: peeking
                  ? c.labTint
                  : isCur
                  ? c.labTint.withValues(alpha: .72)
                  : c.labRim,
              width: peeking ? 2 : 1,
            ),
            boxShadow: grid ? null : shadow(),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              picture(f.image, cache: grid ? 400 : _railWidth),
              if (!grid && isCur)
                Positioned(
                  top: 5,
                  left: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: _freshLike
                          ? const Color(0xffc22f58)
                          : const Color(0xcc11192e),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: txt(
                      _freshLike ? l.styleLabRemembered : l.styleLabThisFrame,
                      10,
                      bold: true,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final heartBtn = Positioned(
      right: 5,
      bottom: 5,
      child: Semantics(
        label: l.styleLabLike,
        toggled: f.liked,
        button: true,
        child: UiPressable(
          key: Key('style-heart-$i'),
          onTap: widget.busy
              ? null
              : () {
                  rate(f, StyleVote.like);
                  update?.call(() {});
                },
          builder: (ctx, hover) => Container(
            width: grid ? 29 : 25,
            height: grid ? 29 : 25,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.labShade.withValues(alpha: hover ? 0.92 : .68),
              border: Border.all(color: Colors.white24),
            ),
            child: glyph(
              _Icons.heart,
              filled: f.liked,
              size: grid ? 15 : 13.5,
              color: f.liked ? c.labHeart : Colors.white,
            ),
          ),
        ),
      ),
    );

    if (!grid) {
      return Stack(fit: StackFit.expand, children: [imageBox, heartBtn]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [imageBox, heartBtn]),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: openRecord,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                children: [
                  Expanded(
                    child: txt(
                      isCur ? l.styleLabThisFrame : l.styleLabFrameNum(i),
                      12,
                      color: c.labSub,
                    ),
                  ),
                  txt(modeLabel(f.signal.mode), 11, color: c.labSoft),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget film(double height) {
    final feed = favorites ? lib.liked : lib.history;
    final previous = feed.reversed.skipWhile((f) => f != current).skip(1);
    final list = (favorites ? feed : previous).take(4).toList();
    final h = ((height - 126) / 4).clamp(30.0, height > 630 ? 104.0 : 82.0);
    return Center(
      child: SizedBox(
        width: 120,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: height > 630 ? 12 : 9,
          children: [
            FittedBox(fit: BoxFit.scaleDown, child: feedTabs()),
            if (list.isEmpty)
              SizedBox(
                height: math.min(380, math.max(0, height - 120)),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: txt(
                      favorites
                          ? l.styleLabRailLikeHint
                          : feed.isEmpty
                          ? l.styleLabNoHistory
                          : l.styleLabRailPrevHint,
                      12,
                      color: c.labSoft,
                      lines: 3,
                      align: TextAlign.center,
                    ),
                  ),
                ),
              )
            else
              for (final f in list)
                Flexible(
                  child: SizedBox(
                    width: height > 630 ? 82 : 74,
                    height: h,
                    child: tile(f),
                  ),
                ),
            button(
              key: const Key('style-all'),
              on: () => history(),
              icon: favorites ? _Icons.heart : UiGlyphs.clock,
              heart: favorites,
              bg: Colors.transparent,
              trailingIcon: UiGlyphs.chevronRight,
              text: '${l.wlAll} ${feed.length}',
              height: 29,
              font: 12,
              color: favorites ? c.labHeart : c.labSub,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> history() => modal<void>((ctx, update) {
    final list = favorites ? lib.liked : lib.history.reversed.toList();
    return popup(
      ctx,
      lib.name,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
            child: SizedBox(
              width: 248,
              child: feedTabs(update: update, showCounts: true),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: txt(
                      favorites ? l.styleLabNoLikes : l.styleLabNoHistory,
                      15,
                      color: c.labSoft,
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 176,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 12,
                          childAspectRatio: .72,
                        ),
                    itemCount: list.length,
                    itemBuilder: (ctx, i) => tile(list[i], update: update),
                  ),
          ),
        ],
      ),
      width: 900,
      height: 690,
    );
  });

  Future<void> viewRecord(StyleFrame f) => modal<void>((ctx, update) {
    final index = lib.history.indexOf(f) + 1;
    final saved = isSaved(f);
    return popup(
      ctx,
      f == current ? l.styleLabRecipe : l.styleLabFrameNum(index),
      LayoutBuilder(
        builder: (ctx, box) {
          final preview = GestureDetector(
            onTap: () => zoom(f),
            child: MouseRegion(
              cursor: SystemMouseCursors.zoomIn,
              child: picture(f.image, fit: BoxFit.contain),
            ),
          );
          final info = SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                record(f),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    button(
                      on: widget.busy
                          ? null
                          : () {
                              rate(f, StyleVote.like);
                              update(() {});
                            },
                      icon: _Icons.heart,
                      heart: f.liked,
                      text: f.liked ? l.styleLabLiked : l.styleLabLike,
                      filled: true,
                    ),
                    if (widget.save != null)
                      button(
                        key: const Key('style-record-save'),
                        on: _saving
                            ? null
                            : () async {
                                await saveFrame(f);
                                if (ctx.mounted) update(() {});
                              },
                        icon: saved ? UiGlyphs.check : UiGlyphs.download,
                        text: saved ? l.styleLabSaved : l.gen_saveImage,
                        color: saved ? c.labOk : null,
                        bg: saved ? c.labOkBg : null,
                        filled: true,
                      ),
                    copyButton(f),
                    button(
                      on: widget.busy ? null : () => settings(f),
                      icon: _Icons.tune,
                      text: l.styleLabReuse,
                      primary: true,
                    ),
                  ],
                ),
              ],
            ),
          );
          if (box.maxWidth < 600) {
            return Column(
              children: [
                Expanded(child: preview),
                Expanded(child: info),
              ],
            );
          }
          return Row(
            children: [
              Expanded(
                child: Container(
                  color: c.labCompose,
                  padding: const EdgeInsets.all(16),
                  child: preview,
                ),
              ),
              Container(width: 1, color: c.labLine),
              SizedBox(width: 318, child: info),
            ],
          );
        },
      ),
      subtitle: '${modeLabel(f.signal.mode)} · ${f.scene.summary}',
      height: 700,
      width: 920,
    );
  });

  Future<void> zoom(StyleFrame f) => modal<void>(
    (ctx, update) => _StyleZoomViewer(
      frame: f,
      isSaved: () => isSaved(f),
      onSave: widget.save == null ? null : () => saveFrame(f),
      onClose: () => Navigator.pop(ctx),
    ),
  );

  Widget inspector(StyleFrame f) => glass(
    Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 15, 12, 10),
          child: Row(
            children: [
              Expanded(child: txt(l.styleLabRecipe, 16, bold: true)),
              button(icon: UiGlyphs.close, on: toggleRecipe),
            ],
          ),
        ),
        line(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            child: record(f),
          ),
        ),
        line(),
        Padding(
          padding: const EdgeInsets.all(14),
          child: copyButton(f, wide: true),
        ),
      ],
    ),
  );

  Widget copyButton(StyleFrame f, {bool wide = false}) => button(
    on: () async {
      await Clipboard.setData(ClipboardData(text: f.scene.recipe(f.signal)));
      if (mounted) showStudioNotice(context, l.common_copied);
    },
    text: l.styleLabCopy,
    icon: UiGlyphs.copy,
    filled: true,
    width: wide ? double.infinity : null,
  );

  Widget record(StyleFrame f) {
    final signal = f.signal;
    final p = f.scene.request(signal);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 15,
      children: [
        Row(
          spacing: 11,
          children: [
            SizedBox(
              width: 49,
              height: 56,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: picture(f.image, cache: 110),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  txt(
                    '${modeLabel(signal.mode)} · ${lib.name}',
                    14,
                    bold: true,
                  ),
                  txt(f.scene.summary, 12, color: c.labSoft),
                ],
              ),
            ),
          ],
        ),
        line(),
        if (signal.picks.any((g) => g.familiar))
          Row(
            spacing: 7,
            children: [
              glyph(_Icons.heart, size: 12, color: c.labHeart, filled: true),
              Expanded(
                child: txt(l.styleLabRecipeHint, 12, color: c.labSub, lines: 2),
              ),
            ],
          ),
        for (final artist in [true, false]) ...[
          Row(
            children: [
              Expanded(
                child: txt(
                  artist ? l.wiki_categoryArtist : l.styleLabOther,
                  14,
                  bold: true,
                ),
              ),
              txt(
                count(
                  artist,
                  signal.picks.where((g) => g.artists == artist).length,
                ),
                12,
                color: c.labSoft,
              ),
            ],
          ),
          if (!artist && signal.picks.where((g) => !g.artists).isEmpty)
            txt(l.styleLabArtistsOnly, 12, color: c.labSoft)
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final g in signal.picks.where((g) => g.artists == artist))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: g.familiar ? c.labRose : c.labHover,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        if (g.familiar)
                          glyph(
                            _Icons.heart,
                            size: 11,
                            color: c.labHeart,
                            filled: true,
                          ),
                        Flexible(child: txt(g.name, 12, lines: 3)),
                        txt('×${g.label}', 10.5, color: c.labSub),
                      ],
                    ),
                  ),
              ],
            ),
        ],
        line(),
        _RecordDetails(
          frame: f,
          request: p,
          onReuse: widget.busy ? null : () => settings(f),
        ),
      ],
    );
  }

  Future<void> help() {
    final shortcuts = <(String, String)>[
      (l.styleLabDraw, 'Enter'),
      (l.styleLabLike, 'L'),
      (l.gen_saveImage, 'S'),
      (l.styleLabCompare, l.styleLabKeySpace),
      (l.styleLabRecipe, 'R'),
      (l.styleLabZoom, 'Z'),
      (l.styleLabKeyBack, 'Esc'),
    ];
    return modal<void>(
      (ctx, update) => popup(
        ctx,
        l.styleLabHelp,
        SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              txt(l.styleLabHelpLead, 13, color: c.labSub, lines: 4),
              Column(
                spacing: 9,
                children: [
                  for (final (desc, cap) in shortcuts)
                    Row(
                      children: [
                        Expanded(child: txt(desc, 13, color: c.labInk)),
                        keycap(cap),
                      ],
                    ),
                ],
              ),
              line(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  for (final (i, tip) in [
                    l.styleLabAutoTip,
                    l.styleLabExploreTip,
                    l.styleLabFocusTip,
                  ].indexed)
                    RichText(
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: '${modeLabel(StyleMode.values[i])}　',
                            style: UiText.sans(
                              13,
                              color: c.labText,
                              weight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: tip,
                            style: UiText.sans(13, color: c.labSub),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: c.labLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: txt(l.styleLabTempTip, 12, color: c.labSoft, lines: 3),
              ),
            ],
          ),
        ),
        showCancel: false,
        footer: button(
          on: () => Navigator.pop(ctx),
          text: l.styleLabDone,
          primary: true,
          height: 38,
        ),
      ),
    );
  }
}

class _HoverScale extends StatefulWidget {
  const _HoverScale({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  State<_HoverScale> createState() => _HoverScaleState();
}

class _HoverScaleState extends State<_HoverScale> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedScale(
        scale: _hover ? 1.04 : 1,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

class _StyleZoomViewer extends StatefulWidget {
  const _StyleZoomViewer({
    required this.frame,
    required this.isSaved,
    required this.onSave,
    required this.onClose,
  });

  final StyleFrame frame;
  final bool Function() isSaved;
  final Future<bool> Function()? onSave;
  final VoidCallback onClose;

  @override
  State<_StyleZoomViewer> createState() => _StyleZoomViewerState();
}

class _StyleZoomViewerState extends State<_StyleZoomViewer> with _Controls {
  final _ctrl = TransformationController();
  double _scale = 1.0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_syncScale);
  }

  void _syncScale() {
    final s = _ctrl.value.getMaxScaleOnAxis();
    if ((s - _scale).abs() > 0.005 && mounted) {
      setState(() => _scale = s);
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_syncScale);
    _ctrl.dispose();
    super.dispose();
  }

  void _setScale(double next) {
    final clamped = next.clamp(0.5, 6.0);
    _ctrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.isSaved();
    return ColoredBox(
      color: const Color(0xee060a12),
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onDoubleTap: () => _setScale(_scale > 1.05 ? 1.0 : 1.6),
            child: InteractiveViewer(
              transformationController: _ctrl,
              minScale: 0.5,
              maxScale: 6.0,
              child: Center(
                child: picture(widget.frame.image, fit: BoxFit.contain),
              ),
            ),
          ),
          Positioned(
            top: 16,
            right: 18,
            child: button(
              key: const Key('style-viewer-close'),
              icon: UiGlyphs.close,
              on: widget.onClose,
              width: 38,
              height: 38,
              radius: 11,
              color: Colors.white,
              bg: const Color(0xe8101826),
              borderColor: Colors.white24,
            ),
          ),
          Positioned(
            bottom: 22,
            left: 0,
            right: 0,
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    key: const Key('style-viewer-lens'),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xec101826),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: Colors.white24),
                      boxShadow: shadow(heavy: true),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 2,
                      children: [
                        button(
                          icon: UiGlyphs.minus,
                          on: () => _setScale(_scale * 0.8),
                          height: 32,
                          width: 34,
                          radius: 8,
                          color: Colors.white,
                        ),
                        button(
                          text: '${(_scale * 100).round()}%',
                          on: () => _setScale(1.0),
                          height: 32,
                          width: 60,
                          radius: 8,
                          font: 12.5,
                          color: Colors.white,
                        ),
                        button(
                          icon: UiGlyphs.plus,
                          on: () => _setScale(_scale * 1.25),
                          height: 32,
                          width: 34,
                          radius: 8,
                          color: Colors.white,
                        ),
                        Container(
                          width: 1,
                          height: 16,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          color: Colors.white24,
                        ),
                        button(
                          text: l.styleLabFitCanvas,
                          on: () => _setScale(1.0),
                          height: 32,
                          radius: 8,
                          font: 12.5,
                          color: Colors.white,
                        ),
                        if (widget.onSave != null) ...[
                          Container(
                            width: 1,
                            height: 16,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            color: Colors.white24,
                          ),
                          button(
                            key: const Key('style-viewer-save'),
                            icon: saved ? UiGlyphs.check : UiGlyphs.download,
                            text: saved ? l.styleLabSaved : l.gen_saveImage,
                            on: _saving
                                ? null
                                : () async {
                                    setState(() => _saving = true);
                                    try {
                                      await widget.onSave!();
                                    } finally {
                                      if (mounted) {
                                        setState(() => _saving = false);
                                      }
                                    }
                                  },
                            height: 32,
                            radius: 8,
                            font: 12.5,
                            color: saved ? c.labOk : Colors.white,
                            bg: saved ? c.labOkBg : null,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordDetails extends StatefulWidget {
  const _RecordDetails({
    required this.frame,
    required this.request,
    this.onReuse,
  });
  final StyleFrame frame;
  final ImageParams request;
  final VoidCallback? onReuse;
  @override
  State<_RecordDetails> createState() => _RecordDetailsState();
}

class _RecordDetailsState extends State<_RecordDetails> with _Controls {
  bool open = false;

  Widget _kv(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2.5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        SizedBox(width: 58, child: txt(label, 12, color: c.labSoft, lines: 2)),
        Expanded(
          child: SelectableText(
            value,
            style: UiText.sans(12, color: c.labInk, height: 1.55),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.request;
    final refs =
        p.preciseReferences.length +
        p.enabledVibeReferencesV4.length +
        (p.isImg2Img ? 1 : 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        UiPressable(
          key: const Key('style-recipe-scene-toggle'),
          onTap: () => setState(() => open = !open),
          builder: (ctx, over) => Row(
            spacing: 5,
            children: [
              glyph(
                open ? UiGlyphs.chevronDown : UiGlyphs.chevronRight,
                size: 13,
              ),
              txt(l.styleLabScene, 13, color: over ? c.labTint : c.labSub),
            ],
          ),
        ),
        if (open) ...[
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _kv(l.gallery_metaModel, styleModelName(p.model)),
              _kv(l.styleLabSize, '${p.width} × ${p.height}'),
              _kv(l.gallery_metaSeed, '${widget.frame.seed}'),
              _kv(
                l.gallery_metaSampler,
                '${Samplers.samplerDisplayNames[p.sampler] ?? p.sampler} · ${p.steps} · CFG ${p.scale} / ${p.cfgRescale}',
              ),
              if (widget.frame.prompt.isNotEmpty)
                _kv(l.modelPreset_tabPrompt, widget.frame.prompt),
              if (p.negativePrompt.isNotEmpty)
                _kv(l.ag_field_negative, p.negativePrompt),
              for (final (i, ch) in p.characters.indexed)
                _kv(
                  '${l.roleCast} ${i + 1}',
                  [
                    ch.prompt,
                    ch.negativePrompt,
                  ].where((v) => v.isNotEmpty).join('\n'),
                ),
              _kv(l.gwArtRefImages, '$refs'),
            ],
          ),
          button(
            on: widget.onReuse,
            text: l.styleLabReuse,
            icon: _Icons.tune,
            filled: true,
            height: 33,
            font: 12,
          ),
        ],
      ],
    );
  }
}
