part of 'game_workshop_view.dart';

/// Starting values and the controls which use them share the same draft.
/// A preview never advances game time, emits sound or opens a new save.
extension _RulesOverview on _GameWorkshopViewState {
  List<Widget> _ruleList(GameProject p) {
    final c = context.ui, l = context.l10n;

    Widget head(
      String label,
      String button,
      VoidCallback tap, {
      String glyph = UiGlyphs.plus,
    }) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 8,
      children: [
        Text(
          label,
          style: UiText.sans(15, color: c.ink, weight: FontWeight.w600),
        ),
        UiBtn(
          size: UiBtnSize.small,
          onTap: tap,
          children: [UiGlyph(glyph), Text(button)],
        ),
      ],
    );
    final ordered = p.events.indexed.toList()..sort(compareEvents);
    final paths = [
      for (final page in p.pages)
        for (final option in page.choices)
          if (!option.rule.empty) (page, option),
    ];
    final accent = WritingArchivistPalette.text(c);

    final links = <String, List<UiMenuItem>>{};
    void link(String id, UiMenuItem item) => (links[id] ??= []).add(item);
    for (final panel in p.panels) {
      for (final id in {...panel.fields, ?panel.control}) {
        link(
          id,
          UiMenuItem(
            key: ValueKey('link-panel-${panel.id}'),
            glyph: panel.mark.glyph,
            label: panel.name,
            onTap: () => _show(panel),
          ),
        );
      }
    }
    for (final (page, choice) in paths) {
      for (final effect in choice.rule.effects) {
        link(
          effect.stat,
          UiMenuItem(
            glyph: UiGlyphs.branch,
            label: '${page.name} · ${choice.label}',
            onTap: () => _editRule(p, choice: choice),
          ),
        );
      }
    }
    for (final (_, event) in ordered) {
      for (final effect in event.rule.effects) {
        link(
          effect.stat,
          UiMenuItem(
            glyph: UiGlyphs.clock,
            label: event.message,
            onTap: () => _editRule(p, event: event),
          ),
        );
      }
    }
    for (final e
        in p.direction?.cues.entries ?? const <MapEntry<String, GameCue>>[]) {
      for (final condition in e.value.conditions) {
        link(
          condition.stat,
          UiMenuItem(
            glyph: UiGlyphs.branch,
            label: '${l.gwCue} · ${e.key}',
            onTap: () => _direction(p, trigger: e.key),
          ),
        );
      }
    }

    Widget ruleLink(GameScene page, SceneChoice choice) => UiPressable(
      onTap: () => _editRule(p, choice: choice),
      builder: (_, hover) => ColoredBox(
        color: hover ? c.hover : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            spacing: 13,
            children: [
              if (choice.art ?? page.art case final art?)
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Image(
                    image: widget.artwork(art),
                    width: 48,
                    height: 38,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const UiGlyph(UiGlyphs.image),
                  ),
                )
              else
                UiGlyph(UiGlyphs.branch, color: c.muted, size: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5,
                  children: [
                    Text(
                      '${page.name}  ·  ${choice.label}',
                      style: UiText.sans(
                        13.5,
                        color: choice.enabled ? c.ink : c.faint,
                        weight: FontWeight.w500,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      ruleDetail(p, choice.rule, author: true),
                      style: UiText.sans(12.5, color: c.muted, height: 1.6),
                    ),
                  ],
                ),
              ),
              UiGlyph(
                UiGlyphs.pencil,
                size: 14,
                color: hover ? c.ink : c.muted,
              ),
            ],
          ),
        ),
      ),
    );
    final pathsCard = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.scenes.isNotEmpty)
          head(
            l.gwEffects,
            l.gwGraph,
            () => _show(null, graph: true),
            glyph: UiGlyphs.branch,
          )
        else
          _label(l.gwEffects),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 1),
          decoration: BoxDecoration(
            color: c.card,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, (page, choice)) in paths.indexed) ...[
                if (i > 0)
                  ColoredBox(color: c.line, child: const SizedBox(height: 1)),
                ruleLink(page, choice),
              ],
            ],
          ),
        ),
      ],
    );

    final schedule = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head(l.gwEvents, l.gwNewEvent, () => _editRule(p)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 15),
          decoration: BoxDecoration(
            color: c.card,
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiPressable(
                onTap: () => _time(p),
                builder: (_, over) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    spacing: 12,
                    children: [
                      UiGlyph(UiGlyphs.clock, color: accent, size: 16),
                      Expanded(
                        child: Text(
                          l.gwStartTime,
                          style: UiText.sans(13, color: over ? c.ink : c.muted),
                        ),
                      ),
                      Text(
                        p.usesTime ? gameClock(p.startMinute ?? 0) : '—',
                        style: UiText.mono(16, color: accent),
                      ),
                      UiGlyph(UiGlyphs.pencil, color: c.muted, size: 14),
                    ],
                  ),
                ),
              ),
              for (final (_, event) in ordered)
                UiPressable(
                  onTap: () => _editRule(p, event: event),
                  builder: (_, hover) => Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: c.line)),
                    ),
                    child: Row(
                      spacing: 13,
                      children: [
                        Text(
                          gameClock(event.minute),
                          style: UiText.mono(13, color: c.muted),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              Text(
                                event.message,
                                style: UiText.sans(
                                  14,
                                  color: hover ? c.accent : c.ink,
                                ),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (!event.rule.empty)
                                Text(
                                  ruleDetail(p, event.rule, author: true),
                                  style: UiText.sans(12, color: c.muted),
                                ),
                            ],
                          ),
                        ),
                        UiIconBox(
                          glyph: UiGlyphs.pencil,
                          tooltip: l.common_edit,
                          onTap: () => _editRule(p, event: event),
                        ),
                        UiIconBox(
                          glyph: UiGlyphs.trash,
                          tooltip: l.common_delete,
                          onTap: () => _edit(() => p.events.remove(event)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),

        if (p.usesTime) ...[
          const SizedBox(height: 9),
          Text(l.gwTimeHelp, style: UiText.sans(12, color: c.muted)),
        ],
      ],
    );
    return [
      Row(
        spacing: 8,
        children: [
          Expanded(child: Text(l.gwRules, style: literaryType(25, c.ink))),
          UiBtn(
            onTap: () => _check(p),
            children: [const UiGlyph(UiGlyphs.check), Text(l.gwCheck)],
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(l.gwNewSessionRules, style: UiText.sans(12.5, color: c.muted)),
      const SizedBox(height: 24),
      head(l.gwInitialStats, l.gwNewStat, () => _editStat(p)),
      if (p.stats.isNotEmpty) ...[
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (_, box) {
            final n = (box.maxWidth / 218).floor().clamp(1, p.stats.length);
            final w = (box.maxWidth - 14 * (n - 1)) / n;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (final stat in p.stats)
                  SizedBox(width: w, child: _statView(p, stat, links[stat.id])),
              ],
            );
          },
        ),
      ],
      const SizedBox(height: 30),

      if (paths.isNotEmpty)
        LayoutBuilder(
          builder: (_, size) => size.maxWidth >= 618
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 20,
                  children: [
                    Expanded(child: pathsCard),
                    Expanded(child: schedule),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 24,
                  children: [pathsCard, schedule],
                ),
        )
      else
        schedule,
      if (p.panels.any(_hasFields)) ...[
        const SizedBox(height: 24),
        _rulePreview(p),
      ],
    ];
  }

  bool _hasFields(GameScene panel) =>
      panel.control != null || panel.fields.isNotEmpty;
  void _initial(GameProject p, GameStat stat, num next) {
    final i = p.stats.indexWhere((s) => s.id == stat.id);
    if (p.stats[i].initial == next) return;
    _edit(() => p.stats[i] = stat.withInitial(next));
  }

  Widget _statView(GameProject p, GameStat stat, List<UiMenuItem>? links) {
    final l = context.l10n, c = context.ui;
    final min = stat.floor, max = stat.ceiling;
    final value = stat.initial;
    final bounded = min != null && max != null && max > min;
    Widget change(int step) {
      final next = stat.round(value + step * stat.step);
      final enabled = stat.accepts(next);
      return UiIconBox(
        glyph: step > 0 ? UiGlyphs.plus : UiGlyphs.minus,
        size: 26,
        color: enabled ? c.muted : c.faint.withValues(alpha: .42),
        tooltip: '${stat.name}  ${step > 0 ? "+" : "−"}${stat.step}',

        onTap: enabled ? () => _initial(p, stat, next) : null,
      );
    }

    final range = switch ((min, max)) {
      (null, null) => l.gwOpenBounds,
      (null, _) => '≤ $max',
      (_, null) => '≥ $min',
      _ => '$min – $max',
    };

    return UiPressable(
      key: ValueKey('stat-${stat.id}'),
      onTap: () => _editStat(p, stat),
      builder: (_, over) => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: BoxDecoration(
          color: c.card,
          border: Border.all(color: over ? c.strong : c.line),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 6,
              children: [
                if (stat.hidden)
                  UiGlyph(UiGlyphs.eyeOff, size: 14, color: c.muted),
                Expanded(
                  child: Text(
                    stat.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      14,
                      color: c.ink,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                UiIconBox(
                  glyph: UiGlyphs.pencil,
                  glyphSize: 13,
                  size: 26,
                  tooltip: l.common_edit,
                  onTap: () => _editStat(p, stat),
                ),

                if (links != null)
                  UiAnchoredMenu(
                    right: true,
                    items: links,
                    trigger: (open) => UiIconBox(
                      size: 26,
                      glyphSize: 14,
                      glyph: UiGlyphs.link,
                      key: ValueKey('links-${stat.id}'),
                      tooltip: '${l.gwStatLinks} · ${links.length}',
                      onTap: open,
                    ),
                  )
                else
                  UiIconBox(
                    glyph: UiGlyphs.trash,
                    size: 26,
                    glyphSize: 13,
                    tooltip: l.common_delete,
                    onTap: () => _edit(() => p.stats.remove(stat)),
                  ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    stat.show(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.mono(
                      24,
                      color: c.ink,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                change(-1),
                change(1),
              ],
            ),

            if (bounded)
              UiProgressBar(
                value: ((value - min) / (max - min)).clamp(0, 1),
                color: WritingArchivistPalette.text(c),
              )
            else
              const SizedBox(height: 4),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    range,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: c.muted),
                  ),
                ),
                Expanded(
                  child: Text(
                    '${l.gwStep}  ${stat.step}',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: c.muted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _rulePreview(GameProject p) {
    final c = context.ui, l = context.l10n;
    final panels = p.panels.where(_hasFields).toList();
    final panel =
        panels.where((s) => s.id == _previewPanel).firstOrNull ?? panels.first;
    final control = panel.control == null ? null : p.stat(panel.control!);
    final tick = control?.indexOf(control.initial) ?? 0;
    final fields = panel.fields
        .where((id) => id != panel.control)
        .map(p.stat)
        .where((s) => !s.hidden)
        .toList();
    final artwork = ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        height: 150,
        child: StagePicture(
          image: widget.artwork,
          backdrop: panel.art,
          portrait: panel.portrait,
          expression: panel.expression,
          cover: false,
        ),
      ),
    );
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 11,
      children: [
        Row(
          spacing: 10,
          children: [
            UiGlyph(
              panel.mark.glyph,
              size: 16,
              color: WritingArchivistPalette.text(c),
            ),
            Expanded(
              child: panels.length == 1
                  ? Text(
                      panel.name,
                      style: UiText.sans(
                        15,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    )
                  : StudioSelect<String>(
                      value: panel.id,
                      compact: true,
                      options: [
                        for (final s in panels)
                          StudioSelectOption(value: s.id, label: s.name),
                      ],
                      onChanged: (id) => _refresh(() => _previewPanel = id),
                    ),
            ),
            UiIconBox(
              glyph: UiGlyphs.pencil,
              size: 26,
              tooltip: l.gwGoToPanel,
              onTap: () => _show(panel),
            ),
          ],
        ),
        if (panel.body.isNotEmpty)
          Text(
            panel.body,
            style: UiText.sans(13, color: c.muted, height: 1.6),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (control != null) ...[
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: Text(
                  control.name,
                  style: UiText.sans(13, color: c.ink),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Expanded(
                child: Text(
                  control.show(control.initial),
                  textAlign: TextAlign.right,
                  style: UiText.mono(
                    17,
                    color: WritingArchivistPalette.text(c),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          Semantics(
            label: '${l.gwPanelInitial} · ${control.name}',
            slider: true,
            value: control.show(control.initial),
            increasedValue: tick < control.divisions
                ? control.show(control.at(tick + 1))
                : null,
            decreasedValue: tick > 0
                ? control.show(control.at(tick - 1))
                : null,
            onIncrease: tick < control.divisions
                ? () => _initial(p, control, control.at(tick + 1))
                : null,
            onDecrease: tick > 0
                ? () => _initial(p, control, control.at(tick - 1))
                : null,
            child: UiSlider(
              key: ValueKey('start-${panel.id}'),
              value: tick / control.divisions,
              divisions: control.divisions,
              activeColor: WritingArchivistPalette.text(c),
              onChanged: (value) => _initial(
                p,
                control,
                control.at((value * control.divisions).round()),
              ),
            ),
          ),
        ],
        if (fields.isNotEmpty)
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              for (final stat in fields)
                UiPressable(
                  onTap: () => _editStat(p, stat),
                  builder: (_, hover) => Text(
                    '${stat.name}　${stat.show(stat.initial)}',
                    style: UiText.sans(13, color: hover ? c.accent : c.ink),
                  ),
                ),
            ],
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.gwPanelPreview,
          style: UiText.sans(15, color: c.ink, weight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: c.line),
          ),
          child: LayoutBuilder(
            builder: (_, size) => !panel.illustrated
                ? controls
                : size.maxWidth < 480
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [artwork, controls],
                  )
                : Row(
                    spacing: 24,
                    children: [
                      SizedBox(width: 180, child: artwork),
                      Expanded(child: controls),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
