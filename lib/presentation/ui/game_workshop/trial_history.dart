part of 'game_workshop_view.dart';

extension _TrialHistory on _GameWorkshopViewState {
  void _openTrial(GameTrial game) {
    _refresh(() {
      preview = game;
      drawerOpen = false;
      feedback = '';
    });
  }

  Widget _trialLaunch(GameProject p) {
    final c = context.ui, l = context.l10n;
    final selected = scene;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.ink,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          UiBtn(
            tone: UiBtnTone.solid,
            size: UiBtnSize.small,
            onTap: () => _launch(false),
            children: [const UiGlyph(UiGlyphs.play), Text(l.gwPreview)],
          ),
          Container(height: 14, width: 1, color: c.page.withValues(alpha: .26)),
          UiAnchoredMenu(
            right: true,
            items: [
              UiMenuItem(
                label: l.gwPlayPreview,
                glyph: UiGlyphs.refresh,
                onTap: () => _launch(false, restart: true),
              ),
              if (selected != null && p.scenes.contains(selected) && !blind)
                UiMenuItem(
                  label: l.gwPlayScene,
                  glyph: UiGlyphs.play,
                  onTap: () => _launch(false, startAt: selected.id),
                ),
              UiMenuItem(
                label: l.gwTryPast,
                glyph: UiGlyphs.clock,
                onTap: () => _past(p),
              ),
              UiMenuItem(
                label: l.gwCheck,
                glyph: UiGlyphs.check,
                divider: true,
                onTap: () => _check(p),
              ),
              if (p.playable && widget.storyLink?.call(p.id) != null)
                UiMenuItem(
                  label: _publishLabel(p),
                  glyph: UiGlyphs.upload,
                  onTap: () => _launch(true),
                ),
            ],
            trigger: (open) => UiBtn(
              key: const Key('trial-menu'),
              tone: UiBtnTone.solid,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              size: UiBtnSize.small,
              tooltip: l.gwInspectCard,
              onTap: open,
              children: const [UiGlyph(UiGlyphs.chevronDown, size: 12)],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _past(GameProject p) async {
    if (!_flush()) return;
    final result = await showStudioDialog<({GameTrial trial, int? replay})>(
      context: context,
      builder: (_) => _TrialJournal(
        project: p,
        desk: widget.trials,
        blind: blind,
        artwork: widget.artwork,
      ),
    );
    if (!mounted || result == null || p != project) return;
    if (result.replay == null) {
      _openTrial(result.trial);
      return;
    }
    final run = widget.trials.run(p, {
      'mode': 'replay',
      'trial': result.trial.id,
      if (result.replay! >= 0) 'issue': result.replay,
    });
    final outcome = await run.result;
    if (!mounted || p != project) return;
    if (outcome['trial'] case final String key) {
      final next = widget.trials.load(p.id, key)!;
      next.goal = outcome['blocked'] == null
          ? context.l10n.gwPreviewReplayed
          : context.l10n.gwPreviewMismatch;
      widget.trials.save(next);
      _openTrial(next);
    } else {
      _refresh(() => feedback = context.l10n.gwPreviewMismatch);
    }
  }
}

class _TrialJournal extends StatefulWidget {
  const _TrialJournal({
    required this.project,
    required this.desk,
    required this.blind,
    required this.artwork,
  });
  final GameProject project;
  final TrialDesk desk;
  final bool blind;
  final ImageProvider Function(String) artwork;
  @override
  State<_TrialJournal> createState() => _TrialJournalState();
}

class _TrialJournalState extends State<_TrialJournal> {
  String? opened;
  int? reveal;
  bool trace = false;
  @override
  Widget build(BuildContext context) {
    final c = context.ui,
        l = context.l10n,
        desk = widget.desk,
        p = widget.project;
    final items = desk.all(p.id);
    final trial = opened == null ? null : desk.load(p.id, opened!);
    String when(TrialIndex entry) {
      final time = DateTime.fromMicrosecondsSinceEpoch(entry.updated);
      return '${time.month}/${time.day}  ${time.hour.toString().padLeft(2, "0")}:${time.minute.toString().padLeft(2, "0")}';
    }

    Widget row({
      required String title,
      required String icon,
      required String detail,
      required VoidCallback tap,
      Key? key,
    }) => UiPressable(
      key: key,
      onTap: tap,
      builder: (ctx, over) => Container(
        color: over ? c.hover : Colors.transparent,
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
        child: Row(
          spacing: 13,
          children: [
            UiGlyph(icon, color: c.muted),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    title,
                    style: UiText.sans(
                      13,
                      color: c.ink,
                      weight: FontWeight.w600,
                    ),
                  ),
                  Text(detail, style: UiText.sans(12, color: c.muted)),
                ],
              ),
            ),
            UiGlyph(UiGlyphs.chevronRight, color: c.faint),
          ],
        ),
      ),
    );
    void finish([int? replay]) =>
        Navigator.pop(context, (trial: trial!, replay: replay));
    return StudioDialogFrame(
      width: 580,
      title: trial == null ? l.gwTryPast : l.gwPreviewSession,
      closeTooltip: l.common_close,
      glyph: UiGlyphs.clock,
      subtitle: trial == null
          ? l.gwIndependent
          : '${l.gwPreviewOrigin} ${trial.revision}${trial.revision != p.revision ? "  ·  ${l.gwInspectChanged}" : ""}',
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (items.isEmpty)
              Text(l.gwPreviewEmpty, style: UiText.sans(13, color: c.muted)),
            if (trial == null)
              for (final item in items)
                row(
                  title: when(item),
                  icon: item.issues == 0 ? UiGlyphs.play : UiGlyphs.pin,
                  key: ValueKey('trial-${item.id}'),
                  detail:
                      '${l.gwPreviewOrigin} ${item.revision}   ·   ${l.gwPreviewIssue} ${item.issues}',
                  tap: () => setState(() {
                    opened = item.id;
                    reveal = null;
                    trace = false;
                  }),
                )
            else ...[
              Align(
                alignment: Alignment.centerLeft,
                child: UiBtn(
                  tone: UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => setState(() => opened = null),
                  children: [
                    const UiGlyph(UiGlyphs.arrowLeft),
                    Text(l.gwTryPast),
                  ],
                ),
              ),
              row(
                title: l.gwPreviewTrace,
                detail: trial.sceneOnly
                    ? l.gwInspectScene
                    : widget.blind
                    ? l.gwMaySpoil
                    : trial.scene.name,
                icon: UiGlyphs.list,
                tap: () => setState(() => trace = !trace),
              ),
              if (trace)
                for (final (i, step) in trial.path().indexed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(34, 4, 0, 6),
                    child: Text(
                      '${i + 1}    ${_stepName(trial.game, step.input, l.gwCheckControl)}   ·   ${trial.run.at(step.visit).name}',
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ),
              for (final (i, item) in trial.issues.indexed) ...[
                row(
                  title: '${l.gwPreviewIssue} ${i + 1}',
                  key: ValueKey('issue-$i'),
                  icon: item.passed == true ? UiGlyphs.check : UiGlyphs.pin,
                  detail:
                      '${item.width} × ${item.height}   ·   ${reveal == i ? l.gwConceal : l.gwReveal}',
                  tap: () => setState(() => reveal = reveal == i ? null : i),
                ),
                if (reveal == i) ...[
                  if (item.image case final image?)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox(
                          width: item.width.toDouble(),
                          height: item.height.toDouble(),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image(
                                image: widget.artwork(image),
                                fit: BoxFit.fill,
                              ),
                              Positioned.fromRect(
                                rect: Rect.fromLTRB(
                                  item.width * item.bounds[0],
                                  item.height * item.bounds[1],
                                  item.width * item.bounds[2],
                                  item.height * item.bounds[3],
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: c.goldInk,
                                      width: 3,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      item.note,
                      style: UiText.sans(14, color: c.ink, height: 1.6),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 8,
                    children: [
                      for (final ok in [true, false])
                        UiBtn(
                          tone: item.passed == ok
                              ? UiBtnTone.accent
                              : UiBtnTone.ghost,
                          size: UiBtnSize.small,
                          onTap: trial.owner == TrialOwner.designer
                              ? null
                              : () => setState(() {
                                  item.passed = ok;
                                  desk.save(trial);
                                }),
                          children: [
                            Text(ok ? l.gwTrialFixed : l.gwTrialRetry),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
      actions: trial == null
          ? []
          : [
              if (trial.issues.isEmpty || reveal != null)
                UiBtn(
                  key: ValueKey('replay-${reveal ?? -1}'),
                  tone: UiBtnTone.normal,
                  onTap: p.playable ? () => finish(reveal ?? -1) : null,
                  children: [Text(l.gwReplay)],
                ),
              UiBtn(
                tone: UiBtnTone.solid,
                onTap: () => finish(),
                children: [
                  const UiGlyph(UiGlyphs.play),
                  Text(l.gwContinuePreview),
                ],
              ),
            ],
    );
  }
}
