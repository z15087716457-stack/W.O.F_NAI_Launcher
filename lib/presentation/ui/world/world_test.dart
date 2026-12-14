part of 'world_desk.dart';

Future<void> showWorldTest(
  BuildContext context,
  GameWorld world,
  TextStory? recent,
  ValueChanged<VoidCallback> change, {
  bool rehearsal = false,
  String opening = '',
  bool saveSettings = true,
}) async {
  final choices =
      await showStudioDialog<({int depth, int budget, bool recursive})>(
        context: context,
        builder: (_) =>
            _WorldTest(world, recent, rehearsal, opening, saveSettings),
      );
  if (choices != null && context.mounted) {
    change(() {
      world.depth = choices.depth;
      world.budget = choices.budget;
      world.recursive = choices.recursive;
    });
  }
}

class _WorldTest extends StatefulWidget {
  const _WorldTest(
    this.book,
    this.recent,
    this.rehearsal,
    this.opening,
    this.saveSettings,
  );
  final GameWorld book;
  final TextStory? recent;
  final String opening;
  final bool rehearsal, saveSettings;
  @override
  State<_WorldTest> createState() => _WorldTestState();
}

class _WorldTestState extends State<_WorldTest> {
  late final depth = TextEditingController(text: '${widget.book.depth}');
  late final budget = TextEditingController(text: '${widget.book.budget}');
  late bool recursive = widget.book.recursive;
  bool recent = false;
  String input = '';
  @override
  void dispose() {
    depth.dispose();
    budget.dispose();
    super.dispose();
  }

  Widget _toggle(String text, bool checked, VoidCallback action) => Semantics(
    label: text,
    toggled: checked,
    child: UiPressable(
      onTap: action,
      builder: (ctx, hover) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          UiSwitch(value: checked),
          Text(
            text,
            style: UiText.sans(12, color: hover ? ctx.ui.ink : ctx.ui.muted),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui, world = widget.book;
    final limit = (int.tryParse(budget.text) ?? 0).clamp(0, 65536);
    final count = (int.tryParse(depth.text) ?? 1).clamp(1, 30);
    final now = DateTime.now();
    final protag = world.protagonist;
    final sample = TextStory(
      id: 'test',
      mode: TextStoryMode.adventure,
      engine: TextStoryEngine.thirdParty,
      title: l.gwWorldTest,
      blocks: recent ? widget.recent!.blocks : const [],
      createdAt: now,
      updatedAt: now,
      loreTokenBudget: limit,
      loreScanDepth: count,
      loreRecursiveScanning: recursive,
    );
    final entries = world.resolved.toList();
    final report = TextLorebookEvaluator.evaluate(
      story: sample,
      availableLorebooks: entries,
      persona: protag?.playerProfile(now, now),
      extraScanText: [
        widget.opening,
        input,
      ].where((e) => e.isNotEmpty).join('\n'),
    );
    final hits = {for (final match in report.active) match.entry.id: match};
    final skipped = {for (final skip in report.skipped) skip.entry.id: skip};
    Widget number(String label, TextEditingController ctrl) => StudioField(
      label: label,
      child: StudioTextField(
        controller: ctrl,
        mono: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) => setState(() {}),
      ),
    );
    return StudioDialogFrame(
      width: 570,
      title: widget.rehearsal ? l.gwWorldTry : l.gwWorldTest,
      subtitle: l.gwWorldTryHint,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 13,
          children: [
            if (widget.opening.isNotEmpty)
              Text(
                widget.opening,
                style: UiText.sans(13.5, color: c.ink, height: 1.7),
              ),
            StudioTextField(
              key: const Key('world-test-input'),
              hint: l.gwWorldInput,
              minLines: 3,
              maxLines: 7,
              autofocus: true,
              onChanged: (s) => setState(() => input = s),
            ),
            Row(
              spacing: 14,
              children: [
                Expanded(child: number(l.gwWorldDepth, depth)),
                Expanded(flex: 2, child: number(l.gwWorldBudget, budget)),
              ],
            ),
            Wrap(
              spacing: 20,
              runSpacing: 9,
              children: [
                _toggle(
                  l.gwWorldRecursive,
                  recursive,
                  () => setState(() => recursive = !recursive),
                ),
                if (widget.recent != null)
                  _toggle(
                    l.gwWorldContext,
                    recent,
                    () => setState(() => recent = !recent),
                  ),
              ],
            ),
            Text(
              '${hits.length} / ${entries.length} ${l.gwWorldHit}    ·    ${report.totalTokens} tok',
              style: UiText.mono(12, color: c.muted),
            ),
            for (final e in [
              ...report.triggeredEntries,
              ...entries.where((e) => !hits.containsKey(e.id)),
            ])
              Container(
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 5,
                  children: [
                    Row(
                      spacing: 7,
                      children: [
                        UiGlyph(
                          hits.containsKey(e.id)
                              ? UiGlyphs.check
                              : UiGlyphs.minus,
                          size: 14,
                          color: hits.containsKey(e.id) ? c.ok : c.faint,
                        ),
                        Expanded(
                          child: Text(
                            e.name,
                            style: UiText.sans(
                              13,
                              color: c.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            hits.containsKey(e.id)
                                ? lorebookHitReasonLabel(hits[e.id]!)
                                : !e.enabled
                                ? l.rpGameStopped
                                : skipped.containsKey(e.id)
                                ? lorebookSkipReasonLabel(skipped[e.id]!)
                                : l.gwWorldNoMatch,
                            style: UiText.sans(
                              12,
                              color: hits.containsKey(e.id) ? c.ok : c.muted,
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (hits.containsKey(e.id))
                      Text(
                        e.content,
                        style: UiText.sans(12.5, color: c.muted, height: 1.6),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: l.common_close,
          onPressed: () => Navigator.pop(context),
        ),
        if (widget.saveSettings)
          StudioDialogBtn(
            key: const Key('world-test-save'),
            tone: StudioDialogBtnTone.primary,
            label: l.common_save,
            onPressed: () => Navigator.pop(context, (
              depth: count,
              budget: limit,
              recursive: recursive,
            )),
          ),
      ],
    );
  }
}
