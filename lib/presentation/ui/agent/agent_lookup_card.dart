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
  const _LookupCard({super.key, required this.group});
  final _LookupGroup group;
  @override
  State<_LookupCard> createState() => _LookupCardState();
}

class _LookupCardState extends State<_LookupCard> {
  static const _tagCollapsedCount = 6;
  static const _tagInitialCount = 30;
  static const _tagExpandStep = 24;
  static const _docPreviewCount = 2;

  bool _details = false;
  bool _collapsed = false;
  int _tagLimit = _tagInitialCount;
  int _extra = 0;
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
    final title = agentToolLabel(l, first.tool);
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
    final tagLimit = _tagLimit;
    final docLimit = _docPreviewCount + _extra;
    final hasDetails = steps.any(
      (s) => s.hasArguments || s.hasResult || s.images.isNotEmpty,
    );
    final accent = failed ? (size > 0 ? c.amber : c.error) : c.muted;
    final glyph = wiki
        ? AgentGlyphs.book
        : related
        ? AgentGlyphs.layers
        : first.tool == 'studio_search'
        ? AgentGlyphs.wand
        : AgentGlyphs.search;
    final mutedStyle = UiText.sans(11.5, color: c.muted);
    return Column(
      key: Key('agent-lookup-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: GestureDetector(
                key: Key('agent-lookup-toggle-$id'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _collapsed = !_collapsed),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Row(
                    spacing: 6,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: AgentIcon(glyph, size: 16, color: accent),
                      ),
                      Flexible(
                        child: AgentOverflowText(
                          title,
                          style: UiText.sans(
                            12.5,
                            color: c.ink,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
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
            ),
            if (count > 0 || notes.isEmpty)
              Text(l.ag_lookupCount(count), style: mutedStyle)
            else if (_collapsed)
              Flexible(
                child: AgentOverflowText(notes.first, style: mutedStyle),
              ),
            if (hasDetails)
              AgentIconButton(
                key: Key('agent-lookup-details-$id'),
                glyph: AgentGlyphs.terminal,
                tooltip: l.ag_galleryDetails,
                small: true,
                active: _details,
                onPressed: () => setState(() => _details = !_details),
              ),
          ],
        ),
        if (source != null || subjects.isNotEmpty || steps.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: AgentOverflowText(
              [
                ?source,
                if (steps.length > 1) l.ag_lookupCalls(steps.length),
                ...subjects.take(12),
                if (subjects.length > 12) '…',
              ].join(' · '),
              style: mutedStyle,
            ),
          ),
        if (!_collapsed) ...[
          if (hits.isNotEmpty && !wiki)
            Padding(
              key: Key('agent-step-tags-$id'),
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 4,
                runSpacing: 5,
                children: [
                  for (final hit in hits.take(tagLimit)) _tag(context, hit),
                  ..._tagControls(context, hits.length),
                ],
              ),
            ),
          if (wiki || docs.isNotEmpty) ...[
            for (final (i, item)
                in (wiki
                        ? hits.map(
                            (hit) => (title: hit.tag, summary: hit.summary),
                          )
                        : docs)
                    .take(docLimit)
                    .indexed)
              _entry(
                context,
                i,
                item.title,
                item.summary,
                wiki ? hits[i] : null,
              ),
            if ((wiki ? hits.length : docs.length) > _docPreviewCount)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Wrap(
                  spacing: 5,
                  children: _controls(
                    context,
                    wiki ? hits.length : docs.length,
                    docLimit,
                  ),
                ),
              ),
          ],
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
        if (_details)
          if (steps.length == 1)
            _StepDetail(step: first)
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

  List<Widget> _tagControls(BuildContext context, int total) {
    if (total <= _tagCollapsedCount) return const [];
    final l = context.l10n;
    final style = UiText.sans(11.5, color: context.ui.muted);
    final id = widget.group.first.id;
    return [
      if (total > _tagLimit)
        _Chip(
          key: Key('agent-tags-more-$id'),
          onTap: () => setState(() => _tagLimit += _tagExpandStep),
          child: Text(l.ag_galleryMore(total - _tagLimit), style: style),
        ),
      if (_tagLimit > _tagCollapsedCount)
        _Chip(
          key: Key('agent-tags-less-$id'),
          onTap: () => setState(() => _tagLimit = _tagCollapsedCount),
          child: Text(l.ag_diffCollapse, style: style),
        ),
    ];
  }

  List<Widget> _controls(BuildContext context, int size, int limit) {
    final l = context.l10n;
    final style = UiText.sans(11.5, color: context.ui.muted);
    final id = widget.group.first.id;
    return [
      if (size > limit)
        _Chip(
          key: Key('agent-tags-more-$id'),
          onTap: () => setState(() => _extra += 24),
          child: Text(l.ag_galleryMore(size - limit), style: style),
        ),
      if (_extra > 0)
        _Chip(
          key: Key('agent-tags-less-$id'),
          onTap: () => setState(() => _extra = 0),
          child: Text(l.ag_diffCollapse, style: style),
        ),
    ];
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
            Align(alignment: Alignment.centerLeft, child: _tag(context, hit))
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
                  final style = UiText.sans(12, color: c.muted);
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
        ],
      ),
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

  Widget _tag(BuildContext context, AgentTagHit t) {
    final s = AgentScope.controlsOf(context);
    final c = context.ui;
    final l = context.l10n;
    final step = widget.group.first;
    final tint = color(c, t.category);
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
      waitDuration: const Duration(milliseconds: 450),
      constraints: const BoxConstraints(maxWidth: 320),
      child: _Chip(
        key: Key('agent-tag-${step.id}-${t.tag}'),
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: t.tag));
          s.toast(l.ag_tagCopied(t.tag));
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  t.tag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.mono(11, color: c.ink, height: 1.2),
                ),
              ),
            ),
            if (t.count != null)
              Text(
                agentTokens(t.count!),
                style: UiText.mono(10, color: c.faint, height: 1.2),
              ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatefulWidget {
  const _Chip({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: _hover ? c.hover : agentSunk(c),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _hover ? c.border : c.line),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
