part of 'writing_studio_view.dart';

class _ContextMicroRing extends StatelessWidget {
  const _ContextMicroRing({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size.square(15),
      painter: _MicroRingPainter(
        fraction: fraction,
        color: color,
        trackColor: trackColor,
      ),
    );
  }
}

class _MicroRingPainter extends CustomPainter {
  const _MicroRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - 2.2) / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = trackColor,
    );
    if (fraction > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MicroRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

extension _WriterContext on _WritingStudioViewState {
  Widget _capacity() {
    final c = context.ui, l = context.l10n, d = widget.data;
    final window = d.writerContextWindow, used = d.writerContextTokens;
    final fraction = window > 0 ? (used / window).clamp(0.0, 1.0) : 0.0;
    const fmt = contextTokens;
    final parts = d.writerRunning ? null : d.draft?.composition;
    final total =
        '${parts?.tokens == null && used > 0 ? '≈' : ''}${fmt(used)}${window > 0 ? ' / ${fmt(window)}' : ''}';
    final gold = WritingArchivistPalette.landscape(c);
    void close() => _mutate(() => _contextAnchor = null);
    return UiPopover(
      anchor: _contextAnchor,
      onDismiss: close,
      child: Builder(
        builder: (ctx) => Tooltip(
          message: '${l.wsContext} · $total',
          child: InkWell(
            key: const Key('writing-context-trigger'),
            customBorder: const CircleBorder(),
            onTap: () {
              final box = ctx.findRenderObject()! as RenderBox;
              final p = box.localToGlobal(Offset(box.size.width / 2 - 148, -8));
              final x = p.dx.clamp(
                12.0,
                math.max(12.0, MediaQuery.sizeOf(ctx).width - 308),
              );
              _mutate(
                () => _contextAnchor = UiPopoverAnchor(
                  Offset(x.toDouble(), p.dy),
                  alignBottom: true,
                ),
              );
            },
            child: SizedBox.square(
              dimension: 32,
              child: Center(
                child: _ContextMicroRing(
                  fraction: fraction,
                  color: gold,
                  trackColor: c.strong,
                ),
              ),
            ),
          ),
        ),
      ),
      builder: (context) {
        final auto = d.desk?.autoCompact ?? true;
        final canToggle = !d.writerRunning && d.desk != null;
        final compact = !d.writerRunning && d.writerTurns.isNotEmpty
            ? widget.actions.onCompactWriter
            : null;
        final groups = <(String, int, Color)>[
          if (parts != null && parts.total > 0 && used > 0) ...[
            (l.wsDialog, parts.dialog, gold),
            (l.wsSources, parts.sources, const Color(0xff86aba1)),
            (l.wsSystem, parts.system, const Color(0xff909db9)),
          ],
        ];

        return UiPopoverSurface(
          key: const Key('writing-context-popover'),
          width: 296,
          radius: 13,
          padding: const EdgeInsets.fromLTRB(15, 14, 15, 9),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(48, _contextAnchor!.point.dy - 44),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiContextUsage(
                    used: used,
                    limit: window,
                    title: l.wsContext,
                    estimated: parts?.tokens == null && used > 0,
                    emptyHint: used == 0 ? l.wsNoData : null,
                    accent: gold,
                    groups: groups,
                  ),
                  if (groups.isNotEmpty) ...[
                    Divider(height: 18, color: c.line),
                    Tooltip(
                      message: l.wsComposition,
                      child: Column(
                        children: [
                          for (final (title, amount, color) in groups)
                            UiContextRow(
                              title,
                              '≈ ${(amount * 100 / parts!.total).toStringAsFixed(0)}%',
                              color: color,
                            ),
                        ],
                      ),
                    ),
                  ],
                  Divider(height: 18, color: c.border),
                  Semantics(
                    toggled: auto,
                    enabled: canToggle,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: canToggle
                          ? () {
                              _mutate(() => d.desk!.autoCompact = !auto);
                              widget.actions.onSaveDesk?.call();
                            }
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.wsAuto,
                                style: UiText.sans(
                                  13,
                                  color: canToggle ? c.ink : c.muted,
                                ),
                              ),
                            ),
                            UiSwitch(
                              key: const Key('writing-auto-compact'),
                              value: auto,
                              width: 30,
                              height: 17,
                              activeColor: gold,
                              thumbColor: auto ? c.bg : c.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Text(
                    auto ? l.wsAutoOn : l.wsAutoOff,
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                  Divider(height: 18, color: c.border),
                  InkWell(
                    key: const Key('writing-compact'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: compact == null
                        ? null
                        : () {
                            close();
                            compact();
                          },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.compress_rounded,
                            size: 16,
                            color: compact == null ? c.faint : c.muted,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              l.wsCompact,
                              style: UiText.sans(
                                13,
                                color: compact == null ? c.faint : c.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
