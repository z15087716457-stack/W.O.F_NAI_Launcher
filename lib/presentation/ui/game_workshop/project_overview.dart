part of 'game_workshop_view.dart';

extension _ProjectHome on _GameWorkshopViewState {
  List<Widget> _overview(GameProject p) {
    final l = context.l10n, c = context.ui;
    final first = blind || p.scenes.isEmpty ? null : p.scene(p.entry);
    final assets = {...p.artworkIds, ...p.soundIds};
    final editors = p.program?.editors.where((e) => !e.hidden);
    final widgets = <Widget>[_frontispiece(p)];
    if (!blind && p.nodeEngine == null) {
      widgets.add(
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: NodeWorkshopPalette.shellGoldBg(c),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: NodeWorkshopPalette.shellGoldBorder(c),
            ),
          ),
          child: Row(
            spacing: 12,
            children: [
              UiGlyph(UiGlyphs.branch, size: 16, color: c.goldInk),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      '升级到 W.O.F 节点画布引擎 (wof-game/2)',
                      style: UiText.sans(
                        13,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '无损保留原有场景与数值，启用可视化节点图、5 层舞台、6 类结构化资产与分支世界线。',
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ],
                ),
              ),
              UiBtn(
                key: const Key('legacy-upgrade-node-engine'),
                tone: UiBtnTone.solid,
                size: UiBtnSize.small,
                onTap: () => _upgradeLegacyToNodeEngine(p),
                children: const [Text('一键升级')],
              ),
            ],
          ),
        ),
      );
    }
    if (blind) return widgets;
    final endings = p.scenes.where(p.isEnding).length;
    final world = p.world;
    final cast = world == null ? 0 : world.resolved.where(world.isActor).length;
    final totals = [
      if (cast > 0) (UiGlyphs.user, l.gwMarkActor, cast),
      if (p.scenes.isNotEmpty) (UiGlyphs.branch, l.gwScene, p.scenes.length),
      if (p.scenes.length > 1 && endings > 0) (UiGlyphs.star, l.gwEnd, endings),
      if (p.panels.isNotEmpty) (UiGlyphs.panel, l.gwPanel, p.panels.length),
      if (editors != null && editors.isNotEmpty)
        (UiGlyphs.layers, l.gwSections, editors.length),
      if (assets.isNotEmpty) (UiGlyphs.image, l.gwMediaAssets, assets.length),
    ];
    if (totals.isNotEmpty) {
      widgets.add(
        Container(
          padding: const EdgeInsets.symmetric(vertical: 21),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Wrap(
            spacing: 32,
            runSpacing: 12,
            alignment: WrapAlignment.spaceEvenly,
            children: [
              for (final entry in totals)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    UiGlyph(entry.$1, size: 14, color: c.muted),
                    Text(entry.$2, style: UiText.sans(13, color: c.muted)),
                    Text(
                      '${entry.$3}',
                      style: UiText.sans(
                        15,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    Widget section(String title, {VoidCallback? open, String? hint}) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: UiText.sans(15, weight: FontWeight.w600, color: c.ink),
            ),
          ),
          if (open != null)
            UiIconBox(
              glyph: UiGlyphs.expand,
              tooltip: hint ?? title,
              onTap: open,
            ),
        ],
      ),
    );
    if (first != null) {
      widgets.addAll([
        section(l.gwStartStory),
        _sceneRow(first),
        if (p.scenes.length > 1) ...[
          section(
            l.gwStoryFlow,
            open: () => _show(null, graph: true),
            hint: l.gwGraph,
          ),
          _SceneGraph(
            compact: true,
            project: p,
            active: first,
            open: (s) => _show(s),
            artwork: widget.artwork,
          ),
        ],
      ]);
    }
    if (p.panels.isNotEmpty) {
      widgets.add(section(l.gwViews));
      for (final panel in p.panels.where((item) => !item.hidden)) {
        widgets.add(_sceneRow(panel));
      }
    }
    if (p.program != null) {
      widgets.add(section(l.gwControls));
      widgets.addAll(_programControls(p));
    }
    if (widget.art != null && p.artworkIds.isNotEmpty) {
      widgets.addAll([
        section(
          l.gwMediaAssets,
          open: () => _show(null, art: true),
          hint: l.gwArt,
        ),
        SizedBox(
          height: 88,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: p.artworkIds.toSet().length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final id = p.artworkIds.toSet().elementAt(i);
              return ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: UiPressable(
                  onTap: () => openArtImage(
                    context,
                    l.gwMediaAssets,
                    widget.artwork(id),
                  ),
                  builder: (_, hover) => Image(
                    image: widget.artwork(id),
                    height: 88,
                    width: 134,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        UiGlyph(UiGlyphs.image, color: c.error),
                  ),
                ),
              );
            },
          ),
        ),
      ]);
    }
    return widgets;
  }

  Widget _addFirst(GameProject p) => UiAnchoredMenu(
    trigger: (open) => UiBtn(
      key: const Key('intro-add'),
      tone: UiBtnTone.solid,
      size: UiBtnSize.large,
      onTap: open,
      children: [const UiGlyph(UiGlyphs.plus), Text(context.l10n.gwBlankPage)],
    ),
    items: _newPageItems(p),
  );

  Widget _blankIntro(GameProject p) {
    final l = context.l10n, c = context.ui;
    return Align(
      alignment: const Alignment(0, -.2),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 786),
          child: LayoutBuilder(
            builder: (_, box) {
              final compact = box.maxWidth < 520;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: compact ? 3 : 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'W.O.F    /    GAME STUDIO',
                              style: UiText.mono(
                                11,
                                color: WritingArchivistPalette.text(c),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    p.title.isEmpty ? l.gwTitle : p.title,
                                    style: literaryType(
                                      compact ? 27 : 34,
                                      c.ink,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                UiIconBox(
                                  glyph: UiGlyphs.pencil,
                                  tooltip: l.gwEditIntro,
                                  onTap: () => _show(null, settings: true),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Expanded(flex: compact ? 2 : 6, child: _ridge(c)),
                    ],
                  ),
                  Container(
                    height: 1,
                    color: c.line,
                    margin: const EdgeInsets.only(top: 21, bottom: 25),
                  ),
                  Text(
                    l.gwFirstIdea,
                    style: UiText.sans(
                      17,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    p.description.trim().isEmpty
                        ? l.gwEmptyHint
                        : p.description.trim(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(14, height: 1.7, color: c.muted),
                  ),
                  const SizedBox(height: 17),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _addFirst(p),
                      UiBtn(
                        tone: UiBtnTone.ghost,
                        size: UiBtnSize.large,
                        onTap: () {
                          collapsed = false;
                          drawerOpen = true;
                          _startNew(fileRoot!, folder: false);
                        },
                        children: [
                          const UiGlyph(UiGlyphs.file),
                          Text(l.gwAddDoc),
                        ],
                      ),
                      if (!designerOpen)
                        UiBtn(
                          tone: UiBtnTone.ghost,
                          size: UiBtnSize.large,
                          onTap: () => _refresh(() => designerOpen = true),
                          children: [
                            const UiGlyph(UiGlyphs.user),
                            Text(l.gwCoDesign),
                          ],
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _ridge(UiColors c) => Image.asset(
    'assets/images/writing_ridge_2.png',
    fit: BoxFit.contain,
    alignment: Alignment.centerRight,
    color: WritingArchivistPalette.landscape(c),
  );

  Widget _frontispiece(GameProject p) {
    final l = context.l10n, c = context.ui;
    final id = _artFor(p);
    final cover = id == null ? null : widget.artwork(id);
    final synopsis = blind ? l.gwHiddenStart : p.description.trim();
    final playable = p.playable;
    final fallback = _ridge(c);
    return LayoutBuilder(
      builder: (ctx, b) {
        final compact = b.maxWidth < 580;
        final pad = compact ? 22.0 : 34.0;
        final shade = cover == null
            ? c.page
            : c.dark
            ? Colors.black
            : Colors.white;
        return ClipRRect(
          borderRadius: BorderRadius.circular(15),
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: c.panel,
                  child: cover == null
                      ? Align(
                          alignment: Alignment.centerRight,
                          child: FractionallySizedBox(
                            widthFactor: .72,
                            child: fallback,
                          ),
                        )
                      : Image(
                          image: cover,
                          fit: BoxFit.cover,
                          alignment: Alignment.centerRight,
                          errorBuilder: (_, _, _) => fallback,
                        ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        shade.withValues(alpha: .92),
                        shade.withValues(alpha: .70),
                        shade.withValues(alpha: compact ? .61 : .04),
                      ],
                      stops: const [0, .60, 1],
                    ),
                  ),
                ),
              ),
              Container(
                constraints: BoxConstraints(minHeight: compact ? 244 : 312),
                padding: EdgeInsets.all(pad),
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: compact
                        ? b.maxWidth
                        : math.min(520, b.maxWidth * .54),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 12,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 1,
                            child: ColoredBox(
                              color: c.ink.withValues(alpha: .76),
                            ),
                          ),
                          Text(
                            'W.O.F    /    GAME STUDIO',
                            style: UiText.mono(
                              11,
                              color: c.ink.withValues(alpha: .83),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 15),
                      if (p.jacket['logo'] case final logo? when !blind)
                        Image(
                          image: widget.artwork(logo),
                          height: 80,
                          fit: BoxFit.contain,
                          semanticLabel: p.title,
                          errorBuilder: (_, _, _) => Text(
                            p.title,
                            style: literaryType(compact ? 30 : 44, c.ink),
                          ),
                        )
                      else
                        Text(
                          p.title.isEmpty ? l.gwTitle : p.title,
                          style: literaryType(compact ? 32 : 46, c.ink),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (synopsis.isNotEmpty || _firstPage(p)) ...[
                        const SizedBox(height: 14),
                        Text(
                          synopsis.isNotEmpty ? synopsis : l.gwEmptyHint,
                          style: UiText.sans(
                            14,
                            color: c.ink.withValues(alpha: .92),
                            height: 1.8,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      if (!blind) ...[
                        const SizedBox(height: 24),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (playable)
                              UiBtn(
                                key: const Key('intro-play'),
                                tone: UiBtnTone.solid,
                                size: UiBtnSize.large,
                                onTap: () => _launch(false, restart: true),
                                children: [
                                  const UiGlyph(UiGlyphs.play),
                                  Text(l.gwPlayPreview),
                                ],
                              )
                            else if (_firstPage(p))
                              _addFirst(p)
                            else
                              UiBtn(
                                tone: UiBtnTone.solid,
                                size: UiBtnSize.large,
                                onTap: () => _check(p),
                                children: [
                                  const UiGlyph(UiGlyphs.check),
                                  Text(l.gwCheck),
                                ],
                              ),
                            UiBtn(
                              tone: UiBtnTone.normal,
                              size: UiBtnSize.large,
                              onTap: () => _show(null, settings: true),
                              children: [
                                const UiGlyph(UiGlyphs.pencil),
                                Text(l.gwEditIntro),
                              ],
                            ),
                          ],
                        ),
                      ],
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

  Widget _sceneRow(GameScene page) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: UiPressable(
        onTap: () => _show(page),
        builder: (_, over) => Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: over ? c.hover : c.panel,
            border: Border.all(color: c.line),
          ),
          padding: const EdgeInsets.fromLTRB(11, 11, 17, 11),
          child: Row(
            spacing: 14,
            children: [
              if (page.art case final id?)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image(
                    image: widget.artwork(id),
                    fit: BoxFit.cover,
                    width: 96,
                    height: 64,
                    errorBuilder: (_, _, _) =>
                        UiGlyph(UiGlyphs.image, color: c.error),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 7,
                  children: [
                    Text(
                      page.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        14,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (page.body.isNotEmpty)
                      Text(
                        page.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(13, color: c.muted, height: 1.6),
                      ),
                  ],
                ),
              ),
              UiGlyph(UiGlyphs.pencil, size: 14, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _settingsPage(GameProject p) {
    final l = context.l10n, c = context.ui;
    return [
      Row(
        children: [
          Expanded(child: Text(l.gwDeskTools, style: literaryType(24, c.ink))),
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => _show(null),
            children: [const UiGlyph(UiGlyphs.arrowLeft), Text(l.wlBack)],
          ),
        ],
      ),
      const SizedBox(height: 22),
      ..._designActions(p),
      if (!blind) ...[
        _label(l.gwTitle),
        UiTextInput(
          key: const Key('game-title'),
          value: p.title,
          onChanged: (v) => _edit(() => p.title = v),
        ),
        const SizedBox(height: 18),
        _label(l.gwShareCredit),
        UiTextInput(
          key: const Key('game-credit'),
          value: p.credit,
          onChanged: (v) => _edit(() => p.credit = v),
        ),
        const SizedBox(height: 18),
        _label(l.gwSummary),
        _paragraph(
          value: p.description,
          hint: l.gwSummary,
          write: (text) => _edit(() => p.description = text),
        ),
        const SizedBox(height: 18),
        _label(l.gwCover),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            for (final (slot, label) in [
              ('cover', l.wlCovers),
              ('banner', l.wlBanner),
              ('logo', l.wlLogo),
            ])
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiPressable(
                    onTap: () async {
                      final next = await widget.attach();
                      if (mounted && project == p && next != null) {
                        _edit(() => p.jacket[slot] = next);
                      }
                    },
                    builder: (_, hover) => Container(
                      width: slot == 'cover' ? 84 : 174,
                      height: 110,
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border.all(color: hover ? c.muted : c.line),
                        color: hover ? c.hover : c.panel,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: p.jacket[slot] == null
                          ? UiGlyph(UiGlyphs.plus, color: c.muted)
                          : Image(
                              image: widget.artwork(p.jacket[slot]!),
                              fit: slot == 'logo'
                                  ? BoxFit.contain
                                  : BoxFit.cover,
                              width: double.infinity,
                              height: 110,
                              errorBuilder: (_, _, _) =>
                                  UiGlyph(UiGlyphs.alert, color: c.error),
                            ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: UiText.sans(12, color: c.muted)),
                      if (p.jacket[slot] != null)
                        UiIconBox(
                          glyph: UiGlyphs.close,
                          tooltip: l.ag_editRemoveImage,
                          onTap: () => _edit(() => p.jacket.remove(slot)),
                        ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ],
    ];
  }
}
