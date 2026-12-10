import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'text_pixel_icon.dart';

/// 格式化目标门槛文案（例如 `DC 14`、`<= 55`、`7 / 10+`、`3+`），`raw` 或无目标返回空串。
String formatRollTarget(
  TextRollCompareMode compare,
  int? dc,
  int? partialDc,
) {
  if (compare == TextRollCompareMode.raw || dc == null) return '';
  return switch (compare) {
    TextRollCompareMode.gte => 'DC $dc',
    TextRollCompareMode.gt => '> $dc',
    TextRollCompareMode.lte => '<= $dc',
    TextRollCompareMode.lt => '< $dc',
    TextRollCompareMode.pool => '$dc+',
    TextRollCompareMode.tiered =>
      partialDc != null ? '$partialDc / $dc+' : 'DC $dc',
    TextRollCompareMode.raw => '',
  };
}

/// 检定结算等级本地化短标。
String rollVerdictLabel(AppLocalizations l, TextRollVerdict verdict) =>
    switch (verdict) {
      TextRollVerdict.critSuccess => l.textStudio_rollVerdictCritSuccess,
      TextRollVerdict.extremeSuccess => l.textStudio_rollVerdictExtremeSuccess,
      TextRollVerdict.hardSuccess => l.textStudio_rollVerdictHardSuccess,
      TextRollVerdict.success => l.textStudio_rollVerdictSuccess,
      TextRollVerdict.partialSuccess => l.textStudio_rollVerdictPartialSuccess,
      TextRollVerdict.failure => l.textStudio_rollVerdictFailure,
      TextRollVerdict.critFailure => l.textStudio_rollVerdictCritFailure,
      TextRollVerdict.raw => l.textStudio_rollVerdictRaw,
    };

/// 检定结算等级对应的主题语义色。
Color rollVerdictColor(
  UiColors c,
  TextRollVerdict verdict,
  Color fallbackTone,
) => switch (verdict) {
  TextRollVerdict.critSuccess ||
  TextRollVerdict.extremeSuccess ||
  TextRollVerdict.hardSuccess ||
  TextRollVerdict.success => c.ok,
  TextRollVerdict.partialSuccess => c.warn,
  TextRollVerdict.failure || TextRollVerdict.critFailure => c.error,
  TextRollVerdict.raw => fallbackTone,
};

String _formatWinPercent(double p) {
  final pct = (p * 100.0).clamp(0.0, 100.0);
  if (pct <= 0.0001) return '0.00%';
  if (pct >= 99.999) return '100%';
  if (pct < 1.0) return '${pct.toStringAsFixed(2)}%';
  return '${pct.toStringAsFixed(1)}%';
}

String _formatModifierChip(TextDiceModifier m) {
  final sign = m.value >= 0 ? '+${m.value}' : '${m.value}';
  return m.label.isEmpty ? sign : '$sign ${m.label}';
}

enum _RollPhase { idle, rolling, settled }

/// 居中非满行的待投掷检定卡（位于 A2 动态事件条之上），支持 1 常驻默认 (`plaque`) + 6 场景特化形态。
class TextPendingRollCheckCard extends StatefulWidget {
  const TextPendingRollCheckCard({
    super.key,
    required this.check,
    required this.onResolved,
    required this.onDismiss,
    this.disabled = false,
    this.reducedMotion = false,
    this.random,
    this.previewResolved,
    this.onPlayRollSfx,
  });

  final TextPendingRollCheck check;
  final ValueChanged<TextRollCheckResult> onResolved;
  final VoidCallback onDismiss;
  final bool disabled;
  final bool reducedMotion;
  final math.Random? random;

  /// 仅供视觉回归 / 预览直接展示落定盖章态，不影响真实运行交互。
  final TextRollCheckResult? previewResolved;

  /// 触发检定卡物理滚动音与大成功/大失败尾音。
  final ValueChanged<String>? onPlayRollSfx;

  @override
  State<TextPendingRollCheckCard> createState() =>
      _TextPendingRollCheckCardState();
}

class _TextPendingRollCheckCardState extends State<TextPendingRollCheckCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  _RollPhase _phase = _RollPhase.idle;
  TextRollCheckResult? _resolved;
  Timer? _commitTimer;
  var _hoverTrigger = false;
  int _scrambleSeed = 7;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..addStatusListener(_onAnimStatus);
    if (widget.previewResolved != null) {
      _resolved = widget.previewResolved;
      _phase = _RollPhase.settled;
      _anim.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant TextPendingRollCheckCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.check.id != widget.check.id) {
      _commitTimer?.cancel();
      _commitTimer = null;
      _anim.stop();
      _anim.value = 0;
      if (widget.previewResolved != null) {
        _resolved = widget.previewResolved;
        _phase = _RollPhase.settled;
        _anim.value = 1.0;
      } else {
        _resolved = null;
        _phase = _RollPhase.idle;
      }
    }
  }

  @override
  void dispose() {
    _commitTimer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  String _startSfxForStyle(TextRollCheckStyle style) => switch (style) {
    TextRollCheckStyle.plaque || TextRollCheckStyle.horizon => 'dice',
    TextRollCheckStyle.crest || TextRollCheckStyle.tumbler => 'tumbler',
    TextRollCheckStyle.wheel => 'wheel',
    TextRollCheckStyle.ticket || TextRollCheckStyle.lot => 'card_shuffle',
  };

  String _verdictSfxForStyle(
    TextRollCheckStyle style, {
    required bool isCritSuccess,
  }) => switch (style) {
    TextRollCheckStyle.tumbler || TextRollCheckStyle.ticket =>
      isCritSuccess ? 'crit_mech' : 'fumble_mech',
    TextRollCheckStyle.crest || TextRollCheckStyle.lot =>
      isCritSuccess ? 'crit_mystic' : 'fumble_mystic',
    TextRollCheckStyle.plaque ||
    TextRollCheckStyle.horizon ||
    TextRollCheckStyle.wheel => isCritSuccess ? 'crit' : 'fumble',
  };

  void _emitVerdictSfx(TextRollCheckResult res) {
    final play = widget.onPlayRollSfx;
    if (play == null) return;
    if (res.verdict == TextRollVerdict.critSuccess) {
      play(_verdictSfxForStyle(widget.check.style, isCritSuccess: true));
    } else if (res.verdict == TextRollVerdict.critFailure) {
      play(_verdictSfxForStyle(widget.check.style, isCritSuccess: false));
    }
  }

  void _onAnimStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed ||
        !mounted ||
        _phase != _RollPhase.rolling) {
      return;
    }
    final res = _resolved;
    if (res == null) return;
    setState(() => _phase = _RollPhase.settled);
    _emitVerdictSfx(res);
    _commitTimer?.cancel();
    _commitTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) widget.onResolved(res);
    });
  }

  void _triggerRoll() {
    if (widget.disabled || _phase != _RollPhase.idle) return;
    final result = TextDiceEngine.evaluate(
      widget.check,
      isAuto: false,
      hidden: false,
      random: widget.random,
    );
    _resolved = result;
    _scrambleSeed = (result.total.abs() + 13) % 97 + 3;
    widget.onPlayRollSfx?.call(_startSfxForStyle(widget.check.style));
    final skipAnim =
        widget.reducedMotion || MediaQuery.disableAnimationsOf(context);
    if (skipAnim) {
      setState(() {
        _phase = _RollPhase.settled;
        _anim.value = 1.0;
      });
      _emitVerdictSfx(result);
      widget.onResolved(result);
      return;
    }
    setState(() => _phase = _RollPhase.rolling);
    _anim.forward(from: 0);
  }

  int _rollingDisplayNumber(double t) {
    final parsed = TextDiceEngine.parse(widget.check.expr);
    final res = _resolved;
    if (t > 0.92 && res != null) return res.total;
    final step = (t * 14).floor();
    final mod = widget.check.modifierSum + parsed.constant;
    if (parsed.sides == 1) {
      final frac = Curves.easeOutCubic.transform(t);
      return ((parsed.count * frac).round() + mod).clamp(1, parsed.count + mod);
    }
    final maxFace = math.min(math.max(parsed.sides, 2), 999);
    final raw = ((step * 37 + _scrambleSeed * 17) % maxFace) + 1;
    return raw + mod;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final baseTone = resolveNarrativeToneColor(c, widget.check.tone);
    final activeTone = _phase == _RollPhase.settled && _resolved != null
        ? rollVerdictColor(c, _resolved!.verdict, baseTone)
        : baseTone;

    return Padding(
      key: Key('text-studio-pending-roll-${widget.check.style.name}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Center(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 600.0;
            return AnimatedBuilder(
              animation: _anim,
              builder: (context, _) {
                final t = _anim.value;
                return switch (widget.check.style) {
                  TextRollCheckStyle.plaque => _buildPlaque(
                    c,
                    l,
                    activeTone,
                    maxW,
                    t,
                  ),
                  TextRollCheckStyle.horizon => _buildHorizon(
                    c,
                    l,
                    activeTone,
                    maxW,
                    t,
                  ),
                  TextRollCheckStyle.crest => _buildCrest(
                    c,
                    l,
                    activeTone,
                    maxW,
                    t,
                  ),
                  TextRollCheckStyle.ticket => _buildTicket(
                    c,
                    l,
                    activeTone,
                    maxW,
                    t,
                  ),
                  TextRollCheckStyle.tumbler => _buildTumbler(
                    c,
                    l,
                    activeTone,
                    maxW,
                    t,
                  ),
                  TextRollCheckStyle.wheel => _buildWheel(
                    c,
                    l,
                    activeTone,
                    maxW,
                    t,
                  ),
                  TextRollCheckStyle.lot => _buildLot(
                    c,
                    l,
                    activeTone,
                    maxW,
                    t,
                  ),
                };
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildSkipBtn(UiColors c, AppLocalizations l) => Tooltip(
    message: l.textStudio_rollSkipTip,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const Key('text-studio-roll-skip-btn'),
        behavior: HitTestBehavior.opaque,
        onTap: _phase == _RollPhase.rolling ? null : widget.onDismiss,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(Icons.close_rounded, size: 14, color: c.faint),
        ),
      ),
    ),
  );

  Widget _buildModifiersInline(
    UiColors c, {
    WrapAlignment alignment = WrapAlignment.start,
  }) {
    final mods = widget.check.modifiers;
    if (mods.isEmpty) return const SizedBox.shrink();
    return Wrap(
      alignment: alignment,
      spacing: 8,
      runSpacing: 2,
      children: [
        for (final m in mods)
          Text(
            _formatModifierChip(m),
            style: UiText.mono(
              11,
              weight: FontWeight.w500,
              color: m.value >= 0
                  ? c.ok.withValues(alpha: .92)
                  : c.error.withValues(alpha: .92),
            ),
          ),
      ],
    );
  }

  // ==================== 1. PLAQUE (默认常驻 · 方案 A 桌游命运签) ====================
  Widget _buildPlaque(
    UiColors c,
    AppLocalizations l,
    Color tone,
    double maxW,
    double t,
  ) {
    final target = formatRollTarget(
      widget.check.compare,
      widget.check.dc,
      widget.check.partialDc,
    );
    final res = _resolved;
    final bigText = switch (_phase) {
      _RollPhase.idle => target.isNotEmpty ? target : widget.check.expr,
      _RollPhase.rolling => '${_rollingDisplayNumber(t)}',
      _RollPhase.settled => '${res!.total}',
    };
    final actionText = switch (_phase) {
      _RollPhase.idle => l.textStudio_rollActionFate,
      _RollPhase.rolling => l.textStudio_rollActionRolling,
      _RollPhase.settled => rollVerdictLabel(l, res!.verdict),
    };

    return Container(
      width: math.min(316.0, maxW),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tone.withValues(
            alpha: _phase == _RollPhase.settled ? .58 : .34,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: tone.withValues(alpha: c.dark ? .14 : .08),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 10, 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1.5),
                  child: TextPixelIcon(
                    iconKey: widget.check.effectiveIcon,
                    size: 15,
                    color: tone,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.check.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                      height: 1.35,
                    ),
                  ),
                ),
                _buildSkipBtn(c, l),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
            decoration: BoxDecoration(
              color: c.panel.withValues(alpha: c.dark ? .72 : .85),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.border.withValues(alpha: .72)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.check.expr,
                  style: UiText.mono(11, weight: FontWeight.w500, color: c.muted),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 36,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      bigText,
                      style: UiText.mono(
                        28,
                        weight: FontWeight.w700,
                        color: _phase == _RollPhase.idle
                            ? c.ink.withValues(alpha: .94)
                            : tone,
                      ),
                    ),
                  ),
                ),
                if (widget.check.modifiers.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  _buildModifiersInline(c, alignment: WrapAlignment.center),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: MouseRegion(
              cursor: _phase == _RollPhase.idle
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              onEnter: (_) => setState(() => _hoverTrigger = true),
              onExit: (_) => setState(() => _hoverTrigger = false),
              child: GestureDetector(
                key: const Key('text-studio-roll-trigger-btn'),
                behavior: HitTestBehavior.opaque,
                onTap: _triggerRoll,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  height: 35,
                  decoration: BoxDecoration(
                    color: tone.withValues(
                      alpha: _hoverTrigger && _phase == _RollPhase.idle
                          ? .24
                          : .15,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: tone.withValues(
                        alpha: _hoverTrigger && _phase == _RollPhase.idle
                            ? .72
                            : .46,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 7,
                    children: [
                      TextPixelIcon(iconKey: 'dice', size: 14, color: tone),
                      Text(
                        actionText,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w600,
                          color: tone,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== 2. HORIZON (方案 E · 命运刻度轨) ====================
  Widget _buildHorizon(
    UiColors c,
    AppLocalizations l,
    Color tone,
    double maxW,
    double t,
  ) {
    final target = formatRollTarget(
      widget.check.compare,
      widget.check.dc,
      widget.check.partialDc,
    );
    final winRate = _formatWinPercent(widget.check.estimatedWinProbability);
    final thresholdFrac = widget.check.horizonThresholdFraction;
    final res = _resolved;
    final double targetPos;
    if (res == null) {
      targetPos = 0.12;
    } else if (res.verdict.isPass) {
      targetPos = (thresholdFrac + (1.0 - thresholdFrac) * 0.56).clamp(
        0.10,
        0.92,
      );
    } else {
      targetPos = (thresholdFrac * 0.44).clamp(0.08, 0.86);
    }
    final cursorFrac = switch (_phase) {
      _RollPhase.idle => 0.11,
      _RollPhase.rolling =>
        0.11 + (targetPos - 0.11) * Curves.easeOutCubic.transform(t),
      _RollPhase.settled => targetPos,
    };
    final cursorLabel = switch (_phase) {
      _RollPhase.idle => '?',
      _RollPhase.rolling => '${_rollingDisplayNumber(t)}',
      _RollPhase.settled => '${res!.total}',
    };
    final actionText = switch (_phase) {
      _RollPhase.idle => l.textStudio_rollActionRoll,
      _RollPhase.rolling => l.textStudio_rollActionRolling,
      _RollPhase.settled => rollVerdictLabel(l, res!.verdict),
    };

    return Container(
      width: math.min(440.0, maxW),
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tone.withValues(alpha: .38)),
        boxShadow: [
          BoxShadow(
            color: tone.withValues(alpha: c.dark ? .12 : .06),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TextPixelIcon(
                iconKey: widget.check.effectiveIcon,
                size: 15,
                color: tone,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  widget.check.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12.5,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                l.textStudio_rollWinRate(winRate),
                style: UiText.mono(11, weight: FontWeight.w600, color: tone),
              ),
              const SizedBox(width: 4),
              _buildSkipBtn(c, l),
            ],
          ),
          const SizedBox(height: 9),
          SizedBox(
            height: 36,
            child: LayoutBuilder(
              builder: (context, trackBox) {
                final w = trackBox.maxWidth;
                const cursorW = 36.0;
                final cursorLeft = (cursorFrac * (w - cursorW))
                    .clamp(6.0, math.max(6.0, w - cursorW - 6.0))
                    .toDouble();
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _HorizonTrackPainter(
                          c: c,
                          tone: tone,
                          thresholdFrac: thresholdFrac,
                        ),
                      ),
                    ),
                    if (target.isNotEmpty)
                      Positioned(
                        right: 10,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: w * 0.45),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                target,
                                style: UiText.mono(
                                  11.5,
                                  weight: FontWeight.w700,
                                  color: tone,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: cursorLeft,
                      top: 6,
                      width: cursorW,
                      height: 24,
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: c.card,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: tone.withValues(alpha: .82),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: tone.withValues(alpha: .28),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            cursorLabel,
                            style: UiText.mono(
                              12,
                              weight: FontWeight.w700,
                              color: tone,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Text(
                widget.check.expr,
                style: UiText.mono(11.5, weight: FontWeight.w600, color: c.ink),
              ),
              if (widget.check.modifiers.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(child: _buildModifiersInline(c)),
              ] else
                const Spacer(),
              const SizedBox(width: 8),
              MouseRegion(
                cursor: _phase == _RollPhase.idle
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                onEnter: (_) => setState(() => _hoverTrigger = true),
                onExit: (_) => setState(() => _hoverTrigger = false),
                child: GestureDetector(
                  key: const Key('text-studio-roll-trigger-btn'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _triggerRoll,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: tone.withValues(
                        alpha: _hoverTrigger && _phase == _RollPhase.idle
                            ? .20
                            : .10,
                      ),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: tone.withValues(alpha: .42)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        TextPixelIcon(iconKey: 'dice', size: 13, color: tone),
                        Text(
                          actionText,
                          style: UiText.sans(
                            11.5,
                            weight: FontWeight.w600,
                            color: tone,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== 3. CREST (方案 F · 晶印双翼) ====================
  Widget _buildCrest(
    UiColors c,
    AppLocalizations l,
    Color tone,
    double maxW,
    double t,
  ) {
    final target = formatRollTarget(
      widget.check.compare,
      widget.check.dc,
      widget.check.partialDc,
    );
    final res = _resolved;
    final pulse = _phase == _RollPhase.rolling
        ? 1.0 + 0.05 * math.sin(t * math.pi * 8)
        : 1.0;

    return SizedBox(
      width: math.min(480.0, maxW),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 左无框铭文翼
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        widget.check.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                          height: 1.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextPixelIcon(
                      iconKey: widget.check.effectiveIcon,
                      size: 14,
                      color: tone,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        tone.withValues(alpha: 0),
                        tone.withValues(alpha: .42),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                if (widget.check.modifiers.isNotEmpty)
                  _buildModifiersInline(c, alignment: WrapAlignment.end)
                else
                  Text(
                    widget.check.expr,
                    style: UiText.mono(11, color: c.muted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          // 中央八角棱晶按钮
          MouseRegion(
            cursor: _phase == _RollPhase.idle
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => setState(() => _hoverTrigger = true),
            onExit: (_) => setState(() => _hoverTrigger = false),
            child: GestureDetector(
              key: const Key('text-studio-roll-trigger-btn'),
              behavior: HitTestBehavior.opaque,
              onTap: _triggerRoll,
              child: Transform.scale(
                scale: pulse,
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: CustomPaint(
                    painter: _OctagonCrestPainter(
                      c: c,
                      tone: tone,
                      highlighted:
                          _hoverTrigger || _phase != _RollPhase.idle,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_phase == _RollPhase.idle) ...[
                              TextPixelIcon(
                                iconKey: 'dice',
                                size: 17,
                                color: tone,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                l.textStudio_rollActionRoll,
                                style: UiText.sans(
                                  11,
                                  weight: FontWeight.w600,
                                  color: tone,
                                ),
                              ),
                            ] else if (_phase == _RollPhase.rolling) ...[
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${_rollingDisplayNumber(t)}',
                                  style: UiText.mono(
                                    21,
                                    weight: FontWeight.w700,
                                    color: tone,
                                  ),
                                ),
                              ),
                            ] else ...[
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${res!.total}',
                                  style: UiText.mono(
                                    20,
                                    weight: FontWeight.w700,
                                    color: tone,
                                  ),
                                ),
                              ),
                              Text(
                                res.verdict.isPass ? 'PASS' : 'FAIL',
                                style: UiText.mono(
                                  9.5,
                                  weight: FontWeight.w700,
                                  color: tone.withValues(alpha: .88),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          // 右无框铭文翼
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            target.isNotEmpty ? target : widget.check.expr,
                            style: UiText.mono(
                              12.5,
                              weight: FontWeight.w700,
                              color: tone,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _buildSkipBtn(c, l),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        tone.withValues(alpha: .42),
                        tone.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                if (_phase == _RollPhase.settled && res != null)
                  Text(
                    rollVerdictLabel(l, res.verdict),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: tone,
                    ),
                  )
                else
                  Text(
                    widget.check.expr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.mono(11, color: c.muted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== 4. TICKET (方案 G · 点阵命运票根) ====================
  Widget _buildTicket(
    UiColors c,
    AppLocalizations l,
    Color tone,
    double maxW,
    double t,
  ) {
    final target = formatRollTarget(
      widget.check.compare,
      widget.check.dc,
      widget.check.partialDc,
    );
    final res = _resolved;
    final tearProgress = switch (_phase) {
      _RollPhase.idle => 0.0,
      _RollPhase.rolling => Curves.easeOutBack.transform(t.clamp(0.0, 1.0)),
      _RollPhase.settled => 1.0,
    };
    final width = math.min(436.0, maxW);

    return SizedBox(
      width: width,
      child: CustomPaint(
        painter: _TicketShellPainter(
          c: c,
          tone: tone,
          splitRatio: 0.67,
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 左侧主券
              Expanded(
                flex: 67,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(15, 11, 14, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          TextPixelIcon(
                            iconKey: widget.check.effectiveIcon,
                            size: 13.5,
                            color: tone,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'CHECK · ${widget.check.expr.toUpperCase()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.mono(
                                10.5,
                                weight: FontWeight.w600,
                                color: c.muted,
                              ),
                            ),
                          ),
                          _buildSkipBtn(c, l),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        widget.check.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                          height: 1.35,
                        ),
                      ),
                      if (widget.check.modifiers.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _buildModifiersInline(c),
                      ],
                    ],
                  ),
                ),
              ),
              // 右侧可撕副券（FittedBox 确保 DC 99999999 绝不断行）
              Expanded(
                flex: 33,
                child: Transform.translate(
                  offset: Offset(tearProgress * 5.0, tearProgress * 2.5),
                  child: Transform.rotate(
                    angle: tearProgress * 0.035,
                    child: MouseRegion(
                      cursor: _phase == _RollPhase.idle
                          ? SystemMouseCursors.click
                          : SystemMouseCursors.basic,
                      onEnter: (_) => setState(() => _hoverTrigger = true),
                      onExit: (_) => setState(() => _hoverTrigger = false),
                      child: GestureDetector(
                        key: const Key('text-studio-roll-trigger-btn'),
                        behavior: HitTestBehavior.opaque,
                        onTap: _triggerRoll,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 12, 12, 12),
                          decoration: BoxDecoration(
                            color: tone.withValues(
                              alpha: _hoverTrigger && _phase == _RollPhase.idle
                                  ? .15
                                  : .08,
                            ),
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(11),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  switch (_phase) {
                                    _RollPhase.idle =>
                                      target.isNotEmpty
                                          ? target
                                          : widget.check.expr,
                                    _RollPhase.rolling =>
                                      '${_rollingDisplayNumber(t)}',
                                    _RollPhase.settled => '${res!.total}',
                                  },
                                  maxLines: 1,
                                  softWrap: false,
                                  style: UiText.mono(
                                    17,
                                    weight: FontWeight.w700,
                                    color: tone,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              if (_phase == _RollPhase.settled && res != null)
                                Transform.rotate(
                                  angle: -0.08,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: tone.withValues(alpha: .78),
                                        width: 1.2,
                                      ),
                                    ),
                                    child: Text(
                                      res.verdict.isPass ? 'PASS' : 'FAIL',
                                      style: UiText.mono(
                                        10,
                                        weight: FontWeight.w700,
                                        color: tone,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 4,
                                  children: [
                                    TextPixelIcon(
                                      iconKey: 'dice',
                                      size: 12,
                                      color: tone,
                                    ),
                                    Flexible(
                                      child: Text(
                                        _phase == _RollPhase.rolling
                                            ? l.textStudio_rollActionRolling
                                            : l.textStudio_rollActionTear,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: UiText.sans(
                                          11,
                                          weight: FontWeight.w600,
                                          color: tone,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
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

  // ==================== 5. TUMBLER (方案 H · 机械滚筒视窗) ====================
  Widget _buildTumbler(
    UiColors c,
    AppLocalizations l,
    Color tone,
    double maxW,
    double t,
  ) {
    final target = formatRollTarget(
      widget.check.compare,
      widget.check.dc,
      widget.check.partialDc,
    );
    final res = _resolved;
    final centerNum = switch (_phase) {
      _RollPhase.idle => '??',
      _RollPhase.rolling => '${_rollingDisplayNumber(t)}',
      _RollPhase.settled => '${res!.total}',
    };
    final int baseNeighbor = switch (_phase) {
      _RollPhase.idle => 14,
      _RollPhase.rolling => _rollingDisplayNumber(t),
      _RollPhase.settled => res!.total,
    };
    final drumDy = _phase == _RollPhase.rolling
        ? math.sin(t * math.pi * 16) * 4.0 * (1.0 - t * 0.7)
        : 0.0;
    final leverDip = _phase == _RollPhase.rolling
        ? math.sin(t * math.pi) * 4.0
        : 0.0;

    return Container(
      width: math.min(444.0, maxW),
      padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tone.withValues(alpha: .38)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    TextPixelIcon(
                      iconKey: widget.check.effectiveIcon,
                      size: 14.5,
                      color: tone,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        widget.check.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Text(
                      widget.check.expr,
                      style: UiText.mono(
                        11.5,
                        weight: FontWeight.w600,
                        color: c.ink.withValues(alpha: .88),
                      ),
                    ),
                    if (target.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text('·', style: UiText.mono(11, color: c.faint)),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            target,
                            style: UiText.mono(
                              11.5,
                              weight: FontWeight.w700,
                              color: tone,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (widget.check.modifiers.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _buildModifiersInline(c),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          // 3D 内凹数字滚筒 + 拨杆
          Container(
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: tone.withValues(alpha: .42)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 66,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        c.bg.withValues(alpha: c.dark ? .95 : .88),
                        c.panel,
                        c.bg.withValues(alpha: c.dark ? .95 : .88),
                      ],
                    ),
                  ),
                  child: ClipRect(
                    child: Transform.translate(
                      offset: Offset(0, drumDy),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${math.max(1, baseNeighbor - 1)}',
                            maxLines: 1,
                            style: UiText.mono(
                              9.5,
                              color: c.faint.withValues(alpha: .55),
                            ),
                          ),
                          Container(
                            height: 22,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              border: Border.symmetric(
                                horizontal: BorderSide(
                                  color: c.border.withValues(alpha: .65),
                                  width: 0.7,
                                ),
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                centerNum,
                                style: UiText.mono(
                                  15.5,
                                  weight: FontWeight.w700,
                                  color: tone,
                                ),
                              ),
                            ),
                          ),
                          Text(
                            '${baseNeighbor + 1}',
                            maxLines: 1,
                            style: UiText.mono(
                              9.5,
                              color: c.faint.withValues(alpha: .55),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                MouseRegion(
                  cursor: _phase == _RollPhase.idle
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  onEnter: (_) => setState(() => _hoverTrigger = true),
                  onExit: (_) => setState(() => _hoverTrigger = false),
                  child: GestureDetector(
                    key: const Key('text-studio-roll-trigger-btn'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _triggerRoll,
                    child: Container(
                      width: 44,
                      decoration: BoxDecoration(
                        color: tone.withValues(
                          alpha: _hoverTrigger && _phase == _RollPhase.idle
                              ? .24
                              : .14,
                        ),
                        border: Border(
                          left: BorderSide(color: tone.withValues(alpha: .34)),
                        ),
                      ),
                      child: Transform.translate(
                        offset: Offset(0, leverDip),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 3,
                          children: [
                            TextPixelIcon(
                              iconKey: 'dice',
                              size: 13,
                              color: tone,
                            ),
                            Text(
                              _phase == _RollPhase.settled && res != null
                                  ? (res.verdict.isPass ? 'OK' : 'NO')
                                  : l.textStudio_rollActionSpin,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                10,
                                weight: FontWeight.w600,
                                color: tone,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          _buildSkipBtn(c, l),
        ],
      ),
    );
  }

  // ==================== 6. WHEEL (方案 I · 命运轮盘) ====================
  Widget _buildWheel(
    UiColors c,
    AppLocalizations l,
    Color tone,
    double maxW,
    double t,
  ) {
    final target = formatRollTarget(
      widget.check.compare,
      widget.check.dc,
      widget.check.partialDc,
    );
    final winProb = widget.check.estimatedWinProbability;
    final winRate = _formatWinPercent(winProb);
    final res = _resolved;
    final passSweep = (winProb.clamp(0.02, 0.98)) * math.pi * 2;
    // 成功扇区从 -pi/2 开始顺时针占 passSweep
    final double landingAngle;
    if (res == null) {
      landingAngle = -math.pi / 2;
    } else if (res.verdict.isPass) {
      landingAngle = -math.pi / 2 + passSweep * 0.52;
    } else {
      landingAngle =
          -math.pi / 2 + passSweep + (math.pi * 2 - passSweep) * 0.52;
    }
    final needleAngle = switch (_phase) {
      _RollPhase.idle => -math.pi / 2,
      _RollPhase.rolling =>
        -math.pi / 2 +
            (math.pi * 4 + (landingAngle + math.pi / 2)) *
                Curves.easeOutCubic.transform(t),
      _RollPhase.settled => landingAngle,
    };

    return Container(
      width: math.min(428.0, maxW),
      padding: const EdgeInsets.fromLTRB(13, 11, 11, 11),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tone.withValues(alpha: .38)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          MouseRegion(
            cursor: _phase == _RollPhase.idle
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => setState(() => _hoverTrigger = true),
            onExit: (_) => setState(() => _hoverTrigger = false),
            child: GestureDetector(
              key: const Key('text-studio-roll-trigger-btn'),
              behavior: HitTestBehavior.opaque,
              onTap: _triggerRoll,
              child: SizedBox(
                width: 76,
                height: 76,
                child: CustomPaint(
                  painter: _DestinyWheelPainter(
                    c: c,
                    tone: tone,
                    winProb: winProb,
                    needleAngle: needleAngle,
                  ),
                  child: Center(
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.card,
                        shape: BoxShape.circle,
                        border: Border.all(color: tone.withValues(alpha: .55)),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Text(
                            switch (_phase) {
                              _RollPhase.idle => '?',
                              _RollPhase.rolling =>
                                '${_rollingDisplayNumber(t)}',
                              _RollPhase.settled => '${res!.total}',
                            },
                            style: UiText.mono(
                              12,
                              weight: FontWeight.w700,
                              color: tone,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    TextPixelIcon(
                      iconKey: widget.check.effectiveIcon,
                      size: 14,
                      color: tone,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.check.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    _buildSkipBtn(c, l),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    Text(
                      widget.check.expr,
                      style: UiText.mono(11, color: c.muted),
                    ),
                    if (target.isNotEmpty)
                      Text(
                        target,
                        style: UiText.mono(
                          11,
                          weight: FontWeight.w700,
                          color: tone,
                        ),
                      ),
                    Text(
                      l.textStudio_rollWinRate(winRate),
                      style: UiText.mono(11, color: c.muted),
                    ),
                  ],
                ),
                if (widget.check.modifiers.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _buildModifiersInline(c),
                ],
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: GestureDetector(
                    onTap: _triggerRoll,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tone.withValues(alpha: .13),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: tone.withValues(alpha: .40)),
                      ),
                      child: Text(
                        switch (_phase) {
                          _RollPhase.idle => l.textStudio_rollActionSpin,
                          _RollPhase.rolling => l.textStudio_rollActionRolling,
                          _RollPhase.settled =>
                            rollVerdictLabel(l, res!.verdict),
                        },
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: tone,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==================== 7. LOT (方案 J · 东方灵签) ====================
  Widget _buildLot(
    UiColors c,
    AppLocalizations l,
    Color tone,
    double maxW,
    double t,
  ) {
    final target = formatRollTarget(
      widget.check.compare,
      widget.check.dc,
      widget.check.partialDc,
    );
    final res = _resolved;
    final shakeX = _phase == _RollPhase.rolling
        ? math.sin(t * math.pi * 22) * 3.2 * (1.0 - t * 0.5)
        : 0.0;
    final popY = switch (_phase) {
      _RollPhase.idle => 0.0,
      _RollPhase.rolling => -6.0 * Curves.easeOut.transform(t),
      _RollPhase.settled => -6.0,
    };

    return Container(
      width: math.min(368.0, maxW),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: tone.withValues(alpha: .45)),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: tone.withValues(alpha: .20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TextPixelIcon(
                  iconKey: widget.check.effectiveIcon,
                  size: 14.5,
                  color: tone,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    widget.check.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                _buildSkipBtn(c, l),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 灵签竹签视觉舞台
                Transform.translate(
                  offset: Offset(shakeX, popY),
                  child: Container(
                    width: 44,
                    height: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tone.withValues(alpha: .11),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: tone.withValues(alpha: .48)),
                    ),
                    child: _phase == _RollPhase.settled && res != null
                        ? Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: tone, width: 1.4),
                            ),
                            child: Text(
                              res.verdict.isPass ? '吉' : '凶',
                              style: UiText.sans(
                                15,
                                weight: FontWeight.w700,
                                color: tone,
                              ),
                            ),
                          )
                        : TextPixelIcon(
                            iconKey: 'scroll',
                            size: 18,
                            color: tone,
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            widget.check.expr,
                            style: UiText.mono(11.5, color: c.muted),
                          ),
                          if (target.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: Text(
                                '·',
                                style: UiText.mono(11, color: c.faint),
                              ),
                            ),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  target,
                                  style: UiText.mono(
                                    11.5,
                                    weight: FontWeight.w700,
                                    color: tone,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      if (_phase == _RollPhase.settled && res != null)
                        Row(
                          spacing: 6,
                          children: [
                            Text(
                              '${res.total}',
                              style: UiText.mono(
                                17,
                                weight: FontWeight.w700,
                                color: tone,
                              ),
                            ),
                            Text(
                              rollVerdictLabel(l, res.verdict),
                              style: UiText.sans(
                                12,
                                weight: FontWeight.w600,
                                color: tone,
                              ),
                            ),
                          ],
                        )
                      else if (_phase == _RollPhase.rolling)
                        Text(
                          '${_rollingDisplayNumber(t)}',
                          style: UiText.mono(
                            17,
                            weight: FontWeight.w700,
                            color: tone,
                          ),
                        )
                      else if (widget.check.modifiers.isNotEmpty)
                        _buildModifiersInline(c)
                      else
                        Text(
                          l.textStudio_rollNoModifiers,
                          style: UiText.sans(11, color: c.faint),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            MouseRegion(
              cursor: _phase == _RollPhase.idle
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              onEnter: (_) => setState(() => _hoverTrigger = true),
              onExit: (_) => setState(() => _hoverTrigger = false),
              child: GestureDetector(
                key: const Key('text-studio-roll-trigger-btn'),
                behavior: HitTestBehavior.opaque,
                onTap: _triggerRoll,
                child: Container(
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tone.withValues(
                      alpha: _hoverTrigger && _phase == _RollPhase.idle
                          ? .22
                          : .12,
                    ),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: tone.withValues(alpha: .42)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 6,
                    children: [
                      TextPixelIcon(iconKey: 'lotus', size: 13, color: tone),
                      Text(
                        switch (_phase) {
                          _RollPhase.idle => l.textStudio_rollActionLot,
                          _RollPhase.rolling => l.textStudio_rollActionRolling,
                          _RollPhase.settled =>
                            rollVerdictLabel(l, res!.verdict),
                        },
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w600,
                          color: tone,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 画布内自适应内容宽度的紧凑判定结果签（绝不铺满整行，多条自动横向 Wrap，点击展开原始骰面与修正明细）。
class TextRollResultStrip extends StatelessWidget {
  const TextRollResultStrip({super.key, required this.results});

  final List<TextRollCheckResult> results;

  @override
  Widget build(BuildContext context) {
    final visible = results.where((r) => !r.hidden).toList(growable: false);
    if (visible.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final r in visible) _RollResultInlineTag(result: r),
        ],
      ),
    );
  }
}

class _RollResultInlineTag extends StatefulWidget {
  const _RollResultInlineTag({required this.result});

  final TextRollCheckResult result;

  @override
  State<_RollResultInlineTag> createState() => _RollResultInlineTagState();
}

class _RollResultInlineTagState extends State<_RollResultInlineTag> {
  var _expanded = false;
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final r = widget.result;
    final baseTone = resolveNarrativeToneColor(c, r.tone);
    final vColor = rollVerdictColor(c, r.verdict, baseTone);
    final target = formatRollTarget(r.compare, r.dc, r.partialDc);

    final facesText = r.rolls != null && r.rolls!.isNotEmpty
        ? r.rolls!.join(', ')
        : (r.deterministicOne
              ? '${r.diceCount}×1'
              : '${r.diceCount}d${r.diceSides}≈${r.rawSum}');

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: Key('text-studio-roll-result-${r.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _expanded = !_expanded),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _hover ? c.hover : c.panel.withValues(alpha: .88),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _expanded
                    ? vColor.withValues(alpha: .46)
                    : c.border.withValues(alpha: .9),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextPixelIcon(
                      iconKey: r.effectiveIcon,
                      size: 13.5,
                      color: vColor,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        r.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12,
                          weight: FontWeight.w500,
                          color: c.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        r.expr,
                        style: UiText.mono(10.5, color: c.muted),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      '${r.total}',
                      style: UiText.mono(
                        13,
                        weight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    if (target.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Text(
                        'vs $target',
                        style: UiText.mono(10.5, color: c.faint),
                      ),
                    ],
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: vColor.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: vColor.withValues(alpha: .35),
                        ),
                      ),
                      child: Text(
                        rollVerdictLabel(l, r.verdict),
                        style: UiText.sans(
                          10.5,
                          weight: FontWeight.w600,
                          color: vColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 14,
                      color: c.faint,
                    ),
                  ],
                ),
                if (_expanded) ...[
                  const SizedBox(height: 6),
                  Container(
                    height: 1,
                    color: c.border.withValues(alpha: .65),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 8,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        l.textStudio_rollRawFaces(facesText),
                        style: UiText.mono(11, color: c.muted),
                      ),
                      if (r.exprConstant != 0)
                        Text(
                          r.exprConstant > 0
                              ? '+${r.exprConstant}'
                              : '${r.exprConstant}',
                          style: UiText.mono(11, color: c.muted),
                        ),
                      if (r.modifiers.isEmpty)
                        Text(
                          l.textStudio_rollNoModifiers,
                          style: UiText.sans(11, color: c.faint),
                        )
                      else
                        for (final m in r.modifiers)
                          Text(
                            _formatModifierChip(m),
                            style: UiText.mono(
                              11,
                              color: m.value >= 0 ? c.ok : c.error,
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
    );
  }
}

// ==================== CUSTOM PAINTERS ====================

class _HorizonTrackPainter extends CustomPainter {
  const _HorizonTrackPainter({
    required this.c,
    required this.tone,
    required this.thresholdFrac,
  });

  final UiColors c;
  final Color tone;
  final double thresholdFrac;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(7),
    );
    canvas.save();
    canvas.clipRRect(rr);

    // Base recessed fill
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = c.panel.withValues(alpha: c.dark ? .92 : .85),
    );

    final splitX = (thresholdFrac * size.width).clamp(12.0, size.width - 4.0);
    // Fail zone tint (left of threshold)
    canvas.drawRect(
      Rect.fromLTWH(0, 0, splitX, size.height),
      Paint()..color = c.error.withValues(alpha: c.dark ? .10 : .07),
    );
    // Pass zone tint (right of threshold)
    if (splitX < size.width - 2) {
      canvas.drawRect(
        Rect.fromLTWH(splitX, 0, size.width - splitX, size.height),
        Paint()..color = tone.withValues(alpha: c.dark ? .14 : .10),
      );
    }

    // Subtle vertical ruler ticks
    final tickPaint = Paint()
      ..color = c.faint.withValues(alpha: .32)
      ..strokeWidth = 1;
    const ticks = 16;
    for (var i = 1; i < ticks; i++) {
      final x = size.width * (i / ticks);
      final major = i % 4 == 0;
      final h = major ? 12.0 : 6.0;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        tickPaint,
      );
    }

    // Glowing vertical threshold line
    canvas.drawLine(
      Offset(splitX, 0),
      Offset(splitX, size.height),
      Paint()
        ..color = tone.withValues(alpha: .90)
        ..strokeWidth = 2,
    );

    canvas.restore();
    // Outer track border
    canvas.drawRRect(
      rr,
      Paint()
        ..color = c.border.withValues(alpha: .85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _HorizonTrackPainter old) =>
      old.thresholdFrac != thresholdFrac ||
      old.tone != tone ||
      old.c.dark != c.dark;
}

class _OctagonCrestPainter extends CustomPainter {
  const _OctagonCrestPainter({
    required this.c,
    required this.tone,
    required this.highlighted,
  });

  final UiColors c;
  final Color tone;
  final bool highlighted;

  Path _octPath(Size size, double inset) {
    final w = size.width - inset * 2;
    final h = size.height - inset * 2;
    final cut = math.min(w, h) * 0.27;
    final l = inset;
    final t = inset;
    final r = l + w;
    final b = t + h;
    return Path()
      ..moveTo(l + cut, t)
      ..lineTo(r - cut, t)
      ..lineTo(r, t + cut)
      ..lineTo(r, b - cut)
      ..lineTo(r - cut, b)
      ..lineTo(l + cut, b)
      ..lineTo(l, b - cut)
      ..lineTo(l, t + cut)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final outer = _octPath(size, 1.5);
    canvas.drawPath(
      outer,
      Paint()
        ..shader = RadialGradient(
          colors: [
            tone.withValues(alpha: highlighted ? .22 : .13),
            c.card,
          ],
          radius: 0.9,
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..color = tone.withValues(alpha: highlighted ? .84 : .54)
        ..style = PaintingStyle.stroke
        ..strokeWidth = highlighted ? 1.6 : 1.2,
    );
    final inner = _octPath(size, 5.5);
    canvas.drawPath(
      inner,
      Paint()
        ..color = tone.withValues(alpha: .20)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant _OctagonCrestPainter old) =>
      old.tone != tone ||
      old.highlighted != highlighted ||
      old.c.dark != c.dark;
}

class _TicketShellPainter extends CustomPainter {
  const _TicketShellPainter({
    required this.c,
    required this.tone,
    required this.splitRatio,
  });

  final UiColors c;
  final Color tone;
  final double splitRatio;

  Path _ticketPath(Size size, double notchX) {
    const r = 11.0;
    const nr = 6.0;
    final w = size.width;
    final h = size.height;
    return Path()
      ..moveTo(r, 0)
      ..lineTo(notchX - nr, 0)
      ..arcToPoint(
        Offset(notchX + nr, 0),
        radius: const Radius.circular(nr),
        clockwise: false,
      )
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(notchX + nr, h)
      ..arcToPoint(
        Offset(notchX - nr, h),
        radius: const Radius.circular(nr),
        clockwise: false,
      )
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final notchX = size.width * splitRatio;
    final path = _ticketPath(size, notchX);
    canvas.drawPath(path, Paint()..color = c.card);
    canvas.drawPath(
      path,
      Paint()
        ..color = tone.withValues(alpha: .40)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    // Dashed perforation vertical line
    final dashPaint = Paint()
      ..color = tone.withValues(alpha: .32)
      ..strokeWidth = 1.1;
    var y = 10.0;
    while (y < size.height - 10.0) {
      canvas.drawLine(
        Offset(notchX, y),
        Offset(notchX, math.min(y + 4.0, size.height - 10.0)),
        dashPaint,
      );
      y += 7.5;
    }
  }

  @override
  bool shouldRepaint(covariant _TicketShellPainter old) =>
      old.tone != tone || old.splitRatio != splitRatio || old.c.dark != c.dark;
}

class _DestinyWheelPainter extends CustomPainter {
  const _DestinyWheelPainter({
    required this.c,
    required this.tone,
    required this.winProb,
    required this.needleAngle,
  });

  final UiColors c;
  final Color tone;
  final double winProb;
  final double needleAngle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 5;
    final arcRect = Rect.fromCircle(center: center, radius: radius);

    // Base fail ring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = c.error.withValues(alpha: c.dark ? .26 : .20)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.5,
    );

    // Pass arc proportional to win probability
    final sweep = (winProb.clamp(0.01, 0.99)) * math.pi * 2;
    canvas.drawArc(
      arcRect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..color = tone.withValues(alpha: .88)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.5
        ..strokeCap = StrokeCap.butt,
    );

    // Outer precision hairline
    canvas.drawCircle(
      center,
      radius + 4.5,
      Paint()
        ..color = c.border.withValues(alpha: .72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // Precision tapered needle
    final tip = Offset(
      center.dx + math.cos(needleAngle) * (radius + 1),
      center.dy + math.sin(needleAngle) * (radius + 1),
    );
    canvas.drawLine(
      center,
      tip,
      Paint()
        ..color = c.ink
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(tip, 2.6, Paint()..color = tone);
  }

  @override
  bool shouldRepaint(covariant _DestinyWheelPainter old) =>
      old.needleAngle != needleAngle ||
      old.winProb != winProb ||
      old.tone != tone ||
      old.c.dark != c.dark;
}
