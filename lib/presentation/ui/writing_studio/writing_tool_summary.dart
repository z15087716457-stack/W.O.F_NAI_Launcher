import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../kit/ui_colors.dart';
import '../agent/agent_activity.dart';
import '../agent/agent_contract.dart' show AgentWorkRole;
import '../agent/agent_glyphs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import '../text_studio/text_studio_markdown.dart';

String writingToolLabel(AppLocalizations l, String name) => switch (name) {
  'novel_status' => l.wsToolStatus,
  'novel_toc' => l.wsToolToc,
  'novel_prep' => l.wsToolPrep,
  'novel_read_lines' => l.wsToolRead,
  'novel_search' => l.wsToolSearch,
  'novel_check' => l.wsToolCheck,
  'novel_index_write' => l.wsToolIndex,
  'novel_index_patch' => l.wsToolPatch,
  'novel_write_file' => l.wsToolWrite,
  'novel_edit_lines' => l.wsToolEdit,
  'novel_workspace_organize' => l.wsToolOrganize,
  'novel_export' => l.wsToolExport,
  'novel_archivist' => l.wsToolAsk,
  'novel_audit_parallel' => l.wsToolAudit,
  'read' => l.ag_tool_read,
  'write' => l.ag_tool_write,
  'edit' => l.ag_tool_edit,
  'bash' => l.ag_tool_bash,
  'codemode' => 'CodeMode',
  _ => name,
};

AgentActivityKind _kind(String tool) => switch (tool) {
  'novel_status' => AgentActivityKind.book,
  'novel_toc' => AgentActivityKind.folder,
  'novel_prep' => AgentActivityKind.prepare,
  'novel_write_file' ||
  'novel_edit_lines' ||
  'novel_export' => AgentActivityKind.write,
  'novel_workspace_organize' => AgentActivityKind.folder,
  _ => agentActivityKind(tool),
};

String _failure(AppLocalizations l, String e) {
  if (e.contains('file_not_found') || e.contains('ENOENT')) {
    return l.gallery_fileMissing;
  }
  final field = RegExp(r'([a-zA-Z_]+): unknown field').firstMatch(e);
  if (field != null) return l.wsBadArg(field[1]!);
  return e.trim().isEmpty ? l.ag_stepFailed : e.trim().split('\n').first;
}

class WritingProcessTimeline extends StatefulWidget {
  const WritingProcessTimeline({
    super.key,
    required this.turn,
    required this.onJump,
    required this.onOpenArchivist,
    this.onRetry,
    this.retryProgress,
    this.onRetryNow,
  });
  final WritingChatTurn turn;
  final ValueChanged<WritingLocationRef> onJump;
  final VoidCallback onOpenArchivist;
  final ValueChanged<int?>? onRetry;
  final ({int attempt, int limit, int? waitId})? retryProgress;
  final ValueChanged<int>? onRetryNow;
  @override
  State<WritingProcessTimeline> createState() => _ProcessState();
}

class _ProcessState extends State<WritingProcessTimeline> {
  bool open = true;
  final expanded = <String>{};
  WritingChatTurn get turn => widget.turn;
  void _toggle(String id) => setState(() {
    if (!expanded.remove(id)) expanded.add(id);
  });

  Widget _arrow(bool down) => AnimatedRotation(
    turns: down ? .5 : 0,
    duration: const Duration(milliseconds: 160),
    child: AgentIcon(AgentGlyphs.chevron, size: 14, color: context.ui.faint),
  );

  Widget _retryLine(
    BuildContext context,
    ({int attempt, int limit, int? waitId}) progress,
  ) {
    final c = context.ui, l = context.l10n;
    final waitId = progress.waitId;
    final retryNow = widget.onRetryNow;
    return Row(
      key: const Key('writing-retry-live'),
      spacing: 8,
      children: [
        const AgentActivityIcon(
          kind: AgentActivityKind.external,
          state: AgentActivityState.running,
        ),
        Flexible(
          child: Text(
            waitId != null ? l.ag_reconnecting : l.ag_requestRetrying,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(12.5, color: c.muted),
          ),
        ),
        if (progress.attempt > 0 && progress.limit >= progress.attempt)
          Text(
            '${progress.attempt}/${progress.limit}',
            style: UiText.sans(12, color: c.muted),
          ),
        if (waitId != null && retryNow != null)
          UiBtn(
            key: const Key('writing-retry-now'),
            size: UiBtnSize.small,
            tone: UiBtnTone.ghost,
            onTap: () => retryNow(waitId),
            children: [Text(l.ag_retryNow)],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final steps = turn.toolSteps;
    final failures = steps.where((step) => step.error != null).length;
    final busy =
        turn.streaming &&
        (turn.assistantText.isEmpty || steps.any((s) => !s.done));
    if (steps.isEmpty &&
        turn.thinking.trim().isEmpty &&
        turn.archivistCalls.isEmpty) {
      if (turn.streaming && widget.retryProgress != null) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _retryLine(context, widget.retryProgress!),
        );
      }
      if (!busy || turn.error != null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AgentWorkingLine(
          kind: null,
          since: turn.createdAt,
          role: AgentWorkRole.author,
        ),
      );
    }
    final elapsed = turn.answeredAt?.difference(turn.createdAt).inMilliseconds;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const Key('writing-tools-toggle'),
            onTap: () => setState(() => open = !open),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AgentActivityIcon(
                    kind: AgentActivityKind.flow,
                    monochrome: true,
                    state: busy
                        ? AgentActivityState.running
                        : AgentActivityState.done,
                  ),
                  Text(
                    busy ? l.wsToolRunning : l.wsProgress,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w500,
                      color: c.muted,
                    ),
                  ),
                  if (!busy && elapsed != null && elapsed > 0)
                    Text(
                      '${(elapsed / 1000).toStringAsFixed(1)} s',
                      style: UiText.mono(11.5, color: c.faint),
                    ),
                  if (steps.isNotEmpty)
                    Text(
                      l.wsNestedCalls(steps.length),
                      style: UiText.sans(12, color: c.faint),
                    ),
                  if (failures > 0)
                    Text(
                      l.wsToolFailed(failures),
                      style: UiText.sans(12, color: c.error),
                    ),
                  _arrow(open),
                ],
              ),
            ),
          ),
          if (open)
            Container(
              margin: const EdgeInsets.only(left: 7, top: 4),
              padding: const EdgeInsets.only(left: 11),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: c.line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._events(),
                  if (turn.archivistCalls.isNotEmpty)
                    _Receipts(
                      turn: turn,
                      onJump: widget.onJump,
                      onOpenArchivist: widget.onOpenArchivist,
                    ),
                  if (failures > 0 && widget.onRetry != null && !turn.streaming)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: UiBtn(
                        tone: UiBtnTone.ghost,
                        onTap: () => widget.onRetry!(null),
                        children: [
                          const AgentIcon(AgentGlyphs.refresh, size: 14),
                          Text(l.wsProcessRetry),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (turn.streaming && widget.retryProgress != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _retryLine(context, widget.retryProgress!),
            ),
        ],
      ),
    );
  }

  Iterable<Widget> _events() sync* {
    final steps = turn.toolSteps, l = context.l10n;
    int offset = 0;
    for (int i = 0; i < steps.length;) {
      final first = steps[i];
      final end = first.thoughtEnd ?? turn.thinking.length;
      if (end > offset) {
        yield _thought(offset, turn.thinking.substring(offset, end), false);
        offset = end;
      }
      bool read(WritingToolStep s) =>
          s.done &&
          s.error == null &&
          const {
            'read',
            'novel_read_lines',
            'novel_toc',
            'novel_status',
            'novel_search',
          }.contains(s.toolName);
      var j = i + 1;
      if (read(first)) {
        while (j < steps.length &&
            read(steps[j]) &&
            steps[j].thoughtEnd == first.thoughtEnd) {
          j++;
        }
      }
      if (j == i + 1) {
        yield _step(i, first);
      } else {
        final group = steps.sublist(i, j);
        final files = group
            .map((s) => s.location?.relativePath)
            .whereType<String>()
            .toSet();
        final title =
            first.toolName == 'novel_status' &&
                j - i == 2 &&
                steps[i + 1].toolName == 'novel_toc'
            ? l.wsReads
            : files.isEmpty
            ? l.wsCheckSources
            : files.every((p) => p.startsWith('正文/'))
            ? l.wsReadChapters(files.length, j - i)
            : l.wsReadCount(files.length, j - i);
        yield _row(
          id: 'group$i',
          kind: AgentActivityKind.layers,
          title: title,
          detail: l.wsNestedCalls(j - i),
          body: () => Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Column(
              children: [for (var k = i; k < j; k++) _step(k, steps[k])],
            ),
          ),
        );
      }
      i = j;
    }
    if (turn.thinking.length > offset) {
      yield _thought(
        offset,
        turn.thinking.substring(offset),
        turn.streaming && turn.assistantText.isEmpty,
      );
    }
  }

  Widget _thought(int offset, String text, bool busy) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return _row(
      id: offset == 0 ? 'writing-thinking-toggle' : 'think$offset',
      kind: AgentActivityKind.think,
      title: busy
          ? context.l10n.ag_thinkingLive
          : context.l10n.wsProcessThought,
      detail: text.trim().split('\n').first.replaceFirst(RegExp(r'^#+\s*'), ''),
      state: busy ? AgentActivityState.running : AgentActivityState.done,
      check: false,
      body: () => SelectableText(
        text.trim(),
        style: UiText.sans(12.5, color: context.ui.muted, height: 1.65),
      ),
    );
  }

  Widget _step(int index, WritingToolStep step) {
    final c = context.ui, l = context.l10n;
    final state = step.error != null
        ? AgentActivityState.failed
        : step.done
        ? AgentActivityState.done
        : turn.streaming && step.detail != 'choose_target'
        ? AgentActivityState.running
        : AgentActivityState.waiting;
    return _row(
      id: 'step$index',
      kind: step.detail == 'choose_target'
          ? AgentActivityKind.ask
          : _kind(step.toolName),
      title: writingToolLabel(l, step.toolName),
      detail: step.detail == 'choose_target' ? l.wsChooseSave : step.detail,
      tool: step.toolName,
      state: state,
      location: step.error == null ? step.location : null,
      error: step.error == null ? null : _failure(l, step.error!),
      body: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 5,
        children: [
          SelectableText(step.toolName, style: UiText.mono(12, color: c.ink)),
          if (step.arguments.isNotEmpty) ...[
            Text(l.wsDetails, style: UiText.sans(11.5, color: c.faint)),
            SelectableText(
              step.arguments,
              style: UiText.mono(12, color: c.muted),
            ),
          ],
          if (step.error != null || step.output.isNotEmpty) ...[
            Text(
              step.error != null ? l.ag_stepFailed : l.wsOutput,
              style: UiText.sans(11.5, color: c.faint),
            ),
            SelectableText(
              step.error ?? step.output,
              style: UiText.mono(
                12,
                color: step.error != null ? c.error : c.muted,
              ),
            ),
          ],
          if (step.error != null && widget.onRetry != null && !turn.streaming)
            Align(
              alignment: Alignment.centerLeft,
              child: UiBtn(
                key: Key('writing-retry-$index'),
                tone: UiBtnTone.ghost,
                onTap: () => widget.onRetry!(index),
                children: [
                  const AgentIcon(AgentGlyphs.refresh, size: 14),
                  Text(l.common_retry),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _row({
    required String id,
    required AgentActivityKind kind,
    required String title,
    required String detail,
    required Widget Function() body,
    String? tool,
    String? error,
    WritingLocationRef? location,
    AgentActivityState state = AgentActivityState.done,
    bool check = true,
  }) {
    final c = context.ui, show = expanded.contains(id);
    final running = state == AgentActivityState.running;
    return Column(
      key: ValueKey('event-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            color: error != null ? c.error.withValues(alpha: .055) : null,
            borderRadius: BorderRadius.circular(7),
          ),
          child: InkWell(
            key: Key(id),
            onTap: () => _toggle(id),
            borderRadius: BorderRadius.circular(7),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              child: LayoutBuilder(
                builder: (ctx, box) {
                  final narrow = box.maxWidth < 410;
                  return Row(
                    children: [
                      AgentActivityIcon(
                        kind: kind,
                        state: state,
                        monochrome: true,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Row(
                          spacing: 8,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth:
                                    box.maxWidth * (detail.isEmpty ? .7 : .46),
                              ),
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  12.5,
                                  color: c.ink,
                                  weight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if ((!show || kind != AgentActivityKind.think) &&
                                    detail.isNotEmpty ||
                                (error != null && narrow))
                              Flexible(
                                child: GestureDetector(
                                  onTap: location == null
                                      ? null
                                      : () => widget.onJump(location),
                                  child: Text(
                                    error != null && narrow ? error : detail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      12,
                                      color: error != null && narrow
                                          ? c.error
                                          : c.faint,
                                    ),
                                  ),
                                ),
                              ),
                            if (tool != null && !narrow && title != tool)
                              Flexible(
                                child: Text(
                                  tool,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.mono(11, color: c.faint),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (error != null && !narrow)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .38,
                          ),
                          child: Text(
                            error,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.sans(12, color: c.error),
                          ),
                        ),
                      if (check && state == AgentActivityState.done)
                        AgentIcon(AgentGlyphs.check, size: 14, color: c.faint),
                      if (running && !narrow)
                        Text(
                          context.l10n.wsToolRunning,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      if (state == AgentActivityState.waiting)
                        Text(
                          turn.streaming
                              ? context.l10n.ag_chatWaiting
                              : context.l10n.wsPaused,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      const SizedBox(width: 8),
                      _arrow(show),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        if (show)
          Container(
            margin: const EdgeInsets.fromLTRB(24, 3, 0, 7),
            padding: tool == null ? null : const EdgeInsets.all(12),
            decoration: tool == null
                ? null
                : BoxDecoration(
                    color: c.card,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.line),
                  ),
            child: body(),
          ),
      ],
    );
  }
}

class _Receipts extends StatelessWidget {
  const _Receipts({
    required this.turn,
    required this.onJump,
    required this.onOpenArchivist,
  });
  final WritingChatTurn turn;
  final ValueChanged<WritingLocationRef> onJump;
  final VoidCallback onOpenArchivist;
  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n, archText = c.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        for (final call in turn.archivistCalls)
          Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.fromLTRB(11, 8, 11, 9),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: c.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                InkWell(
                  onTap: onOpenArchivist,
                  borderRadius: BorderRadius.circular(4),
                  child: Text(
                    '${l.wsToolReceipt} ↗',
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w600,
                      color: archText,
                    ),
                  ),
                ),
                TextStudioMarkdown(
                  data: call.reply.trim(),
                  fontSize: 12.5,
                  lineHeight: 1.62,
                  textColor: c.ink,
                  linkColor: archText,
                  onTapLink: (text, href, _) {
                    final location = call.locations.where((loc) {
                      final link =
                          '${loc.relativePath}:${loc.startLine}-${loc.endLine}';
                      return [
                        loc.displayRef,
                        link,
                      ].any((ref) => text == ref || href == ref);
                    }).firstOrNull;
                    if (location != null) onJump(location);
                  },
                ),
                for (final loc in call.locations)
                  if (!call.reply.contains('](${loc.relativePath}:'))
                    InkWell(
                      onTap: () => onJump(loc),
                      borderRadius: BorderRadius.circular(4),
                      child: Text(
                        '${loc.displayRef} ↗',
                        style: UiText.mono(11.5, color: archText),
                      ),
                    ),
              ],
            ),
          ),
      ],
    );
  }
}
