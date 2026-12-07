import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../l10n/app_localizations.dart';
import 'ui_colors.dart';
import 'ui_text.dart';

/// V5 生成额度（Opus “电池”）在界面上的投影，各页面共用。
///
/// 常规与已激活备用分两池，不相加；常规优先，常规归零且服务端未判耗尽时才算正在用备用。
/// 计费只看 [exhausted]（服务端 `isNegative`），不从百分比推断。
@immutable
class UiBattery {
  const UiBattery({
    this.regular = 0,
    this.reserve = 0,
    this.exhausted = false,
    this.secondsPerPercent = 0,
    this.debt = 0,
  });

  /// 官网前端按 23 步 · 1MP 基准 `Math.round(17.3 * percent)` 估算剩余张数；
  /// 步数越高每张消耗越多，按 `23 / steps` 线性缩放。
  static const imagesPerPercent = 17.3;
  static const baselineSteps = 23;

  static double imagesPerPercentFor({int? steps}) {
    final s = steps ?? baselineSteps;
    return s <= 0 ? imagesPerPercent : imagesPerPercent * baselineSteps / s;
  }

  /// 常规余量（%），可以超过 100；耗尽时为 0。
  final double regular;

  /// 已激活备用电池余量（%），不回充。
  final double reserve;

  /// 服务端判定已耗尽：V5 按 Anlas 计费。
  final bool exhausted;

  /// 常规回充 1% 所需秒数（服务端 `timeUntilNextPercent`）；0 = 不回充。
  final int secondsPerPercent;

  /// 耗尽时服务端给出的超支深度（%），用来估算恢复免费的时间。
  final double debt;

  bool get usingReserve => !exhausted && regular <= 0 && reserve > 0;

  /// 当前正在消耗的那一池的余量。
  double get active => exhausted
      ? 0
      : usingReserve
      ? reserve
      : regular;

  bool get hasReserve => reserve > 0;

  /// 常规还在回充（没满、有回充速度）。
  bool get recharging => secondsPerPercent > 0 && regular < 100;

  double get perHour => secondsPerPercent > 0 ? 3600 / secondsPerPercent : 0;

  double get perDay => secondsPerPercent > 0 ? 86400 / secondsPerPercent : 0;

  /// 常规回到 100% 还要多久；已满或不回充为 null。
  Duration? get untilFull => regular >= 100 || secondsPerPercent <= 0
      ? null
      : Duration(seconds: (100 - regular).ceil() * secondsPerPercent);

  /// 耗尽后回充到 1% 恢复免费的估算时间；不回充为 null。
  Duration? get untilFree => !exhausted || secondsPerPercent <= 0
      ? null
      : Duration(
          seconds: ((debt < 0 ? 0 : debt) + 1).ceil() * secondsPerPercent,
        );

  /// 两池合计还能出的 1MP 单张数（默认按 23 步基准估算）。
  int get imagesLeft => imagesLeftFor();

  /// 按指定步数估算两池合计还能出的 1MP 单张数。
  int imagesLeftFor({int? steps}) => exhausted
      ? 0
      : ((regular + reserve) * imagesPerPercentFor(steps: steps)).round();

  /// 一张 1MP 单图大约消耗的百分比（默认 23 步基准）。
  static double get percentPerImage => percentPerImageFor();

  /// 按指定步数估算一张 1MP 单图消耗的百分比。
  static double percentPerImageFor({int? steps}) =>
      1 / imagesPerPercentFor(steps: steps);

  UiBatteryPhase get phase {
    if (exhausted) return UiBatteryPhase.exhausted;
    if (usingReserve) return UiBatteryPhase.reserve;
    if (regular >= 100) return UiBatteryPhase.full;
    if (regular < 5) return UiBatteryPhase.critical;
    if (regular < 20) return UiBatteryPhase.low;
    return secondsPerPercent > 0
        ? UiBatteryPhase.charging
        : UiBatteryPhase.paused;
  }

  /// 主色：常规 ≥20 蓝、5–20 黄、<5 红；用备用紫；耗尽红。
  Color color(UiColors c) =>
      exhausted ? c.error : c.quotaAccent(active, usingReserve: usingReserve);

  @override
  bool operator ==(Object other) =>
      other is UiBattery &&
      other.regular == regular &&
      other.reserve == reserve &&
      other.exhausted == exhausted &&
      other.secondsPerPercent == secondsPerPercent &&
      other.debt == debt;

  @override
  int get hashCode =>
      Object.hash(regular, reserve, exhausted, secondsPerPercent, debt);
}

enum UiBatteryPhase {
  full,
  charging,
  paused,
  low,
  critical,
  reserve,
  exhausted,
}

/// 电池相关的文案与数字格式。
abstract final class UiBatteryFormat {
  /// 67.4 / 100 / 3.1：一位小数，整数不带小数点。
  static String number(double v) {
    final r = (v * 10).round() / 10;
    return r == r.roundToDouble() ? '${r.round()}' : r.toStringAsFixed(1);
  }

  static String rate(double perHour) => perHour.toStringAsFixed(2);

  static String phase(AppLocalizations l, UiBattery b, {bool idle = false}) {
    if (idle) return l.battery_phaseIdle;
    return switch (b.phase) {
      UiBatteryPhase.full => l.battery_phaseFull,
      UiBatteryPhase.charging => l.battery_phaseCharging,
      UiBatteryPhase.paused => l.battery_phasePaused,
      UiBatteryPhase.low => l.battery_phaseLow,
      UiBatteryPhase.critical => l.battery_phaseCritical,
      UiBatteryPhase.reserve => l.battery_phaseReserve,
      UiBatteryPhase.exhausted => l.battery_phaseExhausted,
    };
  }

  static Color phaseColor(UiColors c, UiBattery b, {bool idle = false}) {
    if (idle) return c.faint;
    return switch (b.phase) {
      UiBatteryPhase.full => c.ok,
      UiBatteryPhase.charging || UiBatteryPhase.paused => c.accent,
      UiBatteryPhase.low => c.warn,
      UiBatteryPhase.critical || UiBatteryPhase.exhausted => c.error,
      UiBatteryPhase.reserve => c.quotaReserve,
    };
  }

  /// 1 天 3 小时 / 2 小时 5 分 / 12 分。
  static String duration(AppLocalizations l, Duration d) {
    final s = d.inSeconds;
    if (s <= 0) return '—';
    final days = s ~/ 86400,
        hours = s % 86400 ~/ 3600,
        minutes = s % 3600 ~/ 60;
    if (days > 0) return l.battery_daysHours(days, hours);
    if (hours > 0) return l.opusUsage_hoursMinutes(hours, minutes);
    return l.battery_minutes(math.max(1, minutes));
  }

  /// 下一 +1% 的倒计时（mm:ss / h:mm:ss）。
  static String clock(int seconds) {
    String two(int v) => v.toString().padLeft(2, '0');
    final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, x = seconds % 60;
    return h > 0 ? '$h:${two(m)}:${two(x)}' : '${two(m)}:${two(x)}';
  }

  static String updated(AppLocalizations l, DateTime? at, DateTime now) {
    if (at == null) return '';
    final s = now.difference(at).inSeconds;
    if (s < 10) return l.battery_updatedNow;
    if (s < 60) return l.battery_updatedSeconds(s);
    if (s < 3600) return l.battery_updatedMinutes(s ~/ 60);
    return l.battery_updatedHours(s ~/ 3600);
  }
}

/// 小电芯图标（原型 `cellSvg`，20 × 11）：外壳 + 端子 + 按当前池余量填充。
/// 端子紫色 = 已激活备用；耗尽画红斜杠；[disabled] 用于当前模型不耗电池。
/// 回充中余量上涨时扫过一道光（两次后停）；[sheen] 为真时持续扫光（比如额度卡打开期间）。
class UiBatteryGlyph extends StatefulWidget {
  const UiBatteryGlyph({
    super.key,
    required this.battery,
    this.width = 20,
    this.disabled = false,
    this.sheen = false,
  });

  final UiBattery battery;
  final double width;
  final bool disabled;
  final bool sheen;

  @override
  State<UiBatteryGlyph> createState() => _UiBatteryGlyphState();
}

class _UiBatteryGlyphState extends State<UiBatteryGlyph>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  var _sweeps = 0;

  bool get _live =>
      !widget.disabled &&
      !widget.battery.exhausted &&
      !widget.battery.usingReserve &&
      widget.battery.recharging;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      if (widget.sheen && _live) {
        _c.forward(from: 0);
      } else if (--_sweeps > 0) {
        _c.forward(from: 0);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void didUpdateWidget(UiBatteryGlyph old) {
    super.didUpdateWidget(old);
    if (widget.battery.active > old.battery.active && _live) _sweeps = 2;
    _sync();
  }

  void _sync() {
    if (!mounted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    final want = _live && (widget.sheen || _sweeps > 0);
    if (want && !_c.isAnimating) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final b = widget.battery;
    final body = widget.disabled
        ? c.faint
        : b.exhausted
        ? c.error
        : c.ink.withValues(alpha: .55);
    return RepaintBoundary(
      child: SizedBox(
        width: widget.width,
        height: widget.width * 11 / 20,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            painter: _GlyphPainter(
              fill: widget.disabled ? 0 : math.min(b.active, 100) / 100,
              fillColor: widget.disabled ? c.faint : b.color(c),
              body: body,
              nub: b.hasReserve && !widget.disabled ? c.quotaReserve : body,
              slash: b.exhausted && !widget.disabled ? c.error : null,
              sheen: _c.isAnimating ? _c.value : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter({
    required this.fill,
    required this.fillColor,
    required this.body,
    required this.nub,
    required this.slash,
    required this.sheen,
  });

  final double fill;
  final Color fillColor, body, nub;
  final Color? slash;
  final double? sheen;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 20, size.height / 11);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(.75, .75, 16.5, 9.5),
        const Radius.circular(2.6),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = body,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(18.1, 3.3, 1.7, 4.4),
        const Radius.circular(.85),
      ),
      Paint()..color = nub,
    );
    if (slash != null) {
      canvas.drawLine(
        const Offset(5, 8.5),
        const Offset(13, 2.5),
        Paint()
          ..color = slash!
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round,
      );
    } else if (fill > 0) {
      final clip = RRect.fromRectAndRadius(
        Rect.fromLTWH(2.25, 2.25, 13.5 * fill, 6.5),
        const Radius.circular(1.2),
      );
      canvas.save();
      canvas.clipRRect(clip);
      canvas.drawRect(clip.outerRect, Paint()..color = fillColor);
      if (sheen != null) {
        final x = -14 + 32 * sheen!;
        canvas.drawRect(
          Rect.fromLTWH(x, 2.25, 5, 6.5),
          Paint()..color = Colors.white.withValues(alpha: .45),
        );
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.fill != fill ||
      old.fillColor != fillColor ||
      old.body != body ||
      old.nub != nub ||
      old.slash != slash ||
      old.sheen != sheen;
}

/// 电池组（原型 `.pack`）：20 格常规电芯 + 连接器 + 外挂紫色备用小电池。
/// 常规只画到 100%，超出部分由图例说明；备用未激活画成虚线空壳。
class UiBatteryPack extends StatelessWidget {
  const UiBatteryPack({
    super.key,
    required this.battery,
    this.height = 12,
    this.segments = 20,
    this.reserveWidth = 46,
    this.showEmptyReserve = true,
    this.dim = false,
  });

  final UiBattery battery;
  final double height;
  final int segments;
  final double reserveWidth;

  /// 没有备用时仍画一个虚线空壳（额度卡）；false 时直接不画（小条）。
  final bool showEmptyReserve;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final b = battery;
    final fillColor = b.usingReserve
        ? Color.lerp(c.control, c.accent, .3)!
        : b.color(c);
    final reserveHeight = height + 4;
    final pack = Row(
      children: [
        Expanded(
          child: SizedBox(
            height: height,
            child: CustomPaint(
              painter: _CellsPainter(
                fill: math.min(b.regular, 100) / 100,
                segments: segments,
                track: c.control,
                color: fillColor,
                gap: height >= 10 ? 2 : 1.5,
              ),
            ),
          ),
        ),
        if (b.hasReserve || showEmptyReserve) ...[
          Container(
            width: b.hasReserve ? 7 : 9,
            height: math.max(3, height / 3),
            margin: const EdgeInsets.symmetric(horizontal: 1),
            color: b.hasReserve ? c.strong : null,
          ),
          SizedBox(
            width: reserveWidth,
            height: reserveHeight,
            child: CustomPaint(
              painter: _ReservePainter(
                fill: math.min(b.reserve, 100) / 100,
                active: b.hasReserve,
                frame: b.hasReserve
                    ? Color.lerp(c.border, c.quotaReserve, .55)!
                    : c.strong,
                track: c.control,
                color: c.quotaReserve,
              ),
            ),
          ),
        ],
      ],
    );
    return dim ? Opacity(opacity: .4, child: pack) : pack;
  }
}

class _CellsPainter extends CustomPainter {
  _CellsPainter({
    required this.fill,
    required this.segments,
    required this.track,
    required this.color,
    required this.gap,
  });

  final double fill;
  final int segments;
  final Color track, color;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final w = (size.width - gap * (segments - 1)) / segments;
    final r = Radius.circular(math.min(3, size.height / 4));
    final filled = size.width * fill;
    for (var i = 0; i < segments; i++) {
      final x = i * (w + gap);
      final cell = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 0, w, size.height),
        i == 0 || i == segments - 1 ? r : const Radius.circular(1.5),
      );
      canvas.drawRRect(cell, Paint()..color = track);
      if (filled > x) {
        canvas.save();
        canvas.clipRect(
          Rect.fromLTWH(x, 0, math.min(w, filled - x), size.height),
        );
        canvas.drawRRect(cell, Paint()..color = color);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_CellsPainter old) =>
      old.fill != fill ||
      old.track != track ||
      old.color != color ||
      old.segments != segments;
}

class _ReservePainter extends CustomPainter {
  _ReservePainter({
    required this.fill,
    required this.active,
    required this.frame,
    required this.track,
    required this.color,
  });

  final double fill;
  final bool active;
  final Color frame, track, color;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(.75),
      const Radius.circular(4),
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = active ? frame : frame.withValues(alpha: .55);
    if (!active) {
      final path = Path()..addRRect(outer);
      for (final metric in path.computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += 5) {
          canvas.drawPath(metric.extractPath(d, d + 2.5), stroke);
        }
      }
      return;
    }
    canvas.drawRRect(outer, stroke);
    final inner = outer.outerRect.deflate(2.75);
    const n = 4, gap = 1.5;
    final w = (inner.width - gap * (n - 1)) / n;
    final filled = inner.width * fill;
    for (var i = 0; i < n; i++) {
      final x = inner.left + i * (w + gap);
      final cell = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, inner.top, w, inner.height),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(cell, Paint()..color = track);
      final into = filled - (x - inner.left);
      if (into > 0) {
        canvas.save();
        canvas.clipRect(
          Rect.fromLTWH(x, inner.top, math.min(w, into), inner.height),
        );
        canvas.drawRRect(cell, Paint()..color = color);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_ReservePainter old) =>
      old.fill != fill ||
      old.active != active ||
      old.frame != frame ||
      old.color != color;
}

/// Anlas 分段条：订阅赠送（琥珀）+ 付费购买（淡琥珀），4 高、段间 2。
/// [scale] 给出时按它算宽度（比如订阅赠送 / 每月额度），否则按两段合计。
class UiAnlasSplitBar extends StatelessWidget {
  const UiAnlasSplitBar({
    super.key,
    required this.subscription,
    required this.purchased,
    this.height = 4,
    this.track,
  });

  final int subscription;
  final int purchased;
  final double height;
  final Color? track;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final total = subscription + purchased;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: Container(
        height: height,
        color: track ?? c.control,
        child: total <= 0
            ? null
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: subscription > 0 && purchased > 0 ? 2 : 0,
                children: [
                  if (subscription > 0)
                    Expanded(
                      flex: subscription,
                      child: ColoredBox(color: c.amber),
                    ),
                  if (purchased > 0)
                    Expanded(
                      flex: purchased,
                      child: ColoredBox(
                        color: Color.lerp(c.control, c.amber, .4)!,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// 大号百分比：数字 + 缩小变淡的 %（Geist Mono）。
class UiBatteryNumber extends StatelessWidget {
  const UiBatteryNumber(this.value, {super.key, this.size = 34, this.color});

  final double value;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: UiBatteryFormat.number(value),
            style: UiText.mono(
              size,
              weight: FontWeight.w500,
              letterSpacing: -size * .04,
              color: color ?? c.ink,
              height: 1,
            ),
          ),
          TextSpan(
            text: '%',
            style: UiText.mono(
              size * .44,
              weight: FontWeight.w500,
              color: c.faint,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// 状态小圆点 + 文字（回充中的点带一圈光晕）。
class UiBatteryStatus extends StatelessWidget {
  const UiBatteryStatus({
    super.key,
    required this.battery,
    this.idle = false,
    this.size = 12,
  });

  final UiBattery battery;
  final bool idle;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final color = UiBatteryFormat.phaseColor(c, battery, idle: idle);
    final live =
        !idle &&
        const {
          UiBatteryPhase.charging,
          UiBatteryPhase.low,
          UiBatteryPhase.critical,
        }.contains(battery.phase);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: live
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: .22),
                      spreadRadius: 3,
                    ),
                  ]
                : null,
          ),
        ),
        Flexible(
          child: Text(
            UiBatteryFormat.phase(l, battery, idle: idle),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(size, weight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }
}
