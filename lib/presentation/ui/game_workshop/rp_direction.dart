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
    return [
      section(l.rpGreeting, [
        Row(
          spacing: 5,
          children: [
            Expanded(
              child: select(
                '',
                {
                  for (final (i, _) in doc.openings.indexed)
                    '$i':
                        '${l.gwEntry} ${i + 1}${i == doc.defaultOpening ? '  ·  ${l.common_default}' : ''}',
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
            '': l.qualityTags_none,
            'lean_in': l.stageRpLean,
            'turn_away': l.stageRpTurn,
            'alert': l.stageRpAlert,
          }),
          range(l.editor_size, 'scale', actor.defaultScale, .4, 2.4),
          toggle(
            l.roleMirrored,
            (line['flip'].isEmpty ? actor.defaultFlip : line['flip'] == 'true'),
            () => cue(
              'flip',
              '${!(line['flip'].isEmpty ? actor.defaultFlip : line['flip'] == 'true')}',
            ),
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
      btn(l.stageRpScene, () => showPage(_Page.stage), glyph: UiGlyphs.layers),
    ];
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
