part of 'agent_thread.dart';

/// One disclosure for consecutive calls, including streaming transitions.
/// Never merge through a visible answer, approval, change or output.
final class _CodeSeg extends _Seg {
  _CodeSeg(this.id, this.resultsOutside);
  final String id;
  final bool resultsOutside;
  final blocks = <AgentBlock>[];
  final steps = <AgentStep>[];
  final scripts = <AgentCodeMode>[];

  void append(AgentBlock block) {
    blocks.add(block);
    if (block is! AgentStepsBlock) return;
    steps.addAll(block.steps);
    if (block.codeMode case final code?) scripts.add(code);
  }

  AgentCodeMode? get current =>
      scripts.where((s) => s.active).lastOrNull ??
      blocks.whereType<AgentStepsBlock>().lastOrNull?.codeMode;
  String? get liveThought => switch (blocks.lastOrNull) {
    AgentThinkingBlock(live: true, :final text) => text,
    _ => null,
  };
  bool get canContinue =>
      liveThought == null &&
      (steps.isNotEmpty || scripts.isNotEmpty) &&
      steps.every((s) => s.status == AgentStepStatus.done) &&
      scripts.every((s) => s.status == AgentStepStatus.done && !s.cancelled);
  bool get active =>
      liveThought != null ||
      scripts.any((s) => s.active) ||
      steps.any(
        (s) =>
            s.status == AgentStepStatus.running ||
            s.status == AgentStepStatus.waitingUser,
      );
}

bool _command(AgentStep step) =>
    step.tool == 'bash' || step.tool == 'powershell';

/// A read-only search is a result in its own right. While streaming we
/// don't yet know whether a draft edit or another deliverable will follow.
bool _lookupAnswer(List<AgentBlock> blocks) {
  for (final block in blocks) {
    if (block is AgentTextBlock || block is AgentThinkingBlock) continue;
    if (block is! AgentStepsBlock || block.codeMode?.active == true) {
      return false;
    }
    for (final s in block.steps) {
      if (s.lookup == null &&
          s.tags.isEmpty &&
          s.tool != 'studio_context' &&
          s.tool != 'image_read') {
        return false;
      }
    }
  }
  return true;
}

String _callLabel(AppLocalizations l, String tool) => switch (tool) {
  'studio_context' => l.ag_checkDraft,
  'image_read' => l.ag_readRefs,
  'tag_query' => l.ag_findTags,
  'wiki_query' => l.ag_findWiki,
  'prompt_update' => l.ag_editDraft,
  _ => agentToolLabel(l, tool),
};

AgentActivityKind _motionKind(String tool) => switch (tool) {
  'studio_context' => AgentActivityKind.prepare,
  'tag_related' => AgentActivityKind.layers,
  'wiki_query' => AgentActivityKind.book,
  'block_query' => AgentActivityKind.folder,
  _ => agentActivityKind(tool),
};

class _Disclosure extends StatelessWidget {
  const _Disclosure({
    super.key,
    required this.text,
    required this.open,
    required this.onTap,
    this.icon,
    this.highlight = false,
    this.live = false,
    this.error = false,
  });
  final String text;
  final String? icon;
  final bool open, highlight, live, error;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final ink = error
        ? c.error
        : highlight
        ? c.accent
        : c.muted;
    return Semantics(
      button: onTap != null,
      expanded: onTap == null ? null : open,
      child: MouseRegion(
        cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap == null
              ? null
              : () {
                  _preserveReadingPosition(context, opening: !open);
                  onTap!();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                if (icon != null) AgentIcon(icon!, size: 14, color: ink),
                Flexible(
                  child: AgentShimmer(
                    enabled: live,
                    child: Text(
                      text,
                      style: UiText.sans(
                        12,
                        color: ink,
                        weight: highlight ? FontWeight.w500 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
                if (onTap != null)
                  AgentIcon(
                    open ? AgentGlyphs.chevron : AgentGlyphs.chevronRight,
                    size: 12,
                    color: c.faint,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CodeTimeline extends StatefulWidget {
  const _CodeTimeline({
    super.key,
    required this.segment,
    required this.awaitingModel,
    this.elapsed,
  });
  final Duration? elapsed;
  final _CodeSeg segment;
  final bool awaitingModel;
  @override
  State<_CodeTimeline> createState() => _CodeTimelineState();
}

class _CodeTimelineState extends State<_CodeTimeline> {
  bool full = false, hover = false;
  // Only explicit opens pin a row outside the 16-entry window. A bounded
  // result preview can be visible by default without pinning every lookup.
  final opened = <String>{};
  final _collapsedPreviews = <String>{};
  final _scripts = <String>{};
  bool _showAll = false;
  bool _restored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    final turn = context
        .getInheritedWidgetOfExactType<AgentTurnNavigationScope>();
    final nav = AgentNavigationScope.of(context);
    if (turn != null && nav != null && nav.openThoughts.isNotEmpty) {
      full = widget.segment.blocks.whereType<AgentThinkingBlock>().any(
        (b) =>
            nav.openThoughts.containsKey((turn.turnId, turn.blocks.indexOf(b))),
      );
    }
  }

  ({bool open, VoidCallback toggle}) _disclosure(
    Iterable<String> keys, {
    bool preview = false,
  }) {
    final open =
        keys.any(opened.contains) ||
        (preview && !_collapsedPreviews.contains(keys.first));
    return (
      open: open,
      toggle: () {
        _preserveReadingPosition(context, opening: !open);
        setState(() {
          if (open) {
            opened.removeAll(keys);
            if (preview) _collapsedPreviews.add(keys.first);
          } else {
            _collapsedPreviews.remove(keys.first);
            opened.add(keys.first);
          }
        });
      },
    );
  }

  Iterable<Widget> _log(BuildContext context, {AgentStep? direct}) sync* {
    final seg = widget.segment, l = context.l10n, c = context.ui;
    final entries = <Object>[];
    final mixed = seg.steps.any((s) => !_command(s));
    for (final b in seg.blocks) {
      if (b is AgentThinkingBlock) entries.add(b);
      if (b is! AgentStepsBlock) continue;
      final code = b.codeMode;
      entries.addAll(_bundles(b.steps, groupCommands: mixed));
      if (code != null) entries.add(code);
    }
    // A very long session should not instantiate hundreds of widgets. Keep
    // the reader's open groups and any errors outside the rolling window.
    final rows = <Object>[];
    for (final (i, e) in entries.indexed) {
      if (_showAll ||
          i >= entries.length - 16 ||
          switch (e) {
            _LookupGroup() => e.steps.any(
              (s) =>
                  opened.contains(s.id) || s.status == AgentStepStatus.failed,
            ),
            _CommandBatch() => e.steps.any(
              (s) => opened.contains(s.id) || s.status != AgentStepStatus.done,
            ),
            _ReadGroup() => e.steps.any((s) => opened.contains(s.id)),
            AgentCodeMode() =>
              _scripts.contains(e.id) ||
                  e.incomplete ||
                  e.status == AgentStepStatus.failed,
            AgentStep() =>
              e == direct ||
                  opened.contains(e.id) ||
                  e.status != AgentStepStatus.done,
            AgentThinkingBlock() => e.live || _reading(context, e),
            _ => false,
          }) {
        rows.add(e);
      }
    }
    if (rows.length < entries.length || _showAll) {
      yield Align(
        alignment: Alignment.centerLeft,
        child: _Disclosure(
          text: _showAll
              ? l.ag_stepsCollapse
              : l.ag_stepsMore(entries.length - rows.length),
          open: _showAll,
          onTap: () => setState(() => _showAll = !_showAll),
        ),
      );
    }
    for (final item in rows) {
      if (item is AgentThinkingBlock) {
        yield Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 9, 0),
              child: AgentActivityGlyph(
                AgentActivityKind.think,
                size: 16,
                color: c.muted,
              ),
            ),
            Expanded(child: AgentThinking.timeline(block: item)),
          ],
        );
      } else if (item is AgentCodeMode) {
        if (item.incomplete) {
          yield Text(
            l.ag_codeIncomplete,
            style: UiText.sans(12, color: c.warn),
          );
        }
        if (item.errorText.isNotEmpty) {
          yield SelectableText(
            item.errorText,
            style: UiText.mono(12, color: c.error),
            maxLines: 6,
          );
        }
        if (item.writing || (item.active && seg.steps.isEmpty)) {
          for (final name in item.planned) {
            yield _StepRow(
              dot: AgentActivityGlyph(
                _motionKind(name),
                size: 15,
                color: c.muted,
              ),
              label: _callLabel(l, name),
              muted: true,
            );
          }
        }
        if (item.source.isNotEmpty) {
          final open = _scripts.contains(item.id);
          yield Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _Disclosure(
                key: ValueKey('agent-code-source-${item.id}'),
                icon: AgentGlyphs.terminal,
                text: l.ag_codeScript,
                error: item.errorText.isNotEmpty,
                highlight: open,
                open: open,
                onTap: () => setState(() {
                  if (!_scripts.add(item.id)) _scripts.remove(item.id);
                }),
              ),
            ),
          );
          if (open) {
            yield ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 224),
              child: SingleChildScrollView(
                primary: false,
                reverse: item.writing,
                child: AgentCodeBlock(text: item.source, language: 'js'),
              ),
            );
          }
        }
      } else if (item is AgentStep && item == direct) {
        yield _StepDetail(step: item, showTool: true);
      } else if (item is AgentStep) {
        final row = item;
        final (:open, :toggle) = _disclosure([row.id]);
        yield AgentStepRow(
          key: ValueKey(row.id),
          step: row,
          shortLabel: true,
          compact: true,
          open: open,
          onTap: toggle,
        );
        if (open) yield _StepDetail(step: row, showTool: true);
      } else if (item is _CommandBatch) {
        final ids = item.steps.map((s) => s.id);
        final (:open, :toggle) = _disclosure(ids);
        final failed = item.steps.any(
          (s) => s.status == AgentStepStatus.failed,
        );
        final running = item.steps.any(
          (s) => s.status == AgentStepStatus.running,
        );
        final waiting = item.steps.any(
          (s) => s.status == AgentStepStatus.waitingUser,
        );
        yield _InlineGroup(
          key: ValueKey('commands-${ids.first}'),
          title: waiting
              ? l.ag_waitingYou
              : running
              ? l.ag_commandsLive(item.steps.length)
              : failed
              ? l.ag_processFailed
              : l.ag_commandsDone(item.steps.length),
          kind: AgentActivityKind.run,
          info: '',
          open: open,
          failed: failed,
          running: running,
          toggle: toggle,
          child: _RawSteps(item.steps, plain: true),
        );
      } else if (item is _LookupGroup) {
        final first = item.first;
        final ids = item.steps.map((s) => s.id);
        // A read-only answer already renders its results outside the process.
        // The nested row then contains only unbounded raw calls.
        final (:open, :toggle) = _disclosure(ids, preview: !seg.resultsOutside);
        final total =
            item.hits.length +
            item.steps.fold<int>(
              0,
              (n, s) => n + (s.lookup?.documents.length ?? 0),
            );
        final failed = item.steps.any(
          (s) => s.status == AgentStepStatus.failed,
        );
        yield _InlineGroup(
          key: ValueKey(first.id),
          title: _callLabel(l, first.tool),
          kind: _motionKind(first.tool),
          info: [
            if (item.steps.length > 1) l.ag_lookupCalls(item.steps.length),
            if (failed) l.ag_stepFailed else l.ag_lookupCount(total),
          ].join(' · '),
          failed: failed,
          open: open,
          toggle: toggle,
          child: seg.resultsOutside
              ? _RawSteps(item.steps, plain: true)
              : _LookupCard(group: item, inline: true),
        );
      } else if (item is _ReadGroup) {
        final ids = item.steps.map((s) => s.id);
        final (:open, :toggle) = _disclosure(ids, preview: true);
        yield _InlineGroup(
          key: ValueKey(ids.first),
          title: l.ag_readRefs,
          kind: AgentActivityKind.image,
          info: l.online_countImages(item.images.length),
          open: open,
          toggle: toggle,
          child: _ReadGroupView(group: item, inline: true),
        );
      }
    }
  }

  bool _reading(BuildContext context, AgentThinkingBlock thought) {
    final turn = context
        .getInheritedWidgetOfExactType<AgentTurnNavigationScope>();
    return turn != null &&
        AgentNavigationScope.of(context)?.openThoughts.containsKey((
              turn.turnId,
              turn.blocks.indexOf(thought),
            )) ==
            true;
  }

  void toggle([String? row]) {
    context.findAncestorStateOfType<_TurnBodyState>()?.inspect(
      widget.segment.id,
      !full,
    );
    _preserveReadingPosition(context, opening: !full);
    setState(() {
      full = !full;
      if (full && row != null) opened.add(row);
    });
  }

  @override
  Widget build(BuildContext context) {
    final seg = widget.segment;
    final code = seg.current;
    final steps = seg.steps;
    final c = context.ui, l = context.l10n;
    final current =
        steps.where((s) => s.status == AgentStepStatus.running).lastOrNull ??
        steps.lastOrNull;
    final stopped =
        code?.cancelled == true ||
        current?.failureCode == 'cancelled' && code == null;
    final waiting =
        code?.status == AgentStepStatus.waitingUser ||
        steps.any((s) => s.status == AgentStepStatus.waitingUser);
    final failed =
        !stopped &&
        !seg.active &&
        (seg.scripts.any((s) => s.status == AgentStepStatus.failed) ||
            steps.any((s) => s.status == AgentStepStatus.failed));
    final live = (seg.active || widget.awaitingModel) && !waiting;
    final settled = !live && !stopped && !waiting && !failed;
    // A single script already has its own source disclosure. Multiple
    // scripts without reported calls still form one inspection point.
    if (settled && widget.elapsed == null && steps.isEmpty) {
      final grouped = seg.blocks.length > 1;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (grouped)
            _Disclosure(
              key: ValueKey('agent-code-${seg.id}'),
              icon: AgentGlyphs.terminal,
              text: seg.scripts.any((s) => s.incomplete)
                  ? l.ag_codeIncomplete
                  : l.ag_codeScript,
              open: full,
              onTap: toggle,
            ),
          if (!grouped || full) ..._log(context),
        ],
      );
    }
    final work = settled ? _WorkSummary(steps) : null;
    // A lone ordinary call is its own disclosure. Keep a detail the reader
    // opened during streaming mounted in the original timeline.
    final direct =
        widget.elapsed == null &&
            steps.length == 1 &&
            work?.calls.isNotEmpty == true &&
            steps.single.lookup == null &&
            steps.single.tags.isEmpty &&
            !opened.contains(steps.single.id)
        ? steps.single
        : null;
    final thought = seg.liveThought;
    final thinking = thought != null || widget.awaitingModel;
    final writing = !thinking && code?.writing == true && live;
    final count = code?.identified ?? 0;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final commands = steps.where(_command).length;
    final allCommands = commands > 0 && commands == steps.length;
    final consecutive = allCommands
        ? commands
        : steps.reversed.takeWhile(_command).length;
    final terminal =
        !thinking &&
        !writing &&
        commands > 0 &&
        (live
            ? consecutive > 0 &&
                  current?.status == AgentStepStatus.running &&
                  _command(current!)
            : allCommands);
    final running =
        current != null && current.status == AgentStepStatus.running;
    final status = stopped
        ? l.ag_codeStopped
        : failed
        ? l.ag_processFailed
        : waiting
        ? l.ag_waitingYou
        : thinking && full
        ? l.ag_hideProcess
        : thinking
        ? [
            l.ag_thinkingLive,
            if (thought != null && thought.isNotEmpty)
              l.ag_thoughtChars(thought.runes.length),
          ].join(' · ')
        : writing
        ? (count > 0 ? l.ag_codeIdentified(count) : l.ag_codeWriting)
        : terminal
        ? (live ? l.ag_commandsLive(consecutive) : l.ag_commandsDone(commands))
        : running
        ? l.ag_codeActive(_callLabel(l, current.tool))
        : l.ag_codeRunning;
    // Streaming digits update in place without restarting the star or fading
    // the old count over the next one.
    final statusKey = thinking ? l.ag_thinkingLive : status;
    final color = failed
        ? c.error
        : waiting
        ? c.warn
        : live || hover
        ? c.ink
        : c.muted;
    final Widget glyph = stopped
        ? AgentIcon(AgentGlyphs.stop, size: 16, color: c.muted)
        : failed
        ? AgentIcon(AgentGlyphs.alert, size: 15, color: c.error)
        : waiting
        ? const AgentActivityIcon(
            kind: AgentActivityKind.ask,
            state: AgentActivityState.waiting,
          )
        : writing
        ? const _PlanningMark()
        : terminal
        ? AgentActivityIcon(
            kind: AgentActivityKind.run,
            state: live ? AgentActivityState.running : AgentActivityState.done,
            monochrome: true,
          )
        : !live
        ? AgentIcon(AgentGlyphs.check, size: 16, color: color)
        : AgentActivityIcon(
            kind: thinking
                ? AgentActivityKind.think
                : running
                ? _motionKind(current.tool)
                : AgentActivityKind.flow,
            state: AgentActivityState.running,
          );
    // Changes to the headline must not unmount the scrolling preview.
    // A running command-only batch still uses its compact terminal line.
    final isPeek =
        !full &&
        steps.isNotEmpty &&
        !(allCommands && terminal) &&
        (live || failed || waiting);
    final head = settled
        ? _WorkHeader(
            key: ValueKey('agent-code-${seg.id}'),
            work: work,
            subject: direct?.subject,
            elapsed: widget.elapsed,
            open: full,
            toggle: toggle,
          )
        : Semantics(
            key: ValueKey("agent-code-${seg.id}"),
            container: true,
            button: true,
            expanded: full,
            label: status,
            excludeSemantics: true,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => hover = true),
              onExit: (_) => setState(() => hover = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => toggle(),
                child: SizedBox(
                  height: 30,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: Duration(milliseconds: reduce ? 0 : 190),
                            child: KeyedSubtree(
                              key: ValueKey(
                                writing
                                    ? 'plan'
                                    : terminal && live
                                    ? 'commands'
                                    : statusKey,
                              ),
                              child: glyph,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: AgentShimmer(
                          enabled: live && !writing,
                          child: AnimatedSwitcher(
                            duration: Duration(milliseconds: reduce ? 0 : 175),
                            layoutBuilder: (child, old) => Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                for (final w in old)
                                  Positioned.fill(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: w,
                                    ),
                                  ),
                                ?child,
                              ],
                            ),
                            child: writing && count > 0
                                ? _PlannedCount(status, count, color)
                                : Text(
                                    status,
                                    key: ValueKey(statusKey),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      13,
                                      color: color,
                                      weight: live
                                          ? FontWeight.w500
                                          : FontWeight.w400,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      AnimatedRotation(
                        turns: full ? .25 : 0,
                        duration: Duration(milliseconds: reduce ? 0 : 190),
                        curve: Curves.easeOutCubic,
                        child: AgentIcon(
                          AgentGlyphs.chevronRight,
                          size: 13,
                          color: hover ? c.ink : c.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
    final body = full
        ? Padding(
            padding: EdgeInsets.only(
              left: direct == null ? 15 : 0,
              top: 3,
              bottom: 4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [..._log(context, direct: direct)],
            ),
          )
        : isPeek
        ? _RecentCalls(steps: steps, inspect: toggle)
        : const SizedBox(width: double.infinity);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        if (!full || reduce)
          body
        else
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: body,
            builder: (context, v, child) => Opacity(
              opacity: v,
              child: Transform.translate(
                offset: Offset(0, 4 * (1 - v)),
                child: child,
              ),
            ),
          ),
      ],
    );
  }
}
