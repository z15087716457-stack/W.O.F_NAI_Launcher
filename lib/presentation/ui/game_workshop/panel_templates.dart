part of 'game_workshop_view.dart';

extension _PanelTemplates on _GameWorkshopViewState {
  void _saveTemplate(GameProject p, GameScene panel) {
    final l = context.l10n;
    if (panel.name.trim().isEmpty ||
        !p.rulesValid ||
        panel.choices.any(
          (choice) =>
              choice.enabled &&
              (choice.label.trim().isEmpty ||
                  choice.target.isNotEmpty && p.scene(choice.target) == null),
        )) {
      _refresh(() => feedback = l.gwProblem);
      return;
    }
    widget.designer.saveTemplate(GamePanelTemplate.capture(p, panel));
    _refresh(() {
      hasTemplates = true;
      feedback = l.gwTemplateReady;
    });
  }

  Future<void> _fromTemplate(GameProject p) async {
    final l = context.l10n, c = context.ui;
    final items = widget.designer.templates();
    final fields = <String, String>{}, targets = <String, String>{};
    late GamePanelTemplate selected;
    void select(GamePanelTemplate item) {
      selected = item;
      fields.clear();
      targets.clear();
      for (final e in item.values.entries) {
        final stat = p.stats
            .where((s) => item.accepts(e.key, s) && s.name == e.value)
            .singleOrNull;
        if (stat != null && !fields.containsValue(stat.id)) {
          fields[e.key] = stat.id;
        }
      }
      for (final e in item.scenes.entries) {
        final scene = p.scenes.where((s) => s.name == e.value).singleOrNull;
        if (scene != null) targets[e.key] = scene.id;
      }
    }

    select(items.first);
    final accepted = await showStudioDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (ctx, refresh) {
          final panel = selected.panel;
          Widget port(MapEntry<String, String> entry, {required bool stat}) {
            final binding = stat ? fields : targets;
            final options = [
              if (stat)
                for (final s in p.stats.where(
                  (s) => selected.accepts(entry.key, s),
                ))
                  StudioSelectOption(
                    value: s.id,
                    label: s.name,
                    subtitle: s.id == binding[entry.key]
                        ? null
                        : s.show(s.initial),
                  )
              else
                for (final s in p.scenes)
                  StudioSelectOption(value: s.id, label: s.name),
            ];
            return Row(
              spacing: 12,
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    entry.value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(13, color: c.ink),
                  ),
                ),
                UiGlyph(UiGlyphs.arrowRight, color: c.faint, size: 14),
                Expanded(
                  flex: 3,
                  child: StudioSelect<String>(
                    key: ValueKey('template-${entry.key}'),
                    value: binding[entry.key],
                    placeholder: options.isNotEmpty
                        ? l.gwTemplatePick
                        : stat
                        ? l.gwNewStat
                        : l.gwAddScene,
                    options: options,
                    enabled: options.isNotEmpty,
                    onChanged: (id) => refresh(() {
                      if (stat) binding.removeWhere((_, value) => value == id);
                      binding[entry.key] = id;
                    }),
                  ),
                ),
              ],
            );
          }

          Future<void> remove() async {
            final confirm = await showStudioDialog<bool>(
              context: ctx,
              builder: (ctx) => StudioDialogFrame(
                title: l.common_confirmDelete,
                glyph: UiGlyphs.trash,
                body: Text(
                  l.common_deleteItemConfirm(panel.name),
                  style: UiText.sans(14, color: c.ink),
                ),
                actions: [
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    onTap: () => Navigator.pop(ctx),
                    children: [Text(l.common_cancel)],
                  ),
                  UiBtn(
                    tone: UiBtnTone.danger,
                    onTap: () => Navigator.pop(ctx, true),
                    children: [Text(l.common_delete)],
                  ),
                ],
              ),
            );
            if (!ctx.mounted || confirm != true) return;
            widget.designer.removeTemplate(selected.id);
            items.remove(selected);
            if (items.isEmpty) {
              Navigator.pop(ctx);
            } else {
              refresh(() => select(items.first));
            }
          }

          return StudioDialogFrame(
            title: l.gwEditTemplate,
            glyph: UiGlyphs.layers,
            width: 515,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: StudioSelect<GamePanelTemplate>(
                        value: selected,
                        options: [
                          for (final item in items)
                            StudioSelectOption(
                              value: item,
                              label: item.panel.name,
                              leading: UiGlyph(
                                item.panel.mark.glyph,
                                size: 15,
                                color: c.goldInk,
                              ),
                            ),
                        ],
                        onChanged: (item) => refresh(() => select(item)),
                      ),
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.trash,
                      tooltip: l.common_delete,
                      onTap: remove,
                    ),
                  ],
                ),
                if (panel.illustrated)
                  SizedBox(
                    height: 114,
                    child: StagePicture(
                      image: widget.artwork,
                      backdrop: panel.art,
                      portrait: panel.portrait,
                      expression: panel.expression,
                      cover: false,
                    ),
                  ),
                if (panel.body.isNotEmpty)
                  Text(
                    panel.body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(14, color: c.ink, height: 1.6),
                  ),
                if (panel.choices.isNotEmpty)
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      for (final action in panel.choices)
                        Text(
                          action.label,
                          style: UiText.sans(12, color: c.goldInk),
                        ),
                    ],
                  ),
                if (selected.values.isNotEmpty) ...[
                  _label(l.gwTemplateValues),
                  for (final entry in selected.values.entries)
                    port(entry, stat: true),
                  if (panel.control != null)
                    Text(
                      l.gwAdjustHelp,
                      style: UiText.sans(12, color: c.muted),
                    ),
                ],
                if (selected.scenes.isNotEmpty) ...[
                  _label(l.gwScene),
                  for (final entry in selected.scenes.entries)
                    port(entry, stat: false),
                ],
              ],
            ),
            actions: [
              UiBtn(
                tone: UiBtnTone.ghost,
                onTap: () => Navigator.pop(ctx),
                children: [Text(l.common_cancel)],
              ),
              UiBtn(
                tone: UiBtnTone.solid,
                onTap:
                    fields.length == selected.values.length &&
                        targets.length == selected.scenes.length
                    ? () => Navigator.pop(ctx, true)
                    : null,
                children: [Text(l.gwAddPage)],
              ),
            ],
          );
        },
      ),
    );
    if (!mounted) return;
    if (accepted != true || p != project) {
      if (items.isEmpty) _refresh(() => hasTemplates = false);
      return;
    }
    final copy = selected.bind(p, fields, targets);
    if (copy == null) {
      _refresh(() => feedback = l.gwTemplatePick);
      return;
    }
    _edit(() => p.panels.add(copy));
    _show(copy);
  }
}
