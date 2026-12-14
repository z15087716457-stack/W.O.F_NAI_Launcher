part of 'game_workshop_view.dart';

extension _StoryDirection on _GameWorkshopViewState {
  Future<void> _direction(GameProject p, {String? trigger}) async {
    final l = context.l10n, c = context.ui;
    final prior = p.direction;
    var style = prior?.style.name ?? 'off';
    var brief = prior?.brief ?? '',
        plan = prior?.plan ?? '',
        endings = prior?.endings.join('\n') ?? '';
    var extra = prior?.openEnd ?? false,
        requiredHost = prior?.requireModel ?? false;
    final cues = [
      for (final entry
          in prior?.cues.entries ?? const <MapEntry<String, GameCue>>[])
        _CueRow(entry.key, entry.value),
    ];
    var backstage = trigger != null;
    var selected =
        cues.where((e) => e.when == trigger).firstOrNull ?? cues.firstOrNull;
    final changed = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final cue = selected;
          final enabled = style != 'off';
          final words = <String>{};
          final invalid = cues
              .where((e) => !e.valid || !words.add(e.when.trim()))
              .firstOrNull;
          Widget toggle(String label, bool value, VoidCallback flip) =>
              Semantics(
                toggled: value,
                child: UiPressable(
                  onTap: () => set(flip),
                  builder: (_, hover) => Row(
                    spacing: 14,
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: UiText.sans(
                            13,
                            color: hover ? c.goldInk : c.ink,
                          ),
                        ),
                      ),
                      UiSwitch(value: value, activeColor: c.goldInk),
                    ],
                  ),
                ),
              );
          final mode = StudioSelect<String>(
            key: const Key('direction-mode'),
            value: style,
            options: [
              StudioSelectOption(value: 'off', label: l.gwRoleOff),
              StudioSelectOption(value: 'scripted', label: l.gwFixed),
              StudioSelectOption(value: 'guided', label: l.gwGuided),
              StudioSelectOption(value: 'free', label: l.gwFree),
            ],
            onChanged: (v) => set(() => style = v),
          );
          void add() {
            set(() {
              selected = _CueRow('', const GameCue([]));
              cues.add(selected!);
            });
          }

          return StudioDialogFrame(
            width: 584,
            title: l.gwRole,
            glyph: UiGlyphs.branch,
            subtitle: p.title,
            body: SingleChildScrollView(
              key: ValueKey(backstage),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 15,
                children: [
                  if (enabled)
                    UiSegmented<bool>(
                      values: const [false, true],
                      selected: backstage,
                      labelOf: (hidden) => hidden ? l.gwCue : l.gwDirectorHost,
                      expand: true,
                      height: 34,
                      onChanged: (v) => set(() => backstage = v),
                    ),
                  if (!backstage) ...[
                    mode,
                    Text(l.gwRoleHint, style: UiText.sans(12, color: c.muted)),
                    if (enabled) ...[
                      toggle(
                        l.gwHostRequired,
                        requiredHost,
                        () => requiredHost = !requiredHost,
                      ),
                      StudioField(
                        label: l.gwRoleBrief,
                        child: StudioTextField(
                          key: const Key('direction-brief'),
                          initialValue: brief,
                          minLines: 3,
                          maxLines: 6,
                          onChanged: (v) => brief = v,
                        ),
                      ),
                      StudioField(
                        label: l.gwKnownEnds,
                        child: StudioTextField(
                          key: const Key('direction-endings'),
                          initialValue: endings,
                          hint: extra ? null : l.gwDirectorNoEnd,
                          minLines: 2,
                          maxLines: 5,
                          onChanged: (v) => endings = v,
                        ),
                      ),
                      toggle(l.gwExtraEnds, extra, () => extra = !extra),
                    ],
                  ] else ...[
                    Text(
                      l.gwCueHelp,
                      style: UiText.sans(12, color: c.muted, height: 1.55),
                    ),
                    StudioField(
                      label: l.gwCueNotes,
                      trailingWidget: UiGlyph(
                        UiGlyphs.lock,
                        color: c.goldInk,
                        size: 13,
                      ),
                      child: StudioTextField(
                        key: const Key('direction-plan'),
                        initialValue: plan,
                        hint: l.gwDirectorPlan,
                        minLines: 2,
                        maxLines: 5,
                        onChanged: (v) => plan = v,
                      ),
                    ),
                    SizedBox(height: 1, child: ColoredBox(color: c.line)),
                    Row(
                      spacing: 8,
                      children: [
                        if (cues.length > 1)
                          Expanded(
                            child: StudioSelect<_CueRow>(
                              key: const Key('direction-cues'),
                              compact: true,
                              value: cue,
                              options: [
                                for (final (i, e) in cues.indexed)
                                  StudioSelectOption(
                                    value: e,
                                    subtitle: e == invalid
                                        ? (e.validLimits
                                              ? l.gwCueCheck
                                              : l.gwFieldError)
                                        : null,
                                    label:
                                        '${i + 1}  ·  ${e.when.trim().isEmpty ? l.gwDirectorTrigger : e.when}',
                                  ),
                              ],
                              onChanged: (v) => set(() => selected = v),
                            ),
                          )
                        else if (cue != null)
                          Expanded(
                            child: Text(
                              l.gwDirectorTrigger,
                              style: UiText.sans(
                                13,
                                color: c.ink,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        if (cues.length > 1)
                          UiIconBox(
                            key: const Key('direction-new'),
                            glyph: UiGlyphs.plus,
                            tooltip: l.gwCueNew,
                            onTap: add,
                            size: 28,
                            glyphSize: 14,
                          )
                        else
                          StudioDialogBtn(
                            key: const Key('direction-new'),
                            tone: StudioDialogBtnTone.ghost,
                            label: l.gwCueNew,
                            glyph: UiGlyphs.plus,
                            tooltip: l.gwCueNew,
                            small: true,
                            onPressed: add,
                          ),
                        if (cue != null)
                          UiIconBox(
                            key: const Key('direction-delete'),
                            glyph: UiGlyphs.trash,
                            size: 28,
                            glyphSize: 14,
                            tooltip: l.common_delete,
                            onTap: () => set(() {
                              cues.remove(cue);
                              selected = cues.firstOrNull;
                            }),
                          ),
                      ],
                    ),
                    if (cue != null) cue.form(ctx, p, set),
                    if (cue != null &&
                        cue == invalid &&
                        cue.validLimits &&
                        (cue.when.trim().isNotEmpty ||
                            cue.visible.trim().isNotEmpty))
                      Text(
                        l.gwCueCheck,
                        style: UiText.sans(12, color: c.error),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              StudioDialogBtn(
                label: l.common_cancel,
                tone: StudioDialogBtnTone.ghost,
                onPressed: () => Navigator.pop(ctx),
              ),
              StudioDialogBtn(
                key: const Key('direction-save'),
                tone: StudioDialogBtnTone.primary,
                onPressed: !enabled || invalid == null
                    ? () => Navigator.pop(ctx, true)
                    : backstage && invalid == cue
                    ? null
                    : () => set(() {
                        backstage = true;
                        selected = invalid;
                      }),
                label: l.common_save,
              ),
            ],
          );
        },
      ),
    );
    if (changed != true || !mounted || project != p) return;
    _edit(
      () => p.direction = style == 'off'
          ? null
          : GameDirection(
              style: GameFreedom.values.byName(style),
              requireModel: requiredHost,
              brief: brief.trim(),
              plan: plan.trim(),
              endings: _directorLines(endings),
              openEnd: extra,
              cues: {for (final cue in cues) cue.when.trim(): cue.read()},
            ),
    );
  }
}

List<String> _directorLines(String text) => text
    .split('\n')
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toSet()
    .toList();

class _CueRow {
  _CueRow(this.when, GameCue cue)
    : visible = cue.lines.join('\n'),
      scene = cue.scene,
      witnesses = cue.witnesses,
      limits = {for (final e in cue.conditions) e.stat: _Change(e)};

  String when, visible, witnesses;
  String? scene;
  final Map<String, _Change> limits;

  bool get valid =>
      when.trim().isNotEmpty && visible.trim().isNotEmpty && validLimits;

  GameCue read() => GameCue(
    _directorLines(visible),
    scene: scene,
    conditions: [for (final e in limits.entries) e.value.read(e.key)!],
    witnesses: witnesses.trim(),
  );

  bool _valid(MapEntry<String, _Change> entry) {
    final limit = entry.value.read(entry.key);
    return limit != null && (limit.minimum != null || limit.maximum != null);
  }

  bool get validLimits => limits.entries.every(_valid);

  Widget form(BuildContext ctx, GameProject p, StateSetter update) {
    final l = ctx.l10n, c = ctx.ui;
    final available = p.stats.where((s) => !limits.containsKey(s.id));
    final errors = {
      for (final e in limits.entries)
        if (!_valid(e)) e.key,
    };
    final phrase = StudioTextField(
      key: const Key('cue-trigger'),
      initialValue: when,
      hint: l.gwCueKey,
      onChanged: (s) => update(() => when = s),
    );
    final scope = StudioSelect<String>(
      key: const Key('cue-scene'),
      leading: UiGlyph(UiGlyphs.branch, size: 14, color: c.muted),
      value: scene ?? '',
      options: [
        StudioSelectOption(value: '', label: l.gwAnyScene),
        for (final s in p.scenes)
          StudioSelectOption(value: s.id, label: s.name),
      ],
      onChanged: (s) => update(() => scene = s.isEmpty ? null : s),
    );
    Widget limit(_Number n, String label, String sign, bool invalid) =>
        Expanded(
          child: StudioTextField(
            initialValue: n.raw,
            hint: label,
            error: invalid,
            prefix: Tooltip(
              message: label,
              child: Text(sign, style: UiText.sans(13, color: c.muted)),
            ),
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            onChanged: (v) => update(() => n.raw = v.trim()),
          ),
        );
    return Column(
      key: ObjectKey(this),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (p.scenes.isEmpty)
          phrase
        else
          LayoutBuilder(
            builder: (_, b) => b.maxWidth < 375
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [phrase, scope],
                  )
                : Row(
                    spacing: 12,
                    children: [
                      Expanded(flex: 3, child: phrase),
                      Expanded(flex: 2, child: scope),
                    ],
                  ),
          ),
        StudioField(
          label: l.gwCueLines,
          child: StudioTextField(
            key: const Key('cue-lines'),
            initialValue: visible,
            hint: l.gwDirectorNotice,
            minLines: 2,
            maxLines: 5,
            onChanged: (s) => update(() => visible = s),
          ),
        ),
        StudioField(
          label: l.gwDirectorActors,
          child: StudioTextField(
            key: const Key('cue-witnesses'),
            initialValue: witnesses,
            hint: l.gwDirectorWho,
            onChanged: (s) => witnesses = s,
          ),
        ),
        if (p.stats.isNotEmpty)
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  l.gwDirectorLimit,
                  style: UiText.sans(12, color: c.ink, weight: FontWeight.w500),
                ),
              ),
              if (available.isNotEmpty)
                UiAnchoredMenu(
                  right: true,
                  items: [
                    for (final s in available)
                      UiMenuItem(
                        key: ValueKey('cue-limit-${s.id}'),
                        label: s.name,
                        onTap: () => update(
                          () => limits[s.id] = _Change(GameEffect(s.id)),
                        ),
                      ),
                  ],
                  trigger: (open) => StudioDialogBtn(
                    key: const Key('cue-limit-add'),
                    label: l.gwDirectorAddLimit,
                    tone: StudioDialogBtnTone.ghost,
                    glyph: UiGlyphs.plus,
                    small: true,
                    onPressed: open,
                  ),
                ),
            ],
          ),
        for (final e in limits.entries) ...[
          Row(
            key: ValueKey('cue-bounds-${e.key}'),
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  p.stat(e.key).name,
                  style: UiText.sans(12.5, color: c.goldInk),
                ),
              ),
              limit(e.value.min, l.gwAtLeast, '≥', errors.contains(e.key)),
              limit(e.value.max, l.gwAtMost, '≤', errors.contains(e.key)),
              UiIconBox(
                size: 25,
                glyphSize: 13,
                glyph: UiGlyphs.close,
                tooltip: l.common_delete,
                onTap: () => update(() => limits.remove(e.key)),
              ),
            ],
          ),
          if (errors.contains(e.key))
            Text(
              l.gwDirectorLimitsHelp,
              style: UiText.sans(12, color: c.error),
            ),
        ],
      ],
    );
  }
}
