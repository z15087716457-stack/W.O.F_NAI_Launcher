import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_battery.dart';
import '../kit/ui_card.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';
import 'statistics_contract.dart';
import 'statistics_format.dart';

/// V5 电池走势：当前 / 消耗 / 最低点 / 触底四格 + 常规锯齿曲线（采样前的估算段画虚线）、
/// 下方独立的备用轨道和耗尽红标。卡片自己切近 7 / 30 天，不受顶栏时间范围约束。
class StatsBatteryCard extends StatefulWidget {
  const StatsBatteryCard({super.key, required this.battery});
  final StatsBattery battery;

  @override
  State<StatsBatteryCard> createState() => _StatsBatteryCardState();
}

class _StatsBatteryCardState extends State<StatsBatteryCard> {
  var _days = 7;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final b = widget.battery;
    final now = b.now;
    final cur = b.current;
    final w = b.windows[_days] ?? const StatsBatteryWindow();
    final start = now.subtract(Duration(days: _days));
    final has = b.samples.isNotEmpty || b.estimated.isNotEmpty;
    final small = UiText.mono(11, color: c.faint);
    Widget tile(String label, String value, String unit, {Color? color}) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: c.control,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(11.5, color: c.muted),
                ),
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: value,
                          style: UiText.mono(
                            16,
                            weight: FontWeight.w600,
                            color: color ?? c.ink,
                            height: null,
                          ),
                        ),
                        TextSpan(text: ' $unit', style: small),
                      ],
                    ),
                    maxLines: 1,
                  ),
                ),
              ],
            ),
          ),
        );
    final used = w.used;
    return UiCard(
      key: const Key('stats-battery'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UiCardHeader(
            title: l.stats_batteryTitle,
            subtitle: l.stats_batteryHint,
            trailing: [
              UiSegmented<int>(
                key: const Key('stats-battery-range'),
                values: const [7, 30],
                selected: _days,
                labelOf: (d) => l.stats_lastDaysShort('$d'),
                onChanged: (d) => setState(() => _days = d),
              ),
            ],
          ),
          Row(
            children: [
              tile(
                l.stats_batteryNow,
                '${UiBatteryFormat.number(cur.active)}%',
                cur.hasReserve
                    ? l.stats_batteryReserve(
                        UiBatteryFormat.number(cur.reserve),
                      )
                    : '',
                color: cur.usingReserve
                    ? c.quotaReserve
                    : cur.exhausted
                    ? c.error
                    : null,
              ),
              const SizedBox(width: 8),
              tile(
                l.stats_batteryUsed,
                used == null ? '—' : '${UiBatteryFormat.number(used)}%',
                used == null
                    ? ''
                    : l.stats_batteryImages(
                        StatsFormat.count(used * UiBattery.imagesPerPercent),
                      ),
              ),
              const SizedBox(width: 8),
              tile(
                l.stats_batteryLowest,
                w.lowest == null
                    ? '—'
                    : '${UiBatteryFormat.number(w.lowest!)}%',
                w.lowestAt == null
                    ? ''
                    : StatsFormat.monthDay(context, w.lowestAt!),
              ),
              const SizedBox(width: 8),
              tile(
                l.stats_batteryEmpty,
                w.emptyHours == 0 ? '0' : w.emptyHours.toStringAsFixed(1),
                l.stats_batteryEmptyHours,
                color: w.emptyHours > 0 ? c.error : null,
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (!has)
            SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  l.stats_batteryNoData,
                  style: UiText.sans(12, color: c.faint),
                ),
              ),
            )
          else
            SizedBox(
              height: 232,
              width: double.infinity,
              child: CustomPaint(
                painter: _BatteryChartPainter(
                  samples: b.samples,
                  estimated: b.estimated,
                  start: start,
                  end: now,
                  days: _days,
                  accent: c.accent,
                  reserve: c.quotaReserve,
                  error: c.error,
                  grid: c.line,
                  strong: c.strong,
                  track: c.control,
                  label: UiText.mono(10, color: c.faint),
                  note: UiText.sans(10.5, color: c.faint),
                  noteStrong: UiText.sans(10.5, color: c.muted),
                  reserveLabel: UiText.sans(10, color: c.quotaReserve),
                  estimatedText: l.stats_batteryEstimated,
                  measuredText: l.stats_batteryMeasured,
                  reserveText: l.battery_reserveShort,
                  dayLabel: (d) => StatsFormat.monthDay(context, d),
                ),
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Legend(color: c.accent, label: l.stats_batteryLegendRegular),
              _Legend(
                color: c.quotaReserve,
                label: l.stats_batteryLegendReserve,
              ),
              _Legend(
                color: c.error,
                label: l.stats_batteryLegendEmpty,
                tick: true,
              ),
            ],
          ),
          if (b.estimated.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1.5),
                  child: UiGlyph(UiGlyphs.info, size: 13, color: c.faint),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    l.stats_batteryNote,
                    style: UiText.sans(11, color: c.faint),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label, this.tick = false});
  final Color color;
  final String label;
  final bool tick;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 5,
    children: [
      Container(
        width: tick ? 4 : 10,
        height: tick ? 8 : 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      Text(label, style: UiText.sans(11, color: context.ui.faint)),
    ],
  );
}

class _BatteryChartPainter extends CustomPainter {
  _BatteryChartPainter({
    required this.samples,
    required this.estimated,
    required this.start,
    required this.end,
    required this.days,
    required this.accent,
    required this.reserve,
    required this.error,
    required this.grid,
    required this.strong,
    required this.track,
    required this.label,
    required this.note,
    required this.noteStrong,
    required this.reserveLabel,
    required this.estimatedText,
    required this.measuredText,
    required this.reserveText,
    required this.dayLabel,
  });

  final List<StatsBatteryPoint> samples, estimated;
  final DateTime start, end;
  final int days;
  final Color accent, reserve, error, grid, strong, track;
  final TextStyle label, note, noteStrong, reserveLabel;
  final String estimatedText, measuredText, reserveText;
  final String Function(DateTime) dayLabel;

  static const _left = 30.0, _top = 16.0, _reserveH = 22.0, _gap = 30.0;

  TextPainter _tp(String s, TextStyle st) => TextPainter(
    text: TextSpan(text: s, style: st),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - _left;
    final h = size.height - _top - _gap - _reserveH - 4;
    final span = end.difference(start).inSeconds.toDouble();
    double x(DateTime t) =>
        _left + (t.difference(start).inSeconds / span).clamp(0.0, 1.0) * w;
    double y(double v) => _top + h - math.min(v, 100) / 100 * h;

    for (final v in const [0, 25, 50, 75, 100]) {
      canvas.drawLine(
        Offset(_left, y(v.toDouble())),
        Offset(size.width, y(v.toDouble())),
        Paint()..color = grid,
      );
      final tp = _tp('$v', label);
      tp.paint(canvas, Offset(_left - 8 - tp.width, y(v.toDouble()) - 6));
    }

    bool visible(StatsBatteryPoint p) => !p.at.isBefore(start);
    List<StatsBatteryPoint> clip(List<StatsBatteryPoint> list) {
      final out = <StatsBatteryPoint>[];
      for (var i = 0; i < list.length; i++) {
        if (visible(list[i])) {
          if (out.isEmpty && i > 0) out.add(list[i - 1]);
          out.add(list[i]);
        }
      }
      return out;
    }

    final measured = clip(samples);
    final guess = clip(estimated);
    Path line(List<StatsBatteryPoint> pts) {
      final p = Path();
      for (final (i, pt) in pts.indexed) {
        final o = Offset(x(pt.at), y(pt.regular));
        i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      }
      return p;
    }

    final all = [...guess, ...measured];
    if (all.length >= 2) {
      final area = line(all)
        ..lineTo(x(all.last.at), _top + h)
        ..lineTo(x(all.first.at), _top + h)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accent.withValues(alpha: .32),
              accent.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(_left, _top, w, h)),
      );
    }
    if (guess.length >= 2) {
      final stroke = Paint()
        ..color = accent.withValues(alpha: .8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      for (final metric in line(guess).computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += 6) {
          canvas.drawPath(metric.extractPath(d, d + 3), stroke);
        }
      }
    }
    if (measured.length >= 2) {
      canvas.drawPath(
        line(measured),
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeJoin = StrokeJoin.round,
      );
    } else if (measured.length == 1) {
      canvas.drawCircle(
        Offset(x(measured.first.at), y(measured.first.regular)),
        2.5,
        Paint()..color = accent,
      );
    }

    if (guess.isNotEmpty && measured.isNotEmpty) {
      final split = x(measured.first.at);
      for (var d = _top; d < _top + h; d += 5) {
        canvas.drawLine(
          Offset(split, d),
          Offset(split, math.min(d + 2, _top + h)),
          Paint()..color = strong,
        );
      }
      final a = _tp(estimatedText, note);
      final b = _tp(measuredText, noteStrong);
      if (split - 6 - a.width > _left) {
        a.paint(canvas, Offset(split - 6 - a.width, _top - 15));
      }
      if (split + 6 + b.width < size.width) {
        b.paint(canvas, Offset(split + 6, _top - 15));
      }
    }

    // 耗尽：底线上的红色小标。
    for (final p in measured) {
      if (!p.exhausted || !visible(p)) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x(p.at) - 1.5, _top + h - 6, 3, 6),
          const Radius.circular(1),
        ),
        Paint()..color = error,
      );
    }

    // 日期刻度。
    final step = days <= 7 ? 1 : 5;
    final first = DateTime(start.year, start.month, start.day + 1);
    for (
      var d = first;
      d.isBefore(end);
      d = DateTime(d.year, d.month, d.day + step)
    ) {
      final tp = _tp(dayLabel(d), label);
      final cx = x(d);
      if (cx - tp.width / 2 < _left || cx + tp.width / 2 > size.width) continue;
      tp.paint(canvas, Offset(cx - tp.width / 2, _top + h + 6));
    }

    // 备用轨道。
    final top = _top + h + _gap;
    final rect = Rect.fromLTWH(_left, top, w, _reserveH);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(4)),
      Paint()..color = track.withValues(alpha: .6),
    );
    final rl = _tp(reserveText, reserveLabel);
    rl.paint(canvas, Offset(_left - 8 - rl.width, top + _reserveH / 2 - 6));
    final rp = [...guess, ...measured];
    final peak = rp.fold<double>(1, (m, p) => math.max(m, p.reserve));
    if (rp.length >= 2 && rp.any((p) => p.reserve > 0)) {
      double ry(double v) => top + _reserveH - v / peak * _reserveH;
      final path = Path();
      for (final (i, p) in rp.indexed) {
        final o = Offset(x(p.at), ry(p.reserve));
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      final fill = Path.from(path)
        ..lineTo(x(rp.last.at), top + _reserveH)
        ..lineTo(x(rp.first.at), top + _reserveH)
        ..close();
      canvas.save();
      canvas.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)));
      canvas.drawPath(fill, Paint()..color = reserve.withValues(alpha: .28));
      canvas.drawPath(
        path,
        Paint()
          ..color = reserve
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BatteryChartPainter old) =>
      old.samples != samples ||
      old.estimated != estimated ||
      old.days != days ||
      old.start != start ||
      old.accent != accent;
}
