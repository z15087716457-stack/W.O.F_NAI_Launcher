part of 'agent_thread.dart';

/// Keep translated word order when animating just the changing number.
class _PlannedCount extends StatelessWidget {
  const _PlannedCount(this.text, this.count, this.color);
  final String text;
  final int count;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final digits = count.toString(),
        style = UiText.sans(13, weight: FontWeight.w500, color: color);
    final at = text.indexOf(digits);
    if (at < 0) return Text(text, style: style);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: text.substring(0, at)),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 230),
              transitionBuilder: (child, a) => ClipRect(
                child: FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: const Offset(0, .55),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: a,
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                    child: child,
                  ),
                ),
              ),
              child: Text(
                digits,
                key: ValueKey(count),
                style: UiText.mono(
                  13,
                  color: context.ui.accent,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
          TextSpan(text: text.substring(at + digits.length)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Keep the most recent rows in a clipped viewport. Move existing rows by one
/// track height; the mask stays fixed in viewport coordinates.
class _RecentCalls extends StatelessWidget {
  const _RecentCalls({required this.steps, required this.inspect});
  static const rowH = 27.0, capacity = 3.18;
  static const maxHeight = rowH * capacity;
  final List<AgentStep> steps;
  final void Function(String) inspect;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final n = steps.length.toDouble();
    // The reply owns the height transition. Only move/fade rows inside
    // this fixed window, otherwise each tick also scrolls the whole thread.
    final height = math.min(n * rowH, maxHeight);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: n, end: n),
        duration: Duration(milliseconds: reduce ? 0 : 510),
        curve: Curves.easeInOutCubic,
        builder: (context, position, _) {
          final count = position.clamp(0.0, n);
          final fade = ((count - 2) / 1.1).clamp(0.0, 1.0);
          final offset = math.min(0.0, height - count * rowH);
          final start = (-offset / rowH).floor().clamp(0, steps.length - 1);
          final end = count.ceil().clamp(0, steps.length);
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 1 - fade),
                Colors.white.withValues(alpha: 1 - .83 * fade),
                Colors.white.withValues(alpha: 1 - .26 * fade),
                Colors.white,
              ],
              stops: const [0, .17, .50, .78],
            ).createShader(rect),
            child: SizedBox(
              height: height,
              child: ClipRect(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (steps.length > 1)
                      Positioned(
                        left: 27,
                        top: 10,
                        bottom: 12,
                        width: 1,
                        child: ColoredBox(color: c.border),
                      ),
                    for (int i = start; i < end; i++)
                      Positioned(
                        key: ValueKey(steps[i].id),
                        top: offset + i * rowH,
                        left: 14,
                        right: 0,
                        height: rowH,
                        child: Opacity(
                          opacity: (count - i).clamp(0.0, 1.0),
                          child: _RecentCall(
                            step: steps[i],
                            onTap: () => inspect(steps[i].id),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RecentCall extends StatelessWidget {
  const _RecentCall({required this.step, required this.onTap});
  final AgentStep step;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final active = step.status == AgentStepStatus.running;
    final failed = step.status == AgentStepStatus.failed;
    final waiting = step.status == AgentStepStatus.waitingUser;
    final ink = failed
        ? c.error
        : waiting
        ? c.warn
        : active
        ? c.ink
        : c.muted;
    final label = _callLabel(context.l10n, step.tool);
    final subject = failed
        ? context.l10n.ag_stepFailed
        : step.tool == 'studio_context'
        ? ''
        : step.subject ?? '';
    return MouseRegion(
      key: Key('agent-step-${step.id}'),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(
              width: 27,
              child: Center(
                child: ColoredBox(
                  color: c.page,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: failed
                        ? AgentIcon(AgentGlyphs.alert, color: ink, size: 15)
                        : waiting
                        ? AgentIcon(AgentGlyphs.shield, size: 15, color: ink)
                        : AgentActivityGlyph(
                            _motionKind(step.tool),
                            size: 15,
                            color: active ? c.accent : c.muted,
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(12.5, color: ink),
              ),
            ),
            if (subject.isNotEmpty) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  subject,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style:
                      step.tool.startsWith('tag') || step.tool == 'wiki_query'
                      ? UiText.mono(11.5, color: c.muted)
                      : UiText.sans(12, color: c.muted),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A signal splits, schedules two branches and rejoins at the output.
/// Only this 20-pixel canvas repaints during the loop.
class _PlanningMark extends StatefulWidget {
  const _PlanningMark();
  @override
  State<_PlanningMark> createState() => _PlanningMarkState();
}

class _PlanningMarkState extends State<_PlanningMark>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1980),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _clock.stop();
      _clock.value = .74;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: const Size.square(20),
      painter: _BranchPainter(_clock, context.ui.accent),
    ),
  );
}

class _BranchPainter extends CustomPainter {
  _BranchPainter(this.time, this.ink) : super(repaint: time);
  final Animation<double> time;
  final Color ink;
  static const nodes = [
    Offset(2.8, 10),
    Offset(10, 3.9),
    Offset(10, 16.1),
    Offset(17.2, 10),
  ];
  static final tracks = [
    for (final (i, j) in [(0, 1), (0, 2), (1, 3), (2, 3)])
      (Path()
            ..moveTo(nodes[i].dx, nodes[i].dy)
            ..cubicTo(
              nodes[i].dx + 4.3,
              nodes[i].dy,
              nodes[j].dx - 4.3,
              nodes[j].dy,
              nodes[j].dx,
              nodes[j].dy,
            ))
          .computeMetrics()
          .first,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final brush = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    void point(Offset pt, double r, double opacity) {
      brush
        ..style = PaintingStyle.fill
        ..color = ink.withValues(alpha: opacity);
      canvas.drawCircle(pt, r, brush);
    }

    double progress(double begin, double span) =>
        ((t - begin) / span).clamp(0.0, 1.0);
    final fade = 1 - Curves.easeInOut.transform(progress(.81, .19));
    for (final (i, path) in tracks.indexed) {
      final start = [.04, .18, .34, .47][i];
      final q = Curves.easeInOutCubic.transform(progress(start, .29));
      final a = 1.4, b = path.length - 1.4;
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.18
        ..color = ink.withValues(alpha: .31);
      canvas.drawPath(path.extractPath(a, b), brush);
      if (q > 0) {
        final at = a + (b - a) * q;
        brush
          ..strokeWidth = 1.42
          ..color = ink.withValues(alpha: .8 * fade);
        canvas.drawPath(path.extractPath(a, at), brush);
        if (q < 1) point(path.getTangentForOffset(at)!.position, 1.05, 1);
      }
    }
    for (final (i, pt) in nodes.indexed) {
      final start = [0.0, .26, .39, .66][i];
      final pulse = math.sin(math.pi * progress(start, .25));
      final lit = i == 0 ? 1.0 : progress(start, .09) * fade;
      brush
        ..color = ink.withValues(alpha: .65 + .35 * lit)
        ..strokeWidth = 1.26
        ..style = PaintingStyle.stroke;
      canvas.drawCircle(pt, 1.73 + .32 * pulse, brush);
      point(pt, 1.48 + .54 * pulse, lit);
      point(pt, 3.6, .17 * pulse);
    }
  }

  @override
  bool shouldRepaint(_BranchPainter old) => old.ink != ink || old.time != time;
}
