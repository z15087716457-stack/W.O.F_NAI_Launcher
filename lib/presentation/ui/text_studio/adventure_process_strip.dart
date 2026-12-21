import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';
import 'adventure_trace_icons.dart';
import 'text_studio_markdown.dart';

/// 冒险模式幕后思考与工具过程条（方案 A · 书页眉批 · 纯中性深浅适配）。
///
/// 设计契约：
/// - 默认恒为单行：运行中动态切换当前状态图标与动词（思考 / 检索 / 工具 / 面板 / 世界书 / 舞台 / 定时），
///   不再把思考条和工具胶囊堆成多行色块；
/// - 正文开始流出或生成结束后自动静默收束为极淡单行眉批（`◇ 幕后准备 · N 步 ▾`），不破坏故事氛围；
/// - 点击眉批行方才展开左侧 1px 竖线抽屉，内含思考摘要与紧凑线性工具列表（单击单行可查输入/结果详情）。
class AdventureProcessStrip extends StatefulWidget {
  const AdventureProcessStrip({
    super.key,
    required this.blockId,
    required this.thinkingText,
    required this.thinkingCompleted,
    required this.toolSteps,
    required this.isStreaming,
    required this.hasProseStarted,
    this.waitingForHost = false,
  });

  final String blockId;
  final String thinkingText;
  final bool thinkingCompleted;
  final List<TextStoryToolStep> toolSteps;
  final bool isStreaming;
  final bool hasProseStarted;
  final bool waitingForHost;

  @override
  State<AdventureProcessStrip> createState() => _AdventureProcessStripState();
}

class _AdventureProcessStripState extends State<AdventureProcessStrip> {
  bool _expanded = false;
  bool _hover = false;
  final Set<String> _expandedStepIds = <String>{};
  DateTime? _activeSince;
  int? _elapsedMs;

  bool get _hasRunningTool =>
      widget.toolSteps.any((s) => s.status == 'running');

  bool get _isLive =>
      widget.waitingForHost ||
      _hasRunningTool ||
      (widget.isStreaming && !widget.hasProseStarted);

  bool get _hasDetails =>
      widget.thinkingText.trim().isNotEmpty || widget.toolSteps.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_isLive) {
      _activeSince = DateTime.now();
    }
  }

  @override
  void didUpdateWidget(covariant AdventureProcessStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasLive =
        oldWidget.waitingForHost ||
        oldWidget.toolSteps.any((s) => s.status == 'running') ||
        (oldWidget.isStreaming && !oldWidget.hasProseStarted);
    if (!wasLive && _isLive) {
      _activeSince = DateTime.now();
      _elapsedMs = null;
    } else if (wasLive && !_isLive && _activeSince != null) {
      final ms = DateTime.now().difference(_activeSince!).inMilliseconds;
      if (ms >= 100) _elapsedMs = ms;
    }
    if (oldWidget.blockId != widget.blockId) {
      _expanded = false;
      _expandedStepIds.clear();
      _elapsedMs = null;
      _activeSince = _isLive ? DateTime.now() : null;
    }
  }

  TextStoryToolStep? get _activeRunningStep {
    for (var i = widget.toolSteps.length - 1; i >= 0; i--) {
      if (widget.toolSteps[i].status == 'running') return widget.toolSteps[i];
    }
    return null;
  }

  AdventureTraceKind get _displayKind {
    if (!_isLive) return AdventureTraceKind.done;
    final running = _activeRunningStep;
    if (running != null) return classifyAdventureToolKind(running);
    return AdventureTraceKind.thinking;
  }

  String _liveVerb(BuildContext context, AdventureTraceKind kind) {
    final l = context.l10n;
    return switch (kind) {
      AdventureTraceKind.thinking => l.textStudio_thinkingStatus.replaceAll(
        RegExp(r'[…\.]+$'),
        '',
      ),
      AdventureTraceKind.search => l.textStudio_traceSearching,
      AdventureTraceKind.tool => l.textStudio_traceRunningTool,
      AdventureTraceKind.board => l.textStudio_traceBoard,
      AdventureTraceKind.lore => l.textStudio_traceLore,
      AdventureTraceKind.stage => l.textStudio_traceStage,
      AdventureTraceKind.schedule => l.textStudio_traceSchedule,
      AdventureTraceKind.retry => l.ag_reconnecting.replaceAll(
        RegExp(r'[…\.]+$'),
        '',
      ),
      AdventureTraceKind.done => l.textStudio_traceBackstage,
    };
  }

  String _liveDetail() {
    final running = _activeRunningStep;
    if (running != null) {
      final summary = running.summary.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (summary.isNotEmpty) return '${running.name} · $summary';
      return running.name;
    }
    final trimmedThinking = widget.thinkingText.trim();
    if (trimmedThinking.isNotEmpty) {
      final lines = trimmedThinking
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (lines.isNotEmpty) return lines.last;
    }
    if (widget.toolSteps.isNotEmpty) {
      final last = widget.toolSteps.last;
      final summary = last.summary.trim().replaceAll(RegExp(r'\s+'), ' ');
      return summary.isEmpty ? last.name : '${last.name} · $summary';
    }
    return '';
  }

  String? _formatElapsed() {
    final ms = _elapsedMs;
    if (ms == null || ms < 100) return null;
    if (ms < 1000) return '${ms}ms';
    return '${(ms / 1000.0).toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final live = _isLive;
    final kind = _displayKind;
    final stepCount = widget.toolSteps.length;
    final failedCount = widget.toolSteps
        .where((s) => s.status == 'failed')
        .length;
    final canToggle = _hasDetails;

    final header = live
        ? _buildLiveHeader(
            context,
            c: c,
            kind: kind,
            verb: _liveVerb(context, kind),
            detail: _liveDetail(),
            stepCount: stepCount,
            canToggle: canToggle,
          )
        : _buildCollapsedHeader(
            context,
            c: c,
            label: stepCount > 0
                ? l.textStudio_traceBackstage
                : l.textStudio_thinkingDone,
            stepCount: stepCount,
            failedCount: failedCount,
            elapsedLabel: _formatElapsed(),
            canToggle: canToggle,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        header,
        if (_expanded && canToggle) _buildDrawer(context, c),
      ],
    );
  }

  Widget _buildLiveHeader(
    BuildContext context, {
    required UiColors c,
    required AdventureTraceKind kind,
    required String verb,
    required String detail,
    required int stepCount,
    required bool canToggle,
  }) {
    final l = context.l10n;
    final row = MouseRegion(
      cursor: canToggle ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-thinking-toggle'),
        behavior: HitTestBehavior.opaque,
        onTap: canToggle ? () => setState(() => _expanded = !_expanded) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
          decoration: BoxDecoration(
            color: _hover && canToggle ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              AdventureTraceIcon(
                key: ValueKey('adventure-trace-icon-${kind.name}'),
                kind: kind,
                size: 15,
                color: c.ink,
              ),
              const SizedBox(width: 7),
              _MonochromeShimmerText(
                text: verb,
                style: UiText.sans(12, weight: FontWeight.w500, color: c.ink),
              ),
              if (detail.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: ShaderMask(
                    shaderCallback: (rect) => const LinearGradient(
                      colors: [
                        Colors.white,
                        Colors.white,
                        Colors.transparent,
                      ],
                      stops: [0.0, 0.84, 1.0],
                    ).createShader(rect),
                    blendMode: BlendMode.dstIn,
                    child: Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: UiText.sans(12, color: c.faint),
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              if (stepCount > 0) ...[
                const SizedBox(width: 8),
                Text(
                  l.textStudio_traceStepsCount(stepCount),
                  style: UiText.mono(11, color: c.faint),
                ),
              ],
              if (canToggle) ...[
                const SizedBox(width: 5),
                UiGlyph(
                  _expanded ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                  size: 12,
                  color: c.faint,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return row;
  }

  Widget _buildCollapsedHeader(
    BuildContext context, {
    required UiColors c,
    required String label,
    required int stepCount,
    required int failedCount,
    required String? elapsedLabel,
    required bool canToggle,
  }) {
    final l = context.l10n;
    final quiet = !_expanded && !_hover;
    final textColor = quiet ? c.faint : c.muted;
    final metaParts = <String>[
      if (stepCount > 0) l.textStudio_traceStepsCount(stepCount),
      if (elapsedLabel != null) elapsedLabel,
    ];
    final row = MouseRegion(
      cursor: canToggle ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: const Key('text-studio-thinking-toggle'),
        behavior: HitTestBehavior.opaque,
        onTap: canToggle ? () => setState(() => _expanded = !_expanded) : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: quiet ? 0.72 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.fromLTRB(4, 3, 6, 3),
            decoration: BoxDecoration(
              color: _hover && canToggle ? c.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AdventureTraceIcon(
                  key: const ValueKey('adventure-trace-icon-done'),
                  kind: AdventureTraceKind.done,
                  size: 14,
                  color: textColor,
                ),
                const SizedBox(width: 6),
                Text(label, style: UiText.sans(12, color: textColor)),
                if (metaParts.isNotEmpty) ...[
                  Text(' · ', style: UiText.sans(12, color: c.faint)),
                  Text(
                    metaParts.join(' · '),
                    style: UiText.mono(11.5, color: textColor),
                  ),
                ],
                if (failedCount > 0) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: l.textStudio_traceFailedBadge(failedCount),
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.error.withValues(alpha: 0.78),
                      ),
                    ),
                  ),
                ],
                if (canToggle) ...[
                  const SizedBox(width: 5),
                  UiGlyph(
                    _expanded ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                    size: 12,
                    color: textColor,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return row;
  }

  Widget _buildDrawer(BuildContext context, UiColors c) {
    final l = context.l10n;
    final hasThinking = widget.thinkingText.trim().isNotEmpty;
    final hasSteps = widget.toolSteps.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(left: 11, top: 4, bottom: 4),
      padding: const EdgeInsets.only(left: 13, top: 2, bottom: 4),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: c.border, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasThinking) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                l.textStudio_traceThinkingSummary,
                style: UiText.sans(11, weight: FontWeight.w500, color: c.faint),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: SelectableText(
                  widget.thinkingText.trim(),
                  style: UiText.sans(12, color: c.muted, height: 1.58),
                ),
              ),
            ),
            if (hasSteps) const SizedBox(height: 8),
          ],
          if (hasSteps)
            Column(
              key: Key('text-studio-tool-steps-${widget.blockId}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                for (final step in widget.toolSteps)
                  _AdventureTraceStepRow(
                    step: step,
                    expanded: _expandedStepIds.contains(step.id),
                    onToggle: () => setState(() {
                      if (!_expandedStepIds.remove(step.id)) {
                        _expandedStepIds.add(step.id);
                      }
                    }),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _AdventureTraceStepRow extends StatelessWidget {
  const _AdventureTraceStepRow({
    required this.step,
    required this.expanded,
    required this.onToggle,
  });

  final TextStoryToolStep step;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final isRunning = step.status == 'running';
    final isFailed = step.status == 'failed';
    final isBoardAgent = step.name == 'board_agent';
    final kind = classifyAdventureToolKind(step);
    final sentText = step.inputDetail.trim().isNotEmpty
        ? step.inputDetail.trim()
        : step.summary.trim();
    final resultText = step.resultSummary.trim();
    final hasDetail = sentText.isNotEmpty || resultText.isNotEmpty || isRunning;
    final summary = step.summary.trim().replaceAll(RegExp(r'\s+'), ' ');
    final l = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        UiPressable(
          key: Key('text-studio-tool-pill-${step.id}'),
          onTap: hasDetail ? onToggle : null,
          builder: (_, hover) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
            decoration: BoxDecoration(
              color: (hover && hasDetail) || expanded
                  ? c.hover
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              spacing: 7,
              children: [
                AdventureTraceIcon(
                  kind: kind,
                  size: 13,
                  animate: isRunning,
                  color: isFailed
                      ? c.error
                      : isRunning
                      ? c.ink
                      : c.faint,
                ),
                Text(
                  step.name,
                  style: UiText.mono(
                    11.5,
                    weight: FontWeight.w500,
                    color: isFailed ? c.error : c.ink,
                  ),
                ),
                if (summary.isNotEmpty)
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11.5, color: c.faint),
                    ),
                  )
                else
                  const Spacer(),
                if (hasDetail)
                  UiGlyph(
                    expanded ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                    size: 11,
                    color: c.faint,
                  ),
              ],
            ),
          ),
        ),
        if (expanded && hasDetail)
          Container(
            key: Key('text-studio-tool-detail-${step.id}'),
            margin: const EdgeInsets.only(left: 11, top: 3, bottom: 5),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            constraints: const BoxConstraints(maxHeight: 260),
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isFailed ? c.error.withValues(alpha: 0.35) : c.border,
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  if (sentText.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          isBoardAgent
                              ? l.textStudio_boardAgentSentLabel
                              : l.textStudio_toolInputLabel,
                          style: UiText.sans(
                            10.5,
                            weight: FontWeight.w500,
                            color: c.faint,
                          ),
                        ),
                        if (isBoardAgent)
                          TextStudioMarkdown(
                            data: sentText,
                            fontSize: 12,
                            lineHeight: 1.55,
                            textColor: c.ink,
                          )
                        else
                          SelectableText(
                            sentText,
                            style: UiText.mono(
                              11,
                              color: c.muted,
                              height: 1.48,
                            ),
                          ),
                      ],
                    ),
                  if (isRunning)
                    Row(
                      spacing: 6,
                      children: [
                        AdventureTraceIcon(
                          kind: kind,
                          size: 13,
                          color: c.ink,
                        ),
                        Text(
                          l.textStudio_boardAgentWorking,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ],
                    )
                  else if (resultText.isNotEmpty) ...[
                    if (sentText.isNotEmpty) Divider(height: 1, color: c.border),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          isBoardAgent
                              ? l.textStudio_boardAgentReplyLabel
                              : l.textStudio_toolResultLabel,
                          style: UiText.sans(
                            10.5,
                            weight: FontWeight.w500,
                            color: isFailed ? c.error : c.faint,
                          ),
                        ),
                        if (isBoardAgent)
                          TextStudioMarkdown(
                            data: resultText,
                            fontSize: 12,
                            lineHeight: 1.55,
                            textColor: c.muted,
                          )
                        else
                          SelectableText(
                            resultText,
                            style: UiText.mono(
                              11,
                              color: isFailed ? c.error : c.muted,
                              height: 1.48,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 纯中性黑白扫光文字（尊重减少动态效果设置）。
class _MonochromeShimmerText extends StatefulWidget {
  const _MonochromeShimmerText({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_MonochromeShimmerText> createState() => _MonochromeShimmerTextState();
}

class _MonochromeShimmerTextState extends State<_MonochromeShimmerText>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextReduce = MediaQuery.disableAnimationsOf(context);
    _reduceMotion = nextReduce;
    if (_reduceMotion) {
      _controller?.stop();
    } else {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2400),
      );
      if (!_controller!.isAnimating) _controller!.repeat();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final base = Text(widget.text, style: widget.style);
    if (_reduceMotion || _controller == null) return base;
    return AnimatedBuilder(
      animation: _controller!,
      child: base,
      builder: (_, child) {
        final slide = 1.3 - 2.6 * _controller!.value;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(slide - 0.85, 0),
            end: Alignment(slide + 0.85, 0),
            colors: [c.muted, c.ink, c.muted],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}
