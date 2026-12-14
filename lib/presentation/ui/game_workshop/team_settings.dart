part of 'game_workshop_view.dart';

extension _TeamSettings on _GameWorkshopViewState {
  Future<void> _team(GameProject p) async {
    final tasks = widget.designer.team(p.id);
    final setup = await widget.designer.models();
    if (!mounted || project?.id != p.id) return;
    final grant = tasks.meter.value.grant;
    final l = context.l10n, c = context.ui;
    final models = setup.models;
    final prior = models
        .where(
          (m) => m.id == grant?.model.id && m.provider == grant?.model.provider,
        )
        .firstOrNull;
    var model = prior ?? setup.selected ?? models.firstOrNull;
    var requests = (grant?.requests ?? 1).toString(),
        parallel = (grant?.parallel ?? 1).toString();
    await showStudioDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (_, change) => ValueListenableBuilder(
          valueListenable: tasks.meter,
          builder: (_, m, _) {
            final selected = model;
            final calls = int.tryParse(requests),
                slots = int.tryParse(parallel);
            final valid =
                calls != null &&
                calls > 0 &&
                slots != null &&
                slots > 0 &&
                slots <= calls;
            Widget count(
              String label,
              String value,
              ValueChanged<String> set,
            ) => Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(label, style: UiText.sans(12, color: c.muted)),
                  UiTextInput(
                    value: value,
                    selectAll: true,
                    onChanged: (s) => change(() => set(s)),
                  ),
                ],
              ),
            );
            return StudioDialogFrame(
              title: l.gwTeam,
              subtitle: p.title,
              glyph: UiGlyphs.user,
              body: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected != null) ...[
                      StudioSelect<DesignModel>(
                        value: selected,
                        options: [
                          for (final item in models)
                            StudioSelectOption(
                              value: item,
                              label: '${item.providerName} · ${item.name}',
                            ),
                        ],
                        onChanged: (item) => change(() => model = item),
                      ),
                      Row(
                        spacing: 14,
                        children: [
                          count(l.gwBudget, requests, (s) => requests = s),
                          count(l.gwParallel, parallel, (s) => parallel = s),
                        ],
                      ),
                      Text(
                        valid ? l.gwTeamHelp : l.gwFieldError,
                        style: UiText.sans(
                          12,
                          color: valid ? c.muted : c.error,
                        ),
                      ),
                    ] else
                      Text(l.gwNoModel, style: UiText.sans(13, color: c.muted)),
                    Container(height: 1, color: c.line),
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        for (final pair in [
                          (l.gwConsumed, m.sent),
                          (l.gwActive, m.active),
                          (l.gwLeft, m.remaining),
                          ('Tokens', m.tokens),
                        ])
                          Text(
                            '${pair.$1}  ${pair.$2}',
                            style: UiText.sans(12, color: c.muted),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                if (m.grant != null)
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    onTap: () {
                      tasks.authorize(null);
                      Navigator.pop(dialog);
                    },
                    children: [Text(l.gwRevoke)],
                  ),
                if (selected != null)
                  UiBtn(
                    tone: UiBtnTone.solid,
                    onTap: !valid || m.active != 0
                        ? null
                        : () {
                            tasks.authorize((
                              model: (
                                provider: selected.provider,
                                id: selected.id,
                                effort: selected.effort,
                              ),
                              requests: calls,
                              parallel: slots,
                            ));
                            Navigator.pop(dialog);
                          },
                    children: [Text(l.gwAuthorize)],
                  )
                else
                  UiBtn(
                    onTap: () {
                      Navigator.pop(dialog);
                      widget.designer.configure();
                    },
                    children: [Text(l.gwDesign)],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _teamButton(GameProject p) => ValueListenableBuilder(
    valueListenable: widget.designer.team(p.id).meter,
    builder: (ctx, status, _) => UiBtn(
      tone: UiBtnTone.ghost,
      onTap: () => _team(p),
      children: [
        const UiGlyph(UiGlyphs.user),
        Text(ctx.l10n.gwTeam),
        if (status.remaining > 0 || status.active > 0)
          Text(
            '${status.remaining}',
            style: UiText.mono(11, color: ctx.ui.goldInk),
          ),
      ],
    ),
  );
}
