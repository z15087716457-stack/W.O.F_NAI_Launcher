import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../agent/agent_parts.dart' show AgentRing;
import '../kit/ui_colors.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'text_studio_v2_dialogs.dart';

/// 统一格式化文本工坊 Token 数值（支持 `M` / `k` / 原值，兼容 1M+ 长上下文窗口）。
String formatTextStudioTokens(int tokens) {
  if (tokens >= 1000000) {
    final raw = (tokens / 1000000).toStringAsFixed(
      tokens % 1000000 == 0 ? 0 : 2,
    );
    final trimmed = raw.contains('.')
        ? raw.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
        : raw;
    return '${trimmed}M';
  }
  if (tokens >= 1000) {
    final raw = (tokens / 1000).toStringAsFixed(tokens % 1000 == 0 ? 0 : 1);
    return '${raw}k';
  }
  return '$tokens';
}

/// 文本工作区上下文可视化专属低饱和语义色板（底部胶囊与预算弹窗双轨完全同色系）。
class TextStudioContextPalette {
  const TextStudioContextPalette._({
    required this.staticPrefix,
    required this.lore,
    required this.board,
    required this.personaNotes,
    required this.story,
    required this.warn,
    required this.critical,
  });

  factory TextStudioContextPalette.of(UiColors c) => c.dark
      ? const TextStudioContextPalette._(
          staticPrefix: Color(0xFFC5A467), // 雾面沙金 · 静态前缀 / Memory
          lore: Color(0xFF6EB394), // 鼠尾草绿 · 世界书
          board: Color(0xFF6B9CD6), // 雾霭钢蓝 · 动态面板
          personaNotes: Color(0xFFA488CC), // 淡烟紫 · 人设与设定 / Author's Note
          story: Color(0xFF8690A6), // 蓝灰银 · 剧情正文
          warn: Color(0xFFC4A75C), // 高水位琥珀金
          critical: Color(0xFFD46B6B), // 临界警示红
        )
      : const TextStudioContextPalette._(
          staticPrefix: Color(0xFF9E7D3B),
          lore: Color(0xFF3B8A68),
          board: Color(0xFF3D73B5),
          personaNotes: Color(0xFF7B5EA6),
          story: Color(0xFF616B80),
          warn: Color(0xFFA68536),
          critical: Color(0xFFC24848),
        );

  final Color staticPrefix;
  final Color lore;
  final Color board;
  final Color personaNotes;
  final Color story;
  final Color warn;
  final Color critical;
}

/// 单个上下文构成片段（底部方案 B 胶囊与弹窗双轨共用数据结构）。
class ContextBudgetSegment {
  const ContextBudgetSegment({
    required this.id,
    required this.label,
    required this.tokens,
    required this.color,
  });

  final String id;
  final String label;
  final int tokens;
  final Color color;
}

/// 方案 B · 底部输入栏精密刻度槽上下文胶囊：
/// - 微凹细边框胶囊 + 内部多段会话结构低饱和色条 + 80% 压缩线微刻度
/// - 等宽数字高亮当前占用并弱化总量分母，高水位自动平滑切暖琥珀 / 红
class TextStudioContextCapsule extends StatefulWidget {
  const TextStudioContextCapsule({
    this.compact = false,
    super.key,
    required this.assembly,
    this.thirdPartyStats,
    required this.totalTok,
    required this.budgetTok,
    this.compactionThreshold,
    required this.onTap,
    this.onTapWithRect,
  });

  final TextContextAssembly? assembly;
  final ThirdPartyContextStats? thirdPartyStats;
  final int totalTok;
  final int budgetTok;
  final double? compactionThreshold;
  final VoidCallback onTap;
  final bool compact;
  final ValueChanged<Rect>? onTapWithRect;

  @override
  State<TextStudioContextCapsule> createState() =>
      _TextStudioContextCapsuleState();
}

class _TextStudioContextCapsuleState extends State<TextStudioContextCapsule> {
  final _capsuleAnchorKey = GlobalKey();
  var _hover = false;

  void _handleTap() {
    final withRect = widget.onTapWithRect;
    if (withRect != null) {
      final box =
          _capsuleAnchorKey.currentContext?.findRenderObject() as RenderBox?;
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize && overlayBox != null) {
        final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
        withRect(topLeft & box.size);
        return;
      }
    }
    widget.onTap();
  }

  List<ContextBudgetSegment> _buildSegments(TextStudioContextPalette p) {
    final tp = widget.thirdPartyStats;
    if (tp != null) {
      final personaNotes = tp.personaTokens + tp.notesTokens;
      return [
        if (tp.staticTokens > 0)
          ContextBudgetSegment(
            id: 'static',
            label: '静态前缀',
            tokens: tp.staticTokens,
            color: p.staticPrefix,
          ),
        if (tp.loreTokens > 0)
          ContextBudgetSegment(
            id: 'lore',
            label: '世界书',
            tokens: tp.loreTokens,
            color: p.lore,
          ),
        if (tp.boardTokens > 0)
          ContextBudgetSegment(
            id: 'board',
            label: '动态面板',
            tokens: tp.boardTokens,
            color: p.board,
          ),
        if (personaNotes > 0)
          ContextBudgetSegment(
            id: 'persona',
            label: '人设设定',
            tokens: personaNotes,
            color: p.personaNotes,
          ),
        if (tp.storyTokens > 0)
          ContextBudgetSegment(
            id: 'story',
            label: '剧情正文',
            tokens: tp.storyTokens,
            color: p.story,
          ),
      ];
    }
    final a = widget.assembly;
    if (a == null) return const [];
    return [
      if (a.memoryTokens > 0)
        ContextBudgetSegment(
          id: 'memory',
          label: 'Memory',
          tokens: a.memoryTokens,
          color: p.staticPrefix,
        ),
      if (a.lorebookTokens > 0)
        ContextBudgetSegment(
          id: 'lore',
          label: '世界书',
          tokens: a.lorebookTokens,
          color: p.lore,
        ),
      if (a.storyTokens > 0)
        ContextBudgetSegment(
          id: 'story',
          label: '剧情正文',
          tokens: a.storyTokens,
          color: p.story,
        ),
      if (a.authorsNoteTokens > 0)
        ContextBudgetSegment(
          id: 'note',
          label: 'Note',
          tokens: a.authorsNoteTokens,
          color: p.personaNotes,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final p = TextStudioContextPalette.of(c);
    final budget = widget.budgetTok <= 0 ? 28672 : widget.budgetTok;
    final ratio = (widget.totalTok / budget).clamp(0.0, 1.0);
    final threshold = widget.compactionThreshold?.clamp(0.5, 0.98);
    final isCritical = ratio >= 0.92;
    final isWarn =
        !isCritical &&
        ((threshold != null && ratio >= threshold) || ratio >= 0.80);

    final segments = _buildSegments(p);
    final bgColor = _hover
        ? (isCritical
              ? p.critical.withValues(alpha: c.dark ? .12 : .09)
              : isWarn
              ? p.warn.withValues(alpha: c.dark ? .12 : .09)
              : c.hover)
        : Colors.transparent;
    final hiColor = isCritical
        ? p.critical
        : isWarn
        ? (c.dark ? const Color(0xFFE0C37C) : p.warn)
        : (_hover ? c.ink : c.ink.withValues(alpha: .86));
    final loColor = isCritical
        ? p.critical.withValues(alpha: .62)
        : isWarn
        ? p.warn.withValues(alpha: .65)
        : c.faint;

    final pctStr = (ratio * 100) < 1 && widget.totalTok > 0
        ? '${(ratio * 100).toStringAsFixed(2)}%'
        : '${(ratio * 100).toStringAsFixed(1)}%';

    return Tooltip(
      message:
          '${context.l10n.textStudio_contextInspectorTitle}（${formatTextStudioTokens(widget.totalTok)} / ${formatTextStudioTokens(budget)} · $pctStr）',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Container(
          key: _capsuleAnchorKey,
          child: GestureDetector(
            key: const Key('text-studio-context-capsule'),
            behavior: HitTestBehavior.opaque,
            onTap: _handleTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(6),
              ),
              child: widget.compact
                  ? Center(child: AgentRing(fraction: ratio))
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 7,
                      children: [
                        SizedBox(
                          width: 40,
                          height: 10,
                          child: CustomPaint(
                            painter: _ContextCapsuleTrackPainter(
                              segments: segments,
                              usageRatio: ratio,
                              threshold: threshold,
                              trackColor: c.dark
                                  ? const Color(0xFF2A2A31)
                                  : c.border.withValues(alpha: .65),
                              gapColor: bgColor,
                              tickColor: isWarn || isCritical
                                  ? (isCritical ? p.critical : p.warn)
                                        .withValues(alpha: .72)
                                  : c.ink.withValues(alpha: c.dark ? .26 : .30),
                              fallbackFillColor: p.board,
                            ),
                          ),
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: formatTextStudioTokens(widget.totalTok),
                                style: UiText.mono(
                                  11,
                                  weight: FontWeight.w500,
                                  color: hiColor,
                                ),
                              ),
                              TextSpan(
                                text:
                                    ' / ${formatTextStudioTokens(widget.budgetTok)}',
                                style: UiText.mono(11, color: loColor),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ContextCapsuleTrackPainter extends CustomPainter {
  const _ContextCapsuleTrackPainter({
    required this.segments,
    required this.usageRatio,
    required this.threshold,
    required this.trackColor,
    required this.gapColor,
    required this.tickColor,
    required this.fallbackFillColor,
  });

  final List<ContextBudgetSegment> segments;
  final double usageRatio;
  final double? threshold;
  final Color trackColor;
  final Color gapColor;
  final Color tickColor;
  final Color fallbackFillColor;

  @override
  void paint(Canvas canvas, Size size) {
    const barH = 4.5;
    final barTop = (size.height - barH) / 2;
    final trackRect = Rect.fromLTWH(0, barTop, size.width, barH);
    final trackRRect = RRect.fromRectAndRadius(
      trackRect,
      const Radius.circular(99),
    );
    canvas.drawRRect(trackRRect, Paint()..color = trackColor);

    if (usageRatio > 0) {
      // 保留克制最小可视宽度（~22%），让 1M 大窗下低占比依然能辨识内部会话结构配色，同时高水位如实随真实占比增长
      final visualFill = usageRatio < 0.22
          ? (0.20 + (usageRatio / 0.22) * 0.06)
          : usageRatio.clamp(0.0, 1.0);
      final fillWidth = (size.width * visualFill).clamp(4.0, size.width);

      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, barTop, fillWidth, barH),
          const Radius.circular(99),
        ),
      );

      final segTotal = segments.fold<int>(0, (s, e) => s + e.tokens);
      if (segments.isEmpty || segTotal <= 0) {
        canvas.drawRect(
          Rect.fromLTWH(0, barTop, fillWidth, barH),
          Paint()..color = fallbackFillColor,
        );
      } else {
        const gap = 1.0;
        final totalGaps = gap * math.max(0, segments.length - 1);
        final usableW = math.max(2.0, fillWidth - totalGaps);
        var x = 0.0;
        for (var i = 0; i < segments.length; i++) {
          final seg = segments[i];
          final rawW = i == segments.length - 1
              ? math.max(1.5, fillWidth - x)
              : math.max(2.0, usableW * (seg.tokens / segTotal));
          final w = math.min(rawW, math.max(0.0, fillWidth - x));
          if (w > 0) {
            canvas.drawRect(
              Rect.fromLTWH(x, barTop, w, barH),
              Paint()..color = seg.color,
            );
          }
          x += w + gap;
          if (x >= fillWidth) break;
        }
      }
      canvas.restore();
    }

    // 80% 压缩线微刻度
    if (threshold != null) {
      final tickX = (size.width * threshold!).clamp(2.0, size.width - 2.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(tickX - 0.5, barTop - 1.75, 1.0, barH + 3.5),
          const Radius.circular(1),
        ),
        Paint()..color = tickColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ContextCapsuleTrackPainter old) =>
      old.usageRatio != usageRatio ||
      old.threshold != threshold ||
      old.trackColor != trackColor ||
      old.tickColor != tickColor ||
      old.segments.length != segments.length;
}

/// 折叠检视区的数据模型（支持普通文本块与结构化世界书命中行）。
class ContextInspectSectionData {
  const ContextInspectSectionData({
    required this.id,
    required this.segmentId,
    required this.title,
    this.subtitle = '',
    required this.tokens,
    required this.accentColor,
    required this.copyText,
    this.bodyText,
    this.loreEvaluation,
    this.initiallyExpanded = false,
  });

  final String id;
  final String segmentId;
  final String title;
  final String subtitle;
  final int tokens;
  final Color accentColor;
  final String copyText;
  final String? bodyText;
  final LorebookEvaluationResult? loreEvaluation;
  final bool initiallyExpanded;
}

class ContextInspectGroupData {
  const ContextInspectGroupData({
    required this.title,
    required this.badgeLabel,
    required this.badgeColor,
    required this.totalTokens,
    required this.sections,
  });

  final String title;
  final String badgeLabel;
  final Color badgeColor;
  final int totalTokens;
  final List<ContextInspectSectionData> sections;
}

/// 重做后的「上下文拼装与预算」统一弹窗（第三方 Pi 与官方 NAI 共用同一高定视觉体系）。
class TextStudioContextDialog extends StatefulWidget {
  const TextStudioContextDialog({
    super.key,
    required this.dialogKey,
    required this.engineBadge,
    required this.endpointSummary,
    required this.totalTokens,
    required this.windowTokens,
    required this.segments,
    required this.groups,
    required this.fullCopyPayload,
    this.compactionThreshold,
    this.extraOverheadTokens = 0,
    this.keepThinkingEnabled,
    this.autoCompactEnabled,
    this.compacting = false,
    this.canCompact = false,
    this.onCompactNow,
  });

  final Key? dialogKey;
  final String engineBadge;
  final String endpointSummary;
  final int totalTokens;
  final int windowTokens;
  final List<ContextBudgetSegment> segments;
  final List<ContextInspectGroupData> groups;
  final String fullCopyPayload;
  final double? compactionThreshold;
  final int extraOverheadTokens;
  final bool? keepThinkingEnabled;
  final bool? autoCompactEnabled;
  final bool compacting;
  final bool canCompact;
  final VoidCallback? onCompactNow;

  @override
  State<TextStudioContextDialog> createState() =>
      _TextStudioContextDialogState();
}

class _TextStudioContextDialogState extends State<TextStudioContextDialog> {
  late final Set<String> _expanded;
  String? _highlightedSegmentId;
  String? _copiedId;

  @override
  void initState() {
    super.initState();
    _expanded = {
      for (final g in widget.groups)
        for (final s in g.sections)
          if (s.initiallyExpanded) s.id,
    };
  }

  Future<void> _copy(String id, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copiedId = id);
    Future<void>.delayed(const Duration(milliseconds: 1400), () {
      if (mounted && _copiedId == id) {
        setState(() => _copiedId = null);
      }
    });
  }

  void _focusSegment(String segmentId) {
    setState(() {
      _highlightedSegmentId = _highlightedSegmentId == segmentId
          ? null
          : segmentId;
      if (_highlightedSegmentId != null) {
        for (final g in widget.groups) {
          for (final s in g.sections) {
            if (s.segmentId == segmentId) {
              _expanded.add(s.id);
            }
          }
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final p = TextStudioContextPalette.of(c);
    final window = math.max(1, widget.windowTokens);
    final ratio = (widget.totalTokens / window).clamp(0.0, 1.0);
    final usagePct = ratio * 100;
    final remaining = math.max(0, window - widget.totalTokens);
    final threshold = widget.compactionThreshold?.clamp(0.5, 0.98);
    final isCritical = ratio >= 0.92;
    final isWarn =
        !isCritical &&
        ((threshold != null && ratio >= threshold) || ratio >= 0.80);

    final statusColor = isCritical
        ? p.critical
        : isWarn
        ? p.warn
        : p.lore;
    final statusLabel = isCritical
        ? '接近上限'
        : isWarn
        ? '建议压缩'
        : '窗口充裕';
    final pctLabel = usagePct < 1 && widget.totalTokens > 0
        ? '${usagePct.toStringAsFixed(2)}%'
        : '${usagePct.toStringAsFixed(1)}%';

    final nonZeroSegments = widget.segments
        .where((s) => s.tokens > 0)
        .toList(growable: false);
    final compositionSum = math.max(
      1,
      nonZeroSegments.fold<int>(0, (sum, e) => sum + e.tokens),
    );
    final showFooter =
        widget.onCompactNow != null ||
        widget.keepThinkingEnabled != null ||
        widget.autoCompactEnabled != null;

    return Dialog(
      key: widget.dialogKey,
      backgroundColor: c.dark ? const Color(0xFF161619) : c.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── 顶栏：标题 + 引擎徽章 + 模型元信息 + 全局复制 + 关闭 ──
            Container(
              padding: const EdgeInsets.fromLTRB(16, 13, 12, 12),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: 10,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      spacing: 3,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Flexible(
                              child: Text(
                                l.textStudio_contextInspectorTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.sans(
                                  14,
                                  weight: FontWeight.w600,
                                  color: c.ink,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: c.control,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: c.border),
                              ),
                              child: Text(
                                widget.engineBadge,
                                style: UiText.sans(
                                  10.5,
                                  weight: FontWeight.w500,
                                  color: c.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          widget.endpointSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(11, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  if (widget.fullCopyPayload.trim().isNotEmpty)
                    _ContextGhostAction(
                      key: const Key('text-studio-context-copy-all'),
                      icon: _copiedId == '__all__'
                          ? Icons.check_rounded
                          : Icons.copy_all_rounded,
                      label: _copiedId == '__all__' ? '已复制' : '复制全部',
                      highlighted: _copiedId == '__all__',
                      onTap: () => _copy('__all__', widget.fullCopyPayload),
                    ),
                  Tooltip(
                    message: l.common_close,
                    child: InkWell(
                      onTap: () => Navigator.pop(context),
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        width: 28,
                        height: 28,
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: c.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── 主体滚区：双轨仪表 + 构成网格 + 分组折叠检视 ──
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    // Hero 双轨仪表卡
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                      decoration: BoxDecoration(
                        color: c.dark ? const Color(0xFF121215) : c.panel,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 11,
                        children: [
                          // 顶部主数字 + 状态药丸
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: formatTextStudioTokens(
                                          widget.totalTokens,
                                        ),
                                        style: UiText.mono(
                                          22,
                                          weight: FontWeight.w700,
                                          color: c.ink,
                                        ),
                                      ),
                                      TextSpan(
                                        text:
                                            ' / ${formatTextStudioTokens(window)} tokens',
                                        style: UiText.mono(12, color: c.faint),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: .11),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: statusColor.withValues(alpha: .26),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 5,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: statusColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    Text(
                                      '$pctLabel · $statusLabel',
                                      style: UiText.mono(
                                        10.5,
                                        weight: FontWeight.w500,
                                        color: statusColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          // 轨 1：真实窗口水位 + 80% 压缩线
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 5,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '窗口总水位',
                                    style: UiText.sans(10.5, color: c.muted),
                                  ),
                                  const Spacer(),
                                  if (threshold != null) ...[
                                    Text(
                                      '自动压缩 ${(threshold * 100).round()}%',
                                      style: UiText.mono(
                                        10,
                                        color: p.warn.withValues(alpha: .9),
                                      ),
                                    ),
                                    Text(
                                      ' · ',
                                      style: UiText.mono(10, color: c.faint),
                                    ),
                                  ],
                                  Text(
                                    '余量 ${formatTextStudioTokens(remaining)}',
                                    style: UiText.mono(10.5, color: c.muted),
                                  ),
                                ],
                              ),
                              SizedBox(
                                height: 12,
                                child: CustomPaint(
                                  painter: _WindowWatermarkPainter(
                                    ratio: ratio,
                                    threshold: threshold,
                                    trackColor: c.dark
                                        ? const Color(0xFF1F1F24)
                                        : c.control,
                                    fillColor: isCritical
                                        ? p.critical
                                        : isWarn
                                        ? p.warn
                                        : p.board,
                                    tickColor: p.warn.withValues(alpha: .72),
                                  ),
                                ),
                              ),
                            ],
                          ),

                          // 轨 2：当前已用构成（按已用 100% 归一化拆分）
                          if (nonZeroSegments.isNotEmpty) ...[
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 5,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      '当前已用构成（按 ${formatTextStudioTokens(compositionSum)} 拆分）',
                                      style: UiText.sans(10.5, color: c.muted),
                                    ),
                                    const Spacer(),
                                    Text(
                                      widget.extraOverheadTokens > 50
                                          ? '含会话历史/工具 +${formatTextStudioTokens(widget.extraOverheadTokens)}'
                                          : '${nonZeroSegments.length} 个注入段',
                                      style: UiText.mono(10, color: c.faint),
                                    ),
                                  ],
                                ),
                                SizedBox(
                                  height: 7,
                                  child: CustomPaint(
                                    painter: _CompositionBarPainter(
                                      segments: nonZeroSegments,
                                      total: compositionSum,
                                      highlightedId: _highlightedSegmentId,
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            // 精准构成卡网格（点击可高亮并展开对应区块）
                            Row(
                              spacing: 6,
                              children: [
                                for (final seg in widget.segments)
                                  Expanded(
                                    child: _SegmentMetricTile(
                                      segment: seg,
                                      pct: seg.tokens <= 0
                                          ? 0
                                          : ((seg.tokens / compositionSum) *
                                                    100)
                                                .round(),
                                      selected: _highlightedSegmentId == seg.id,
                                      dimmed:
                                          _highlightedSegmentId != null &&
                                          _highlightedSegmentId != seg.id,
                                      onTap: seg.tokens > 0
                                          ? () => _focusSegment(seg.id)
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    // 分组折叠检视区
                    for (final group in widget.groups)
                      if (group.sections.isNotEmpty)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 6,
                          children: [
                            Row(
                              spacing: 7,
                              children: [
                                Text(
                                  group.title,
                                  style: UiText.sans(
                                    11,
                                    weight: FontWeight.w600,
                                    color: c.muted,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: group.badgeColor.withValues(
                                      alpha: .11,
                                    ),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: group.badgeColor.withValues(
                                        alpha: .25,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    group.badgeLabel,
                                    style: UiText.sans(
                                      9.5,
                                      weight: FontWeight.w500,
                                      color: group.badgeColor,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${formatTextStudioTokens(group.totalTokens)} tok',
                                  style: UiText.mono(10.5, color: c.faint),
                                ),
                              ],
                            ),
                            for (final section in group.sections)
                              _CollapsibleInspectCard(
                                section: section,
                                expanded: _expanded.contains(section.id),
                                highlighted:
                                    _highlightedSegmentId == section.segmentId,
                                copied: _copiedId == section.id,
                                onToggle: () => setState(() {
                                  if (!_expanded.remove(section.id)) {
                                    _expanded.add(section.id);
                                  }
                                }),
                                onCopy: () =>
                                    _copy(section.id, section.copyText),
                              ),
                          ],
                        ),
                  ],
                ),
              ),
            ),

            // ── 底栏：运行策略微胶囊 + 压缩会话动作 ──
            if (showFooter)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 11),
                decoration: BoxDecoration(
                  color: c.dark ? const Color(0xFF131316) : c.panel,
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(14),
                  ),
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (widget.keepThinkingEnabled != null)
                            _FooterStatusChip(
                              label:
                                  '${l.textStudio_keepThinkingToggle} · ${widget.keepThinkingEnabled! ? l.common_enabled : l.common_disabled}',
                              active: widget.keepThinkingEnabled!,
                              activeColor: p.board,
                            ),
                          if (widget.autoCompactEnabled != null)
                            _FooterStatusChip(
                              label:
                                  widget.autoCompactEnabled! &&
                                      threshold != null
                                  ? '${l.textStudio_autoCompactToggle} · ${(threshold * 100).round()}%'
                                  : '${l.textStudio_autoCompactToggle} · ${l.common_disabled}',
                              active: widget.autoCompactEnabled!,
                              activeColor: p.lore,
                            ),
                        ],
                      ),
                    ),
                    if (widget.onCompactNow != null)
                      _CompactSessionButton(
                        key: const Key('text-studio-context-compact-btn'),
                        enabled: widget.canCompact && !widget.compacting,
                        label: widget.compacting
                            ? l.textStudio_compacting
                            : l.textStudio_compactNow,
                        accentColor: p.board,
                        onTap: () {
                          Navigator.pop(context);
                          widget.onCompactNow?.call();
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WindowWatermarkPainter extends CustomPainter {
  const _WindowWatermarkPainter({
    required this.ratio,
    required this.threshold,
    required this.trackColor,
    required this.fillColor,
    required this.tickColor,
  });

  final double ratio;
  final double? threshold;
  final Color trackColor;
  final Color fillColor;
  final Color tickColor;

  @override
  void paint(Canvas canvas, Size size) {
    const barH = 6.0;
    final top = (size.height - barH) / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, size.width, barH),
        const Radius.circular(99),
      ),
      Paint()..color = trackColor,
    );

    if (ratio > 0) {
      final fillW = (size.width * ratio).clamp(6.0, size.width);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, fillW, barH),
          const Radius.circular(99),
        ),
        Paint()..color = fillColor,
      );
    }

    if (threshold != null) {
      final x = (size.width * threshold!).clamp(2.0, size.width - 2.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 0.75, 0, 1.5, size.height),
          const Radius.circular(1),
        ),
        Paint()..color = tickColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WindowWatermarkPainter old) =>
      old.ratio != ratio ||
      old.threshold != threshold ||
      old.fillColor != fillColor ||
      old.trackColor != trackColor;
}

class _CompositionBarPainter extends CustomPainter {
  const _CompositionBarPainter({
    required this.segments,
    required this.total,
    required this.highlightedId,
  });

  final List<ContextBudgetSegment> segments;
  final int total;
  final String? highlightedId;

  @override
  void paint(Canvas canvas, Size size) {
    if (segments.isEmpty || total <= 0) return;
    const gap = 2.0;
    final totalGaps = gap * math.max(0, segments.length - 1);
    final usableW = math.max(4.0, size.width - totalGaps);
    var x = 0.0;
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      final rawW = i == segments.length - 1
          ? math.max(3.0, size.width - x)
          : math.max(4.0, usableW * (seg.tokens / total));
      final w = math.min(rawW, math.max(0.0, size.width - x));
      final dimmed = highlightedId != null && highlightedId != seg.id;
      if (w > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, 0, w, size.height),
            const Radius.circular(3),
          ),
          Paint()..color = seg.color.withValues(alpha: dimmed ? .28 : 1.0),
        );
      }
      x += w + gap;
      if (x >= size.width) break;
    }
  }

  @override
  bool shouldRepaint(covariant _CompositionBarPainter old) =>
      old.total != total ||
      old.highlightedId != highlightedId ||
      old.segments.length != segments.length;
}

class _SegmentMetricTile extends StatelessWidget {
  const _SegmentMetricTile({
    required this.segment,
    required this.pct,
    required this.selected,
    required this.dimmed,
    this.onTap,
  });

  final ContextBudgetSegment segment;
  final int pct;
  final bool selected;
  final bool dimmed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final empty = segment.tokens <= 0;
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: empty ? 0.45 : (dimmed ? 0.50 : 1.0),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? segment.color.withValues(alpha: c.dark ? .12 : .09)
                  : (c.dark ? const Color(0xFF18181C) : c.raised),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: selected
                    ? segment.color.withValues(alpha: .48)
                    : c.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                Row(
                  spacing: 5,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: segment.color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        segment.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(10.5, color: c.muted),
                      ),
                    ),
                  ],
                ),
                Text.rich(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  TextSpan(
                    children: [
                      TextSpan(
                        text: formatTextStudioTokens(segment.tokens),
                        style: UiText.mono(
                          11.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                      if (!empty)
                        TextSpan(
                          text: ' $pct%',
                          style: UiText.mono(9.5, color: c.faint),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CollapsibleInspectCard extends StatelessWidget {
  const _CollapsibleInspectCard({
    required this.section,
    required this.expanded,
    required this.highlighted,
    required this.copied,
    required this.onToggle,
    required this.onCopy,
  });

  final ContextInspectSectionData section;
  final bool expanded;
  final bool highlighted;
  final bool copied;
  final VoidCallback onToggle;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final p = TextStudioContextPalette.of(c);
    final loreEval = section.loreEvaluation;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xFF121215) : c.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlighted
              ? section.accentColor.withValues(alpha: .52)
              : c.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 9, 8),
                child: Row(
                  spacing: 7,
                  children: [
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 15,
                      color: expanded ? c.ink : c.faint,
                    ),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: section.accentColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Text(
                      section.title,
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    if (section.subtitle.isNotEmpty)
                      Expanded(
                        child: Text(
                          section.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(10.5, color: c.faint),
                        ),
                      )
                    else
                      const Spacer(),
                    if (section.tokens > 0)
                      Text(
                        '${formatTextStudioTokens(section.tokens)} tok',
                        style: UiText.mono(10.5, color: c.muted),
                      ),
                    if (section.copyText.trim().isNotEmpty)
                      InkWell(
                        onTap: onCopy,
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: copied
                                ? p.lore.withValues(alpha: .15)
                                : c.control,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: copied
                                  ? p.lore.withValues(alpha: .40)
                                  : c.border,
                            ),
                          ),
                          child: Text(
                            copied ? '已复制' : '复制',
                            style: UiText.sans(
                              10,
                              color: copied ? p.lore : c.muted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border)),
              ),
              child: loreEval != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 5,
                      children: [
                        for (final item in loreEval.active)
                          _LoreHitInspectRow(item: item, palette: p),
                        if (loreEval.skipped.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              '未注入（${loreEval.skipped.length}）：${loreEval.skipped.map((s) => '${s.entry.name}(${lorebookSkipReasonLabel(s)})').join('、')}',
                              style: UiText.sans(10.5, color: c.faint),
                            ),
                          ),
                      ],
                    )
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          (section.bodyText ?? '').trim().isEmpty
                              ? '—'
                              : section.bodyText!.trim(),
                          style: UiText.mono(11, color: c.muted, height: 1.55),
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

class _LoreHitInspectRow extends StatelessWidget {
  const _LoreHitInspectRow({required this.item, required this.palette});

  final LorebookTriggeredItem item;
  final TextStudioContextPalette palette;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final isRecursive = item.reason == LorebookHitReason.recursion;
    final badgeColor = isRecursive ? palette.personaNotes : palette.lore;
    final snippet = item.entry.content.trim().replaceAll(RegExp(r'\s+'), ' ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5.5),
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xFF17171B) : c.raised,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        spacing: 7,
        children: [
          Text(
            item.entry.name,
            style: UiText.sans(11, weight: FontWeight.w600, color: c.ink),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: .13),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              lorebookHitReasonLabel(item),
              style: UiText.sans(
                9.5,
                weight: FontWeight.w500,
                color: badgeColor,
              ),
            ),
          ),
          Expanded(
            child: Text(
              snippet,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(11, color: c.muted),
            ),
          ),
          Text('${item.tokens}t', style: UiText.mono(10, color: c.faint)),
        ],
      ),
    );
  }
}

class _ContextGhostAction extends StatelessWidget {
  const _ContextGhostAction({
    super.key,
    required this.icon,
    required this.label,
    required this.highlighted,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final p = TextStudioContextPalette.of(c);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: highlighted ? p.lore.withValues(alpha: .13) : c.control,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: highlighted ? p.lore.withValues(alpha: .42) : c.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Icon(icon, size: 13, color: highlighted ? p.lore : c.muted),
            Text(
              label,
              style: UiText.sans(
                11,
                weight: FontWeight.w500,
                color: highlighted ? p.lore : c.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FooterStatusChip extends StatelessWidget {
  const _FooterStatusChip({
    required this.label,
    required this.active,
    required this.activeColor,
  });

  final String label;
  final bool active;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xFF1B1B20) : c.raised,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: active ? c.strong : c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(
              color: active ? activeColor : c.faint,
              shape: BoxShape.circle,
            ),
          ),
          Text(
            label,
            style: UiText.sans(10.5, color: active ? c.ink : c.muted),
          ),
        ],
      ),
    );
  }
}

class _CompactSessionButton extends StatefulWidget {
  const _CompactSessionButton({
    super.key,
    required this.enabled,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final bool enabled;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  State<_CompactSessionButton> createState() => _CompactSessionButtonState();
}

class _CompactSessionButtonState extends State<_CompactSessionButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = widget.enabled;
    final bg = !enabled
        ? c.control
        : (c.dark
              ? (_hover ? const Color(0xFF2B3240) : const Color(0xFF232833))
              : widget.accentColor.withValues(alpha: _hover ? .18 : .12));
    final bd = !enabled
        ? c.border
        : widget.accentColor.withValues(alpha: _hover ? .56 : .36);
    final fg = !enabled
        ? c.faint
        : (c.dark ? const Color(0xFFDCE8F9) : widget.accentColor);

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: bd),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Icon(Icons.compress_rounded, size: 13.5, color: fg),
              Text(
                widget.label,
                style: UiText.sans(11.5, weight: FontWeight.w600, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// #3 互动冒险 / NovelAI 续写 精简向上上下文浮窗（只保留顶部水位与构成卡片，去掉整屏弹窗和折叠大段）。
OverlayEntry showTextStudioContextPopover({
  required BuildContext context,
  required Key popoverKey,
  required int totalTokens,
  required int windowTokens,
  required List<ContextBudgetSegment> segments,
  required VoidCallback onDismiss,
  Rect? triggerRect,
  int extraOverheadTokens = 0,
  double? compactionThreshold,
}) {
  final overlayState = Overlay.of(context, rootOverlay: true);
  final overlayBox = overlayState.context.findRenderObject() as RenderBox?;
  final screen = overlayBox?.size ?? MediaQuery.sizeOf(context);
  const popoverWidth = 436.0;
  final clampedWidth = math.min(
    popoverWidth,
    math.max(280.0, screen.width - 20),
  );
  final left = triggerRect != null
      ? triggerRect.left
            .clamp(10.0, math.max(10.0, screen.width - clampedWidth - 10.0))
            .toDouble()
      : ((screen.width - clampedWidth) / 2)
            .clamp(10.0, math.max(10.0, screen.width - clampedWidth - 10.0))
            .toDouble();
  final bottom = triggerRect != null
      ? (screen.height - triggerRect.top + 8.0)
            .clamp(16.0, math.max(16.0, screen.height - 80.0))
            .toDouble()
      : 84.0;

  final entry = OverlayEntry(
    builder: (_) => _TextStudioContextUpwardPopover(
      popoverKey: popoverKey,
      left: left,
      bottom: bottom,
      width: clampedWidth,
      totalTokens: totalTokens,
      windowTokens: windowTokens,
      segments: segments,
      extraOverheadTokens: extraOverheadTokens,
      compactionThreshold: compactionThreshold,
      onDismiss: onDismiss,
    ),
  );
  overlayState.insert(entry);
  return entry;
}

class _TextStudioContextUpwardPopover extends StatelessWidget {
  const _TextStudioContextUpwardPopover({
    required this.popoverKey,
    required this.left,
    required this.bottom,
    required this.width,
    required this.totalTokens,
    required this.windowTokens,
    required this.segments,
    required this.extraOverheadTokens,
    required this.compactionThreshold,
    required this.onDismiss,
  });

  final Key popoverKey;
  final double left;
  final double bottom;
  final double width;
  final int totalTokens;
  final int windowTokens;
  final List<ContextBudgetSegment> segments;
  final int extraOverheadTokens;
  final double? compactionThreshold;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final p = TextStudioContextPalette.of(c);
    final window = windowTokens <= 0 ? 28672 : windowTokens;
    final remaining = math.max(0, window - totalTokens);
    final ratio = (totalTokens / window).clamp(0.0, 1.0);
    final usagePct = ratio * 100;
    final threshold = compactionThreshold?.clamp(0.5, 0.98);
    final isCritical = ratio >= 0.92;
    final isWarn =
        !isCritical &&
        ((threshold != null && ratio >= threshold) || ratio >= 0.80);
    final statusColor = isCritical
        ? p.critical
        : isWarn
        ? p.warn
        : p.lore;
    final statusLabel = isCritical
        ? '接近上限'
        : isWarn
        ? '建议压缩'
        : '窗口充裕';
    final pctLabel = usagePct < 1 && totalTokens > 0
        ? '${usagePct.toStringAsFixed(2)}%'
        : '${usagePct.toStringAsFixed(1)}%';

    final nonZeroSegments = segments
        .where((s) => s.tokens > 0)
        .toList(growable: false);
    final compositionSum = math.max(
      1,
      nonZeroSegments.fold<int>(0, (sum, e) => sum + e.tokens),
    );

    return Positioned.fill(
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): onDismiss},
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => onDismiss(),
                  onSecondaryTapDown: (_) => onDismiss(),
                ),
              ),
              Positioned(
                left: left,
                bottom: bottom,
                width: width,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 130),
                  curve: Curves.easeOutCubic,
                  builder: (ctx, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, 6 * (1 - t)),
                      child: child,
                    ),
                  ),
                  child: UiPopoverSurface(
                    key: popoverKey,
                    width: width,
                    radius: 12,
                    padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 11,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: formatTextStudioTokens(totalTokens),
                                      style: UiText.mono(
                                        19,
                                        weight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                    ),
                                    TextSpan(
                                      text:
                                          ' / ${formatTextStudioTokens(window)} tokens',
                                      style: UiText.mono(11.5, color: c.faint),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: .11),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: statusColor.withValues(alpha: .26),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 5,
                                children: [
                                  Container(
                                    width: 5.5,
                                    height: 5.5,
                                    decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  Text(
                                    '$pctLabel · $statusLabel',
                                    style: UiText.mono(
                                      10.5,
                                      weight: FontWeight.w500,
                                      color: statusColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 5,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '窗口总水位',
                                  style: UiText.sans(10.5, color: c.muted),
                                ),
                                const Spacer(),
                                if (threshold != null) ...[
                                  Text(
                                    '自动压缩 ${(threshold * 100).round()}%',
                                    style: UiText.mono(
                                      10,
                                      color: p.warn.withValues(alpha: .9),
                                    ),
                                  ),
                                  Text(
                                    ' · ',
                                    style: UiText.mono(10, color: c.faint),
                                  ),
                                ],
                                Text(
                                  '余量 ${formatTextStudioTokens(remaining)}',
                                  style: UiText.mono(10.5, color: c.muted),
                                ),
                              ],
                            ),
                            SizedBox(
                              height: 11,
                              child: CustomPaint(
                                painter: _WindowWatermarkPainter(
                                  ratio: ratio,
                                  threshold: threshold,
                                  trackColor: c.dark
                                      ? const Color(0xFF1F1F24)
                                      : c.control,
                                  fillColor: isCritical
                                      ? p.critical
                                      : isWarn
                                      ? p.warn
                                      : p.board,
                                  tickColor: p.warn.withValues(alpha: .72),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (nonZeroSegments.isNotEmpty) ...[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 5,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '已用构成（按 ${formatTextStudioTokens(compositionSum)} 拆分）',
                                    style: UiText.sans(10.5, color: c.muted),
                                  ),
                                  const Spacer(),
                                  Text(
                                    extraOverheadTokens > 50
                                        ? '含会话历史 +${formatTextStudioTokens(extraOverheadTokens)}'
                                        : '${nonZeroSegments.length} 个注入段',
                                    style: UiText.mono(10, color: c.faint),
                                  ),
                                ],
                              ),
                              SizedBox(
                                height: 6.5,
                                child: CustomPaint(
                                  painter: _CompositionBarPainter(
                                    segments: nonZeroSegments,
                                    total: compositionSum,
                                    highlightedId: null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            spacing: 6,
                            children: [
                              for (final seg in segments)
                                Expanded(
                                  child: _SegmentMetricTile(
                                    segment: seg,
                                    pct: seg.tokens <= 0
                                        ? 0
                                        : ((seg.tokens / compositionSum) * 100)
                                              .round(),
                                    selected: false,
                                    dimmed: false,
                                    onTap: null,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
