part of 'creation_view.dart';

String _compact(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(2)}M'
    : n >= 1000
    ? '${(n / 1000).toStringAsFixed(1)}K'
    : _fmt(n);

extension _Breakdown on _CreationState {
  Widget _bar(int max, List<(int, Color)> segments) => LayoutBuilder(
    builder: (_, box) => ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: Container(
        height: 6,
        color: edge,
        child: Row(
          children: [
            if (max > 0)
              for (final s in segments)
                Container(width: box.maxWidth * s.$1 / max, color: s.$2),
          ],
        ),
      ),
    ),
  );
  Widget _arrow() => UiGlyph(UiGlyphs.chevronRight, color: c.faint, size: 13);
  Widget ranks(bool games) {
    final list = [
      if (games)
        for (final (i, g) in r.games.indexed)
          (
            g.id,
            g.name,
            r.turns.where((a) => a.id == g.id).length,
            i,
            r.forks.where((f) => f.parent == g.id).length,
          )
      else
        for (final (i, b) in r.books.indexed)
          (b.id, b.name, b.words, i, b.chapters.length),
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    final next = games ? CreationTab.adventure : CreationTab.writing;
    final marks = games
        ? ['sailboat', 'mountains', 'moon-stars', 'campfire', 'wind']
        : ['mountains', 'sailboat', 'wind', 'moon-stars', 'sun-horizon'];
    return panel(
      games ? l.csGames : l.csBooks,
      list.isEmpty
          ? empty(185)
          : LayoutBuilder(
              builder: (_, box) => Column(
                children: [
                  for (final (key, name, value, index, count) in list.take(5))
                    action(
                      SizedBox(
                        height: 52,
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: colors[index % 5].withValues(alpha: .11),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: symbol(
                                marks[index % 5],
                                colors[index % 5],
                                18,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              flex: 10,
                              child: txt(
                                name,
                                color: c.ink,
                                size: 13,
                                weight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 10),
                            if (box.maxWidth > 465)
                              SizedBox(
                                width: 76,
                                child: txt(
                                  games
                                      ? l.csBranchCount(count)
                                      : '$count ${l.csChapter}',
                                ),
                              ),
                            Expanded(
                              flex: 13,
                              child: _bar(list.first.$3, [
                                (value, colors[index % 5]),
                              ]),
                            ),
                            SizedBox(
                              width: 105,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    txt(
                                      _fmt(value),
                                      size: 13,
                                      color: c.ink,
                                      weight: FontWeight.w600,
                                    ),
                                    const SizedBox(width: 5),
                                    txt(games ? l.csTurn : l.csWord),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _arrow(),
                          ],
                        ),
                      ),
                      () => select(next, key),
                    ),
                ],
              ),
            ),
      gap: 10,
      tools: action(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [txt(l.csViewAll), _arrow()],
        ),
        () => select(next),
      ),
    );
  }

  Widget strip() {
    final top = math.max(
      1,
      r.chapters.map((ch) => ch.wordCount).maxOrNull ?? 0,
    );
    return panel(
      l.csStrip,
      r.books.isEmpty
          ? empty()
          : LayoutBuilder(
              builder: (_, box) {
                final tight = box.maxWidth < 700;
                return Column(
                  children: [
                    for (final (i, b) in r.books.indexed)
                      Builder(
                        builder: (_) {
                          final chapters = b.chapters,
                              n = chapters.length,
                              got = chapters.where((ch) => ch.indexed).length;
                          void open() {
                            if (id == null) {
                              select(CreationTab.writing, b.id);
                              return;
                            }
                            detail(b.name, [
                              for (final ch in chapters)
                                '${ch.displayTitle}   ·   ${_fmt(ch.wordCount)} ${l.csWord}   ·   ${ch.indexed ? l.csIndexed : l.csPending}',
                            ]);
                          }

                          return Container(
                            height: 79,
                            decoration: BoxDecoration(
                              border: i == 0
                                  ? null
                                  : Border(top: BorderSide(color: edge)),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: tight ? 124 : 172,
                                  child: action(
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          b.name,
                                          style:
                                              style(
                                                16,
                                                c.ink,
                                                FontWeight.w600,
                                              ).copyWith(
                                                fontFamily: 'Noto Serif SC',
                                              ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        txt(
                                          '${_fmt(b.words)} ${l.csWord} · $n ${l.csChapter}',
                                          size: tight ? 10.5 : 12,
                                        ),
                                      ],
                                    ),
                                    open,
                                  ),
                                ),
                                Expanded(
                                  child: n == 0
                                      ? txt('NAI')
                                      : _Plot(
                                          height: 48,
                                          hit: (pos, s) {
                                            final index =
                                                (pos.dx /
                                                        math.min(
                                                          s.width / n,
                                                          32,
                                                        ))
                                                    .floor();
                                            return index < n ? index : null;
                                          },
                                          label: (i) =>
                                              '#${chapters[i].number ?? i + 1}  ·  ${_fmt(chapters[i].wordCount)} ${l.csWord}  ·  ${chapters[i].indexed ? l.csIndexed : l.csPending}',
                                          open: (j) {
                                            final ch = chapters[j];
                                            detail(ch.displayTitle, [
                                              ch.relativePath,
                                              '${ch.indexed ? l.csIndexed : l.csPending}   ·   ${_fmt(ch.wordCount)} ${l.csWord}',
                                            ]);
                                          },
                                          draw: (canvas, s, hover) {
                                            final dx = math.min(
                                                  s.width / n,
                                                  32.0,
                                                ),
                                                brush = Paint();
                                            for (final (j, ch)
                                                in chapters.indexed) {
                                              final h =
                                                  (s.height - 1) *
                                                  ch.wordCount /
                                                  top;
                                              brush.color =
                                                  (hover == j
                                                          ? c.ink
                                                          : ch.indexed
                                                          ? gold
                                                          : tick)
                                                      .withValues(
                                                        alpha: hover == j
                                                            ? 1
                                                            : .82,
                                                      );
                                              canvas.drawRRect(
                                                RRect.fromRectAndCorners(
                                                  Rect.fromLTWH(
                                                    j * dx,
                                                    48 - h,
                                                    math.max(dx * .63, dx - 2),
                                                    h,
                                                  ),
                                                  topLeft:
                                                      const Radius.circular(2),
                                                  topRight:
                                                      const Radius.circular(2),
                                                ),
                                                brush,
                                              );
                                            }
                                          },
                                        ),
                                ),
                                SizedBox(
                                  width: tight ? 72 : 124,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      txt(
                                        _pct(got, n),
                                        size: 16,
                                        color: c.ink,
                                        weight: FontWeight.w600,
                                      ),
                                      txt(
                                        '$got / $n ${l.csChapter}',
                                        size: tight ? 10.5 : 12,
                                      ),
                                    ],
                                  ),
                                ),
                                action(
                                  Padding(
                                    padding: EdgeInsets.only(
                                      left: tight ? 8 : 28,
                                      top: 14,
                                      bottom: 14,
                                    ),
                                    child: _arrow(),
                                  ),
                                  open,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
      gap: 10,
      tools: Wrap(
        spacing: 17,
        children: [legend(gold, l.csIndexed), legend(tick, l.csPending)],
      ),
    );
  }

  Widget branches() {
    if (r.games.isEmpty) return panel(l.csForks, empty());
    final g = r.games.firstWhereOrNull((g) => g.id == story) ?? r.games.first;
    final forks = r.forks
        .where((b) => b.parent == g.id || b.story == g.id)
        .toList();
    final sessions = r.sessions
        .where((a) => a.id == g.id)
        .sortedBy((a) => a.at);
    int turns(String key) => r.turns.where((a) => a.id == key).length;
    return panel(
      l.csForks,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt(
            '${_fmt(turns(g.id))} ${l.csTurn}   ·   ${l.csBranchCount(forks.length)}   ·   ${sessions.length} ${l.csPlay}',
          ),
          LayoutBuilder(
            builder: (_, box) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: math.max(
                  box.maxWidth,
                  math.max(720, 126.0 * (forks.length + 1)).toDouble(),
                ),
                child: _Plot(
                  height: 220,
                  hit: (p, s) {
                    final dx = (s.width - 72) / (forks.length + 1);
                    for (var i = 0; i < forks.length; i++) {
                      final y = i.isEven ? 48.0 : 172.0;
                      if ((p.dx - (35 + dx * (i + 1) + math.min(38, dx * .34)))
                                  .abs() <
                              55 &&
                          (p.dy - y).abs() < 32) {
                        return i;
                      }
                    }
                    return null;
                  },
                  label: (i) => forks[i].name,
                  open: (i) => showDay(r.days[forks[i].at.dayOfYearKey]),
                  draw: (canvas, s, hover) {
                    const y = 110.0;
                    final dx = (s.width - 72) / (forks.length + 1);
                    final pen = Paint()
                      ..color = jade
                      ..strokeWidth = 1.6;
                    canvas.drawLine(
                      const Offset(35, y),
                      Offset(s.width - 37, y),
                      pen,
                    );
                    for (final (x, name) in [
                      (35.0, l.csStart),
                      (s.width - 37, l.csLast),
                    ]) {
                      canvas.drawCircle(Offset(x, y), 5, pen);
                      _label(
                        canvas,
                        name,
                        Offset(x, y + 20),
                        c.muted,
                        font: 12,
                      );
                    }
                    final times = [
                      for (final f in forks)
                        sessions.where((a) => a.at.isBefore(f.at)).length,
                      sessions.length,
                    ];
                    var prev = 0;
                    for (final (i, end) in times.indexed) {
                      for (var j = 1; j <= end - prev; j++) {
                        canvas.drawCircle(
                          Offset(35 + dx * (i + j / (end - prev + 1)), y),
                          2.7,
                          pen
                            ..color = jade
                            ..style = PaintingStyle.fill,
                        );
                      }
                      prev = end;
                      if (i == forks.length) break;
                      final x = 35 + dx * (i + 1),
                          dir = i.isEven ? -1.0 : 1.0,
                          ey = y + dir * 46,
                          ex = x + math.min(38.0, dx * .34);
                      final color = [gold, violet, colors[3]][i % 3];
                      canvas.drawPath(
                        Path()
                          ..moveTo(x, y)
                          ..cubicTo(x + 18, y, x + 10, ey, ex, ey),
                        pen
                          ..color = color
                          ..style = PaintingStyle.stroke,
                      );
                      canvas.drawCircle(
                        Offset(x, y),
                        5,
                        Paint()..color = paper,
                      );
                      canvas.drawCircle(Offset(x, y), 4, pen);
                      canvas.drawCircle(
                        Offset(ex, ey),
                        hover == i ? 6 : 4,
                        pen..style = PaintingStyle.fill,
                      );
                      final name = forks[i].name;
                      _label(
                        canvas,
                        name.characters.length > 9
                            ? '${name.characters.take(8)}…'
                            : name,
                        Offset(ex, ey + dir * 17),
                        c.ink,
                        font: 12,
                      );
                      _label(
                        canvas,
                        _short(forks[i].at),
                        Offset(ex, ey + dir * 34),
                        c.muted,
                      );
                    }
                  },
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 9,
            runSpacing: 8,
            children: [
              for (final (i, item) in r.games.indexed)
                action(
                  Container(
                    height: 33,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: edge),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        symbol(
                          [
                            'sailboat',
                            'mountains',
                            'moon-stars',
                            'campfire',
                            'wind',
                          ][i % 5],
                          colors[i % 5],
                        ),
                        const SizedBox(width: 7),
                        Flexible(child: txt(item.name, color: label)),
                        const SizedBox(width: 10),
                        txt('${turns(item.id)} ${l.csTurn}'),
                        _arrow(),
                      ],
                    ),
                  ),
                  () => select(CreationTab.adventure, item.id),
                ),
            ],
          ),
        ],
      ),
      gap: 7,
      tools: id != null
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: StudioSelect<String>(
                value: g.id,
                expand: false,
                compact: true,
                options: [
                  for (final item in r.games)
                    StudioSelectOption(value: item.id, label: item.name),
                ],
                onChanged: (v) => update(() => story = v),
              ),
            ),
    );
  }

  Widget models() {
    final labels = {
      Creator.writer: l.csWriter,
      Creator.archivist: l.csArchivist,
      Creator.host: l.csHost,
      Creator.designer: l.gwDesigner,
      Creator.task: l.csTask,
    };
    final roles = <Creator?>[
      null,
      if (!game) Creator.writer,
      if (!game) Creator.archivist,
      if (overview || game) ...[
        Creator.host,
        for (final extra in [Creator.designer, Creator.task])
          if (role == extra || r.usage.any((e) => e.role == extra)) extra,
      ],
    ];
    final events = r.usage.where((e) => role == null || e.role == role);
    final totals = TokenTotals(events);
    final items = events
        .groupListsBy((e) => e.model)
        .entries
        .map((e) => (e.key, TokenTotals(e.value), e.value))
        .sorted((a, b) => b.$2.total.compareTo(a.$2.total));
    final portions = [
      (l.csInput, totals.input, gold),
      (l.csOutput, totals.output, jade),
      (l.csCache, totals.cache, violet),
    ];
    String usageLine(String name, TokenTotals t) =>
        '$name   ·   ${l.csCalls}  ${t.calls}   ·   ${t.response}\n${l.csInput}  ${_fmt(t.input)}     ${l.csOutput}  ${_fmt(t.output)}     ${l.csCache}  ${_fmt(t.cache)}';
    Widget summary(double width) {
      final d = math.min(width * .45, 170.0);
      return SizedBox(
        width: width,
        child: Row(
          children: [
            action(
              CustomPaint(
                size: Size.square(d),
                painter: _Draw((canvas, s) {
                  var a = -math.pi / 2;
                  for (final p in portions) {
                    final span = math.pi * 2 * p.$2 / totals.total;
                    if (span > .036) {
                      canvas.drawArc(
                        (Offset.zero & s).deflate(d * .083),
                        a + .018,
                        span - .036,
                        false,
                        Paint()
                          ..color = p.$3
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = d * .136,
                      );
                    }
                    a += span;
                  }
                  _label(
                    canvas,
                    _compact(totals.total),
                    s.center(const Offset(0, -8)),
                    c.ink,
                    font: math.min(19, d * .127),
                    weight: FontWeight.w600,
                  );
                  _label(
                    canvas,
                    'Token',
                    s.center(const Offset(0, 15)),
                    c.muted,
                    font: 12,
                  );
                }),
              ),
              () => detail(l.csModels, [
                for (final part in events.groupListsBy((u) => u.role).entries)
                  usageLine(labels[part.key]!, TokenTotals(part.value)),
              ]),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                children: [
                  for (final p in portions)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: FittedBox(
                              alignment: Alignment.centerLeft,
                              fit: BoxFit.scaleDown,
                              child: legend(p.$3, p.$1, ink: c.ink),
                            ),
                          ),
                          txt(
                            _compact(p.$2),
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget row(String name, TokenTotals? t) => SizedBox(
      height: t == null ? 29 : 39,
      child: Row(
        children: [
          Expanded(
            flex: 145,
            child: txt(
              name,
              size: t == null ? 12 : 13,
              color: t == null ? c.muted : c.ink,
              weight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            flex: 145,
            child: t == null
                ? txt(l.csDistribution)
                : _bar(items.first.$2.total, [
                    (t.input, gold),
                    (t.output, jade),
                    (t.cache, violet),
                  ]),
          ),
          for (final x in [
            t == null ? l.csTotal : _compact(t.total),
            t == null ? l.csCalls : _fmt(t.calls),
            t == null ? l.csLatency : t.response,
          ])
            Expanded(
              flex: 80,
              child: Align(
                alignment: Alignment.centerRight,
                child: txt(
                  x,
                  size: t == null ? 12 : 13,
                  color: t == null ? c.muted : c.ink,
                  weight: t == null ? FontWeight.w400 : FontWeight.w500,
                ),
              ),
            ),
          const SizedBox(width: 15),
          if (t == null) const SizedBox(width: 13) else _arrow(),
        ],
      ),
    );
    final table = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row(l.csModel, null),
        for (final e in items)
          action(
            row(e.$1, e.$2),
            () => detail(e.$1, [
              for (final part in e.$3.groupListsBy((u) => u.role).entries)
                usageLine(labels[part.key]!, TokenTotals(part.value)),
            ]),
          ),
      ],
    );
    return panel(
      l.csModels,
      items.isEmpty
          ? SizedBox(height: 110, child: Center(child: txt(l.csUsageUnknown)))
          : LayoutBuilder(
              builder: (_, box) {
                final w = box.maxWidth;
                if (w < 920) {
                  return Column(
                    children: [
                      summary(math.min(w, 384)),
                      const SizedBox(height: 22),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(width: math.max(w, 560), child: table),
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    summary(w * .295),
                    Container(
                      height: 166,
                      width: 1,
                      color: edge,
                      margin: EdgeInsets.symmetric(horizontal: w * .024),
                    ),
                    Expanded(child: table),
                  ],
                );
              },
            ),
      info: true,
      gap: 20,
      tools: game && roles.length == 2
          ? txt(l.csHost)
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: seg(
                [for (final key in roles) labels[key] ?? l.csAll],
                roles.indexOf(role),
                (i) => update(() => role = roles[i]),
              ),
            ),
    );
  }
}
