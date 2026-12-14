import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/app_visibility_scope.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_text.dart';
import 'text_pixel_icon.dart';

/// 解析主动世界语义色或 `#RRGGBB` 自定义色，自动按深浅主题钳位明度确保对比度。
Color resolveProactiveToneColor(
  UiColors c,
  String? rawTone, {
  bool urgent = false,
  bool paused = false,
}) => resolveNarrativeToneColor(c, rawTone, urgent: urgent, paused: paused);

/// 主动世界叙事图标（统一复用 204 枚 16×16 三阶微雾像素叙事图标库，零彩色 Emoji）。
class TextProactiveIcon extends StatelessWidget {
  const TextProactiveIcon({
    super.key,
    required this.iconKey,
    required this.color,
    this.size = 15,
  });

  final String iconKey;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return TextPixelIcon(
      iconKey: iconKey,
      color: color,
      size: size,
      fallback: 'timer',
    );
  }
}

class TextProactiveIconPainter extends TextPixelIconPainter {
  const TextProactiveIconPainter({required super.iconKey, required super.color})
    : super(fallback: 'timer');
}

/// 方案 B1 · 主动触发消息的极轻无边框眉标（自动继承事件图标、主题色与自定义短签）。
class TextProactiveBlockEyebrow extends StatelessWidget {
  const TextProactiveBlockEyebrow({super.key, required this.meta});

  final TextProactiveBlockMeta meta;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final tone = resolveProactiveToneColor(c, meta.effectiveTone);
    final label = meta.tag.trim().isNotEmpty
        ? meta.tag.trim()
        : switch (meta.kind) {
            TextProactiveEventKind.deadline =>
              l.textStudio_proactiveTagDeadline,
            TextProactiveEventKind.idle => l.textStudio_proactiveTagIdle,
            TextProactiveEventKind.event => l.textStudio_proactiveTagEvent,
          };
    final tint = tone.withValues(alpha: .90);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          TextProactiveIcon(
            iconKey: meta.effectiveIcon,
            size: 12.5,
            color: tint,
          ),
          Text(
            label,
            style: UiText.sans(11, weight: FontWeight.w500, color: tint),
          ),
        ],
      ),
    );
  }
}

/// 方案 A2 · 独立悬浮世界实时事件条（支持 16 枚单色图标、6 语义色/Hex 与 6 种边框/震字动效）。
class TextProactiveDeadlineStrip extends StatefulWidget {
  const TextProactiveDeadlineStrip({
    super.key,
    required this.event,
    required this.onTogglePause,
    required this.onDismiss,
    this.reducedMotion = false,
  });

  final TextScheduledEvent event;
  final VoidCallback onTogglePause;
  final VoidCallback onDismiss;
  final bool reducedMotion;

  @override
  State<TextProactiveDeadlineStrip> createState() =>
      _TextProactiveDeadlineStripState();
}

class _TextProactiveDeadlineStripState extends State<TextProactiveDeadlineStrip>
    with SingleTickerProviderStateMixin {
  AnimationController? _clock;
  ValueListenable<bool>? _visibility;
  double _elapsedSec = 0;
  double _lastTick = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visibility = AppVisibilityScope.maybeOf(context);
    if (_visibility != visibility) {
      _visibility?.removeListener(_syncClock);
      _visibility = visibility;
      visibility?.addListener(_syncClock);
    }
    _syncClock();
  }

  @override
  void didUpdateWidget(covariant TextProactiveDeadlineStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event.paused != widget.event.paused ||
        oldWidget.event.fx != widget.event.fx ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      _syncClock();
    }
  }

  bool get _shouldAnimate {
    if (widget.event.paused || widget.event.fx == TextProactiveFx.none) {
      return false;
    }
    if (widget.reducedMotion) return false;
    if (MediaQuery.disableAnimationsOf(context)) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    if (_visibility?.value == false) return false;
    return true;
  }

  void _syncClock() {
    if (!mounted) return;
    if (!_shouldAnimate) {
      _clock?.stop();
      return;
    }
    if (_clock == null) {
      _clock = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 60),
      )..addListener(_onTick);
      _lastTick = 0;
    }
    if (!_clock!.isAnimating) {
      _lastTick = _clock!.value;
      _clock!.repeat();
    }
  }

  void _onTick() {
    final cur = _clock!.value;
    var delta = cur - _lastTick;
    if (delta < 0) delta += 1.0;
    _lastTick = cur;
    _elapsedSec += delta * 60.0;
  }

  @override
  void dispose() {
    _visibility?.removeListener(_syncClock);
    _clock?.dispose();
    super.dispose();
  }

  static String _formatRemaining(double seconds) {
    final s = math.max(0, seconds.ceil());
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final ev = widget.event;
    final urgent = !ev.paused && ev.remainingSeconds <= 5.0;
    final color = resolveProactiveToneColor(
      c,
      ev.effectiveTone,
      urgent: urgent,
      paused: ev.paused,
    );
    final animate = _shouldAnimate;

    Widget buildContent(double nowSec) {
      final motion = _computeContentMotion(
        fx: ev.fx,
        nowSec: nowSec,
        urgent: urgent,
        paused: !animate,
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Container(
          color: c.card,
          child: CustomPaint(
            foregroundPainter: _ProactiveStripBorderPainter(
              fx: ev.fx,
              color: color,
              nowSec: nowSec,
              urgent: urgent,
              paused: !animate,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 34,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            boxShadow: ev.paused
                                ? null
                                : [
                                    BoxShadow(
                                      color: color.withValues(alpha: .60),
                                      blurRadius: 6,
                                    ),
                                  ],
                          ),
                        ),
                        const SizedBox(width: 7),
                        Transform.translate(
                          offset: Offset(motion.iconTx, motion.iconTy),
                          child: Transform.scale(
                            scale: motion.iconScale,
                            child: TextProactiveIcon(
                              iconKey: ev.effectiveIcon,
                              size: 14,
                              color: color,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 2),
                            child: Transform.translate(
                              offset: Offset(motion.textTx, motion.textTy),
                              child: Opacity(
                                opacity: motion.textOpacity,
                                child: Text(
                                  ev.label.trim().isNotEmpty
                                      ? ev.label.trim()
                                      : l.textStudio_proactiveTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(
                                    12,
                                    weight: FontWeight.w500,
                                    color: ev.paused
                                        ? c.muted
                                        : c.ink.withValues(alpha: .94),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (ev.paused) ...[
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: c.control,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              l.textStudio_proactivePaused,
                              style: UiText.sans(10.5, color: c.muted),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Text(
                          _formatRemaining(ev.remainingSeconds),
                          key: const Key('text-studio-deadline-timer'),
                          style: UiText.mono(
                            12,
                            weight: FontWeight.w600,
                            color: color,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _StripIconButton(
                          key: const Key('text-studio-deadline-pause-btn'),
                          icon: ev.paused
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                          tooltip: ev.paused
                              ? l.textStudio_proactiveResumeTip
                              : l.textStudio_proactivePauseTip,
                          onTap: widget.onTogglePause,
                        ),
                        const SizedBox(width: 2),
                        _StripIconButton(
                          key: const Key('text-studio-deadline-cancel-btn'),
                          icon: Icons.close_rounded,
                          tooltip: l.textStudio_proactiveCancelTip,
                          dangerOnHover: true,
                          onTap: widget.onDismiss,
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  height: 2,
                  child: Stack(
                    children: [
                      Container(color: c.border.withValues(alpha: .72)),
                      FractionallySizedBox(
                        widthFactor: ev.progressFraction,
                        child: Container(color: color),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      key: const Key('text-studio-deadline-strip'),
      padding: const EdgeInsets.only(bottom: 8),
      child: _clock != null && animate
          ? AnimatedBuilder(
              animation: _clock!,
              builder: (_, _) => buildContent(_elapsedSec),
            )
          : buildContent(0),
    );
  }

  static ({
    double iconTx,
    double iconTy,
    double iconScale,
    double textTx,
    double textTy,
    double textOpacity,
  })
  _computeContentMotion({
    required TextProactiveFx fx,
    required double nowSec,
    required bool urgent,
    required bool paused,
  }) {
    if (paused) {
      return (
        iconTx: 0,
        iconTy: 0,
        iconScale: 1,
        textTx: 0,
        textTy: 0,
        textOpacity: 1,
      );
    }
    switch (fx) {
      case TextProactiveFx.pulse:
        final period = urgent ? 0.88 : 1.65;
        final p = (nowSec % period) / period;
        final beat1 = math.exp(-math.pow((p - 0.13) / 0.045, 2));
        final beat2 = 0.68 * math.exp(-math.pow((p - 0.29) / 0.052, 2));
        final pulse = math.max(beat1, beat2);
        return (
          iconTx: 0,
          iconTy: 0,
          iconScale: 1 + 0.14 * pulse,
          textTx: 0,
          textTy: 0,
          textOpacity: 1,
        );

      case TextProactiveFx.tremor:
        final period = urgent ? 0.95 : 1.70;
        final p = (nowSec % period) / period;
        if (p < 0.38) {
          final env = math.pow(1 - p / 0.38, 1.35).toDouble();
          final wave = math.sin(p * 86);
          final waveLag = math.sin(p * 86 - 0.75);
          return (
            iconTx: wave * 1.9 * env,
            iconTy: math.sin(p * 102) * 1.0 * env,
            iconScale: 1,
            textTx: waveLag * 1.65 * env,
            textTy: math.cos(p * 94 - 0.6) * 0.85 * env,
            textOpacity: 1,
          );
        }
        return (
          iconTx: 0,
          iconTy: 0,
          iconScale: 1,
          textTx: 0,
          textTy: 0,
          textOpacity: 1,
        );

      case TextProactiveFx.glitch:
        final tick = (nowSec * (urgent ? 9.0 : 5.5)).floor();
        final hash = math.sin(tick * 127.1 + 311.7) * 43758.5453;
        final frac = hash - hash.floor();
        if (frac > 0.72) {
          return (
            iconTx: frac > 0.86 ? 1.4 : -1.2,
            iconTy: 0,
            iconScale: 1,
            textTx: frac > 0.84 ? -1.3 : 1.1,
            textTy: 0,
            textOpacity: frac > 0.90 ? 0.74 : 0.90,
          );
        }
        return (
          iconTx: 0,
          iconTy: 0,
          iconScale: 1,
          textTx: 0,
          textTy: 0,
          textOpacity: 1,
        );

      case TextProactiveFx.sweep:
      case TextProactiveFx.beacon:
      case TextProactiveFx.none:
        return (
          iconTx: 0,
          iconTy: 0,
          iconScale: 1,
          textTx: 0,
          textTy: 0,
          textOpacity: 1,
        );
    }
  }
}

class _StripIconButton extends StatefulWidget {
  const _StripIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.dangerOnHover = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool dangerOnHover;

  @override
  State<_StripIconButton> createState() => _StripIconButtonState();
}

class _StripIconButtonState extends State<_StripIconButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final fg = _hover ? (widget.dangerOnHover ? c.error : c.ink) : c.muted;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? c.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Icon(widget.icon, size: 14, color: fg),
          ),
        ),
      ),
    );
  }
}

/// A2 独立悬浮实时事件条的 6 种 GPU 矢量边框动效绘制器。
class _ProactiveStripBorderPainter extends CustomPainter {
  const _ProactiveStripBorderPainter({
    required this.fx,
    required this.color,
    required this.nowSec,
    required this.urgent,
    required this.paused,
  });

  final TextProactiveFx fx;
  final Color color;
  final double nowSec;
  final bool urgent;
  final bool paused;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0.5, 0.5, w - 1, h - 1),
      const Radius.circular(8.5),
    );

    // 1. 极克制主题色底染（4%~6.5%）
    final bgAlpha = paused ? 0.02 : (urgent ? 0.065 : 0.04);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = color.withValues(alpha: bgAlpha)
        ..style = PaintingStyle.fill,
    );

    var baseStrokeAlpha = paused ? 0.20 : 0.32;
    var borderShiftX = 0.0;
    var borderShiftY = 0.0;

    if (!paused) {
      switch (fx) {
        case TextProactiveFx.pulse:
          final period = urgent ? 0.88 : 1.65;
          final p = (nowSec % period) / period;
          final beat1 = math.exp(-math.pow((p - 0.13) / 0.045, 2));
          final beat2 = 0.68 * math.exp(-math.pow((p - 0.29) / 0.052, 2));
          final pulse = math.max(beat1, beat2);
          baseStrokeAlpha = 0.24 + 0.68 * pulse;
          if (pulse > 0.04) {
            final grad = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: 0.14 * pulse),
                color.withValues(alpha: 0.02 * pulse),
                color.withValues(alpha: 0.16 * pulse),
              ],
            ).createShader(Rect.fromLTWH(0, 0, w, h));
            canvas.drawRRect(rrect, Paint()..shader = grad);
          }

        case TextProactiveFx.tremor:
          final period = urgent ? 0.95 : 1.70;
          final p = (nowSec % period) / period;
          if (p < 0.38) {
            final env = math.pow(1 - p / 0.38, 1.35).toDouble();
            borderShiftX = math.sin(p * 86) * 1.35 * env;
            borderShiftY = math.cos(p * 68) * 0.65 * env;
            baseStrokeAlpha = 0.34 + 0.48 * env;
          }

        case TextProactiveFx.beacon:
          final period = urgent ? 0.82 : 1.55;
          final ang = (nowSec / period) * math.pi * 2;
          final leftGlow = math
              .pow(math.max(0.0, math.sin(ang)), 1.6)
              .toDouble();
          final rightGlow = math
              .pow(math.max(0.0, math.sin(ang + math.pi)), 1.6)
              .toDouble();
          final reach = math.min(w * 0.42, 148.0);
          final innerRRect = RRect.fromRectAndRadius(
            Rect.fromLTWH(0.75, 0.75, w - 1.5, h - 1.5),
            const Radius.circular(8.5),
          );

          if (leftGlow > 0.02) {
            final lg = RadialGradient(
              center: Alignment.centerLeft,
              radius: (reach * 1.35) / math.max(w, 1),
              colors: [
                color.withValues(alpha: 0.24 * leftGlow),
                color.withValues(alpha: 0.06 * leftGlow),
                color.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.55, 1.0],
            ).createShader(Rect.fromLTWH(0, 0, w, h));
            canvas.drawRRect(rrect, Paint()..shader = lg);

            final strokeGradL = LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                color.withValues(alpha: 0.92 * leftGlow),
                color.withValues(alpha: 0.52 * leftGlow),
                color.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.32, 1.0],
            ).createShader(Rect.fromLTWH(0, 0, reach, h));
            canvas.drawRRect(
              innerRRect,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5
                ..shader = strokeGradL,
            );
          }

          if (rightGlow > 0.02) {
            final rg = RadialGradient(
              center: Alignment.centerRight,
              radius: (reach * 1.35) / math.max(w, 1),
              colors: [
                color.withValues(alpha: 0.24 * rightGlow),
                color.withValues(alpha: 0.06 * rightGlow),
                color.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.55, 1.0],
            ).createShader(Rect.fromLTWH(0, 0, w, h));
            canvas.drawRRect(rrect, Paint()..shader = rg);

            final strokeGradR = LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: [
                color.withValues(alpha: 0.92 * rightGlow),
                color.withValues(alpha: 0.52 * rightGlow),
                color.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.32, 1.0],
            ).createShader(Rect.fromLTWH(w - reach, 0, reach, h));
            canvas.drawRRect(
              innerRRect,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5
                ..shader = strokeGradR,
            );
          }

        case TextProactiveFx.glitch:
          final scanX =
              ((nowSec * (urgent ? 150.0 : 85.0)) % (w + 90.0)) - 45.0;
          final sg = LinearGradient(
            colors: [
              color.withValues(alpha: 0.0),
              color.withValues(alpha: 0.09),
              color.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(scanX - 36, 0, 72, h));
          canvas.drawRect(
            Rect.fromLTWH(scanX - 36, 0, 72, h),
            Paint()..shader = sg,
          );

          final tick = (nowSec * (urgent ? 9.0 : 5.5)).floor();
          final hash = math.sin(tick * 127.1 + 311.7) * 43758.5453;
          final frac = hash - hash.floor();
          if (frac > 0.72 && w > 100) {
            final segX = ((frac * 913) % (w - 80)) + 20;
            final segW = 26 + ((frac * 317) % 44);
            canvas.drawLine(
              Offset(segX - 2, 0.8),
              Offset(segX + segW - 2, 0.8),
              Paint()
                ..color = const Color(0xA600E8FF)
                ..strokeWidth = 1.6,
            );
            canvas.drawLine(
              Offset(segX + 3, h - 1.2),
              Offset(segX + segW + 3, h - 1.2),
              Paint()
                ..color = const Color(0x99FF4476)
                ..strokeWidth = 1.6,
            );
          }

        case TextProactiveFx.sweep:
        case TextProactiveFx.none:
          break;
      }
    }

    // 2. 基础 1px 闭合边框（tremor 时带阻尼偏移）
    canvas.save();
    if (borderShiftX != 0 || borderShiftY != 0) {
      canvas.translate(borderShiftX, borderShiftY);
    }
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = color.withValues(alpha: baseStrokeAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    canvas.restore();

    // 3. sweep 流光巡航（PathMetric 精准沿 9px 圆角矩形外沿滑行）
    if (!paused && fx == TextProactiveFx.sweep) {
      final path = Path()..addRRect(rrect);
      final metrics = path.computeMetrics().toList();
      if (metrics.isNotEmpty) {
        final PathMetric metric = metrics.first;
        final perim = metric.length;
        final lapSec = urgent ? 1.55 : 3.2;
        final head = ((nowSec % lapSec) / lapSec) * perim;
        final tailLen = perim * 0.22;
        const steps = 22;
        for (var i = 0; i < steps; i++) {
          final t0 = i / steps;
          final t1 = (i + 1) / steps;
          var start = head - (1 - t0) * tailLen;
          var end = head - (1 - t1) * tailLen;
          while (start < 0) {
            start += perim;
            end += perim;
          }
          final paint = Paint()
            ..color = color.withValues(alpha: math.pow(t1, 2.2) * 0.92)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.15 + t1 * 0.85;
          if (end <= perim) {
            canvas.drawPath(metric.extractPath(start, end), paint);
          } else {
            canvas.drawPath(metric.extractPath(start, perim), paint);
            canvas.drawPath(metric.extractPath(0, end - perim), paint);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ProactiveStripBorderPainter old) =>
      fx != old.fx ||
      color != old.color ||
      urgent != old.urgent ||
      paused != old.paused ||
      (!paused && nowSec != old.nowSec);
}

/// 底栏「• 主动」微按钮与锚定浮层（100% 复用 UiSwitch + UiSegmented + Geist 卡片）。
class TextProactiveControlButton extends StatefulWidget {
  final bool compact;
  const TextProactiveControlButton({
    this.compact = false,
    super.key,
    required this.proactiveEnabled,
    required this.idleFallbackEnabled,
    required this.idleFallbackSeconds,
    required this.burstCount,
    required this.onUpdateSettings,
  });

  final bool proactiveEnabled;
  final bool idleFallbackEnabled;
  final int idleFallbackSeconds;
  final int burstCount;
  final void Function({
    bool? proactiveEnabled,
    bool? idleFallbackEnabled,
    int? idleFallbackSeconds,
  })
  onUpdateSettings;

  @override
  State<TextProactiveControlButton> createState() =>
      _TextProactiveControlButtonState();
}

class _TextProactiveControlButtonState
    extends State<TextProactiveControlButton> {
  final _anchorKey = GlobalKey();
  OverlayEntry? _entry;
  var _hover = false;

  bool get _open => _entry != null;

  @override
  void didUpdateWidget(covariant TextProactiveControlButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_entry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _entry?.markNeedsBuild();
      });
    }
  }

  @override
  void dispose() {
    _close(notify: false);
    super.dispose();
  }

  void _close({bool notify = true}) {
    _entry?.remove();
    _entry = null;
    if (notify && mounted) setState(() {});
  }

  void _toggle() {
    if (_open) {
      _close();
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: false);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final triggerBox =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null || triggerBox == null) return;

    final topLeft = triggerBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final overlaySize = overlayBox.size;
    const popWidth = 312.0;
    final centeredLeft = topLeft.dx + (triggerBox.size.width - popWidth) / 2.0;
    final left = centeredLeft
        .clamp(12.0, math.max(12.0, overlaySize.width - popWidth - 12.0))
        .toDouble();
    final bottomOffset = (overlaySize.height - topLeft.dy + 8)
        .clamp(12.0, math.max(12.0, overlaySize.height - 240.0))
        .toDouble();

    _entry = OverlayEntry(
      builder: (ctx) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _close,
            ),
          ),
          Positioned(
            left: left,
            bottom: bottomOffset,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _close,
              },
              child: Focus(
                autofocus: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: _ProactiveSettingsPopoverCard(
                    proactiveEnabled: widget.proactiveEnabled,
                    idleFallbackEnabled: widget.idleFallbackEnabled,
                    idleFallbackSeconds: widget.idleFallbackSeconds,
                    burstCount: widget.burstCount,
                    onUpdateSettings: widget.onUpdateSettings,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(_entry!);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final anyOn = widget.proactiveEnabled || widget.idleFallbackEnabled;
    final dotColor = !anyOn
        ? c.faint
        : (widget.burstCount >= TextStory.maxProactiveBurstCount
              ? c.warn
              : c.accent);
    final label = !anyOn
        ? l.textStudio_proactiveOffShort
        : (widget.burstCount > 0
              ? '${l.textStudio_proactiveShort} ${widget.burstCount}/${TextStory.maxProactiveBurstCount}'
              : l.textStudio_proactiveShort);

    return Tooltip(
      message: l.textStudio_proactiveTitle,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const Key('text-studio-proactive-btn'),
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: Container(
            key: _anchorKey,
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (_hover || _open) ? c.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!widget.compact)
                  Text(
                    label,
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w500,
                      color: (_hover || _open)
                          ? c.ink
                          : (anyOn ? c.muted : c.faint),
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

class _ProactiveSettingsPopoverCard extends StatelessWidget {
  const _ProactiveSettingsPopoverCard({
    required this.proactiveEnabled,
    required this.idleFallbackEnabled,
    required this.idleFallbackSeconds,
    required this.burstCount,
    required this.onUpdateSettings,
  });

  final bool proactiveEnabled;
  final bool idleFallbackEnabled;
  final int idleFallbackSeconds;
  final int burstCount;
  final void Function({
    bool? proactiveEnabled,
    bool? idleFallbackEnabled,
    int? idleFallbackSeconds,
  })
  onUpdateSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    const idleChoices = [60, 120, 180];
    final selectedIdle = idleChoices.contains(idleFallbackSeconds)
        ? idleFallbackSeconds
        : 120;

    return Container(
      key: const Key('text-studio-proactive-popover'),
      width: 312,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: c.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.dark ? .46 : .14),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
            child: Row(
              children: [
                TextProactiveIcon(iconKey: 'bolt', size: 13.5, color: c.accent),
                const SizedBox(width: 6),
                Text(
                  l.textStudio_proactiveTitle,
                  style: UiText.sans(
                    12.5,
                    weight: FontWeight.w600,
                    color: c.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  l.textStudio_proactiveForegroundScope,
                  style: UiText.sans(11, color: c.faint),
                ),
              ],
            ),
          ),
          Container(height: 1, color: c.border.withValues(alpha: .72)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _PopoverToggleRow(
                  switchKey: const Key('text-studio-proactive-gm-switch'),
                  title: l.textStudio_proactiveGmToggle,
                  subtitle: l.textStudio_proactiveGmHint,
                  value: proactiveEnabled,
                  onTap: () =>
                      onUpdateSettings(proactiveEnabled: !proactiveEnabled),
                ),
                Container(height: 1, color: c.border.withValues(alpha: .55)),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 9,
                  children: [
                    _PopoverToggleRow(
                      switchKey: const Key('text-studio-proactive-idle-switch'),
                      title: l.textStudio_proactiveIdleToggle,
                      subtitle: l.textStudio_proactiveIdleHint,
                      value: idleFallbackEnabled,
                      onTap: () => onUpdateSettings(
                        idleFallbackEnabled: !idleFallbackEnabled,
                      ),
                    ),
                    if (idleFallbackEnabled)
                      Row(
                        children: [
                          Text(
                            l.textStudio_proactiveIdleWait,
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                          const Spacer(),
                          UiSegmented<int>(
                            key: const Key(
                              'text-studio-proactive-idle-seconds',
                            ),
                            values: idleChoices,
                            selected: selectedIdle,
                            height: 26,
                            itemPadding: 8,
                            labelOf: (s) => '${s}s',
                            onChanged: (s) =>
                                onUpdateSettings(idleFallbackSeconds: s),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: c.panel,
              border: Border(
                top: BorderSide(color: c.border.withValues(alpha: .72)),
              ),
            ),
            child: Row(
              children: [
                Text(
                  l.textStudio_proactiveBurstCap,
                  style: UiText.sans(11, color: c.faint),
                ),
                const Spacer(),
                Text(
                  '$burstCount / ${TextStory.maxProactiveBurstCount}',
                  key: const Key('text-studio-proactive-burst-readout'),
                  style: UiText.mono(
                    11.5,
                    weight: FontWeight.w600,
                    color: burstCount >= TextStory.maxProactiveBurstCount
                        ? c.warn
                        : c.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PopoverToggleRow extends StatelessWidget {
  const _PopoverToggleRow({
    required this.switchKey,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onTap,
  });

  final Key switchKey;
  final String title;
  final String subtitle;
  final bool value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: switchKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: UiText.sans(11, color: c.muted, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: UiSwitch(value: value),
            ),
          ],
        ),
      ),
    );
  }
}
