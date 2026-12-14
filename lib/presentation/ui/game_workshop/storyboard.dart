part of 'game_workshop_view.dart';

extension _Storyboard on _GameWorkshopViewState {
  List<Widget> _plot(GameProject p, GameScene page) {
    final l = context.l10n, c = context.ui;
    final endings = p.scenes.where(p.isEnding).length;
    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(l.gwPlot, style: literaryType(25, c.ink)),
        Text(
          '${p.scenes.length} ${l.gwPageCount}   ·   $endings ${l.gwEndCount}',
          style: UiText.sans(12.5, color: c.muted),
        ),
      ],
    );
    final ops = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        UiBtn(
          tone: UiBtnTone.ghost,
          onTap: () => _check(p),
          children: [const UiGlyph(UiGlyphs.check), Text(l.gwCheck)],
        ),
        UiBtn(
          tone: UiBtnTone.solid,
          onTap: () => _addPage(p),
          children: [const UiGlyph(UiGlyphs.plus), Text(l.gwAddScene)],
        ),
      ],
    );
    final chapter = (p.scenes.indexOf(page) + 1).toString().padLeft(2, '0');
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          spacing: 10,
          children: [
            Text(chapter, style: UiText.mono(15, color: c.accent)),
            Expanded(child: Text(page.name, style: literaryType(21, c.ink))),
            UiIconBox(
              glyph: UiGlyphs.pencil,
              tooltip: l.gwEditScene,
              onTap: () => _show(page),
            ),
          ],
        ),
        UiPressable(
          onTap: () => _show(page),
          builder: (_, over) => Text(
            page.body.isEmpty ? l.gwBody : page.body,
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(
              14,
              color: over ? c.ink : c.muted,
            ).copyWith(height: 1.86),
          ),
        ),
      ],
    );
    final options = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: Text(
                '${l.gwOptions}  ${page.choices.length}',
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
            ),
            UiBtn(
              size: UiBtnSize.small,
              onTap: () {
                _edit(
                  () => page.choices.add(SceneChoice(label: '', target: '')),
                );
                _show(page);
              },
              children: [const UiGlyph(UiGlyphs.plus), Text(l.gwChoice)],
            ),
          ],
        ),
        if (page.choices.isEmpty)
          Text(l.gwNoOptions, style: UiText.sans(13, color: c.muted)),
        for (final (i, option) in page.choices.indexed)
          _pathRow(page, i, option, p.scene(option.target)),
      ],
    );
    return [
      LayoutBuilder(
        builder: (_, box) => box.maxWidth < 505
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [intro, ops],
              )
            : Row(
                children: [
                  Expanded(child: intro),
                  ops,
                ],
              ),
      ),
      const SizedBox(height: 19),
      _SceneGraph(
        project: p,
        active: page,
        open: (s) => _show(s, graph: true),
        artwork: widget.artwork,
      ),
      const SizedBox(height: 24),
      LayoutBuilder(
        builder: (_, box) => box.maxWidth < 690
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 22,
                children: [details, options],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 47,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 32),
                      child: details,
                    ),
                  ),
                  Expanded(
                    flex: 53,
                    child: Container(
                      padding: const EdgeInsets.only(left: 26),
                      decoration: BoxDecoration(
                        border: Border(left: BorderSide(color: c.line)),
                      ),
                      child: options,
                    ),
                  ),
                ],
              ),
      ),
    ];
  }

  Widget _pathRow(
    GameScene source,
    int index,
    SceneChoice option,
    GameScene? target,
  ) {
    final c = context.ui, l = context.l10n;
    final label = option.label.isEmpty ? l.gwAction : option.label;
    return Row(
      spacing: 8,
      children: [
        Expanded(
          flex: 5,
          child: UiPressable(
            onTap: () => _show(source),
            builder: (_, over) => Container(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
              decoration: BoxDecoration(
                color: over ? c.hover : null,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                spacing: 9,
                children: [
                  _choiceLetter(index),
                  Expanded(
                    child: Text(
                      label,
                      style: UiText.sans(
                        13,
                        color: option.enabled ? c.ink : c.faint,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  UiGlyph(
                    option.enabled ? UiGlyphs.pencil : UiGlyphs.eyeOff,
                    color: over ? c.ink : c.muted,
                    size: 13,
                  ),
                ],
              ),
            ),
          ),
        ),
        UiGlyph(UiGlyphs.arrowRight, color: c.muted, size: 13),
        Expanded(
          flex: 4,
          child: UiPressable(
            key: ValueKey('destination-$index'),
            onTap: () =>
                target == null ? _show(source) : _show(target, graph: true),
            builder: (_, over) => Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: over ? c.hover : c.card,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                spacing: 8,
                children: [
                  if (target?.art case final id?)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image(
                        image: widget.artwork(id),
                        width: 36,
                        height: 27,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const UiGlyph(UiGlyphs.image),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      target?.name ?? l.gwNoDestination,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12.5,
                        color: target == null ? c.goldInk : c.ink,
                      ),
                    ),
                  ),
                  UiGlyph(UiGlyphs.chevronRight, color: c.muted, size: 13),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _choiceLetter(int index) {
    final c = context.ui;
    return Container(
      constraints: const BoxConstraints(minWidth: 23),
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        index < 26 ? String.fromCharCode(65 + index) : '${index + 1}',
        textAlign: TextAlign.center,
        style: UiText.mono(12, color: c.accent),
      ),
    );
  }
}
