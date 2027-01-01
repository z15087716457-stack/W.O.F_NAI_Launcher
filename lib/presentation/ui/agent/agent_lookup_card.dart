part of 'agent_thread.dart';

/// Adjacent calls share one result panel. Keep the original steps for inspection.
final class _LookupGroup {
  _LookupGroup(AgentStep first) : steps = [first];
  final List<AgentStep> steps;
  AgentStep get first => steps.first;
  bool accepts(AgentStep next) =>
      first.tool == next.tool && first.lookup?.source == next.lookup?.source;

  // Round robin: a batch of name checks must not start with 24 variants of
  // the very first query. Preserve the ranking within each individual result.
  List<AgentTagHit> get hits {
    final unique = <String, AgentTagHit>{};
    for (var rank = 0; ; rank++) {
      var more = false;
      for (final step in steps) {
        final hit = step.tags.elementAtOrNull(rank);
        if (hit == null) continue;
        more = true;
        unique.putIfAbsent(hit.tag, () => hit);
      }
      if (!more) return unique.values.toList();
    }
  }
}

class _LookupCard extends StatefulWidget {
  const _LookupCard({super.key, required this.group, this.inline = false});
  final _LookupGroup group;
  final bool inline;
  @override
  State<_LookupCard> createState() => _LookupCardState();
}

class _LookupCardState extends State<_LookupCard> with _CopyFeedback {
  int _extra = 0;
  bool _collapsed = false, _details = false;
  final _expanded = <String>{};
  String _notice(AppLocalizations l, AgentLookupIssue issue) => switch (issue) {
    AgentLookupIssue.invalid => l.ag_lookupInvalid,
    AgentLookupIssue.relatedLimit => l.ag_relatedLimit,
    AgentLookupIssue.cancelled => l.modelRequest_statusCancelled,
    AgentLookupIssue.blocked => l.ag_lookupBlocked,
    AgentLookupIssue.disabled => l.ag_lookupDisabled,
    AgentLookupIssue.busy => l.ag_lookupBusy,
    AgentLookupIssue.noIndex => l.ag_lookupNoIndex,
    AgentLookupIssue.failed => l.ag_lookupFailed,
    AgentLookupIssue.partial => l.ag_lookupPartial,
    AgentLookupIssue.examplesUnavailable => l.ag_lookupNoExamples,
    AgentLookupIssue.omitted => l.ag_lookupOmitted,
  };

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final first = group.first;
    final id = first.id;
    final steps = group.steps;
    final l = context.l10n;
    final c = context.ui;
    final wiki = first.tool == 'wiki_query';
    final related = first.tool == 'tag_related';
    final source = switch (first.lookup?.source) {
      'gallery' => l.set_rgShortGallery,
      'wiki' => l.set_rgShortWiki,
      'blocks' => l.ag_mentionBlocks,
      'tags' => l.set_rgShortTags,
      _ => null,
    };
    final title = first.tool == 'tag_query'
        ? l.ag_tagList
        : _callLabel(l, first.tool);
    final hits = group.hits;
    final subjects = steps.map((s) => s.subject).whereType<String>().toSet();
    if (wiki && !_collapsed && hits.length == 1) {
      subjects.remove(hits.single.tag);
    }
    final docs = [
      for (final s in steps)
        if (s.lookup case final lookup?) ...lookup.documents,
    ];
    final size = hits.length + docs.length;
    final count = steps.length == 1 ? first.lookup?.total ?? size : size;
    final failed = steps.any((s) => s.status == AgentStepStatus.failed);
    final missing = <String>{};
    final issues = <AgentLookupIssue, Set<String>>{};
    final empty = <String>{};
    var truncated = false;
    for (final step in steps) {
      final info = step.lookup;
      if (info == null) continue;
      missing.addAll(info.missing);
      if (info.issue case final issue?) {
        final affected = issues.putIfAbsent(issue, () => <String>{});
        if (steps.length > 1 && step.subject != null) {
          affected.add(step.subject!);
        }
      }
      if (info.total == 0 && info.issue == null && info.missing.isEmpty) {
        empty.add(step.subject ?? '');
      }
      if ((info.total ?? 0) > step.tags.length + info.documents.length) {
        truncated = true;
      }
    }
    final notes = [
      for (final entry in issues.entries)
        [
          _notice(l, entry.key),
          ...entry.value.take(6),
          if (entry.value.length > 6) '…',
        ].join(' · '),
      if (missing.isNotEmpty)
        '${wiki ? l.ag_lookupNoMatch : l.ag_lookupUnknown} · ${missing.join(' · ')}',
      if (empty.isNotEmpty)
        if (steps.length == 1)
          (related ? l.ag_lookupNoRelated : l.ag_lookupNoMatch)
        else
          [l.ag_lookupNoMatch, ...empty.where((s) => s.isNotEmpty)].join(' · '),
      if (truncated) size == 0 ? l.ag_lookupOmitted : l.ag_lookupTruncated,
    ];

    final limit = (widget.inline ? 5 : 8) + _extra;
    final docLimit = 2 + _extra;
    final hasDetails = steps.any(
      (s) => s.hasArguments || s.hasResult || s.images.isNotEmpty,
    );
    final accent = failed ? (size > 0 ? c.amber : c.error) : c.muted;
    final mutedStyle = UiText.sans(11.5, color: c.muted);
    final table = !wiki && hits.isNotEmpty;
    final available = table
        ? hits.length
        : wiki
        ? hits.length
        : docs.length;
    final shown = table ? limit : docLimit;
    final batch = hits.map((e) => e.tag).join(', ');
    final copy = _MiniAction(
      copied == batch ? AgentGlyphs.check : AgentGlyphs.copy,
      copied == batch ? l.common_copied : l.ag_psCopyAll,
      () => _copy(batch),
      key: Key('agent-copy-tags-$id'),
    );
    return Column(
      key: Key('agent-lookup-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.inline) ...[
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: _FlatAction(
                  key: Key('agent-lookup-toggle-$id'),
                  onTap: () {
                    _preserveReadingPosition(context, opening: _collapsed);
                    setState(() => _collapsed = !_collapsed);
                  },
                  builder: (hot) => Row(
                    spacing: 6,
                    children: [
                      AgentActivityGlyph(
                        _motionKind(first.tool),
                        size: 15,
                        color: hot ? c.ink : accent,
                      ),
                      Flexible(
                        child: AgentOverflowText(
                          title,
                          style: UiText.sans(
                            13,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (count > 0 || notes.isEmpty)
                        Text(l.ag_lookupCount(count), style: mutedStyle),
                      AgentIcon(
                        _collapsed
                            ? AgentGlyphs.chevronRight
                            : AgentGlyphs.chevron,
                        size: 12,
                        color: c.faint,
                      ),
                    ],
                  ),
                ),
              ),
              if (table && !_collapsed) copy,
              if (hasDetails)
                AgentIconButton(
                  key: Key('agent-lookup-details-$id'),
                  glyph: AgentGlyphs.terminal,
                  tooltip: l.ag_toolDetails,
                  small: true,
                  active: _details,
                  onPressed: () {
                    _preserveReadingPosition(context, opening: !_details);
                    setState(() => _details = !_details);
                  },
                ),
            ],
          ),
          if (_collapsed && notes.isNotEmpty)
            AgentOverflowText(notes.first, style: mutedStyle),
        ],
        if (source != null ||
            (!widget.inline &&
                (related || first.tool == 'studio_search') &&
                subjects.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: AgentOverflowText(
              [
                ?source,
                ...subjects.take(5),
                if (subjects.length > 5) '…',
              ].join(' · '),
              style: mutedStyle,
            ),
          ),
        if (!_collapsed) ...[
          if (table)
            Column(
              key: Key('agent-step-tags-$id'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(
                    left: 2,
                    top: 1,
                    bottom: 3,
                    right: 3,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: Text(
                          l.ag_tableTag,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ),
                      Expanded(
                        flex: 4,
                        child: Text(
                          l.blockAppearance_translation,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        child: Text(
                          l.ag_tableCount,
                          textAlign: TextAlign.right,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final hit in hits.take(limit)) _tag(context, hit),
              ],
            ),
          if (wiki)
            for (final (i, hit) in hits.take(docLimit).indexed)
              _entry(context, i, hit.tag, hit.summary, hit),
          for (final (i, item) in docs.take(docLimit).indexed)
            _entry(context, hits.length + i, item.title, item.summary, null),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            children: [
              if (available > shown)
                _MiniAction(
                  AgentGlyphs.chevronRight,
                  available - shown <= 24
                      ? l.ag_showHits(available)
                      : l.ag_galleryMore(available - shown),
                  () {
                    _preserveReadingPosition(context, opening: true);
                    setState(() => _extra += 24);
                  },
                  key: Key('agent-tags-more-$id'),
                ),
              if (_extra > 0)
                _MiniAction(AgentGlyphs.chevron, l.ag_diffCollapse, () {
                  _preserveReadingPosition(context, opening: false);
                  setState(() => _extra = 0);
                }, key: Key('agent-tags-less-$id')),
              if (widget.inline && table) copy,
            ],
          ),
          for (final text in notes)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AgentOverflowText(
                text,
                maxLines: 2,
                style: UiText.sans(11.5, color: accent),
              ),
            ),
        ],
        if (widget.inline)
          _RawSteps(steps)
        else if (_details)
          if (steps.length == 1)
            _StepDetail(step: first, showTool: true)
          else
            _Process(
              index: 0,
              scope: 'lookups/$id',
              items: steps,
              live: false,
              foldable: false,
            ),
      ],
    );
  }

  Widget _tag(BuildContext context, AgentTagHit hit) {
    final c = context.ui;
    final ok = copied == hit.tag;
    final t = hit, step = widget.group.first, l = context.l10n;
    final tip = [
      [
        t.tag,
        if (t.translation != null && t.translation!.isNotEmpty) t.translation!,
      ].join(' · '),
      [
        category(l, t.category),
        if (t.count != null) l.ag_tagCount(agentNumber(t.count!)),
      ].where((x) => x.isNotEmpty).join(' · '),
      if (step.tool == 'tag_related') ...[
        if (t.score case final score? when score.isFinite)
          l.ag_relatedScore(score.toStringAsPrecision(3)),
        if (t.support case final count?)
          [l.ag_relatedSupport(count), ...t.sources].join(' · '),
      ],
      if (t.summary != null && t.summary!.isNotEmpty) t.summary!,
    ].where((x) => x.isNotEmpty).join('\n');
    return Tooltip(
      message: tip,
      constraints: const BoxConstraints(maxWidth: 320),
      waitDuration: const Duration(milliseconds: 550),
      child: _FlatAction(
        key: Key('agent-tag-${step.id}-${hit.tag}'),
        label: '${l.ag_copy} ${hit.tag}',
        onTap: () => _copy(hit.tag),
        builder: (hover) => Container(
          constraints: const BoxConstraints(minHeight: 28),
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: hover ? c.hover : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 6,
                child: Row(
                  spacing: 7,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color(c, hit.category),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 4, 6, 4),
                        child: Text(
                          hit.tag,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(
                            11.8,
                            height: 1.4,
                            color: hover ? c.accent : c.ink,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Text(
                  hit.translation ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(12, color: c.muted),
                ),
              ),
              SizedBox(
                width: 48,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ok || hover
                      ? AgentIcon(
                          ok ? AgentGlyphs.check : AgentGlyphs.copy,
                          size: 14,
                          color: ok ? c.ok : c.muted,
                        )
                      : Text(
                          hit.count == null ? '' : agentTokens(hit.count!),
                          style: UiText.mono(11, color: c.muted),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entry(
    BuildContext context,
    int index,
    String title,
    String? summary,
    AgentTagHit? hit,
  ) {
    final c = context.ui;
    final id = '${widget.group.first.id}-$index';
    final expanded = _expanded.contains(id);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hit != null)
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: title,
                          style: UiText.mono(
                            12.5,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                        if (hit.translation case final name?)
                          TextSpan(
                            text: '   $name',
                            style: UiText.sans(11.5, color: c.muted),
                          ),
                      ],
                    ),
                  ),
                ),
                AgentIconButton(
                  key: Key('agent-tag-${widget.group.first.id}-$title'),
                  glyph: copied == title ? AgentGlyphs.check : AgentGlyphs.copy,
                  tooltip: copied == title
                      ? context.l10n.common_copied
                      : context.l10n.ag_copy,
                  small: true,
                  onPressed: () => _copy(title),
                ),
              ],
            )
          else
            AgentOverflowText(
              title,
              style: UiText.sans(12, color: c.ink, weight: FontWeight.w500),
            ),
          if (summary != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: LayoutBuilder(
                builder: (context, box) {
                  final style = UiText.sans(12.2, color: c.muted, height: 1.65);
                  final painter = TextPainter(
                    text: TextSpan(
                      text: summary,
                      style: DefaultTextStyle.of(context).style.merge(style),
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 2,
                  )..layout(maxWidth: box.maxWidth);
                  final canExpand = painter.didExceedMaxLines;
                  painter.dispose();
                  if (!canExpand) return Text(summary, style: style);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          summary,
                          style: style,
                          maxLines: expanded ? null : 2,
                          overflow: expanded ? null : TextOverflow.ellipsis,
                        ),
                      ),
                      AgentIconButton(
                        key: Key('agent-summary-$id'),
                        glyph: expanded
                            ? AgentGlyphs.chevron
                            : AgentGlyphs.chevronRight,
                        tooltip: expanded
                            ? context.l10n.ag_diffCollapse
                            : context.l10n.ag_lookupSummary,
                        small: true,
                        onPressed: () => setState(
                          () => expanded
                              ? _expanded.remove(id)
                              : _expanded.add(id),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          if (hit != null) _pairings(context, hit),
        ],
      ),
    );
  }

  // Only surface pairings backed by a co-occurrence result in this turn.
  // A wiki page alone doesn't provide recommendations.
  Widget _pairings(BuildContext context, AgentTagHit wiki) {
    final turn = context
        .dependOnInheritedWidgetOfExactType<AgentTurnNavigationScope>();
    if (turn == null) return const SizedBox.shrink();
    String canonical(String tag) =>
        tag.trim().toLowerCase().replaceAll(' ', '_');
    final source = canonical(wiki.tag);
    final choices = <String, AgentTagHit>{};
    for (final block in turn.blocks.whereType<AgentStepsBlock>()) {
      for (final step in block.steps) {
        if (step.tool != 'tag_related' || step.status != AgentStepStatus.done) {
          continue;
        }
        for (final tag in step.tags) {
          if (choices.length == 6) break;
          final name = canonical(tag.tag);
          if (name != source &&
              tag.sources.any((s) => canonical(s) == source)) {
            choices.putIfAbsent(name, () => tag);
          }
        }
      }
    }
    if (choices.isEmpty) return const SizedBox.shrink();
    final key = 'pairings-$source';
    final open = _expanded.contains(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: _Disclosure(
            key: Key('agent-$key'),
            text: context.l10n.ag_tagPairings,
            open: open,
            highlight: true,
            onTap: () => setState(() {
              if (!_expanded.add(key)) _expanded.remove(key);
            }),
          ),
        ),
        if (open)
          for (final tag in choices.values) _tag(context, tag),
      ],
    );
  }

  static Color color(UiColors c, AgentTagCategory k) => switch ((k, c.dark)) {
    (AgentTagCategory.general, true) => const Color(0xff62b9f0),
    (AgentTagCategory.general, false) => const Color(0xff176d9f),
    (AgentTagCategory.artist, true) => const Color(0xffff7b78),
    (AgentTagCategory.artist, false) => const Color(0xffb52c2a),
    (AgentTagCategory.copyright, true) => const Color(0xffd083e0),
    (AgentTagCategory.copyright, false) => const Color(0xff7b4389),
    (AgentTagCategory.character, true) => const Color(0xff7bd27e),
    (AgentTagCategory.character, false) => const Color(0xff2b7834),
    (AgentTagCategory.meta, true) => const Color(0xffffb85c),
    (AgentTagCategory.meta, false) => const Color(0xff925b08),
    (AgentTagCategory.other, _) => c.muted,
  };

  static String category(AppLocalizations l, AgentTagCategory k) => switch (k) {
    AgentTagCategory.general => l.autocomplete_categoryGeneral,
    AgentTagCategory.artist => l.autocomplete_categoryArtist,
    AgentTagCategory.copyright => l.autocomplete_categoryCopyright,
    AgentTagCategory.character => l.autocomplete_categoryCharacter,
    AgentTagCategory.meta => l.autocomplete_categoryMeta,
    AgentTagCategory.other => '',
  };
}
