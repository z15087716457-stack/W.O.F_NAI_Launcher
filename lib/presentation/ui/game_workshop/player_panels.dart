part of 'scene_player.dart';

extension _PlayerPanels on _ScenePlayerState {
  void _focusPanel(GameScene page) {
    _update(() => expandedPanel = page.id);
  }

  PanelMark _panelMark(GameScene page) {
    return marks.putIfAbsent(page.id, () {
      final i = widget.readLayout?.call('icon.${page.id}');
      return i == null || i < 0 ? page.mark : PanelMark.values[i];
    });
  }

  Widget _markButton(GameScene page) {
    final l = context.l10n;
    final current = _panelMark(page);
    void choose(PanelMark? mark) {
      widget.saveLayout?.call('icon.${page.id}', mark?.index ?? -1);
      _update(() => marks[page.id] = mark ?? page.mark);
    }

    return UiAnchoredMenu(
      items: [
        for (final mark in PanelMark.values)
          UiMenuItem(
            glyph: mark.glyph,
            label: mark.title(context),
            checked: current == mark,
            onTap: () => choose(mark),
          ),
        UiMenuItem(
          divider: true,
          label: l.gwPanelOriginal,
          onTap: () => choose(null),
        ),
      ],
      trigger: (open) =>
          UiIconBox(glyph: current.glyph, tooltip: l.gwPanelIcon, onTap: open),
    );
  }

  Widget _withPanels(Widget Function(bool inline) main) {
    final focused = activePanels
        .where((p) => p.id == expandedPanel)
        .firstOrNull;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(offstage: focused != null, child: _placedPanels(main)),
        if (focused != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: _panels(PanelLayout.dock, only: focused),
              ),
            ),
          ),
      ],
    );
  }

  Widget _placedPanels(Widget Function(bool inline) main) {
    if (activePanels.isEmpty || layout == PanelLayout.hidden) {
      return main(false);
    }
    return LayoutBuilder(
      builder: (ctx, box) {
        if (layout == PanelLayout.inline ||
            (box.maxWidth < 725 && layout == PanelLayout.dock)) {
          return main(true);
        }
        if (layout == PanelLayout.dock) {
          final dock = Row(
            crossAxisAlignment: immersive
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.center,
            children: [
              Expanded(child: main(false)),
              Padding(
                padding: EdgeInsets.only(
                  right: 24,
                  bottom: immersive ? math.min(65, box.maxHeight * .075) : 20,
                ),
                child: SizedBox(width: 322, child: _panels(layout)),
              ),
            ],
          );
          return immersive
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: dock,
                  ),
                )
              : dock;
        }
        final width = math.min(panelSize.width, box.maxWidth - 16),
            height = math.min(panelSize.height, box.maxHeight - 16);
        final initial = position ?? Offset(box.maxWidth - width - 14, 14);
        final origin = Offset(
          initial.dx.clamp(0, box.maxWidth - width),
          initial.dy.clamp(0, box.maxHeight - height),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            main(false),
            Positioned(
              left: origin.dx,
              top: origin.dy,
              width: width,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _panels(
                    layout,
                    drag: (delta) => _update(() => position = origin + delta),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.resizeDownRight,
                      child: GestureDetector(
                        key: const Key('panel-grip'),
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (event) => _update(() {
                          position = origin;
                          panelSize = Size(
                            (width + event.delta.dx).clamp(
                              math.min(280.0, box.maxWidth - origin.dx),
                              box.maxWidth - origin.dx,
                            ),
                            (height + event.delta.dy).clamp(
                              math.min(200.0, box.maxHeight - origin.dy),
                              box.maxHeight - origin.dy,
                            ),
                          );
                        }),
                        onPanEnd: (_) => _remember(),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: UiGlyph(
                            UiGlyphs.drag,
                            color: ctx.ui.faint,
                            size: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _dial(
    GameScene page,
    GameStat stat,
    num current, {
    required bool focused,
  }) {
    final c = context.ui, l = context.l10n;
    final count = stat.divisions;
    final initial = stat.indexOf(current);
    var index = initial;
    void move(int i) {
      if (i != initial) _adjust((panel: page.id, value: stat.at(i)));
    }

    return StatefulBuilder(
      builder: (_, refresh) {
        final amount = index == initial ? current : stat.at(index);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            if (focused)
              LayoutBuilder(
                builder: (ctx, space) {
                  final digits = math.max(
                    stat.show(stat.floor!).length,
                    stat.show(stat.ceiling!).length,
                  );
                  final width = space.maxWidth;
                  final n = math.min(
                    count,
                    math.max(1, (width / (digits * 7 + 6)).floor()),
                  );
                  final cell = width / n;
                  return SizedBox(
                    height: 45,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var i = 0; i <= n; i++)
                          Builder(
                            builder: (ctx) {
                              final value = (count * i / n).round();
                              final x = width * value / count;
                              final mark = stat.show(stat.at(value));
                              final hit = math.min(
                                cell,
                                math.max(digits * 7 + 5.0, 26.0),
                              );
                              return Positioned(
                                left: x - hit / 2,
                                top: 3,
                                width: hit,
                                child: UiPressable(
                                  key: ValueKey('tick-${page.id}-$value'),
                                  onTap: () => move(value),
                                  builder: (ctx, over) {
                                    final color = value == index || over
                                        ? c.goldInk
                                        : c.muted;
                                    return Column(
                                      spacing: 5,
                                      children: [
                                        Container(
                                          width: 1,
                                          height: 10,
                                          color: value == index || over
                                              ? color
                                              : c.strong,
                                        ),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            mark,
                                            style: UiText.mono(
                                              11.5,
                                              color: color,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  );
                },
              ),
            Row(
              spacing: 6,
              children: [
                UiIconBox(
                  key: ValueKey('lower-${page.id}'),
                  tone: UiIconBoxTone.bordered,
                  glyph: UiGlyphs.minus,
                  tooltip: l.gwStepDown,
                  onTap: index > 0 ? () => move(index - 1) : null,
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        stat.name,
                        style: UiText.sans(12, color: c.muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          stat.show(amount),
                          style: UiText.mono(
                            focused ? 30 : 23,
                            color: c.goldInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                UiIconBox(
                  key: ValueKey('raise-${page.id}'),
                  tone: UiIconBoxTone.bordered,
                  glyph: UiGlyphs.plus,
                  tooltip: l.gwStepUp,
                  onTap: index < count ? () => move(index + 1) : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              label: stat.name,
              value: stat.show(amount),
              slider: true,
              increasedValue: index < count
                  ? stat.show(stat.at(index + 1))
                  : null,
              decreasedValue: index > 0 ? stat.show(stat.at(index - 1)) : null,
              onIncrease: index < count ? () => move(index + 1) : null,
              onDecrease: index > 0 ? () => move(index - 1) : null,
              child: UiSlider(
                key: ValueKey('dial-${page.id}'),
                value: index / count,
                divisions: count,
                activeColor: c.goldInk,
                onChanged: (v) => refresh(() => index = (v * count).round()),
                onChangeEnd: (_) => move(index),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _panels(
    PanelLayout mode, {
    ValueChanged<Offset>? drag,
    GameScene? only,
  }) {
    final c = context.ui, l = context.l10n;
    final inline = mode == PanelLayout.inline;
    final single = only ?? activePanels.singleOrNull;
    final options = run.options(cursor);
    final frame = run.visit(cursor).frame;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final page in only == null ? activePanels : [only])
          Padding(
            padding: EdgeInsets.fromLTRB(16, single == null ? 12 : 0, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (single == null)
                  Row(
                    spacing: 9,
                    children: [
                      _markButton(page),
                      Expanded(
                        child: Text(page.name, style: literaryType(19, c.ink)),
                      ),
                      UiIconBox(
                        glyph: UiGlyphs.expand,
                        tooltip: l.gwFocusPanel,
                        onTap: () => _focusPanel(page),
                      ),
                    ],
                  ),
                if (page.illustrated)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        height: only != null
                            ? 218
                            : drag != null
                            ? 112
                            : 146,
                        child: StagePicture(
                          image: widget.artwork,
                          backdrop: page.art,
                          portrait: page.portrait,
                          expression: page.expression,
                          cover: false,
                        ),
                      ),
                    ),
                  ),
                if (page.control case final key?)
                  _dial(
                    page,
                    run.project.stat(key),
                    frame.values[key]!,
                    focused: only != null,
                  ),
                if (page.body.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      page.body,
                      style: UiText.sans(13, color: c.muted, height: 1.7),
                    ),
                  ),
                if (page.fields.isNotEmpty) _status(frame, panel: page),
                const SizedBox(height: 16),
                for (final choice in page.choices)
                  _option(cursor, options.indexOf(choice), choice),
              ],
            ),
          ),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        color: drag == null ? c.card : c.card.withValues(alpha: opacity),
        gradient: only == null
            ? null
            : RadialGradient(
                center: const Alignment(0, -.42),
                radius: .82,
                colors: [
                  Color.alphaBlend(c.amber.withValues(alpha: .065), c.card),
                  c.card,
                ],
              ),
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(15),
        boxShadow: drag == null
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .17),
                  blurRadius: 22,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Row(
              spacing: 4,
              children: [
                if (single != null) _markButton(single),
                Expanded(
                  child: MouseRegion(
                    cursor: drag == null
                        ? MouseCursor.defer
                        : SystemMouseCursors.move,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      key: drag == null ? null : const Key('panel-drag'),
                      onPanEnd: drag == null ? null : (_) => _remember(),
                      onPanUpdate: drag == null
                          ? null
                          : (event) => drag(event.delta),
                      child: SizedBox(
                        height: 30,
                        child: Row(
                          spacing: 6,
                          children: [
                            if (drag != null || single == null)
                              UiGlyph(
                                drag == null ? UiGlyphs.layers : UiGlyphs.drag,
                                color: c.faint,
                                size: 15,
                              ),
                            Flexible(
                              child: Text(
                                single?.name ??
                                    (drag == null ? l.gwPanel : l.gwMove),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: single != null
                                    ? literaryType(17, c.ink)
                                    : UiText.sans(12, color: c.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (only != null) ...[
                  if (run.project.usesTime)
                    Text(
                      gameClock(frame.minute),
                      style: UiText.mono(13, color: c.goldInk),
                    ),
                  UiIconBox(
                    glyph: UiGlyphs.close,
                    tooltip: l.gwUnfocusPanel,
                    onTap: () => _update(() => expandedPanel = null),
                  ),
                ] else ...[
                  if (single != null)
                    UiIconBox(
                      glyph: UiGlyphs.expand,
                      tooltip: l.gwFocusPanel,
                      onTap: () => _focusPanel(single),
                    ),
                  if (drag != null)
                    UiIconBox(
                      glyph: UiGlyphs.palette,
                      tooltip: l.gwAppearance,
                      onTap: () => _update(() => adjustments = !adjustments),
                    ),
                  if (!inline)
                    UiIconBox(
                      glyph: UiGlyphs.list,
                      tooltip: l.gwInline,
                      onTap: () => _place(PanelLayout.inline),
                    ),
                  if (mode != PanelLayout.dock)
                    UiIconBox(
                      glyph: UiGlyphs.panel,
                      tooltip: l.gwDock,
                      onTap: () => _place(PanelLayout.dock),
                    ),
                  if (drag == null)
                    UiIconBox(
                      glyph: UiGlyphs.layers,
                      tooltip: l.gwFloat,
                      onTap: () => _place(PanelLayout.floating),
                    ),
                  UiIconBox(
                    glyph: UiGlyphs.close,
                    tooltip: l.common_close,
                    onTap: () => _place(PanelLayout.hidden),
                  ),
                ],
              ],
            ),
          ),
          if (drag != null && adjustments)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 10, 0),
              child: Row(
                spacing: 8,
                children: [
                  Text(
                    l.editor_opacity,
                    style: UiText.sans(12, color: c.muted),
                  ),
                  Expanded(
                    child: UiSlider(
                      key: const Key('panel-opacity'),
                      value: (opacity - .5) * 2,
                      onChanged: (v) => _update(() => opacity = .5 + v * .5),
                      onChangeEnd: (_) => _remember(),
                    ),
                  ),
                  UiBtn(
                    size: UiBtnSize.small,
                    tone: UiBtnTone.ghost,
                    onTap: () {
                      _update(() {
                        panelSize = const Size(340, 360);
                        opacity = 1;
                        position = const Offset(16, 16);
                      });
                      _remember();
                    },
                    children: [Text(l.common_reset)],
                  ),
                ],
              ),
            ),
          if (inline)
            content
          else
            Flexible(
              child: SingleChildScrollView(primary: false, child: content),
            ),
        ],
      ),
    );
  }
}
