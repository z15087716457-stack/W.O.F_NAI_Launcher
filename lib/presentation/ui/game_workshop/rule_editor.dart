part of 'game_workshop_view.dart';

class _Number {
  _Number([num? initial]) : raw = initial?.toString() ?? '';
  String raw;
  num? get value => num.tryParse(raw);
  bool get valid => raw.isEmpty || value?.isFinite == true;
  int? get integer => int.tryParse(raw);
  Widget input({required StateSetter update, bool error = false}) =>
      StudioTextField(
        key: ObjectKey(this),
        initialValue: raw,
        hint: '—',
        error: error,
        mono: true,
        keyboardType: const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        onChanged: (text) => update(() => raw = text.trim()),
      );
}

/// Give a group of fields equal widths while keeping the labels with them
/// when they wrap. A partly filled line still uses the same column widths.
Widget _ruleFields(List<(String, Widget)> fields, {int columns = 3}) =>
    LayoutBuilder(
      builder: (ctx, box) {
        const gap = 12.0;
        final width = MediaQuery.textScalerOf(ctx).scale(108);
        final count = ((box.maxWidth + gap) / (width + gap)).floor().clamp(
          1,
          math.min(columns, fields.length),
        );
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (label, field) in fields)
              SizedBox(
                width: (box.maxWidth - gap * (count - 1)) / count,
                child: StudioField(label: label, child: field),
              ),
          ],
        );
      },
    );

class _Change {
  _Change(GameEffect e)
    : min = _Number(e.minimum),
      max = _Number(e.maximum),
      set = _Number(e.set),
      delta = _Number(e.delta == 0 ? null : e.delta),
      die = _Number(e.die == 0 ? null : e.die);
  final _Number min, max, set, delta, die;

  bool get reversed =>
      min.value != null && max.value != null && min.value! > max.value!;
  Set<_Number> errors(bool batch) => {
    for (final n in [min, max, delta, set])
      if (!n.valid) n,
    if (reversed) ...[min, max],
    if (batch && set.raw.isNotEmpty) set,
    if (die.raw.isNotEmpty &&
        ((die.integer ?? -1) < 0 || batch && die.integer != 0))
      die,
  };
  GameEffect? read(String key) {
    if (errors(false).isNotEmpty) return null;
    return GameEffect(
      key,
      minimum: min.value,
      maximum: max.value,
      set: set.value,
      delta: delta.value ?? 0,
      die: die.integer ?? 0,
    );
  }
}

extension _Rules on _GameWorkshopViewState {
  Future<void> _form(
    String title, {
    required List<Widget> Function(BuildContext, StateSetter) fields,
    required VoidCallback? Function() accept,
    String? subtitle,
    double width = 492,
    String? Function()? message,
    String glyph = UiGlyphs.pencil,
  }) async {
    var invalid = false;
    final change = await showStudioDialog<VoidCallback>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) {
          final l = context.l10n;
          return StudioDialogFrame(
            width: width,
            glyph: glyph,
            title: title,
            subtitle: subtitle,
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: fields(
                  context,
                  (change) => update(() {
                    change();
                    invalid = false;
                  }),
                ),
              ),
            ),
            actions: [
              if (invalid)
                Text(
                  message?.call() ?? l.gwInvalid,
                  style: UiText.sans(12, color: context.ui.error),
                ),
              StudioDialogBtn(
                label: l.common_cancel,
                tone: StudioDialogBtnTone.ghost,
                onPressed: () => Navigator.pop(ctx),
              ),
              StudioDialogBtn(
                label: l.common_save,
                tone: StudioDialogBtnTone.primary,
                onPressed: () {
                  final apply = accept();
                  if (apply == null) {
                    update(() => invalid = true);
                    return;
                  }
                  Navigator.pop(ctx, apply);
                },
              ),
            ],
          );
        },
      ),
    );
    if (mounted && change != null) _edit(change);
  }

  Widget _ruleToggle(
    BuildContext ctx,
    String key,
    String label,
    bool v,
    VoidCallback flip,
  ) => UiPressable(
    key: ValueKey('trigger-$key'),
    onTap: flip,
    builder: (ctx, hover) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        UiSwitch(value: v, activeColor: ctx.ui.goldInk),
        Flexible(
          child: Text(
            label,
            style: UiText.sans(13, color: hover ? ctx.ui.goldInk : ctx.ui.ink),
          ),
        ),
      ],
    ),
  );

  Future<void> _editStat(GameProject p, [GameStat? stat]) async {
    final l = context.l10n;
    var allowBranch = stat?.allowBranch ?? false;
    var name = stat?.name ?? '', hidden = stat?.hidden ?? false;
    final initial = _Number(stat?.initial ?? 0),
        lower = _Number(stat?.floor),
        upper = _Number(stat?.ceiling),
        places = _Number(stat?.precision ?? 0),
        step = _Number(stat?.step ?? 1);
    await _form(
      stat?.name ?? l.gwNewStat,
      fields: (ctx, update) => [
        _ruleFields([
          (
            l.gwStat,
            StudioTextField(
              key: const Key('game-stat-name'),
              autofocus: true,
              initialValue: name,
              onChanged: (v) => update(() => name = v),
            ),
          ),
          (l.gwInitial, initial.input(update: update)),
          (l.gwLower, lower.input(update: update)),
          (l.gwUpper, upper.input(update: update)),
          (l.gwDecimals, places.input(update: update)),
          (l.gwStep, step.input(update: update)),
        ], columns: 2),
        ColoredBox(color: ctx.ui.line, child: const SizedBox(height: 1)),
        _ruleToggle(
          ctx,
          'visible',
          l.gwVisible,
          !hidden,
          () => update(() => hidden = !hidden),
        ),
        if (!hidden)
          _ruleToggle(
            ctx,
            'branch',
            l.rpBranchShare,
            allowBranch,
            () => update(() => allowBranch = !allowBranch),
          ),
      ],
      accept: () {
        if (initial.value == null ||
            !lower.valid ||
            !upper.valid ||
            step.value == null ||
            places.integer == null) {
          return null;
        }
        final item = GameStat(
          id: stat?.id ?? const Uuid().v4(),
          name: name.trim(),
          initial: initial.value!,
          floor: lower.value,
          ceiling: upper.value,
          precision: places.integer!,
          step: step.value!,
          hidden: hidden,
          allowBranch: !hidden && allowBranch,
        );
        if (!item.valid ||
            (p.panels.any((page) => page.control == item.id) &&
                item.divisions == 0) ||
            p.stats.any((s) => s != stat && s.name == item.name)) {
          return null;
        }
        return () {
          if (stat == null) {
            p.stats.add(item);
          } else {
            p.stats[p.stats.indexOf(stat)] = item;
          }
        };
      },
    );
  }

  void _time(GameProject p) {
    final start = _Number(p.startMinute);
    _form(
      context.l10n.gwStartTime,
      width: 375,
      glyph: UiGlyphs.clock,
      subtitle: context.l10n.gwTimeHelp,
      fields: (ctx, update) => [start.input(update: update)],
      accept: () {
        final value = start.integer;
        if (start.raw.isNotEmpty && value == null ||
            (value ?? 0) < 0 ||
            p.events.any((e) => e.minute <= (value ?? 0))) {
          return null;
        }
        return () => p.startMinute = value;
      },
    );
  }

  Widget _effects(
    BuildContext ctx,
    StateSetter update,
    GameProject p,
    Map<String, _Change> rows, {
    required bool batch,
  }) {
    final l = ctx.l10n, c = ctx.ui;
    // Keep incompatible fields visible until the author clears them.
    final fixed =
        !batch ||
        rows.values.any((v) => v.set.raw.isNotEmpty || v.die.raw.isNotEmpty);
    final columns = [
      (l.gwAtLeast, (_Change row) => row.min),
      (l.gwAtMost, (_Change row) => row.max),
      if (fixed) (l.gwSetValue, (_Change row) => row.set),
      (l.gwChange, (_Change row) => row.delta),
      if (fixed) (l.gwDie, (_Change row) => row.die),
    ];
    final available = p.stats.where((s) => !rows.containsKey(s.id));
    Future<void> create() async {
      final before = p.stats.length;
      await _editStat(p);
      if (ctx.mounted && p.stats.length > before) {
        final item = p.stats.last;
        update(() => rows[item.id] = _Change(GameEffect(item.id)));
      }
    }

    Widget add(VoidCallback open) => StudioDialogBtn(
      key: const Key('rule-add'),
      glyph: UiGlyphs.plus,
      tone: StudioDialogBtnTone.ghost,
      label: l.gwNewStat,
      small: true,
      onPressed: open,
    );
    return LayoutBuilder(
      builder: (ctx, b) {
        final wide =
            b.maxWidth >= MediaQuery.textScalerOf(ctx).scale(fixed ? 565 : 410);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.gwStats,
                    style: UiText.sans(
                      13,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                ),
                if (available.isEmpty)
                  add(create)
                else
                  UiAnchoredMenu(
                    right: true,
                    trigger: add,
                    items: [
                      for (final s in available)
                        UiMenuItem(
                          key: ValueKey('rule-add-${s.id}'),
                          label: s.name,
                          onTap: () => update(
                            () => rows[s.id] = _Change(GameEffect(s.id)),
                          ),
                        ),
                      UiMenuItem(
                        glyph: UiGlyphs.plus,
                        label: l.gwNewStat,
                        onTap: create,
                        divider: true,
                      ),
                    ],
                  ),
              ],
            ),
            if (wide && rows.isNotEmpty)
              Row(
                spacing: 8,
                children: [
                  const Spacer(flex: 3),
                  for (final (title, _) in columns)
                    Expanded(
                      flex: 2,
                      child: Text(
                        title,
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ),
                  const SizedBox(width: 26),
                ],
              ),
            for (final entry in rows.entries)
              Builder(
                key: ValueKey(entry.key),
                builder: (ctx) {
                  final name = p.stat(entry.key).name;
                  final change = entry.value;
                  final invalid = change.errors(batch);
                  final cells = [
                    for (final (label, field) in columns)
                      (
                        label,
                        Semantics(
                          label: '$name · $label',
                          child: field(change).input(
                            update: update,
                            error: invalid.contains(field(change)),
                          ),
                        ),
                      ),
                  ];
                  final title = Text(
                    name,
                    style: UiText.sans(
                      13,
                      color: c.goldInk,
                      weight: FontWeight.w500,
                    ),
                  );
                  final remove = UiIconBox(
                    key: ValueKey('rule-${entry.key}'),
                    glyph: UiGlyphs.close,
                    size: 26,
                    glyphSize: 13,
                    tooltip: '${l.common_delete} · $name',
                    onTap: () => update(() => rows.remove(entry.key)),
                  );
                  if (wide) {
                    return Row(
                      spacing: 8,
                      children: [
                        Expanded(flex: 3, child: title),
                        for (final (_, child) in cells)
                          Expanded(flex: 2, child: child),
                        remove,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      ColoredBox(
                        color: c.line,
                        child: const SizedBox(height: 1),
                      ),
                      Row(
                        children: [
                          Expanded(child: title),
                          remove,
                        ],
                      ),
                      _ruleFields(cells),
                    ],
                  );
                },
              ),
          ],
        );
      },
    );
  }

  void _editRule(GameProject p, {SceneChoice? choice, GameEvent? event}) {
    final l = context.l10n;
    final rule = choice?.rule ?? event?.rule ?? const GameRule();
    final time = _Number(
      choice != null ? rule.minutes : event?.minute ?? (p.startMinute ?? 0) + 1,
    );
    final priority = _Number(event?.priority ?? 0);
    var message = event?.message ?? '';
    var quick = choice?.quick ?? false, batch = choice?.batch ?? false;
    var command = choice?.command ?? '';
    final at = _Number(choice?.autoAt);
    var scheduled = choice?.autoAt != null;
    var expanded = quick || batch || scheduled || command.isNotEmpty;
    final rows = {for (final e in rule.effects) e.stat: _Change(e)};
    _form(
      choice != null
          ? choice.label.trim().isEmpty
                ? l.gwEffects
                : '${l.gwEffects} · ${choice.label}'
          : event == null
          ? l.gwNewEvent
          : l.gwEvents,
      width: 708,
      glyph: choice == null ? UiGlyphs.clock : UiGlyphs.branch,
      subtitle: l.gwRuleHelp,
      message: () {
        if (rows.values.any((row) => row.reversed)) return l.gwRuleRange;
        if (rows.values.any((row) => row.errors(batch).isNotEmpty)) {
          return l.gwFieldError;
        }
        if (batch && !rows.values.any((row) => (row.delta.value ?? 0) != 0)) {
          return l.gwActionBatchHelp;
        }
        if (scheduled) return l.gwActionTimerHelp;
        return null;
      },
      fields: (ctx, update) => [
        if (choice != null) ...[
          UiPressable(
            key: const ValueKey('trigger-open'),
            onTap: () => update(() => expanded = !expanded),
            builder: (ctx, hover) => Row(
              spacing: 7,
              children: [
                UiGlyph(
                  expanded ? UiGlyphs.chevronDown : UiGlyphs.chevronRight,
                  color: ctx.ui.muted,
                ),
                Text(
                  l.gwActionOptions,
                  style: UiText.sans(
                    13,
                    weight: FontWeight.w600,
                    color: hover ? ctx.ui.goldInk : ctx.ui.ink,
                  ),
                ),
              ],
            ),
          ),
          if (expanded) ...[
            Wrap(
              spacing: 22,
              runSpacing: 13,
              children: [
                _ruleToggle(
                  ctx,
                  'box',
                  l.gwActionBox,
                  quick,
                  () => update(() => quick = !quick),
                ),
                _ruleToggle(
                  ctx,
                  'quantity',
                  l.gwActionBatch,
                  batch,
                  () => update(() => batch = !batch),
                ),
                _ruleToggle(
                  ctx,
                  'timer',
                  l.gwActionTimer,
                  scheduled,
                  () => update(() => scheduled = !scheduled),
                ),
              ],
            ),
            if (batch)
              Text(
                l.gwActionBatchHelp,
                style: UiText.sans(12, color: ctx.ui.muted),
              ),
          ],
        ],
        if (choice == null)
          StudioTextField(
            key: const Key('rule-message'),
            initialValue: message,
            hint: l.gwMessage,
            onChanged: (v) => update(() => message = v),
          ),
        _ruleFields([
          (choice == null ? l.gwMinute : l.gwCost, time.input(update: update)),
          if (choice == null) (l.gwPriority, priority.input(update: update)),
          if (choice != null && expanded) ...[
            (
              l.gwActionCommand,
              StudioTextField(
                key: const ValueKey('trigger-phrase'),
                initialValue: command,
                hint: l.gwActionExact,
                onChanged: (v) => update(() => command = v),
              ),
            ),
            if (scheduled) (l.gwActionMinute, at.input(update: update)),
          ],
        ]),
        if (scheduled)
          Text(
            l.gwActionTimerHelp,
            style: UiText.sans(12, color: ctx.ui.muted),
          ),
        ColoredBox(color: ctx.ui.line, child: const SizedBox(height: 1)),
        _effects(ctx, update, p, rows, batch: batch),
      ],
      accept: () {
        final minutes = time.integer;
        if (minutes == null || minutes < 0) return null;
        final effects = <GameEffect>[];
        for (final e in rows.entries) {
          final effect = e.value.read(e.key);
          if (effect == null) return null;
          effects.add(effect);
        }
        if (choice != null) {
          final change = GameRule(minutes: minutes, effects: effects);
          if (batch && !change.canBatch) return null;
          if (scheduled &&
              (at.integer == null ||
                  at.integer! <= (p.startMinute ?? 0) ||
                  minutes != 0 ||
                  effects.isEmpty ||
                  choice.target.isNotEmpty &&
                      p.scene(choice.target)?.choices.contains(choice) !=
                          true)) {
            return null;
          }
          return () {
            choice
              ..rule = change
              ..quick = quick
              ..batch = batch
              ..command = command.trim()
              ..autoAt = scheduled ? at.integer : null;
          };
        }
        if (priority.integer == null ||
            message.trim().isEmpty ||
            minutes <= (p.startMinute ?? 0)) {
          return null;
        }
        final value = GameEvent(
          minutes,
          message.trim(),
          priority: priority.integer!,
          rule: GameRule(effects: effects),
        );
        return () {
          if (event == null) {
            p.events.add(value);
          } else {
            p.events[p.events.indexOf(event)] = value;
          }
        };
      },
    );
  }
}
