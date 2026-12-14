part of 'scene_player.dart';

extension _PlayerPause on _ScenePlayerState {
  Future<void> _pauseGame() async {
    if (paused || history) return;
    _update(() => paused = true);
    final node = cursor, visit = run.visit(cursor);
    final title = run.at(node).name;
    final canNote = widget.annotate != null;
    var memo = visit.note;
    var editing = false;
    final next = await showStudioDialog<VoidCallback>(
      context: context,
      builder: (ctx) {
        final l = ctx.l10n, c = ctx.ui;
        final dark = immersive || c.dark;
        final ink = dark ? _paperInk : c.ink;
        final muted = ink.withValues(alpha: .73);
        final line = ink.withValues(alpha: .20);
        final gold = dark ? _goldInk : c.goldInk;
        Widget entry(String glyph, String label, [VoidCallback? action]) =>
            Semantics(
              button: true,
              child: UiPressable(
                onTap: () => Navigator.pop(ctx, action),
                builder: (_, hover) => Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 15,
                  ),
                  decoration: BoxDecoration(
                    color: ink.withValues(alpha: hover ? .105 : .045),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: hover ? gold.withValues(alpha: .62) : line,
                    ),
                  ),
                  child: Row(
                    spacing: 12,
                    children: [
                      UiGlyph(glyph, size: 15, color: gold),
                      Expanded(
                        child: Text(
                          label,
                          style: UiText.sans(
                            13.5,
                            color: ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      UiGlyph(UiGlyphs.chevronRight, size: 12, color: muted),
                    ],
                  ),
                ),
              ),
            );
        const radius = BorderRadius.all(Radius.circular(13));
        return ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              width: 306,
              decoration: BoxDecoration(
                color: dark
                    ? const Color(0xdb0f1418)
                    : c.card.withValues(alpha: .94),
                borderRadius: radius,
                border: Border.all(color: line),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l.gwPlayPause, style: literaryType(24, ink)),
                    const SizedBox(height: 9),
                    Text(
                      [
                        if (run.project.usesTime) gameClock(visit.frame.minute),
                        title.isNotEmpty ? title : run.project.title,
                      ].join('    ·    '),
                      style: UiText.sans(12.5, color: muted, height: 1.45),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 23),
                    entry(UiGlyphs.play, l.gwPlayResume),
                    const SizedBox(height: 10),
                    entry(UiGlyphs.branch, l.gwWorlds, _toggle),
                    const SizedBox(height: 10),
                    entry(UiGlyphs.arrowLeft, l.gwPlayLeave, widget.onExit),
                    if (canNote) ...[
                      const SizedBox(height: 15),
                      StatefulBuilder(
                        builder: (_, update) => editing
                            ? Theme(
                                data: dark ? GeistTheme.dark : GeistTheme.light,
                                child: UiTextInput(
                                  key: const Key('play-memo'),
                                  autofocus: true,
                                  value: memo,
                                  hint: l.gwPlayMemo,
                                  onChanged: (value) => memo = value,
                                  submitOnBlur: false,
                                  onSubmitted: (_) =>
                                      update(() => editing = false),
                                ),
                              )
                            : Tooltip(
                                message: l.gwPlaySafe,
                                child: UiPressable(
                                  key: const Key('play-note'),
                                  onTap: () => update(() => editing = true),
                                  builder: (_, hover) => Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 5,
                                    ),
                                    child: Row(
                                      spacing: 9,
                                      children: [
                                        UiGlyph(
                                          UiGlyphs.pin,
                                          size: 13,
                                          color: memo.trim().isEmpty
                                              ? muted
                                              : gold,
                                        ),
                                        Expanded(
                                          child: Text(
                                            memo.trim().isEmpty
                                                ? l.gwPlayMemo
                                                : memo.trim(),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: UiText.sans(
                                              12,
                                              color: hover ? ink : muted,
                                            ),
                                          ),
                                        ),
                                        UiGlyph(
                                          UiGlyphs.pencil,
                                          size: 12,
                                          color: hover ? gold : muted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (canNote && memo.trim() != visit.note) {
      run = widget.annotate!(run.id, node, memo.trim());
    }
    _update(() => paused = false);
    next?.call();
  }
}
