part of 'rp_workshop.dart';

extension _RpRules on _RpWorkshopState {
  Map<String, String> get ruleSections => {
    'states': l.rpwState,
    'links': l.rpwBindings,
    'goals': l.rpwGoal,
    'endings': l.rpwEnding,
    'events': l.rpwEvent,
    'actions': l.rpwAction,
    'awards': l.rpwCollections,
    'effects': l.rpwEffect,
  };
  List<String> csv(String v) => v
      .split(RegExp('[,，]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  dynamic literal(String v) {
    try {
      return jsonDecode(v);
    } on FormatException {
      return v;
    }
  }

  dynamic typed(String t, String s) => switch (t) {
    'number' || 'item' => num.tryParse(s),
    'list' => s.startsWith('[') ? literal(s) : csv(s),
    'bool' => s == 'true' || s == '1',
    _ => s,
  };
  Widget advanced(String title, RpMap original, void Function(RpMap v) apply) =>
      btn(title, () async {
        final seen = doc.encode();
        final values = await ask(title, [
          ('JSON', const JsonEncoder.withIndent('  ').convert(original), 9),
        ], validate: (v) => literal(v.first) is RpMap ? null : 'JSON');
        if (values == null || !mounted || seen != doc.encode()) return;
        final saved = frame;
        try {
          final next = rpMap(literal(values.first));
          apply(next);
          for (final i in doc.openings.asMap().keys) {
            final view = doc.resolveOpening(i);
            RpRun.start(
              view.rules,
              view.panels,
              view.deck,
              initial: rpMap(view.openings[i].options['initial']),
            );
          }
          final checked = RpProject.decode(doc.encode());
          doc = RpProject.decode(saved.doc);
          change(() {
            doc = checked;
            epoch++;
          });
        } on Object catch (e) {
          refresh(() {
            doc = RpProject.decode(saved.doc);
            error = '$e';
          });
        }
      }, ghost: true);

  List<Widget> openingEditor() {
    final entry = doc.openings[opening], o = entry.options;
    final overrides = rpMap(o['overrides']);
    final differences =
        overrides.length +
        rpMap(o['initial']).length +
        rpMap(o['rules']).length;
    void write(String k, String s) {
      if (s.trim().isEmpty) {
        o.remove(k);
      } else {
        o[k] = s;
      }
    }

    return [
      section(l.rpwChoose, [
        select(
          '',
          {
            'default': l.common_default,
            'pick': l.rpwChoose,
            'random': l.rpwRandom,
          },
          doc.rules['startMode'] as String? ?? 'default',
          (v) => change(() => doc.rules['startMode'] = v),
          key: 'start-mode',
        ),
        field(
          'open-${entry.id}',
          l.rpOpeningName,
          o['title'] as String? ?? '',
          (v) => write('title', v),
          hint: '${l.gwEntry} ${opening + 1}',
        ),
        field(
          'desc-${entry.id}',
          l.gwShelfDescription,
          o['description'] as String? ?? '',
          (v) => write('description', v),
          height: 2,
        ),
        field(
          'tags-${entry.id}',
          l.stageRpKeys,
          o['tags'] as String? ?? '',
          (v) => write('tags', v),
        ),
        if (o['cover'] is String) previewImage(o['cover'] as String),
        btn(
          l.stageRpFile,
          () => run(() async {
            final v = await widget.pickImage(l.stageRpFile);
            if (v != null && mounted && doc.openings.contains(entry)) {
              change(() => o['cover'] = v);
            }
          }),
        ),
        if (o.containsKey('cover'))
          btn(l.rpwInherit, () => change(() => o.remove('cover')), ghost: true),
        btn(
          l.stageRpCopy,
          () => change(() {
            final copy = RpOpening.read(jsonDecode(jsonEncode(entry)) as RpMap);
            doc.openings.add(
              RpOpening(
                lines: [
                  for (final b in copy.lines)
                    RpBeat(text: b.text, cues: b.cues)..extra.addAll(b.extra),
                ],
              )..options.addAll(copy.options),
            );
            opening = doc.openings.length - 1;
            index = 0;
            actorId = null;
            epoch++;
          }),
          key: 'clone-opening',
        ),
      ]),
      section('${l.rpwOpening} · $differences', [
        select(
          l.rpBindTitle,
          {
            'fixed': l.rpwInherit,
            'name': l.rpwName,
            'free': l.rpwFree,
            'roles': l.rpwRoles,
          },
          o['identity'] as String? ?? 'fixed',
          (v) => change(() => o['identity'] = v),
        ),
        if (o['identity'] == 'roles') ...[
          for (final (i, role) in rpRows(o['roles']).indexed)
            Row(
              children: [
                Expanded(child: label(role['name'] as String)),
                icon(
                  UiGlyphs.trash,
                  l.common_delete,
                  () => change(
                    () => o['roles'] = rpRows(o['roles'])..removeAt(i),
                  ),
                ),
              ],
            ),
          btn(l.common_add, () async {
            final v = await ask(l.rpwRoles, [
              (l.rpStageLabel, '', 1),
              (l.gwShelfDescription, '', 3),
            ]);
            if (v != null && mounted) {
              change(
                () => o['roles'] = [
                  ...rpRows(o['roles']),
                  {'name': v.first, 'profile': v.last},
                ],
              );
            }
          }),
        ],
        field(
          'identity',
          l.rpBindTitle,
          overrides['player'] as String? ?? '',
          (v) {
            final next = rpMap(o['overrides']);
            if (v.isEmpty) {
              next.remove('player');
            } else {
              next['player'] = v;
            }
            o['overrides'] = next;
          },
          hint: l.rpwInherit,
          height: 2,
        ),
        for (final e in {
          'knowledge': l.rpwKnowledge,
          'world': l.stageRpWorld,
          'guidance': l.rpGuidance,
        }.entries)
          field(
            'open-${e.key}',
            e.value,
            o[e.key] as String? ?? '',
            (v) => write(e.key, v),
            height: 2,
          ),
        for (final state in rpRows(doc.rules['states']))
          btn(
            "${state['name']} · ${rpMap(o['initial'])[state['id']] ?? state['value']}",
            () async {
              final seen = doc.encode();
              final id = state['id'] as String;
              final cur = rpMap(o['initial'])[id] ?? state['value'];
              final kind = state['type'] as String;
              final v = await ask(
                l.rpwValue,
                [
                  (
                    state['name'] as String,
                    cur is List ? jsonEncode(cur) : '$cur',
                    1,
                  ),
                ],
                validate: (vs) => RpRun.valid(state, typed(kind, vs.first))
                    ? null
                    : l.rpwValue,
              );
              if (v != null && mounted && seen == doc.encode()) {
                change(
                  () => o['initial'] = {
                    ...rpMap(o['initial']),
                    id: typed(kind, v.first),
                  },
                );
              }
            },
            ghost: true,
          ),
        if (rpRows(doc.rules['endings']).isNotEmpty) ...[
          toggle(
            l.rpwEnding,
            o.containsKey('endings'),
            () => change(() {
              if (o.containsKey('endings')) {
                o.remove('endings');
              } else {
                o['endings'] = [
                  for (final e in rpRows(doc.rules['endings'])) e['id'],
                ];
              }
            }),
          ),
          if (o.containsKey('endings'))
            for (final e in rpRows(doc.rules['endings']))
              needToggle(
                o,
                e['id'] as String,
                e['name'] as String,
                list: 'endings',
              ),
        ],
        for (final key in {
          ...overrides.keys,
          ...rpMap(o['rules']).keys,
          ...rpMap(o['initial']).keys,
        })
          btn(
            '$key · ${l.rpwInherit}',
            () => change(() {
              for (final g in ['overrides', 'rules', 'initial']) {
                final m = rpMap(o[g]);
                m.remove(key);
                o[g] = m;
              }
              epoch++;
            }),
            ghost: true,
          ),
      ]),
      section(l.rpwUnlock, [
        for (final (i, other) in doc.openings.indexed)
          if (i != opening)
            needToggle(
              o,
              'opening:${other.id}',
              other.options['title'] as String? ?? '${l.gwEntry} ${i + 1}',
            ),
        for (final e in rpRows(doc.rules['endings']))
          needToggle(o, 'ending:${e['id']}', e['name'] as String),
        for (final e in rpRows(doc.rules['awards']))
          needToggle(o, 'award:${e['id']}', e['name'] as String),
        toggle(
          l.rpwAny,
          o['any'] == true,
          () => change(() => o['any'] = o['any'] != true),
        ),
        field(
          'unlock-count',
          l.rpwCount,
          '${o['count'] ?? 0}',
          (v) => o['count'] = (int.tryParse(v) ?? 0).clamp(0, 10000),
        ),
        select(
          l.rpwLocked,
          {
            'show': l.rpwPublic,
            'hint': l.rpwHint,
            'question': '？',
            'hidden': l.rpwInvisible,
          },
          o['locked'] as String? ?? 'question',
          (v) => change(() => o['locked'] = v),
        ),
        if (o['locked'] == 'hint')
          field(
            'unlock-hint',
            l.rpwHint,
            o['hint'] as String? ?? '',
            (v) => write('hint', v),
          ),
        toggle(
          l.rpwCarry,
          doc.rules['inherit'] == true,
          () =>
              change(() => doc.rules['inherit'] = doc.rules['inherit'] != true),
        ),
        if (doc.rules['inherit'] == true)
          for (final d in rpRows(doc.rules['states']))
            needToggle(
              o,
              d['id'] as String,
              d['name'] as String,
              list: 'carry',
            ),
        advanced(
          l.rpwDetails,
          o,
          (v) => o
            ..clear()
            ..addAll(v),
        ),
      ]),
    ];
  }

  Widget needToggle(
    RpMap o,
    String key,
    String name, {
    String list = 'requires',
  }) {
    final keys = rpStrings(o[list]);
    return toggle(
      name,
      keys.contains(key),
      () => change(() {
        if (!keys.remove(key)) keys.add(key);
        o[list] = keys;
      }),
    );
  }

  List<Widget> ruleEditor() {
    final r = doc.rules;
    final rows = rpRows(r[ruleSection]);
    return [
      btn(l.rpwQuick, quickGuide, ghost: true, key: 'quick-start'),
      const SizedBox(height: 8),
      select(
        l.rpwPerformance,
        {
          'subtle': l.rpwSubtle,
          'natural': l.rpwNatural,
          'rich': l.rpwRich,
          'dramatic': l.rpwDramatic,
        },
        r['direction'] as String? ?? 'natural',
        (v) => change(() => r['direction'] = v),
      ),
      const SizedBox(height: 12),
      select(
        l.rpwTime,
        {
          'off': l.qualityTags_none,
          'gm': 'GM',
          'action': l.rpwAction,
          'turn': l.rpwTurns,
          'schedule': l.rpwSchedule,
          'real': l.rpwReal,
        },
        r['clock'] as String? ?? 'off',
        (v) => change(() => r['clock'] = v),
      ),
      if (r['clock'] != null && r['clock'] != 'off') ...[
        field(
          'start',
          l.rpwMinutes,
          '${r['start'] ?? 0}',
          (v) => r['start'] = (int.tryParse(v) ?? 0).clamp(0, 525600),
        ),
        if (['turn', 'schedule'].contains(r['clock']))
          field(
            'step',
            l.rpwTurns,
            '${r['step'] ?? 1}',
            (v) => r['step'] = (int.tryParse(v) ?? 1).clamp(1, 1440),
          ),
      ],
      const SizedBox(height: 12),
      toggle(
        l.rpwCustom,
        r['allowNewEnding'] == true,
        () => change(() => r['allowNewEnding'] = r['allowNewEnding'] != true),
      ),
      Divider(color: c.line, height: 28),
      select(
        '',
        ruleSections,
        ruleSection,
        (v) => refresh(() => ruleSection = v),
        key: 'rule-section',
      ),
      const SizedBox(height: 12),
      if (ruleSection == 'links')
        ...bindings()
      else ...[
        for (final (i, d) in rows.indexed)
          Row(
            children: [
              Expanded(
                child: btn(
                  '${d['name'] ?? d['id']}',
                  () => editRule(ruleSection, i),
                  ghost: true,
                  glyph: UiGlyphs.pencil,
                ),
              ),
              icon(UiGlyphs.trash, l.common_delete, () async {
                final seen = doc.encode(), section = ruleSection;
                if (!await confirm(l.stageRpDelete) ||
                    !mounted ||
                    doc.encode() != seen) {
                  return;
                }
                change(() => r[section] = rows..removeAt(i));
              }),
            ],
          ),
        btn(
          l.common_add,
          () => editRule(ruleSection, null),
          key: 'rule-add',
          glyph: UiGlyphs.plus,
        ),
      ],
      const SizedBox(height: 12),
      advanced(
        l.rpwDetails,
        r,
        (v) => r
          ..clear()
          ..addAll(v),
      ),
    ];
  }

  List<Widget> bindings() {
    final r = doc.rules;
    final states = rpRows(r['states']);
    final links = rpMap(r['links']);
    final sources = {
      for (final c in doc.panels)
        for (final k in c.editableRpFields) rpCell(c.id, k): '${c.title} · $k',
      for (final t in doc.deck.tabs)
        for (final a in t.items) 'deck/${a.id}': a.name,
    };
    return [
      for (final e in sources.entries) ...[
        select(
          e.value,
          {
            '': l.common_default,
            for (final state in states)
              if (state['private'] != true &&
                  (!e.key.startsWith('deck/') || state['type'] == 'item'))
                state['id'] as String: state['name'] as String,
            for (final ref in sources.entries)
              if (ref.key != e.key &&
                  !links.containsKey(ref.key) &&
                  (!e.key.startsWith('deck/') || ref.key.startsWith('deck/')))
                ref.key: ref.value,
          },
          links[e.key] as String? ?? '',
          (id) => change(() {
            if (id.isEmpty) {
              links.remove(e.key);
            } else {
              links[e.key] = id;
            }
            r['links'] = links;
          }),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  Future<void> editRule(String group, int? at) async {
    final seen = doc.encode();
    final rows = rpRows(doc.rules[group]);
    final draft = at == null
        ? <String, dynamic>{'id': rpId()}
        : rpMap(rows[at]);
    final states = rpRows(doc.rules['states']);
    final when = rpRows(draft['when']);
    if (draft['type'] == 'enum') {
      draft['choices'] = rpStrings(draft['options']).join(', ');
    }
    final effect = rpMap(draft['add']);
    final isState = group == 'states';
    final local = group == 'events' || group == 'actions';
    final types = {
      'number': l.rpwNumber,
      'bool': l.rpwBool,
      'text': l.rpwText,
      'enum': l.rpwEnum,
      'list': l.rpwList,
      'item': l.rpwItem,
    };
    if (group == 'endings' && draft['lines'] != null) {
      draft['scriptText'] = rpRows(
        draft['lines'],
      ).map((v) => v['text']).join('\n');
    }
    String type = draft['type'] as String? ?? 'number';
    String value = draft['value'] is List
        ? rpStrings(draft['value']).join(', ')
        : '${draft['value'] ?? 0}';
    String deltaKey = effect.keys.firstOrNull ?? '',
        delta = '${effect.values.firstOrNull ?? 1}';
    final keys = {
      '': l.qualityTags_none,
      for (final d in states) d['id'] as String: d['name'] as String,
    };
    String? issue;
    final accepted = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget text(String name, String title, {int lines = 1}) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              label(title),
              _EditorText(
                key: ValueKey('field-$name'),
                id: name,
                value: '${draft[name] ?? ''}',
                lines: lines,
                change: (v) => draft[name] = v,
              ),
            ],
          );
          Widget choice(
            String title,
            String name,
            Map<String, String> values,
          ) => select(
            title,
            values,
            draft[name] as String? ?? values.keys.first,
            (v) => update(() => draft[name] = v),
          );
          Widget check(String k, String title) => toggle(
            title,
            draft[k] == true,
            () => update(() => draft[k] = draft[k] != true),
          );
          return StudioDialogFrame(
            title: ruleSections[group]!,
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  text('name', l.rpStageLabel),
                  if (isState) ...[
                    select(
                      l.rpwType,
                      types,
                      type,
                      (v) => update(() {
                        type = v;
                        value = v == 'bool'
                            ? 'false'
                            : v == 'item' || v == 'number'
                            ? '0'
                            : '';
                      }),
                    ),
                    if (type == 'bool')
                      toggle(
                        l.rpwValue,
                        value == 'true',
                        () => update(
                          () => value = value == 'true' ? 'false' : 'true',
                        ),
                      )
                    else ...[
                      label(l.rpwValue),
                      _EditorText(
                        key: ValueKey('value-$type'),
                        id: 'value',
                        value: value,
                        lines: 1,
                        change: (v) => value = v,
                      ),
                      if (type == 'enum') text('choices', l.rpwOptions),
                      if (type == 'number' || type == 'item')
                        Row(
                          children: [
                            Expanded(child: text('min', l.rpwMin)),
                            const SizedBox(width: 8),
                            Expanded(child: text('max', l.rpwMax)),
                          ],
                        ),
                    ],
                    choice(l.rpwOwner, 'owner', {
                      'gm': 'GM',
                      'component': l.rpwComp,
                      'both': l.rpwBoth,
                    }),
                    check('private', l.rpwPrivate),
                  ] else ...[
                    if (group == 'effects')
                      choice(l.rpwEffect, 'atmosphere', {
                        for (final f in TextStageBgFx.values)
                          f.wireName: f.wireName,
                      }),
                    if (group == 'awards' || group == 'endings') ...[
                      choice(l.rpwLocked, 'locked', {
                        'question': '？',
                        'hidden': l.rpwInvisible,
                        'hint': l.rpwHint,
                        'show': l.rpwPublic,
                      }),
                      if (draft['locked'] == 'hint') text('hint', l.rpwHint),
                    ],
                    if (group == 'awards') ...[
                      choice(l.rpwType, 'kind', {
                        'achievement': l.rpwAchievement,
                        'art': l.rpwGallery,
                        'person': l.rpwCodex,
                        'scene': l.rpwPlayback,
                        'music': l.rpwMusic,
                        'secret': l.rpwSecret,
                        'item': l.rpwItem,
                        'title': l.rpwBadge,
                      }),
                      if (draft['kind'] == 'person')
                        choice(l.stageRpCast, 'person', {
                          '': l.qualityTags_none,
                          for (final actor in doc.actors) actor.id: actor.name,
                        }),
                      if (draft['kind'] == 'scene')
                        choice(l.rpwOpening, 'scene', {
                          '': l.qualityTags_none,
                          for (final (i, o) in doc.openings.indexed)
                            o.id:
                                o.options['title'] as String? ??
                                '${l.gwEntry} ${i + 1}',
                        }),
                      if (draft['kind'] == 'music')
                        choice(l.rpwMusic, 'track', {
                          '': l.qualityTags_none,
                          for (final track in doc.audio)
                            track.customRef: track.name,
                        }),

                      text('description', l.gwShelfDescription, lines: 2),
                      btn(l.gwArtCover, () async {
                        final cover = await widget.pickImage(l.gwArtCover);
                        if (cover != null && ctx.mounted) {
                          update(() => draft['cover'] = cover);
                        }
                      }),
                      if (draft['cover'] is String)
                        previewImage(draft['cover'] as String),
                    ],
                    if (group == 'goals')
                      choice(l.rpwGoal, 'visibility', {
                        'public': l.rpwPublic,
                        'discover': l.rpwDiscover,
                        'private': l.rpwPrivate,
                      }),
                    if (group == 'endings') ...[
                      text('guidance', l.rpwChapterNote, lines: 3),
                      text('scriptText', l.rpwEndingScene, lines: 4),
                      check('scriptOnly', l.rpwEndingMode),
                      btn(l.gwArtCover, () async {
                        final v = await widget.pickImage(l.gwArtCover);
                        if (v != null && ctx.mounted) {
                          update(() => draft['cover'] = v);
                        }
                      }),
                      if (draft['cover'] is String)
                        previewImage(draft['cover'] as String),
                      choice(l.rpwAfter, 'after', {
                        'end': l.rpwEnding,
                        'epilogue': l.rpwAfter,
                        'free': l.rpwContinue,
                        'chapter': l.rpwChapter,
                      }),
                      if (draft['after'] == 'chapter')
                        text('chapter', l.rpwChapter, lines: 2),
                      check('forced', l.rpwCriteria),
                    ],
                    if (local) ...[
                      text('prompt', l.rpGuidance, lines: 2),
                      if (group == 'events') ...[
                        text('at', '${l.rpwTime} · ${l.rpwMinutes}'),
                        text('delay', l.rpwOffset),
                        text('cooldown', l.rpwCooldown),
                        check('daily', l.rpwDaily),
                        toggle(
                          l.rpwOneTime,
                          draft['repeat'] != true,
                          () => update(
                            () => draft['repeat'] = draft['repeat'] != true,
                          ),
                        ),
                      ] else ...[
                        text('minutes', l.rpwMinutes),
                        text('hint', l.rpwHint),
                        check('narrate', l.rpwNarrate),
                        check('hotspot', l.rpwHotspot),
                        if (draft['hotspot'] == true)
                          Row(
                            children: [
                              Expanded(child: text('x', 'X %')),
                              const SizedBox(width: 8),
                              Expanded(child: text('y', 'Y %')),
                            ],
                          ),
                        choice(l.stageRpAction, 'item', {
                          '': l.qualityTags_none,
                          for (final tab in doc.deck.tabs)
                            for (final i in tab.items) i.id: i.name,
                        }),
                      ],
                      select(
                        l.rpwState,
                        {
                          '': l.qualityTags_none,
                          for (final d in states)
                            if (['number', 'item'].contains(d['type']))
                              d['id'] as String: d['name'] as String,
                        },
                        deltaKey,
                        (v) => update(() => deltaKey = v),
                      ),
                      if (deltaKey.isNotEmpty)
                        _EditorText(
                          id: 'delta',
                          value: delta,
                          lines: 1,
                          change: (v) => delta = v,
                          hint: '±1',
                        ),
                    ],
                    label(l.rpwConditionsHelp),
                    for (final (i, cond) in when.indexed)
                      Column(
                        key: ObjectKey(cond),
                        spacing: 6,
                        children: [
                          select(
                            '',
                            {
                              ...keys,
                              '@minutes': l.rpwTime,
                              '@turn': l.rpwTurns,
                            },
                            cond['key'] as String? ?? '',
                            (v) => update(() => cond['key'] = v),
                          ),
                          Row(
                            children: [
                              SizedBox(
                                width: 88,
                                child: select(
                                  '',
                                  {
                                    for (final op in [
                                      '==',
                                      '!=',
                                      '>',
                                      '>=',
                                      '<',
                                      '<=',
                                    ])
                                      op: op,
                                  },
                                  cond['op'] as String? ?? '==',
                                  (v) => update(() => cond['op'] = v),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _EditorText(
                                  id: 'test$i',
                                  value: '${cond['value'] ?? ''}',
                                  lines: 1,
                                  change: (v) => cond['value'] = literal(v),
                                ),
                              ),
                              icon(
                                UiGlyphs.trash,
                                l.common_delete,
                                () => update(() => when.removeAt(i)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    btn(
                      l.rpwConditions,
                      () => update(
                        () =>
                            when.add({'key': '@turn', 'op': '>=', 'value': 1}),
                      ),
                      glyph: UiGlyphs.plus,
                    ),
                  ],
                  if (issue != null)
                    Text(issue!, style: UiText.sans(12, color: c.error)),
                ],
              ),
            ),
            actions: [
              btn(l.common_cancel, () => Navigator.pop(ctx)),
              btn(
                l.common_save,
                () {
                  if ((draft['name'] as String? ?? '').trim().isEmpty) {
                    update(() => issue = l.rpStageLabel);
                    return;
                  }
                  if (isState) {
                    draft['type'] = type;
                    draft['value'] = typed(type, value);
                    draft['owner'] ??= 'gm';
                    if (type == 'enum') {
                      draft['options'] = csv(
                        draft.remove('choices') as String? ??
                            rpStrings(draft['options']).join(','),
                      );
                    }
                    for (final k in ['min', 'max']) {
                      if ('${draft[k] ?? ''}'.isEmpty) {
                        draft.remove(k);
                      } else {
                        draft[k] = num.tryParse('${draft[k]}');
                      }
                    }
                    if (!RpRun.valid(draft, draft['value'])) {
                      update(() => issue = l.rpwValue);
                      return;
                    }
                  } else {
                    if (when.any((c) => c['key'] == '')) {
                      update(() => issue = l.rpwConditions);
                      return;
                    }
                    draft['when'] = when;
                    if (group == 'awards') draft['kind'] ??= 'achievement';
                    if (group == 'effects') draft['atmosphere'] ??= 'none';
                    if (group == 'endings') {
                      final body = draft.remove('scriptText') as String? ?? '';
                      final previous = rpRows(draft['lines']);
                      if (body != previous.map((e) => e['text']).join('\n')) {
                        draft['lines'] = [
                          for (final (i, t) in body.split('\n').indexed)
                            if (t.isNotEmpty)
                              {
                                if (i < previous.length) ...previous[i],
                                'text': t,
                              },
                        ];
                      }
                      if (draft['forced'] == true && when.isEmpty) {
                        update(() => issue = l.rpwConditions);
                        return;
                      }
                    }
                    if (group == 'goals') draft['visibility'] ??= 'public';
                    if (local) {
                      for (final k in [
                        'at',
                        'minutes',
                        'delay',
                        'cooldown',
                        'x',
                        'y',
                      ]) {
                        if (!draft.containsKey(k)) continue;
                        final n = int.tryParse('${draft[k]}');
                        if (n == null ||
                            n < 0 ||
                            n > (['x', 'y'].contains(k) ? 100 : 525600)) {
                          update(() => issue = l.rpwNumber);
                          return;
                        }
                        draft[k] = n;
                      }
                      if (effect.isNotEmpty) effect.remove(effect.keys.first);
                      if (deltaKey.isNotEmpty) {
                        final amount = num.tryParse(delta);
                        if (amount == null || !amount.isFinite) {
                          update(() => issue = l.rpwNumber);
                          return;
                        }
                        effect[deltaKey] = amount;
                      }
                      draft['add'] = effect;
                    }
                  }
                  try {
                    final snapshot = doc.fields;
                    final r = rpMap(snapshot['rules']);
                    final validationRows = [...rows];
                    if (at == null) {
                      validationRows.add(draft);
                    } else {
                      validationRows[at] = draft;
                    }
                    snapshot['rules'] = {...r, group: validationRows};
                    RpProject.decode(jsonEncode(snapshot));
                  } on Object catch (e) {
                    update(() => issue = e.toString());
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                primary: true,
                key: 'rule-save',
              ),
            ],
          );
        },
      ),
    );
    if (accepted != true || !mounted) return;
    if (seen != doc.encode()) {
      refresh(() => error = l.stageRpConflict);
      return;
    }
    if (at == null) {
      rows.add(draft);
    } else {
      rows[at] = draft;
    }
    change(() => doc.rules[group] = rows);
  }

  Map<String, String> get surfaces => {
    'stage': l.rpwStage,
    'player': l.rpwPlayerScreen,
    'openings': l.rpwChoose,
    'deck': l.stageRpDeck,
    'goals': l.rpwGoal,
    'ending': l.rpwEnding,
    'collection': l.rpwCollections,
  };
  Future<void> actualPreview([
    String? cardId,
    String surface = 'stage',
    RpMap? simulation,
  ]) async {
    final interactive =
        cardId != null &&
        doc
            .resolveOpening(simulation?['current'] as int? ?? opening)
            .panels
            .any((p) => p.id == cardId && p.isScene);

    final snapshot = doc.encode();
    final base = cardId == null ? '1024' : '420';
    final values = await ask(
      l.rpwPreview,
      [
        ('px', base, 1),
        if (interactive) ...[(l.rpwTestStep, '', 1), (l.rpwValue, '', 1)],
      ],
      validate: (v) => int.tryParse(v.first) == null ? 'px' : null,
      submit: !interactive ? l.rpwPreview : l.rpwSimPhase,
    );
    if (values == null || !mounted || doc.encode() != snapshot) return;
    Future<void> capture() async {
      final result = await widget.testRender(doc, {
        'width': int.parse(values.first).clamp(320, 1920),
        'height': cardId == null ? 640 : 320,
        'opening': opening,
        if (surface == 'stage' && cardId == null && simulation == null)
          'beat': index,
        'surface': surface,
        'state': {...trialState},
        if (simulation != null) ...{
          'simulate': simulation['steps'],
          'progress': simulation['progress'],
          'strictFields': simulation['strictFields'],
          'respectLocks': simulation['respectLocks'],
        },
        if (cardId != null) ...{
          'panel': cardId,
          if (interactive)
            'steps': [
              if (values[1].isNotEmpty)
                for (final phase in ['paused', 'generating', 'ready'])
                  {
                    'phase': phase,
                    'selector': values[1],
                    if (values.last.isNotEmpty) 'value': values.last,
                  },
            ],
        },
      });
      if (!mounted || doc.encode() != snapshot) return;
      final png = result.remove('png');
      final Uint8List? image = png is String ? base64Decode(png) : null;
      await showStudioDialog<void>(
        context: context,
        builder: (ctx) => StudioDialogFrame(
          title: cardId == null ? surfaces[surface]! : l.rpwPreviewTest,
          width: 880,
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (image != null) Image.memory(image, fit: BoxFit.contain),
                if (interactive) ...[
                  label(
                    rpRows(result['diagnostics']).isEmpty
                        ? l.rpwSimReady
                        : l.rpwSimIssue,
                    title: true,
                  ),
                  for (final finding in rpRows(result['diagnostics']))
                    label(
                      '${finding['kind']} · ${finding['detail'] ?? finding['selector'] ?? ''}',
                    ),
                  label(l.rpwSimTrace, title: true),
                ],
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(result),
                  style: UiText.mono(11, color: c.muted),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (simulation == null) {
      await run(capture);
    } else {
      try {
        await capture();
      } on Object catch (e) {
        if (mounted) showStudioNotice(context, e.toString());
      }
    }
  }

  List<Widget> inspection() {
    final pre = widget.preview(
      doc,
      opening,
      sampleAction,
      trialState,
      previewRole,
    );
    return [
      select(
        '',
        {
          'gm': 'GM',
          'player': l.rpwPlayer,
          for (final a in doc.actors) a.id: '${l.rpwNpc} · ${a.name}',
        },
        previewRole,
        (v) => refresh(() => previewRole = v),
      ),
      const SizedBox(height: 8),
      label(l.rpwNoPreview),
      const SizedBox(height: 8),
      if (widget.simulate != null)
        btn(l.rpwSim, () => run(simulate), primary: true, key: 'simulate'),
      const SizedBox(height: 8),
      btn(l.rpwQuick, quickGuide, ghost: true, key: 'quick-start'),
      const SizedBox(height: 8),
      btn(l.rpwStage, actualPreview, glyph: UiGlyphs.eye, key: 'snapshot'),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final view in surfaces.entries.skip(1))
            btn(
              view.value,
              () => actualPreview(null, view.key),
              ghost: true,
              key: 'capture-${view.key}',
            ),
        ],
      ),
      for (final card in doc.resolveOpening(opening).panels)
        btn(
          '${l.rpwPreviewTest} · ${card.title}',
          () => actualPreview(card.id),
          ghost: true,
        ),
      const SizedBox(height: 8),
      _EditorText(
        id: 'test-turn',
        value: sampleAction,
        lines: 2,
        hint: l.rpwInput,
        change: (v) => refresh(() => sampleAction = v),
      ),
      const SizedBox(height: 8),
      for (final d in rpRows(doc.rules['states']))
        btn('${d['name']} · ${trialState[d['id']] ?? d['value']}', () async {
          final v = await ask(l.rpwScenario, [
            (d['name'] as String, '${trialState[d['id']] ?? d['value']}', 1),
          ]);
          if (v != null && mounted) {
            refresh(
              () => trialState[d['id'] as String] = typed(
                d['type'] as String,
                v.first,
              ),
            );
          }
        }, ghost: true),
      btn(l.rpwScenario, () async {
        final v = await ask(l.rpwScenario, [(l.rpStageLabel, '', 1)]);
        if (v != null && mounted) {
          change(
            () => doc.scenarios[v.first] = {
              'input': sampleAction,
              'state': trialState,
              'opening': doc.openings[opening].id,
            },
          );
        }
      }, glyph: UiGlyphs.plus),
      for (final e in doc.scenarios.entries)
        btn(e.key, () {
          final d = rpMap(e.value);
          final i = doc.openings.indexWhere((v) => v.id == d['opening']);
          refresh(() {
            sampleAction = d['input'] as String? ?? '';
            trialState = rpMap(d['state']);
            if (i >= 0) {
              opening = i;
              index = 0;
            }
          });
        }),
      const SizedBox(height: 8),
      btn(
        l.rpwReset,
        () => refresh(() {
          sampleAction = '';
          trialState = {};
        }),
        ghost: true,
      ),
      const SizedBox(height: 12),
      if (pre[l.rpwInspect]?.isEmpty == true) label(l.rpwCheck),
      for (final e in pre.entries)
        if (e.value.trim().isNotEmpty)
          section(e.key, [
            SelectableText(e.value, style: UiText.sans(12, color: c.muted)),
          ]),
    ];
  }
}
