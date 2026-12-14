import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/creation_statistics.dart';
import '../../../l10n/app_localizations.dart';
import '../../themes/presets/geist_theme.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/studio_engraving.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_svg_icon.dart';
import '../kit/ui_text.dart';
import '../nav/nav_contract.dart' show NavTextPage;
import '../nav/nav_text_icons.dart' show TextNavAnimatedIcon;

part 'creation_charts.dart';
part 'creation_icons.dart';
part 'creation_bookplate.dart';
part 'creation_breakdown.dart';

typedef CreationExport = Future<void> Function(String, List<int>);
final _numbers = NumberFormat('#,##0', 'en');
String _fmt(num n) => _numbers.format(n);
String _date(DateTime d) => d.toIso8601String().substring(0, 10);
String _short(DateTime d) => '${d.month}/${d.day}';
String _pct(int a, int b) =>
    b == 0 ? '—' : '${(a * 100 / b).toStringAsFixed(1)}%';
String _avg(int a, int b) => b == 0 ? '—' : _fmt((a / b).round());
String _ridge(int i) => 'assets/images/writing_ridge_$i.png';

class CreationView extends StatefulWidget {
  static const toolbarHeight = 57.0;

  const CreationView({
    super.key,
    required this.data,
    required this.today,
    required this.onRefresh,
    required this.onExport,
    this.busy = false,
    this.wordMilestone = 0,
    this.publishedGame = false,
  });
  final int wordMilestone;
  final bool publishedGame;
  final CreationStatistics data;
  final DateTime today;
  final VoidCallback onRefresh;
  final CreationExport onExport;
  final bool busy;
  @override
  State<CreationView> createState() => _CreationState();
}

class _CreationState extends State<CreationView> {
  late int year = widget.today.year;
  int period = 1;
  bool? dark;
  bool calendarGame = false, trendGame = false;
  CreationTab tab = CreationTab.overview;
  String? id;
  Creator? role;
  final scroll = ScrollController();
  late CreationReport r;
  late UiColors c;
  String? story;
  Color get page => c.dark ? const Color(0xff101111) : const Color(0xfff7f7f6);
  Color get paper => c.dark ? const Color(0xff191a1b) : Colors.white;
  Color get edge => c.dark ? const Color(0xff2b2c2d) : const Color(0xffe5e4e0);
  Color get label => c.dark ? const Color(0xffc5c6c7) : const Color(0xff505356);
  Color get tick => c.dark ? const Color(0xff606165) : const Color(0xffa0a3a4);
  Color get grid => c.dark ? const Color(0xff404144) : const Color(0xffe1e2e4);
  Color get violet =>
      c.dark ? const Color(0xffab9fce) : const Color(0xff8274af);
  List<Color> get colors => [
    gold,
    jade,
    violet,
    c.dark ? const Color(0xffdf9c85) : const Color(0xffc16e53),
    c.dark ? const Color(0xff97b4dc) : const Color(0xff577ca9),
  ];
  double get viewport => MediaQuery.sizeOf(context).width + 49;
  double get chartHeight => (viewport * .131).clamp(178.0, 212.0) + 56;

  AppLocalizations get l => context.l10n;
  Color get gold => c.dark ? const Color(0xffedc18b) : const Color(0xffaa7037);
  Color get jade => c.dark ? const Color(0xff74c6be) : const Color(0xff298e88);
  Color get accent => game ? jade : gold;
  bool get game => tab == CreationTab.adventure;
  bool get overview => tab == CreationTab.overview;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void update(VoidCallback fn) => setState(fn);
  void select(CreationTab next, [String? key]) {
    if (scroll.hasClients) scroll.jumpTo(0);
    update(() {
      tab = next;
      story = key;
      id = key;
      role = null;
      calendarGame = trendGame = game;
    });
  }

  Widget txt(
    String s, {
    double size = 12,
    Color? color,
    FontWeight weight = FontWeight.w400,
  }) => Text(
    s,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: RegExp(r'[\u3000-\u9fff]').hasMatch(s)
        ? UiText.sans(size, color: color ?? c.muted, weight: weight)
        : style(size, color ?? c.muted, weight),
  );
  TextStyle style(double size, Color color, [FontWeight w = FontWeight.w400]) =>
      UiText.sans(size, color: color, weight: w).copyWith(
        fontFamily: 'Geist',
        fontFamilyFallback: const ['HarmonyOS Sans SC', 'Pretendard'],
        fontFeatures: const [ui.FontFeature.tabularFigures()],
      );
  Widget symbol(String name, Color color, [double size = 16]) =>
      UiSvgIcon.string(
        _symbols[name]!,
        size: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      );
  Widget dot(Color color) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
  Widget legend(Color color, String name, {Color? ink}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      dot(color),
      const SizedBox(width: 7),
      txt(name, color: ink ?? c.muted),
    ],
  );
  Widget action(Widget child, VoidCallback onTap, {String? tip}) {
    final button = InkWell(
      onTap: onTap,
      hoverColor: c.hover,
      borderRadius: BorderRadius.circular(7),
      child: child,
    );
    return tip == null ? button : Tooltip(message: tip, child: button);
  }

  Widget seg(List<String> names, int value, ValueChanged<int> onTap) =>
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: c.dark ? const Color(0xff111213) : const Color(0xfff3f3f2),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, s) in names.indexed)
              Material(
                color: value == i
                    ? (c.dark ? const Color(0xff303132) : Colors.white)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                child: action(
                  Container(
                    height: 24,
                    alignment: Alignment.center,
                    padding: EdgeInsets.symmetric(
                      horizontal: viewport < 900 ? 7 : 11,
                    ),
                    child: txt(
                      s,
                      size: 12,
                      color: value == i ? c.ink : c.muted,
                      weight: value == i ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                  () => onTap(i),
                ),
              ),
          ],
        ),
      );
  Widget panel(
    String title,
    Widget body, {
    Widget? tools,
    Widget? beside,
    double gap = 17,
    bool info = false,
  }) => Material(
    color: paper,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: BorderSide(color: edge),
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        viewport < 1150 ? 18 : 26,
        21,
        viewport < 1150 ? 18 : 26,
        23,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 29),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    txt(title, size: 16, color: c.ink, weight: FontWeight.w600),
                    if (info)
                      action(
                        symbol('info', c.muted, 15),
                        about,
                        tip: l.csAbout,
                      ),
                    if (beside != null) beside,
                  ],
                ),
                if (tools != null) tools,
              ],
            ),
          ),
          SizedBox(height: gap),
          body,
        ],
      ),
    ),
  );
  Widget pair(Widget a, Widget b, {int left = 1, int right = 1}) =>
      LayoutBuilder(
        builder: (_, box) => box.maxWidth < 880
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [a, const SizedBox(height: 18), b],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: left, child: a),
                  const SizedBox(width: 18),
                  Expanded(flex: right, child: b),
                ],
              ),
      );
  Widget empty([double height = 110]) => SizedBox(
    height: height,
    child: Center(child: txt(l.csEmpty, color: c.faint)),
  );

  void detail(String title, Iterable<String> lines) {
    final list = lines.toList();
    showStudioDialog<void>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: title,
        body: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: list.isEmpty
              ? empty()
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => Text(
                    list[i],
                    style: UiText.sans(13, color: ctx.ui.ink, height: 1.65),
                  ),
                ),
        ),
      ),
    );
  }

  void about() => detail(l.csAbout, [
    l.csHelp,
    l.csSessions,
    if (r.undated > 0) '${l.csUndated} · ${r.undated}',
    if (r.started != null) '${l.csSince}  ${_date(r.started!)}',
    if (widget.data.missing > 0) '${l.csMissing} · ${widget.data.missing}',
  ]);

  Widget _header() {
    final names = [l.csOverview, l.csWriting, l.csGame];
    return WindowHeader(
      dragBackground: true,
      inlineDragWidth: 12,
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xff131414) : const Color(0xfffcfcfc),
        border: Border(bottom: BorderSide(color: edge)),
      ),
      child: LayoutBuilder(
        builder: (_, box) {
          final space =
              box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
          final narrow = space < 850;
          final portal =
              widget.publishedGame &&
              (game || (overview && widget.wordMilestone < 10000));
          final tabs = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final t in CreationTab.values)
                Semantics(
                  selected: t == tab,
                  button: true,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: narrow ? 6 : 17),
                    child: action(
                      Container(
                        constraints: const BoxConstraints(minWidth: 38),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        height: CreationView.toolbarHeight,
                        alignment: Alignment.center,
                        key: Key('creation-${t.name}'),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 2,
                              color: t == tab ? accent : Colors.transparent,
                            ),
                          ),
                        ),
                        child: txt(
                          names[t.index],
                          size: 14,
                          color: t == tab ? c.ink : c.muted,
                          weight: t == tab ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      () => select(t),
                    ),
                  ),
                ),
            ],
          );
          Widget button(
            String glyph,
            String tip,
            VoidCallback onTap, {
            bool highlighted = false,
            bool text = false,
          }) => action(
            Container(
              height: 32,
              padding: EdgeInsets.symmetric(horizontal: text ? 10 : 7),
              decoration: highlighted
                  ? BoxDecoration(
                      border: Border.all(color: accent.withValues(alpha: .22)),
                      borderRadius: BorderRadius.circular(8),
                    )
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  symbol(
                    glyph,
                    highlighted ? accent : c.muted,
                    highlighted ? 17 : 16,
                  ),
                  if (text) ...[
                    const SizedBox(width: 6),
                    txt(tip, color: highlighted ? accent : c.muted),
                  ],
                ],
              ),
            ),
            onTap,
            tip: tip,
          );
          final tools = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              button('info', l.csAbout, about, text: space > 1140),
              StudioSelect<int>(
                value: year,
                leading: symbol('calendar-blank', label),
                options: [
                  for (final y in widget.data.years(widget.today))
                    StudioSelectOption(value: y, label: '$y ${l.csYear}'),
                ],
                compact: true,
                expand: false,
                onChanged: (y) => update(() => year = y),
              ),
              const SizedBox(width: 6),
              button(
                'stamp',
                l.csPlate,
                () => _bookplate(context, r, widget.onExport),
                text: !narrow,
                highlighted: true,
              ),
              const SizedBox(width: 6),
              button(
                'download-simple',
                l.csCsv,
                () => widget.onExport(
                  '${l.csTitle}-$year-${tab.name}.csv',
                  r.csvBytes,
                ),
              ),
              button(
                c.dark ? 'sun' : 'moon',
                l.csTheme,
                () => update(() => dark = !c.dark),
              ),
              if (widget.busy)
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: accent,
                  ),
                )
              else
                action(
                  Padding(
                    padding: const EdgeInsets.all(7),
                    child: UiGlyph(UiGlyphs.refresh, color: c.muted, size: 15),
                  ),
                  widget.onRefresh,
                  tip: l.common_refresh,
                ),
            ],
          );
          return SizedBox(
            width: double.infinity,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 25),
              child: narrow
                  ? OverflowBar(
                      spacing: 12,
                      alignment: MainAxisAlignment.spaceBetween,
                      overflowAlignment: OverflowBarAlignment.center,
                      children: [
                        FittedBox(fit: BoxFit.scaleDown, child: tabs),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: FittedBox(fit: BoxFit.scaleDown, child: tools),
                        ),
                      ],
                    )
                  : SizedBox(
                      height: CreationView.toolbarHeight,
                      child: NavigationToolbar(
                        leading: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .23,
                          ),
                          child: Center(
                            widthFactor: 1,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: txt(
                                    l.csTitle,
                                    size: 17,
                                    weight: FontWeight.w600,
                                    color: c.ink,
                                  ),
                                ),
                                if (space >= 1000 &&
                                    (portal ||
                                        !game && widget.wordMilestone >= 10000))
                                  Padding(
                                    padding: const EdgeInsets.only(left: 10),
                                    child: StudioPrint(
                                      subject: portal
                                          ? StudioEngraving.portal
                                          : StudioEngraving.pages,
                                      tier: widget.wordMilestone >= 1000000
                                          ? 3
                                          : widget.wordMilestone >= 100000
                                          ? 2
                                          : 1,
                                      ink: accent,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        middleSpacing: 8,
                        middle: FittedBox(fit: BoxFit.scaleDown, child: tabs),
                        trailing: tools,
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _hero() {
    final n = r.chapters.length,
        indexed = r.chapters.where((e) => e.indexed).length;
    final end = r.days.last.date,
        month = r.days.where((d) => d.date.month == end.month);
    final increase = month.map((d) => d.value(game)).sum;
    final showSplit = game && r.actions > 0;
    final fields = [
      (
        game ? 'dice' : 'feather',
        game ? l.csTurns : l.csWords,
        _fmt(game ? r.turns.length : r.words),
        game ? l.csTurn : l.csWord,
        showSplit
            ? '${l.csActions} ${_fmt(r.actions)}  ·  ${l.csReplies} ${_fmt(r.replies)}'
            : !game && !r.measured(r.days.last)
            ? l.csNow
            : '${l.csNew(DateFormat.MMM(l.localeName).format(end))}  ',
      ),
      if (overview) ...[
        (
          'books',
          l.csBooks,
          '${r.books.length}',
          l.csBook,
          '${_fmt(n)} ${l.csChapter}',
        ),
        (
          'dice',
          l.csTurns,
          _fmt(r.turns.length),
          l.csTurn,
          '${r.games.length} ${l.csStoryCount}',
        ),
        (
          'calendar-dots',
          l.csDays,
          '${r.active.length}',
          l.csDaysUnit,
          '${l.csOut} ${_pct(r.active.length, DateTime.utc(year + 1).difference(DateTime.utc(year)).inDays)}',
        ),
      ],
      if (tab == CreationTab.writing) ...[
        (
          'books',
          l.csComplete,
          _fmt(n),
          l.csChapter,
          '${l.csIndexed} $indexed ${l.csChapter}',
        ),
        (
          'file-text',
          l.csLength,
          _avg(r.chapterWords, n),
          l.csWord,
          '${l.csLongest} ${_fmt(r.chapters.map((e) => e.wordCount).maxOrNull ?? 0)} ${l.csWord}',
        ),
        (
          'book-bookmark',
          l.csIndex,
          _pct(indexed, n).replaceAll('%', ''),
          n > 0 ? '%' : '',
          '${l.csPending} ${n - indexed} ${l.csChapter}',
        ),
      ],
      if (game) ...[
        (
          'compass',
          l.csGameDays,
          '${r.active.length}',
          l.csDaysUnit,
          '${l.csAvg} ${_avg(r.turns.length, r.active.length)} ${l.csTurn}',
        ),
        (
          'file-text',
          l.csMean,
          _avg(r.replyWords, r.replies),
          l.csWord,
          '${l.csReplies}  ${_fmt(r.replyWords)} ${l.csWord}',
        ),
        (
          'git-branch',
          l.csForks,
          '${r.forks.length}',
          l.csBranch,
          '${r.games.length} ${l.csStoryCount}',
        ),
      ],
    ];
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth, vw = viewport;
        final small = w < 660;
        final paired = w < 460 * MediaQuery.textScalerOf(context).scale(1);
        final height = small
            ? 236.0
            : w < 970
            ? 164.0
            : (vw * .1475).clamp(190.0, 237.0);
        Widget field(int i) {
          final (glyph, name, num, unit, bottom) = fields[i];
          final size = i == 0
              ? (vw * .041).clamp(42.0, 68.0)
              : (vw * .0258).clamp(26.0, 40.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 22,
                child: Row(
                  children: [
                    if (glyph == 'dice')
                      TextNavAnimatedIcon(
                        page: NavTextPage.stories,
                        size: 17,
                        color: accent,
                        reducedMotion: true,
                      )
                    else
                      symbol(glyph, accent, 17),
                    const SizedBox(width: 7),
                    Flexible(child: txt(name, color: label, size: 13)),
                  ],
                ),
              ),
              SizedBox(
                height: small ? 45 : (vw * .0475).clamp(53.0, 77.0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(bottom: i == 0 ? 4 : 0),
                          child: Text(
                            num,
                            style:
                                style(
                                  size,
                                  c.ink,
                                  i == 0 ? FontWeight.w600 : FontWeight.w500,
                                ).copyWith(
                                  height: 1,
                                  fontFamily: i == 0
                                      ? 'Cormorant Garamond'
                                      : 'Geist',
                                  letterSpacing: i == 0 ? -.028 * size : -1.35,
                                  fontFeatures: i == 0
                                      ? const [ui.FontFeature.oldstyleFigures()]
                                      : const [ui.FontFeature.tabularFigures()],
                                ),
                          ),
                        ),
                        SizedBox(width: i == 0 ? 10 : 7),
                        txt(unit),
                      ],
                    ),
                  ),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    txt(bottom),
                    if (i == 0 && !showSplit && bottom != l.csNow) ...[
                      txt(
                        '+${_fmt(increase)}',
                        color: accent,
                        weight: FontWeight.w500,
                      ),
                      txt(' $unit'),
                    ],
                  ],
                ),
              ),
            ],
          );
        }

        final gap = (vw * .02).clamp(10.0, 40.0);
        return SizedBox(
          height: overview ? height : height - 6,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              Positioned(
                right: -.011 * w,
                top: small ? 4 : -.03 * height,
                width:
                    w *
                    (small
                        ? 0.51
                        : w < 1000
                        ? 0.32
                        : .42),
                height: height * (small ? 0.49 : 1.06),
                child: Opacity(
                  opacity: paired || (!small && w < 810)
                      ? 0.14
                      : (c.dark ? .92 : .98),
                  child: Image.asset(
                    _ridge([5, 0, 2][tab.index]),
                    alignment: Alignment.centerRight,
                    color: c.dark
                        ? accent
                        : game
                        ? const Color(0xff256e6d)
                        : const Color(0xff88572c),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 5),
                child: small
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!paired)
                            SizedBox(width: w * .55, child: field(0)),
                          for (final start in paired ? const [0, 2] : const [1])
                            Row(
                              spacing: 14,
                              children: [
                                for (
                                  var i = start;
                                  i < (paired ? start + 2 : 4);
                                  i++
                                )
                                  Expanded(child: field(i)),
                              ],
                            ),
                        ],
                      )
                    : SizedBox(
                        width:
                            w *
                            (w < 810
                                ? 1
                                : w < 1000
                                ? 0.72
                                : w < 1150
                                ? 0.66
                                : .62),
                        child: Row(
                          children: [
                            for (var i = 0; i < 4; i++) ...[
                              if (i != 0) SizedBox(width: gap),
                              Expanded(
                                flex: [212, 110, 120, 92][i],
                                child: field(i),
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _scope() {
    final items = <String, String>{
      '': game ? l.csAllGames : l.csAllBooks,
      if (game)
        for (final g in r.source.adventures) g.id: g.name
      else
        for (final b in r.source.books) b.id: b.name,
    };
    final end = r.days.last.date;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 14,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 210),
            child: StudioSelect<String>(
              value: id ?? '',
              expand: false,
              leading: symbol(game ? 'compass' : 'books', label),
              options: [
                for (final e in items.entries)
                  StudioSelectOption(value: e.key, label: e.value),
              ],
              compact: true,
              onChanged: (key) => select(tab, key.isEmpty ? null : key),
            ),
          ),
          txt(
            '${DateFormat.yMMMd(l.localeName).format(DateTime(year))}   —   ${DateFormat.MMMd(l.localeName).format(end)}',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (id != null &&
        !(game
            ? widget.data.adventures.any((a) => a.id == id)
            : widget.data.books.any((a) => a.id == id))) {
      id = null;
    }
    r = CreationReport(widget.data, year, tab, id: id, today: widget.today);
    final base = switch (dark) {
      null => Theme.of(context),
      true => GeistTheme.dark,
      false => GeistTheme.light,
    };
    final isDark = base.brightness == Brightness.dark;
    final theme = base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        onSurface: isDark ? const Color(0xfff3f2ed) : const Color(0xff272728),
        onSurfaceVariant: isDark
            ? const Color(0xff999b9d)
            : const Color(0xff71757a),
      ),
    );
    c = UiColors.fromTheme(theme);
    return Theme(
      data: theme,
      child: Material(
        color: page,
        child: Column(
          children: [
            _header(),
            Expanded(
              child: SingleChildScrollView(
                controller: scroll,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 1440 + 2 * (viewport * .032).clamp(20.0, 62.0),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: (viewport * .032).clamp(20.0, 62.0),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _hero(),
                          if (!overview) _scope(),
                          if (widget.data.missing > 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: txt(
                                '${l.csMissing} · ${widget.data.missing}',
                                color: gold,
                              ),
                            ),
                          if (game && r.undated > 0)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                '${l.csUndated} · ${r.undated}',
                                style: UiText.sans(12, color: gold),
                              ),
                            ),
                          calendar(),
                          const SizedBox(height: 18),
                          pair(trend(), clock(), left: 162, right: 100),
                          const SizedBox(height: 18),
                          if (overview)
                            pair(ranks(false), ranks(true))
                          else if (game)
                            branches()
                          else
                            strip(),
                          const SizedBox(height: 18),
                          models(),
                          const SizedBox(height: 18),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              txt(
                                '$year.01.01  —  ${_date(r.days.last.date).replaceAll('-', '.')}',
                                size: 11,
                              ),
                              action(txt(l.csAbout), about),
                            ],
                          ),
                          const SizedBox(height: 34),
                        ],
                      ),
                    ),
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
