part of 'scene_player.dart';

typedef _Intent = ({int index, int quantity});

extension _ActionBox on _ScenePlayerState {
  Future<void> _openActions(int node, {int? direct}) async {
    if (node != cursor || history) return;
    final session = run;
    final choices = session.options(node);
    final actions = choices.indexed
        .where((e) => e.$2.quick || e.$2.command.isNotEmpty)
        .toList();
    var phrase = '', raw = '1';
    int? pick = direct;
    final input = await showStudioDialog<_Intent>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final c = ctx.ui, l = ctx.l10n;
          final i = pick;
          final current = i == null ? null : choices[i];
          final n = int.tryParse(raw) ?? 0;
          final valid = current != null && current.accepts(n);
          final block = valid
              ? session.evaluate(node, i!, quantity: n).blocked
              : null;
          void select(int? index, String text) => update(() {
            phrase = text;
            pick = index;
            raw = '1';
          });
          void setQuantity(String value) => update(() => raw = value);
          return StudioDialogFrame(
            title: direct == null ? l.gwActionBox : choices[direct].label,
            width: 460,
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                spacing: 14,
                children: [
                  if (direct == null) ...[
                    if (activePanels.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final panel in activePanels)
                            UiBtn(
                              key: ValueKey('open-panel-${panel.id}'),
                              onTap: () {
                                Navigator.pop(ctx);
                                _focusPanel(panel);
                              },
                              children: [
                                UiGlyph(_panelMark(panel).glyph),
                                Flexible(
                                  child: Text(
                                    panel.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const UiGlyph(UiGlyphs.expand, size: 12),
                              ],
                            ),
                        ],
                      ),
                    if (actions.any((e) => e.$2.command.isNotEmpty)) ...[
                      UiTextInput(
                        key: const ValueKey('action-line'),
                        value: phrase,
                        hint: l.gwActionType,
                        onChanged: (v) => select(session.commandAt(node, v), v),
                      ),
                      if (phrase.trim().isNotEmpty && current == null)
                        Text(
                          l.gwActionUnknown,
                          style: UiText.sans(12.5, color: c.muted),
                        ),
                    ],
                    for (final (index, choice) in actions)
                      UiPressable(
                        key: ValueKey('action-item-$index'),
                        onTap: () => select(index, ''),
                        builder: (ctx, hover) {
                          final active = i == index;
                          final detail = ruleDetail(
                            session.project,
                            choice.rule,
                          );
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(11),
                              color: active
                                  ? c.amber.withValues(alpha: .08)
                                  : hover
                                  ? c.hover
                                  : c.card,
                              border: Border.all(
                                color: active
                                    ? c.amber.withValues(alpha: .48)
                                    : c.border,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 11,
                              ),
                              child: Row(
                                spacing: 12,
                                children: [
                                  if (choice.art case final art?)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(7),
                                      child: Image(
                                        image: widget.artwork(art),
                                        width: 48,
                                        height: 48,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 4,
                                      children: [
                                        Text(
                                          choice.label,
                                          style: UiText.sans(
                                            14,
                                            weight: FontWeight.w600,
                                            color: c.ink,
                                          ),
                                        ),
                                        if (choice.command.isNotEmpty)
                                          Text(
                                            '「${choice.command}」',
                                            style: UiText.sans(
                                              12.5,
                                              color: c.muted,
                                            ),
                                          ),
                                        if (detail.isNotEmpty)
                                          Text(
                                            detail,
                                            style: UiText.sans(
                                              12,
                                              color: c.muted,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (active)
                                    UiGlyph(UiGlyphs.check, color: c.goldInk),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                  if (current != null) ...[
                    if (current.batch)
                      Row(
                        spacing: 6,
                        children: [
                          Expanded(
                            child: Text(
                              l.gwActionQuantity,
                              style: UiText.sans(13, color: c.ink),
                            ),
                          ),
                          UiBtn(
                            key: const ValueKey('action-minus'),
                            tone: UiBtnTone.ghost,
                            onTap: n <= 1
                                ? null
                                : () => setQuantity('${n - 1}'),
                            children: const [UiGlyph(UiGlyphs.minus)],
                          ),
                          SizedBox(
                            width: 88,
                            child: UiTextInput(
                              key: const ValueKey('action-quantity'),
                              value: raw,
                              selectAll: true,
                              onChanged: setQuantity,
                            ),
                          ),
                          UiBtn(
                            key: const ValueKey('action-plus'),
                            tone: UiBtnTone.ghost,
                            onTap: () => setQuantity('${n + 1}'),
                            children: const [UiGlyph(UiGlyphs.plus)],
                          ),
                        ],
                      ),
                    if (!valid)
                      Text(
                        l.modelCard_positiveInteger,
                        style: UiText.sans(13, color: c.error),
                      )
                    else if (block != null)
                      Text(
                        block.stat.hidden
                            ? l.gwLocked
                            : '${block.stat.name}  ${block.below ? "≥" : "≤"} ${block.stat.show(block.limit)}  ·  ${l.gwActionHeld} ${block.stat.show(session.visit(node).frame.values[block.stat.id]!)}',
                        style: UiText.sans(13, color: c.error),
                      )
                    else if (direct != null || n != 1)
                      _ActionPreview(session.project, current.rule, n),
                  ],
                ],
              ),
            ),
            actions: direct == null && actions.isEmpty
                ? const []
                : [
                    UiBtn(
                      tone: UiBtnTone.ghost,
                      onTap: () => Navigator.pop(ctx),
                      children: [Text(l.common_cancel)],
                    ),
                    UiBtn(
                      key: const ValueKey('action-confirm'),
                      tone: UiBtnTone.solid,
                      onTap: !valid || block != null
                          ? null
                          : () => Navigator.pop(ctx, (index: i!, quantity: n)),
                      children: [Text(l.gwActionApply)],
                    ),
                  ],
          );
        },
      ),
    );
    if (input != null && mounted && identical(run, session)) {
      _choose(node, input.index, quantity: input.quantity);
    }
  }
}

class _ActionPreview extends StatelessWidget {
  const _ActionPreview(this.project, this.rule, this.quantity);

  final GameProject project;
  final GameRule rule;
  final int quantity;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final changes = rule.effects.where(
      (e) =>
          !project.stat(e.stat).hidden &&
          (e.set != null || e.delta != 0 || e.die > 0),
    );
    if (changes.isEmpty && rule.minutes == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        ColoredBox(color: c.line, child: const SizedBox(height: 1)),
        if (rule.minutes > 0)
          Text(
            '+${gameClock(rule.minutes * quantity)}',
            style: UiText.mono(13, color: c.muted),
          ),
        for (final e in changes)
          Builder(
            builder: (ctx) {
              final s = project.stat(e.stat);
              final delta = e.delta * quantity;
              final parts = [
                if (e.set != null) '→ ${s.show(e.set!)}',
                if (delta != 0) '${delta > 0 ? "+" : ""}${s.show(delta)}',
                if (e.die > 0) '+d${e.die}',
              ];
              return Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text(s.name, style: UiText.sans(13, color: c.muted)),
                  ),
                  Flexible(
                    child: Text(
                      parts.join(' '),
                      style: UiText.mono(
                        14,
                        color: delta < 0 ? c.goldInk : c.ink,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}
