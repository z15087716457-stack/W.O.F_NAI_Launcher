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
      refresh(() {
        lib.favoritesOnly = i == 1;
        _syncFrame();
      });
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

  Widget tile(StyleFrame f, int i, {StateSetter? update}) {
    final grid = update != null;
    final isCur = f == current;
    final peeking = !grid && compare == f;
    Future<void> openRecord() async {
      await viewRecord(f);
      if (mounted) update?.call(() {});
    }

    void handleTap() {
      if (grid || isCur) {
        unawaited(openRecord());
        return;
      }
      if (!_selectFrame(f)) {
        unawaited(openRecord());
      }
    }

    final showBadge = !grid && isCur && (favorites || _freshLike);
    final badgeText = _freshLike ? l.styleLabRemembered : l.styleLabThisFrame;

    final imageBox = _HoverScale(
      enabled: !grid,
      child: GestureDetector(
        onTap: handleTap,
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
                  ? c.labTint.withValues(alpha: .88)
                  : c.labRim,
              width: peeking || (!grid && isCur) ? 2 : 1,
            ),
            boxShadow: grid ? null : shadow(),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              picture(f.image, cache: grid ? 400 : _railWidth),
              if (showBadge)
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
                    child: txt(badgeText, 10, bold: true, color: Colors.white),
                  ),
                )
              else if (!grid && isCur)
                Positioned(
                  top: 5,
                  left: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xcc11192e),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: txt('#$i', 10, bold: true, color: Colors.white),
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
    final totalFeed = favorites ? lib.liked : lib.history;
    final published = _published;
    final list = favorites
        ? totalFeed
        : published.length <= 1
        ? const <StyleFrame>[]
        : published;
    final gap = height > 630 ? 12.0 : 9.0;
    final tileW = height > 630 ? 82.0 : 74.0;
    final tileH = ((height - 126) / 4).clamp(30.0, height > 630 ? 104.0 : 82.0);
    const vPad = 6.0;
    final availableH = math.max(0.0, height - 92.0);
    final preferredMaxH = tileH * 4.45 + gap * 4 + vPad * 2;
    final contentH = list.isEmpty
        ? 0.0
        : list.length * tileH + math.max(0, list.length - 1) * gap + vPad * 2;
    final viewportH = math.min(contentH, math.min(availableH, preferredMaxH));
    final activeIndex = current == null ? -1 : list.indexOf(current!);
    return Center(
      child: SizedBox(
        width: 120,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: gap,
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
                          : totalFeed.isEmpty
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
              _StyleFilmStrip(
                resetKey: '${lib.id}:$favorites',
                itemCount: list.length,
                activeIndex: activeIndex,
                tileWidth: tileW,
                tileHeight: tileH,
                gap: gap,
                verticalPadding: vPad,
                viewportHeight: viewportH,
                itemBuilder: (i) =>
                    tile(list[i], favorites ? i + 1 : list.length - i),
              ),
            button(
              key: const Key('style-all'),
              on: () => history(),
              icon: favorites ? _Icons.heart : UiGlyphs.clock,
              heart: favorites,
              bg: Colors.transparent,
              trailingIcon: UiGlyphs.chevronRight,
              text: '${l.wlAll} ${totalFeed.length}',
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
                    itemBuilder: (ctx, i) => tile(
                      list[i],
                      favorites ? i + 1 : list.length - i,
                      update: update,
                    ),
                  ),
          ),
        ],
      ),
      width: 900,
      height: 690,
    );
  });

  Future<void> viewRecord(StyleFrame f, {List<StyleFrame>? pool}) {
    final frames = (pool != null && pool.contains(f))
        ? pool
        : favorites && f.liked
        ? lib.liked
        : lib.history.contains(f)
        ? List<StyleFrame>.of(lib.history)
        : <StyleFrame>[f];
    final initial = frames.indexOf(f);
    return showStudioDialog<void>(
      context: context,
      builder: (ctx) => _StyleDetailViewer(
        frames: frames,
        initialIndex: initial < 0 ? 0 : initial,
        currentFrame: current,
        historyOrder: favorites ? frames : lib.history,
        busy: widget.busy,
        isSaved: isSaved,
        modeLabel: modeLabel,
        buildRecord: record,
        onLike: (frame) => rate(frame, StyleVote.like),
        onSave: widget.save == null ? null : saveFrame,
        onCopy: (frame) async {
          await Clipboard.setData(
            ClipboardData(text: frame.scene.recipe(frame.signal)),
          );
          if (mounted) showStudioNotice(context, l.common_copied);
        },
        onReuse: (frame) => settings(frame),
        onClose: () => Navigator.pop(ctx),
      ),
    );
  }

  Future<void> zoom(StyleFrame f) => viewRecord(f);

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
              txt(l.styleLabHelpLead, 13, color: c.labSub, lines: 6),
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

class _StyleFilmStrip extends StatefulWidget {
  const _StyleFilmStrip({
    required this.resetKey,
    required this.itemCount,
    required this.activeIndex,
    required this.tileWidth,
    required this.tileHeight,
    required this.gap,
    required this.verticalPadding,
    required this.viewportHeight,
    required this.itemBuilder,
  });

  final String resetKey;
  final int itemCount;
  final int activeIndex;
  final double tileWidth;
  final double tileHeight;
  final double gap;
  final double verticalPadding;
  final double viewportHeight;
  final Widget Function(int index) itemBuilder;

  @override
  State<_StyleFilmStrip> createState() => _StyleFilmStripState();
}

class _StyleFilmStripState extends State<_StyleFilmStrip> {
  static const _fadeDistance = 36.0;
  final _ctrl = ScrollController();
  double _topFade = 0;
  double _bottomFade = 0;

  double get _contentHeight =>
      widget.itemCount * widget.tileHeight +
      math.max(0, widget.itemCount - 1) * widget.gap +
      widget.verticalPadding * 2;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_syncFade);
    _bottomFade = _contentHeight > widget.viewportHeight + 0.5 ? 1 : 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  @override
  void didUpdateWidget(covariant _StyleFilmStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetKey != widget.resetKey) {
      if (_ctrl.hasClients && _ctrl.offset != 0) _ctrl.jumpTo(0);
      _topFade = 0;
      _bottomFade = _contentHeight > widget.viewportHeight + 0.5 ? 1 : 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
      return;
    }
    if (oldWidget.itemCount != widget.itemCount ||
        oldWidget.viewportHeight != widget.viewportHeight ||
        oldWidget.tileHeight != widget.tileHeight) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
    }
    if (widget.activeIndex >= 0 &&
        widget.activeIndex != oldWidget.activeIndex) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollActiveIntoView(widget.activeIndex),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_syncFade);
    _ctrl.dispose();
    super.dispose();
  }

  void _syncFade() {
    if (!mounted) return;
    double top = 0;
    double bottom = 0;
    if (_ctrl.hasClients && _ctrl.position.hasContentDimensions) {
      final pos = _ctrl.position;
      top = (pos.pixels / _fadeDistance).clamp(0.0, 1.0);
      bottom = ((pos.maxScrollExtent - pos.pixels) / _fadeDistance).clamp(
        0.0,
        1.0,
      );
    } else {
      bottom = _contentHeight > widget.viewportHeight + 0.5 ? 1.0 : 0.0;
    }
    if ((top - _topFade).abs() > 0.015 ||
        (bottom - _bottomFade).abs() > 0.015) {
      setState(() {
        _topFade = top;
        _bottomFade = bottom;
      });
    }
  }

  void _scrollActiveIntoView(int index) {
    if (!mounted || !_ctrl.hasClients || !_ctrl.position.hasContentDimensions) {
      return;
    }
    final pos = _ctrl.position;
    if (pos.maxScrollExtent <= 0.5) return;
    final stride = widget.tileHeight + widget.gap;
    final itemTop = widget.verticalPadding + index * stride;
    final itemBottom = itemTop + widget.tileHeight;
    final margin = math.min(44.0, widget.viewportHeight * 0.24);
    final viewTop = pos.pixels + (pos.pixels > 0.5 ? margin : 0);
    final viewBottom =
        pos.pixels +
        pos.viewportDimension -
        (pos.maxScrollExtent - pos.pixels > 0.5 ? margin : 0);
    if (itemTop >= viewTop && itemBottom <= viewBottom) return;
    final target = (itemTop - (pos.viewportDimension - widget.tileHeight) / 2)
        .clamp(0.0, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() < 1) return;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _ctrl.jumpTo(target);
    } else {
      unawaited(
        _ctrl.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.viewportHeight;
    if (h <= 0) return const SizedBox.shrink();
    final list = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _syncFade();
        return false;
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView.separated(
          key: const Key('style-rail-list'),
          controller: _ctrl,
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.symmetric(vertical: widget.verticalPadding),
          itemCount: widget.itemCount,
          separatorBuilder: (_, _) => SizedBox(height: widget.gap),
          itemBuilder: (_, i) => Center(
            child: SizedBox(
              width: widget.tileWidth,
              height: widget.tileHeight,
              child: widget.itemBuilder(i),
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      width: 120,
      height: h,
      child: _VerticalEdgeFade(
        key: const Key('style-rail-fade'),
        topFade: _topFade,
        bottomFade: _bottomFade,
        fadeExtent: 44.0,
        child: list,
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

class _StyleDetailViewer extends StatefulWidget {
  const _StyleDetailViewer({
    required this.frames,
    required this.initialIndex,
    required this.currentFrame,
    required this.historyOrder,
    required this.busy,
    required this.isSaved,
    required this.modeLabel,
    required this.buildRecord,
    required this.onLike,
    required this.onSave,
    required this.onCopy,
    required this.onReuse,
    required this.onClose,
  });

  final List<StyleFrame> frames;
  final int initialIndex;
  final StyleFrame? currentFrame;
  final List<StyleFrame> historyOrder;
  final bool busy;
  final bool Function(StyleFrame frame) isSaved;
  final String Function(StyleMode mode) modeLabel;
  final Widget Function(StyleFrame frame) buildRecord;
  final ValueChanged<StyleFrame> onLike;
  final Future<bool> Function(StyleFrame frame)? onSave;
  final Future<void> Function(StyleFrame frame) onCopy;
  final ValueChanged<StyleFrame> onReuse;
  final VoidCallback onClose;

  @override
  State<_StyleDetailViewer> createState() => _StyleDetailViewerState();
}

class _StyleDetailViewerState extends State<_StyleDetailViewer> with _Controls {
  final _ctrl = TransformationController();
  final _focus = FocusNode();
  late int _index = widget.initialIndex.clamp(
    0,
    math.max(0, widget.frames.length - 1),
  );
  Size _stageSize = Size.zero;
  double _scale = 1.0;
  bool _showInfo = true;
  bool _saving = false;

  StyleFrame get _frame => widget.frames[_index];
  bool get _canPrev => _index > 0;
  bool get _canNext => _index < widget.frames.length - 1;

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
    _focus.dispose();
    super.dispose();
  }

  void _setScale(double next) {
    final clamped = next.clamp(0.5, 6.0);
    if ((clamped - 1.0).abs() < 0.01) {
      _ctrl.value = Matrix4.identity();
      return;
    }
    if (_stageSize.width <= 0 || _stageSize.height <= 0) {
      _ctrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
      return;
    }
    final cx = _stageSize.width / 2;
    final cy = _stageSize.height / 2;
    final current = _ctrl.value.getMaxScaleOnAxis();
    final ratio = clamped / (current <= 0 ? 1.0 : current);
    final centered = Matrix4.translationValues(cx, cy, 0)
      ..multiply(Matrix4.diagonal3Values(ratio, ratio, 1.0))
      ..multiply(Matrix4.translationValues(-cx, -cy, 0));
    _ctrl.value = centered..multiply(_ctrl.value);
  }

  void _step(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.frames.length || next == _index) return;
    _ctrl.value = Matrix4.identity();
    setState(() {
      _index = next;
      _scale = 1.0;
    });
  }

  Future<void> _handleSave() async {
    final handler = widget.onSave;
    if (handler == null || _saving) return;
    setState(() => _saving = true);
    try {
      await handler(_frame);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft && _canPrev) {
      _step(-1);
    } else if (key == LogicalKeyboardKey.arrowRight && _canNext) {
      _step(1);
    } else if (key == LogicalKeyboardKey.keyL && !widget.busy) {
      widget.onLike(_frame);
      setState(() {});
    } else if (key == LogicalKeyboardKey.keyS && widget.onSave != null) {
      unawaited(_handleSave());
    } else if (key == LogicalKeyboardKey.keyR) {
      setState(() => _showInfo = !_showInfo);
    } else if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.numpadAdd) {
      _setScale(_scale * 1.25);
    } else if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _setScale(_scale * 0.8);
    } else if (key == LogicalKeyboardKey.digit0 ||
        key == LogicalKeyboardKey.numpad0) {
      _setScale(1.0);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _navButton({
    required Key key,
    required String icon,
    required VoidCallback onTap,
  }) => UiPressable(
    key: key,
    onTap: onTap,
    builder: (_, over) => AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: 38,
      height: 52,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color(over ? 0xe8141e30 : 0xaa0e1624),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: over ? Colors.white38 : Colors.white24),
        boxShadow: shadow(),
      ),
      child: glyph(
        icon,
        size: 18,
        color: over ? Colors.white : Colors.white70,
        strokeWidth: 2,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final f = _frame;
    final screen = MediaQuery.sizeOf(context);
    final availW = math.max(280.0, screen.width - 48);
    final availH = math.max(280.0, screen.height - 48);
    final dialogW = math.min(
      availW,
      (screen.width * 0.88).clamp(960.0, 2200.0),
    );
    final dialogH = math.min(
      availH,
      (screen.height * 0.88).clamp(700.0, 1300.0),
    );
    final historyIdx = widget.historyOrder.indexOf(f) + 1;
    final frameNumber = historyIdx > 0 ? historyIdx : _index + 1;
    final saved = widget.isSaved(f);
    final title = f == widget.currentFrame
        ? l.styleLabRecipe
        : l.styleLabFrameNum(frameNumber);
    final countPrefix = widget.frames.length > 1
        ? '${_index + 1} / ${widget.frames.length} · '
        : '';
    final subtitle =
        '$countPrefix${widget.modeLabel(f.signal.mode)} · ${f.scene.summary}';

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: SizedBox(
        key: const Key('style-detail-viewer'),
        width: dialogW,
        height: dialogH,
        child: glass(
          LayoutBuilder(
            builder: (ctx, box) {
              final wide = box.maxWidth >= 720;
              final infoVisible = !wide || _showInfo;

              final stagePane = Container(
                color: c.labCompose,
                child: LayoutBuilder(
                  builder: (_, stageBox) {
                    _stageSize = stageBox.biggest;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          onDoubleTap: () =>
                              _setScale(_scale > 1.05 ? 1.0 : 1.75),
                          child: InteractiveViewer(
                            transformationController: _ctrl,
                            minScale: 0.5,
                            maxScale: 6.0,
                            boundaryMargin: const EdgeInsets.all(240),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                18,
                                18,
                                18,
                                62,
                              ),
                              child: Center(
                                child: picture(f.image, fit: BoxFit.contain),
                              ),
                            ),
                          ),
                        ),
                        if (_canPrev)
                          Positioned(
                            left: 14,
                            top: 0,
                            bottom: 44,
                            child: Center(
                              child: _navButton(
                                key: const Key('style-viewer-prev'),
                                icon: UiGlyphs.chevronLeft,
                                onTap: () => _step(-1),
                              ),
                            ),
                          ),
                        if (_canNext)
                          Positioned(
                            right: 14,
                            top: 0,
                            bottom: 44,
                            child: Center(
                              child: _navButton(
                                key: const Key('style-viewer-next'),
                                icon: UiGlyphs.chevronRight,
                                onTap: () => _step(1),
                              ),
                            ),
                          ),
                        Positioned(
                          bottom: 14,
                          left: 12,
                          right: 12,
                          child: Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(13),
                              child: BackdropFilter(
                                filter: ui.ImageFilter.blur(
                                  sigmaX: 18,
                                  sigmaY: 18,
                                ),
                                child: Container(
                                  key: const Key('style-viewer-lens'),
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xe8101826),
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
                                        height: 30,
                                        width: 32,
                                        radius: 8,
                                        color: Colors.white,
                                      ),
                                      button(
                                        text: '${(_scale * 100).round()}%',
                                        on: () => _setScale(1.0),
                                        height: 30,
                                        width: 56,
                                        radius: 8,
                                        font: 12,
                                        color: Colors.white,
                                      ),
                                      button(
                                        key: const Key('style-viewer-zoom-in'),
                                        icon: UiGlyphs.plus,
                                        on: () => _setScale(_scale * 1.25),
                                        height: 30,
                                        width: 32,
                                        radius: 8,
                                        color: Colors.white,
                                      ),
                                      Container(
                                        width: 1,
                                        height: 15,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        color: Colors.white24,
                                      ),
                                      button(
                                        text: l.styleLabFitCanvas,
                                        on: () => _setScale(1.0),
                                        height: 30,
                                        radius: 8,
                                        font: 12,
                                        color: Colors.white,
                                      ),
                                      if (!infoVisible &&
                                          widget.onSave != null) ...[
                                        Container(
                                          width: 1,
                                          height: 15,
                                          margin: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          color: Colors.white24,
                                        ),
                                        button(
                                          key: const Key('style-viewer-save'),
                                          icon: saved
                                              ? UiGlyphs.check
                                              : UiGlyphs.download,
                                          text: saved
                                              ? l.styleLabSaved
                                              : l.gen_saveImage,
                                          on: _saving
                                              ? null
                                              : () => unawaited(_handleSave()),
                                          height: 30,
                                          radius: 8,
                                          font: 12,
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
                    );
                  },
                ),
              );

              final likeBtn = button(
                key: const Key('style-viewer-like'),
                on: widget.busy
                    ? null
                    : () {
                        widget.onLike(f);
                        setState(() {});
                      },
                icon: _Icons.heart,
                heart: f.liked,
                text: f.liked ? l.styleLabLiked : l.styleLabLike,
                filled: true,
                width: double.infinity,
              );
              final saveBtn = widget.onSave == null
                  ? null
                  : button(
                      key: const Key('style-viewer-save'),
                      on: _saving ? null : () => unawaited(_handleSave()),
                      icon: saved ? UiGlyphs.check : UiGlyphs.download,
                      text: saved ? l.styleLabSaved : l.gen_saveImage,
                      color: saved ? c.labOk : null,
                      bg: saved ? c.labOkBg : null,
                      filled: true,
                      width: double.infinity,
                    );
              final copyBtn = button(
                on: () => unawaited(widget.onCopy(f)),
                text: l.styleLabCopy,
                icon: UiGlyphs.copy,
                filled: true,
                width: double.infinity,
              );
              final reuseBtn = button(
                on: widget.busy ? null : () => widget.onReuse(f),
                icon: _Icons.tune,
                text: l.styleLabReuse,
                primary: true,
                width: double.infinity,
              );

              final infoPane = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                      child: widget.buildRecord(f),
                    ),
                  ),
                  line(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(child: likeBtn),
                            if (saveBtn != null) Expanded(child: saveBtn),
                          ],
                        ),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(child: copyBtn),
                            Expanded(child: reuseBtn),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );

              final infoWidth = (box.maxWidth * 0.30).clamp(310.0, 360.0);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                    child: Row(
                      spacing: 10,
                      children: [
                        txt(title, 17, bold: true),
                        Expanded(child: txt(subtitle, 12, color: c.labSoft)),
                        if (wide)
                          button(
                            key: const Key('style-viewer-inspector-toggle'),
                            on: () => setState(() => _showInfo = !_showInfo),
                            icon: _Icons.sidebar,
                            selected: _showInfo,
                            tip: '${l.styleLabRecipe}  R',
                          ),
                        button(
                          key: const Key('style-viewer-close'),
                          on: widget.onClose,
                          icon: UiGlyphs.close,
                          tip: '${l.wlClose}  Esc',
                        ),
                      ],
                    ),
                  ),
                  line(),
                  Expanded(
                    child: wide
                        ? Row(
                            children: [
                              Expanded(child: stagePane),
                              if (_showInfo) ...[
                                Container(width: 1, color: c.labLine),
                                SizedBox(width: infoWidth, child: infoPane),
                              ],
                            ],
                          )
                        : Column(
                            children: [
                              Expanded(flex: 6, child: stagePane),
                              line(),
                              Expanded(flex: 4, child: infoPane),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ),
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
