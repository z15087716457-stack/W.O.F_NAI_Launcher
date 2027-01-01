part of 'agent_thread.dart';

class _FlatAction extends StatefulWidget {
  const _FlatAction({
    super.key,
    required this.onTap,
    required this.builder,
    this.label,
  });
  final VoidCallback onTap;
  final String? label;
  final Widget Function(bool) builder;
  @override
  State<_FlatAction> createState() => _FlatActionState();
}

class _FlatActionState extends State<_FlatAction> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: widget.builder(hover),
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction(this.icon, this.label, this.fire, {super.key});
  final String icon, label;
  final VoidCallback fire;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return _FlatAction(
      onTap: fire,
      builder: (hot) {
        final ink = hot ? c.accent : c.muted;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              AgentIcon(icon, size: 14, color: ink),
              Text(label, style: UiText.sans(11.5, color: ink)),
            ],
          ),
        );
      },
    );
  }
}

final class _CommandBatch {
  final steps = <AgentStep>[];
}

List<Object> _bundles(List<AgentStep> steps, {required bool groupCommands}) {
  final groups = <Object>[];
  for (final row in steps) {
    final last = groups.lastOrNull;
    if (groupCommands && _command(row)) {
      if (last is _CommandBatch) {
        last.steps.add(row);
      } else {
        groups.add(_CommandBatch()..steps.add(row));
      }
    } else if (row.lookup != null || row.tags.isNotEmpty) {
      if (last is _LookupGroup && last.accepts(row)) {
        last.steps.add(row);
      } else {
        groups.add(_LookupGroup(row));
      }
    } else if (row.images.isNotEmpty && row.tool == 'image_read') {
      if (last is _ReadGroup &&
          last.mergeable &&
          row.status == AgentStepStatus.done) {
        last.steps.add(row);
      } else {
        groups.add(_ReadGroup(row));
      }
    } else {
      groups.add(row);
    }
  }
  return groups;
}

class _InlineGroup extends StatelessWidget {
  const _InlineGroup({
    super.key,
    required this.title,
    this.failed = false,
    this.running = false,
    required this.kind,
    required this.info,
    required this.open,
    required this.toggle,
    required this.child,
  });
  final String title, info;
  final AgentActivityKind kind;
  final bool open, failed, running;
  final VoidCallback toggle;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FlatAction(
          onTap: toggle,
          builder: (hot) => Container(
            height: 31,
            decoration: BoxDecoration(
              color: hot ? c.hover : null,
              borderRadius: BorderRadius.circular(6),
            ),
            padding: const EdgeInsets.only(left: 6, right: 6),
            child: Row(
              spacing: 8,
              children: [
                running
                    ? const AgentActivityIcon(
                        kind: AgentActivityKind.run,
                        state: AgentActivityState.running,
                        monochrome: true,
                      )
                    : failed
                    ? AgentIcon(AgentGlyphs.alert, size: 16, color: c.error)
                    : AgentActivityGlyph(
                        kind,
                        size: 16,
                        color: open ? c.ink : c.muted,
                      ),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12.5,
                      color: c.ink,
                      weight: open ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (info.isNotEmpty)
                  Expanded(
                    child: AgentOverflowText(
                      info,
                      textAlign: TextAlign.right,
                      style: UiText.sans(
                        11.5,
                        color: failed ? c.error : c.muted,
                      ),
                    ),
                  ),
                AnimatedRotation(
                  turns: open ? .25 : 0,
                  duration: const Duration(milliseconds: 170),
                  child: AgentIcon(
                    AgentGlyphs.chevronRight,
                    size: 13,
                    color: c.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (open)
          Container(
            margin: const EdgeInsets.only(left: 13, top: 1, bottom: 9),
            padding: const EdgeInsets.only(
              left: 15,
              top: 2,
              bottom: 1,
              right: 5,
            ),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: c.border)),
            ),
            child: child,
          ),
      ],
    );
  }
}

class _RawSteps extends StatefulWidget {
  const _RawSteps(this.steps, {this.plain = false});
  final bool plain;
  final List<AgentStep> steps;
  @override
  State<_RawSteps> createState() => _RawStepsState();
}

class _RawStepsState extends State<_RawSteps> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (!widget.plain &&
        !widget.steps.any((s) => s.hasArguments || s.hasResult)) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.plain)
          Align(
            alignment: Alignment.centerLeft,
            child: _Disclosure(
              icon: AgentGlyphs.terminal,
              text: context.l10n.ag_toolDetails,
              open: open,
              onTap: () => setState(() => open = !open),
            ),
          ),
        if (open || widget.plain)
          for (final row in widget.steps) ...[
            if (row.subject != null)
              Text(row.subject!, style: UiText.mono(11.5, color: c.muted)),
            _StepDetail(step: row),
          ],
      ],
    );
  }
}
