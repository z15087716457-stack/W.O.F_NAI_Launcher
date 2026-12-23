part of 'rp_workshop.dart';

extension _RpDirection on _RpWorkshopState {
  void cue(String k, String v) => change(() => line[k] = v);

  Future<bool> confirm(String message) => confirmStudioAction(
    context,
    title: message,
    message: doc.title,
    confirmLabel: l.refs_remove,
    glyph: UiGlyphs.trash,
  );

  void assign(String id) {
    change(() {
      line.cues.removeWhere((k, v) => RpProject.actorKeys.contains(k));
      line['actor'] = id;
      actorId = id;
    });
  }

  void addLine() => change(() {
    lines.insert(++index, RpBeat());
    page = _Page.lines;
    tools = true;
  });

  Widget option(String title, String key, Map<String, String> values) =>
      select(title, values, line[key], (v) => cue(key, v), key: key);
  Widget range(String name, String key, double start, double min, double max) {
    final value = (double.tryParse(line[key]) ?? start).clamp(min, max);
    return Row(
      children: [
        label(name),
        const SizedBox(width: 12),
        Expanded(
          child: UiSlider(
            value: (value - min) / (max - min),
            activeColor: c.goldInk,
            onChanged: (n) => change(
              () => line[key] = (min + n * (max - min)).toStringAsFixed(2),
              group: '${line.id}$key',
            ),
          ),
        ),
        Text(
          '${(value * 100).round()}%',
          style: UiText.mono(11, color: c.muted),
        ),
      ],
    );
  }

  List<Widget> info() => [
    btn(l.rpwQuick, quickGuide, ghost: true, key: "quick-start"),
    const SizedBox(height: 10),
    field('title', l.gwTitle, doc.title, (v) => doc.title = v),
    const SizedBox(height: 16),
    section(l.gwArtCover, [
      if (doc.cover.isNotEmpty)
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image(
            image: widget.image(doc.cover),
            height: 135,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => label(l.stageRpMissing),
          ),
        ),
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: btn(
              l.rpStageImportImage,
              () => pick(l.gwArtCover, (file) => doc.cover = file),
              glyph: UiGlyphs.image,
            ),
          ),
          if (doc.cover.isNotEmpty)
            icon(
              UiGlyphs.trash,
              l.refs_remove,
              () => change(() => doc.cover = ''),
            ),
        ],
      ),
      field(
        'description',
        l.gwShelfDescription,
        doc.description,
        (v) => doc.description = v,
        height: 3,
      ),
      field(
        'notes',
        l.stageRpNotes,
        doc.notes,
        (v) => doc.notes = v,
        height: 3,
      ),
    ]),
    if (widget.templates.isNotEmpty)
      UiAnchoredMenu(
        items: [
          for (final s in widget.templates)
            UiMenuItem(
              label: s.title,
              onTap: () => run(() async {
                if (dirty && !flush()) return;
                final template = await widget.fromTemplate(s);
                if (!mounted) return;
                selectDoc((project: template, revision: 0));
                dirty = true;
                flush();
              }),
            ),
        ],
        trigger: (open) => btn(l.stageRpSource, open, glyph: UiGlyphs.copy),
      ),
    const SizedBox(height: 12),
    btn(
      l.stageRpLegacy,
      () => leave(widget.legacy),
      glyph: UiGlyphs.folder,
      ghost: true,
    ),
  ];

  List<Widget> direction() {
    final actor = doc.actors.where((v) => v.id == line['actor']).firstOrNull;
    final previous = doc
        .visual(doc.script(opening: opening, through: index - 1))
        .placements
        .where((p) => p.entityId == actor?.id)
        .firstOrNull;
    final inherited = previous == null
        ? <String, String>{}
        : {
            'slot': previous.slot.name,
            'expr': previous.exprId,
            'pose': previous.poseId,
            'style': previous.style.name,
            'kine': previous.kine.wireName,
            'scale': previous.scale.toString(),
            'flip': previous.flip.toString(),
          };
    return [
      section(l.rpGreeting, [
        Row(
          spacing: 5,
          children: [
            Expanded(
              child: select(
                '',
                {
                  for (final (i, o) in doc.openings.indexed)
                    '$i':
                        "${o.options['title'] ?? '${l.gwEntry} ${i + 1}'}${i == doc.defaultOpening ? '  ·  ${l.common_default}' : ''}",
                },
                '$opening',
                (v) {
                  halt();
                  refresh(() {
                    opening = int.parse(v);
                    index = 0;
                  });
                },
                key: 'openings',
              ),
            ),
            icon(
              UiGlyphs.plus,
              l.rpNewOpening,
              () => change(() {
                doc.openings.add(RpOpening());
                opening = doc.openings.length - 1;
                index = 0;
              }),
              key: 'new-opening',
            ),
            if (doc.openings.length > 1)
              icon(UiGlyphs.trash, l.common_delete, () async {
                if (!await confirm(l.stageRpDelete) || !mounted) return;
                change(() {
                  doc.openings.removeAt(opening);
                  if (doc.defaultOpening == opening) {
                    doc.defaultOpening = 0;
                  } else if (doc.defaultOpening > opening) {
                    doc.defaultOpening--;
                  }
                  opening = doc.defaultOpening;
                  index = 0;
                });
              }),
          ],
        ),
        btn(
          l.rpwOpening,
          () => showPage(_Page.opening),
          key: 'opening-settings',
          ghost: true,
          glyph: UiGlyphs.pencil,
        ),
        if (doc.defaultOpening != opening)
          btn(
            l.stageRpDefault,
            () => change(() => doc.defaultOpening = opening),
          ),
        Row(
          children: [
            Expanded(
              child: label('${l.stageRpLine}  ${index + 1} / ${lines.length}'),
            ),
            icon(
              UiGlyphs.arrowUp,
              l.layer_moveUp,
              index > 0 ? () => moveLine(-1) : null,
              key: 'move-up',
            ),
            icon(
              UiGlyphs.arrowDown,
              l.layer_moveDown,
              index + 1 < lines.length ? () => moveLine(1) : null,
              key: 'move-down',
            ),
            icon(
              UiGlyphs.trash,
              l.common_delete,
              lines.length <= 1
                  ? null
                  : () async {
                      if (!await confirm(l.stageRpRemove) || !mounted) return;
                      change(() {
                        lines.removeAt(index);
                        index = math.min(lines.length - 1, index);
                      });
                    },
              key: 'delete-line',
            ),
          ],
        ),
        field(
          'line-${line.id}',
          '',
          line.text,
          (v) => line.text = v,
          height: 3,
          hint: l.stageRpStart,
        ),
        if (index == lines.length - 1)
          field(
            'stageChoices-${doc.openings[opening].id}',
            l.stageReadOpening,
            doc.openings[opening].options['stageChoices'] as String? ?? '',
            (v) => doc.openings[opening].options['stageChoices'] = v,
            height: 2,
          ),
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: btn(
                l.stageRpAdd,
                addLine,
                key: 'add-line',
                glyph: UiGlyphs.plus,
              ),
            ),
            Expanded(
              child: btn(
                l.stageRpReplay,
                () => replay(index),
                key: 'replay',
                glyph: UiGlyphs.play,
              ),
            ),
          ],
        ),
      ]),
      section(l.rpStageTarget, [
        select(
          '',
          {'': l.stageRpNarrator, for (final a in doc.actors) a.id: a.name},
          line['actor'],
          assign,
          key: 'actor',
        ),
        if (actor == null)
          btn(
            l.stageRpCast,
            () => showPage(_Page.cast),
            glyph: UiGlyphs.userPlus,
            ghost: true,
          ),
        if (actor != null && actor.hasAnyAssets) ...[
          if (actor.variants.isNotEmpty)
            option(l.roleFace, 'expr', {
              '': l.stageRpStay,
              for (final v in actor.variants) v.id: v.displayLabel,
            }),
          if (actor.poses.isNotEmpty)
            option(l.stageRpMove, 'pose', {
              '': l.stageRpStay,
              for (final v in actor.poses) v.id: v.displayLabel,
            }),
          option(l.stageRpSet, 'slot', {
            '': l.stageRpStay,
            'lt': l.roleAnchorLT,
            'lm': l.roleAnchorLM,
            'lb': l.roleAnchorLB,
            'center': l.roleAnchorMid,
            'rt': l.roleAnchorRT,
            'rm': l.roleAnchorRM,
            'rb': l.roleAnchorRB,
          }),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: option(l.rpStageLook, 'style', {
                  '': l.stageRpStay,
                  'none': l.rpStyleNatural,
                  'silhouette': l.rpStyleSilhouette,
                  'comms': l.rpStyleComms,
                  'glitch': l.rpStyleGlitch,
                  'memory': l.rpStyleMemory,
                  'backlight': l.rpStyleLight,
                }),
              ),
              Expanded(
                child: option(l.rpStageEffect, 'fx', {
                  '': l.qualityTags_none,
                  'recoil': l.rpFxRecoil,
                  'nod': l.rpFxNod,
                  'tense': l.rpFxTense,
                  'loom': l.rpFxLoom,
                  'hit': l.rpFxHit,
                  'startle': l.rpFxStartle,
                  'flash_in': l.rpFxFlash,
                  'dissolve': l.rpFxVanish,
                }),
              ),
            ],
          ),
          option(l.stageRpMotion, 'kine', {
            '': l.stageRpStay,
            'none': l.rpwReset,
            'lean_in': l.stageRpLean,
            'turn_away': l.stageRpTurn,
            'alert': l.stageRpAlert,
          }),
          range(
            l.editor_size,
            'scale',
            previous?.scale ?? actor.defaultScale,
            .4,
            2.4,
          ),
          toggle(
            l.roleMirrored,
            (line['flip'].isEmpty
                ? (previous?.flip ?? actor.defaultFlip)
                : line['flip'] == 'true'),
            () => cue(
              'flip',
              '${!(line['flip'].isEmpty ? (previous?.flip ?? actor.defaultFlip) : line['flip'] == 'true')}',
            ),
          ),
          if (previous != null) ...[
            label(
              '${l.stageRpStay} · ${inherited.entries.where((e) => e.value.isNotEmpty && line[e.key].isEmpty).map((e) => e.value).join(' · ')}',
            ),
            btn(
              l.rpwFix,
              () => change(() {
                for (final e in inherited.entries) {
                  if (line[e.key].isEmpty) line[e.key] = e.value;
                }
              }),
            ),
          ],
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: btn(
                  l.stageRpStay,
                  () => change(
                    () => line.cues.removeWhere(
                      (k, _) => const {
                        'scale',
                        'flip',
                        'pose',
                        'style',
                        'kine',
                        'slot',
                        'expr',
                      }.contains(k),
                    ),
                  ),
                  ghost: true,
                ),
              ),
              Expanded(
                child: btn(
                  l.rpwReset,
                  () => change(() {
                    line['expr'] = actor.resolveExprId(null);
                    line['pose'] = actor.resolvePoseId(null);
                    line['style'] = 'none';
                    line['kine'] = 'none';
                    line['flip'] = actor.defaultFlip.toString();
                    line['scale'] = actor.defaultScale.toString();
                    line['slot'] = actor.defaultSlot?.name ?? '';
                  }),
                  ghost: true,
                ),
              ),
            ],
          ),
          if (actor.kind == TextStageEntityKind.person)
            toggle(
              l.stageRpCastOnly,
              line['silent'] == 'true',
              () => cue('silent', line['silent'] == 'true' ? '' : 'true'),
            ),
          toggle(
            l.rpStageOut,
            line['leave'] == 'true',
            () => cue('leave', line['leave'] == 'true' ? '' : 'true'),
          ),
        ],
      ]),
      ...extraDirection(),
      btn(l.stageRpScene, () => showPage(_Page.stage), glyph: UiGlyphs.layers),
    ];
  }

  List<Widget> extraDirection() {
    final presets = rpRows(doc.rules['presets']);
    final all = lines.take(index + 1).toList();
    return [
      section(l.rpwMoreActions, [
        for (final key in [
          'bg',
          'bgm',
          'amb',
          'slot',
          'expr',
          'kine',
          'style',
          'pose',
          'scale',
          'flip',
        ])
          if (line[key].isEmpty &&
              all.any(
                (v) =>
                    v[key].isNotEmpty &&
                    (!RpProject.actorKeys.contains(key) ||
                        v['actor'] == line['actor']),
              ))
            Builder(
              builder: (_) {
                final pos = all.lastIndexWhere(
                  (v) =>
                      v[key].isNotEmpty &&
                      (!RpProject.actorKeys.contains(key) ||
                          v['actor'] == line['actor']),
                );
                final v = lines[pos][key];
                final label =
                    doc.backgrounds.where((b) => b.id == v).firstOrNull?.name ??
                    doc.audio
                        .where((a) => a.customRef == v)
                        .firstOrNull
                        ?.name ??
                    v;
                return btn(
                  '$key · $label  ↖ ${pos + 1}',
                  () => focusLine(pos),
                  ghost: true,
                );
              },
            ),
        for (final (i, op) in line.extra.indexed)
          Row(
            children: [
              Expanded(
                child: btn(
                  '${i + 1} · ${op.values.join(' · ')}',
                  () => editExtra(i),
                  ghost: true,
                ),
              ),
              if (i > 0)
                icon(
                  UiGlyphs.arrowUp,
                  l.layer_moveUp,
                  () => change(
                    () => line.extra.insert(i - 1, line.extra.removeAt(i)),
                  ),
                ),
              icon(
                UiGlyphs.trash,
                l.common_delete,
                () => change(() => line.extra.removeAt(i)),
              ),
            ],
          ),
        btn(
          l.rpwMoreActions,
          () => editExtra(null),
          glyph: UiGlyphs.plus,
          key: 'extra',
        ),
        if (presets.isNotEmpty)
          select(
            '',
            {
              '': l.stageRpSource,
              for (final (i, p) in presets.indexed) '$i': p['name'] as String,
            },
            '',
            (v) {
              if (v.isEmpty) return;
              change(
                () => line.cues.addAll(
                  Map<String, String>.from(
                    rpMap(presets[int.parse(v)]['cues']),
                  ),
                ),
              );
            },
          ),
        if (line.cues.isNotEmpty)
          btn(
            l.rpwFix,
            () async {
              final b = line;
              final v = await ask(l.rpwFix, [(l.rpStageLabel, '', 1)]);
              if (v == null || !mounted || b != line) return;
              change(
                () => doc.rules['presets'] = [
                  ...presets,
                  {
                    'name': v.first,
                    'cues': {...line.cues}
                      ..remove('fx')
                      ..remove('sfx'),
                  },
                ],
              );
            },
            glyph: UiGlyphs.copy,
            ghost: true,
          ),
      ]),
    ];
  }

  Future<void> editExtra(int? i) async {
    final source = line;
    final op = <String, String>{if (i != null) ...line.extra[i]};
    final ok = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void put(String k, String v) {
            if (v.isEmpty) {
              op.remove(k);
            } else {
              op[k] = v;
            }
          }

          Widget menu(String label, String k, Map<String, String> items) =>
              select(
                label,
                items,
                op[k] ?? '',
                (v) => update(() {
                  put(k, v);
                  if (k == 'actor') op.remove('expr');
                }),
              );
          final actor = doc.actors
              .where((v) => v.id == op['actor'])
              .firstOrNull;
          return StudioDialogFrame(
            title: l.rpwMoreActions,
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  menu('', 'when', {
                    '': l.stageRpLine,
                    'before': l.rpwBefore,
                    'after': l.rpwAfterLine,
                  }),
                  for (final e in {
                    'anchor': l.rpwAnchor,
                    'wait': l.rpwWait,
                  }.entries)
                    _EditorText(
                      key: ValueKey(e.key),
                      id: e.key,
                      value: op[e.key] ?? '',
                      lines: 1,
                      hint: e.value,
                      change: (v) => put(e.key, v),
                    ),
                  menu(l.rpStageTarget, 'actor', {
                    '': l.qualityTags_none,
                    for (final a in doc.actors) a.id: a.name,
                  }),
                  if (actor != null) ...[
                    menu(l.roleFace, 'expr', {
                      '': l.stageRpStay,
                      for (final v in actor.variants) v.id: v.displayLabel,
                    }),
                    menu(l.stageRpSet, 'slot', {
                      '': l.stageRpStay,
                      'lt': l.roleAnchorLT,
                      'lm': l.roleAnchorLM,
                      'lb': l.roleAnchorLB,
                      'center': l.roleAnchorMid,
                      'rt': l.roleAnchorRT,
                      'rm': l.roleAnchorRM,
                      'rb': l.roleAnchorRB,
                    }),
                    menu(l.rpStageEffect, 'fx', {
                      '': l.qualityTags_none,
                      'recoil': l.rpFxRecoil,
                      'nod': l.rpFxNod,
                      'tense': l.rpFxTense,
                      'loom': l.rpFxLoom,
                      'hit': l.rpFxHit,
                      'startle': l.rpFxStartle,
                      'flash_in': l.rpFxFlash,
                      'dissolve': l.rpFxVanish,
                    }),
                    toggle(
                      l.rpStageOut,
                      op['leave'] == 'true',
                      () => update(
                        () => put('leave', op['leave'] == 'true' ? '' : 'true'),
                      ),
                    ),
                  ],
                  for (final t in ['amb', 'sfx', 'bgm'])
                    menu(t, t, {
                      '': l.qualityTags_none,
                      if (t != 'sfx') 'off': l.common_close,
                      if (t != 'bgm')
                        for (final a
                            in (t == 'amb'
                                ? kTextBuiltinAmbSounds
                                : kTextBuiltinSfxSounds))
                          a.id: defaultSoundLabel(context, a),
                      for (final a in doc.audio) a.customRef: a.name,
                    }),
                  _EditorText(
                    id: 'vol',
                    value: op['vol'] ?? '1',
                    lines: 1,
                    hint: l.stageRpLevel,
                    change: (v) => put('vol', v),
                  ),
                ],
              ),
            ),
            actions: [
              btn(l.common_cancel, () => Navigator.pop(ctx)),
              btn(
                l.common_save,
                () => Navigator.pop(ctx, true),
                key: 'extra-save',
                primary: true,
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted || source != line || op.isEmpty) return;
    change(() {
      if (i == null) {
        line.extra.add(op);
      } else {
        line.extra[i] = op;
      }
    });
  }

  void moveLine(int delta) => change(() {
    final current = lines.removeAt(index);
    index += delta;
    lines.insert(index, current);
  });

  void pick(String title, ValueChanged<String> apply) => run(() async {
    final path = await widget.pickImage(title);
    if (mounted && path != null) change(() => apply(path));
  });

  void commission(ValueChanged<String> apply) => run(() async {
    if (!flush()) return;
    final path = await widget.art(doc);
    if (mounted && path != null) change(() => apply(path));
  });
  Widget bank(String group, String caption) {
    final entries = widget.sources.where((e) => e.group == group).toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return UiAnchoredMenu(
      right: true,
      items: [
        for (final entry in entries)
          UiMenuItem(
            label: entry.name,
            onTap: () => run(() async {
              final next = RpProject.decode(doc.encode());
              await entry.apply(next);
              if (!mounted) return;
              change(() {
                if (next.actors.length > doc.actors.length) {
                  actorId = next.actors.last.id;
                }
                doc = next;
              });
            }),
          ),
      ],
      trigger: (open) =>
          btn(caption, open, key: 'source-$group', glyph: UiGlyphs.folder),
    );
  }

  List<Widget> cast() {
    final current =
        doc.actors.where((a) => a.id == actorId).firstOrNull ??
        doc.actors.firstOrNull;
    void create(TextStageEntityKind type) => change(() {
      final id = rpId();
      actorId = id;
      doc.actors.add(
        TextStageEntity(
          id: id,
          name:
              '${type == TextStageEntityKind.person ? l.roleCast : l.rpStageProps} ${doc.actors.length + 1}',
          kind: type,
        ),
      );
    });
    return [
      section(l.stageRpPlayer, [
        field('player', '', doc.player, (v) => doc.player = v, height: 2),
        bank('player', l.rpStageCastFrom),
      ]),
      section(l.wlCharacters, [
        bank('actors', l.rpStageCastFrom),
        Row(
          spacing: 5,
          children: [
            Expanded(
              child: btn(
                l.roleCast,
                () => create(TextStageEntityKind.person),
                glyph: UiGlyphs.plus,
                key: 'person',
              ),
            ),
            Expanded(
              child: btn(
                l.rpStageProps,
                () => create(TextStageEntityKind.prop),
                glyph: UiGlyphs.plus,
              ),
            ),
          ],
        ),
        if (current != null) ...actorFields(current),
      ]),
      section(l.stageRpWorld, [
        field('world', '', doc.world, (v) => doc.world = v, height: 3),
        field(
          'guidance',
          l.stageRpGuidance,
          doc.guidance,
          (v) => doc.guidance = v,
          height: 3,
        ),
        bank('world', l.gwWorldBooks),
        if (doc.lore.isNotEmpty)
          label('${l.gwWorldBooks} · ${doc.lore.length}'),
        for (final (i, entry) in doc.lore.indexed)
          Row(
            children: [
              Expanded(
                child: btn(
                  entry.name,
                  () => editLore(i),
                  ghost: true,
                  glyph: UiGlyphs.pencil,
                ),
              ),
              icon(
                UiGlyphs.trash,
                l.refs_remove,
                () => change(() => doc.lore.removeAt(i)),
              ),
            ],
          ),
        btn(l.gwWorldBooks, () => editLore(null), glyph: UiGlyphs.plus),
        bank('story', l.stageRpImport),
        label(l.stageRpPick),
      ]),
    ];
  }

  List<Widget> actorFields(TextStageEntity a) {
    final pos = doc.actors.indexOf(a);
    void update(TextStageEntity next) => doc.actors[pos] = next;
    void add(String file) {
      final variants = [
        ...a.variants,
        TextStageSpriteVariant(
          id: rpId(),
          label: '${l.roleFace} ${a.variants.length + 1}',
          fileName: file,
        ),
      ];
      update(a.copyWith(variants: variants));
    }

    return [
      select(
        '',
        {for (final actor in doc.actors) actor.id: actor.name},
        a.id,
        (v) => refresh(() => actorId = v),
      ),
      field(
        'name-${a.id}',
        l.styleLabRoleName,
        a.name,
        (v) => update(a.copyWith(name: v)),
      ),
      field(
        'profile-${a.id}',
        l.stageRpProfile,
        doc.profiles[a.id] ?? '',
        (v) => doc.profiles[a.id] = v,
        height: 3,
      ),
      for (final (i, v) in a.variants.indexed)
        Row(
          spacing: 6,
          children: [
            previewImage(v.fileName),
            Expanded(
              child: field('face-${v.id}', '', v.label, (label) {
                final next = [...a.variants];
                next[i] = v.copyWith(label: label);
                update(a.copyWith(variants: next));
              }),
            ),
            icon(UiGlyphs.trash, l.refs_remove, () async {
              if (!await confirm(l.stageRpDelete) || !mounted) return;
              change(() {
                update(
                  a.copyWith(
                    variants: [...a.variants]..removeAt(i),
                    defaultExprId: a.defaultExprId == v.id
                        ? ''
                        : a.defaultExprId,
                  ),
                );
                for (final o in doc.openings) {
                  for (final b in o.lines) {
                    if (b['actor'] == a.id && b['expr'] == v.id) b['expr'] = '';
                  }
                }
              });
            }),
          ],
        ),
      Wrap(
        spacing: 5,
        runSpacing: 6,
        children: [
          btn(
            l.roleArt,
            () => pick(l.roleArt, add),
            glyph: UiGlyphs.plus,
            key: 'sprite',
          ),
          btn(l.gwArt, () => commission(add), glyph: UiGlyphs.palette),
          btn(
            l.rpStageShow,
            () {
              assign(a.id);
              showPage(_Page.lines);
            },
            key: 'cast-in',
            primary: true,
          ),
          icon(UiGlyphs.trash, l.refs_remove, () async {
            if (!await confirm(l.stageRpDelete) || !mounted) return;
            change(() => doc.removeActor(a.id));
          }),
        ],
      ),
    ];
  }

  Widget previewImage(String file) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: Image(
      image: widget.image(file),
      width: 40,
      height: 40,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Tooltip(
        message: l.stageRpMissing,
        child: UiGlyph(UiGlyphs.image, color: c.error),
      ),
    ),
  );

  List<Widget> stageSettings() {
    void add(String file) {
      final id = rpId();
      doc.backgrounds.add(
        TextStageBackdropAsset(
          id: id,
          name: '${l.gwScene} ${doc.backgrounds.length + 1}',
          fileName: file,
        ),
      );
      line['bg'] = id;
    }

    return [
      section('${l.rpStageSets}  ·  ${index + 1}', [
        option('', 'bg', {
          '': l.stageRpStay,
          'off': l.rpStageHide,
          for (final b in doc.backgrounds) b.id: b.name,
        }),
        if (widget.importWorld != null) ...[
          label(l.stageReadWorld),
          StageWorld.picker(
            context,
            doc.backgrounds
                    .where((b) => b.id == line['bg'])
                    .firstOrNull
                    ?.world ??
                '',
            (world) {
              final source = line;
              if (world.isEmpty) {
                cue('bg', '');
                return;
              }
              final existing = doc.backgrounds
                  .where((b) => b.world == world)
                  .firstOrNull;
              if (existing != null) {
                cue('bg', existing.id);
                return;
              }
              final name = StageWorld.label(context, world);
              run(() async {
                final file = await widget.importWorld!(world);
                if (!mounted || source != line) return;
                change(() {
                  final id = rpId();
                  doc.backgrounds.add(
                    TextStageBackdropAsset(
                      id: id,
                      name: name,
                      fileName: file,
                      world: world,
                    ),
                  );
                  line['bg'] = id;
                });
              });
            },
          ),
        ],
        for (final (i, bg) in doc.backgrounds.indexed)
          Row(
            spacing: 8,
            children: [
              UiPressable(
                onTap: () => cue('bg', bg.id),
                builder: (_, _) => previewImage(bg.fileName),
              ),
              Expanded(
                child: field(
                  'bg-${bg.id}',
                  '',
                  bg.name,
                  (v) => doc.backgrounds[i] = bg.copyWith(name: v),
                ),
              ),
              icon(UiGlyphs.trash, l.refs_remove, () async {
                if (!await confirm(l.stageRpDelete) || !mounted) return;
                change(() {
                  doc.backgrounds.removeAt(i);
                  for (final o in doc.openings) {
                    for (final b in o.lines) {
                      if (b['bg'] == bg.id) b['bg'] = '';
                    }
                  }
                });
              }),
            ],
          ),
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: btn(
                l.rpStageImport,
                () => pick(l.rpStageSets, add),
                glyph: UiGlyphs.plus,
                key: 'backdrop',
              ),
            ),
            Expanded(
              child: btn(
                l.gwArt,
                () => commission(add),
                glyph: UiGlyphs.palette,
              ),
            ),
          ],
        ),
        bank('bg', l.stageRpLibrary),
        for (final (i, bg) in doc.backgrounds.indexed)
          if (bg.id == line['bg'] && bg.world.isEmpty)
            KeyedSubtree(
              key: const Key('rp-cg'),
              child: toggle(
                l.stageCg,
                bg.cg,
                () => change(() {
                  doc.backgrounds[i] = bg.copyWith(cg: !bg.cg);
                }),
              ),
            ),
        option(l.rpStageLook, 'transition', {
          '': l.rpStageFade,
          'black': l.rpStageBlack,
        }),
        toggle(
          l.rpStageBlur,
          line['blur'] == 'true',
          () => cue('blur', line['blur'] == 'true' ? '' : 'true'),
        ),
        select(
          l.stageRpFx,
          {
            for (final e in TextStageBgFx.values)
              e.wireName: switch (e) {
                TextStageBgFx.none => l.qualityTags_none,
                TextStageBgFx.vignette => l.stageRpVignette,
                TextStageBgFx.mist => l.stageRpMist,
                TextStageBgFx.embers => l.stageRpEmbers,
                TextStageBgFx.rain => l.stageRpRain,
                TextStageBgFx.snow => l.stageRpSnow,
                TextStageBgFx.staticNoise => l.stageRpStatic,
              },
          },
          doc.atmosphere,
          (v) => change(() => doc.atmosphere = v),
        ),
      ]),
      section('${l.stageRpScene}  ·  ${index + 1}', [
        for (final (track, title, builtins) in [
          ('bgm', l.gwAudioMusic, const <TextSoundAssetSpec>[]),
          ('amb', l.rpAmbience, kTextBuiltinAmbSounds),
          ('sfx', l.rpEffects, kTextBuiltinSfxSounds),
        ])
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 6,
            children: [
              Expanded(
                child: option(title, track, {
                  '': track == 'sfx' ? l.qualityTags_none : l.stageRpStay,
                  if (track != 'sfx') 'off': l.common_close,
                  for (final s in builtins) s.id: defaultSoundLabel(context, s),
                  for (final entry in doc.audio) entry.customRef: entry.name,
                }),
              ),
              icon(
                UiGlyphs.play,
                l.gwAudioPreview,
                line[track].isEmpty || line[track] == 'off'
                    ? null
                    : () => widget.sound(
                        doc,
                        RpBeat(
                          cues: {track: line[track], 'vol': line['vol']},
                        ).markup([]),
                        null,
                      ),
              ),
            ],
          ),
        range(l.stageRpLevel, 'vol', 1, 0, 1),
        btn(
          l.stageRpFile,
          () => run(() async {
            final entry = await widget.pickAudio();
            if (entry != null && mounted) change(() => doc.audio.add(entry));
          }),
          glyph: UiGlyphs.plus,
        ),
        bank('audio', l.stageRpLibrary),
        for (final entry in doc.audio)
          Row(
            children: [
              Expanded(child: label(entry.name)),
              icon(UiGlyphs.trash, l.refs_remove, () async {
                if (!await confirm(l.stageRpDelete) || !mounted) return;
                change(() {
                  doc.audio.remove(entry);
                  for (final o in doc.openings) {
                    for (final b in o.lines) {
                      b.cues.removeWhere((k, v) => v == entry.customRef);
                    }
                  }
                });
              }),
            ],
          ),
      ]),
    ];
  }
}
