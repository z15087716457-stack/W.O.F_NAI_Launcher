part of 'game_workshop_view.dart';

String _stepName(GameProject game, ProgramState input, String control) {
  final String id = input['id'];
  if (id.startsWith('dial:')) {
    final panel = game.panels.where((p) => p.id == id.substring(5)).firstOrNull;
    return '${panel?.name ?? control} · ${input['fields']['value']}';
  }
  return input['label'] ?? id;
}

class _TrialReport extends StatefulWidget {
  const _TrialReport({
    required this.desk,
    required this.project,
    required this.blind,
    required this.allowance,
    super.key,
    required this.past,
    required this.replay,
    required this.open,
    required this.close,
  });
  final TrialDesk desk;
  final GameProject project;
  final bool blind;
  final int allowance;
  final VoidCallback past, close;
  final ValueChanged<GameScene> open;
  final ValueChanged<GameTrial> replay;
  @override
  State<_TrialReport> createState() => _TrialReportState();
}

class _TrialReportState extends State<_TrialReport> {
  GameProject get p => widget.project;
  late final check = widget.desk.inspect(p);
  late final reports = widget.desk.reports(p.id);
  String tab = 'local', strategy = 'explore';
  String count = '100', limit = '30', seed = '1';
  TrialTask? active;
  String? revealed;
  bool failed = false;
  @override
  void dispose() {
    active?.cancel();
    super.dispose();
  }

  Future<void> _exercise() async {
    final novice = tab == 'blind';
    final task = widget.desk.run(p, {
      'mode': novice ? 'blind' : 'batch',
      'runs': novice ? 1 : int.parse(count),
      'limit': novice
          ? math.min(int.parse(limit), widget.allowance)
          : int.parse(limit),
      'strategy': strategy,
      'seed': int.parse(seed),
    });
    setState(() {
      active = task;
      failed = false;
      revealed = null;
    });
    final result = await task.result.onError((_, _) => <String, dynamic>{});
    if (!mounted || active != task) return;
    setState(() {
      active = null;
      if (!result.containsKey('runs')) {
        failed = true;
        return;
      }
      reports.removeWhere((r) => r['strategy'] == result['strategy']);
      reports.insert(0, result);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final local = tab == 'local',
        novice = tab == 'blind',
        busy = active != null,
        hidden = widget.blind;
    final report = reports
        .where((r) => r['strategy'] == (novice ? 'blind' : strategy))
        .firstOrNull;
    final status = <String, String>{
      'local': l.gwInspectLocal,
      'batch': l.gwSimulate,
      'blind': l.gwInspectBlind,
    };
    final modes = {
      'explore': l.gwInspectBranch,
      'random': l.gwInspectRoll,
      'first': l.gwInspectFirst,
    };
    final valid =
        (novice
            ? widget.allowance > 0
            : ((int.tryParse(count) ?? 0) >= 1 &&
                  (int.tryParse(count) ?? 0) <= 1000)) &&
        (int.tryParse(limit) ?? 0) >= 1 &&
        (int.tryParse(limit) ?? 0) <= 200 &&
        (int.tryParse(seed) ?? -1) >= 0;
    final blocked = (check['blockers'] as List).isNotEmpty;
    final impossible = check['impossible'] as List;
    final reachable = check['reachable'] as List;
    final tight = MediaQuery.sizeOf(context).width < 745;
    Widget note(String line, {Color? tint}) =>
        Text(line, style: UiText.sans(12, color: tint ?? c.muted, height: 1.6));
    Widget heading(String title) => Text(
      title,
      style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
    );
    Widget chip(String name, int n, int total, Color color) => Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          note(name),
          Text(
            '$n / $total',
            style: UiText.mono(tight ? 13 : 17, color: color),
          ),
          UiProgressBar(
            value: total == 0 ? 0 : n / total,
            color: color,
            height: 4,
          ),
        ],
      ),
    );
    Widget field(String name, String initial, ValueChanged<String> update) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 5,
            children: [
              note(name),
              UiTextInput(
                key: ValueKey(name),
                value: initial,
                onChanged: (v) => setState(() => update(v)),
              ),
            ],
          ),
        );
    Widget inspect(
      String id,
      String title,
      String info, {
      VoidCallback? open,
      String? action,
      bool alert = false,
    }) {
      final visible = !hidden || revealed == id;
      return UiPressable(
        onTap: hidden
            ? () => setState(() => revealed = visible ? null : id)
            : open,
        builder: (_, over) => Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
          color: over ? c.hover : Colors.transparent,
          child: Row(
            spacing: 12,
            children: [
              UiGlyph(
                alert ? UiGlyphs.alert : UiGlyphs.check,
                size: 15,
                color: alert ? c.goldInk : c.muted,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      visible ? title : l.gwMaySpoil,
                      style: UiText.sans(
                        13,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (visible && info.isNotEmpty) note(info),
                  ],
                ),
              ),
              if (hidden)
                note(visible ? l.gwConceal : l.gwReveal)
              else if (action != null && open != null)
                UiBtn(
                  size: UiBtnSize.small,
                  tone: UiBtnTone.ghost,
                  tooltip: action,
                  onTap: open,
                  children: [
                    const UiGlyph(UiGlyphs.play),
                    if (!tight) Text(action),
                  ],
                )
              else if (open != null)
                UiGlyph(UiGlyphs.chevronRight, size: 13, color: c.faint),
            ],
          ),
        ),
      );
    }

    Widget segment(
      Map<String, String> names,
      String value,
      ValueChanged<String> update,
    ) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: UiSeg<String>(
        values: names.keys.toList(),
        selected: value,
        labelOf: (s) => names[s]!,
        onChanged: (s) {
          if (busy) return;
          setState(() {
            update(s);
            revealed = null;
            failed = false;
          });
        },
      ),
    );
    Widget panel(List<Widget> rows, {bool padded = false}) => DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: c.line),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tight ? 10 : 18,
          vertical: padded ? 18 : 5,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0)
                ColoredBox(color: c.line, child: const SizedBox(height: 1)),
              row,
            ],
          ],
        ),
      ),
    );
    Widget summary(List<Widget> chips) => panel([
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: tight ? 10 : 24,
        children: chips,
      ),
    ], padded: true);
    final media = p.artworkIds.toSet().length + p.soundIds.toSet().length;
    final absent =
        (check['missingArtwork'] as List).length +
        (check['missingAudio'] as List).length;
    final ends = check['endings'] as List;
    final pages = p.pages.toList();
    final outdated = report != null && report['revision'] != p.revision;
    String issue(GameScene page) {
      if ((check['broken'] as List).contains(page.id)) return l.gwIncomplete;
      if ((check['unreachable'] as List).contains(page.id)) {
        return l.gwUnreachable;
      }
      final locks = [
        for (final (i, option) in page.choices.indexed)
          if (impossible.contains('${page.id}:$i')) option.label,
      ];
      return locks.isEmpty ? '' : '${l.gwCheckLocked} · ${locks.join("、")}';
    }

    String route(List steps) {
      if (steps.isEmpty) return l.gwTrialReach;
      final moves = <String>[];
      String? prior;
      for (final input in steps.cast<ProgramState>()) {
        final String id = input['id'];
        if (id == prior && id.startsWith('dial:')) moves.removeLast();
        moves.add(_stepName(p, input, l.gwCheckControl));
        prior = id;
      }
      return moves.join('  →  ');
    }

    void replay(GameScene page, List steps) {
      final trial = GameTrial.start(
        p,
        seed: report!['pathSeeds'][page.id],
        owner: TrialOwner.paused,
        goal: page.name,
      );
      for (final step in steps.cast<ProgramState>()) {
        if (trial.native(step) != null) {
          trial.goal = l.gwPreviewMismatch;
          break;
        }
      }
      widget.desk.save(trial);
      widget.replay(trial);
    }

    Widget results() {
      final rows = <Widget>[];
      for (final page in pages) {
        final detail = issue(page);
        if (local) {
          rows.add(
            inspect(
              page.id,
              page.name,
              detail.isNotEmpty
                  ? detail
                  : p.scenes.contains(page)
                  ? l.gwCheckValid
                  : l.gwPanel,
              alert: detail.isNotEmpty,
              open: () => widget.open(page),
            ),
          );
        } else if (report != null && p.scenes.contains(page)) {
          final steps = report['paths'][page.id] as List?;
          rows.add(
            inspect(
              page.id,
              page.name,
              steps == null
                  ? l.gwInspectUnseen
                  : '${l.gwInspectPath}  ·  ${route(steps)}',
              alert: steps == null,
              action: l.gwCheckReplay,
              open: steps == null || report['pathSeeds']?[page.id] == null
                  ? null
                  : () => replay(page, steps),
            ),
          );
        }
      }
      if (rows.isEmpty) return note(l.gwCheckCustom);
      if (!hidden) return panel(rows);
      // Keep the number and names of unseen scenes out of the closed report.
      final index = pages.indexWhere((page) => page.id == revealed);
      final visible = index >= 0 && index < rows.length;
      return panel([
        if (visible) rows[index],
        Align(
          alignment: Alignment.centerLeft,
          child: UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => setState(
              () =>
                  revealed = pages[visible ? (index + 1) % rows.length : 0].id,
            ),
            children: [
              const UiGlyph(UiGlyphs.eye),
              Text(visible ? l.gwCheckReveal : l.gwReveal),
            ],
          ),
        ),
      ]);
    }

    final start = UiBtn(
      tone: UiBtnTone.solid,
      size: UiBtnSize.small,
      onTap: busy
          ? () {
              active!.cancel();
              setState(() => active = null);
            }
          : valid && p.playable && !blocked
          ? _exercise
          : null,
      children: [
        UiGlyph(busy ? UiGlyphs.stop : UiGlyphs.play),
        Text(
          busy
              ? l.common_cancel
              : novice
              ? l.gwCheckLook
              : l.gwCheckStart,
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(child: Text(l.gwCheck, style: literaryType(25, c.ink))),
            UiBtn(
              tone: UiBtnTone.ghost,
              size: UiBtnSize.small,
              onTap: widget.past,
              tooltip: l.gwTryPast,
              children: [
                const UiGlyph(UiGlyphs.clock),
                if (!tight) Text(l.gwTryPast),
              ],
            ),
            UiIconBox(
              glyph: UiGlyphs.close,
              tooltip: l.common_close,
              onTap: widget.close,
            ),
          ],
        ),
        segment(status, tab, (s) => tab = s),
        if (local) ...[
          if (!hidden && (p.scenes.isNotEmpty || media > 0))
            summary([
              if (p.scenes.isNotEmpty)
                chip(
                  l.gwCheckLinks,
                  reachable.length,
                  p.scenes.length,
                  c.accent,
                ),
              if (ends.isNotEmpty)
                chip(
                  l.gwEnd,
                  ends.where(reachable.contains).length,
                  ends.length,
                  c.goldInk,
                ),
              if (media > 0) chip(l.gwCheckAssets, media - absent, media, c.ok),
            ]),
          if (blocked) note(l.gwInspectMissing, tint: c.goldInk),
          if (hidden && impossible.isNotEmpty)
            note(l.gwCheckLocked, tint: c.goldInk),
          heading(l.gwCheckSummary),
          results(),
          note(l.gwInspectHint),
          if (reports.isNotEmpty && reports.first['revision'] != p.revision)
            note(l.gwInspectChanged, tint: c.goldInk),
        ] else ...[
          if (novice)
            note('${l.gwInspectBlindHelp}   ${l.gwBudget}  ${widget.allowance}')
          else
            segment(modes, strategy, (s) => strategy = s),
          panel([
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 12,
              children: [
                if (!novice) field(l.gwRuns, count, (v) => count = v),
                field(l.gwTrialSteps, limit, (v) => limit = v),
                field(l.gwInspectSeed, seed, (v) => seed = v),
                if (!tight) start,
              ],
            ),
          ], padded: true),
          if (tight) Align(alignment: Alignment.centerRight, child: start),
          if (busy) const UiProgressBar(),
          if (failed) note(l.gwTrialIncomplete, tint: c.goldInk),
          if (!valid && !novice)
            note('1–1000   ·   1–200   ·   ≥ 0', tint: c.goldInk),
          if (blocked) note(l.gwInspectMissing, tint: c.goldInk),
          if (report == null)
            note(l.gwInspectNoRun)
          else ...[
            if (outdated) note(l.gwInspectChanged, tint: c.goldInk),
            heading(l.gwPreviewSummary),
            note(
              '${l.gwRuns}  ${report['runs']}   ·   ${l.gwTrialSteps}  ${report['limit']}   ·   ${l.gwInspectSeed}  ${report['seed']}',
            ),
            summary([
              if (!hidden && p.program == null && ends.isNotEmpty)
                chip(l.gwCheckGoal, report['finished'], report['runs'], c.ok),
              chip(l.gwTrialSave, report['restored'], report['runs'], c.accent),
              chip(l.gwBlocked, report['stalled'], report['runs'], c.goldInk),
              if (!hidden && !tight)
                chip(
                  l.gwCheckRest,
                  report['unfinished'],
                  report['runs'],
                  c.muted,
                ),
            ]),
            if (report['previous'] case final ProgramState then)
              note(
                '${l.gwInspectPrevious}   ·   ${l.gwBlocked}   ${then['stalled']} → ${report['stalled']}   ·   ${l.gwTrialSave}   ${then['restored']} → ${report['restored']}',
              ),
            if (!outdated) results(),
            if (report['finalValues'] case final ProgramState values
                when !hidden && !outdated && values.isNotEmpty) ...[
              heading(l.gwCheckForecast),
              panel([
                for (final stat in p.stats)
                  if (values[stat.id] case final ProgramState band)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      child: Wrap(
                        spacing: 18,
                        runSpacing: 5,
                        children: [
                          Text(
                            stat.name,
                            style: UiText.sans(
                              13,
                              color: c.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                          note(
                            '${l.gwCheckSpan}   ${band['min']} – ${band['max']}',
                          ),
                          note(
                            '${l.gwCheckMean}   ${(band['sum'] / report['runs']).toStringAsFixed(2)}',
                          ),
                        ],
                      ),
                    ),
              ]),
            ],
            note(l.gwInspectPathHint),
            note(l.gwInspectScope),
          ],
        ],
      ],
    );
  }
}
