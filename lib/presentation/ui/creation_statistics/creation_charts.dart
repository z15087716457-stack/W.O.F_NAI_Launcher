part of 'creation_view.dart';

/// One hit target per chart, including its tooltips. Hover does not rebuild the page.
class _Plot extends StatefulWidget {
  const _Plot({
    super.key,
    required this.height,
    required this.hit,
    required this.label,
    required this.open,
    required this.draw,
  });
  final double height;
  final int? Function(Offset, Size) hit;
  final String Function(int) label;
  final ValueChanged<int> open;
  final void Function(Canvas, Size, int?) draw;
  @override
  State<_Plot> createState() => _PlotState();
}

class _PlotState extends State<_Plot> {
  int? index;
  Offset pos = Offset.zero;
  @override
  void didUpdateWidget(_Plot oldWidget) {
    super.didUpdateWidget(oldWidget);
    index = null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final c = context.ui;
      final size = Size(box.maxWidth, widget.height);
      return MouseRegion(
        cursor: index == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onHover: (e) => setState(() {
          pos = e.localPosition;
          index = widget.hit(pos, size);
        }),
        onExit: (_) => setState(() => index = null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (e) {
            final i = widget.hit(e.localPosition, size);
            if (i != null) widget.open(i);
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  size: size,
                  painter: _Draw(
                    (canvas, size) => widget.draw(canvas, size, index),
                  ),
                ),
              ),
              if (index != null)
                Positioned(
                  left: (pos.dx - 70).clamp(
                    0.0,
                    math.max(0.0, size.width - 184),
                  ),
                  top: pos.dy - 36,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: c.tipBg,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        widget.label(index!),
                        style: UiText.sans(11, color: c.tipInk),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _Draw extends CustomPainter {
  const _Draw(this.draw);
  final void Function(Canvas, Size) draw;
  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);
  @override
  bool shouldRepaint(_Draw oldDelegate) => oldDelegate.draw != draw;
}

void _label(
  Canvas canvas,
  String s,
  Offset center,
  Color color, {
  double font = 11,
  String? family,
  FontWeight weight = FontWeight.w400,
}) {
  final t = TextPainter(
    text: TextSpan(
      text: s,
      style: UiText.sans(font, color: color, weight: weight).copyWith(
        fontFamily:
            family ??
            (s.codeUnits.every((v) => v < 128) ? 'Geist' : 'HarmonyOS Sans SC'),
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout();
  t.paint(canvas, center - Offset(t.width / 2, t.height / 2));
  t.dispose();
}

extension _Charts on _CreationState {
  String dayValue(CreationDay d, bool g) =>
      g || r.measured(d) ? _fmt(d.value(g)) : '—';
  void showDay(CreationDay d) => detail(_date(d.date), [
    if (!game) '${l.csAdded}    ${dayValue(d, false)}',
    if (overview || game) '${l.csTurns}    ${d.turns}',
    if (d.actions > 0)
      '${l.csActions}  ${d.actions}    ·    ${l.csReplies}  ${d.replies}',
    for (final e in d.events.groupListsBy((a) => a.id).entries)
      '${r.books.firstWhereOrNull((b) => b.id == e.key)?.name ?? r.games.firstWhereOrNull((b) => b.id == e.key)?.name ?? e.key}   ·   ${e.value.first.adventure ? '${l.csTurns}  ${e.value.length}' : '+${_fmt(e.value.map((a) => a.words).sum)}'}',
    for (final b in d.branches) '${l.csForks}   ·   ${b.name}',
    if (d.usage.isNotEmpty)
      '${l.csCalls}   ${d.usage.length}     ${_fmt(TokenTotals(d.usage).total)} tokens',
  ]);

  Widget calendar() {
    final g = calendarGame;
    final days = r.days, offset = days.first.date.weekday - 1;
    final length = DateTime.utc(year + 1).difference(DateTime.utc(year)).inDays;
    final cols = ((length + offset) / 7).ceil();
    final peak = days.map((d) => d.value(g)).max;
    var streak = 0, best = 0;
    for (final d in days) {
      streak = d.value(g) > 0 ? streak + 1 : 0;
      best = math.max(best, streak);
    }
    final active = days.where((d) => d.value(g) > 0).length;
    final known = g || r.measured(days.last);
    final stats = [
      (g ? l.csGameDays : l.csWritingDays, known ? '$active' : '—'),
      (l.csStreak, known ? '$best' : '—'),
      (
        g ? l.csGameAverage : l.csWritingAverage,
        _avg(days.map((d) => d.value(g)).sum, active),
      ),
      (l.csPeak, known ? _fmt(peak) : '—'),
    ];
    final levels = c.dark
        ? g
              ? const [
                  0xff28292a,
                  0xff253f3d,
                  0xff315e59,
                  0xff3f8e86,
                  0xff66bcb0,
                  0xff90efda,
                ]
              : const [
                  0xff28292a,
                  0xff55402d,
                  0xff825837,
                  0xffb77b47,
                  0xffedb06c,
                  0xffffe0a1,
                ]
        : g
        ? const [
            0xffeeedeb,
            0xffd3ede9,
            0xffa3d5cd,
            0xff6cbaaf,
            0xff3e948b,
            0xff1c635e,
          ]
        : const [
            0xffeeedeb,
            0xfff5e5ce,
            0xffebc698,
            0xffdda563,
            0xffc47b34,
            0xff955022,
          ];
    Color level(int i) => Color(levels[i]);
    return panel(
      l.csCalendar,
      LayoutBuilder(
        builder: (ctx, box) {
          final narrow = box.maxWidth < 810;
          final width = narrow ? box.maxWidth : box.maxWidth * .75;
          final dx = (width - 23) / cols;
          final dy = dx.clamp(8.0, 18.0);
          final weekdays = MaterialLocalizations.of(ctx).narrowWeekdays;
          final heat = SizedBox(
            width: width,
            child: _Plot(
              key: const Key('creation-calendar'),
              height: 24 + dy * 7,
              hit: (p, s) {
                if (p.dx < 23 || p.dy < 24) return null;
                final i =
                    ((p.dx - 23) / dx).floor() * 7 +
                    ((p.dy - 24) / dy).floor() -
                    offset;
                return i >= 0 && i < days.length ? i : null;
              },
              label: (i) =>
                  '${_date(days[i].date)}   ·   ${dayValue(days[i], g)}',
              open: (i) => showDay(days[i]),
              draw: (canvas, size, hover) {
                for (var j = 0; j < 7; j += 2) {
                  _label(
                    canvas,
                    weekdays[(j + 1) % 7],
                    Offset(8, 24 + dy * (j + .5)),
                    c.faint,
                    font: 10,
                  );
                }
                final paint = Paint();
                for (var i = 0; i < length; i++) {
                  final x = 23 + (i + offset) ~/ 7 * dx,
                      y = 24 + (i + offset) % 7 * dy;
                  final date = DateTime(year, 1, i + 1);
                  if (date.day == 1) {
                    _label(
                      canvas,
                      '${date.month}${dx > 11 ? l.csMonthSuffix : ''}',
                      Offset(x + 8, 9),
                      c.muted,
                    );
                  }
                  final rect = RRect.fromRectAndRadius(
                    Rect.fromLTWH(
                      x + 1,
                      y + 1,
                      dx - (dx > 12 ? 3.4 : 2),
                      dy - (dx > 12 ? 3.4 : 2),
                    ),
                    const Radius.circular(2.5),
                  );
                  final d = i < days.length ? days[i] : null;
                  final v = d?.value(g) ?? 0;
                  final measured = d != null && (g || r.measured(d));
                  final color = level(
                    v == 0 ? 0 : (math.pow(v / peak, .58) * 5).ceil(),
                  );
                  canvas.drawRRect(
                    rect,
                    paint
                      ..style = measured
                          ? PaintingStyle.fill
                          : PaintingStyle.stroke
                      ..strokeWidth = .7
                      ..color = d == null ? edge : color,
                  );
                  if (hover == i ||
                      i == days.length - 1 && year == widget.today.year) {
                    canvas.drawRRect(
                      rect.inflate(dx > 12 ? 1.5 : .5),
                      paint
                        ..style = PaintingStyle.stroke
                        ..strokeWidth = dx > 12 ? 1.5 : 1
                        ..color = c.ink,
                    );
                  }
                }
              },
            ),
          );
          final values = Wrap(
            runSpacing: 15,
            children: [
              for (final (i, p) in stats.indexed)
                FractionallySizedBox(
                  widthFactor: narrow && width > 430 ? 0.25 : .5,
                  child: InkWell(
                    onTap: i == 3 && peak > 0
                        ? () => showDay(
                            days.firstWhere((d) => d.value(g) == peak),
                          )
                        : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        txt(p.$1),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              txt(
                                p.$2,
                                size: 22,
                                weight: FontWeight.w500,
                                color: c.ink,
                              ),
                              const SizedBox(width: 5),
                              txt(
                                i < 2
                                    ? l.csDaysUnit
                                    : g
                                    ? l.csTurn
                                    : l.csWord,
                                size: 11,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
          final chart = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heat,
              if (!g && r.started != null && !r.measured(days.first)) ...[
                const SizedBox(height: 9),
                txt(
                  '${l.csSince}  ${_date(r.started!)}',
                  size: 10.5,
                  color: c.faint,
                ),
              ],
            ],
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [chart, const SizedBox(height: 16), values],
            );
          }
          return Row(
            children: [
              chart,
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 28),
                width: 1,
                height: 112,
                color: c.line,
              ),
              Expanded(child: values),
            ],
          );
        },
      ),
      tools: Wrap(
        spacing: 18,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              txt(l.csLess, size: 11),
              const SizedBox(width: 5),
              for (int i = 0; i < 6; i++)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: level(i),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              const SizedBox(width: 5),
              txt(l.csMore, size: 11),
            ],
          ),
          if (overview)
            seg(
              [l.csWriting, l.csGame],
              g ? 1 : 0,
              (i) => update(() => calendarGame = i == 1),
            ),
        ],
      ),
    );
  }

  Widget trend() {
    final g = trendGame, shade = g ? jade : gold;
    final left = g ? 32.0 : 43.0;
    const rightInset = 13.0;
    final groups = r.days
        .groupListsBy(
          (d) => switch (period) {
            0 => d.date.dayOfYearKey,
            1 => (d.date.dayOfYearKey + r.days.first.date.weekday - 1) ~/ 7,
            _ => d.date.month,
          },
        )
        .values
        .toList();
    final series = groups
        .skip(period == 0 ? math.max(0, groups.length - 30) : 0)
        .toList();
    final points = [
      for (final ds in series)
        g || r.measured(ds.last) ? ds.map((d) => d.value(g)).sum : null,
    ];
    final peak = points.nonNulls.maxOrNull ?? 0;
    final step = math
        .pow(
          10,
          math.max(0, (math.log(math.max(1, peak) / 3) / math.ln10).floor()),
        )
        .toInt();
    final scale = math.max(1, (peak / step / 3).ceil() * step);
    final periods = [l.csDay, l.csWeek, l.csMonth],
        unit = g ? l.csTurn : l.csWord;
    String range(int i) => period == 2
        ? '$year/${series[i].first.date.month}'
        : _short(series[i].first.date) +
              (period == 1 ? ' – ${_short(series[i].last.date)}' : '');
    String tip(int i) =>
        '${range(i)}   ·   ${points[i] == null ? '—' : _fmt(points[i]!)} $unit';
    return panel(
      l.csTrend,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 56,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  txt(
                    points.nonNulls.isEmpty ? '—' : _fmt(points.nonNulls.sum),
                    size: 24,
                    color: c.ink,
                    weight: FontWeight.w500,
                  ),
                  const SizedBox(width: 7),
                  txt(unit),
                  Container(
                    width: 1,
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    color: edge,
                  ),
                  txt(
                    '${periods[period]}${l.csAverage} ${_avg(points.nonNulls.sum, points.nonNulls.length)} $unit',
                  ),
                ],
              ),
            ),
          ),
          _Plot(
            height: chartHeight - 56,
            hit: (pos, size) =>
                ((pos.dx - left) /
                        (size.width - left - rightInset) *
                        (series.length - 1))
                    .round()
                    .clamp(0, series.length - 1),
            label: tip,
            open: (i) => series[i].length == 1
                ? showDay(series[i].first)
                : detail(tip(i), [
                    for (final d in series[i])
                      '${_date(d.date)}    ·    ${dayValue(d, g)}',
                  ]),
            draw: (canvas, size, hover) {
              final base = size.height - 26,
                  high = base - 14,
                  right = size.width - rightInset;
              final pen = Paint()
                ..strokeWidth = .8
                ..color = grid;
              for (var j = 0; j <= 3; j++) {
                final y = base - j * high / 3;
                if (j == 0) {
                  canvas.drawLine(Offset(left, y), Offset(right, y), pen);
                } else {
                  for (double x = left; x < right; x += 6) {
                    canvas.drawLine(Offset(x, y), Offset(x + 2, y), pen);
                  }
                }
                final v = j * scale;
                _label(
                  canvas,
                  v >= 1000 ? '${_fmt(v / 1000)}k' : '$v',
                  Offset(left / 2, y),
                  c.muted,
                );
              }
              final path = Path();
              Offset? prev, first, mark;
              final dx = (right - left) / math.max(1, series.length - 1);
              var last = -100.0;
              for (var i = 0; i < series.length; i++) {
                final x = series.length == 1 ? size.width * .5 : left + dx * i;
                final date = series[i].first.date;
                if (x - last > (size.width < 520 ? 44 : 31) &&
                    (period == 0
                        ? i % math.max(1, (47 / dx).ceil()) == 0
                        : i == 0 ||
                              date.month != series[i - 1].first.date.month)) {
                  _label(
                    canvas,
                    period == 0
                        ? _short(date)
                        : '${date.month}${l.csMonthSuffix}',
                    Offset(x, base + 18),
                    c.muted,
                  );
                  last = x;
                }
                final value = points[i];
                if (value == null) continue;
                final y = base - value * high / (3 * scale);
                if (prev == null) {
                  path.moveTo(x, y);
                  first = Offset(x, y);
                } else {
                  path.cubicTo(
                    prev.dx + dx * .39,
                    prev.dy,
                    x - dx * .39,
                    y,
                    x,
                    y,
                  );
                }
                prev = Offset(x, y);
                if (hover == i ||
                    hover == null &&
                        value == peak &&
                        peak > 0 &&
                        mark == null) {
                  mark = prev;
                }
                if (period == 2 || points.nonNulls.length == 1) {
                  canvas.drawCircle(prev, 3, Paint()..color = shade);
                }
              }
              if (prev == null) {
                _label(
                  canvas,
                  l.csEmpty,
                  Offset(size.width / 2, base / 2),
                  c.muted,
                );
                return;
              }
              canvas.drawPath(
                path,
                Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 2
                  ..color = shade,
              );
              path
                ..lineTo(prev.dx, base)
                ..lineTo(first!.dx, base)
                ..close();
              canvas.drawPath(
                path,
                Paint()
                  ..shader = ui.Gradient.linear(
                    Offset.zero,
                    Offset(0, base),
                    [
                      shade.withValues(alpha: .4),
                      shade.withValues(alpha: .15),
                      shade.withValues(alpha: .01),
                    ],
                    const [0, .63, 1],
                  ),
              );
              if (mark != null) {
                final guide = Paint()..color = shade.withValues(alpha: .56);
                for (var y = mark.dy; y < base; y += 6) {
                  canvas.drawLine(
                    Offset(mark.dx, y),
                    Offset(mark.dx, math.min(y + 3, base)),
                    guide,
                  );
                }
                canvas.drawCircle(
                  mark,
                  8,
                  Paint()..color = shade.withValues(alpha: .17),
                );
                canvas.drawCircle(mark, 4, Paint()..color = paper);
                canvas.drawCircle(
                  mark,
                  4,
                  Paint()
                    ..color = shade
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 2,
                );
                if (hover == null) {
                  _label(
                    canvas,
                    _fmt(peak),
                    Offset(math.min(mark.dx, size.width - 22), mark.dy - 16),
                    shade,
                    weight: FontWeight.w600,
                  );
                }
              }
            },
          ),
          const SizedBox(height: 23),
        ],
      ),
      gap: 0,
      beside: Wrap(
        spacing: 14,
        children: [
          for (final b in [false, true])
            if (overview || b == g)
              action(
                legend(
                  (b ? jade : gold).withValues(alpha: b == g ? 1 : .46),
                  b ? l.csTurns : l.csChartWords,
                  ink: b == g ? c.ink : c.muted,
                ),
                () => update(() => trendGame = b),
              ),
        ],
      ),
      tools: seg(periods, period, (i) => update(() => period = i)),
    );
  }

  Widget clock() {
    final hours = r.hours,
        labels = [l.csDawn, l.csMorning, l.csAfternoon, l.csEvening];
    final counts = hours.map((e) => e.length).toList(), peak = counts.max;
    String hour(int i) => '${i.toString().padLeft(2, '0')}:00';
    final totals = [for (var h = 0; h < 24; h += 6) counts.skip(h).take(6).sum];
    return panel(
      l.csClock,
      SizedBox(
        height: chartHeight + 14,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Flexible(
              flex: 6,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: _Plot(
                  height: chartHeight + 14,
                  hit: (p, s) {
                    final delta = p - s.center(Offset.zero);
                    return delta.distance > s.shortestSide / 2
                        ? null
                        : ((delta.direction + math.pi / 2) * 12 / math.pi)
                                  .round() %
                              24;
                  },
                  label: (i) => '${hour(i)}   ·   ${counts[i]}',
                  open: (i) => detail(hour(i), [
                    for (final entry
                        in hours[i].groupListsBy((a) => _date(a.at)).entries)
                      '${entry.key}    ·    ${entry.value.length}',
                  ]),
                  draw: (canvas, s, hover) {
                    final center = s.center(Offset.zero),
                        radius = s.shortestSide / 2 - 19;
                    final pen = Paint()..style = PaintingStyle.stroke;
                    Offset point(double i, double dist) =>
                        center +
                        Offset.fromDirection(
                          math.pi * i / 12 - math.pi / 2,
                          dist,
                        );
                    for (final f in [.6, .8, 1.0]) {
                      final rect = Rect.fromCircle(
                        center: center,
                        radius: radius * f,
                      );
                      for (
                        double a = 0;
                        a < 2 * math.pi;
                        a += 5 / (radius * f)
                      ) {
                        canvas.drawArc(
                          rect,
                          a,
                          2 / (radius * f),
                          false,
                          pen
                            ..color = grid
                            ..strokeWidth = .8,
                        );
                      }
                    }
                    for (var i = 0; i < 24; i++) {
                      if (i % 6 == 0) {
                        _label(
                          canvas,
                          i.toString().padLeft(2, '0'),
                          point(i.toDouble(), radius + 12),
                          c.muted,
                        );
                      }
                      for (int j = -1; j <= 1; j++) {
                        final v = i + j / 3;
                        canvas.drawLine(
                          point(v, radius + 2),
                          point(v, radius + (j == 0 ? 5 : 3.3)),
                          pen
                            ..color = tick
                            ..strokeWidth = .85,
                        );
                      }
                      var from = radius * .4;
                      for (final g in [false, true]) {
                        final n = hours[i]
                            .where((e) => e.adventure == g)
                            .length;
                        if (n == 0) continue;
                        final len = radius * .6 * n / peak;
                        canvas.drawArc(
                          Rect.fromCircle(
                            center: center,
                            radius: from + len / 2,
                          ),
                          i * math.pi / 12 - math.pi / 2 - .097,
                          .194,
                          false,
                          pen
                            ..strokeWidth = len
                            ..color = hover == i
                                ? c.ink
                                : g
                                ? jade
                                : gold,
                        );
                        from += len + 1;
                      }
                    }
                    _label(
                      canvas,
                      peak == 0 ? '—' : hour(hover ?? counts.indexOf(peak)),
                      center - const Offset(0, 6),
                      c.ink,
                      font: math.min(20, radius * .22),
                      weight: FontWeight.w600,
                    );
                    if (radius > 65) {
                      _label(
                        canvas,
                        l.csHigh,
                        center + const Offset(0, 15),
                        c.muted,
                        font: 10,
                      );
                    }
                  },
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 4,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 158),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 4; i++)
                      Builder(
                        builder: (_) {
                          final selected =
                              totals[i] > 0 && totals[i] == totals.max;
                          return Container(
                            height: 41,
                            decoration: BoxDecoration(
                              border: i == 0
                                  ? null
                                  : Border(top: BorderSide(color: edge)),
                            ),
                            child: Row(
                              children: [
                                symbol(
                                  [
                                    'moon-stars',
                                    'sun-horizon',
                                    'sun',
                                    'moon',
                                  ][i],
                                  selected ? accent : c.muted,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: txt(
                                    labels[i],
                                    color: selected ? accent : c.muted,
                                  ),
                                ),
                                txt(
                                  _pct(totals[i], counts.sum),
                                  size: 13,
                                  color: selected ? accent : c.ink,
                                  weight: FontWeight.w500,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      gap: 10,
      info: true,
      tools: txt(l.csCount),
    );
  }
}

extension on DateTime {
  int get dayOfYearKey =>
      DateTime.utc(year, month, day).difference(DateTime.utc(year)).inDays;
}
