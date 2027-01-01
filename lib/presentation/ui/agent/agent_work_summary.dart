part of 'agent_thread.dart';

String _turnElapsed(AppLocalizations l, Duration took) {
  final minutes = took.inMinutes;
  final seconds = took.inSeconds.remainder(60);
  final time = switch (took.inSeconds) {
    0 => l.ag_underSecond,
    _ when took.inHours > 0 => l.opusUsage_hoursMinutes(
      took.inHours,
      minutes.remainder(60),
    ),
    _ when minutes == 0 => l.opusUsage_seconds(seconds),
    _ when seconds == 0 => l.ag_elapsedMinutes(minutes),
    _ => '${l.ag_elapsedMinutes(minutes)} ${l.opusUsage_seconds(seconds)}',
  };
  return l.ag_turnTook(time);
}

/// Only real successful calls count. In particular a command is not evidence
/// of a file edit, and a prompt change is not a disk write.
class _WorkSummary {
  _WorkSummary(Iterable<AgentStep> steps) {
    for (final step in steps) {
      if (step.status != AgentStepStatus.done) continue;
      if (step.editedFileKey case final key?) {
        files.add(key);
        continue;
      }
      if (_command(step)) {
        commands++;
        continue;
      }
      switch (step.tool) {
        case 'image_read' when step.images.isNotEmpty:
          images.addAll(step.images.map((img) => img.id));
        case 'tag_query' || 'tag_related':
          tags++;
        case 'wiki_query':
          wiki++;
        case 'prompt_update':
          draft = true;
        default:
          calls[step.tool] = (calls[step.tool] ?? 0) + 1;
      }
    }
  }
  final files = <String>{}, images = <String>{};
  final calls = <String, int>{};
  int commands = 0, tags = 0, wiki = 0;
  bool draft = false;

  List<String> labels(AppLocalizations l) => [
    if (files.isNotEmpty) l.ag_filesEdited(files.length),
    if (commands > 0) l.ag_commandsDone(commands),
    if (draft) l.ag_draftUpdated,
    if (images.isNotEmpty) l.ag_picturesViewed(images.length),
    if (tags > 0) l.ag_tagsSearched(tags),
    if (wiki > 0) l.ag_wikiSearched(wiki),
    for (final entry in calls.entries)
      [
        _callLabel(l, entry.key),
        if (entry.value > 1) l.ag_galleryCalls(entry.value),
      ].join(' · '),
  ];
  AgentActivityKind? get kind => files.isNotEmpty
      ? AgentActivityKind.write
      : commands > 0
      ? AgentActivityKind.run
      : draft
      ? AgentActivityKind.write
      : images.isNotEmpty
      ? AgentActivityKind.image
      : tags > 0
      ? AgentActivityKind.read
      : wiki > 0
      ? AgentActivityKind.book
      : calls.isEmpty
      ? null
      : _motionKind(calls.keys.first);
}

Iterable<AgentStep> _processSteps(List<Object> items) sync* {
  for (final item in items) {
    if (item is AgentStep) yield item;
    if (item is _ToolGroup) yield* item.steps;
  }
}

/// Start at the reply margin. Only reserve icon space for a visible glyph.
/// Break long translations between complete metrics.
class _WorkHeader extends StatelessWidget {
  const _WorkHeader({
    super.key,
    required this.open,
    required this.toggle,
    this.work,
    this.subject,
    this.elapsed,
  });
  final bool open;
  final VoidCallback toggle;
  final _WorkSummary? work;
  final String? subject;
  final Duration? elapsed;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final detail = work?.labels(l) ?? <String>[];
    final parts = elapsed != null
        ? [_turnElapsed(l, elapsed!)]
        : detail.take(2).toList();
    assert(parts.isNotEmpty);
    final kind = elapsed == null ? work?.kind : null;
    final caption = [...parts, ?subject].join('  ·  ');
    final style = UiText.sans(
      12.5,
      color: c.muted,
      weight: FontWeight.w500,
      height: 1.36,
    );
    final header = Semantics(
      container: true,
      button: true,
      expanded: open,
      label: caption,
      excludeSemantics: true,
      onTap: toggle,
      child: _FlatAction(
        onTap: toggle,
        builder: (hot) {
          final ink = hot || open ? c.ink : c.muted;
          return Container(
            constraints: const BoxConstraints(minHeight: 30),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                if (kind != null) ...[
                  AgentActivityIcon(
                    kind: kind,
                    state: AgentActivityState.done,
                    monochrome: true,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      if (subject != null) {
                        return AgentOverflowText(
                          caption,
                          style: style.copyWith(color: ink),
                        );
                      }
                      var multiline = false;
                      if (parts.length > 1) {
                        final measure = TextPainter(
                          text: TextSpan(text: caption, style: style),
                          textDirection: Directionality.of(context),
                          textScaler: MediaQuery.textScalerOf(context),
                          maxLines: 1,
                        )..layout(maxWidth: box.maxWidth);
                        multiline = measure.didExceedMaxLines;
                        measure.dispose();
                      }
                      return Text(
                        multiline ? parts.join('\n') : caption,
                        textAlign: TextAlign.start,
                        style: style.copyWith(color: ink),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox.square(
                  dimension: 16,
                  child: Center(
                    child: AnimatedRotation(
                      turns: open ? .25 : 0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 170),
                      child: AgentIcon(
                        AgentGlyphs.chevronRight,
                        size: 13,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (elapsed != null) {
      final turn = context.findAncestorWidgetOfExactType<_TurnBody>()?.summary;
      if (turn != null) detail.addAll(_turnUsage(l, turn));
    }
    if ((detail.length <= parts.length && elapsed == null) || detail.isEmpty) {
      return header;
    }
    return Tooltip(
      message: detail.join('\n'),
      waitDuration: const Duration(milliseconds: 500),
      child: header,
    );
  }
}

/// Only a completed, uninterrupted prefix may be tucked behind the elapsed
/// time. Visible change cards, approvals, partial logs and errors stay put.
int? _completedPrefix(List<_Seg> segments) {
  // A preview is part of the preceding work only if there is still a
  // final reply to show. Standalone lookup answers and outputs stay put.
  final lastText = segments.lastIndexWhere(
    (s) => s is _OutSeg && s.item is AgentTextBlock,
  );
  final end = segments.lastIndexWhere(
    (s) => s is _CodeSeg || s is _ProcSeg || s is _OutSeg && s.intermediate,
  );
  if (end < 0) return null;
  for (final seg in segments.take(end + 1)) {
    switch (seg) {
      case _OutSeg(
        intermediate: true,
        item: _ReadGroup(:final steps) || _LookupGroup(:final steps),
      ):
        if (end >= lastText || !steps.every(_settled)) return null;
      case _OutSeg(:final item):
        if (item is! AgentTextBlock || end >= lastText) return null;
      case _CodeSeg():
        if (seg.active ||
            seg.scripts.any(
              (s) =>
                  s.incomplete ||
                  s.cancelled ||
                  s.status != AgentStepStatus.done,
            ) ||
            seg.steps.any((s) => s.status != AgentStepStatus.done)) {
          return null;
        }
      case _ProcSeg(:final items):
        if (!items.every(_settled)) return null;
    }
  }
  return end;
}

/// Retain the same keyed child list through the live → completed transition.
/// In particular don't move a reader who is inspecting a call mid-stream.
class _TurnBody extends StatefulWidget {
  const _TurnBody({
    super.key,
    required this.children,
    required this.end,
    required this.summary,
    required this.live,
    required this.afterText,
  });
  final bool live;
  final int? afterText;
  final AgentTurnSummary? summary;
  final List<Widget> children;
  final int? end;
  @override
  State<_TurnBody> createState() => _TurnBodyState();
}

class _TurnBodyState extends State<_TurnBody>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 160);
  AnimationController? _resize;
  bool _folding = false;
  bool expanded = false;
  final _inspected = <Object>{};
  void inspect(Object stage, bool opened) {
    if (opened) {
      _inspected.add(stage);
    } else {
      _inspected.remove(stage);
    }
  }

  bool _headerBelow = false;

  @override
  void dispose() {
    _resize?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_TurnBody old) {
    super.didUpdateWidget(old);
    if (widget.end == null) {
      _folding = false;
      expanded = false;
      _headerBelow = false;
    } else if (old.end == null) {
      // Inserting a header above a currently inspected step would shift it.
      expanded =
          _inspected.isNotEmpty || !AgentAppearScope.followsLatest(context);
      _headerBelow = expanded;
      _folding =
          old.live && !expanded && !MediaQuery.disableAnimationsOf(context);
    }
  }

  // Keep the outgoing steps visible in the space above the answer while
  // it closes. They no longer contribute to the new layout or accept taps.
  Widget _fold(Widget header, int end) {
    final outgoing = IgnorePointer(
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: widget.children.take(end + 1).toList(),
        ),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: _duration,
      curve: Curves.easeOut,
      onEnd: () => setState(() => _folding = false),
      builder: (_, t, _) => Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Opacity(opacity: math.max(0, 1 - 2 * t), child: outgoing),
          ),
          // The last tool and the time label share the same baseline.
          Opacity(opacity: math.max(0, 2 * t - 1), child: header),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final end = widget.end;
    final header = _WorkHeader(
      key: const Key('agent-turn-elapsed'),
      elapsed: widget.summary?.took,
      open: expanded,
      toggle: () {
        _preserveReadingPosition(context, opening: !expanded);
        setState(() {
          _folding = false;
          expanded = !expanded;
          _headerBelow = false;
        });
      },
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (end == null)
          ...widget.children
        else ...[
          if (!_headerBelow) _folding ? _fold(header, end) : header,
          if (expanded && !_headerBelow) const SizedBox(height: 8),
          if (expanded) ...widget.children.take(end + 1),
          if (_headerBelow)
            Padding(padding: const EdgeInsets.only(top: 10), child: header),
          ...widget.children.skip(end + 1),
        ],
      ],
    );
    if (!widget.live && _resize == null) return body;
    final follow = AgentAppearScope.followsLatest(context);
    final thread = context.findAncestorStateOfType<_AgentThreadState>();
    final scroll = thread?._scroll;
    final automatic =
        _inspected.isEmpty && !expanded && !(thread?._holdingPosition ?? false);
    return ClipRect(
      child: _ReplyExtent(
        controller: _resize ??= AnimationController(
          vsync: this,
          duration: _duration,
        ),
        afterText: widget.afterText,
        extentBefore:
            scroll != null &&
                scroll.hasClients &&
                scroll.position.hasContentDimensions
            ? scroll.position.extentBefore
            : 0,
        reserve: widget.live && automatic,
        live: widget.live,
        animate:
            follow &&
            automatic &&
            !MediaQuery.disableAnimationsOf(context) &&
            (thread?._canTrackLayout() ?? true),
        child: body,
      ),
    );
  }
}

/// One extent for the entire streamed reply. Size changes from the same
/// snapshot (preview leaving, text arriving, toolbar appearing) are measured
/// together. Local disclosures and the preview's own animation lay out normally.
class _ReplyExtent extends SingleChildRenderObjectWidget {
  const _ReplyExtent({
    required this.controller,
    required this.live,
    required this.animate,
    required this.reserve,
    required this.extentBefore,
    required this.afterText,
    required super.child,
  });
  final AnimationController controller;
  final bool live, animate, reserve;
  final double extentBefore;
  final int? afterText;

  @override
  _RenderReplyExtent createRenderObject(BuildContext context) =>
      _RenderReplyExtent(controller)..update(this);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReplyExtent renderObject,
  ) {
    renderObject.update(this);
  }
}

class _RenderReplyExtent extends RenderShiftedBox {
  _RenderReplyExtent(this.controller) : super(null);

  final AnimationController controller;
  bool _live = false, _animate = false, _reserve = false;
  int? _afterText;
  double? _textTop;
  double _startShift = 0;
  double _extentBefore = 0;
  bool _finishing = false;
  bool _snapshot = false;
  double _start = 0, _target = 0;
  Size? _measured;

  void update(_ReplyExtent widget) {
    _finishing = _live && !widget.live;
    if (_finishing) _extentBefore = widget.extentBefore;
    _live = widget.live;
    _animate = widget.animate;
    _reserve = widget.reserve;
    _afterText = widget.afterText;
    _snapshot = true;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    controller.addListener(_tick);
  }

  @override
  void detach() {
    controller.removeListener(_tick);
    super.detach();
  }

  void _tick() {
    // forward(from: 0) also notifies synchronously during layout.
    if (controller.value > 0) markNeedsLayout();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child!.getDryLayout(constraints);

  // The toolbar and result cards remain after the text, even when an
  // arbitrary number of preceding sections collapse into the elapsed row.
  double? _answerTop(RenderFlex column) {
    final count = _afterText;
    if (count == null) return null;
    var section = column.lastChild;
    for (var i = 0; section != null && i < count; i++) {
      section = column.childBefore(section);
    }
    return (section?.parentData as BoxParentData?)?.offset.dy;
  }

  double get _progress => Curves.easeOut.transform(controller.value);
  double get _height => _start + (_target - _start) * _progress;

  double get _shift {
    if (_startShift == 0) return 0;
    final t = _progress;
    final shrink = _start - _target;
    // If the turn becomes shorter than the viewport, scrolling stops at
    // the top before the fold finishes. Distribute the remaining movement
    // over the full transition so the answer does not reverse direction.
    final clamped = shrink > _extentBefore
        ? math.min(shrink * t, _extentBefore) - _extentBefore * t
        : 0.0;
    return math.max(0, _startShift * (1 - t) - clamped);
  }

  @override
  void performLayout() {
    final box = child! as RenderFlex;
    box.layout(constraints, parentUsesSize: true);
    final next = box.size;
    final previous = _measured;
    final changed = next != previous;
    if (changed || _snapshot) {
      final top = _answerTop(box);
      final keep = _snapshot && previous?.width == next.width;
      // Keep space for the disappearing preview even when the user is just
      // a few pixels above the bottom. Otherwise the viewport clamps upward.
      final target = keep && _reserve
          ? _target.clamp(next.height, next.height + _RecentCalls.maxHeight)
          : next.height;
      final shift = _finishing && top != null && _textTop != null
          ? math.max(0.0, _textTop! - top)
          : 0.0;
      if (!_animate || !keep) {
        controller.stop();
        _start = _target = target;
        _startShift = 0;
      } else if (_target != target || shift > 0) {
        _start = _height;
        _startShift = shift;
        _target = target;
        controller.forward(from: 0);
      }
      _textTop = top;
    }
    _finishing = false;
    _snapshot = false;
    _measured = next;
    size = constraints.constrain(Size(next.width, _height));
    (box.parentData! as BoxParentData).offset = Offset(0, _shift);
  }
}
