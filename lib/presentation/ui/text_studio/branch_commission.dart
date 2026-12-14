part of 'branch_game_dialog.dart';

typedef BranchOrder = ({Future<GameSession> result, VoidCallback cancel});
typedef BranchDesigner = ({
  Future<DesignSetup> Function() models,
  BranchOrder Function(BranchScope scope, String brief, GameTaskModel model)
  start,
  void Function(TextStory story) decline,
});

class _Commission extends StatefulWidget {
  const _Commission({
    required this.scope,
    required this.story,
    required this.designer,
    required this.preview,
    required this.apply,
    required this.back,
  });
  final BranchScope scope;
  final TextStory story;
  final BranchDesigner designer;
  final ValueChanged<GameSession> preview;
  final bool Function(GameSession) apply;
  final VoidCallback back;
  @override
  State<_Commission> createState() => _CommissionState();
}

class _CommissionState extends State<_Commission> {
  late final offer = widget.story.timeline.brief(widget.story);
  late String brief = offer ?? '';
  DesignSetup? setup;
  DesignModel? model;
  String? effort, error;
  BranchOrder? pending;
  GameSession? candidate;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    pending?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final options = await widget.designer.models();
    if (!mounted) return;
    setState(() {
      setup = options;
      model = options.selected ?? options.models.firstOrNull;
      effort = model?.effort;
    });
  }

  Future<void> _send() async {
    final selected = model!;
    final l = context.l10n;
    final job = widget.designer.start(widget.scope, brief.trim(), (
      provider: selected.provider,
      id: selected.id,
      effort: effort,
    ));
    setState(() {
      pending = job;
      error = null;
    });
    GameSession? result;
    String? message;
    try {
      result = await job.result;
    } on FormatException {
      message = l.rpBranchInvalid;
    } on Exception {
      message = l.rpBranchFailed;
    }
    if (!mounted || pending != job) return;
    setState(() {
      pending = null;
      candidate = result;
      error = message;
    });
  }

  void _cancel() {
    pending!.cancel();
    setState(() => pending = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final selected = model, busy = pending != null;
    final result = candidate;
    if (result != null) return _review(result);

    final stats = widget.scope.shared;
    return StudioDialogFrame(
      title: l.rpBranchNew,
      subtitle: widget.story.title,
      glyph: UiGlyphs.spark,
      maxHeight: 690,
      width: 508,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            StudioTextField(
              key: const Key('commission-brief'),
              initialValue: brief,
              hint: l.rpBranchPrompt,
              minLines: 3,
              maxLines: 7,
              enabled: !busy,
              onChanged: (v) => setState(() {
                brief = v;
                error = null;
              }),
            ),
            const SizedBox(height: 14),
            Text(
              stats.isEmpty ? l.rpBranchPrivate : l.rpBranchContext,
              style: UiText.sans(12.5, color: c.muted),
            ),
            if (stats.isNotEmpty) ...[
              const SizedBox(height: 9),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final stat in stats)
                    _value(stat.name, stat.show(stat.initial)),
                ],
              ),
            ],
            const SizedBox(height: 18),
            Container(height: 1, color: c.line),
            const SizedBox(height: 12),
            if (selected != null)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  UiAnchoredMenu(
                    trigger: (open) => UiBtn(
                      key: const Key('commission-model'),
                      onTap: busy ? null : open,
                      children: [
                        Flexible(
                          child: Text(
                            selected.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const UiGlyph(UiGlyphs.chevronDown, size: 12),
                      ],
                    ),
                    items: [
                      for (final m in setup!.models)
                        UiMenuItem(
                          label: m.name,
                          subtitle: m.providerName,
                          checked: m == selected,
                          onTap: () => setState(() {
                            model = m;
                            effort = m.effort;
                          }),
                        ),
                    ],
                  ),
                  if (selected.efforts.isNotEmpty)
                    UiAnchoredMenu(
                      trigger: (open) => UiBtn(
                        tone: UiBtnTone.ghost,
                        onTap: busy ? null : open,
                        children: [
                          Text(
                            selected.efforts[effort] ??
                                l.modelReasoning_strength,
                          ),
                          const UiGlyph(UiGlyphs.chevronDown, size: 12),
                        ],
                      ),
                      items: [
                        for (final level in selected.efforts.entries)
                          UiMenuItem(
                            label: level.value,
                            checked: effort == level.key,
                            onTap: () => setState(() => effort = level.key),
                          ),
                      ],
                    ),
                ],
              )
            else if (setup != null)
              Text(l.rpBranchNoModel, style: UiText.sans(13, color: c.goldInk)),
            const SizedBox(height: 9),
            Text(
              busy ? l.rpBranchWaiting : l.rpBranchCost,
              style: UiText.sans(12.5, color: busy ? c.goldInk : c.muted),
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error!, style: UiText.sans(13, color: c.error)),
            ],
          ],
        ),
      ),
      actions: busy
          ? [
              UiBtn(
                key: const Key('commission-stop'),
                onTap: _cancel,
                children: [const UiGlyph(UiGlyphs.stop), Text(l.common_cancel)],
              ),
            ]
          : [
              UiBtn(
                key: const Key('commission-decline'),
                tone: UiBtnTone.ghost,
                onTap: offer == null
                    ? widget.back
                    : () {
                        widget.designer.decline(widget.story);
                        Navigator.pop(context);
                      },
                children: [Text(offer == null ? l.wlBack : l.rpBranchDecline)],
              ),
              UiBtn(
                key: const Key('commission-approve'),
                tone: UiBtnTone.solid,
                onTap: selected != null && brief.trim().isNotEmpty
                    ? _send
                    : null,
                children: [
                  Text(l.rpBranchApprove),
                  const UiGlyph(UiGlyphs.arrowRight),
                ],
              ),
            ],
    );
  }

  Widget _value(String label, String number) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: c.amber.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text.rich(
        TextSpan(
          text: label,
          style: UiText.sans(12.5, color: c.ink),
          children: [
            TextSpan(
              text: '   $number',
              style: UiText.mono(13, color: c.goldInk),
            ),
          ],
        ),
      ),
    );
  }

  Widget _review(GameSession result) {
    final l = context.l10n, c = context.ui;
    final novel = result.project.panels.skip(
      widget.scope.current?.project.panels.length ?? 0,
    );
    final step = result.visit(result.head);
    final title = step.action.isEmpty ? result.project.title : step.action;
    return StudioDialogFrame(
      title: title,
      subtitle: widget.story.title,
      glyph: UiGlyphs.spark,
      width: 508,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            if (widget.scope.current == null &&
                result.project.description.isNotEmpty)
              Text(
                result.project.description,
                style: UiText.sans(14, color: c.ink),
              ),
            for (final panel in novel) ...[
              if (panel.name != title)
                Text(
                  panel.name,
                  style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
                ),
              if (panel.body.isNotEmpty)
                Text(panel.body, style: UiText.sans(14, color: c.ink)),
              for (final pick in panel.choices.where(
                (choice) => choice.enabled,
              ))
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      pick.label,
                      style: UiText.sans(
                        13,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                    for (final effect in pick.rule.effects)
                      _value(
                        result.project.stat(effect.stat).name,
                        effect.set != null
                            ? '= ${effect.set}'
                            : '${effect.delta > 0 ? "+" : ""}${effect.delta}${effect.die == 0 ? "" : " + d${effect.die}"}',
                      ),
                  ],
                ),
            ],
            Text(l.rpBranchReview, style: UiText.sans(12.5, color: c.muted)),
            if (error != null)
              Text(error!, style: UiText.sans(13, color: c.error)),
          ],
        ),
      ),
      actions: [
        UiBtn(
          key: const Key('commission-edit'),
          tone: UiBtnTone.ghost,
          onTap: () => setState(() {
            candidate = null;
            error = null;
          }),
          children: [Text(l.common_edit)],
        ),
        UiBtn(
          key: const Key('commission-preview'),
          onTap: () => widget.preview(result),
          children: [const UiGlyph(UiGlyphs.play), Text(l.gwPreview)],
        ),
        UiBtn(
          key: const Key('commission-apply'),
          tone: UiBtnTone.solid,
          onTap: () {
            if (!widget.apply(result)) {
              setState(() => error = l.rpGameElsewhere);
            }
          },
          children: [Text(l.rpBranchApply)],
        ),
      ],
    );
  }
}
