part of 'rp_workshop.dart';

extension _Simulator on _RpWorkshopState {
  Future<void> quickGuide() => showStudioDialog<void>(
    context: context,
    builder: (ctx) => StudioDialogFrame(
      title: l.rpwQuick,
      width: 550,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            for (final (i, t) in [
              l.rpwQuickIntro,
              l.rpwQuickChoices,
              l.rpwQuickRules,
              l.rpwQuickOff,
            ].indexed)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Text('0${i + 1}', style: UiText.mono(12, color: c.goldInk)),
                  Expanded(
                    child: Text(
                      t,
                      style: UiText.sans(13, color: c.ink, height: 1.6),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
  Future<void> simulate() async {
    final source = RpProject.decode(doc.encode());
    final start = opening;
    final overrides = {...trialState};
    final steps = <RpMap>[];
    final progress = <String>[];
    var enforce = false, strict = false, expanded = false, inherit = false;
    var target = source.openings.length > 1
        ? (start + 1) % source.openings.length
        : start;
    var surface = 'player';
    final choices = <String, String>{
      for (final (i, o) in source.openings.indexed)
        'opening:${o.id}':
            '${l.gwEntry} ${i + 1} · ${o.options['title'] ?? source.title}',
      for (final i in source.openings.asMap().keys)
        for (final g in ['awards', 'endings'])
          for (final e in rpRows(source.resolveOpening(i).rules[g]))
            '${g == 'awards' ? 'award' : 'ending'}:${e['id']}':
                '${g == 'awards' ? l.rpwCollections : l.rpwEnding} · ${e['name'] ?? e['id']}',
    };
    String describe(Iterable<String> keys) =>
        keys.map((k) => choices[k] ?? k).join('  ·  ');
    RpMap request() => {
      'opening': start,
      'state': overrides,
      'steps': steps,
      'progress': progress,
      'respectLocks': enforce,
      'strictFields': strict,
      'input': sampleAction,
    };
    final names = <String, String>{};
    String status(Object? value) => switch (value) {
      'completed' => l.toast_titleSuccess,
      'active' => l.ag_chatRunning,
      'abandoned' => l.rpwSimAbandon,
      'hidden' => l.mp_hide,
      'failed' => l.ag_stepFailed,
      _ => '—',
    };
    final simulator = widget.simulate!;
    String format(dynamic v) => v is String ? v : jsonEncode(v);
    String conditions(RpMap row) => [
      if (row['any'] == true) l.rpwAny,
      for (final t in rpRows(row['conditions']))
        '${t['pass'] == true ? '✓' : '×'} ${names[t['key']] ?? t['key']} (${format(t['actual'])}) ${t['op'] ?? '=='} ${format(t['value'])}',
    ].join('\n');
    await showStudioDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          RpMap result = {};
          String? error;
          try {
            result = simulator(source, request());
          } on Object catch (e) {
            error = e.toString();
          }
          final current = result['opening'] as int? ?? start;
          final model = source.resolveOpening(current);
          final actions = rpRows(model.rules['actions']);
          names
            ..clear()
            ..addAll({
              '@turn': l.rpwTurns,
              '@time': l.rpwTime,
              '@day': l.rpwSimDay,
              '@minutes': l.rpwSimElapsed,
              for (final s in rpRows(model.rules['states']))
                s['id'] as String: (s['name'] ?? s['id']) as String,
            });
          final views = {
            ...surfaces,
            for (final card in model.panels) 'panel/${card.id}': card.title,
          };
          if (!views.containsKey(surface)) surface = 'player';
          final values = rpMap(result['values']);
          Future<void> inspectMemory() async {
            final snapshot = simulator(source, {
              ...request(),
              'inspect': 'all',
            });
            final memory = rpMap(snapshot['memory']);
            final gm = rpMap(snapshot['gm']);
            final pages = {
              l.rpwFacts: memory['history'],
              l.rpwJournal: memory['journal'],
              l.rpwNpcMemory: memory['npc'],
              l.rpwNextContext: gm['payload'],
              'System': gm['system'],
            };
            String display(Object? data) {
              if (data is String) return data;
              if (data is Map) {
                return data.isEmpty
                    ? l.rpwNothing
                    : data.entries
                          .map((e) => '${e.key}\n${display(e.value)}')
                          .join('\n\n');
              }
              final rows = rpRows(data);
              if (rows.isEmpty) return l.rpwNothing;
              return rows.reversed
                  .map(
                    (e) => [
                      [
                        if (e['turn'] != null) '${l.rpwTurns} ${e['turn']}',
                        e['kind'],
                        e['id'],
                        if (e['past'] == true) l.rpwHistory,
                        if (e['recall'] != null)
                          switch (e['recall']) {
                            'clear' => l.rpwClearMemory,
                            'faint' => l.rpwFaintMemory,
                            _ => l.rpwForgotten,
                          },
                        ...rpStrings(e['who']),
                      ].whereType<String>().join(' · '),
                      e['text'],
                      e['feeling'],
                      if (rpStrings(e['tags']).isNotEmpty)
                        rpStrings(e['tags']).join(' · '),
                    ].whereType<String>().join('\n'),
                  )
                  .join('\n\n');
            }

            var page = pages.keys.first;
            await showStudioDialog<void>(
              context: ctx,
              builder: (ctx) => StatefulBuilder(
                builder: (ctx, set) => StudioDialogFrame(
                  title: l.rpwMemoryAudit,
                  width: 700,
                  body: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        select(
                          '',
                          {for (final k in pages.keys) k: k},
                          page,
                          (v) => set(() => page = v),
                        ),
                        SelectableText(
                          display(pages[page]),
                          style: UiText.sans(13, color: c.ink, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          final reports = rpRows(result['steps']);
          void add(RpMap step) {
            if (ctx.mounted) update(() => steps.add(step));
          }

          Future<void> edit(
            String caption,
            RpMap seed,
            String kind, [
            String? id,
          ]) async {
            final v = await ask(caption, [
              ('JSON', const JsonEncoder.withIndent('  ').convert(seed), 6),
            ], validate: (v) => literal(v.first) is RpMap ? null : 'JSON');
            if (v != null && ctx.mounted) {
              add({
                'kind': kind,
                if (id != null) 'id': id,
                if (kind == 'scene')
                  'patch': literal(v.first)
                else
                  'reply': literal(v.first),
              });
            }
          }

          Widget trace(RpMap r) {
            final accepted = r['accepted'] == true;
            final name =
                r['name'] ??
                r['item'] ??
                switch (r['kind']) {
                  'newGame' => l.rpwCycle,
                  'turn' => l.rpwSimTurn,
                  'scene' => l.rpwSimComponent,
                  _ => l.rpwAction,
                };
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  label(
                    "${l.rpwSimStep} ${r['step']}   ·   $name",
                    title: true,
                  ),
                  if (conditions(r).isNotEmpty) label(conditions(r)),
                  if (!accepted)
                    Text(
                      "${l.rpwSimRejected} · ${switch (r['reason']) {
                        'closed' => l.rpwEnding,
                        'unavailable' || 'condition' => l.rpwSimBlocked,
                        _ => r['reason'],
                      }}",
                      style: UiText.sans(12, color: c.error),
                    ),
                  if (r['ignoredMinutes'] == true) label(l.rpwSkipMinutes),
                  if (r['localFields'] != null)
                    label(
                      '${l.rpwSceneLocal} · ${rpStrings(r['localFields']).join(", ")}',
                    ),
                  if (r['recorded'] != null)
                    label(
                      '${l.rpwJournal} · ${rpStrings(r['recorded']).join(", ")}',
                    ),
                  if (r['inherited'] != null)
                    label(
                      '${l.rpwCarry} · ${rpStrings(r['inherited']).join(", ")}',
                    ),
                  if (r['pendingGM'] == true) label(l.rpwSimPending),
                  for (final v in rpRows(r['changes']))
                    label(
                      "${v['name']}   ${format(v['from'])} → ${format(v['to'])}",
                      title: true,
                    ),
                  if (r['minutes'] != 0)
                    label(
                      "${l.rpwTime}   +${r['minutes']} ${l.rpwMinutes}  ·  ${r['time']}",
                    ),
                  for (final e in rpRows(r['events']))
                    label(
                      "${l.rpwSimEvents} · ${e['name']}  ${e['prompt'] ?? ''}",
                    ),
                  for (final g in rpRows(r['goals']))
                    label(
                      "${l.rpwGoal} · ${g['name']}  ${status(g['status'])}",
                    ),
                  for (final a in rpStrings(r['awards']))
                    label('${l.rpwSimAward} · $a'),
                  for (final e in rpRows(r['endings'])) ...[
                    label(
                      "${l.rpwEnding} · ${e['name']}   ${e['reached'] == true
                          ? l.rpwSimReached
                          : e['eligible'] == true
                          ? l.rpwSimEligible
                          : l.rpwSimBlocked}",
                    ),
                    if (conditions(e).isNotEmpty) label(conditions(e)),
                  ],
                  if (r['ending'] != null)
                    label("${l.rpwSimReached} · ${r['ending']}", title: true)
                  else if (rpRows(r['endings']).isNotEmpty)
                    label(l.rpwSimNoEnd),
                ],
              ),
            );
          }

          return StudioDialogFrame(
            title: l.rpwSim,
            subtitle:
                source.openings[current].options['title'] as String? ??
                '${l.gwEntry} ${current + 1}',
            width: 656,
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  label(l.rpwSimHint),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      btn(
                        l.rpwProgressTest,
                        () => update(() => expanded = !expanded),
                        ghost: !expanded,
                        key: 'sim-options',
                      ),
                      btn(
                        l.rpwMemoryAudit,
                        error == null ? inspectMemory : null,
                        ghost: true,
                        key: 'sim-memory',
                      ),
                    ],
                  ),
                  if (expanded) ...[
                    toggle(
                      l.rpwRespectLocks,
                      enforce,
                      () => update(() => enforce = !enforce),
                    ),
                    toggle(
                      l.rpwStrictScene,
                      strict,
                      () => update(() => strict = !strict),
                    ),
                    label(l.rpwProgressHint, title: true),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final e in choices.entries)
                          btn(
                            e.value,
                            () => update(() {
                              if (!progress.remove(e.key)) progress.add(e.key);
                            }),
                            primary: progress.contains(e.key),
                            key: 'sim-earn-${e.key}',
                          ),
                      ],
                    ),
                    if (rpStrings(result['progress']).isNotEmpty)
                      label(describe(rpStrings(result['progress']))),
                    if (source.openings.length > 1) ...[
                      select(
                        l.rpwChoose,
                        {
                          for (final (i, o) in source.openings.indexed)
                            '$i':
                                o.options['title'] as String? ??
                                '${l.gwEntry} ${i + 1}',
                        },
                        '$target',
                        (v) => update(() => target = int.parse(v)),
                      ),
                      for (final a in rpRows(result['openings']).where(
                        (x) => x['opening'] == target && x['unlocked'] != true,
                      ))
                        label(
                          "${l.rpwLocked} · ${a['hint'] ?? ''} ${describe(rpStrings(a['missing']))} ${a['missingEndings'] == 0 ? '' : a['missingEndings']}",
                        ),
                    ],
                    if (source.rules['inherit'] == true)
                      toggle(
                        l.rpwSimInherit,
                        inherit,
                        () => update(() => inherit = !inherit),
                      ),
                    btn(
                      l.rpwCycle,
                      error == null
                          ? () => add({
                              'kind': 'newGame',
                              'opening': target,
                              'inherit': inherit,
                            })
                          : null,
                      key: 'sim-cycle',
                    ),
                  ],
                  if (rpMap(result['access'])['unlocked'] == false)
                    label(
                      "${l.rpwLocked} · ${describe(rpStrings(rpMap(result['access'])['missing']))}",
                    ),
                  if (error == null)
                    Row(
                      children: [
                        Expanded(
                          child: select(
                            '',
                            views,
                            surface,
                            (v) => update(() => surface = v),
                            key: 'sim-surface',
                          ),
                        ),
                        const SizedBox(width: 8),
                        btn(
                          l.rpwPreview,
                          () => actualPreview(
                            surface.startsWith('panel/')
                                ? surface.substring(6)
                                : null,
                            surface.startsWith('panel/') ? 'stage' : surface,
                            {...request(), 'current': current},
                          ),
                          key: 'sim-capture',
                          glyph: UiGlyphs.eye,
                        ),
                      ],
                    ),
                  if (error != null)
                    Text(error, style: UiText.sans(13, color: c.error)),
                  if (values.isNotEmpty)
                    Wrap(
                      spacing: 16,
                      runSpacing: 5,
                      children: [
                        for (final e in values.entries)
                          label(
                            "${names[e.key] ?? Uri.decodeComponent(e.key)}   ${format(e.value)}",
                            title: true,
                          ),
                      ],
                    ),
                  if (error == null)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final a in actions)
                          btn(
                            a['name'] as String,
                            () => add({'kind': 'action', 'id': a['id']}),
                            key: "sim-action-${a['id']}",
                          ),
                        for (final e in rpRows(model.rules['endings']))
                          btn(
                            '${l.rpwSimTryEnd} · ${e['name']}',
                            () => add({
                              'kind': 'turn',
                              'reply': {'ending': e['id']},
                            }),
                            key: 'sim-end-${e['id']}',
                            ghost: true,
                          ),
                        for (final t in model.deck.tabs)
                          for (final it in t.items)
                            btn(
                              '${l.rpwSimUse} · ${it.name}',
                              () => add({'kind': 'item', 'id': it.id}),
                              key: 'sim-item-${it.id}',
                            ),
                        btn(
                          l.rpwSimTurn,
                          () => add({'kind': 'turn'}),
                          key: 'sim-turn',
                        ),
                        for (final e in rpMap(result['scenes']).entries)
                          btn(
                            '${l.rpwSimComponent} · ${e.key}',
                            () => edit(
                              l.rpwSimComponent,
                              rpMap(e.value),
                              'scene',
                              e.key,
                            ),
                            ghost: true,
                          ),
                        btn(
                          l.rpwSimReply,
                          () => edit(l.rpwSimReply, {}, 'turn'),
                          ghost: true,
                        ),
                      ],
                    ),
                  if (reports.isNotEmpty)
                    for (final r in reports.reversed) trace(r),
                ],
              ),
            ),
            actions: [
              btn(
                l.rpwSimRemove,
                steps.isEmpty ? null : () => update(() => steps.removeLast()),
                key: 'sim-back',
              ),
              btn(
                l.rpwReset,
                steps.isEmpty ? null : () => update(steps.clear),
                key: 'sim-reset',
              ),
            ],
          );
        },
      ),
    );
  }
}
