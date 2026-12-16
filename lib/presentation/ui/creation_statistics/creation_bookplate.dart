part of 'creation_view.dart';

void _bookplate(
  BuildContext context,
  CreationReport current,
  CreationExport export,
) {
  final l = context.l10n;
  final report = CreationReport(
    current.source,
    current.year,
    CreationTab.overview,
    today: current.days.last.date,
  );
  final themes = [l.csGold, l.csPaper, l.csBlue];
  var index = context.ui.dark
      ? current.tab == CreationTab.adventure
            ? 2
            : 0
      : 1;
  final images = <int, Future<Uint8List>>{};
  showStudioDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (_, update) {
        final image = images.putIfAbsent(
          index,
          () => renderBookplate(report, l, index),
        );
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: FutureBuilder<Uint8List>(
                  key: ValueKey(index),
                  future: image,
                  builder: (_, s) {
                    if (s.hasError) {
                      return Center(child: Text(l.common_error));
                    }
                    if (!s.hasData) {
                      return Center(
                        child: CircularProgressIndicator(color: ctx.ui.muted),
                      );
                    }
                    return Center(
                      child: Image.memory(
                        s.requireData,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, name) in themes.indexed)
                  StudioDialogBtn(
                    label: name,
                    small: true,
                    tone: i == index
                        ? StudioDialogBtnTone.primary
                        : StudioDialogBtnTone.normal,
                    onPressed: () => update(() => index = i),
                  ),
              ],
            ),
          ],
        );
        return StudioDialogFrame(
          title: l.csAnnual,
          subtitle: '${current.year}   ·   ${l.csAllBooks} / ${l.csAllGames}',
          width: 550,
          maxHeight: 800,
          body: LayoutBuilder(
            builder: (context, bounds) {
              const minimum = 280.0;
              if (bounds.maxHeight >= minimum) return content;
              return SingleChildScrollView(
                child: SizedBox(height: minimum, child: content),
              );
            },
          ),
          actions: [
            StudioDialogBtn(
              label: l.common_close,
              onPressed: () => Navigator.pop(ctx),
            ),
            StudioDialogBtn(
              label: '${l.csSave}  ·  1440 × 1920',
              tone: StudioDialogBtnTone.primary,
              onPressed: () async {
                final name =
                    '${current.year}-${l.csPlate}-${themes[index]}.png';
                final png = await image;
                if (ctx.mounted) await export(name, png);
              },
            ),
          ],
        );
      },
    ),
  );
}

Future<Uint8List> renderBookplate(
  CreationReport report,
  AppLocalizations l,
  int theme,
) async {
  final (bg, ink, muted, gold, teal, art) = const [
    (
      Color(0xff171918),
      Color(0xfff6e9d1),
      Color(0xffabb1aa),
      Color(0xffefd096),
      Color(0xff88c9c1),
      5,
    ),
    (
      Color(0xfff7f1e4),
      Color(0xff33271c),
      Color(0xff746454),
      Color(0xffa0572e),
      Color(0xff376e6f),
      0,
    ),
    (
      Color(0xff10242c),
      Color(0xffebeee5),
      Color(0xffa0b6ba),
      Color(0xff8ed6c8),
      Color(0xffedb998),
      2,
    ),
  ][theme];
  final bytes = await rootBundle.load(_ridge(art));
  final codec = await ui.instantiateImageCodec(Uint8List.sublistView(bytes));
  final ridge = (await codec.getNextFrame()).image;
  codec.dispose();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..color = gold.withValues(alpha: .48)
    ..strokeWidth = .8;
  canvas.drawColor(bg, BlendMode.src);
  canvas.drawRect(const Rect.fromLTWH(20, 20, 680, 920), line);
  canvas.drawLine(const Offset(65, 751), const Offset(655, 751), line);
  const display = 'Cormorant Garamond', song = 'Noto Serif SC';
  _label(
    canvas,
    'E X   L I B R I S',
    const Offset(360, 69),
    gold,
    font: 17,
    family: display,
    weight: FontWeight.w600,
  );
  _label(
    canvas,
    l.localeName.startsWith('zh') ? l.csAnnual.split('').join(' ') : l.csAnnual,
    const Offset(360, 108),
    ink,
    font: 27,
    family: song,
    weight: FontWeight.w600,
  );
  final days = report.days, year = report.year;
  final n = DateTime.utc(year + 1).difference(DateTime.utc(year)).inDays;
  final peakW = days.map((e) => e.words).max,
      peakA = days.map((e) => e.turns).max;
  Offset point(int i, double radius) =>
      const Offset(360, 427) +
      Offset.fromDirection(i / n * math.pi * 2 - math.pi / 2, radius);
  void tick(int i, double start, double end, Color color, double width) =>
      canvas.drawLine(
        point(i, start),
        point(i, end),
        line
          ..strokeWidth = width
          ..color = color,
      );
  for (var i = 0; i < n; i++) {
    tick(i, 166, 218, ink.withValues(alpha: .1), 1.6);
    tick(i, 225, 266, ink.withValues(alpha: .08), 1.5);
    final date = DateTime(year, 1, i + 1);
    if (date.day == 1) {
      tick(i, 270, 278, gold, .85);
      _label(
        canvas,
        date.month.toString().padLeft(2, '0'),
        point(i + 14, 285),
        muted,
        font: 12,
      );
    }
    if (i >= days.length) continue;
    final d = days[i];
    if (d.words > 0) {
      tick(i, 166, 169 + 49 * math.sqrt(d.words / peakW), gold, 2.1);
    }
    if (d.turns > 0) {
      tick(i, 225, 227 + 39 * math.sqrt(d.turns / peakA), teal, 2);
    }
  }
  _label(
    canvas,
    '$year',
    const Offset(360, 380),
    ink,
    font: 98,
    family: display,
    weight: FontWeight.w600,
  );
  canvas.drawImageRect(
    ridge,
    Rect.fromLTWH(0, 0, ridge.width.toDouble(), ridge.height.toDouble()),
    const Rect.fromLTWH(220, 413, 280, 117.6),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.mode(gold, BlendMode.srcIn),
  );
  final fields = [
    (
      l.csAdded,
      report.measured(days.last) ? _fmt(days.map((e) => e.words).sum) : '—',
      gold,
    ),
    (l.csDays, _fmt(report.active.length), ink),
    (l.csTurns, _fmt(report.turns.length), teal),
  ];
  for (final (i, p) in fields.indexed) {
    final x = 161 + 199.0 * i;
    _label(
      canvas,
      p.$1,
      Offset(x, 793),
      muted,
      font: 15,
      family: song,
      weight: FontWeight.w600,
    );
    _label(
      canvas,
      p.$2,
      Offset(x, 835),
      p.$3,
      font: 31,
      weight: FontWeight.w500,
    );
  }
  _label(
    canvas,
    'W.O.F    /    $year.01.01    —    ${_date(days.last.date).replaceAll('-', '.')}',
    const Offset(360, 897),
    muted,
    font: 13,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(1440, 1920);
  picture.dispose();
  ridge.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return Uint8List.sublistView(data!);
}
